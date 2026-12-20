// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.46.0 (P12q) against the real pinned mpv 0.40.0 (C:\tools\mpv, read only) and ffmpeg: an Inclusia restart where mpv
/// ends with the card (the test bench's series 3). The film plays, mpv is ended (as when its WASAPI device vanished), the
/// supervisor starts a new one with [MpvSupervisor.beforeRestart]'s config, [HubRestartWatch] follows a fake list of
/// Windows' outputs (the card gone, then back), and the film plays again from 5 s before where it was, from black
/// with a fade in. No card and no window here: mpv plays with `--ao=null` and `--vo=null` throughout (the watch is
/// told the show plays to Inclusia's card; what mpv does when a real card vanishes is the test bench's test).
@Tags(['mpv'])
library;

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

final _sep = Platform.pathSeparator;

Future<String> _dir() async {
  final root = Platform.environment['AURACAST_BUILD_ROOT'];
  final d = Directory(root != null ? '$root${_sep}media${_sep}player-it-p12q' : '${Directory.systemTemp.path}${_sep}player-it-p12q');
  await d.create(recursive: true);
  return d.resolveSymbolicLinksSync();
}

/// A 60 s quad film (a tone on USB 1).
Future<String> _film(String ffmpeg, String dir) async {
  final path = '$dir${_sep}quad60-v1.mkv';
  if (File(path).existsSync()) return path;
  final r = await Process.run(ffmpeg, [
    '-hide_banner', '-loglevel', 'error', '-y', //
    '-f', 'lavfi', '-i', 'testsrc2=size=320x180:rate=25:duration=60',
    '-f', 'lavfi', '-i', 'aevalsrc=0.25*sin(2*PI*440*t)|0|0|0:s=48000:c=quad:d=60',
    '-map', '0:v', '-map', '1:a', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'flac', '-sample_fmt', 's16', path,
  ]);
  if (r.exitCode != 0) throw StateError('ffmpeg quad60: ${r.stderr}');
  return path;
}

