// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.43.0 (P12l) against the real pinned mpv 0.40.0 (C:\tools\mpv, read only) and ffmpeg: the hall output without
/// Inclusia. Its arguments fold a 5.1 film to stereo by mpv's standard downmix (the centre on both sides at -3 dB,
/// no LFE, nothing normalised away), and the move of a film from Inclusia's mapping to the hall output while it
/// plays (the live graph off, its main track, the output's layout and format as properties) is taken by mpv without
/// a new load. The sound goes to a file (`--ao=pcm`) or nowhere (`--ao=null`), never to a card; `--vo=null`.
@Tags(['mpv'])
library;

import 'dart:async';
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
  final d = Directory(root != null ? '$root${_sep}media${_sep}player-it-p12l' : '${Directory.systemTemp.path}${_sep}player-it-p12l');
  await d.create(recursive: true);
  return d.resolveSymbolicLinksSync();
}

/// A 4 s film with a 5.1 track: [c] on the centre, [lfe] on the LFE, the others silent (aevalsrc expressions).
Future<String> _film51(String ffmpeg, String dir, String name, String c, String lfe) async {
  final path = '$dir$_sep$name';
  if (File(path).existsSync()) return path;
  final r = await Process.run(ffmpeg, [
    '-hide_banner', '-loglevel', 'error', '-y', //
    '-f', 'lavfi', '-i', 'testsrc2=size=320x180:rate=25:duration=4',
    '-f', 'lavfi', '-i', 'aevalsrc=0|0|$c|$lfe|0|0:s=48000:c=5.1:d=4',
    '-map', '0:v', '-map', '1:a', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'flac', '-sample_fmt', 's16', path,
  ]);
  if (r.exitCode != 0) throw StateError('ffmpeg $name: ${r.stderr}');
  return path;
}

/// A 6 s quad master: a tone on USB 1, silence on USB 2..4.
Future<String> _quad(String ffmpeg, String dir) async {
  final path = '$dir${_sep}quad-v1.mkv';
  if (File(path).existsSync()) return path;
  final r = await Process.run(ffmpeg, [
    '-hide_banner', '-loglevel', 'error', '-y', //
    '-f', 'lavfi', '-i', 'testsrc2=size=320x180:rate=25:duration=6',
    '-f', 'lavfi', '-i', 'aevalsrc=0.25*sin(2*PI*440*t)|0|0|0:s=48000:c=quad:d=6',
    '-map', '0:v', '-map', '1:a', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'flac', '-sample_fmt', 's16', path,
  ]);
  if (r.exitCode != 0) throw StateError('ffmpeg quad: ${r.stderr}');
  return path;
}

/// The hall output's own sound arguments (stereo), as [buildMpvArgs] gives them.
List<String> _hallArgs() {
  final a = buildMpvArgs(const MpvLaunchConfig(
      ipcPath: 'p', audio: AudioConfig(output: AudioOutput.hall, device: 'wasapi/{x}', hallChannels: 2, from: AudioOutput.auto)));
  return [for (final x in a) if (x.startsWith('--af=') || x.startsWith('--audio-channels=') || x.startsWith('--audio-normalize-downmix=')) x];
}

/// The RMS level (dBFS) of each side of the stereo WAV [out] (-200 for silence).
Future<List<double>> _levels(String ffmpeg, String out) async {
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
  return [
    for (var c = 0; c < 2; c++)
      () {
        final hit = RegExp('\\[astats@s$c @ [^\\]]+\\] RMS level dB: (-?[\\d.]+|-inf)').firstMatch('${a.stderr}');
        return hit == null || hit[1] == '-inf' ? -200.0 : double.parse(hit[1]!);
      }(),
  ];
}

