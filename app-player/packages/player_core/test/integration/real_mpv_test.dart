// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The engine, the supervisor and the Windows pipe against the real pinned mpv (C:\tools\mpv, media's,
/// read only): start, load, play, pause, the timecode moving, blackout on and off with the sound
/// going on, stop to black, the end action to the next item, the holding picture, the app gone and
/// back while mpv plays, and mpv killed (a new black mpv).
///
/// Never exclusive mode, never the hub's card, never full screen: `--ao=null` and `--vo=null`, or
/// with PLAYER_MPV_WINDOW=1 a 320x180 window (and screenshots of it). The clips are made with ffmpeg
/// in the build root, in the masters' format (quad s16 48 kHz). Skipped without mpv or ffmpeg.
@Tags(['mpv'])
library;

import 'dart:async';
import 'dart:convert';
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

/// The test films' tracks as the show file names them (P10).
const _ell = EmbeddedSub(index: 0, lang: 'ell', title: 'Ελληνικά', codec: 'subrip');
const _engMp4 = EmbeddedSub(index: 1, lang: 'eng', codec: 'mov_text');
const _pgs = EmbeddedSub(index: 2, lang: 'eng', title: 'PGS', codec: 'hdmv_pgs_subtitle');
final _window = Platform.environment['PLAYER_MPV_WINDOW'] == '1';

Future<String> _media(String ffmpeg) async {
  final root = Platform.environment['AURACAST_BUILD_ROOT'];
  final dir = Directory(root != null ? '$root${_sep}media${_sep}player-it' : '${Directory.systemTemp.path}${_sep}player-it');
  await dir.create(recursive: true);
  Future<void> make(String name, List<String> args) async {
    final f = File('${dir.path}$_sep$name');
    if (f.existsSync()) return;
    final r = await Process.run(ffmpeg, ['-hide_banner', '-loglevel', 'error', '-y', ...args, f.path]);
    if (r.exitCode != 0) throw StateError('ffmpeg $name: ${r.stderr}');
  }

  // 25 fps 320x180 picture, a 440 / 660 Hz tone on all four channels (quad, s16, 48 kHz).
  for (final (name, secs, hz) in [('a.mkv', 6, 440), ('b.mkv', 3, 660)]) {
    await make(name, [
      '-f', 'lavfi', '-i', 'testsrc2=size=320x180:rate=25:duration=$secs', //
      '-f', 'lavfi', '-i', 'sine=frequency=$hz:sample_rate=48000:duration=$secs',
      '-filter_complex', '[1:a]pan=quad|c0=c0|c1=c0|c2=c0|c3=c0[a]',
      '-map', '0:v', '-map', '[a]', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p',
      '-c:a', 'flac', '-sample_fmt', 's16', // as the masters (tools/media/prepare_film.ps1): FLAC keeps the layout
    ]);
  }
  // Subtitles as our research tested them: one cue per second, A.. at the bottom, B.. at the top.
  for (final (name, letter) in [('subA.srt', 'A'), ('subB.srt', 'B')]) {
    String t(int s) => '00:00:${s.toString().padLeft(2, '0')},000';
    final f = File('${dir.path}$_sep$name');
    if (!f.existsSync()) {
      await f.writeAsString(List.generate(6, (i) => '${i + 1}\n${t(i)} --> ${t(i + 1)}\n${letter}0$i\n').join('\n'));
    }
  }
  // P10: subtitle tracks inside the films. F.. a forced French track; a picture-based (PGS) track
  // written here (FFmpeg cannot turn text into pictures): one white bar a second.
  final subF = File('${dir.path}${_sep}subF.srt');
  if (!subF.existsSync()) {
    String t(int s) => '00:00:${s.toString().padLeft(2, '0')},000';
    await subF.writeAsString(List.generate(6, (i) => '${i + 1}\n${t(i)} --> ${t(i + 1)}\nF0$i\n').join('\n'));
  }
  final sup = File('${dir.path}${_sep}bars.sup');
  if (!sup.existsSync()) await sup.writeAsBytes(_pgsBars());
  String s(String n) => '${dir.path}$_sep$n';
  await make('emb.mkv', [
    '-i', s('a.mkv'), '-i', s('subA.srt'), '-i', s('subB.srt'), '-i', s('bars.sup'), //
    '-map', '0', '-map', '1', '-map', '2', '-map', '3', '-c', 'copy', '-c:s:0', 'srt', '-c:s:1', 'srt',
    '-metadata:s:s:0', 'language=ell', '-metadata:s:s:0', 'title=Ελληνικά', '-metadata:s:s:1', 'language=eng',
    '-metadata:s:s:2', 'language=eng', '-metadata:s:s:2', 'title=PGS',
    '-disposition:s:0', '0', '-disposition:s:1', '0', '-disposition:s:2', '0',
  ]);
  await make('emb.mp4', [
    '-i', s('a.mkv'), '-i', s('subA.srt'), '-i', s('subB.srt'), //
    '-map', '0', '-map', '1', '-map', '2', '-c:v', 'copy', '-c:a', 'copy', '-c:s', 'mov_text',
    '-metadata:s:s:0', 'language=ell', '-metadata:s:s:1', 'language=eng', '-disposition:s:0', '0', '-disposition:s:1', '0',
  ]);
  await make('forced.mkv', [
    '-i', s('a.mkv'), '-i', s('subA.srt'), '-i', s('subF.srt'), //
    '-map', '0', '-map', '1', '-map', '2', '-c', 'copy', '-c:s', 'srt', '-metadata:s:a:0', 'language=fra',
    '-metadata:s:s:0', 'language=ell', '-metadata:s:s:1', 'language=fra', '-disposition:s:0', '0', '-disposition:s:1', 'forced',
  ]);
  await make('holding.png', ['-f', 'lavfi', '-i', 'color=c=0x1F3B6B:s=320x180', '-frames:v', '1']);
  // A 4-channel PCM track in MKV: the format the pre-show check must refuse (no channel layout).
  await make('pcm.mkv', [
    '-f', 'lavfi', '-i', 'testsrc2=size=320x180:rate=24:duration=2', //
    '-f', 'lavfi', '-i', 'sine=frequency=440:sample_rate=48000:duration=2',
    '-filter_complex', '[1:a]pan=quad|c0=c0|c1=c0|c2=c0|c3=c0[a]',
    '-map', '0:v', '-map', '[a]', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'pcm_s16le',
  ]);
  return dir.resolveSymbolicLinksSync(); // the system's own spelling, as mpv reports paths
}

/// A Blu-ray PGS subtitle stream (.sup) for a 320x180 film: a white bar each second for 0.9 s,
/// moving right (segments PCS, WDS, PDS, ODS, END; an empty PCS clears it).
List<int> _pgsBars() {
  final out = BytesBuilder();
  void seg(int pts, int type, List<int> payload) {
    final h = ByteData(13)
      ..setUint8(0, 0x50)
      ..setUint8(1, 0x47)
      ..setUint32(2, pts)
      ..setUint32(6, 0)
      ..setUint8(10, type)
      ..setUint16(11, payload.length);
    out
      ..add(h.buffer.asUint8List())
      ..add(payload);
  }

  List<int> be16(int v) => [v >> 8 & 0xFF, v & 0xFF];
  for (var i = 0; i < 6; i++) {
    final x = 100 + 10 * i, y = 140, w = 80, h = 20;
    final pts = i * 90000;
    final window = [1, 0, ...be16(x), ...be16(y), ...be16(w), ...be16(h)];
    seg(pts, 0x16, [...be16(320), ...be16(180), 0x10, ...be16(2 * i), 0x80, 0, 0, 1, ...be16(0), 0, 0, ...be16(x), ...be16(y)]);
    seg(pts, 0x17, window);
    seg(pts, 0x14, [0, 0, 1, 235, 128, 128, 255]); // colour 1: white, opaque
    final rle = <int>[
      // w (64 or more) pixels of colour 1, then the end of the line
      for (var r = 0; r < h; r++) ...[0, 0xC0 | w >> 8, w & 0xFF, 1, 0, 0],
    ];
    final data = [...be16(w), ...be16(h), ...rle];
    seg(pts, 0x15, [...be16(0), 0, 0xC0, data.length >> 16 & 0xFF, ...be16(data.length & 0xFFFF), ...data]);
    seg(pts, 0x80, const []);
    final off = pts + 81000;
    seg(off, 0x16, [...be16(320), ...be16(180), 0x10, ...be16(2 * i + 1), 0, 0, 0, 0]);
    seg(off, 0x17, window);
    seg(off, 0x80, const []);
  }
  return out.takeBytes();
}

/// The engine as the app runs it for a remote (OSC in, P8): the keys' actions.
class _EngineHost implements RemoteHost {
  _EngineHost(this.engine);

  final ShowEngine engine;

  @override
  PlayerState get remoteState => engine.state;

  @override
  bool get dialogOpen => false;

  @override
  bool needsConfirmation(PlayerAction a) => engine.needsConfirmation(a);

  @override
  Future<void> perform(PlayerAction a) => switch (a) {
        PlayerAction.blackout => engine.toggleBlackout(),
        PlayerAction.playPause => engine.playPause(),
        PlayerAction.holding => engine.showHolding(),
        _ => throw StateError('not a remote action: $a'),
      };

  @override
  void select(int index) => engine.select(index);
}

/// What the engine said, added to a timeout's message (its alarms: a failed audio check keeps a
/// film from starting by itself).
String Function()? _describe;

/// The upper bound for the waits on mpv (P11k: a loaded PC; on a quiet one they end at once).
const mpvWait = mpvReadyTimeout;

