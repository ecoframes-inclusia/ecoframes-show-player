// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:async';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_mpv.dart';

/// Processes and IPC endpoints of a pretend operating system.
class _World implements ProcessProbe {
  final endpoints = <String, FakeMpv>{};
  final alive = <int>{};
  final launches = <List<String>>[];
  var nextPid = 100;
  var launchFails = false;

  /// mpv opens its IPC only this long after it starts (a busy laptop); null = never.
  Duration? Function(int attempt) ipcAfter = (_) => Duration.zero;
  final _openAt = <String, DateTime?>{};
  final terminated = <int>[];

  /// mpv answers its first command (its name) only this long after it is asked; null = at once.
  Duration? Function(int attempt) nameAfter = (_) => null;

  Future<MpvTransport> connect(String endpoint, {Duration timeout = Duration.zero}) async {
    final sw = Stopwatch()..start();
    while (true) {
      final m = endpoints[endpoint];
      final open = _openAt[endpoint];
      final ready = m != null && !m.dead && (!_openAt.containsKey(endpoint) || (open != null && !DateTime.now().isBefore(open)));
      if (ready) return m.connect();
      if (sw.elapsed >= timeout) throw MpvConnectException(endpoint, 'no such pipe (mpv is not running)');
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  @override
  void terminate(int pid) {
    terminated.add(pid);
    alive.remove(pid);
    endpoints.removeWhere((_, m) {
      if (m.pid != pid) return false;
      m.dead = true;
      return true;
    });
  }

  Future<int> launch(String exe, List<String> args) async {
    if (launchFails) throw const ProcessException('mpv', [], 'not found');
    launches.add(args);
    final pid = nextPid++;
    final ipcArg = args.firstWhere((a) => a.startsWith('--input-ipc-server='));
    final endpoint = ipcArg.substring('--input-ipc-server='.length);
    endpoints[endpoint] = FakeMpv(pid: pid);
    final slow = nameAfter(launches.length);
    if (slow != null) endpoints[endpoint]!.slowCommands['set_property'] = slow;
    final after = ipcAfter(launches.length);
    _openAt[endpoint] = after == null ? null : DateTime.now().add(after);
    alive.add(pid);
    return pid;
  }

  /// mpv [pid] dies: its connection closes.
  Future<void> kill(String endpoint) async {
    final m = endpoints.remove(endpoint)!;
    alive.remove(m.pid);
    await m.crash();
  }

  @override
  bool isAlive(int pid) => alive.contains(pid);
}

void main() {
  late Directory dir;
  late _World w;
  late MpvSupervisor sup;
  final connected = <bool>[];
  const cfg = MpvLaunchConfig(ipcPath: 'pipe-a', audio: AudioConfig(output: AudioOutput.none));

  MpvSupervisor make() => MpvSupervisor(
        mpvPath: 'mpv.exe',
        stateDir: dir.path,
        connector: w.connect,
        launcher: w.launch,
        probe: w,
        connectTimeout: const Duration(milliseconds: 200),
        slowStartLimit: const Duration(milliseconds: 600),
        retryDelay: const Duration(milliseconds: 20),
        answerTimeout: const Duration(milliseconds: 300),
        firstAnswerLimit: const Duration(seconds: 3),
        onConnected: (ipc, reattached) => connected.add(reattached),
      );

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('supervisor_test');
    w = _World();
    connected.clear();
    sup = make();
  });
  tearDown(() async {
    await sup.dispose();
    await dir.delete(recursive: true);
  });

  test('nothing running: starts mpv with the show arguments, names it and writes the record', () async {
    await sup.start(cfg);
    expect(w.launches.single, buildMpvArgs(cfg));
    expect(sup.status.health, EngineHealth.ready);
    expect(sup.status.reattached, isFalse);
    expect(connected, [false]);
    final inst = w.endpoints['pipe-a']!.props['user-data/ecoframes/instance'];
    expect(inst, isA<String>());
    expect((inst as String).length, 16);
    final rec = EngineRecord.load(dir.path)!;
    expect(rec.pid, 100);
    expect(rec.instance, inst);
    expect(rec.ipcPath, 'pipe-a');
  });

