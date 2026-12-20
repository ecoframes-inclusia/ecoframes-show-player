// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The one button family of the operator screen (P5): primary (the transport, Save), secondary
/// (the fine controls, the editor's tools), danger (BLACKOUT in the editors, removing) and toggle
/// (on/off states: filled when on). 0.17.0 (P11f, a request: a clean look, like Resolve):
/// no button draws its key any more; the key is in a tooltip after a short hover (and while a
/// focusable button has the keyboard focus: ui/key_tooltip.dart), and screen readers hear the name
/// with its key. None takes the keyboard focus on the main screen, so Space and Enter keep the key
/// map's meaning.
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../app/scope.dart';
import '../features/shortcuts/action_runner.dart';
import '../features/shortcuts/key_map.dart';
import '../l10n/strings.dart';
import '../theme/skin.dart';
import 'icons.dart';
import 'key_tooltip.dart';

/// The operator's language where a scope is above (the screen, its dialogs); English without one.
AppStrings _strings(BuildContext context) =>
    context.dependOnInheritedWidgetOfExactType<AppScope>()?.strings ?? const AppStrings();

/// primary: filled blue, one per window (Enter presses it); secondary: blue outline, every other action; danger:
/// BLACKOUT's red fill (BLACKOUT alone); toggle: filled when on; destructive (0.49.0, item 31, the design audit's
/// fix 3): red outline and red words, no fill, for what removes, deletes or stops (Delete, Remove from Inclusia, Stop
/// broadcasts, Stop the film).
enum ButtonKind { primary, secondary, danger, toggle, destructive }

/// 0.49.0 (item 31, fix 5): [child]'s Material buttons at the in-field size (26 px, 13 px words, 5 px corners): the
/// buttons inside a field's frame (Choose..., Clear, Open folder) keep the field at its height.
Widget inFieldButtons(BuildContext context, Widget child) {
  final k = Skin.of(context);
  final t = Theme.of(context);
  final spec = ButtonStyle(
    minimumSize: const WidgetStatePropertyAll(Size(0, 26)),
    fixedSize: const WidgetStatePropertyAll(Size.fromHeight(26)),
    padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: k.s.m)),
    textStyle: WidgetStatePropertyAll(TextStyle(fontFamily: k.t.family, fontSize: k.t.label, fontFeatures: Skin.tabular)),
    iconSize: const WidgetStatePropertyAll(14),
    visualDensity: VisualDensity.standard,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  );
  return Theme(
    data: t.copyWith(
      outlinedButtonTheme: OutlinedButtonThemeData(style: spec.merge(t.outlinedButtonTheme.style)),
      textButtonTheme: TextButtonThemeData(style: spec.merge(t.textButtonTheme.style)),
      filledButtonTheme: FilledButtonThemeData(style: spec.merge(t.filledButtonTheme.style)),
    ),
    child: child,
  );
}

/// 0.49.0 (item 31, fix 3): the Destructive look for the Material buttons of a window (an OutlinedButton or a
/// TextButton): the danger red for the words and the frame, no fill; the focus ring as every button.
ButtonStyle destructiveStyle(Skin k) {
  final c = k.c;
  return ButtonStyle(
    foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled) ? c.textDisabled : c.danger),
    backgroundColor: WidgetStatePropertyAll(c.panelRaised),
    overlayColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.hovered) || s.contains(WidgetState.pressed) ? c.danger.withValues(alpha: 0.10) : null),
    side: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.focused)
        ? BorderSide(color: c.focusRing, width: 2)
        : BorderSide(color: s.contains(WidgetState.disabled) ? c.border : c.danger)),
    elevation: const WidgetStatePropertyAll(0),
  );
}

/// 0.49.0 (P15, item 31, the design audit's section C): four sizes, all with 5 px corners (the skin's r.m):
/// show 56 (16 px words, 22 px icons), dialog 40 (14, 18), panel 32 (14, 16), in-field 26 (13, 14). The theme's
/// Material buttons copy the dialog size (theme.dart).
enum ButtonSize {
  /// Show: the bottom bar and the cue's Done only (and, 0.17.0, BLACKOUT next to them): 56 px high.
  large,

  /// Panel: the fine controls of the operator screen: 32 px high.
  small,

  /// Dialog: the buttons of a window and its footer (0.49.0): 40 px high.
  dialog,

  /// In-field: a button inside a field's frame (Choose..., From SOURCE; 0.49.0): 26 px high.
  field,
}

