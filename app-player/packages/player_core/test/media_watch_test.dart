// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_mpv.dart';

const _video = {
  'w': 1998, 'h': 1080, 'aspect': 1.85, 'aspect-name': '1.85:1', 'colormatrix': 'bt.709', 'colorlevels': 'limited', //
  'primaries': 'bt.709', 'gamma': 'bt.1886', 'pixelformat': 'yuv420p',
};
const _quad = {'samplerate': 48000, 'channels': 'quad', 'channel-count': 4, 'format': 's16'};

void main() {
  group('MediaWatch', () {
    late MediaWatch w;
    setUp(() => w = MediaWatch());
    void up(String n, Object? v, {bool shown = true, bool playing = true, String at = '00:10:00'}) =>
        w.update(n, v, pictureShown: shown, playing: playing, at: at);

    test('the values, calm: no warning for a normal start', () {
      up('video-params', _video);
      up('audio-params', _quad);
      up('audio-out-params', _quad, playing: false);
      up('current-ao', 'wasapi');
      up('hwdec-current', 'd3d11va');
      up('frame-drop-count', 0);
      up('decoder-frame-drop-count', 0);
      w.setFps(24);
      final v = w.view;
      expect([v.video!.width, v.video!.height, v.video!.aspectName, v.video!.colorlevels], [1998, 1080, '1.85:1', 'limited']);
      expect(v.fps, 24);
      expect(v.audioOut.toString(), '48 kHz quad s16');
      expect(v.audioIn, v.audioOut);
      expect([v.ao, v.hwdec, v.frameDrops, v.decoderDrops], ['wasapi', 'd3d11va', 0, 0]);
      expect(v.warnings, isEmpty);
    });

    test('the picture only while the film shows: not the holding picture (armed), not the black of BLACKOUT', () {
      up('video-params', {'w': 640, 'h': 360}, shown: false);
      expect(w.view.video, isNull);
      up('video-params', _video);
      up('video-params', null); // BLACKOUT: no picture
      up('video-params', {'w': 640, 'h': 360}, shown: false);
      expect(w.view.video!.width, 1998, reason: 'the last known picture of the film stays');
      expect(w.view.warnings, isEmpty);
    });

    test('warnings when values change badly: dropped frames (one line), the output closed, the format changed', () {
      up('audio-out-params', _quad);
      up('frame-drop-count', 7); // the counter mpv had before this film
      up('frame-drop-count', 7);
      expect(w.view.frameDrops, 0);
      expect(w.view.warnings, isEmpty);
      up('frame-drop-count', 9, at: '00:41:12');
      up('decoder-frame-drop-count', 0);
      up('decoder-frame-drop-count', 1, at: '00:41:13');
      expect(w.view.frameDrops, 2);
      expect(w.view.decoderDrops, 1);
      expect(w.view.warnings, ['dropped frames: 3 so far (last at 00:41:13)']);
      up('audio-out-params', null, playing: false);
      expect(w.view.warnings, hasLength(1), reason: 'paused: closing the output is no alarm');
      up('audio-out-params', _quad);
      up('audio-out-params', null, at: '00:50:00');
      expect(w.view.warnings.last, 'the audio output closed at 00:50:00');
      up('video-params', _video);
      up('video-params', {..._video, 'aspect': 1.8500001}, playing: false); // the same picture, settling
      up('video-params', {..._video, 'w': 1280, 'h': 720}, playing: false); // while it opens: no warning
      expect(w.view.warnings.last, 'the audio output closed at 00:50:00');
      up('video-params', _video);
      up('video-params', {..._video, 'w': 1280, 'h': 720}, at: '01:00:00');
      expect(w.view.warnings.last, 'the picture changed at 01:00:00: 1998x1080 -> 1280x720');
      expect(w.view.warnings, hasLength(MediaWatch.maxWarnings));
      w.reset();
      expect(w.view.warnings, isEmpty);
      expect(w.view.isEmpty, isTrue);
    });
  });

  group('the engine', () {
    late Directory dir;
    late FakeMpv mpv;
    late MpvIpc ipc;
    late ShowEngine engine;
    String f(String n) => '${dir.path}${Platform.pathSeparator}$n';

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('media_test');
      for (final n in ['film0.mkv', 'holding.png']) {
        await File(f(n)).writeAsString('x');
      }
      mpv = FakeMpv();
      ipc = MpvIpc(mpv.connect());
      engine = ShowEngine(
        show: Show(
          audio: const AudioConfig(output: AudioOutput.none),
          holdingPicture: 'holding.png',
          baseDir: dir.path,
          items: const [ShowItem(id: 'a', film: 'film0.mkv')],
        ),
        audioCheckTimeout: const Duration(milliseconds: 200),
      );
      await engine.bind(ipc, reattached: false);
      await settle();
    });
    tearDown(() async {
      await engine.dispose();
      await ipc.close();
      await dir.delete(recursive: true);
    });

    test('a loaded film fills the strip; the holding picture does not; stop empties it', () async {
      expect(engine.state.media.isEmpty, isTrue);
      await engine.cue(0);
      await settle(20);
      final m = engine.state.media;
      expect(m.video!.width, 1920);
      expect(m.fps, 25);
      expect(m.audioOut.toString(), '48 kHz quad s16');
      expect(m.frameDrops, 0);
      await engine.stopToBlack();
      expect(engine.state.media.isEmpty, isTrue);
    });

    test('armed: the cover-art picture is not the film\'s; GO shows the film\'s', () async {
      await engine.arm(0);
      await settle(20);
      expect(mpv.props['video-params'], mpv.holdingParams, reason: 'mpv shows the holding picture');
      expect(engine.state.media.video, isNull);
      await engine.go();
      await settle(20);
      expect(engine.state.media.video!.width, 1920);
      expect(engine.state.media.warnings, isEmpty, reason: 'GO is no picture change');
    });

    test('dropped frames while it plays: a warning', () async {
      await engine.cue(0, play: true);
      await settle(20);
      await ipc.command(['set_property', 'frame-drop-count', 3]); // (the fake's way to say mpv dropped 3)
      await settle();
      expect(engine.state.media.frameDrops, 3);
      expect(engine.state.media.warnings.single, startsWith('dropped frames: 3 so far'));
    });
  });
}
