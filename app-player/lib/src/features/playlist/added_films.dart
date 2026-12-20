// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.50.0 (P16, our item 23c, as drawn): ADDING FILMS. The films just added show their result in plain words as
/// each is checked (the background Check film reads them first): N languages found, the subtitles by name, the length;
/// a language the film does not make sure of says so ("Track 3 may be Spanish or Portuguese: check it", with a link to
/// Sound and languages); a film still being read shows its progress ("checking the languages... 40 %"). The list stays
/// usable: the card sits above it, at most [maxHeight] high (it scrolls inside), and closes with its button.
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/strings.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';
import '../editor/edit_commands.dart' show FilmTracksRead;
import '../editor/film_tracks_dialog.dart' show showFilmTracks;
import '../editor/inspector_summary.dart' show languageWords;
import 'film_checks.dart';
import 'item_readiness.dart' show lengthWords;

/// One film's result in words: what was recognised and what needs a choice.
/// [foundTone]: a success only when a language was found (0 found = neutral, the unsure chip warns; no sound = warning).
typedef AddedFilmWords = ({String found, Tone foundTone, String subtitles, List<String> unsure});

/// [read]'s recognition in plain words (the UI language's names, item 16).
AddedFilmWords addedFilmWords(AppStrings s, FilmTracksRead read) {
  final pc = s.pc;
  final res = read.proposal?.recognition;
  final rules = read.rules;
  if (res == null || rules == null) return (found: pc.notReadYet, foundTone: Tone.neutral, subtitles: '', unsure: const []);
  final langs = <String>{for (final t in res.audio) if (t.language != null) t.language!};
  final subs = <String>[
    for (final t in res.subtitles)
      if (t.language != null) languageWords(s, t.language!),
  ];
  final unsure = <String>[];
  for (final (i, t) in res.audio.indexed) {
    final n = i + 1;
    if (t.languageChoices.length > 1) {
      unsure.add(pc.mayBe(n, [for (final c in t.languageChoices.take(3)) languageWords(s, c)]));
    } else if (t.language == null) {
      unsure.add(pc.notKnown(n));
    } else if (t.languageConfidence < rules.likely) {
      unsure.add(pc.probably(n, languageWords(s, t.language!)));
    }
  }
  return (
    found: res.audio.isEmpty ? pc.noSoundTrack : pc.languagesFound(langs.length),
    foundTone: res.audio.isEmpty ? Tone.warning : (langs.isEmpty ? Tone.neutral : Tone.success),
    subtitles: subs.isEmpty ? pc.noSubtitlesFound : pc.subtitlesOf({...subs}.toList()),
    unsure: unsure,
  );
}

class AddedFilmsCard extends StatelessWidget {
  const AddedFilmsCard({super.key, required this.maxHeight});

  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final checks = scope.filmChecks;
    if (checks == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: checks,
      builder: (context, _) {
        final show = scope.playback.state.show;
        final items = [
          for (final id in checks.justAdded) ?show.items.where((it) => it.id == id && !it.isIntermission).firstOrNull,
        ];
        if (items.isEmpty) return const SizedBox.shrink();
        final s = scope.strings;
        final k = Skin.of(context);
        final c = k.c;
        return Container(
          key: const Key('added-films'),
          margin: EdgeInsets.fromLTRB(k.s.s, k.s.xs, k.s.s, k.s.xs),
          constraints: BoxConstraints(maxHeight: maxHeight.clamp(96.0, 360.0)),
          decoration: BoxDecoration(color: c.panelRaised, border: Border.all(color: c.border), borderRadius: BorderRadius.circular(k.r.m)),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: EdgeInsets.fromLTRB(k.s.m, k.s.xs, k.s.xs, 0),
              child: Row(children: [
                Expanded(child: Semantics(header: true, child: Text(s.caps(s.pc.addingFilms(items.length)), style: k.text(k.t.label, c.textSecondary)))),
                SkinButton(
                  key: const Key('added-films-close'),
                  label: '',
                  icon: Icons.close_rounded,
                  tooltip: s.close,
                  semanticLabel: s.close,
                  size: ButtonSize.field,
                  padding: k.s.xs,
                  onPressed: checks.clearAdded,
                ),
              ]),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(k.s.m, k.s.xs, k.s.m, k.s.s),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final it in items) _AddedFilm(item: it, state: checks.stateOf(show.resolve(it.film)), result: checks.resultOf(show.resolve(it.film))?.read),
                ]),
              ),
            ),
          ]),
        );
      },
    );
  }
}