  test('our mpv already running (the app restarted): reattaches, starts nothing', () async {
    await sup.start(cfg);
    await sup.detach();
    final sup2 = make();
    await sup2.start(cfg);
    expect(w.launches, hasLength(1));
    expect(sup2.status.health, EngineHealth.ready);
    expect(sup2.status.reattached, isTrue);
    expect(sup2.status.pid, 100);
    expect(connected, [false, true]);
    await sup2.dispose();
  });

  test('a foreign mpv on the name: left alone, not reattached, nothing started', () async {
    w.endpoints['pipe-a'] = FakeMpv(pid: 7);
    await sup.start(cfg);
    expect(sup.status.health, EngineHealth.foreign);
    expect(w.launches, isEmpty);
    expect(w.endpoints['pipe-a']!.commands.where((c) => c[0] != 'get_property'), isEmpty);
    expect(connected, isEmpty);
  });

  test('mpv ends: ENGINE STOPPED, then a new black mpv at once', () async {
    final statuses = <EngineStatus>[];
    sup.statusStream.listen(statuses.add);
    await sup.start(cfg);
    await w.kill('pipe-a');
    await waitFor(() => w.launches.length == 2 && sup.status.health == EngineHealth.ready);
    expect(statuses.map((s) => s.health), containsAllInOrder([EngineHealth.ready, EngineHealth.lost, EngineHealth.ready]));
    expect(statuses.firstWhere((s) => s.health == EngineHealth.lost).message, startsWith('ENGINE STOPPED'));
    expect(w.launches, hasLength(2));
    expect(sup.status.losses, 1);
    expect(connected, [false, false]);
    expect(w.endpoints['pipe-a']!.pid, 101);
  });

  test("0.46.0 (P12q): after a loss the new mpv takes beforeRestart's config (Inclusia's card away: no sound)", () async {
    const hub = MpvLaunchConfig(ipcPath: 'pipe-a', audio: AudioConfig(output: AudioOutput.hub, device: 'wasapi/{hub4}'));
    final seen = <MpvLaunchConfig>[];
    sup.beforeRestart = (old) async {
      seen.add(old);
      return MpvLaunchConfig(ipcPath: old.ipcPath, audio: const AudioConfig(output: AudioOutput.none));
    };
    await sup.start(hub);
    expect(w.launches.single, contains('--audio-device=wasapi/{hub4}'));
    await w.kill('pipe-a');
    await waitFor(() => w.launches.length == 2 && sup.status.health == EngineHealth.ready);
    expect(seen.single.audio.device, 'wasapi/{hub4}');
    expect(w.launches[1], contains('--ao=null'));
    expect(w.launches[1].any((a) => a.startsWith('--audio-device=')), isFalse);
    expect(sup.config!.audio.output, AudioOutput.none);
    // a hook that fails: the old config, mpv starts as before
    sup.beforeRestart = (_) async => throw StateError('no outputs');
    await w.kill('pipe-a');
    await waitFor(() => w.launches.length == 3 && sup.status.health == EngineHealth.ready);
    expect(w.launches[2], contains('--ao=null'));
  });

  test('the connection breaks but mpv runs: connects again (reattach)', () async {
    await sup.start(cfg);
    final m = w.endpoints['pipe-a']!;
    // Only the connection closes: the same mpv answers a new one.
    await m.connections.single.close();
    await waitFor(() => connected.length == 2);
    expect(m.connections, hasLength(1));
    expect(w.launches, hasLength(1));
    expect(sup.status.health, EngineHealth.ready);
    expect(connected, [false, true]);
  });

  test('mpv cannot be started: lost, with the reason', () async {
    w.launchFails = true;
    await sup.start(cfg);
    expect(sup.status.health, EngineHealth.lost);
    expect(sup.status.message, contains('cannot start mpv'));
  });

  test('a busy laptop: mpv slow to open its IPC is waited for while it runs (P3)', () async {
    final statuses = <String>[];
    sup.statusStream.listen((s) => statuses.add(s.message));
    w.ipcAfter = (_) => const Duration(milliseconds: 400); // after the 200 ms connect timeout
    await sup.start(cfg);
    expect(sup.status.health, EngineHealth.ready);
    expect(w.launches, hasLength(1));
    expect(w.terminated, isEmpty);
    expect(statuses, contains(startsWith('mpv (pid 100) is slow to open its IPC')));
  });

