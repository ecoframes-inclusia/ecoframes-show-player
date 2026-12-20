// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Now playing to the kit (P9 step 3; docs/control-api.md "Now playing", ADR-0017; a
/// request of 2026-10-02: the film's name, the timecode and the remaining time on the kit's
/// touchscreen and in the admin app). The player reports what it plays with
/// `POST /api/v1/action/now_playing` about once a second, and at once on every change (another item,
/// a state change, a jump, an alarm, the next item), within the contract's rate (at most 2 reports a
/// second from one sender: never two closer than 0.5 s here). A refused report is never repeated:
/// the next one replaces it. A hub that does not take reports (`NOT_FOUND`, `NOT_SUPPORTED`) is asked
/// again once a minute. Nothing is sent while the kit is offline. `state=off` when the player quits.
///
/// 0.48.0 (P14, our 3-hour bench run: timeouts and resets): a report with no answer, a reset or
/// a `BUSY` makes the reporter wait calmly before the next one (the hub's `Retry-After` or
/// `retry_after_ms` when it is longer, else 1 s, 2 s, 4 s, at most 8 s); nothing is queued: when the
/// line is back the newest state goes, as a change (its reason kept). The film never waits for a report.
library;

import 'dart:async';

import '../captions/caption_list.dart' show captionFilmNumber;
import '../captions/film_clock.dart';
import '../engine/intermission.dart';
import '../engine/player_state.dart';
import '../schedule/scheduler.dart';
import '../time/athens.dart';
import 'kit_client.dart';

const _maxMs = 86400000;

int _ms(double? s) => s == null || s.isNaN || s < 0 ? 0 : (s * 1000).round().clamp(0, _maxMs);

/// Text the hub takes: valid UTF-8 (a lone surrogate becomes U+FFFD); the hub cuts it to its byte
/// limit on a character boundary and turns control characters into spaces.
String _text(String s) {
  final out = StringBuffer();
  final units = s.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final u = units[i];
    if (u >= 0xD800 && u <= 0xDBFF && i + 1 < units.length && units[i + 1] >= 0xDC00 && units[i + 1] <= 0xDFFF) {
      out.writeCharCode(u);
      out.writeCharCode(units[++i]);
    } else if (u >= 0xD800 && u <= 0xDFFF) {
      out.writeCharCode(0xFFFD);
    } else {
      out.writeCharCode(u);
    }
  }
  return out.toString();
}

final _idRe = RegExp(r'^[A-Za-z0-9_-]{1,40}$');

/// One report: the action's fields (control-api.md "The report").
class NowPlayingReport {
  const NowPlayingReport({
    required this.state,
    this.running = false,
    this.show = '',
    this.itemId = '',
    this.title = '',
    this.item = 0,
    this.items = 0,
    this.positionMs = 0,
    this.durationMs = 0,
    this.outMs = 0,
    this.fps = '',
    this.countdownMs = 0,
    this.nextTitle = '',
    this.nextAt = '',
    this.alarm = '',
    this.clock = '',
    this.film = 0,
    this.epoch = 0,
    this.usbPos = 0,
  });

  /// The player closes: the hub clears the report.
  static const off = NowPlayingReport(state: 'off');

  /// 0.51.0 (P17): [r] said as between films (`holding`, no film number, no position): what the hub hears while the
  /// player prepares Inclusia for the film about to start ([NowPlayingReporter.holdBetweenFilms]).
  static NowPlayingReport between(NowPlayingReport r, {required DateTime nowUtc}) => NowPlayingReport(
        state: 'holding',
        show: r.show,
        items: r.items,
        nextTitle: r.title.isNotEmpty ? r.title : r.nextTitle,
        alarm: r.alarm,
        clock: _clock(nowUtc),
      );

  /// playing, paused, stopped, holding, blackout, armed, off
  final String state;

  /// Under BLACKOUT the film plays on (its position moves).
  final bool running;
  final String show;
  final String itemId;
  final String title;
  final int item;
  final int items;
  final int positionMs;
  final int durationMs;
  final int outMs;

  /// The rate's label (`25`, `23.976`), empty = unknown.
  final String fps;
  final int countdownMs;
  final String nextTitle;
  final String nextAt;
  final String alarm;

  /// The player's clock, Athens time: `YYYY-MM-DDTHH:MM:SS.fff`.
  final String clock;

