// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.42.1 (P12j) against the real pinned mpv 0.40.0 (C:\tools\mpv, read only) and ffmpeg: a show on the laptop's own
/// output (rehearsals, demos) plays the first USB channel on both sides in stereo, through the filter the audio
/// check knows by its label; the other versions (separate languages) never sound. The sound goes to a file
/// (`--ao=pcm`), never to a card; `--vo=null`, `--hwdec=no`.
@Tags(['mpv'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'mpv_wait.dart';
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
  final d = Directory(root != null ? '$root${_sep}media${_sep}player-it-p12j' : '${Directory.systemTemp.path}${_sep}player-it-p12j');
  await d.create(recursive: true);
  return d.resolveSymbolicLinksSync();
}

/// A 4 s quad master (the masters' format): [first] on USB 1, [others] on USB 2..4 (each an aevalsrc expression).
Future<String> _quad(String ffmpeg, String dir, String name, String first, String others) async {
  final path = '$dir$_sep$name';
  if (File(path).existsSync()) return path;
  final r = await Process.run(ffmpeg, [
    '-hide_banner', '-loglevel', 'error', '-y', //
    '-f', 'lavfi', '-i', 'testsrc2=size=320x180:rate=25:duration=4',
    '-f', 'lavfi', '-i', 'aevalsrc=$first|$others|$others|$others:s=48000:c=quad:d=4',
    '-map', '0:v', '-map', '1:a', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'flac', '-sample_fmt', 's16', path,
  ]);
  if (r.exitCode != 0) throw StateError('ffmpeg $name: ${r.stderr}');
  return path;
}

/// The laptop output's own arguments, as [buildMpvArgs] gives them.
List<String> _laptopArgs() {
  final a = buildMpvArgs(const MpvLaunchConfig(ipcPath: 'p', audio: AudioConfig(output: AudioOutput.laptop, device: 'wasapi/{x}')));
  return [for (final x in a) if (x.startsWith('--af=') || x.startsWith('--audio-channels=')) x];
}

/// mpv plays 2 s of [film] with the laptop output's arguments to a WAV file; the RMS level (dBFS) of each side.
Future<(int channels, List<double> levels)> _play(String mpv, String ffmpeg, String film, String out) async {
  if (File(out).existsSync()) File(out).deleteSync();
  final r = await runMpvBounded(mpv, [
    '--no-config', '--vo=null', '--hwdec=no', '--length=2', '--msg-level=all=error', ..._laptopArgs(), //
    '--ao=pcm', '--ao-pcm-file=$out', film,
  ], out);
  expect(File(out).existsSync(), isTrue, reason: 'mpv wrote no sound (exit ${r.exitCode}): ${r.stdout} ${r.stderr}');
  final probe = await Process.run(ffmpeg, ['-hide_banner', '-i', out], stderrEncoding: utf8);
  final stereo = '${probe.stderr}'.contains('stereo');
  final a = await Process.run(
          ffmpeg,
          [
            '-hide_banner', '-nostats', '-i', out, '-filter_complex', //
            '[0:a]channelsplit=channel_layout=stereo[l][r];[l]astats@s0=measure_overall=RMS_level:measure_perchannel=none[a];'
                '[r]astats@s1=measure_overall=RMS_level:measure_perchannel=none[b];[a][b]amix=inputs=2[o]',
            '-map', '[o]', '-f', 'null', '-',
          ],
          stderrEncoding: utf8)
      .timeout(const Duration(minutes: 2));
  final levels = [
    for (var c = 0; c < 2; c++)
      () {
        final hit = RegExp('\\[astats@s$c @ [^\\]]+\\] RMS level dB: (-?[\\d.]+|-inf)').firstMatch('${a.stderr}');
        return hit == null || hit[1] == '-inf' ? -200.0 : double.parse(hit[1]!);
      }(),
  ];
  return (stereo ? 2 : 0, levels);
}

void main() {
  final mpvPath = _mpv();
  final ffmpeg = findFfmpegTool('ffmpeg');
  final skip = mpvPath == null ? 'the pinned mpv is not installed' : (ffmpeg == null ? 'no ffmpeg' : null);
  late String dir;

  setUpAll(() async {
    if (skip != null) return;
    dir = await _dir();
  });

  test('a quad master on the laptop: version 1 (USB 1) on both sides in stereo; versions 2..4 never sound', () async {
    const tone = '0.25*sin(2*PI*440*t)', silence = '0';
    final first = await _quad(ffmpeg!, dir, 'v1-only.mkv', tone, silence);
    final (ch, lv) = await _play(mpvPath!, ffmpeg, first, '$dir${_sep}v1-only.wav');
    print('laptop output, version 1 sounding: $ch channels, $lv dBFS');
    expect(ch, 2, reason: 'stereo');
    expect(lv[0], greaterThan(-30), reason: 'USB 1 on the left: $lv');
    expect((lv[0] - lv[1]).abs(), lessThan(0.1), reason: 'the same on both sides: $lv');
    final others = await _quad(ffmpeg, dir, 'v234-only.mkv', silence, tone);
    final (_, quiet) = await _play(mpvPath, ffmpeg, others, '$dir${_sep}v234-only.wav');
    print('laptop output, versions 2..4 sounding: $quiet dBFS');
    expect(quiet.every((db) => db < -120), isTrue, reason: 'the other versions never sound: $quiet');
  }, skip: skip, timeout: const Timeout(Duration(minutes: 4)));

  test("mpv's af names the laptop filter by its label, as the audio check reads it", () async {
    final pipe = Platform.isWindows ? '\\\\.\\pipe\\ecoframes-show-player-it-p12j-$pid' : '${Directory.systemTemp.path}/p12j-$pid.sock';
    final p = await Process.start(mpvPath!, ['--no-config', '--idle=yes', '--vo=null', '--ao=null', '--input-ipc-server=$pipe', ..._laptopArgs()]);
    try {
      final ipc = MpvIpc(await connectMpv(pipe, timeout: const Duration(seconds: 30)), timeout: mpvIpcTimeout);
      final af = await pollProperty(ipc, 'af', ready: (v) => v is List && v.isNotEmpty);
      print('af: $af');
      expect(af, isA<List<Object?>>());
      expect((af! as List).whereType<Map<Object?, Object?>>().map((m) => m['label']), [laptopFilterLabel]);
      await ipc.command(['quit']);
      await ipc.close();
    } finally {
      p.kill();
      await p.exitCode.timeout(const Duration(seconds: 10), onTimeout: () => -1);
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 2)));
}
