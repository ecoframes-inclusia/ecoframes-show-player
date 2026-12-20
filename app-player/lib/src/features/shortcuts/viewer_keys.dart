// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Resolve keys (P11b, the design notes of the player "Version 0.13.0 (P11b)"): one table next to the key
/// map, and what each key does on the viewer that has the keys (the SOURCE / PROGRAM indicator).
/// On the source viewer every key does what Resolve does; on the program (what the audience sees and
/// hears) the safety rules of player_core's `programSeekRefusal` decide, and J never works.
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../workspace/layout.dart';
import '../../workspace/workspace.dart' show ToggleMaximised;
import '../intermission/split_dialog.dart';
import '../safety/confirm.dart';
import 'action_runner.dart';
import 'key_map.dart';

class ViewerBinding {
  const ViewerBinding(this.action, this.label, this.activators);

  final ViewerAction action;
  final String label;
  final List<ShortcutActivator> activators;
}

/// The keys of their own (the program's key map keeps Space, I, O, Up, Down, Enter, 1 2 3; with
/// the keys on the source viewer those act there: [sourceMeaning]). J, K, L and the other one-shot
/// keys do not repeat when held (a held L must not race to 8x); the arrows do (a held arrow steps
/// frame after frame, as in Resolve).
const viewerKeyMap = <ViewerBinding>[
  ViewerBinding(ViewerAction.reverse, 'J', [SingleActivator(LogicalKeyboardKey.keyJ, includeRepeats: false)]),
  ViewerBinding(ViewerAction.stop, 'K', [SingleActivator(LogicalKeyboardKey.keyK, includeRepeats: false)]),
  ViewerBinding(ViewerAction.forward, 'L', [SingleActivator(LogicalKeyboardKey.keyL, includeRepeats: false)]),
  ViewerBinding(ViewerAction.frameBack, 'Left', [SingleActivator(LogicalKeyboardKey.arrowLeft)]),
  ViewerBinding(ViewerAction.frameForward, 'Right', [SingleActivator(LogicalKeyboardKey.arrowRight)]),
  ViewerBinding(ViewerAction.secondBack, 'Shift+Left', [SingleActivator(LogicalKeyboardKey.arrowLeft, shift: true)]),
  ViewerBinding(ViewerAction.secondForward, 'Shift+Right', [SingleActivator(LogicalKeyboardKey.arrowRight, shift: true)]),
  ViewerBinding(ViewerAction.toStart, 'Home', [SingleActivator(LogicalKeyboardKey.home)]),
  ViewerBinding(ViewerAction.toEnd, 'End', [SingleActivator(LogicalKeyboardKey.end)]),
  ViewerBinding(ViewerAction.goToIn, 'Shift+I', [SingleActivator(LogicalKeyboardKey.keyI, shift: true, includeRepeats: false)]),
  ViewerBinding(ViewerAction.goToOut, 'Shift+O', [SingleActivator(LogicalKeyboardKey.keyO, shift: true, includeRepeats: false)]),
  ViewerBinding(ViewerAction.clearBoth, 'Alt+X', [SingleActivator(LogicalKeyboardKey.keyX, alt: true, includeRepeats: false)]),
  ViewerBinding(ViewerAction.openSource, 'T', [SingleActivator(LogicalKeyboardKey.keyT, includeRepeats: false)]),
  ViewerBinding(ViewerAction.prevItem, 'Page Up', [SingleActivator(LogicalKeyboardKey.pageUp, includeRepeats: false)]),
  ViewerBinding(ViewerAction.nextItem, 'Page Down', [SingleActivator(LogicalKeyboardKey.pageDown, includeRepeats: false)]),
  ViewerBinding(ViewerAction.switchViewer, 'Q', [SingleActivator(LogicalKeyboardKey.keyQ, includeRepeats: false)]),
  ViewerBinding(ViewerAction.closeSource, 'Ctrl+W', [SingleActivator(LogicalKeyboardKey.keyW, control: true, includeRepeats: false)]),
  ViewerBinding(ViewerAction.undo, 'Ctrl+Z', [SingleActivator(LogicalKeyboardKey.keyZ, control: true, includeRepeats: false)]),
  // 0.38.0 (P12e): Resolve's redo and Cinema Viewer. 0.50.0 (P16, item 23e): Ctrl+Y as well (Windows' redo).
  ViewerBinding(ViewerAction.redo, 'Ctrl+Y / Ctrl+Shift+Z', [
    SingleActivator(LogicalKeyboardKey.keyY, control: true, includeRepeats: false),
    SingleActivator(LogicalKeyboardKey.keyZ, control: true, shift: true, includeRepeats: false),
  ]),
  ViewerBinding(ViewerAction.cinemaViewer, 'Ctrl+F', [SingleActivator(LogicalKeyboardKey.keyF, control: true, includeRepeats: false)]),
  ViewerBinding(ViewerAction.split, 'Ctrl+B', [SingleActivator(LogicalKeyboardKey.keyB, control: true, includeRepeats: false)]),
  // 0.39.0 (P12f): the credits point by hand
  ViewerBinding(ViewerAction.markCredits, 'Alt+C', [SingleActivator(LogicalKeyboardKey.keyC, alt: true, includeRepeats: false)]),
  ViewerBinding(ViewerAction.toggleSound, 'Shift+M', [SingleActivator(LogicalKeyboardKey.keyM, shift: true, includeRepeats: false)]),
  ViewerBinding(ViewerAction.projectorWindow, 'Shift+F11', [SingleActivator(LogicalKeyboardKey.f11, shift: true, includeRepeats: false)]),
];

