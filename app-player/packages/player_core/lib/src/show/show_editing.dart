// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The playlist editor's core (P3b, the design notes of the player "Playlist editing"): the edits of a show file
/// made from the screen, the new items' ids and paths, and the editor's working copies.
///
/// Every edit works on the file's JSON as it is on the disk (unknown keys and their order kept), is
/// checked with the loader's own rules ([ShowFile.parse]) and is written atomically, or not at all.
library;

import '../laptop/encoder_setup.dart' show laptopEncoderKey;
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../cues/cue.dart';
import '../holding/slide_look.dart';
import '../kit/kit_control.dart' show defaultPresentationMs;
import '../msg.dart';
import '../sound/sound_card.dart' show CardOutputConfig;
import '../subtitles/embedded.dart';
import '../subtitles/subtitles.dart';
import '../timecode.dart';
import '../util/atomic_file.dart';
import 'show.dart';
import 'show_file.dart';

part 'batch_edits.dart';
part 'programme_edits.dart';
part 'split_edits.dart';

/// A value in [EditItem.changes] or [EditSettings.changes] that removes the key from the file.
const Object deleteKey = _DeleteKey();

class _DeleteKey {
  const _DeleteKey();

  @override
  String toString() => '(removed)';
}

/// The file types the Open dialog offers and a drop accepts (lower case, no dot).
const filmExtensions = ['mkv', 'mp4', 'mov', 'm4v', 'mxf', 'ts', 'flac', 'wav', 'mka'];
const subtitleExtensions = ['srt', 'ass', 'ssa', 'vtt'];
const pictureExtensions = ['png', 'jpg', 'jpeg', 'bmp', 'webp'];

/// The intermission's house music (P11c).
const musicExtensions = ['mp3', 'flac', 'wav', 'm4a', 'aac', 'ogg', 'opus', 'wma'];

/// [path]'s extension in lower case, without the dot ('' when none).
String fileExtension(String path) {
  final name = fileName(path);
  final dot = name.lastIndexOf('.');
  return dot <= 0 ? '' : name.substring(dot + 1).toLowerCase();
}

/// The last part of [path] (either slash).
String fileName(String path) {
  final parts = path.split(RegExp(r'[\\/]'));
  return parts.isEmpty ? path : parts.last;
}

/// One change of a show file made from the screen.
sealed class ShowEdit {
  const ShowEdit();

  /// For the show log: add, remove, move, item, settings.
  String get kind;

  /// What the log keeps of it.
  Map<String, Object?> toLog();

  /// [root] (the file's JSON) with this edit; a new map, [root] stays as it is. Absolute paths in it
  /// are written relative to [baseDir] (the show file's folder) when they are inside it.
  Map<String, Object?> applyTo(Map<String, Object?> root, {String? baseDir});
}

/// Films added to the playlist: each a new item (id from its file name, the name as its title, end
/// action [endAction]: holding unless the operator's Settings say otherwise (0.20.0), no start time).
/// 0.37.0 (P12d, ADR-0027 point 4): a DCP folder added as one item with its `dcp` record ([record], from dcp.py
/// info), in one step of Ctrl+Z. The item's film is the folder until the copy replaces it.
class AddDcp extends ShowEdit {
  const AddDcp(this.folder, this.record, {this.at, this.endAction = EndAction.holding});

  /// The DCP folder's absolute path.
  final String folder;

  /// The item's `dcp` value (its folder as the show file writes it).
  final Map<String, Object?> record;
  final int? at;
  final EndAction endAction;

  @override
  String get kind => 'add_dcp';

  @override
  Map<String, Object?> toLog() => {'folder': folder, 'at': at, 'state': record['state']};

  @override
  Map<String, Object?> applyTo(Map<String, Object?> root, {String? baseDir}) {
    final out = _copy(root);
    final items = _items(out);
    final taken = {for (final it in items) if (it['id'] is String) it['id'] as String};
    final it = AddFilms.newItem(folder, baseDir: baseDir, taken: taken, endAction: endAction)..['dcp'] = record;
    items.insert((at ?? items.length).clamp(0, items.length), it);
    return out;
  }
}

class AddFilms extends ShowEdit {
  const AddFilms(this.files, {this.at, this.endAction = EndAction.holding});

  /// The films' absolute paths, in order.
  final List<String> files;

  /// Where the first one goes (0 = the top); null = at the end.
  final int? at;

  /// The new items' end action (0.20.0: Settings > Playing films, "New films end with").
  final EndAction endAction;

  @override
  String get kind => 'add';

  @override
  Map<String, Object?> toLog() => {'files': files, 'at': at, if (endAction != EndAction.holding) 'end_action': endAction.json};

  @override
  Map<String, Object?> applyTo(Map<String, Object?> root, {String? baseDir}) {
    final out = _copy(root);
    final items = _items(out);
    final taken = {for (final it in items) if (it['id'] is String) it['id'] as String};
    var pos = (at ?? items.length).clamp(0, items.length);
    for (final f in files) {
      final it = newItem(f, baseDir: baseDir, taken: taken, endAction: endAction);
      taken.add(it['id'] as String);
      items.insert(pos++, it);
    }
    return out;
  }

  /// A new item for the film at [path] (absolute), its id unique among [taken].
  static Map<String, Object?> newItem(String path,
      {String? baseDir, Iterable<String> taken = const [], EndAction endAction = EndAction.holding}) {
    final name = fileName(path);
    final dot = name.lastIndexOf('.');
    return {
      'id': newItemId(path, taken),
      'title': dot > 0 ? name.substring(0, dot) : name,
      'film': showRelativePath(path, baseDir),
      'subtitles': <Object?>[],
      'in_s': null,
      'out_s': null,
      'end_action': endAction.json,
      'start_at': null,
    };
  }
}

/// An item taken out of the playlist (the film file stays on the disk).
class RemoveItem extends ShowEdit {
  const RemoveItem(this.id);

  final String id;

  @override
  String get kind => 'remove';

  @override
  Map<String, Object?> toLog() => {'id': id};

  @override
  Map<String, Object?> applyTo(Map<String, Object?> root, {String? baseDir}) {
    final out = _copy(root);
    final items = _items(out);
    items.removeAt(_indexOf(items, id));
    return out;
  }
}

