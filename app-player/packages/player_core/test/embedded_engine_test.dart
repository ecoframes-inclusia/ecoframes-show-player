// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The film's own subtitle tracks in the engine (P10), on the fake mpv: selected by id after the
/// load as files are, a film track at the bottom in the bottom look (mpv's text options, per file),
/// the top one in mpv's look; mpv's own choice kept for an item that chooses nothing, "none" turning
/// it off; a track gone from the film raises an alarm; offsets, on/off, BLACKOUT and arming as for
/// files.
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

  /// film0.mkv: Greek text, English PGS, French forced text (as the real test films).
  const tracks = [
    {'lang': 'ell', 'title': 'Ελληνικά', 'codec': 'subrip'},
    {'lang': 'eng', 'codec': 'hdmv_pgs_subtitle'},
    {'lang': 'fra', 'codec': 'subrip', 'forced': true},
  ];
  const ell = EmbeddedSub(index: 0, lang: 'ell', title: 'Ελληνικά', codec: 'subrip', id: 1);
  const eng = EmbeddedSub(index: 1, lang: 'eng', codec: 'hdmv_pgs_subtitle', id: 2);

  Show show(List<ShowItem> items) => Show(
        audio: const AudioConfig(output: AudioOutput.none, channels: 4),
        holdingPicture: 'holding.png',
        baseDir: dir.path,
        subtitleStyle: const SubtitleStyles(bottom: SubStyle(size: 60, color: '#FFE38A')),
        items: [...items, const ShowItem(id: 'z', film: 'film1.mkv')],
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

  var seen = 0;
  Future<void> loaded() async {
    await waitFor(() => events.where((e) => e.type == ShowEvent.audioCheck).length > seen);
    seen++;
  }

  Map<Object?, Object?> opts() => mpv.lastCommand('loadfile')![4] as Map;

  setUp(() async {
    events.clear();
    seen = 0;
    dir = await Directory.systemTemp.createTemp('embedded_engine_test');
    for (final n in ['film0.mkv', 'film1.mkv', 'holding.png']) {
      await File(f(n)).writeAsString('x');
    }
    await File(f('a.en.srt')).writeAsString('1\n00:00:00,000 --> 00:00:01,000\nTop\n');
    mpv = FakeMpv();
    mpv.embeddedSubs[f('film0.mkv')] = [for (final t in tracks) Map.of(t)];
    ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
  });
  tearDown(() async {
    await engine.dispose();
    await ipc.close();
    await dir.delete(recursive: true);
  });

  test('a film text track at the bottom: selected by id, in the bottom look through mpv\'s options', () async {
    await start(show([const ShowItem(id: 'a', film: 'film0.mkv', subBottom: SubTrack(embedded: ell, delayS: 0.3))]));
    await engine.cue(0);
    await loaded();
    final o = opts();
    expect(o['sid'], 'no', reason: 'no track before the engine selects it');
    expect(o['secondary-sid'], 'no');
    expect(o.containsKey('sub-files'), isFalse);
    expect(o['sub-ass-override'], 'force', reason: 'an ASS track\'s own styles give way to the look');
    expect(o['sub-delay'], '0.3');
    expect(o['sub-font-size'], '40');
    expect(o['sub-color'], '#FFE38A');
    expect(o['sub-margin-y'], '33');
    expect(mpv.props['sid'], 1);
    expect(mpv.props['secondary-sid'], 'no');
    expect(mpv.props['sub-visibility'], isTrue);
    expect(engine.state.subsLoaded, {SubRole.bottom});
    expect(engine.state.filmSubs, hasLength(3));
    expect(engine.state.filmSub(SubRole.bottom)!.lang, 'ell');
    expect(engine.state.alarms, isEmpty);
    // The next film: mpv restores every per-file option (the look included).
    await engine.cue(1);
    await loaded();
    expect(mpv.props['sub-font-size'], isNull);
    expect(mpv.props['sub-ass-override'], isNull);
    expect(mpv.props['sid'], false, reason: 'film1 has no tracks: mpv\'s own choice finds none');
    expect(FakeMpv.mpvLookKeys.any(opts().containsKey), isFalse);
  });

  test('a file at the bottom and a film track at the top: the file\'s look, the top one in mpv\'s look', () async {
    await start(show([
      const ShowItem(id: 'a', film: 'film0.mkv', subtitles: ['a.en.srt'], subTop: SubTrack(embedded: ell, delayS: -0.2)),
    ]));
    await engine.cue(0);
    await loaded();
    final o = opts();
    expect((o['sub-files'] as String).split(Platform.isWindows ? ';' : ':'), hasLength(1));
    expect(o['sub-ass-override'], 'no');
    expect(o['secondary-sub-ass-override'], 'strip', reason: 'mpv\'s look at the top');
    expect(FakeMpv.mpvLookKeys.any(o.containsKey), isFalse, reason: 'the bottom file has its look in its ASS file');
    expect(o['secondary-sub-delay'], '-0.2');
    expect(mpv.props['sid'], 4, reason: 'the file: mpv numbers it after the film\'s three tracks');
    expect(mpv.props['secondary-sid'], 1);
    expect(engine.state.subsLoaded, {SubRole.bottom, SubRole.top});
    expect(engine.state.filmSub(SubRole.top)!.title, 'Ελληνικά');
    expect(engine.state.filmSub(SubRole.bottom), isNull, reason: 'a file, not a film track');
  });

  test('two film tracks (text at the bottom, a picture at the top)', () async {
    await start(show([const ShowItem(id: 'a', film: 'film0.mkv', subBottom: SubTrack(embedded: ell), subTop: SubTrack(embedded: eng))]));
    await engine.cue(0);
    await loaded();
    expect(mpv.props['sid'], 1);
    expect(mpv.props['secondary-sid'], 2);
    expect(opts()['sub-ass-override'], 'force');
    expect(opts()['secondary-sub-ass-override'], 'strip');
    expect(engine.state.alarms, isEmpty);
  });

  test('the film muxed again: the track found at its new place', () async {
    mpv.embeddedSubs[f('film0.mkv')] = [
      {'lang': 'deu', 'codec': 'subrip'},
      for (final t in tracks) Map.of(t),
    ];
    await start(show([const ShowItem(id: 'a', film: 'film0.mkv', subBottom: SubTrack(embedded: ell))]));
    await engine.cue(0);
    await loaded();
    expect(mpv.props['sid'], 2);
    expect(engine.state.alarms, isEmpty);
  });

  test('a chosen track no longer in the film: an alarm, that track off, the other one shown', () async {
    mpv.embeddedSubs[f('film0.mkv')] = [
      {'lang': 'eng', 'codec': 'hdmv_pgs_subtitle'},
    ];
    await start(show([const ShowItem(id: 'a', film: 'film0.mkv', subBottom: SubTrack(embedded: ell), subTop: SubTrack(embedded: eng))]));
    await engine.cue(0);
    await loaded();
    expect(mpv.props['sid'], 'no');
    expect(mpv.props['secondary-sid'], 1, reason: 'English moved to the first place');
    expect(engine.state.alarms.map((a) => a.code), ['engine.embedded_missing']);
    expect(engine.state.alarms.single.en, contains('#1 ell "Ελληνικά" (SubRip)'));
    expect(engine.state.alarms.single.args['role'], 'sub_bottom');
  });

  test('no choice: mpv\'s own choice of a forced track stays; S hides it and the show keeps that', () async {
    await start(show([const ShowItem(id: 'a', film: 'film0.mkv')]));
    await engine.cue(0);
    await loaded();
    expect(opts().containsKey('sid'), isFalse, reason: 'mpv chooses');
    expect(mpv.props['sid'], 3, reason: 'the forced French track');
    expect(engine.state.filmSub(SubRole.bottom)!.forced, isTrue);
    expect(await engine.toggleSub(SubRole.bottom), isFalse);
    expect(mpv.props['sub-visibility'], isFalse);
    expect(engine.show.items[0].subBottom.on, isFalse);
    expect(engine.show.items[0].choosesSubs, isFalse, reason: 'still mpv\'s choice');
    expect(await engine.nudgeSubDelay(SubRole.bottom, 0.1), 0.1);
    await expectLater(engine.toggleSub(SubRole.top), throwsA(isA<EngineRefused>()));
    // Loaded again: still mpv's choice, hidden, with its offset (per file: never into the next film).
    await engine.cue(0);
    await loaded();
    expect(opts().containsKey('sid'), isFalse);
    expect(opts()['sub-delay'], '0.1');
    expect(mpv.props['sub-visibility'], isFalse);
    await engine.cue(1);
    await loaded();
    expect(mpv.props['sub-delay'], 0.0);
  });

  test('an explicit none: not even the forced track', () async {
    await start(show([const ShowItem(id: 'a', film: 'film0.mkv', subBottom: SubTrack(explicitNone: true))]));
    await engine.cue(0);
    await loaded();
    expect(opts()['sid'], 'no');
    expect(mpv.props['sid'], 'no');
    expect(engine.state.subsLoaded, isEmpty);
    await expectLater(engine.toggleSub(SubRole.bottom), throwsA(isA<EngineRefused>()));
  });

  test('an explicit choice wins over the forced track', () async {
    await start(show([const ShowItem(id: 'a', film: 'film0.mkv', subBottom: SubTrack(embedded: ell))]));
    await engine.cue(0);
    await loaded();
    expect(mpv.props['sid'], 1);
  });

  test('BLACKOUT and arming hide film tracks as files; GO shows them', () async {
    await start(show([const ShowItem(id: 'a', film: 'film0.mkv', subBottom: SubTrack(embedded: ell), subTop: SubTrack(embedded: eng))]));
    await engine.arm(0);
    await loaded();
    expect(mpv.props['sid'], 1);
    expect(mpv.props['sub-visibility'], isFalse);
    expect(mpv.props['secondary-sub-visibility'], isFalse);
    await engine.go();
    await settle();
    expect(mpv.props['sub-visibility'], isTrue);
    expect(mpv.props['secondary-sub-visibility'], isTrue);
    await engine.setBlackout(true);
    expect(mpv.props['sub-visibility'], isFalse);
    expect(mpv.props['secondary-sub-visibility'], isFalse);
    await engine.toggleSub(SubRole.top);
    await engine.setBlackout(false);
    expect(mpv.props['sub-visibility'], isTrue);
    expect(mpv.props['secondary-sub-visibility'], isFalse, reason: 'the top track was turned off');
    expect(events.where((e) => e.type == ShowEvent.edited).last.data, {
      'key': 'sub_top',
      'value': {'file': null, 'embedded': eng.toJson(), 'delay_s': 0.0, 'on': false},
    });
  });
}
