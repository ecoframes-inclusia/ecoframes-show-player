// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The workspace's keys (P5): Ctrl+1 .. Ctrl+9 and Ctrl+0 show or hide the panels (layout.dart
/// `PanelId.digit`), Ctrl+P the Projector panel (P6), Ctrl+Shift+1 .. Ctrl+Shift+4 the kit's own
/// panels (P9), Alt+1 .. Alt+5 the layouts (0.11.1, the menu's order), Ctrl+, opens the settings
/// (the language and the skin); P11a: Ctrl+Shift+L unlocks or locks the panels for moving,
/// Ctrl+Shift+arrows move the chosen one (not Ctrl+Alt+arrows: Intel's graphics drivers turn the
/// screen with those). 0.15.0 (P11d): the keys of the panels that were merged still work, on the
/// panel that has them now: Ctrl+5 (Meters) shows the Kit panel and its meters, Ctrl+8 (Show log)
/// and Ctrl+Shift+6 (Kit log) Logs on that tab, Ctrl+Shift+4 (Kit tools) and Ctrl+Shift+5
/// (Profiles) Kit setup on that tab. 0.16.0 (P11e): Ctrl+Shift+E the Edit panel. They sit next to the key map (shortcuts/key_map.dart) and are
/// listed on the F1 sheet.
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'layout.dart';

/// P11a: the panels unlocked or locked ([move] null), or the chosen panel moved one step.
class ArrangeIntent extends Intent {
  const ArrangeIntent([this.move]);

  final MoveDirection? move;
}

/// [panel] shown or hidden (on [tab]; [reveal]: shown, never hidden), or [layout] in use; neither =
/// the settings.
class WorkspaceIntent extends Intent {
  const WorkspaceIntent(this.panel, {this.layout, this.tab, this.reveal = false});

  final PanelId? panel;
  final NamedLayout? layout;
  final String? tab;
  final bool reveal;
}

const _digits = [
  LogicalKeyboardKey.digit0, LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2, LogicalKeyboardKey.digit3, //
  LogicalKeyboardKey.digit4, LogicalKeyboardKey.digit5, LogicalKeyboardKey.digit6, LogicalKeyboardKey.digit7,
  LogicalKeyboardKey.digit8, LogicalKeyboardKey.digit9,
];
const _numpad = [
  LogicalKeyboardKey.numpad0, LogicalKeyboardKey.numpad1, LogicalKeyboardKey.numpad2, LogicalKeyboardKey.numpad3, //
  LogicalKeyboardKey.numpad4, LogicalKeyboardKey.numpad5, LogicalKeyboardKey.numpad6, LogicalKeyboardKey.numpad7,
  LogicalKeyboardKey.numpad8, LogicalKeyboardKey.numpad9,
];

/// A key of the workspace that is not a panel's own (0.15.0): the keys of the panels merged into
/// others, and what they do now.
class PanelAlias {
  const PanelAlias(this.label, this.intent);

  final String label;
  final WorkspaceIntent intent;
}

/// The keys of 0.14.0's panels that live on in the merged ones (0.15.0), on the F1 sheet and in the
/// Workspace menu: Ctrl+5 the meters, the tabs' keys.
const panelAliases = [
  PanelAlias(metersKeyLabel, WorkspaceIntent(PanelId.kit, reveal: true)),
  PanelAlias('Ctrl+Shift+5', WorkspaceIntent(PanelId.kitSetup, tab: PanelTabs.profiles)),
  PanelAlias('Ctrl+Shift+6', WorkspaceIntent(PanelId.logs, tab: PanelTabs.kitLog)),
];

/// The old Meters key (0.15.0: the Kit panel and its meters).
const metersKeyLabel = 'Ctrl+5';

Map<ShortcutActivator, Intent> workspaceShortcuts() => {
      for (final p in PanelId.values)
        if (p.digit != null) ...{
          SingleActivator(_digits[p.digit!], control: true): WorkspaceIntent(p, tab: p.tabs.firstOrNull),
          SingleActivator(_numpad[p.digit!], control: true): WorkspaceIntent(p, tab: p.tabs.firstOrNull),
        },
      // 0.15.0: Ctrl+5, the old Meters panel's key: the Kit panel with its meters.
      SingleActivator(_digits[5], control: true): const WorkspaceIntent(PanelId.kit, reveal: true),
      SingleActivator(_numpad[5], control: true): const WorkspaceIntent(PanelId.kit, reveal: true),
      // The kit's own panels (P9): Ctrl+Shift+1 .. Ctrl+Shift+4 (the digit row; Windows gives the digit
      // itself as the key with Shift held, the numpad gives no digit with Shift).
      for (final p in PanelId.values)
        if (p.kitDigit != null)
          SingleActivator(_digits[p.kitDigit!], control: true, shift: true): WorkspaceIntent(p, tab: p.tabs.firstOrNull),
      // 0.15.0: Ctrl+Shift+5 (Profiles) and Ctrl+Shift+6 (Kit log), now tabs.
      SingleActivator(_digits[5], control: true, shift: true): const WorkspaceIntent(PanelId.kitSetup, tab: PanelTabs.profiles),
      SingleActivator(_digits[6], control: true, shift: true): const WorkspaceIntent(PanelId.logs, tab: PanelTabs.kitLog),
      const SingleActivator(LogicalKeyboardKey.keyP, control: true): const WorkspaceIntent(PanelId.projector),
      // 0.18.0 (P11g): the Setup patterns panel, next to the Projector's key (P for patterns).
      const SingleActivator(LogicalKeyboardKey.keyP, control: true, shift: true):
          const WorkspaceIntent(PanelId.patterns, tab: PanelTabs.patterns),
      // 0.19.0 (P11h): the Radio / Music panel (R for radio; Ctrl+R is the report, R alone resume).
      const SingleActivator(LogicalKeyboardKey.keyR, control: true, shift: true): const WorkspaceIntent(PanelId.music),
      // 0.21.0 (P11j): the Announcements panel (V for voice; Ctrl+Shift+A is the kit's ON AIR).
      const SingleActivator(LogicalKeyboardKey.keyV, control: true, shift: true): const WorkspaceIntent(PanelId.announcements),
      // 0.16.0 (P11e): the Edit panel (E edits too: the dialog, or this panel when it shows).
      const SingleActivator(LogicalKeyboardKey.keyE, control: true, shift: true): const WorkspaceIntent(PanelId.edit),
      // The layouts (0.11.1): Alt+1 .. Alt+5 (the digit row; Alt with the numpad's digits types a
      // character code on Windows).
      for (final l in NamedLayout.values) SingleActivator(_digits[l.index + 1], alt: true): WorkspaceIntent(null, layout: l),
      const SingleActivator(LogicalKeyboardKey.comma, control: true): const WorkspaceIntent(null),
      const SingleActivator(LogicalKeyboardKey.keyL, control: true, shift: true): const ArrangeIntent(),
      const SingleActivator(LogicalKeyboardKey.arrowLeft, control: true, shift: true): const ArrangeIntent(MoveDirection.left),
      const SingleActivator(LogicalKeyboardKey.arrowRight, control: true, shift: true): const ArrangeIntent(MoveDirection.right),
      const SingleActivator(LogicalKeyboardKey.arrowUp, control: true, shift: true): const ArrangeIntent(MoveDirection.up),
      const SingleActivator(LogicalKeyboardKey.arrowDown, control: true, shift: true): const ArrangeIntent(MoveDirection.down),
    };

