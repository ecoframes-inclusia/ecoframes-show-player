// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// P11b: the source viewer's engine on the fake mpv: its own mpv (named, below normal, never the
/// projector's arguments), a film opened at its in point, J K L with the shuttle in light mode, frame
/// steps, frame-accurate seeks with the latest drag winning, the sound only on a laptop output, an
/// earlier run's source mpv quit, a foreign one left alone, the watchdog.
library;

import 'dart:async';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_mpv.dart';

class _World implements ProcessProbe {
  final endpoints = <String, FakeMpv>{};
  final alive = <int>{};
  final launches = <List<String>>[];
  final terminated = <int>[];
  final durations = <String, double>{};
  var nextPid = 500;

  /// Called with each new fake mpv (0.42.1: a first one that does not answer).
  void Function(FakeMpv m)? onLaunch;

  Future<MpvTransport> connect(String endpoint, {Duration timeout = Duration.zero}) async {
    final sw = Stopwatch()..start();
    while (true) {
      final m = endpoints[endpoint];
      if (m != null && !m.dead) return m.connect();
      if (sw.elapsed >= timeout) throw MpvConnectException(endpoint, 'no such pipe');
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  Future<int> launch(String exe, List<String> args) async {
    launches.add(args);
    final pid = nextPid++;
    final endpoint = args.firstWhere((a) => a.startsWith('--input-ipc-server=')).substring('--input-ipc-server='.length);
    endpoints[endpoint] = FakeMpv(pid: pid, props: {'container-fps': 25.0})
      ..keyframeEvery = 2
      ..durations.addAll(durations);
    onLaunch?.call(endpoints[endpoint]!);
    alive.add(pid);
    return pid;
  }

  @override
  bool isAlive(int pid) => alive.contains(pid) && !endpoints.values.any((m) => m.pid == pid && m.dead);

  @override
  void terminate(int pid) {
    terminated.add(pid);
    alive.remove(pid);
    endpoints.removeWhere((_, m) {
      if (m.pid != pid) return false;
      unawaited(m.crash());
      return true;
    });
  }
}

void main() {
  const pipe = r'\\.\pipe\ecoframes-show-player-source-test';
  late _World w;
  late SourceEngine src;
  FakeMpv mpv() => w.endpoints[pipe]!;

  SourceEngine make(
          {Duration watchEvery = const Duration(seconds: 30),
          Duration? recoverAfter = const Duration(milliseconds: 50),
          int maxRecoveries = 3}) =>
      SourceEngine(
        mpvPath: 'mpv.exe',
        launch: () => const SourceLaunch(ipcPath: pipe, audioDevice: 'wasapi/{hp}', extraArgs: ['--vo=null']),
        connector: w.connect,
        launcher: w.launch,
        probe: w,
        connectTimeout: const Duration(seconds: 1),
        firstAnswer: const Duration(seconds: 1),
        answerTimeout: const Duration(milliseconds: 100),
        watchEvery: watchEvery,
        minShuttleStep: const Duration(milliseconds: 5),
        recoverAfter: recoverAfter,
        maxRecoveries: maxRecoveries,
      );

  setUp(() {
    w = _World();
    src = make();
  });
  tearDown(() async => src.dispose());

  Future<void> openFilm({double? inS, double? outS, double duration = 60}) async {
    // The fake's files are 10 s unless told.
    w.durations[r'D:\films\main.mkv'] = duration;
    w.endpoints[pipe]?.durations[r'D:\films\main.mkv'] = duration;
    await src.open(r'D:\films\main.mkv', itemId: 'main', title: 'Main feature', inS: inS, outS: outS);
    await waitFor(() => src.state.duration == duration && !src.state.loading);
  }

  test('its own mpv: named, below normal, shared sound on a laptop output, no projector arguments', () async {
    await openFilm(inS: 12.5, outS: 50);
    final args = w.launches.single;
    expect(args, containsAll(['--audio-exclusive=no', '--audio-device=wasapi/{hp}', '--aid=no', '--pause', '--vo=null']));
    expect(args.where((a) => a.contains('fullscreen') || a.startsWith('--screen') || a.contains('ontop')), isEmpty);
    expect(mpv().props['user-data/ecoframes/source'], '${mpv().pid}', reason: 'marked as the source viewer\'s mpv');
    final load = mpv().lastCommand('loadfile')!;
    expect(load[1], r'D:\films\main.mkv');
    expect((load[4]! as Map)['start'], '12.5', reason: 'opens at the in point');
    final s = src.state;
    expect(s.health, SourceHealth.ready);
    expect(s.open, isTrue);
    expect(s.title, 'Main feature');
    expect(s.position, 12.5);
    expect(s.inS, 12.5);
    expect(s.outS, 50);
    expect(s.rate, FrameRate.fps25);
    expect(s.speed, 0);
  });

  test('L, L again (2x), K; in light mode faster speeds are a shuttle of keyframe seeks', () async {
    await openFilm();
    await src.setSpeed(shuttleAfter(src.state.speed, forward: true));
    expect(mpv().props['pause'], false);
    expect(mpv().props['speed'], 1);
    await src.setSpeed(shuttleAfter(src.state.speed, forward: true));
    expect(mpv().props['speed'], 2, reason: 'nothing on the projector: mpv plays at 2x');
    expect(src.state.speed, 2);
    src.setLight(true);
    await waitFor(() => mpv().props['pause'] == true);
    expect(mpv().props['speed'], 1, reason: 'light: mpv paused, the shuttle seeks');
    mpv().commands.clear();
    await waitFor(() => (src.state.position) >= 2);
    final seeks = mpv().commands.where((c) => c[0] == 'seek').toList();
    expect(seeks, isNotEmpty);
    expect(seeks.every((c) => c[2] == 'absolute+keyframes'), isTrue, reason: 'faster than 1x: keyframes only');
    await src.setSpeed(0);
    final n = mpv().commands.where((c) => c[0] == 'seek').length;
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(mpv().commands.where((c) => c[0] == 'seek').length, n, reason: 'K stops the shuttle');
    expect(src.state.speed, 0);
  });

  test('J plays backwards: exact seeks at 1x, stops at the start', () async {
    await openFilm(inS: 0.4);
    await src.setSpeed(shuttleAfter(0, forward: false));
    expect(src.state.speed, -1);
    expect(mpv().props['pause'], true, reason: 'mpv never plays backwards itself (its reverse mode needs the whole GOP in memory)');
    await waitFor(() => src.state.speed == 0);
    expect(src.state.position, 0);
    final seeks = mpv().commands.where((c) => c[0] == 'seek').toList();
    expect(seeks.length, greaterThan(1));
    expect(seeks.every((c) => c[2] == 'absolute+exact'), isTrue);
    final times = [for (final c in seeks) (c[1]! as num).toDouble()];
    for (var i = 1; i < times.length; i++) {
      expect(times[i], lessThanOrEqualTo(times[i - 1]), reason: 'backwards');
    }
  });

  test('frames: one forward, one back, stopping first', () async {
    await openFilm(inS: 10);
    await src.setSpeed(1);
    await src.step(1);
    expect(mpv().props['pause'], true);
    expect(src.state.speed, 0);
    expect(mpv().lastCommand('frame-step'), isNotNull);
    await settle();
    expect(src.state.position, closeTo(10.04, 1e-9));
    await src.step(-1);
    await settle();
    expect(mpv().lastCommand('frame-back-step'), isNotNull);
    expect(src.state.position, closeTo(10.0, 1e-9));
  });

  test('seeks land on a frame\'s start; a drag seeks keyframes and the latest wins; its end is exact', () async {
    await openFilm(inS: 10);
    await src.seekBy(1);
    expect(mpv().lastCommand('seek'), ['seek', 11.0, 'absolute+exact']);
    await src.seekBy(-1.5);
    expect(mpv().lastCommand('seek'), ['seek', 9.48, 'absolute+exact'], reason: '-1.5 s = 38 frames back, to a frame start');
    await src.seekTo(33.3333);
    expect(mpv().lastCommand('seek'), ['seek', 33.32, 'absolute+exact']);
    mpv().commands.clear();
    // A fast drag: three positions while the first seek is on its way; only the first and the last go.
    mpv().slowCommands['seek'] = const Duration(milliseconds: 50);
    final a = src.seekTo(20, fast: true);
    final b = src.seekTo(25, fast: true);
    final c = src.seekTo(30, fast: true);
    await Future.wait([a, b, c]);
    await waitFor(() => mpv().commands.where((c) => c[0] == 'seek').length == 2);
    expect([for (final c in mpv().commands.where((c) => c[0] == 'seek')) c[1]], [20.0, 30.0]);
    expect(mpv().lastCommand('seek')![2], 'absolute+keyframes');
    await src.seekTo(31.3);
    expect(mpv().lastCommand('seek'), ['seek', 31.28, 'absolute+exact'], reason: 'released: the exact frame');
    expect(src.state.position, 31.28);
    await src.seekTo(1000);
    expect(mpv().lastCommand('seek')![1], 59.96, reason: 'never past the last frame');
  });

  test('the sound: on the laptop output, or a note when there is none', () async {
    await openFilm();
    src.setSoundDevice(null);
    await src.setSound(true);
    expect(src.state.soundOn, isFalse);
    expect(src.state.note!.code, 'source.no_sound');
    src.setSoundDevice('Headphones (Realtek(R) Audio)');
    await src.setSound(true);
    expect(src.state.soundOn, isTrue);
    expect(mpv().props['aid'], 'auto');
    await src.setSound(false);
    expect(mpv().props['aid'], 'no');
  });

  test('a source mpv of an earlier run is quit first; a foreign mpv on the pipe is left alone', () async {
    final old = FakeMpv(pid: 77, props: {'user-data/ecoframes/source': '77'});
    w.endpoints[pipe] = old;
    w.alive.add(77);
    final f = src.open(r'D:\films\a.mkv', itemId: 'a', title: 'A');
    await waitFor(() => old.dead);
    expect(old.lastCommand('quit'), isNotNull);
    await f;
    expect(w.launches, hasLength(1));
    await src.dispose();

    w = _World();
    final foreign = FakeMpv(pid: 88);
    w.endpoints[pipe] = foreign;
    src = make();
    await src.open(r'D:\films\a.mkv', itemId: 'a', title: 'A');
    expect(w.launches, isEmpty);
    expect(foreign.lastCommand('quit'), isNull, reason: 'never ends an mpv it did not start');
    expect(src.state.health, SourceHealth.lost);
    expect(src.state.note!.code, 'source.foreign');
  });

  test('the watchdog ends an mpv that stops answering; the next film starts a new one', () async {
    await src.dispose();
    src = make(watchEvery: const Duration(milliseconds: 20), recoverAfter: null);
    await openFilm();
    final first = mpv().pid;
    mpv().silentCommands.add('get_property');
    await waitFor(() => src.state.health == SourceHealth.lost);
    expect(w.terminated, [first]);
    expect(src.state.note!.code, 'source.hung');
    expect(src.state.open, isFalse);
    await openFilm();
    expect(w.launches, hasLength(2));
    expect(src.state.health, SourceHealth.ready);
  });

  test('0.42.1: an mpv that stops answering is replaced by itself: the same film where it was, its marks and sound', () async {
    await src.dispose();
    src = make(watchEvery: const Duration(milliseconds: 20));
    src.setSoundDevice('Headphones');
    await openFilm(inS: 5, outS: 50);
    await src.setSound(true);
    await src.seekTo(20);
    await waitFor(() => src.state.position == 20);
    final first = mpv().pid;
    mpv().silentCommands.add('get_property');
    await waitFor(() => w.terminated.contains(first));
    await waitFor(() => src.state.note?.code == 'source.recovered');
    expect(w.launches, hasLength(2));
    final s = src.state;
    expect((s.health, s.itemId, s.title, s.inS, s.outS, s.soundOn), (SourceHealth.ready, 'main', 'Main feature', 5.0, 50.0, true));
    final load = mpv().lastCommand('loadfile')!;
    expect(load[1], r'D:\films\main.mkv');
    expect((load[4]! as Map)['start'], '20.0', reason: 'where it was, not the in point');
    expect(mpv().props['aid'], 'auto', reason: 'its sound as it was');
    expect(s.note!.s('tc'), '00:00:20:00');
  });

  test('0.42.1: at most three recoveries in ten minutes; then it waits for the next film', () async {
    await src.dispose();
    src = make(watchEvery: const Duration(milliseconds: 20), maxRecoveries: 1);
    await openFilm();
    mpv().silentCommands.add('get_property');
    await waitFor(() => src.state.note?.code == 'source.recovered');
    mpv().silentCommands.add('get_property');
    await waitFor(() => src.state.note?.code == 'source.gave_up');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(w.launches, hasLength(2), reason: 'no third mpv');
    expect(src.state.open, isFalse);
    await openFilm();
    expect(w.launches, hasLength(3), reason: "the operator's film starts one");
  });

  test('0.42.1: a film opened or closed meanwhile wins over a recovery; an mpv slow at its first answer is tried again', () async {
    await src.dispose();
    src = make(watchEvery: const Duration(milliseconds: 20), recoverAfter: const Duration(milliseconds: 300));
    await openFilm();
    mpv().silentCommands.add('get_property');
    await waitFor(() => src.state.health == SourceHealth.lost);
    await src.close();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(w.launches, hasLength(1), reason: 'closed: no recovery');
    await src.dispose();

    // Our launch (2026-10-10): mpv started but did not answer in time.
    w = _World();
    var n = 0;
    w.onLaunch = (m) {
      if (n++ == 0) m.silentCommands.add('set_property');
    };
    src = make();
    await src.open(r'D:\films\main.mkv', itemId: 'main', title: 'Main feature');
    expect(src.state.note?.code, 'source.no_answer');
    await waitFor(() => src.state.note?.code == 'source.recovered');
    expect(w.launches, hasLength(2));
    expect(src.state.itemId, 'main');
  });

  test('close keeps mpv (idle, black); shutdown quits it', () async {
    await openFilm();
    await src.close();
    expect(src.state.open, isFalse);
    expect(mpv().lastCommand('stop'), isNotNull);
    final m = mpv();
    await src.shutdown();
    expect(m.lastCommand('quit'), isNotNull);
    expect(src.state.health, SourceHealth.off);
  });
}