  test('an mpv that never answers is ended (never left as a "foreign" mpv) and started again (P3)', () async {
    final statuses = <EngineStatus>[];
    sup.statusStream.listen(statuses.add);
    w.ipcAfter = (attempt) => attempt == 1 ? null : Duration.zero; // the first never opens its IPC
    await sup.start(cfg);
    expect(w.terminated, [100]);
    expect(w.launches, hasLength(2));
    expect(sup.status.health, EngineHealth.ready);
    expect(sup.status.pid, 101);
    expect(statuses.map((s) => s.message), contains(allOf(contains('did not open its IPC'), endsWith('starting it again'))));
    expect(connected, [false]);
  });

  test('never answering at all: three tries, each ended, then lost with the reason (P3)', () async {
    w.ipcAfter = (_) => null;
    await sup.start(cfg);
    expect(w.launches, hasLength(3));
    expect(w.terminated, [100, 101, 102]);
    expect(sup.status.health, EngineHealth.lost);
    expect(sup.status.message, contains('did not open its IPC'));
    expect(sup.status.message, isNot(contains('starting it again')));
  });

  test('a new mpv.exe slow to answer at the first start (Windows checks it): waited for, no restart, no alarm (0.11.1)',
      () async {
    final statuses = <EngineStatus>[];
    sup.statusStream.listen(statuses.add);
    w.nameAfter = (attempt) => attempt == 1 ? const Duration(milliseconds: 1200) : null; // 4x the usual wait
    await sup.start(cfg);
    expect(sup.status.health, EngineHealth.ready);
    expect(w.launches, hasLength(1));
    expect(w.terminated, isEmpty);
    expect(statuses.map((s) => s.health), isNot(contains(EngineHealth.lost)));
    expect(statuses.map((s) => s.note?.code), contains('mpv.first_answer'));
    expect(statuses.map((s) => s.message), contains(startsWith('mpv (pid 100) started; waiting up to 3 s for its first answer')));
    expect(connected, [false]);
  });

  test('after a loss the new mpv keeps the short wait: a hung one is replaced quickly (0.11.1)', () async {
    final statuses = <EngineStatus>[];
    await sup.start(cfg);
    sup.statusStream.listen(statuses.add);
    w.nameAfter = (attempt) => attempt == 2 ? const Duration(milliseconds: 1200) : null;
    await w.kill('pipe-a');
    await waitFor(() => w.launches.length == 3 && sup.status.health == EngineHealth.ready);
    expect(w.terminated, [101]);
    expect(sup.status.pid, 102);
    expect(statuses.map((s) => s.note?.code), isNot(contains('mpv.first_answer')));
    expect(statuses.map((s) => s.message), contains(allOf(contains('did not answer'), endsWith('starting it again'))));
  });

  test('a first start that never answers is still ended and started again, after the longer wait (0.11.1)', () async {
    w.nameAfter = (attempt) => attempt == 1 ? const Duration(seconds: 30) : null;
    final sw = Stopwatch()..start();
    await sup.start(cfg);
    expect(w.terminated, [100]);
    expect(w.launches, hasLength(2));
    expect(sup.status.health, EngineHealth.ready);
    expect(sw.elapsed, greaterThanOrEqualTo(const Duration(seconds: 3)));
  });

  test('detach leaves mpv running; shutdown quits it', () async {
    await sup.start(cfg);
    await sup.detach();
    expect(w.endpoints['pipe-a']!.dead, isFalse);
    expect(w.endpoints['pipe-a']!.lastCommand('quit'), isNull);
    final sup2 = make();
    await sup2.start(cfg);
    final m = w.endpoints['pipe-a']!;
    w.alive.remove(m.pid);
    await sup2.shutdown();
    expect(m.lastCommand('quit'), isNotNull);
    expect(w.launches, hasLength(1), reason: 'no restart after a shutdown');
    await sup2.dispose();
  });

