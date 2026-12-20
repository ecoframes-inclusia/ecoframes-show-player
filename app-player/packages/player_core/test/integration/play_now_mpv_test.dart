// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.28.0 (P11t) against the real pinned mpv (C:\tools\mpv, read only): PLAY NOW over a playing film
/// (a request of 2026-10-06). The film fades to black and silence (mpv's contrast and
/// volume falling while it plays), stops, the chosen film plays from its in point faded in from
/// black, its audio check passes; the levels are normal again for every later film (a film loaded
/// without fades after PLAY NOW plays at contrast 0 and volume 100: the manual fade's levels are not
/// a film's per-file options, so the engine puts them back itself).
///
/// As intermission_mpv_test.dart: `--ao=null`, `--vo=null`, `--hwdec=no`; clips made with ffmpeg in
/// the build root; every read of mpv polled (a busy PC, P11m). Skipped without mpv or ffmpeg.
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
  if (File(p).existsSync()) return p;
  try {
    return Process.runSync('ffmpeg', ['-version']).exitCode == 0 ? 'ffmpeg' : null;
  } catch (_) {
    return null;
  }
}

final _sep = Platform.pathSeparator;

Future<String> _media(String ffmpeg) async {
  final root = Platform.environment['AURACAST_BUILD_ROOT'];
  final dir = Directory(root != null ? '$root${_sep}media${_sep}player-it-p11t' : '${Directory.systemTemp.path}${_sep}player-it-p11t');
  await dir.create(recursive: true);
  Future<void> make(String name, List<String> args) async {
    final f = File('${dir.path}$_sep$name');
    if (f.existsSync()) return;
    final r = await Process.run(ffmpeg, ['-hide_banner', '-loglevel', 'error', '-y', ...args, f.path]);
    if (r.exitCode != 0) throw StateError('ffmpeg $name: ${r.stderr}');
  }

  // Two 30 s films in the masters' format: 25 fps, quad s16 48 kHz FLAC (two tones to tell them apart).
  for (final (name, hz) in [('a.mkv', 440), ('b.mkv', 660)]) {
    await make(name, [
      '-f', 'lavfi', '-i', 'testsrc2=size=320x180:rate=25:duration=30', //
      '-f', 'lavfi', '-i', 'sine=frequency=$hz:sample_rate=48000:duration=30',
      '-filter_complex', '[1:a]pan=quad|c0=c0|c1=c0|c2=c0|c3=c0[a]',
      '-map', '0:v', '-map', '[a]', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'flac', '-sample_fmt', 's16',
    ]);
  }
  await make('holding.png', ['-f', 'lavfi', '-i', 'color=c=0x1F3B6B:s=320x180', '-frames:v', '1']);
  return dir.resolveSymbolicLinksSync();
}

