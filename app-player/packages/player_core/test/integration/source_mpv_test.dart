// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The source viewer's engine on the pinned mpv 0.40.0 (P11b, the design notes of the player "Version 0.13.0
/// (P11b)"): a film opened at its in point, frame steps and frame-accurate seeks, J K L, the light
/// shuttle forwards and backwards, below-normal priority, the sound off (`--aid=no`), mpv gone after
/// shutdown. Headless (`--vo=null`, `--ao=null`): no window, no sound. The clip is made by ffmpeg in
/// the build root (25 fps, a keyframe every 2 s). Skipped without mpv or ffmpeg.
@Tags(['mpv'])
library;

import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'mpv_wait.dart' show loadTimeout, mpvIpcTimeout, untilAsync;

final _sep = Platform.pathSeparator;

String? _mpv() {
  final env = Platform.environment['AURACAST_MPV'];
  if (env != null && File(env).existsSync()) return env;
  const pinned = r'C:\tools\mpv-0.40.0\mpv.exe';
  return File(pinned).existsSync() ? pinned : null;
}

String? _ffmpeg() {
  const p = r'C:\Program Files\ffmpeg\bin\ffmpeg.exe';
  if (File(p).existsSync()) return p;
  try {
    return Process.runSync('ffmpeg', ['-version']).exitCode == 0 ? 'ffmpeg' : null;
  } catch (_) {
    return null;
  }
}

