// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The kit client against tools/api_sim (the hub's control API with a simulated hub; p4-ctl's, run
/// here, never edited). Skipped without Python or api_sim.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'load_wait.dart';

String? _apiSim() {
  var d = Directory.current.absolute;
  for (var i = 0; i < 6; i++) {
    final f = File('${d.path}${Platform.pathSeparator}tools${Platform.pathSeparator}api_sim${Platform.pathSeparator}api_sim.py');
    if (f.existsSync()) return f.path;
    d = d.parent;
  }
  return null;
}

String? _python() {
  final env = Platform.environment['AURACAST_PY'];
  if (env != null && File(env).existsSync()) return env;
  const venv = r'C:\tools\python\python.exe';
  if (Platform.isWindows && File(venv).existsSync()) return venv;
  if (!Platform.isWindows) return 'python3';
  return null;
}

Future<int> _freePort() async {
  final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final p = s.port;
  await s.close();
  return p;
}

void main() {
  final sim = _apiSim();
  final py = _python();
  final skip = sim == null ? 'tools/api_sim/api_sim.py not found' : (py == null ? 'no Python for api_sim' : false);

  Future<(Process, Uri)> startSim(List<String> args) async {
    final port = await _freePort();
    final p = await Process.start(py!, [sim!, '--port', '$port', '--quiet', ...args]);
    final out = StringBuffer();
    p.stdout.transform(utf8.decoder).listen(out.write);
    p.stderr.transform(utf8.decoder).listen(out.write);
    final base = Uri.parse('http://127.0.0.1:$port');
    final c = KitClient(base, timeout: const Duration(milliseconds: 500));
    // (api_sim starts in a second or two; a loaded PC takes longer: time-bounded, not counted)
    for (final sw = Stopwatch()..start(); sw.elapsed < loadTimeout;) {
      try {
        await c.info();
        c.close();
        return (p, base);
      } on KitException {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    p.kill();
    throw StateError('api_sim did not start: $out');
  }

  test('status, info and the panel from api_sim, then offline when it stops', () async {
    final (proc, base) = await startSim(['--direct', '--phones', '12']);
    final poller = KitPoller(KitClient(base));
    try {
      await poller.poll();
      var v = poller.view;
      expect(v.online, isTrue, reason: '${v.error}');
      expect(v.simulated, isTrue);
      expect(['setup', 'on_air', 'show'], contains(v.state));
      expect(v.card, matches(RegExp('^(Auracast|Inclusia) Hub')));
      expect(v.usbChannels, 4);
      expect(v.broadcasts, hasLength(4));
      expect(v.broadcasts.first.name, isNotEmpty);
      expect(v.directOn, isTrue);
      // The simulated phones arrive over the first 8 s.
      await untilAsync(() async {
        await poller.poll();
        return (poller.view.phones ?? 0) > 0;
      }, 'the simulated phones', every: const Duration(milliseconds: 200));
      v = poller.view;
      expect(v.phones, greaterThan(0));
      expect(v.phonesPerBroadcast, hasLength(4));
    } finally {
      proc.kill();
      await proc.exitCode;
    }
    await poller.poll();
    expect(poller.view.online, isFalse);
    expect(poller.view.error, isNotEmpty);
    expect(poller.view.card, matches(RegExp('^(Auracast|Inclusia) Hub')), reason: 'the last values stay, stale');
    await poller.stop();
  }, skip: skip, timeout: const Timeout(Duration(seconds: 60)));

  test('the event stream (P3): a status every 200 ms with a meter per USB channel; the poller uses it', () async {
    final (proc, base) = await startSim(['--channels', '8', '--scenario', 'faults']);
    final client = KitClient(base);
    final poller = KitPoller(KitClient(base), useEvents: true);
    try {
      final got = <Map<String, Object?>>[];
      final sw = Stopwatch()..start();
      final sub = (await client.events()).listen(got.add);
      while (got.length < 6 && sw.elapsed < loadTimeout) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final ms = sw.elapsedMilliseconds;
      await sub.cancel();
      expect(got, hasLength(greaterThanOrEqualTo(6)));
      print('api_sim events: ${got.length} in $ms ms');
      // 6 events every 200 ms take ~1.2 s, every second 5 s or more; 4.5 s holds on a loaded PC
      expect(ms, lessThan(4500), reason: 'every 200 ms');
      final v = kitViewFrom(got.last, null, url: base, now: DateTime.now());
      expect(v.inputs, hasLength(8));
      expect(v.inputs.map((m) => m.ch), [0, 1, 2, 3, 4, 5, 6, 7]);
      expect(v.inputs.every((m) => m.rmsDbfs != null && m.peakDbfs != null && m.holdDbfs != null), isTrue);
      expect(v.broadcasts.where((b) => b.routeCh != null), isNotEmpty);
      poller.start();
      await until(() => poller.view.feed == KitFeed.events && poller.view.inputs.isNotEmpty, 'the events feed',
          every: const Duration(milliseconds: 50));
      expect(poller.view.feed, KitFeed.events);
      expect(poller.view.inputs, hasLength(8));
      print('meters: ${[for (final m in poller.view.inputs) '${m.ch}:${m.rmsDbfs}/${m.peakDbfs}${m.clipping ? ' CLIP' : ''}'].join(' ')}');
    } finally {
      await poller.stop();
      client.close();
      proc.kill();
      await proc.exitCode;
    }
  }, skip: skip, timeout: const Timeout(Duration(seconds: 60)));

  test('the 8-channel card and the faults scenario', () async {
    final (proc, base) = await startSim(['--channels', '8', '--scenario', 'faults']);
    final poller = KitPoller(KitClient(base));
    try {
      await poller.poll();
      final v = poller.view;
      expect(v.online, isTrue);
      expect(v.usbChannels, 8);
      expect(v.alarms, isNotEmpty, reason: 'the faults scenario has faults');
    } finally {
      proc.kill();
      await proc.exitCode;
      await poller.stop();
    }
  }, skip: skip, timeout: const Timeout(Duration(seconds: 60)));
}
