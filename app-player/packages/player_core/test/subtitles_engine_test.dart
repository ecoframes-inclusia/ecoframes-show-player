// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Dual subtitles in the engine, on the fake mpv: the chosen files in each track's look, the tracks
/// selected by id, the offsets as per-file options, nudges and on/off kept in the show, and the
/// subtitles hidden under BLACKOUT and while armed.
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
  final events = <ShowEvent>[];

  String f(String name) => '${dir.path}$sep$name';

  Show show({SubTrack? bottom, SubTrack top = const SubTrack(file: 1, delayS: -0.2)}) => Show(
        audio: const AudioConfig(output: AudioOutput.none, channels: 4),
        holdingPicture: 'holding.png',
        baseDir: dir.path,
        items: [
          ShowItem(id: 'a', film: 'film0.mkv', subtitles: const ['a.el.srt', 'a.en.srt'], subBottom: bottom, subTop: top),
          const ShowItem(id: 'b', film: 'film1.mkv'),
        ],
      );

  Future<void> start(Show s) async {
    engine = ShowEngine(
      show: s,
      audioCheckTimeout: const Duration(milliseconds: 300),
      subtitles: SubtitlePreparer(cacheDir: f('cache')),
    );
    engine.events.listen(events.add);
    await engine.bind(ipc, reattached: false);
    await settle();
  }

  /// The tracks are selected and shown before the audio checks run.
  /// (Each load has one audio check; [seen] counts the ones waited for.)
  var seen = 0;
  Future<void> loaded() async {
    await waitFor(() => events.where((e) => e.type == ShowEvent.audioCheck).length > seen);
    seen++;
  }

  setUp(() async {
    events.clear();
    seen = 0;
    dir = await Directory.systemTemp.createTemp('subs_engine_test');
    for (final n in ['film0.mkv', 'film1.mkv', 'holding.png']) {
      await File(f(n)).writeAsString('x');
    }
    await File(f('a.el.srt')).writeAsString('1\n00:00:00,000 --> 00:00:01,000\nΚάτω\n');
    await File(f('a.en.srt')).writeAsString('1\n00:00:00,000 --> 00:00:01,000\nTop\n');
    mpv = FakeMpv();
    ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
  });
  tearDown(() async {
    await engine.dispose();
    await ipc.close();
    await dir.delete(recursive: true);
  });

  test('the chosen files as ASS in their looks; sid and secondary-sid by id; the offsets per file', () async {
    await start(show(bottom: const SubTrack(file: 0, delayS: 0.3)));
    await engine.cue(0);
    await loaded();
    final opts = mpv.lastCommand('loadfile')![4] as Map;
    final files = (opts['sub-files'] as String).split(Platform.isWindows ? ';' : ':');
    expect(files, hasLength(2));
    expect(files[0], allOf(startsWith(f('cache')), contains('a.el.bottom.'), endsWith('.ass')));
    expect(files[1], contains('a.en.top.'));
    expect(await File(files[0]).readAsString(), contains('Style: bottom,'));
    expect(await File(files[1]).readAsString(), contains(',8,80,80,50,1'), reason: 'the top track at the top');
    expect(opts['sid'], 'no', reason: 'no track before the engine selects it');
    expect(opts['sub-delay'], '0.3');
    expect(opts['secondary-sub-delay'], '-0.2');
    expect(opts['sub-ass-override'], 'no');
    expect(opts['secondary-sub-ass-override'], 'no', reason: "mpv's default (strip) would drop the top track's look");
    expect(mpv.props['sid'], 1);
    expect(mpv.props['secondary-sid'], 2);
    expect(mpv.props['sub-visibility'], isTrue);
    expect(mpv.props['secondary-sub-visibility'], isTrue);
    expect(engine.state.subsLoaded, {SubRole.bottom, SubRole.top});
    expect(engine.state.alarms, isEmpty);
    // The next film has no subtitles: mpv restores the per-file options.
    await engine.cue(1);
    await settle();
    expect(mpv.props['sub-delay'], 0.0);
    expect(mpv.props['secondary-sub-delay'], 0.0);
    expect((mpv.lastCommand('loadfile')![4] as Map).containsKey('sub-files'), isFalse);
    expect(engine.state.subsLoaded, isEmpty);
  });

  test('the default: the first file at the bottom, no top track', () async {
    await start(Show(audio: const AudioConfig(output: AudioOutput.none), baseDir: dir.path, items: const [
      ShowItem(id: 'a', film: 'film0.mkv', subtitles: ['a.el.srt', 'a.en.srt']),
    ]));
    await engine.cue(0);
    await loaded();
    final opts = mpv.lastCommand('loadfile')![4] as Map;
    expect((opts['sub-files'] as String).split(Platform.isWindows ? ';' : ':'), hasLength(1));
    expect(mpv.props['sid'], 1);
    expect(mpv.props['secondary-sid'], 'no');
    await expectLater(engine.nudgeSubDelay(SubRole.top, 0.1), throwsA(isA<EngineRefused>()));
  });

  test('nudges move each track by itself, in mpv and in the show, and say so for the show file', () async {
    await start(show());
    await engine.cue(0);
    await loaded();
    expect(await engine.nudgeSubDelay(SubRole.bottom, 0.1), 0.1);
    expect(await engine.nudgeSubDelay(SubRole.bottom, 0.1), 0.2);
    expect(await engine.nudgeSubDelay(SubRole.top, -0.1), closeTo(-0.3, 1e-9));
    expect(mpv.props['sub-delay'], 0.2);
    expect(mpv.props['secondary-sub-delay'], -0.3);
    expect(engine.show.items[0].subBottom.delayS, 0.2);
    expect(engine.show.items[0].subTop.delayS, -0.3);
    final edits = events.where((e) => e.type == ShowEvent.edited).toList();
    expect(edits.last.item, 0);
    expect(edits.last.data, {'key': 'sub_top', 'value': {'file': 1, 'delay_s': -0.3, 'on': true}});
    // A later load of the same film keeps the new offsets.
    await engine.cue(1);
    await loaded();
    await engine.cue(0);
    await loaded();
    final opts = mpv.lastCommand('loadfile')![4] as Map;
    expect(opts['sub-delay'], '0.2');
    expect(opts['secondary-sub-delay'], '-0.3');
  });

  test('on and off per track; BLACKOUT hides both and lifting it brings back only what is on', () async {
    await start(show());
    await engine.cue(0);
    await loaded();
    expect(await engine.toggleSub(SubRole.top), isFalse);
    expect(mpv.props['secondary-sub-visibility'], isFalse);
    expect(mpv.props['sub-visibility'], isTrue);
    expect(events.last.data, {'key': 'sub_top', 'value': {'file': 1, 'delay_s': -0.2, 'on': false}});
    await engine.setBlackout(true);
    expect(mpv.props['sub-visibility'], isFalse);
    expect(mpv.props['secondary-sub-visibility'], isFalse);
    await engine.toggleSub(SubRole.bottom);
    await engine.toggleSub(SubRole.bottom);
    expect(mpv.props['sub-visibility'], isFalse, reason: 'still under BLACKOUT');
    await engine.setBlackout(false);
    expect(mpv.props['sub-visibility'], isTrue);
    expect(mpv.props['secondary-sub-visibility'], isFalse, reason: 'the top track stays off');
  });

  test('armed: no subtitles over the holding picture; GO shows them', () async {
    await start(show());
    await engine.arm(0);
    await loaded();
    expect(mpv.props['sid'], 1);
    expect(mpv.props['sub-visibility'], isFalse);
    expect(mpv.props['secondary-sub-visibility'], isFalse);
    await engine.go();
    await settle();
    expect(mpv.props['sub-visibility'], isTrue);
    expect(mpv.props['secondary-sub-visibility'], isTrue);
    expect(mpv.props['pause'], isFalse);
  });

  test('without a film: nudges are refused', () async {
    await start(show());
    await expectLater(engine.nudgeSubDelay(SubRole.bottom, 0.1), throwsA(isA<EngineRefused>()));
    await expectLater(engine.toggleSub(SubRole.top), throwsA(isA<EngineRefused>()));
  });

  test('a subtitle file that is not UTF-8 goes to mpv as it is, with an alarm', () async {
    await File(f('a.el.srt')).writeAsBytes([0x31, 10, 0xC1, 0xE8, 10]);
    await start(show(top: SubTrack.none));
    await engine.cue(0);
    await loaded();
    expect((mpv.lastCommand('loadfile')![4] as Map)['sub-files'], f('a.el.srt'));
    expect(engine.state.alarms.join(), contains('not UTF-8'));
    await waitFor(() => engine.state.subsLoaded.contains(SubRole.bottom));
  });
}
