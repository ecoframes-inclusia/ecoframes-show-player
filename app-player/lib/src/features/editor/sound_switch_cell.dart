// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.51.0 (P17, ADR-0036 points 1 and 6): the Sound switch of a version row in Sound and languages: Auto / Mono /
/// Stereo, the operator's choice per version, made before the film starts (never during it). In a wide window a row of
/// three toggles; at 1366 px a chip menu (the Inspector's [ChoiceMenu] way: the current choice and an arrow, the
/// choices in its menu, the chosen one ticked), without the field's frame so the 30 px row keeps its height.
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/toggle_row.dart';

/// The window width (logical px) from which the switch is a row of toggles; below it a chip menu.
const soundTogglesFrom = 1600.0;

/// The Sound column's width: the toggles, or the chip menu (about 130 px).
double soundColumnWidth(bool toggles) => toggles ? 220 : 130;

/// The Sound switch of row [id]: key `sound-switch-<id>` (the toggles' row, or the menu's button); the menu's choices
/// `sound-choice-<id>-<auto|mono|stereo>`, the toggles `toggle-SoundSwitch.<name>` (ToggleRow's keys).
class SoundSwitchCell extends StatelessWidget {
  const SoundSwitchCell({
    super.key,
    required this.id,
    required this.value,
    required this.question,
    required this.label,
    required this.short,
    required this.onChanged,
    this.toggles = false,
    this.tooltip,
  });

  final String id;
  final SoundSwitch value;

  /// The column's word ("Sound"): screen readers hear it with the choice.
  final String question;

  /// Each choice in words (the menu, screen readers) and short (the toggles, the chip).
  final String Function(SoundSwitch) label;
  final String Function(SoundSwitch) short;

  /// Null: disabled (a film is on, the dialog saves).
  final void Function(SoundSwitch)? onChanged;

  /// A row of toggles (a wide window), else the chip menu.
  final bool toggles;

  /// The result and why, or why it cannot change now (the chip's tooltip).
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    if (toggles) {
      // (scaled down rather than cut when the words are longer than the column: Greek)
      return FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: ToggleRow<SoundSwitch>(
          key: Key('sound-switch-$id'),
          size: ButtonSize.field,
          segments: [
            for (final v in SoundSwitch.values)
              ToggleSegment(value: v, label: short(v), tooltip: tooltip == null ? label(v) : '${label(v)}\n$tooltip', semanticLabel: '$question: ${label(v)}'),
          ],
          selected: {value},
          onSelectionChanged: onChanged == null ? null : (s) => onChanged!(s.first),
        ),
      );
    }
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Builder(
        builder: (context) => SkinButton(
          key: Key('sound-switch-$id'),
          label: short(value),
          icon: Icons.arrow_drop_down_rounded,
          size: ButtonSize.field,
          padding: k.s.s,
          focusable: true,
          tooltip: tooltip == null ? '$question: ${label(value)}' : '$question: ${label(value)}\n$tooltip',
          semanticLabel: '$question: ${label(value)}',
          onPressed: onChanged == null
              ? null
              : () async {
                  final box = context.findRenderObject() as RenderBox;
                  // (in the overlay's own space: the app's zoom scales the window's)
                  final overlay = Navigator.of(context).overlay!.context.findRenderObject() as RenderBox;
                  final at = box.localToGlobal(Offset(0, box.size.height), ancestor: overlay);
                  final v = await showMenu<SoundSwitch>(
                    context: context,
                    position: RelativeRect.fromLTRB(at.dx, at.dy, overlay.size.width - at.dx - box.size.width, overlay.size.height - at.dy),
                    items: [
                      for (final v in SoundSwitch.values)
                        CheckedPopupMenuItem<SoundSwitch>(key: ValueKey('sound-choice-$id-${v.json}'), value: v, checked: v == value, child: Text(label(v))),
                    ],
                  );
                  if (v != null && v != value) onChanged?.call(v);
                },
        ),
      ),
    );
  }
}
