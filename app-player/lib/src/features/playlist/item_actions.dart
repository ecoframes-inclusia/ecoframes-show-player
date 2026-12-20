// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.28.0 (P11t; our requests of 2026-10-06, the design notes of the player "Version 0.28.0 (P11t)"):
/// a playlist item's own actions, from its right-click menu (or Shift+F10, the menu key) and their
/// keys. The menu is kept short: at most nine items, the same order for every film:
///
///   Play now (Shift+Enter) · Play next · Cue (Enter) · Open in the viewer (T)
///   Edit... (E) · Sound and subtitles... · Spoken version... · Check film... · Show in folder
///   Remove (Delete; Ctrl+Z puts it back)
///
/// 0.56.8 (our cards of 2026-11-19 "On the playlist row"): How it starts... and At the end... after Open in the
/// viewer (an intermission: At the end... alone), the same menus as the row's start and end words (row_start_end.dart).
///
/// (0.45.1, P12o: Spoken version... too, the window of Sound and subtitles > Captions on phones, where the video
/// team looked for it.)
///
/// An intermission has four: Start now, Play next, Edit..., Remove. What acts on the whole show stays
/// where it was (Add and Intermission above the playlist; Open, New, Save as in the Show file menu).
/// Moving stays on the handle (drag) and Alt+Up / Alt+Down; joining parts in Edit film >
/// Intermission and Ctrl+J.
///
/// PLAY NOW: in show mode while a film plays, a stray key must not cut a screening: the first
/// Shift+Enter only says "press again" (and the log has it); a second within [playNowWindow] plays.
/// From the menu (a deliberate click) it asks once instead.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../workspace/arrange.dart' show announce;
import '../editor/editor_actions.dart' show removeItemNow;
import '../editor/film_tracks_dialog.dart';
import '../dcp/dcp_window.dart';
import '../editor/item_editor.dart';
import '../safety/confirm.dart';
import '../shortcuts/action_runner.dart';
import '../shortcuts/key_map.dart';
import '../captions/spoken_dialog.dart';
import '../editor/edit_commands.dart' show FilmTracksRead;
import 'film_checks.dart';
import 'playlist_panel.dart' show playlistRowKeys;
import 'row_start_end.dart';

/// The actions this file runs.
const itemActions = {PlayerAction.playNow, PlayerAction.playNext, PlayerAction.itemMenu};

/// How long the first Shift+Enter waits for the second (show mode, a film playing).
const playNowWindow = Duration(seconds: 2);

/// The clock of the double press (tests give their own).
DateTime Function() playNowClock = DateTime.now;

/// The first press: which item, when.
String? _askedId;
DateTime? _askedAt;

Future<void> runItemAction(BuildContext context, PlayerAction a) async {
  switch (a) {
    case PlayerAction.playNow:
      await playNowSelected(context);
    case PlayerAction.playNext:
      await playNextSelected(context);
    case PlayerAction.itemMenu:
      final st = AppScope.of(context).playback.state;
      final i = st.selected;
      if (i < 0 || i >= st.show.items.length) return;
      final box = playlistRowKeys[st.show.items[i].id]?.currentContext?.findRenderObject() as RenderBox?;
      final at = box != null && box.hasSize
          ? box.localToGlobal(Offset(56, box.size.height))
          // (the screen's middle in window coordinates, as the menu wants them)
          : (Navigator.of(context).overlay!.context.findRenderObject() as RenderBox).localToGlobal(MediaQuery.sizeOf(context).center(Offset.zero));
      await showItemMenu(context, i, at);
    default:
  }
}