  /// 0.36.0 (P12c, ADR-0026; control-api.md "The film position"): the film's number in the cue lists
  /// ([captionFilmNumber] of its path; 0 = none), and where the sound at [positionMs] went on the hub's card:
  /// the PCM tap's epoch (0 = no tap: the hub places the report by its arrival) and USB position.
  final int film;
  final int epoch;
  final int usbPos;

  /// What the player plays now ([st]), its timed starts ([schedule]: the armed film's countdown and
  /// the next item's start time) at [nowUtc].
  ///
  /// 0.36.0 (P12c): [clock], the newest film clock reading, gives the position and its USB position when it
  /// is of this film and within a second of the engine's position (else none: never an old pair after a seek).
  factory NowPlayingReport.of(PlayerState st, {ScheduleView? schedule, required DateTime nowUtc, FilmClockSample? clock}) {
    final show = st.show;
    final film = st.output == Output.film && st.itemIndex != null;
    final armed = st.armedIndex != null;
    // P11c: an intermission is reported with the states the hub knows (control-api.md has no
    // intermission state yet: a request): `holding` with the intermission item, its elapsed and
    // planned time as the position and the length (the screens show the time left), and the film that
    // follows as the next item at the "Back at" time; in its last seconds the next film is `armed`
    // behind the slide, with the countdown to the end of the intermission.
    final inter = st.intermission;
    if (inter != null && !armed) return _intermission(st, inter, nowUtc);
    final index = armed ? st.armedIndex : (film ? st.itemIndex : null);
    final item = index == null || index >= show.items.length ? null : show.items[index];
    final String state;
    var running = false;
    var countdown = 0;
    if (armed) {
      state = 'armed';
      final start = schedule?.starts.where((s) => s.index == st.armedIndex).firstOrNull;
      countdown = inter != null
          ? inter.remaining.inMilliseconds.clamp(-_maxMs, _maxMs)
          : (start == null ? 0 : start.remaining.inMilliseconds.clamp(-_maxMs, _maxMs));
    } else if (film && st.blackout) {
      state = 'blackout';
      running = !st.paused && !st.ended;
    } else if (film) {
      state = st.paused || st.ended ? 'paused' : 'playing';
    } else {
      state = st.output == Output.holding ? 'holding' : 'stopped';
    }
    final nextIndex = st.nextIndex;
    final next = nextIndex == null || nextIndex >= show.items.length || nextIndex == index ? null : show.items[nextIndex];
    final id = item?.id ?? '';
    final t = AthensTime(nowUtc.toUtc());
    String two(int v) => v.toString().padLeft(2, '0');
    final rate = item == null ? null : (st.rate?.label ?? (item.fps == null ? null : _fpsText(item.fps!)));
    // the film's number while it plays, is paused or armed (the hub's rule: its lists never change then)
    final filmNo = item == null || item.isIntermission ? 0 : captionFilmNumber(filmKey(show.resolve(item.film)));
    var pos = item == null ? 0 : _ms(st.position);
    var epoch = 0, usbPos = 0;
    if (clock != null && item != null && state != 'armed' && (clock.positionMs - pos).abs() <= 1000) {
      pos = clock.positionMs.clamp(0, _maxMs);
      epoch = clock.epoch;
      usbPos = clock.usbPos;
    }
    return NowPlayingReport(
      state: state,
      running: running,
      show: _text(show.title),
      itemId: _idRe.hasMatch(id) ? id : id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_'),
      title: item == null ? '' : _text(item.displayTitle),
      item: item == null ? 0 : index! + 1,
      items: show.items.length.clamp(0, 999),
      positionMs: pos,
      durationMs: item == null ? 0 : _ms(st.duration),
      outMs: item == null ? 0 : _ms(st.outActive),
      fps: rate ?? '',
      countdownMs: countdown,
      nextTitle: next == null ? '' : _text(next.displayTitle),
      nextAt: next?.startAt?.toString() ?? '',
      alarm: st.alarms.isEmpty ? '' : _text(st.alarms.last.en),
      clock: '${t.year}-${two(t.month)}-${two(t.day)}T${t.hms}.${(nowUtc.millisecond).toString().padLeft(3, '0')}',
      film: filmNo,
      epoch: epoch,
      usbPos: usbPos,
    );
  }

