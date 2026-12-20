// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// Rules 1.9 parity (media/subtitle-language): the Dart port of tracks.py's subtitle text
// gives tools/media/lang_vectors.json's answers field for field: parse_cues, text_language_detail,
// text_kind_detail and decode_subtitle_bytes; NFC against Python's (fixtures/nfc_samples.json).
// 0.51.0 (P17): rules 1.10 and 1.11 too (the 1.10 text cases, siblings, rules_1_11: layout titles, sidecar names,
// FINAL first, speakers, events, caption sessions, film gain), as test_tracks.py test_parity_vectors.
import 'dart:convert';
import 'dart:io';

import 'package:player_core/src/kit/lang_codes.dart' show langNoSpeech;
import 'package:player_core/src/tracks/lang_text.dart';
import 'package:player_core/src/tracks/owner_files.dart';
import 'package:player_core/src/tracks/recogniser.dart';
import 'package:player_core/src/tracks/track_names.dart';
import 'package:player_core/src/tracks/track_plan.dart';
import 'package:player_core/src/tracks/track_rules.dart';
import 'package:test/test.dart';

import 'tracks_support.dart';

/// slotMeaning as tracks.py's list [role, language, why].
List<Object?> slotMeaningList(String slot, TrackRules rules) {
  final (role, lang, why) = slotMeaning(slot, rules);
  return [role, lang, why];
}

Object? _norm(Object? v) {
  if (v is Map) return {for (final e in (v.entries.toList()..sort((a, b) => '${a.key}'.compareTo('${b.key}')))) '${e.key}': _norm(e.value)};
  if (v is List) return [for (final x in v) _norm(x)];
  if (v is num) return v.toDouble();
  return v;
}

