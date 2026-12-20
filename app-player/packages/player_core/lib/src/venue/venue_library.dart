// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The venue library (ADR-0027 point 1; 0.32.0, P11x): every venue file of this laptop, in
/// `<state folder>/venues/<id>.venue.json`, with their secrets in [VenueSecrets]. New, edit,
/// duplicate, delete (the file moved to `venues/deleted/`, never lost), import with a diff before
/// anything is replaced, export without secrets. Small files read and written synchronously (as the
/// playlist editor does).
library;

import 'dart:io';

import '../util/atomic_file.dart';
import 'venue.dart';
import 'venue_secrets.dart';

/// What ShowFile asks when a show names a venue (the library; tests give their own).
abstract class VenueSource {
  /// Venue [id], or null when this laptop has none.
  Venue? venue(String id);

  /// Secret [key] of venue [id] (`pjlink_password`), or null.
  String? secret(String id, String key);

  /// The folder relative paths of venues are under; null = none.
  String? get folder;
}

/// A venue file of the library that could not be read (it stays on the disk, unused).
class VenueLoadProblem {
  const VenueLoadProblem(this.file, this.problems);

  final String file;
  final List<String> problems;
}

/// A venue file read for import, before anything is written: the venue, the secrets found in it
/// (they move to the protected settings), the library's venue with the same id and what differs.
class VenueImport {
  const VenueImport({required this.path, required this.venue, required this.secrets, this.existing, this.changes = const []});

  final String path;
  final Venue venue;
  final Map<String, String> secrets;

  /// The library's venue with the same id; null = a new venue.
  final Venue? existing;

  /// [existing] -> [venue], key by key (empty when they are the same or there is none).
  final List<VenueChange> changes;

  bool get isNew => existing == null;
  bool get same => existing != null && changes.isEmpty;
}

class VenueLibrary implements VenueSource {
  VenueLibrary(this.dir, {VenueSecrets? secrets}) : secrets = secrets ?? VenueSecrets('$dir${Platform.pathSeparator}secrets.dat') {
    reload();
  }

  /// The library's folder (`<state folder>/venues`).
  final String dir;
  final VenueSecrets secrets;

  final _venues = <String, Venue>{};

  /// The files that could not be read at the last [reload].
  final problems = <VenueLoadProblem>[];

  String get _sep => Platform.pathSeparator;

  @override
  String? get folder => dir;

  String pathOf(String id) => '$dir$_sep${VenueFile.fileName(id)}';

  /// Every venue file read again.
  void reload() {
    _venues.clear();
    problems.clear();
    final d = Directory(dir);
    if (!d.existsSync()) return;
    for (final f in d.listSync().whereType<File>()) {
      final name = f.uri.pathSegments.last;
      if (!name.endsWith(VenueFile.suffix)) continue;
      try {
        final r = VenueFile.parse(f.readAsStringSync());
        final want = name.substring(0, name.length - VenueFile.suffix.length);
        if (r.venue.id != want) {
          problems.add(VenueLoadProblem(f.path, ['id: "${r.venue.id}" but the file is named for "$want"']));
          continue;
        }
        _venues[r.venue.id] = r.venue;
        // A password typed into the file by hand moves to the protected settings, and out of the file.
        if (r.secrets.isNotEmpty) {
          for (final s in r.secrets.entries) {
            secrets.set(r.venue.id, s.key, s.value);
          }
          writeFileAtomicSync(f.path, VenueFile.encode(r.venue));
        }
      } on VenueFileException catch (e) {
        problems.add(VenueLoadProblem(f.path, e.problems));
      } on FileSystemException catch (e) {
        problems.add(VenueLoadProblem(f.path, ['cannot read the file: ${e.osError?.message ?? e.message}']));
      }
    }
  }

  /// The venues by name.
  List<Venue> get venues => _venues.values.toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  @override
  Venue? venue(String id) => _venues[id];

  @override
  String? secret(String id, String key) => secrets.get(id, key);

  bool contains(String id) => _venues.containsKey(id);