  /// The key of a film file for its number: the path, lower case with backslashes.
  static String filmKey(String path) => path.replaceAll('/', r'\').toLowerCase();

  static String _clock(DateTime nowUtc) {
    final t = AthensTime(nowUtc.toUtc());
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)}T${t.hms}.${(nowUtc.millisecond).toString().padLeft(3, '0')}';
  }

  static NowPlayingReport _intermission(PlayerState st, IntermissionView v, DateTime nowUtc) {
    final show = st.show;
    final i = v.itemIndex;
    final item = i == null || i >= show.items.length ? null : show.items[i];
    final id = item?.id ?? '';
    final planned = v.endsUtc.difference(v.startedUtc).inMilliseconds;
    final elapsed = nowUtc.difference(v.startedUtc).inMilliseconds;
    return NowPlayingReport(
      state: 'holding',
      show: _text(show.title),
      itemId: _idRe.hasMatch(id) ? id : id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_'),
      title: item == null ? '' : _text(item.displayTitle),
      item: item == null ? 0 : i! + 1,
      items: show.items.length.clamp(0, 999),
      positionMs: item == null ? 0 : elapsed.clamp(0, _maxMs),
      durationMs: item == null ? 0 : planned.clamp(0, _maxMs),
      nextTitle: v.nextTitle == null ? '' : _text(v.nextTitle!),
      nextAt: v.nextTitle == null ? '' : v.backAt,
      alarm: st.alarms.isEmpty ? '' : _text(st.alarms.last.en),
      clock: _clock(nowUtc),
    );
  }

  static String _fpsText(double f) {
    final s = f.toStringAsFixed(3);
    return s.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  /// The form fields; a field at its default is left out (the hub applies the same default).
  Map<String, String> get fields => {
        'state': state,
        if (state == 'off') ...const {} else ...{
          if (running) 'running': '1',
          if (show.isNotEmpty) 'show': show,
          if (itemId.isNotEmpty) 'item_id': itemId.length > 40 ? itemId.substring(0, 40) : itemId,
          if (title.isNotEmpty) 'title': title,
          if (items > 0) 'item': '$item',
          if (items > 0) 'items': '$items',
          if (positionMs > 0) 'position_ms': '$positionMs',
          if (durationMs > 0) 'duration_ms': '$durationMs',
          if (outMs > 0) 'out_ms': '$outMs',
          if (fps.isNotEmpty) 'fps': fps,
          if (state == 'armed') 'countdown_ms': '$countdownMs',
          if (nextTitle.isNotEmpty) 'next_title': nextTitle,
          if (nextAt.isNotEmpty) 'next_at': nextAt,
          if (alarm.isNotEmpty) 'alarm': alarm,
          if (clock.isNotEmpty) 'clock': clock,
          if (film > 0) 'film': '$film',
          if (epoch > 0) 'epoch': '$epoch',
          if (epoch > 0) 'usb_pos': '$usbPos',
        },
      };

  /// [fields] with the report's [reason] (`tick` is the default and left out).
  Map<String, String> fieldsWith(String reason) => {...fields, if (reason != 'tick' && state != 'off') 'reason': reason};

  /// What makes a report a change (sent at once): everything but the position, the countdown and
  /// the clock, which move by themselves.
  String get changeKey =>
      [state, running, show, itemId, title, item, items, durationMs, outMs, fps, nextTitle, nextAt, alarm, film].join('\u0001');

  @override
  String toString() => 'NowPlayingReport($fields)';
}

/// Sends [current]'s report to the hub through [client] (P9 step 3). [online]: the kit answers (the
/// kit panel's poller); [pin]: the PIN the operator gave this session, when the hub needs one;
/// [log]: the show log (problems once, `off` at the end, never the once-a-second reports).
class NowPlayingReporter {
  NowPlayingReporter({
    required this.client,
    required this.current,
    required this.online,
    this.pin,
    required this.log,
    this.interval = const Duration(seconds: 1),
    this.minGap = const Duration(milliseconds: 500),
    this.retryMissing = const Duration(minutes: 1),
    this.backOffFirst = const Duration(seconds: 1),
    this.backOffMax = const Duration(seconds: 8),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final KitClient client;
  final NowPlayingReport Function() current;
  final bool Function() online;
  final String? Function()? pin;
  final void Function(String type, Map<String, Object?> data) log;
  final Duration interval;

  /// Never two reports closer than this (the contract: at most 2 a second from one sender).
  final Duration minGap;
  final Duration retryMissing;

  /// 0.48.0 (P14): the waits after a report with no answer, a reset or `BUSY` (doubled each time, at most
  /// [backOffMax]; a longer `Retry-After` wins).
  final Duration backOffFirst;
  final Duration backOffMax;
  final DateTime Function() _clock;

  /// 0.48.0 (P14): no report before this (after a failed one), and the failures in a row.
  DateTime? _backOffUntil;
  var _failures = 0;

  /// Reports that got no answer, a reset or `BUSY` (for the tests).
  var failed = 0;

  Timer? _tick;
  Timer? _soon;
  DateTime? _lastSent;
  String? _lastKey;
  NowPlayingReport? _last;

  /// A reason the player knows better than the reports show (`play_now`), for the next report.
  String? _pendingReason;

  /// 0.51.0 (P17): while set, every report says between films ([holdBetweenFilms]).
  bool _between = false;

  /// The reasons sent, newest last (for the tests).
  final reasons = <String>[];
  int? _lastPosition;
  DateTime? _lastPositionAt;
  var _sending = false;
  var _stopped = false;

  /// The hub does not take reports (until then: once a minute).
  DateTime? _missingUntil;

  /// What the last answer was (`ok`, `BUSY`, `NOT_FOUND`, ...), for the tests and the log.
  String? lastAnswer;

  /// Reports sent (for the tests).
  var sent = 0;
  final _problems = <String>{};

  void start() {
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) => _check());
    _check();
  }

