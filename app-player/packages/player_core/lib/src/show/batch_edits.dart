// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// The edits of 0.16.0 (P11e, the design notes of the player "Version 0.16.0 (P11e)"): keys of several items
// changed in one write (one Ctrl+Z), the end action of a multi-selection, Auto-play all, and the
// overlap of a split film's part. Part of show_editing.dart (one family of edits).
part of 'show_editing.dart';

/// Keys of several items changed at once, as [EditItem] each, in one write of the show file (and
/// one undo: [EditResult.undo]). Used by the Edit panel for a multi-selection, Auto-play all and a
/// change offered to every part of a split film.
class EditItems extends ShowEdit {
  EditItems(this.changes) {
    if (changes.values.any((c) => c.containsKey('id'))) throw ArgumentError('an item\'s id does not change in the editor');
  }

  /// The changes by item id, in the order they are written.
  final Map<String, Map<String, Object?>> changes;

  @override
  String get kind => 'items';

  @override
  Map<String, Object?> toLog() => {
    'items': {for (final e in changes.entries) e.key: _loggable(e.value)},
  };

  @override
  Map<String, Object?> applyTo(Map<String, Object?> root, {String? baseDir}) {
    var out = root;
    for (final e in changes.entries) {
      out = EditItem(e.key, e.value).applyTo(out, baseDir: baseDir);
    }
    return identical(out, root) ? _copy(root) : out;
  }
}

/// What a change of several items' end action does: the edit (null when nothing changes), the
/// films it changes, the films that have it already, the intermissions left alone (an intermission
/// ends with GO or by itself: its own setting, not an end action), and the films that keep their
/// own because the item after them has a start time (Auto-play all only).
class EndActionPlan {
  const EndActionPlan(
    this.action, {
    this.changed = const [],
    this.same = const [],
    this.intermissions = const [],
    this.keptTimed = const [],
    this.lastId,
  });

  final List<String> changed;
  final List<String> same;
  final List<String> intermissions;
  final List<String> keptTimed;

  /// Auto-play all: the last item (it keeps its own end action).
  final String? lastId;

  /// The end action the plan sets.
  final EndAction action;

  EditItems? get edit => changed.isEmpty
      ? null
      : EditItems({
          for (final id in changed) id: {'end_action': action.json},
        });
}

/// The end action [a] for the items [ids] of [show] (a multi-selection in the Edit panel): every
/// film among them; intermissions are left alone.
EndActionPlan endActionPlan(Show show, Iterable<String> ids, EndAction a) {
  final want = ids.toSet();
  final changed = <String>[], same = <String>[], inter = <String>[];
  for (final it in show.items) {
    if (!want.contains(it.id)) continue;
    if (it.isIntermission) {
      inter.add(it.id);
    } else if (it.endAction == a) {
      same.add(it.id);
    } else {
      changed.add(it.id);
    }
  }
  return EndActionPlan(a, changed: changed, same: same, intermissions: inter);
}

/// Auto-play all (our question of 2026-10-04, how to play the list by itself): every film
/// ends with `next` (the next item starts at once), but the last item, which keeps its own end
/// action, and a film followed by an item with a start time, which keeps its own too (that item
/// starts at its time, not when the film before it ends). Intermissions keep their own end (GO or
/// by itself).
EndActionPlan autoPlayPlan(Show show) {
  final items = show.items;
  final changed = <String>[], same = <String>[], inter = <String>[], timed = <String>[];
  for (var i = 0; i < items.length - 1; i++) {
    final it = items[i];
    if (it.isIntermission) {
      inter.add(it.id);
    } else if (items[i + 1].startAt != null && it.endAction != EndAction.next) {
      timed.add(it.id);
    } else if (it.endAction == EndAction.next) {
      same.add(it.id);
    } else {
      changed.add(it.id);
    }
  }
  return EndActionPlan(
    EndAction.next,
    changed: changed,
    same: same,
    intermissions: inter,
    keptTimed: timed,
    lastId: items.isEmpty ? null : items.last.id,
  );
}

/// The overlap of a split film's part after the first (P11c): how much of the film before the cut
/// it plays again (its cut minus its in point); null for a first part or a film not split.
double? partOverlap(ShowItem it) {
  final cut = it.split?.cutS;
  if (cut == null || it.split!.part <= 1) return null;
  return ((cut - (it.inS ?? 0)) * 1000).round() / 1000;
}

/// The longest overlap the Edit panel takes (s).
const maxOverlapS = 60.0;

/// Why [text] is not an overlap (seconds, 0 to [maxOverlapS]), or null.
Msg? overlapProblem(String text) {
  final v = double.tryParse(text.trim().replaceAll(',', '.'));
  if (v == null) return const Msg('edit.overlap_number', 'The overlap is a number of seconds (for example 5 or 2.5).');
  if (v < 0 || v > maxOverlapS) {
    return Msg('edit.overlap_range', 'The overlap is 0 to ${maxOverlapS.round()} s.', {'max': maxOverlapS.round()});
  }
  return null;
}
