// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:flutter/widgets.dart';
import 'package:player_core/player_core.dart';

import '../../app/attention.dart' show attentionDismissals;
import '../../app/scope.dart';
import '../checks/checks_sheet.dart';
import '../editor/editor_actions.dart';
import '../intermission/intermission_actions.dart';
import '../kit/kit_actions.dart';
import '../playlist/item_actions.dart';
import '../safety/confirm.dart';
import '../../workspace/arrange.dart' show announce;
import '../../workspace/layout.dart' show PanelId;
import '../../workspace/workspace.dart' show ToggleMaximised;

/// Runs an operator action from a key or a button: the F1 sheet and the playlist selection here,
/// a confirmation first when [a] would interrupt a running film, then the command. A refusal is
/// shown under the transport.
///
/// 0.56.3 (F11, our card of 2026-11-18): [fromClick] (a click on a button, not a key or a remote): Pause pauses a
/// playing film at once, without the question (Space, K and OSC still ask: a key can be pressed by accident); an
/// intermission's own question stays.
Future<void> runAction(BuildContext context, PlayerAction a, {int? cueIndex, bool fromClick = false}) async {
  final scope = AppScope.of(context);
  final pb = scope.playback;
  // 0.56.5 (F13, our card of 2026-11-18): Quit always asks, and the answer says whether the projector closes too
  if (a == PlayerAction.quit || a == PlayerAction.quitCloseProjector) {
    final way = await askQuit(context);
    if (way == null || !context.mounted) return;
    pb.message = null;
    try {
      await pb.commands.perform(way);
    } on EngineRefused catch (e) {
      pb.message = scope.strings.msg(e.msg);
    }
    return;
  }
  // P11e: Esc also ends a multi-selection (and still dismisses what it dismisses).
  if (a == PlayerAction.dismiss && pb.clearMulti()) announce(context, scope.strings.selectedCount(1));
  switch (a) {
    case PlayerAction.help:
      await showShortcutSheet(context);
      return;
    case PlayerAction.checks:
      await showChecksSheet(context);
      return;
    // 0.56.2 (F01): Shift+Esc dismisses the warning strips shown (never one that stops a show), until the player restarts
    case PlayerAction.dismissWarnings:
      if (attentionDismissals.dismissShown()) announce(context, scope.strings.stripDismissed);
      return;
    case PlayerAction.selectUp:
      pb.selectOnly(pb.state.selected - 1);
      return;
    case PlayerAction.selectDown:
      pb.selectOnly(pb.state.selected + 1);
      return;
    // P11e: several items (the Edit panel edits them together).
    case PlayerAction.selectExtendUp || PlayerAction.selectExtendDown:
      pb.selectRange(pb.state.selected + (a == PlayerAction.selectExtendUp ? -1 : 1));
      announce(context, scope.strings.selectedCount(pb.selectedIds.length));
      return;
    case PlayerAction.selectAll:
      pb.selectEvery();
      announce(context, scope.strings.selectedCount(pb.selectedIds.length));
      return;
    case PlayerAction.openShow when pb.state.locked:
      pb.message = scope.strings.confirmBody(PlayerAction.openShow);
      return;
    case _ when editorActions.contains(a):
      await runEditorAction(context, a);
      return;
    case _ when kitActions.contains(a):
      await runKitAction(context, a);
      return;
    case _ when intermissionActions.contains(a):
      await runIntermissionAction(context, a);
      return;
    // P11t: PLAY NOW (its own question in show mode), Play next, the item's menu.
    case _ when itemActions.contains(a):
      await runItemAction(context, a);
      return;
    // P11c: Esc while SPLIT HERE is being prepared cancels it.
    case PlayerAction.dismiss when scope.source.split != null:
      scope.source.cancelSplit();
      return;
    // 0.38.0 (P12e): Esc leaves the Cinema viewer (Ctrl+F), as in Resolve
    case PlayerAction.dismiss when scope.workspace.state.maximised == PanelId.preview:
      scope.workspace.apply(const ToggleMaximised(PanelId.preview));
      return;
    default:
  }
  final inter = pb.state.intermission;
  if (inter != null && pb.commands.needsConfirmation(a)) {
    // P11c: an intermission on the projector: ending it early asks in its own words.
    final s = scope.strings;
    if (!context.mounted) return;
    if (!await askYesNo(context, title: s.intermissionEndAskTitle(a), body: s.intermissionEndAskBody(inter), yes: s.intermissionEndAskYes, no: s.intermissionEndAskNo)) {
      return;
    }
  } else if (pb.commands.needsConfirmation(a) && !(fromClick && a == PlayerAction.playPause)) {
    if (!context.mounted) return;
    if (!await confirmAction(context, a)) return;
  } else if (a == PlayerAction.quit && (scope.showMode?.on ?? false)) {
    // Show mode (P7): the close button, Alt+F4 and Ctrl+Q ask even with no film loaded.
    final s = scope.strings;
    if (!context.mounted) return;
    if (!await askYesNo(context, title: s.confirmTitle(a), body: s.quitShowModeBody, yes: s.quitYes, no: s.quitNo)) return;
  }
  pb.message = null;
  // P11b: the program's I, O, Alt+I and Alt+O can be undone with Ctrl+Z (as the source viewer's).
  final markKey = const {PlayerAction.setIn, PlayerAction.setOut, PlayerAction.clearIn, PlayerAction.clearOut}.contains(a);
  final before = markKey ? pb.state.item : null;
  try {
    if (cueIndex != null) {
      await pb.commands.cue(cueIndex);
    } else {
      await pb.commands.perform(a);
    }
    final after = markKey ? pb.state.item : null;
    if (before != null && after != null && after.id == before.id && (after.inS != before.inS || after.outS != before.outS)) {
      scope.source.remember(MarkChange(
          itemId: before.id, title: before.displayTitle, inBefore: before.inS, outBefore: before.outS, inAfter: after.inS, outAfter: after.outS));
    }
  } on EngineRefused catch (e) {
    pb.message = scope.strings.msg(e.msg);
  } on ShowFileException catch (e) {
    if (context.mounted) await showMessage(context, scope.strings.showProblems(e.path ?? ''), [for (final p in e.problems) scope.strings.showProblem(p)]);
  } catch (e) {
    pb.message = '$e';
  }
}