/// The program's keys that act on the source viewer while it has the keys.
const sourceMeaning = <PlayerAction, ViewerAction>{
  PlayerAction.playPause: ViewerAction.playStop,
  PlayerAction.setIn: ViewerAction.setIn,
  PlayerAction.setOut: ViewerAction.setOut,
  PlayerAction.clearIn: ViewerAction.clearIn,
  PlayerAction.clearOut: ViewerAction.clearOut,
  PlayerAction.selectUp: ViewerAction.prevMark,
  PlayerAction.selectDown: ViewerAction.nextMark,
  PlayerAction.cueSelected: ViewerAction.openSource,
  PlayerAction.jumpOut10: ViewerAction.jumpOut10,
  PlayerAction.jumpOut20: ViewerAction.jumpOut20,
  PlayerAction.jumpOut30: ViewerAction.jumpOut30,
};

/// Keys a focused control of a kit panel keeps for itself (as the key map's Space, Enter, Up, Down).
const viewerControlKeys = {
  ViewerAction.frameBack,
  ViewerAction.frameForward,
  ViewerAction.toStart,
  ViewerAction.toEnd,
  ViewerAction.prevItem,
  ViewerAction.nextItem,
};

String viewerKeyLabel(ViewerAction a) => viewerKeyMap.where((k) => k.action == a).firstOrNull?.label ?? switch (a) {
      ViewerAction.playStop => keyLabel(PlayerAction.playPause),
      ViewerAction.setIn => keyLabel(PlayerAction.setIn),
      ViewerAction.setOut => keyLabel(PlayerAction.setOut),
      ViewerAction.clearIn => keyLabel(PlayerAction.clearIn),
      ViewerAction.clearOut => keyLabel(PlayerAction.clearOut),
      ViewerAction.prevMark => 'Up',
      ViewerAction.nextMark => 'Down',
      ViewerAction.jumpOut10 => '1',
      ViewerAction.jumpOut20 => '2',
      ViewerAction.jumpOut30 => '3',
      _ => '',
    };

class ViewerIntent extends Intent {
  const ViewerIntent(this.action);

  final ViewerAction action;
}

Map<ShortcutActivator, Intent> viewerShortcuts() => {
      for (final k in viewerKeyMap)
        for (final a in k.activators) a: ViewerIntent(k.action),
    };

/// Where the operator works, for the program's rule: the Rehearsal or Setup layout, a --rehearsal run.
ProgramContext programContext(AppScope scope) => ProgramContext(
      rehearsalLayout: const {NamedLayout.rehearsal, NamedLayout.setup}.contains(scope.workspace.state.active),
      rehearsalRun: scope.playback.rehearsalRun,
    );