void main() {
  final mpv = _mpv(), ffmpeg = _ffmpeg();
  final skip = mpv == null ? 'the pinned mpv is not installed' : (ffmpeg == null ? 'no ffmpeg' : false);
  final root = Platform.environment['AURACAST_BUILD_ROOT'];
  final dir = Directory(root != null ? '$root${_sep}media${_sep}source-mpv' : '${Directory.systemTemp.path}${_sep}source-mpv');
  late SourceEngine src;
  late String film;

  setUpAll(() async {
    if (skip != false) return;
    await dir.create(recursive: true);
    final f = File('${dir.path}${_sep}src25.mkv');
    if (!f.existsSync()) {
      final r = await Process.run(ffmpeg!, [
        '-hide_banner', '-loglevel', 'error', '-y', //
        '-f', 'lavfi', '-i', 'testsrc2=size=640x360:rate=25:duration=12',
        '-f', 'lavfi', '-i', 'sine=frequency=440:sample_rate=48000:duration=12',
        '-c:v', 'libx264', '-preset', 'veryfast', '-g', '50', '-pix_fmt', 'yuv420p', '-c:a', 'flac', f.path,
      ]);
      if (r.exitCode != 0) throw StateError('ffmpeg: ${r.stderr}');
    }
    film = f.path;
  });

  setUp(() {
    if (skip != false) return;
    // 0.24.0 (our loaded gates of 2026-10-05): no hardware decoding (mpv stalled in the d3d11
    // setup while two firmware builds ran) and mpv's answers given the tests' generous bound.
    src = SourceEngine(
      mpvPath: mpv!,
      answerTimeout: mpvIpcTimeout,
      connectTimeout: loadTimeout,
      launch: () => SourceLaunch(
        ipcPath: '\\\\.\\pipe\\ecoframes-source-mpv-test-$pid',
        logFile: '${dir.path}${_sep}mpv-source.log',
        extraArgs: const ['--vo=null', '--hwdec=no'],
      ),
    );
  });
  tearDown(() async {
    if (skip == false) await src.dispose();
  });

  Future<void> until(bool Function() cond, {Duration timeout = loadTimeout}) async {
    final sw = Stopwatch()..start();
    while (!cond()) {
      if (sw.elapsed > timeout) throw StateError('not within $timeout: ${src.state.position} ${src.state.speed}');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  test('opened at its in point; frames, exact seeks, J K L, the light shuttle; below normal; gone after shutdown', () async {
    await src.open(film, itemId: 'a', title: 'A', inS: 2, outS: 10);
    final pidOf = src.pid!;
    if (Platform.isWindows) {
      // (read until Windows answers: on a loaded PC the first read right after the start came back empty)
      var prio = '';
      await untilAsync(() async {
        final r = await Process.run('powershell', ['-NoProfile', '-Command', '(Get-Process -Id $pidOf).PriorityClass']);
        prio = (r.stdout as String).trim();
        return prio.isNotEmpty;
      }, "the viewer's priority");
      expect(prio, 'BelowNormal', reason: 'the program and the USB sound first');
      // 0.24.0 (our loaded gates of 2026-10-05): checked, the test's mpv then runs at normal
      // priority, else a firmware build (every core busy at normal priority) starves it and the
      // timings below say nothing about the viewer. The app keeps it below normal.
      await Process.run('powershell', ['-NoProfile', '-Command', '(Get-Process -Id $pidOf).PriorityClass = "Normal"']);
    }
    await until(() => src.state.duration != null && src.state.rate != null);
    expect(src.state.health, SourceHealth.ready);
    expect(src.state.rate, FrameRate.fps25);
    expect(src.state.position, closeTo(2, 0.001), reason: 'opened at the in point');
    // One frame forward and back: exactly 1/25 s.
    // (0.24.0: on a PC at 100 % the first frame-step right after the open was lost once, mpv still
    // finishing its seek to the in point: pressed again after 10 s, as an operator would)
    await src.step(1);
    try {
      await until(() => (src.state.position - 2.04).abs() < 0.001, timeout: const Duration(seconds: 10));
    } on StateError {
      await src.step(1);
      await until(() => (src.state.position - 2.04).abs() < 0.001);
    }
    await src.step(-1);
    await until(() => (src.state.position - 2.0).abs() < 0.001);
    // Exact seeks land on the frame's start.
    // (polled: on a loaded PC mpv's new position can come after the seek's answer; 0.24.0)
    await src.seekTo(3.3333);
    await until(() => (src.state.position - 3.32).abs() < 0.0005);
    await src.seekBy(1);
    await until(() => (src.state.position - 4.32).abs() < 0.0005);
    // A fast seek (a drag): the keyframe before; the exact frame when let go.
    // (while it seeks mpv reports the target; then where it landed)
    await src.seekTo(7.3, fast: true);
    await until(() => (src.state.position - 6.0).abs() < 0.05);
    await src.seekTo(7.3);
    await until(() => (src.state.position - 7.28).abs() < 0.0005);
    // L: plays at 1x; K stops.
    await src.setSpeed(1);
    final at = src.state.position;
    await until(() => src.state.position > at + 0.2);
    await src.setSpeed(0);
    expect(src.state.position, greaterThan(at + 0.2));
    // Light (a film on the projector): 4x is a shuttle of keyframe seeks, mpv stays paused.
    src.setLight(true);
    await src.seekTo(1);
    await src.setSpeed(4);
    expect(await _paused(src), isTrue, reason: 'no decoding of every frame at 4x while a film plays to the audience');
    await until(() => src.state.position >= 2.9);
    await src.setSpeed(0);
    // J at 1x: exact seeks backwards, down to the start.
    await src.seekTo(1.0);
    await src.setSpeed(-1);
    await until(() => src.state.speed == 0);
    expect(src.state.position, closeTo(0, 0.001));
    // The sound stays off (no laptop output in the test: --ao=null, --aid=no).
    expect(src.state.soundOn, isFalse);
    await src.shutdown();
    await until(() => !const SystemProcessProbe().isAlive(pidOf));
    expect(const SystemProcessProbe().isAlive(pidOf), isFalse, reason: 'the source viewer\'s mpv quits with it');
  }, skip: skip, timeout: const Timeout(Duration(minutes: 5)));
}

/// mpv's own pause while the shuttle runs (it keeps mpv paused and seeks).
Future<bool> _paused(SourceEngine src) async {
  await Future<void>.delayed(const Duration(milliseconds: 200));
  return src.state.playing && await src.read('pause') == true;
}
