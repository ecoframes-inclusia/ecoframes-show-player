// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.18.0 against the real pinned mpv (C:\tools\mpv, read only), our test of 0.17.0 (2026-10-04):
/// INTERMISSION NOW with "starts by itself" and with GO, for a film with sound and one without (video
/// only, as the test films D:\test-films\*.mp4), and a split film without sound (part 1, the planned
/// intermission, part 2 by itself): the next film armed behind the slide 15 s before the end without
/// mpv's "no audio or video data played", then playing from 5 s before the stop. The clock of the
/// intermission is the test's; mpv plays in real time.
///
/// As real_mpv_test.dart: `--ao=null`, `--vo=null` (PLAYER_MPV_WINDOW=1: a 320x180 window); clips made
/// with ffmpeg in the build root. Skipped without mpv or ffmpeg.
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
final _window = Platform.environment['PLAYER_MPV_WINDOW'] == '1';

Future<String> _media(String ffmpeg) async {
  final root = Platform.environment['AURACAST_BUILD_ROOT'];
  final dir = Directory(root != null ? '$root${_sep}media${_sep}player-it-silent' : '${Directory.systemTemp.path}${_sep}player-it-silent');
  await dir.create(recursive: true);
  Future<void> make(String name, List<String> args) async {
    final f = File('${dir.path}$_sep$name');
    if (f.existsSync()) return;
    final r = await Process.run(ffmpeg, ['-hide_banner', '-loglevel', 'error', '-y', ...args, f.path]);
    if (r.exitCode != 0) throw StateError('ffmpeg $name: ${r.stderr}');
  }

  // A film with sound in the masters' format, and one without any sound track (H.264 in MP4 alone).
  await make('sound.mkv', [
    '-f', 'lavfi', '-i', 'testsrc2=size=320x180:rate=25:duration=40', //
    '-f', 'lavfi', '-i', 'sine=frequency=440:sample_rate=48000:duration=40',
    '-filter_complex', '[1:a]pan=quad|c0=c0|c1=c0|c2=c0|c3=c0[a]',
    '-map', '0:v', '-map', '[a]', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'flac', '-sample_fmt', 's16',
  ]);
  await make('silent.mp4', [
    '-f', 'lavfi', '-i', 'testsrc2=size=320x180:rate=25:duration=40', //
    '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p',
  ]);
  await make('holding.png', ['-f', 'lavfi', '-i', 'color=c=0x1F3B6B:s=320x180', '-frames:v', '1']);
  await make('ecoframes-intermission-it.png', ['-f', 'lavfi', '-i', 'color=c=0x101A2E:s=320x180', '-frames:v', '1']);
  return dir.resolveSymbolicLinksSync();
}