Future<void> _until(bool Function() cond, String what,
    {Duration timeout = mpvWait, List<String>? trace}) async {
  final sw = Stopwatch()..start();
  while (!cond()) {
    if (sw.elapsed > timeout) {
      throw TimeoutException('waiting for $what; ${_describe?.call() ?? ''}; mpv said:\n${(trace ?? const []).join('\n')}', timeout);
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

/// mpv's time-pos once it stands (two reads 150 ms apart the same; up to [mpvWait]): a pause takes effect a
/// little after its answer on a loaded PC (0.24.0, 0.42.0).
Future<double> _stillAt(MpvIpc ipc) async {
  var at = ((await ipc.get('time-pos')) as num).toDouble();
  final sw = Stopwatch()..start();
  while (sw.elapsed < mpvWait) {
    await Future<void>.delayed(const Duration(milliseconds: 150));
    final again = ((await ipc.get('time-pos')) as num).toDouble();
    if ((again - at).abs() < 0.001) break;
    at = again;
  }
  return at;
}

/// Seeks to [t]. 0.42.0: mpv refuses a seek ("error running command") while it is still opening the file
/// (a loaded PC's mpv after its loadfile answered): asked again until it takes it (up to [mpvWait]).
Future<void> _seek(MpvIpc ipc, double t, [String how = 'absolute+exact']) async {
  final sw = Stopwatch()..start();
  while (true) {
    try {
      await ipc.command(['seek', t, how]);
      return;
    } on MpvError {
      if (sw.elapsed > mpvWait) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }
}

/// Seeks to [t] (exact) and reads both subtitle texts; with [want], polls until mpv shows it (up to
/// [mpvWait]: on a loaded PC the seek and the subtitle's redraw took longer than 250 ms, P11k).
Future<(Object?, Object?)> _subsAfterSeek(MpvIpc ipc, double t, (Object?, Object?)? want,
    {bool Function((Object?, Object?) got)? ready}) async {
  await _seek(ipc, t);
  await Future<void>.delayed(const Duration(milliseconds: 250));
  final sw = Stopwatch()..start();
  while (true) {
    final got = (await ipc.tryGet('sub-text'), await ipc.tryGet('secondary-sub-text'));
    final done = ready != null ? ready(got) : (want == null || got == want);
    if (done || sw.elapsed > mpvWait) return got;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

/// Polls until mpv shows a picture ([w] wide when given) and returns how long that took; fails with
/// [what] after [mpvWait] (P11m: the times on a quiet PC are printed by the tests that measure them;
/// a loaded PC is only slower, so the bound is the generous one of every wait on mpv).
Future<int> _picture(MpvIpc ipc, String what, {int? w}) async {
  final sw = Stopwatch()..start();
  while (true) {
    final v = await ipc.tryGet('video-params');
    if (v is Map && (w == null || v['w'] == w)) return sw.elapsedMilliseconds;
    if (sw.elapsed > mpvWait) fail('$what: no picture after ${mpvWait.inSeconds} s');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  final mpvPath = _mpv();
  final ffmpeg = _ffmpeg();
  final skip = mpvPath == null ? 'the pinned mpv is not installed' : (ffmpeg == null ? 'no ffmpeg' : false);

  late String media;
  late Directory state;
  late Show show;
  late MpvLaunchConfig cfg;
  late String subsDir;
  final pipe = Platform.isWindows
      ? '\\\\.\\pipe\\ecoframes-show-player-it-$pid'
      : '${Directory.systemTemp.path}/ecoframes-show-player-it-$pid.sock';
  MpvSupervisor? sup;
  ShowEngine? engine;
  final events = <String>[];
  final trace = <String>[]; // printed when a test fails

  /// mpv answers loadfile before it switches files: wait until it plays [p].
  Future<void> waitPath(String p) async {
    final sw = Stopwatch()..start();
    while (await sup!.ipc!.tryGet('path') != p) {
      if (sw.elapsed > mpvWait) fail('mpv plays ${await sup!.ipc!.tryGet('path')}, not $p');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  Future<void> startApp() async {
    // (the app's own audio check time, 8 s: a loaded PC can take more than the 5 s used before)
    final e = ShowEngine(show: show, subtitles: SubtitlePreparer(cacheDir: subsDir));
    _describe = () => 'the engine: ${e.state.output.name}, item ${e.state.itemIndex}, paused ${e.state.paused}, '
        'alarms ${e.state.alarms.map((a) => a.en).toList()}';
    final s = MpvSupervisor(mpvPath: mpvPath!, stateDir: state.path, connectTimeout: const Duration(seconds: 15), ipcTimeout: mpvIpcTimeout);
    s.statusStream.listen(e.setEngineStatus);
    s.onConnected = (ipc, reattached) async {
      ipc.events.listen((ev) {
        events.add(ev.name);
        trace.add('${DateTime.now().toIso8601String().substring(17)} event ${ev.data}');
      });
      ipc.propertyChanges.listen((c) {
        if (c.name != 'time-pos') trace.add('${DateTime.now().toIso8601String().substring(17)} $c');
      });
      await e.bind(ipc, reattached: reattached);
    };
    engine = e;
    sup = s;
    await s.start(cfg);
  }

  setUpAll(() async {
    if (skip != false) return;
    media = await _media(ffmpeg!);
    state = await Directory.systemTemp.createTemp('player-it-state');
    subsDir = '${state.path}${_sep}subs';
    show = Show(
      title: 'integration',
      audio: const AudioConfig(output: AudioOutput.none, channels: 4),
      projector: const ProjectorConfig(fullscreen: false),
      sync: const SyncConfig(presentationMs: 500, projectorLagMs: 60),
      holdingPicture: 'holding.png',
      baseDir: media,
      items: const [
        ShowItem(id: 'a', film: 'a.mkv', endAction: EndAction.next, outS: 2.4),
        ShowItem(id: 'b', film: 'b.mkv', endAction: EndAction.holding),
        ShowItem(id: 'c', film: 'a.mkv', subtitles: ['subA.srt', 'subB.srt'], subTop: SubTrack(file: 1)),
        ShowItem(id: 'd', film: 'a.mkv', endAction: EndAction.hold),
        // P10: the films' own subtitle tracks (indexes 4..8).
        ShowItem(id: 'e', film: 'emb.mkv', endAction: EndAction.hold, subBottom: SubTrack(embedded: _ell)),
        ShowItem(
            id: 'f', film: 'emb.mp4', endAction: EndAction.hold, subtitles: ['subA.srt'], subTop: SubTrack(embedded: _engMp4)),
        ShowItem(id: 'g', film: 'emb.mkv', endAction: EndAction.hold, subBottom: SubTrack(embedded: _pgs), subTop: SubTrack(embedded: _ell)),
        ShowItem(id: 'h', film: 'forced.mkv', endAction: EndAction.hold),
        ShowItem(id: 'i', film: 'forced.mkv', endAction: EndAction.hold, subBottom: SubTrack(explicitNone: true)),
      ],
    );
    cfg = MpvLaunchConfig(
      ipcPath: pipe,
      logFile: '${state.path}${_sep}mpv.log',
      audio: show.audio,
      projector: show.projector,
      leadMs: 440,
      extraArgs: _window ? const ['--geometry=320x180+40+40', '--hwdec=no'] : const ['--vo=null', '--hwdec=no'], // (0.24.0: no d3d11 setup stall on a loaded PC)
    );
  });

  tearDownAll(() async {
    await sup?.shutdown();
    await engine?.dispose();
    if (skip == false && !_window) {
      try {
        await state.delete(recursive: true); // the window run keeps its screenshots and mpv's log
      } catch (_) {}
    }
  });

  test('start: a new mpv, the pinned build, the holding picture', () async {
    await startApp();
    await _until(() => engine!.state.output == Output.holding, 'the holding picture');
    expect(sup!.status.health, EngineHealth.ready);
    expect(sup!.status.reattached, isFalse);
    expect(sup!.status.version, pinnedMpvVersion);
    await waitPath('$media${_sep}holding.png');
    expect(await sup!.ipc!.get('idle-active'), isFalse);
  }, skip: skip);

  test('load: paused on the first frame, the lead applied, the audio checks pass', () async {
    await engine!.cue(0);
    await _until(() => engine!.state.rate != null && engine!.state.duration != null, 'the film');
    // The audio checks run after the load: their result, not a fixed time (P8: timings under load).
    await _until(() => engine!.state.audioOk || engine!.state.alarms.isNotEmpty, 'the audio checks', trace: trace);
    final s = engine!.state;
    expect(s.output, Output.film);
    expect(s.paused, isTrue);
    expect(s.timecode, '00:00:00:00');
    expect(s.rate, FrameRate.fps25);
    expect(s.remaining, closeTo(2.4, 0.05), reason: 'the out point');
    expect(await sup!.ipc!.get('audio-delay'), closeTo(-0.44, 1e-9));
    expect(s.alarms, isEmpty, reason: 'audio checks: ${s.alarms}');
    expect(await checkAudio(sup!.ipc!, show.audio, s.appliedLead!), isEmpty);
  }, skip: skip);

  test("the metadata strip: the film's picture and rate, the sound in and out, no dropped frames", () async {
    await _until(() => engine!.state.media.video != null && engine!.state.media.audioOut != null, 'the strip');
    final m = engine!.state.media;
    final v = m.video!;
    print('strip: ${v.width}x${v.height} aspect ${v.aspect} (${v.aspectName}) ${v.colormatrix} ${v.colorlevels} '
        '${v.primaries} ${v.gamma} ${v.pixelformat}, ${m.fps} fps, hwdec ${m.hwdec}, in ${m.audioIn}, out ${m.audioOut} '
        '(${m.ao}), drops ${m.frameDrops}/${m.decoderDrops}');
    expect([v.width, v.height], [320, 180]);
    expect(v.aspect, closeTo(16 / 9, 0.01));
    expect(v.colormatrix, isNotNull);
    expect(v.colorlevels, isNotNull);
    expect(m.fps, 25);
    expect(m.audioIn, m.audioOut, reason: 'bit for bit: no conversion');
    expect(m.audioOut.toString(), '48 kHz quad s16');
    expect(m.ao, 'null');
    expect(m.frameDrops ?? 0, 0);
    expect(m.warnings, isEmpty);
  }, skip: skip);

  test('play: the timecode moves; pause: it stops', () async {
    await engine!.play();
    await _until(() => engine!.state.filmPlaying && engine!.state.position > 0.3, 'the timecode moving', trace: trace);
    expect(engine!.state.timecode, isNot('00:00:00:00'));
    await engine!.pause();
    await _until(() => engine!.state.paused, 'paused');
    // (the last position event after the pause may still be on its way: 0.42.0, mpv's clock read until
    // it stands, then the screen at it, instead of a fixed 300 ms)
    final still = await _stillAt(sup!.ipc!);
    await _until(() => (engine!.state.position - still).abs() < 0.001, "the screen at mpv's time", trace: trace);
    final p2 = engine!.state.position;
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(engine!.state.position, p2);
    expect(engine!.state.paused, isTrue);
  }, skip: skip);

  test('blackout keeping the sound: black at once, the film and its sound run on, no seek', () async {
    final ipc = sup!.ipc!;
    if (_window) {
      expect(await ipc.command(['screenshot-to-file', '${state.path}${_sep}before.png', 'window']), isNull);
    }
    // Film b: no out point to cross while measuring.
    await engine!.cue(1, play: true);
    await _until(() => engine!.state.filmPlaying, 'b playing');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    events.clear();
    final before = (await ipc.get('time-pos') as num).toDouble();
    final shownBefore = engine!.state.position;
    final wBefore = Stopwatch()..start();
    await engine!.setBlackout(true);
    expect(await ipc.tryGet('video-params'), isNull, reason: 'no picture: the window shows its black background');
    expect(await ipc.get('vid'), false);
    // Without a picture mpv's time-pos follows the sound (here 440 ms ahead of the picture): it may
    // step once; measure the run after that.
    // The timecode against the wall time that really passed, sampled for 300 ms (P8, P11k): a jump by
    // the lead would put it 0.44 s ahead (0.17 s of jitter was seen at 100 % CPU); late is what a
    // loaded PC does (the gates of P11d and P11f saw it 0.15 s behind), so lateness is checked apart:
    // it catches up.
    var ahead = -double.infinity;
    while (wBefore.elapsedMilliseconds < 300) {
      final a = engine!.state.position - shownBefore - wBefore.elapsedMilliseconds / 1000;
      if (a > ahead) ahead = a;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    final t0 = (await ipc.get('time-pos') as num).toDouble();
    final w0 = DateTime.now();
    final passed = wBefore.elapsedMilliseconds / 1000;
    expect(ahead, lessThan(0.3),
        reason: 'the timecode on the screen does not jump by the lead (0.44 s) under the blackout; $passed s passed');
    // (0.42.0, our loaded gate: a starved mpv plays slower than the wall clock, so "running on" is
    // the timecode moving, not keeping pace with the wall)
    await _until(() => engine!.state.position - shownBefore > 0.3, 'the timecode running on');
    printOnFailure('time-pos before the blackout $before, 300 ms into it $t0');
    if (_window) {
      // mpv has no picture to take: the screenshot fails.
      await expectLater(ipc.command(['screenshot-to-file', '${state.path}${_sep}black.png', 'window']), throwsA(isA<MpvError>()));
    }
    // The film runs on: mpv's time-pos moves on by 0.5 s, polled (a loaded PC's mpv is slower than the
    // wall clock: our gate of 2026-10-10 saw 0.59 s of film in 1.09 s); never faster than the wall
    // (a jump by the lead or a seek would be).
    final t1v = await pollProperty(ipc, 'time-pos', ready: (v) => v is num && v >= t0 + 0.5);
    final t1 = (t1v as num).toDouble();
    final wall = DateTime.now().difference(w0).inMilliseconds / 1000;
    print('blackout evidence: time-pos $before before, $t0 at +300 ms, $t1 after $wall s more');
    expect(t1 - t0, greaterThanOrEqualTo(0.5), reason: 'the film runs on under the blackout');
    expect(t1 - t0, lessThan(wall + 0.25), reason: 'no jump forward under the blackout');
    expect(await ipc.get('pause'), isFalse);
    expect(await ipc.tryGet('audio-out-params'), isA<Map<String, Object?>>(), reason: 'the sound output stays open');
    await engine!.setBlackout(false);
    await _until(() => engine!.state.blackout == false, 'blackout off');
    // The picture back: within 300 ms on a quiet PC; polled, the time printed (P8, P11m).
    final backMs = await _picture(ipc, 'BLACKOUT lifted');
    print('blackout lifted: the picture back after $backMs ms');
    expect(await ipc.get('pause'), isFalse);
    expect(events.where((e) => e == 'seek' || e == 'playback-restart' || e == 'audio-reconfig'), isEmpty,
        reason: 'neither the blackout nor lifting it seeks or reopens the sound: $events');
    if (_window) {
      expect(await ipc.command(['screenshot-to-file', '${state.path}${_sep}after.png', 'window']), isNull);
    }
    await engine!.pause();
  }, skip: skip);

  test('blackout stopping the sound pauses; lifting it leaves the film paused', () async {
    await engine!.play();
    await _until(() => engine!.state.filmPlaying, 'playing', trace: trace);
    await engine!.setBlackout(true, keepSound: false);
    await _until(() => engine!.state.paused, 'paused');
    await engine!.setBlackout(false);
    // (an observation window: lifting must not start the film within it)
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(engine!.state.paused, isTrue);
    expect(await sup!.ipc!.get('vid'), isNot(false));
  }, skip: skip);

  test('stop to black: mpv idle, its window black', () async {
    await engine!.stopToBlack();
    await _until(() => engine!.state.output == Output.black, 'black');
    expect(await sup!.ipc!.get('idle-active'), isTrue);
    expect(engine!.state.locked, isFalse);
  }, skip: skip);

  test('end actions: a.mkv ends at its out point and b.mkv starts; b ends to the holding picture', () async {
    await engine!.cue(0, play: true);
    await _until(() => engine!.state.itemIndex == 1, 'the next item', timeout: mpvWait);
    await _until(() => engine!.state.filmPlaying, 'b playing');
    await waitPath('$media${_sep}b.mkv');
    await _until(() => engine!.state.output == Output.holding, 'the holding picture', timeout: mpvWait, trace: trace);
    await waitPath('$media${_sep}holding.png');
  }, skip: skip);

  test('the app goes away while mpv plays; a new app finds it and takes over, nothing changes', () async {
    await engine!.cue(1, play: true);
    await _until(() => engine!.state.filmPlaying && engine!.state.position > 0.5, 'b playing');
    final mpvPid = sup!.status.pid!;
    // The app "crashes": its connection closes, mpv is left alone.
    await sup!.detach();
    await engine!.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(const SystemProcessProbe().isAlive(mpvPid), isTrue, reason: 'mpv outlives the app');
    events.clear();
    await startApp();
    expect(sup!.status.reattached, isTrue);
    expect(sup!.status.pid, mpvPid);
    final s = engine!.state;
    expect(s.output, Output.film);
    expect(s.itemIndex, 1);
    expect(s.paused, isFalse);
    expect(s.position, greaterThan(0.5));
    expect(events.where((e) => e != 'property-change'), isEmpty, reason: 'nothing reloaded: $events');
  }, skip: skip);

  test('mpv killed: ENGINE STOPPED, then a new black mpv at once', () async {
    final old = sup!.status.pid!;
    final statuses = <EngineHealth>[];
    sup!.statusStream.listen((s) => statuses.add(s.health));
    Process.killPid(old);
    await _until(() => sup!.status.health == EngineHealth.ready && sup!.status.pid != old, 'a new mpv',
        timeout: mpvWait);
    expect(statuses, contains(EngineHealth.lost));
    expect(engine!.state.alarms.join(), contains('ENGINE STOPPED'));
    // Nothing else but, on a loaded PC, the supervisor's documented retry (mpv.start_problem: its first
    // connection reached the dying mpv's pipe, which closed; it started mpv again).
    print('alarms after the kill: ${engine!.state.alarms.map((a) => a.code).toList()}');
    expect(engine!.state.alarms.map((a) => a.code).toSet().difference({'mpv.ended', 'mpv.start_problem'}), isEmpty);
    await _until(() => engine!.state.output == Output.holding, 'the holding picture on the new mpv');
    expect(const SystemProcessProbe().isAlive(old), isFalse);
  }, skip: skip);

  test('arm: the film waits paused behind the holding picture, the output open; GO shows the film, then plays', () async {
    final ipc = sup!.ipc!;
    // The alarms of the steps before (the killed mpv, and on a loaded PC the supervisor's retry when
    // its first connection reached the dying mpv's pipe) are not this step's: from here on, none.
    engine!.clearAlarms();
    await engine!.arm(1);
    await _until(() => engine!.state.armedOnHolding, 'armed behind the holding picture', trace: trace);
    await _until(() => engine!.state.audioOk || engine!.state.alarms.any((a) => a.en.contains('audio')), 'the audio checks',
        trace: trace);
    expect(engine!.state.audioOk, isTrue, reason: 'audio checks: ${engine!.state.alarms}');
    await waitPath('$media${_sep}b.mkv');
    expect(await ipc.get('pause'), isTrue);
    expect(await ipc.get('current-tracks/video/albumart'), isTrue, reason: 'the holding picture, as cover art');
    // (3 ms on a quiet PC; polled for a loaded one, the time is printed: P8, P11m)
    final shownMs = await _picture(ipc, 'the holding picture after arming');
    print('armed: the holding picture shown $shownMs ms after the checks');
    expect(await ipc.get('audio-out-params'), isA<Map<Object?, Object?>>(), reason: 'the output opens while it waits');
    expect(engine!.state.alarms, isEmpty, reason: 'arming raises no alarm');
    if (_window) {
      expect(await ipc.command(['screenshot-to-file', '${state.path}${_sep}armed.png', 'window']), isNull);
    }
    final sw = Stopwatch()..start();
    await engine!.go();
    final goMs = sw.elapsedMilliseconds;
    expect(await ipc.get('current-tracks/video/albumart'), isFalse, reason: "the film's own picture");
    // The film's picture (mpv may still be switching when GO's own wait of at most 1.5 s ended on a
    // loaded PC: then the film plays and its picture follows).
    final picMs = await _picture(ipc, "the film's picture after GO", w: 320);
    print("GO: the film's first frame, then play, after $goMs ms (+$picMs ms to read its picture)");
    // 0.4-0.5 s on a quiet PC; GO itself waits at most 1.5 s for the frame, so more is the PC's load
    // (0.42.0: mpv's answers on a loaded PC take seconds; the bound catches a GO that hangs).
    expect(goMs, lessThan(1500 + mpvIpcTimeout.inMilliseconds), reason: 'GO waits at most 1.5 s for the first frame');
    await _until(() => engine!.state.filmPlaying && engine!.state.position > 0.3, 'playing');
    expect(engine!.state.started, isTrue);
    expect(engine!.state.armed, isFalse);
    // BLACKOUT after a GO: lifting it brings the film back (by its track id: vid=auto would not).
    await engine!.setBlackout(true);
    expect(await pollProperty(ipc, 'video-params', ready: (v) => v is! Map), isNot(isA<Map<Object?, Object?>>()));
    await engine!.setBlackout(false);
    await _picture(ipc, 'BLACKOUT lifted');
    await engine!.stopToBlack();
  }, skip: skip);

  test('the media probe (its own short-lived mpv): FLAC quad as the masters; PCM 4 ch in MKV has another layout', () async {
    final infos = await MpvMediaProbe(mpvPath: mpvPath!)
        .probe(['$media${_sep}a.mkv', '$media${_sep}pcm.mkv', '$media${_sep}nope.mkv']);
    final a = infos[0].audio.single;
    expect([a.samplerate, a.channelCount, a.layout, a.codec], [48000, 4, 'quad', 'flac']);
    expect(infos[0].fps, 25);
    expect(infos[0].hasVideo, isTrue);
    final pcm = infos[1].audio.single;
    print('PCM 4 ch in MKV: layout ${pcm.layout}, ${pcm.channelCount} ch, ${pcm.codec}');
    expect(pcm.channelCount, 4);
    expect(pcm.layout, isNot('quad'));
    expect(infos[2].error, 'not found');
    expect(sup!.status.health, EngineHealth.ready, reason: "the projector's mpv is not touched");
  }, skip: skip);

  test("crash resume: loaded at the position under BLACKOUT, paused; the timecode shows the picture's time", () async {
    final ipc = sup!.ipc!;
    await engine!.resumeAt(1, 1.5);
    await waitPath('$media${_sep}b.mkv');
    await _until(() => engine!.state.duration != null && !engine!.state.busy, 'loaded');
    // Loaded at the position: mpv's own time, read until it is there (not a fixed wait; P8).
    await _until(() => (engine!.state.position - 1.5).abs() < 0.1, 'at 1.5 s', trace: trace);
    final raw = ((await ipc.get('time-pos')) as num).toDouble();
    print('resume under BLACKOUT: mpv time-pos $raw, the screen shows ${engine!.state.position} (lead 440 ms)');
    expect(raw, closeTo(1.5, 0.1));
    // Played under the BLACKOUT, the sound's clock drives time-pos (ahead by the lead); the screen
    // keeps showing the picture's time. About 0.5 s of play, measured on the wall clock.
    final played = Stopwatch();
    await ipc.set('pause', false);
    played.start();
    // (0.42.0: until mpv's clock moved 0.3 s, polled: a loaded PC's mpv runs slower than the wall clock)
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await pollProperty(ipc, 'time-pos', ready: (v) => v is num && v >= raw + 0.3);
    await ipc.set('pause', true);
    played.stop();
    // (0.24.0: read until mpv's clock has stopped: on a loaded PC the pause takes effect a little
    // after its answer, and the first read was 0.2 s early)
    var rawPlayed = ((await ipc.get('time-pos')) as num).toDouble();
    final settle = Stopwatch()..start();
    while (settle.elapsed < mpvWait) {
      await Future<void>.delayed(const Duration(milliseconds: 150));
      final again = ((await ipc.get('time-pos')) as num).toDouble();
      if ((again - rawPlayed).abs() < 0.001) break;
      rawPlayed = again;
    }
    // The screen follows mpv's events: wait for the last one rather than a fixed 200 ms.
    await _until(() => (engine!.state.position - rawPlayed).abs() < 0.06, "the screen at mpv's time", trace: trace);
    final shownPlayed = engine!.state.position;
    final wall = played.elapsedMilliseconds / 1000;
    print('after ${wall}s of play under BLACKOUT: mpv time-pos $rawPlayed, the screen shows $shownPlayed');
    // Loaded under BLACKOUT, time-pos is the picture's time: it moved by the time played, never by
    // the lead (0.44 s) on top. (mpv starts and stops the clock a little after each command: so up
    // to the time played, and at least a part of it.)
    expect(rawPlayed - raw, inInclusiveRange(0.25, wall + 0.12), reason: 'played $wall s; a jump by the lead would add 0.44 s');
    expect(await ipc.get('vid'), isFalse, reason: 'no picture');
    expect(await ipc.tryGet('video-params'), isNot(isA<Map<Object?, Object?>>()));
    await engine!.setBlackout(false);
    await _picture(ipc, 'BLACKOUT lifted');
    expect(await ipc.get('pause'), isTrue, reason: 'lifting BLACKOUT never starts the film');
    final afterLift = ((await ipc.get('time-pos')) as num).toDouble();
    await _until(() => (engine!.state.position - afterLift).abs() < 0.05, "the screen at mpv's time after lifting", trace: trace);
    print('after lifting: mpv time-pos $afterLift, the screen shows ${engine!.state.position}');
    expect(afterLift, closeTo(rawPlayed, 0.15), reason: 'lifting does not move the film');
    await engine!.stopToBlack();
  }, skip: skip);

  test('dual subtitles: two tracks in their looks, each offset by itself (sub-delay, secondary-sub-delay)', () async {
    if (sup == null) await startApp(); // (run alone with --plain-name)
    final ipc = sup!.ipc!;
    await engine!.cue(2);
    await waitPath('$media${_sep}a.mkv');
    // (alarms of the steps before stay: the ENGINE STOPPED of the killed mpv)
    await _until(() => engine!.state.subsLoaded.length == 2, 'the subtitle tracks', trace: trace);
    expect(engine!.state.subsLoaded, {SubRole.bottom, SubRole.top}, reason: '${engine!.state.alarms}');
    expect(await ipc.get('current-tracks/sub/external-filename'), contains('subA.bottom.'));
    expect(await ipc.get('current-tracks/sub2/external-filename'), contains('subB.top.'));
    // (mpv reports the choice "no" as false)
    expect(await ipc.get('sub-ass-override'), isFalse);
    expect(await ipc.get('secondary-sub-ass-override'), isFalse);
    // P11k: polled until mpv shows [want] (a loaded PC took longer than the 250 ms read once before).
    Future<(Object?, Object?)> at(double t, [(Object?, Object?)? want]) => _subsAfterSeek(ipc, t, want);

    expect(await at(3.5, ('A03', 'B03')), ('A03', 'B03'));
    // The top track 1 s later (ten nudges of 0.1 s), then 1 s earlier; the bottom track stays.
    for (var i = 0; i < 10; i++) {
      await engine!.nudgeSubDelay(SubRole.top, 0.1);
    }
    expect(await ipc.get('secondary-sub-delay'), closeTo(1.0, 1e-9));
    expect(await at(3.5, ('A03', 'B02')), ('A03', 'B02'));
    for (var i = 0; i < 20; i++) {
      await engine!.nudgeSubDelay(SubRole.top, -0.1);
    }
    expect(await at(3.5, ('A03', 'B04')), ('A03', 'B04'));
    // And the bottom track by itself.
    for (var i = 0; i < 10; i++) {
      await engine!.nudgeSubDelay(SubRole.bottom, -0.1);
    }
    expect(await ipc.get('sub-delay'), closeTo(-1.0, 1e-9));
    expect(await at(3.5, ('A04', 'B04')), ('A04', 'B04'));
    print('dual subtitles at 3.5 s: bottom delay ${await ipc.get('sub-delay')}, top ${await ipc.get('secondary-sub-delay')}');
    // On and off per track; BLACKOUT hides both and brings back only what is on.
    await engine!.toggleSub(SubRole.top);
    expect(await ipc.get('secondary-sub-visibility'), isFalse);
    expect(await ipc.get('sub-visibility'), isTrue);
    await engine!.setBlackout(true);
    expect(await ipc.get('sub-visibility'), isFalse);
    await engine!.setBlackout(false);
    expect(await ipc.get('sub-visibility'), isTrue);
    expect(await ipc.get('secondary-sub-visibility'), isFalse);
    if (_window) {
      await engine!.toggleSub(SubRole.top);
      await at(2.5);
      expect(await ipc.command(['screenshot-to-file', '${state.path}${_sep}dual-subs.png', 'window']), isNull);
    }
    // The next film has no subtitles: mpv restores the per-file offsets.
    await engine!.cue(1);
    await waitPath('$media${_sep}b.mkv');
    expect(await ipc.get('sub-delay'), 0);
    expect(await ipc.get('secondary-sub-delay'), 0);
    await engine!.stopToBlack();
  }, skip: skip);

  // ---- P10: the films' own subtitle tracks ----------------------------------------------------------

  Future<(Object?, Object?)> subsAt(double t, [(Object?, Object?)? want, bool Function((Object?, Object?) got)? ready]) =>
      _subsAfterSeek(sup!.ipc!, t, want, ready: ready);

  /// Cues item [i] and waits until its subtitle tracks are selected ([n] of them).
  Future<void> cueSubs(int i, String film, int n) async {
    await engine!.cue(i);
    await waitPath('$media$_sep$film');
    await _until(() => engine!.state.subsLoaded.length == n && !engine!.state.busy, 'the subtitle tracks', trace: trace);
    // (the selection is set after the track list was read: poll until mpv has it, P11m)
    final ipc = sup!.ipc!;
    await pollProperty(ipc, 'sid', ready: (v) => v is num);
    if (n > 1) await pollProperty(ipc, 'secondary-sid', ready: (v) => v is num);
  }

  test("P10 the media probe lists the films' own subtitle tracks: language, title, codec, text or picture, forced", () async {
    final infos = await MpvMediaProbe(mpvPath: mpvPath!)
        .probe(['$media${_sep}emb.mkv', '$media${_sep}emb.mp4', '$media${_sep}forced.mkv', '$media${_sep}a.mkv']);
    final mkv = infos[0].subs;
    print('emb.mkv: ${mkv.map((t) => t.label).join('; ')}');
    expect(mkv.map((t) => (t.id, t.index, t.lang, t.title, t.codec, t.kind)), [
      (1, 0, 'ell', 'Ελληνικά', 'subrip', SubKind.text),
      (2, 1, 'eng', null, 'subrip', SubKind.text),
      (3, 2, 'eng', 'PGS', 'hdmv_pgs_subtitle', SubKind.picture),
    ]);
    print('emb.mp4: ${infos[1].subs.map((t) => t.label).join('; ')}');
    expect(infos[1].subs.map((t) => (t.lang, t.codec)), [('ell', 'mov_text'), ('eng', 'mov_text')]);
    print('forced.mkv: ${infos[2].subs.map((t) => t.label).join('; ')}');
    expect(infos[2].subs.map((t) => t.forced), [false, true]);
    expect(infos[3].subs, isEmpty);
    expect(EmbeddedSub.of(mkv[0]).findIn(mkv).how, EmbeddedFound.same);
  }, skip: skip);

  test('P10 a text track of the film at the bottom: selected by id, in the bottom look; offsets, on/off, BLACKOUT; '
      'the look gone after the item', () async {
    if (sup == null) await startApp(); // (run alone with --plain-name)
    final ipc = sup!.ipc!;
    await cueSubs(4, 'emb.mkv', 1);
    expect(await ipc.get('sid'), 1, reason: '${engine!.state.alarms}');
    expect(await ipc.get('secondary-sid'), isFalse);
    expect(await ipc.get('current-tracks/sub/lang'), 'ell');
    expect(await ipc.get('sub-ass-override'), 'force');
    expect(await ipc.get('sub-font-size'), 36, reason: '54 px of 1080 lines in 720-line pixels');
    expect(await ipc.get('sub-margin-y'), 33);
    expect(await ipc.get('sub-font'), 'Arial');
    expect(engine!.state.filmSub(SubRole.bottom)!.title, 'Ελληνικά');
    expect(await subsAt(3.5, ('A03', null)), ('A03', null), reason: 'no top track: mpv has no secondary-sub-text');
    for (var i = 0; i < 10; i++) {
      await engine!.nudgeSubDelay(SubRole.bottom, -0.1);
    }
    expect(await subsAt(3.5, ('A04', null)), ('A04', null));
    await engine!.setBlackout(true);
    expect(await ipc.get('sub-visibility'), isFalse);
    await engine!.setBlackout(false);
    expect(await ipc.get('sub-visibility'), isTrue);
    await engine!.toggleSub(SubRole.bottom);
    expect(await ipc.get('sub-visibility'), isFalse);
    await engine!.toggleSub(SubRole.bottom);
    if (_window) {
      await subsAt(2.5);
      expect(await ipc.command(['screenshot-to-file', '${state.path}${_sep}film-track-bottom.png', 'window']), isNull);
    }
    // The next film: mpv's own text options again (per-file options restored).
    await engine!.cue(1);
    await waitPath('$media${_sep}b.mkv');
    expect(await ipc.get('sub-font-size'), 38);
    expect(await ipc.get('sub-ass-override'), 'scale');
    expect(await ipc.get('sub-delay'), 0);
    await engine!.stopToBlack();
  }, skip: skip);

  test('P10 one file at the bottom, a text track of the film at the top (MP4): both shown, the top one in mpv\'s look',
      () async {
    if (sup == null) await startApp();
    final ipc = sup!.ipc!;
    await cueSubs(5, 'emb.mp4', 2);
    expect(await ipc.get('current-tracks/sub/external-filename'), contains('subA.bottom.'));
    expect(await ipc.get('secondary-sid'), 2);
    expect(await ipc.get('current-tracks/sub2/codec'), 'mov_text');
    expect(await ipc.get('secondary-sub-ass-override'), 'strip');
    expect(await ipc.get('sub-ass-override'), isFalse, reason: 'the file keeps its own look');
    expect(await subsAt(3.5, ('A03', 'B03')), ('A03', 'B03'));
    await engine!.setBlackout(true);
    expect([await ipc.get('sub-visibility'), await ipc.get('secondary-sub-visibility')], [false, false]);
    await engine!.setBlackout(false);
    expect([await ipc.get('sub-visibility'), await ipc.get('secondary-sub-visibility')], [true, true]);
    await engine!.stopToBlack();
  }, skip: skip);

  test('P10 two tracks of the film: a picture-based one at the bottom (shown as authored), a text one at the top',
      () async {
    if (sup == null) await startApp();
    final ipc = sup!.ipc!;
    await cueSubs(6, 'emb.mkv', 2);
    expect(await ipc.get('sid'), 3);
    expect(await ipc.get('current-tracks/sub/codec'), 'hdmv_pgs_subtitle');
    expect(await ipc.get('secondary-sid'), 1);
    final (bottom, top) = await subsAt(3.5, null, (g) => g.$2 == 'A03');
    expect(top, 'A03');
    expect(bottom, anyOf('', isNull), reason: 'a picture has no text');
    if (_window) {
      expect(await ipc.command(['screenshot-to-file', '${state.path}${_sep}film-track-pgs.png', 'window']), isNull);
    }
    await engine!.stopToBlack();
  }, skip: skip);

  test("P10 forced: no choice keeps mpv's own choice (the forced track in the sound's language); none turns it off",
      () async {
    if (sup == null) await startApp();
    final ipc = sup!.ipc!;
    await cueSubs(7, 'forced.mkv', 1);
    expect(await ipc.get('sid'), 2);
    expect(engine!.state.filmSub(SubRole.bottom)!.forced, isTrue);
    expect(await subsAt(3.5, ('F03', null)), ('F03', null));
    await engine!.cue(8);
    await waitPath('$media${_sep}forced.mkv');
    await _until(() => engine!.state.audioOk || engine!.state.alarms.isNotEmpty, 'loaded', trace: trace);
    await _until(() => !engine!.state.busy, 'not busy', trace: trace);
    expect(await pollProperty(ipc, 'sid', ready: (v) => v == false), isFalse);
    expect(engine!.state.subsLoaded, isEmpty);
    expect((await subsAt(3.5)).$1, anyOf('', isNull));
    await engine!.stopToBlack();
  }, skip: skip);

  test('0.57.0 a subtitle choice while the film plays: a file added at the top, then the film\'s English track there, '
      'then lower; never loaded again; restored after the item', () async {
    if (sup == null) await startApp();
    final ipc = sup!.ipc!;
    await cueSubs(4, 'emb.mkv', 1);
    await engine!.playPause();
    final loads = events.where((e) => e == 'file-loaded').length;
    Show withE(ShowItem e) => engine!.show.withItem(4, e);
    // A file chosen at the top (our Naza, 11-20 22:09:38)
    await engine!.applyEdit(withE(const ShowItem(
        id: 'e', film: 'emb.mkv', endAction: EndAction.hold, subtitles: ['subB.srt'], subBottom: SubTrack(embedded: _ell), subTop: SubTrack(file: 0))));
    expect(await ipc.get('sid'), 1);
    expect(await ipc.get('secondary-sid'), 4, reason: 'the file, after the film\'s three tracks: ${engine!.state.alarms}');
    expect(await ipc.get('current-tracks/sub2/external-filename'), contains('subB.top.'));
    expect(await ipc.get('secondary-sub-ass-override'), isFalse, reason: "the file's own look");
    expect(await subsAt(3.5, ('A03', 'B03')), ('A03', 'B03'));
    // The film's English track at the top instead (22:05:13): the file taken out
    const eng = EmbeddedSub(index: 1, lang: 'eng', codec: 'subrip');
    await engine!.applyEdit(withE(const ShowItem(
        id: 'e', film: 'emb.mkv', endAction: EndAction.hold, subtitles: ['subB.srt'], subBottom: SubTrack(embedded: _ell), subTop: SubTrack(embedded: eng))));
    expect(await ipc.get('secondary-sid'), 2);
    expect(await ipc.get('secondary-sub-ass-override'), 'strip');
    expect(await ipc.get('secondary-sub-pos'), closeTo(5, 1e-9), reason: 'where a top file with the default margin is');
    final list = (await ipc.get('track-list'))! as List;
    expect(list.where((t) => t is Map && t['type'] == 'sub' && t['external'] == true), isEmpty, reason: 'the unused file taken out');
    // Lower (B): one step of the top look
    final s = engine!.show;
    await engine!.applyEdit(Show(
      title: s.title, audio: s.audio, projector: s.projector, sync: s.sync, holdingPicture: s.holdingPicture, baseDir: s.baseDir, //
      subtitleStyle: SubtitleStyles(top: subStyleMoved(SubStyle.topDefault, 1)), items: s.items,
    ));
    expect(await ipc.get('secondary-sub-pos'), closeTo(7, 1e-9), reason: '80 px of 1080');
    expect(await subsAt(3.5, ('A03', 'B03')), ('A03', 'B03'));
    expect(events.where((e) => e == 'file-loaded').length, loads, reason: 'never loaded again');
    print('0.57.0 live subtitles: alarms ${engine!.state.alarms.map((a) => a.en).toList()}');
    expect(engine!.state.alarms.where((a) => a.code.startsWith('engine.subs')), isEmpty);
    // The next film: mpv's own top position and look again
    await engine!.cue(1);
    await waitPath('$media${_sep}b.mkv');
    expect(await ipc.get('secondary-sub-pos'), closeTo(0, 1e-9));
    expect(await ipc.get('secondary-sub-ass-override'), 'strip');
    await engine!.stopToBlack();
    await engine!.applyEdit(show); // (the other tests' items and looks)
  }, skip: skip);

  // 0.57.5 (11-25 02:0x: "all changes in setup or rehearsal applied without stopping the videos, e.g. change
  // what happens next, subtitles"): while c plays, its end action, its bottom subtitles' delay and the bottom look change
  // through the editor's path; mpv never loads again, the picture time and the sound run on without a gap, and the end
  // runs the new end action
  test('0.57.5 while a film plays: what happens next and a subtitle setting change; no reload, no gap in picture or sound',
      () async {
    if (sup == null) await startApp(); // (run alone with --plain-name)
    final ipc = sup!.ipc!;
    try {
      await cueSubs(2, 'a.mkv', 2);
      await engine!.playPause();
      await _until(() => engine!.state.filmPlaying && engine!.state.position > 0.8, 'c playing', trace: trace);
      final loads = events.where((e) => e == 'file-loaded').length;
      final restarts = events.where((e) => e == 'playback-restart').length;
      // the clocks of the picture and the sound, every 40 ms while the edits go in
      final samples = <(int, double?, double?)>[];
      final sw = Stopwatch()..start();
      var sampling = true;
      final sampler = () async {
        while (sampling) {
          final v = await ipc.tryGet('time-pos');
          final a = await ipc.tryGet('audio-pts');
          samples.add((sw.elapsedMilliseconds, v is num ? v.toDouble() : null, a is num ? a.toDouble() : null));
          await Future<void>.delayed(const Duration(milliseconds: 40));
        }
      }();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final was = engine!.show;
      final c = was.items[2];
      final now = Show(
        title: was.title, audio: was.audio, projector: was.projector, sync: was.sync, holdingPicture: was.holdingPicture, //
        baseDir: was.baseDir, subtitleStyle: SubtitleStyles(bottom: subStyleSized(SubStyle.bottomDefault, 3)),
        items: [
          for (final it in was.items)
            if (it.id == c.id) c.copyWith(endAction: EndAction.next, subBottom: c.subBottom.copyWith(delayS: 0.5)) else it,
        ],
      );
      final e = liveEditsOf(was, now, loadedId: c.id);
      expect([for (final x in e) (x.item, x.keys.join(','), x.applied)],
          [('c', 'end_action,sub_bottom', 'live'), (null, 'subtitle_style', 'live')]);
      final t0 = engine!.state.position;
      await engine!.applyEdit(now);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      sampling = false;
      await sampler;
      expect(await ipc.get('sub-delay'), closeTo(0.5, 1e-9), reason: 'the delay on the film now');
      expect(events.where((e) => e == 'file-loaded').length, loads, reason: 'never loaded again');
      expect(events.where((e) => e == 'playback-restart').length, restarts, reason: 'no seek, no restart of playback');
      expect(engine!.state.filmPlaying, isTrue);
      expect(engine!.state.position, greaterThan(t0));
      // no gap: each clock moves forward with the wall clock (a 40 ms poll on a loaded PC: within 0.5 s per step)
      String gaps(int which) {
        final out = <String>[];
        for (var i = 1; i < samples.length; i++) {
          final p = which == 1 ? samples[i - 1].$2 : samples[i - 1].$3, q = which == 1 ? samples[i].$2 : samples[i].$3;
          if (p == null || q == null) continue;
          final wall = (samples[i].$1 - samples[i - 1].$1) / 1000;
          if (q < p - 1e-3 || (q - p) - wall > 0.5 || wall - (q - p) > 0.5) out.add('${samples[i].$1} ms: $p -> $q in $wall s');
        }
        return out.join('; ');
      }

      final pic = [for (final s in samples) if (s.$2 != null) s.$2!], snd = [for (final s in samples) if (s.$3 != null) s.$3!];
      print('0.57.5 live edit: ${samples.length} samples over ${sw.elapsedMilliseconds} ms, picture ${pic.first} -> ${pic.last} s, '
          'sound ${snd.isEmpty ? 'not reported' : '${snd.first} -> ${snd.last} s'}');
      expect(pic.length, greaterThan(10));
      expect(gaps(1), isEmpty, reason: 'the picture time');
      expect(snd.length, greaterThan(10), reason: 'mpv reports the sound clock (audio-pts)');
      expect(gaps(2), isEmpty, reason: 'the sound');
      expect(pic.last - pic.first, greaterThan(sw.elapsedMilliseconds / 1000 - 0.8), reason: 'it kept playing');
      // the new end action runs at its end: d (item 3) is cued and plays
      await _until(() => engine!.state.itemIndex == 3, 'the end action next: d', timeout: mpvWait, trace: trace);
    } finally {
      if (engine!.state.locked) await engine!.stopToBlack();
      await engine!.applyEdit(show); // (the other tests' items and looks)
    }
  }, skip: skip);

  test('0.57.5 a new holding picture while the holding picture shows: on the projector at once', () async {
    if (sup == null) await startApp(); // (run alone with --plain-name)
    final ipc = sup!.ipc!;
    final other = '${state.path}${_sep}holding2.png';
    final r = await Process.run(ffmpeg!, ['-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'color=c=0x6B1F1F:s=320x180', '-frames:v', '1', other]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    try {
      await engine!.showHolding();
      await waitPath('$media${_sep}holding.png');
      final s = engine!.show;
      await engine!.applyEdit(Show(
          title: s.title, audio: s.audio, projector: s.projector, sync: s.sync, holdingPicture: other, baseDir: s.baseDir, items: s.items));
      await waitPath(other);
      expect(engine!.state.output, Output.holding);
      await _picture(ipc, 'the new holding picture', w: 320);
    } finally {
      await engine!.applyEdit(show);
    }
  }, skip: skip);

  test('in and out points: set from the position, mpv plays to the out point after a jump, restored after the item',
      () async {
    if (sup == null) await startApp(); // (run alone with --plain-name)
    final ipc = sup!.ipc!;
    Future<void> seek(double t) async {
      await _seek(ipc, t);
      await _until(() => (engine!.state.position - t).abs() < 0.05, 'at $t');
    }

    Future<double?> end() async {
      final e = await ipc.get('end');
      return e is num ? e.toDouble() : double.tryParse('$e');
    }

    await engine!.cue(3);
    await waitPath('$media${_sep}a.mkv');
    await _until(() => engine!.state.duration != null, 'loaded');
    print('mpv end of a film without an out point: ${await ipc.get('end')}');
    expect(await end(), isNull, reason: '"none", per file');
    await seek(1.0);
    expect(await engine!.setInPoint(), closeTo(1.0, 0.05));
    await seek(4.0);
    final out = await engine!.setOutPoint();
    expect(out, closeTo(4.0, 0.05));
    expect(await end(), isNull, reason: 'set at the position: not applied now (it would end the film)');
    expect(engine!.state.outPending, isTrue);
    // A jump to 10 s before the out point: no earlier than the in point; now mpv plays to it.
    final t = await engine!.jumpBeforeOut(10);
    expect(t, closeTo(1.0, 0.05));
    print('mpv end after the jump: ${await ipc.get('end')}');
    expect(await end(), closeTo(out, 0.001));
    final sw = Stopwatch()..start();
    await engine!.play();
    await _until(() => engine!.state.ended, 'the out point', timeout: mpvWait, trace: trace);
    final pos = ((await ipc.get('time-pos')) as num).toDouble();
    print('played from ${t.toStringAsFixed(3)} to the out point ${out.toStringAsFixed(3)}: ended at $pos after '
        '${sw.elapsedMilliseconds} ms');
    expect(pos, closeTo(out, 0.1));
    expect(await ipc.get('eof-reached'), isTrue);
    // The next load starts at the in point; the next item (no out point) gets mpv's end back.
    await engine!.cue(3);
    await _until(() => engine!.state.duration != null && !engine!.state.busy, 'loaded again');
    final inS = engine!.show.items[3].inS!;
    // 0.57.8: mpv starts the lead (0.44 s here) before the in point and holds the in point's frame (the lead's hold);
    // the operator sees the in point
    final at = await pollProperty(ipc, 'time-pos', ready: (v) => v is num && (v - (inS - 0.44)).abs() <= 0.05);
    expect((at! as num).toDouble(), closeTo(inS - 0.44, 0.05));
    expect(engine!.state.position, closeTo(inS, 0.05));
    expect(await end(), closeTo(out, 0.001));
    await engine!.cue(1);
    await waitPath('$media${_sep}b.mkv');
    expect(await end(), isNull, reason: 'mpv restores the per-file end after the item');
    await engine!.stopToBlack();
  }, skip: skip);

  test('the confidence monitor: its own connection; a window picture about every second (none headless)', () async {
    if (sup == null) await startApp(); // (run alone with --plain-name)
    await engine!.cue(1, play: true);
    // (20 s: after the earlier steps, under the load of the whole suite, this load once took over 10 s)
    await _until(() => engine!.state.filmPlaying, 'b playing', timeout: mpvWait);
    // 0.46.3 (P12t, our gate of 2026-10-25 at 100 % CPU: two pictures took 3.6 s and the 3 s film had ended):
    // "the film played on" is proved by what the engine did while the monitor ran, not by a moment on the clock: the
    // film never stopped or paused before its own end (an end at its last frame is the film playing on), and no mpv
    // alarm came. Just as strict on a quiet PC; a busy one may only reach the end first.
    String? stoppedEarly;
    var reachedEnd = false;
    final alarmsBefore = {for (final a in engine!.state.alarms) a.code};
    final watch = engine!.states.listen((st) {
      if (stoppedEarly != null || reachedEnd) return; // after its own end, b goes to the holding picture
      final end = st.duration;
      if (st.ended || (end != null && st.position >= end - 0.3)) {
        reachedEnd = true;
      } else if (!st.filmPlaying) {
        stoppedEarly = 'output ${st.output.name}, paused ${st.paused}, at ${st.position} of ${st.duration}';
      }
    });
    bool playedOn() => stoppedEarly == null && !engine!.state.alarms.any((a) => a.code.startsWith('mpv.') && !alarmsBefore.contains(a.code));
    final mon = ConfidenceMonitor(
      connect: () async => MpvIpc(await connectMpv(pipe, timeout: const Duration(seconds: 15))),
      dir: '${state.path}${_sep}monitor',
    );
    final frames = <MonitorFrame>[];
    final frameAt = <int>[];
    mon.views.listen((v) {
      if (v.frame != null && (frames.isEmpty || !identical(frames.last, v.frame))) {
        frames.add(v.frame!);
        frameAt.add(DateTime.now().millisecondsSinceEpoch);
      }
    });
    final sw = Stopwatch()..start();
    await mon.start();
    // Its pictures as they come (P8: not a fixed 2.3 s), or its own stop.
    await _until(() => frames.length >= 2 || !mon.on, 'two pictures', timeout: mpvWait);
    final secs = sw.elapsedMilliseconds / 1000;
    final ok = mon.on;
    final off = mon.view;
    await mon.dispose();
    print('confidence monitor: ${frames.length} pictures in $secs s, '
        '${frames.map((f) => f.bytes == null ? 'none' : '${f.bytes!.length} B ${f.ms} ms').join(', ')}'
        '${ok ? '' : '; it turned itself off: ${off.offMsg?.code} (${off.offMsg})'}');
    if (!ok) {
      // Its own protection, not a fault: a picture that took over 0.5 s (a loaded PC) turns it off,
      // as BLACKOUT could wait that long. Anything else is a fault.
      expect(off.offMsg?.code, 'monitor.slow', reason: 'it turned itself off for another reason: ${off.offMsg}');
      await watch.cancel();
      expect(playedOn(), isTrue, reason: 'the film played on ($stoppedEarly; alarms ${engine!.state.alarms})');
      await engine!.stopToBlack();
      return;
    }
    expect(frames.length, greaterThanOrEqualTo(2));
    // About one picture a second (0.42.0: measured between the pictures; a loaded PC only makes the
    // second later, and _until above bounds that): never two at once.
    expect(frameAt[1] - frameAt[0], greaterThanOrEqualTo(700), reason: 'pictures about every second ($secs s for two)');
    if (_window) {
      expect(frames.every((f) => f.bytes != null && f.bytes!.length > 1000), isTrue);
    } else {
      expect(frames.every((f) => f.note == 'no picture (black)'), isTrue, reason: '--vo=null has no window to take');
    }
    await watch.cancel();
    expect(playedOn(), isTrue, reason: 'the film played on ($stoppedEarly; alarms ${engine!.state.alarms})');
    await engine!.stopToBlack();
  }, skip: skip);

  test("the playlist editor's API: a new show, a film added and edited, saved, opened again and played; an edit while it plays",
      () async {
    if (sup == null) await startApp(); // (run alone with --plain-name)
    final path = '$media${_sep}editor-it.show.json';
    try {
      ShowEditor.createFileSync(path, (SettingsDraft.newShow(current: show)..set('title', 'editor')).values);
      final added = ShowEditor.editFileSync(path, AddFilms(['$media${_sep}b.mkv']));
      expect(added.addedIds, ['b']);
      ShowEditor.editFileSync(path, EditItem('b', {'end_action': 'hold', 'title': 'Film B'}));
      final reopened = await ShowFile.load(path);
      expect(reopened.items.single.film, 'b.mkv', reason: 'inside the show folder: relative, forward slashes');
      expect(reopened.items.single.endAction, EndAction.hold);
      await engine!.loadShow(reopened, path: path);
      await engine!.cue(0, play: true);
      await waitPath('$media${_sep}b.mkv');
      await _until(() => engine!.state.filmPlaying && engine!.state.position > 0.3, 'b playing', trace: trace);
      // While it plays: a film added before it; the engine keeps playing b, now item 2.
      final edit = AddFilms(['$media${_sep}a.mkv'], at: 0);
      engine!.checkEdit(edit); // as the app: the lock's rules first, then the file
      final live = ShowEditor.editFileSync(path, edit);
      await engine!.applyEdit(live.after);
      expect(engine!.state.itemIndex, 1);
      expect(engine!.state.item!.title, 'Film B');
      expect(await sup!.ipc!.get('user-data/ecoframes/item'), '1');
      expect(() => engine!.checkEdit(const RemoveItem('b')), throwsA(isA<EngineRefused>()));
      await _until(() => engine!.state.ended, 'b ended (hold)', timeout: mpvWait, trace: trace);
      expect(engine!.state.itemIndex, 1);
      await engine!.stopToBlack();
    } finally {
      if (engine!.state.locked) await engine!.stopToBlack();
      await engine!.loadShow(show);
      try {
        File(path).deleteSync();
      } catch (_) {}
    }
  }, skip: skip);

  test('the holding slide (P4): mpv shows the slide as the holding picture; a new one replaces it at once', () async {
    if (sup == null) await startApp(); // (run alone with --plain-name)
    final a = '${state.path}$_sep${slidePrefix}aaaa.png', b = '${state.path}$_sep${slidePrefix}bbbb.png';
    File('$media${_sep}holding.png').copySync(a);
    File('$media${_sep}holding.png').copySync(b);
    final slideShow = Show(
      title: 'slide',
      audio: show.audio,
      projector: show.projector,
      holdingPicture: 'holding.png',
      holdingSlide: const HoldingSlideConfig(),
      baseDir: media,
      items: show.items,
    );
    try {
      if (engine!.state.output == Output.film) await engine!.stopToBlack();
      await engine!.setHoldingSlide(a);
      await engine!.loadShow(slideShow);
      await waitPath(a);
      expect(engine!.state.output, Output.holding);
      await engine!.setHoldingSlide(b);
      await waitPath(b);
      await _until(() => engine!.state.output == Output.holding, 'the holding picture');
      // a film loaded: the projector keeps it; the new slide waits for the next holding picture
      await engine!.cue(1);
      await waitPath('$media${_sep}b.mkv');
      await engine!.setHoldingSlide(a);
      expect(await sup!.ipc!.get('path'), '$media${_sep}b.mkv');
      await engine!.showHolding();
      await waitPath(a);
    } finally {
      await engine!.setHoldingSlide(null);
      if (engine!.state.output == Output.film) await engine!.stopToBlack();
      await engine!.loadShow(show);
    }
  }, skip: skip);

  test('cues (P4): OSC at the start, 1 s in and at the end, a prompt 1 s before the end, from the real film', () async {
    if (sup == null) await startApp(); // (run alone with --plain-name)
    final rx = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    final got = <(OscMessage, double)>[];
    final sw = Stopwatch()..start();
    rx.listen((e) {
      if (e != RawSocketEvent.read) return;
      // Every datagram waiting: two may come with one read event.
      for (var d = rx.receive(); d != null; d = rx.receive()) {
        got.add((OscMessage.decode(d.data), sw.elapsedMilliseconds / 1000));
      }
    });
    final cueShow = ShowFile.parse(jsonEncode({
      'format': 'ecoframes-show',
      'version': 1,
      'audio': {'output': 'null', 'channels': 4},
      'projector': {'fullscreen': false},
      'holding_picture': 'holding.png',
      'cue_targets': {
        'desk': {'address': '127.0.0.1', 'port': rx.port},
      },
      'items': [
        {
          'id': 'b',
          'film': 'b.mkv',
          'cues': [
            {'at': 'start', 'osc': {'target': 'desk', 'path': '/cue/start', 'args': [1]}},
            {'at': 'start+1', 'osc': {'target': 'desk', 'path': '/cue/one', 'args': [0.5, 'half']}},
            {'at': 'end-1', 'prompt': 'Ushers to the doors'},
            {'at': 'end', 'osc': {'target': 'desk', 'path': '/cue/end'}},
          ],
        },
      ],
    }), baseDir: media);
    final lines = <(String, Map<String, Object?>)>[];
    // the film's position as each cue fired (the runner fires on the engine's position)
    final firedAt = <double>[];
    final prompts = PromptBoard(log: (t, d) => lines.add((t, d)));
    final runner = CueRunner(
        adapters: [OscCueAdapter(), prompts],
        log: (t, d) {
          lines.add((t, d));
          if (t == 'cue_fired') firedAt.add(engine!.state.position);
        })
      ..setShow(cueShow);
    var ended = false;
    final subs = [
      engine!.events.listen(runner.onEvent),
      engine!.states.listen(runner.onState),
      engine!.events.listen((e) => ended |= e.type == ShowEvent.ended),
    ];
    try {
      await engine!.loadShow(cueShow);
      sw.reset();
      await engine!.cue(0, play: true);
      // the event: the end action (the holding picture) follows at once and clears the state's `ended`
      await _until(() => ended, 'b ended', timeout: mpvWait, trace: trace);
      await _until(() => got.length >= 3, 'three OSC messages', timeout: mpvWait);
      await runner.settle();
      print('cues on the real film: ${[for (final (m, t) in got) '${m.path} at ${t.toStringAsFixed(2)} s'].join(', ')}; '
          'prompt: ${prompts.active.map((p) => p.text)}');
      expect(got.map((g) => g.$1.path), ['/cue/start', '/cue/one', '/cue/end']);
      expect(got[1].$1.args[1], 'half');
      // 0.42.0 (our loaded gate saw 2.32 s of wall time for 1 s of film): the film's own position when
      // each cue fired, not the wall clock; the wall times are printed above.
      final fired = [for (final l in lines) if (l.$1 == 'cue_fired') l];
      final one = fired.indexWhere((l) => l.$2['at'] == 'start+1');
      expect(one, greaterThanOrEqualTo(0), reason: '$fired');
      expect(firedAt[one], inInclusiveRange(1.0, 2.9), reason: '1 s of film after the start (b.mkv is 3 s long): $firedAt');
      expect([for (final l in fired) l.$2['reason']], ['start', 'position', 'position', 'end'], reason: '$fired');
      expect(got[2].$2, greaterThan(got[1].$2), reason: 'the end after 1 s in');
      expect(prompts.active.single.text, 'Ushers to the doors');
      expect(lines.where((l) => l.$1 == 'cue_fired'), hasLength(4));
    } finally {
      for (final s in subs) {
        await s.cancel();
      }
      rx.close();
      await prompts.dispose();
      if (engine!.state.locked || engine!.state.output == Output.film) await engine!.stopToBlack();
      await engine!.loadShow(show);
    }
  }, skip: skip);

  test('OSC in (P8): a sender made here; pause refused during the film, BLACKOUT taken, the state replied', () async {
    final ipc = sup!.ipc!;
    final lines = <(String, Map<String, Object?>)>[];
    final remote = OscRemote(host: _EngineHost(engine!), log: (t, d) => lines.add((t, d)));
    // (port 0: the system gives a free one; a probed port could be taken by a test running meanwhile)
    await remote.configure(const OscInConfig(on: true, port: 0));
    final port = remote.boundPort!;
    expect(remote.listening, '127.0.0.1:$port');
    final tx = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    final replies = <OscMessage>[];
    tx.listen((e) {
      if (e != RawSocketEvent.read) return;
      for (var d = tx.receive(); d != null; d = tx.receive()) {
        replies.add(OscMessage.decode(d.data));
      }
    });
    final sub = engine!.states.listen(remote.onState);
    Future<Map<String, Object?>> send(OscMessage m) async {
      final n = lines.where((l) => l.$1 == 'remote').length;
      final sw = Stopwatch()..start();
      tx.send(m.encode(), InternetAddress.loopbackIPv4, port);
      await _until(() => lines.where((l) => l.$1 == 'remote').length > n, 'the remote line of ${m.path}', timeout: mpvWait);
      print('OSC in: ${m.path} ${m.args.join(' ')} answered in ${sw.elapsedMilliseconds} ms');
      return lines.where((l) => l.$1 == 'remote').last.$2;
    }

    try {
      // (item d: a.mkv, 6 s, held at its end; the steps seek back so it never ends meanwhile)
      await engine!.cue(3, play: true);
      await _until(() => engine!.state.filmPlaying && engine!.state.position > 0.3, 'd playing', timeout: mpvWait);
      // (0.24.0: the frame rate known before any message, so every timecode replied has its frames;
      // on a loaded PC mpv reports it seconds after the film plays)
      await _until(() => engine!.state.rate != null, 'the film\'s frame rate', timeout: mpvWait);
      // Pausing a film that plays asks the operator: refused, the film plays on.
      final pause = await send(const OscMessage('/showplayer/pause'));
      expect(pause['result'], 'refused');
      expect((pause['reason']! as Msg).code, 'remote.needs_operator');
      expect(await ipc.get('pause'), isFalse);
      // BLACKOUT is always taken: the picture goes, the film runs on; then back.
      expect((await send(const OscMessage('/showplayer/blackout', [1])))['result'], 'done');
      expect(await ipc.get('vid'), isFalse);
      expect(await ipc.get('pause'), isFalse);
      expect((await send(const OscMessage('/showplayer/blackout', [0])))['result'], 'done');
      await _picture(ipc, 'BLACKOUT off by OSC');
      await _seek(ipc, 0.5, 'absolute');
      await _until(() => engine!.state.filmPlaying, 'd playing again');
      // The holding picture during the film asks too: refused.
      expect((await send(const OscMessage('/showplayer/holding')))['result'], 'refused');
      expect(engine!.state.output, Output.film);
      // The replies: the outcome and the state, with the film's timecode.
      // (0.24.0: polled until both replies came and a timecode with its frames: the timecode is pushed
      // at most once a second, and the one sent under BLACKOUT has none; on a loaded PC they come late)
      final tcRe = RegExp(r'^00:00:0\d:\d\d$');
      await _until(
          () =>
              replies.where((m) => m.path == '/showplayer/reply').map((m) => m.args[1]).toSet().containsAll([0, 1]) &&
              replies.any((m) => m.path == '/showplayer/timecode') &&
              tcRe.hasMatch('${replies.lastWhere((m) => m.path == '/showplayer/timecode').args.single}'),
          'the replies',
          timeout: mpvWait);
      expect(replies.where((m) => m.path == '/showplayer/reply').map((m) => m.args[1]), containsAll([0, 1]));
      expect(replies.lastWhere((m) => m.path == '/showplayer/state').args, ['playing']);
      final tc = replies.lastWhere((m) => m.path == '/showplayer/timecode').args.single as String;
      expect(tc, matches(RegExp(r'^00:00:0\d:\d\d$')));
    } finally {
      await sub.cancel();
      tx.close();
      await remote.dispose();
      if (engine!.state.blackout) await engine!.setBlackout(false);
      await engine!.stopToBlack();
    }
  }, skip: skip);

  test("poster thumbnails (P5): one frame of the real film, 10 % in, by a short mpv of its own; the show's mpv untouched", () async {
    final dir = '${state.path}${_sep}thumbs';
    final m = ThumbnailMaker(mpvPath: mpvPath!, dir: dir, width: 160);
    final pidBefore = sup!.status.pid;
    final sw = Stopwatch()..start();
    final p = await m.thumbnail('$media${_sep}a.mkv');
    print('poster of a.mkv in ${sw.elapsedMilliseconds} ms: $p');
    expect(p, isNotNull, reason: '${m.failed}');
    final bytes = File(p!).readAsBytesSync();
    expect(bytes.sublist(0, 2), [0xFF, 0xD8], reason: 'a JPEG');
    // The JPEG's own size: the SOF0 marker holds height and width.
    var i = 2;
    int? w, h;
    while (i + 9 < bytes.length) {
      if (bytes[i] == 0xFF && (bytes[i + 1] == 0xC0 || bytes[i + 1] == 0xC2)) {
        h = bytes[i + 5] << 8 | bytes[i + 6];
        w = bytes[i + 7] << 8 | bytes[i + 8];
        break;
      }
      i += 2 + (bytes[i + 2] << 8 | bytes[i + 3]);
    }
    expect(w, 160);
    expect(h, 90, reason: '16:9 kept');
    expect(m.cached('$media${_sep}a.mkv'), p);
    expect(sup!.status.pid, pidBefore);
    expect(sup!.status.health, EngineHealth.ready);
  }, skip: skip);
}