Future<List<double>> _play(String mpv, String ffmpeg, String film, String out) async {
  if (File(out).existsSync()) File(out).deleteSync();
  final r = await runMpvBounded(mpv, [
    '--no-config', '--vo=null', '--hwdec=no', '--length=2', '--msg-level=all=error', ..._hallArgs(), //
    '--ao=pcm', '--ao-pcm-file=$out', film,
  ], out);
  expect(File(out).existsSync(), isTrue, reason: 'mpv wrote no sound (exit ${r.exitCode}): ${r.stdout} ${r.stderr}');
  final probe = await Process.run(ffmpeg, ['-hide_banner', '-i', out], stderrEncoding: utf8);
  expect('${probe.stderr}', contains('stereo'));
  return _levels(ffmpeg, out);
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

  test("a 5.1 film on the hall output in stereo: the centre on both sides at -3 dB, the LFE not at all", () async {
    const tone = '0.25*sin(2*PI*440*t)';
    final centre = await _film51(ffmpeg!, dir, 'c-only.mkv', tone, '0');
    final lv = await _play(mpvPath!, ffmpeg, centre, '$dir${_sep}c-only.wav');
    // the tone alone: 0.25 peak = -12.04 dBFS peak, -15.05 dBFS RMS; on each side at -3 dB: about -18.1
    print('hall output, 5.1 centre: $lv dBFS');
    expect((lv[0] - lv[1]).abs(), lessThan(0.1), reason: 'the same on both sides: $lv');
    expect(lv[0], closeTo(-18.1, 0.6), reason: 'the standard downmix (-3 dB), not normalised: $lv');
    final lfe = await _film51(ffmpeg, dir, 'lfe-only.mkv', '0', tone);
    final quiet = await _play(mpvPath, ffmpeg, lfe, '$dir${_sep}lfe-only.wav');
    print('hall output, 5.1 LFE: $quiet dBFS');
    expect(quiet.every((db) => db < -100), isTrue, reason: 'no LFE in the stereo downmix: $quiet');
  }, skip: skip, timeout: const Timeout(Duration(minutes: 4)));

  test("a film moves from Inclusia's mapping to the hall output while it plays: no new load, the main track, stereo", () async {
    final film = await _quad(ffmpeg!, dir);
    final pipe = Platform.isWindows ? '\\\\.\\pipe\\ecoframes-show-player-it-p12l-$pid' : '${Directory.systemTemp.path}/p12l-$pid.sock';
    // Inclusia's 4-channel card's settings, the sound nowhere
    final p = await Process.start(mpvPath!, [
      '--no-config', '--idle=yes', '--vo=null', '--ao=null', '--hwdec=no', '--input-ipc-server=$pipe', //
      '--audio-channels=quad', '--audio-format=s16', '--audio-samplerate=48000', '--keep-open=always', '--terminal=no',
    ]);
    // (mpv blocks when its pipes and its events are not read)
    unawaited(p.stdout.drain<void>());
    unawaited(p.stderr.drain<void>());
    try {
      final ipc = MpvIpc(await connectMpv(pipe, timeout: const Duration(seconds: 30)), timeout: mpvIpcTimeout);
      final events = ipc.events.listen((_) {});
      const graph = '[aid1]pan=quad|c0=c0|c1=c0|c2=c0|c3=c0[ao]';
      await ipc.command(['loadfile', film, 'replace', -1, {'lavfi-complex': graph}]);
      final out = await pollProperty(ipc, 'audio-out-params', ready: (v) => v is Map && v['channels'] == 'quad');
      print('before: $out');
      final t0 = await pollProperty(ipc, 'time-pos', ready: (v) => v is num && v > 0.3);
      // what ShowEngine.moveSoundToHall sends (without the device: --ao=null here)
      await ipc.set('file-local-options/lavfi-complex', '');
      await ipc.set('file-local-options/af', '');
      await ipc.set('audio-exclusive', false);
      await ipc.set('audio-format', 'float');
      await ipc.set('audio-samplerate', 0);
      await ipc.set('audio-channels', 'stereo');
      await ipc.set('audio-normalize-downmix', false);
      await ipc.set('aid', 'no');
      await ipc.set('aid', 1);
      final after = await pollProperty(ipc, 'audio-out-params', ready: (v) => v is Map && v['channels'] == 'stereo');
      print('after: $after');
      expect((after! as Map)['format'], 'float');
      expect(await ipc.tryGet('lavfi-complex'), '');
      final t1 = await pollProperty(ipc, 'time-pos', ready: (v) => v is num && v > (t0! as num) + 0.5);
      expect(t1, isNotNull, reason: 'the film goes on');
      expect(await ipc.tryGet('playlist-pos'), 0, reason: 'the same file, never loaded again');
      await events.cancel();
      await ipc.command(['quit']);
      await ipc.close();
    } finally {
      p.kill();
      await p.exitCode.timeout(const Duration(seconds: 10), onTimeout: () => -1);
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 2)));
}
