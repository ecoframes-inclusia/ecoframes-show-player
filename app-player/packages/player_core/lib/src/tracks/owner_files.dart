// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// media's rules 1.11 "our import" (tools/media/tracks.py: owner_bases, sidecar_alternative, sidecar_base,
/// in_film_folder, prefer_sidecars, owner_masters, find_sidecars, ignored_copies, dub_sheet_words) in Dart, for the
/// Show Player 0.51.0 (P17): our films are used as his tools leave them. A film in `FINAL\<film>.master*.mkv`
/// (owner_folders.film_folders) finds its subtitles in FINAL\ first (also named `<film>_<year>.*`: title_year), then in
/// subtitles\ and script\ of the film's root (subtitles\ only when FINAL\ has none: final_replaces_folders), then the
/// dub's lines in dub\ (.dub.srt for the dubbed version, .dub.orig.srt the original dialogue); alternatives
/// ('.el.claude_code.srt'), copies ('OLD', '-1', a stray space), .vtt twins of an .srt and identical texts are left
/// out, with the reason; a file with a language code in its name beats one without (prefer_sidecars); routed layout
/// masters (.master_8ch, .master_4ch) are ignored next to a plain .master (owner_masters). Field for field as
/// tracks.py (tests: lang_text_parity_test.dart against tools/media/lang_vectors.json rules_1_11).
library;

import 'dart:convert';
import 'dart:io';

import 'lang_text.dart' show sidecarNameInfo19;
import 'track_rules.dart';

/// The rules' `owner_folders` (rules 1.11), empty for older rules.
Map<String, Object?> ownerFolders(TrackRules rules) =>
    rules.r['owner_folders'] is Map ? (rules.r['owner_folders']! as Map).cast<String, Object?>() : const {};

/// Whether the rules have 1.11's owner import (owner_folders).
bool hasOwnerFolders(TrackRules rules) => rules.r['owner_folders'] is Map;

List<String> _strs(Object? v) => [for (final x in (v is List ? v : const [])) '$x'];

final _sepRe = RegExp(r'[\\/]');

String _sep() => Platform.pathSeparator;

/// os.path.basename.
String pathBase(String p) => p.split(_sepRe).last;

/// os.path.dirname (the separator of the path kept).
String pathDir(String p) {
  final i = p.lastIndexOf(_sepRe);
  if (i < 0) return '';
  if (i == 0 || (i == 2 && p.length > 1 && p[1] == ':')) return p.substring(0, i + 1);
  return p.substring(0, i);
}

String _join(String a, String b) => a.isEmpty ? b : (a.endsWith('\\') || a.endsWith('/') ? '$a$b' : '$a${_sep()}$b');

/// os.path.abspath (without Python's normalisation of '..').
String _abs(String p) => File(p).absolute.path;

/// os.path.splitext: (root, extension with its dot); leading dots of the name are no extension.
(String, String) splitExt(String p) {
  final name = pathBase(p);
  final i = name.lastIndexOf('.');
  var lead = 0;
  while (lead < name.length && name[lead] == '.') {
    lead++;
  }
  if (i < lead) return (p, '');
  return (p.substring(0, p.length - (name.length - i)), name.substring(i));
}

bool _isDir(String p) => FileSystemEntity.isDirectorySync(p);

List<String> _listNames(String dir) {
  try {
    return [for (final e in Directory(dir).listSync(followLinks: false)) pathBase(e.path)]..sort();
  } on FileSystemException {
    return const [];
  }
}

/// tracks.py owner_bases: (root folder or null, [base names]) of a film (rules 1.11, owner_folders): a film in
/// `FINAL\<film>.master*.mkv` has its root one folder up and the base name without the master suffix; a film at its
/// folder's top with a subtitles\ beside it has that folder as its root.
(String?, List<String>) ownerBases(String film, TrackRules rules) {
  final of = ownerFolders(rules);
  final d = pathDir(_abs(film));
  final base = splitExt(pathBase(film)).$1;
  final bases = [
    base,
    for (final x in _strs(of['master_suffixes']))
      if (base.endsWith(x) && base.length > x.length) base.substring(0, base.length - x.length),
  ];
  String? root = _strs(of['film_folders']).contains(pathBase(d)) ? pathDir(d) : null;
  if (root == null && _strs(of['sidecar_folders']).any((f) => _isDir(_join(d, f)))) root = d;
  return (root, bases);
}

