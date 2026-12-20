// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.45.2 (P12p) against the real pinned mpv 0.40.0 (C:\tools\mpv, read only): the end of a split film's part 1 into
/// its intermission, frame by frame. Our take on 0.45.1 (1A.mp4, 29..33 s) saw the two subtitle lines stay
/// on during the 2 s fade and on the black after it, and a film frame at full picture for about 2 frames between
/// the black and the intermission slide (mpv put the film's per-file `contrast` back when the slide's load ended
/// the film, and drew the film's last frame again before the slide's first). Here a second connection takes the
/// window's picture (`screenshot-to-file ... window`: what the projector shows, subtitles included) as fast as mpv
/// answers, from before the fade to after the slide; every picture after the fade's end must be black or the
/// slide, and no picture from the fade's start on may show subtitle text.
///
/// The film is a flat green picture (no white or yellow in it, faded or not), the subtitles white (bottom) and
/// yellow (top), the slide a flat dark blue: each picture is told apart by its pixels (decoded by ffmpeg). Needs a
/// real window: runs with PLAYER_MPV_WINDOW=1 only (a 320 x 180 window at the screen's corner, no focus, no sound:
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
const _w = 320, _h = 180;

Future<String> _media(String ffmpeg) async {
  final root = Platform.environment['AURACAST_BUILD_ROOT'];
  final dir = Directory(root != null ? '$root${_sep}media${_sep}player-it-p12p' : '${Directory.systemTemp.path}${_sep}player-it-p12p');
  await dir.create(recursive: true);
  Future<void> make(String name, List<String> args) async {
    final f = File('${dir.path}$_sep$name');
    if (f.existsSync()) return;
    final r = await Process.run(ffmpeg, ['-hide_banner', '-loglevel', 'error', '-y', ...args, f.path]);
    if (r.exitCode != 0) throw StateError('ffmpeg $name: ${r.stderr}');
  }

  // A 20 s film, flat green (its red channel stays low at every level of a fade), 25 fps, a quad FLAC track: the card's
  // 4 channels, so it plays as it is (no one-track graph, 0.41.0; that path is not what this test is about).
  await make('green-quad.mkv', [
    '-f', 'lavfi', '-i', 'color=c=0x20C020:s=${_w}x$_h:r=25:d=20', //
    '-f', 'lavfi', '-i', 'sine=frequency=440:sample_rate=48000:duration=20',
    '-filter_complex', '[1:a]pan=quad|c0=c0|c1=c0|c2=c0|c3=c0[a]',
    '-map', '0:v', '-map', '[a]', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'flac', '-sample_fmt', 's16',
  ]);
  await make('slide.png', ['-f', 'lavfi', '-i', 'color=c=0x101A2E:s=${_w}x$_h', '-frames:v', '1']);
  await make('holding.png', ['-f', 'lavfi', '-i', 'color=c=0x1F3B6B:s=${_w}x$_h', '-frames:v', '1']);
  // A new cue every second, so a cue begins on the black after the fade too (our take: "the next cue
  // appears on the black").
  String cues(String text) {
    final b = StringBuffer();
    String t(int s) => '00:00:${s.toString().padLeft(2, '0')},000';
    for (var s = 0; s < 20; s++) {
      b.write('${s + 1}\n${t(s)} --> ${t(s + 1)}\n$text $s\n\n');
    }
    return '$b';
  }

  File('${dir.path}${_sep}green.el.srt').writeAsStringSync(cues('BOTTOM LINE WWWW'));
  File('${dir.path}${_sep}green.en.srt').writeAsStringSync(cues('TOP LINE WWWW'));
  return dir.resolveSymbolicLinksSync();
}

/// One window picture: when it was asked for (ms from the test's clock) and the engine's state then.
class _Shot {
  _Shot(this.path, this.atMs, this.position, this.output, this.ended, this.why);
  final String path;
  final int atMs;
  final double position;
  final Output output;
  final bool ended;
  final String why;

