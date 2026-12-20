// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:async';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

/// The engine as the scheduler sees it: arm and go are recorded; the test moves the state.
class FakeHost implements ScheduleHost {
  FakeHost(this.show);

  Show show;
  final _events = StreamController<ShowEvent>.broadcast(sync: true);
  final armed = <int>[];
  final goes = <bool>[];
  int? armedIndex;
  int? loadedIndex;
  bool playing = false;
  bool startedLoaded = false;
  String? refuseArm;
  String? refuseAutoGo;

  @override
  Stream<ShowEvent> get events => _events.stream;

  @override
  PlayerState get state => PlayerState(
        engine: const EngineStatus(EngineHealth.ready),
        show: show,
        output: loadedIndex == null ? Output.holding : Output.film,
        itemIndex: loadedIndex,
        paused: !playing,
        lead: computeLead(show.sync),
        armedIndex: armedIndex,
        started: startedLoaded,
      );

  /// 0.57.0 (K): what happens while the engine arms (Inclusia's preparation takes seconds).
  Future<void> Function()? whileArming;

  @override
  Future<void> arm(int index) async {
    if (refuseArm != null) throw EngineRefused(refuseArm!);
    await whileArming?.call();
    armed.add(index);
    armedIndex = index;
    loadedIndex = index;
    startedLoaded = false;
  }

  @override
  Future<void> go({bool auto = false}) async {
    goes.add(auto);
    if (auto && refuseAutoGo != null) throw EngineRefused(refuseAutoGo!);
    final i = armedIndex!;
    armedIndex = null;
    playing = true;
    startedLoaded = true;
    _events.add(ShowEvent(ShowEvent.started, item: i, data: {'mode': auto ? 'auto' : 'go'}));
  }

  /// The operator plays item [i] by hand.
  void operatorPlays(int i) {
    armedIndex = null;
    loadedIndex = i;
    playing = true;
    startedLoaded = true;
    _events.add(ShowEvent(ShowEvent.started, item: i, data: {'mode': 'play'}));
  }

  /// The loaded film ends (to the holding picture).
  void filmEnds() {
    loadedIndex = null;
    playing = false;
    startedLoaded = false;
  }
}

