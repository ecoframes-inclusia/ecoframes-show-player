// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Radio / Music panel (0.19.0, P11h; the design notes of the player "Version 0.19.0 (P11h)"): the music
/// list (radio streams and local playlists whose licence allows playing them to an audience) by genre
/// and a search, each entry with its licence and a test; play, stop and the level; in the hall
/// (through the hub's card, as the intermission's house music) or only on the laptop. What plays and
/// why nothing can is said at the top; the music fades out by itself when a film starts or a timed
/// start arms, and never plays over a film.
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/strings.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';
import '../../ui/search_field.dart';
import '../../ui/toggle_row.dart';
import 'music_controller.dart';

/// The panel's header: where the music plays now.
class MusicTrailing extends StatelessWidget {
  const MusicTrailing({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([scope.playback, scope.music]),
      builder: (context, _) {
        final hall = scope.playback.state.music;
        final laptop = scope.music.laptopMusic;
        if (hall == null && laptop == null) return const SizedBox.shrink();
        final s = scope.strings;
        return StatusChip((hall != null ? s.musicTarget(MusicTarget.hall) : s.musicTarget(MusicTarget.laptop)).toUpperCase(),
            tone: hall != null ? Tone.accent : Tone.neutral, textKey: const Key('music-on'), tooltip: s.us.musicChipTip);
      },
    );
  }
}

class MusicPanel extends StatefulWidget {
  const MusicPanel({super.key});

  @override
  State<MusicPanel> createState() => _MusicPanelState();
}

class _MusicPanelState extends State<MusicPanel> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'music search');
  bool _read = false;
  PlaybackListenable? _playback;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = AppScope.of(context);
    if (!_read) {
      _read = true;
      final c = scope.music;
      _search.text = c.query;
      WidgetsBinding.instance.addPostFrameCallback((_) => c.ensureLoaded());
    }
    if (_playback?.source != scope.playback) {
      _playback?.dispose();
      _playback = PlaybackListenable(scope.playback, _onPlayback);
    }
  }

  /// A film loaded or armed takes the cursor out of the search field: the keys (BLACKOUT, GO) are the
  /// show's again.
  void _onPlayback() {
    final st = AppScope.of(context).playback.state;
    if (_searchFocus.hasFocus && (st.output == Output.film || st.armed)) _searchFocus.unfocus();
  }

  @override
  void dispose() {
    _playback?.dispose();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final k = Skin.of(context);
    final s = scope.strings;
    final c = scope.music;
    return ListenableBuilder(
      listenable: Listenable.merge([c, scope.playback]),
      builder: (context, _) {
        final entries = c.entries;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const _NowLines(),
          const _Controls(),
          _Genres(controller: c),
          Padding(
            padding: EdgeInsets.fromLTRB(k.s.m, k.s.xs, k.s.m, k.s.xs),
            child: Tooltip(
              message: s.musicSearchTip,
              waitDuration: const Duration(milliseconds: 600),
              // Esc and Enter give the keys back (the letters are text while the cursor is here).
              child: SearchField(
                key: const Key('music-search'),
                controller: _search,
                focusNode: _searchFocus,
                hint: s.musicSearchHint,
                clearTip: s.pc.clearSearch,
                onChanged: c.setQuery,
                onEscape: _searchFocus.unfocus,
                onSubmitted: (_) => _searchFocus.unfocus(),
              ),
            ),
          ),
          Expanded(
            // (a Column, not a lazy list: a few dozen entries at most, all of them read by Narrator)
            child: SingleChildScrollView(
              key: const Key('music-list'),
              padding: EdgeInsets.fromLTRB(k.s.m, 0, k.s.m, k.s.m),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (c.loaded && entries.isEmpty)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: k.s.m),
                    child: Text(s.musicEmpty, key: const Key('music-empty'), style: k.text(k.t.bodySmall, k.c.textSecondary)),
                  ),
                for (final e in entries) _EntryTile(entry: e),
                const _Footer(),
              ]),
            ),
          ),
        ]);
      },
    );
  }
}

/// Listens to the playback controller for the panel's state (a film takes the search's cursor).
class PlaybackListenable {
  PlaybackListenable(this.source, this.onChange) {
    source.addListener(onChange);
  }

  final Listenable source;
  final VoidCallback onChange;

  void dispose() => source.removeListener(onChange);
}