  /// Something changed (the engine's new state): a report now when it is a change.
  void poke() => _check();

  /// 0.36.0 (P12c): the next report says [reason] (PLAY NOW, which the state alone does not tell) and goes now.
  void mark(String reason) {
    _pendingReason = reason;
    _lastKey = null;
    _check();
  }

  /// Why [r] goes now (control-api.md "The film position": the hub sends the timeline at once on any reason
  /// but `tick`).
  String _reasonFor(NowPlayingReport r, DateTime now) {
    final pending = _pendingReason;
    if (pending != null) return pending;
    final p = _last;
    bool plays(String s) => s == 'playing' || s == 'blackout';
    if (p == null) return r.film != 0 && r.state != 'armed' ? 'film' : 'tick';
    if (r.film != 0 && r.film != p.film && r.state != 'armed') return 'film';
    if (r.film == 0 && p.film != 0 && p.state != 'armed') return 'stop';
    if (r.film != 0 && r.film == p.film) {
      if (plays(p.state) && r.state == 'paused') return 'pause';
      if ((p.state == 'paused' || p.state == 'armed') && plays(r.state)) return 'play';
      if (r.itemId != p.itemId && plays(r.state)) return 'film';
      if (_jumped(r, now)) return 'seek';
    }
    return 'tick';
  }

  NowPlayingReport _report(DateTime now) {
    final r = current();
    return _between ? NowPlayingReport.between(r, nowUtc: now.toUtc()) : r;
  }

