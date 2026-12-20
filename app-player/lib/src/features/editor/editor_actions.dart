// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The playlist editor's actions from a key or a button (P3b, the design notes of the player "Playlist
/// editing"): add films, remove, move, edit an item; a new show, Save as, the show's settings (0.20.0:
/// the Settings window).
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../dcp/dcp_window.dart';
import '../../workspace/arrange.dart' show announce;
import '../../workspace/layout.dart' show PanelId;
import '../safety/confirm.dart';
import 'edit_commands.dart';
import 'film_tracks_dialog.dart';
import 'item_editor.dart';
import '../settings/settings_window.dart';
import 'show_settings_dialog.dart';

/// The actions this file runs.
const editorActions = {
  PlayerAction.addFilms,
  PlayerAction.removeItem,
  PlayerAction.moveUp,
  PlayerAction.moveDown,
  PlayerAction.editItem,
  PlayerAction.newShow,
  PlayerAction.saveShowAs,
  PlayerAction.showSettings,
  PlayerAction.autoPlayAll,
  PlayerAction.resetRehearsal,
};

Future<void> runEditorAction(BuildContext context, PlayerAction a) async {
  final scope = AppScope.of(context);
  final s = scope.strings;
  final pb = scope.playback;
  final ed = scope.editor;
  // 0.20.0 (P11i): the show's settings are the Settings window's (their groups; the show's title in
  // the keys, as the old dialog had it), also without a show open or an editor (they show why).
  if (a == PlayerAction.showSettings) return openSettings(context, focusTitle: true);
  if (ed == null) {
    pb.message = s.editingOff;
    return;
  }
  final st = pb.state;
  final items = st.show.items;
  final sel = st.selected >= 0 && st.selected < items.length ? items[st.selected] : null;
  pb.message = null;
  try {
    switch (a) {
      case PlayerAction.addFilms:
        if (st.showPath == null) throw EngineRefused(s.noShowToEdit);
        final files = await ed.pickFiles(PickKind.films, multiple: true);
        if (files.isEmpty || !context.mounted) return;
        // 0.42.2 (P12k): a file inside a DCP folder adds the DCP, never its MXF and XML files
        await addPaths(context, files, at: items.isEmpty ? 0 : st.selected + 1);
      case PlayerAction.removeItem:
        if (st.showPath == null) throw EngineRefused(s.noShowToEdit);
        final it = sel ?? (throw EngineRefused(s.nothingSelected));
        await removeItemNow(context, it);
      case PlayerAction.moveUp || PlayerAction.moveDown:
        if (st.showPath == null) throw EngineRefused(s.noShowToEdit);
        final it = sel ?? (throw EngineRefused(s.nothingSelected));
        final to = st.selected + (a == PlayerAction.moveUp ? -1 : 1);
        if (to < 0 || to >= items.length) return;
        // 0.50.0 (P16, item 23e): a move is a named step of the undo history
        final r = await ed.apply(MoveItem(it.id, to));
        scope.source.rememberEdit(r, s.pc.stepMoved(it.displayTitle));
      case PlayerAction.editItem:
        if (st.showPath == null) throw EngineRefused(s.noShowToEdit);
        final it = sel ?? (throw EngineRefused(s.nothingSelected));
        // P11e: with the Edit panel in sight, E takes the keys there (its first field); else the dialog.
        if (scope.workspace.state.inSight(PanelId.edit)) {
          scope.workspace.requestFocus(PanelId.edit);
          return;
        }
        await showItemEditor(context, it.id);
      case PlayerAction.autoPlayAll:
        if (st.showPath == null) throw EngineRefused(s.noShowToEdit);
        final plan = autoPlayPlan(st.show);
        final edit = plan.edit;
        if (edit == null) {
          pb.message = s.autoPlayNothing;
        } else {
          final r = await ed.apply(edit);
          scope.source.rememberEdit(r, s.autoPlayButton);
          pb.message = s.autoPlayDone(plan);
        }
        if (context.mounted) announce(context, pb.message!);
      // 0.57.0 (F, our 11-22 request): after a rehearsal with Next, the day from the first item again (asks
      // first; a loaded film or an intermission: the engine's refusal, said before the question)
      case PlayerAction.resetRehearsal:
        if (st.showPath == null) throw EngineRefused(s.noShowToEdit);
        if (st.locked) throw EngineRefused.of(const Msg('engine.reset_loaded', 'A film is loaded: stop it (Holding picture) before the reset.'));
        if (st.intermission != null) {
          throw EngineRefused.of(const Msg('engine.reset_intermission', 'An intermission runs: end it before the reset.'));
        }
        final first = items.isEmpty ? null : items.first.displayTitle;
        final ok = await askYesNo(context,
            title: s.rehearsalResetTitle, body: s.rehearsalResetBody(first), yes: s.rehearsalResetYes, no: s.cancel, destructive: true);
        if (!ok || !context.mounted) return;
        await ed.resetAfterRehearsal();
        pb.message = s.rehearsalResetDone(first);
        if (context.mounted) announce(context, pb.message!);
      case PlayerAction.newShow:
        if (st.locked) throw EngineRefused(s.lockedForShows(a));
        await showShowSettings(context, a, SettingsDraft.newShow(current: st.showPath == null ? null : st.show));
      case PlayerAction.saveShowAs:
        if (st.showPath == null) throw EngineRefused(s.noShowToEdit);
        if (st.locked) throw EngineRefused(s.lockedForShows(a));
        final draft = await ed.settingsDraft();
        if (!context.mounted) return;
        await showShowSettings(context, a, draft);
      default:
        return;
    }
  } on EngineRefused catch (e) {
    pb.message = scope.strings.msg(e.msg);
  } on ShowFileException catch (e) {
    if (context.mounted) await showMessage(context, s.showProblems(e.path ?? ''), [for (final p in e.problems) s.showProblem(p)]);
  }
}

