// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, item 31, the design audit's fix 2): the one footer of every window: a divider above it, then BLACKOUT
/// (hold or press twice, item 29), the window's secondary actions, a hint of at most two lines (the full text in a
/// tooltip), Cancel and the Primary button (the one Enter or Ctrl+S presses). Every button is 40 px (ButtonSize.dialog);
/// 24 px left and right as the dialogs' padding, 12 px above and below.
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../app/scope.dart';
import '../features/safety/blackout_gate.dart';
import '../features/shortcuts/key_map.dart';
import '../l10n/strings.dart';
import '../theme/skin.dart';
import 'buttons.dart';
import 'icons.dart';
import 'key_tooltip.dart';

class DialogFooter extends StatelessWidget {
  const DialogFooter({
    super.key,
    this.blackout = true,
    this.secondary = const [],
    this.hint,
    this.cancel,
    this.primary,
    this.divider = true,
    this.padding,
  });

  /// BLACKOUT at the left (every window of the operator screen keeps it in reach).
  final bool blackout;

  /// The window's other actions (Secondary or Destructive buttons, 40 px), after BLACKOUT.
  final List<Widget> secondary;

  /// What the keys do (at most two lines; the whole text in a tooltip).
  final String? hint;

  /// Cancel, Close or Skip: a text button ([DialogFooter.cancelButton]).
  final Widget? cancel;

  /// The one filled button of the window ([DialogFooter.primaryButton]).
  final Widget? primary;

  /// The line above the footer (content scrolls under it, never into the buttons).
  final bool divider;

  /// Null: 24 px left and right, 12 px above and below.
  final EdgeInsets? padding;

  /// The padding of a footer inside a dialog's own padding (a KeyedDialog, the profile editor): 12 px above.
  static const inside = EdgeInsets.only(top: 12);

  /// Cancel / Close / Skip: a text button with its key (Esc) in the tooltip.
  static Widget cancelButton(BuildContext context, String label, VoidCallback? onPressed, {Key? key, String keyName = 'Esc'}) =>
      keyedButton(context, label, keyName, TextButton(key: key, onPressed: onPressed, child: Text(label)));

  /// The Primary button (filled): Save, Apply, OK; its key (Ctrl+S or Enter) in the tooltip.
  static Widget primaryButton(BuildContext context, String label, VoidCallback? onPressed, {Key? key, String keyName = 'Ctrl+S'}) =>
      keyedButton(context, label, keyName, FilledButton(key: key, onPressed: onPressed, child: Text(label)));

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final c = k.c;
    final s = context.dependOnInheritedWidgetOfExactType<AppScope>()?.strings ?? const AppStrings();
    final gap = SizedBox(width: k.s.m);
    final row = Row(children: [
      if (blackout) ...[
        BlackoutHold(
          radius: k.r.m,
          child: SkinButton(
            key: const Key('footer-blackout'),
            label: s.blackoutButton,
            kind: ButtonKind.danger,
            size: ButtonSize.dialog,
            icon: actionIcon(PlayerAction.blackout),
            keyHint: keyLabel(PlayerAction.blackout),
            onPressed: () {},
          ),
        ),
        SizedBox(width: k.s.l),
      ],
      for (var i = 0; i < secondary.length; i++) ...[if (i > 0) gap, secondary[i]],
      if (secondary.isNotEmpty) SizedBox(width: k.s.l),
      Expanded(
        child: hint == null || hint!.isEmpty
            ? const SizedBox.shrink()
            : Tooltip(
                message: hint!,
                child: Text(hint!, key: const Key('footer-hint'), maxLines: 2, overflow: TextOverflow.ellipsis, style: k.text(k.t.label, c.textSecondary)),
              ),
      ),
      if (cancel != null) ...[gap, cancel!],
      if (primary != null) ...[gap, primary!],
    ]);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (divider) Divider(height: 1, thickness: 1, color: c.border),
      Padding(padding: padding ?? EdgeInsets.fromLTRB(k.s.xxl, k.s.l, k.s.xxl, k.s.l), child: row),
    ]);
  }
}
