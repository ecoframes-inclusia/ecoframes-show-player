// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Timed starts (the design notes of the player "Timed starts"): arm at T minus the show's `arm_min`, count
/// down, then start by itself or ask for GO; after a sleep or a clock jump disarm and never fire a
/// missed start.
///
/// Pure logic on two clocks: [tick] (4 times a second from a timer; tests call it after moving a
/// [FakeClocks]) reads the wall clock and the monotonic clock. Between two ticks both must move by
/// about the same amount; when they differ by more than [ShowScheduler.jumpLimit] the wall clock
/// jumped (a manual change, or a sleep on a system whose monotonic clock stops in sleep), and when
/// the monotonic clock moved by more than [ShowScheduler.stallLimit] the app did not run (a sleep on
/// a system whose monotonic clock runs on). Either way every armed start is disarmed. When they
/// agree, the countdown follows the wall clock (which Windows corrects from time servers).
library;

import 'dart:async';

import '../engine/player_state.dart';
import '../engine/show_engine.dart' show EngineRefused;
import '../engine/show_event.dart';
import '../msg.dart';
import '../show/show.dart';
import '../time/athens.dart';
import '../time/clocks.dart';
import '../time/sntp.dart';

/// What the scheduler needs from the engine ([ShowEngine] implements it).
abstract class ScheduleHost {
  PlayerState get state;
  Stream<ShowEvent> get events;

  /// Loads [index] paused, behind the holding picture or black (EngineRefused when it cannot).
  Future<void> arm(int index);

  /// Starts the armed film; [auto] refuses when the audio checks failed.
  Future<void> go({bool auto = false});
}

enum StartStatus {
  /// Before its arm time.
  waiting,

  /// Its arm time came while another film was loaded: it arms when that film ends.
  blocked,

  /// Loaded, paused, the projector on the holding picture or black; counting down.
  armed,

  /// Its time came and it waits for the operator's GO (Space).
  due,

  /// Started (by itself or by the operator).
  started,

  /// Its time passed without a start; it is never started by itself.
  missed,

  /// It will not start by itself (the operator's A key, a sleep or a clock jump); A arms it again.
  disarmed,

  /// Arming failed (e.g. the film is missing); tried again every 30 s.
  failed,
}

/// Who disarmed a start.
enum _DisarmedBy { operator, clock, restart }

class TimedStart {
  const TimedStart({
    required this.index,
    required this.id,
    required this.title,
    required this.planned,
    required this.mode,
    required this.status,
    required this.remaining,
    this.note,
    this.actual,
    this.timeNote,
    this.noteMsg,
    this.timeNoteMsg,
  });

  final int index;
  final String id;
  final String title;

  /// The planned instant (UTC).
  final DateTime planned;
  final StartMode mode;
  final StartStatus status;

  /// Planned minus now: positive before the time, negative after.
  final Duration remaining;

  /// Why it is blocked, failed, disarmed or missed; how late it started (English; [noteMsg] with its code).
  final String? note;
  final Msg? noteMsg;

  /// [timeNote] with its code.
  final Msg? timeNoteMsg;

  /// What the operator reads: [noteMsg], or [note] as it is; null = none.
  Msg? get why => noteMsg ?? (note == null ? null : Msg('text', note!));

  /// What the operator reads about the clock change; null = none.
  Msg? get timeWhy => timeNoteMsg ?? (timeNote == null ? null : Msg('text', timeNote!));

  /// When it started (UTC).
  final DateTime? actual;

  /// The clock change moved this time (a time in the spring gap or the autumn overlap).
  final String? timeNote;

  AthensTime get plannedLocal => AthensTime(planned);

  bool get open => const {
        StartStatus.waiting, StartStatus.blocked, StartStatus.armed, StartStatus.due, //
        StartStatus.disarmed, StartStatus.failed,
      }.contains(status);
}

/// A big message for the operator: a start was missed, or disarmed while its time is still ahead.
class ScheduleAlert {
  const ScheduleAlert(
      {required this.index, required this.title, required this.planned, required this.missed, required this.reason, this.reasonMsg});

  final int index;
  final String title;
  final DateTime planned;

  /// Missed (its time passed); else disarmed with its time still ahead.
  final bool missed;
  final String reason;

  /// [reason] with its code.
  final Msg? reasonMsg;