/// Runs [a] on the viewer that has the keys.
Future<void> runViewerAction(BuildContext context, ViewerAction a) async {
  final scope = AppScope.of(context);
  final src = scope.source;
  // Keys that are not about one viewer.
  switch (a) {
    case ViewerAction.openSource when src.split != null && src.sourceFocused:
      // Enter while SPLIT HERE is being prepared: the dialog.
      if (context.mounted) await showSplitDialog(context);
      return;
    case ViewerAction.switchViewer:
      final m = src.toggleFocus();
      if (m != null) scope.playback.message = scope.strings.msg(m);
      return;
    case ViewerAction.openSource:
      await src.openItem(scope.playback.state.selected);
      return;
    case ViewerAction.closeSource:
      if (src.isOpen) await src.close();
      return;
    case ViewerAction.undo:
      await src.undo();
      final m = src.message;
      if (!src.sourceFocused && m != null) scope.playback.message = scope.strings.msg(m);
      return;
    case ViewerAction.redo:
      await src.redo();
      final m = src.message;
      if (!src.sourceFocused && m != null) scope.playback.message = scope.strings.msg(m);
      return;
    case ViewerAction.cinemaViewer:
      // 0.38.0 (P12e): the Preview over the whole operator screen (the workspace's maximise), or back
      scope.workspace.apply(const ToggleMaximised(PanelId.preview));
      return;
    case ViewerAction.projectorWindow:
      await toggleProjectorWindow(context);
      return;
    case ViewerAction.toggleSound:
      // Shift+M: the source viewer's sound, whichever viewer has the keys (M stays the program's
      // confidence monitor).
      if (src.isOpen) await src.toggleSound();
      return;
    case ViewerAction.markCredits:
      await markCreditsHere(scope);
      return;
    case ViewerAction.split:
      // P11c: SPLIT HERE, the source viewer's only (never the film the audience sees). Again, or
      // Enter, while it is being prepared: the dialog.
      if (!src.sourceFocused && !src.isOpen) {
        scope.playback.message = scope.strings.splitSourceOnly;
        return;
      }
      if (src.split != null) {
        if (context.mounted) await showSplitDialog(context);
        return;
      }
      src.setFocus(ViewerFocus.source);
      await src.startSplit();
      final m = src.message;
      if (src.split == null && m != null && !src.sourceFocused) scope.playback.message = scope.strings.msg(m);
      return;
    default:
  }
  if (src.sourceFocused) return _onSource(scope, a);
  if (!context.mounted) return;
  await _onProgram(context, scope, a);
}

Future<void> _onSource(AppScope scope, ViewerAction a) async {
  final src = scope.source;
  src.say(null);
  switch (a) {
    case ViewerAction.reverse:
      await src.reverse();
    case ViewerAction.stop:
      await src.stop();
    case ViewerAction.forward:
      await src.forward();
    case ViewerAction.playStop:
      await src.playStop();
    case ViewerAction.frameBack:
      await src.step(-1);
    case ViewerAction.frameForward:
      await src.step(1);
    case ViewerAction.secondBack:
      await src.seekBy(-1);
    case ViewerAction.secondForward:
      await src.seekBy(1);
    case ViewerAction.prevMark:
      await src.mark(forward: false);
    case ViewerAction.nextMark:
      await src.mark(forward: true);
    case ViewerAction.toStart:
      await src.toStart();
    case ViewerAction.toEnd:
      await src.toEnd();
    case ViewerAction.setIn:
      await src.setIn();
    case ViewerAction.setOut:
      await src.setOut();
    case ViewerAction.clearIn:
      await src.clearIn();
    case ViewerAction.clearOut:
      await src.clearOut();
    case ViewerAction.clearBoth:
      await src.clearBoth();
    case ViewerAction.goToIn:
      await src.goToIn();
    case ViewerAction.goToOut:
      await src.goToOut();
    case ViewerAction.prevItem:
      await src.openNext(-1);
    case ViewerAction.nextItem:
      await src.openNext(1);
    case ViewerAction.toggleSound:
      await src.toggleSound();
    case ViewerAction.jumpOut10:
      await src.jumpBeforeOut(10);
    case ViewerAction.jumpOut20:
      await src.jumpBeforeOut(20);
    case ViewerAction.jumpOut30:
      await src.jumpBeforeOut(30);
    case ViewerAction.openSource || ViewerAction.switchViewer || ViewerAction.closeSource || ViewerAction.undo ||
          ViewerAction.redo || ViewerAction.cinemaViewer || ViewerAction.projectorWindow || ViewerAction.split ||
          ViewerAction.markCredits:
      break; // above
  }
}

