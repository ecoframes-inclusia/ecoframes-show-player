// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.45.0 (P12n) against the real pinned mpv 0.40.0 (C:\tools\mpv, read only) and ffmpeg: every sound on the hall
/// output and the venue's level and screen, as mpv does them. The music in the hall's layout (a stereo track on
/// the front pair of a 5.1 output, nothing on the centre, the LFE or the surrounds; a mono one on both sides of a
/// stereo output); an announcement mixed over the music in the hall's layout (the voice on the centre of 5.1);
/// the venue's level as mpv's volume-gain (-6 dB measured) and, above 0 dB, the limiter holding the peaks at
/// -1 dBFS (+6 dB on a -3 dBFS tone would be +3 dBFS); the screen's margins and the crop of a wider film taken by
/// mpv (in a window with PLAYER_MPV_WINDOW=1: where the picture lands). The sound goes to a file (`--ao=pcm`), never
/// to a card; `--vo=null` (no window) unless asked.
@Tags(['mpv'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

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
final _window = Platform.environment['PLAYER_MPV_WINDOW'] == '1';

Future<String> _dir() async {
  final root = Platform.environment['AURACAST_BUILD_ROOT'];
  final d = Directory(root != null ? '$root${_sep}media${_sep}player-it-p12n' : '${Directory.systemTemp.path}${_sep}player-it-p12n');
  await d.create(recursive: true);
  return d.resolveSymbolicLinksSync();
}

/// An audio file made by ffmpeg from an `aevalsrc` expression list ([layout]: stereo, mono, ...), [s] seconds.
Future<String> _audio(String ffmpeg, String dir, String name, String exprs, String layout, {int s = 4}) async {
  final path = '$dir$_sep$name';
  if (File(path).existsSync()) return path;
  final r = await Process.run(ffmpeg, [
    '-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'aevalsrc=$exprs:s=48000:c=$layout:d=$s', //
    '-c:a', 'pcm_s16le', path,
  ]);
  if (r.exitCode != 0) throw StateError('ffmpeg $name: ${r.stderr}');
  return path;
}

/// Each channel's RMS and peak (dBFS; -200 for silence) of the WAV [out], from ffmpeg's astats.
Future<List<({double rms, double peak})>> _levels(String ffmpeg, String out) async {
  final a = await Process.run(ffmpeg, ['-hide_banner', '-nostats', '-i', out, '-af', 'astats=measure_overall=none', '-f', 'null', '-'],
          stderrEncoding: utf8)
      .timeout(const Duration(minutes: 2));
  final res = <({double rms, double peak})>[];
  double? peak;
  for (final line in LineSplitter.split('${a.stderr}')) {
    final p = RegExp(r'Peak level dB: (-?[\d.]+|-inf)').firstMatch(line);
    if (p != null) peak = p[1] == '-inf' ? -200 : double.parse(p[1]!);
    final r = RegExp(r'RMS level dB: (-?[\d.]+|-inf)').firstMatch(line);
    if (r != null) res.add((rms: r[1] == '-inf' ? -200 : double.parse(r[1]!), peak: peak ?? -200));
  }
  return res;
}

/// mpv plays [file] to the WAV [out] with [args] (the hall output's: shared layout, float), [len] seconds.
Future<List<({double rms, double peak})>> _play(String mpv, String ffmpeg, String file, String out, List<String> args, {int len = 3}) async {
  if (File(out).existsSync()) File(out).deleteSync();
  final r = await runMpvBounded(mpv, [
    '--no-config', '--vo=null', '--hwdec=no', '--length=$len', '--msg-level=all=error', '--audio-normalize-downmix=no', //
    '--audio-format=float', ...args, '--ao=pcm', '--ao-pcm-file=$out', file,
  ], out);
  expect(File(out).existsSync(), isTrue, reason: 'mpv wrote no sound (exit ${r.exitCode}): ${r.stdout} ${r.stderr}');
  expect(r.stderr, isNot(contains('rror')), reason: 'mpv: ${r.stderr}');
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

  test('house music on a 5.1 hall output: a stereo track on the front pair only; a mono one on both sides of stereo', () async {
    final stereo = await _audio(ffmpeg!, dir, 'music-lr.wav', '0.25*sin(2*PI*440*t)|0.25*sin(2*PI*660*t)', 'stereo');
    final five = await _play(mpvPath!, ffmpeg, stereo, '$dir${_sep}music-51.wav', ['--audio-channels=5.1', '--af=${hallMusicFilter('5.1')}']);
    print('stereo music on 5.1: ${[for (final c in five) c.rms.toStringAsFixed(1)]} dBFS');
    expect(five.length, 6);
    expect(five[0].rms, closeTo(-15.05, 0.5), reason: 'the left at its own level');
    expect(five[1].rms, closeTo(-15.05, 0.5), reason: 'the right at its own level');
    expect(five.sublist(2).every((c) => c.rms < -100), isTrue, reason: 'nothing on the centre, the LFE, the surrounds: $five');
    final mono = await _audio(ffmpeg, dir, 'music-mono.wav', '0.25*sin(2*PI*440*t)', 'mono');
    final st = await _play(mpvPath, ffmpeg, mono, '$dir${_sep}music-mono-st.wav', ['--audio-channels=stereo', '--af=${hallMusicFilter('stereo')}']);
    print('mono music on stereo: ${[for (final c in st) c.rms.toStringAsFixed(1)]} dBFS');
    expect(st.length, 2);
    expect((st[0].rms - st[1].rms).abs(), lessThan(0.1));
    expect(st[0].rms, lessThan(-14), reason: 'never louder than the track');
  }, skip: skip, timeout: const Timeout(Duration(minutes: 4)));

  test('an announcement over the music on a 5.1 hall output: the voice on the centre, the music ducked on the front pair', () async {
    final music = await _audio(ffmpeg!, dir, 'duck-music.wav', '0.25*sin(2*PI*440*t)|0.25*sin(2*PI*440*t)', 'stereo', s: 6);
    // the voice as AnnouncementMaker makes it for 5.1 (hallOnly): the centre only
    final frames = 48000 * 2;
    final voice = Float64List.fromList([for (var i = 0; i < frames; i++) 0.3 * math.sin(2 * math.pi * 1000 * i / 48000)]);
    final wav = '$dir${_sep}voice-51.wav';
    File(wav).writeAsBytesSync(wavOfChannels(6, [null, null, voice, null, null, null]));
    final duck = duckFilter(wav, channels: 4, musicGain: 1, voiceS: 2, hallLayout: '5.1');
    final out = await _play(mpvPath!, ffmpeg, music, '$dir${_sep}duck-51.wav', ['--audio-channels=5.1', '--af=$duck,${hallMusicFilter('5.1')}']);
    print('announcement over music on 5.1: ${[for (final c in out) c.rms.toStringAsFixed(1)]} dBFS');
    expect(out.length, 6);
    expect(out[2].rms, greaterThan(-25), reason: 'the voice on the centre');
    expect(out[0].rms, greaterThan(-40), reason: 'the music on the left, ducked');
    expect(out[0].rms, lessThan(-15.5), reason: 'ducked under the voice');
    expect(out[3].rms, lessThan(-100), reason: 'nothing on the LFE');
  }, skip: skip, timeout: const Timeout(Duration(minutes: 4)));

  test("the venue's level: -6 dB measured; +6 dB with the limiter keeps a -3 dBFS tone's peaks at -1 dBFS", () async {
    final tone = await _audio(ffmpeg!, dir, 'tone-3db.wav', '0.7079*sin(2*PI*440*t)|0.7079*sin(2*PI*440*t)', 'stereo');
    final plain = await _play(mpvPath!, ffmpeg, tone, '$dir${_sep}gain-0.wav', ['--audio-channels=stereo']);
    final minus = await _play(mpvPath, ffmpeg, tone, '$dir${_sep}gain-m6.wav', ['--audio-channels=stereo', '--volume-gain=-6']);
    print('0 dB: peak ${plain[0].peak}, -6 dB: peak ${minus[0].peak}');
    expect(minus[0].peak - plain[0].peak, closeTo(-6, 0.2));
    final loud = await _play(mpvPath, ffmpeg, tone, '$dir${_sep}gain-p6.wav',
        ['--audio-channels=stereo', '--volume-gain-max=20', '--volume-gain=6', '--af=${hallAf(6)}']);
    print('+6 dB with the limiter: peaks ${[for (final c in loud) c.peak]} dBFS (without: about +3)');
    expect(loud.every((c) => c.peak <= -0.8), isTrue, reason: 'never above -1 dBFS (a little overshoot allowed): $loud');
    expect(loud.every((c) => c.peak > -2.5), isTrue, reason: 'the limiter holds the peaks near its ceiling: $loud');
    final unlimited = await _play(mpvPath, ffmpeg, tone, '$dir${_sep}gain-p6-nolim.wav', ['--audio-channels=stereo', '--volume-gain-max=20', '--volume-gain=6']);
    print('+6 dB without the limiter: peak ${unlimited[0].peak} dBFS');
    expect(unlimited[0].peak, greaterThan(2), reason: 'why the limiter is there');
  }, skip: skip, timeout: const Timeout(Duration(minutes: 4)));

  test("the screen: mpv takes the margins and a wider film's crop (in a window: where the picture lands)", () async {
    final film = '$dir${_sep}scope-2048x858.mkv';
    if (!File(film).existsSync()) {
      final r = await Process.run(ffmpeg!, [
        '-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc2=size=2048x858:rate=24:duration=4', //
        '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', film,
      ]);
      if (r.exitCode != 0) throw StateError('ffmpeg: ${r.stderr}');
    }
    final pipe = Platform.isWindows ? '\\\\.\\pipe\\ecoframes-show-player-it-p12n-$pid' : '${Directory.systemTemp.path}/p12n-$pid.sock';
    final p = await Process.start(mpvPath!, [
      '--no-config', '--idle=yes', '--ao=null', '--hwdec=no', '--input-ipc-server=$pipe', '--keep-open=always', '--terminal=no', '--pause', //
      if (_window) ...['--vo=gpu', '--force-window=yes', '--geometry=384x216-0-0', '--focus-on=never', '--no-border'] else '--vo=null',
    ]);
    unawaited(p.stdout.drain<void>());
    unawaited(p.stderr.drain<void>());
    try {
      final ipc = MpvIpc(await connectMpv(pipe, timeout: const Duration(seconds: 30)), timeout: mpvIpcTimeout);
      final events = ipc.events.listen((_) {});
      final fit = ScreenFit.fromTexts((k) => {'screen.ratio': '1.85', 'screen.scope_mode': 'crop'}[k]);
      final area = fit.area(16 / 9);
      await ipc.command(['loadfile', film, 'replace']);
      final vp = await pollProperty(ipc, 'video-params', ready: (v) => v is Map && v['w'] == 2048);
      print('video-params: $vp');
      final m = vp! as Map;
      final aspect = m['aspect'] is num ? (m['aspect'] as num).toDouble() : (m['w'] as num) / (m['h'] as num);
      final crop = fit.cropFor(width: 2048, height: 858, aspect: aspect, area: area);
      expect(crop, '1587x858+230+0');
      await ipc.set('video-margin-ratio-top', area.top);
      await ipc.set('video-margin-ratio-bottom', area.bottom);
      await ipc.set('video-crop', crop);
      expect(await ipc.tryGet('video-crop'), crop);
      expect(((await ipc.tryGet('video-margin-ratio-top'))! as num).toDouble(), closeTo(area.top, 1e-6));
      // (the picture's own shape after the crop: mpv reports it with a video output; --vo=null may report none)
      final out = await pollProperty(ipc, 'video-out-params',
          ready: (v) => v is Map && v['aspect'] is num && ((v['aspect'] as num) - 1.85).abs() < 0.01, timeout: const Duration(seconds: 5));
      print('video-out-params after the crop: $out');
      if (_window) expect(out, isNotNull, reason: 'the cropped picture is 1.85');
      if (_window) {
        final d = await pollProperty(ipc, 'osd-dimensions', ready: (v) => v is Map && v['w'] == 384 && (v['mt'] as num) <= 6);
        print('in a 384x216 window: $d');
        expect(d, isNotNull, reason: 'the 1.85 picture fills the 1.85 area (4 px at the top and bottom)');
      }
      await events.cancel();
      await ipc.command(['quit']);
      await ipc.close();
    } finally {
      p.kill();
      await p.exitCode.timeout(const Duration(seconds: 10), onTimeout: () => -1);
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 2)));
}
