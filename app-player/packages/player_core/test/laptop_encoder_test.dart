// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// P11v (ADR-0023 point 2): the encoder service end to end on this PC: a fake projector mpv writes the
// tap in real time, the service reads the key and the routes from a control API stub (with the PIN)
// and sends to a loopback hub stub, which checks every frame (tag, the 960 grid, +960, sequence +1,
// one 20 ms mono frame of at most 512 bytes), the timing (from the tap's write to the hub), want and
// standby, the input switched off, a hub that restarts (bad_key: the key read again), a pause of the
// card, and BYE. Busy-PC safe: every wait polls with a generous bound; the timing bounds are far
// above what a quiet PC gives (its numbers are printed, and in the design notes of the player "Version 0.30.0").
@Tags(['laptop'])
library;

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:player_core/src/laptop/encoder_client.dart';
import 'package:player_core/src/laptop/encoder_service.dart';
import 'package:player_core/src/laptop/frame_assembler.dart';
import 'package:player_core/src/laptop/laptop_proto.dart';
import 'package:player_core/src/laptop/opus.dart';
import 'package:player_core/src/laptop/pcm_tap.dart';
import 'package:test/test.dart';

import 'fakes/laptop_hub_stub.dart';
import 'load_wait.dart';

final _sep = Platform.pathSeparator;

/// libopus of the patched mpv's build folder (app-player/tools/mpv16), or AURACAST_LIBOPUS.
String? libopusPath() {
  final env = Platform.environment['AURACAST_LIBOPUS'];
  if (env != null && File(env).existsSync()) return env;
  final root = Platform.environment['AURACAST_BUILD_ROOT'];
  if (root == null) return null;
  final p = '$root${_sep}mpv-0.40.0-p16${_sep}libopus-0.dll';
  return File(p).existsSync() ? p : null;
}

Future<int> freePort() async {
  final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final p = s.port;
  await s.close();
  return p;
}

/// The power of [f] Hz in [x] (Goertzel): a tone check of what the phones would hear.
double tonePower(List<double> x, double f) {
  final w = 2 * pi * f / 48000;
  final c = 2 * cos(w);
  var s1 = 0.0, s2 = 0.0;
  for (final v in x) {
    final s0 = v + c * s1 - s2;
    s2 = s1;
    s1 = s0;
  }
  return (s1 * s1 + s2 * s2 - c * s1 * s2) / x.length;
}

/// Percentile [q] (0..1) of [xs].
double pct(List<double> xs, double q) {
  final s = [...xs]..sort();
  return s.isEmpty ? double.nan : s[((s.length - 1) * q).round()];
}

/// Milliseconds from the tap's write of each frame's last sample to its arrival at the stub.
List<double> latencies(List<StubFrame> fs, RealtimeTapWriter mpv) {
  final f = qpcFrequency();
  return [
    for (final x in fs)
      if (mpv.qpcOfEnd(x.msg.position + laptopFrame) case final q?) (x.arrivalQpc - q) * 1000.0 / f,
  ];
}

