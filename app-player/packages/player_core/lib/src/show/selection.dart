// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The playlist's multi-selection (0.16.0, P11e, the design notes of the player "Version 0.16.0 (P11e)"):
/// Shift+click and Shift+Up/Down select a range from the anchor, Ctrl+click adds or takes out one
/// item, Ctrl+A selects every item. The engine keeps its one selected item (the focus: Enter, E, T
/// act on it); this value adds the others, by id, so they follow the items when the list changes.
library;

import 'show.dart';

class PlaylistSelection {
  const PlaylistSelection({this.ids = const {}, this.anchor});

  /// The selected items' ids; empty (or one) = only the engine's selected item.
  final Set<String> ids;

  /// Where a range starts (Shift): the item selected before the first Shift.
  final String? anchor;

  static const single = PlaylistSelection();

  /// More than one item is selected.
  bool get multi => ids.length > 1;

  /// The selected items' places in [items], in playlist order; just [focus] when only one.
  List<int> indexes(List<ShowItem> items, int focus) {
    if (!multi) return focus >= 0 && focus < items.length ? [focus] : const [];
    return [
      for (var i = 0; i < items.length; i++)
        if (ids.contains(items[i].id)) i,
    ];
  }

  /// The selected ids in playlist order (just the focus' when only one).
  List<String> orderedIds(List<ShowItem> items, int focus) => [for (final i in indexes(items, focus)) items[i].id];

  /// Shift+click or Shift+Up/Down to [to]: the items from the anchor (the focus when there is
  /// none yet) to [to].
  PlaylistSelection range(List<ShowItem> items, int focus, int to) {
    if (items.isEmpty) return single;
    final f = focus.clamp(0, items.length - 1);
    final t = to.clamp(0, items.length - 1);
    final a = anchor != null && items.any((i) => i.id == anchor) ? anchor! : items[f].id;
    final ai = items.indexWhere((i) => i.id == a);
    final lo = ai < t ? ai : t, hi = ai < t ? t : ai;
    return PlaylistSelection(ids: {for (var i = lo; i <= hi; i++) items[i].id}, anchor: a);
  }

  /// Ctrl+click on [i]: added, or taken out when it is in (the focus then moves to [focusAfter]).
  PlaylistSelection toggle(List<ShowItem> items, int focus, int i) {
    if (i < 0 || i >= items.length) return this;
    final cur = multi ? {...ids} : {if (focus >= 0 && focus < items.length) items[focus].id};
    final id = items[i].id;
    if (!cur.remove(id)) cur.add(id);
    return cur.length < 2 ? single : PlaylistSelection(ids: cur, anchor: id);
  }

  /// Where the focus goes after [toggle] of [i]: [i] when it is selected now, else the selected
  /// item nearest to it.
  int focusAfter(List<ShowItem> items, int i) {
    final sel = multi ? indexes(items, i) : const <int>[];
    if (sel.isEmpty || sel.contains(i)) return i;
    var best = sel.first;
    for (final j in sel) {
      if ((j - i).abs() < (best - i).abs()) best = j;
    }
    return best;
  }

  /// Ctrl+A: every item.
  PlaylistSelection all(List<ShowItem> items, int focus) =>
      items.length < 2 ? single : PlaylistSelection(ids: {for (final i in items) i.id}, anchor: items[focus.clamp(0, items.length - 1)].id);

  /// After the list or the focus changed: ids gone from [items] dropped; a focus outside the
  /// selection (a plain click, Up, Down, an edit that selected another item) ends it.
  PlaylistSelection pruned(List<ShowItem> items, int focus) {
    if (!multi) return single;
    if (focus < 0 || focus >= items.length || !ids.contains(items[focus].id)) return single;
    final left = {
      for (final i in items)
        if (ids.contains(i.id)) i.id,
    };
    if (left.length < 2) return single;
    return left.length == ids.length ? this : PlaylistSelection(ids: left, anchor: anchor);
  }

  @override
  bool operator ==(Object other) =>
      other is PlaylistSelection && other.anchor == anchor && other.ids.length == ids.length && other.ids.containsAll(ids);

  @override
  int get hashCode => Object.hash(anchor, Object.hashAllUnordered(ids));
}
