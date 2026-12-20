// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.18.0 (P11g) against the real pinned mpv (C:\tools\mpv, read only): a setup pattern made by the
/// app shown as the holding picture is (its size read back from mpv), BLACKOUT over it and lifted,
/// taken down back to the holding picture; a channel's 1 kHz tone through the card's format with
/// nothing converted (the decoded audio = the output: quad, 48 kHz, 16 bits), looped, under the
/// pattern as its picture; a walk; the sync test's live source with the film's lead.
///
/// As real_mpv_test.dart: never the hub's card or exclusive mode (`--ao=null`), `--vo=null` (with
/// PLAYER_MPV_WINDOW=1 a 320x180 window). Skipped without mpv or ffmpeg.
@Tags(['mpv'])
library;

import 'dart:io';
import 'dart:math' as math;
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
final _window = Platform.environment['PLAYER_MPV_WINDOW'] == '1';

class _BoxGlyphs implements GlyphSource {
  @override
  Future<Map<int, Glyph>> glyphs(double size, Set<int> codePoints) async {
    final w = math.max(1, (size * 0.5).round()), h = math.max(1, size.round());
    return {for (final c in codePoints) c: Glyph(advance: w + 1.0, width: w, height: h, alpha: Uint8List(w * h)..fillRange(0, w * h, 255))};
  }
}

