// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.56.5 (F26, our card of 2026-11-18): a programme's films found in a films folder (the festival's, e.g.
/// D:\festival-dub): our masters (`<film_id>\FINAL\<film_id>.master.mkv`, our rule of 2026-11-13:
/// the readable title is the MKV's title tag) and the video files at its top and one folder down. A programme row
/// takes, in this order: a film already in the open show with the same title, a master whose title tag is the row's
/// title (or original title), a master whose film id is the title's letters (`SilverRobinsTheCalmWaters_2026` for
/// "Silver Robins: The Calm Waters"), then a file whose name is the row's file or its title.
library;

import 'dart:convert';
import 'dart:io';

import 'programme.dart' show ProgrammeRow, plainKey;

/// A film found in a films folder.
class FolderFilm {
  const FolderFilm({required this.path, this.filmId, this.title});

  /// The file (absolute).
  final String path;

  /// The master's film id (`<film_id>.master*.mkv`); null = another file.
  final String? filmId;

  /// Its title tag; null = none or not read.
  final String? title;

  /// The file's name without its extension (and without `.master`, `.master_8ch`, `.master_4ch`).
  String get baseName {
    final n = path.split(RegExp(r'[\\/]')).last;
    final dot = n.lastIndexOf('.');
    return (dot > 0 ? n.substring(0, dot) : n).replaceAll(RegExp(r'\.master(_\dch)?$', caseSensitive: false), '');
  }
}

/// How a programme row's film was found.
enum FilmFoundBy { openShow, titleTag, filmId, fileName }

const _videos = {'mkv', 'mp4', 'mov', 'm4v', 'avi', 'mxf', 'ts', 'webm'};
final _master = RegExp(r'^(.+)\.master(_\dch)?\.mkv$', caseSensitive: false);

String _ext(String name) {
  final dot = name.lastIndexOf('.');
  return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
}

/// The films of [dir]: every `<x>\FINAL\<film_id>.master*.mkv` (also `<x>\<film_id>.master*.mkv`), then the other
/// video files at the top and one folder down (a bare `<film_id>.mkv` next to its master is left out, as media's
/// owner_masters() does). [titleOf] reads a master's title tag (null: none, or not read); at most [max] files.
Future<List<FolderFilm>> scanFilmsFolder(String dir, {Future<String?> Function(String path)? titleOf, int max = 400}) async {
  final root = Directory(dir);
  if (!root.existsSync()) return const [];
  final masters = <String>[], others = <String>[];
  void look(Directory d, {required bool top}) {
    List<FileSystemEntity> list;
    try {
      list = d.listSync(followLinks: false)..sort((a, b) => a.path.compareTo(b.path));
    } on FileSystemException {
      return;
    }
    for (final e in list) {
      final name = e.path.split(RegExp(r'[\\/]')).last;
      if (e is File) {
        if (_master.hasMatch(name)) {
          masters.add(e.path);
        } else if (_videos.contains(_ext(name)) && !name.startsWith('.')) {
          others.add(e.path);
        }
      } else if (e is Directory && top && !name.startsWith('.')) {
        look(e, top: false);
        final fin = Directory('${e.path}${Platform.pathSeparator}FINAL');
        if (fin.existsSync()) look(fin, top: false);
      }
    }
  }

  look(root, top: true);
  final out = <FolderFilm>[];
  final masterIds = <String>{};
  for (final p in masters.take(max)) {
    final id = _master.firstMatch(p.split(RegExp(r'[\\/]')).last)![1]!;
    masterIds.add(id.toLowerCase());
    out.add(FolderFilm(path: File(p).absolute.path, filmId: id, title: await titleOf?.call(p)));
  }
  // (the other files are matched by their names: no title tag read, so a big folder stays quick)
  for (final p in others.take(max - out.length < 0 ? 0 : max - out.length)) {
    final f = FolderFilm(path: File(p).absolute.path);
    if (masterIds.contains(f.baseName.toLowerCase())) continue;
    out.add(f);
  }
  return out;
}

/// A title's letters and digits only, accents folded, a year at the end cut ("Silver Robins: The Calm Waters" and
/// `SilverRobinsTheCalmWaters_2026` both give `silverrobinsthecalmwaters`).
String filmKey(String s) {
  final k = plainKey(s.replaceAll(RegExp(r'[_ .-]((19|20)\d\d)$'), ''));
  return k.replaceAll(RegExp(r'[^a-z0-9\u03b1-\u03c9]'), '');
}

/// The film for programme row [r]: [openShow] (a title's [plainKey] to its film, the open show's), then [films] by
/// title tag, film id and file name; null = not found.
({String path, FilmFoundBy by})? findProgrammeFilm(ProgrammeRow r, List<FolderFilm> films, {Map<String, String> openShow = const {}}) {
  final titles = [for (final t in [r.film, r.originalTitle]) if (t.trim().isNotEmpty) t];
  for (final t in titles) {
    final p = openShow[plainKey(t)];
    if (p != null) return (path: p, by: FilmFoundBy.openShow);
  }
  for (final t in titles) {
    final k = plainKey(t);
    for (final f in films) {
      if (f.title != null && plainKey(f.title!) == k) return (path: f.path, by: FilmFoundBy.titleTag);
    }
  }
  for (final t in titles) {
    final k = filmKey(t);
    if (k.isEmpty) continue;
    for (final f in films) {
      if (f.filmId != null && filmKey(f.filmId!) == k) return (path: f.path, by: FilmFoundBy.filmId);
    }
  }
  final file = r.file.trim().isEmpty ? null : r.file.split(RegExp(r'[\\/]')).last;
  final names = [
    if (file != null) plainKey(file.contains('.') ? file.substring(0, file.lastIndexOf('.')) : file),
    for (final t in titles) plainKey(t),
  ];
  for (final n in names) {
    for (final f in films) {
      if (plainKey(f.baseName) == n || filmKey(f.baseName) == filmKey(n)) return (path: f.path, by: FilmFoundBy.fileName);
    }
  }
  return null;
}

/// The title tag of [path] by ffprobe ([ffprobe] its path); null = none or not read.
Future<String?> ffprobeTitle(String ffprobe, String path) async {
  try {
    final r = await Process.run(ffprobe, ['-v', 'error', '-show_entries', 'format_tags=title', '-of', 'json', path], stdoutEncoding: utf8)
        .timeout(const Duration(seconds: 10));
    if (r.exitCode != 0) return null;
    final j = jsonDecode('${r.stdout}');
    final tags = j is Map && j['format'] is Map ? (j['format'] as Map)['tags'] : null;
    final t = tags is Map ? (tags['title'] ?? tags['TITLE']) : null;
    return t is String && t.trim().isNotEmpty ? t.trim() : null;
  } on Object {
    return null;
  }
}

/// The festival's films folder seen from [films] (the open show's films, absolute): the folder above
/// `<film_id>\FINAL` for a master, else the film's own folder; the most common one; null = none.
String? festivalFilmsFolder(Iterable<String> films) {
  final n = <String, int>{};
  for (final p in films) {
    final parts = p.split(RegExp(r'[\\/]'));
    if (parts.length < 2) continue;
    final up = parts.length >= 4 && parts[parts.length - 2].toUpperCase() == 'FINAL' ? 3 : 1;
    final d = parts.sublist(0, parts.length - up).join(Platform.pathSeparator);
    if (d.isNotEmpty) n[d] = (n[d] ?? 0) + 1;
  }
  if (n.isEmpty) return null;
  return (n.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
}
