// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// P12f (0.39.0): rules 1.7 film_names in Dart, tracks.py film_name() one to one: every case of media's
// test_film_meta.py (FILM_NAMES) and more, as tracks.py of media/film-meta answered them
// (test/fixtures/film_meta/film_names_1_7.json, with the rules it ran with: rules_1_7.json); without the rules only
// a year ends a title.
import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  final rules = TrackRules.load('test/fixtures/film_meta/rules_1_7.json');
  final fix = jsonDecode(File('test/fixtures/film_meta/film_names_1_7.json').readAsStringSync()) as Map<String, Object?>;

  test('the rules are the fixture\'s', () {
    expect(jsonEncode(rules.r['film_names']), jsonEncode(fix['film_names']));
  });

  for (final c in (fix['cases']! as List).cast<Map<String, Object?>>()) {
    test('${c['name']}', () {
      final r = filmNameOf(c['name']! as String, rules);
      expect(r.toJson(), {'title': c['title'], 'year': c['year'], 'how': c['how'], 'dropped': c['dropped']});
    });
  }

  test('without film_names (rules before 1.7): only a year ends a title; no drop words', () {
    final old = TrackRules.load('test/fixtures/tracks/rules.json');
    expect(filmNameOf(r'D:\films\The.Forest.2019.1080p.mkv', old).toJson(),
        {'title': 'The Forest', 'year': 2019, 'how': 'release name', 'dropped': ['2019', '1080p']});
    expect(filmNameOf('The.Forest.1080p.mkv', old).title, 'The Forest 1080p');
  });
}
