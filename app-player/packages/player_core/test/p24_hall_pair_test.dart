// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.54.0 (P24, our cards of 2026-11-09): the hall's own stereo pair on the 16-channel card.
/// USB 1+2 = the film's Original in stereo for the hall's line out; `hall16` (shared: Auracast broadcast 1 reads the
/// same pair as its mono mix, 15 versions), `hall16c` (copy: the Original's mono on USB 3 for broadcast 1, 14 versions,
/// the default until the test bench has passed the shared pair), `mono16` (0.53.0, no pair of the hall's own). The laptop's
/// graph, the show setting, Inclusia's routes (Profiles, the namer between films outside show mode; never in show mode,
/// said calmly), the hall row, the pre-show check's layout row. And media's rules 1.13 in the plan (a mixed stem named
/// after the stems are placed).
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'tracks_support.dart';

final _rules = TrackRules.load('test/fixtures/tracks/rules.json');

Map<String, Object?> _fix(String name) => jsonDecode(File('test/fixtures/tracks/$name.json').readAsStringSync()) as Map<String, Object?>;

/// The part of [graph] that ends on [place].
String _feed(String graph, String place) => graph.split(';').firstWhere((p) => p.contains('channel_layout=$place['), orElse: () => '');

Show _show({HallPairWay? way, List<ShowItem> items = const []}) => Show(
    audio: const AudioConfig(channels: 16),
    items: items,
    extra: {
      if (way != null) 'hall_line_out': {'pair': way.json},
    });

/// A confirmed live record made for [layout] on the 16-channel card: INT (stereo or mono track) and three more.
ShowItem _live(String layout, {int intChannels = 2}) {
  List<int> usb(int n) => usbOf(layout, n);
  Map<String, Object?> v(int n, String slot, String lang, String role, {bool aur = true}) => {
        'slot': slot,
        'usb': usb(n),
        'role': role,
        'language': lang,
        'stream': n - 1,
        'status': 'operator',
        'how': 'operator',
        'name': 'Cinema $slot',
        'program_info': '$slot info',
        if (n == 1) 'track_channels': intChannels,
        if (n == 1 && layout == 'hall16') 'stereo': true,
        if (!aur) 'auracast': false,
        if (!aur) 'phone': n - 4,
      };
  return ShowItem(id: 'f', film: 'f.mkv', title: 'F', extra: {
    'film_tracks': {
      'confirmed': true,
      'read_by': 'ffprobe',
      'play': 'live',
      'live': {'lavfi_complex': '[aid1]anull[ao]', 'usb_layout': layout, 'audio_channels': outLayout(16), 'versions': 5},
      'broadcasts': [v(1, 'INT', 'eng', 'original'), v(2, 'EL', 'ell', 'dub'), v(3, 'AD', 'ell', 'ad'), v(4, 'KIDS', 'ell', 'kids'), v(5, 'FR', 'fra', 'dub', aur: false)],
    },
  });
}

class _Hub extends KitControl {
  _Hub(this.text) : super(KitClient(Uri.parse('http://127.0.0.1:9')), log: (_, _) {});

  String text;
  String? saved;
  bool applied = false;
  HubQuestion? question;
  bool? answer;

  @override
  Future<({String? text, KitOutcome? error})> readProfile(String name, {Future<String?> Function(Msg reason)? askPin}) async =>
      (text: text, error: null);

  @override
  Future<KitOutcome> run(KitRequest r,
      {String? filmLoaded, required Future<bool> Function(KitQuestion q) ask, Future<String?> Function(Msg reason)? askPin}) async {
    if (r.command == KitCommand.profileSave) {
      saved = r.text;
      return const KitOutcome(KitOutcomeKind.done, 'saved');
    }
    final q = question;
    if (q != null) {
      answer = await ask(q);
      if (answer != true) return const KitOutcome(KitOutcomeKind.declined, 'not confirmed');
    }
    applied = true;
    return const KitOutcome(KitOutcomeKind.done, 'applied', body: {'apply': 9});
  }
}