/// Adds [files] (absolute paths) to the playlist at [at] (null = the end) and selects the first new
/// item. Throws as [EditCommands.apply].
Future<void> addFilms(BuildContext context, List<String> files, {int? at}) async {
  final scope = AppScope.of(context);
  final pb = scope.playback;
  // 0.20.0: the end action from Settings > Playing films (holding unless the operator chose another).
  final r = await scope.editor!.apply(AddFilms(files, at: at, endAction: scope.workspace.state.newItems.endAction));
  final ids = r.addedIds;
  if (ids.isEmpty) return;
  // 0.50.0 (P16, item 23c): the Adding films card shows them; their checks go first
  scope.filmChecks?.markAdded(ids, [for (final it in r.after.items) if (ids.contains(it.id)) r.after.resolve(it.film)]);
  // 0.50.0 (P16, item 23e): Ctrl+Z takes the added films out again
  scope.source.rememberEdit(r, scope.strings.pc.stepAdded(ids.length, r.after.items.where((it) => it.id == ids.first).firstOrNull?.displayTitle));
  final i = r.after.items.indexWhere((it) => it.id == ids.first);
  if (i >= 0) pb.commands.select(i);
  pb.message = scope.strings.added(ids.length, i >= 0 ? r.after.items[i].displayTitle : null);
  // 0.23.0 (P11l): their sound versions and subtitles read and proposed (one film: the dialog opens).
  if (context.mounted) await proposeForNewItems(context, ids);
}

/// What picked or dropped [paths] add (0.42.2, P12k, our report of 2026-10-15: a DCP opened with Add films
/// showed its MXF and XML files, not one film). 0.37.0 (P12d, ADR-0027 point 4): a DCP folder (its ASSETMAP) is one
/// DCP item; 0.42.2: a file inside one (an MXF, the CPL, the PKL, the ASSETMAP itself) stands for its folder, once,
/// never for a film; a folder that is no DCP but holds DCP folders stands for them ([groups], each with its DCPs:
/// one is added, several are offered). Films and sound files by their extension; the rest is [skipped] (names).
({List<String> films, List<String> dcps, List<(String, List<String>)> groups, List<String> skipped}) sortAdded(List<String> paths) {
  final films = <String>[], dcps = <String>[], skipped = <String>[];
  final groups = <(String, List<String>)>[];
  void dcp(String d) {
    final a = Directory(d).absolute.path;
    if (!dcps.contains(a)) dcps.add(a);
  }

  for (final p in paths) {
    if (FileSystemEntity.isDirectorySync(p)) {
      if (isDcpFolder(p)) {
        dcp(p);
        continue;
      }
      final inside = dcpFoldersIn(p);
      if (inside.length == 1) {
        dcp(inside.single);
      } else if (inside.isNotEmpty) {
        groups.add((Directory(p).absolute.path, inside));
      } else {
        skipped.add(fileName(p));
      }
    } else if (isDcpFolder(File(p).absolute.parent.path)) {
      dcp(File(p).absolute.parent.path);
    } else if (filmExtensions.contains(fileExtension(p))) {
      films.add(File(p).absolute.path);
    } else {
      skipped.add(fileName(p));
    }
  }
  return (films: films, dcps: dcps, groups: groups, skipped: skipped);
}

