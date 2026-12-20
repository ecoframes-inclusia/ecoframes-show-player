// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:flutter/material.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/chips.dart';

/// The Cues panel (P5): the prompts waiting for D, then the cues of the loaded film (else of the
/// selected item): when each fires and what it does (an OSC message to its target, a prompt, or a
/// kind this player keeps but does not fire).
class CuesPanel extends StatelessWidget {
  const CuesPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final c = k.c;
    return ListenableBuilder(
      listenable: scope.playback,
      builder: (context, _) {
        final st = scope.playback.state;
        final prompts = scope.playback.prompts;
        final i = st.itemIndex ?? (st.selected >= 0 && st.selected < st.show.items.length ? st.selected : null);
        final item = i == null ? null : st.show.items[i];
        return ListView(
          key: const Key('cues-panel'),
          padding: EdgeInsets.fromLTRB(k.s.l, k.s.m, k.s.l, k.s.m),
          children: [
            if (prompts.isNotEmpty) ...[
              SectionLabel(s.promptsWaiting),
              for (final p in prompts)
                Padding(
                  padding: EdgeInsets.only(bottom: k.s.xs),
                  child: Text('${p.text}  ·  ${p.title}, ${p.at}', style: k.text(k.t.body, c.warning)),
                ),
              SizedBox(height: k.s.m),
            ],
            SectionLabel(item == null ? s.cuesTitle : s.cuesOf(item.displayTitle)),
            if (item == null || item.cues.isEmpty) Text(s.cuesNone, style: k.text(k.t.bodySmall, c.textSecondary)),
            if (item != null)
              for (final cue in item.cues)
                Padding(
                  padding: EdgeInsets.symmetric(vertical: k.s.xxs),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(width: 92, child: Text(cue.at.text, style: k.text(k.t.bodySmall, c.accentForeground))),
                    SizedBox(
                      width: 70,
                      child: StatusChip(cue.kind, tone: cue.supported ? Tone.neutral : Tone.warning, dot: false, tooltip: AppScope.of(context).strings.us.cueKindTip),
                    ),
                    SizedBox(width: k.s.m),
                    Expanded(
                      child: Text(
                        cue.osc != null ? '${cue.osc!.target} ${cue.osc!.path} ${cue.osc!.args.join(' ')}'.trim() : cue.name,
                        overflow: TextOverflow.ellipsis,
                        maxLines: 2,
                        style: k.text(k.t.bodySmall, cue.supported ? c.textPrimary : c.textSecondary),
                      ),
                    ),
                  ]),
                ),
          ],
        );
      },
    );
  }
}

/// The prompts waiting, in the Cues panel's header.
class CuesTrailing extends StatelessWidget {
  const CuesTrailing({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: scope.playback,
      builder: (context, _) {
        final n = scope.playback.prompts.length;
        if (n == 0) return const SizedBox.shrink();
        return StatusChip(scope.strings.promptsCount(n), tone: Tone.warning, tooltip: scope.strings.us.promptsTip);
      },
    );
  }
}
