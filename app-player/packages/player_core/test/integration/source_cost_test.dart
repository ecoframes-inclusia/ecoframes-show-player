// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// What the source viewer costs beside a film that plays to the audience (P11b, the design notes of the player
/// "Version 0.13.0 (P11b)"; the test bench of 2026-10-02 found that laptop load makes Windows skip USB
/// audio to the kit). The program: the pinned mpv with the player's own arguments playing a 1080p
/// clip in a real window (gpu, `--ao=null`). The source viewer: the SourceEngine (light: a film is
/// on the projector) in a window of its own, in turn paused, playing at 1x, shuttling at 8x and at
/// -1x, and scrubbed (a fast seek every 50 ms, then exact). Printed per case: the program's dropped
/// frames and CPU, the source's CPU (% of one core), both measured over the same seconds.
///
/// Opens two small mpv windows at the bottom right of the screen that never take the keyboard
/// (`--focus-on=never`), so it runs only on request:
///   $env:PLAYER_SOURCE_COST = '1'; dart test test\integration\source_cost_test.dart
@Tags(['mpv'])
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

final _sep = Platform.pathSeparator;

Future<double> _cpuMs(int pid) async {
  final r = await Process.run('powershell', ['-NoProfile', '-Command', '(Get-Process -Id $pid).TotalProcessorTime.TotalMilliseconds']);
  return double.parse((r.stdout as String).trim().replaceAll(',', '.'));
}

