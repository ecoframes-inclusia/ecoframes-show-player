// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.45.1 (P12o) against the real pinned mpv 0.40.0 (C:\tools\mpv, read only): the confidence monitor while the
/// projector's window is minimized. The video takes on 0.45.0 saw a flat square (mpv drew the minimized window
/// 1 x 1 and the `window` picture was that frame); the monitor now takes the film's own picture (`subtitles`, at the
/// film's size) while mpv says its window is minimized, and the window's again when it comes back. Needs a real
/// window: runs with PLAYER_MPV_WINDOW=1 only (a 384 x 216 window at the screen's corner, no focus, no sound:
/// `--ao=null`), skipped otherwise (the gate runs without windows).
@Tags(['mpv'])
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'mpv_wait.dart';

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
  final d = Directory(root != null ? '$root${_sep}media${_sep}player-it-p12o' : '${Directory.systemTemp.path}${_sep}player-it-p12o');
  await d.create(recursive: true);
  return d.resolveSymbolicLinksSync();
}

/// A JPEG's width and height (its SOF0..SOF3 frame header), or null.
(int, int)? _jpegSize(Uint8List b) {
  var i = 2;
  while (i + 9 < b.length) {
    if (b[i] != 0xFF) return null;
    final m = b[i + 1];
    final len = (b[i + 2] << 8) | b[i + 3];
    if (m >= 0xC0 && m <= 0xC3) return ((b[i + 7] << 8) | b[i + 8], (b[i + 5] << 8) | b[i + 6]);
    i += 2 + len;
  }
  return null;
}

void main() {
  final mpvPath = _mpv();
  final ffmpeg = findFfmpegTool('ffmpeg');
  final skip = mpvPath == null
      ? 'the pinned mpv is not installed'
      : (ffmpeg == null ? 'no ffmpeg' : (_window ? null : 'needs a window: PLAYER_MPV_WINDOW=1'));

  test("minimized: the monitor shows the film's own picture (1920 x 1080), says so; the window's again after", () async {
    final dir = await _dir();
    final film = '$dir${_sep}hd-1920x1080.mkv';
    if (!File(film).existsSync()) {
      final r = await Process.run(ffmpeg!, [
        '-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc2=size=1920x1080:rate=25:duration=6', //
        '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', film,
      ]);
      if (r.exitCode != 0) throw StateError('ffmpeg: ${r.stderr}');
    }
    final pipe = Platform.isWindows ? '\\\\.\\pipe\\ecoframes-show-player-it-p12o-$pid' : '${Directory.systemTemp.path}/p12o-$pid.sock';
    final p = await Process.start(mpvPath!, [
      '--no-config', '--idle=yes', '--ao=null', '--hwdec=no', '--input-ipc-server=$pipe', '--keep-open=always', '--terminal=no', '--pause', //
      '--vo=gpu', '--force-window=yes', '--geometry=384x216-0-0', '--focus-on=never', '--no-border',
    ]);
    unawaited(p.stdout.drain<void>());
    unawaited(p.stderr.drain<void>());
    final shots = Directory('$dir${_sep}monitor');
    final m = ConfidenceMonitor(
      connect: () async => MpvIpc(await connectMpv(pipe, timeout: const Duration(seconds: 30)), timeout: mpvIpcTimeout),
      dir: shots.path,
      every: const Duration(milliseconds: 300),
      maxShot: const Duration(seconds: 5),
    );
    try {
      final ipc = MpvIpc(await connectMpv(pipe, timeout: const Duration(seconds: 30)), timeout: mpvIpcTimeout);
      await ipc.command(['loadfile', film, 'replace']);
      await pollProperty(ipc, 'video-params', ready: (v) => v is Map && v['w'] == 1920);
      await pollProperty(ipc, 'osd-dimensions', ready: (v) => v is Map && v['w'] == 384);
      await m.start();
      Future<MonitorFrame> frame(bool Function(MonitorFrame f) ok, String what) async {
        final sw = Stopwatch()..start();
        while (true) {
          final f = m.view.frame;
          if (f != null && f.bytes != null && ok(f)) return f;
          if (sw.elapsed > const Duration(seconds: 45)) fail('no picture: $what (${m.view.frame?.note ?? m.view.offReason})');
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      }

      final visible = await frame((f) => !f.minimized, 'the window');
      print('the window: ${_jpegSize(visible.bytes!)}');
      expect(_jpegSize(visible.bytes!), (384, 216));
      await ipc.set('window-minimized', true);
      expect(await pollProperty(ipc, 'window-minimized', ready: (v) => v == true), isTrue);
      print('minimized: osd-dimensions ${await ipc.tryGet('osd-dimensions')}');
      final min = await frame((f) => f.minimized, 'while minimized');
      print("minimized: ${_jpegSize(min.bytes!)} in ${min.ms} ms (${min.note})");
      expect(_jpegSize(min.bytes!), (1920, 1080), reason: "the film's own picture, not the window's");
      await ipc.set('window-minimized', false);
      await pollProperty(ipc, 'window-minimized', ready: (v) => v == false);
      final back = await frame((f) => !f.minimized, 'the window again');
      expect(_jpegSize(back.bytes!), (384, 216));
      await m.stop();
      await ipc.command(['quit']);
      await ipc.close();
    } finally {
      await m.dispose();
      p.kill();
      await p.exitCode.timeout(const Duration(seconds: 10), onTimeout: () => -1);
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 2)));
}
