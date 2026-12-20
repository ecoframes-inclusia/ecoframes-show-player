// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, items 18 and 21): one item's readiness, from the same checks as the verdict (readiness.dart): the
/// pre-show checks of this item (their ids end with `:<item id>`: the film file, its sound, its subtitles, its
/// languages, its pre-show, its intermission), else the film's own check (Check film by itself, film_checks.dart).
/// The playlist's chip, the waiting screen's and the Inspector's summary say the same: Ready, or the first problem in
/// plain words (its full text and what to do in the tooltip).
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/day_strings.dart';
import '../../l10n/playlist_strings.dart' show FilmCheckBadgeWords;
import '../../ui/chips.dart';
import 'film_checks.dart';

/// One problem of an item.
class ItemProblem {
  const ItemProblem({required this.kind, required this.what, required this.todo, required this.fix, this.chip});

  /// The check's kind (its id before `:`): film, audio, subs, filmtracks, names, preshow, intermission ...
  final String kind;
  final String what;
  final String todo;

  /// To fix (a failed check, a film check's error); else to check (a warning).
  final bool fix;

  /// The chip's own words (the film check's), else the kind's.
  final String? chip;

  /// The Inspector's section where it is fixed.
  InspectorSection get section => switch (kind) {
        'audio' || 'filmtracks' || 'names' || 'promise' => InspectorSection.sound,
        'subs' || 'filmsubs' || 'subnorms' => InspectorSection.subtitles,
        'preshow' => InspectorSection.beforeFilm,
        'intermission' || 'intermission_picture' => InspectorSection.intermission,
        _ => InspectorSection.whatPlays,
      };
}

/// An item's readiness: its chip's words and tone, its problems.
class ItemReady {
  const ItemReady({required this.words, required this.tone, this.tooltip, this.problems = const []});

  final String words;
  final Tone tone;
  final String? tooltip;
  final List<ItemProblem> problems;

  bool get ready => tone == Tone.success;
}

/// [item]'s readiness now.
ItemReady itemReadiness(AppScope scope, ShowItem item) {
  final s = scope.strings;
  final dy = s.dy;
  final mine = [for (final r in scope.checks.results) if (r.id.endsWith(':${item.id}')) r];
  final problems = <ItemProblem>[
    for (final st in const [CheckStatus.fail, CheckStatus.warn])
      for (final r in mine)
        if (r.status == st)
          ItemProblem(
            kind: r.id.substring(0, r.id.indexOf(':')),
            what: '${s.msg(r.titleMsg)}: ${s.msg(r.detailMsg)}',
            todo: r.fixMsg == null ? '' : s.msg(r.fixMsg!),
            fix: st == CheckStatus.fail,
          ),
  ];
  // The film's own check (by itself when it was added), when the pre-show checks say nothing of it.
  final fc = item.isIntermission || item.film.isEmpty ? null : scope.filmChecks?.stateOf(scope.playback.state.show.resolve(item.film));
  // 0.56.5 (F05, our card of 2026-11-18): the operator read the check's notes and said Checked (or confirmed
  // Sound and languages): a quiet tick until the film or the notes change; errors never clear so
  final checked = fc != null &&
      fc.phase == FilmCheckPhase.done &&
      fc.badge == FilmCheckBadge.warnings &&
      fc.notesHash != null &&
      filmCheckOkOf(item, hash: fc.notesHash!, size: fc.size);
  if (!problems.any((p) => p.kind == 'film' || p.kind == 'audio' || p.kind == 'filmtracks') && fc != null && fc.phase == FilmCheckPhase.done && !checked) {
    if (fc.badge == FilmCheckBadge.problems || fc.badge == FilmCheckBadge.warnings) {
      final words = s.pl.checkBadge(
          fc.badge == FilmCheckBadge.problems ? FilmCheckBadgeWords.problems : FilmCheckBadgeWords.warnings, fc.errors, fc.warnings);
      problems.add(ItemProblem(
          kind: 'film', what: words, todo: s.pl.checkFilm, fix: fc.badge == FilmCheckBadge.problems, chip: dy.filmCheckChip(fc.errors, fc.warnings)));
    }
  }
  problems.sort((a, b) => (a.fix ? 0 : 1).compareTo(b.fix ? 0 : 1));
  if (problems.isNotEmpty) {
    final p = problems.first;
    final words = p.chip ?? dy.problemChip(p.kind, fix: p.fix);
    return ItemReady(
      words: words,
      tone: p.fix ? Tone.danger : Tone.warning,
      tooltip: [for (final x in problems) dy.chipTip(x.what, x.todo)].join('\n\n'),
      problems: problems,
    );
  }
  if (checked) return ItemReady(words: dy.filmChecked(fc.warnings), tone: Tone.success, tooltip: dy.filmCheckedTip);
  if (mine.isNotEmpty || (fc != null && fc.phase == FilmCheckPhase.done) || item.isIntermission) {
    return ItemReady(words: dy.ready, tone: Tone.success);
  }
  if (fc != null && fc.phase == FilmCheckPhase.reading) return ItemReady(words: dy.checking, tone: Tone.neutral);
  return ItemReady(words: dy.notChecked, tone: Tone.neutral);
}

/// [item]'s film length as measured (s, the whole file): the film on the projector's, else its check's read.
double? measuredLength(AppScope scope, ShowItem item) {
  final st = scope.playback.state;
  if (st.item?.id == item.id && st.duration != null && st.duration! > 0) return st.duration;
  if (item.isIntermission || item.film.isEmpty) return null;
  final r = scope.filmChecks?.resultOf(st.show.resolve(item.film))?.film;
  if (r == null) return null;
  final f = r.ffprobe['format'];
  final d = f is Map ? f['duration'] : null;
  return d is num ? d.toDouble() : double.tryParse('${d ?? ''}') ?? r.sizes?.duration;
}

/// The day's programme now (day_plan.dart) as the playlist and the waiting screen show it.
DayPlan dayPlanOf(AppScope scope) {
  final st = scope.playback.state;
  final v = scope.schedule.view;
  final playing = st.output == Output.film && st.itemIndex != null && st.started && !st.ended
      ? (index: st.itemIndex!, remainingS: st.remaining ?? 0)
      : null;
  final done = <int>{
    for (final t in v.starts)
      if (t.status == StartStatus.started || t.status == StartStatus.missed) t.index,
    if (playing == null && st.lastPlayed != null && st.output != Output.film)
      for (var i = 0; i <= st.lastPlayed! && i < st.show.items.length; i++) i,
  };
  return dayPlan(st.show,
      nowUtc: v.now ?? scope.clock(), day: v.day, playing: playing, done: done, measured: (it) => measuredLength(scope, it));
}

/// A length as the playlist writes it: 1:36:00, 12:30.
String lengthWords(int s) {
  String two(int v) => v.toString().padLeft(2, '0');
  return s >= 3600 ? '${s ~/ 3600}:${two(s ~/ 60 % 60)}:${two(s % 60)}' : '${s ~/ 60}:${two(s % 60)}';
}

/// The item's readiness as a chip (its problems in the tooltip).
class ReadinessChip extends StatelessWidget {
  const ReadinessChip({super.key, required this.ready, this.textKey});

  final ItemReady ready;
  final Key? textKey;

  @override
  Widget build(BuildContext context) => StatusChip(ready.words, tone: ready.tone, textKey: textKey, tooltip: ready.tooltip);
}