void main() {
  test('the layouts: USB 1+2 the hall pair, the versions after it', () {
    expect(usbLayouts['hall16'], (16, 15));
    expect(usbLayouts['hall16c'], (16, 14));
    expect([for (var n = 1; n <= 5; n++) usbOf('hall16', n)], [
      [1, 2], [3], [4], [5], [6]
    ]);
    expect([usbOf('hall16', 15), usbOf('hall16c', 1), usbOf('hall16c', 14)], [
      [16], [3], [16]
    ]);
    expect(usbPlaces['hall16']!.first, hallPairPlace);
    expect(usbPlaces['hall16c']!, hasLength(14));
    expect(usbPlaces['hall16c']!.first, 'FC', reason: 'USB 3');
    expect(layoutPlaces('hall16'), (auracast: 4, phones: 11));
    expect(layoutPlaces('hall16c'), (auracast: 4, phones: 10));
    expect([usbLayoutFor(16, 'hall16'), usbLayoutFor(16, 'hall16c'), usbLayoutFor(16), usbLayoutFor(16, 'auto')], ['hall16', 'hall16c', 'mono16', 'mono16']);
    expect(() => usbLayoutFor(16, 'mono8'), throwsArgumentError);
    expect([isHallLayout('hall16'), isHallLayout('hall16c'), isHallLayout('mono16'), isHallLayout(null)], [true, true, false, false]);
  });

  test("the show's way: the shared pair by default (ADR-0036 point 6), the copy as the fallback; the 8-channel card is untouched", () {
    expect(hallPairSharedTested, isFalse, reason: 'the Settings say the test bench has not passed it yet');
    expect(hallPairDefault, HallPairWay.shared);
    expect(hallPairWayOf(_show()), HallPairWay.shared);
    expect(usbLayoutOf(_show()), 'hall16');
    expect(usbLayoutOf(_show(way: HallPairWay.copy)), 'hall16c');
    expect(usbLayoutOf(_show(way: HallPairWay.none)), 'mono16');
    expect(usbLayoutOf(const Show(audio: AudioConfig(channels: 8), extra: {'hall_line_out': {'pair': 'shared'}})), 'pairs');
    expect(hallLineKey, 'hall_line_out');
    // the other hall settings stay as they were
    expect(hallLineOf(_show(way: HallPairWay.shared)).follow, isTrue);
    expect(sixteenLayoutFor(_show()), 'hall16');
    // a show made before 0.54.0 (its films' live records are mono16) keeps them playing until the operator chooses
    final old = _show(items: [_live('mono16')]);
    expect([hallPairByFilms(old), usbLayoutOf(old)], [HallPairWay.none, 'mono16']);
    expect(usbLayoutOf(_show(way: HallPairWay.copy, items: [_live('mono16')])), 'hall16c', reason: 'the setting wins');
    expect(hallPairByFilms(_show(items: [_live('hall16c')])), isNull);
    expect(usbLayoutOf(_show(items: [_live('hall16c')])), 'hall16', reason: 'a copy record is not a 0.53 show');
    expect(sixteenLayoutFor(const Show(audio: AudioConfig(channels: 8))), isNull);
  });

  group("the laptop's graph", () {
    late FilmRecognition res;
    setUp(() async => res = await recogniseFixture(_rules, _fix('v2_nine.mkv')));

    TrackPlan plan(String layout) {
      final a = res.audio;
      return livePlan(res, _rules,
          channels: 16,
          hall: 'ell',
          layout: layout,
          choice: livePositions([
            for (var i = 0; i < 4; i++) (track: a[i], auracast: true),
            for (var i = 4; i < 7; i++) (track: a[i], auracast: false),
          ], layout: layout));
    }

    test('shared (hall16): the Original in stereo on USB 1+2, the others mono from USB 3', () {
      final p = plan('hall16');
      expect(p.usbLayout, 'hall16');
      expect([for (final v in p.versions.where((v) => v.use != null)) v.usb], [
        [1, 2], [3], [4], [5], [6], [7], [8]
      ]);
      final g = p.live!.lavfiComplex;
      final hall = _feed(g, 'FL+FR');
      expect(hall, startsWith('[aid1]'));
      expect(hall, isNot(contains('pan=mono')), reason: 'the pair stays stereo');
      expect(_feed(g, 'FC'), startsWith('[aid2]'));
      expect(_feed(g, 'FC'), contains('pan=mono|c0=0.5*c0+0.5*c1'));
      expect(g, endsWith('amerge=inputs=15[ao]'));
      expect(p.live!.audioChannels, outLayout(16));
      expect(soundPlanOf(p), isNull, reason: 'every other version mono in the hall layouts for now');
    });

    test('copy (hall16c): the pair from the Original once more, its mono on USB 3, the others from USB 4', () {
      final p = plan('hall16c');
      expect([for (final v in p.versions.where((v) => v.use != null)) v.usb.first], [3, 4, 5, 6, 7, 8, 9]);
      final g = p.live!.lavfiComplex;
      expect(g, startsWith('[aid1]asplit=2'), reason: 'the Original read once, split for the pair and its mono');
      final hall = _feed(g, 'FL+FR');
      expect(hall, contains('[ahall]'));
      expect(hall, isNot(contains(compressor)), reason: "the hall's pair is the film's sound, no accessibility compressor");
      expect(_feed(g, 'FC'), contains('pan=mono|c0=0.5*c0+0.5*c1'), reason: "broadcast 1's mono copy on USB 3");
      expect(g, contains('[ahall][a0]'));
      expect(g, endsWith('amerge=inputs=15[ao]'), reason: 'the pair (2) and 14 places: 16 channels');
    });

    test('the record: the shared pair is stereo (its phone stream too), the copy is mono', () {
      final shared = liveAudioFromPlan(plan('hall16'))!;
      expect([shared.usbLayout, shared.audioChannels], ['hall16', outLayout(16)]);
      final f = _live('hall16');
      final names = filmNamesOf(f, show: _show(way: HallPairWay.shared));
      expect(names.ready, isTrue, reason: '${names.why?.en}');
      final int = names.slots.firstWhere((s) => s.slot == 'INT');
      expect([int.usbChannel, int.usbChannelR, int.stereo], [0, 1, true]);
      expect([names.hallPair, names.monoOriginal], [true, false]);
      final copy = filmNamesOf(_live('hall16c'), show: _show(way: HallPairWay.copy));
      final int2 = copy.slots.firstWhere((s) => s.slot == 'INT');
      expect([int2.usbChannel, int2.usbChannelR, int2.stereo, copy.hallPair], [2, null, false, true]);
      // a record made for another layout does not play live on this show (the operator confirms it again)
      expect(filmNamesOf(_live('hall16c'), show: _show(way: HallPairWay.none)).hallPair, isFalse);
    });
  });

  test('one track on a hall layout: USB 1+2 for the hall, and USB 3 with the copy', () {
    final shared = oneTrackGraph(aid: 1, trackChannels: 6, cardChannels: 16, layout: 'hall16');
    expect(shared, contains(downmixLimiter));
    expect(shared, endsWith('|c0=c0|c1=c1[ao]'));
    final copy = oneTrackGraph(aid: 2, trackChannels: 1, cardChannels: 16, layout: 'hall16c');
    expect(copy, startsWith('[aid2]aformat=sample_fmts=fltp:channel_layouts=mono,pan=stereo|c0=c0|c1=c0'));
    expect(copy, endsWith('|c0=c0|c1=c1|c2=0.5*c0+0.5*c1[ao]'));
    expect(oneTrackGraph(aid: 1, trackChannels: 2, cardChannels: 16, layout: 'mono16'), endsWith('|c0=c0[ao]'), reason: '0.53.0 as before');
  });

  test("the hall row: the hall's pair USB 1+2 in stereo, a mono Original on both sides, in plain words", () {
    final names = filmNamesOf(_live('hall16c', intChannels: 1), show: _show(way: HallPairWay.copy));
    final lo = hallLineOutFor(names, const HallLineSettings(levelDb: -6))!;
    expect([lo.source, lo.usbChannel, lo.usbChannelR, lo.mono, lo.levelDb], [lineSrcUsb, 0, 1, false, -6]);
    expect(lineOutText(lo), 'Line out: USB 1+2 in stereo, -6 dB');
    expect(hallPairWords(names), 'Hall: USB 1+2, the Original (mono) on both sides');
    expect(hallPairWords(filmNamesOf(_live('hall16'), show: _show(way: HallPairWay.shared))), 'Hall: USB 1+2, the Original in stereo');
    expect(hallLineOutFor(names, const HallLineSettings(mono: true))!.mono, isTrue, reason: 'a mono PA');
    expect(hallLineOutFor(names, const HallLineSettings(follow: false)), isNull);
  });

  group("Inclusia's routes", () {
    test('hallLayout: shared and copy, every phone stream written, the line out on the pair, valid and read back', () {
      final shared = hallLayout(defaultMono16(), shared: true);
      expect([for (final b in shared.broadcasts) b.route.toString()], ['0+1', '2', '3', '4']);
      expect(shared.broadcasts.first.stereo, isTrue);
      expect([for (final p in shared.phones) p.usbChannel].sublist(0, 11), [5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]);
      expect(shared.phones[11].enabled, isFalse, reason: 'no channel left for phone stream 12');
      expect([shared.lineOut.source, shared.lineOut.usbChannel, shared.lineOut.usbChannelR, shared.lineOut.mono], [lineSrcUsb, 0, 1, false]);
      expect(validateProfile(shared), '');
      final copy = hallLayout(defaultMono16(), shared: false);
      expect([for (final b in copy.broadcasts) b.route.toString()], ['2', '3', '4', '5']);
      expect(copy.broadcasts.first.stereo, isFalse);
      expect([for (final p in copy.phones) p.usbChannel].sublist(0, 10), [6, 7, 8, 9, 10, 11, 12, 13, 14, 15]);
      expect([copy.phones[10].enabled, copy.phones[11].enabled], [false, false]);
      expect(validateProfile(copy), '');
      for (final (p, l) in [(shared, 'hall16'), (copy, 'hall16c')]) {
        final text = serializeProfile(p);
        for (var i = 1; i <= 12; i++) {
          expect(text, contains('[phone.$i]'), reason: '$l: every phone stream written (no default route left)');
        }
        expect(sixteenLayoutOf(parseProfile(text).profile), l);
      }
      expect(sixteenLayoutOf(defaultMono16()), 'mono16');
      expect(sixteenLayoutOf(defaultProfile('Cinema', 4)), isNull, reason: 'not the 16-channel card');
      expect(PreShowChecks.hallLayoutButton('hall16c'), 'Hall pair with a copy');
    });

    test('relayoutOf: only between the three known layouts; a custom profile is the hall\'s', () {
      final m = defaultMono16();
      expect(sixteenLayoutOf(relayoutOf(m, 'hall16')!), 'hall16');
      expect(relayoutOf(m, 'mono16'), isNull);
      expect(relayoutOf(m, null), isNull);
      expect(sixteenLayoutOf(relayoutOf(hallLayout(m, shared: true), 'hall16c')!), 'hall16c');
      expect(sixteenLayoutOf(relayoutOf(hallLayout(m, shared: false), 'mono16')!), 'mono16');
      final custom = defaultMono16()..broadcasts[1].route = ProfileRoute(usbChannel: 9);
      expect(relayoutOf(custom, 'hall16'), isNull);
    });

    test('setLayoutTexts: the routes edited in place, comments kept, missing phone sections written', () {
      final text = '; the hall\'s own comment\n${serializeProfile(defaultMono16())}';
      final out = setLayoutTexts(text, hallLayout(parseProfile(text).profile, shared: false));
      expect(out, startsWith("; the hall's own comment\n"));
      final p = parseProfile(out);
      expect(p.ok, isTrue, reason: p.message);
      expect(sixteenLayoutOf(p.profile), 'hall16c');
      expect([p.profile.lineOut.source, p.profile.lineOut.usbChannel, p.profile.lineOut.usbChannelR], [lineSrcUsb, 0, 1]);
      for (var i = 1; i <= 12; i++) {
        expect(out, contains('[phone.$i]'));
      }
      final shared = setLayoutTexts(out, hallLayout(p.profile, shared: true));
      final ps = parseProfile(shared).profile;
      expect(sixteenLayoutOf(ps), 'hall16');
      expect([ps.broadcasts.first.usbChannel, ps.broadcasts.first.mixWith, ps.broadcasts.first.stereo], [0, 1, true]);
      final back = parseProfile(setLayoutTexts(shared, mono16Layout(ps))).profile;
      expect(sixteenLayoutOf(back), 'mono16');
      expect(back.broadcasts.first.stereo, isFalse);
    });

    test('the namer: outside show mode the layout moves with the names; in show mode nothing is sent, said calmly', () async {
      final film = filmNamesOf(_live('hall16c'), show: _show(way: HallPairWay.copy));
      final text = serializeProfile(defaultMono16());
      final hub = _Hub(text);
      final r = await applyFilmNames(hub, film, layout: 'hall16c');
      expect(r.kind, NamesResultKind.applied, reason: '${r.why?.en}');
      expect(r.layoutMoved, 'hall16c');
      expect(sixteenLayoutOf(parseProfile(hub.saved!).profile), 'hall16c');
      // the names went onto the moved routes: INT (USB 3) on broadcast 1
      expect(parseProfile(hub.saved!).profile.broadcasts.first.name, 'Cinema INT');
      expect(namesMessage('F', r).en, contains("Inclusia's routes moved to the hall's pair with a copy (USB 1+2; Auracast 1 on USB 3)."));
      expect(namesMessage('F', r).args['layout_moved'], 'hall16c');
      // the hub's question: the routes are audio
      final asked = _Hub(text)
        ..question = HubQuestion(KitRequest.profile(KitCommand.profileApply, KitControl.profileName),
            confirmText: 'Applying changes the routes', impact: const ['audio', 'bcast', 'phone'], restarts: const [1, 2, 3, 4]);
      expect((await applyFilmNames(asked, film, layout: 'hall16c')).kind, NamesResultKind.applied);
      expect(asked.answer, isTrue);
      // the same layout again: nothing moves
      expect((await applyFilmNames(_Hub(hub.saved!), film, layout: 'hall16c')).layoutMoved, isNull);

      // show mode: the film's versions do not fit Inclusia's routes, so nothing goes (it would name other broadcasts)
      final show = _Hub(text);
      final s = await applyFilmNames(show, film, layout: 'hall16c', showMode: true, showPlan: true);
      expect([s.kind, s.layoutMoved, s.layoutKept, s.layoutHub], [NamesResultKind.notApplied, null, 'hall16c', 'mono16']);
      expect([show.saved, show.applied], [null, false], reason: 'never the routes in show mode');
      final words = s.why!;
      expect(words.code, 'names.fail.layout_kept');
      expect(
          words.en,
          contains("The hall's layout waits: Inclusia keeps its routes in show mode (it routes sixteen mono versions (no pair of the "
              "hall's own)). Leave show mode between films to bring the hall's pair with a copy (USB 1+2; Auracast 1 on USB 3), or "
              "choose Inclusia's layout in Settings > Inclusia."));
      expect([words.args['layout_kept'], words.args['layout_hub']], ['hall16c', 'mono16']);
      // a custom profile is never moved
      final custom = defaultMono16()..broadcasts[1].route = ProfileRoute(usbChannel: 9);
      final c = _Hub(serializeProfile(custom));
      final rc = await applyFilmNames(c, film, layout: 'hall16c');
      expect([rc.layoutMoved, rc.layoutKept], [null, null]);
    });
  });

  test("the pre-show check reads the hall layouts from Inclusia's routes", () {
    HubStatus hub(ShowProfile p) => HubStatus.fromJson({'state': 'on_air', 'profile': p.toJson()}, null);
    expect(PreShowChecks.hubLayout(hub(hallLayout(defaultMono16(), shared: true))), 'hall16');
    expect(PreShowChecks.hubLayout(hub(hallLayout(defaultMono16(), shared: false))), 'hall16c');
    expect(PreShowChecks.hubLayout(hub(defaultMono16())), 'mono16');
    expect(layoutWords('hall16c'), "the hall's pair on USB 1+2 (the Original in stereo) and 14 mono versions from USB 3 (4 Auracast + 10 phones only)");
  });

  test('rules 1.13: a voice stem mixed over the original is named after the stems are placed, by its role\'s words', () async {
    final rules = repoRules();
    final res = await recogniseFixture(rules, _fix('v4_cinema_pcm.mkv'));
    final a = res.audio;
    final plan = livePlan(res, rules, channels: 8, hall: 'ell', choice: [a[0], a[1], a[2], null]);
    final ad = plan.versions[2];
    expect(ad.stemOver, 'INT');
    expect(ad.broadcast!.programInfoFrom, isNot('title'));
  });
}
