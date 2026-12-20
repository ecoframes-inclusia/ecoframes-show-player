// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// The edits of 0.33.0 (P11y, the design notes of the player "Version 0.33.0 (P11y)"): the items as a pre-show
// expansion makes them, and items read from a playlist file. Part of show_editing.dart (one family of
// edits).
part of 'show_editing.dart';

/// The playlist as a pre-show expansion made it ([expandPreShows]): the items replaced as a whole (the
/// items marked `from_template` made again, the template's cues on their features). The engine's lock
/// still holds: a loaded film that would change or go makes the edit refused (the app tries again).
class ReplaceItems extends ShowEdit {
  const ReplaceItems(this.items, {this.why = 'pre_show'});

  final List<Map<String, Object?>> items;

  /// Why (the log): `pre_show`.
  final String why;

  @override
  String get kind => 'items';

  @override
  Map<String, Object?> toLog() => {'why': why, 'items': [for (final it in items) it['id']]};

  @override
  Map<String, Object?> applyTo(Map<String, Object?> root, {String? baseDir}) {
    final out = _copy(root);
    out['items'] = [for (final it in items) _copy(it)];
    return out;
  }
}

/// Items read from a playlist file (M3U, XSPF, PLS, ASX), each with a new unique id, inserted [at]
/// (null = at the end). Absolute film paths are written relative to the show file's folder when inside it.
class AddItems extends ShowEdit {
  const AddItems(this.items, {this.at, this.source = ''});

  final List<Map<String, Object?>> items;
  final int? at;

  /// The file they came from (the log).
  final String source;

  @override
  String get kind => 'add';

  @override
  Map<String, Object?> toLog() => {'source': source, 'n': items.length, 'at': at};

  @override
  Map<String, Object?> applyTo(Map<String, Object?> root, {String? baseDir}) {
    final out = _copy(root);
    final list = _items(out);
    final taken = {for (final it in list) if (it['id'] is String) it['id'] as String};
    var pos = (at ?? list.length).clamp(0, list.length);
    for (final it in items) {
      final m = _copy(it);
      String? id = m['id'] is String && RegExp(r'^[A-Za-z0-9_-]{1,40}$').hasMatch(m['id'] as String) ? m['id'] as String : null;
      if (id == null || taken.contains(id)) {
        if (m['kind'] == 'intermission') {
          id = 'intermission';
          for (var n = 2; taken.contains(id); n++) {
            id = 'intermission-$n';
          }
        } else {
          id = newItemId('${m['film'] ?? 'item'}', taken);
        }
      }
      final newId = id!;
      m['id'] = newId;
      taken.add(newId);
      final f = m['film'];
      if (f is String && f.isNotEmpty) m['film'] = showRelativePath(f, baseDir);
      list.insert(pos++, m);
    }
    return out;
  }
}