/// What plays (in the hall, on the laptop) with Stop, or that nothing plays; why the last request
/// was refused; the notes of a silent run.
class _NowLines extends StatelessWidget {
  const _NowLines();

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final c = scope.music;
    return ListenableBuilder(listenable: Listenable.merge([c, scope.playback]), builder: (context, _) => _build(context, s, k, c, scope));
  }

  Widget _build(BuildContext context, AppStrings s, Skin k, MusicController c, AppScope scope) {
    final hall = scope.playback.state.music;
    final laptop = c.laptopMusic;
    final notice = c.notice ?? c.laptopNote;
    Widget playing(MusicView v) => Padding(
          padding: EdgeInsets.only(bottom: k.s.xxs),
          child: Row(children: [
            Icon(Icons.music_note_rounded, size: 16, color: v.target == MusicTarget.hall ? k.c.accent : k.c.textSecondary),
            SizedBox(width: k.s.xs),
            Expanded(
              child: Tooltip(
                message: [s.musicPlaying(v), s.musicLicence(v.cue.licence), if (v.cue.credit != null) s.musicCredit(v.cue.credit!)].join('\n'),
                waitDuration: const Duration(milliseconds: 600),
                child: Text(s.musicPlaying(v),
                    key: Key('music-playing-${v.target.json}'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: k.text(k.t.bodySmall, v.status == MusicStatus.playing ? k.c.textPrimary : k.c.warning)),
              ),
            ),
            SizedBox(width: k.s.s),
            SkinButton(
              key: Key('music-stop-${v.target.json}'),
              label: s.musicStop,
              icon: Icons.stop_rounded,
              tooltip: s.musicStopTip,
              semanticLabel: '${s.musicStop}: ${s.musicPlaying(v)}',
              kind: ButtonKind.secondary,
              onPressed: v.fading ? null : () => c.stop(v.target),
            ),
          ]),
        );
    return Container(
      padding: EdgeInsets.fromLTRB(k.s.l, k.s.s, k.s.l, k.s.s),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: k.c.border))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (hall != null) playing(hall),
        if (laptop != null) playing(laptop),
        if (hall == null && laptop == null)
          Text(s.musicNothing, key: const Key('music-nothing'), maxLines: 2, overflow: TextOverflow.ellipsis, style: k.text(k.t.bodySmall, k.c.textSecondary)),
        if (notice != null)
          Padding(
            padding: EdgeInsets.only(top: k.s.xxs),
            child: Tooltip(
              message: s.msg(notice),
              waitDuration: const Duration(milliseconds: 600),
              child: Text(s.msg(notice),
                  key: const Key('music-notice'), maxLines: 3, overflow: TextOverflow.ellipsis, style: k.text(k.t.bodySmall, k.c.warning)),
            ),
          ),
        if (c.target == MusicTarget.hall && !c.soundToCard)
          Padding(
            padding: EdgeInsets.only(top: k.s.xxs),
            child: Text(s.musicNoCard, key: const Key('music-no-card'), maxLines: 2, overflow: TextOverflow.ellipsis, style: k.text(k.t.caption, k.c.warning)),
          ),
      ]),
    );
  }
}