void main() {
  // Thu 1 Oct 2026, 20:00:00 in Athens (EEST).
  final t0 = DateTime.utc(2026, 10, 1, 17);
  late FakeClocks clocks;
  late FakeHost host;
  late ShowScheduler sch;
  final notes = <ShowEvent>[];

  Show show({StartMode mode = StartMode.go, ShowDate? date = const ShowDate(2026, 10, 1), int armMin = 15}) => Show(
        title: 't',
        schedule: ScheduleConfig(date: date, armMin: armMin),
        items: [
          const ShowItem(id: 'pre', film: 'pre.mkv'),
          ShowItem(id: 'opening', film: 'opening.mkv', title: 'Opening', startAt: const ClockTime(21, 0), startMode: mode),
          const ShowItem(id: 'late', film: 'late.mkv', title: 'Late show', startAt: ClockTime(0, 30)),
        ],
      );

  void setUpWith(Show s, {Map<String, DateTime> started = const {}, DateTime? at}) {
    clocks = FakeClocks(at ?? t0);
    host = FakeHost(s);
    sch = ShowScheduler(host: host, clocks: clocks);
    notes.clear();
    sch.notes.listen(notes.add);
    sch.setShow(s, started: started);
  }

  /// Moves both clocks in 250 ms ticks (no sleep).
  Future<void> run(Duration d) async {
    var left = d;
    while (left > Duration.zero) {
      final step = left < const Duration(milliseconds: 250) ? left : const Duration(milliseconds: 250);
      clocks.advance(step);
      left -= step;
      await sch.tick();
    }
  }

  TimedStart opening() => sch.view.startFor(1)!;
  List<String> noteTypes() => notes.map((n) => n.type).toList();

  tearDown(() => sch.dispose());

  test('the times are Athens times on the show day; 00:30 is the next morning', () async {
    setUpWith(show());
    await sch.tick();
    expect(sch.view.starts.map((s) => s.index), [1, 2]);
    expect(opening().planned, DateTime.utc(2026, 10, 1, 18));
    expect(opening().plannedLocal.hms, '21:00:00');
    expect(sch.view.startFor(2)!.planned, DateTime.utc(2026, 10, 1, 21, 30));
    expect(opening().remaining, const Duration(hours: 1));
    expect(opening().status, StartStatus.waiting);
    expect(sch.view.dayFromFile, isTrue);
    expect(sch.view.next?.index, 1);
  });

  test('without a date in the show file: the day it is opened (before 06:00: the evening before)', () async {
    setUpWith(show(date: null), at: DateTime.utc(2026, 10, 1, 22)); // 01:00 on 2 Oct in Athens
    expect(sch.view.day, const ShowDate(2026, 10, 1));
    expect(sch.view.dayFromFile, isFalse);
    expect(sch.view.startFor(2)!.planned, DateTime.utc(2026, 10, 1, 21, 30));
  });

  test('GO mode: arms at T-15 min, not before; at T it waits for GO; the operator starts it', () async {
    setUpWith(show());
    await run(const Duration(minutes: 44, seconds: 59));
    expect(host.armed, isEmpty);
    expect(opening().status, StartStatus.waiting);
    await run(const Duration(seconds: 1));
    expect(host.armed, [1]);
    expect(opening().status, StartStatus.armed);
    expect(opening().remaining, const Duration(minutes: 15));
    await run(const Duration(minutes: 14, seconds: 59, milliseconds: 750));
    expect(opening().status, StartStatus.armed);
    await run(const Duration(milliseconds: 250));
    expect(opening().status, StartStatus.due);
    expect(host.goes, isEmpty, reason: 'GO mode never starts by itself');
    await run(const Duration(seconds: 20));
    expect(opening().remaining, const Duration(seconds: -20));
    await host.go(); // the operator's Space
    expect(opening().status, StartStatus.started);
    expect(opening().note, 'started 20 s late');
    expect(noteTypes(), [ShowEvent.timedArmed, ShowEvent.timedDue, ShowEvent.timedStarted]);
    expect(notes.last.data['late_s'], 20.0);
    expect(notes.last.data['mode'], 'go');
  });

  test('auto mode: starts by itself at the time, from the armed state', () async {
    setUpWith(show(mode: StartMode.auto), at: DateTime.utc(2026, 10, 1, 17, 50));
    await run(const Duration(minutes: 9, seconds: 59, milliseconds: 750));
    expect(host.goes, isEmpty);
    await run(const Duration(milliseconds: 250));
    expect(host.goes, [true]);
    expect(opening().status, StartStatus.started);
    expect(opening().note, 'started on time');
    expect(notes.last.data['mode'], 'auto');
  });

  test('auto mode refused by the engine (audio check): due, GO by hand, with the reason', () async {
    setUpWith(show(mode: StartMode.auto), at: DateTime.utc(2026, 10, 1, 17, 50));
    host.refuseAutoGo = 'the audio check failed: muted';
    await run(const Duration(minutes: 10));
    expect(opening().status, StartStatus.due);
    expect(opening().note, contains('muted'));
    expect(host.armedIndex, 1, reason: 'still armed: Space starts it');
  });

  test('a film still loaded at the arm time: blocked; it arms when that film ends', () async {
    setUpWith(show(), at: DateTime.utc(2026, 10, 1, 17, 40));
    host.operatorPlays(0);
    await run(const Duration(minutes: 5, seconds: 1));
    expect(opening().status, StartStatus.blocked);
    expect(opening().note, contains('another film is loaded'));
    expect(host.armed, isEmpty);
    host.filmEnds();
    await run(const Duration(seconds: 1));
    expect(opening().status, StartStatus.armed);
    expect(host.armed, [1]);
  });

  test('still blocked at the time: missed, announced, never started later', () async {
    setUpWith(show(), at: DateTime.utc(2026, 10, 1, 17, 50));
    host.operatorPlays(0);
    await run(const Duration(minutes: 10));
    expect(opening().status, StartStatus.missed);
    expect(sch.view.alerts.single.missed, isTrue);
    expect(sch.view.alerts.single.reason, contains('another film was still loaded'));
    host.filmEnds();
    await run(const Duration(minutes: 5));
    expect(host.armed, isEmpty);
    expect(host.goes, isEmpty);
    sch.acknowledge();
    expect(sch.view.alerts, isEmpty);
    expect(opening().status, StartStatus.missed);
  });

  group('sleep and clock jumps', () {
    test('the wall clock jumps 5 min while armed: disarmed, announced, never fired', () async {
      setUpWith(show(mode: StartMode.auto), at: DateTime.utc(2026, 10, 1, 17, 50));
      await run(const Duration(seconds: 1));
      expect(opening().status, StartStatus.armed);
      clocks.jumpWall(const Duration(minutes: 5)); // still before T
      await sch.tick();
      expect(opening().status, StartStatus.disarmed);
      expect(opening().note, contains('clock moved'));
      expect(sch.view.alerts.single.missed, isFalse);
      expect(noteTypes(), contains(ShowEvent.clockJump));
      await run(const Duration(minutes: 6));
      expect(host.goes, isEmpty, reason: 'a disarmed start never fires');
      expect(opening().status, StartStatus.due, reason: 'the film is still loaded: GO by hand');
    });

    test('a sleep across the time (monotonic clock stopped): missed, announced, nothing started', () async {
      setUpWith(show(mode: StartMode.auto), at: DateTime.utc(2026, 10, 1, 17, 50));
      await run(const Duration(seconds: 1));
      clocks.jumpWall(const Duration(minutes: 30));
      await sch.tick();
      expect(opening().status, StartStatus.missed);
      expect(sch.view.alerts.single.missed, isTrue);
      expect(sch.view.alerts.single.reason, contains('slept'));
      expect(host.goes, isEmpty);
    });

    test('a sleep across the time (monotonic clock ran on): missed, nothing started', () async {
      setUpWith(show(mode: StartMode.auto), at: DateTime.utc(2026, 10, 1, 17, 50));
      await run(const Duration(seconds: 1));
      clocks.advance(const Duration(minutes: 20)); // no tick in between
      await sch.tick();
      expect(opening().status, StartStatus.missed);
      expect(sch.view.alerts.single.reason, contains('did not run'));
      expect(host.goes, isEmpty);
    });

    test('a waiting start whose time passed during the sleep is missed with that reason', () async {
      setUpWith(show(), at: DateTime.utc(2026, 10, 1, 17, 30));
      await sch.tick();
      clocks.jumpWall(const Duration(hours: 1));
      await sch.tick();
      expect(opening().status, StartStatus.missed);
      expect(sch.view.alerts.single.reason, contains('clock moved'));
    });

    test('small corrections of the wall clock (under 2 s) change nothing', () async {
      setUpWith(show(mode: StartMode.auto), at: DateTime.utc(2026, 10, 1, 17, 59));
      await run(const Duration(seconds: 1));
      clocks.jumpWall(const Duration(milliseconds: 1500));
      await run(const Duration(seconds: 1));
      expect(opening().status, StartStatus.armed);
      expect(noteTypes(), isNot(contains(ShowEvent.clockJump)));
      await run(const Duration(seconds: 58));
      expect(host.goes, [true]);
    });
  });

  // 0.57.0 (K, Sunday 2026-11-22): the player stalled 5-13 s at the due time or while arming, and every auto start of the
  // day was disarmed as if the laptop had slept
  group('K: a stall under 60 s is not a sleep', () {
    Future<void> stallOverTheTime(Duration stall) async {
      setUpWith(show(mode: StartMode.auto), at: DateTime.utc(2026, 10, 1, 17, 50));
      await run(const Duration(minutes: 9, seconds: 58)); // armed, 2 s before 21:00
      expect(opening().status, StartStatus.armed);
      clocks.advance(stall); // no tick: the app did not run
      await sch.tick();
    }

    for (final s in [5, 13]) {
      test('a $s s stall over the due time: the auto start fires at once, late, never disarmed or missed', () async {
        await stallOverTheTime(Duration(seconds: s));
        expect(host.goes, [true]);
        expect(opening().status, StartStatus.started);
        expect(opening().note, s - 2 < 10 ? 'started ${s - 2}.0 s late' : 'started ${s - 2} s late');
        final started = notes.lastWhere((n) => n.type == ShowEvent.timedStarted);
        expect(started.data['late_s'], (s - 2).toDouble());
        expect(started.data['mode'], 'auto');
        expect(noteTypes(), isNot(contains(ShowEvent.clockJump)));
        expect(noteTypes(), isNot(contains(ShowEvent.timedDisarmed)));
        expect(sch.view.alerts, isEmpty);
      });
    }

    test('a 90 s stall over the due time: a sleep as before: disarmed and missed, announced, nothing started', () async {
      await stallOverTheTime(const Duration(seconds: 90));
      expect(host.goes, isEmpty);
      expect(opening().status, StartStatus.missed);
      expect(noteTypes(), containsAllInOrder([ShowEvent.clockJump, ShowEvent.timedDisarmed, ShowEvent.timedMissed]));
      expect(sch.view.alerts.single.reason, contains('did not run'));
    });

    test('the scheduler waiting for its own arm (ticks still come, 70 s) is not a stall: armed, then fires on time', () async {
      setUpWith(show(mode: StartMode.auto), at: DateTime.utc(2026, 10, 1, 17, 44, 59));
      host.whileArming = () async {
        for (var i = 0; i < 280; i++) {
          clocks.advance(const Duration(milliseconds: 250));
          await sch.tick(); // the timer's ticks while the first one waits
        }
      };
      await run(const Duration(seconds: 1)); // T-15 min: arming starts and waits 70 s
      expect(host.armed, [1]);
      await run(const Duration(seconds: 1));
      expect(opening().status, StartStatus.armed);
      expect(noteTypes(), isNot(contains(ShowEvent.clockJump)));
      host.whileArming = null;
      await run(const Duration(minutes: 14));
      expect(host.goes, [true]);
      expect(opening().note, 'started on time');
    });

    test('a sleep (wall jump) while it waits for its arm is still seen by the next tick: disarmed', () async {
      setUpWith(show(mode: StartMode.auto), at: DateTime.utc(2026, 10, 1, 17, 44, 59));
      host.whileArming = () async {
        clocks.jumpWall(const Duration(minutes: 5));
        await sch.tick();
      };
      await run(const Duration(seconds: 1));
      await run(const Duration(milliseconds: 250));
      expect(noteTypes(), contains(ShowEvent.clockJump));
      expect(opening().status, StartStatus.disarmed);
    });
  });

  test('opened after the time: missed and announced; a time long gone is only marked', () async {
    setUpWith(show(), at: DateTime.utc(2026, 10, 1, 18, 10));
    await sch.tick();
    expect(opening().status, StartStatus.missed);
    expect(opening().note, contains('opened after its time'));
    expect(sch.view.alerts, hasLength(1));
    await sch.dispose();
    setUpWith(show(), at: DateTime.utc(2026, 10, 1, 19, 30));
    await sch.tick();
    expect(opening().status, StartStatus.missed);
    expect(sch.view.alerts, isEmpty);
  });

  test('started earlier today (from the show log): started, not missed', () async {
    setUpWith(show(), at: DateTime.utc(2026, 10, 1, 18, 30), started: {'opening': DateTime.utc(2026, 10, 1, 18, 0, 3)});
    await sch.tick();
    expect(opening().status, StartStatus.started);
    expect(opening().note, 'started 3.0 s late');
    expect(sch.view.alerts, isEmpty);
  });

  test('A disarms: at the time it waits for GO, never fires; A again arms it', () async {
    setUpWith(show(mode: StartMode.auto), at: DateTime.utc(2026, 10, 1, 17, 50));
    await run(const Duration(seconds: 1));
    sch.toggleArm();
    expect(opening().status, StartStatus.disarmed);
    expect(opening().note, contains('operator'));
    sch.toggleArm();
    expect(opening().status, StartStatus.armed);
    sch.toggleArm();
    await run(const Duration(minutes: 10));
    expect(host.goes, isEmpty);
    expect(opening().status, StartStatus.due);
    expect(() => sch.toggleArm(), throwsA(isA<EngineRefused>()));
  });

  test('A on a waiting start: it never arms; at the time it is missed without an alert', () async {
    setUpWith(show(), at: DateTime.utc(2026, 10, 1, 17, 30));
    await sch.tick();
    sch.toggleArm();
    await run(const Duration(minutes: 31));
    expect(host.armed, isEmpty);
    expect(opening().status, StartStatus.missed);
    expect(sch.view.alerts, isEmpty);
  });

  test('the operator loads something else while armed: disarmed', () async {
    setUpWith(show(), at: DateTime.utc(2026, 10, 1, 17, 50));
    await run(const Duration(seconds: 1));
    host.armedIndex = null;
    host.loadedIndex = 0;
    await run(const Duration(seconds: 1));
    expect(opening().status, StartStatus.disarmed);
    expect(opening().note, contains('something else'));
  });

  test('the operator plays the timed item by hand before its time: started early', () async {
    setUpWith(show(), at: DateTime.utc(2026, 10, 1, 17, 50));
    await run(const Duration(seconds: 1));
    host.operatorPlays(1);
    expect(opening().status, StartStatus.started);
    expect(opening().note, contains('early'));
  });

  test('a failed arm is shown and tried again every 30 s; missed at the time with the reason', () async {
    setUpWith(show(), at: DateTime.utc(2026, 10, 1, 17, 59));
    host.refuseArm = 'Film not found: opening.mkv';
    await run(const Duration(seconds: 1));
    expect(opening().status, StartStatus.failed);
    expect(opening().note, contains('not found'));
    await run(const Duration(seconds: 20));
    expect(noteTypes().where((t) => t == ShowEvent.timedArmFailed), hasLength(1));
    host.refuseArm = null;
    await run(const Duration(seconds: 15));
    expect(opening().status, StartStatus.armed);
  });

  test('mpv kept the film armed while the app restarted: disarmed until the operator arms it', () async {
    setUpWith(show(mode: StartMode.auto), at: DateTime.utc(2026, 10, 1, 17, 55));
    host.armedIndex = 1;
    host.loadedIndex = 1;
    await sch.tick();
    expect(opening().status, StartStatus.disarmed);
    expect(opening().note, contains('restarted'));
    sch.toggleArm();
    expect(opening().status, StartStatus.armed);
    await run(const Duration(minutes: 5));
    expect(host.goes, [true]);
  });

  test('the October night: a 03:30 start is the first of the two, with a note', () async {
    final s = Show(
      schedule: const ScheduleConfig(date: ShowDate(2026, 10, 24)),
      items: const [ShowItem(id: 'night', film: 'n.mkv', startAt: ClockTime(3, 30))],
    );
    setUpWith(s, at: DateTime.utc(2026, 10, 24, 12));
    expect(sch.view.starts.single.planned, DateTime.utc(2026, 10, 25, 0, 30));
    expect(sch.view.starts.single.timeNote, contains('happens twice'));
  });

  group('edits of the playlist (P3b)', () {
    /// [s] with the opening's start at [at] (and [mode]).
    Show withOpening(Show s, ClockTime? at, {StartMode mode = StartMode.go}) => s.withItem(
        1, ShowItem(id: 'opening', film: 'opening.mkv', title: 'Opening', startAt: at, startMode: mode));

    /// The engine took the edit (the armed film renumbered to [armed]), then the scheduler.
    Future<void> edit(Show s, {int? armed}) async {
      host.show = s;
      host.armedIndex = armed;
      if (armed != null) host.loadedIndex = armed;
      sch.updateShow(s);
      await Future<void>.delayed(Duration.zero); // the tick it starts
    }

    test('a move keeps the armed start armed under its new number; nothing is planned again', () async {
      setUpWith(show());
      await run(const Duration(minutes: 45));
      expect(opening().status, StartStatus.armed);
      final s = show();
      await edit(s.copyWith(items: [s.items[1], s.items[0], s.items[2]]), armed: 0);
      expect(sch.view.startFor(0)!.status, StartStatus.armed);
      expect(sch.view.startFor(0)!.id, 'opening');
      expect(sch.view.startFor(2)!.id, 'late');
      expect(noteTypes(), isNot(contains(ShowEvent.timedReplanned)));
      await run(const Duration(minutes: 15));
      expect(sch.view.startFor(0)!.status, StartStatus.due);
    });

    test('a new time ahead: planned anew and armed when its arm time has come', () async {
      setUpWith(show());
      await sch.tick();
      await edit(withOpening(show(), const ClockTime(20, 10)));
      await sch.tick();
      expect(opening().planned, DateTime.utc(2026, 10, 1, 17, 10));
      expect(host.armed, [1], reason: '10 min ahead, inside the 15 min');
      expect(opening().status, StartStatus.armed);
      expect(noteTypes(), containsAllInOrder([ShowEvent.timedReplanned, ShowEvent.timedArmed]));
      expect(notes.firstWhere((n) => n.type == ShowEvent.timedReplanned).data['was'], '2026-10-01T18:00:00.000Z');
    });

    test('an armed film moved later stays armed and counts down to its new time', () async {
      setUpWith(show(mode: StartMode.auto));
      await run(const Duration(minutes: 50)); // 20:50, armed
      await edit(withOpening(show(), const ClockTime(21, 30), mode: StartMode.auto), armed: 1);
      expect(opening().status, StartStatus.armed);
      await run(const Duration(minutes: 30)); // 21:20
      expect(host.goes, isEmpty, reason: 'not at the old time');
      await run(const Duration(minutes: 10, milliseconds: 250));
      expect(host.goes, [true]);
    });

    test('a new time already past: missed at once, never fired, no big message', () async {
      setUpWith(show(mode: StartMode.auto));
      await run(const Duration(minutes: 50)); // 20:50, armed
      await edit(withOpening(show(), const ClockTime(20, 40), mode: StartMode.auto), armed: 1);
      expect(opening().status, StartStatus.missed);
      expect(opening().note, contains('had already passed'));
      expect(sch.view.alerts, isEmpty);
      await run(const Duration(minutes: 20));
      expect(host.goes, isEmpty);
    });

    test('a started film stays started when its time is changed afterwards', () async {
      setUpWith(show());
      await run(const Duration(minutes: 45));
      host.operatorPlays(1);
      expect(opening().status, StartStatus.started);
      await edit(withOpening(show(), const ClockTime(21, 15)));
      expect(opening().status, StartStatus.started);
      expect(opening().planned, DateTime.utc(2026, 10, 1, 18, 15));
    });

    test('a start of a removed item goes, with its alert; a new start is planned; the day can change', () async {
      setUpWith(show(), at: DateTime.utc(2026, 10, 1, 18, 10)); // opened at 21:10: the opening is missed
      await sch.tick();
      expect(sch.view.alerts.single.index, 1);
      final s = show();
      await edit(s.copyWith(items: [
        const ShowItem(id: 'pre', film: 'pre.mkv', startAt: ClockTime(23, 0)),
        s.items[2],
      ]));
      expect(sch.view.alerts, isEmpty);
      expect(sch.view.starts.map((t) => t.id), ['pre', 'late']);
      expect(sch.view.startFor(0)!.status, StartStatus.waiting);
      final next = host.show;
      await edit(Show(schedule: const ScheduleConfig(date: ShowDate(2026, 10, 2)), items: next.items));
      expect(sch.view.day, const ShowDate(2026, 10, 2));
      expect(sch.view.startFor(0)!.planned, DateTime.utc(2026, 10, 2, 20));
    });

    test('a missed start that only moved keeps its message, under its new number', () async {
      setUpWith(show(), at: DateTime.utc(2026, 10, 1, 18, 10));
      await sch.tick();
      final s = show();
      await edit(s.copyWith(items: [s.items[1], s.items[0], s.items[2]]));
      expect(sch.view.alerts.single.index, 0);
      expect(sch.view.alerts.single.title, 'Opening');
    });
  });

  test('the clock check is part of the view', () async {
    setUpWith(show());
    sch.setClock(ClockStatus(error: 'gr.pool.ntp.org: no answer within 2 s', checkedAt: t0));
    expect(sch.view.clock!.warn, isTrue);
  });

  test('0.56.4 (D4, F29): "by itself" held by the sound check, then GO: logged once as started, with why; never missed', () async {
    setUpWith(show(mode: StartMode.auto));
    host.refuseAutoGo = "the audio check failed: Inclusia's USB sound card was not found";
    await run(const Duration(hours: 1));
    expect(opening().status, StartStatus.due);
    expect(opening().why?.code, 'sched.auto_refused');
    // the operator presses GO: the film leaves its armed state at once, mpv's started line comes a moment later (17:44:15)
    host.armedIndex = null;
    host.playing = true;
    await sch.tick();
    expect(noteTypes(), isNot(contains(ShowEvent.timedMissed)), reason: 'its own film is on the projector: not "the operator loaded something else"');
    host.startedLoaded = true;
    host._events.add(const ShowEvent(ShowEvent.started, item: 1, data: {'mode': 'go'}));
    await run(const Duration(seconds: 1));
    expect(noteTypes().where((n) => n == ShowEvent.timedStarted), hasLength(1));
    expect(noteTypes(), isNot(contains(ShowEvent.timedMissed)));
    final started = notes.singleWhere((n) => n.type == ShowEvent.timedStarted);
    expect(started.data['held_by'], contains('the audio check failed'));
    expect(started.data['mode'], 'go');
    expect(opening().status, StartStatus.started);
  });

  test('0.56.4 (D4): a due start whose film was replaced by another one is still missed', () async {
    setUpWith(show(mode: StartMode.auto));
    host.refuseAutoGo = 'the audio check failed: muted';
    await run(const Duration(hours: 1));
    expect(opening().status, StartStatus.due);
    host.operatorPlays(2);
    await run(const Duration(seconds: 1));
    expect(noteTypes(), contains(ShowEvent.timedMissed));
  });
}
