// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The key map: one table for the shortcuts, the buttons' hints and the F1 sheet
/// (the design notes of the player "Keys").
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:player_core/player_core.dart';

class KeyBinding {
  const KeyBinding(this.action, this.label, this.activators);

  final PlayerAction action;

  /// How the key is written on the sheet and the buttons.
  final String label;
  final List<ShortcutActivator> activators;
}

const keyMap = <KeyBinding>[
  KeyBinding(PlayerAction.playPause, 'Space', [SingleActivator(LogicalKeyboardKey.space)]),
  // 0.49.0 (item 29): no key repeats: B acts on a 0.5 s hold or a double press (blackout_gate.dart)
  KeyBinding(PlayerAction.blackout, 'B', [SingleActivator(LogicalKeyboardKey.keyB, includeRepeats: false)]),
  KeyBinding(PlayerAction.blackoutSilent, 'Shift+B', [SingleActivator(LogicalKeyboardKey.keyB, shift: true, includeRepeats: false)]),
  // 0.34.0 (P12a): LIGHTS UP latches (U); Shift+U releases it.
  KeyBinding(PlayerAction.lightsUp, 'U', [SingleActivator(LogicalKeyboardKey.keyU)]),
  KeyBinding(PlayerAction.lightsRelease, 'Shift+U', [SingleActivator(LogicalKeyboardKey.keyU, shift: true)]),
  KeyBinding(PlayerAction.stopToBlack, 'Ctrl+.', [SingleActivator(LogicalKeyboardKey.period, control: true)]),
  KeyBinding(PlayerAction.holding, 'H', [SingleActivator(LogicalKeyboardKey.keyH)]),
  KeyBinding(PlayerAction.next, 'N', [SingleActivator(LogicalKeyboardKey.keyN)]),
  KeyBinding(PlayerAction.selectUp, 'Up', [SingleActivator(LogicalKeyboardKey.arrowUp)]),
  KeyBinding(PlayerAction.selectDown, 'Down', [SingleActivator(LogicalKeyboardKey.arrowDown)]),
  // P11e: several items selected (the Edit panel edits them together; Shift+click, Ctrl+click too).
  KeyBinding(PlayerAction.selectExtendUp, 'Shift+Up', [SingleActivator(LogicalKeyboardKey.arrowUp, shift: true)]),
  KeyBinding(PlayerAction.selectExtendDown, 'Shift+Down', [SingleActivator(LogicalKeyboardKey.arrowDown, shift: true)]),
  KeyBinding(PlayerAction.selectAll, 'Ctrl+A', [SingleActivator(LogicalKeyboardKey.keyA, control: true)]),
  KeyBinding(PlayerAction.cueSelected, 'Enter',
      [SingleActivator(LogicalKeyboardKey.enter), SingleActivator(LogicalKeyboardKey.numpadEnter)]),
  // 0.28.0 (P11t): PLAY NOW (in show mode while a film plays: twice within 2 s, action_runner.dart);
  // the selected item's right-click menu from the keyboard.
  KeyBinding(PlayerAction.playNow, 'Shift+Enter', [
    SingleActivator(LogicalKeyboardKey.enter, shift: true),
    SingleActivator(LogicalKeyboardKey.numpadEnter, shift: true),
  ]),
  KeyBinding(PlayerAction.itemMenu, 'Shift+F10',
      [SingleActivator(LogicalKeyboardKey.f10, shift: true), SingleActivator(LogicalKeyboardKey.contextMenu)]),
  KeyBinding(PlayerAction.toggleArm, 'A', [SingleActivator(LogicalKeyboardKey.keyA)]),
  KeyBinding(PlayerAction.dismiss, 'Esc', [SingleActivator(LogicalKeyboardKey.escape)]),
  // 0.56.2 (F01): the warning strips at the top, until the player restarts (the main screen's buttons take no focus)
  KeyBinding(PlayerAction.dismissWarnings, 'Shift+Esc', [SingleActivator(LogicalKeyboardKey.escape, shift: true)]),
  KeyBinding(PlayerAction.checks, 'C', [SingleActivator(LogicalKeyboardKey.keyC)]),
  KeyBinding(PlayerAction.resume, 'R', [SingleActivator(LogicalKeyboardKey.keyR)]),
  // Dual subtitles (P3). Shift+[ is also matched by the character it types ({), whatever the layout.
  KeyBinding(PlayerAction.subBottomEarlier, '[', [SingleActivator(LogicalKeyboardKey.bracketLeft)]),
  KeyBinding(PlayerAction.subBottomLater, ']', [SingleActivator(LogicalKeyboardKey.bracketRight)]),
  KeyBinding(PlayerAction.subBottomToggle, 'S', [SingleActivator(LogicalKeyboardKey.keyS)]),
  KeyBinding(PlayerAction.subTopEarlier, 'Shift+[',
      [SingleActivator(LogicalKeyboardKey.bracketLeft, shift: true), CharacterActivator('{')]),
  KeyBinding(PlayerAction.subTopLater, 'Shift+]',
      [SingleActivator(LogicalKeyboardKey.bracketRight, shift: true), CharacterActivator('}')]),
  KeyBinding(PlayerAction.subTopToggle, 'Shift+S', [SingleActivator(LogicalKeyboardKey.keyS, shift: true)]),
  // In and out points (P3).
  KeyBinding(PlayerAction.setIn, 'I', [SingleActivator(LogicalKeyboardKey.keyI)]),
  KeyBinding(PlayerAction.setOut, 'O', [SingleActivator(LogicalKeyboardKey.keyO)]),
  // P11b, Resolve's keys: Alt+I / Alt+O clear (before 0.13.0 Shift+I / Shift+O, which now go to the
  // in / out point: viewer_keys.dart).
  KeyBinding(PlayerAction.clearIn, 'Alt+I', [SingleActivator(LogicalKeyboardKey.keyI, alt: true)]),
  KeyBinding(PlayerAction.clearOut, 'Alt+O', [SingleActivator(LogicalKeyboardKey.keyO, alt: true)]),
  KeyBinding(PlayerAction.jumpOut10, '1', [SingleActivator(LogicalKeyboardKey.digit1), SingleActivator(LogicalKeyboardKey.numpad1)]),
  KeyBinding(PlayerAction.jumpOut20, '2', [SingleActivator(LogicalKeyboardKey.digit2), SingleActivator(LogicalKeyboardKey.numpad2)]),
  KeyBinding(PlayerAction.monitor, 'M', [SingleActivator(LogicalKeyboardKey.keyM)]),
  KeyBinding(PlayerAction.jumpOut30, '3', [SingleActivator(LogicalKeyboardKey.digit3), SingleActivator(LogicalKeyboardKey.numpad3)]),
  // P11b: Ctrl+K (K is Resolve's stop now: viewer_keys.dart).
  KeyBinding(PlayerAction.openKit, 'Ctrl+K', [SingleActivator(LogicalKeyboardKey.keyK, control: true)]),
  // The playlist editor (P3b). + is also the numpad's and Shift+= on most layouts.
  KeyBinding(PlayerAction.addFilms, 'Insert / +', [
    SingleActivator(LogicalKeyboardKey.insert),
    SingleActivator(LogicalKeyboardKey.numpadAdd),
    CharacterActivator('+'),
  ]),
  KeyBinding(PlayerAction.editItem, 'E / F2', [SingleActivator(LogicalKeyboardKey.keyE), SingleActivator(LogicalKeyboardKey.f2)]),
  // 0.38.0 (P12e): Backspace too, as Resolve's delete.
  KeyBinding(PlayerAction.removeItem, 'Delete', [SingleActivator(LogicalKeyboardKey.delete), SingleActivator(LogicalKeyboardKey.backspace)]),
  KeyBinding(PlayerAction.moveUp, 'Alt+Up', [SingleActivator(LogicalKeyboardKey.arrowUp, alt: true)]),
  KeyBinding(PlayerAction.moveDown, 'Alt+Down', [SingleActivator(LogicalKeyboardKey.arrowDown, alt: true)]),
  KeyBinding(PlayerAction.openShow, 'Ctrl+O', [SingleActivator(LogicalKeyboardKey.keyO, control: true)]),
  KeyBinding(PlayerAction.newShow, 'Ctrl+N', [SingleActivator(LogicalKeyboardKey.keyN, control: true)]),
  KeyBinding(PlayerAction.saveShowAs, 'Ctrl+Shift+S',
      [SingleActivator(LogicalKeyboardKey.keyS, control: true, shift: true)]),
  KeyBinding(PlayerAction.showSettings, 'Ctrl+E', [SingleActivator(LogicalKeyboardKey.keyE, control: true)]),
  KeyBinding(PlayerAction.report, 'Ctrl+R', [SingleActivator(LogicalKeyboardKey.keyR, control: true)]),
  // The kit's controls (P4): two modifiers, so no stray key reaches the broadcasts.
  KeyBinding(PlayerAction.kitOnAir, 'Ctrl+Shift+A', [SingleActivator(LogicalKeyboardKey.keyA, control: true, shift: true)]),
  KeyBinding(PlayerAction.kitShowMode, 'Ctrl+Shift+M', [SingleActivator(LogicalKeyboardKey.keyM, control: true, shift: true)]),
  KeyBinding(PlayerAction.kitPresentation, 'Ctrl+Shift+T',
      [SingleActivator(LogicalKeyboardKey.keyT, control: true, shift: true)]),
  // Cues (P4).
  KeyBinding(PlayerAction.ackPrompt, 'D', [SingleActivator(LogicalKeyboardKey.keyD)]),
  // P11c: the intermission. Ctrl+I asks first; Ctrl+Up / Ctrl+Down only while an intermission runs.
  KeyBinding(PlayerAction.intermissionNow, 'Ctrl+I', [SingleActivator(LogicalKeyboardKey.keyI, control: true)]),
  KeyBinding(PlayerAction.intermissionLater, 'Ctrl+Up', [SingleActivator(LogicalKeyboardKey.arrowUp, control: true)]),
  KeyBinding(PlayerAction.intermissionEarlier, 'Ctrl+Down', [SingleActivator(LogicalKeyboardKey.arrowDown, control: true)]),
  KeyBinding(PlayerAction.joinParts, 'Ctrl+J', [SingleActivator(LogicalKeyboardKey.keyJ, control: true)]),
  KeyBinding(PlayerAction.addIntermission, 'Ctrl+Shift+I', [SingleActivator(LogicalKeyboardKey.keyI, control: true, shift: true)]),
  KeyBinding(PlayerAction.help, 'F1', [SingleActivator(LogicalKeyboardKey.f1)]),
  KeyBinding(PlayerAction.quit, 'Ctrl+Q', [SingleActivator(LogicalKeyboardKey.keyQ, control: true)]),
];

/// How [a]'s key is written; '' for an action without one (P11e: Auto-play all is a menu's and a button's).
String keyLabel(PlayerAction a) => keyMap.where((k) => k.action == a).firstOrNull?.label ?? '';

/// The intent every key and button sends.
class PlayerIntent extends Intent {
  const PlayerIntent(this.action);

  final PlayerAction action;
}

Map<ShortcutActivator, Intent> shortcutMap() => {
      for (final k in keyMap)
        for (final a in k.activators) a: PlayerIntent(k.action),
    };