  test('restartWith quits and starts mpv with the new arguments', () async {
    await sup.start(cfg);
    w.alive.remove(100);
    const cfg2 = MpvLaunchConfig(ipcPath: 'pipe-a', projector: ProjectorConfig(screen: 2));
    await sup.restartWith(cfg2);
    expect(w.launches.last, buildMpvArgs(cfg2));
    expect(w.launches, hasLength(2));
    expect(sup.status.health, EngineHealth.ready);
  });

  test('warns when mpv is not the pinned build', () async {
    w.endpoints['pipe-a'] = FakeMpv(props: {'mpv-version': 'mpv v0.41.0', 'user-data/ecoframes/instance': 'abcd'});
    await sup.start(cfg);
    expect(sup.status.message, contains('not the pinned mpv v0.40.0'));
    expect(sup.status.isPinned, isFalse);
  });

  group('P11k: we (another version or folder of the app, we swapping the package)', () {
    const mine = r'show-player 0.22.0 C:\tools\builds\new';
    MpvSupervisor owned() => MpvSupervisor(
          mpvPath: 'mpv.exe',
          stateDir: dir.path,
          connector: w.connect,
          launcher: w.launch,
          probe: w,
          connectTimeout: const Duration(milliseconds: 200),
          slowStartLimit: const Duration(milliseconds: 600),
          retryDelay: const Duration(milliseconds: 20),
          answerTimeout: const Duration(milliseconds: 300),
          firstAnswerLimit: const Duration(seconds: 3),
          onConnected: (ipc, reattached) => connected.add(reattached),
          owner: mine,
        );
    FakeMpv running({String? owner, required bool idle}) => FakeMpv(pid: 7, props: {
          'user-data/ecoframes/instance': '0011223344556677',
          'user-data/ecoframes/owner': ?owner,
          'idle-active': idle,
          'pause': false,
        });

    test('a started mpv carries its owner; the same owner later: taken over as before', () async {
      final a = owned();
      await a.start(cfg);
      expect(w.endpoints['pipe-a']!.props['user-data/ecoframes/owner'], mine);
      await a.detach();
      final b = owned();
      await b.start(cfg);
      expect(w.launches, hasLength(1));
      expect(b.status.note!.code, 'mpv.ready');
      expect(b.status.reattached, isTrue);
      await a.dispose();
      await b.dispose();
    });

    test('another version\'s mpv showing nothing (idle): quit, and this version starts its own', () async {
      final old = running(owner: r'show-player 0.21.0 C:\tools\builds\old', idle: true);
      w.endpoints['pipe-a'] = old;
      final statuses = <EngineStatus>[];
      final s = owned();
      s.statusStream.listen(statuses.add);
      await s.start(cfg);
      expect(old.commands.any((c) => c.first == 'quit'), isTrue);
      expect(w.launches, hasLength(1));
      expect(s.status.health, EngineHealth.ready);
      expect(s.status.reattached, isFalse);
      expect(statuses.map((x) => x.note?.code), contains('mpv.owner_replaced'));
      expect(statuses.firstWhere((x) => x.note?.code == 'mpv.owner_replaced').note!.args['by'], r'show-player 0.21.0 C:\tools\builds\old');
      expect(w.endpoints['pipe-a']!.props['user-data/ecoframes/owner'], mine);
      expect(connected, [false]);
      await s.dispose();
    });

    test('an older app\'s mpv (no owner) on the projector: kept (never cut), with the note what to do', () async {
      final old = running(idle: false);
      w.endpoints['pipe-a'] = old;
      final s = owned();
      await s.start(cfg);
      expect(w.launches, isEmpty);
      expect(old.commands.any((c) => c.first == 'quit'), isFalse);
      expect(s.status.health, EngineHealth.ready);
      expect(s.status.reattached, isTrue);
      expect(s.status.note!.code, 'mpv.owner_kept');
      expect(s.status.note!.args['by'], 'an older Show Player');
      expect(s.status.message, contains('Stop to black, quit the app and start it again'));
      expect(connected, [true]);
      await s.dispose();
    });

    test('no owner given (tests): any mpv of the app is taken over, as before', () async {
      w.endpoints['pipe-a'] = running(owner: 'show-player 0.1.0 X', idle: true);
      await sup.start(cfg);
      expect(w.launches, isEmpty);
      expect(sup.status.note!.code, 'mpv.ready');
    });
  });
}