/// An item moved to another place in the playlist.
class MoveItem extends ShowEdit {
  const MoveItem(this.id, this.to);

  final String id;

  /// Its place afterwards (0 = the top; beyond the end = the last).
  final int to;

  @override
  String get kind => 'move';

  @override
  Map<String, Object?> toLog() => {'id': id, 'to': to};

  @override
  Map<String, Object?> applyTo(Map<String, Object?> root, {String? baseDir}) {
    final out = _copy(root);
    final items = _items(out);
    final it = items.removeAt(_indexOf(items, id));
    items.insert(to.clamp(0, items.length), it);
    return out;
  }
}

/// Keys of one item changed (as the file writes them; [deleteKey] removes one). Absolute paths in
/// `film` and `subtitles` are written relative to the show file's folder when inside it.
class EditItem extends ShowEdit {
  EditItem(this.id, this.changes) {
    if (changes.containsKey('id')) throw ArgumentError('an item\'s id does not change in the editor');
  }

  final String id;
  final Map<String, Object?> changes;

  @override
  String get kind => 'item';

  @override
  Map<String, Object?> toLog() => {'id': id, 'changes': _loggable(changes)};

  @override
  Map<String, Object?> applyTo(Map<String, Object?> root, {String? baseDir}) {
    final out = _copy(root);
    final items = _items(out);
    final it = items[_indexOf(items, id)];
    for (final e in changes.entries) {
      var v = e.value;
      if (identical(v, deleteKey)) {
        it.remove(e.key);
        continue;
      }
      if (e.key == 'film' && v is String) v = showRelativePath(v, baseDir);
      if (e.key == 'subtitles' && v is List) v = [for (final s in v) s is String ? showRelativePath(s, baseDir) : s];
      it[e.key] = _copyValue(v);
    }
    return out;
  }
}

/// The show's own settings changed: top-level keys, objects merged key by key (`{"sync":
/// {"presentation_ms": 500}}` changes only that key of `sync`); [deleteKey] removes a key. An absolute
/// `holding_picture` is written relative to the show file's folder when inside it.
class EditSettings extends ShowEdit {
  const EditSettings(this.changes);

  final Map<String, Object?> changes;

  @override
  String get kind => 'settings';

  @override
  Map<String, Object?> toLog() => {'changes': _loggable(changes)};

  /// The keys of the show file the settings dialog edits ([SettingsDraft]).
  static const keys = {
    'title', 'projector', 'audio', 'kit', 'sync', 'schedule', 'holding_picture', 'holding_slide', 'announcements', 'venue', //
    'slide_look',
  };

  @override
  Map<String, Object?> applyTo(Map<String, Object?> root, {String? baseDir}) {
    final out = _copy(root);
    for (final e in changes.entries) {
      var v = e.value;
      if (e.key == 'items' || e.key == 'format' || e.key == 'version') {
        throw ArgumentError('${e.key} is not a setting');
      }
      // 0.44.0 (P12m): the look's pictures relative to the show file's folder, as the holding picture
      if (e.key == 'slide_look' && v is Map<String, Object?>) {
        v = {
          for (final f in v.entries)
            f.key: SlideLook.pathKeys.contains(f.key) && f.value is String ? showRelativePath(f.value! as String, baseDir) : f.value,
        };
      }
      if (identical(v, deleteKey)) {
        out.remove(e.key);
      } else if (v is Map<String, Object?> && out[e.key] is Map<String, Object?>) {
        final m = out[e.key] as Map<String, Object?>;
        for (final f in v.entries) {
          final inner = m[f.key];
          if (identical(f.value, deleteKey)) {
            m.remove(f.key);
          } else if (f.value is Map<String, Object?> && inner is Map<String, Object?>) {
            // One level deeper (`projector.pjlink`, P6): only the keys given change, the others stay.
            for (final g in (f.value as Map<String, Object?>).entries) {
              if (identical(g.value, deleteKey) || g.value == null) {
                inner.remove(g.key);
              } else {
                inner[g.key] = _copyValue(g.value);
              }
            }
          } else {
            m[f.key] = _copyValue(f.value is Map ? _withoutNulls(f.value as Map) : f.value);
          }
        }
      } else {
        if (e.key == 'holding_picture' && v is String) v = showRelativePath(v, baseDir);
        out[e.key] = _copyValue(v is Map ? {for (final f in v.entries) if (!identical(f.value, deleteKey)) f.key: f.value} : v);
      }
    }
    // (0.44.0: a look with every key cleared is no look)
    if (out['slide_look'] is Map && (out['slide_look']! as Map).isEmpty) out.remove('slide_look');
    return out;
  }
}

/// The show before and after an edit, both as the file has them (not the app's run: `--rehearsal`,
/// the hub's card found by its USB ID).
class EditResult {
  const EditResult(this.before, this.after,
      {this.rawBefore = const [], this.rawAfter = const [], this.kind = '', this.topBefore = const {}, this.topAfter = const {}});

  final Show before;
  final Show after;

  /// The items as the file had them before and after (P11c: for [undo]).
  final List<Map<String, Object?>> rawBefore;
  final List<Map<String, Object?>> rawAfter;

  /// 0.50.0 (P16, item 23e): the file's top-level keys before and after, `items` kept only as its place (null value):
  /// [undo] then also puts back the show's own settings. Empty: not known (the settings are left as they are).
  final Map<String, Object?> topBefore;
  final Map<String, Object?> topAfter;

  /// [root]'s top-level keys for [topBefore] / [topAfter].
  static Map<String, Object?> topOf(Map<String, Object?> root) => {for (final e in root.entries) e.key: e.key == 'items' ? null : e.value};

  /// The edit's kind ([ShowEdit.kind]).
  final String kind;

