// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.7 (2026-11-25 14:1x: back-to-back spots lost their first word) against the real pinned mpv: with
/// Inclusia's two new options (`--audio-stream-silence=yes`, `--audio-wait-open=1.0`) an item that ends with end action
/// next still hands over to the next one by itself, which plays from its start; mpv took both options. `--ao=null` and
/// `--vo=null` (never the hub's card): what the USB itself does is checked on the hub. Skipped without mpv or ffmpeg.
@Tags(['mpv'])
library;

import 'dart:async';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'mpv_wait.dart';

String? _mpv() {
  final env = Platform.environment['AURACAST_MPV'];
  if (env != null && File(env).existsSync()) return env;
  const pinned = r'C:\tools\mpv-0.40.0\mpv.exe';
  return File(pinned).existsSync() ? pinned : null;
}

String? _ffmpeg() {
  const p = r'C:\Program Files\ffmpeg\bin\ffmpeg.exe';
  return File(p).existsSync() ? p : null;
}

final _sep = Platform.pathSeparator;

Future<void> _until(bool Function() ok, String what, {Duration within = const Duration(seconds: 20)}) async {
  final sw = Stopwatch()..start();
  while (!ok()) {
    if (sw.elapsed > within) fail('waited ${within.inSeconds} s for $what');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  final mpvPath = _mpv();
  final ffmpeg = _ffmpeg();
  final skip = mpvPath == null ? 'the pinned mpv is not installed' : (ffmpeg == null ? 'no ffmpeg' : false);

  test('an end with end action next: the next spot starts by itself from its start; mpv has both options', () async {
    final root = Platform.environment['AURACAST_BUILD_ROOT'];
    final media = Directory(root != null ? '$root${_sep}media${_sep}player-run' : '${Directory.systemTemp.path}${_sep}player-run');
    await media.create(recursive: true);
    for (final (name, hz) in [('s1.mkv', 440), ('s2.mkv', 660)]) {
      final f = File('${media.path}$_sep$name');
      if (f.existsSync()) continue;
      final r = await Process.run(ffmpeg!, [
        '-hide_banner', '-loglevel', 'error', '-y', //
        '-f', 'lavfi', '-i', 'testsrc2=size=320x180:rate=25:duration=2',
        '-f', 'lavfi', '-i', 'sine=frequency=$hz:sample_rate=48000:duration=2',
        '-filter_complex', '[1:a]pan=quad|c0=c0|c1=c0|c2=c0|c3=c0[a]',
        '-map', '0:v', '-map', '[a]', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p',
        '-c:a', 'flac', '-sample_fmt', 's16', f.path,
      ]);
      if (r.exitCode != 0) fail('ffmpeg $name: ${r.stderr}');
    }
    final state = await Directory.systemTemp.createTemp('player-run-state');
    final show = Show(
      title: 'run',
      audio: const AudioConfig(output: AudioOutput.none, channels: 4),
      projector: const ProjectorConfig(fullscreen: false),
      baseDir: media.resolveSymbolicLinksSync(),
      items: const [
        ShowItem(id: 's1', film: 's1.mkv', endAction: EndAction.next),
        ShowItem(id: 's2', film: 's2.mkv', endAction: EndAction.hold),
      ],
    );
    final pipe = '\\\\.\\pipe\\ecoframes-show-player-run-$pid';
    final cfg = MpvLaunchConfig(
      ipcPath: pipe,
      logFile: '${state.path}${_sep}mpv.log',
      audio: show.audio,
      projector: show.projector,
      extraArgs: const ['--vo=null', '--hwdec=no', '--audio-stream-silence=yes', '--audio-wait-open=$usbWaitOpenS'],
    );
    final e = ShowEngine(show: show, subtitles: SubtitlePreparer(cacheDir: '${state.path}${_sep}subs'));
    final sup = MpvSupervisor(mpvPath: mpvPath!, stateDir: state.path, connectTimeout: const Duration(seconds: 15), ipcTimeout: mpvIpcTimeout);
    sup.statusStream.listen(e.setEngineStatus);
    sup.onConnected = (ipc, reattached) => e.bind(ipc, reattached: reattached);
    final runs = RunTransitions();
    final lines = <Map<String, Object?>>[];
    final sub = e.events.listen((ev) {
      final d = runs.onEvent(ev, DateTime.now(), usb: () => 'n/a', names: (i) => 'none');
      if (d != null) lines.add(d);
    });
    try {
      await sup.start(cfg);
      await _until(() => sup.ipc != null && e.state.engine.health == EngineHealth.ready, 'mpv');
      expect(await sup.ipc!.get('audio-stream-silence'), isTrue);
      expect(await sup.ipc!.get('audio-wait-open'), closeTo(1.0, 1e-9));
      await e.cue(0);
      await _until(() => e.state.duration != null, 'the first spot');
      final sw = Stopwatch()..start();
      await e.play();
      await _until(() => e.state.itemIndex == 0 && e.state.position > 0.2, 'the first spot moving');
      final firstMs = sw.elapsedMilliseconds;
      await _until(() => lines.isNotEmpty, 'the second spot started by itself', within: const Duration(seconds: 30));
      await _until(() => e.state.itemIndex == 1 && e.state.position > 0.3, 'the second spot moving');
      print('run: first sound after $firstMs ms (audio-wait-open on a new output), ${lines.single}');
      expect(lines.single['from'], 0);
      expect(lines.single['to'], 1);
      expect(lines.single['gap_ms'] as int, lessThan(3000), reason: 'no names, no hub: the next starts at once');
      await _until(() => e.state.ended, 'the second spot at its end', within: const Duration(seconds: 30));
      expect(e.state.itemIndex, 1, reason: 'hold: it stays');
    } finally {
      await sub.cancel();
      await sup.shutdown();
      await e.dispose();
      try {
        await state.delete(recursive: true);
      } catch (_) {}
    }
  }, skip: skip, timeout: const Timeout(Duration(seconds: 120)));
}
