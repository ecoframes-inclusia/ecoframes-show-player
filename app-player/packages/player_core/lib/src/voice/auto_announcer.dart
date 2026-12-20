// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The automatic announcements (0.21.0, P11j; the design notes of the player "Version 0.21.0 (P11j)"), when
/// the show file turns them on (`announcements`, each kind off by default):
///
/// - **before a timed start** (waiting or armed): pre_start_5min 5 minutes before, pre_start_2min 2
///   minutes before, pre_start_now ending about 10 s before the start (the film is armed again after
///   it in time for its start);
/// - **in an intermission**: int_start as it begins (with the time left when it is 15, 10 or 5
///   minutes), then int_15min, int_10min, int_5min as the time left reaches them, int_2min_return at
///   2 minutes, int_resume just before the next film is armed behind the slide (15 s before the end);
///   the time lines again when the operator moves the end;
/// - **after the last film** of the playlist ends: end_thanks then end_belongings (it waits while the
///   last frame is held: never over a film).
///
/// Each plays once; one that comes too late (the app started after its moment, a film played then) is
/// left out with a line in the show log. Pure Dart: the app calls [tick] once a second.
library;

import '../engine/player_state.dart';
import '../engine/show_engine.dart' show EngineRefused;
import '../engine/show_event.dart';
import '../engine/intermission.dart' show IntermissionView;
import '../schedule/scheduler.dart';
import '../show/show.dart';

/// What the automatic announcements need from the app.
abstract interface class AutoAnnounceHost {
  PlayerState get state;
  ScheduleView get schedule;

  /// Plays [lines] for the automatic [slot]; throws [EngineRefused] when it may not play now.
  Future<void> announce(String slot, List<String> lines);

  /// How long [lines] would last (s).
  double estimateS(List<String> lines);

  /// A line for the show log (`announce_auto`: slot, played or skipped and why).
  void note(Map<String, Object?> data);
}

class AutoAnnouncer {
  AutoAnnouncer(this.host, {DateTime Function()? clock}) : _now = clock ?? (() => DateTime.now().toUtc());

  final AutoAnnounceHost host;
  final DateTime Function() _now;
  final _done = <String>{};
  bool _busy = false;

  /// The last film ended: its announcement waits until [_endAt] (a few seconds, the end action first).
  String? _endKey;
  DateTime? _endAt;

  /// How long after the last film's end its announcement waits, and how long it may wait for the
  /// projector to be free (a last frame held).
  static const endDelay = Duration(seconds: 3);
  static const endPatience = Duration(minutes: 10);

  /// The show's playlist changed or another show opened: what was done stays done (by its keys).
  void onEvent(ShowEvent e, Show show) {
    if (e.type != ShowEvent.ended || e.item == null) return;
    final last = show.items.lastIndexWhere((i) => !i.isIntermission);
    if (e.item != last) return;
    final now = _now();
    _endKey = 'end:${show.items[last].id}:${now.millisecondsSinceEpoch ~/ 60000}';
    _endAt = now.add(endDelay);
  }

  /// Looks at the clock, the timed starts and the intermission; plays at most one announcement.
  Future<void> tick(AnnouncementsConfig c) async {
    if (_busy || !c.any) return;
    _busy = true;
    try {
      final next = _due(c);
      if (next == null) return;
      if (host.state.announcement != null) return; // one plays: this one waits for its end (its window permitting)
      _done.add(next.key);
      for (final k in next.alsoDone) {
        _done.add(k);
      }
      try {
        await host.announce(next.slot, next.lines);
        host.note({'slot': next.slot, 'lines': next.lines, 'played': true});
        if (next.key == _endKey) _endKey = null;
      } on EngineRefused catch (r) {
        if (next.key == _endKey && _endAt != null && _now().difference(_endAt!) < endPatience) {
          // The last frame held: try again until the projector is free.
          _done.remove(next.key);
          return;
        }
        host.note({'slot': next.slot, 'lines': next.lines, 'played': false, 'reason': r.reason, 'msg': r.msg});
      } catch (e) {
        host.note({'slot': next.slot, 'lines': next.lines, 'played': false, 'reason': '$e'});
      }
    } finally {
      _busy = false;
    }
  }

