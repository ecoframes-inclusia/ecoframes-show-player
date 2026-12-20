// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// PROGRAM's rows (0.38.0, P12e; our list of 2026-10-07; 0.42.0, P12i: the rows of SOURCE, viewer_rows.dart):
/// the header (the chip, the film on the projector, its state), the confidence picture, the position bar, the text line
/// (the timecode under the picture where SOURCE has its own, the film's length, the time remaining) and the transport:
/// J, Play / Pause, K, L and the frame steps. Every button runs what its key runs on the program, with the program's
/// rules (the design notes of the player "Version 0.13.0 (P11b)"): Pause asks first while a film plays (no stop by accident), J
/// never, the frame steps and the bar only where `programSeekRefusal` allows (a rehearsal), PLAY NOW stays the item's
/// (Shift+Enter, twice in show mode). The picture's ON / OFF switch (M) hides only the picture, never these rows.
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';
import '../monitor/monitor_preview.dart';
import '../playback/timeline_bar.dart';
import '../shortcuts/action_runner.dart';
import '../shortcuts/key_map.dart';
import '../shortcuts/viewer_keys.dart';
import 'viewer_rows.dart';

/// PROGRAM's rows; [focused]: it has the Resolve keys (the chip says so).
ViewerRows programRows({required bool focused}) => ViewerRows(
      header: ProgramHeader(focused: focused),
      picture: const MonitorPreview(),
      bar: const ProgramBar(),
      info: const ProgramInfo(),
      buttons: const ProgramTransport(),
    );

/// The program's header: its chip, the film on the projector (else what the projector shows) and its state.
class ProgramHeader extends StatelessWidget {
  const ProgramHeader({super.key, required this.focused});

  final bool focused;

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
        final film = st.output == Output.film ? st.item : null;
        return Padding(
          padding: viewerHeaderPadding(k),
          child: LayoutBuilder(builder: (context, box) => Row(children: [
            StatusChip(
              focused ? s.keysProgram : s.programLabel,
              tone: focused ? Tone.success : Tone.neutral,
              textKey: const Key('program-keys'),
            ),
            SizedBox(width: k.s.m),
            Expanded(
              child: Text(
                film?.displayTitle ?? '',
                key: const Key('program-title'),
                overflow: TextOverflow.ellipsis,
                style: k.text(k.t.bodyLarge, c.textPrimary),
              ),
            ),
            SizedBox(width: k.s.m),
            // (0.42.2: in a narrow tab the title and the state share the line, both shortened rather than overflow)
            Flexible(
              // (flex 0 from 360 px: laid out at its own width, as before)
              flex: box.maxWidth < 360 ? 1 : 0,
              child: Text(
                s.projectorState(st),
                key: const Key('program-state'),
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: k.text(k.t.bodySmall, st.filmPlaying ? c.success : c.textSecondary),
              ),
            ),
            SizedBox(width: k.s.xs),
          ])),
        );
      },
    );
  }
}

/// The header's padding, SOURCE's and PROGRAM's.
EdgeInsets viewerHeaderPadding(Skin k) => EdgeInsets.fromLTRB(k.s.l, k.s.xs, k.s.xs, k.s.xs);

/// The program's position bar: a scrubber in a rehearsal, else the plain timeline; SOURCE's height without a film.
class ProgramBar extends StatelessWidget {
  const ProgramBar({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    return ListenableBuilder(
      listenable: scope.playback,
      builder: (context, _) {
        final st = scope.playback.state;
        final marks = TimelineMarks.of(st);
        Future<void> onProgram(ViewerAction a) async {
          scope.source.setFocus(ViewerFocus.program);
          await runViewerAction(context, a);
        }

        return Padding(
          padding: EdgeInsets.symmetric(horizontal: k.s.l),
          child: marks == null
              ? const SizedBox(height: 44)
              : programContext(scope).rehearsing
                  ? TimelineBar(
                      barKey: const Key('program-scrubber'),
                      marks: marks,
                      semanticLabel: s.timelineSemantics(st, marks),
                      labelFor: (x) => s.scrubLabel(x, st.rate),
                      onSeek: (x, {required fast}) {
                        if (!fast) programScrub(context, x);
                      },
                      onFrames: (n) => onProgram(n > 0 ? ViewerAction.frameForward : ViewerAction.frameBack),
                      onSeconds: (n) => onProgram(n > 0 ? ViewerAction.secondForward : ViewerAction.secondBack),
                    )
                  : TimelineBar(barKey: const Key('program-scrubber'), marks: marks, semanticLabel: s.timelineSemantics(st, marks)),
        );
      },
    );
  }
}

/// The program's text line, SOURCE's place and style: the timecode, the film's length, the time remaining.
class ProgramInfo extends StatelessWidget {
  const ProgramInfo({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    return ListenableBuilder(
      listenable: scope.playback,
      builder: (context, _) {
        final st = scope.playback.state;
        final film = st.output == Output.film && st.item != null;
        return ViewerInfoLine(
          timecode: film ? st.timecode : '--:--:--:--',
          timecodeKey: const Key('program-timecode'),
          pairs: [if (film) (s.durationLabel, formatClock(st.endPosition), const Key('program-length'))],
          remaining: film ? s.remaining(formatClock(st.remaining)) : null,
          remainingKey: const Key('program-remaining'),
        );
      },
    );
  }
}

/// A viewer's text line (SOURCE's and PROGRAM's): the timecode first, label and value pairs, the time remaining at
/// the end of the line.
class ViewerInfoLine extends StatelessWidget {
  const ViewerInfoLine({
    super.key,
    required this.timecode,
    required this.timecodeKey,
    this.pairs = const [],
    this.extra,
    this.remaining,
    required this.remainingKey,
  });