/// tracks.py sidecar_alternative (rules 1.11): the alternatives word in a sidecar's name ('.el.claude_code.srt',
/// '.el.ref.srt'), else null. [base] is the film's base name the file name starts with.
String? sidecarAlternative(String name, String base, TrackRules rules) {
  final alts = [for (final a in _strs(ownerFolders(rules)['alternatives'])) a.toLowerCase()];
  var middle = '';
  if (name.startsWith('$base.')) {
    final rest = name.substring(base.length + 1);
    final i = rest.lastIndexOf('.');
    middle = i < 0 ? rest : rest.substring(0, i);
  }
  for (final part in middle.split('.')) {
    if (alts.contains(part.trim().toLowerCase())) return part.trim();
  }
  return null;
}

final _reCache = <String, RegExp>{};

/// tracks.py sidecar_base (rules 1.11 follow-up of 2026-10-29): the base name a sidecar's file name starts with, or
/// null: `<base>.` as before, or `<base>_<year>.` (our voicer writes FINAL\Title_Year.ell.sdh.srt for
/// Title.master.mkv). The result keeps the year, so name.substring(base.length) is the rest (.ell.sdh.srt).
String? sidecarBase(String name, List<String> bases, TrackRules rules) {
  final yr = ownerFolders(rules)['title_year'];
  for (final b in bases) {
    if (name.startsWith('$b.')) return b;
    if (yr is String && yr.isNotEmpty) {
      final re = _reCache.putIfAbsent('$b\u0000$yr', () => RegExp('^${RegExp.escape(b)}(?:$yr)(?=\\.)'));
      final m = re.firstMatch(name);
      if (m != null) return m[0];
    }
  }
  return null;
}

/// tracks.py in_film_folder: the film sits in one of our film folders (FINAL\, Audio Description\ ...).
bool inFilmFolder(String film, TrackRules rules) => _strs(ownerFolders(rules)['film_folders']).contains(pathBase(pathDir(_abs(film))));

/// tracks.py's default owner_folders.copy_names: a copy (OLD, '-1' or a stray space in its name).
const defaultCopyNames = r'(?i)(^|[^a-z])old([^a-z]|$)| \.|-1\.';

/// Python's re.search with the pattern's leading (?i) as Dart's caseSensitive.
RegExp pyRegExp(String pattern) {
  return _reCache.putIfAbsent('re\u0000$pattern', () {
    var p = pattern;
    var cs = true;
    if (p.startsWith('(?i)')) {
      p = p.substring(4);
      cs = false;
    }
    return RegExp(p, caseSensitive: cs);
  });
}

/// Whether the rest of a sidecar's name after its base ([rest]) marks a copy (owner_folders.copy_names).
bool isCopyName(String rest, TrackRules rules) {
  final c = ownerFolders(rules)['copy_names'];
  return pyRegExp(c is String ? c : defaultCopyNames).hasMatch(rest);
}

/// One recognised subtitle file for [preferSidecars]: `folder` ('film' = the film's own folder, FINAL\; 'subtitles',
/// 'script', 'dub' ...), `final` (the film's folder is an owner film folder), `coded` (its name carries a language
/// code), `language` (T code from the name or the text; null: unknown), `kind`.
typedef SidecarItem = Map<String, Object?>;

/// tracks.py prefer_sidecars (rules 1.11 follow-up of 2026-10-29): which of a film's recognised subtitle files stay:
/// [(keep, why)] in the order of [items]. Per (language, kind): files in the film's owner folder (FINAL\) beat files
/// elsewhere; then a file with a language code in its name beats one without. dub\ files and files of an unknown
/// language are never dropped.
List<(bool, String?)> preferSidecars(List<SidecarItem> items) {
  final out = List<(bool, String?)>.filled(items.length, (true, null));
  final groups = <String, List<int>>{};
  for (var i = 0; i < items.length; i++) {
    final it = items[i];
    final lang = it['language'];
    if (it['folder'] != 'dub' && lang is String && lang.isNotEmpty) {
      groups.putIfAbsent('$lang\u0000${it['kind']}', () => []).add(i);
    }
  }
  for (final idx in groups.values) {
    var keep = idx;
    var why = <int, String>{};
    final fin = [for (final i in keep) if (items[i]['folder'] == 'film' && items[i]['final'] == true) i];
    if (fin.isNotEmpty && fin.length < keep.length) {
      why = {for (final i in keep) if (!fin.contains(i)) i: 'FINAL has the final one'};
      keep = fin;
    }
    final cod = [for (final i in keep) if (items[i]['coded'] == true) i];
    if (cod.isNotEmpty && cod.length < keep.length) {
      for (final i in keep) {
        if (!cod.contains(i)) why[i] = 'a file with a language code in its name wins (this one is older)';
      }
      keep = cod;
    }
    for (final i in idx) {
      if (!keep.contains(i)) out[i] = (false, why[i]);
    }
  }
  return out;
}

