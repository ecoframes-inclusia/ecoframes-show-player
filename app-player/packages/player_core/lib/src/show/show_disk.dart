// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.0 (E, our 14:19 request "the player not reloading a show file while a film is playing, fix this"): the
/// open show file as the player last read or wrote it, so that
/// - a change on the disk by another tool (the playlists session writes show files during the day) is seen
///   ([ShowDisk.changedOnDisk]: the app says "The show file changed on disk: Reload");
/// - the player never writes over such a newer file: its own change goes next to it ([ShowDisk.writeAside],
///   `<name>.player-<HHMMSS>.json`) and the operator is told;
/// - the same file can be read again while a film plays ([reloadWhileLoaded]): the film on the projector keeps playing
///   untouched (matched by its item id), everything else comes from the file.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../msg.dart';
import '../util/atomic_file.dart';
import 'show.dart';
import 'show_file.dart';

/// A file's identity on the disk: when it was written, its length and a hash of its bytes.
class ShowFileStamp {
  const ShowFileStamp(this.modified, this.size, this.hash);

  final DateTime modified;
  final int size;
  final String hash;

  /// [path]'s stamp now; null when it cannot be read (gone, locked).
  static ShowFileStamp? of(String path) {
    try {
      final f = File(path);
      final st = f.statSync();
      if (st.type == FileSystemEntityType.notFound) return null;
      final bytes = f.readAsBytesSync();
      return ShowFileStamp(st.modified, bytes.length, sha256.convert(bytes).toString().substring(0, 16));
    } on FileSystemException {
      return null;
    }
  }

  @override
  bool operator ==(Object other) => other is ShowFileStamp && other.size == size && other.hash == hash;

  @override
  int get hashCode => Object.hash(size, hash);

  @override
  String toString() => '$size bytes, $hash, ${modified.toIso8601String()}';
}

/// The open show file as the player knows it: its path, stamp and raw contents when the player last read or wrote it.
class ShowDisk {
  String? _path;
  ShowFileStamp? _stamp;
  Map<String, Object?>? _root;

  String? get path => _path;
  ShowFileStamp? get stamp => _stamp;

  /// The file's contents as the player last read or wrote them (a copy).
  Map<String, Object?>? get root => _root == null ? null : jsonDecode(jsonEncode(_root)) as Map<String, Object?>;

  /// The player read or wrote [path] just now: this is the file it knows.
  void remember(String path) {
    _path = path;
    _stamp = ShowFileStamp.of(path);
    try {
      _root = ShowFile.readRawSync(path);
    } on ShowFileException {
      _root = null;
    }
  }

  void forget() {
    _path = null;
    _stamp = null;
    _root = null;
  }

  /// Another tool changed the file since the player read or wrote it (a quick look at its time and length first; the
  /// bytes' hash only when one of them moved). A file that cannot be read now counts as unchanged (a save would say why).
  bool changedOnDisk() {
    final p = _path, known = _stamp;
    if (p == null || known == null) return false;
    try {
      final st = File(p).statSync();
      if (st.type == FileSystemEntityType.notFound) return false;
      if (st.modified == known.modified && st.size == known.size) return false;
    } on FileSystemException {
      return false;
    }
    final now = ShowFileStamp.of(p);
    return now != null && now != known;
  }

  /// Where the player's own version goes when the file changed on the disk: next to it, `<name>.player-<HHMMSS>.json`
  /// (`day1.show.json` -> `day1.show.player-143512.json`).
  static String asidePath(String path, DateTime now) {
    final dot = path.toLowerCase().endsWith('.json') ? path.length - 5 : path.length;
    String two(int v) => v.toString().padLeft(2, '0');
    return '${path.substring(0, dot)}.player-${two(now.hour)}${two(now.minute)}${two(now.second)}.json';
  }

  /// [root] (the player's version: the file it knew with its change) written next to the file; returns its path.
  static String writeAside(String path, Map<String, Object?> root, DateTime now) {
    final out = asidePath(path, now);
    writeFileAtomicSync(out, ShowFile.encodeRaw(root));
    return out;
  }

  /// The operator's message when a change was kept aside.
  static Msg keptAside(String path, String aside) => Msg(
      'show.disk_changed_aside',
      'The show file changed on disk (another tool wrote it): your change is NOT in it. It is saved next to it as '
          '${_name(aside)}. Reload the show file (Ctrl+O, or Reload on the warning) to take the new file.',
      {'file': _name(path), 'aside': _name(aside)});

  static String _name(String p) => p.split(RegExp(r'[\\/]')).last;
}

/// What a reload of the same show file does while [loadedId]'s film is on the projector ([reloadWhileLoaded]).
class ReloadPlan {
  const ReloadPlan.ok(Show this.show, {this.outputsKept = false}) : refused = null;
  const ReloadPlan.refused(Msg this.refused)
      : show = null,
        outputsKept = false;

  /// The show to hand to the engine ([ShowEngine.applyEdit]); null = refused.
  final Show? show;

  /// The film stays: why the file was not taken (its item gone, its film changed).
  final Msg? refused;

  /// The file has another projector or sound output: they wait until no film is loaded (mpv is never restarted under
  /// a film).
  final bool outputsKept;
}

/// The show [fromFile] read again while [current] plays item [loadedId] (null: nothing loaded): every other item, time
/// and setting come from the file; the film on the projector keeps playing (the engine matches it by id; its subtitle
/// choices apply live, its sound changes wait for Apply now). Refused, with the film untouched, when the file no longer
/// has that item or gives it another film. The projector and sound outputs stay as they are while a film is loaded.
ReloadPlan reloadWhileLoaded(Show current, Show fromFile, {String? loadedId}) {
  if (loadedId == null) return ReloadPlan.ok(fromFile);
  final was = current.items.where((it) => it.id == loadedId).firstOrNull;
  final now = fromFile.items.where((it) => it.id == loadedId).firstOrNull;
  final title = was?.displayTitle ?? loadedId;
  if (was == null) return ReloadPlan.ok(fromFile);
  if (now == null) {
    return ReloadPlan.refused(Msg(
        'show.reload_item_gone',
        'The show file was not reloaded: it no longer has $title, which is on the projector. The film keeps playing; '
            'reload after it ends.',
        {'title': title}));
  }
  if (current.resolve(was.film) != fromFile.resolve(now.film)) {
    return ReloadPlan.refused(Msg(
        'show.reload_film_changed',
        'The show file was not reloaded: it gives $title, which is on the projector, another film. The film keeps '
            'playing; reload after it ends.',
        {'title': title}));
  }
  final outputs = current.projector != fromFile.projector || current.audio != fromFile.audio;
  return ReloadPlan.ok(outputs ? fromFile.copyWith(projector: current.projector, audio: current.audio) : fromFile,
      outputsKept: outputs);
}