/// The DCP folders right inside [folder], by name (0.42.2).
List<String> dcpFoldersIn(String folder) {
  try {
    return [
      for (final e in Directory(folder).listSync(followLinks: false))
        if (e is Directory && isDcpFolder(e.path)) e.absolute.path,
    ]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  } on FileSystemException {
    return const [];
  }
}

/// A folder that holds several DCPs (0.42.2): each one as its own item, all ticked; the ones the operator keeps
/// (none: Cancel or Esc).
Future<List<String>> offerDcps(BuildContext context, String folder, List<String> dcps) async {
  final s = AppScope.of(context).strings;
  final t = s.dcp;
  final chosen = {...dcps};
  final r = await showDialog<List<String>>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setState) {
      void add() => Navigator.of(ctx).pop([for (final d in dcps) if (chosen.contains(d)) d]);
      void cancel() => Navigator.of(ctx).pop(const <String>[]);
      return KeyedDialog(
        title: t.offerTitle(fileName(folder)),
        onYes: chosen.isEmpty ? cancel : add,
        onNo: cancel,
        body: SizedBox(
          width: 560,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(t.offerBody),
            const SizedBox(height: 8),
            for (final d in dcps)
              CheckboxListTile(
                key: Key('dcp-offer-${fileName(d)}'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: chosen.contains(d),
                title: Text(fileName(d)),
                onChanged: (v) => setState(() => v == true ? chosen.add(d) : chosen.remove(d)),
              ),
          ]),
        ),
        actions: [
          keyedButton(ctx, s.cancel, 'Esc', TextButton(key: const Key('dcp-offer-cancel'), onPressed: cancel, child: Text(s.cancel))),
          keyedButton(
              ctx,
              t.offerAdd(chosen.length),
              'Enter',
              FilledButton(
                  key: const Key('dcp-offer-add'), onPressed: chosen.isEmpty ? null : add, child: Text(t.offerAdd(chosen.length)))),
        ],
      );
    }),
  );
  return r ?? const [];
}

/// Adds what [paths] (picked in Add films, dropped on the playlist, or a folder from Add DCP folder) hold at [at]
/// (null = the end), as [sortAdded] sorts them; the paths it cannot add are named in a message (0.42.2).
Future<void> addPaths(BuildContext context, List<String> paths, {int? at}) async {
  final scope = AppScope.of(context);
  final s = scope.strings;
  final pb = scope.playback;
  final sorted = sortAdded(paths);
  final films = sorted.films, skipped = sorted.skipped;
  final dcps = [...sorted.dcps];
  for (final (folder, inside) in sorted.groups) {
    if (!context.mounted) return;
    for (final d in await offerDcps(context, folder, inside)) {
      if (!dcps.contains(d)) dcps.add(d);
    }
  }
  if (!context.mounted) return;
  try {
    if (films.isNotEmpty) await addFilms(context, films, at: at);
    // (each at [at]: the last first, so they keep their order)
    for (final d in at == null ? dcps : dcps.reversed) {
      if (!context.mounted) return;
      await addDcpFolder(context, d, at: at);
    }
  } on EngineRefused catch (e) {
    pb.message = scope.strings.msg(e.msg);
    return;
  } on ShowFileException catch (e) {
    if (context.mounted) await showMessage(context, s.showProblems(e.path ?? ''), [for (final p in e.problems) s.showProblem(p)]);
    return;
  }
  if (skipped.isNotEmpty) {
    final note = s.droppedSkipped(skipped);
    pb.message = films.isEmpty && dcps.isEmpty ? note : '${pb.message ?? ''}. $note';
  }
}

