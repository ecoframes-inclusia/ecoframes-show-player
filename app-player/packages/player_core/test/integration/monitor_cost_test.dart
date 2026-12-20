// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// What the confidence monitor costs (the design notes of the player "The confidence monitor"): the pinned
/// mpv plays a 1080p and a 2160p clip in a real window (gpu, `--ao=null`, `--video-sync=audio`) for
/// 20 s, once without and once with `screenshot-to-file <jpg> window` every second (on a connection
/// of its own); dropped frames, mpv's CPU time, the screenshots' latency and size, and how long a
/// small command on the engine's connection waits while a screenshot is taken (BLACKOUT must not
/// wait) are printed.
///
/// Opens mpv windows on the desktop, so it runs only on request:
///   $env:PLAYER_MONITOR_COST = '1'; dart test test\integration\monitor_cost_test.dart
/// (PLAYER_MONITOR_SIZE=1920x1080 for the window's size; 1280x720 by default.)
@Tags(['mpv'])
library;

import 'dart:async';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

final _sep = Platform.pathSeparator;

String? _mpv() {
  const pinned = r'C:\tools\mpv-0.40.0\mpv.exe';
  return File(pinned).existsSync() ? pinned : null;
}

String? _ffmpeg() {
  const p = r'C:\Program Files\ffmpeg\bin\ffmpeg.exe';
  return File(p).existsSync() ? p : null;
}

Future<double> _cpuMs(int pid) async {
  final r = await Process.run('powershell', ['-NoProfile', '-Command', '(Get-Process -Id $pid).TotalProcessorTime.TotalMilliseconds']);
  return double.parse((r.stdout as String).trim().replaceAll(',', '.'));
}

