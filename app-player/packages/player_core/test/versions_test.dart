// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// P11p: rules 1.2 (ADR-0019) in the Dart port: the priority list, up to eight versions, the USB
/// layouts, the operator's positions, cinema stems, the loudness gains and the live mapping, case for
/// case as tools/media/test_tracks.py section 5, on media's films (test/fixtures/tracks, with the
/// rules they were made with) and on made-up ffprobe answers.
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'tracks_support.dart';

final _rules = TrackRules.load('test/fixtures/tracks/rules.json');

Map<String, Object?> _fix(String name) => jsonDecode(File('test/fixtures/tracks/$name.json').readAsStringSync()) as Map<String, Object?>;

Future<FilmRecognition> _rec(String name) => recogniseFixture(_rules, _fix(name));

List<(String, String?, String?)> _names(TrackPlan p) => [for (final v in p.versions) (v.slot, v.track?.role, v.track?.language)];

/// One audio track of 8 channels with [layout], tagged as an original in English (test_tracks.py's
/// probe_json).
ProbeInfo _cinemaProbe(String layout) => ProbeInfo.fromFfprobe({
      'format': {'format_name': 'matroska,webm', 'duration': '60.0'},
      'streams': [
        {
          'index': 0, 'codec_type': 'audio', 'codec_name': 'pcm_s24le', 'channels': 8, 'channel_layout': layout, //
          'sample_rate': '48000', 'tags': {'language': 'eng', 'title': 'Original version'}, 'disposition': {'default': 1},
        },
      ],
    });

