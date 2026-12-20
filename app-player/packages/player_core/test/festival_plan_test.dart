// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.48.0 (P14, item 15): the festival plan: headphone languages in order, the speaker's language, kept in JSON.
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'hub_status_test.dart' show docInfo, docStatus;

final _rules = TrackRules.load('test/fixtures/tracks/rules.json');

/// A film of [streams] (language, title, flags), stereo, as ffprobe would give it.
Future<FilmRecognition> _film(List<(String, String, List<String>)> streams) => Recogniser(_rules).recognise(
    'n.mkv',
    ProbeInfo(formatName: 'matroska,webm', duration: '60', streams: [
      for (final (i, (lang, title, flags)) in streams.indexed)
        ProbeStream(index: i, type: 'audio', codec: 'eac3', channels: 2, layout: 'stereo', sampleRate: 48000, tags: {'language': lang, 'title': title}, flags: flags),
    ]),
    sidecars: false);

void main() {
  final plan = FestivalPlan.fromJson({
    'headphones': ['ell:ad', 'eng:ad', 'fra', 'ita'],
    'speaker': 'gre',
  });

  test('read and written back; ISO 639-2/B read as 639-3', () {
    expect(plan.headphones.map((h) => h.key), ['ell:ad', 'eng:ad', 'fra', 'ita']);
    expect(plan.speaker, 'ell');
    expect(FestivalPlan.fromJson(plan.toJson()), plan);
    expect(FestivalPlan.fromJson(null).isEmpty, isTrue);
    expect(FestivalPlan.fromJson({'headphones': ['', 3, 'xx:']}).headphones, isEmpty, reason: 'nonsense is left out');
  });

  test("the headphones in the plan's order, at most the slots; AD only where the plan says AD", () {
    final rows = [('eng', 'original'), ('ell', 'dub'), ('ell', 'ad'), ('eng', 'ad'), ('fra', 'dub'), ('ita', 'dub'), ('deu', 'dub')];
    expect(plan.headphonesFor(rows, 4), [2, 3, 4, 5]);
    expect(plan.headphonesFor(rows, 2), [2, 3]);
    expect(const FestivalPlan(headphones: [PlanLanguage('ell')]).headphonesFor(rows, 4), [1], reason: 'Greek, not Greek AD');
    expect(plan.headphonesFor([('spa', 'dub')], 4), isEmpty);
  });

  group('0.49.0 (item 15): a film never opened in its dialog follows the plan', () {
    Future<FilmRecognition> six() => _film([
          ('eng', 'English', ['default', 'original']),
          ('ell', 'Ελληνικά', []),
          ('fra', 'Français', []),
          ('ita', 'Italiano', []),
          ('ell', 'Ελληνικά - Ακουστική περιγραφή', ['visual_impaired']),
          ('eng', 'English - Audio description', ['visual_impaired']),
        ]);

    test("festivalChoice: the original first, the plan's languages on the other headphone places, the rest to the phones", () async {
      final a = (await six()).audio;
      expect([for (final t in a) (t.language, t.role)].where((x) => x.$2 == 'ad'), hasLength(2), reason: 'the fixture has two AD');
      final choice = <LiveChoice>[
        for (var i = 0; i < 4; i++) (track: a[i], auracast: true),
        for (var i = 4; i < 6; i++) (track: a[i], auracast: false),
      ];
      final out = festivalChoice(choice, plan, layout: 'mono8');
      expect([for (final c in out) if (c.auracast) c.track!.label], [a[0].label, a[2].label, a[4].label, a[5].label],
          reason: 'English (original), French, Greek AD, English AD: Italian did not fit, the original stays');
      expect([for (final c in out) if (!c.auracast) c.track!.label], [a[1].label, a[3].label]);
      // nothing to choose: four broadcasts and no phone places, an empty plan, a plan of other languages
      expect(identical(festivalChoice(choice, plan, layout: 'pairs'), choice), isTrue);
      expect(identical(festivalChoice(choice, const FestivalPlan(), layout: 'mono8'), choice), isTrue);
      expect(identical(festivalChoice(choice, const FestivalPlan(headphones: [PlanLanguage('jpn')]), layout: 'mono8'), choice), isTrue);
    });

    test('sureLivePlan with the plan: the same headphones as Use the festival plan in the dialog; without it as before', () async {
      final res = await six();
      final p = buildProposal('D:/films/six.mkv', res, _rules, channels: 8, layout: 'mono8');
      final before = sureLivePlan(p, _rules);
      final after = sureLivePlan(p, _rules, festivalPlan: plan);
      expect(before, isNotNull);
      expect(after, isNotNull);
      List<String> heard(TrackPlan t) => [for (final v in t.versions) if (v.auracast && !v.filled) '${v.track?.language}:${v.track?.role}'];
      expect(heard(after!).first, 'eng:original', reason: 'the original stays on position 1');
      expect(heard(after), unorderedEquals(['eng:original', 'fra:dub', 'ell:ad', 'eng:ad']), reason: "in the proposal's row order, as the dialog");
      expect(heard(before!), isNot(heard(after)));
      final c = FilmTracksChoice.sureParts(p, rules: _rules, festivalPlan: plan);
      expect(c.playBy, 'auto');
      expect([for (final v in c.livePlan!.versions) if (v.auracast && !v.filled) '${v.track?.language}:${v.track?.role}'], heard(after));
    });
  });

  test("0.49.0 (item 15): the Auracast slots' codes as Inclusia places them; a second board", () {
    final h = HubStatus.fromJson(docStatus(), docInfo());
    expect(auracastSlotCodes(h, 4).take(2), ['A1', 'A2'], reason: "the snapshot's two broadcasts on board A");
    expect(auracastSlotCodes(null, 4), ['A1', 'A2', 'A3', 'A4']);
    expect(secondBoard(h), isTrue, reason: "the snapshot's transmitter B");
    expect(secondBoard(null), isFalse);
    final s = docStatus();
    final b = s['broadcasts']! as List;
    (b[1] as Map)
      ..['board'] = 'B'
      ..['slot'] = 0;
    expect(auracastSlotCodes(HubStatus.fromJson(s, docInfo()), 2), ['A1', 'B1']);
  });
}