/// How the key that unlocks or locks the panels is written (P11a).
const arrangeKeyLabel = 'Ctrl+Shift+L';

/// How [p]'s key is written ("Ctrl+3", "Ctrl+Shift+2"), or null when it has none.
String? panelKeyLabel(PanelId p) => switch (p) {
      PanelId.projector => 'Ctrl+P',
      PanelId.edit => editPanelKeyLabel,
      PanelId.patterns => patternsKeyLabel,
      PanelId.music => musicKeyLabel,
      PanelId.announcements => announcementsKeyLabel,
      _ => p.kitDigit != null ? 'Ctrl+Shift+${p.kitDigit}' : (p.digit == null ? null : 'Ctrl+${p.digit}'),
    };

/// 0.16.0 (P11e): the Edit panel's key (E for Edit, as the item editor's; Ctrl+E is the show's
/// settings, Ctrl+Shift+S Save as; nothing else uses it).
const editPanelKeyLabel = 'Ctrl+Shift+E';

/// 0.18.0 (P11g): the Setup patterns panel's key (Ctrl+P is the Projector panel; Ctrl+Shift+P was free).
const patternsKeyLabel = 'Ctrl+Shift+P';

/// 0.19.0 (P11h): the Radio / Music panel's key (Ctrl+R is the report and R resume; Ctrl+Shift+R was
/// free, also in the source viewer's and the editors' keys).
const musicKeyLabel = 'Ctrl+Shift+R';

/// 0.21.0 (P11j): the Announcements panel's key (V for voice: Ctrl+Shift+A is the kit's ON AIR, A alone
/// the timed start's arm; Ctrl+Shift+V was free everywhere, the source viewer's and the editors' keys too).
const announcementsKeyLabel = 'Ctrl+Shift+V';

/// How the key of [p]'s [tab] is written (0.15.0): its own key for the first tab, the merged
/// panel's old key for the second.
String? tabKeyLabel(PanelId p, String tab) => switch ((p, tab)) {
      (PanelId.logs, PanelTabs.kitLog) => 'Ctrl+Shift+6',
      (PanelId.kitSetup, PanelTabs.profiles) => 'Ctrl+Shift+5',
      // 0.18.0: the sound check is the panel's second tab, without a key of its own.
      (PanelId.patterns, PanelTabs.sound) => null,
      _ => panelKeyLabel(p),
    };

const settingsKeyLabel = 'Ctrl+,';

/// How [l]'s key is written ("Alt+4").
String layoutKeyLabel(NamedLayout l) => 'Alt+${l.index + 1}';

/// 0.50.0 (P16, item 23f): the text size of the whole app: +1 a step bigger, -1 smaller, 0 back to 100 %.
class TextSizeIntent extends Intent {
  const TextSizeIntent(this.step);

  final int step;
}

/// Ctrl + (Ctrl+=, the numpad's +), Ctrl - (the numpad's -) and Ctrl+Shift+0 (Ctrl+0 stays the Preview panel's).
const textSizeShortcuts = <ShortcutActivator, Intent>{
  SingleActivator(LogicalKeyboardKey.equal, control: true): TextSizeIntent(1),
  SingleActivator(LogicalKeyboardKey.equal, control: true, shift: true): TextSizeIntent(1),
  SingleActivator(LogicalKeyboardKey.numpadAdd, control: true): TextSizeIntent(1),
  SingleActivator(LogicalKeyboardKey.minus, control: true): TextSizeIntent(-1),
  SingleActivator(LogicalKeyboardKey.numpadSubtract, control: true): TextSizeIntent(-1),
  SingleActivator(LogicalKeyboardKey.digit0, control: true, shift: true): TextSizeIntent(0),
};

/// The keys' words on the F1 sheet and in Settings.
const textSizeKeyLabel = 'Ctrl + / Ctrl -';
const textSizeResetKeyLabel = 'Ctrl+Shift+0';