/// PLAY NOW on item [index] (null: the selected one; [fromMenu]: the menu's click, which asks instead
/// of a second press).
Future<void> playNowSelected(BuildContext context, {int? index, bool fromMenu = false}) async {
  final scope = AppScope.of(context);
  final pb = scope.playback;
  final s = scope.strings;
  final st = pb.state;
  final items = st.show.items;
  final at = index ?? st.selected;
  if (at < 0 || at >= items.length) {
    pb.message = s.pl.playNowNothing;
    return;
  }
  final item = items[at];
  final playing = st.filmPlaying && st.itemIndex != at ? st.item : null;
  // 0.49.0 (item 29): cueing another item during a film asks, in show mode or not
  if (playing != null) {
    if (fromMenu) {
      if (!await askYesNo(context,
          title: s.pl.playNowAskTitle,
          body: s.pl.playNowAskBody(item.displayTitle, playing.displayTitle),
          yes: s.pl.playNowYes,
          no: s.pl.playNowNo)) {
        return;
      }
    } else {
      final now = playNowClock();
      final asked = _askedAt;
      if (_askedId != item.id || asked == null || now.difference(asked) > playNowWindow) {
        _askedId = item.id;
        _askedAt = now;
        pb.message = s.pl.playNowAgain(item.displayTitle);
        pb.commands.note('play_now_asked', {'id': item.id, 'title': item.displayTitle, 'playing': playing.id});
        if (context.mounted) announce(context, pb.message!);
        return;
      }
    }
  }
  _askedId = null;
  _askedAt = null;
  pb.message = null;
  try {
    await pb.commands.playNow(at);
    pb.message = playing != null ? s.pl.playNowCut(item.displayTitle, playing.displayTitle) : s.pl.playNowDone(item.displayTitle);
  } on EngineRefused catch (e) {
    pb.message = s.msg(e.msg);
  }
  if (context.mounted && pb.message != null) announce(context, pb.message!);
}

/// Play next: item [index] (null: the selected one) moves to just after the film that plays (or the
/// last one played); with nothing played yet, to the top. Ctrl+Z puts it back.
Future<void> playNextSelected(BuildContext context, {int? index}) async {
  final scope = AppScope.of(context);
  final pb = scope.playback;
  final s = scope.strings;
  final st = pb.state;
  final ed = scope.editor;
  if (ed == null) {
    pb.message = s.editingOff;
    return;
  }
  if (st.showPath == null) {
    pb.message = s.noShowToEdit;
    return;
  }
  final items = st.show.items;
  final sel = index ?? st.selected;
  if (sel < 0 || sel >= items.length) {
    pb.message = s.nothingSelected;
    return;
  }
  final item = items[sel];
  final base = st.intermission?.itemIndex ?? (st.output == Output.film ? st.itemIndex : null) ?? st.lastPlayed;
  if (base == sel) {
    pb.message = s.pl.playNextLocked;
    return;
  }
  if (base == null ? sel == 0 : sel == base + 1) {
    pb.message = s.pl.playNextAlready(item.displayTitle);
    return;
  }
  final to = base == null ? 0 : (sel < base ? base : base + 1);
  pb.message = null;
  try {
    final r = await ed.apply(MoveItem(item.id, to));
    scope.source.rememberMove(item.id, sel, item.displayTitle);
    final i = r.after.items.indexWhere((it) => it.id == item.id);
    if (i >= 0) pb.commands.select(i);
    final after = base == null || i < 1 ? null : r.after.items[i - 1];
    pb.message = after == null ? s.pl.playNextFirst(item.displayTitle) : s.pl.playNextDone(item.displayTitle, after.displayTitle);
  } on EngineRefused catch (e) {
    pb.message = s.msg(e.msg);
  } on ShowFileException catch (e) {
    if (context.mounted) await showMessage(context, s.showProblems(e.path ?? ''), [for (final p in e.problems) s.showProblem(p)]);
    return;
  }
  if (context.mounted) announce(context, pb.message!);
}

/// Check film (P11l's report) for item [id]: the film read (also while another plays: the operator
/// asked), then the report.
Future<void> checkFilmOf(BuildContext context, String id) async {
  final scope = AppScope.of(context);
  final pb = scope.playback;
  final s = scope.strings;
  final ed = scope.editor;
  final show = pb.state.show;
  final item = show.items.where((it) => it.id == id).firstOrNull;
  if (ed == null || item == null || item.isIntermission) return;
  final path = show.resolve(item.film);
  final subs = [for (final f in item.subtitles) show.resolve(f)];
  final fc = scope.filmChecks;
  // 0.38.0 (P12e): the background check's read at once; else the read with its progress and Cancel
  final FilmTracksRead r;
  CachedFilmRead? film;
  if (fc != null) {
    final kept = fc.resultOf(path);
    final got = kept ?? await showFilmReading(context, fc, path, subs);
    if (got == null) return;
    r = got.read;
    film = got.film;
  } else {
    pb.message = s.pl.checkReading;
    r = await ed.readFilmTracks(path, read: true, subFiles: subs);
  }
  final rec = r.proposal?.recognition, rules = r.rules;
  if (rec == null || rules == null) {
    pb.message = s.pl.checkUnread(r.error ?? (r.notRead ? s.filmTracksNotRead : s.filmTracksNone));
    return;
  }
  pb.message = null;
  if (context.mounted) await showFilmCheck(context, rec, rules, note: film != null && film.slowDrive ? s.pl.slowDrive(film.mbPerS) : null);
}