  /// What the operator reads.
  Msg get why => reasonMsg ?? Msg('text', reason);

  AthensTime get plannedLocal => AthensTime(planned);
}

/// What the screen shows about the timed starts: one immutable snapshot.
class ScheduleView {
  const ScheduleView({
    this.starts = const [],
    this.alerts = const [],
    this.day,
    this.dayFromFile = false,
    this.armMin = 15,
    this.clock,
    this.now,
  });

  final List<TimedStart> starts;
  final List<ScheduleAlert> alerts;

  /// The show day the times belong to.
  final ShowDate? day;

  /// [day] comes from the show file (else: the day it was opened).
  final bool dayFromFile;
  final int armMin;
  final ClockStatus? clock;
  final DateTime? now;

  static const empty = ScheduleView();

  /// The first start that has not started or been missed.
  TimedStart? get next {
    for (final s in starts) {
      if (s.open) return s;
    }
    return null;
  }

  TimedStart? startFor(int index) {
    for (final s in starts) {
      if (s.index == index) return s;
    }
    return null;
  }
}

class _Entry {
  _Entry(this.index, this.item, AthensResolution r)
      : planned = r.utc,
        timeNote = r.noteMsg;

  /// Its place in the playlist and its item: an edit of the playlist renumbers them (P3b).
  int index;
  ShowItem item;
  final DateTime planned;
  final Msg? timeNote;
  StartStatus status = StartStatus.waiting;
  Msg? note;
  DateTime? actual;
  DateTime? lastAttempt;
  _DisarmedBy? disarmedBy;

  /// 0.56.4 (D4, F29): why a start that was to start by itself waited for GO (the engine's refusal: the sound check, BLACKOUT
  /// without sound); said once, with the start ([ShowEvent.timedStarted] `held_by`).
  Msg? heldBy;

  bool get open => const {
        StartStatus.waiting, StartStatus.blocked, StartStatus.armed, StartStatus.due, //
        StartStatus.disarmed, StartStatus.failed,
      }.contains(status);
}

class ShowScheduler {
  ShowScheduler({
    required this.host,
    required this.clocks,
    this.tickEvery = const Duration(milliseconds: 250),
    this.jumpLimit = const Duration(seconds: 2),
    this.stallLimit = const Duration(seconds: 60),
    this.retryEvery = const Duration(seconds: 30),
  }) {
    _sub = host.events.listen(_onEvent);
  }

  final ScheduleHost host;
  final Clocks clocks;
  final Duration tickEvery;

  /// Wall and monotonic clock may differ by this much between two ticks.
  final Duration jumpLimit;

  /// Longer than this between two ticks: the app did not run (sleep).
  ///
  /// 0.57.0 (K, Sunday 2026-11-22): 60 s (was 5 s). A shorter stall is not a sleep: a start that came due during it
  /// fires at once, late (`timed_started` late_s), never disarmed or missed. On Sunday the player stalled 5 s at 15:57:00
  /// and the trailer's auto start was disarmed and missed.
  final Duration stallLimit;

  /// How often a failed arm is tried again.
  final Duration retryEvery;

  final _views = StreamController<ScheduleView>.broadcast(sync: true);
  final _notes = StreamController<ShowEvent>.broadcast(sync: true);
  late final StreamSubscription<ShowEvent> _sub;
  Timer? _timer;
  var _entries = <_Entry>[];
  final _alerts = <ScheduleAlert>[];
  ShowDate? _day;
  bool _dayFromFile = false;
  int _armMin = 15;
  ClockStatus? _clock;
  ({Duration mono, DateTime wall})? _last;
  bool _ticking = false;
  ScheduleView _view = ScheduleView.empty;

  Stream<ScheduleView> get views => _views.stream;
  ScheduleView get view => _view;

  /// What the scheduler did (armed, due, disarmed, missed, started by itself, clock jumps), for the
  /// show log: [ShowEvent]s whose types start with `timed_` or are `clock_jump`.
  Stream<ShowEvent> get notes => _notes.stream;

