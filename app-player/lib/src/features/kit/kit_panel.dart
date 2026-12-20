// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:flutter/material.dart';

import '../../app/scope.dart';
import '../../ui/chips.dart';

/// The kit's state in the Inclusia panel's header: ON AIR, its state, or KIT OFFLINE.
///
/// 0.47.0 (P13): the panel's body is InclusiaPanel (inclusia_panel.dart); before it, this file drew the kit's state as
/// a list with the USB input meters pinned under it (0.15.0 .. 0.46.3).
class KitTrailing extends StatelessWidget {
  const KitTrailing({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    return ListenableBuilder(
      listenable: scope.kit,
      builder: (context, _) {
        final v = scope.kit.view;
        if (!v.configured) return const SizedBox.shrink();
        return v.online
            ? StatusChip(s.kitState(v), tone: v.onAir ? Tone.success : Tone.neutral, tooltip: s.us.kitStateTip)
            : StatusChip(s.kitOfflineFor(v.error), tone: Tone.warning, tooltip: s.us.kitStateTip);
      },
    );
  }
}