/// 0.45.1 (P12o): the right-click menu's Spoken version...: the window of Sound and subtitles > Captions on phones for
/// the item's subtitles (the film read as Check film reads it): one subtitle opens it at once, several ask which first;
/// none with a language (or only forced or picture subtitles) is said.
Future<void> spokenVersionOf(BuildContext context, String id) async {
  final scope = AppScope.of(context);
  final pb = scope.playback;
  final s = scope.strings;
  final ed = scope.editor;
  final show = pb.state.show;
  final item = show.items.where((it) => it.id == id).firstOrNull;
  if (ed == null || item == null || item.isIntermission) return;
  final path = show.resolve(item.film);
  final subs = [for (final f in item.subtitles) show.resolve(f)];
  final fc = scope.filmChecks;
  final FilmTracksRead r;
  if (fc != null) {
    final got = fc.resultOf(path) ?? await showFilmReading(context, fc, path, subs);
    if (got == null) return;
    r = got.read;
  } else {
    pb.message = s.pl.checkReading;
    r = await ed.readFilmTracks(path, read: true, subFiles: subs);
  }
  final p = r.proposal;
  if (p == null) {
    pb.message = s.pl.checkUnread(r.error ?? (r.notRead ? s.filmTracksNotRead : s.filmTracksNone));
    return;
  }
  pb.message = null;
  // The choices as the Captions section lists them (the item's own record first), the ones it can speak
  final all = captionChoicesFor(p.subtitles, CaptionsRecord.of(item), r.rules, proposed: p.proposedSubtitle, hall: p.hallLanguage);
  final usable = [for (final c in all) if (c.lang != null && c.kind != 'forced' && !c.picture) c];
  if (!context.mounted) return;
  if (usable.isEmpty) {
    pb.message = s.pl.spokenNone(item.displayTitle);
    return;
  }
  final choice = usable.length == 1 ? usable.first : await _pickSubtitle(context, item, usable);
  if (choice == null || !context.mounted) return;
  await showSpokenDialog(context, item, choice);
}

/// Which subtitles the Spoken version is for (several with a language).
Future<CaptionChoice?> _pickSubtitle(BuildContext context, ShowItem item, List<CaptionChoice> choices) {
  final s = AppScope.of(context).strings;
  return showDialog<CaptionChoice>(
    context: context,
    builder: (ctx) => SimpleDialog(
      key: const Key('spoken-pick'),
      title: Text(s.pl.spokenWhich(item.displayTitle)),
      children: [
        for (final (i, c) in choices.indexed)
          SimpleDialogOption(
            key: Key('spoken-pick-$i'),
            onPressed: () => Navigator.of(ctx).pop(c),
            child: Text(c.label.isEmpty ? (c.lang ?? '?') : c.label),
          ),
        SimpleDialogOption(key: const Key('spoken-pick-cancel'), onPressed: () => Navigator.of(ctx).pop(), child: Text(s.cancel)),
      ],
    ),
  );
}

/// The film read with its progress and a Cancel (0.38.0, P12e): the result, or null (cancelled or failed: said).
Future<({FilmTracksRead read, CachedFilmRead? film})?> showFilmReading(BuildContext context, FilmChecks fc, String path, List<String> subs) async {
  final s = AppScope.of(context).strings;
  final pb = AppScope.of(context).playback;
  ({FilmTracksRead read, CachedFilmRead? film})? out;
  final f = fc.read(path, subFiles: subs, force: true);
  final nav = Navigator.of(context);
  var open = true;
  unawaited(f.then((r) {
    out = r;
    if (open) nav.pop();
  }, onError: (Object e) {
    pb.message = s.pl.checkUnread(e is FilmReadException ? e.message : '$e');
    if (open) nav.pop();
  }));
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      final k = Skin.of(ctx);
      return ListenableBuilder(
        listenable: fc,
        builder: (ctx, _) {
          final st = fc.stateOf(path);
          final pct = st?.fraction == null ? null : (st!.fraction! * 100).floor();
          return AlertDialog(
            backgroundColor: k.c.panelRaised,
            content: SizedBox(
              width: 420,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(s.pl.checkingPct(pct), key: const Key('check-reading'), style: k.text(k.t.body, k.c.textPrimary)),
                SizedBox(height: k.s.m),
                LinearProgressIndicator(value: st?.fraction),
              ]),
            ),
            actions: [
              TextButton(key: const Key('check-reading-cancel'), onPressed: () => fc.cancel(path), child: Text(s.pl.cancel)),
            ],
          );
        },
      );
    },
  );
  open = false;
  return out;
}

