// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';

/// A cue prompt for the operator (P4, the design notes of the player "Cues"): the oldest first, large, at the
/// top of the workspace (P5: above every panel, whatever is hidden), until D acknowledges it; how
/// many more wait. Steady: no blinking.
class PromptBanner extends StatelessWidget {
  const PromptBanner({super.key, required this.prompts});

  final List<PromptView> prompts;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final k = Skin.of(context);
    final p = prompts.first;
    String hms(DateTime t) => AthensTime(t.toUtc()).hms;

    return Semantics(
      liveRegion: true,
      label: s.promptSemantics(p.text),
      child: Container(
        key: const Key('prompt-banner'),
        padding: EdgeInsets.fromLTRB(k.s.xl, k.s.m + 2, k.s.l, k.s.m + 2),
        decoration: BoxDecoration(
          color: k.c.panelRaised,
          border: Border.all(color: k.c.warning, width: 2),
          borderRadius: BorderRadius.circular(k.r.l),
        ),
        child: Row(children: [
          Text(s.promptTitle, style: k.text(k.t.bodyLarge, k.c.warning, spacing: 1.4)),
          SizedBox(width: k.s.xl),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(p.text, key: const Key('prompt-text'), style: k.text(k.t.display, k.c.textPrimary)),
              Text(s.promptWhere(p.title, p.at, hms(p.shown), prompts.length - 1),
                  style: k.text(k.t.bodySmall, k.c.textSecondary)),
            ]),
          ),
          SizedBox(width: k.s.l),
          ActionButton(PlayerAction.ackPrompt, s.promptDone, minWidth: 110),
        ]),
      ),
    );
  }
}
