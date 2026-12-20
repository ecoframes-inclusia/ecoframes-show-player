// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.0 (F, our 11-22 request): he rehearsed the first half of the day's films with Next; afterwards Next and
/// Now playing's next pointed after his last rehearsed film, also after a restart of the PC. The cause over a restart:
/// the show log's `started` lines of the rehearsal ([ShowLog.startedIds]) marked those timed starts started, so the
/// scheduler armed the first start after them. Reset after rehearsal ([ShowEngine.resetAfterRehearsal],
/// [ShowEvent.rehearsalReset]) forgets the last played item and plans the timed starts again, and the log keeps it for a
/// restart. Next's normal meaning (the item after the last one played) is unchanged.
library;

import 'dart:async';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_mpv.dart';

/// The engine as the scheduler sees it (as in scheduler_test.dart), with the engine's reset event.
class _Host implements ScheduleHost {
  _Host(this.show);

  final Show show;
  final _events = StreamController<ShowEvent>.broadcast(sync: true);
  final armed = <int>[];
  int? armedIndex;
  int? loadedIndex;

  @override
  Stream<ShowEvent> get events => _events.stream;

  @override
  PlayerState get state => PlayerState(
        engine: const EngineStatus(EngineHealth.ready),
        show: show,
        output: loadedIndex == null ? Output.holding : Output.film,
        itemIndex: loadedIndex,
        lead: computeLead(show.sync),
        armedIndex: armedIndex,
      );

  @override
  Future<void> arm(int index) async {
    armed.add(index);
    armedIndex = index;
    loadedIndex = index;
  }

  @override
  Future<void> go({bool auto = false}) async {}

  /// The operator plays item [i] by hand (Next in the rehearsal), then it ends.
  void rehearses(int i) {
    _events.add(ShowEvent(ShowEvent.started, item: i, data: const {'mode': 'next'}));
    loadedIndex = null;
  }

  void reset() => _events.add(const ShowEvent(ShowEvent.rehearsalReset, data: {'last_played': 2}));
}

