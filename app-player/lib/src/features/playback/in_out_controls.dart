// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';

/// The loaded film's in and out points (P3): where it starts and ends, as timecode, with the buttons
/// for I and O and the jumps to 10, 20 or 30 s before the out point (Alt+I, Alt+O clear them since
/// P11b; Shift+I, Shift+O go to them).
/// An out point set too close ahead to apply at once says when it will.
class InOutControls extends StatelessWidget {
  const InOutControls({super.key, required this.state});

  final PlayerState state;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final k = Skin.of(context);
    final st = state;
    final item = st.item;
    if (st.output != Output.film || item == null) return const SizedBox.shrink();
    final label = k.text(k.t.body, k.c.textSecondary);
    final value = k.text(k.t.body, k.c.textPrimary);
    String t(double? v, String none) => v == null ? none : s.inOutTime(v, st.rate);
    // 0.15.0: one row under Now playing's technical line (In and Out name it; a screen reader hears
    // the section's name), wrapping in a narrow panel; Now playing's smallest body holds two rows.
    return Semantics(
      container: true,
      label: s.inOut,
      child: Padding(
      key: const Key('in-out'),
      padding: EdgeInsets.fromLTRB(k.s.xl, k.s.xs, k.s.xl, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // 0.50.0 (P16, item 31's leftover): two groups that wrap as wholes (the points, then the buttons), so the Greek
        // Set buttons never split over two rows.
        Wrap(spacing: k.s.xl, runSpacing: k.s.s, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Wrap(spacing: k.s.s, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('${s.inLabel} ', style: label),
            Text(t(item.inS, s.inNotSet), key: const Key('in-point'), style: value),
            SizedBox(width: k.s.l),
            Text('${s.outLabel} ', style: label),
            Text(t(item.outS, s.outNotSet), key: const Key('out-point'), style: value),
          ]),
          Wrap(spacing: k.s.s, runSpacing: k.s.s, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SmallActionButton(PlayerAction.setIn, s.setIn, enabled: !st.armed),
            SmallActionButton(PlayerAction.setOut, s.setOut, enabled: !st.armed),
            SizedBox(width: k.s.xs),
            for (final (a, n) in const [(PlayerAction.jumpOut30, 30), (PlayerAction.jumpOut20, 20), (PlayerAction.jumpOut10, 10)])
              SmallActionButton(a, s.jumpBefore(n), enabled: !st.armed),
          ]),
        ]),
        if (st.outPending)
          Padding(
            padding: EdgeInsets.only(left: k.s.xs, top: k.s.xxs),
            child: Text(s.outPending, key: const Key('out-pending'), style: k.text(k.t.bodySmall, k.c.warning)),
          ),
      ]),
      ),
    );
  }
}
