// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// P11r (ADR-0020): the 16-channel 24-bit card's sound path in mpv, bit for bit. A 24-bit pattern
/// (channel c, frame n: `(c << 20) | (n mod 2^20)`, the test bench's h4_pattern24) in three containers:
/// W64 with the WAVE mask 0xFFFF, WavPack in MKV (keeps the mask) and PCM in MKV (no layout:
/// mpv reads `unknown16`). mpv plays each with the show's 16-channel arguments (the card's sixteen
/// named positions, s32, 48 kHz) into a file (`--ao=pcm`, never a card) and every sample of all 16
/// channels must come out unchanged in the top 24 bits of its 32-bit word, low byte 0.
/// Runs on the pinned mpv (the decode and the layout, which both builds share) and on the patched
/// build when it is there (`$AURACAST_MPV16`, else `<build root>\mpv-0.40.0-p16`; app-player/tools/mpv16),
/// which must also say it is the patched one. WASAPI itself (the patch) is checked on the test bench.
@Tags(['mpv'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';
import 'mpv_guard.dart';

final _sep = Platform.pathSeparator;

String? _pinned() {
  final env = Platform.environment['AURACAST_MPV'];
  if (env != null && File(env).existsSync()) return env;
  const p = r'C:\tools\mpv-0.40.0\mpv.exe';
  return File(p).existsSync() ? p : null;
}

String? _patched() {
  final env = Platform.environment['AURACAST_MPV16'];
  if (env != null && File(env).existsSync()) return env;
  final root = Platform.environment['AURACAST_BUILD_ROOT'];
  if (root == null) return null;
  final p = '$root${_sep}mpv-0.40.0-p16${_sep}mpv.exe';
  return File(p).existsSync() ? p : null;
}

Future<String> _dir() async {
  final root = Platform.environment['AURACAST_BUILD_ROOT'];
  final d = Directory(root != null ? '$root${_sep}media${_sep}player-it-p11r' : '${Directory.systemTemp.path}${_sep}player-it-p11r');
  await d.create(recursive: true);
  return d.resolveSymbolicLinksSync();
}

const _frames = 48000 * 3;

/// The three pattern files (made once).
Future<Map<String, String>> _films(String ffmpeg, String dir) async {
  final w64 = '$dir${_sep}p16.w64';
  final out = {'w64': w64, 'wavpack_mkv': '$dir${_sep}p16_wv.mkv', 'pcm_mkv': '$dir${_sep}p16_pcm.mkv'};
  Future<void> run(List<String> a) async {
    final r = await Process.run(ffmpeg, ['-hide_banner', '-loglevel', 'error', '-y', ...a]);
    if (r.exitCode != 0) throw StateError('ffmpeg ${a.last}: ${r.stderr}');
  }

  if (!File(w64).existsSync()) {
    // Signed 24 bits: channels 9..16 have the top bit set, so they are negative.
    final expr = [for (var c = 0; c < 16; c++) '(${c * 1048576 - (c >= 8 ? 16777216 : 0)}+mod(n\\,1048576))/8388608'].join('|');
    await run(['-f', 'lavfi', '-i', 'aevalsrc=exprs=$expr:s=48000:c=0xFFFF:d=${_frames ~/ 48000}', //
      '-c:a', 'pcm_s24le', '-f', 'w64', w64]);
  }
  if (!File(out['wavpack_mkv']!).existsSync()) await run(['-i', w64, '-c:a', 'wavpack', out['wavpack_mkv']!]);
  if (!File(out['pcm_mkv']!).existsSync()) await run(['-i', w64, '-c:a', 'pcm_s24le', out['pcm_mkv']!]);
  return out;
}

/// mpv's output as the show plays to the card (16 named positions, s32), into a WAV.
Future<String> _play(String mpv, String film, String wav) async {
  if (File(wav).existsSync()) File(wav).deleteSync();
  const audio = AudioConfig(channels: 16);
  final r = await runMpvBounded(mpv, [
    '--no-config', '--vo=null', '--hwdec=no', '--ao=pcm', '--ao-pcm-file=$wav', '--audio-channels=${audio.layout}', //
    '--audio-format=${audio.format}', '--audio-samplerate=48000', '--volume=100', '--af=', '--replaygain=no', //
    '--msg-level=all=error', film,
  ], wav);
  if (r.exitCode != 0) throw StateError('mpv $film: ${r.stdout}${r.stderr}');
  return wav;
}

/// Checks [wav] (WAVE_FORMAT_EXTENSIBLE, 16 ch, 32 bit): its mask, then every frame of the pattern.
/// Returns the number of frames checked.
int _checkPattern(String wav) {
  final b = File(wav).readAsBytesSync();
  final d = ByteData.sublistView(b);
  var p = 12;
  int? channels, bits, mask;
  var data = -1;
  while (p + 8 <= b.length) {
    final id = String.fromCharCodes(b.sublist(p, p + 4));
    final len = d.getUint32(p + 4, Endian.little);
    if (id == 'fmt ') {
      channels = d.getUint16(p + 10, Endian.little);
      bits = d.getUint16(p + 22, Endian.little);
      if (d.getUint16(p + 8, Endian.little) == 0xFFFE) mask = d.getUint32(p + 28, Endian.little);
    } else if (id == 'data') {
      data = p + 8;
      break;
    }
    p += 8 + len;
  }
  expect(channels, 16);
  expect(bits, 32);
  expect(mask, 0xFFFF, reason: "the card's sixteen positions");
  expect(data, greaterThan(0));
  final frames = (b.length - data) ~/ 64;
  expect(frames, greaterThanOrEqualTo(_frames - 2048), reason: 'about the whole pattern');
  var bad = 0;
  String? first;
  for (var n = 0; n < frames; n++) {
    for (var c = 0; c < 16; c++) {
      final v = d.getInt32(data + (n * 16 + c) * 4, Endian.little);
      final want = ((((c << 20) | (n % (1 << 20))) << 8)).toSigned(32);
      if (v != want) {
        bad++;
        first ??= 'frame $n channel ${c + 1}: 0x${v.toRadixString(16)}, want 0x${want.toRadixString(16)}';
      }
    }
  }
  expect(bad, 0, reason: 'first difference: $first');
  return frames;
}

void main() {
  final pinned = _pinned(), patched = _patched(), ffmpeg = findFfmpegTool('ffmpeg');
  final skip = ffmpeg == null ? 'no ffmpeg' : null;

  for (final (name, mpv) in [('pinned', pinned), ('patched (mpv16)', patched)]) {
    group('the 16-channel 24-bit sound through the $name mpv', () {
      for (final kind in ['w64', 'wavpack_mkv', 'pcm_mkv']) {
        test('$kind: all 16 channels bit for bit (top 24 bits, low byte 0)', () async {
          final dir = await _dir();
          final films = await _films(ffmpeg!, dir);
          final tag = name.startsWith('pinned') ? 'pinned' : 'p16';
          final wav = await _play(mpv!, films[kind]!, '$dir${_sep}out_${tag}_$kind.wav');
          _checkPattern(wav);
        }, timeout: const Timeout(Duration(minutes: 3)));
      }
    }, skip: skip ?? (mpv == null ? 'no ${name.split(' ').first} mpv' : null));
  }

  test('the patched build says what it is (PROVENANCE.txt) and reports mpv v0.40.0', () async {
    expect(isPatchedMpv16(patched!), isTrue);
    // The shows' pinned build (its fixed folder, not $AURACAST_MPV, which may name the patched one).
    const shows = r'C:\tools\mpv-0.40.0\mpv.exe';
    if (File(shows).existsSync()) expect(isPatchedMpv16(shows), isFalse);
    expect(isPatchedMpv16(r'C:\nowhere\mpv.exe'), isFalse);
    expect(await readMpvVersion(patched), startsWith(pinnedMpvVersion));
  }, skip: patched == null ? 'no patched mpv (app-player/tools/mpv16/build.ps1)' : null);
}