/// tracks.py owner_masters (rules 1.11 follow-up): the film files of an owner film folder (FINAL\) given as file
/// [names]: {'used': [...], 'ignored': [{'name', 'why'}]}. A routed layout file (`<film>.master_8ch.mkv`, .master_4ch:
/// layout_masters) is ignored when the folder has a plain `<film>.master.*` (the player does the routing); of a plain
/// master, master_ext_order (.mkv before .mp4) puts the preferred container first. Other files are none of its
/// business.
Map<String, Object?> ownerMasters(List<String> names, TrackRules rules) {
  final of = ownerFolders(rules);
  final lay = _strs(of['layout_masters']);
  final order = _strs(of['master_ext_order']);
  final vid = [...order, '.mov', '.m4v', '.avi'];
  final suf = [for (final x in _strs(of['master_suffixes'])) if (!lay.contains(x)) x];
  final plain = <String, List<String>>{}, layout = <String, List<String>>{};
  for (final n in [...names]..sort()) {
    final (stem, ext) = splitExt(n);
    if (!vid.contains(ext.toLowerCase())) continue;
    for (final x in lay) {
      if (stem.endsWith(x)) layout.putIfAbsent(stem.substring(0, stem.length - x.length), () => []).add(n);
    }
    for (final x in suf) {
      if (stem.endsWith(x)) plain.putIfAbsent(stem.substring(0, stem.length - x.length), () => []).add(n);
    }
  }
  int rank(String n) {
    final e = splitExt(n).$2.toLowerCase();
    return order.contains(e) ? order.indexOf(e) : 99;
  }

  final used = <String>[];
  final ignored = <Map<String, Object?>>[];
  for (final title in ({...plain.keys, ...layout.keys}.toList()..sort())) {
    final pl = [...?plain[title]]..sort((a, b) => rank(a) != rank(b) ? rank(a).compareTo(rank(b)) : a.compareTo(b));
    if (pl.isNotEmpty) {
      used.addAll(pl);
      ignored.addAll([
        for (final n in layout[title] ?? const <String>[]) {'name': n, 'why': 'a routed copy of ${pl[0]}: the player does the routing'},
      ]);
    } else {
      used.addAll(layout[title] ?? const <String>[]);
    }
  }
  return {'used': used, 'ignored': ignored};
}

/// The note tracks.py's recognise gives a film that owner_masters ignores (`<film> is a routed copy of ...`), else
/// null (the film is not in an owner film folder, or is used).
String? ownerMasterNote(String film, TrackRules rules) {
  if (!inFilmFolder(film, rules)) return null;
  final name = pathBase(film);
  final ignored = (ownerMasters(_listNames(pathDir(_abs(film))), rules)['ignored']! as List).cast<Map<String, Object?>>();
  final hit = ignored.where((x) => x['name'] == name).firstOrNull;
  return hit == null ? null : '$name is ${hit['why']}';
}

/// A subtitle file left out by [findOwnerSidecars] or [preferSidecars]: the file and why (tracks.py's
/// `skipped_sidecars`).
typedef SkippedSidecar = (String file, String why);