/// The Resolve keys on the program. K and L are the program's own Pause and Play (Pause asks first
/// while the film plays, as Space does); J never; the frame and seek keys only where
/// `programSeekRefusal` allows; the clear keys always (clearing never moves the film).
Future<void> _onProgram(BuildContext context, AppScope scope, ViewerAction a) async {
  final pb = scope.playback;
  final st = pb.state;
  final s = scope.strings;
  pb.message = null;
  switch (a) {
    case ViewerAction.reverse:
      pb.message = s.msg(programReverseRefusal);
      return;
    case ViewerAction.stop:
      // K: stop = Pause, only while the film plays (it asks first, as Space does).
      if (st.filmPlaying) await runAction(context, PlayerAction.playPause);
      return;
    case ViewerAction.forward:
      // L: Play a stopped film at 1x (never faster on the projector); armed: GO is Space only.
      if (st.armed) {
        pb.message = s.msg(const Msg('viewer.program_go_space', 'The film is armed: GO is Space.'));
      } else if (st.output == Output.film && st.paused && !st.ended) {
        await runAction(context, PlayerAction.playPause);
      } else if (st.filmPlaying) {
        pb.message = s.msg(programReverseRefusal);
      }
      return;
    case ViewerAction.clearBoth:
      await _program(scope, a);
      return;
    case ViewerAction.prevItem || ViewerAction.nextItem:
      // Page Up / Page Down on the program: the playlist's selection (as Up and Down).
      pb.commands.select(st.selected + (a == ViewerAction.prevItem ? -1 : 1));
      return;
    case _ when programSeekActions.contains(a):
      final refusal = programSeekRefusal(st, programContext(scope));
      if (refusal != null) {
        pb.message = s.msg(refusal);
        return;
      }
      await _program(scope, a);
      return;
    default:
      return;
  }
}

Future<void> _program(AppScope scope, ViewerAction a, {double? at}) async {
  final pb = scope.playback;
  final before = pb.state.item;
  try {
    if (at != null) {
      await pb.commands.programSeek(at, programContext(scope));
    } else {
      await pb.commands.program(a, programContext(scope));
    }
    final after = pb.state.item;
    if (a == ViewerAction.clearBoth && before != null && after != null && (before.inS != null || before.outS != null)) {
      scope.source.remember(MarkChange(itemId: before.id, title: before.displayTitle, inBefore: before.inS, outBefore: before.outS));
    }
  } on EngineRefused catch (e) {
    pb.message = scope.strings.msg(e.msg);
  }
}

/// The program's scrubber (only where its rule allows; else the reason under the transport).
Future<void> programScrub(BuildContext context, double t) async {
  final scope = AppScope.of(context);
  final refusal = programSeekRefusal(scope.playback.state, programContext(scope));
  if (refusal != null) {
    scope.playback.message = scope.strings.msg(refusal);
    return;
  }
  await _program(scope, ViewerAction.toStart, at: t);
}

/// Shift+F11 and the Workspace menu: the projector's window full screen or a window. Asks first when
/// the audience would see the desktop (a film loaded, the projector an extended display).
Future<void> toggleProjectorWindow(BuildContext context) async {
  final scope = AppScope.of(context);
  final st = scope.playback.state;
  final s = scope.strings;
  // 0.45.1 (P12o): a minimized projector window comes back first, as it was (the banner names this key)
  if (st.projectorMinimized) {
    try {
      await scope.playback.commands.restoreProjectorWindow();
    } on EngineRefused catch (e) {
      scope.playback.message = s.msg(e.msg);
    }
    return;
  }
  final toWindow = st.projectorFullScreen;
  if (toWindow && !st.projectorOneScreen && st.locked) {
    final yes = await askYesNo(context,
        title: s.projectorWindowAskTitle, body: s.projectorWindowAskBody, yes: s.projectorWindowAskYes, no: s.projectorWindowAskNo);
    if (!yes) return;
  }
  try {
    await scope.playback.commands.setProjectorFullScreen(!toWindow);
  } on EngineRefused catch (e) {
    scope.playback.message = s.msg(e.msg);
  }
}

/// 0.39.0 (P12f): Alt+C, the credits start at the frame on screen: the source viewer's film when it has the keys,
/// else the projector's. Kept with the item (`credits_s`); the Inspector's Film information then offers a lights
/// cue and an earlier end, never applied by itself.
Future<void> markCreditsHere(AppScope scope) async {
  final src = scope.source, st = scope.playback.state, s = scope.strings;
  final ed = scope.editor;
  String? id;
  double? at;
  FrameRate? rate;
  if (src.isOpen && src.sourceFocused && src.state.itemId != null) {
    id = src.state.itemId;
    at = src.state.position;
    rate = src.state.frameRate;
  } else if (st.output == Output.film && st.item != null) {
    id = st.item!.id;
    at = st.position;
  }
  void say(String m) => src.sourceFocused ? src.say(Msg('viewer.credits', m)) : scope.playback.message = m;
  if (id == null || at == null || ed == null) return say(s.creditsNoFilm);
  final item = st.show.items.where((i) => i.id == id).firstOrNull;
  if (item == null) return say(s.creditsNoFilm);
  final t = (at * 1000).round() / 1000;
  try {
    await ed.apply(EditItem(id, {creditsKey: t}));
    say(s.creditsMarked(item.displayTitle, s.inOutTime(t, rate)));
  } on EngineRefused catch (e) {
    say(s.msg(e.msg));
  }
}