  /// Pixels with red and green high (the white and yellow text; the green film and the slide have no such pixel).
  int text = 0;

  /// The mean of green minus red: the film at full picture about 160, black 0, the slide 10.
  double film = 0;

  double mean = 0;

  /// mpv had no picture to take (no video: its window black).
  bool none = false;

  String get kind => none ? 'none' : film > 40 ? 'film' : (mean < 6 ? 'black' : (film > 4 && film < 16 && mean > 15 ? 'slide' : 'dim'));

  @override
  String toString() => '$why ${atMs}ms@${position.toStringAsFixed(2)} ${output.name}${ended ? ' ended' : ''}: $kind '
      '(g-r ${film.toStringAsFixed(1)}, mean ${mean.toStringAsFixed(1)}, text $text)';
}

/// Decodes [s]'s PNG with ffmpeg to RGB and measures it.
Future<void> _measure(String ffmpeg, _Shot s) async {
  if (s.none) return;
  final r = await Process.run(ffmpeg, ['-hide_banner', '-loglevel', 'error', '-i', s.path, '-vf', 'scale=$_w:$_h', '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-'],
      stdoutEncoding: null);
  if (r.exitCode != 0) throw StateError('ffmpeg ${s.path}: ${r.stderr}');
  final b = r.stdout as Uint8List;
  var gr = 0, sum = 0;
  for (var i = 0; i + 2 < b.length; i += 3) {
    final red = b[i], g = b[i + 1], bl = b[i + 2];
    gr += g - red;
    sum += red + g + bl;
    if (red > 150 && g > 150) s.text++;
  }
  final n = b.length ~/ 3;
  s.film = gr / n;
  s.mean = sum / (3 * n);
}