  /// Takes the timed starts of [show]. [started]: item ids already started today (from the show
  /// log, after a restart), with when.
  /// 0.57.0 (F): [resetAt]: today's last "Reset after rehearsal" in the show log ([ShowLog.rehearsalResetAt]): a start
  /// planned before it that did not start after it is missed quietly, as at the reset.
  void setShow(Show show, {Map<String, DateTime> started = const {}, DateTime? resetAt}) {
    final now = clocks.nowUtc();
    _day = show.schedule.date ?? AthensTime(now).showDay;
    _dayFromFile = show.schedule.date != null;
    _armMin = show.schedule.armMin;
    _entries = [
      for (var i = 0; i < show.items.length; i++)
        if (show.items[i].startAt != null) _Entry(i, show.items[i], showTimeToUtc(_day!, show.items[i].startAt!)),
    ];
    for (final e in _entries) {
      final at = started[e.item.id];
      if (at != null) {
        e.status = StartStatus.started;
        e.actual = at;
        e.note = _lateness(e.planned, at);
      } else if (resetAt != null && !e.planned.isAfter(resetAt)) {
        e.status = StartStatus.missed;
        e.note = const Msg('sched.missed', 'missed: $_pastAtReset', {'why': _pastAtResetMsg});
      }
    }
    _alerts.clear();
    _last = null;
    _emit(now);
  }

  /// The show after an edit of the playlist (P3b): the timed starts are planned again at once.
  /// Items are matched by their ids, so a start keeps what happened to it when only its place in the
  /// playlist changed. A start whose time (or the show's day) changed is planned anew: started stays
  /// started; a time already past is missed and never fired; a film armed in the engine stays armed
  /// and counts down to its new time; anything else waits for its arm time (`arm_min` before it).
  /// Removed items' starts are dropped with their alerts.
  void updateShow(Show show) {
    final now = clocks.nowUtc();
    if (show.schedule.date != null) {
      _day = show.schedule.date;
      _dayFromFile = true;
    } else if (_dayFromFile || _day == null) {
      _day = AthensTime(now).showDay;
      _dayFromFile = false;
    }
    _armMin = show.schedule.armMin;
    final old = {for (final e in _entries) e.item.id: e};
    // The alerts' items by id, before the entries are renumbered.
    final alertIds = [for (final a in _alerts) (a, _entries.where((e) => e.index == a.index).firstOrNull?.item.id)];
    final armedIndex = host.state.armedIndex;
    final next = <_Entry>[];
    for (var i = 0; i < show.items.length; i++) {
      final item = show.items[i];
      if (item.startAt == null) continue;
      final r = showTimeToUtc(_day!, item.startAt!);
      final o = old[item.id];
      if (o != null && o.planned == r.utc) {
        // Only its place, its mode or other keys changed.
        o.index = i;
        o.item = item;
        next.add(o);
        continue;
      }
      final e = _Entry(i, item, r);
      next.add(e);
      if (o != null && o.status == StartStatus.started) {
        e.status = StartStatus.started;
        e.actual = o.actual;
        e.note = o.note;
        continue;
      }
      if (o != null) {
        _note(ShowEvent.timedReplanned, e: e, data: {'was': o.planned.toIso8601String()});
      }
      if (!e.planned.isAfter(now)) {
        final hms = AthensTime(e.planned).hms;
        _miss(e, Msg('sched.new_time_passed', 'its new time $hms had already passed when it was set', {'time': hms}), alert: false);
      } else if (armedIndex == i) {
        e.status = StartStatus.armed;
        _note(ShowEvent.timedArmed, e: e, data: {'by': 'replanned'});
      }
    }
    final kept = <ScheduleAlert>[];
    for (final (a, id) in alertIds) {
      final e = next.where((x) => x.item.id == id).firstOrNull;
      // (a start planned anew leaves its alert behind)
      if (e == null || !identical(old[id], e)) continue;
      kept.add(ScheduleAlert(
            index: e.index, title: e.item.displayTitle, planned: a.planned, missed: a.missed, reason: a.reason, reasonMsg: a.reasonMsg));
    }
    _alerts
      ..clear()
      ..addAll(kept);
    _entries = next;
    _emit(now);
    unawaited(tick());
  }

  /// The latest clock check (shown with the countdown).
  void setClock(ClockStatus c) {
    _clock = c;
    _emit(clocks.nowUtc());
  }

  void start() {
    _timer ??= Timer.periodic(tickEvery, (_) => tick());
    unawaited(tick());
  }