  /// [base] if no venue has it, else `base-2`, `base-3`, ...
  String freeId(String base) {
    var b = VenueFile.idRe.hasMatch(base) ? base : VenueFile.idFrom(base);
    if (b.length > 36) b = b.substring(0, 36);
    if (!contains(b)) return b;
    for (var n = 2;; n++) {
      final id = '$b-$n';
      if (!contains(id)) return id;
    }
  }

  /// Writes [v] (a new venue or a changed one), atomically.
  void save(Venue v) {
    Directory(dir).createSync(recursive: true);
    writeFileAtomicSync(pathOf(v.id), VenueFile.encode(v));
    _venues[v.id] = v;
  }

  /// A copy of venue [id] with a new id and name (its secrets copied too).
  Venue duplicate(String id, {String? name}) {
    final v = _venues[id];
    if (v == null) throw StateError('no venue $id');
    final newName = name ?? '${v.name} (2)';
    final newId = freeId(VenueFile.idFrom(newName));
    final copy = v.copyWith({'id': newId, 'name': newName});
    save(copy);
    secrets.copyVenue(id, newId);
    return copy;
  }

  /// Venue [id] removed from the library: its file moved to `deleted/` (with the time), its secrets
  /// forgotten.
  void delete(String id) {
    final f = File(pathOf(id));
    if (f.existsSync()) {
      final bin = Directory('$dir${_sep}deleted')..createSync(recursive: true);
      final stamp = DateTime.now().toIso8601String().replaceAll(RegExp(r'[:.]'), '-');
      f.renameSync('${bin.path}$_sep$id-$stamp${VenueFile.suffix}');
    }
    _venues.remove(id);
    secrets.removeVenue(id);
  }

  /// Reads the venue file at [path] for import (nothing written yet). Throws [VenueFileException].
  VenueImport readImport(String path) {
    final String text;
    try {
      text = File(path).readAsStringSync();
    } on FileSystemException catch (e) {
      throw VenueFileException(['cannot read the file: ${e.osError?.message ?? e.message}'], path: path);
    }
    final ({Venue venue, Map<String, String> secrets}) r;
    try {
      r = VenueFile.parse(text);
    } on VenueFileException catch (e) {
      throw VenueFileException(e.problems, path: path);
    }
    final old = _venues[r.venue.id];
    return VenueImport(
      path: path,
      venue: r.venue,
      secrets: r.secrets,
      existing: old,
      changes: old == null ? const [] : diffVenues(old.json, r.venue.json),
    );
  }

  /// The import written: over the library's venue with the same id, or ([asNew]) as a new venue
  /// with a free id and the name marked. Secrets in the file go to the protected settings.
  Venue commitImport(VenueImport i, {bool asNew = false, String? newName}) {
    var v = i.venue;
    if (asNew && contains(v.id)) {
      final name = newName ?? (_venues[v.id]!.name == v.name ? '${v.name} (2)' : v.name);
      v = v.copyWith({'id': freeId(VenueFile.idFrom(name)), 'name': name});
    }
    save(v);
    for (final s in i.secrets.entries) {
      secrets.set(v.id, s.key, s.value);
    }
    return v;
  }

  /// Venue [id] written to [path] for another laptop: without its secrets (they never are in it).
  void export(String id, String path) {
    final v = _venues[id];
    if (v == null) throw StateError('no venue $id');
    writeFileAtomicSync(path, VenueFile.encode(v));
  }
}

/// A source with no venues (`--fill`, tests).
class NoVenues implements VenueSource {
  const NoVenues();

  @override
  Venue? venue(String id) => null;
  @override
  String? secret(String id, String key) => null;
  @override
  String? get folder => null;
}

/// A source made of [venues] (tests).
class MemoryVenues implements VenueSource {
  MemoryVenues(List<Venue> venues, {this.secrets = const {}}) : _v = {for (final v in venues) v.id: v};

  final Map<String, Venue> _v;
  final Map<String, Map<String, String>> secrets;

  @override
  Venue? venue(String id) => _v[id];
  @override
  String? secret(String id, String key) => secrets[id]?[key];
  @override
  String? get folder => null;
}