void main() {
  final mpvPath = _mpv();
  final ffmpeg = findFfmpegTool('ffmpeg');
  final skip = mpvPath == null
      ? 'the pinned mpv is not installed'
      : (ffmpeg == null ? 'no ffmpeg' : (_window ? false : 'needs a window: PLAYER_MPV_WINDOW=1'));

  test('part 1 fades into its intermission: no subtitles from the fade on, no film frame after the black', () async {
    final media = await _media(ffmpeg!);
    final state = await Directory.systemTemp.createTemp('player-it-p12p');
    final shots = Directory('${state.path}${_sep}shots')..createSync();
    final pipe = Platform.isWindows ? '\\\\.\\pipe\\ecoframes-show-player-it-p12p-$pid' : '${Directory.systemTemp.path}/p12p-$pid.sock';
    final show = Show(
      title: 'p12p',
      audio: const AudioConfig(output: AudioOutput.none, channels: 4),
      projector: const ProjectorConfig(fullscreen: false),
      sync: const SyncConfig(presentationMs: 500, projectorLagMs: 0),
      holdingPicture: 'holding.png',
      baseDir: media,
      items: [
        const ShowItem(
            id: 'film',
            film: 'green-quad.mkv',
            title: 'Film - Part 1/2',
            subtitles: ['green.el.srt', 'green.en.srt'],
            subBottom: SubTrack(file: 0),
            subTop: SubTrack(file: 1),
            outS: 6,
            fadeOutS: 2,
            endAction: EndAction.next,
            split: SplitInfo(group: 'film', part: 1, of: 2, title: 'Film')),
        ShowItem.intermissionItem(id: 'film-intermission', config: const IntermissionConfig(lengthS: 60)),
        const ShowItem(
            id: 'film-part2',
            film: 'green-quad.mkv',
            title: 'Film - Part 2/2',
            subtitles: ['green.el.srt', 'green.en.srt'],
            subBottom: SubTrack(file: 0),
            subTop: SubTrack(file: 1),
            inS: 6,
            fadeInS: 2,
            endAction: EndAction.hold,
            split: SplitInfo(group: 'film', part: 2, of: 2, title: 'Film', cutS: 6)),
      ],
    );
    final engine = ShowEngine(show: show, subtitles: SubtitlePreparer(cacheDir: '${state.path}${_sep}subs'))
      ..intermissionSlide = ((next) async => '$media${_sep}slide.png');
    final s = MpvSupervisor(mpvPath: mpvPath!, stateDir: state.path, connectTimeout: const Duration(seconds: 15), ipcTimeout: mpvIpcTimeout);
    s.statusStream.listen(engine.setEngineStatus);
    s.onConnected = (ipc, reattached) => engine.bind(ipc, reattached: reattached);
    MpvIpc? mon;
    try {
      await s.start(MpvLaunchConfig(
        ipcPath: pipe,
        logFile: '${state.path}${_sep}mpv.log',
        audio: show.audio,
        projector: show.projector,
        leadMs: 0,
        extraArgs: const ['--geometry=${_w}x$_h-0-0', '--hwdec=no', '--focus-on=never', '--no-border'],
      ));
      await until(() => engine.state.output == Output.holding, 'the holding picture');
      mon = MpvIpc(await connectMpv(pipe, timeout: const Duration(seconds: 30)), timeout: mpvIpcTimeout);
      await engine.cue(0, play: true);
      await until(() => engine.state.filmPlaying, 'part 1 playing');
      await until(() => engine.state.position > 3.3, 'part 1 at 3.3 s');
      final clock = Stopwatch()..start();
      final taken = <_Shot>[];
      int? slideAt;
      var k = 0;
      Future<void> take(String why) async {
        final st = engine.state;
        final p = '${shots.path}${_sep}s${(k++).toString().padLeft(4, '0')}.png';
        final sh = _Shot(p, clock.elapsedMilliseconds, st.position, st.output, st.ended, why);
        try {
          await mon!.command(['screenshot-to-file', p, 'window']);
        } on MpvError {
          // mpv has no picture to take: no video track (the film's picture off before the slide: a black window)
          taken.add(sh..none = true);
          return;
        }
        if (File(p).existsSync()) taken.add(sh);
      }

      // The moments a stray frame can show: the film's end and the slide's load (mpv's events, a burst each), as well
      // as the loop's pictures (about one per 0.1 s).
      final burst = mon.events.listen((e) {
        if (const {'end-file', 'start-file', 'file-loaded', 'playback-restart', 'video-reconfig'}.contains(e.name)) {
          for (var j = 0; j < 3; j++) {
            unawaited(take(e.name));
          }
        }
      });
      int? endedAt;
      while (clock.elapsed < const Duration(seconds: 12)) {
        await take('loop');
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final now = clock.elapsedMilliseconds;
        if (engine.state.intermission != null) slideAt ??= now;
        if (engine.state.ended || engine.state.output != Output.film) endedAt ??= now;
        if (slideAt != null && now - slideAt > 1500) break;
        if (endedAt != null && now - endedAt > 5000) break; // (no intermission: the expect below says so)
      }
      await burst.cancel();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      taken.sort((a, b) => a.path.compareTo(b.path));
      // (four ffmpeg at a time: a few hundred pictures)
      for (var i = 0; i < taken.length; i += 4) {
        await Future.wait([for (final t in taken.skip(i).take(4)) _measure(ffmpeg, t)]);
      }
      print('${taken.length} pictures:\n${taken.join('\n')}');
      expect(slideAt, isNotNull, reason: 'the intermission began');
      // Before the fade: the film with both lines (the test can see subtitles at all).
      final before = taken.where((t) => t.output == Output.film && t.position < 3.8).toList();
      expect(before, isNotEmpty);
      expect(before.every((t) => t.kind == 'film' && t.text > 50), isTrue, reason: 'the film and its subtitles before the fade: $before');
      // From the fade's start (4 s; 0.15 s for mpv to take the step): no subtitle text in any picture.
      final fromFade = taken.where((t) => t.output != Output.film || t.ended || t.position >= 4.15).toList();
      // (the slide's countdown is white text of its own)
      final withText = fromFade.where((t) => t.text > 0 && t.kind != 'slide').toList();
      expect(withText, isEmpty, reason: 'subtitles from the fade on: $withText');
      // After the black (the film at its end): black or the slide, never the film's picture.
      final afterBlack = taken.skipWhile((t) => !(t.ended || t.output != Output.film)).toList();
      expect(afterBlack, isNotEmpty);
      final film = afterBlack.where((t) => t.kind == 'film' || t.kind == 'dim').toList();
      expect(film, isEmpty, reason: 'a film frame after the fade: $film');
      expect(afterBlack.last.kind, 'slide');
    } finally {
      await mon?.close();
      await s.shutdown();
      await engine.dispose();
      try {
        await state.delete(recursive: true);
      } catch (_) {}
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 3)));

  test("one screen: Ctrl+I in the projector's own window reaches the app, any other key brings the operator window up", () async {
    final mpv = mpvPath;
    if (mpv == null) return;
    final state = await Directory.systemTemp.createTemp('player-it-p12p-keys');
    final pipe = Platform.isWindows ? '\\\\.\\pipe\\ecoframes-show-player-it-p12p-keys-$pid' : '${Directory.systemTemp.path}/p12p-keys-$pid.sock';
    const show = Show(title: 'keys', audio: AudioConfig(output: AudioOutput.none, channels: 4), projector: ProjectorConfig(fullscreen: false));
    final engine = ShowEngine(show: show)..setProjectorPlacement(const ProjectorPlacement(fullScreen: false, oneScreen: true));
    final keys = <ProjectorKey>[];
    final sub = engine.projectorKeys.listen(keys.add);
    final s = MpvSupervisor(mpvPath: mpv, stateDir: state.path, connectTimeout: const Duration(seconds: 15), ipcTimeout: mpvIpcTimeout);
    s.statusStream.listen(engine.setEngineStatus);
    s.onConnected = (ipc, reattached) => engine.bind(ipc, reattached: reattached);
    try {
      // (mpv's own `keypress`: nothing is typed on the desktop; no window)
      await s.start(MpvLaunchConfig(
          ipcPath: pipe, audio: show.audio, projector: show.projector, leadMs: 0, oneScreen: true, extraArgs: const ['--vo=null']));
      await until(() => s.ipc != null, 'mpv connected');
      final ipc = s.ipc!;
      // (bind's keybind commands come after the connection: polled until Ctrl+I answers)
      final sw = Stopwatch()..start();
      while (keys.isEmpty && sw.elapsed < mpvReadyTimeout) {
        await ipc.command(['keypress', 'Ctrl+i']);
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      expect(keys, isNotEmpty, reason: 'Ctrl+I came through');
      expect(keys.toSet(), {ProjectorKey.intermissionNow});
      keys.clear();
      // (a Ctrl+I of the loop above can still be on its way on a busy PC: only the keys pressed below are counted)
      List<ProjectorKey> pressed() => keys.where((k) => k != ProjectorKey.intermissionNow).toList();
      await ipc.command(['keypress', 'x']);
      await ipc.command(['keypress', 'SPACE']);
      await until(() => pressed().length >= 2, 'the other keys');
      expect(pressed(), [ProjectorKey.front, ProjectorKey.front]);
      keys.clear();
      // Esc and F11 keep their meaning there (a window, full screen) and send nothing.
      await ipc.command(['keypress', 'F11']);
      await ipc.command(['keypress', 'F11']);
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(pressed(), isEmpty);
    } finally {
      await sub.cancel();
      await s.shutdown();
      await engine.dispose();
      try {
        await state.delete(recursive: true);
      } catch (_) {}
    }
  }, skip: mpvPath == null ? 'the pinned mpv is not installed' : false, timeout: const Timeout(Duration(minutes: 2)));
}