  /// One look at the clocks and the starts.
  ///
  /// 0.57.0 (K, Sunday 2026-11-22): a tick that comes while the last one still waits (for the engine to arm a film,
  /// with Inclusia's preparation, 5-13 s on Sunday, or for an auto GO) is the app running: it moves the clocks' last look
  /// on, so the next tick does not take the scheduler's own wait for a stall ("did not run for 9.0 s") and disarm the
  /// film it has just armed. A real jump or sleep seen then is left for the next tick, which disarms as before.
  Future<void> tick() async {
    if (_ticking) {
      final prev = _last;
      if (prev != null) {
        final mono = clocks.monotonic(), wall = clocks.nowUtc();
        final dMono = mono - prev.mono, dWall = wall.difference(prev.wall);
        if ((dWall - dMono).abs() <= jumpLimit && dMono <= stallLimit) _last = (mono: mono, wall: wall);
      }
      return;
    }
    _ticking = true;
    try {
      await _tick();
    } finally {
      _ticking = false;
    }
  }

  Future<void> _tick() async {
    final mono = clocks.monotonic();
    final wall = clocks.nowUtc();
    final prev = _last;
    _last = (mono: mono, wall: wall);
    Msg? disruption;
    if (prev != null) {
      final dMono = mono - prev.mono, dWall = wall.difference(prev.wall);
      if ((dWall - dMono).abs() > jumpLimit) {
        disruption = Msg(
            'sched.clock_moved',
            'the laptop\'s clock moved ${_fmt(dWall)} while ${_fmt(dMono)} passed '
                '(the laptop slept, or its clock was changed)',
            {'wall': _fmt(dWall), 'mono': _fmt(dMono)});
      } else if (dMono > stallLimit) {
        disruption = Msg('sched.stalled', 'the Show Player did not run for ${_fmt(dMono)} (the laptop slept?)', {'mono': _fmt(dMono)});
      }
      if (disruption != null) {
        _note(ShowEvent.clockJump, data: {
          'reason': disruption.en,
          'msg': disruption,
          'wall_moved_s': dWall.inMilliseconds / 1000,
          'monotonic_moved_s': dMono.inMilliseconds / 1000,
        });
        for (final e in _entries) {
          if (e.status == StartStatus.armed || e.status == StartStatus.due) {
            e.status = StartStatus.disarmed;
            e.disarmedBy = _DisarmedBy.clock;
            e.note = Msg('sched.disarmed_by', 'disarmed: $disruption', {'why': disruption});
            _note(ShowEvent.timedDisarmed, e: e, data: {'reason': disruption.en, 'msg': disruption});
            if (e.planned.isAfter(wall)) {
              _alert(e,
                  missed: false,
                  reason: Msg('sched.disarmed_alert', '$disruption. It will not start by itself: A arms it again.', {'why': disruption}));
            }
          }
        }
      }
    }

    var first = true;
    for (final e in _entries) {
      if (!e.open) continue;
      final isFirst = first;
      first = false;
      final remaining = e.planned.difference(wall);
      final passedNow = prev != null && e.planned.isAfter(prev.wall);
      switch (e.status) {
        // 0.33.0 (P11y): a feature whose pre-show plays now follows it (its last entry starts it): it is
        // neither armed (that would stop the pre-show) nor missed while the pre-show runs on.
        case StartStatus.waiting || StartStatus.blocked || StartStatus.failed when _preShowPlaying(e):
          if (e.note?.code != 'sched.pre_show') {
            e.status = StartStatus.waiting;
            e.note = const Msg('sched.pre_show', 'its pre-show plays: the film follows it');
            _note(ShowEvent.timedBlocked, e: e, data: {'reason': e.note!.en, 'msg': e.note});
          }
        case StartStatus.waiting || StartStatus.blocked || StartStatus.failed:
          if (remaining <= Duration.zero) {
            final reason = disruption != null && passedNow
                ? disruption
                : switch (e.status) {
                    StartStatus.blocked => const Msg('sched.blocked_at_time', 'another film was still loaded at its time'),
                    StartStatus.failed => Msg('sched.arm_failed_at_time', 'it could not be armed: ${e.note}', {'why': e.note}),
                    _ => prev == null
                        ? const Msg('sched.opened_after', 'the show was opened after its time')
                        : const Msg('sched.not_armed', 'it was not armed in time'),
                  };
            // A time long gone when the show was opened is marked, not announced.
            _miss(e, reason, alert: prev != null || remaining > const Duration(minutes: -60));
          } else if (remaining <= Duration(minutes: _armMin) && isFirst) {
            await _tryArm(e, wall);
          }
        case StartStatus.disarmed:
          if (remaining <= Duration.zero) {
            if (disruption != null && passedNow) {
              // Its time passed while the laptop slept: missed, even with the film still loaded.
              _miss(e, disruption, alert: true);
            } else if (host.state.armedIndex == e.index) {
              e.status = StartStatus.due;
              e.note = const Msg('sched.disarmed_go', 'disarmed: GO by hand (Space)');
              _note(ShowEvent.timedDue, e: e);
            } else {
              final clock = e.disarmedBy == _DisarmedBy.clock;
              _miss(e, e.note ?? const Msg('sched.disarmed', 'disarmed'), alert: clock || (disruption != null && passedNow));
            }
          }
        case StartStatus.armed:
          // (0.21.0: a film out of mpv for an announcement counts as armed; GO arms it again at once)
          if (!_armedHere(e)) {
            e.status = StartStatus.disarmed;
            e.disarmedBy = _DisarmedBy.operator;
            e.note = const Msg('sched.disarmed_other', 'disarmed: the operator loaded something else');
            _note(ShowEvent.timedDisarmed, e: e, data: {'reason': 'the operator loaded something else'});
          } else if (remaining <= Duration.zero) {
            if (e.item.startMode == StartMode.auto) {
              try {
                await host.go(auto: true);
                if (e.status == StartStatus.armed) {
                  // The started event normally arrives first; if not, count it here.
                  _started(e, clocks.nowUtc(), 'auto');
                }
              } on EngineRefused catch (r) {
                e.status = StartStatus.due;
                e.heldBy = r.msg;
                e.note = Msg('sched.auto_refused', 'did not start by itself: ${r.reason}. GO by hand (Space)', {'why': r.msg});
                _note(ShowEvent.timedDue, e: e, data: {'reason': r.reason});
              }
            } else {
              e.status = StartStatus.due;
              e.note = null;
              _note(ShowEvent.timedDue, e: e);
            }
          }
        case StartStatus.due:
          // 0.56.4 (D4, F29): GO started its own film (no longer armed, its started line on the way): not missed
          if (!_armedHere(e) && !_loadedHere(e)) {
            _miss(e, const Msg('sched.other_loaded', 'the operator loaded something else'), alert: false);
          }
        case StartStatus.started || StartStatus.missed:
          break;
      }
    }
    _emit(wall);
  }