  ({String key, String slot, List<String> lines, List<String> alsoDone})? _due(AnnouncementsConfig c) {
    final now = _now();
    if (c.end && _endKey != null && _endAt != null && !now.isBefore(_endAt!) && !_done.contains(_endKey)) {
      if (now.difference(_endAt!) > endPatience) {
        _skip(_endKey!, 'end', 'the projector was not free for ${endPatience.inMinutes} minutes after the last film');
        _endKey = null;
      } else {
        return (key: _endKey!, slot: 'end', lines: const ['end_thanks', 'end_belongings'], alsoDone: const []);
      }
    }
    final it = host.state.intermission;
    if (c.intermission && it != null) {
      final d = _intermissionDue(it, now);
      if (d != null) return d;
    }
    if (c.beforeStart) {
      for (final t in host.schedule.starts) {
        if (t.status != StartStatus.waiting && t.status != StartStatus.armed) continue;
        final r = t.planned.difference(now);
        final base = '${t.id}@${t.planned.millisecondsSinceEpoch}';
        for (final (slot, at) in const [('pre_start_5min', 300), ('pre_start_2min', 120)]) {
          final key = '$base:$slot';
          if (_done.contains(key)) continue;
          if (r <= Duration(seconds: at) && r > Duration(seconds: at - 30)) {
            return (key: key, slot: slot, lines: [slot], alsoDone: const []);
          }
          if (r <= Duration(seconds: at - 30)) _skip(key, slot, 'its moment had passed (${_s(r)} before the start)');
        }
        final key = '$base:pre_start_now';
        if (_done.contains(key)) continue;
        final l = host.estimateS(const ['pre_start_now']);
        if (r <= _d(l + 12) && r > _d(l + 3)) return (key: key, slot: 'pre_start_now', lines: const ['pre_start_now'], alsoDone: const []);
        if (r <= _d(l + 3)) _skip(key, 'pre_start_now', 'its moment had passed (${_s(r)} before the start)');
      }
    }
    return null;
  }

  ({String key, String slot, List<String> lines, List<String> alsoDone})? _intermissionDue(IntermissionView v, DateTime now) {
    final base = 'int:${v.startedUtc.millisecondsSinceEpoch}';
    final ends = v.endsUtc.millisecondsSinceEpoch;
    final r = v.endsUtc.difference(now);
    final elapsed = now.difference(v.startedUtc);
    String timeKey(int m) => '$base:$m:$ends';
    // At its start: "We will now have a short intermission", with the time left when it is a round one.
    final startKey = '$base:start';
    if (!_done.contains(startKey)) {
      if (elapsed < const Duration(seconds: 30)) {
        final lines = ['int_start'];
        final also = <String>[];
        for (final m in const [15, 10, 5]) {
          if ((r - Duration(minutes: m)).abs() <= const Duration(seconds: 40)) {
            lines.add('int_${m}min');
            also.add(timeKey(m));
            break;
          }
        }
        return (key: startKey, slot: 'int_start', lines: lines, alsoDone: also);
      }
      _skip(startKey, 'int_start', 'the intermission had begun ${_s(elapsed)} before');
    }
    for (final m in const [15, 10, 5]) {
      final key = timeKey(m);
      if (_done.contains(key)) continue;
      final at = Duration(minutes: m);
      // (only a time well inside the intermission: a 15-minute one says 15 at its start)
      if (r <= at && r > at - const Duration(seconds: 30) && elapsed > const Duration(seconds: 30)) {
        return (key: key, slot: 'int_${m}min', lines: ['int_${m}min'], alsoDone: const []);
      }
      if (r <= at - const Duration(seconds: 30)) _done.add(key);
    }
    final two = timeKey(2);
    if (!_done.contains(two)) {
      if (r <= const Duration(minutes: 2) && r > const Duration(seconds: 90)) {
        return (key: two, slot: 'int_2min_return', lines: const ['int_2min_return'], alsoDone: const []);
      }
      if (r <= const Duration(seconds: 90)) _done.add(two);
    }
    final resume = '$base:resume:$ends';
    if (v.nextIndex != null && !_done.contains(resume)) {
      final l = host.estimateS(const ['int_resume']);
      final at = IntermissionView.prepareBefore + _d(l + 2);
      if (r <= at && r > IntermissionView.prepareBefore) {
        return (key: resume, slot: 'int_resume', lines: const ['int_resume'], alsoDone: const []);
      }
      if (r <= IntermissionView.prepareBefore) _skip(resume, 'int_resume', 'the next film was being armed');
    }
    return null;
  }

  void _skip(String key, String slot, String why) {
    if (!_done.add(key)) return;
    host.note({'slot': slot, 'played': false, 'reason': why});
  }

  static Duration _d(double s) => Duration(milliseconds: (s * 1000).round());
  static String _s(Duration d) => '${d.inSeconds} s';
}