/// The height, words and icon of each [ButtonSize] (0.49.0, item 31).
extension ButtonSizeSpec on ButtonSize {
  double get height => switch (this) { ButtonSize.large => 56, ButtonSize.dialog => 40, ButtonSize.small => 32, ButtonSize.field => 26 };

  double get iconSize => switch (this) { ButtonSize.large => 22, ButtonSize.dialog => 18, ButtonSize.small => 16, ButtonSize.field => 14 };

  double textSize(Skin k) => switch (this) {
        ButtonSize.large => k.t.bodyLarge,
        ButtonSize.dialog || ButtonSize.small => k.t.bodySmall,
        ButtonSize.field => k.t.label,
      };
}

/// A button of the family. [selected] is the state of a toggle (ignored by the others).
class SkinButton extends StatelessWidget {
  const SkinButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.kind = ButtonKind.secondary,
    this.size = ButtonSize.small,
    this.icon,
    this.keyHint,
    this.tooltip,
    this.selected = false,
    this.minWidth,
    this.focusable = false,
    this.semanticLabel,
    this.padding,
    this.height,
    this.keyUnder = false,
    this.keyWords,
  });

  final String label;
  final VoidCallback? onPressed;
  final ButtonKind kind;
  final ButtonSize size;
  final IconData? icon;

  /// The key that does the same: in the tooltip ("Pause (Space)") and read by screen readers, never
  /// drawn on the button (0.17.0).
  final String? keyHint;

  /// The tooltip's words; null: the label with [keyHint] when there is one, else none.
  final String? tooltip;
  final bool selected;
  final double? minWidth;

  /// Dialog buttons take the focus (Tab reaches them, the ring shows); the main screen's never.
  final bool focusable;
  final String? semanticLabel;

  /// The space left and right of the label (null: the size's own; 0.15.0: the bottom bar's
  /// transport in a narrow window).
  final double? padding;

  /// Its height (null: the size's own, 56 or 32); 0.17.0: 26 for a button inside a field's frame
  /// (the Edit panel's Choose and From SOURCE), so the field keeps its height.
  final double? height;

  /// 0.48.0 (P14, our item 22): a large button draws its key under its name (the bottom bar), with
  /// [keyWords] after it where a few words help ("B - picture off now").
  final bool keyUnder;
  final String? keyWords;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final c = k.c;
    final enabled = onPressed != null;
    final filled = kind == ButtonKind.primary || kind == ButtonKind.danger || (kind == ButtonKind.toggle && selected);
    final fill = switch (kind) {
      ButtonKind.danger => c.blackout,
      _ when filled => c.accent,
      _ => c.panelRaised,
    };
    final fg = !enabled
        ? c.textDisabled
        : switch (kind) {
            ButtonKind.danger => c.onBlackout,
            ButtonKind.destructive => c.danger,
            _ when filled => c.accentText,
            _ => c.accentForeground,
          };
    final large = size == ButtonSize.large;
    final focusSide = BorderSide(color: c.focusRing, width: 2);
    final style = ButtonStyle(
      backgroundColor: WidgetStatePropertyAll(enabled ? fill : (filled ? c.panelRaised : c.panelRaised)),
      foregroundColor: WidgetStatePropertyAll(fg),
      overlayColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.hovered) || s.contains(WidgetState.pressed) ? fg.withValues(alpha: 0.10) : null),
      side: WidgetStateProperty.resolveWith((s) {
        if (s.contains(WidgetState.focused)) return focusSide;
        if (!enabled) return BorderSide(color: c.border);
        return BorderSide(color: filled ? fill : (kind == ButtonKind.destructive ? c.danger : c.accentBorder));
      }),
      minimumSize: WidgetStatePropertyAll(Size(minWidth ?? (large ? 150 : 0), height ?? size.height)),
      fixedSize: height == null && size != ButtonSize.field ? null : WidgetStatePropertyAll(Size.fromHeight(height ?? size.height)),
      padding: WidgetStatePropertyAll(EdgeInsets.symmetric(
          horizontal: padding ?? switch (size) { ButtonSize.large => k.s.xl, ButtonSize.dialog => k.s.xl, ButtonSize.small => k.s.m + 2, ButtonSize.field => k.s.m })),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.standard,
      shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(k.r.m))),
      elevation: WidgetStatePropertyAll(filled && enabled && k.e.raised > 0 ? 1 : 0),
      shadowColor: WidgetStatePropertyAll(c.shadow),
      animationDuration: Duration.zero,
    );
    final iconSize = size.iconSize;
    // An empty label: the icon alone (the source viewer's J, K, L and frame buttons, 0.17.0).
    final under = large && keyUnder && keyHint != null && keyHint!.isNotEmpty;
    final Widget content = large
        ? Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) Icon(icon, size: iconSize, color: fg),
            if (icon != null && label.isNotEmpty) SizedBox(width: k.s.s),
            if (label.isNotEmpty && !under) Text(label, style: k.text(k.t.bodyLarge, fg)),
            if (label.isNotEmpty && under) KeyUnderLabel(label: label, keyLine: keyWords == null ? keyHint! : '$keyHint - $keyWords', color: fg),
          ])
        : Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) Icon(icon, size: iconSize, color: fg),
            if (icon != null && label.isNotEmpty) SizedBox(width: k.s.xs),
            // Cut with an ellipsis in a panel narrower than it (P9: the kit panels in a narrow column).
            if (label.isNotEmpty)
              Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: k.text(size.textSize(k), fg))),
          ]);
    // Filled kinds are FilledButtons, the others OutlinedButtons (the style above decides the look).
    final button = filled
        ? FilledButton(style: style, onPressed: onPressed, child: content)
        : OutlinedButton(style: style, onPressed: onPressed, child: content);
    final semantic = Semantics(
      label: semanticLabel ?? (keyHint == null || keyHint!.isEmpty ? label : _strings(context).keySemantics(label, keyHint!)),
      button: true,
      enabled: enabled,
      toggled: kind == ButtonKind.toggle ? selected : null,
      excludeSemantics: true,
      child: button,
    );
    final tip = tooltip ?? (keyHint == null || keyHint!.isEmpty ? null : _strings(context).keyTooltip(label, keyHint!));
    final shown = tip == null ? semantic : KeyTooltip(message: tip, child: semantic);
    return focusable ? shown : ExcludeFocus(child: shown);
  }
}