void main() {
  final mpvPath = _mpv();
  final ffmpeg = _ffmpeg();
  final skip = mpvPath == null ? 'the pinned mpv is not installed' : (ffmpeg == null ? 'no ffmpeg' : false);

  late Directory state;
  late ShowEngine engine;
  late PatternMaker patterns;
  late SoundCheckMaker sounds;
  MpvSupervisor? sup;
  final events = <ShowEvent>[];
  final pipe = Platform.isWindows
      ? '\\\\.\\pipe\\ecoframes-show-player-it-p11g-$pid'
      : '${Directory.systemTemp.path}/ecoframes-show-player-it-p11g-$pid.sock';
  const mode = ProjectorMode(1920, 1080, refreshHz: 60);
  const words = PatternWords(title: 'GRID', mode: '1920 x 1080 at 60 Hz');

  MpvIpc ipc() => sup!.ipc!;
  Future<Object?> get(String p) => ipc().tryGet(p);

  setUpAll(() async {
    if (skip != false) return;
    state = await Directory.systemTemp.createTemp('player-it-p11g');
    final holding = '${state.path}${_sep}holding.png';
    final r = await Process.run(ffmpeg!, ['-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'color=c=0x1F3B6B:s=320x180', '-frames:v', '1', holding]);
    if (r.exitCode != 0) throw StateError('ffmpeg: ${r.stderr}');
    patterns = PatternMaker(dir: '${state.path}${_sep}patterns', renderer: PatternRenderer(_BoxGlyphs()));
    sounds = SoundCheckMaker(dir: '${state.path}${_sep}soundcheck');
    final show = Show(
      title: 'p11g',
      audio: const AudioConfig(output: AudioOutput.none, channels: 4),
      projector: const ProjectorConfig(fullscreen: false),
      sync: const SyncConfig(presentationMs: 500, projectorLagMs: 60),
      holdingPicture: 'holding.png',
      baseDir: state.resolveSymbolicLinksSync(),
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
      extraArgs: _window ? const ['--geometry=320x180+40+40', '--hwdec=no'] : const ['--vo=null', '--hwdec=no'], // (0.24.0: no d3d11 setup stall on a loaded PC)
    ));
    await until(() => engine.state.output == Output.holding, 'the holding picture');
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

  test('a pattern at 1920 x 1080 on the projector; BLACKOUT over it; taken down to the holding picture', () async {
    final png = await patterns.make(PatternId.grid, mode, words);
    await engine.showTest(TestSignal(pattern: PatternId.grid, picture: png, mode: mode));
    await until(() => engine.state.output == Output.test, 'the pattern');
    final vp = await pollProperty(ipc(), 'video-params', ready: (v) => v is Map && v['w'] == 1920);
    expect(vp, isA<Map<Object?, Object?>>());
    final v = vp! as Map;
    expect((v['w'], v['h']), (1920, 1080), reason: 'the pattern at its size, one pixel per pixel');
    expect('${await get('path')}', png);
    await engine.setBlackout(true);
    expect(await get('vid'), anyOf(false, 'no'));
    await engine.setBlackout(false);
    final again = await pollMap(ipc(), 'video-params');
    expect(again, isA<Map<Object?, Object?>>(), reason: 'the pattern back after BLACKOUT');
    await engine.endTest();
    await until(() => engine.state.output == Output.holding, 'the holding picture again');
    // The engine's state changes when it asks; mpv loads the picture in its own time (our
    // gate of 2026-10-05 01:40 still saw the pattern's path).
    expect('${await pollProperty(ipc(), 'path', ready: (p) => '$p'.endsWith('holding.png'))}', endsWith('holding.png'));
    final t = events.where((e) => e.type == ShowEvent.test).toList();
    expect([for (final e in t) e.data['on']], [true, false]);
  });

  test('a channel\'s 1 kHz tone in the card\'s format, nothing converted, looped, under the pattern', () async {
    final names = channelNames(4, null);
    final wav = await sounds.make(const SoundChoice(SoundKind.tone, channel: 1), names);
    final png = await patterns.make(PatternId.bars, mode, words);
    await engine.showTest(TestSignal(
        pattern: PatternId.bars, picture: png, sound: const SoundChoice(SoundKind.tone, channel: 1), audio: wav, mode: mode, channel: names[1]));
    final ap = await pollMap(ipc(), 'audio-params');
    final aop = await pollMap(ipc(), 'audio-out-params');
    expect(ap, isA<Map<Object?, Object?>>());
    final a = ap! as Map, o = aop! as Map;
    expect((a['samplerate'], a['format'], a['channel-count']), (48000, 's16', 4));
    expect(a['channels'], 'quad', reason: 'the channel mask 0x33 is mpv\'s quad');
    expect((o['samplerate'], o['format'], o['channels']), (a['samplerate'], a['format'], a['channels']), reason: 'played as it is');
    expect(await get('af'), anyOf(isEmpty, isNull));
    // looped: still playing after the 2 s file ended once
    await Future<void>.delayed(const Duration(milliseconds: 2600));
    expect(await get('idle-active'), false);
    expect(await get('eof-reached'), anyOf(false, isNull));
    expect(engine.state.output, Output.test);
    final tracks = await get('track-list');
    expect((tracks! as List).any((t) => t is Map && t['albumart'] == true), isTrue, reason: 'the pattern is its picture');
  });

  test('a walk through the channels plays; the sync test plays live with the film\'s lead', () async {
    final names = channelNames(4, null);
    final walk = await sounds.make(const SoundChoice(SoundKind.noise), names);
    await engine.showTest(TestSignal(sound: const SoundChoice(SoundKind.noise), audio: walk, osd: 'SOUND CHECK'));
    await until(() => engine.state.test?.sound?.walk == true, 'the walk');
    final p = await pollProperty(ipc(), 'time-pos', ready: (p) => p is num && p > 0.5);
    final pos = p is num && p > 0.5 ? p : null;
    expect(pos, isNotNull, reason: 'the walk plays');
    await engine.showTest(TestSignal(sync: true, audio: syncTestUrl(4), osd: 'SYNC TEST'));
    // 0.42.0 (our loaded gate read the walk's audio-params, then no time-pos between the files): the
    // sync test's source loaded first, then its sound and its time.
    expect('${await pollProperty(ipc(), 'path', ready: (p) => p is String && isSyncTestUrl(p))}', startsWith('av://lavfi:'));
    final ap = await pollMap(ipc(), 'audio-params');
    if (_window) await pollMap(ipc(), 'video-params');
    expect(ap, isA<Map<Object?, Object?>>());
    final sa = ap! as Map;
    expect((sa['samplerate'], sa['format'], sa['channels']), (48000, 's16', 'quad'));
    expect(await get('audio-delay'), closeTo(-0.44, 0.0005));
    final t0 = await pollProperty(ipc(), 'time-pos', ready: (t) => t is num);
    final t1 = await pollProperty(ipc(), 'time-pos', ready: (t) => t is num && t0 is num && t > t0);
    expect(t0 is num && t1 is num && t1 > t0, isTrue, reason: 'the live source runs: $t0 -> $t1');
    await engine.endTest();
    await until(() => engine.state.output == Output.holding, 'the holding picture');
  });
}
