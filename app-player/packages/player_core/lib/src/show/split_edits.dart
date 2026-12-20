// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// The intermission edits of 0.14.0 (P11c, the design notes of the player "Version 0.14.0 (P11c)"): a film split
// into linked parts with an intermission between them, the parts joined again, an intermission
// added, and the exact undo of any of them. Part of show_editing.dart (one family of edits).
part of 'show_editing.dart';

/// The shortest part a split may leave (s): a cut closer to the start or the end is a slip.
const minPartS = 10.0;

/// The words of a part's title, Greek and English: `Film - Part 1/2`, `Film - Μέρος 1/2`.
String partTitle(String base, int part, int of, {String lang = 'en'}) =>
    '$base - ${lang == 'el' ? 'Μέρος' : 'Part'} $part/$of';

/// An intermission's default title in the operator's language.
String intermissionTitle({String lang = 'en'}) => lang == 'el' ? 'Διάλειμμα' : 'Intermission';

/// [title] is the generated title of part [part] of [of] (in either language): it may be made again
/// when the numbers change; any other title is the operator's own and stays.
bool isGeneratedPartTitle(String title, String base, int part, int of) =>
    title == partTitle(base, part, of) || title == partTitle(base, part, of, lang: 'el');

/// Why the film [item] cannot be split at [cutS] (each part at least [minPartS] long), or null.
/// [duration]: the film's length when known.
Msg? splitProblem(ShowItem item, double cutS, {double? duration}) {
  if (item.isIntermission) return const Msg('split.intermission', 'An intermission has no film to split.');
  final start = item.inS ?? 0;
  final end = item.outS ?? duration;
  if (cutS < start + minPartS) {
    return Msg('split.too_early', 'Too close to the start: each part must be at least ${minPartS.round()} s long.',
        {'s': minPartS.round()});
  }
  if (end != null && cutS > end - minPartS) {
    return Msg('split.too_late', 'Too close to the end: each part must be at least ${minPartS.round()} s long.',
        {'s': minPartS.round()});
  }
  return null;
}

/// Where the part after a cut at [cutS] starts with [overlapS] seconds of overlap: [overlapS] earlier,
/// on a frame of [rate] (the frame starts there), never before [notBefore] (the film's in point).
double overlapInPoint(double cutS, double overlapS, {FrameRate? rate, double notBefore = 0}) {
  double t;
  if (rate == null) {
    t = ((cutS - overlapS) * 1000).round() / 1000;
  } else {
    final f = Timecode.frameAt(cutS + 1e-6, rate) - (overlapS * rate.num / rate.den).round();
    t = f <= 0 ? 0 : (Timecode.secondsOf(f, rate) * 1000 - 1e-6).ceil() / 1000;
  }
  return t < notBefore ? notBefore : t;
}

/// An intermission to insert with a split, or by itself (its `intermission` object and title).
class IntermissionPlan {
  const IntermissionPlan({this.config = const IntermissionConfig(), this.title});

  final IntermissionConfig config;

  /// null = [intermissionTitle] in the edit's language.
  final String? title;
}

/// The film [id] split at [cutS] (the out point convention: the frame on screen at the cut is the
/// last of the first part) into two linked parts, with an intermission between them unless
/// [intermission] is null. The first part keeps the id, the film, the timed start and the in point;
/// it ends at the cut with a fade of [fadeOutS] and then goes on to the intermission (end action
/// `next`; without an intermission `cue_next`: the second part waits for Play). The second part
/// starts [overlapS] before the cut with a fade of [fadeInS], and keeps the out point and the end
/// action. Both share the subtitles, the audio track and the frame rate. Splitting a part again
/// renumbers its group.
class SplitItem extends ShowEdit {
  const SplitItem(
    this.id, {
    required this.cutS,
    this.overlapS = 5,
    this.fadeOutS = 2,
    this.fadeInS = 2,
    this.rate,
    this.titleBefore,
    this.titleAfter,
    this.intermission = const IntermissionPlan(),
    this.lang = 'en',
  });

  final String id;
  final double cutS;
  final double overlapS;
  final double fadeOutS;
  final double fadeInS;

  /// The film's frame rate (the overlap on a frame); null = to the millisecond.
  final FrameRate? rate;

  /// The parts' titles; null = `<film> - Part k/n` in [lang].
  final String? titleBefore;
  final String? titleAfter;
  final IntermissionPlan? intermission;

  /// The operator's language for the made titles (`en`, `el`).
  final String lang;

  @override
  String get kind => 'split';

  @override
  Map<String, Object?> toLog() => {
        'id': id,
        'cut_s': cutS,
        'overlap_s': overlapS,
        'fade_out_s': fadeOutS,
        'fade_in_s': fadeInS,
        'intermission': intermission?.config.toJson(),
      };