/// tracks.py find_sidecars of rules 1.11: the film's subtitle files: next to it (film.*.srt ...), and (owner_folders)
/// in the subtitles\ and script\ folders of the film's root (subtitles\ not when the film's own folder, FINAL\, has
/// subtitle files: final_replaces_folders), then dub\ (only .dub.srt and .dub.orig.srt); alternatives and copies left
/// out, an .srt before a .vtt of the same name, the same text once. [skipped] gets what was left out and why. The
/// order: the film's folder, subtitles\, script\, then dub\.
List<String> findOwnerSidecars(String film, TrackRules rules, {List<SkippedSidecar>? skipped}) {
  final of = ownerFolders(rules);
  final d = pathDir(_abs(film));
  final (root, bases) = ownerBases(film, rules);
  final exts = [for (final e in rules.strings(rules.subtitleKindsRules['sidecar_extensions'])) e];
  final extsL = [for (final e in exts) e.toLowerCase()];
  final here = _listNames(d);
  final own = inFilmFolder(film, rules) && here.any((n) => sidecarBase(n, bases, rules) != null && extsL.any(n.toLowerCase().endsWith));
  // Rules 1.11 follow-up: FINAL\ has the final subtitles: subtitles\ (voicer's working files) is not read
  final replaces = _strs(of['final_replaces_folders']);
  final folders = [for (final f in _strs(of['sidecar_folders'])) if (!(own && replaces.contains(f))) f];
  final dirs = [d, if (root != null) for (final f in folders) if (_isDir(_join(root, f))) _join(root, f)];
  final dub = of['dub_files'] is Map ? (of['dub_files']! as Map).cast<String, Object?>() : const <String, Object?>{};
  final pref = _strs(of['prefer_ext']);
  final dubFile = dub['dub'] as String? ?? '.dub.srt', origFile = dub['original'] as String? ?? '.dub.orig.srt';
  final found = <(String, String, int)>[];
  final all = [...dirs, if (root != null && dub.isNotEmpty) _join(root, dub['folder'] as String? ?? 'dub')];
  for (var rank = 0; rank < all.length; rank++) {
    final dd = all[rank];
    if (!_isDir(dd)) continue;
    final inDub = rank == dirs.length;
    for (final name in _listNames(dd)) {
      if (!exts.any(name.toLowerCase().endsWith)) continue;
      final base = sidecarBase(name, bases, rules);
      if (base == null) continue;
      final path = _join(dd, name);
      final rest = name.substring(base.length);
      if (inDub) {
        // dub\: only the final dub lines and the original dialogue (rules 1.11)
        if (rest != dubFile && rest != origFile) {
          skipped?.add((path, 'a working file of the dub (only .dub.srt and .dub.orig.srt are read)'));
          continue;
        }
        found.add((path, base, rank));
        continue;
      }
      final junk = isCopyName(rest, rules);
      final alt = sidecarAlternative(name, base, rules);
      if (alt != null || junk) {
        skipped?.add((path, alt != null ? "an alternative ('.$alt.'): the plain file is the film's" : 'a copy (OLD, -1 or a stray space in its name)'));
        continue;
      }
      found.add((path, base, rank));
    }
  }
  int prefRank(String p) {
    final e = splitExt(p).$2.toLowerCase();
    return pref.contains(e) ? pref.indexOf(e) : 99;
  }

  final sorted = [...found]..sort((a, b) {
      var c = a.$3.compareTo(b.$3);
      if (c != 0) return c;
      final ia = pref.contains(splitExt(a.$1).$2.toLowerCase()) ? 0 : 1, ib = pref.contains(splitExt(b.$1).$2.toLowerCase()) ? 0 : 1;
      c = ia.compareTo(ib);
      if (c != 0) return c;
      c = prefRank(a.$1).compareTo(prefRank(b.$1));
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
  final out = <String>[];
  final stems = <String, String>{}, seen = <String, String>{};
  for (final (path, _, _) in sorted) {
    final stem = splitExt(pathBase(path)).$1;
    final key = '${pathDir(path)}\u0000$stem';
    if (stems.containsKey(key)) {
      skipped?.add((path, 'the same subtitles as ${pathBase(stems[key]!)}'));
      continue;
    }
    final String h;
    try {
      final name = pathBase(path);
      final dot = name.indexOf('.');
      h = '${dot < 0 ? name : name.substring(dot + 1)}\u0000${base64.encode(File(path).readAsBytesSync())}';
    } on FileSystemException {
      continue;
    }
    final prev = seen[h];
    if (prev != null && pathDir(prev) != pathDir(path)) {
      // one text in two folders
      skipped?.add((path, 'the same text as $prev'));
      continue;
    }
    stems[key] = path;
    seen[h] = path;
    out.add(path);
  }
  return out;
}

/// What [ignoredCopies] needs of a recognised subtitle track: its file and kind (role).
typedef SubtitleFileKind = ({String? file, String role});

String _normcase(String p) => Platform.isWindows ? p.replaceAll('/', '\\').toLowerCase() : p;

/// tracks.py ignored_copies (rules 1.11): subtitle files of the film in the root's other folders (older copies the
/// import ignores: 'Audio Description3', 'New folder', 'dinner' ...) whose kind the film has no file of ([subs]):
/// [{file, kind}] for us to confirm (never used silently).
List<Map<String, Object?>> ignoredCopies(String film, List<SubtitleFileKind> subs, TrackRules rules) {
  final of = ownerFolders(rules);
  final (root, bases) = ownerBases(film, rules);
  if (root == null) return const [];
  final have = {for (final t in subs) if (const {'sdh', 'full', 'ad', 'easy', 'easy_ad'}.contains(t.role)) t.role};
  final used = {for (final t in subs) if (t.file != null && t.file!.isNotEmpty) _normcase(_abs(t.file!))};
  final dub = of['dub_files'] is Map ? (of['dub_files']! as Map)['folder'] as String? ?? 'dub' : 'dub';
  final skip = {..._strs(of['sidecar_folders']), dub, pathBase(pathDir(_abs(film)))};
  final out = <Map<String, Object?>>[];
  for (final dd in _listNames(root)) {
    final full = _join(root, dd);
    if (skip.contains(dd) || !_isDir(full)) continue;
    for (final name in _listNames(full)) {
      final base = bases.where(name.startsWith).firstOrNull;
      final lower = name.toLowerCase();
      if (base == null || base.isEmpty || !(lower.endsWith('.srt') || lower.endsWith('.vtt'))) continue;
      final kind = sidecarNameInfo19(name.replaceAll(' .', '.'), rules).$2 ?? 'full';
      if (!have.contains(kind) && !used.contains(_normcase(_abs(_join(full, name))))) out.add({'file': _join(full, name), 'kind': kind});
    }
  }
  return out;
}

/// Python's float() of a sheet's time 'h:m:s,ms' in seconds (tracks.py dub_sheet_words' secs).
double _secs(String? x) {
  final parts = (x == null || x.isEmpty ? '0:0:0' : x).replaceAll(',', '.').split(':');
  if (parts.length != 3) throw const FormatException('not h:m:s');
  return int.parse(parts[0].trim()) * 3600 + int.parse(parts[1].trim()) * 60 + double.parse(parts[2].trim());
}

/// The fields of one CSV line (RFC 4180 quotes), as Python's csv reader splits them.
List<List<String>> _csvRows(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final f = StringBuffer();
  var q = false, any = false;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (q) {
      if (c == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          f.write('"');
          i++;
        } else {
          q = false;
        }
      } else {
        f.write(c);
      }
    } else if (c == '"') {
      q = true;
      any = true;
    } else if (c == ',') {
      row.add(f.toString());
      f.clear();
      any = true;
    } else if (c == '\n' || c == '\r') {
      if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      if (any || f.isNotEmpty) {
        row.add(f.toString());
        rows.add(row);
      }
      row = <String>[];
      f.clear();
      any = false;
    } else {
      f.write(c);
      any = true;
    }
  }
  if (any || f.isNotEmpty) {
    row.add(f.toString());
    rows.add(row);
  }
  return rows;
}

/// tracks.py dub_sheet_words (rules 1.11): our dubbing sheet (`<film>.dub.csv`: speaker, start_time, end_time,
/// ...) as transcript words [{start, end, speaker_name}] for cueSpeakersFromWords; lines without times left out.
List<Map<String, Object?>> dubSheetWords(String path) {
  var text = File(path).readAsStringSync();
  if (text.startsWith('﻿')) text = text.substring(1);
  final rows = _csvRows(text);
  if (rows.isEmpty) return const [];
  final head = rows.first;
  final out = <Map<String, Object?>>[];
  for (final r in rows.skip(1)) {
    final m = <String, String?>{for (var i = 0; i < head.length; i++) head[i]: i < r.length ? r[i] : null};
    if (!m.containsKey('start_time') || !m.containsKey('end_time')) continue;
    try {
      out.add({'start': _secs(m['start_time']), 'end': _secs(m['end_time']), 'speaker_name': m['speaker']});
    } on FormatException {
      continue;
    }
  }
  return out;
}
