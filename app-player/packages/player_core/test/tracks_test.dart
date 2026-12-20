// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The recogniser's Dart port (P11l, the design notes of the player "Film sound and subtitles") against
/// tools/media/tracks.py: the rules (language codes, keywords, generic titles, sidecar names,
/// subtitle text) case for case as media's test_tracks.py, and media's eight small tag films
/// (test/fixtures/tracks, made by app-player/tools/make_track_fixtures.py) giving tracks.py's answer.
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'tracks_support.dart';

void main() {
  final rules = repoRules();

  group('rules (test_tracks.py section 1)', () {
    const codes = {
      'ell': 'ell', 'gre': 'ell', 'el': 'ell', 'el-GR': 'ell', 'EL_gr': 'ell', 'ger': 'deu', 'deu': 'deu', //
      'de-CH': 'deu', 'fre': 'fra', 'fr-CA': 'fra', 'eng': 'eng', 'en-US': 'eng', 'dut': 'nld', 'chi': 'zho',
      'zh-Hans': 'zho', 'cze': 'ces', 'rum': 'ron', 'und': null, 'zxx': null, 'mul': null, '': null, 'qaa': null,
    };
    for (final e in codes.entries) {
      test('language ${e.key} = ${e.value}', () => expect(rules.language(e.key).$1, e.value));
    }
    test('language null', () => expect(rules.language(null).$1, isNull));
    test('the reason names the code kind', () {
      expect(rules.language('gre').$2, contains('ISO 639-2/B'));
      expect(rules.language('el-GR').$2, contains('BCP 47'));
    });

    const titles = {
      'Original version (English)': 'original', 'Ελληνικά - μεταγλώττιση': 'dub', 'ΕΛΛΗΝΙΚΑ - ΜΕΤΑΓΛΩΤΤΙΣΗ': 'dub', //
      'Ακουστική περιγραφή / Audio description': 'ad', 'ακουστικη περιγραφη': 'ad', 'AD': 'ad', 'Audiodeskription': 'ad',
      'Audiodescription': 'ad', 'Παιδικό / Kids': 'kids', 'ΠΑΙΔΙΚΗ ΕΚΔΟΧΗ': 'kids', 'Kinderfassung': 'kids',
      'Hard of hearing - clear dialogue': 'hoh', 'Βαρήκοοι': 'hoh', 'Malentendants': 'hoh',
      'Εύληπτη εκδοχή / Easy to understand': 'easy', 'ΕΥΛΗΠΤΗ': 'easy', 'Leichte Sprache': 'easy', 'Commentary': 'commentary',
      "Director's commentary": 'commentary', 'Σχολιασμός': 'commentary',
    };
    for (final e in titles.entries) {
      test('title "${e.key}" = ${e.value}', () => expect([for (final h in rules.rolesIn(e.key, rules.kwAudio)) h.$1], contains(e.value)));
    }
    for (final t in ['uneasy listening', 'Ladder', 'Headphones', 'Stereo']) {
      test('no false hit in "$t"', () => expect(rules.rolesIn(t, rules.kwAudio), isEmpty));
    }
    const generic = {'Track 3': true, 'Stereo': true, 'Surround 5.1': true, 'SoundHandler': true, 'AAC 2.0 192 kbps': true, 'Greek dub': false, 'Παιδικό': false};
    for (final e in generic.entries) {
      test('generic "${e.key}" = ${e.value}', () => expect(rules.isGeneric(e.key), e.value));
    }
    test('title languages', () {
      expect(rules.titleLanguages('Original version (English)'), ['eng']);
      expect(rules.titleLanguages('Ελληνικά - μεταγλώττιση'), ['ell']);
      expect(rules.titleLanguages('Version française'), ['fra']);
    });
    test('fold: accents, tonos, final sigma, sharp s', () {
      expect(fold('ΠΑΙΔΙΚΌ Ελληνικός'), 'παιδικο ελληνικοσ');
      expect(fold('Hörfilm Straße'), 'horfilm strasse');
      expect(fold('Version française'), 'version francaise');
    });
    const sidecars = {
      'film.ell.srt': ('ell', null), 'film.ell.sdh.srt': ('ell', 'sdh'), 'film.eng.forced.srt': ('eng', 'forced'), //
      'film.gre.hi.srt': ('ell', 'sdh'), 'film.el-GR.srt': ('ell', null), 'Title_2026.ger.srt': ('deu', null),
      'film.srt': (null, null), 'film.ell.cc.srt': ('ell', 'sdh'),
    };
    for (final e in sidecars.entries) {
      test('sidecar ${e.key}', () {
        final got = sidecarNameInfo(e.key, rules);
        expect((got.$1, got.$2), e.value);
      });
    }
    test('cues and text', () {
      const srt = '1\n00:00:01,000 --> 00:00:02,500\nΚαλησπέρα σας.\n\n2\n00:00:03,000 --> 00:00:03,400\nΑυτοί είναι\nελληνικοί\nυπότιτλοι.\n';
      var cues = parseCues(srt);
      expect(cues.length, 2);
      expect(cues[0].$1, 1.0);
      expect(cues[1].$3.last, 'υπότιτλοι.');
      final q = subtitleQuality(cues);
      expect(q['over_2_lines'], 1);
      expect(q['under_1s'], 1);
      expect(textLanguage(cues, rules).$1, 'ell');
      const vtt = 'WEBVTT\n\n00:01.000 --> 00:02.000\n<v Bob>Hello there, how are you, what is this?\n\n'
          '00:03.000 --> 00:04.000\nThe end of the day, and you are here.\n';
      cues = parseCues(vtt);
      expect(cues.length, 2);
      expect(textLanguage(cues, rules).$1, 'eng');
    });
    test('SDH from the text needs enough cues', () {
      final sdh = [for (var i = 0; i < 30; i++) (i.toDouble(), i + 1.0, [i % 3 == 0 ? '[ΜΟΥΣΙΚΗ]' : 'ΓΙΑΝΝΗΣ: Γεια.'])];
      final full = [for (var i = 0; i < 30; i++) (i.toDouble(), i + 1.0, ['Γεια σου.'])];
      expect(textKind(sdh, rules).$1, 'sdh');
      expect(textKind(full, rules).$1, 'full');
      expect(textKind(sdh.sublist(0, 5), rules).$1, isNull);
    });
    test('Windows Greek subtitle files are read as such', () {
      final (text, ok) = decodeSubtitleBytes([0xC1, 0xE8, 0xDE, 0xED, 0xE1]); // Αθήνα
      expect(ok, isFalse);
      expect(text, 'Αθήνα');
    });
    test('round2 as Python round(x, 2)', () {
      expect(round2(1 - 0.05 * 0.1), 0.99); // 0.995 is 0.99499... as a double
      expect(round2(0.125), 0.12);
      expect(round2(0.375), 0.38);
      expect(round2(0.8), 0.8);
    });
  });

  group("media's films: tracks.py's answer (the rules they were made with)", () {
    final dir = Directory('test/fixtures/tracks');
    final fixRules = TrackRules.load('test/fixtures/tracks/rules.json');
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) =>
            f.path.endsWith('.json') &&
            !baseName(f.path).startsWith('master_') &&
            !baseName(f.path).startsWith('remux_') &&
            baseName(f.path) != 'rules.json')
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    test('the fixtures are there', () => expect(files.length, greaterThanOrEqualTo(14)));
    for (final f in files) {
      final fix = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
      final name = fix['film']! as String;
      test(name, () async {
        final res = await recogniseFixture(fixRules, fix);
        expect(compareRecognition(res.toJson(), fix['expected']! as Map<String, Object?>, name: name), isEmpty);
        // Every plan variant (tracks.py make_plan), its filter graphs and, where ffmpeg measured it, the
        // loudness read from ffmpeg's log; the check report in every language (check_film.py), line for
        // line.
        final plans = (fix['plans']! as Map).cast<String, Object?>();
        expect(plans.length, greaterThanOrEqualTo(6));
        for (final e in plans.entries) {
          final v = (e.value! as Map).cast<String, Object?>();
          final plan = planFromArgs(res, fixRules, (v['args']! as Map).cast<String, Object?>());
          final g = (v['graphs']! as Map).cast<String, Object?>();
          final why = '$name ${e.key}';
          expect(plan.live?.lavfiComplex, g['live'], reason: '$why live');
          expect(buildGraph(plan, fixRules), g['master'], reason: '$why master');
          expect(buildGraph(plan, fixRules, target: 'measure'), g['measure'], reason: '$why measure');
          final log = v['loudness_log'] as String?;
          if (log != null) {
            applyLoudnessLog(plan, fixRules, log);
            expect(plan.live?.lavfiComplex, g['live_measured'], reason: '$why live measured');
            expect(buildGraph(plan, fixRules), g['master_measured'], reason: '$why master measured');
          }
          expect(comparePlan(plan, (v['plan']! as Map).cast<String, Object?>()), isEmpty, reason: why);
        }
        final reports = (fix['reports']! as Map).cast<String, Object?>();
        for (final lang in ReportLang.values) {
          for (final k in [lang.name, '${lang.name}_loudness']) {
            final py = reports[k] as Map<String, Object?>?;
            if (py == null) continue;
            final sz = fix['sizes'] as Map<String, Object?>?;
            final r = checkFilmReport(res, fixRules,
                lang: lang, loudnessLog: py['loudness_log'] as String?, sizes: sz == null ? null : FileSizes.fromJson(sz));
            expect(r.lines, py['lines'], reason: '$name $k');
            expect(r.ready, py['exit'] == 0);
          }
        }
      });
    }
    test('the comparison sees a difference', () async {
      final fix = jsonDecode(File('test/fixtures/tracks/f1_full.mkv.json').readAsStringSync()) as Map<String, Object?>;
      final res = await recogniseFixture(fixRules, fix);
      final py = jsonDecode(jsonEncode(fix['expected'])) as Map<String, Object?>;
      ((py['audio']! as List)[3] as Map)['status'] = 'likely';
      expect(compareRecognition(res.toJson(), py), hasLength(1));
      final pl = jsonDecode(jsonEncode(((fix['plans']! as Map)['4']! as Map)['plan'])) as Map<String, Object?>;
      ((pl['versions']! as List)[2] as Map)['compress'] = false;
      expect(comparePlan(makePlan(res, fixRules, channels: 4), pl), hasLength(1));
    });
  });
}