  /// 0.33.0 (P11y): one of [e]'s own pre-show entries (`from_template.for` = its id) is loaded,
  /// armed or running as an intermission.
  bool _preShowPlaying(_Entry e) {
    final st = host.state;
    final items = st.show.items;
    final ids = <String?>{
      if (st.itemIndex != null && st.itemIndex! < items.length) items[st.itemIndex!].id,
      if (st.armedIndex != null && st.armedIndex! < items.length) items[st.armedIndex!].id,
      st.intermission?.itemId,
    };
    for (final it in items) {
      if (!ids.contains(it.id)) continue;
      final t = it.extra['from_template'];
      if (t is Map && t['for'] == e.item.id) return true;
    }
    return false;
  }

  Future<void> _tryArm(_Entry e, DateTime wall) async {
    final st = host.state;
    // 0.21.0: an announcement plays to its end before the film is armed (unless the start is close).
    if (st.announcement != null && e.planned.difference(wall) > const Duration(seconds: 20)) return;
    if (st.armedIndex == e.index) {
      // mpv kept it armed while the app restarted: the countdown did not run, so GO stays with the
      // operator unless they arm it again.
      if (e.status != StartStatus.disarmed) {
        e.status = StartStatus.disarmed;
        e.disarmedBy = _DisarmedBy.restart;
        e.note = const Msg('sched.restarted', 'armed before the Show Player restarted: A arms it again');
        _note(ShowEvent.timedDisarmed, e: e, data: {'reason': 'the app restarted'});
      }
      return;
    }
    if (st.locked && !(st.itemIndex == e.index && !st.started)) {
      if (e.status != StartStatus.blocked) {
        e.status = StartStatus.blocked;
        e.note = Msg('sched.blocked', 'another film is loaded (${st.item?.displayTitle ?? '?'}): it arms when that film ends or stops',
            {'title': st.item?.displayTitle ?? '?'});
        _note(ShowEvent.timedBlocked, e: e, data: {'reason': e.note!.en, 'msg': e.note});
      }
      return;
    }
    if (e.status == StartStatus.failed && e.lastAttempt != null && wall.difference(e.lastAttempt!) < retryEvery) return;
    e.lastAttempt = wall;
    try {
      await host.arm(e.index);
      e.status = StartStatus.armed;
      e.note = null;
      _note(ShowEvent.timedArmed, e: e);
    } on EngineRefused catch (r) {
      _armFailed(e, r.msg);
    } catch (x) {
      _armFailed(e, Msg('text', '$x'));
    }
  }