/// The film's file selected in File Explorer.
Future<void> revealFilmOf(BuildContext context, String id) async {
  final scope = AppScope.of(context);
  final pb = scope.playback;
  final show = pb.state.show;
  final item = show.items.where((it) => it.id == id).firstOrNull;
  final ed = scope.editor;
  if (item == null || item.isIntermission || ed == null) return;
  final path = show.resolve(item.film);
  // 0.37.0 (P12d): a DCP item's folder too
  if (!File(path).existsSync() && !Directory(path).existsSync()) {
    pb.message = scope.strings.pl.fileMissing(path);
    return;
  }
  await ed.revealFile(path);
}

/// The menu's entries.
enum ItemChoice { playNow, playNext, cue, openViewer, edit, soundSubs, spoken, checkFilm, showInFolder, remove, convertDcp, howStarts, atEnd }

/// The entries of [item]'s menu, in order; null = a divider. 0.50.0 (P16, item 23d): in plain words, one Edit... (the
/// Inspector; Sound and languages is its section, no entry of its own here).
List<ItemChoice?> itemChoices(ShowItem item) => item.isIntermission
    ? const [ItemChoice.playNow, ItemChoice.playNext, null, ItemChoice.atEnd, ItemChoice.edit, null, ItemChoice.remove]
    // 0.37.0 (P12d): a DCP's own entry first
    : DcpRecord.of(item) != null
        ? const [
            ItemChoice.convertDcp, null, //
            ItemChoice.playNow, ItemChoice.playNext, ItemChoice.cue, ItemChoice.openViewer, null, //
            ItemChoice.howStarts, ItemChoice.atEnd, null, //
            ItemChoice.edit, ItemChoice.spoken, ItemChoice.checkFilm, ItemChoice.showInFolder, null, //
            ItemChoice.remove,
          ]
        : const [
        ItemChoice.playNow, ItemChoice.playNext, ItemChoice.cue, ItemChoice.openViewer, null, //
        ItemChoice.howStarts, ItemChoice.atEnd, null, //
        ItemChoice.edit, ItemChoice.spoken, ItemChoice.checkFilm, ItemChoice.showInFolder, null, //
        ItemChoice.remove,
      ];

