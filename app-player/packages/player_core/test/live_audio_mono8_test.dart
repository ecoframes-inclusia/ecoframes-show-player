// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// P11q (ADR-0019 points 2 and 3): eight mono versions on the 8-channel card (the show's usb_layout
/// mono8): the operator's versions ordered by which also go to Auracast (positions 1..4, USB 1..4) and
/// which go to the phones only (5..8, USB 5..8, [phone.N]), media's graph with eight mono places, the
/// record, the names that follow it, a mapping made for another layout refused, a proposal's
/// phone-only versions (an unprepared film and a mono8 master's tracks.json).
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'tracks_support.dart';

final _rules = TrackRules.load('test/fixtures/tracks/rules.json');

Map<String, Object?> _fix(String name) => jsonDecode(File('test/fixtures/tracks/$name.json').readAsStringSync()) as Map<String, Object?>;

Future<FilmRecognition> _rec(String name) => recogniseFixture(_rules, _fix(name));

String _feed(String graph, String place) => graph.split(';').firstWhere((p) => p.contains('channel_layout=$place['), orElse: () => '');

void main() {
  test('the show\'s layout: mono4 on the 4-channel card, pairs unless the show says mono8', () {
    expect(usbLayoutOf(const Show(audio: AudioConfig(channels: 4))), 'mono4');
    expect(usbLayoutOf(const Show(audio: AudioConfig(channels: 4), extra: {'usb_layout': 'mono8'})), 'mono4');
    expect(usbLayoutOf(const Show(audio: AudioConfig(channels: 8))), 'pairs');
    expect(usbLayoutOf(const Show(audio: AudioConfig(channels: 8), extra: {'usb_layout': 'mono8'})), 'mono8');
    expect(layoutPlaces('mono8'), (auracast: 4, phones: 4));
    expect(layoutPlaces('pairs'), (auracast: 4, phones: 0));
    expect(layoutPlaces('mono4'), (auracast: 4, phones: 0));
  });

  group('which versions also go to Auracast', () {
    test('the Auracast ones in their order on 1..4 (the original again where one is missing), the rest on 5..8', () async {
      final a = (await _rec('v2_nine.mkv')).audio;
      final pos = livePositions([
        (track: a[0], auracast: true),
        (track: a[4], auracast: false), // clear dialogue: phones only
        (track: a[1], auracast: true),
        (track: a[6], auracast: false), // French: phones only
        (track: a[2], auracast: true),
        (track: null, auracast: false), // an empty phone row: left out
      ], layout: 'mono8');
      expect(pos, [a[0], a[1], a[2], null, a[4], a[6]]);
    });

    test('at most four on Auracast, four to the phones, and phones only in mono8', () async {
      final a = (await _rec('v2_nine.mkv')).audio;
      expect(() => livePositions([for (var i = 0; i < 5; i++) (track: a[i], auracast: true)], layout: 'mono8'), throwsArgumentError);
      expect(() => livePositions([for (var i = 0; i < 6; i++) (track: a[i], auracast: i == 0)], layout: 'mono8'), throwsArgumentError);
      expect(() => livePositions([(track: a[0], auracast: true), (track: a[1], auracast: false)], layout: 'pairs'), throwsArgumentError);
      expect(livePositions([(track: a[0], auracast: true)], layout: 'pairs'), [a[0], null, null, null]);
    });
  });

  group('the mono8 live plan', () {
    late FilmRecognition res;
    late List<RecognisedTrack> a;
    late TrackPlan plan;
    setUp(() async {
      res = await _rec('v2_nine.mkv');
      a = res.audio;
      plan = livePlan(res, _rules,
          channels: 8,
          hall: 'ell',
          layout: 'mono8',
          choice: livePositions([
            (track: a[0], auracast: true),
            (track: a[1], auracast: true),
            (track: a[2], auracast: true),
            (track: a[3], auracast: true),
            (track: a[4], auracast: false),
            (track: a[5], auracast: false),
            (track: a[6], auracast: false),
          ], layout: 'mono8'));
    });

    test('eight mono places: four Auracast, three phone-only, the eighth silent', () {
      expect(plan.ok, isTrue);
      expect(plan.usbLayout, 'mono8');
      expect([for (final v in plan.versions) '${(v.n, v.slot, v.usb, v.auracast, v.phone)}'], [
        '(1, INT, [1], true, null)',
        '(2, EL, [2], true, null)',
        '(3, AD, [3], true, null)',
        '(4, KIDS, [4], true, null)',
        '(5, V5, [5], false, 1)',
        '(6, V6, [6], false, 2)',
        '(7, V7, [7], false, 3)',
      ]);
      final g = plan.live!.lavfiComplex;
      expect(_feed(g, 'FL'), startsWith('[aid1]'));
      expect(_feed(g, 'BL'), startsWith('[aid5]'), reason: 'USB 5 = BL: the clear dialogue');
      expect(_feed(g, 'SL'), startsWith('[aid7]'), reason: 'USB 7 = SL: the French');
      expect(_feed(g, 'SR'), startsWith('anullsrc=r=48000:cl=mono'));
      expect(g, endsWith('amerge=inputs=8[ao]'));
      expect((plan.live!.usbLayout, plan.live!.audioChannels), ('mono8', '7.1'));
      expect(liveAudioFromPlan(plan)!.versions, 7);
    });

    test('the record: every version by its position, the phone-only ones marked; the names follow', () {
      final p = buildProposal('v2_nine.mkv', res, _rules, channels: 8, layout: 'mono8');
      final names = {
        'V5': const BroadcastName(name: 'Cinema CLEAR', programInfo: 'Καθαροί διάλογοι'),
        'V6': const BroadcastName(name: 'Cinema EASY', programInfo: 'Εύκολη εκδοχή'),
        'V7': const BroadcastName(name: 'Cinema FR', programInfo: 'Version française'),
      };
      final c = FilmTracksChoice(proposal: p, confirmed: true, play: SoundWay.live, livePlan: plan, names: names);
      final ch = filmTracksChanges({'id': 'v', 'film': 'v2_nine.mkv'}, c, size: 1);
      final rec = FilmTracksRecord.fromJson(ch['film_tracks'])!;
      expect(rec.live!.usbLayout, 'mono8');
      expect([for (final b in rec.broadcasts) '${(b['slot'], b['usb'], b['auracast'], b['phone'], b['name'])}'], [
        '${('INT', [1], null, null, p.broadcasts[0].name!.name)}',
        '${('EL', [2], null, null, p.broadcasts[1].name!.name)}',
        '${('AD', [3], null, null, p.broadcasts[2].name!.name)}',
        '${('KIDS', [4], null, null, p.broadcasts[3].name!.name)}',
        '(V5, [5], false, 1, Cinema CLEAR)',
        '(V6, [6], false, 2, Cinema EASY)',
        '(V7, [7], false, 3, Cinema FR)',
      ]);
      final it = ShowItem(id: 'v', film: 'v2_nine.mkv', title: 'Nine', extra: {'film_tracks': ch['film_tracks']});
      final f = filmNamesOf(it, fileSize: 1);
      expect([for (final s in f.slots) (s.usbChannel, s.auracast, s.phone)], [
        (0, true, null), (1, true, null), (2, true, null), (3, true, null), (4, false, 1), (5, false, 2), (6, false, 3), //
      ]);
      // the mono8 hub (api_sim --mono8's routes): three phone-only streams on, the fourth off
      final live = defaultMono8('Cinema');
      final r = namesChanges(live, f);
      expect(r.unplaced, isEmpty);
      expect([for (final x in r.changes) if (x.phone) (x.broadcast, x.enable, x.name)], [(1, true, 'Cinema CLEAR'), (2, true, 'Cinema EASY'), (3, true, 'Cinema FR')]);
      // the engine plays it only in a show of the same layout
      expect(liveAudioOf(it, cardChannels: 8, fileSize: 1, layout: 'mono8').live, isNotNull);
      final other = liveAudioOf(it, cardChannels: 8, fileSize: 1, layout: 'pairs');
      expect(other.why!.code, 'live.why.layout');
      expect(other.why!.en, contains('eight mono versions (4 Auracast + 4 phones only)'));
    });

    test('an unprepared film\'s proposal in mono8: its decided versions beyond four go to the phones', () {
      final p = buildProposal('v2_nine.mkv', res, _rules, channels: 8, layout: 'mono8');
      expect(p.usbLayout, 'mono8');
      expect(p.broadcasts, hasLength(4));
      expect([for (final b in p.broadcasts) b.usb.single], [1, 2, 3, 4]);
      expect(p.phones, isNotEmpty);
      expect(p.phones.every((b) => !b.auracast && b.phone != null && b.usb.single >= 5), isTrue);
      expect(p.prepareCommand(), endsWith('-Channels 8 -Layout mono8'));
      // the pairs layout: no phone-only versions
      final pairs = buildProposal('v2_nine.mkv', res, _rules, channels: 8);
      expect(pairs.usbLayout, 'pairs');
      expect(pairs.phones, isEmpty);
    });
  });

  test("a mono8 master's tracks.json: its phone-only versions named as the broadcasts are, in the record", () async {
    final res = await _rec('v1_three.mkv');
    Map<String, Object?> v(int n, String slot, String role, String lang, {bool aur = true}) => {
          'n': n,
          'slot': slot,
          'usb': [n],
          'status': 'ok',
          'auracast': aur,
          'phone': aur ? null : n - 4,
          'usb_channel': n,
          'track': {'label': 'audio $n', 'role': role, 'language': lang, 'confidence': 1.0},
          'use': {'input': 0, 'stream': n - 1, 'how': 'ok'},
          'broadcast': {'name': 'Cinema $slot', 'program_info': '$slot words', 'el': ''},
        };
    final versions = [
      v(1, 'INT', 'original', 'eng'),
      v(2, 'EL', 'dub', 'ell'),
      v(3, 'AD', 'ad', 'ell'),
      v(4, 'KIDS', 'kids', 'ell'),
      v(5, 'CLEAR', 'hoh', 'ell', aur: false),
      v(6, 'FR', 'dub', 'fra', aur: false),
    ];
    final m = MasterTracks.fromJson({
      'schema': filmTracksSchema,
      'channels': 8,
      'usb_layout': 'mono8',
      'slots': versions.take(4).toList(),
      'versions': versions,
    }, path: 'film_mono8.tracks.json');
    final p = buildProposal('film_mono8.mkv', res, _rules, master: m, channels: 8, layout: 'mono8');
    expect(p.isMaster, isTrue);
    expect(p.usbLayout, 'mono8');
    expect([for (final b in p.phones) (b.slot, b.usb.single, b.phone, b.language)], [('CLEAR', 5, 1, 'ell'), ('FR', 6, 2, 'fra')]);
    final ch = filmTracksChanges({'id': 'm', 'film': 'film_mono8.mkv'}, FilmTracksChoice(proposal: p, confirmed: true), size: 1);
    final rec = FilmTracksRecord.fromJson(ch['film_tracks'])!;
    expect([for (final b in rec.broadcasts) (b['slot'], b['auracast'], b['phone'])],
        [('INT', null, null), ('EL', null, null), ('AD', null, null), ('KIDS', null, null), ('CLEAR', false, 1), ('FR', false, 2)]);
    // the profile editor's "Names from the film": the phone-only streams switched on and named
    final prof = defaultMono8('Cinema');
    expect(fillProfileNames(prof, rec), 6);
    expect([for (final ph in prof.phones.take(4)) (ph.enabled, ph.name)],
        [(true, 'Cinema CLEAR'), (true, 'Cinema FR'), (false, ''), (false, '')]);
    expect(validateProfile(prof), '');
  });
}
