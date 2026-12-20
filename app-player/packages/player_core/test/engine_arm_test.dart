// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The engine's part of timed starts (arm, GO) and its event stream, on the fake mpv.
library;

import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_mpv.dart';
import 'load_wait.dart';

void main() {
  late Directory dir;
  late FakeMpv mpv;
  late MpvIpc ipc;
  late ShowEngine engine;
  final events = <ShowEvent>[];
  final sep = Platform.pathSeparator;

  String f(String name) => '${dir.path}$sep$name';

  Show show({bool holding = true}) => Show(
        title: 'test',
        audio: const AudioConfig(output: AudioOutput.none, channels: 4),
        sync: const SyncConfig(presentationMs: 500, projectorLagMs: 60),
        holdingPicture: holding ? 'holding.png' : null,
        baseDir: dir.path,
        items: const [
          ShowItem(id: 'a', film: 'film0.mkv', endAction: EndAction.holding, startAt: ClockTime(21, 0), inS: 2),
          ShowItem(id: 'b', film: 'film1.mkv', endAction: EndAction.black),
          ShowItem(id: 'voice', film: 'voice.flac'),
        ],
      );

  Future<void> start(Show s) async {
    engine = ShowEngine(show: s, audioCheckTimeout: const Duration(milliseconds: 300));
    events.clear();
    engine.events.listen(events.add);
    await engine.bind(ipc, reattached: false);
    await settle();
  }

  List<String> types() => events.map((e) => e.type).toList();

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('engine_arm_test');
    for (final n in ['film0.mkv', 'film1.mkv', 'voice.flac', 'holding.png']) {
      await File(f(n)).writeAsString('x');
    }
    mpv = FakeMpv()..audioOnly.add(f('voice.flac'));
    ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
  });
  tearDown(() async {
    await engine.dispose();
    await ipc.close();
    await dir.delete(recursive: true);
  });

  test('arm: the film loads paused at its in point, the projector keeps the holding picture', () async {
    await start(show());
    await engine.arm(0);
    await settle(20);
    final load = mpv.lastCommand('loadfile')!;
    expect(load[1], f('film0.mkv'));
    expect(load[4], {'start': '2', 'end': 'none', 'aid': '1', 'sub-delay': '0', 'secondary-sub-delay': '0', 'vid': 'no', 'cover-art-files': f('holding.png')});
    expect(mpv.props['pause'], true);
    expect(mpv.shownVideo, 2, reason: 'the cover-art track: the holding picture');
    final s = engine.state;
    expect(s.armed, isTrue);
    expect(s.armedIndex, 0);
    expect(s.armedOnHolding, isTrue);
    expect(s.output, Output.film);
    expect(s.locked, isTrue);
    expect(s.started, isFalse);
    expect(mpv.props['user-data/ecoframes/armed'], '0');
    await until(() => engine.state.audioOk, 'the audio check');
    expect(types(), containsAllInOrder([ShowEvent.holding, ShowEvent.armed, ShowEvent.audioCheck]));
  });

  test('arm without a holding picture: black until GO', () async {
    await start(show(holding: false));
    await engine.arm(0);
    await settle(20);
    expect(mpv.lastCommand('loadfile')![4], isNot(contains('cover-art-files')));
    expect(mpv.shownVideo, isNull);
    expect(engine.state.armedOnHolding, isFalse);
  });

  test('GO: the film\'s picture first, then play; started once, with the mode', () async {
    await start(show());
    await engine.arm(0);
    await settle(20);
    await engine.go();
    await settle(10);
    expect(mpv.shownVideo, 1, reason: 'the film\'s own track');
    expect(mpv.playing, isTrue);
    final vidSet = mpv.commands.lastIndexWhere((c) => c[0] == 'set_property' && c[1] == 'vid' && c[2] == 1);
    final playSet = mpv.commands.lastIndexWhere((c) => c[0] == 'set_property' && c[1] == 'pause' && c[2] == false);
    expect(vidSet, lessThan(playSet), reason: 'the picture is switched before the film plays');
    expect(engine.state.armed, isFalse);
    expect(engine.state.started, isTrue);
    expect(mpv.props['user-data/ecoframes/armed'], '');
    final started = events.where((e) => e.type == ShowEvent.started).single;
    expect(started.item, 0);
    expect(started.data['mode'], 'go');
    await engine.pause();
    await settle();
    await engine.play();
    await settle();
    expect(types().where((t) => t == ShowEvent.started), hasLength(1));
    expect(types(), containsAllInOrder([ShowEvent.paused, ShowEvent.resumed]));
  });

  test('Space (play) on an armed film is GO', () async {
    await start(show());
    await engine.arm(0);
    await settle(20);
    await engine.play();
    await settle(10);
    expect(mpv.shownVideo, 1);
    expect(mpv.playing, isTrue);
  });

  test('the scheduler\'s GO is refused after a failed audio check; the operator\'s is not', () async {
    mpv.audioOut = {'samplerate': 44100, 'channels': 'stereo', 'channel-count': 2, 'format': 's16'};
    await start(show());
    await engine.arm(0);
    await settle(20);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(engine.state.audioOk, isFalse);
    await expectLater(engine.go(auto: true), throwsA(isA<EngineRefused>()));
    expect(mpv.playing, isFalse);
    await engine.go();
    await settle(10);
    expect(mpv.playing, isTrue);
  });

  test('BLACKOUT while armed stays black; lifting it shows the holding picture again, not the film', () async {
    await start(show());
    await engine.arm(0);
    await settle(20);
    await engine.setBlackout(true);
    await settle();
    expect(mpv.shownVideo, isNull);
    await engine.setBlackout(false);
    await settle();
    expect(mpv.shownVideo, 2);
    // GO under BLACKOUT: the film plays black; lifting it shows the film.
    await engine.setBlackout(true);
    await engine.go();
    await settle(10);
    expect(mpv.playing, isTrue);
    expect(mpv.shownVideo, isNull);
    await engine.setBlackout(false);
    await settle();
    expect(mpv.shownVideo, 1);
  });

  test('an audio-only item: GO goes to black (no picture), the holding picture does not stay', () async {
    await start(show());
    await engine.arm(2);
    await settle(20);
    expect(mpv.shownVideo, 1, reason: 'the holding picture as cover art (track 1: the file has no video)');
    await engine.go();
    await settle(10);
    expect(mpv.shownVideo, isNull);
    expect(mpv.playing, isTrue);
  });

  test('arm is refused while another film plays, allowed again for a cued, unstarted one', () async {
    await start(show());
    await engine.cue(1);
    await settle(10);
    await engine.play();
    await settle(10);
    await expectLater(engine.arm(0), throwsA(isA<EngineRefused>()));
    await engine.stopToBlack();
    await engine.cue(0);
    await settle(10);
    await engine.arm(0);
    await settle(20);
    expect(engine.state.armed, isTrue);
  });

  test('cueing, holding or stopping ends the armed state', () async {
    await start(show());
    await engine.arm(0);
    await settle(20);
    await engine.cue(1);
    await settle(10);
    expect(engine.state.armed, isFalse);
    expect(mpv.lastCommand('loadfile')![4], isNot(contains('vid')));
    await expectLater(engine.arm(0), throwsA(isA<EngineRefused>()), reason: 'another film is cued');
    await engine.stopToBlack();
    await engine.arm(0);
    await settle(20);
    await engine.showHolding();
    expect(engine.state.armed, isFalse);
    await engine.arm(0);
    await settle(20);
    await engine.stopToBlack();
    expect(engine.state.armed, isFalse);
    expect(mpv.props['user-data/ecoframes/armed'], '');
  });

  test('events: cued, started (play), ended with the end action, stopped, blackout', () async {
    await start(show());
    mpv.durations[f('film1.mkv')] = 3;
    await engine.cue(1);
    await settle(10);
    await engine.play();
    await settle(10);
    await engine.setBlackout(true);
    await engine.setBlackout(false);
    mpv.advance(5);
    await settle(20);
    expect(types(), containsAllInOrder([
      ShowEvent.cued, ShowEvent.audioCheck, ShowEvent.started, ShowEvent.blackout, ShowEvent.blackout, //
      ShowEvent.ended, ShowEvent.stopped,
    ]));
    expect(types(), isNot(contains(ShowEvent.paused)), reason: "mpv's own pause at the end is not the operator's");
    final ended = events.firstWhere((e) => e.type == ShowEvent.ended);
    expect(ended.item, 1);
    expect(ended.data['end_action'], 'black');
    expect(events.firstWhere((e) => e.type == ShowEvent.started).data['mode'], 'play');
    expect(events.firstWhere((e) => e.type == ShowEvent.blackout).data, containsPair('on', true));
  });

  test('reattach to an armed film: still armed, the holding picture kept, nothing sent', () async {
    await start(show());
    await engine.arm(0);
    await settle(20);
    await engine.dispose();
    final ipc2 = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
    final before = mpv.commands.length;
    engine = ShowEngine(show: show(), audioCheckTimeout: const Duration(milliseconds: 300));
    await engine.bind(ipc2, reattached: true);
    await settle(10);
    expect(engine.state.armed, isTrue);
    expect(engine.state.armedOnHolding, isTrue);
    expect(engine.state.started, isFalse);
    final writes = mpv.commands.skip(before).where((c) => c[0] != 'get_property' && c[0] != 'observe_property');
    expect(writes, isEmpty);
    await engine.go();
    await settle(10);
    expect(mpv.shownVideo, 1);
    await ipc2.close();
  });

  test('crash resume: BLACKOUT (sound stopped) before the load, the film at the position, paused', () async {
    await start(show());
    await engine.resumeAt(1, 4364.5);
    await settle(20);
    final blackoutAt = mpv.commands.indexWhere((c) => c[0] == 'set_property' && c[1] == 'vid' && c[2] == 'no');
    final loadAt = mpv.commands.lastIndexWhere((c) => c[0] == 'loadfile');
    expect(blackoutAt, lessThan(loadAt), reason: 'not one frame reaches the projector');
    expect(mpv.commands[loadAt][4], {'start': '4364.5', 'end': 'none', 'aid': '1', 'sub-delay': '0', 'secondary-sub-delay': '0'});
    final s = engine.state;
    expect(s.blackout, isTrue);
    expect(s.blackoutSilent, isTrue);
    expect(s.paused, isTrue);
    expect(s.itemIndex, 1);
    expect(s.position, 4364.5);
    expect(mpv.shownVideo, isNull);
    await engine.setBlackout(false);
    await settle();
    expect(mpv.shownVideo, 1);
    expect(mpv.playing, isFalse, reason: 'lifting BLACKOUT never starts the film');
    await expectLater(engine.resumeAt(0, 10), throwsA(isA<EngineRefused>()), reason: 'a film is loaded');
  });

  test("a late file-loaded of the holding picture is not taken for the film's (the arm completes)", () async {
    await start(show());
    mpv.staleFileLoaded = true;
    await engine.arm(0);
    await settle(20);
    expect(engine.state.armedOnHolding, isTrue);
    expect(mpv.shownVideo, 2);
    await until(() => engine.state.audioOk, 'the audio check');
    mpv.staleFileLoaded = true;
    await engine.cue(1);
    await settle(20);
    await until(() => engine.state.audioOk, 'the audio checks on the film, not on the picture');
  });
}
