// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.14.0 (P11c) against the real pinned mpv (C:\tools\mpv, read only): part 1's fade to black and
/// silence (mpv's contrast and volume falling as it plays, put back by mpv after the film), the
/// intermission slide with mpv's countdown, part 2 armed behind the slide 15 s before the end with
/// the audio check passing at volume 0, GO from black and the fade in, INTERMISSION NOW on a playing
/// film and its resume 5 s back, the house music on every channel of the card, and SMART CUT finding
/// a scene change and a quiet moment in a clip made for it.
///
/// As real_mpv_test.dart: `--ao=null`, `--vo=null` (PLAYER_MPV_WINDOW=1: a 320x180 window and
/// screenshots of the fade and of the countdown); clips made with ffmpeg in the build root. Skipped
/// without mpv or ffmpeg.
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
  final dir = Directory(root != null ? '$root${_sep}media${_sep}player-it-p11c' : '${Directory.systemTemp.path}${_sep}player-it-p11c');
  await dir.create(recursive: true);
  Future<void> make(String name, List<String> args) async {
    final f = File('${dir.path}$_sep$name');
    if (f.existsSync()) return;
    final r = await Process.run(ffmpeg, ['-hide_banner', '-loglevel', 'error', '-y', ...args, f.path]);
    if (r.exitCode != 0) throw StateError('ffmpeg $name: ${r.stderr}');
  }

  // A 20 s film in the masters' format: 25 fps, quad s16 48 kHz FLAC.
  await make('film.mkv', [
    '-f', 'lavfi', '-i', 'testsrc2=size=320x180:rate=25:duration=20', //
    '-f', 'lavfi', '-i', 'sine=frequency=440:sample_rate=48000:duration=20',
    '-filter_complex', '[1:a]pan=quad|c0=c0|c1=c0|c2=c0|c3=c0[a]',
    '-map', '0:v', '-map', '[a]', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'flac', '-sample_fmt', 's16',
  ]);
  // House music: stereo 44.1 kHz, two tones (left 300 Hz, right 500 Hz).
  await make('music.flac', [
    '-f', 'lavfi', '-i', 'sine=frequency=300:sample_rate=44100:duration=30', //
    '-f', 'lavfi', '-i', 'sine=frequency=500:sample_rate=44100:duration=30',
    '-filter_complex', '[0:a][1:a]amerge=inputs=2[a]', '-map', '[a]',
  ]);
  // SMART CUT's clip: a scene change at 6 s (test picture to red), the sound nearly silent 7.0..7.6 s.
  await make('cut.mkv', [
    '-f', 'lavfi', '-i', 'testsrc2=s=640x360:r=25:d=6', '-f', 'lavfi', '-i', 'color=c=red:s=640x360:r=25:d=6', //
    '-f', 'lavfi', '-i', 'sine=f=440:d=12:sample_rate=48000',
    '-filter_complex', "[0:v][1:v]concat=n=2:v=1:a=0[v];[2:a]volume='if(between(t,7,7.6),0.01,1)':eval=frame,pan=stereo|c0=c0|c1=c0[a]",
    '-map', '[v]', '-map', '[a]', '-c:v', 'libx264', '-preset', 'ultrafast', '-c:a', 'flac',
  ]);
  await make('holding.png', ['-f', 'lavfi', '-i', 'color=c=0x1F3B6B:s=320x180', '-frames:v', '1']);
  await make('ecoframes-intermission-it.png', ['-f', 'lavfi', '-i', 'color=c=0x101A2E:s=320x180', '-frames:v', '1']);
  return dir.resolveSymbolicLinksSync();
}

Future<void> _until(bool Function() cond, String what) => until(cond, what);