/// A large button's name with its key on a small line under it (0.48.0, item 22): both lines one height, so a
/// button keeps 56 px.
class KeyUnderLabel extends StatelessWidget {
  const KeyUnderLabel({super.key, required this.label, required this.keyLine, required this.color, this.bold = false});

  final String label;
  final String keyLine;
  final Color color;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final name = k.text(k.t.bodyLarge, color, height: 1.1);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: bold ? name.copyWith(fontWeight: FontWeight.w700, letterSpacing: 2) : name),
      Text(keyLine,
          key: const Key('key-under'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: k.text(k.t.caption, color.withValues(alpha: 0.85), height: 1.1)),
    ]);
  }
}

/// A button for an operator action, with its icon and its key in the tooltip (the transport, the
/// prompt's Done).
class ActionButton extends StatelessWidget {
  const ActionButton(this.action, this.label,
      {super.key, this.enabled = true, this.minWidth = 150, this.kind = ButtonKind.primary, this.icon});

  final PlayerAction action;
  final String label;
  final bool enabled;
  final double minWidth;
  final ButtonKind kind;

  /// Null: the action's own icon (icons.dart).
  final IconData? icon;

  @override
  Widget build(BuildContext context) => SkinButton(
        label: label,
        kind: kind,
        size: ButtonSize.large,
        icon: icon ?? actionIcon(action),
        keyHint: keyLabel(action),
        minWidth: minWidth,
        onPressed: enabled ? () => runAction(context, action, fromClick: true) : null,
      );
}

/// A small button for the fine controls (subtitle offsets, in and out points, the kit), its key in
/// the tooltip. [selected] makes it a toggle.
class SmallActionButton extends StatelessWidget {
  const SmallActionButton(this.action, this.label, {super.key, this.enabled = true, this.selected, this.icon, this.destructive = false});

  final PlayerAction action;
  final String label;
  final bool enabled;

  /// Non-null: a toggle in this state.
  final bool? selected;
  final IconData? icon;

  /// 0.49.0 (item 31, fix 3): the Destructive look (Stop broadcasts).
  final bool destructive;

  @override
  Widget build(BuildContext context) => SkinButton(
        label: label,
        kind: destructive ? ButtonKind.destructive : (selected == null ? ButtonKind.secondary : ButtonKind.toggle),
        selected: selected ?? false,
        icon: icon ?? actionIcon(action),
        keyHint: keyLabel(action),
        onPressed: enabled ? () => runAction(context, action, fromClick: true) : null,
      );
}
