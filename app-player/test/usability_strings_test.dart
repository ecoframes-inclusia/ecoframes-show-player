// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.47.0 (P13): the usability round's words: every member in Greek, Greek capitals without accents (l10n_test
/// checks the folder), and the language names in the operator's language (our item 16).
library;

import 'dart:io';

import 'package:ecoframes_show_player/src/l10n/language_names.dart';
import 'package:ecoframes_show_player/src/l10n/usability_strings.dart';
import 'package:ecoframes_show_player/src/l10n/usability_strings_el.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

Set<String> _members(String source, String className) {
  final start = source.indexOf('class $className ');
  final body = source.substring(start);
  final end = body.indexOf('\n}\n');
  final re = RegExp(r'^  (?! |static|final|const|//|@)[A-Za-z_<>?,() ]+?\s(?:get\s+)?([a-zA-Z]\w*)\s*(?:\(|=>|\{)', multiLine: true);
  return {for (final m in re.allMatches(body.substring(0, end))) m[1]!};
}

void main() {
  test('every member of UsText has its Greek', () {
    final en = _members(File('lib/src/l10n/usability_strings.dart').readAsStringSync(), 'UsText');
    final el = _members(File('lib/src/l10n/usability_strings_el.dart').readAsStringSync(), 'UsTextEl');
    expect(en.length, greaterThan(60), reason: 'the scan finds the members');
    expect(en.difference(el), isEmpty, reason: 'members without Greek');
  });

  test("the languages in the operator's language, with the kind; the audience's name for a language not known", () {
    const en = UsText(), el = UsTextEl();
    expect(en.versionLabel('ell', VersionKind.audioDescription, 'Ελληνικά - ακουστική περιγραφή'), 'Greek audio description');
    expect(el.versionLabel('ell', VersionKind.audioDescription, 'Ελληνικά - ακουστική περιγραφή'), 'Ελληνικά, ακουστική περιγραφή');
    expect(en.versionLabel('jpn', VersionKind.unknown, '日本語'), 'Japanese');
    expect(el.versionLabel('jpn', VersionKind.unknown, '日本語'), 'Ιαπωνικά');
    expect(en.versionLabel('gre', VersionKind.unknown, 'Cinema EL'), 'Greek', reason: 'ISO 639-2/B read too');
    expect(en.versionLabel('', VersionKind.unknown, 'Cinema KIDS'), 'Cinema KIDS');
    expect(en.versionLabel('xyz', VersionKind.kids, 'Kids'), 'Kids');
    // our list (item 16) is in the table, in both languages
    for (final c in ['ell', 'eng', 'fra', 'ita', 'jpn', 'ara', 'zho', 'hin', 'spa', 'por', 'rus', 'deu', 'tur', 'kor']) {
      expect(languageName(c, el: false), isNotNull, reason: c);
      expect(languageName(c, el: true), matches(RegExp('[α-ωΑ-Ωά-ώ]')), reason: c);
    }
  });
}