void main() {
  final mpvPath = _mpv();
  final ffmpeg = _ffmpeg();
  final skip = mpvPath == null ? 'the pinned mpv is not installed' : (ffmpeg == null ? 'no ffmpeg' : false);

  late String media;
  late Directory state;
  late Show show;
  var now = DateTime.utc(2026, 10, 3, 18, 30);
  final pipe = Platform.isWindows
      ? '\\\\.\\pipe\\ecoframes-show-player-it-p11c-$pid'
      : '${Directory.systemTemp.path}/ecoframes-show-player-it-p11c-$pid.sock';
  MpvSupervisor? sup;
  late ShowEngine engine;
  final events = <ShowEvent>[];

  MpvIpc ipc() => sup!.ipc!;
  Future<num?> prop(String name) async {
    final v = await ipc().tryGet(name);
    return v is num ? v : null;
  }

  /// [name] once it reached [value] (the engine sets the fade's end on its next tick; polled).
  Future<Object?> settles(String name, num value) => pollProperty(ipc(), name, ready: (v) => v is num && v == value);

  /// A screenshot of the window, its mean brightness 0..255 (window runs only); null otherwise.
  Future<double?> brightness(String name) async {
    if (!_window) return null;
    final p = '${state.path}$_sep$name.png';
    try {
      await ipc().command(['screenshot-to-file', p, 'window']);
    } on MpvError {
      return null;
    }
    // The PNG's size is enough to tell a black picture from a busy one; the mean is read by the
    // by-hand check (the design notes of the player, P11c tests). Here: its byte count as a proxy.
    return File(p).lengthSync().toDouble();
  }

  setUpAll(() async {
    if (skip != false) return;
    media = await _media(ffmpeg!);
    state = await Directory.systemTemp.createTemp('player-it-p11c');
    show = Show(
      title: 'p11c',
      audio: const AudioConfig(output: AudioOutput.none, channels: 4),
      projector: const ProjectorConfig(fullscreen: false),
      sync: const SyncConfig(presentationMs: 500, projectorLagMs: 60),
      holdingPicture: 'holding.png',
      baseDir: media,
      items: [
        const ShowItem(
            id: 'film',
            film: 'film.mkv',
            title: 'Film - Part 1/2',
            outS: 8,
            fadeOutS: 2,
            endAction: EndAction.next,
            split: SplitInfo(group: 'film', part: 1, of: 2, title: 'Film')),
        ShowItem.intermissionItem(id: 'film-intermission', config: const IntermissionConfig(lengthS: 60)),
        const ShowItem(
            id: 'film-part2',
            film: 'film.mkv',
            title: 'Film - Part 2/2',
            inS: 3,
            fadeInS: 2,
            endAction: EndAction.hold,
            split: SplitInfo(group: 'film', part: 2, of: 2, title: 'Film', cutS: 8)),
        ShowItem.intermissionItem(id: 'music', config: const IntermissionConfig(lengthS: 120, music: 'music.flac', musicVolume: 70)),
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
    await _until(() => engine.state.output == Output.holding, 'the holding picture');
  });

  tearDownAll(() async {
    await sup?.shutdown();
    await engine.dispose();
    if (skip == false && !_window) {
      try {
        await state.delete(recursive: true);
      } catch (_) {}
    }
  });

  test('part 1 fades to black and silence over its last 2 s; mpv puts both back for the slide', () async {
    await engine.cue(0, play: true);
    await _until(() => engine.state.filmPlaying, 'part 1 playing');
    final samples = <(double, int, int)>[];
    double? lit;
    while (engine.state.output == Output.film && !engine.state.ended) {
      final p = engine.state.position;
      final c = (await prop('contrast'))?.toInt(), v = (await prop('volume'))?.toInt();
      if (c != null && v != null) samples.add((p, c, v));
      if (p > 4.5 && p < 5 && lit == null) lit = await brightness('fade-before');
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
    final before = samples.where((s) => s.$1 < 5.4).toList();
    expect(before.every((s) => s.$2 == 0 && s.$3 == 100), isTrue, reason: 'no fade before the last 2 s (and the lead): $before');
    final mid = samples.where((s) => s.$1 > 6.6 && s.$1 < 7.2).toList();
    expect(mid, isNotEmpty);
    expect(mid.every((s) => s.$2 < -20 && s.$2 > -80), isTrue, reason: 'the picture half way: $mid');
    expect(mid.every((s) => s.$3 < s.$2 + 100), isTrue, reason: 'the sound ahead of the picture: $mid');
    final last = samples.last;
    expect(last.$2, lessThan(-85), reason: 'black at the end: $last');
    expect(last.$3, lessThan(10), reason: 'silent at the end: $last');
    print('fade: ${samples.length} samples, ${samples.where((s) => s.$1 >= 5.5).map((s) => '${s.$1.toStringAsFixed(2)}:${s.$2}/${s.$3}').join(' ')}');
    // The end action: the intermission, its slide, contrast and volume as normal again.
    await _until(() => engine.state.intermission != null, 'the intermission');
    expect(engine.state.output, Output.holding);
    // (the engine's state changes when it asks; mpv loads the slide in its own time: polled, P11m)
    final slide = '$media${_sep}ecoframes-intermission-it.png';
    expect(await pollProperty(ipc(), 'path', ready: (p) => p == slide), slide);
    expect(await settles('contrast', 0), 0);
    expect(await settles('volume', 100), 100);
  }, skip: skip);

  test('the countdown: mpv takes the overlay (and a window shows it over the slide)', () async {
    final withOverlay = await brightness('countdown');
    final r = await ipc().command(['osd-overlay', countdownOverlayId, 'ass-events', '{\\an5}test', 0, 0, 0, false, false]);
    expect(r, isA<Map<Object?, Object?>>().having((m) => m.isEmpty, 'empty answer', isTrue));
    // Put the engine's own countdown back.
    now = now.add(const Duration(seconds: 1));
    await engine.tick();
    if (withOverlay != null) print('window screenshot with the countdown: ${withOverlay.round()} bytes');
  }, skip: skip);

  test('15 s before the end part 2 is armed behind the slide, its audio check passing at volume 0; GO fades it in', () async {
    now = now.add(const Duration(seconds: 45));
    await engine.tick();
    await _until(() => engine.state.armed && engine.state.audioOk, 'part 2 armed with its audio check');
    expect(engine.state.alarms, isEmpty);
    expect(engine.state.intermission!.prepared, isTrue);
    expect(await prop('volume'), 0);
    expect(await prop('contrast'), 0, reason: 'the slide stays at full picture while armed');
    // A loaded PC (our gate, 2026-10-04) reported the track list seconds after the audio check.
    expect(await pollProperty(ipc(), 'current-tracks/video/albumart', ready: (v) => v == true), isTrue,
        reason: 'the slide is the picture');
    now = now.add(const Duration(seconds: 15));
    await engine.tick();
    expect(engine.state.intermission!.due, isTrue);
    expect(engine.state.filmPlaying, isFalse, reason: 'it waits for GO');
    final t0 = DateTime.now();
    await engine.play();
    final goMs = DateTime.now().difference(t0).inMilliseconds;
    await _until(() => engine.state.filmPlaying, 'part 2 playing');
    expect(engine.state.intermission, isNull);
    final c0 = await prop('contrast');
    // From black: -100 at its start; a loaded PC may see it a little into the 2 s fade.
    expect(c0, lessThan(-20), reason: 'from black: $c0');
    await _until(() => engine.state.position > 5.3, 'the fade in');
    expect(await settles('contrast', 0), 0);
    expect(await settles('volume', 100), 100);
    print('GO from the slide to the film: $goMs ms');
    // 0.29 s on a quiet PC; the bound only catches a GO that hangs (0.42.0: mpv's answers on a loaded PC).
    expect(goMs, lessThan(1500 + mpvIpcTimeout.inMilliseconds));
    expect(events.where((e) => e.type == ShowEvent.intermissionEnd).last.data['how'], 'go');
  }, skip: skip);

  test('INTERMISSION NOW: the film fades (1 s), stops, the slide; Resume now starts it 5 s back, faded in', () async {
    await _until(() => engine.state.position > 9, 'part 2 at 9 s');
    final f = engine.intermissionNow(lengthS: 60, fadeS: 1);
    var darkest = 0;
    while (engine.state.output == Output.film) {
      final c = (await prop('contrast'))?.toInt() ?? 0;
      if (c < darkest) darkest = c;
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    await f;
    expect(darkest, lessThan(-60), reason: 'it faded');
    final v = engine.state.intermission!;
    expect(v.unplanned, isTrue);
    final stop = events.lastWhere((e) => e.type == ShowEvent.intermissionNow).data['position']! as double;
    expect(v.resumeAt, closeTo(stop - 5, 0.01));
    expect(await prop('contrast'), 0);
    expect(await prop('volume'), 100);
    await engine.resumeIntermission();
    await _until(() => engine.state.filmPlaying, 'the film again');
    // Read together: where the film is and how far its 2 s fade in is (a loaded PC sees both later).
    final c1 = (await prop('contrast'))!, p1 = (await prop('time-pos'))!.toDouble();
    expect(p1, inInclusiveRange(stop - 5 - 0.5, stop - 5 + 2.5), reason: 'it resumed 5 s back');
    expect(c1, p1 < stop - 5 + 1 ? lessThan(-40) : lessThan(0), reason: 'faded in from black: contrast $c1 at $p1');
    await _until(() => engine.state.position > stop - 2.5, 'its fade in');
    expect(await settles('contrast', 0), 0);
    await engine.stopToBlack();
  }, skip: skip);

  test('house music: looped on every channel of the 4-channel card at its level, the slide as its picture', () async {
    await engine.cue(3);
    await _until(() => engine.state.intermission != null, 'the music intermission');
    // Polled, both: under load mpv opened the output before it reported the decoded sound.
    final out = await pollMap(ipc(), 'audio-out-params');
    final music = '$media${_sep}music.flac';
    expect(await pollProperty(ipc(), 'path', ready: (p) => p == music), music);
    expect(out?['channels'], 'quad');
    expect(out?['channel-count'], 4);
    expect(out?['samplerate'], 48000);
    // mpv reports the decoded sound before the filter (the file's stereo 44.1 kHz); the filter's pan
    // puts it on all four channels at 48 kHz (measured channel by channel with mpv's PCM output).
    final dec = await pollMap(ipc(), 'audio-params');
    expect(dec?['channels'], 'stereo');
    final af = await ipc().tryGet('af');
    expect('$af', contains('pan=quad'));
    expect(await prop('volume'), 70);
    expect('${await ipc().tryGet('loop-file')}', anyOf('inf', 'yes'));
    await engine.stopToBlack();
    expect(await settles('volume', 100), 100, reason: 'mpv put the volume back after the music');
  }, skip: skip);

  test('SMART CUT on the real mpv: the scene change at 6 s and the quiet moment at 7.0..7.6 s, around a cut at 5 s', () async {
    // The app's 30 s limit is for a show laptop at rest; under the gate's load it took 13..30+ s (P11k).
    // (0.24.0: at normal priority here, else a firmware build on every core starves it for minutes)
    final finder = CutFinder(mpvPath: mpvPath!, workDir: '${state.path}${_sep}cuts', timeout: const Duration(minutes: 2), belowNormal: false);
    final a = await finder.find('$media${_sep}cut.mkv', 5.0, rate: FrameRate.fps25);
    print('SMART CUT: ${a.took.inMilliseconds} ms, ${a.frames} frames, ${a.levels} levels: ${a.candidates}');
    expect(a.error, isNull);
    final kinds = {for (final c in a.candidates) c.kind: c};
    expect(kinds[CutKind.scene]?.cutS, 6.0);
    expect(kinds[CutKind.quiet]?.cutS, closeTo(7.3, 0.05));
    expect(kinds[CutKind.quiet]!.levelDb, lessThan(-50));
    expect(a.took, lessThan(const Duration(minutes: 2)));
  }, skip: skip);
}