  final String timecode;
  final Key timecodeKey;
  final List<(String, String, Key)> pairs;

  /// A last word after the pairs (SOURCE's "no in or out point").
  final Widget? extra;
  final String? remaining;
  final Key remainingKey;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final c = k.c;
    final tc = Text(
      timecode,
      key: timecodeKey,
      style: k.text(k.t.bodyLarge, c.timecode).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
    );
    final rest = remaining == null ? null : Text(remaining!, key: remainingKey, style: k.text(k.t.body, c.timecode));
    // (each pair one text: a narrow viewer wraps it rather than overflow)
    final words = [
      for (final (label, value, key) in pairs)
        Text.rich(TextSpan(children: [
          TextSpan(text: '$label ', style: k.text(k.t.body, c.textSecondary)),
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: Text(value, key: key, style: k.text(k.t.body, c.textPrimary)),
          ),
        ])),
      ?extra,
    ];
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: k.s.l),
      child: LayoutBuilder(builder: (context, box) {
        // (the pairs' smaller text on the timecode's line)
        final pairs = Wrap(spacing: k.s.l, runSpacing: 0, crossAxisAlignment: WrapCrossAlignment.center, children: words);
        if (box.maxWidth >= 420) {
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            tc,
            SizedBox(width: k.s.l),
            Expanded(child: Padding(padding: const EdgeInsets.only(top: 2), child: pairs)),
            if (rest != null) Padding(padding: EdgeInsets.only(left: k.s.m, top: 2), child: rest),
          ]);
        }
        // Narrow: the timecode and the remaining time keep their line (the other viewer's), the pairs the next.
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            tc,
            SizedBox(width: k.s.m),
            Expanded(
              child: rest == null
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: Text(rest.data!, key: remainingKey, maxLines: 1, overflow: TextOverflow.ellipsis, style: rest.style),
                      ),
                    ),
            ),
          ]),
          if (words.isNotEmpty) pairs,
        ]);
      }),
    );
  }
}

/// The program's transport buttons (J, Play / Pause, K, L, the frame steps), SOURCE's first buttons in its order.
class ProgramTransport extends StatelessWidget {
  const ProgramTransport({super.key, this.timecode = false});

  /// A short panel's one row: the timecode after the buttons (no text line).
  final bool timecode;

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
        final film = st.output == Output.film && st.item != null;
        Future<void> onProgram(ViewerAction a) async {
          // the program has the keys for what its own buttons do
          scope.source.setFocus(ViewerFocus.program);
          await runViewerAction(context, a);
        }

        Widget vb(ViewerAction a, IconData icon) {
          final key = viewerKeyLabel(a);
          final name = s.viewerActionLabel(a);
          return SkinButton(
            key: Key('program-${a.name}'),
            label: '',
            icon: icon,
            keyHint: key,
            tooltip: s.keyTooltip(name, key),
            semanticLabel: s.keySemantics(name, key),
            onPressed: film ? () => onProgram(a) : null,
          );
        }

        final playing = st.filmPlaying;
        final pp = keyLabel(PlayerAction.playPause);
        return Padding(
          key: const Key('program-transport'),
          padding: viewerButtonsPadding(k),
          child: Wrap(spacing: k.s.xs, runSpacing: k.s.xs, crossAxisAlignment: WrapCrossAlignment.center, children: [
            vb(ViewerAction.reverse, Icons.fast_rewind_rounded),
            SkinButton(
              key: const Key('program-playPause'),
              label: '',
              icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              keyHint: pp,
              tooltip: s.keyTooltip(s.actionLabel(PlayerAction.playPause), pp),
              semanticLabel: s.keySemantics(s.actionLabel(PlayerAction.playPause), pp),
              // 0.56.3 (F11, our card of 2026-11-18): a click on Pause pauses at once (Space and K still ask)
              onPressed: film ? () => runAction(context, PlayerAction.playPause, fromClick: true) : null,
            ),
            // 0.56.3 (F10, our card: option a): the square is the real Stop the film (Ctrl+.'s action and question);
            // K stays Pause (a key)
            SkinButton(
              key: const Key('program-stop'),
              label: '',
              icon: Icons.stop_rounded,
              keyHint: keyLabel(PlayerAction.stopToBlack),
              tooltip: s.keyTooltip(s.actionLabel(PlayerAction.stopToBlack), keyLabel(PlayerAction.stopToBlack)),
              semanticLabel: s.keySemantics(s.actionLabel(PlayerAction.stopToBlack), keyLabel(PlayerAction.stopToBlack)),
              onPressed: film ? () => runAction(context, PlayerAction.stopToBlack, fromClick: true) : null,
            ),
            vb(ViewerAction.forward, Icons.fast_forward_rounded),
            vb(ViewerAction.frameBack, Icons.skip_previous_rounded),
            vb(ViewerAction.frameForward, Icons.skip_next_rounded),
            if (timecode) ...[
              SizedBox(width: k.s.s),
              Text(film ? st.timecode : '--:--:--:--',
                  key: const Key('program-timecode'),
                  style: k.text(k.t.bodyLarge, c.timecode).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
            ],
          ]),
        );
      },
    );
  }
}

/// The buttons' padding, SOURCE's and PROGRAM's.
EdgeInsets viewerButtonsPadding(Skin k) => EdgeInsets.fromLTRB(k.s.l, k.s.xs, k.s.l, k.s.xs);