void main() {
  final mpvPath = _mpv();
  final ffmpeg = _ffmpeg();
  final skip = mpvPath == null ? 'the pinned mpv is not installed' : (ffmpeg == null ? 'no ffmpeg' : false);

  late String media;
  late Directory state;
  var now = DateTime.utc(2026, 10, 4, 3, 37);
  final pipe = Platform.isWindows
      ? '\\\\.\\pipe\\ecoframes-show-player-it-silent-$pid'
      : '${Directory.systemTemp.path}/ecoframes-show-player-it-silent-$pid.sock';
  MpvSupervisor? sup;
  late ShowEngine engine;
  final events = <ShowEvent>[];

  List<String> alarms() => [for (final a in engine.state.alarms) a.code];

  /// [until], its timeout naming the engine's state and alarms (P11m: what a loaded gate saw).
  Future<void> waitFor(bool Function() cond, String what) async {
    try {
      await until(cond, what);
    } on TimeoutException {
      final s = engine.state;
      throw TimeoutException('waiting for $what; the engine: ${s.output.name}, item ${s.itemIndex}, playing ${s.filmPlaying}, '
          'at ${s.position}, armed ${s.armedIndex}, alarms ${[for (final a in s.alarms) a.en]}; mpv: ${await sup?.ipc?.tryGet('path')}', mpvReadyTimeout);
    }
  }

  setUpAll(() async {
    if (skip != false) return;
    media = await _media(ffmpeg!);
    state = await Directory.systemTemp.createTemp('player-it-silent');
    final show = Show(
      title: 'silent',
      audio: const AudioConfig(output: AudioOutput.none, channels: 4),
      projector: const ProjectorConfig(fullscreen: false),
      sync: const SyncConfig(presentationMs: 500, projectorLagMs: 60),
      holdingPicture: 'holding.png',
      baseDir: media,
      items: [
        const ShowItem(id: 'sound', film: 'sound.mkv', title: 'With sound'),
        const ShowItem(id: 'silent', film: 'silent.mp4', title: 'Without sound'),
        const ShowItem(
            id: 'split',
            film: 'silent.mp4',
            title: 'Split - Part 1/2',
            outS: 4,
            endAction: EndAction.next,
            split: SplitInfo(group: 'split', part: 1, of: 2, title: 'Split')),
        ShowItem.intermissionItem(id: 'split-intermission', config: const IntermissionConfig(lengthS: 60, end: IntermissionEnd.auto)),
        const ShowItem(
            id: 'split-part2',
            film: 'silent.mp4',
            title: 'Split - Part 2/2',
            inS: 1,
            split: SplitInfo(group: 'split', part: 2, of: 2, title: 'Split', cutS: 4)),
      ],
    );
    engine = ShowEngine(show: show, clock: () => now)
      ..intermissionSlide = ((next) async => '$media${_sep}ecoframes-intermission-it.png');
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
      extraArgs: _window ? const ['--geometry=320x180+40+40', '--hwdec=no'] : const ['--vo=null', '--hwdec=no'], // (0.24.0: no d3d11 setup stall on a loaded PC)
    ));
    await waitFor(() => engine.state.output == Output.holding, 'the holding picture');
  });

  tearDownAll(() async {
    await sup?.shutdown();
    if (skip == false) {
      await engine.dispose();
      try {
        await state.delete(recursive: true);
      } catch (_) {}
    }
  });

  /// The intermission's clock [s] seconds before its end, and the engine's tick.
  Future<void> toRemaining(int s) async {
    now = engine.state.intermission!.endsUtc.subtract(Duration(seconds: s));
    await engine.tick();
  }

  for (final (index, label) in [(0, 'with sound'), (1, 'without sound')]) {
    for (final end in IntermissionEnd.values) {
      test('INTERMISSION NOW on a film $label, ${end.json}: armed behind the slide, then it plays from 5 s back', () async {
        engine.clearAlarms();
        await engine.stopToBlack();
        // mpv's idle after the stop, and a moment for its notice to reach the engine (P11m: polled,
        // then the 300 ms the test always gave it)
        await pollProperty(sup!.ipc!, 'idle-active', ready: (v) => v == true);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        await engine.cue(index, play: true);
        await waitFor(() => engine.state.filmPlaying && engine.state.position > 4, 'the film playing past 4 s');
        await engine.intermissionNow(lengthS: 60, end: end);
        await waitFor(() => engine.state.intermission != null && engine.state.output == Output.holding, 'the slide');
        final resume = engine.state.intermission!.resumeAt!;
        await toRemaining(14);
        await waitFor(() => engine.state.armedIndex == index, 'the film armed behind the slide');
        await Future<void>.delayed(const Duration(milliseconds: 600));
        expect(engine.state.armedIndex, index, reason: 'still armed: mpv found something to play');
        expect(alarms(), isNot(contains('engine.play_error')));
        if (index == 1) expect(alarms(), contains('engine.no_sound'));
        await toRemaining(0);
        if (end == IntermissionEnd.go) {
          await Future<void>.delayed(const Duration(milliseconds: 400));
          expect(engine.state.filmPlaying, isFalse, reason: 'GO waits for the operator');
          await engine.play();
        }
        await waitFor(() => engine.state.filmPlaying, 'the film playing again');
        final p0 = engine.state.position;
        expect(p0, closeTo(resume, 1.5));
        await waitFor(() => engine.state.position > p0 + 0.3, 'it plays on');
        expect(engine.state.intermission, isNull);
        expect(alarms(), isNot(contains('engine.intermission_auto')));
        expect(alarms(), isNot(contains('audio.no_output')));
      }, timeout: const Timeout(Duration(minutes: 5)));
    }
  }

  test('a split film without sound: part 1, the planned intermission, part 2 by itself', () async {
    engine.clearAlarms();
    await engine.stopToBlack();
    await pollProperty(sup!.ipc!, 'idle-active', ready: (v) => v == true);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await engine.cue(2, play: true);
    await waitFor(() => engine.state.intermission != null, 'part 1 ended into its intermission');
    await toRemaining(14);
    // (0.24.0: loaded, not only arming, before the test's clock jumps to the end: a show has 15 s for
    // it; on a loaded PC mpv takes several)
    await waitFor(() => engine.state.armedIndex == 4 && !engine.state.busy && engine.state.duration != null, 'part 2 armed and loaded');
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(engine.state.armedIndex, 4);
    await toRemaining(0);
    await waitFor(() => engine.state.filmPlaying && engine.state.itemIndex == 4, 'part 2 playing');
    expect(engine.state.position, closeTo(1, 1));
    expect(alarms(), isNot(contains('engine.play_error')));
    // BLACKOUT on a film without sound: dark by contrast, the film goes on (vid=no would end it)
    await engine.setBlackout(true);
    final p = engine.state.position;
    await waitFor(() => engine.state.position > p + 0.3, 'the film going on under BLACKOUT');
    expect(engine.state.ended, isFalse);
    expect(await sup!.ipc!.tryGet('contrast'), -100);
    await engine.setBlackout(false);
    expect(await sup!.ipc!.tryGet('contrast'), 0);
    await engine.stopToBlack();
  }, timeout: const Timeout(Duration(minutes: 5)));
}