  /// The engine has [e]'s film armed, or out of mpv for an announcement and armed again after it.
  bool _armedHere(_Entry e) => host.state.armedIndex == e.index || host.state.announcement?.rearmIndex == e.index;

  /// 0.56.4 (D4, F29): [e]'s own film is the one on the projector (GO started it, or it is about to play).
  bool _loadedHere(_Entry e) => host.state.itemIndex == e.index && host.state.output == Output.film;

  void _armFailed(_Entry e, Msg reason) {
    final first = e.status != StartStatus.failed || e.note != reason;
    e.status = StartStatus.failed;
    e.note = reason;
    if (first) _note(ShowEvent.timedArmFailed, e: e, data: {'reason': reason.en, 'msg': reason});
  }

  /// The operator's A key: disarm the next start, or arm it again.
  void toggleArm() {
    final e = _nextOpen();
    if (e == null) throw EngineRefused.of(const Msg('sched.none_to_arm', 'There is no timed start to arm.'));
    final now = clocks.nowUtc();
    switch (e.status) {
      case StartStatus.due:
        throw EngineRefused.of(
            Msg('sched.due_waits', '${e.item.displayTitle} is due and waits for GO (Space).', {'title': e.item.displayTitle}));
      case StartStatus.disarmed:
        if (!e.planned.isAfter(now)) {
          throw EngineRefused.of(Msg('sched.time_passed', 'The time of ${e.item.displayTitle} has passed: start it by hand (Space).',
              {'title': e.item.displayTitle}));
        }
        if (host.state.armedIndex == e.index) {
          e.status = StartStatus.armed;
          _note(ShowEvent.timedArmed, e: e, data: {'by': 'operator'});
        } else {
          e.status = StartStatus.waiting; // arms at the next tick when inside its arm time
        }
        e.note = null;
        e.disarmedBy = null;
        _alerts.removeWhere((a) => a.index == e.index);
      default:
        e.status = StartStatus.disarmed;
        e.disarmedBy = _DisarmedBy.operator;
        e.note = const Msg('sched.disarmed_operator', 'disarmed by the operator: it will not start by itself');
        _note(ShowEvent.timedDisarmed, e: e, data: {'reason': 'the operator'});
    }
    _emit(now);
    unawaited(tick());
  }

  /// The operator read the alerts (Esc).
  void acknowledge() {
    if (_alerts.isEmpty) return;
    _alerts.clear();
    _emit(clocks.nowUtc());
  }

  static const _pastAtReset = 'its time had passed when the rehearsal was reset';
  static const _pastAtResetMsg = Msg('sched.past_at_reset', _pastAtReset);

  /// 0.57.0 (F, our 11-22 request): the engine's [ShowEvent.rehearsalReset]: every timed start planned again as
  /// when the show was opened, without what the rehearsal did. A start still ahead waits and is armed at its arm time as
  /// usual; one whose time has passed is missed quietly (no alert); every alert goes.
  void _resetAfterRehearsal() {
    final now = clocks.nowUtc();
    for (final e in _entries) {
      e
        ..status = StartStatus.waiting
        ..note = null
        ..actual = null
        ..lastAttempt = null
        ..disarmedBy = null
        ..heldBy = null;
      if (!e.planned.isAfter(now)) _miss(e, _pastAtResetMsg, alert: false);
    }
    _alerts.clear();
    _emit(now);
    unawaited(tick());
  }