  /// The edit that puts the changed items back as they were (P11c: Ctrl+Z after a split, a join, an
  /// added intermission), or null when no item changed.
  RestoreItems? get undo {
    String key(Map<String, Object?> m) => jsonEncode(m);
    final beforeById = {for (final m in rawBefore) if (m['id'] is String) m['id'] as String: m};
    final afterById = {for (final m in rawAfter) if (m['id'] is String) m['id'] as String: m};
    final restore = <String, Map<String, Object?>>{
      for (final e in beforeById.entries)
        if (afterById[e.key] != null && key(afterById[e.key]!) != key(e.value)) e.key: e.value,
    };
    final remove = {for (final id in afterById.keys) if (!beforeById.containsKey(id)) id};
    final insert = <(int, Map<String, Object?>)>[
      for (var i = 0; i < rawBefore.length; i++)
        if (!afterById.containsKey(rawBefore[i]['id'])) (i, rawBefore[i]),
    ];
    // 0.50.0 (P16, item 23e): a move (the same items, another order) and a change of the show's settings undo too
    final idsBefore = [for (final m in rawBefore) '${m['id']}'];
    final idsAfter = [for (final m in rawAfter) '${m['id']}'];
    final kept = [for (final id in idsAfter) if (beforeById.containsKey(id)) id];
    final keptBefore = [for (final id in idsBefore) if (afterById.containsKey(id)) id];
    final moved = kept.join('\u0000') != keptBefore.join('\u0000');
    // ('version' follows the items: the file's own rule, not a setting)
    final changedTop = <String, Object?>{};
    if (topBefore.isNotEmpty && topAfter.isNotEmpty) {
      for (final k in {...topBefore.keys, ...topAfter.keys}) {
        if (k == 'items' || k == 'version') continue;
        if (!topBefore.containsKey(k)) {
          changedTop[k] = deleteKey;
        } else if (!topAfter.containsKey(k) || jsonEncode(topBefore[k]) != jsonEncode(topAfter[k])) {
          changedTop[k] = topBefore[k];
        }
      }
    }
    final settingsChanged = changedTop.isNotEmpty;
    if (restore.isEmpty && remove.isEmpty && insert.isEmpty && !moved && !settingsChanged) return null;
    return RestoreItems(
        restore: restore,
        remove: remove,
        insert: insert,
        what: kind,
        order: moved ? idsBefore : null,
        top: settingsChanged ? changedTop : null);
  }

  /// The ids [after] has and [before] had not (the films just added), in playlist order.
  List<String> get addedIds {
    final old = {for (final it in before.items) it.id};
    return [for (final it in after.items) if (!old.contains(it.id)) it.id];
  }
}

/// Edits on show files: read, change, check, write; nothing is written when the result has problems.
abstract final class ShowEditor {
  /// Applies [edit] to the show file at [path] in one synchronous step (a show file is a few
  /// kilobytes): read, change, check with the loader's rules, write atomically. Throws
  /// [ShowFileException] (nothing written) when the file or the result has problems.
  static EditResult editFileSync(String path, ShowEdit edit) {
    final base = File(path).absolute.parent.path;
    final root = ShowFile.readRawSync(path);
    final Show before;
    try {
      before = ShowFile.parse(jsonEncode(root), baseDir: base);
    } on ShowFileException catch (e) {
      throw ShowFileException(['the file on the disk has problems; nothing was changed', ...e.problems], path: path);
    }
    final Map<String, Object?> next;
    try {
      next = edit.applyTo(root, baseDir: base);
    } on ShowFileException catch (e) {
      throw ShowFileException(e.problems, path: path);
    }
    fileVersionFor(next);
    final text = ShowFile.encodeRaw(next);
    final Show after;
    try {
      after = ShowFile.parse(text, baseDir: base);
    } on ShowFileException catch (e) {
      throw ShowFileException(e.problems, path: path);
    }
    writeFileAtomicSync(path, text);
    List<Map<String, Object?>> raw(Map<String, Object?> r) =>
        [for (final it in (r['items'] is List ? r['items'] as List : const [])) if (it is Map<String, Object?>) it];
    return EditResult(before, after,
        rawBefore: raw(root), rawAfter: raw(next), kind: edit.kind, topBefore: EditResult.topOf(root), topAfter: EditResult.topOf(next));
  }

  /// P11c: the file's `version` as its items need it: 2 with an intermission item (an older player
  /// says the file is newer instead of failing on the item), else 1 (it opens in older players again).
  static void fileVersionFor(Map<String, Object?> root) {
    final v = root['version'];
    if (v is! int || v > Show.version) return;
    final items = root['items'];
    final inter = items is List && items.any((it) => it is Map && it['kind'] == ItemKind.intermission.json);
    root['version'] = inter ? 2 : 1;
  }

  /// A new show file at [path] with [settings] (as [SettingsDraft.values]) and no items. Throws
  /// [ShowFileException] (nothing written) when the settings have problems.
  static Show createFileSync(String path, Map<String, Object?> settings) {
    final root = jsonDecode(ShowFile.encode(const Show())) as Map<String, Object?>;
    return _write(path, EditSettings(settings).applyTo(root, baseDir: File(path).absolute.parent.path));
  }

  /// A copy of the show file [from] at [to] with [settings] changed: every path in it rewritten for
  /// the new folder (relative when the file is inside it, else absolute). Unknown keys are kept.
  static Show saveAsSync(String from, String to, Map<String, Object?> settings) {
    final oldBase = File(from).absolute.parent.path;
    final newBase = File(to).absolute.parent.path;
    final root = ShowFile.readRawSync(from);
    String move(String p) => showRelativePath(resolveShowPath(p, oldBase), newBase);
    final hp = root['holding_picture'];
    if (hp is String) root['holding_picture'] = move(hp);
    final mpv = root['mpv'];
    if (mpv is String && mpv.isNotEmpty) root['mpv'] = move(mpv);
    final items = root['items'];
    if (items is List) {
      for (final it in items) {
        if (it is! Map<String, Object?>) continue;
        final f = it['film'];
        if (f is String && f.isNotEmpty) it['film'] = move(f);
        final subs = it['subtitles'];
        if (subs is List) it['subtitles'] = [for (final s in subs) s is String && s.isNotEmpty ? move(s) : s];
      }
    }
    return _write(to, EditSettings(settings).applyTo(root, baseDir: newBase));
  }

  static Show _write(String path, Map<String, Object?> root) {
    final text = ShowFile.encodeRaw(root);
    final Show show;
    try {
      show = ShowFile.parse(text, baseDir: File(path).absolute.parent.path);
    } on ShowFileException catch (e) {
      throw ShowFileException(e.problems, path: path);
    }
    writeFileAtomicSync(path, text);
    return show;
  }
}

// ---- ids and paths ---------------------------------------------------------------------------------