  @override
  Map<String, Object?> applyTo(Map<String, Object?> root, {String? baseDir}) {
    final out = _copy(root);
    final items = _items(out);
    final i = _indexOf(items, id);
    final it = items[i];
    if (it['kind'] == ItemKind.intermission.json) throw ShowFileException(['$id: an intermission has no film to split']);
    final inS = _numOf(it['in_s']);
    final outS = _numOf(it['out_s']);
    if (cutS < (inS ?? 0) + minPartS || (outS != null && cutS > outS - minPartS)) {
      throw ShowFileException(['$id: the cut at $cutS s leaves a part shorter than ${minPartS.round()} s']);
    }
    final old = _splitOf(it);
    final group = old?.group ?? id;
    final k = old?.part ?? 1;
    final n = old?.of ?? 1;
    final base = old?.title ?? _baseTitle(it);
    final ids = {for (final x in items) if (x['id'] is String) x['id'] as String};

    // The others of the group: one more part; the ones after this one a number further on.
    for (final x in items) {
      final s = _splitOf(x);
      if (s == null || s.group != group || identical(x, it)) continue;
      final np = s.part > k ? s.part + 1 : s.part;
      _renumber(x, s, np, n + 1);
    }

    final second = _copy(it);
    // The first part: to the cut, a fade out, then the intermission (or a wait for Play).
    it['out_s'] = cutS;
    _setFade(it, 'fade_out_s', fadeOutS);
    it['end_action'] = intermission != null ? EndAction.next.json : EndAction.cueNext.json;
    it['title'] = titleBefore ?? partTitle(base, k, n + 1, lang: lang);
    it['split'] = {..._splitExtra(it), 'group': group, 'part': k, 'of': n + 1, 'title': base, if (old?.cutS != null) 'cut_s': old!.cutS};

    // The second part: from the overlap before the cut, a fade in, the rest as the film had it.
    final in2 = overlapInPoint(cutS, overlapS, rate: rate, notBefore: inS ?? 0);
    final id2 = newItemId('$group-part${k + 1}', ids);
    ids.add(id2);
    second
      ..['id'] = id2
      ..['title'] = titleAfter ?? partTitle(base, k + 1, n + 1, lang: lang)
      ..['in_s'] = in2
      ..remove('start_at')
      ..remove('start_mode')
      ..['split'] = {..._splitExtra(second), 'group': group, 'part': k + 1, 'of': n + 1, 'title': base, 'cut_s': cutS};
    second.remove('fade_in_s');
    _setFade(second, 'fade_in_s', fadeInS);

    // The cues stay at the same moment of the film: on the part that plays it.
    final cues = it['cues'];
    if (cues is List && cues.isNotEmpty) {
      final first = <Object?>[], after = <Object?>[];
      for (final c in cues) {
        final at = c is Map ? CueAt.tryParse('${c['at']}') : null;
        if (c is! Map || at == null) {
          first.add(c);
          continue;
        }
        if (at.anchor == CueAnchor.beforeStart) {
          first.add(c);
        } else if (at.anchor == CueAnchor.end && at.offsetS == 0) {
          after.add(c);
        } else {
          final t = at.anchor == CueAnchor.start ? (inS ?? 0) + at.offsetS : (outS == null ? null : outS - at.offsetS);
          if (t == null) {
            // `end-S` of a film without an out point: its end is the second part's too.
            after.add(c);
          } else if (t < cutS) {
            first.add(at.anchor == CueAnchor.start ? c : _cueAtText(c, 'end-${_secs(cutS - t)}'));
          } else {
            after.add(at.anchor == CueAnchor.start ? _cueAtText(c, 'start+${_secs(t - in2)}') : c);
          }
        }
      }
      _putCues(it, first);
      _putCues(second, after);
    }

    var at = i + 1;
    final plan = intermission;
    if (plan != null) {
      final iid = newItemId('$group-intermission', ids);
      items.insert(at++, _intermissionJson(iid, plan, lang));
    }
    items.insert(at, second);
    return out;
  }
}

/// The part [id] joined with the next part of its film (JOIN PARTS): the first one plays on to the
/// second one's out point and takes its fade out, end action and cues; the second part and the
/// intermissions between the two leave the list. With one part left the film is one film again: no
/// `split`, its own title back (unless the operator renamed the part).
class JoinParts extends ShowEdit {
  const JoinParts(this.id);

  final String id;

  @override
  String get kind => 'join';

  @override
  Map<String, Object?> toLog() => {'id': id};

