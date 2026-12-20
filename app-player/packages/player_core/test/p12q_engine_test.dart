// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.46.0 (P12q): the engine's two calls for an Inclusia restart ([HubRestartWatch]): [ShowEngine.resumePlaying]
/// (the film lost with the card plays again by itself from its position, from black with a fade in) and
/// [ShowEngine.reopenSound] (mpv kept running with the film: its sound opens again on the card's new device).
library;

import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_mpv.dart';

void main() {
  late Directory dir;
  late FakeMpv mpv;
  late MpvIpc ipc;
  late ShowEngine engine;
  final sep = Platform.pathSeparator;

  String f(String name) => '${dir.path}$sep$name';

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('p12q_engine');
    for (final n in ['film.mkv', 'holding.png']) {
      await File(f(n)).writeAsString('x');
    }
    mpv = FakeMpv();
    mpv.durations[f('film.mkv')] = 3600;
    ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
    engine = ShowEngine(
      show: Show(
        title: 'p12q',
        // (no sound check on the fake: the output the film plays to is not what these two calls are about)
        audio: const AudioConfig(output: AudioOutput.none, channels: 4),
        holdingPicture: 'holding.png',
        baseDir: dir.path,
        items: const [ShowItem(id: 'film', film: 'film.mkv', title: 'Film')],
      ),
      audioCheckTimeout: const Duration(milliseconds: 300),
    );
    await engine.bind(ipc, reattached: false);
    await settle();
  });
  tearDown(() async {
    await engine.dispose();
    await ipc.close();
    await dir.delete(recursive: true);
  });

  test('resumePlaying: the film from its position, playing, from black with a fade in; refused while a film is loaded', () async {
    await engine.setBlackout(true);
    await settle();
    final from = mpv.commands.length;
    await engine.resumePlaying(0, 1195, fadeInS: 2);
    await waitFor(() => engine.state.filmPlaying);
    await settle(20);
    expect(engine.state.itemIndex, 0);
    expect(engine.state.blackout, isFalse, reason: 'the picture comes back with the fade in');
    expect(engine.state.position, closeTo(1195, 0.5));
    final load = mpv.commands.skip(from).firstWhere((c) => c[0] == 'loadfile');
    final opts = load[4] as Map;
    expect('${opts['start']}', '1195');
    expect('${opts['contrast']}', '-100', reason: 'the fade in starts from black');
    await expectLater(engine.resumePlaying(0, 10), throwsA(isA<EngineRefused>()));
  });

  test('reopenSound: the card\'s new device and ao-reload, the film goes on', () async {
    await engine.cue(0, play: true);
    await waitFor(() => engine.state.filmPlaying);
    await settle(10);
    final from = mpv.commands.length;
    await engine.reopenSound(const AudioConfig(output: AudioOutput.hub, device: 'wasapi/{hub4-new}', channels: 4));
    await settle();
    final after = mpv.commands.skip(from).toList();
    expect(after.any((c) => c[0] == 'set_property' && c[1] == 'audio-device' && c[2] == 'wasapi/{hub4-new}'), isTrue, reason: '$after');
    expect(after.last, ['ao-reload']);
    expect(engine.show.audio.device, 'wasapi/{hub4-new}');
    expect(engine.state.filmPlaying, isTrue);
    expect(after.where((c) => c[0] == 'loadfile' || c[0] == 'stop'), isEmpty);
  });
}