void main() {
  test('the priority rules (1.2 and later, and 1.2 for a rules file of 1.1)', () {
    for (final r in [_rules, repoRules()]) {
      final vp = r.versionPriority;
      // rules 1.6 (ADR-0026 point 3) adds 'spoken' after the accessibility versions
      final spoken = r.rolePriority.contains('spoken');
      expect([for (final e in (vp['order']! as List).cast<Map<String, Object?>>()) e['id']],
          ['original', 'hall', 'ad', 'access', if (spoken) 'spoken', 'other', 'commentary']);
      expect((vp['auracast'], vp['max_versions'], vp['hall_language']), (4, 8, 'ell'));
      expect((r.cinemaLayout['hi_channel'], r.cinemaLayout['vin_channel']), (7, 8));
    }
    expect(_rules.version, matches(RegExp(r'^1\.[2-9]')));
  });

  test('rules 1.6: a spoken subtitles track is the role spoken, after the accessibility versions, named SUB', () async {
    final r = repoRules();
    final probe = ProbeInfo.fromFfprobe({
      'format': {'format_name': 'matroska,webm', 'duration': '60.0'},
      'streams': [
        for (final (i, lang, title, dflt) in [
          (0, 'eng', 'Original version', 1),
          (1, 'ell', 'Ελληνική μεταγλώττιση', 0),
          (2, 'ell', 'Εκφωνημένοι υπότιτλοι', 0),
        ])
          {
            'index': i, 'codec_type': 'audio', 'codec_name': 'flac', 'channels': 2, 'channel_layout': 'stereo', //
            'sample_rate': '48000', 'tags': {'language': lang, 'title': title}, 'disposition': {'default': dflt},
          },
      ],
    });
    final res = await Recogniser(r).recognise('spoken.mkv', probe, sidecars: false);
    expect([for (final t in res.audio) t.role], ['original', 'dub', 'spoken']);
    final plan = makePlan(res, r);
    expect(_names(plan).take(3), [('INT', 'original', 'eng'), ('EL', 'dub', 'ell'), ('SUB', 'spoken', 'ell')]);
    // rules 1.6..1.13 '<venue> EL SUB', 1.14 (venue_in_name false) 'EL - SUB'
    expect(plan.versions[2].broadcast?.name, anyOf(endsWith(' EL SUB'), 'EL - SUB'));
    // a film without such a track plans as before
    expect(_names(makePlan(await _rec('f1_full.mkv'), r)).map((x) => x.$1), isNot(contains('SUB')));
  }, skip: repoRules().rolePriority.contains('spoken') ? false : "the repo's tracks_rules.json is older than 1.6 (media/spoken-subs not merged)");

  test("a usual film keeps the four broadcasts; the others: no room", () async {
    final plan = makePlan(await _rec('f1_full.mkv'), _rules);
    expect((plan.usbLayout, plan.channels), ('pairs', 8));
    expect(_names(plan), [('INT', 'original', 'eng'), ('EL', 'dub', 'ell'), ('AD', 'ad', 'ell'), ('KIDS', 'kids', 'ell')]);
    expect([for (final v in plan.versions) v.usb], [[1, 2], [3, 4], [5, 6], [7, 8]]);
    expect(plan.slots.length, 4);
    expect(plan.versions.every((v) => v.auracast && v.phone == null), isTrue);
    expect([for (final (i, u) in plan.unplaced.indexed) (u.role, plan.unplacedReasons[i].contains('no room'))], [('hoh', true), ('easy', true)]);
    expect([for (final v in plan.versions) v.compress], [false, false, true, true]);
  });

  test('mono8 carries eight versions: four on Auracast, four on phones only', () async {
    final res = await _rec('v2_nine.mkv');
    var plan = makePlan(res, _rules, layout: 'mono8');
    expect(plan.ok, isTrue);
    expect([for (final v in plan.versions) v.slot], ['INT', 'EL', 'AD', 'KIDS', 'CLEAR', 'EASY', 'FR', 'DE']);
    expect([for (final v in plan.versions) v.usb], [for (var k = 1; k <= 8; k++) [k]]);
    expect([for (final v in plan.versions) v.phone], [null, null, null, null, 1, 2, 3, 4]);
    expect(plan.slots.last.slot, 'KIDS');
    expect([for (final (i, u) in plan.unplaced.indexed) (u.role, plan.unplacedReasons[i].contains('no room'))], [('commentary', true)]);
    plan = makePlan(res, _rules);
    expect((plan.versions.length, plan.unplaced.length), (4, 5));
    plan = makePlan(res, _rules, channels: 4);
    expect(plan.usbLayout, 'mono4');
    expect([for (final v in plan.versions) v.usb], [[1], [2], [3], [4]]);
    expect(() => usbLayoutFor(4, 'mono8'), throwsArgumentError);
  });

  test('a missing version moves the next one up; -FillMissing puts the original there', () async {
    var plan = makePlan(await _rec('f2_bcodes.mkv'), _rules, channels: 4);
    expect(plan.ok, isTrue);
    expect(_names(plan), [('INT', 'original', 'deu'), ('EL', 'dub', 'ell'), ('AD', 'ad', 'fra'), ('COMM', 'commentary', 'eng')]);
    final res = await _rec('v1_three.mkv');
    plan = makePlan(res, _rules);
    expect(plan.ok, isFalse);
    expect(plan.versions[3].refusal, contains('-Kids'));
    expect(plan.versions[3].status, 'missing');
    plan = makePlan(res, _rules, fillMissing: true);
    final k = plan.versions[3];
    expect(plan.ok, isTrue);
    expect((k.slot, k.use!.how, k.priority, k.sameAs, k.filled), ('KIDS', 'filled from INT', 'filled', 1, true));
    // rules 1.4 (ADR-0022): a filled broadcast is named after the original it carries (1.3: Cinema KIDS)
    expect(k.broadcast!.name, 'Cinema EN 2');
    expect(k.broadcast!.name13, 'Cinema KIDS');
    // its program info: the original's words and "no own version" in them (here the festival's Greek)
    expect(k.broadcast!.programInfoFrom, 'filled');
    expect(k.broadcast!.programInfo, endsWith('(χωρίς δική της)'));
  });

  test("a Greek film repeats the original for the hall's language", () async {
    final plan = makePlan(await _rec('v3_greek.mkv'), _rules, layout: 'mono8');
    expect(_names(plan), [('INT', 'original', 'ell'), ('EL', 'original', 'ell'), ('AD', 'ad', 'ell'), ('EN', 'dub', 'eng')]);
    final el = plan.versions[1];
    expect((el.sameAs, el.use != null), (1, true));
    expect(el.usb, [2]);
    // rules 1.4: the original again gets a number (1.3: Cinema EL, "Greek version")
    expect((el.broadcast!.name, el.broadcast!.programInfo), ('Cinema EL 2', 'Πρωτότυπη εκδοχή'));
    expect((el.broadcast!.name13, el.broadcast!.programInfo13), ('Cinema EL', 'Greek version'));
  });

  test("the hall's language", () async {
    final plan = makePlan(await _rec('f1_full.mkv'), _rules, layout: 'mono8', hall: 'eng');
    expect(plan.hallLanguage, 'eng');
    final got = _names(plan);
    expect(got.sublist(0, 2), [('INT', 'original', 'eng'), ('EN', 'original', 'eng')]);
    expect(plan.versions[1].sameAs, 1);
    expect(got, contains(('EL', 'dub', 'ell')));
    expect(got.length, 7);
  });

  test("the operator's positions", () async {
    final res = await _rec('f1_full.mkv');
    var plan = makePlan(res, _rules, layout: 'mono8', overrides: {'KIDS': pinOf(4)});
    expect([for (final n in _names(plan)) n.$2], ['original', 'dub', 'ad', 'hoh', 'kids', 'easy']);
    expect((plan.versions[3].slot, plan.versions[3].use!.how), ('KIDS', 'operator'));
    plan = makePlan(res, _rules, layout: 'mono8', overrides: {'V5': pinOf(5)});
    expect([for (final n in _names(plan)) n.$2], ['original', 'dub', 'ad', 'kids', 'easy', 'hoh']);
    plan = makePlan(res, _rules, layout: 'mono8', onlySet: true, overrides: {'INT': pinOf(0), 'EL': pinOf(1), 'AD': pinOf(2), 'KIDS': pinOf(3)});
    expect(plan.ok, isTrue);
    expect(plan.versions.length, 4);
    expect(plan.unplacedReasons.every((r) => r.contains('operator chose other')), isTrue);
    plan = makePlan(res, _rules, overrides: {'V5': pinOf(5)});
    expect(plan.ok, isFalse);
    expect(plan.problems.any((p) => p.contains('V5')), isTrue);
    plan = makePlan(res, _rules, overrides: {'KIDS': pinOf(9)});
    expect(plan.ok, isFalse);
    expect(plan.versions[3].refusal, contains('no audio stream 9'));
  });

  test('a phone-only stream needs a decided track', () async {
    final res = await _rec('f1_full.mkv');
    res.audio[4].status = 'likely'; // the HoH only probable
    var plan = makePlan(res, _rules, layout: 'mono8');
    expect(plan.ok, isTrue);
    expect([for (final n in _names(plan)) n.$2], ['original', 'dub', 'ad', 'kids', 'easy']);
    expect([for (final (i, u) in plan.unplaced.indexed) if (u.role == 'hoh') plan.unplacedReasons[i]].single, contains('-Set V5=0:4'));
    plan = makePlan(res, _rules, layout: 'mono8', acceptProposals: true);
    expect([for (final n in _names(plan)) n.$2], ['original', 'dub', 'ad', 'kids', 'hoh', 'easy']);
  });

  for (final (layout, how, conf) in [
    ('FL+FR+FC+LFE+BL+BR+HI+VI-N', 'labels', 0.9),
    ('unknown', 'layout', 0.7),
    ('', 'layout', 0.7),
    ('7.1', null, null),
    ('5.1.2', null, null),
  ]) {
    test('a cinema track by its layout "$layout": $how', () async {
      final res = await Recogniser(_rules).recognise('c.mkv', _cinemaProbe(layout), sidecars: false);
      final a = res.audio;
      if (how == null) {
        expect(a.length, 1);
        expect(a.single.cinema, isNull);
        expect(res.cinema, isEmpty);
        return;
      }
      expect([for (final x in a) (x.label, x.role, x.channel)],
          [('audio 1', 'original', null), ('audio 1, channel 7 (HI)', 'hoh', 7), ('audio 1, channel 8 (VI-N)', 'ad', 8)]);
      expect((a[0].pick, a[0].srcChannels, res.cinema.single['how']), (mainPick, 6, how));
      expect((a[1].confidence, a[2].stem, a[1].language), (conf, true, 'eng'));
      final plan = makePlan(res, _rules, layout: 'mono8', fillMissing: true, acceptProposals: true);
      final ad = plan.versions.firstWhere((v) => v.track?.role == 'ad');
      expect((ad.stemOver, ad.bed!.pick, ad.source!.pick), ('INT', mainPick, 'pan=mono|c0=c7'));
      expect(pinHint(2, a[2]), '-Set EL=0:0:8');
      // The live mapping: the 5.1 mix split for the original and the bed under the describer.
      final live = plan.live!.lavfiComplex;
      expect(live, startsWith('[aid1]asplit='));
      expect(live, contains('sidechaincompress=threshold=0.0126:ratio=2:attack=50:release=800'));
      expect(live, endsWith('amerge=inputs=8[ao]'));
    });
  }

  test("the loudness: the gains to the film's level for the live mapping, to the target for a master", () async {
    final fix = _fix('v1_three.mkv');
    final res = await recogniseFixture(_rules, fix);
    final plans = (fix['plans']! as Map).cast<String, Object?>();
    var e = (plans['mono8_fill']! as Map).cast<String, Object?>();
    var plan = planFromArgs(res, _rules, (e['args']! as Map).cast<String, Object?>());
    expect(plan.live!.gains, isFalse);
    expect(plan.live!.lavfiComplex, isNot(contains('volume=')));
    applyLoudnessLog(plan, _rules, e['loudness_log']! as String);
    final v = plan.versions;
    expect(plan.loudness.measured, isTrue);
    expect(plan.loudness.filmLufs, v[0].loudness!.lufs);
    expect(v[0].loudness!.gainToFilm, 0.0);
    expect((v[1].loudness!.gainToFilm! - 6.0).abs(), lessThanOrEqualTo(0.5)); // the dub is mixed 6 dB under
    expect((v[1].loudness!.gainToTarget! - (-23.0 - v[1].loudness!.lufs!)).abs(), lessThanOrEqualTo(0.05));
    expect((v[1].gainDb, v[1].gainApplied), (v[1].loudness!.gainToFilm, false));
    expect(v[3].loudness!.lufs, v[0].loudness!.lufs); // the original again, filled
    expect(plan.live!.gains, isTrue);
    expect(plan.live!.lavfiComplex, contains('volume=${graphNumber(v[1].loudness!.gainToFilm)}dB'));
    e = (plans['pairs_fill_master']! as Map).cast<String, Object?>();
    plan = planFromArgs(res, _rules, (e['args']! as Map).cast<String, Object?>());
    applyLoudnessLog(plan, _rules, e['loudness_log']! as String);
    expect((plan.versions[1].gainApplied, plan.versions[1].gainDb), (true, plan.versions[1].loudness!.gainToTarget));
  });

  test('graph numbers and rounding as Python writes them', () {
    expect([graphNumber(2), graphNumber(0.0126), graphNumber(-3.5), graphNumber(0.0), graphNumber(100), graphNumber(null)],
        ['2', '0.0126', '-3.5', '0', '100', '0']);
    expect(graphNumber(0.70794578), '0.7079');
    expect([round1(2.3000000000000007), round1(0.25), round1(0.75), round1(-1.25), round1(6.04)], [2.3, 0.2, 0.8, -1.2, 6.0]);
  });

  group('a master of rules 1.2 (prepare_film -Layout mono8)', () {
    late MasterTracks m;
    setUpAll(() {
      final fix = _fix('master_v1_three_mono8');
      m = MasterTracks.fromJson(fix['tracks_json']! as Map<String, Object?>, path: 'v1_three_mono8.tracks.json');
    });
    test('its layout, versions and gains', () {
      expect((m.layout, m.usbLayout, m.channels), ('mono8', 'mono8', 8));
      expect([for (final v in m.versions) (v.n, v.slot, v.usbChannel, v.auracast)],
          [(1, 'INT', 1, true), (2, 'EL', 2, true), (3, 'AD', 3, true), (4, 'KIDS', 4, true)]);
      expect(m.slots.length, 4);
      expect(m.versions.every((v) => v.gainApplied && v.loudness?.lufs != null), isTrue);
      expect(m.versions[3].sameAs, 1);
      expect(m.versions[3].priority, 'filled');
      expect(m.filmLufs, isNotNull);
    });
    test('an older tracks.json: pairs for 8 channels, mono4 for 4', () {
      final old = MasterTracks.fromJson(const {'schema': filmTracksSchema, 'channels': 8, 'slots': []}, path: 'x.tracks.json');
      expect(old.layout, 'pairs');
      expect(old.versions, isEmpty);
      expect(old.live, isNull);
      expect(MasterTracks.fromJson(const {'schema': filmTracksSchema, 'channels': 4}, path: 'y').layout, 'mono4');
    });
  });
}