/// Where the next music plays (Hall, Laptop) and its level.
class _Controls extends StatelessWidget {
  const _Controls();

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final c = scope.music;
    return ListenableBuilder(listenable: Listenable.merge([c, scope.playback]), builder: (context, _) => _build(context, s, k, c));
  }

  Widget _build(BuildContext context, AppStrings s, Skin k, MusicController c) {
    final no = c.refusal(c.target);
    return Padding(
      padding: EdgeInsets.fromLTRB(k.s.m, k.s.s, k.s.m, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          // 0.50.0 (P16, item 31's leftover): the shared toggle row (one of the two is on; panel size)
          ToggleRow<MusicTarget>(
            key: const Key('music-target'),
            size: ButtonSize.small,
            focusable: false,
            segments: [
              for (final t in MusicTarget.values)
                ToggleSegment(
                  value: t,
                  label: s.musicTarget(t),
                  icon: t == MusicTarget.hall ? Icons.speaker_group_rounded : Icons.headphones_rounded,
                  tooltip: s.musicTargetTip(t),
                  semanticLabel: '${s.musicTarget(t)}. ${s.musicTargetTip(t)}',
                ),
            ],
            selected: {c.target},
            onSelectionChanged: (m) => c.setTarget(m.first),
          ),
          SizedBox(width: k.s.s),
          Expanded(
            child: Semantics(
              label: s.musicLevel,
              value: s.musicLevelValue(c.volume),
              // (the slider never takes the keyboard: the arrows stay the playlist's)
              child: ExcludeFocus(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(trackHeight: 3, overlayShape: SliderComponentShape.noOverlay),
                  child: Slider(
                    key: const Key('music-level'),
                    value: c.volume.toDouble(),
                    min: 0,
                    max: 100,
                    divisions: 20,
                    onChanged: (v) => c.setVolume(v.round(), live: false),
                    onChangeEnd: (v) => c.setVolume(v.round()),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 44,
            child: Text(s.musicLevelValue(c.volume),
                key: const Key('music-level-value'), textAlign: TextAlign.right, style: k.text(k.t.bodySmall, k.c.textSecondary)),
          ),
        ]),
        if (no != null && c.notice == null)
          Padding(
            padding: EdgeInsets.only(top: k.s.xxs),
            child: Tooltip(
              message: s.msg(no),
              waitDuration: const Duration(milliseconds: 600),
              child: Text(s.msg(no),
                  key: const Key('music-refusal'), maxLines: 2, overflow: TextOverflow.ellipsis, style: k.text(k.t.caption, k.c.warning)),
            ),
          ),
        if (c.target == MusicTarget.laptop)
          Padding(
            padding: EdgeInsets.only(top: k.s.xxs),
            child: Text(c.laptopOutput == null ? s.musicNoLaptopOutput : s.musicLaptopOutput(c.laptopOutput!),
                key: const Key('music-laptop-output'), maxLines: 1, overflow: TextOverflow.ellipsis, style: k.text(k.t.caption, k.c.textSecondary)),
          ),
      ]),
    );
  }
}

/// The genre filter: All and the list's genres (in two rows when narrow: every genre in sight).
class _Genres extends StatelessWidget {
  const _Genres({required this.controller});

  final MusicController controller;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final c = controller;
    Widget chip(String? g) => Padding(
          padding: EdgeInsets.only(right: k.s.xs),
          child: SkinButton(
            key: Key('music-genre-${g ?? 'all'}'),
            label: g == null ? s.musicAllGenres : s.genreName(g),
            kind: ButtonKind.toggle,
            selected: c.genre == g,
            height: 28,
            onPressed: () => c.setGenre(g),
          ),
        );
    return Padding(
      padding: EdgeInsets.fromLTRB(k.s.m, k.s.s, k.s.m, 0),
      child: Wrap(key: const Key('music-genres'), runSpacing: k.s.xs, children: [chip(null), for (final g in c.list.genres) chip(g)]),
    );
  }
}

/// One entry: its name, genres, kind and last test on the left; Test and Play on the right; its
/// licence under it (the whole story in its tooltip and for Narrator).
class _EntryTile extends StatelessWidget {
  const _EntryTile({required this.entry});