void main() {
  // Sun 22 Nov 2026, 11:00:00 in Athens (EET, UTC+2).
  final t0 = DateTime.utc(2026, 11, 22, 9);
  Show show() => const Show(
        title: 'day',
        schedule: ScheduleConfig(date: ShowDate(2026, 11, 22), armMin: 15),
        items: [
          ShowItem(id: 'early', film: 'early.mkv', title: 'Early', startAt: ClockTime(10, 30)),
          ShowItem(id: 'noon', film: 'noon.mkv', title: 'Noon', startAt: ClockTime(12, 0)),
          ShowItem(id: 'half', film: 'half.mkv', title: 'Half past one', startAt: ClockTime(13, 30)),
        ],
      );

  group('the scheduler', () {
    late FakeClocks clocks;
    late _Host host;
    late ShowScheduler sch;

    setUp(() {
      clocks = FakeClocks(t0);
      host = _Host(show());
      sch = ShowScheduler(host: host, clocks: clocks);
      sch.setShow(show());
    });
    tearDown(() => sch.dispose());

    Future<void> run(Duration d) async {
      var left = d;
      while (left > Duration.zero) {
        final step = left < const Duration(seconds: 1) ? left : const Duration(seconds: 1);
        clocks.advance(step);
        left -= step;
        await sch.tick();
      }
    }

    test('the rehearsal marks the starts started; the reset plans them again: ahead waits and arms, passed is missed quietly',
        () async {
      await sch.tick();
      expect(sch.view.startFor(0)!.status, StartStatus.missed, reason: '10:30 had passed when the show was opened');
      host
        ..rehearses(1)
        ..rehearses(2);
      expect(sch.view.startFor(1)!.status, StartStatus.started);
      expect(sch.view.startFor(2)!.status, StartStatus.started);
      expect(sch.view.next, isNull, reason: 'what we saw: nothing ahead after the rehearsed films');
      host.reset();
      await sch.tick();
      expect([for (final s in sch.view.starts) s.status], [StartStatus.missed, StartStatus.waiting, StartStatus.waiting]);
      expect(sch.view.startFor(0)!.noteMsg?.args['why'], isA<Msg>().having((m) => m.code, 'code', 'sched.past_at_reset'));
      expect(sch.view.next?.index, 1);
      expect(sch.view.alerts, isEmpty);
      // 11:45:00: Noon is armed at its arm time (15 min), as on any day
      await run(const Duration(minutes: 45, seconds: 1));
      expect(host.armed, [1]);
      expect(sch.view.startFor(1)!.status, StartStatus.armed);
      expect(sch.view.alerts, isEmpty);
    });

    test('a restart after the reset: the starts after it count, the passed ones stay missed without an alert', () async {
      final at = t0.add(const Duration(minutes: 5));
      final lines = <Map<String, Object?>>[
        {'type': 'show_open', 'path': 'C:/day.show.json', 't': '2026-11-22T08:50:00Z'},
        {'type': 'started', 'id': 'noon', 't': '2026-11-22T08:55:00Z'},
        {'type': 'started', 'id': 'half', 't': '2026-11-22T08:58:00Z'},
        {'type': 'rehearsal_reset', 't': at.toIso8601String()},
        // the PC restarted: the show opened again
        {'type': 'app_start', 't': '2026-11-22T09:10:00Z'},
        {'type': 'show_open', 'path': 'C:/day.show.json', 't': '2026-11-22T09:10:01Z'},
      ];
      final started = ShowLog.startedIds(lines, 'C:/day.show.json');
      expect(started, isEmpty, reason: "the rehearsal's starts end at the reset");
      expect(ShowLog.rehearsalResetAt(lines, 'C:/day.show.json'), at);
      expect(ShowLog.rehearsalResetAt(lines, 'C:/other.show.json'), isNull);
      clocks = FakeClocks(DateTime.utc(2026, 11, 22, 9, 10, 2));
      final h2 = _Host(show());
      final s2 = ShowScheduler(host: h2, clocks: clocks);
      try {
        s2.setShow(show(), started: started, resetAt: ShowLog.rehearsalResetAt(lines, 'C:/day.show.json'));
        await s2.tick();
        expect([for (final s in s2.view.starts) s.status], [StartStatus.missed, StartStatus.waiting, StartStatus.waiting]);
        expect(s2.view.next?.index, 1);
        expect(s2.view.alerts, isEmpty, reason: 'missed at the reset, not announced again');
      } finally {
        s2.dispose();
      }
    });

    test("without a reset a restart keeps the day's real starts (a crash during the show)", () {
      final lines = <Map<String, Object?>>[
        {'type': 'show_open', 'path': 'C:/day.show.json', 't': '2026-11-22T08:50:00Z'},
        {'type': 'rehearsal_reset', 't': '2026-11-22T08:51:00Z'},
        {'type': 'started', 'id': 'noon', 't': '2026-11-22T10:00:05Z'},
        {'type': 'show_open', 'path': 'C:/other.show.json', 't': '2026-11-22T10:30:00Z'},
        {'type': 'rehearsal_reset', 't': '2026-11-22T10:31:00Z'},
        {'type': 'show_open', 'path': 'C:/day.show.json', 't': '2026-11-22T11:00:00Z'},
      ];
      expect(ShowLog.startedIds(lines, 'C:/day.show.json').keys, ['noon'], reason: "another show's reset is not this one's");
      expect(ShowLog.rehearsalResetAt(lines, 'C:/day.show.json'), DateTime.utc(2026, 11, 22, 8, 51));
    });
  });

  group('the engine and the log', () {
    late Directory dir;
    final sep = Platform.pathSeparator;
    String f(String name) => '${dir.path}$sep$name';

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('rehearsal_reset_test');
      for (final n in ['film0.mkv', 'film1.mkv', 'film2.mkv']) {
        await File(f(n)).writeAsString('x');
      }
    });
    tearDown(() async => dir.delete(recursive: true));

    test('Next after the rehearsal, the reset (refused while a film is loaded), Next from the first item; logged', () async {
      final mpv = FakeMpv()..durations[f('film0.mkv')] = 600;
      final ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
      final events = <ShowEvent>[];
      final clocks = FakeClocks(t0);
      final log = ShowLog(dir: dir.path, clocks: clocks)..open(const ShowDate(2026, 11, 22));
      final rec = ShowRecorder(log);
      final s = Show(
        title: 'day',
        audio: const AudioConfig(output: AudioOutput.none, channels: 4),
        baseDir: dir.path,
        items: const [ShowItem(id: 'a', film: 'film0.mkv'), ShowItem(id: 'b', film: 'film1.mkv'), ShowItem(id: 'c', film: 'film2.mkv')],
      );
      final engine = ShowEngine(show: s, audioCheckTimeout: const Duration(milliseconds: 300));
      engine.events.listen(events.add);
      rec.attach(events: engine.events);
      rec.showOpened(s, path: f('day.show.json'), day: const ShowDate(2026, 11, 22));
      await engine.bind(ipc, reattached: false);
      await settle();
      try {
        await engine.cue(0);
        await waitFor(() => events.any((e) => e.type == ShowEvent.audioCheck));
        expect(() => engine.resetAfterRehearsal(), throwsA(isA<EngineRefused>().having((r) => r.msg.code, 'code', 'engine.reset_loaded')));
        await engine.showHolding();
        await settle();
        expect(engine.state.lastPlayed, 0);
        expect(engine.state.nextIndex, 1, reason: "Next's meaning: the item after the last one played");
        engine.resetAfterRehearsal();
        await settle();
        expect(engine.state.lastPlayed, isNull);
        expect(engine.state.nextIndex, 0);
        expect(engine.state.selected, 0);
        expect(events.where((e) => e.type == ShowEvent.rehearsalReset).single.data['last_played'], 0);
        final lines = ShowLog.read(log.path!);
        expect(lines.where((l) => l['type'] == ShowEvent.rehearsalReset), hasLength(1));
        expect(ShowLog.rehearsalResetAt(lines, f('day.show.json')), t0);
      } finally {
        rec.dispose();
        await engine.dispose();
        await ipc.close();
      }
    });
  });
}
