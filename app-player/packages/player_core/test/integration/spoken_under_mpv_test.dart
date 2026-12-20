// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.4 (S): the Original under the spoken voice with the real mpv 0.40: a film whose Original is a 300 Hz tone, a
/// spoken track that speaks (a 900 Hz tone) from 2 to 4 s and is quiet before and after. In the spoken place the 300 Hz
/// sits about 10 dB under the Original's own level while the voice is quiet, and about 10 dB lower again while it speaks;
/// the Original's own place (USB 1) is exactly as without the spoken version's Original. mpv under the guard.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'mpv_guard.dart';

String? _mpv() {
  final env = Platform.environment['AURACAST_MPV'];
  if (env != null && File(env).existsSync()) return env;
  const pinned = r'C:\tools\mpv-0.40.0\mpv.exe';
  return File(pinned).existsSync() ? pinned : null;
}

final _sep = Platform.pathSeparator;

Future<String> _dir() async {
  final root = Platform.environment['AURACAST_BUILD_ROOT'];
  final d = Directory(root != null ? '$root${_sep}media${_sep}player-it-spoken-under' : '${Directory.systemTemp.path}${_sep}player-it-spoken-under');
  await d.create(recursive: true);
  return d.resolveSymbolicLinksSync();
}

/// mono8: the Original on USB 1 from [aid1], the other places empty (track_plan's buildGraph's words).
String _graph() {
  final places = usbPlaces['mono8']!;
  return [
    '[aid1]aformat=sample_fmts=fltp:channel_layouts=mono,aresample=48000,channelmap=map=0-FL:channel_layout=FL[a0]',
    for (var k = 1; k < places.length; k++) 'anullsrc=r=48000:cl=mono,channelmap=map=0-${places[k]}:channel_layout=${places[k]}[a$k]',
    '${[for (var k = 0; k < places.length; k++) '[a$k]'].join()}amerge=inputs=${places.length}[ao]',
  ].join(';');
}

void main() {
  final mpv = _mpv();
  final ffmpeg = findFfmpegTool('ffmpeg');
  final skip = mpv == null ? 'the pinned mpv is not installed' : (ffmpeg == null ? 'no ffmpeg' : null);

  test('USB 6: the Original 10 dB under, ducked about 10 dB more while the voice speaks; USB 1 as it was', () async {
    final dir = await _dir();
    final film = '$dir${_sep}orig.mkv';
    if (!File(film).existsSync()) {
      final r = await Process.run(ffmpeg!, [
        '-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'color=c=black:s=160x90:r=25:d=6', //
        '-f', 'lavfi', '-i', 'sine=f=300:r=48000:d=6,volume=0.25', '-map', '0:v', '-map', '1:a', '-c:v', 'libx264', '-preset',
        'ultrafast', '-c:a', 'flac', '-ac', '1', film,
      ]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
    }
    // the spoken track: 900 Hz at -20 LUFS-ish from 2 to 4 s, silence around it, 6 s long
    final voice = '$dir${_sep}voice.wav';
    final x = Float64List(6 * 48000);
    for (var i = 2 * 48000; i < 4 * 48000; i++) {
      x[i] = 0.14 * math.sin(2 * math.pi * 900 * i / 48000);
    }
    File(voice).writeAsBytesSync(wav16(toPcm16(x)));
    final raw = <String, Object?>{
      'confirmed': true,
      'live': {'usb_layout': 'mono8', 'lavfi_complex': _graph()},
      'broadcasts': [
        {'slot': 'INT', 'usb': [1], 'name': 'EN - ORIG', 'status': 'ok'},
      ],
    };
    const place = SpokenPlace(index: 5, slot: 'V6', usb: 6, aid: 2);
    final track = SpokenTrack(path: voice, lang: 'ell', provider: 'test', lines: 1, characters: 10, voices: const ['x']);
    final graph = (withSpokenVersion(raw, place, track, name: 'EL - SUB', programInfo: 'x', underDb: -10)['live']! as Map)['lavfi_complex'] as String;

    Future<List<double>> render(String g, String out) async {
      if (File(out).existsSync()) File(out).deleteSync();
      final r = await runMpvBounded(mpv!, [
        '--no-config', '--vo=null', '--ao=pcm', '--ao-pcm-file=$out', '--audio-channels=7.1', '--audio-format=s16', //
        '--audio-samplerate=48000', '--hwdec=no', '--length=5.5', '--msg-level=all=error', '--audio-files=$voice',
        '--lavfi-complex=$g', film,
      ], out, maxBytes: 64 << 20, limit: const Duration(seconds: 60));
      expect(File(out).existsSync(), isTrue, reason: 'mpv wrote no sound (exit ${r.exitCode}): ${r.stderr}');
      return [for (final (c, a, b) in [(0, 0.5, 1.5), (5, 0.5, 1.5), (5, 2.5, 3.5)]) await _rms300(ffmpeg!, out, c, a, b)];
    }

    final lv = await render(graph, '$dir${_sep}under.wav');
    final (orig, quiet, ducked) = (lv[0], lv[1], lv[2]);
    expect(quiet - orig, closeTo(-10, 1.5), reason: 'the Original under the quiet voice: 10 dB under its own level ($lv)');
    expect(quiet - ducked, inInclusiveRange(6, 16), reason: 'ducked while the voice speaks ($lv)');
    // the Original's own place: the same with and without the spoken version's Original
    final plain = await render(
        (withSpokenVersion(raw, place, track, name: 'EL - SUB', programInfo: 'x')['live']! as Map)['lavfi_complex'] as String, '$dir${_sep}plain.wav');
    expect(orig, closeTo(plain[0], 0.2));
    expect(plain[1], lessThan(-80), reason: 'without it: the voice alone (quiet there)');
  }, skip: skip, timeout: const Timeout(Duration(minutes: 3)));
}

/// The 300 Hz level (dB RMS) of channel [c] of [wav] from [a] to [b] s.
Future<double> _rms300(String ffmpeg, String wav, int c, double a, double b) async {
  final r = await Process.run(
      ffmpeg,
      [
        '-hide_banner', '-nostats', '-i', wav, '-filter_complex', //
        '[0:a]pan=mono|c0=c$c,atrim=start=$a:end=$b,bandpass=f=300:width_type=q:w=20,astats=measure_overall=RMS_level:measure_perchannel=none[o]',
        '-map', '[o]', '-f', 'null', '-',
      ],
      stderrEncoding: utf8);
  final m = RegExp(r'RMS level dB: (-?[\d.]+|-inf)').firstMatch('${r.stderr}');
  return m == null || m[1] == '-inf' ? -200 : double.parse(m[1]!);
}
