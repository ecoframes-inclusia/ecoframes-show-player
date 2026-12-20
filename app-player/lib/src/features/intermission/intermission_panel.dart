// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The intermission on the operator screen (P11c, the design notes of the player "Version 0.14.0 (P11c)"): the
/// card in Now playing while one runs (the countdown and "Back at" as the audience sees them, the
/// film that follows and whether it waits armed behind the slide, a minute more or less, how it
/// ends, Resume now or GO), and what Narrator hears (its start, one minute left, its end).
library;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';
import '../../ui/toggle_row.dart';
import '../shortcuts/action_runner.dart';

class IntermissionCard extends StatefulWidget {
  const IntermissionCard({super.key, this.compact = false});

  final bool compact;

  @override
  State<IntermissionCard> createState() => _IntermissionCardState();
}

class _IntermissionCardState extends State<IntermissionCard> {
  /// What was said last: the start, the last minute, the end (each once).
  String? _said;

  void _announce(BuildContext context, IntermissionView v) {
    final s = AppScope.of(context).strings;
    final what = v.due ? 'due' : (v.remaining <= const Duration(minutes: 1) ? 'minute' : 'start');
    if (what == _said) return;
    final first = _said == null;
    _said = what;
    // The start is said once; the last minute and the end when they come.
    final text = switch (what) {
      'due' => s.announceIntermissionDue(v),
      'minute' => first ? s.announceIntermission(v) : s.announceIntermissionMinute,
      _ => s.announceIntermission(v),
    };
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      SemanticsService.sendAnnouncement(View.of(context), text, Directionality.of(context));
    });
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final c = k.c;
    final st = scope.playback.state;
    final v = st.intermission;
    if (v == null) {
      _said = null;
      return const SizedBox.shrink();
    }
    _announce(context, v);
    final pb = scope.playback;
    Future<void> move(int minutes) async {
      try {
        await pb.commands.moveIntermissionEnd(Duration(minutes: minutes));
      } on EngineRefused catch (e) {
        pb.message = s.msg(e.msg);
      }
    }

    return Semantics(
      container: true,
      label: s.intermissionCardSemantics(v),
      child: Container(
        key: const Key('intermission-card'),
        margin: EdgeInsets.fromLTRB(k.s.xl, 0, k.s.xl, k.s.l),
        padding: EdgeInsets.all(k.s.l),
        decoration: BoxDecoration(
          color: c.panelRaised,
          border: Border.all(color: v.due ? c.warning : c.accentForeground, width: 2),
          borderRadius: BorderRadius.circular(k.r.m),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            StatusChip(v.unplanned ? s.intermissionUnplanned : s.intermissionWord, tone: Tone.accent, textKey: const Key('intermission-word'), tooltip: s.us.intermissionChipTip),
            SizedBox(width: k.s.l),
            Expanded(
              child: Text(s.intermissionBackAt(v.backAt),
                  key: const Key('intermission-back-at'), overflow: TextOverflow.ellipsis, style: k.text(k.t.title, c.textPrimary)),
            ),
            Text(
              v.due ? s.intermissionDueShort : v.remainingText,
              key: const Key('intermission-left'),
              style: k.text(widget.compact ? k.t.title : k.t.display, v.due ? c.warning : c.timecode)
                  .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ]),
          SizedBox(height: k.s.s),
          Text(s.intermissionNext(v), key: const Key('intermission-next'), style: k.text(k.t.body, c.textSecondary)),
          if (v.due)
            Padding(
              padding: EdgeInsets.only(top: k.s.xs),
              child: Text(s.intermissionDueLine(v), key: const Key('intermission-due'), style: k.text(k.t.bodyLarge, c.warning)),
            ),
          SizedBox(height: k.s.m),
          Wrap(spacing: k.s.s, runSpacing: k.s.s, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SmallActionButton(PlayerAction.intermissionEarlier, s.minuteLess),
            SmallActionButton(PlayerAction.intermissionLater, s.minuteMore),
            SkinButton(key: const Key('intermission-plus5'), label: s.fiveMinutesMore, onPressed: () => move(5)),
            SizedBox(width: k.s.s),
            // 0.49.0 (item 31, fix 4): the shared toggles, panel size (the main screen's buttons take no focus)
            ToggleRow<IntermissionEnd>(
              key: const Key('intermission-card-end'),
              size: ButtonSize.small,
              focusable: false,
              segments: [
                ToggleSegment(value: IntermissionEnd.go, label: s.intermissionEndGo),
                ToggleSegment(value: IntermissionEnd.auto, label: s.intermissionEndAuto),
              ],
              selected: {v.end},
              onSelectionChanged: (e) async {
                try {
                  await pb.commands.setIntermissionEnd(e.first);
                } on EngineRefused catch (x) {
                  pb.message = s.msg(x.msg);
                }
              },
            ),
            SizedBox(width: k.s.s),
            SkinButton(
              key: const Key('intermission-resume'),
              label: v.due || v.prepared ? s.intermissionGo : s.intermissionResumeNow,
              kind: v.due ? ButtonKind.primary : ButtonKind.secondary,
              icon: Icons.play_arrow_rounded,
              keyHint: 'Space',
              onPressed: () => runAction(context, PlayerAction.playPause),
            ),
          ]),
        ]),
      ),
    );
  }
}