void main() {
  final mpvPath = _mpv();
  final ffmpeg = findFfmpegTool('ffmpeg');
  final skip = mpvPath == null ? 'the pinned mpv is not installed' : (ffmpeg == null ? 'no ffmpeg' : false);

  test('mpv ends with the card in a film; the card back: the film plays again 5 s back, from black', () async {
    final dir = await _dir();
    final film = await _film(ffmpeg!, dir);
    final state = await Directory.systemTemp.createTemp('player-it-p12q');
    final pipe = Platform.isWindows ? '\\\\.\\pipe\\ecoframes-show-player-it-p12q-$pid' : '${Directory.systemTemp.path}/p12q-$pid.sock';
    final show = Show(
      title: 'p12q',
      audio: const AudioConfig(output: AudioOutput.none, channels: 4),
      projector: const ProjectorConfig(fullscreen: false),
      baseDir: dir,
      items: [ShowItem(id: 'film', film: film.split(_sep).last, title: 'Film')],
    );
    final engine = ShowEngine(show: show);
    final watch = HubRestartWatch();
    // what the show plays to (the engine's audio is "none" here: no card at this desk)
    const hubAudio = AudioConfig(output: AudioOutput.hub, device: 'wasapi/{hub4}', channels: 4, deviceName: 'Inclusia Hub 4ch');
    const card = AudioEndpoint(id: 'wasapi/{hub4-new}', name: 'Speakers (Inclusia Hub 4ch)', usbId: '303A:8201', active: true);
    final restarts = <MpvLaunchConfig>[];
    final s = MpvSupervisor(mpvPath: mpvPath!, stateDir: state.path, connectTimeout: const Duration(seconds: 15), ipcTimeout: mpvIpcTimeout);
    s.statusStream.listen((st) {
      if (st.health == EngineHealth.lost) watch.engineLost(engine.state, DateTime.now().toUtc());
      engine.setEngineStatus(st);
    });
    // 0.46.3 (P12t): the test waits for the engine's bind of each new mpv, not only for "ready" (which comes first): on a
    // busy PC the restart below once quit the second mpv while the engine was still observing its properties
    final bound = <MpvIpc>[];
    s.onConnected = (ipc, reattached) async {
      await engine.bind(ipc, reattached: reattached);
      bound.add(ipc);
    };
    s.beforeRestart = (old) async {
      restarts.add(old);
      return old; // (the app's: --ao=null while the card is away; here it is --ao=null already)
    };
    List<HubRestartStep> look(List<AudioEndpoint> eps, {AudioConfig? mpvAudio}) => watch.look(eps,
        audio: hubAudio, st: engine.state, mpvReady: s.status.health == EngineHealth.ready && s.ipc != null, mpvAudio: mpvAudio, now: DateTime.now().toUtc());
    try {
      await s.start(MpvLaunchConfig(
          ipcPath: pipe, logFile: '${state.path}${_sep}mpv.log', audio: show.audio, projector: show.projector, extraArgs: const ['--vo=null']));
      await until(() => s.status.health == EngineHealth.ready && s.ipc != null, 'mpv ready');
      await engine.cue(0, play: true);
      await until(() => engine.state.filmPlaying && engine.state.position > 8, 'the film at 8 s');
      final firstPid = s.status.pid!;
      expect(look(const [card]), isEmpty);
      // the hub restarts: mpv ends with the card
      Process.killPid(firstPid);
      await until(() => restarts.isNotEmpty, 'the supervisor starting mpv again');
      final lostAt = watch.film?.position;
      await until(() => s.status.health == EngineHealth.ready && s.status.pid != firstPid && s.ipc != null, 'the new mpv');
      await until(() => bound.contains(s.ipc), 'the engine bound to the new mpv');
      await until(() => engine.state.output == Output.black || engine.state.output == Output.holding, 'the new mpv black');
      const none = AudioConfig(output: AudioOutput.none, channels: 4);
      expect(look(const [], mpvAudio: none), isEmpty);
      final gone = look(const [], mpvAudio: none);
      expect(watch.phase, HubRestartPhase.gone);
      final kept = watch.film!;
      expect(kept.position, greaterThan(8), reason: 'the film mpv was lost with (${lostAt ?? 'not yet'})');
      expect(gone.whereType<HubRestartBanner>().single.msg!.code, 'hub_restart.gone_film');
      // the card back: mpv started again "on it" (still --ao=null here), then the film resumes
      final back = look(const [card], mpvAudio: none);
      final m = back.whereType<HubRestartMpv>().single;
      expect(m.audio.device, 'wasapi/{hub4-new}');
      final secondPid = s.status.pid;
      await engine.changeOutputs(() => s.restartWith(MpvLaunchConfig(
          ipcPath: pipe, logFile: '${state.path}${_sep}mpv2.log', audio: show.audio, projector: show.projector, extraArgs: const ['--vo=null'])));
      await until(() => s.status.health == EngineHealth.ready && s.status.pid != secondPid && s.ipc != null, 'mpv started again on the card');
      await until(() => bound.contains(s.ipc), 'the engine bound to the mpv on the card');
      final done = look(const [card], mpvAudio: m.audio);
      final r = done.whereType<HubRestartResume>().single;
      expect(r.position, closeTo(kept.position - 5, 0.01));
      await engine.resumePlaying(r.film.index, r.position, fadeInS: r.fadeInS);
      await until(() => engine.state.filmPlaying && engine.state.position > r.position + 0.5, 'the film again');
      expect(engine.state.position, closeTo(r.position, 3.0), reason: 'from where it was, 5 s back');
      final contrast = await s.ipc!.get('contrast');
      expect(contrast, isA<num>());
      expect(engine.state.blackout, isFalse);
    } finally {
      await s.shutdown();
      await engine.dispose();
      try {
        await state.delete(recursive: true);
      } catch (_) {}
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 3)));
}
