// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, item 31, the design audit's fix 4): the one segmented control of the player: a row of toggles
/// (SkinButton, ButtonKind.toggle: filled when on) with the normal 5 px corners, 4 px apart, and no tick. It replaces
/// Material's pill-shaped SegmentedButton (13 uses, three looks); its API is SegmentedButton's (segments, selected,
/// onSelectionChanged; null = disabled), so a screen keeps its logic. Screen readers hear each choice as a toggle in a
/// group of which one is on.
library;

import 'package:flutter/material.dart';

import '../theme/skin.dart';
import 'buttons.dart';

/// One choice of a [ToggleRow].
class ToggleSegment<T> {
  const ToggleSegment({required this.value, required this.label, this.tooltip, this.semanticLabel, this.icon});

  final T value;
  final String label;
  final String? tooltip;

  /// What a screen reader says (null: [label]).
  final String? semanticLabel;
  final IconData? icon;
}

class ToggleRow<T> extends StatelessWidget {
  const ToggleRow({
    super.key,
    required this.segments,
    required this.selected,
    required this.onSelectionChanged,
    this.size = ButtonSize.dialog,
    this.expand = false,
    this.focusable = true,
  });

  final List<ToggleSegment<T>> segments;
  final Set<T> selected;

  /// Null: every choice disabled.
  final void Function(Set<T>)? onSelectionChanged;

  /// Dialog 40 px (windows), small 32 px (panels), field 26 px (inside a field's frame).
  final ButtonSize size;

  /// The toggles share the row's width (an Inspector panel's narrow column).
  final bool expand;

  /// Tab reaches the toggles (dialogs); the operator screen's panels pass false.
  final bool focusable;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    Widget toggle(ToggleSegment<T> sg) => Semantics(
          inMutuallyExclusiveGroup: true,
          child: SkinButton(
            key: ValueKey('toggle-${sg.value}'),
            label: sg.label,
            icon: sg.icon,
            kind: ButtonKind.toggle,
            selected: selected.contains(sg.value),
            size: size,
            focusable: focusable,
            tooltip: sg.tooltip,
            semanticLabel: sg.semanticLabel,
            onPressed: onSelectionChanged == null
                ? null
                : () {
                    if (!selected.contains(sg.value)) onSelectionChanged!({sg.value});
                  },
          ),
        );
    return Row(mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min, children: [
      for (var i = 0; i < segments.length; i++) ...[
        if (i > 0) SizedBox(width: k.s.xs),
        if (expand) Expanded(child: toggle(segments[i])) else toggle(segments[i]),
      ],
    ]);
  }
}