/// Files dropped on the playlist: added at [at] (null = the end) as [addPaths] adds them.
Future<void> addDroppedFiles(BuildContext context, List<String> paths, {int? at}) async {
  final scope = AppScope.of(context);
  final s = scope.strings;
  final pb = scope.playback;
  if (scope.editor == null) {
    pb.message = s.editingOff;
    return;
  }
  if (pb.state.showPath == null) {
    pb.message = s.noShowToEdit;
    return;
  }
  await addPaths(context, paths, at: at);
}

/// Add DCP folder (0.42.2, next to Add films; the Show file menu's Add a DCP folder… since 0.37.0): a DCP folder, or a
/// folder that holds DCPs (several are offered), after the selected item.
Future<void> pickDcpFolder(BuildContext context) async {
  final scope = AppScope.of(context);
  final ed = scope.editor;
  final pb = scope.playback;
  if (ed == null || pb.state.showPath == null) {
    pb.message = ed == null ? scope.strings.editingOff : scope.strings.noShowToEdit;
    return;
  }
  final d = await ed.pickFolder();
  if (d == null || !context.mounted) return;
  if (!isDcpFolder(d) && dcpFoldersIn(d).isEmpty) {
    pb.message = scope.strings.dcp.noDcp(fileName(d));
    return;
  }
  final st = pb.state;
  await addPaths(context, [d], at: st.show.items.isEmpty ? 0 : st.selected + 1);
}

/// Moves item [id] to place [to] (a row dragged by its handle); the selection goes with it.
Future<void> moveItem(BuildContext context, String id, int to) async {
  final scope = AppScope.of(context);
  final pb = scope.playback;
  final ed = scope.editor;
  if (ed == null) return;
  pb.message = null;
  try {
    final r = await ed.apply(MoveItem(id, to));
    // 0.50.0 (P16, item 23e): a drag is a named step of the undo history
    final title = r.before.items.where((it) => it.id == id).firstOrNull?.displayTitle ?? id;
    scope.source.rememberEdit(r, scope.strings.pc.stepMoved(title));
    final i = r.after.items.indexWhere((it) => it.id == id);
    if (i >= 0) pb.commands.select(i);
  } on EngineRefused catch (e) {
    pb.message = scope.strings.msg(e.msg);
  } on ShowFileException catch (e) {
    if (context.mounted) await showMessage(context, scope.strings.showProblems(e.path ?? ''), [for (final p in e.problems) scope.strings.showProblem(p)]);
  }
}

/// 0.28.0 (P11t): [it] out of the playlist at once, no question any more; Ctrl+Z puts it back (the
/// engine refuses the loaded film, and the status line says why).
Future<void> removeItemNow(BuildContext context, ShowItem it) async {
  final scope = AppScope.of(context);
  final s = scope.strings;
  final pb = scope.playback;
  final ed = scope.editor;
  if (ed == null) {
    pb.message = s.editingOff;
    return;
  }
  try {
    final r = await ed.apply(RemoveItem(it.id));
    scope.source.rememberEdit(r, it.displayTitle);
    pb.message = s.pl.removed(it.displayTitle);
    if (context.mounted) announce(context, pb.message!);
    // 0.50.0 (P16, item 23e): a note with Undo (a remove never asks: undo replaces the question)
    if (context.mounted) {
      final src = scope.source;
      // (this removal only: a later change makes the note's Undo say so; a newer note replaces this one)
      final step = src.lastStep;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          key: const Key('removed-note'),
          content: Text(s.pc.removedNote(it.displayTitle)),
          duration: const Duration(seconds: 8),
          action: SnackBarAction(label: s.pc.undoAction, onPressed: () => unawaited(src.undoIfLast(step))),
        ));
    }
  } on EngineRefused catch (e) {
    pb.message = s.msg(e.msg);
  } on ShowFileException catch (e) {
    if (context.mounted) await showMessage(context, s.showProblems(e.path ?? ''), [for (final p in e.problems) s.showProblem(p)]);
  }
}