  @override
  Map<String, Object?> applyTo(Map<String, Object?> root, {String? baseDir}) {
    final out = _copy(root);
    final items = _items(out);
    final i = _indexOf(items, id);
    final a = items[i];
    final sa = _splitOf(a);
    if (sa == null) throw ShowFileException(['$id: not a part of a split film']);
    final j = items.indexWhere((x) {
      final s = _splitOf(x);
      return s != null && s.group == sa.group && s.part == sa.part + 1;
    });
    if (j < 0) throw ShowFileException(['$id: no part after it to join']);
    final b = items[j];
    final in1 = _numOf(a['in_s']) ?? 0;
    final cut = _numOf(a['out_s']);
    final in2 = _numOf(b['in_s']) ?? cut ?? 0;
    final out2 = _numOf(b['out_s']);

    // The cues, each at the same moment of the film as before.
    final cues = <Object?>[];
    for (final c in (a['cues'] is List ? a['cues'] as List : const [])) {
      final at = c is Map ? CueAt.tryParse('${c['at']}') : null;
      if (c is Map && at != null && at.anchor == CueAnchor.end && cut != null) {
        final t = cut - at.offsetS;
        cues.add(out2 == null ? _cueAtText(c, 'start+${_secs(t - in1)}') : _cueAtText(c, 'end-${_secs(out2 - t)}'));
      } else {
        cues.add(c);
      }
    }
    for (final c in (b['cues'] is List ? b['cues'] as List : const [])) {
      final at = c is Map ? CueAt.tryParse('${c['at']}') : null;
      if (c is Map && at != null && at.anchor == CueAnchor.start) {
        cues.add(_cueAtText(c, 'start+${_secs(in2 + at.offsetS - in1)}'));
      } else if (c is Map && at != null && at.anchor == CueAnchor.beforeStart) {
        continue; // a part after the first has no timed start
      } else {
        cues.add(c);
      }
    }
    _putCues(a, cues);
    if (out2 == null) {
      a['out_s'] = null;
    } else {
      a['out_s'] = out2;
    }
    a.remove('fade_out_s');
    if (b['fade_out_s'] != null) a['fade_out_s'] = b['fade_out_s'];
    a['end_action'] = b['end_action'] ?? EndAction.holding.json;

    // The second part and the intermissions between the two go.
    final lo = i < j ? i : j, hi = i < j ? j : i;
    final gone = <Map<String, Object?>>[
      b,
      for (var x = lo + 1; x < hi; x++)
        if (items[x]['kind'] == ItemKind.intermission.json) items[x],
    ];
    for (final g in gone) {
      items.removeAt(items.indexWhere((x) => identical(x, g)));
    }
    // The group: one part fewer.
    final n = sa.of - 1;
    for (final x in items) {
      final s = _splitOf(x);
      if (s == null || s.group != sa.group) continue;
      if (n <= 1) {
        x.remove('split');
        final t = x['title'];
        if (t is String && (isGeneratedPartTitle(t, s.title, s.part, s.of) || t.isEmpty)) x['title'] = s.title;
      } else {
        _renumber(x, s, s.part > sa.part + 1 ? s.part - 1 : s.part, n);
      }
    }
    return out;
  }
}

/// An intermission item added to the playlist at [at] (null = after the end).
class AddIntermission extends ShowEdit {
  const AddIntermission({this.at, this.plan = const IntermissionPlan(), this.lang = 'en'});

  final int? at;
  final IntermissionPlan plan;
  final String lang;

  @override
  String get kind => 'add_intermission';

  @override
  Map<String, Object?> toLog() => {'at': at, 'intermission': plan.config.toJson()};

  @override
  Map<String, Object?> applyTo(Map<String, Object?> root, {String? baseDir}) {
    final out = _copy(root);
    final items = _items(out);
    final ids = {for (final x in items) if (x['id'] is String) x['id'] as String};
    final it = _intermissionJson(newItemId('intermission', ids), plan, lang);
    items.insert((at ?? items.length).clamp(0, items.length), it);
    return out;
  }
}

/// Items put back as they were (Ctrl+Z after a split, a join or an added intermission): [restore]
/// replaces the items of those ids in place, [remove] takes items out, then [insert] puts items back
/// at their old places. Made by [EditResult.undo].
class RestoreItems extends ShowEdit {
  const RestoreItems({this.restore = const {}, this.remove = const {}, this.insert = const [], this.what = '', this.order, this.top});

  final Map<String, Map<String, Object?>> restore;
  final Set<String> remove;
  final List<(int, Map<String, Object?>)> insert;

  /// 0.50.0 (P16, item 23e): the items' ids in the order to put back (null: the order stays).
  final List<String>? order;

  /// 0.50.0 (P16, item 23e): the file's top-level keys the edit changed, with their values before it ([deleteKey]: the
  /// edit added the key); null: the settings stay. The engine checks them as an [EditSettings] (the outputs, the venue).
  final Map<String, Object?>? top;