void main() {
  final mpvPath = _mpv();
  final ffmpeg = _ffmpeg();
  final skip = mpvPath == null ? 'the pinned mpv is not installed' : (ffmpeg == null ? 'no ffmpeg' : false);

  late String media;
  late Directory state;
  final pipe = Platform.isWindows
      ? '\\\\.\\pipe\\ecoframes-show-player-it-p11t-$pid'
      : '${Directory.systemTemp.path}/ecoframes-show-player-it-p11t-$pid.sock';
  MpvSupervisor? sup;
  late ShowEngine engine;
  final events = <ShowEvent>[];

  MpvIpc ipc() => sup!.ipc!;
  /// [until], its timeout naming the engine's state and alarms (0.42.0: what a loaded run saw).
  Future<void> waitState(bool Function() cond, String what) async {
    try {
      await until(cond, what);
    } on TimeoutException catch (e) {
      final s = engine.state;
      throw TimeoutException('${e.message}; the engine: ${s.output.name}, item ${s.itemIndex}, playing ${s.filmPlaying}, '
          'at ${s.position}, alarms ${[for (final a in s.alarms) a.en]}', e.duration);
    }
  }

  Future<num?> prop(String name) async {
    final v = await ipc().tryGet(name);
    return v is num ? v : null;
  }

  Future<Object?> settles(String name, num value) => pollProperty(ipc(), name, ready: (v) => v is num && v == value);

  setUpAll(() async {
    if (skip != false) return;
    media = await _media(ffmpeg!);
    state = await Directory.systemTemp.createTemp('player-it-p11t');
    final show = Show(
      title: 'p11t',
      audio: const AudioConfig(output: AudioOutput.none, channels: 4),
      projector: const ProjectorConfig(fullscreen: false),
      sync: const SyncConfig(presentationMs: 500, projectorLagMs: 60),
      holdingPicture: 'holding.png',
      baseDir: media,
      items: const [
        ShowItem(id: 'a', film: 'a.mkv', title: 'Alpha'),
        ShowItem(id: 'b', film: 'b.mkv', title: 'Beta', inS: 2),
      ],
    );
    engine = ShowEngine(show: show);
    engine.events.listen(events.add);
    final s = MpvSupervisor(mpvPath: mpvPath!, stateDir: state.path, connectTimeout: const Duration(seconds: 15), ipcTimeout: mpvIpcTimeout);
    s.statusStream.listen(engine.setEngineStatus);
    s.onConnected = (ipc, reattached) => engine.bind(ipc, reattached: reattached);
    sup = s;
    await s.start(MpvLaunchConfig(
      ipcPath: pipe,
      logFile: '${state.path}${_sep}mpv.log',
      audio: show.audio,
      projector: show.projector,
      leadMs: 440,
      extraArgs: const ['--vo=null', '--hwdec=no'],
    ));
    await waitState(() => engine.state.output == Output.holding, 'the holding picture');
  });

  tearDownAll(() async {
    await sup?.shutdown();
    await engine.dispose();
    if (skip == false) {
      try {
        await state.delete(recursive: true);
      } catch (_) {}
    }
  });

  test('over a playing film: it fades out and stops; Beta plays from its in point, faded in; its audio check passes', () async {
    await engine.cue(0, play: true);
    await waitState(() => engine.state.filmPlaying, 'Alpha playing');
    await waitState(() => engine.state.position > 3, 'Alpha at 3 s');
    final f = engine.playNow(1, fadeOutS: 1);
    var darkest = 0, quietest = 100;
    while (engine.state.output == Output.film && engine.state.itemIndex == 0) {
      final c = (await prop('contrast'))?.toInt() ?? 0, v = (await prop('volume'))?.toInt() ?? 100;
      if (c < darkest) darkest = c;
      if (v < quietest) quietest = v;
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    await f;
    expect(darkest, lessThan(-60), reason: 'the picture faded');
    expect(quietest, lessThan(40), reason: 'the sound faded');
    final cut = events.singleWhere((e) => e.type == ShowEvent.playNow);
    expect(cut.data['to'], 'b');
    await waitState(() => engine.state.filmPlaying && engine.state.itemIndex == 1, 'Beta playing');
    final beta = '$media${_sep}b.mkv';
    expect(await pollProperty(ipc(), 'path', ready: (p) => p == beta), beta);
    final c1 = (await prop('contrast'))!, p1 = (await prop('time-pos'))!.toDouble();
    expect(p1, inInclusiveRange(1.5, 5), reason: 'from its in point (2 s; mpv the lead before it, the in point''s frame held: 0.57.8)');
    expect(engine.state.position, greaterThanOrEqualTo(1.99), reason: 'the operator sees the in point, never less');
    expect(c1, p1 < 2.4 ? lessThan(-40) : lessThanOrEqualTo(0), reason: 'faded in from black: contrast $c1 at $p1');
    await waitState(() => engine.state.position > 3.5, 'its fade in');
    expect(await settles('contrast', 0), 0);
    expect(await settles('volume', 100), 100);
    expect(events.lastWhere((e) => e.type == ShowEvent.started).data['mode'], 'play_now');
    // The audio check after the load (no "the volume is ..." alarm: P11m's race); 0.42.0: Beta's own check,
    // waited for, not the last one after a fixed 500 ms.
    await waitState(() => events.any((e) => e.type == ShowEvent.audioCheck && e.item == 1), "Beta's audio check");
    expect(events.lastWhere((e) => e.type == ShowEvent.audioCheck && e.item == 1).data['problems'], anyOf(isNull, isEmpty));
  }, skip: skip);

  test('after PLAY NOW a film without fades plays at full picture and sound', () async {
    await engine.stopToBlack();
    await engine.cue(0, play: true);
    await waitState(() => engine.state.filmPlaying && engine.state.itemIndex == 0, 'Alpha again');
    await waitState(() => engine.state.position > 1, 'Alpha at 1 s');
    expect(await settles('contrast', 0), 0);
    expect(await settles('volume', 100), 100);
    await engine.stopToBlack();
  }, skip: skip);
}
