// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// OSC in on the screen (P8): the REMOTE chip in the header while the input listens. Its settings (as
/// the show file says, off, this laptop only, the network with a list of allowed addresses; the port)
/// are in the Settings window's Show day group (0.20.0).
library;

import 'package:flutter/material.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/chips.dart';

/// REMOTE in the header while the input listens; nothing when it is off.
class RemoteChip extends StatelessWidget {
  const RemoteChip({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final r = scope.remote;
    if (r == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: r,
      builder: (context, _) {
        final where = r.listening;
        if (where == null) return const SizedBox.shrink();
        final s = scope.strings;
        final k = Skin.of(context);
        return Padding(
          padding: EdgeInsets.only(left: k.s.l),
          child: Tooltip(
            message: s.remoteChipHint(where),
            child: StatusChip(s.remoteChip, key: const Key('remote-chip'), tone: Tone.accent),
          ),
        );
      },
    );
  }
}
