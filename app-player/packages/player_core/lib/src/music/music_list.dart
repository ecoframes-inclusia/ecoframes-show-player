// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The music list (P11h, the design notes of the player "Version 0.19.0 (P11h)"): the radio streams and the
/// local playlists the RADIO / MUSIC panel offers before the programme and in the intermission, as a
/// JSON file the operator can edit or extend. Every entry must say under which licence it may be
/// played to an audience (`licence`, required): the festival plays it in a hall in Greece, which is a
/// public performance, and "royalty free" or "listener supported" does not mean that.
///
/// The file (version 1):
///
/// ```json
/// {
///   "version": 1,
///   "note": "why the list is as it is (shown in the panel)",
///   "entries": [
///     {
///       "id": "macleod-jazz",
///       "name": "Kevin MacLeod: jazz",
///       "genre": ["jazz"],
///       "kind": "folder",                       // stream | folder | m3u
///       "path": "jazz-kevin-macleod",           // folder or m3u: relative to the list's folder
///       "url": "https://...",                   // stream: http(s), or a .pls/.m3u link
///       "licence": "Creative Commons Attribution 4.0 ...",
///       "licence_url": "https://creativecommons.org/licenses/by/4.0/",
///       "source_url": "https://incompetech.com/...",
///       "checked": "2026-10-04",
///       "credit": "Kevin MacLeod (incompetech.com), CC BY 4.0",
///       "note": "what to put in the folder",
///       "fallback": "another-entry-id"          // a local entry to play when this stream drops
///     }
///   ]
/// }
/// ```
library;

import 'dart:convert';

import '../msg.dart';

/// Where an entry's music comes from.
enum MusicKind {
  /// An internet radio stream (http or https; a .pls or .m3u link is followed).
  stream('stream'),

  /// A folder of the festival's own files (played in name order, then again).
  folder('folder'),

  /// An M3U or M3U8 playlist of the festival's own files.
  playlist('m3u');

  const MusicKind(this.json);

  final String json;

  bool get isLocal => this != stream;

  static MusicKind? fromJson(Object? v) => values.where((k) => k.json == v).firstOrNull;
}

/// The genres the panel knows by name (EN and EL in the app), in the filter's order. Others are
/// allowed (lower case, digits and `_`) and shown as written.
abstract final class MusicGenres {
  static const ambient = 'ambient';
  static const classical = 'classical';
  static const piano = 'piano';
  static const jazz = 'jazz';
  static const world = 'world';
  static const electronicCalm = 'electronic_calm';
  static const acoustic = 'acoustic';
  static const soundtrack = 'soundtrack';
  static const nature = 'nature';
  static const other = 'other';

  static const known = [ambient, classical, piano, jazz, world, electronicCalm, acoustic, soundtrack, nature, other];

  static final _pattern = RegExp(r'^[a-z][a-z0-9_]{0,31}$');

  static bool valid(String g) => _pattern.hasMatch(g);

  /// [a] before [b] in the filter's order: the known ones first, then the others alphabetically.
  static int compare(String a, String b) {
    final ia = known.indexOf(a), ib = known.indexOf(b);
    if (ia >= 0 && ib >= 0) return ia.compareTo(ib);
    if (ia >= 0) return -1;
    if (ib >= 0) return 1;
    return a.compareTo(b);
  }
}

/// One stream or local playlist of the list.
class MusicEntry {
  const MusicEntry({
    required this.id,
    required this.name,
    required this.genres,
    required this.kind,
    required this.location,
    required this.licence,
    this.licenceUrl,
    this.sourceUrl,
    this.checked,
    this.credit,
    this.note,
    this.fallback,
  });

  final String id;
  final String name;

  /// One or more genres (the first is its main one).
  final List<String> genres;
  final MusicKind kind;

  /// The stream's URL, or the folder's or the M3U's path as written in the file (relative to the
  /// list's folder unless absolute).
  final String location;

  /// The licence that allows playing it to an audience, in its own words (required).
  final String licence;
  final String? licenceUrl;

  /// Where the music (or the stream's terms) can be found.
  final String? sourceUrl;

  /// When the licence was last checked (YYYY-MM-DD).
  final String? checked;

  /// The credit the licence asks for (CC BY: the author and the licence), shown in the panel and
  /// written into the show log with each play.
  final String? credit;

  /// A line for the operator (what to put in the folder).
  final String? note;

  /// A local entry played instead when this stream drops and does not come back.
  final String? fallback;

  String get genre => genres.first;

  bool hasGenre(String g) => genres.contains(g);

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'genre': genres.length == 1 ? genres.first : genres,
        'kind': kind.json,
        if (kind == MusicKind.stream) 'url': location else 'path': location,
        'licence': licence,
        'licence_url': ?licenceUrl,
        'source_url': ?sourceUrl,
        'checked': ?checked,
        'credit': ?credit,
        'note': ?note,
        'fallback': ?fallback,
      };

  @override
  String toString() => 'MusicEntry($id, ${kind.json}, $location)';
}

/// A problem of the list file: [error] = the entry was left out (or the file is unusable); else a
/// warning (the entry is kept).
class MusicListProblem {
  const MusicListProblem(this.msg, {this.index, this.id, this.error = true});