  final MusicEntry entry;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final c = scope.music;
    final e = entry;
    final check = c.checkOf(e.id);
    final testing = c.testing(e.id);
    final selected = c.selected?.id == e.id;
    final hall = scope.playback.state.music;
    final laptop = c.laptopMusic;
    final playingHere = (hall?.cue.entryId == e.id || hall?.from?.entryId == e.id) || (laptop?.cue.entryId == e.id || laptop?.from?.entryId == e.id);
    final can = c.refusal(c.target) == null && !c.busy;
    final status = testing ? s.musicTesting : (check == null ? s.musicNotTested : s.msg(check.msg));
    final statusColor = testing || check == null ? k.c.textSecondary : (check.ok ? k.c.success : k.c.warning);
    final detail = s.musicEntryDetail(e, check);
    return Padding(
      padding: EdgeInsets.only(top: k.s.xs),
      child: Material(
        color: selected ? k.c.selection.withValues(alpha: 0.35) : Colors.transparent,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(k.r.s), side: BorderSide(color: playingHere ? k.c.accent : k.c.border)),
        child: InkWell(
          key: Key('music-entry-${e.id}'),
          canRequestFocus: false,
          borderRadius: BorderRadius.circular(k.r.s),
          onTap: () => c.select(e.id),
          child: Padding(
            padding: EdgeInsets.fromLTRB(k.s.s, k.s.xs, k.s.xs, k.s.xs),
            child: Tooltip(
              message: detail,
              waitDuration: const Duration(milliseconds: 800),
              child: Semantics(
                label: detail,
                selected: selected,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Icon(_kindIcon(e.kind), size: 16, color: k.c.textSecondary),
                    SizedBox(width: k.s.xs),
                    Expanded(
                      child: ExcludeSemantics(
                        child: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: k.text(k.t.bodySmall, k.c.textPrimary).copyWith(fontWeight: FontWeight.w600)),
                      ),
                    ),
                    SkinButton(
                      key: Key('music-test-${e.id}'),
                      label: '',
                      icon: Icons.network_check_rounded,
                      kind: ButtonKind.secondary,
                      minWidth: 32,
                      padding: 0,
                      tooltip: s.musicTestHint(e),
                      semanticLabel: s.musicTestHint(e),
                      onPressed: testing ? null : () => c.test(e),
                    ),
                    SizedBox(width: k.s.xs),
                    SkinButton(
                      key: Key('music-play-${e.id}'),
                      label: '',
                      icon: Icons.play_arrow_rounded,
                      kind: ButtonKind.toggle,
                      selected: playingHere,
                      minWidth: 32,
                      padding: 0,
                      tooltip: s.musicPlayHint(e, c.target),
                      semanticLabel: s.musicPlayHint(e, c.target),
                      onPressed: can ? () => c.play(e) : null,
                    ),
                  ]),
                  ExcludeSemantics(
                    child: Text(
                      '${e.genres.map(s.genreName).join(', ')} · ${s.musicKind(e.kind)} · $status',
                      key: Key('music-status-${e.id}'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: k.text(k.t.caption, statusColor),
                    ),
                  ),
                  ExcludeSemantics(
                    child: Text(s.musicLicence(e.licence),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: k.text(k.t.caption, k.c.textSecondary)),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

IconData _kindIcon(MusicKind k) => switch (k) {
      MusicKind.stream => Icons.radio_rounded,
      MusicKind.folder => Icons.folder_rounded,
      MusicKind.playlist => Icons.queue_music_rounded,
    };

/// The list's note, its file, its problems, and Reload, Edit list, Open folder.
class _Footer extends StatelessWidget {
  const _Footer();

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final c = scope.music;
    return ListenableBuilder(listenable: c, builder: (context, _) => _build(context, s, k, c));
  }

  Widget _build(BuildContext context, AppStrings s, Skin k, MusicController c) {
    final l = c.list;
    final errors = l.problems.where((p) => p.error).length;
    final warnings = l.problems.length - errors;
    final problems = [for (final p in l.problems) s.msg(p.msg)].join('\n');
    return Padding(
      padding: EdgeInsets.only(top: k.s.m),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (l.note != null)
          Text(l.note!, key: const Key('music-note'), style: k.text(k.t.caption, k.c.textSecondary)),
        if (l.problems.isNotEmpty || c.listProblem != null)
          Padding(
            padding: EdgeInsets.only(top: k.s.xs),
            child: Tooltip(
              message: [if (c.listProblem != null) s.msg(c.listProblem!), problems].where((x) => x.isNotEmpty).join('\n'),
              child: Text(
                [if (c.listProblem != null) s.msg(c.listProblem!), if (l.problems.isNotEmpty) '${s.musicProblems(errors, warnings)}: ${s.msg(l.problems.first.msg)}']
                    .join(' '),
                key: const Key('music-problems'),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: k.text(k.t.caption, k.c.warning),
              ),
            ),
          ),
        if (c.path != null)
          Padding(
            padding: EdgeInsets.only(top: k.s.xs),
            child: Text(s.musicListFile(c.path!),
                key: const Key('music-path'), maxLines: 2, overflow: TextOverflow.ellipsis, style: k.text(k.t.caption, k.c.textSecondary)),
          ),
        SizedBox(height: k.s.xs),
        Wrap(spacing: k.s.xs, runSpacing: k.s.xs, children: [
          SkinButton(
            key: const Key('music-reload'),
            label: s.musicReload,
            icon: Icons.refresh_rounded,
            tooltip: s.musicReloadTip,
            onPressed: c.commands == null ? null : c.reload,
          ),
          SkinButton(
            key: const Key('music-edit-list'),
            label: s.musicEditList,
            icon: Icons.edit_note_rounded,
            tooltip: s.musicEditListTip,
            onPressed: c.commands == null ? null : c.openList,
          ),
          SkinButton(
            key: const Key('music-open-folder'),
            label: s.musicOpenFolder,
            icon: Icons.folder_open_rounded,
            tooltip: s.musicOpenFolderTip,
            onPressed: c.commands == null ? null : () => c.openFolder(c.selected?.kind.isLocal ?? false ? c.selected : null),
          ),
        ]),
      ]),
    );
  }
}