void main() {
  final opus = libopusPath();
  final skip = !Platform.isWindows ? 'Windows only (the tap is a Windows mapping)' : (opus == null ? 'no libopus (app-player/tools/mpv16/build.ps1)' : null);

  test('the service end to end: the key with the PIN, the routes, want + standby, frames on time, off, a hub restart, a pause, BYE', () async {
    final key = Uint8List.fromList(List.generate(16, (i) => 0x40 + i));
    final hub = await LaptopHubStub.start(key: key, k: 4);
    final api = await LaptopApiStub.start(hub);
    final tap = 'InclusiaEncIt-$pid';
    final mpv = RealtimeTapWriter(tap);
    final port = await freePort();
    final service = EncoderService(controlPort: port, opusPath: opus, idleExit: const Duration(minutes: 5));
    final run = service.run();
    final client = EncoderClient(port: port);
    try {
      await untilAsync(() => client.attach(), 'the service\'s control port');
      expect(client.serviceVersion, isNotNull);

      // The wrong PIN first: no key, and the state says why.
      client.configure(EncoderSettings(on: true, api: api.base.toString(), pin: '0000', tap: tap, name: 'Inclusia Player test'));
      await until(() => client.last?.state == 'no_key' && (client.last?.why.contains('PIN') ?? false), 'the PIN refusal');
      expect(api.keyReads, 0);
      expect(hub.hellos, isEmpty, reason: 'nothing without the key');

      client.configure(EncoderSettings(on: true, api: api.base.toString(), pin: '1234', tap: tap, name: 'Inclusia Player test'));
      await until(() => hub.hellos.any((h) => h.streams == 0xff), 'a HELLO with the eight routed streams');
      expect(api.keyReads, 1);
      expect(api.clients.single, startsWith('show-player/'));
      final h = hub.hellos.lastWhere((h) => h.streams == 0xff);
      expect(h.flags & laptopFlagStandby, laptopFlagStandby);
      expect(h.name, 'Inclusia Player test');
      await until(() => client.last?.state == 'no_sound', 'no sound before the film');

      // The film plays: streams 5..8 wanted (K 4), 1..4 standby.
      mpv.start();
      await until(() => [for (var s = 1; s <= 8; s++) hub.of(s).length].every((n) => n >= 150), '150 frames of every stream', timeout: const Duration(seconds: 60));
      expect(client.last!.state, 'sending');
      expect(hub.problems, isEmpty);
      expect(hub.lostInTransit, lessThan(12), reason: 'under 1 % of 1200 frames lost on the loopback of a busy PC');
      expect(hub.badTags, 0);
      expect(hub.malformed, 0);
      for (var s = 1; s <= 8; s++) {
        final fs = hub.of(s);
        expect(fs.every((f) => f.msg.payload.length == 320), isTrue, reason: 's$s: 128 kbit/s CBR');
        expect(fs.every((f) => f.msg.lookahead == 312), isTrue);
        expect(fs.every((f) => f.msg.epoch == mpv.w.epoch), isTrue, reason: 'the card stream\'s epoch');
        // after the first frame, +960 each (no gap on a PC that keeps up)
        var gaps = 0;
        for (var i = 1; i < fs.length; i++) {
          if (fs[i].msg.position != fs[i - 1].msg.position + laptopFrame) gaps++;
        }
        expect(gaps, lessThanOrEqualTo(2 + hub.lostInTransit), reason: 's$s: gaps (UDP lost on the loopback: ${hub.lostInTransit})');
      }
      final lat = latencies(hub.of(5), mpv);
      final p50 = pct(lat, 0.5), p99 = pct(lat, 0.99), mx = lat.reduce(max);
      printOnFailure('latency s5: p50 ${p50.toStringAsFixed(2)} ms, p99 ${p99.toStringAsFixed(2)} ms, max ${mx.toStringAsFixed(2)} ms');
      print('P11v timing (tap write -> hub stub): s5 ${lat.length} frames, p50 ${p50.toStringAsFixed(2)} ms, p99 ${p99.toStringAsFixed(2)} ms, max ${mx.toStringAsFixed(2)} ms');
      expect(p50, lessThan(50), reason: 'a frame leaves as soon as its last sample is in the tap');
      expect(mx, lessThan(1000));

      // What a phone would hear on stream 5 (USB 5 = channel 4: 1250 Hz).
      final dec = OpusMonoDecoder(OpusLib.load(opus));
      final pcm = <double>[for (final f in hub.of(5).skip(10).take(100)) ...dec.decode(f.msg.payload)];
      dec.close();
      final on = tonePower(pcm, 1250), off = tonePower(pcm, 250);
      expect(on / off, greaterThan(1000), reason: 'stream 5 carries USB 5');
      final rms = sqrt(pcm.fold<double>(0, (a, x) => a + x * x) / pcm.length);
      expect(rms, closeTo(0.25 / sqrt2, 0.02), reason: '-12 dBFS through Opus at 128 kbit/s');

      // The hub wants 5 and 6 only, and takes no hand-offs: the others stop.
      hub.wantOverride = LaptopMsg.maskOf([5, 6]);
      hub.takesStandby = false;
      await until(() => client.last!.streams.where((s) => s.sending).map((s) => s.stream).toSet().containsAll({5, 6}) && client.last!.streams.where((s) => s.sending).length == 2,
          'only 5 and 6 sending');
      final n7 = hub.of(7).length, n1 = hub.of(1).length, n5 = hub.of(5).length;
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(hub.of(7).length, n7);
      expect(hub.of(1).length, n1);
      expect(hub.of(5).length, greaterThan(n5));

      // The input switched off: nothing at all.
      hub.off = true;
      await until(() => client.last!.state == 'refused', 'the off answer');
      final total = [for (var s = 1; s <= 8; s++) hub.of(s).length].reduce((a, b) => a + b);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect([for (var s = 1; s <= 8; s++) hub.of(s).length].reduce((a, b) => a + b), total);

      // The hub restarted: a new key. bad_key -> the key read again -> frames again.
      hub.off = false;
      hub.key = Uint8List.fromList(List.generate(16, (i) => 0x90 + i));
      await until(() => api.keyReads == 2, 'the key read again after bad_key');
      final n5b = hub.of(5).length;
      await until(() => hub.of(5).length > n5b + 20, 'frames with the new key');

      // A pause of the card (the film paused) and its end: positions go on in the same epoch.
      mpv.pause();
      await Future<void>.delayed(const Duration(milliseconds: 400));
      final before = hub.of(5).last.msg.position;
      mpv.resume();
      await until(() => hub.of(5).last.msg.position > before + 20 * laptopFrame, 'frames after the pause');
      expect(hub.problems, isEmpty);

      // Stop on purpose: BYE.
      await client.stopService();
      expect(await run.timeout(loadTimeout), 0);
      await until(() => hub.byes.isNotEmpty, 'BYE');
    } finally {
      mpv.dispose();
      await client.dispose();
      await service.stop();
      hub.close();
      await api.close();
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 4)));

  test('a fixed key and fixed routes (the test bench build mcastlaptop, no control API)', () async {
    final key = Uint8List.fromList(List.generate(16, (i) => i)); // the vectors' key
    final hub = await LaptopHubStub.start(key: key, k: 4);
    final tap = 'InclusiaEncFixed-$pid';
    final mpv = RealtimeTapWriter(tap);
    final port = await freePort();
    final service = EncoderService(controlPort: port, opusPath: opus);
    final run = service.run();
    try {
      service.configure(EncoderSettings(
          on: true, hubHost: '127.0.0.1', port: hub.port, keyHex: hexOf(key), tap: tap, routes: const [], standby: false, bitrate: 96000));
      service.configure(EncoderSettings(
          on: true,
          hubHost: '127.0.0.1',
          port: hub.port,
          keyHex: hexOf(key),
          tap: tap,
          standby: false,
          bitrate: 96000,
          routes: [for (var s = 1; s <= 6; s++) _route(s)]));
      mpv.start();
      await until(() => hub.of(5).length >= 50 && hub.of(6).length >= 50, 'frames of 5 and 6', timeout: const Duration(seconds: 60));
      expect(hub.of(1), isEmpty, reason: 'no standby offered');
      expect(hub.of(5).first.msg.payload.length, 240, reason: '96 kbit/s');
      expect(hub.problems, isEmpty);
    } finally {
      mpv.dispose();
      await service.stop();
      await run;
      hub.close();
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 3)));
}

StreamRoute _route(int s) => StreamRoute(s, s - 1);