  final Msg msg;

  /// The entry's place in the file (0 = the first), or null for the file itself.
  final int? index;
  final String? id;
  final bool error;

  @override
  String toString() => '${error ? 'error' : 'warning'}${index == null ? '' : ' #${index! + 1}'}${id == null ? '' : ' ($id)'}: ${msg.en}';
}

/// The music list: its entries as read (the valid ones), its note, and what was wrong.
class MusicList {
  const MusicList({this.entries = const [], this.note, this.problems = const []});

  static const version = 1;

  final List<MusicEntry> entries;
  final String? note;
  final List<MusicListProblem> problems;

  bool get hasErrors => problems.any((p) => p.error);

  MusicEntry? byId(String? id) => id == null ? null : entries.where((e) => e.id == id).firstOrNull;

  /// The genres of the entries, in the filter's order.
  List<String> get genres {
    final g = {for (final e in entries) ...e.genres}.toList()..sort(MusicGenres.compare);
    return g;
  }

  /// The entries of [genre] (null = all) whose name, genres, licence, credit or note contain every
  /// word of [query] (case and Greek accents ignored).
  List<MusicEntry> filter({String? genre, String query = ''}) {
    final words = fold(query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    return [
      for (final e in entries)
        if ((genre == null || e.hasGenre(genre)) &&
            (words.isEmpty || _matches(fold([e.name, ...e.genres, e.kind.json, e.licence, e.credit ?? '', e.note ?? ''].join(' ')), words)))
          e,
    ];
  }

  static bool _matches(String text, List<String> words) => words.every(text.contains);

  /// Lower case without Greek accents or diaeresis (a search for "μουσικη" finds "Μουσική").
  static String fold(String s) {
    const from = 'άέήίόύώϊϋΐΰ';
    const to = 'αεηιουωιυιυ';
    final l = s.toLowerCase();
    final b = StringBuffer();
    for (final r in l.runes) {
      final c = String.fromCharCode(r);
      final i = from.indexOf(c);
      b.write(i >= 0 ? to[i] : (c == 'ς' ? 'σ' : c));
    }
    return b.toString();
  }

  /// The file as JSON (2-space indents), for writing the shipped list or an extended one.
  String encode() => '${const JsonEncoder.withIndent('  ').convert({
        'version': version,
        'note': ?note,
        'entries': [for (final e in entries) e.toJson()],
      })}\n';

  /// Reads a list file. Never throws: an unreadable file gives an empty list with the reason; an
  /// entry with an error is left out with its reason; the others are kept.
  static MusicList parse(String text) {
    Object? j;
    try {
      j = jsonDecode(text);
    } on FormatException catch (e) {
      return MusicList(problems: [
        MusicListProblem(Msg('music.list_json', 'The music list is not valid JSON: ${e.message}', {'error': e.message}))
      ]);
    }
    if (j is! Map) {
      return const MusicList(problems: [MusicListProblem(Msg('music.list_shape', 'The music list must be a JSON object with "entries".'))]);
    }
    final problems = <MusicListProblem>[];
    final v = j['version'];
    if (v != version) {
      problems.add(MusicListProblem(
          Msg('music.list_version', 'The music list\'s "version" must be 1 (it is $v).', {'version': '$v'})));
      return MusicList(problems: problems);
    }
    final note = j['note'] is String && (j['note'] as String).trim().isNotEmpty ? (j['note'] as String).trim() : null;
    final list = j['entries'];
    if (list is! List) {
      problems.add(const MusicListProblem(Msg('music.list_entries', 'The music list has no "entries" list.')));
      return MusicList(note: note, problems: problems);
    }
    final entries = <MusicEntry>[];
    final ids = <String>{};
    for (var i = 0; i < list.length; i++) {
      final r = _entry(list[i], i, ids);
      problems.addAll(r.problems);
      if (r.entry != null) {
        entries.add(r.entry!);
        ids.add(r.entry!.id);
      }
    }
    // A fallback must be a local entry of the list (checked once all are read).
    final checked = <MusicEntry>[];
    for (final e in entries) {
      final f = e.fallback;
      if (f == null) {
        checked.add(e);
        continue;
      }
      final target = entries.where((x) => x.id == f).firstOrNull;
      if (target == null || !target.kind.isLocal || target.id == e.id) {
        problems.add(MusicListProblem(
            Msg('music.entry_fallback', '"fallback" must name a folder or M3U entry of the list ($f): left out, the first local playlist is used.',
                {'fallback': f}),
            index: list.indexWhere((x) => x is Map && x['id'] == e.id),
            id: e.id,
            error: false));
        checked.add(MusicEntry(
            id: e.id,
            name: e.name,
            genres: e.genres,
            kind: e.kind,
            location: e.location,
            licence: e.licence,
            licenceUrl: e.licenceUrl,
            sourceUrl: e.sourceUrl,
            checked: e.checked,
            credit: e.credit,
            note: e.note));
      } else {
        checked.add(e);
      }
    }
    return MusicList(entries: checked, note: note, problems: problems);
  }

  static final _id = RegExp(r'^[a-z0-9][a-z0-9_.-]{0,63}$');
  static final _date = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  static ({MusicEntry? entry, List<MusicListProblem> problems}) _entry(Object? j, int i, Set<String> ids) {
    final problems = <MusicListProblem>[];
    MusicListProblem err(String code, String en, [Map<String, Object?> args = const {}, String? id]) =>
        MusicListProblem(Msg(code, en, {'n': i + 1, ...args}), index: i, id: id);
    if (j is! Map) return (entry: null, problems: [err('music.entry_shape', 'Entry ${i + 1} is not a JSON object.')]);
    String? str(String k) {
      final v = j[k];
      return v is String && v.trim().isNotEmpty ? v.trim() : null;
    }

    final id = str('id');
    if (id == null || !_id.hasMatch(id)) {
      return (
        entry: null,
        problems: [err('music.entry_id', 'Entry ${i + 1}: "id" is missing or not of lower-case letters, digits, "-", "_" or ".".')]
      );
    }
    if (ids.contains(id)) return (entry: null, problems: [err('music.entry_dup', 'Entry ${i + 1}: the id "$id" is used twice.', {'id': id}, id)]);
    final name = str('name');
    if (name == null) problems.add(err('music.entry_name', 'Entry ${i + 1} ($id) has no "name".', {'id': id}, id));
    final g = j['genre'];
    final genres = <String>[
      if (g is String) g.trim().toLowerCase() else if (g is List) for (final x in g) if (x is String) x.trim().toLowerCase(),
    ];
    if (genres.isEmpty || genres.any((x) => !MusicGenres.valid(x))) {
      problems.add(err('music.entry_genre', 'Entry ${i + 1} ($id): "genre" must be one genre or a list of them (lower case: ambient, classical, jazz ...).',
          {'id': id}, id));
    }
    final kind = MusicKind.fromJson(j['kind']);
    if (kind == null) {
      problems.add(err('music.entry_kind', 'Entry ${i + 1} ($id): "kind" must be stream, folder or m3u.', {'id': id}, id));
    }
    final licence = str('licence') ?? str('license');
    if (licence == null) {
      problems.add(err('music.entry_licence',
          'Entry ${i + 1} ($id) has no "licence": every entry must say under which licence it may be played to an audience.', {'id': id}, id));
    }
    String? location;
    if (kind == MusicKind.stream) {
      location = str('url');
      final u = location == null ? null : Uri.tryParse(location);
      if (u == null || !(u.isScheme('http') || u.isScheme('https')) || u.host.isEmpty) {
        problems.add(err('music.entry_url', 'Entry ${i + 1} ($id): a stream needs an http or https "url".', {'id': id}, id));
      }
    } else if (kind != null) {
      location = str('path');
      if (location == null) {
        problems.add(err('music.entry_path', 'Entry ${i + 1} ($id): a ${kind.json} needs a "path".', {'id': id}, id));
      } else if (kind == MusicKind.playlist && !RegExp(r'\.m3u8?$', caseSensitive: false).hasMatch(location)) {
        problems.add(err('music.entry_m3u', 'Entry ${i + 1} ($id): an m3u entry\'s "path" must end in .m3u or .m3u8.', {'id': id}, id));
      }
    }
    final licenceUrl = str('licence_url') ?? str('license_url');
    final sourceUrl = str('source_url');
    for (final (k, u) in [('licence_url', licenceUrl), ('source_url', sourceUrl)]) {
      if (u == null) continue;
      final p = Uri.tryParse(u);
      if (p == null || !(p.isScheme('http') || p.isScheme('https'))) {
        problems.add(MusicListProblem(Msg('music.entry_link', 'Entry ${i + 1} ($id): "$k" is not an http or https link.', {'n': i + 1, 'id': id, 'key': k}),
            index: i, id: id, error: false));
      }
    }
    final checked = str('checked');
    if (checked != null && !_date.hasMatch(checked)) {
      problems.add(MusicListProblem(
          Msg('music.entry_checked', 'Entry ${i + 1} ($id): "checked" should be a date as 2026-10-04.', {'n': i + 1, 'id': id}),
          index: i, id: id, error: false));
    }
    if (kind == MusicKind.stream && licence != null && licenceUrl == null) {
      problems.add(MusicListProblem(
          Msg('music.entry_stream_terms', 'Entry ${i + 1} ($id): a stream should give "licence_url", where its terms say it may be played to an audience.',
              {'n': i + 1, 'id': id}),
          index: i, id: id, error: false));
    }
    // (an entry left out reports its errors only)
    if (problems.any((p) => p.error)) return (entry: null, problems: [for (final p in problems) if (p.error) p]);
    return (
      entry: MusicEntry(
        id: id,
        name: name!,
        genres: genres,
        kind: kind!,
        location: location!,
        licence: licence!,
        licenceUrl: licenceUrl,
        sourceUrl: sourceUrl,
        checked: checked != null && _date.hasMatch(checked) ? checked : null,
        credit: str('credit'),
        note: str('note'),
        fallback: str('fallback'),
      ),
      problems: problems,
    );
  }
}
