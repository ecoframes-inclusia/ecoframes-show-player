// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// P11v (ADR-0023 point 2: "in its own process, so an app crash does not stop it"): the compiled
/// service `inclusia_encoder.exe` (dart compile exe, as the package builds it) started by a player's
/// client, sending to the loopback hub stub from a fake mpv's tap; the client vanishes without a word
/// (the app crashed): the frames go on; a new client attaches to the same service (same pid), and
/// stops it: BYE, and the port is free again.
@Tags(['laptop'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:player_core/src/kit/kit_client.dart' show showPlayerVersion;
import 'package:player_core/src/laptop/encoder_client.dart';
import 'package:player_core/src/laptop/encoder_service.dart';
import 'package:test/test.dart';

import '../fakes/laptop_hub_stub.dart';
import '../laptop_encoder_test.dart' show freePort, libopusPath;
import '../load_wait.dart';

final _sep = Platform.pathSeparator;

/// The service compiled into the build root (again when a source is newer than the exe).
Future<String> compiledEncoder() async {
  final root = Platform.environment['AURACAST_BUILD_ROOT'] ?? Directory.systemTemp.path;
  final dir = Directory('$root${_sep}encoder-it')..createSync(recursive: true);
  final exe = '${dir.path}${_sep}inclusia_encoder.exe';
  final f = File(exe);
  DateTime newest = DateTime.fromMillisecondsSinceEpoch(0);
  for (final e in [...Directory('lib').listSync(recursive: true), File('bin${_sep}inclusia_encoder.dart'), File('pubspec.lock')]) {
    if (e is File && (e.path.endsWith('.dart') || e.path.endsWith('.lock'))) {
      final m = e.lastModifiedSync();
      if (m.isAfter(newest)) newest = m;
    }
  }
  if (!f.existsSync() || f.lastModifiedSync().isBefore(newest)) {
    final r = await Process.run(Platform.resolvedExecutable, ['compile', 'exe', 'bin${_sep}inclusia_encoder.dart', '-o', exe]);
    if (r.exitCode != 0) throw StateError('dart compile exe: ${r.stdout}${r.stderr}');
  }
  return exe;
}

bool _alive(int pid) {
  final r = Process.runSync('tasklist', ['/FI', 'PID eq $pid', '/NH']);
  return '${r.stdout}'.contains(' $pid ');
}

void main() {
  final opus = libopusPath();
  final skip = !Platform.isWindows ? 'Windows only' : (opus == null ? 'no libopus (app-player/tools/mpv16/build.ps1)' : null);

  test('the service in its own process outlives its player and is found again', () async {
    final exe = await compiledEncoder();
    final v = await Process.run(exe, ['--version']);
    expect('${v.stdout}', contains('inclusia_encoder $showPlayerVersion'));

    final key = Uint8List.fromList(List.generate(16, (i) => 0x20 + i));
    final hub = await LaptopHubStub.start(key: key, k: 4);
    final api = await LaptopApiStub.start(hub, streams: 6);
    final tap = 'InclusiaEncProc-$pid';
    final mpv = RealtimeTapWriter(tap);
    final port = await freePort();
    final log = '${File(exe).parent.path}${_sep}encoder-$port.log';
    int? servicePid;
    final c1 = EncoderClient(port: port, exePath: exe, exeArgs: ['--opus', opus!, '--log', log, '--idle-exit-min', '2']);
    try {
      expect(await c1.ensureRunning(), isTrue, reason: 'the service starts and answers');
      servicePid = c1.servicePid;
      expect(servicePid, isNot(pid));
      expect(c1.sameVersion, isTrue);
      c1.configure(EncoderSettings(on: true, api: api.base.toString(), pin: '1234', tap: tap));
      mpv.start();
      await until(() => hub.of(5).length >= 100 && hub.of(6).length >= 100, '100 frames of streams 5 and 6', timeout: const Duration(seconds: 60));
      expect(hub.of(7), isEmpty, reason: 'stream 7 is not enabled on this hub');
      expect(hub.problems, isEmpty);

      // The player crashes: its connection is gone without a stop.
      c1.detach();
      final n = hub.of(5).length;
      await until(() => hub.of(5).length >= n + 100, 'frames after the player is gone');
      expect(_alive(servicePid!), isTrue);
      expect(hub.byes, isEmpty);

      // The player again: it attaches to the same service.
      final c2 = EncoderClient(port: port);
      expect(await c2.attach(), isTrue);
      expect(c2.servicePid, servicePid);
      await until(() => c2.last?.state == 'sending', 'its status');
      await c2.stopService();
      await until(() => hub.byes.isNotEmpty, 'BYE');
      await untilAsync(() async => !await EncoderClient(port: port).attach(timeout: const Duration(milliseconds: 300)), 'the port free again');
      await until(() => !_alive(servicePid!), 'the service ended');
      expect(hub.problems, isEmpty);
      expect(File(log).readAsStringSync(), contains('BYE (stopped)'));
      final sent = hub.frames.values.fold<int>(0, (a, l) => a + l.length);
      expect(hub.lostInTransit, lessThan(sent ~/ 100 + 2), reason: 'UDP lost on the loopback of a busy PC: under 1 %');
      servicePid = null;
    } finally {
      mpv.dispose();
      if (servicePid != null && _alive(servicePid)) Process.killPid(servicePid);
      hub.close();
      await api.close();
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 5)));
}
