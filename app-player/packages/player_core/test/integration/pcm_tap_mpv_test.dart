// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// P11v (ADR-0023 point 1): the PCM tap of the patched mpv (app-player/tools/mpv16, patch 0002). mpv
/// plays a pattern with the show's sound arguments into a file (`--ao=pcm`, never a card) with
/// `--ao-pcm-tap`, the same tap code as `--wasapi-pcm-tap`: every byte the output wrote must be in
/// the tap, in order, with positions from 0 and one epoch; the frames cut from it carry the pattern;
/// libopus (from the same build folder) encodes them as the hub takes them: one 20 ms mono CELT
/// frame of 320 bytes at 128 kbit/s CBR. WASAPI itself (the real card, the pauses and seeks) is the
/// test bench's part (the design notes of the player "Version 0.30.0 (P11v)").
@Tags(['mpv'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:player_core/player_core.dart';
import 'package:player_core/src/laptop/frame_assembler.dart';
import 'package:player_core/src/laptop/opus.dart';
import 'package:player_core/src/laptop/pcm_tap.dart';
import 'package:test/test.dart';

final _sep = Platform.pathSeparator;

String? _patched() {
  final env = Platform.environment['AURACAST_MPV16'];
  if (env != null && File(env).existsSync()) return env;
  final root = Platform.environment['AURACAST_BUILD_ROOT'];
  if (root == null) return null;
  final p = '$root${_sep}mpv-0.40.0-p16${_sep}mpv.exe';
  return File(p).existsSync() ? p : null;
}

/// The patched build with the tap (its PROVENANCE lists patch 0002).
bool _hasTap(String mpv) {
  final f = File('${File(mpv).parent.path}${_sep}PROVENANCE.txt');
  return f.existsSync() && f.readAsStringSync().contains('0002-ao-pcm-tap');
}

Future<String> _dir() async {
  final root = Platform.environment['AURACAST_BUILD_ROOT'];
  final d = Directory(root != null ? '$root${_sep}media${_sep}player-it-p11v' : '${Directory.systemTemp.path}${_sep}player-it-p11v');
  await d.create(recursive: true);
  return d.resolveSymbolicLinksSync();
}

/// The data chunk of a WAV.
Uint8List _wavData(String wav) {
  final b = File(wav).readAsBytesSync();
  final d = ByteData.sublistView(b);
  var p = 12;
  while (p + 8 <= b.length) {
    final id = String.fromCharCodes(b.sublist(p, p + 4));
    final len = d.getUint32(p + 4, Endian.little);
    if (id == 'data') return Uint8List.sublistView(b, p + 8, (p + 8 + len).clamp(0, b.length));
    p += 8 + len + (len & 1);
  }
  throw StateError('no data chunk in $wav');
}

void main() {
  final mpv = _patched();
  final ffmpeg = findFfmpegTool('ffmpeg');
  final skip = mpv == null
      ? 'no patched mpv (app-player/tools/mpv16/build.ps1)'
      : !_hasTap(mpv)
          ? 'the patched mpv has no tap yet (rebuild with patch 0002)'
          : ffmpeg == null
              ? 'no ffmpeg'
              : null;

  for (final channels in [16, 8]) {
    test('$channels channels: the tap holds exactly what the output wrote, cut into frames and encoded', () async {
      final dir = await _dir();
      final film = '$dir${_sep}tap$channels.w64';
      final c = AudioConfig(channels: channels);
      if (!File(film).existsSync()) {
        // channel k: a sine of 200 * (k + 1) Hz at -12 dBFS, 1.5 s (fits the 8 MiB ring at 16 x 32 bits)
        final expr = [for (var k = 0; k < channels; k++) '0.25*sin(2*PI*${200 * (k + 1)}*t)'].join('|');
        final mask = channels == 16 ? '0xFFFF' : '7.1';
        final r = await Process.run(ffmpeg!, [
          '-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'aevalsrc=exprs=$expr:s=48000:c=$mask:d=1.5', //
          '-c:a', 'pcm_s24le', '-f', 'w64', film,
        ]);
        expect(r.exitCode, 0, reason: '${r.stderr}');
      }
      final name = 'InclusiaTapIt$channels-$pid';
      // The reader holds the mapping first (as the encoder service does), so it outlives mpv.
      final map = TapMapping.create(name);
      final reader = map.reader();
      final wav = '$dir${_sep}tap${channels}_out.wav';
      if (File(wav).existsSync()) File(wav).deleteSync();
      final p = await Process.start(mpv!, [
        '--no-config', '--vo=null', '--hwdec=no', '--ao=pcm', '--ao-pcm-file=$wav', '--ao-pcm-tap=$name', //
        '--audio-channels=${c.layout}', '--audio-format=${c.format}', '--audio-samplerate=48000', '--volume=100', //
        '--af=', '--replaygain=no', '--msg-level=all=error', film,
      ]);
      final records = <TapRecord>[];
      var lost = 0;
      var writerPid = 0;
      final exit = p.exitCode;
      var done = false;
      exit.then((_) => done = true);
      while (!done) {
        final poll = reader.poll();
        lost += poll.lostBytes;
        records.addAll(poll.records);
        if (writerPid == 0) writerPid = reader.header().writerPid;
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      expect(await exit, 0);
      for (;;) {
        final poll = reader.poll();
        lost += poll.lostBytes;
        if (poll.records.isEmpty) break;
        records.addAll(poll.records);
      }
      map.close();
      expect(lost, 0, reason: 'nothing overwritten before it was read');
      expect(writerPid, p.pid);

      final events = [for (final r in records) if (r.type == TapRecType.event) r.event];
      expect(events.first, TapEvent.open);
      expect(events.last, TapEvent.close);
      final audio = [for (final r in records) if (r.type == TapRecType.audio) r];
      expect(audio, isNotEmpty);
      final epoch = audio.first.epoch;
      expect(epoch, isNot(0));
      var pos = 0;
      final bytes = BytesBuilder(copy: false);
      for (final r in audio) {
        expect(r.epoch, epoch);
        expect(r.position, pos, reason: 'positions count on from 0');
        expect(r.channels, channels);
        expect(r.rate, 48000);
        expect(r.bits, channels == 16 ? 32 : 16);
        pos += r.frames;
        bytes.add(r.data!);
      }
      final tapped = bytes.takeBytes();
      final file = _wavData(wav);
      expect(tapped.length, file.length, reason: 'the tap has every frame the output wrote');
      var diff = -1;
      for (var i = 0; i < file.length; i++) {
        if (tapped[i] != file[i]) {
          diff = i;
          break;
        }
      }
      expect(diff, -1, reason: 'byte for byte');

      // The frames of streams 5 (USB 5) and 6 (USB 7+8 mixed) and their Opus packets.
      final a = FrameAssembler(routes: const [StreamRoute(5, 4), StreamRoute(6, 6, 7)]);
      final frames = [for (final r in records) ...a.add(r)];
      expect(frames.length, pos ~/ 960);
      expect([for (var i = 0; i < frames.length; i++) frames[i].position], [for (var i = 0; i < frames.length; i++) i * 960]);
      final fileFrames = file.length ~/ (channels * (channels == 16 ? 4 : 2));
      expect(frames.length, fileFrames ~/ 960);
      final lib = OpusLib.load('${File(mpv).parent.path}${_sep}libopus-0.dll');
      final enc = OpusMonoEncoder(lib, bitrate: 128000, complexity: 10);
      expect(enc.lookahead, 312);
      for (final f in frames) {
        final pkt = enc.encode(f.mono[5]!);
        expect(pkt.length, 320, reason: '128 kbit/s CBR, 20 ms');
        expect(pkt[0], 0xf8, reason: 'CELT full band 20 ms, mono, one frame');
      }
      enc.close();
      // USB 5 carries 1000 Hz at -12 dBFS: its RMS in a frame is 0.25 / sqrt(2).
      final m = frames[10].mono[5]!;
      final rms = (m.fold<double>(0, (s, x) => s + x * x) / m.length);
      expect(rms, closeTo(0.03125, 0.002));
    }, skip: skip, timeout: const Timeout(Duration(minutes: 3)));
  }
}