class _AddedFilm extends StatelessWidget {
  const _AddedFilm({required this.item, required this.state, required this.result});

  final ShowItem item;
  final FilmCheckState? state;
  final FilmTracksRead? result;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final pc = s.pc;
    final k = Skin.of(context);
    final c = k.c;
    final small = k.text(k.t.bodySmall, c.textSecondary);
    final st = state;
    final r = result;
    final words = r == null ? null : addedFilmWords(s, r);
    final dur = r?.proposal?.recognition?.duration;
    final children = <Widget>[];
    if (st == null || st.phase == FilmCheckPhase.waiting) {
      // 0.56.5 (F12, our card of 2026-11-18): it says why it waits (a film plays, a start is armed, the loaded film)
      final checks = scope.filmChecks;
      final film = item.film.isEmpty ? null : scope.playback.state.show.resolve(item.film);
      final why = checks == null
          ? null
          : (film != null && isLoadedFilm(scope.playback.state, film) ? pc.checkWaitsLoaded : switch (checks.waitsFor) {
              FilmCheckWait.filmPlaying => pc.checkWaitsFilm,
              FilmCheckWait.armed => pc.checkWaitsArmed,
              FilmCheckWait.playing => pc.checkWaitsPlaying,
              null => null,
            });
      children.add(Text(why ?? pc.checkWaiting, key: Key('added-waiting-${item.id}'), style: small));
    } else if (st.phase == FilmCheckPhase.reading) {
      final pct = st.fraction == null ? null : (st.fraction! * 100).floor();
      children.add(Row(children: [
        SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2, value: st.fraction, color: c.accentForeground)),
        SizedBox(width: k.s.s),
        Flexible(child: Text(pc.checkReading(pct), key: Key('added-reading-${item.id}'), style: small)),
      ]));
    } else if (st.phase == FilmCheckPhase.failed || words == null) {
      children.add(Text(pc.checkFailed(st.error ?? ''), maxLines: 2, overflow: TextOverflow.ellipsis, style: k.text(k.t.bodySmall, c.warning)));
    } else {
      children.add(Wrap(spacing: k.s.s, runSpacing: k.s.xs, children: [
        StatusChip(words.found, key: Key('added-found-${item.id}'), tone: words.foundTone, symbol: true),
        StatusChip(words.subtitles, tone: Tone.neutral),
        if (words.unsure.isNotEmpty) StatusChip(pc.unsureCount(words.unsure.length), key: Key('added-unsure-${item.id}'), tone: Tone.warning, symbol: true),
      ]));
      for (final u in words.unsure) {
        children.add(Padding(
          padding: EdgeInsets.only(top: k.s.xxs),
          child: Row(children: [
            Expanded(child: Text(u, style: k.text(k.t.bodySmall, c.warning))),
            SkinButton(
              key: Key('added-check-${item.id}'),
              label: pc.checkIt,
              size: ButtonSize.field,
              tooltip: s.tk.buttonTip,
              onPressed: () => showFilmTracks(context, item.id),
            ),
          ]),
        ));
      }
    }
    return Padding(
      key: Key('added-film-${item.id}'),
      padding: EdgeInsets.only(bottom: k.s.s),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(item.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: k.text(k.t.body, c.textPrimary))),
          if (dur != null) Text(lengthWords(dur.round()), style: small),
        ]),
        SizedBox(height: k.s.xxs),
        ...children,
      ]),
    );
  }
}