  /// What is undone (the edit's kind), for the log.
  final String what;

  @override
  String get kind => 'undo';

  @override
  Map<String, Object?> toLog() => {
        'undo': what,
        'restore': restore.keys.toList(),
        'remove': remove.toList(),
        'insert': [for (final x in insert) x.$2['id']],
        if (order != null) 'order': order,
        if (top != null) 'settings': [...top!.keys],
      };

  @override
  Map<String, Object?> applyTo(Map<String, Object?> root, {String? baseDir}) {
    final out = _copy(root);
    final items = _items(out);
    for (var i = 0; i < items.length; i++) {
      final r = restore[items[i]['id']];
      if (r != null) items[i] = _copy(r);
    }
    for (final id in remove) {
      final i = items.indexWhere((x) => x['id'] == id);
      if (i >= 0) items.removeAt(i);
    }
    final sorted = [...insert]..sort((a, b) => a.$1.compareTo(b.$1));
    for (final (at, it) in sorted) {
      if (items.any((x) => x['id'] == it['id'])) continue;
      items.insert(at.clamp(0, items.length), _copy(it));
    }
    // 0.50.0 (P16, item 23e): the playlist's order as it was (a move by drag, Alt+arrows, Play next); ids it does not
    // name go after the named ones, in their order now (the engine's _orderMoves counts the same)
    if (order != null) {
      int at(Map<String, Object?> x) {
        final i = order!.indexOf('${x['id']}');
        return i < 0 ? order!.length : i;
      }

      final was = [...items];
      final sortedItems = [...items]..sort((a, b) {
          final c = at(a).compareTo(at(b));
          return c != 0 ? c : was.indexOf(a).compareTo(was.indexOf(b));
        });
      items
        ..clear()
        ..addAll(sortedItems);
    }
    // 0.50.0 (P16, item 23e): the show's own settings the edit changed, as they were ([deleteKey]: a key it added goes)
    final top = this.top;
    if (top != null) {
      for (final e in top.entries) {
        if (e.key == 'items') continue;
        if (identical(e.value, deleteKey)) {
          out.remove(e.key);
        } else {
          out[e.key] = _copyValue(e.value);
        }
      }
    }
    return out;
  }
}

// ---- helpers -------------------------------------------------------------------------------------------

double? _numOf(Object? v) => v is num ? v.toDouble() : null;

SplitInfo? _splitOf(Map<String, Object?> it) {
  final s = it['split'];
  if (s is! Map) return null;
  final g = s['group'], p = s['part'], o = s['of'];
  if (g is! String || p is! int || o is! int) return null;
  return SplitInfo(group: g, part: p, of: o, title: s['title'] is String ? s['title'] as String : '', cutS: _numOf(s['cut_s']));
}

/// The keys of `split` this app does not know, kept.
Map<String, Object?> _splitExtra(Map<String, Object?> it) {
  final s = it['split'];
  if (s is! Map) return const {};
  return {for (final e in s.entries) if (!const {'group', 'part', 'of', 'title', 'cut_s'}.contains(e.key)) '${e.key}': e.value};
}

void _renumber(Map<String, Object?> x, SplitInfo s, int part, int of) {
  final t = x['title'];
  if (t is String && isGeneratedPartTitle(t, s.title, s.part, s.of)) {
    final el = t == partTitle(s.title, s.part, s.of, lang: 'el');
    x['title'] = partTitle(s.title, part, of, lang: el ? 'el' : 'en');
  }
  final m = x['split'] as Map;
  m['part'] = part;
  m['of'] = of;
}

/// The film's title before a split: its title, else its file name without the extension.
String _baseTitle(Map<String, Object?> it) {
  final t = it['title'];
  if (t is String && t.isNotEmpty) return t;
  final name = fileName('${it['film'] ?? ''}');
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}

void _setFade(Map<String, Object?> it, String key, double s) {
  if (s > 0) {
    it[key] = s;
  } else {
    it.remove(key);
  }
}

Map<String, Object?> _intermissionJson(String id, IntermissionPlan plan, String lang) => {
      'id': id,
      'kind': ItemKind.intermission.json,
      'title': plan.title ?? intermissionTitle(lang: lang),
      'intermission': plan.config.toJson(),
    };

void _putCues(Map<String, Object?> it, List<Object?> cues) {
  if (cues.isEmpty) {
    it.remove('cues');
  } else {
    it['cues'] = cues;
  }
}

Map<String, Object?> _cueAtText(Map<Object?, Object?> c, String at) => {for (final e in c.entries) '${e.key}': e.value, 'at': at};

/// Seconds as a cue writes them: `90`, `90.5`, `0.042`.
String _secs(double s) {
  final v = ((s < 0 ? 0 : s) * 1000).round() / 1000;
  return v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';
}
