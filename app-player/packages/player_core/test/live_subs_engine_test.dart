// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.0 (A, B): a subtitle choice or look changed on the loaded film reaches mpv at once, on the fake
/// mpv: a new file prepared in its look and added (`sub-add`, never a new load), a film track selected
/// by id, the looks for this file only, the offsets and on/off; the files no longer shown taken out;
/// nothing chosen any more gives mpv's own choice back. Our case of 11-20 (Naza): the film's
/// English track at the top during play, then a file chosen there instead.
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

  /// film0.mkv: Greek text, English text, French forced text.
  const tracks = [
    {'lang': 'ell', 'title': 'Ελληνικά', 'codec': 'subrip'},
    {'lang': 'eng', 'codec': 'subrip'},
    {'lang': 'fra', 'codec': 'subrip', 'forced': true},
  ];
  const eng = EmbeddedSub(index: 1, lang: 'eng', codec: 'subrip', id: 2);

  Show show(ShowItem a, {SubtitleStyles style = const SubtitleStyles()}) => Show(
        audio: const AudioConfig(output: AudioOutput.none, channels: 4),
        holdingPicture: 'holding.png',
        baseDir: dir.path,
        subtitleStyle: style,
        items: [a, const ShowItem(id: 'z', film: 'film1.mkv')],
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

  int loads() => mpv.commands.where((c) => c.isNotEmpty && c[0] == 'loadfile').length;
  List<ShowEvent> applied() => events.where((e) => e.type == ShowEvent.subsApplied).toList();

  group('on the fake mpv', () {
  setUp(() async {
    events.clear();
    seen = 0;
    dir = await Directory.systemTemp.createTemp('live_subs_engine_test');
    for (final n in ['film0.mkv', 'film1.mkv', 'holding.png']) {
      await File(f(n)).writeAsString('x');
    }
    await File(f('naza.srt')).writeAsString('1\n00:00:00,000 --> 00:00:01,000\nTop\n');
    await File(f('naza.el.srt')).writeAsString('1\n00:00:00,000 --> 00:00:01,000\nΚάτω\n');
    mpv = FakeMpv();
    mpv.embeddedSubs[f('film0.mkv')] = [for (final t in tracks) Map.of(t)];
    ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
  });
  tearDown(() async {
    await engine.dispose();
    await ipc.close();
    await dir.delete(recursive: true);
  });

  test("Naza, 11-20: the film's English track at the top, then a file there, while the film plays", () async {
    await start(show(const ShowItem(id: 'a', film: 'film0.mkv')));
    await engine.cue(0);
    await loaded();
    await engine.playPause();
    await settle();
    expect(mpv.props['secondary-sid'], 'no');
    final n = loads();
    // The Inspector: the top = the film's English track (show_edit 22:05:13)
    await engine.applyEdit(show(const ShowItem(id: 'a', film: 'film0.mkv', subTop: SubTrack(embedded: eng))));
    await settle();
    expect(mpv.props['secondary-sid'], 2, reason: 'the English track, at once');
    expect(mpv.props['secondary-sub-ass-override'], 'strip');
    expect(mpv.props['secondary-sub-pos'], '5', reason: 'where a top file with the default margin (50) would be');
    expect(mpv.props['sid'], 'no', reason: 'the item chooses its subtitles now: nothing at the bottom');
    expect(mpv.props['secondary-sub-visibility'], isTrue);
    expect(engine.state.filmSub(SubRole.top)!.lang, 'eng');
    expect(applied().last.data, {'why': 'edit', 'bottom': null, 'top': 'film:2'});
    // A file added, then chosen at the top (22:09:28, 22:09:38)
    await engine.applyEdit(
        show(const ShowItem(id: 'a', film: 'film0.mkv', subtitles: ['naza.srt'], subBottom: SubTrack.none, subTop: SubTrack(embedded: eng))));
    await settle();
    expect(mpv.subsAdded, isEmpty, reason: 'a file in the list but not chosen: nothing for mpv');
    await engine.applyEdit(
        show(const ShowItem(id: 'a', film: 'film0.mkv', subtitles: ['naza.srt'], subBottom: SubTrack.none, subTop: SubTrack(file: 0))));
    await waitFor(() => applied().length == 2);
    expect(mpv.subsAdded, hasLength(1));
    expect(mpv.subsAdded.single, allOf(startsWith(f('cache')), contains('naza.top.'), endsWith('.ass')));
    expect(await File(mpv.subsAdded.single).readAsString(), contains(',8,80,80,50,1'), reason: 'in the top look');
    expect(mpv.props['secondary-sid'], 4, reason: 'after the film\'s three tracks');
    expect(mpv.props['secondary-sub-ass-override'], 'no', reason: "the file's own look");
    expect(applied().last.data['top'], 'naza.srt');
    expect(loads(), n, reason: 'never loaded again: the film plays on');
    expect(mpv.playing, isTrue);
    expect(engine.state.alarms, isEmpty);
    // The next film: mpv's own values again
    await engine.cue(1);
    await loaded();
    expect(mpv.props['secondary-sub-ass-override'], isNull);
    expect(mpv.props['secondary-sub-pos'], isNull);
  });

  test('a new look reaches a file at once: made again, added, the old one taken out', () async {
    await start(show(const ShowItem(id: 'a', film: 'film0.mkv', subtitles: ['naza.el.srt', 'naza.srt'], subTop: SubTrack(file: 1))));
    await engine.cue(0);
    await loaded();
    expect(mpv.props['sid'], 4);
    expect(mpv.props['secondary-sid'], 5);
    final lower = SubtitleStyles(top: subStyleMoved(SubStyle.topDefault, 2).copyWith(color: '#A9C4EE'));
    await engine.applyEdit(show(engine.show.items[0], style: lower));
    await waitFor(() => applied().isNotEmpty);
    expect(mpv.subsAdded, hasLength(1), reason: 'the top file in its new look; the bottom one stays as it was');
    final ass = await File(mpv.subsAdded.single).readAsString();
    expect(ass, contains(',8,80,80,110,1'), reason: 'two steps lower: 50 + 2 x 30');
    expect(ass, contains('&H00EEC4A9'), reason: 'light blue');
    expect(mpv.props['secondary-sid'], 6);
    expect(mpv.props['sid'], 4);
    final list = (mpv.props['track-list']! as List).cast<Map<String, Object?>>();
    expect(list.where((t) => t['id'] == 5), isEmpty, reason: 'the top file in its old look is taken out');
    expect(mpv.lastCommand('sub-remove'), ['sub-remove', 5]);
  });

  test("a film track at the top moves with the top look's margin (secondary-sub-pos), at the load too", () async {
    const style = SubtitleStyles(top: SubStyle(size: 46, color: '#FFE38A', margin: 184));
    await start(show(const ShowItem(id: 'a', film: 'film0.mkv', subTop: SubTrack(embedded: eng)), style: style));
    await engine.cue(0);
    await loaded();
    expect((mpv.lastCommand('loadfile')![4] as Map)['secondary-sub-pos'], '17', reason: "our 17 of 11-20");
    expect(mpv.props['secondary-sid'], 2);
    await engine.applyEdit(show(engine.show.items[0], style: SubtitleStyles(top: subStyleMoved(style.top, 1))));
    await waitFor(() => applied().isNotEmpty);
    expect(mpv.props['secondary-sub-pos'], '20');
    expect(mpv.subsAdded, isEmpty);
    expect(mpv.props['secondary-sid'], 2);
  });

  test('a film track at the bottom takes the new colour through the text options', () async {
    const ell = EmbeddedSub(index: 0, lang: 'ell', title: 'Ελληνικά', codec: 'subrip', id: 1);
    await start(show(const ShowItem(id: 'a', film: 'film0.mkv', subBottom: SubTrack(embedded: ell))));
    await engine.cue(0);
    await loaded();
    expect(mpv.props['sub-color'], '#FFFFFF');
    final style = SubtitleStyles(bottom: SubStyle.bottomDefault.copyWith(color: nextSubColour('#FFFFFF')));
    await engine.applyEdit(show(engine.show.items[0], style: style));
    await waitFor(() => applied().isNotEmpty);
    expect(mpv.props['sub-color'], '#FFE38A');
    expect(mpv.props['sub-ass-override'], 'force');
    expect(mpv.props['sid'], 1);
    // 0.57.0 (B2): bigger: 54 + 4 px of 1080 = 38.667 of mpv's 720
    await engine.applyEdit(show(engine.show.items[0], style: SubtitleStyles(bottom: subStyleSized(engine.show.subtitleStyle.bottom, 1))));
    await waitFor(() => applied().length == 2);
    expect(mpv.props['sub-font-size'], '38.667');
  });

  test("0.57.0 G: the film's own look (bigger, its own colour) on this film at once; the show's look stays", () async {
    await start(show(const ShowItem(id: 'a', film: 'film0.mkv', subtitles: ['naza.el.srt'])));
    await engine.cue(0);
    await loaded();
    expect(mpv.props['sid'], 4);
    final n = loads();
    // the Subtitles panel's Bigger (twice) and Colour for this film: the item's sub_bottom.style
    final a = engine.show.items[0];
    final look = SubLook.diff(SubStyle.bottomDefault, subStyleSized(SubStyle.bottomDefault, 2).copyWith(color: '#FFE38A'));
    expect(look, const SubLook(size: 62, color: '#FFE38A'));
    await engine.applyEdit(show(a.copyWith(subBottom: a.subBottom.withStyle(look))));
    await waitFor(() => applied().isNotEmpty);
    expect(mpv.subsAdded, hasLength(1), reason: "the bottom file in the film's own look");
    final ass = await File(mpv.subsAdded.single).readAsString();
    expect(ass, allOf(contains('Arial,62,'), contains('&H008AE3FF')), reason: '54 + 2 x 4, yellow');
    expect(mpv.props['sid'], 5);
    expect(engine.show.subtitleStyle.bottom, SubStyle.bottomDefault, reason: "the show's look is untouched");
    expect(engine.show.lookOf(engine.show.items[1], SubRole.bottom), SubStyle.bottomDefault, reason: 'the other film keeps it');
    expect(loads(), n, reason: 'never loaded again');
  });

  test("nothing chosen any more: mpv's own choice, the file taken out", () async {
    await start(show(const ShowItem(id: 'a', film: 'film0.mkv', subtitles: ['naza.el.srt'])));
    await engine.cue(0);
    await loaded();
    expect(mpv.props['sid'], 4);
    await engine.applyEdit(show(const ShowItem(id: 'a', film: 'film0.mkv')));
    await waitFor(() => applied().isNotEmpty);
    expect(mpv.props['sid'], 3, reason: 'the forced French track, as mpv chooses by itself');
    expect(mpv.props['secondary-sid'], 'no');
    expect(mpv.lastCommand('sub-remove'), ['sub-remove', 4]);
    expect(engine.state.subsLoaded, {SubRole.bottom});
  });

  test('an edit that changes nothing of the subtitles sends mpv nothing about them', () async {
    await start(show(const ShowItem(id: 'a', film: 'film0.mkv', subtitles: ['naza.el.srt'])));
    await engine.cue(0);
    await loaded();
    final before = mpv.commands.length;
    await engine.applyEdit(show(const ShowItem(id: 'a', film: 'film0.mkv', subtitles: ['naza.el.srt'], title: 'Naza')));
    await settle();
    expect(applied(), isEmpty);
    expect(mpv.commands.skip(before).where((c) => c.length > 1 && '${c[1]}'.contains('sid')), isEmpty);
  });

  test('offsets and on/off from the Inspector apply at once too', () async {
    await start(show(const ShowItem(id: 'a', film: 'film0.mkv', subtitles: ['naza.el.srt'])));
    await engine.cue(0);
    await loaded();
    await engine.applyEdit(show(const ShowItem(id: 'a', film: 'film0.mkv', subtitles: ['naza.el.srt'], subBottom: SubTrack(file: 0, delayS: 0.4, on: false))));
    await waitFor(() => applied().isNotEmpty);
    expect(mpv.props['sub-delay'], 0.4);
    expect(mpv.props['sub-visibility'], isFalse);
    expect(mpv.subsAdded, isEmpty, reason: 'the same file in the same look: already loaded');
  });
  });

  test('subsDiffer: what the loaded film shows', () {
    const a = ShowItem(id: 'a', film: 'f.mkv', subtitles: ['x.srt'], subBottom: SubTrack.none, subTop: SubTrack(file: 0));
    final s = Show(baseDir: 'C:/films', items: const [a]);
    expect(ShowEngine.subsDiffer(s, a, s, a), isFalse);
    expect(ShowEngine.subsDiffer(s, a, s, a.copyWith(title: 'T')), isFalse);
    expect(ShowEngine.subsDiffer(s, a, s, a.copyWith(subTop: const SubTrack(file: 0, delayS: 0.1))), isTrue);
    expect(ShowEngine.subsDiffer(s, a, s, a.copyWith(subTop: const SubTrack(embedded: eng))), isTrue);
    final t = Show(baseDir: 'C:/films', subtitleStyle: SubtitleStyles(top: subStyleMoved(SubStyle.topDefault, 1)), items: const [a]);
    expect(ShowEngine.subsDiffer(s, a, t, a), isTrue, reason: 'the top look of a track that shows');
    final b = Show(baseDir: 'C:/films', subtitleStyle: SubtitleStyles(bottom: subStyleMoved(SubStyle.bottomDefault, 1)), items: const [a]);
    expect(ShowEngine.subsDiffer(s, a, b, a), isFalse, reason: 'nothing at the bottom');
  });

  test('the colours and steps', () {
    expect(subColours, ['#FFFFFF', '#FFE38A', '#A9C4EE', '#6CC08A']);
    expect(nextSubColour('#ffffff'), '#FFE38A');
    expect(nextSubColour('#6CC08A'), '#FFFFFF');
    expect(nextSubColour('#123456'), '#FFFFFF');
    expect(subStyleMoved(SubStyle.bottomDefault, -2).margin, 0);
    expect(subStyleMoved(const SubStyle(margin: 390), 1).margin, 400);
    expect(mpvTopPos(SubStyle.topDefault), '5');
    expect(mpvTopPos(const SubStyle(margin: 0)), '0');
    expect(subStyleSized(SubStyle.topDefault, 1).size, 50);
    expect(subStyleSized(const SubStyle(size: 22), -1).size, 20);
    expect(subStyleSized(const SubStyle(size: 118), 1).size, 120);
  });
}