  /// 0.51.0 (P17, the captions kit test of 2026-10-29): the hub hears "between films" (`holding`, no film) until
  /// [releaseBetween], so it takes the plan and the caption lists of the film about to start (control-api.md: the
  /// film rule counts by the player's last report, and a cued, paused or armed film refuses them). The report goes
  /// at once (after the contract's gap) and the answer is awaited: true when the hub took it. Nothing is sent while
  /// the kit is offline or the hub takes no reports (then the hub has no film to protect either).
  Future<bool> holdBetweenFilms({Duration timeout = const Duration(seconds: 3)}) async {
    _between = true;
    _lastKey = null;
    final end = _clock().add(timeout);
    // a report on its way, or the contract's gap, first
    while ((_sending || (_lastSent != null && _clock().difference(_lastSent!) < minGap)) && _clock().isBefore(end)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    if (_stopped || !online()) return false;
    final missing = _missingUntil;
    if (missing != null && _clock().isBefore(missing)) return false;
    _backOffUntil = null;
    final now = _clock();
    await _send(_report(now), now);
    return lastAnswer == 'ok' && _last?.state == 'holding';
  }

  /// The hold of [holdBetweenFilms] ends: the player's own state goes at once.
  void releaseBetween() {
    if (!_between) return;
    _between = false;
    _lastKey = null;
    _check();
  }

  /// [holdBetweenFilms] is on.
  bool get holdingBetween => _between;

  void _check() {
    if (_stopped) return;
    final now = _clock();
    final r = _report(now);
    final changed = r.changeKey != _lastKey || _jumped(r, now);
    final due = _lastSent == null || now.difference(_lastSent!) >= interval;
    if (!changed && !due) return;
    final since = _lastSent == null ? minGap : now.difference(_lastSent!);
    if (since < minGap) {
      // within the rate: the newest state goes as soon as it may
      _soon ??= Timer(minGap - since, () {
        _soon = null;
        _check();
      });
      return;
    }
    unawaited(_send(r, now));
  }

  /// The position moved other than by the clock (a jump, a seek, a new load): a change.
  bool _jumped(NowPlayingReport r, DateTime now) {
    final p = _lastPosition, at = _lastPositionAt;
    if (p == null || at == null || r.itemId.isEmpty) return false;
    final expected = p + (r.state == 'playing' || r.running ? now.difference(at).inMilliseconds : 0);
    return (r.positionMs - expected).abs() > 2000;
  }

  Future<void> _send(NowPlayingReport r, DateTime now) async {
    if (_sending) return;
    if (!online()) return;
    final missing = _missingUntil;
    if (missing != null && now.isBefore(missing)) return;
    final backOff = _backOffUntil;
    if (backOff != null && now.isBefore(backOff)) return;
    _sending = true;
    final reason = _reasonFor(r, now);
    final pending = _pendingReason;
    _pendingReason = null;
    final before = _last;
    reasons.add(reason);
    _lastSent = now;
    _lastKey = r.changeKey;
    _last = r;
    _lastPosition = r.positionMs;
    _lastPositionAt = now;
    try {
      final a = await client.action('now_playing', r.fieldsWith(reason), pin: pin?.call(), retryBusy: false);
      sent++;
      lastAnswer = a.ok ? 'ok' : a.error;
      if (a.ok) {
        _missingUntil = null;
        _recovered();
        return;
      }
      switch (a.error) {
        case 'NOT_FOUND' || 'NOT_SUPPORTED' || 'PIN_REQUIRED' || 'PIN_WRONG' || 'PIN_NOT_SET' || 'LOCKED_OUT':
          _missingUntil = now.add(retryMissing);
          _recovered();
          _once(a.error!, {'code': a.error, 'message': a.message});
        case 'BUSY':
          // not repeated: after a calm wait the newest report replaces it
          final ms = a.body['retry_after_ms'];
          final hint = ms is int && ms > 0 ? Duration(milliseconds: ms) : null;
          _failed(a.retryAfter != null && (hint == null || a.retryAfter! > hint) ? a.retryAfter : hint, before, pending);
        default:
          _recovered();
          _once(a.error ?? 'error', {'code': a.error, 'message': a.message, if (a.body['field'] != null) 'field': a.body['field']});
      }
    } on KitException catch (e) {
      lastAnswer = e.busy ? 'BUSY' : 'no answer';
      _failed(e.retryAfter, before, pending);
    } finally {
      _sending = false;
    }
  }

  /// A report with no answer, a reset or `BUSY` (0.48.0, P14): wait (doubling, or the hub's [hint] when
  /// longer), and let the newest state go then as a change, with the reason this one had.
  void _failed(Duration? hint, NowPlayingReport? before, String? pending) {
    failed++;
    _failures++;
    var wait = backOffFirst * (1 << (_failures - 1).clamp(0, 10));
    if (wait > backOffMax) wait = backOffMax;
    if (hint != null && hint > wait) wait = hint > const Duration(minutes: 5) ? const Duration(minutes: 5) : hint;
    // from when the answer (or its absence) came: a timeout already took its time
    _backOffUntil = _clock().add(wait);
    _last = before;
    _lastKey = null;
    _pendingReason ??= pending;
    if (_failures == 1) log('now_playing_no_answer', {'answer': lastAnswer, 'wait_ms': wait.inMilliseconds});
  }

  /// An answer after failures: back to once a second.
  void _recovered() {
    if (_failures > 0) log('now_playing_back', {'failed': _failures});
    _failures = 0;
    _backOffUntil = null;
  }

  void _once(String key, Map<String, Object?> data) {
    if (_problems.add(key)) log('now_playing_refused', data);
  }

  /// Stops reporting; with [sendOff] (the player quits) tells the hub once (`state=off`), when it
  /// answers.
  Future<void> stop({bool sendOff = false}) async {
    _stopped = true;
    _tick?.cancel();
    _soon?.cancel();
    if (!sendOff || !online()) return;
    final missing = _missingUntil;
    if (missing != null && _clock().isBefore(missing)) return;
    try {
      final a = await client.action('now_playing', NowPlayingReport.off.fields, pin: pin?.call(), retryBusy: false);
      log('now_playing_off', {'answer': a.ok ? 'ok' : a.error});
    } on KitException catch (e) {
      log('now_playing_off', {'answer': 'no answer', 'error': e.reason});
    }
  }
}