void main() {
  final mpv = _mpv(), ffmpeg = _ffmpeg();
  final skip = Platform.environment['PLAYER_MONITOR_COST'] != '1'
      ? 'set PLAYER_MONITOR_COST=1 (opens mpv windows)'
      : (mpv == null || ffmpeg == null ? 'no pinned mpv or ffmpeg' : false);
  final size = Platform.environment['PLAYER_MONITOR_SIZE'] ?? '1280x720';
  final root = Platform.environment['AURACAST_BUILD_ROOT'];
  final dir = Directory(root != null ? '$root${_sep}media${_sep}monitor-cost' : '${Directory.systemTemp.path}${_sep}monitor-cost');

  Future<String> clip(String name, String wh, int fps, int secs) async {
    final f = File('${dir.path}$_sep$name');
    if (f.existsSync()) return f.path;
    final r = await Process.run(ffmpeg!, [
      '-hide_banner', '-loglevel', 'error', '-y', //
      '-f', 'lavfi', '-i', 'testsrc2=size=$wh:rate=$fps:duration=$secs',
      '-f', 'lavfi', '-i', 'sine=frequency=440:sample_rate=48000:duration=$secs',
      '-filter_complex', '[1:a]pan=quad|c0=c0|c1=c0|c2=c0|c3=c0[a]',
      '-map', '0:v', '-map', '[a]', '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '20', '-pix_fmt', 'yuv420p',
      '-c:a', 'flac', '-sample_fmt', 's16', f.path,
    ]);
    if (r.exitCode != 0) throw StateError('ffmpeg: ${r.stderr}');
    return f.path;
  }

  /// One run: plays [film] for [secs] s; with [every] a window screenshot at that interval.
  Future<Map<String, Object?>> run(String film, {Duration? every, int secs = 20}) async {
    final pipe = '\\\\.\\pipe\\ecoframes-monitor-cost-$pid';
    final args = buildMpvArgs(MpvLaunchConfig(
      ipcPath: pipe,
      audio: const AudioConfig(output: AudioOutput.none, channels: 4),
      projector: const ProjectorConfig(fullscreen: false),
      extraArgs: ['--geometry=$size+0+0', '--screenshot-jpeg-quality=80'],
    ));
    final p = await Process.start(mpv!, args);
    final ipc = MpvIpc(await connectMpv(pipe, timeout: const Duration(seconds: 15)), timeout: const Duration(seconds: 10));
    // The monitor's own connection, as the app has it.
    final mon = MpvIpc(await connectMpv(pipe, timeout: const Duration(seconds: 5)), timeout: const Duration(seconds: 10));
    try {
      final restarted = Completer<void>();
      ipc.events.listen((e) {
        if (e.name == 'playback-restart' && !restarted.isCompleted) restarted.complete();
      });
      await ipc.command(['loadfile', film, 'replace', -1, {'pause': 'no'}]);
      await restarted.future.timeout(const Duration(seconds: 15));
      await Future<void>.delayed(const Duration(seconds: 2)); // settle: the first frames
      Future<int> geti(String n) async => ((await ipc.tryGet(n)) as num?)?.toInt() ?? 0;
      final drops0 = await geti('frame-drop-count'), dec0 = await geti('decoder-frame-drop-count');
      final delayed0 = await geti('vo-delayed-frame-count');
      final cpu0 = await _cpuMs(p.pid);
      final sw = Stopwatch()..start();
      final lat = <int>[];
      final probe = <int>[];
      var bytes = 0, failed = 0, n = 0;
      while (sw.elapsed < Duration(seconds: secs)) {
        if (every == null) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
          continue;
        }
        final shot = '${dir.path}${_sep}shot-${n++ % 2}.jpg';
        final t = Stopwatch()..start();
        final taking = mon.command(['screenshot-to-file', shot, 'window']);
        // While it is taken: a command as small as BLACKOUT's on the engine's connection.
        await Future<void>.delayed(const Duration(milliseconds: 5));
        final pt = Stopwatch()..start();
        await ipc.set('user-data/ecoframes/probe', '$n');
        probe.add(pt.elapsedMilliseconds);
        try {
          await taking;
          lat.add(t.elapsedMilliseconds);
          bytes = File(shot).lengthSync();
        } on MpvError {
          failed++;
        }
        final wait = every - t.elapsed;
        if (wait > Duration.zero) await Future<void>.delayed(wait);
      }
      final wall = sw.elapsedMilliseconds;
      final cpu = await _cpuMs(p.pid) - cpu0;
      final drops = await geti('frame-drop-count') - drops0;
      final dec = await geti('decoder-frame-drop-count') - dec0;
      final delayed = await geti('vo-delayed-frame-count') - delayed0;
      final params = await ipc.tryGet('video-params') as Map?;
      final first = lat.isEmpty ? null : lat.first;
      lat.sort();
      probe.sort();
      return {
        'film': '${params?['w']}x${params?['h']}',
        'window': size,
        'monitor': every == null ? 'off' : 'every ${every.inMilliseconds} ms',
        'drops': drops,
        'decoder_drops': dec,
        'vo_delayed': delayed,
        'cpu_pct': (cpu / wall * 100).toStringAsFixed(1),
        'hwdec': await ipc.tryGet('hwdec-current'),
        if (lat.isNotEmpty) 'shot_ms_median': lat[lat.length ~/ 2],
        if (lat.isNotEmpty) 'shot_ms_max': lat.last,
        if (lat.isNotEmpty) 'shot_kb': (bytes / 1024).round(),
        'shot_ms_first': ?first,
        if (probe.isNotEmpty) 'probe_ms_max': probe.last,
        'shots': lat.length,
        'failed': failed,
      };
    } finally {
      try {
        await ipc.command(['quit']);
      } catch (_) {}
      await ipc.close();
      await mon.close();
      await p.exitCode.timeout(const Duration(seconds: 10), onTimeout: () {
        p.kill();
        return -1;
      });
    }
  }

  test('the confidence monitor\'s cost: 1080p and 2160p, without and with a window screenshot every second', () async {
    await dir.create(recursive: true);
    final hd = await clip('hd25.mkv', '1920x1080', 25, 30);
    final uhd = await clip('uhd24.mkv', '3840x2160', 24, 30);
    final rows = <Map<String, Object?>>[];
    for (final film in [hd, uhd]) {
      for (final every in [null, const Duration(seconds: 1), null, const Duration(seconds: 1)]) {
        final r = await run(film, every: every);
        print(r);
        rows.add(r);
      }
    }
    print('| film | window | monitor | dropped (vo / decoder) | mpv CPU (% of one core) | shot first / median / max ms | '
        'shot KB | a command meanwhile, max ms |');
    for (final r in rows) {
      print('| ${r['film']} | ${r['window']} | ${r['monitor']} | ${r['drops']} / ${r['decoder_drops']} | '
          '${r['cpu_pct']} | ${r['shot_ms_first'] ?? '-'} / ${r['shot_ms_median'] ?? '-'} / ${r['shot_ms_max'] ?? '-'} | '
          '${r['shot_kb'] ?? '-'} | ${r['probe_ms_max'] ?? '-'} |');
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 10)));
}