const _greek = {
  'α': 'a', 'ά': 'a', 'β': 'v', 'γ': 'g', 'δ': 'd', 'ε': 'e', 'έ': 'e', 'ζ': 'z', 'η': 'i', 'ή': 'i', //
  'θ': 'th', 'ι': 'i', 'ί': 'i', 'ϊ': 'i', 'ΐ': 'i', 'κ': 'k', 'λ': 'l', 'μ': 'm', 'ν': 'n', 'ξ': 'x', //
  'ο': 'o', 'ό': 'o', 'π': 'p', 'ρ': 'r', 'σ': 's', 'ς': 's', 'τ': 't', 'υ': 'y', 'ύ': 'y', 'ϋ': 'y', //
  'ΰ': 'y', 'φ': 'f', 'χ': 'ch', 'ψ': 'ps', 'ω': 'o', 'ώ': 'o',
};

/// An item id for the film at [path]: its file name without the extension, in lower case, Greek
/// letters written in Latin ones, anything else but letters, digits, `_` and `-` as `-`, at most 40
/// characters; `-2`, `-3`, ... when [taken] has it already (compared without case).
String newItemId(String path, Iterable<String> taken) {
  var name = fileName(path);
  final dot = name.lastIndexOf('.');
  if (dot > 0) name = name.substring(0, dot);
  final b = StringBuffer();
  for (final ch in name.toLowerCase().split('')) {
    if (RegExp(r'[a-z0-9_-]').hasMatch(ch)) {
      b.write(ch);
    } else {
      b.write(_greek[ch] ?? '-');
    }
  }
  String tidy(String s) => s.replaceAll(RegExp(r'-{2,}'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
  var base = tidy(b.toString());
  if (base.isEmpty) base = 'film';
  if (base.length > 40) base = tidy(base.substring(0, 40));
  final used = {for (final t in taken) t.toLowerCase()};
  if (!used.contains(base)) return base;
  for (var n = 2;; n++) {
    final suffix = '-$n';
    final cand = '${tidy(base.substring(0, min(base.length, 40 - suffix.length)))}$suffix';
    if (!used.contains(cand)) return cand;
  }
}

bool _isAbsolute(String p) => p.startsWith('/') || p.startsWith(r'\') || RegExp(r'^[A-Za-z]:[\\/]').hasMatch(p);

/// [path] as a show file writes it: relative to [baseDir] (the show file's folder) when the file is
/// inside that folder, else absolute; always with forward slashes. Relative paths stay as they are.
String showRelativePath(String path, String? baseDir) {
  final p = path.replaceAll(r'\', '/');
  if (baseDir == null || !_isAbsolute(p)) return p;
  var b = baseDir.replaceAll(r'\', '/');
  if (!b.endsWith('/')) b = '$b/';
  // Windows paths compare without case (drive letters, NTFS).
  final noCase = Platform.isWindows || RegExp(r'^[A-Za-z]:/').hasMatch(b);
  final inside = noCase ? p.toLowerCase().startsWith(b.toLowerCase()) : p.startsWith(b);
  return inside && p.length > b.length ? p.substring(b.length) : p;
}

/// [path] from a show file as an absolute path (forward slashes): relative ones under [baseDir].
String resolveShowPath(String path, String? baseDir) {
  final p = path.replaceAll(r'\', '/');
  if (baseDir == null || _isAbsolute(p)) return p;
  final b = baseDir.replaceAll(r'\', '/');
  return b.endsWith('/') ? '$b$p' : '$b/$p';
}

// ---- the editor's working copies -------------------------------------------------------------------

/// Film times typed in the editor: `83.5`, `1:23.5` or `1:02:03.25` (seconds, minutes:seconds,
/// hours:minutes:seconds).
abstract final class FilmTime {
  static final _re = RegExp(r'^(?:(?:(\d+):)?(\d{1,2}):)?(\d+(?:\.\d+)?)$');

  /// Seconds (to the millisecond), or null when [text] is not a film time.
  static double? tryParse(String text) {
    final m = _re.firstMatch(text.trim());
    if (m == null) return null;
    final h = int.parse(m[1] ?? '0'), mi = int.parse(m[2] ?? '0');
    final s = double.parse(m[3]!);
    if (m[2] != null && s >= 60) return null;
    if (m[1] != null && mi >= 60) return null;
    return ((h * 3600 + mi * 60 + s) * 1000).round() / 1000;
  }

  /// "H:MM:SS.mmm".
  static String format(double s) {
    final ms = (s * 1000).round();
    final t = ms ~/ 1000;
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t ~/ 3600}:${two(t ~/ 60 % 60)}:${two(t % 60)}.${(ms % 1000).toString().padLeft(3, '0')}';
  }

  /// A field's value for the file: empty = null, a film time = seconds, anything else as typed (the
  /// loader then names the problem).
  static Object? field(String text) {
    final t = text.trim();
    if (t.isEmpty) return null;
    return tryParse(t) ?? t;
  }
}

/// A number typed in the editor for the file: empty = null, a whole number or a decimal one, anything
/// else as typed (the loader then names the problem).
Object? numberField(String text) {
  final t = text.trim();
  if (t.isEmpty) return null;
  return int.tryParse(t) ?? double.tryParse(t) ?? t;
}

/// Text typed in the editor for the file: empty = null.
String? textField(String text) {
  final t = text.trim();
  return t.isEmpty ? null : t;
}

/// Where a subtitle track's text comes from, as the item editor offers it (P10).
enum SubSource {
  /// mpv's own choice: a forced or default track of the film (the bottom track of an item that
  /// chooses no subtitles; as before P10).
  auto,

  /// None.
  none,

  /// A file of the item's `subtitles`.
  file,

  /// A track inside the film.
  film,
}

class SubChoice {
  const SubChoice.auto()
      : source = SubSource.auto,
        file = null,
        film = null;
  const SubChoice.none()
      : source = SubSource.none,
        file = null,
        film = null;
  const SubChoice.file(int this.file)
      : source = SubSource.file,
        film = null;
  const SubChoice.film(EmbeddedSub this.film)
      : source = SubSource.film,
        file = null;

  final SubSource source;

  /// The index into `subtitles` ([SubSource.file]).
  final int? file;

  /// The film's track ([SubSource.film]).
  final EmbeddedSub? film;

  @override
  bool operator ==(Object other) => other is SubChoice && other.source == source && other.file == file && other.film == film;

  @override
  int get hashCode => Object.hash(source, file, film);

  @override
  String toString() => switch (source) {
        SubSource.file => 'file $file',
        SubSource.film => 'film ${film!.label}',
        _ => source.name,
      };
}

/// The item editor's working copy: the item as the file writes it, changed key by key, checked with
/// the loader's rules after every change. [changes] are only the keys that differ, so a save never
/// touches the rest (the subtitle offsets the operator nudged meanwhile, unknown keys).
class ItemDraft {
  ItemDraft(ShowItem item, {this.cueTargets = const {}})
      : id = item.id,
        _orig = ShowFile.encodeItem(item),
        _cur = _copy(ShowFile.encodeItem(item));

  final String id;

  /// The show's cue targets: the item's OSC cues are checked against them (P4).
  final Map<String, CueTarget> cueTargets;
  final Map<String, Object?> _orig;
  final Map<String, Object?> _cur;

  /// The item as it would be written.
  Map<String, Object?> get raw => Map.unmodifiable(_cur);

  Object? operator [](String key) => _cur[key];

  /// Sets [key] ([deleteKey] removes it).
  void set(String key, Object? value) {
    if (key == 'id') throw ArgumentError('the id does not change');
    if (identical(value, deleteKey)) {
      _cur.remove(key);
    } else {
      _cur[key] = value;
    }
  }

  List<String> get subtitles => [for (final s in (_cur['subtitles'] as List?) ?? const []) '$s'];

  /// The subtitle file index of track [r]; null = none.
  int? trackFile(SubRole r) => _track(r)['file'] as int?;

  /// What track [r] shows (P10): a file, a track of the film, none, or (the bottom track of an item
  /// that chooses nothing) mpv's own choice of a forced or default track of the film.
  SubChoice trackChoice(SubRole r) {
    final t = _track(r);
    final f = t['file'];
    if (f is int) return SubChoice.file(f);
    final e = t['embedded'];
    if (e is Map) {
      final m = {for (final x in e.entries) '${x.key}': x.value};
      final i = m['index'];
      String? s(String k) => m[k] is String ? m[k] as String : null;
      return SubChoice.film(EmbeddedSub(
        index: i is int ? i : -1,
        lang: s('lang'),
        title: s('title'),
        codec: s('codec'),
        id: m['id'] is int ? m['id'] as int : null,
      ));
    }
    return r == SubRole.bottom && !choosesSubs ? const SubChoice.auto() : const SubChoice.none();
  }

  /// The item chooses its subtitles (files, a film track, or none at all), as [ShowItem.choosesSubs].
  bool get choosesSubs =>
      subtitles.isNotEmpty ||
      SubRole.values.any((r) {
        final v = _cur[r.json];
        return v is Map && v['embedded'] != null;
      });

  /// Track [r] shows [c]; its offset and on/off stay. `auto` (the bottom track only) also lifts a
  /// "none" of the top track, so the item chooses nothing again.
  void setTrackChoice(SubRole r, SubChoice c) {
    final t = _track(r);
    switch (c.source) {
      case SubSource.auto:
        t['file'] = null;
        t.remove('embedded');
        for (final o in SubRole.values) {
          if (o == r || !_cur.containsKey(o.json)) continue;
          final ot = _track(o);
          if (ot['embedded'] == 'none') _putTrack(o, ot..remove('embedded'));
        }
      case SubSource.none:
        t['file'] = null;
        // The bottom track's "none" also keeps mpv from choosing a forced or default film track.
        if (r == SubRole.bottom) {
          t['embedded'] = 'none';
        } else {
          t.remove('embedded');
        }
      case SubSource.file:
        t['file'] = c.file;
        t.remove('embedded');
      case SubSource.film:
        t['file'] = null;
        t['embedded'] = c.film!.toJson();
    }
    _putTrack(r, t);
  }

  /// Adds subtitle files (absolute paths) at the end; the first file of an item without any becomes
  /// the bottom track (unless the bottom track shows a film track or none).
  void addSubtitles(List<String> paths) {
    final hadNone = subtitles.isEmpty;
    final bottom = _track(SubRole.bottom), top = _track(SubRole.top);
    _cur['subtitles'] = [...subtitles, ...paths];
    if (hadNone && paths.isNotEmpty && bottom['embedded'] == null) bottom['file'] ??= 0;
    _putTrack(SubRole.bottom, bottom);
    _putTrack(SubRole.top, top);
  }

  /// Removes subtitle file [i]; a track that showed it shows none, the later files keep their tracks.
  void removeSubtitle(int i) {
    final subs = subtitles;
    if (i < 0 || i >= subs.length) return;
    final tracks = {for (final r in SubRole.values) r: _track(r)};
    subs.removeAt(i);
    _cur['subtitles'] = subs;
    for (final e in tracks.entries) {
      final f = e.value['file'];
      if (f is int) e.value['file'] = f == i ? null : (f > i ? f - 1 : f);
      _putTrack(e.key, e.value);
    }
  }

  /// Track [r]'s offset (s; + later), as the file has it (0 when none).
  double trackDelay(SubRole r) {
    final d = _track(r)['delay_s'];
    return d is num ? d.toDouble() : 0;
  }

  /// Track [r]'s offset set to [delay] (P11e, the Edit panel; a number of seconds, or anything the
  /// loader then names as the problem); its choice and on/off stay.
  void setTrackDelay(SubRole r, Object? delay) => _putTrack(r, _track(r)..['delay_s'] = delay);

  /// Track [r] shows subtitle file [file] (null = none); its offset and on/off stay.
  void setTrackFile(SubRole r, int? file) {
    final t = _track(r)
      ..['file'] = file
      ..remove('embedded');
    _putTrack(r, t);
  }

  /// The track as the file has it, defaults filled in (absent bottom = the first file).
  Map<String, Object?> _track(SubRole r) {
    if (!_cur.containsKey(r.json)) {
      return {'file': r == SubRole.bottom && subtitles.isNotEmpty ? 0 : null, 'delay_s': 0.0, 'on': true};
    }
    final v = _cur[r.json];
    if (v is Map) return {for (final e in v.entries) '${e.key}': e.value};
    return {'file': null, 'delay_s': 0.0, 'on': true};
  }

  /// Written as [SubTrack.toJson] orders it (unknown keys first), so an unchanged track compares equal.
  void _putTrack(SubRole r, Map<String, Object?> t) {
    const order = ['file', 'embedded', 'delay_s', 'on', 'style']; // 0.57.0 (G): the film's own look last
    _cur[r.json] = {
      for (final e in t.entries)
        if (!order.contains(e.key)) e.key: e.value,
      for (final k in order)
        if (t.containsKey(k)) k: t[k],
    };
  }

  /// Every problem, named by its key (`start_at: ...`); empty = the item can be saved.
  List<String> get problems => ShowFile.itemProblems(_cur, cueTargets: cueTargets);

  /// The first problem of [key] (`start_at`, `sub_bottom`, ...), or null.
  String? problemFor(String key) {
    for (final p in problems) {
      if (p.startsWith('$key:') || p.startsWith('$key.') || p.startsWith('$key[')) return p;
    }
    return null;
  }

  /// The keys that differ from the item as it was ([deleteKey] for removed ones).
  Map<String, Object?> get changes {
    final out = <String, Object?>{};
    for (final k in {..._orig.keys, ..._cur.keys}) {
      if (!_cur.containsKey(k)) {
        out[k] = deleteKey;
      } else if (!_orig.containsKey(k) || jsonEncode(_orig[k]) != jsonEncode(_cur[k])) {
        out[k] = _cur[k];
      }
    }
    return out;
  }

  bool get dirty => changes.isNotEmpty;
}

/// The show settings dialog's working copy (New show, Save as, Show settings): the settings as the
/// file writes them, with the holding picture as an absolute path until it is written.
class SettingsDraft {
  SettingsDraft._(this._orig) : _cur = Map.of(_orig);

  /// From the file's JSON [root] (relative paths under [baseDir]).
  factory SettingsDraft.fromRoot(Map<String, Object?> root, {String? baseDir}) {
    Object? at(String dotted) {
      final parts = dotted.split('.');
      Object? v = root[parts.first];
      for (final k in parts.skip(1)) {
        v = v is Map ? v[k] : null;
      }
      return v;
    }

    final vals = <String, Object?>{for (final f in fields) f: at(f)};
    vals['title'] ??= '';
    vals['projector.fullscreen'] ??= true;
    vals['audio.output'] ??= AudioOutput.hub.json;
    vals['audio.channels'] ??= 4;
    vals['sync.presentation_ms'] ??= 0;
    vals['sync.projector_lag_ms'] ??= 0;
    vals['schedule.arm_min'] ??= 15;
    if (vals['projector.pjlink.host'] != null) {
      vals['projector.pjlink.port'] ??= PjlinkConfig.defaultPort;
      vals['projector.pjlink.power_on_at_arm'] ??= false;
    }
    final hp = vals['holding_picture'];
    if (hp is String && hp.isNotEmpty) vals['holding_picture'] = resolveShowPath(hp, baseDir);
    for (final k in SlideLook.pathKeys) {
      final x = vals['slide_look.$k'];
      if (x is String && x.isNotEmpty) vals['slide_look.$k'] = resolveShowPath(x, baseDir);
    }
    return SettingsDraft._(vals);
  }

  /// A new show: the settings of [current] (the hall, the kit, the sync), no title.
  factory SettingsDraft.newShow({Show? current}) {
    final c = current ?? const Show();
    final root = jsonDecode(ShowFile.encode(Show(
      projector: c.projector,
      // 0.43.0: a new show chooses its sound by itself (Inclusia when connected, else the hall output) where the
      // current one plays to Inclusia; no sound, the laptop or the hall only stay; the show file's own choice, never
      // the app's
      audio: AudioConfig(
          output: switch (c.audio.fileOutput) {
            AudioOutput.hub => AudioOutput.auto,
            final o => o,
          },
          channels: c.audio.fileChannels ?? c.audio.channels,
          extra: {
            if (c.audio.laptopOutput != null) AudioConfig.laptopOutputKey: c.audio.laptopOutput,
            if (c.audio.hallOutput != null) AudioConfig.hallOutputKey: c.audio.hallOutput,
            // 0.49.0 (item 33): the hall's sound card and its routes
            if (c.audio.extra[CardOutputConfig.key] != null) CardOutputConfig.key: c.audio.extra[CardOutputConfig.key],
          }),
      // 0.49.0 (P15, item 25): a new show finds Inclusia by itself
      kitAuto: true,
      sync: c.sync,
      schedule: ScheduleConfig(armMin: c.schedule.armMin),
      holdingPicture: c.holdingPicture,
      cueTargets: c.cueTargets,
      holdingSlide: c.holdingSlide,
      slideLook: c.slideLook,
    ))) as Map<String, Object?>;
    // 0.32.0 (P11x): a show with a venue gives the new show its venue, not the settings the venue
    // filled (they stay the venue's: read through, never written into the show file).
    final sv = c.venue;
    if (sv != null) {
      root['venue'] = sv.id;
      final defaults = jsonDecode(ShowFile.encode(const Show())) as Map<String, Object?>;
      for (final k in sv.fromVenue) {
        if (k == 'cue_targets') {
          final t = root['cue_targets'];
          if (t is Map<String, Object?>) {
            for (final name in sv.venue?.cueTargets.keys ?? const <String>[]) {
              t.remove(name);
            }
            if (t.isEmpty) root.remove('cue_targets');
          }
          continue;
        }
        final parts = k.split('.');
        Object? m = root, dm = defaults;
        for (final x in parts.take(parts.length - 1)) {
          m = m is Map ? m[x] : null;
          dm = dm is Map ? dm[x] : null;
        }
        if (m is Map) {
          final dv = dm is Map ? dm[parts.last] : null;
          if (dv == null) {
            m.remove(parts.last);
          } else {
            m[parts.last] = dv;
          }
        }
      }
    }
    // 0.54.2 (2026-11-12): a new show without a T (none in the current show, none from its venue) starts
    // with [defaultPresentationMs]; a T the current show or its venue gives stays as it was.
    final sync = root['sync'];
    if (sync is Map && sync['presentation_ms'] == 0 && !(sv?.fromVenue.contains('sync.presentation_ms') ?? false)) {
      sync['presentation_ms'] = defaultPresentationMs;
    }
    final d = SettingsDraft.fromRoot(root, baseDir: c.baseDir);
    // Every value is new for a new file: nothing counts as "unchanged".
    final fresh = SettingsDraft._(const {});
    fresh._cur.addAll(d._cur);
    return fresh;
  }

  /// The settings the dialog edits, as `key` or `object.key` of the show file.
  static const fields = [
    'title', 'projector.screen', 'projector.fullscreen', 'audio.output', 'audio.channels', 'kit.url', 'sync.presentation_ms', //
    // 0.42.1: the laptop output of a rehearsal by its name (absent = none: audio.output "laptop" then takes a
    // headphone output, else the speakers).
    'audio.laptop_output',
    // 0.43.0: the hall output by its Windows name (absent = Windows' default output) for audio.output "auto"
    // (without Inclusia) and "hall".
    'audio.hall_output',
    // 0.49.0 (P15, item 33): the multichannel sound card (an object: id, name, outputs, mask, bits, routes). Absent
    // (null) = none (the venue's, else no card chosen).
    'audio.card',
    'sync.projector_lag_ms', 'schedule.date', 'schedule.arm_min', 'holding_picture', 'holding_slide.on',
    // The projector's PJLink control (P6): an empty host = none (the `pjlink` object is removed).
    'projector.pjlink.host', 'projector.pjlink.port', 'projector.pjlink.password', 'projector.pjlink.power_on_at_arm',
    // 0.49.0 (P15, item 26a): the projector display's EDID identity next to its number (an object: name, maker, product,
    // serial). Absent (null) = none (the number alone, as before).
    'projector.screen_id',
    // 0.21.0 (P11j): the automatic announcements (Show day: before a timed start; Playback: in an
    // intermission, after the last film). Absent (null) = off.
    ...announceFields,
    // 0.24.0 (P11o, U16): the broadcast names follow each film between films. Absent (null) = on.
    'auto_broadcast_names',
    // 0.46.2 (P12s): do not write Inclusia's profile (rehearsals, tests). Absent (null) = off.
    'no_kit_profile_write',
    // 0.57.1 (I): what places a film leaves idle carry ("ident" or "off"). Absent (null) = the idents.
    'idle_channels',
    // 0.57.2 (N): the names may restart every broadcast between films (nothing loaded, the USB silent). Absent (null) = on.
    'names_restart_when_quiet',
    // 0.57.4 (T): test sound (the idents) on the holding picture. Absent (null) = on.
    'holding_idents',
    // 0.57.3 (Q2): the projector display's rate follows each film ("per_film") or never changes ("off"). Absent = per film.
    'display_rate',
    // 0.27.0 (P11s, ADR-0022): the names' venue and the festival's language. Absent (null) = the rules'.
    ...namesFields,
    // 0.30.0 (P11v, ADR-0023): the laptop encodes the phone streams the hub cannot. Absent (null) = off.
    laptopEncoderKey,
    // 0.31.0 (P11w, ADR-0025): the phone streams' quality (absent = auto) and how many Inclusia encodes
    // itself (absent = Inclusia's own), sent with the film audio plan.
    ...planFields,
    // 0.53.0 (P20): the hall's line out (the hall row: follow the film, a mono PA, the level). Absent (null) = follow,
    // stereo, the build's level.
    ...hallLineFields,
    // 0.32.0 (P11x, ADR-0027): the venue the show uses (its id in the venue library). Absent (null) =
    // none: the show file's own settings.
    'venue',
    // 0.44.0 (P12m): the festival's look on the player's slides. Absent (null) = the venue's, else the player's.
    ...lookFields,
  ];

  /// The look's settings (0.44.0): the pictures' paths, the colours as typed (`#RRGGBB`), the scrim (%).
  static const lookFields = [
    'slide_look.logo', 'slide_look.background_picture', 'slide_look.background', 'slide_look.text', 'slide_look.accent', //
    'slide_look.scrim',
  ];

  /// The film audio plan's settings (0.31.0): absent (null) = auto, Inclusia's own K.
  static const planFields = ['phone_quality', 'hub_encode_max'];

  /// The hall's line out (0.53.0, `hall_line_out`, film_names.dart's hallLineOf()): absent (null) = the default.
  /// 0.54.0 (P24): `hall_line_out.pair`, the 16-channel card's layout (film_proposal.dart's hallPairWayOf()).
  static const hallLineFields = ['hall_line_out.follow', 'hall_line_out.mono', 'hall_line_out.level_db', 'hall_line_out.pair'];

  /// The names' settings (0.27.0): absent (null or empty) = the rules' (Cinema, Greek).
  static const namesFields = ['names.venue', 'names.festival_language'];

  /// The automatic announcements' switches (0.21.0).
  static const announceFields = ['announcements.before_start', 'announcements.intermission', 'announcements.end'];

  final Map<String, Object?> _orig;
  final Map<String, Object?> _cur;

  Object? operator [](String field) => _cur[field];

  void set(String field, Object? value) {
    if (!fields.contains(field)) throw ArgumentError('not a setting: $field');
    _cur[field] = value;
  }

  /// Every value as the show file nests them (`{"sync": {"presentation_ms": 500}, ...}`).
  Map<String, Object?> get values => _nest(fields);

  /// Only what differs from the start (for Show settings and Save as).
  Map<String, Object?> get changes =>
      _nest([for (final f in fields) if (!_orig.containsKey(f) || jsonEncode(_orig[f]) != jsonEncode(_cur[f])) f]);

  bool get dirty => changes.isNotEmpty;

  /// [field] differs from the start (0.20.0: the Settings window marks it and its group).
  bool changed(String field) => !_orig.containsKey(field) || jsonEncode(_orig[field]) != jsonEncode(_cur[field]);

  Map<String, Object?> _nest(Iterable<String> which) {
    final out = <String, Object?>{};
    final host = _cur['projector.pjlink.host'];
    final noPjlink = host == null || (host is String && host.trim().isEmpty);
    for (final f in which) {
      // A show without a holding slide gets none written until the operator turns it on (P4).
      if (f == 'holding_slide.on' && _cur[f] != true && _orig[f] == null) continue;
      // 0.21.0: a switch the file does not have and nobody set is not written (the old files stay).
      if (announceFields.contains(f) && _cur[f] == null) continue;
      if (f == 'auto_broadcast_names' && _cur[f] == null) continue;
      if (f == 'no_kit_profile_write' && _cur[f] == null) continue;
      if (f == 'idle_channels' && _cur[f] == null) continue;
      if (f == 'names_restart_when_quiet' && _cur[f] == null) continue;
      if (f == 'holding_idents' && _cur[f] == null) continue;
      if (f == 'display_rate' && _cur[f] == null) continue;
      if (f == laptopEncoderKey && _cur[f] == null) continue;
      if (f == 'projector.screen_id' && _cur[f] == null) {
        // no identity: one the file had is removed
        if (_orig[f] != null) ((out['projector'] ??= <String, Object?>{}) as Map<String, Object?>)['screen_id'] = deleteKey;
        continue;
      }
      if (f == 'audio.card' && _cur[f] == null) {
        // no card: a card the file had is removed
        if (_orig[f] != null) ((out['audio'] ??= <String, Object?>{}) as Map<String, Object?>)['card'] = deleteKey;
        continue;
      }
      if (f == 'venue' && (_cur[f] == null || (_cur[f] is String && (_cur[f] as String).isEmpty))) {
        // no venue: a key the file had is removed
        if (_orig[f] != null) out[f] = deleteKey;
        continue;
      }
      if (lookFields.contains(f) && (_cur[f] == null || (_cur[f] is String && (_cur[f] as String).trim().isEmpty))) {
        // not set: a key the file had is removed (the venue's, else the player's own)
        if (_orig[f] != null) ((out['slide_look'] ??= <String, Object?>{}) as Map<String, Object?>)[f.split('.').last] = deleteKey;
        continue;
      }
      if (hallLineFields.contains(f) && _cur[f] == null) {
        // the default: a key the file had is removed
        if (_orig[f] != null) ((out['hall_line_out'] ??= <String, Object?>{}) as Map<String, Object?>)[f.split('.').last] = deleteKey;
        continue;
      }
      if (planFields.contains(f) && _cur[f] == null) {
        // auto / Inclusia's own: a key the file had is removed
        if (_orig[f] != null) out[f] = deleteKey;
        continue;
      }
      if (namesFields.contains(f) && (_cur[f] == null || (_cur[f] is String && (_cur[f] as String).trim().isEmpty))) {
        // an empty venue or language: the rules' (a key the file had is removed)
        if (_orig[f] != null) ((out['names'] ??= <String, Object?>{}) as Map<String, Object?>)[f.split('.').last] = deleteKey;
        continue;
      }
      if (f.startsWith('projector.pjlink.') && noPjlink) {
        // No host: no PJLink; one the file had is removed (with its other keys).
        if (_orig['projector.pjlink.host'] != null) {
          ((out['projector'] ??= <String, Object?>{}) as Map<String, Object?>)['pjlink'] = deleteKey;
        }
        continue;
      }
      final parts = f.split('.');
      var m = out;
      for (final k in parts.take(parts.length - 1)) {
        m = (m[k] ??= <String, Object?>{}) as Map<String, Object?>;
      }
      // An empty password field: no password.
      final v = _cur[f];
      m[parts.last] = f == 'projector.pjlink.password' && v is String && v.isEmpty ? null : v;
    }
    return out;
  }

  /// Every problem, named by its field (`sync.presentation_ms: ...`); empty = it can be saved.
  List<String> get problems {
    final root = jsonDecode(ShowFile.encode(const Show())) as Map<String, Object?>;
    return ShowFile.settingsProblems(EditSettings(values).applyTo(root));
  }

  String? problemFor(String field) {
    for (final p in problems) {
      if (p.startsWith('$field:')) return p;
    }
    return null;
  }
}

// ---- helpers ---------------------------------------------------------------------------------------

Map<String, Object?> _copy(Map<String, Object?> m) => _copyValue(m) as Map<String, Object?>;

/// [m] without its null values and [deleteKey]s (a new `projector.pjlink` object, P6).
Map<String, Object?> _withoutNulls(Map<Object?, Object?> m) =>
    {for (final e in m.entries) if (e.value != null && !identical(e.value, deleteKey)) '${e.key}': e.value};

Object? _copyValue(Object? v) => switch (v) {
      Map() => <String, Object?>{for (final e in v.entries) '${e.key}': _copyValue(e.value)},
      List() => <Object?>[for (final x in v) _copyValue(x)],
      _ => v,
    };

List<Map<String, Object?>> _items(Map<String, Object?> root) {
  final items = root['items'] ??= <Object?>[];
  if (items is! List || items.any((i) => i is! Map<String, Object?>)) {
    throw ShowFileException(['items: must be a list of objects']);
  }
  // The list itself stays the root's, so changes to it are the root's.
  return _ItemList(items);
}

int _indexOf(List<Map<String, Object?>> items, String id) {
  final i = items.indexWhere((it) => it['id'] == id);
  if (i < 0) throw ShowFileException(['items: no item "$id" (was the file changed?)']);
  return i;
}

/// [m] for the show log: every [deleteKey], at any depth, as null (0.49.0: clearing the projector's address wrote
/// `{"projector": {"pjlink": deleteKey}}`, which JSON could not encode: show_edit unwritable).
Map<String, Object?> _loggable(Map<String, Object?> m) => {for (final e in m.entries) e.key: _loggableValue(e.value)};

Object? _loggableValue(Object? v) => switch (v) {
      _ when identical(v, deleteKey) => null,
      Map() => <String, Object?>{for (final e in v.entries) '${e.key}': _loggableValue(e.value)},
      List() => <Object?>[for (final x in v) _loggableValue(x)],
      _ => v,
    };

/// The root's item list seen as maps.
class _ItemList extends ListBase<Map<String, Object?>> {
  _ItemList(this._list);

  final List<Object?> _list;

  @override
  int get length => _list.length;

  @override
  set length(int n) => _list.length = n;

  @override
  Map<String, Object?> operator [](int i) => _list[i] as Map<String, Object?>;

  @override
  void operator []=(int i, Map<String, Object?> v) => _list[i] = v;

  @override
  void add(Map<String, Object?> element) => _list.add(element);

  @override
  void insert(int index, Map<String, Object?> element) => _list.insert(index, element);

  @override
  Map<String, Object?> removeAt(int index) => _list.removeAt(index) as Map<String, Object?>;
}