  void _onEvent(ShowEvent ev) {
    if (ev.type == ShowEvent.rehearsalReset) {
      _resetAfterRehearsal();
      return;
    }
    if (ev.type != ShowEvent.started || ev.item == null) return;
    for (final e in _entries) {
      if (e.index == ev.item && e.status != StartStatus.started) {
        _started(e, clocks.nowUtc(), '${ev.data['mode'] ?? 'play'}');
        _emit(clocks.nowUtc());
        return;
      }
    }
  }

  void _started(_Entry e, DateTime at, String mode) {
    e.status = StartStatus.started;
    e.actual = at;
    e.note = _lateness(e.planned, at);
    _alerts.removeWhere((a) => a.index == e.index);
    _note(ShowEvent.timedStarted, e: e, data: {
      'actual': at.toIso8601String(),
      'late_s': at.difference(e.planned).inMilliseconds / 1000,
      'mode': mode,
      // 0.56.4 (D4, F29): a start that waited for GO because it could not start by itself says why, once
      if (e.heldBy != null) 'held_by': e.heldBy!.en,
      if (e.heldBy != null) 'held_code': e.heldBy!.code,
    });
  }

  void _miss(_Entry e, Msg reason, {required bool alert}) {
    e.status = StartStatus.missed;
    e.note = Msg('sched.missed', 'missed: $reason', {'why': reason});
    _note(ShowEvent.timedMissed, e: e, data: {'reason': reason.en, 'msg': reason});
    _alerts.removeWhere((a) => a.index == e.index);
    if (alert) _alert(e, missed: true, reason: reason);
  }

  void _alert(_Entry e, {required bool missed, required Msg reason}) {
    _alerts.removeWhere((a) => a.index == e.index);
    _alerts.add(ScheduleAlert(
        index: e.index, title: e.item.displayTitle, planned: e.planned, missed: missed, reason: reason.en, reasonMsg: reason));
  }

  _Entry? _nextOpen() {
    for (final e in _entries) {
      if (e.open) return e;
    }
    return null;
  }

  void _note(String type, {_Entry? e, Map<String, Object?> data = const {}}) {
    if (_notes.isClosed) return;
    _notes.add(ShowEvent(type, item: e?.index, data: {
      if (e != null) 'id': e.item.id,
      if (e != null) 'planned': e.planned.toIso8601String(),
      if (e != null) 'mode': e.item.startMode.json,
      ...data,
    }));
  }

  void _emit(DateTime now) {
    _view = ScheduleView(
      starts: [
        for (final e in _entries)
          TimedStart(
            index: e.index,
            id: e.item.id,
            title: e.item.displayTitle,
            planned: e.planned,
            mode: e.item.startMode,
            status: e.status,
            remaining: e.planned.difference(now),
            note: e.note?.en,
            noteMsg: e.note,
            actual: e.actual,
            timeNote: e.timeNote?.en,
            timeNoteMsg: e.timeNote,
          ),
      ],
      alerts: List.unmodifiable(_alerts),
      day: _day,
      dayFromFile: _dayFromFile,
      armMin: _armMin,
      clock: _clock,
      now: now,
    );
    if (!_views.isClosed) _views.add(_view);
  }

  static Msg _lateness(DateTime planned, DateTime actual) {
    final d = actual.difference(planned);
    if (d.inMilliseconds.abs() < 1000) return const Msg('sched.on_time', 'started on time');
    return d.isNegative
        ? Msg('sched.early', 'started ${_fmt(-d)} early', {'by': _fmt(-d)})
        : Msg('sched.late', 'started ${_fmt(d)} late', {'by': _fmt(d)});
  }

  /// "0.4 s", "12 s", "3 min 12 s", "2 h 05 min".
  static String _fmt(Duration d) {
    final neg = d.isNegative;
    final a = neg ? -d : d;
    final String s;
    if (a < const Duration(seconds: 10)) {
      s = '${(a.inMilliseconds / 1000).toStringAsFixed(1)} s';
    } else if (a < const Duration(minutes: 1)) {
      s = '${a.inSeconds} s';
    } else if (a < const Duration(hours: 1)) {
      s = '${a.inMinutes} min ${a.inSeconds % 60} s';
    } else {
      s = '${a.inHours} h ${(a.inMinutes % 60).toString().padLeft(2, '0')} min';
    }
    return neg ? '-$s' : s;
  }

  Future<void> dispose() async {
    _timer?.cancel();
    _timer = null;
    await _sub.cancel();
    await _views.close();
    await _notes.close();
  }
}