void main() {
  const mpv = r'C:\tools\mpv-0.40.0\mpv.exe';
  const ffmpeg = r'C:\Program Files\ffmpeg\bin\ffmpeg.exe';
  final skip = Platform.environment['PLAYER_SOURCE_COST'] != '1'
      ? 'set PLAYER_SOURCE_COST=1 (opens two small mpv windows)'
      : (!File(mpv).existsSync() || !File(ffmpeg).existsSync() ? 'no pinned mpv or ffmpeg' : false);
  final root = Platform.environment['AURACAST_BUILD_ROOT'];
  final dir = Directory(root != null ? '$root${_sep}media${_sep}source-cost' : '${Directory.systemTemp.path}${_sep}source-cost');
  const secs = 15;

  Future<String> clip(String name, int fps) async {
    final f = File('${dir.path}$_sep$name');
    if (f.existsSync()) return f.path;
    final r = await Process.run(ffmpeg, [
      '-hide_banner', '-loglevel', 'error', '-y', //
      '-f', 'lavfi', '-i', 'testsrc2=size=1920x1080:rate=$fps:duration=120',
      '-f', 'lavfi', '-i', 'sine=frequency=440:sample_rate=48000:duration=120',
      '-filter_complex', '[1:a]pan=quad|c0=c0|c1=c0|c2=c0|c3=c0[a]',
      '-map', '0:v', '-map', '[a]', '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '20', '-g', '${fps * 2}',
      '-pix_fmt', 'yuv420p', '-c:a', 'flac', '-sample_fmt', 's16', f.path,
    ]);
    if (r.exitCode != 0) throw StateError('ffmpeg: ${r.stderr}');
    return f.path;
  }

  test('the source viewer beside a playing program: paused, 1x, 8x, -1x, scrubbing', () async {
    await dir.create(recursive: true);
    final programFilm = await clip('program25.mkv', 25);
    final sourceFilm = await clip('source24.mkv', 24);
    final pipe = '\\\\.\\pipe\\ecoframes-source-cost-$pid';
    final p = await Process.start(
        mpv,
        buildMpvArgs(MpvLaunchConfig(
          ipcPath: pipe,
          audio: const AudioConfig(output: AudioOutput.none, channels: 4),
          projector: const ProjectorConfig(fullscreen: false),
          extraArgs: const ['--geometry=640x360-0-60', '--focus-on=never'],
        )));
    final ipc = MpvIpc(await connectMpv(pipe, timeout: const Duration(seconds: 15)), timeout: const Duration(seconds: 10));
    final src = SourceEngine(
      mpvPath: mpv,
      launch: () => SourceLaunch(
        ipcPath: '$pipe-source',
        // A window of its own here (the app's is inside the operator window: the same decoding and drawing).
        extraArgs: const ['--vo=gpu-next', '--force-window=yes', '--geometry=480x270-660-60', '--focus-on=never'],
      ),
    );
    final rows = <Map<String, Object?>>[];
    try {
      final restarted = Completer<void>();
      ipc.events.listen((e) {
        if (e.name == 'playback-restart' && !restarted.isCompleted) restarted.complete();
      });
      await ipc.command(['loadfile', programFilm, 'replace', -1, {'pause': 'no'}]);
      await restarted.future.timeout(const Duration(seconds: 15));
      await Future<void>.delayed(const Duration(seconds: 2));
      Future<int> drops() async =>
          (((await ipc.tryGet('frame-drop-count')) as num?)?.toInt() ?? 0) + (((await ipc.tryGet('decoder-frame-drop-count')) as num?)?.toInt() ?? 0);

      Future<void> measure(String name, Future<void> Function(Stopwatch sw) during) async {
        final d0 = await drops();
        final c0 = await _cpuMs(p.pid);
        final s0 = src.pid == null ? 0.0 : await _cpuMs(src.pid!);
        final sw = Stopwatch()..start();
        await during(sw);
        final wall = sw.elapsedMilliseconds;
        final c1 = await _cpuMs(p.pid);
        final s1 = src.pid == null ? 0.0 : await _cpuMs(src.pid!);
        rows.add({
          'case': name,
          'program_drops': await drops() - d0,
          'program_cpu': ((c1 - c0) / wall * 100).toStringAsFixed(1),
          'source_cpu': ((s1 - s0) / wall * 100).toStringAsFixed(1),
          'source_hwdec': await src.read('hwdec-current'),
        });
        print(rows.last);
      }

      Future<void> idle(Stopwatch sw) async {
        while (sw.elapsed < const Duration(seconds: secs)) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
      }

      await measure('program alone', idle);
      await src.open(sourceFilm, itemId: 's', title: 'S', inS: 30);
      src.setLight(true);
      final sw0 = Stopwatch()..start();
      while (src.state.duration == null && sw0.elapsed < const Duration(seconds: 15)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      await measure('+ source paused', idle);
      await src.setSpeed(1);
      await measure('+ source 1x (no sound)', idle);
      await src.setSpeed(0);
      await src.seekTo(10);
      await src.setSpeed(8);
      await measure('+ source 8x (light: keyframe shuttle)', (sw) async {
        while (sw.elapsed < const Duration(seconds: secs)) {
          if (src.state.speed == 0) await src.seekTo(10).then((_) => src.setSpeed(8));
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
      });
      await src.setSpeed(0);
      await src.seekTo(110);
      await src.setSpeed(-1);
      await measure('+ source -1x (exact shuttle)', (sw) async {
        while (sw.elapsed < const Duration(seconds: secs)) {
          if (src.state.speed == 0) await src.seekTo(110).then((_) => src.setSpeed(-1));
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
      });
      await src.setSpeed(0);
      final rnd = Random(7);
      await measure('+ source scrubbed (a fast seek every 50 ms, exact every 2 s)', (sw) async {
        var n = 0;
        while (sw.elapsed < const Duration(seconds: secs)) {
          n++;
          unawaited(src.seekTo(rnd.nextDouble() * 115, fast: n % 40 != 0));
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      });
      print('| case | program dropped frames | program CPU (% of one core) | source CPU (% of one core) | source hwdec |');
      for (final r in rows) {
        print('| ${r['case']} | ${r['program_drops']} | ${r['program_cpu']} | ${r['source_cpu']} | ${r['source_hwdec']} |');
      }
    } finally {
      await src.dispose();
      try {
        await ipc.command(['quit']);
      } catch (_) {}
      await ipc.close();
      await p.exitCode.timeout(const Duration(seconds: 10), onTimeout: () {
        p.kill();
        return -1;
      });
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 10)));
}
