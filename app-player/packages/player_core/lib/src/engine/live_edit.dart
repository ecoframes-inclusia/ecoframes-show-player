// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.5 (2026-11-25 02:0x: "all changes in setup or rehearsal applied without stopping the videos, e.g.
/// what happens next, subtitles"): what an edit changed and when it takes effect, for the show log's `live_edit` line.
///
/// Every edit goes into the show file and the engine at once ([ShowEngine.applyEdit]); what the loaded film does with it:
///  - **live**: on the film now, with no stop, no reload, no gap: its subtitles (files, tracks, on/off, delay, the
///    looks), its out point (mpv's `end`; within 1 s of the position: from the next load), its end action and what
///    comes next (read when it ends), its title and notes, the playlist's order and the other items, the scheduler's
///    timed starts, a new holding picture while it shows;
///  - **next_load**: the loaded film's own start (in point, fades, its sound and languages, its cues, its audio
///    track): they shape how it is loaded, so they apply at its next cue (or Apply now, which stops it briefly);
///  - **next_item**: an item that is not loaded: it plays with the change when it comes.
library;

import '../show/show.dart';
import '../show/show_file.dart';

/// The keys of the loaded film that reach it while it plays (the rest: at its next load).
const liveItemKeys = {'title', 'subtitles', 'sub_bottom', 'sub_top', 'out_s', 'end_action', 'notes', 'note', 'next'};

/// The keys of an armed film (waiting for its timed start) that also reach it now: the scheduler plans its start again.
const liveArmedKeys = {'start_at', 'start_mode'};

/// The show settings that reach the loaded film or the screen now (the rest: the next film, or refused while a film
/// is loaded, as the projector and the sound output).
const liveShowKeys = {
  'title', 'subtitle_style', 'holding_picture', 'holding_slide', 'slide_look', 'cue_targets', 'announcements', 'schedule',
  'kit', 'osc_in', 'layout', 'venue', 'blackout_keeps_sound', 'idle_channels', 'holding_idents', 'names_restart_when_quiet',
};

/// One line of a `live_edit`: what changed ([keys]) of item [item] (null: the show's settings), and when it applies
/// ('live', 'next_load', 'next_item').
typedef LiveEdit = ({String? item, String? title, List<String> keys, String applied});

Map<String, Object?> _item(ShowItem it) => ShowFile.encodeItem(it);

bool _same(Object? a, Object? b) {
  if (a is Map && b is Map) return a.length == b.length && a.keys.every((k) => b.containsKey(k) && _same(a[k], b[k]));
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_same(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

List<String> _changed(Map<String, Object?> a, Map<String, Object?> b) =>
    [for (final k in {...a.keys, ...b.keys}) if (!_same(a[k], b[k])) k]..sort();

/// What changed from [was] to [now], with [loadedId] the film on the projector (or cued), [armed] when it waits for its
/// timed start. Items added or removed: `added` / `removed` lines ('next_item'); a new order: `order`.
List<LiveEdit> liveEditsOf(Show was, Show now, {String? loadedId, bool armed = false}) {
  final out = <LiveEdit>[];
  final before = {for (final it in was.items) it.id: it};
  for (final it in now.items) {
    final b = before[it.id];
    if (b == null) {
      out.add((item: it.id, title: it.displayTitle, keys: const ['added'], applied: 'next_item'));
      continue;
    }
    final keys = _changed(_item(b), _item(it));
    if (keys.isEmpty) continue;
    if (it.id != loadedId) {
      out.add((item: it.id, title: it.displayTitle, keys: keys, applied: 'next_item'));
      continue;
    }
    final live = [for (final k in keys) if (liveItemKeys.contains(k) || (armed && liveArmedKeys.contains(k))) k];
    final later = [for (final k in keys) if (!live.contains(k)) k];
    if (live.isNotEmpty) out.add((item: it.id, title: it.displayTitle, keys: live, applied: 'live'));
    if (later.isNotEmpty) out.add((item: it.id, title: it.displayTitle, keys: later, applied: 'next_load'));
  }
  final ids = {for (final it in now.items) it.id};
  for (final b in was.items) {
    if (!ids.contains(b.id)) out.add((item: b.id, title: b.displayTitle, keys: const ['removed'], applied: 'next_item'));
  }
  final order = [for (final it in now.items) if (before.containsKey(it.id)) it.id];
  final kept = [for (final it in was.items) if (ids.contains(it.id)) it.id];
  if (!_same(order, kept)) out.add((item: null, title: null, keys: const ['order'], applied: 'live'));
  Map<String, Object?> top(Show s) => {...ShowFile.encodeRoot(s)}..remove('items');
  final keys = _changed(top(was), top(now));
  final live = [for (final k in keys) if (liveShowKeys.contains(k)) k];
  final later = [for (final k in keys) if (!live.contains(k)) k];
  if (live.isNotEmpty) out.add((item: null, title: null, keys: live, applied: 'live'));
  if (later.isNotEmpty) out.add((item: null, title: null, keys: later, applied: loadedId == null ? 'live' : 'next_load'));
  return out;
}

/// [edits] as the show log's data.
Map<String, Object?> liveEditData(List<LiveEdit> edits, {String? loadedId}) => {
      'loaded': ?loadedId,
      'changes': [
        for (final e in edits) {'item': ?e.item, 'title': ?e.title, 'keys': e.keys, 'applied': e.applied},
      ],
    };
