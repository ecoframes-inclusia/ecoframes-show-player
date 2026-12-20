// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.18.0: films without a sound track (video only), our test of 0.17.0 (2026-10-04): INTERMISSION
/// NOW with "starts by itself" never went on (the arm loaded the film with vid=no, mpv had nothing to
/// play; the resume waited for an audio output such a film never opens; Play then re-cued it in a
/// loop). On the fake mpv: such a film plays, arms behind the slide by its picture's track, starts by
/// itself and with GO, after INTERMISSION NOW and after a planned intermission between parts;
/// BLACKOUT darkens it by contrast (vid=no would end it); an unknown one is armed again once.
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
  late DateTime now;
  final events = <ShowEvent>[];
  final sep = Platform.pathSeparator;

  String f(String name) => '${dir.path}$sep$name';

  Show show({IntermissionEnd end = IntermissionEnd.auto}) => Show(
        title: 'test',
        audio: const AudioConfig(output: AudioOutput.none, channels: 4),
        sync: const SyncConfig(presentationMs: 500, projectorLagMs: 60),
        holdingPicture: 'holding.png',
        baseDir: dir.path,
        items: [
          const ShowItem(id: 'silent', film: 'silent.mp4', title: 'Silent'),
          const ShowItem(id: 'sound', film: 'sound.mkv', title: 'Sound'),
          const ShowItem(
              id: 'oboe',
              film: 'oboe.mp4',
              title: 'Oboe - Part 1/2',
              outS: 6,
              endAction: EndAction.next,
              split: SplitInfo(group: 'oboe', part: 1, of: 2, title: 'Oboe')),
          ShowItem.intermissionItem(id: 'oboe-intermission', config: IntermissionConfig(lengthS: 60, end: end)),
          const ShowItem(
              id: 'oboe-part2',
              film: 'oboe.mp4',
              title: 'Oboe - Part 2/2',
              inS: 1,
              split: SplitInfo(group: 'oboe', part: 2, of: 2, title: 'Oboe', cutS: 6)),
        ],
      );

  Future<void> start(Show s) async {
    engine = ShowEngine(show: s, audioCheckTimeout: const Duration(milliseconds: 300), clock: () => now)
      ..intermissionSlide = ((next) async => f('ecoframes-intermission-test.png'));
    engine.events.listen(events.add);
    await engine.bind(ipc, reattached: false);
    await settle();
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('silent_test');
    for (final n in ['silent.mp4', 'sound.mkv', 'oboe.mp4', 'holding.png', 'ecoframes-intermission-test.png']) {
      await File(f(n)).writeAsString('x');
    }
    now = DateTime.utc(2026, 10, 4, 3, 37);
    events.clear();
    mpv = FakeMpv();
    mpv.durations[f('silent.mp4')] = 100;
    mpv.durations[f('sound.mkv')] = 100;
    mpv.durations[f('oboe.mp4')] = 113;
    mpv.videoOnly.addAll([f('silent.mp4'), f('oboe.mp4')]);
    ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
  });
  tearDown(() async {
    await engine.dispose();
    await ipc.close();
    await dir.delete(recursive: true);
  });

  Future<void> playTo(double seconds, {double step = 0.25}) async {
    for (var t = 0.0; t < seconds; t += step) {
      mpv.advance(step);
      await settle();
    }
  }

  /// The intermission's clock moved to [s] seconds before its end, the engine's tick each second.
  Future<void> toRemaining(int s) async {
    final it = engine.state.intermission!;
    now = it.endsUtc.subtract(Duration(seconds: s));
    await engine.tick();
    await settle(30);
  }

  List<Object?> loads() => [for (final c in mpv.commands) if (c.first == 'loadfile') c];
  List<String> codes() => [for (final a in engine.state.alarms) a.code];

  test('a film without sound plays at once: no wait for an audio output, a warning that nothing goes to the kit', () async {
    await start(show());
    await engine.cue(0, play: true);
    await settle(30);
    expect(engine.state.filmPlaying, isTrue);
    expect(engine.state.noSoundTrack, isTrue);
    expect(codes(), contains('engine.no_sound'));
    expect(codes(), isNot(contains('audio.no_output')));
    final check = events.lastWhere((e) => e.type == ShowEvent.audioCheck);
    expect(check.data['no_sound_track'], isTrue);
    expect(check.data['problems'], isEmpty);
    await engine.cue(1, play: true);
    await settle(30);
    expect(engine.state.noSoundTrack, isFalse, reason: 'a film with sound');
  });

  for (final end in IntermissionEnd.values) {
    test('INTERMISSION NOW on a film without sound, ${end.json}: armed behind the slide by its track, then it plays', () async {
      await start(show(end: end));
      await engine.cue(0, play: true);
      await settle(30);
      await playTo(20);
      final stop = engine.intermissionNow(lengthS: 60, end: end);
      for (var i = 0; i < 40; i++) {
        mpv.advance(0.1);
        await settle(3);
      }
      await stop;
      await settle(20);
      expect(engine.state.intermission, isNotNull);
      final before = loads().length;
      await toRemaining(14);
      final arm = loads().last! as List<Object?>;
      expect(loads().length, before + 1);
      expect(arm[1], f('silent.mp4'));
      final opts = arm[4]! as Map;
      expect(opts['vid'], '2', reason: 'the slide: the external track after the film\'s one video track, never vid=no');
      expect(opts['cover-art-files'], f('ecoframes-intermission-test.png'));
      expect(engine.state.armedIndex, 0);
      expect(codes(), isNot(contains('engine.play_error')));
      expect(engine.state.output, Output.film);
      if (end == IntermissionEnd.auto) {
        await toRemaining(0);
      } else {
        await toRemaining(0);
        expect(engine.state.filmPlaying, isFalse, reason: 'GO waits for the operator');
        await engine.play();
        await settle(30);
      }
      expect(engine.state.filmPlaying, isTrue);
      expect(engine.state.intermission, isNull);
      expect(mpv.props['vid'], 1, reason: 'the film\'s own picture');
      expect(codes(), isNot(contains('engine.intermission_auto')));
    });
  }

  test('a split film without sound: part 1, the planned intermission, part 2 by itself', () async {
    await start(show());
    await engine.cue(2, play: true);
    await settle(30);
    await playTo(7);
    await settle(30);
    expect(engine.state.intermission, isNotNull, reason: 'part 1 ended into its intermission');
    await toRemaining(14);
    expect(engine.state.armedIndex, 4);
    expect((loads().last! as List<Object?>)[4], containsPair('vid', '2'));
    await toRemaining(0);
    expect(engine.state.filmPlaying, isTrue);
    expect(engine.state.itemIndex, 4);
  });

  test('a film without sound mpv did not know yet: the arm that found nothing to play is armed again by its picture, once', () async {
    await start(show());
    await engine.arm(0);
    await settle(30);
    final ls = loads();
    expect(ls, hasLength(greaterThanOrEqualTo(2)));
    expect(((ls[ls.length - 2]! as List<Object?>)[4]! as Map)['vid'], 'no');
    expect(((ls.last! as List<Object?>)[4]! as Map)['vid'], '2');
    expect(engine.state.armedIndex, 0);
    expect(engine.state.output, Output.film);
    expect(codes(), isNot(contains('engine.play_error')));
    await engine.go();
    await settle(30);
    expect(engine.state.filmPlaying, isTrue);
  });

  test('Play on the film that waits after an intermission plays it; it is never loaded again', () async {
    // a film with sound whose audio output never opens (the audio check fails): it waits for Play
    mpv.audioOut = null;
    await start(show(end: IntermissionEnd.go));
    await engine.cue(1, play: true);
    await settle(30);
    await engine.play();
    await settle(10);
    await playTo(20);
    final stop = engine.intermissionNow(lengthS: 60, end: IntermissionEnd.go);
    for (var i = 0; i < 40; i++) {
      mpv.advance(0.1);
      await settle(3);
    }
    await stop;
    await settle(20);
    // the operator resumes before the arm: the film loads, its audio check fails, it waits
    await engine.resumeIntermission();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await settle(20);
    expect(engine.state.itemIndex, 1);
    expect(engine.state.filmPlaying, isFalse);
    final before = loads().length;
    await engine.play();
    await settle(20);
    expect(loads().length, before, reason: 'Play plays, it does not cue again');
    expect(engine.state.filmPlaying, isTrue);
  });

  test('BLACKOUT on a film without sound: black by contrast (its time runs on), lifted to full; the next file is normal', () async {
    await start(show());
    await engine.cue(0, play: true);
    await settle(30);
    await engine.setBlackout(true);
    await settle();
    expect(mpv.props['contrast'], -100);
    expect(mpv.props['vid'], isNot('no'));
    await playTo(2);
    expect(engine.state.ended, isFalse);
    expect(events.where((e) => e.type == ShowEvent.ended), isEmpty);
    await engine.setBlackout(false);
    await settle();
    expect(mpv.props['contrast'], 0);
    await engine.setBlackout(true);
    await engine.cue(1);
    await settle(30);
    expect(mpv.props['contrast'], 0, reason: 'the film with sound is not held by contrast');
    expect(mpv.props['vid'], 'no', reason: 'BLACKOUT stays on for it as for any film');
  });
}