void main() {
  final rules = repoRules();
  final vectors = jsonDecode(File('${repoRoot()}/tools/media/lang_vectors.json').readAsStringSync()) as Map<String, Object?>;

  test('the profiles are the ones the vectors were made with', () {
    final f = File('${repoRoot()}/tools/media/lang_profiles.json');
    expect(rules.profiles, isNotNull);
    expect(hasRules19(rules), isTrue);
    expect(f.existsSync(), isTrue);
    expect(vectors['rules_version'], rules.version);
  });

  test('NFC as Python', () {
    final j = jsonDecode(File('test/fixtures/nfc_samples.json').readAsStringSync()) as Map<String, Object?>;
    final bad = <String>[];
    for (final s in (j['samples']! as List).cast<List<Object?>>()) {
      final got = nfc(s[0] as String);
      if (got != s[1]) bad.add('${(s[0] as String).runes.map((r) => r.toRadixString(16)).join(' ')} -> $got, not ${s[1]}');
    }
    expect(bad, isEmpty, reason: bad.take(10).join('\n'));
  });

  group('text cases', () {
    for (final c in (vectors['cases']! as List).cast<Map<String, Object?>>()) {
      test(c['name'], () {
        final text = c['text']! as String;
        final cues = parseCuesText(text);
        final raw = parseCuesText(text, keepTags: true);
        final lang = textLanguageDetail(cues, rules);
        expect(jsonEncode(_norm(lang)), jsonEncode(_norm(c['language'])), reason: 'language');
        final kind = textKindDetail(cues, rules, duration: (c['duration'] as num?)?.toDouble(), rawCues: raw);
        expect(jsonEncode(_norm(kind)), jsonEncode(_norm(c['kind'])), reason: 'kind');
      });
    }
  });

  group('encodings', () {
    for (final e in (vectors['encodings']! as List).cast<Map<String, Object?>>()) {
      test(e['name'], () {
        final (text, enc) = decodeSubtitleBytesText(base64.decode(e['bytes']! as String), rules);
        expect(enc, e['encoding']);
        expect(text, e['text']);
      });
    }
  });

  // 0.51.0 (P17): rules 1.10 (forced and AD subtitles from the other tracks) and 1.11 (our import), as
  // tools/media/test_tracks.py test_parity_vectors checks them.
  group('1.10 siblings', () {
    for (final c in (vectors['siblings']! as List).cast<Map<String, Object?>>()) {
      test(c['name'], () {
        final got = siblingKindDetail(parseCuesText(c['text']! as String),
            [for (final x in (c['siblings']! as List).cast<String>()) parseCuesText(x)], rules);
        expect(jsonEncode(_norm(got)), jsonEncode(_norm(c['kind'])));
      });
    }
  });

  final r111 = (vectors['rules_1_11'] as Map?)?.cast<String, Object?>() ?? const {};
  List<Map<String, Object?>> cases(Object? v) => [for (final x in (v as List? ?? const [])) (x as Map).cast<String, Object?>()];

  group('1.11 layout titles', () {
    for (final c in cases(r111['layout_titles'])) {
      test(c['title'], () {
        final m = layoutTitleMap(c['title']! as String, (c['channels']! as num).toInt(), rules);
        expect(jsonEncode(_norm(m == null ? null : [for (final (slot, chs) in m) [slot, chs]])), jsonEncode(_norm(c['map'])));
        expect(jsonEncode([for (final (slot, _) in m ?? const <(String, List<int>)>[]) [...slotMeaningList(slot, rules)]]), jsonEncode(c['slots']));
      });
    }
  });

  group('1.11 sidecar names', () {
    for (final c in cases(r111['sidecar_names'])) {
      test(c['name'], () {
        final name = c['name']! as String, base = c['base']! as String;
        final (lang, kind, _, _, _) = sidecarNameInfo19(name, rules);
        expect((lang, kind, sidecarAlternative(name, base, rules)), (c['language'], c['kind'], c['alternative']));
        expect(isCopyName(name.substring(base.length), rules), c['copy']);
      });
    }
  });

  final ff = (r111['final_first'] as Map?)?.cast<String, Object?>() ?? const {};
  group('1.11 FINAL first', () {
    for (final c in cases(ff['bases'])) {
      test('base of ${c['name']}', () {
        expect(sidecarBase(c['name']! as String, (c['bases']! as List).cast<String>(), rules), c['base']);
      });
    }
    for (final c in cases(ff['prefer'])) {
      test(c['name'], () {
        final got = preferSidecars(cases(c['items']));
        expect(jsonEncode([for (final (k, w) in got) [k, w]]), jsonEncode(c['keep']));
      });
    }
    for (final c in cases(ff['masters'])) {
      test('masters ${c['names']}', () {
        expect(jsonEncode(_norm(ownerMasters((c['names']! as List).cast<String>(), rules))), jsonEncode(_norm(c['masters'])));
      });
    }
  });

  test('1.11 speakers from the transcript', () {
    for (final c in cases(r111['speakers'])) {
      final cues = <LangCue>[for (final x in (c['cues']! as List).cast<List<Object?>>()) ((x[0]! as num).toDouble(), (x[1]! as num).toDouble(), const <String>[])];
      expect(cueSpeakersFromWords(cues, cases(c['words']), rules), c['speakers']);
    }
  });

  test('1.11 sound events against the SDH', () {
    for (final c in cases(r111['events'])) {
      final (added, n, covered) = eventsForSdh(parseCuesText(c['sdh']! as String, keepTags: true), cases(c['events']), rules);
      expect(jsonEncode([[for (final (a, b, l) in added) [a, b, l]], n, covered]), jsonEncode([c['added'], c['labels'], c['covered']]));
    }
  });

  test('1.11 caption sessions', () {
    for (final c in cases(r111['caption_sessions'])) {
      expect(jsonEncode(_norm(planCaptionSessions(cases(c['subtitles'])))), jsonEncode(_norm(c['sessions'])));
    }
  });

  test('1.11 film gain', () {
    for (final c in cases(r111['film_gain'])) {
      final (g, short, _) = filmGain((c['film_lufs'] as num?)?.toDouble(), [for (final p in (c['peaks']! as List)) (p as num?)?.toDouble()], rules);
      expect((g, short), ((c['gain_db'] as num?)?.toDouble(), (c['short_db'] as num?)?.toDouble()), reason: '$c');
    }
  });

  // 0.52.1 (P19): rules 1.12, cues in another language than the file's (test_tracks.py test_parity_vectors).
  group('1.12 foreign cues', () {
    final fc = {for (final c in cases((vectors['rules_1_12'] as Map?)?['foreign_cues'])) c['name']! as String: c};
    test('the rules have it, in integers', () {
      expect(hasRules112(rules), isTrue);
      final r = (rules.r['text_languages']! as Map)['foreign_cues']! as Map;
      expect((r['max_pct'], r['min_cues']), (10, 5));
      expect(fc, hasLength(9));
    });
    for (final c in fc.values) {
      test(c['name'], () {
        final got = foreignCues(parseCuesText(c['text']! as String), c['language'] as String?, rules);
        expect(jsonEncode(_norm(got)), jsonEncode(_norm(c['result'])));
      });
    }
    test('what the cases are for', () {
      Map<String, Object?>? res(String n) => (fc[n]!['result'] as Map?)?.cast<String, Object?>();
      expect(res('ell with half deu')!['flag'], isTrue);
      expect(res('eng with greek lines')!['flag'], isTrue);
      expect({for (final x in res('ell with half deu')!['other']! as List) (x as List)[1]}, {'deu'});
      for (final n in ['ell, names and short lines', 'ell, eng song lines', 'ell, four eng title cards', 'deu, all deu']) {
        expect(res(n)!['flag'], isFalse, reason: n);
      }
      expect(res('a language the rules cannot read'), isNull);
    });
  });

  // 0.54.0 (P24): rules 1.13 (media/names-1108), a mixed AD stem named by its role's words, M&E role words in every pack
  // (test_tracks.py test_parity_vectors).
  group('1.13 names', () {
    final r113 = (vectors['rules_1_13'] as Map?)?.cast<String, Object?>() ?? const {};
    test('program_info with mixed', () {
      final cs = cases(r113['program_info']);
      expect(cs, hasLength(12));
      for (final c in cs) {
        final l = languageNaming(c['language'] as String?, c['variant'] as String?, rules);
        final (pi, how, words) =
            programInfoOf(c['role']! as String, l, c['title'] as String?, c['festival']! as String, rules, mixed: c['mixed'] == true);
        expect([pi, how, words], c['result'], reason: '$c');
      }
    });
    test('festival_info', () {
      final cs = cases(r113['festival_info']);
      expect(cs, hasLength(9));
      for (final c in cs) {
        final l = languageNaming(c['language'] as String?, c['variant'] as String?, rules);
        expect(festivalInfo(c['role']! as String, l, c['festival']! as String, rules), c['result'], reason: '$c');
      }
    });
    test('no_speech_language: the zxx the player writes', () {
      expect(r113['no_speech_language'], langNoSpeech);
      expect(rules.naming['no_speech_language'], langNoSpeech);
    });
  });

  // 0.55.0: rules 1.15 (media/easy-rules, Describa's Easy Greek «Εύκολη Γλώσσα»): the easy subtitle kinds and the role
  // easy_ad (build_lang_profiles.py rules_1_15_cases)
  final r115 = (vectors['rules_1_15'] as Map?)?.cast<String, Object?>() ?? const {};
  group('1.15 easy', skip: r115.isEmpty ? "lang_vectors.json has no rules_1_15 (media/easy-rules not merged yet)" : null, () {
    test('sidecar names', () {
      final cs = cases(r115['sidecar_names']);
      expect(cs, hasLength(14));
      for (final c in cs) {
        final (lang, kind, _, _, _) = sidecarNameInfo19(c['name']! as String, rules);
        expect([lang, kind], [c['language'], c['kind']], reason: '$c');
      }
    });
    test('audio titles', () {
      final cs = cases(r115['audio_titles']);
      expect(cs, hasLength(10));
      for (final c in cs) {
        expect([for (final (r, _) in rules.rolesIn(c['title']! as String, rules.kwAudio)) r]..sort(), c['roles'], reason: '$c');
      }
    });
    test('subtitle titles', () {
      final cs = cases(r115['subtitle_titles']);
      expect(cs, hasLength(8));
      for (final c in cs) {
        expect([for (final (k, _) in rules.rolesIn(c['title']! as String, rules.kwSubs)) k]..sort(), c['kinds'], reason: '$c');
      }
    });
    test('decide_role', () {
      final cs = cases(r115['decide']);
      expect(cs, hasLength(10));
      for (final c in cs) {
        final ev = [for (final e in (c['evidence']! as List).cast<List<Object?>>()) (e[0]! as String, (e[1]! as num).toDouble())];
        final t = decidedTrack(c['kind']! as String, ev, rules);
        final conflicts = t.conflicts.length;
        expect([t.role, t.confidence, conflicts], [c['role'], (c['confidence']! as num).toDouble(), c['conflicts']], reason: '$c');
      }
    });
    test('names', () {
      final cs = cases(r115['names']);
      expect(cs, hasLength(6));
      for (final c in cs) {
        expect(roledNameOf(c['role']! as String, c['language'] as String?, rules), c['name'], reason: '$c');
      }
    });
  });

  test('sidecar names: a language joined to a kind, regional variants', () {
    final (lang, kind, _, _, _) = sidecarNameInfo19(r'C:\f\Film.eng-sdh.srt', rules);
    expect((lang, kind), ('eng', 'sdh'));
    final (l2, k2, _, _, _) = sidecarNameInfo19(r'C:\f\Film.en_HI.srt', rules);
    expect((l2, k2), ('eng', 'sdh'));
    final v = sidecarNameVariants(r'C:\f\Film.pt-BR.srt', rules);
    expect(v.first.$1['variants'], {'por': 'pt-BR'});
  });
}
