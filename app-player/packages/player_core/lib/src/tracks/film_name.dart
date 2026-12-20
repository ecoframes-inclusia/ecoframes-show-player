// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// A film's file name as its title and year (0.39.0, P12f; rules 1.7 `film_names`, tracks.py `film_name()`, ported
/// one to one): release names ("The.Forest.2019.1080p.BluRay.x264-GRP"), Title_Year ("Το_Δάσος_2026"), ISDCF names
/// ("TheForest_FTR_F_EN-XX_51_2K_..."), and plain titles kept as they are. The rules' `about` gives the steps.
library;

import 'track_rules.dart';

/// What a file name says: its title, its year (null: none), how it was read (`isdcf`, `release name`,
/// `title_year`, `plain`), and the words left out.
class FilmName {
  const FilmName({required this.title, this.year, required this.how, this.dropped = const []});

  final String title;
  final int? year;
  final String how;
  final List<String> dropped;

  Map<String, Object?> toJson() => {'title': title, 'year': year, 'how': how, 'dropped': dropped};
}

/// Python's str.strip(chars): [chars] taken off both ends.
String _strip(String s, String chars) {
  var a = 0, b = s.length;
  while (a < b && chars.contains(s[a])) {
    a++;
  }
  while (b > a && chars.contains(s[b - 1])) {
    b--;
  }
  return s.substring(a, b);
}

/// Python's str.isupper(): a cased letter at least, and none in lower case.
bool _isUpper(String s) {
  var cased = false;
  for (final r in s.runes) {
    final c = String.fromCharCode(r);
    final up = c.toUpperCase(), lo = c.toLowerCase();
    if (up == lo) continue;
    cased = true;
    if (c != up) return false;
  }
  return cased;
}

/// tracks.py `film_name(name, rules)`: [name] (a path or a file name) read by [rules]' `film_names` (rules 1.7;
/// without them every name is a plain title, as tracks.py before 1.7).
FilmName filmNameOf(String name, TrackRules? rules) {
  final fn = rules?.r['film_names'] is Map ? (rules!.r['film_names']! as Map).cast<String, Object?>() : const <String, Object?>{};
  List<String> list(Object? v) => [for (final x in (v is List ? v : const [])) '$x'];
  final base = name.split(RegExp(r'[\\/]')).last;
  final stem = base.replaceFirst(RegExp(r'\.[A-Za-z0-9]{2,4}$'), '');
  final parts = stem.split('_');
  final types = [for (final x in list(fn['isdcf_content_types'])) x.toUpperCase()];
  final heads = [for (final x in types) x.split('-')[0]];
  if (parts.length >= 4 && parts[0].isNotEmpty && heads.contains(parts[1].toUpperCase().split('-')[0])) {
    final title = parts[0].replaceAllMapped(RegExp(r'(?<=[a-z0-9])(?=[A-Z])'), (_) => ' ').trim();
    return FilmName(title: title, how: 'isdcf', dropped: parts.sublist(1));
  }
  var t = stem;
  for (final rx in list(fn['strip_patterns'])) {
    t = t.replaceAll(RegExp(rx), ' ');
  }
  t = t.replaceAll('_', ' ');
  t = t.replaceAllMapped(RegExp(r'(?<=\S)\.(?=\S)'), (_) => ' ');
  final words = t.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  final drop = <String>{};
  final caps = {for (final w in list(fn['capitals_only_tokens'])) w.toLowerCase()};
  final capCats = list(fn['capitals_only_categories']);
  final dt = fn['drop_tokens'];
  if (dt is Map) {
    for (final e in dt.entries) {
      final ws = [for (final w in list(e.value)) w.toLowerCase()];
      drop.addAll(ws);
      if (capCats.contains(e.key)) caps.addAll(ws);
    }
  }
  final yrx = RegExp(fn['year_pattern'] is String ? fn['year_pattern']! as String : r'^\(?(19[0-9]{2}|20[0-9]{2})\)?$');
  final titleWords = <String>[];
  int? year;
  int? cut;
  for (var k = 0; k < words.length; k++) {
    final w = words[k];
    final bare = _strip(w, '()[]').toLowerCase();
    final m = yrx.firstMatch(w);
    if (m != null && k > 0) {
      year = int.parse(m.group(1)!);
      cut = k;
      break;
    }
    final head = bare.contains('-') && !drop.contains(bare) ? bare.split('-')[0] : bare;
    final tok = drop.contains(bare) ? bare : head;
    final upper = tok == head ? _isUpper(_strip(w, '()[]').split('-')[0]) : _isUpper(_strip(w, '()[]'));
    if (k > 0 && drop.contains(tok) && (!caps.contains(tok) || upper)) {
      cut = k;
      break;
    }
    titleWords.add(w);
  }
  var title = _strip(titleWords.join(' '), ' -([');
  title = title.replaceAll(RegExp(r'\s+'), ' ');
  if (title.isEmpty) {
    title = _strip(words.join(' '), ' -([');
    if (title.isEmpty) title = stem;
    cut = null;
  }
  final how = cut == null ? 'plain' : (year != null && cut == words.length - 1 && stem.contains('_') ? 'title_year' : 'release name');
  return FilmName(title: title, year: year, how: how, dropped: cut == null ? const [] : words.sublist(cut));
}
