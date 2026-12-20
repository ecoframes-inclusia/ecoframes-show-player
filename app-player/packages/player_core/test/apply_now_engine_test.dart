// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.0 (C, our 11-20 request): Sound and languages' Apply now on the fake mpv: the loaded film's sound
/// changed in the show is seen ([PlayerState.soundChanged]); [ShowEngine.replayHere] stops it (the house lights stay),
/// gives Inclusia its plan through the normal path before a start, and loads it again at its place, playing on (a
/// paused film stays paused); refused when nothing changed, while armed or at its end.
library;

import 'dart:async';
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
  final events = <ShowEvent>[];
  final prepared = <(String, bool)>[];

  String f(String name) => '${dir.path}$sep$name';

  Show show({Map<String, Object?> extra = const {}}) => Show(
        audio: const AudioConfig(output: AudioOutput.none, channels: 4),
        holdingPicture: 'holding.png',
        baseDir: dir.path,
        extra: extra,
        items: const [ShowItem(id: 'a', film: 'film0.mkv'), ShowItem(id: 'b', film: 'film1.mkv')],
      );

  var seen = 0;
  Future<void> loaded() async {
    await waitFor(() => events.where((e) => e.type == ShowEvent.audioCheck).length > seen);
    seen++;
  }

  int loads() => mpv.commands.where((c) => c.isNotEmpty && c[0] == 'loadfile').length;

  setUp(() async {
    events.clear();
    prepared.clear();
    seen = 0;
    dir = await Directory.systemTemp.createTemp('apply_now_engine_test');
    for (final n in ['film0.mkv', 'film1.mkv', 'holding.png']) {
      await File(f(n)).writeAsString('x');
    }
    mpv = FakeMpv();
    mpv.durations[f('film0.mkv')] = 600;
    ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
    engine = ShowEngine(show: show(), audioCheckTimeout: const Duration(milliseconds: 300));
    engine.beforeFilmStart = (item, {required play, required arm}) async => prepared.add((item.id, play));
    engine.events.listen(events.add);
    await engine.bind(ipc, reattached: false);
    await settle();
  });
  tearDown(() async {
    await engine.dispose();
    await ipc.close();
    await dir.delete(recursive: true);
  });

  Future<void> playTo(double s) async {
    await engine.cue(0);
    await loaded();
    await engine.playPause();
    await settle();
    mpv.advance(s);
    await settle();
  }

  test('a playing film: refused while nothing changed; after a change it plays on from its place with the new sound', () async {
    await playTo(42);
    expect(engine.state.soundChanged, isFalse);
    await expectLater(engine.replayHere(), throwsA(isA<EngineRefused>().having((e) => e.msg.code, 'code', 'engine.apply_nothing')));
    // Sound and languages saved another hall language while the film plays
    await engine.applyEdit(show(extra: {'hall_language': 'eng'}));
    expect(engine.state.soundChanged, isTrue);
    final n = loads();
    prepared.clear();
    await engine.replayHere(fadeOutS: 0, fadeInS: 0);
    await loaded();
    await settle();
    expect(loads(), n + 1);
    final opts = mpv.lastCommand('loadfile')![4] as Map;
    expect(double.parse('${opts['start']}'), closeTo(42, 0.01), reason: 'at its place');
    expect(prepared, [('a', true)], reason: "the normal path before a start: Inclusia's plan and names");
    await waitFor(() => mpv.playing);
    expect(engine.state.filmPlaying, isTrue);
    expect(engine.state.itemIndex, 0);
    expect(engine.state.soundChanged, isFalse, reason: 'it plays with the new sound now');
    final apply = events.where((e) => e.type == ShowEvent.applyNow).single;
    expect(apply.data, {'position': 42.0, 'playing': true});
    final stop = events.lastWhere((e) => e.type == ShowEvent.stopped);
    expect(stop.data['why'], 'apply_now');
    expect(lightsSceneFor(stop, engine.show.items), isNull, reason: 'the house lights stay as they are');
    expect(lightsSceneFor(const ShowEvent(ShowEvent.stopped, item: 0), engine.show.items), LightsScene.end, reason: 'a real stop');
  });

  test('a paused film is loaded again paused at its place', () async {
    await playTo(10);
    await engine.playPause();
    await settle();
    expect(engine.state.paused, isTrue);
    await engine.applyEdit(show(extra: {'hall_language': 'fra'}));
    await engine.replayHere(fadeOutS: 0);
    await loaded();
    await settle();
    expect(double.parse('${(mpv.lastCommand('loadfile')![4] as Map)['start']}'), closeTo(10, 0.01));
    expect(prepared.last, ('a', false));
    expect(mpv.props['pause'], isTrue);
    expect(engine.state.paused, isTrue);
    expect(engine.state.started, isFalse, reason: 'not started again: the names may go before its Play');
  });

  test('the fade out before the stop (the default), as PLAY NOW', () async {
    await playTo(5);
    await engine.applyEdit(show(extra: {'hall_language': 'eng'}));
    final t = Timer.periodic(const Duration(milliseconds: 50), (_) => mpv.advance(0.05));
    try {
      await engine.replayHere();
    } finally {
      t.cancel();
    }
    await loaded();
    final opts = mpv.lastCommand('loadfile')![4] as Map;
    expect(double.parse('${opts['start']}'), closeTo(5, 0.01), reason: 'from where the fade began');
    expect(opts['volume'], '0', reason: 'it fades in again');
  });

  test('no film, armed, or nothing changed: refused, nothing stops', () async {
    await expectLater(engine.replayHere(), throwsA(isA<EngineRefused>().having((e) => e.msg.code, 'code', 'engine.no_film')));
    await engine.arm(0);
    await loaded();
    await engine.applyEdit(show(extra: {'hall_language': 'eng'}));
    await expectLater(engine.replayHere(), throwsA(isA<EngineRefused>().having((e) => e.msg.code, 'code', 'engine.apply_armed')));
    expect(events.where((e) => e.type == ShowEvent.stopped), isEmpty);
  });
}
