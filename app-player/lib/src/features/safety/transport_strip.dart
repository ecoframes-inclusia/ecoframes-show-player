// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The transport in the bottom bar (0.15.0, P11d, the design notes of the player "Version 0.15.0 (P11d)"):
/// Play/Pause, Stop to black, Holding picture, Next and, while a film that started is on the
/// projector, Intermission now; each with its key, next to BLACKOUT. It was the last row of Now
/// playing, where a short panel scrolled it out of sight (our layout review, 2026-10-03): the
/// bottom bar is outside the workspace, so no layout, collapsed, hidden, moved or maximised panel and
/// no window size hides or cuts it. In a narrow bar the buttons drop their icons; if even that does
/// not fit, the strip is drawn a little smaller rather than cut.
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/icons.dart';
import '../intermission/intermission_actions.dart' show intermissionNowPossible;
import '../shortcuts/action_runner.dart';
import '../shortcuts/key_map.dart';

class TransportStrip extends StatelessWidget {
  const TransportStrip({super.key, required this.state, this.compact = false});

  final PlayerState state;

  /// A narrow bar: no icons, less padding.
  final bool compact;

  /// The buttons the strip shows for [st], in order (also the clipping test's list). 0.47.0 (P13, our item 22):
  /// two groups after BLACKOUT and LIGHTS UP: the film (Play/Pause, Next), then ending the film (Holding picture, Stop
  /// the film, Intermission now).
  static List<PlayerAction> actionsFor(PlayerState st) => [
        PlayerAction.playPause,
        PlayerAction.next,
        PlayerAction.holding,
        PlayerAction.stopToBlack,
        // P11c: an unplanned break (asks first), while a film that started is on the projector.
        if (intermissionNowPossible(st)) PlayerAction.intermissionNow,
      ];

  /// The first button of the group that ends the film.
  static const endsFilm = PlayerAction.holding;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final k = Skin.of(context);
    final st = state;
    Widget button(PlayerAction a) {
      final (label, kind, enabled, icon) = switch (a) {
        PlayerAction.playPause => (st.filmPlaying ? s.pause : s.play, ButtonKind.primary, true, playPauseIcon(st.filmPlaying)),
        PlayerAction.next => (s.actionLabel(a), ButtonKind.primary, st.nextIndex != null, actionIcon(a)),
        PlayerAction.intermissionNow => (s.intermissionNowButton, ButtonKind.secondary, true, actionIcon(a)),
        _ => (s.actionLabel(a), ButtonKind.secondary, true, actionIcon(a)),
      };
      return SkinButton(
        key: Key('transport-${a.name}'),
        label: label,
        kind: kind,
        size: ButtonSize.large,
        icon: compact ? null : icon,
        keyHint: keyLabel(a),
        // 0.48.0 (item 22): the key under the name
        keyUnder: true,
        minWidth: compact ? 84 : 130,
        padding: compact ? k.s.l : null,
        onPressed: enabled ? () => runAction(context, a, fromClick: true) : null,
      );
    }

    final actions = actionsFor(st);
    return Semantics(
      container: true,
      label: s.transportLabel,
      child: Row(key: const Key('transport'), mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < actions.length; i++) ...[
          if (actions[i] == endsFilm) ...[
            // the two groups apart: a line between them
            SizedBox(width: compact ? k.s.m : k.s.l),
            Container(width: 1, height: 40, color: k.c.borderStrong),
            SizedBox(width: compact ? k.s.m : k.s.l),
          ] else if (i > 0)
            SizedBox(width: compact ? k.s.s : k.s.m),
          button(actions[i]),
        ],
      ]),
    );
  }
}
