// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.45.2 (P12p, our video take on 0.45.1, 1A.mp4 29..33 s): the end of a split film's part 1 into its
/// intermission on the fake mpv. (1) The subtitles leave with the fade's first step and stay off on the black (mpv's
/// `contrast` never dims them); they come back half way through part 2's fade in. (2) Before the slide's load the
/// faded film's picture goes off for that file only (`file-local-options/vid=no`): mpv put the film's per-file
/// contrast back when the slide's load ended it and drew its last frame at full picture for about 2 frames (the real
/// mpv's frames: integration/p12p_mpv_test.dart). Also INTERMISSION NOW, Stop to black and the holding picture after a
/// fade; a film that was never faded is unloaded as before. (3) INTERMISSION NOW asked in a part's last seconds: the
/// film reaches its end during the fade and the end action's intermission goes on, never a second one over it.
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
  var bound = false;
  final events = <ShowEvent>[];
  final sep = Platform.pathSeparator;

  String f(String name) => '${dir.path}$sep$name';

  Show show({EndAction end = EndAction.next}) => Show(
        title: 'test',
        audio: const AudioConfig(output: AudioOutput.none, channels: 4),
        sync: const SyncConfig(presentationMs: 500, projectorLagMs: 0),
        holdingPicture: 'holding.png',
        baseDir: dir.path,
        items: [
          ShowItem(
              id: 'salt',
              film: 'film0.mkv',
              title: 'Salt - Part 1/2',
              subtitles: const ['salt.el.srt', 'salt.en.srt'],
              outS: 6,
              fadeOutS: 2,
              endAction: end,
              split: const SplitInfo(group: 'salt', part: 1, of: 2, title: 'Salt')),
          ShowItem.intermissionItem(id: 'salt-intermission', config: const IntermissionConfig(lengthS: 60)),
          const ShowItem(
              id: 'salt-part2',
              film: 'film0.mkv',
              title: 'Salt - Part 2/2',
              subtitles: ['salt.el.srt', 'salt.en.srt'],
              inS: 6,
              fadeInS: 2,
              split: SplitInfo(group: 'salt', part: 2, of: 2, title: 'Salt', cutS: 6)),
          const ShowItem(id: 'plain', film: 'film2.mkv', title: 'Plain', subtitles: ['salt.el.srt']),
        ],
      );

  Future<void> start(Show s) async {
    engine = ShowEngine(
      show: s,
      audioCheckTimeout: const Duration(milliseconds: 300),
      subtitles: SubtitlePreparer(cacheDir: f('cache')),
      clock: () => DateTime.utc(2026, 10, 20, 18, 30),
    )..intermissionSlide = ((next) async => f('slide.png'));
    engine.events.listen(events.add);
    bound = true;
    await engine.bind(ipc, reattached: false);
    await settle();
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('p12p_test');
    for (final n in ['film0.mkv', 'film2.mkv', 'holding.png', 'slide.png']) {
      await File(f(n)).writeAsString('x');
    }
    for (final n in ['salt.el.srt', 'salt.en.srt']) {
      await File(f(n)).writeAsString('1\n00:00:00,000 --> 00:01:00,000\nA line\n\n');
    }
    events.clear();
    bound = false;
    mpv = FakeMpv();
    mpv.durations[f('film2.mkv')] = 100;
    ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
  });
  tearDown(() async {
    if (bound) await engine.dispose();
    await ipc.close();
    await dir.delete(recursive: true);
  });

  Future<void> playTo(double seconds, {double step = 0.25}) async {
    for (var t = 0.0; t < seconds; t += step) {
      mpv.advance(step);
      await settle();
    }
  }

  /// The commands from [from] on as short words: `vid=no`, `subs=off`, `loadfile <name>`, `stop`.
  List<String> steps(int from) => [
        for (final c in mpv.commands.skip(from))
          if (c[0] == 'set_property' && c[1] == 'file-local-options/vid')
            'vid=${c[2]}'
          else if (c[0] == 'set_property' && c[1] == 'sub-visibility')
            'subs=${c[2] == true ? 'on' : 'off'}'
          else if (c[0] == 'loadfile')
            'loadfile ${(c[1] as String).split(sep).last}'
          else if (c[0] == 'stop')
            'stop',
      ];

  test('FadePlan: the subtitles go with a fade out\'s first step and come back half way through a fade in', () {
    const out = FadePlan(fadeOutS: 2);
    expect(out.subtitlesShown(3.99, 6), isTrue);
    expect(out.subtitlesShown(4.01, 6), isFalse);
    expect(out.subtitlesShown(6, 6), isFalse);
    const inn = FadePlan(fadeInFrom: 6, fadeInS: 2);
    expect(inn.subtitlesShown(6, null), isFalse);
    expect(inn.subtitlesShown(6.9, null), isFalse);
    expect(inn.subtitlesShown(7.0, null), isTrue);
    expect(const FadePlan().subtitlesShown(100, 6), isTrue);
  });

  test('part 1: the subtitles leave at the fade, the film\'s picture goes off before the slide loads', () async {
    await start(show());
    await engine.cue(0, play: true);
    await waitFor(() => engine.state.filmPlaying);
    await settle(20);
    expect(engine.state.filmPlaying, isTrue);
    expect(mpv.props['sub-visibility'], isTrue, reason: 'the film with its subtitles');
    expect(mpv.props['secondary-sub-visibility'], isTrue);
    await playTo(3.75);
    expect(mpv.props['sub-visibility'], isTrue, reason: 'before the fade');
    await playTo(0.5);
    // 4.25 s of 6: the fade (from 4 s) has begun
    expect(mpv.props['contrast'], lessThan(0));
    expect(mpv.props['sub-visibility'], isFalse, reason: 'from the fade\'s first step');
    expect(mpv.props['secondary-sub-visibility'], isFalse);
    final from = mpv.commands.length;
    await playTo(2);
    await waitFor(() => engine.state.intermission != null && mpv.props['path'] == f('slide.png'));
    final s = steps(from);
    // never on again before the slide; the picture off, then the slide
    expect(s.where((x) => x == 'subs=on'), isEmpty, reason: '$s');
    expect(s.indexOf('vid=no'), allOf(greaterThanOrEqualTo(0), lessThan(s.indexOf('loadfile slide.png'))), reason: '$s');
  });

  test('part 2 from the slide: its subtitles come back half way through its fade in', () async {
    await start(show());
    await engine.cue(2, play: true);
    await waitFor(() => engine.state.filmPlaying);
    await settle(30);
    expect(engine.state.filmPlaying, isTrue);
    expect(mpv.props['sub-visibility'], isFalse, reason: 'from black at the fade in\'s start');
    await playTo(0.5); // 0.57.8: the lead's hold (mpv from 5.5, the in point's frame held 0.5 s); the fade after it
    expect(mpv.props['sub-visibility'], isFalse);
    await playTo(0.5);
    expect(mpv.props['sub-visibility'], isFalse);
    await playTo(0.75);
    expect(mpv.props['sub-visibility'], isTrue, reason: 'half way (1 s of 2)');
    expect(mpv.props['secondary-sub-visibility'], isTrue);
  });

  test('INTERMISSION NOW\'s stop after its fade turns the picture off first; a film never faded is unloaded as before', () async {
    await start(show(end: EndAction.hold));
    await engine.cue(3, play: true);
    await waitFor(() => engine.state.filmPlaying);
    await settle(20);
    await playTo(2);
    final from = mpv.commands.length;
    final f1 = engine.intermissionNow(lengthS: 60, fadeS: 0.5);
    await playTo(1);
    await f1;
    await settle(20);
    final s = steps(from);
    expect(s.indexOf('vid=no'), allOf(greaterThanOrEqualTo(0), lessThan(s.indexOf('stop'))), reason: '$s');
    expect(s.contains('subs=off'), isTrue, reason: 'the subtitles with the fade: $s');
    await engine.stopToBlack();
    await settle(10);
    // A film that was never faded is unloaded as before (no extra step).
    await engine.cue(3, play: true);
    await waitFor(() => engine.state.filmPlaying);
    await settle(20);
    await playTo(1);
    final from2 = mpv.commands.length;
    await engine.showHolding();
    await settle(10);
    expect(steps(from2), ['loadfile holding.png']);
  });

  test('INTERMISSION NOW in a part\'s last seconds: the film ends during the fade, its own intermission goes on', () async {
    await start(show());
    await engine.cue(0, play: true);
    await waitFor(() => engine.state.filmPlaying);
    await settle(20);
    await playTo(5.25);
    // The refusal is expected before the film moves on: the engine checks its fade every 10 ms of real time, so on a
    // busy PC the refusal can come while playTo still runs (our gate 704a8d07: an error nobody listened to yet).
    final asked = expectLater(engine.intermissionNow(lengthS: 300, fadeS: 2),
        throwsA(isA<EngineRefused>().having((e) => e.msg.code, 'code', 'engine.intermission_ended')));
    await playTo(1.5);
    await asked;
    await waitFor(() => engine.state.intermission != null);
    final v = engine.state.intermission!;
    expect(v.itemId, 'salt-intermission', reason: 'the planned one');
    expect(v.unplanned, isFalse);
    expect(events.where((e) => e.type == ShowEvent.intermission), hasLength(1));
    expect(events.where((e) => e.type == ShowEvent.intermissionNow), isEmpty);
  });

  test('one screen: Ctrl+I and the other keys in the projector\'s window are bound and reach projectorKeys', () async {
    engine = ShowEngine(show: show(), audioCheckTimeout: const Duration(milliseconds: 300))
      ..setProjectorPlacement(const ProjectorPlacement(fullScreen: false, oneScreen: true));
    final keys = <ProjectorKey>[];
    engine.projectorKeys.listen(keys.add);
    bound = true;
    await engine.bind(ipc, reattached: false);
    await settle();
    expect(mpv.keybinds['Ctrl+i'], 'script-message $projectorKeyMessage intermissionNow');
    expect(mpv.keybinds['UNMAPPED'], 'script-message $projectorKeyMessage front');
    expect(mpv.keybinds['ESC'], 'set fullscreen no', reason: 'unchanged');
    mpv.event('client-message', {
      'args': [projectorKeyMessage, 'intermissionNow']
    });
    mpv.event('client-message', {
      'args': [projectorKeyMessage, 'front']
    });
    mpv.event('client-message', {
      'args': ['someone-else', 'front']
    });
    await settle();
    expect(keys, [ProjectorKey.intermissionNow, ProjectorKey.front]);
  });
}
