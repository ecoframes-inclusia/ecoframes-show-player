// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Show mode on the screen (P7): the chip in the header while it is on. Its settings (always on or only
/// while a film is loaded; the operator window full screen) are in the Settings window's General
/// group (0.20.0).
library;

import 'package:flutter/material.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/chips.dart';

/// SHOW MODE in the header while it is on; nothing when it is off.
class ShowModeChip extends StatelessWidget {
  const ShowModeChip({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final sm = scope.showMode;
    if (sm == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: sm,
      builder: (context, _) {
        if (!sm.on) return const SizedBox.shrink();
        final s = scope.strings;
        final k = Skin.of(context);
        return Padding(
          padding: EdgeInsets.only(left: k.s.l),
          child: Tooltip(
            message: s.showModeChipHint(s.showModeWhy(sm.why!.json)),
            child: StatusChip(s.showModeChip, key: const Key('show-mode-chip'), tone: Tone.accent),
          ),
        );
      },
    );
  }
}
