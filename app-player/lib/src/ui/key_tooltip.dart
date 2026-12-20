// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The key of a button in a tooltip (0.17.0, P11f, a request of 2026-10-04: "hide the
/// shortcut key display on buttons, use a mouse over tooltip like in davinci resolve"): the
/// button's name and its key ("Pause (Space)") after a short hover (the theme's wait, 600 ms), and
/// at once while the button has the keyboard focus. Screen readers get the name with its key from
/// the button itself (the tooltip is left out of the semantics tree); the F1 sheet and the key
/// tables stay the full reference.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../app/scope.dart';
import '../l10n/strings.dart';

class KeyTooltip extends StatefulWidget {
  const KeyTooltip({super.key, required this.message, required this.child, this.readKey = false});

  final String message;
  final Widget child;

  /// Screen readers read the tooltip too: a dialog's button (Material's own, whose semantics name it
  /// by its words alone); false for the button family, which names its key itself.
  final bool readKey;

  @override
  State<KeyTooltip> createState() => _KeyTooltipState();
}

class _KeyTooltipState extends State<KeyTooltip> {
  final _tip = GlobalKey<TooltipState>();

  /// Shown by the keyboard focus (hidden again when it leaves).
  bool _byFocus = false;

  void _focus(bool on) {
    if (on) {
      // After the frame: the button's own focus ring first, then the words.
      scheduleMicrotask(() {
        if (!mounted) return;
        _byFocus = _tip.currentState?.ensureTooltipVisible() ?? false;
      });
    } else if (_byFocus) {
      _byFocus = false;
      Tooltip.dismissAllToolTips();
    }
  }

  @override
  Widget build(BuildContext context) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: _focus,
        child: Tooltip(
          key: _tip,
          message: widget.message,
          excludeFromSemantics: !widget.readKey,
          child: widget.child,
        ),
      );
}

/// A dialog's button ([button], whose words are [label]) with its key in the tooltip (0.17.0): the
/// keys of the dialogs (Enter, Esc, Ctrl+S) are no longer written on their buttons either.
Widget keyedButton(BuildContext context, String label, String key, Widget button) {
  final s = context.dependOnInheritedWidgetOfExactType<AppScope>()?.strings ?? const AppStrings();
  return KeyTooltip(message: s.keyTooltip(label, key), readKey: true, child: button);
}