/// The right-click menu of item [index] at [at] (global): the item is selected alone first.
Future<void> showItemMenu(BuildContext context, int index, Offset at) async {
  final scope = AppScope.of(context);
  final pb = scope.playback;
  final s = scope.strings;
  final k = Skin.of(context);
  final st = pb.state;
  if (index < 0 || index >= st.show.items.length) return;
  final item = st.show.items[index];
  pb.selectOnly(index);
  final canEdit = scope.editor != null && st.showPath != null;
  final loadedHere = st.output == Output.film && st.itemIndex == index;
  // 0.37.0 (P12d): a DCP plays (and opens) only as its converted copy
  final dcpWaits = !(DcpRecord.of(item)?.plays ?? true);
  bool enabled(ItemChoice c) => switch (c) {
        ItemChoice.playNow || ItemChoice.cue || ItemChoice.openViewer => !dcpWaits,
        ItemChoice.convertDcp => scope.editor != null,
        ItemChoice.playNext => canEdit && !loadedHere,
        ItemChoice.edit || ItemChoice.remove => canEdit,
        ItemChoice.soundSubs => canEdit && !dcpWaits,
        ItemChoice.spoken => scope.editor != null && !dcpWaits,
        ItemChoice.checkFilm => scope.editor != null && !dcpWaits,
        ItemChoice.showInFolder => scope.editor != null,
        ItemChoice.howStarts || ItemChoice.atEnd => canEdit,
      };
  String label(ItemChoice c) => switch (c) {
        ItemChoice.playNow => item.isIntermission ? s.pl.startNow : s.pl.playNow,
        ItemChoice.playNext => s.pc.menuPlayNext,
        ItemChoice.cue => s.pc.menuCue,
        ItemChoice.openViewer => s.pc.menuOpenViewer,
        ItemChoice.edit => s.pc.menuEdit,
        ItemChoice.soundSubs => s.pl.soundSubs,
        ItemChoice.spoken => s.pl.spoken,
        ItemChoice.checkFilm => s.pc.menuCheckAgain,
        ItemChoice.showInFolder => s.pl.showInFolder,
        ItemChoice.remove => item.isIntermission ? s.pl.remove : s.pc.menuRemove,
        ItemChoice.convertDcp => s.dcp.convertMenu,
        ItemChoice.howStarts => s.dy.menuStart,
        ItemChoice.atEnd => s.dy.menuEnd,
      };
  String keys(ItemChoice c) => switch (c) {
        ItemChoice.playNow => keyLabel(PlayerAction.playNow),
        ItemChoice.cue => 'Enter',
        ItemChoice.openViewer => 'T',
        ItemChoice.edit => 'E',
        ItemChoice.remove => 'Delete',
        _ => '',
      };
  IconData icon(ItemChoice c) => switch (c) {
        ItemChoice.playNow => item.isIntermission ? Icons.local_cafe_outlined : Icons.play_circle_outline_rounded,
        ItemChoice.playNext => Icons.queue_play_next_rounded,
        ItemChoice.cue => Icons.pause_circle_outline_rounded,
        ItemChoice.openViewer => Icons.preview_rounded,
        ItemChoice.edit => Icons.edit_outlined,
        ItemChoice.soundSubs => Icons.surround_sound_outlined,
        ItemChoice.spoken => Icons.record_voice_over_outlined,
        ItemChoice.checkFilm => Icons.fact_check_outlined,
        ItemChoice.showInFolder => Icons.folder_open_outlined,
        ItemChoice.remove => Icons.delete_outline_rounded,
        ItemChoice.convertDcp => Icons.movie_filter_outlined,
        ItemChoice.howStarts => Icons.schedule_rounded,
        ItemChoice.atEnd => Icons.last_page_rounded,
      };
  // (Shift+F10 runs from the key map's context: the navigator's overlay, not one above it)
  final overlay = Navigator.of(context).overlay!.context.findRenderObject() as RenderBox;
  final local = overlay.globalToLocal(at);
  final choice = await showMenu<ItemChoice>(
    context: context,
    popUpAnimationStyle: AnimationStyle.noAnimation,
    position: RelativeRect.fromLTRB(local.dx, local.dy, overlay.size.width - local.dx, overlay.size.height - local.dy),
    semanticLabel: s.pl.menuLabel(item.displayTitle),
    // 0.50.0 (P16, item 23d): room for the plain words on one line (Greek too)
    constraints: const BoxConstraints(minWidth: 380, maxWidth: 480),
    items: [
      for (final c in itemChoices(item))
        if (c == null)
          const PopupMenuDivider()
        else
          PopupMenuItem<ItemChoice>(
            key: Key('item-menu-${c.name}'),
            value: c,
            enabled: enabled(c),
            height: 36,
            child: Row(children: [
              Icon(icon(c), size: 18, color: c == ItemChoice.remove ? k.c.danger : k.c.textSecondary),
              SizedBox(width: k.s.m),
              Expanded(child: Text(label(c))),
              if (keys(c).isNotEmpty) ...[
                SizedBox(width: k.s.xxl),
                Text(keys(c), style: k.text(k.t.label, k.c.textSecondary)),
              ],
            ]),
          ),
    ],
  );
  if (choice == null || !context.mounted) return;
  // (the playlist may have changed while the menu was open: the item by its id)
  final now = pb.state.show.items.indexWhere((it) => it.id == item.id);
  if (now < 0) return;
  pb.selectOnly(now);
  switch (choice) {
    case ItemChoice.playNow:
      await playNowSelected(context, index: now, fromMenu: true);
    case ItemChoice.playNext:
      await playNextSelected(context, index: now);
    case ItemChoice.cue:
      await runAction(context, PlayerAction.cueSelected, cueIndex: now);
    case ItemChoice.openViewer:
      await scope.source.openItem(now);
    case ItemChoice.edit:
      await showItemEditor(context, item.id);
    case ItemChoice.soundSubs:
      await showFilmTracks(context, item.id, ask: true);
    case ItemChoice.spoken:
      await spokenVersionOf(context, item.id);
    case ItemChoice.checkFilm:
      await checkFilmOf(context, item.id);
    case ItemChoice.showInFolder:
      await revealFilmOf(context, item.id);
    case ItemChoice.remove:
      await removeItemNow(context, pb.state.show.items[now]);
    case ItemChoice.convertDcp:
      await showDcpWindow(context, item.id);
    // 0.56.8: the row's own menus, where the right click was
    case ItemChoice.howStarts:
      await showRowStartMenu(context, item.id, at);
    case ItemChoice.atEnd:
      await showRowEndMenu(context, item.id, at);
  }
}
