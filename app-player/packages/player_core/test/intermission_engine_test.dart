// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.14.0 (P11c): the engine with a split film and its intermission, on the fake mpv. The gentle stop
/// (contrast and volume down over the last seconds, the sound ahead of the picture by the lead; mpv's
/// per-file options put them back after the film), the intermission's slide and countdown (mpv's
/// OSD), the next part armed behind the slide 15 s before the end with the slide as its picture, GO or
/// the start by itself, the gentle restart (from black and silence); INTERMISSION NOW on a playing
/// film; the house music; BLACKOUT over the countdown; a minute more; the end by other keys; a
/// restarted app finding the intermission again.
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

  Show show({IntermissionEnd end = IntermissionEnd.go, String? music}) => Show(
        title: 'test',
        audio: const AudioConfig(output: AudioOutput.none, channels: 4),
        sync: const SyncConfig(presentationMs: 500, projectorLagMs: 60),
        holdingPicture: 'holding.png',
        baseDir: dir.path,
        items: [
          const ShowItem(
              id: 'salt',
              film: 'film0.mkv',
              title: 'Salt - Part 1/2',
              outS: 6,
              fadeOutS: 2,
              endAction: EndAction.next,
              split: SplitInfo(group: 'salt', part: 1, of: 2, title: 'Salt')),
          ShowItem.intermissionItem(id: 'salt-intermission', config: IntermissionConfig(lengthS: 60, end: end, music: music)),
          const ShowItem(
              id: 'salt-part2',
              film: 'film0.mkv',
              title: 'Salt - Part 2/2',
              inS: 1,
              fadeInS: 2,
              split: SplitInfo(group: 'salt', part: 2, of: 2, title: 'Salt', cutS: 6)),
          const ShowItem(id: 'long', film: 'film2.mkv', title: 'Long'),
        ],
      );

  Future<void> start(Show s, {bool reattached = false}) async {
    engine = ShowEngine(show: s, audioCheckTimeout: const Duration(milliseconds: 300), clock: () => now)
      ..intermissionSlide = ((next) async => f('ecoframes-intermission-test.png'))
      ..musicFadeOut = const Duration(milliseconds: 20);
    engine.events.listen(events.add);
    await engine.bind(ipc, reattached: reattached);
    await settle();
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('intermission_test');
    for (final n in ['film0.mkv', 'film2.mkv', 'holding.png', 'ecoframes-intermission-test.png', 'music.mp3']) {
      await File(f(n)).writeAsString('x');
    }
    now = DateTime.utc(2026, 10, 3, 18, 30);
    events.clear();
    mpv = FakeMpv();
    mpv.durations[f('film2.mkv')] = 100;
    ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
  });
  tearDown(() async {
    await engine.dispose();
    await ipc.close();
    await dir.delete(recursive: true);
  });

  List<String> types() => [for (final e in events) e.type];
  /// The last osd-overlay command's arguments (id, format, data, ...).
  List<Object?>? overlay() => mpv.lastCommand('osd-overlay')?.sublist(1);

  Future<void> playTo(double seconds, {double step = 0.25}) async {
    for (var t = 0.0; t < seconds; t += step) {
      mpv.advance(step);
      await settle();
    }
  }

  test('part 1 fades out (picture and sound, the sound ahead by the lead), then the intermission comes', () async {
    await start(show());
    await engine.cue(0, play: true);
    await settle(20);
    expect(mpv.lastCommand('loadfile')![4], containsPair('contrast', '0'));
    expect(mpv.lastCommand('loadfile')![4], containsPair('volume', '100'));
    expect(engine.state.filmPlaying, isTrue);
    await playTo(4.5);
    // 4.5 s of 6, a 2 s fade: the picture at 75 %; the sound at (6 - 4.5 - 0.44) / 2 = 53 %.
    expect(mpv.props['contrast'], -25);
    expect(mpv.props['volume'], 53);
    await playTo(2);
    await settle(20);
    expect(types(), containsAllInOrder([ShowEvent.ended, ShowEvent.intermission]));
    final st = engine.state;
    expect(st.output, Output.holding);
    expect(mpv.props['path'], f('ecoframes-intermission-test.png'));
    expect(mpv.props['contrast'], 0, reason: 'mpv put the film\'s fade back');
    expect(mpv.props['volume'], 100);
    final v = st.intermission!;
    expect(v.itemId, 'salt-intermission');
    expect(v.nextTitle, 'Salt - Part 2/2');
    expect(v.remaining, const Duration(seconds: 60));
    expect(v.backAt, '21:31', reason: 'Athens time');
    final o = overlay()!;
    expect(o.sublist(0, 3), [countdownOverlayId, 'ass-events', isA<String>()]);
    expect(o[2] as String, contains('Back at 21:31'));
    expect(o[2] as String, contains('1:00'));
    expect(st.locked, isFalse, reason: 'the slide, not a film: the output is not locked');
    expect(engine.needsConfirmation(PlayerAction.playPause), isTrue, reason: 'ending it early asks first');
  });

  test('15 s before the end part 2 is armed behind the slide; at the end GO starts it from black', () async {
    await start(show());
    await engine.cue(1);
    await settle(10);
    expect(engine.state.intermission, isNotNull);
    now = now.add(const Duration(seconds: 44));
    await engine.tick();
    await settle(20);
    expect(engine.state.armed, isFalse, reason: '16 s left');
    expect(overlay()![2] as String, contains('0:16'));
    now = now.add(const Duration(seconds: 2));
    await engine.tick();
    await settle(30);
    final load = mpv.lastCommand('loadfile')!;
    expect(load[1], f('film0.mkv'));
    expect(load[4], containsPair('cover-art-files', f('ecoframes-intermission-test.png')));
    expect(load[4], containsPair('start', '1'));
    expect(load[4], containsPair('contrast', '0'), reason: 'armed: the slide stays at full picture');
    expect(load[4], containsPair('volume', '0'));
    expect(engine.state.armed, isTrue);
    expect(engine.state.intermission!.prepared, isTrue);
    expect(engine.state.audioOk, isTrue, reason: 'the audio check expects volume 0 for a fade in');
    expect(engine.state.alarms, isEmpty);
    now = now.add(const Duration(seconds: 15));
    await engine.tick();
    await settle();
    expect(types(), contains(ShowEvent.intermissionDue));
    expect(engine.state.filmPlaying, isFalse, reason: 'end go: it waits for GO');
    expect(engine.needsConfirmation(PlayerAction.playPause), isFalse, reason: 'its time came: Space is GO');
    expect(overlay()![2] as String, contains('Starting soon'));
    await engine.play();
    await settle(20);
    expect(engine.state.filmPlaying, isTrue);
    expect(engine.state.intermission, isNull);
    final end = events.lastWhere((e) => e.type == ShowEvent.intermissionEnd);
    expect(end.data['how'], 'go');
    expect(end.data['length_s'], 61);
    expect(overlay()!.sublist(0, 3), [countdownOverlayId, 'none', '']);
    expect(mpv.props['contrast'], -100, reason: 'GO: from black');
    await playTo(0.44, step: 0.44); // 0.57.8: the lead's hold (mpv from 0.56, the in point's frame held 0.44 s); the fade after it
    expect(mpv.props['contrast'], -100);
    await playTo(1);
    expect(mpv.props['contrast'], -50);
    expect(mpv.props['volume'], 50);
    await playTo(1.25);
    expect(mpv.props['contrast'], 0);
    expect(mpv.props['volume'], 100);
  });

  test('end auto: the next part starts by itself at the end', () async {
    await start(show(end: IntermissionEnd.auto));
    await engine.cue(1);
    await settle(10);
    now = now.add(const Duration(seconds: 50));
    await engine.tick();
    await settle(30);
    expect(engine.state.armed, isTrue);
    now = now.add(const Duration(seconds: 10));
    await engine.tick();
    await settle(40);
    expect(engine.state.filmPlaying, isTrue);
    expect(events.lastWhere((e) => e.type == ShowEvent.intermissionEnd).data['how'], 'auto');
    expect(events.lastWhere((e) => e.type == ShowEvent.started).data['mode'], 'auto');
  });

  test('Resume now before the time: part 2 loads and plays, faded in', () async {
    await start(show());
    await engine.cue(1);
    await settle(10);
    await engine.resumeIntermission();
    await settle(30);
    expect(engine.state.filmPlaying, isTrue);
    expect(engine.state.itemIndex, 2);
    expect(mpv.lastCommand('loadfile')![4], containsPair('contrast', '-100'));
    expect(events.lastWhere((e) => e.type == ShowEvent.intermissionEnd).data['how'], 'play');
  });

  test('INTERMISSION NOW: the playing film fades, pauses, the slide comes; it resumes 5 s back, faded in', () async {
    await start(show());
    await engine.cue(3, play: true);
    await settle(20);
    await playTo(20);
    expect(engine.needsConfirmation(PlayerAction.playPause), isTrue, reason: '0.49.0 (item 29): Pause asks during a film');
    final f1 = engine.intermissionNow(lengthS: 600);
    // The film plays on while it fades (2 s).
    var faded = false;
    for (var i = 0; i < 40 && !faded; i++) {
      mpv.advance(0.1);
      await settle(3);
      if ((mpv.props['contrast'] as int) <= -45) faded = true;
    }
    expect(faded, isTrue);
    for (var i = 0; i < 30; i++) {
      mpv.advance(0.1);
      await settle(3);
    }
    await f1;
    await settle(20);
    final now1 = events.firstWhere((e) => e.type == ShowEvent.intermissionNow);
    final p = now1.data['position']! as double;
    expect(p, inInclusiveRange(21.9, 24.5), reason: 'about 2 s of fade after 20 s');
    expect(now1.data['resume_at'], closeTo(p - 5, 0.001));
    expect(engine.state.output, Output.holding);
    final v = engine.state.intermission!;
    expect(v.unplanned, isTrue);
    expect(v.nextTitle, 'Long');
    expect(v.remaining, const Duration(seconds: 600));
    expect(mpv.props['contrast'], 0, reason: 'normal picture for the slide');
    expect(mpv.props['volume'], 100);
    await engine.play(); // Resume now
    await settle(30);
    final load = mpv.lastCommand('loadfile')!;
    expect(load[1], f('film2.mkv'));
    expect(double.parse('${(load[4]! as Map)['start']}'), closeTo(p - 5 - 0.44, 0.001), reason: '0.57.8: the lead before the resume point, its frame held');
    expect(load[4], containsPair('contrast', '-100'));
    expect(load[4], containsPair('volume', '0'));
    expect(engine.state.filmPlaying, isTrue);
    expect(engine.state.intermission, isNull);
    await playTo(2.5);
    expect(mpv.props['contrast'], 0);
  });

  test('INTERMISSION NOW is refused without a film that has started, and while armed', () async {
    await start(show());
    expect(() => engine.intermissionNow(), throwsA(isA<EngineRefused>()));
    await engine.cue(3);
    await settle(10);
    expect(engine.intermissionNow, throwsA(isA<EngineRefused>().having((e) => e.msg.code, 'code', 'engine.intermission_not_started')));
  });

  test('house music: looped on every channel of the card at its level, the slide as its picture', () async {
    await start(show(music: 'music.mp3'));
    await engine.cue(1);
    await settle(10);
    final load = mpv.lastCommand('loadfile')!;
    expect(load[1], f('music.mp3'));
    expect(load[4], {
      'loop-file': 'inf',
      'volume': '70',
      'af': musicFilter(4),
      'audio-display': 'external-first',
      'aid': '1',
      'cover-art-files': f('ecoframes-intermission-test.png'),
    });
    expect(engine.state.output, Output.holding);
    // Before part 2 is armed the music fades out.
    now = now.add(const Duration(seconds: 46));
    await engine.tick();
    await waitFor(() => engine.state.armed);
    final sets = [for (final c in mpv.commands) if (c[0] == 'set_property' && c[1] == 'volume') c[2]];
    expect(sets.take(10), [63, 56, 49, 42, 35, 28, 21, 14, 7, 0]);
    expect(musicFilter(8), contains('pan=7.1|c0=c0|c1=c1|c2=c0'));
  });

  test('BLACKOUT hides the countdown; a minute more moves "Back at"; Stop to black ends it', () async {
    await start(show());
    await engine.cue(1);
    await settle(10);
    await engine.setBlackout(true);
    expect(overlay()!.sublist(0, 3), [countdownOverlayId, 'none', '']);
    await engine.setBlackout(false);
    expect(overlay()![1], 'ass-events');
    engine.moveIntermissionEnd(const Duration(minutes: 5));
    await settle();
    expect(engine.state.intermission!.remaining, const Duration(minutes: 6));
    expect(overlay()![2] as String, contains('Back at 21:36'));
    expect(events.last.type, ShowEvent.intermissionChanged);
    engine.moveIntermissionEnd(const Duration(minutes: -10));
    expect(engine.state.intermission!.due, isTrue, reason: 'never before now');
    expect(engine.needsConfirmation(PlayerAction.stopToBlack), isTrue);
    await engine.stopToBlack();
    await settle();
    expect(engine.state.intermission, isNull);
    expect(events.lastWhere((e) => e.type == ShowEvent.intermissionEnd).data['how'], 'stopped');
  });

  test('a restarted app finds the intermission again (the slide, the countdown, its next part)', () async {
    await start(show());
    await engine.cue(1);
    await settle(10);
    await engine.dispose();
    final ipc2 = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
    engine = ShowEngine(show: show(), clock: () => now);
    await engine.bind(ipc2, reattached: true);
    await settle();
    final v = engine.state.intermission;
    expect(engine.state.output, Output.holding);
    expect(engine.state.alarms, isEmpty, reason: 'the slide is not a foreign file');
    expect(v, isNotNull);
    expect(v!.nextTitle, 'Salt - Part 2/2');
    expect(v.remaining, const Duration(seconds: 60));
    await ipc2.close();
  });

  test("P11m: a fade step under way when Stop to black comes is not sent after mpv's stop (the next film's volume)",
      () async {
    // As a loaded PC did (P11m's load runs): the fade's contrast was answered late; its volume went
    // out after the stop and stayed mpv's volume (18) for the next film, whose audio check refused it.
    await start(show());
    await engine.cue(1);
    await settle(10);
    await engine.resumeIntermission();
    await settle(30);
    expect(engine.state.filmPlaying, isTrue);
    mpv.slowCommands['set_property'] = const Duration(milliseconds: 200);
    mpv.advance(0.5); // into the fade in: the next contrast and volume go out
    await settle();
    await engine.stopToBlack();
    await Future<void>.delayed(const Duration(milliseconds: 400));
    await settle(10);
    final stop = mpv.commands.lastIndexWhere((c) => c[0] == 'stop');
    expect(stop, greaterThanOrEqualTo(0));
    final after = [for (final c in mpv.commands.skip(stop + 1)) if (c[0] == 'set_property' && (c[1] == 'volume' || c[1] == 'contrast')) c];
    expect(after.where((c) => c[1] == 'volume'), isEmpty, reason: 'no fade step after the stop: $after');
  });

  test("0.42.0: the film's position arriving while mpv answers Stop to black sends no fade step after the stop", () async {
    // our loaded gate (2026-10-10, silent_mpv "the volume is 18.0, not 100"): mpv took long to answer
    // `stop`; a time-pos of the film fading in came meanwhile and its step went out after the stop.
    await start(show());
    await engine.cue(1);
    await settle(10);
    await engine.resumeIntermission();
    await settle(30);
    expect(engine.state.filmPlaying, isTrue);
    mpv.slowCommands['stop'] = const Duration(milliseconds: 200);
    final stopping = engine.stopToBlack();
    await settle();
    mpv.advance(0.5); // into the fade in, while the stop waits for its answer
    await settle(10);
    await stopping;
    await settle(10);
    final stop = mpv.commands.lastIndexWhere((c) => c[0] == 'stop');
    expect(stop, greaterThanOrEqualTo(0));
    final after = [for (final c in mpv.commands.skip(stop + 1)) if (c[0] == 'set_property' && (c[1] == 'volume' || c[1] == 'contrast')) c];
    expect(after, isEmpty, reason: 'no fade step after the stop: $after');
    expect(mpv.props['volume'], 100, reason: "mpv's own volume for the next film");
  });

  test('an item without fades never touches contrast or volume', () async {
    await start(show());
    await engine.cue(3, play: true);
    await settle(20);
    await playTo(3);
    expect(mpv.lastCommand('loadfile')![4], isNot(contains('contrast')));
    expect([for (final c in mpv.commands) if (c[0] == 'set_property') c[1]], isNot(contains('contrast')));
  });
}
