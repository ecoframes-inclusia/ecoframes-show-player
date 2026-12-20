// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';
import '../../workspace/layout.dart';
import '../intermission/intermission_panel.dart';
import '../schedule/schedule_card.dart';
import '../shortcuts/viewer_keys.dart';
import 'in_out_controls.dart';
import 'metadata_strip.dart';
import 'timeline_bar.dart';

/// The Now playing panel: what the projector shows (in words), the film's timeline, what comes
/// next, the lead, the next timed start; pinned at its bottom the technical line (0.15.0, the
/// Metadata panel before), the in and out points and the alarms. The big timecode has its own panel
/// (Timecode). 0.15.0 (P11d): the transport (Pause, Stop to black, Holding picture, Next,
/// Intermission now) is not here any more but in the bottom bar next to BLACKOUT
/// (safety/transport_strip.dart), where no layout, panel or window size can hide or cut it.
class NowPlayingPanel extends StatelessWidget {
  const NowPlayingPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final c = k.c;
    return LayoutBuilder(builder: (context, box) => ListenableBuilder(
      listenable: Listenable.merge([scope.playback, scope.schedule, scope.workspace]),
      builder: (context, _) {
        final compact = box.maxHeight < 300;
        final st = scope.playback.state;
        final item = st.item;
        final nextIndex = st.nextIndex;
        final next = nextIndex == null ? null : st.show.items[nextIndex];
        final marks = TimelineMarks.of(st, next: scope.schedule.view.next);
        final pad = EdgeInsets.symmetric(horizontal: k.s.xl);
        // 0.49.0 (P15, item 18): no film plays and a timed start is ahead: the waiting screen (ScheduleCard) in the
        // place of the dashes, the empty timeline and the next line
        final waiting = waitingFor(st, scope.schedule.view.next);
        final children = <Widget>[
          SizedBox(height: k.s.l),
          StartBanner(compact: compact),
          // P11c: the intermission that runs.
          if (st.intermission != null) IntermissionCard(compact: compact),
          Padding(
            padding: pad,
            child: Row(children: [
              StatusChip(s.projectorState(st), textKey: const Key('projector-state'), tone: projectorTone(st), large: true, tooltip: s.us.projectorStateTip),
              SizedBox(width: k.s.xl),
              Expanded(
                child: waiting
                    ? const SizedBox.shrink()
                    : Text(
                        item?.displayTitle ?? (st.output == Output.holding ? s.projectorState(st) : s.nothingLoaded),
                        style: k.text(k.t.display, c.textPrimary),
                        overflow: TextOverflow.ellipsis,
                      ),
              ),
            ]),
          ),
          if (!waiting) ...[
          SizedBox(height: k.s.l),
          Padding(
            padding: pad,
            child: marks == null
                ? Container(
                    height: 26,
                    alignment: Alignment.centerLeft,
                    child: Text(s.noTimeline, style: k.text(k.t.bodySmall, c.textSecondary)),
                  )
                : programContext(scope).rehearsing
                    // P11b: a scrubber where the program may move (its rule is checked at the drop).
                    ? TimelineBar(
                        marks: marks,
                        semanticLabel: s.timelineSemantics(st, marks),
                        labelFor: (x) => s.scrubLabel(x, st.rate),
                        onSeek: (x, {required fast}) {
                          if (!fast) programScrub(context, x);
                        },
                        onFrames: (n) => runViewerAction(context, n > 0 ? ViewerAction.frameForward : ViewerAction.frameBack),
                        onSeconds: (n) => runViewerAction(context, n > 0 ? ViewerAction.secondForward : ViewerAction.secondBack),
                      )
                    : TimelineBar(marks: marks, semanticLabel: s.timelineSemantics(st, marks)),
          ),
          if (marks != null)
            Padding(
              padding: EdgeInsets.fromLTRB(k.s.xl, k.s.xxs, k.s.xl, 0),
              child: Row(children: [
                Text(formatClock(st.position), key: const Key('position'), style: k.text(k.t.bodySmall, c.textSecondary)),
                if (marks.nextStart != null) ...[
                  SizedBox(width: k.s.l),
                  Expanded(
                    child: Text(s.nextStartInFilm(marks.nextStartLabel ?? '', formatClock(marks.nextStart)),
                        key: const Key('next-start-mark'),
                        overflow: TextOverflow.ellipsis,
                        style: k.text(k.t.bodySmall, c.warning)),
                  ),
                ] else
                  const Spacer(),
                Text(formatClock(st.endPosition), style: k.text(k.t.bodySmall, c.textSecondary)),
              ]),
            ),
          SizedBox(height: k.s.m),
          Padding(
            padding: pad,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.nextLine(next, item?.endAction), style: k.text(k.t.bodyLarge, c.textPrimary)),
              SizedBox(height: k.s.xs),
              // 0.47.0 (P13): the lead's arithmetic (ms, T) is the Technician's; a change for the next film shows to both
              if (scope.workspace.state.userLevel.tech) Text(s.leadLine(st.appliedLead ?? st.lead), style: k.text(k.t.body, c.textSecondary)),
              if (st.leadChangesNextFilm) Text(s.leadNextFilm(st.lead), style: k.text(k.t.bodySmall, c.warning)),
              if (item != null && item.cues.isNotEmpty)
                Text(s.cueLine(item), key: const Key('cue-line'), style: k.text(k.t.bodySmall, c.textSecondary)),
            ]),
          ),
          ],
          ScheduleCard(compact: compact),
          if (scope.playback.message != null)
            Padding(
              padding: EdgeInsets.fromLTRB(k.s.xl, k.s.m + 2, k.s.xl, 0),
              child: Text(scope.playback.message!, key: const Key('message'), style: k.text(k.t.bodyLarge, c.warning)),
            ),
          SizedBox(height: k.s.l),
        ];
        // The film's part scrolls when it does not fit (a banner and the card at once, or a small
        // panel; the banner stays at its top); the technical line, the in and out points and the
        // alarms keep their place at the bottom, never cut (0.15.0: the panel's smallest body holds
        // them: layout.dart).
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
            ),
          ),
          Container(
            decoration: BoxDecoration(border: Border(top: BorderSide(color: c.border))),
            padding: EdgeInsets.only(top: k.s.xxs, bottom: k.s.s),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              TechnicalLine(state: st),
              InOutControls(state: st),
            ]),
          ),
          if (st.alarms.isNotEmpty) SizedBox(height: box.maxHeight < 480 ? 116 : 160, child: _Alarms(alarms: st.alarms)),
        ]);
      },
    ));
  }
}

/// The projector chip's colour: BLACKOUT in its red, a film running green, the holding picture in
/// the accent, black and paused neutral.
Tone projectorTone(PlayerState st) {
  if (st.blackout) return Tone.blackout;
  return switch (st.output) {
    Output.film => st.filmPlaying ? Tone.success : Tone.neutral,
    Output.holding => Tone.accent,
    Output.black => Tone.neutral,
    // 0.18.0: a setup pattern or a sound check: in amber, it is not the show.
    Output.test => Tone.warning,
  };
}

/// "2/5" in Now playing's header.
class NowPlayingTrailing extends StatelessWidget {
  const NowPlayingTrailing({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final k = Skin.of(context);
    return ListenableBuilder(
      listenable: scope.playback,
      builder: (context, _) {
        final st = scope.playback.state;
        if (st.itemIndex == null) return const SizedBox.shrink();
        return Text(scope.strings.itemOf(st.itemIndex!, st.show.items.length), style: k.text(k.t.label, k.c.textSecondary));
      },
    );
  }
}

/// The Timecode panel: the big timecode on its slab (as large as the panel allows), the frame
/// rate, the time remaining and the film's length.
class TimecodePanel extends StatelessWidget {
  const TimecodePanel({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final c = k.c;
    return ListenableBuilder(
      listenable: Listenable.merge([scope.playback, scope.workspace, scope.schedule]),
      builder: (context, _) {
        final st = scope.playback.state;
        final next = scope.schedule.view.next;
        return LayoutBuilder(builder: (context, box) {
          final compact = box.maxHeight < 150;
          // 0.49.0 (P15, item 18): waiting for a timed start: NEXT, its title and a big countdown instead of dashes
          if (waitingFor(st, next)) return _TimecodeWaiting(next: next!, compact: compact);
          // 0.47.0 (P13): one sentence for a screen reader
          return Semantics(
            label: s.us.timecodeSemantics(st.timecode, s.remaining(formatClock(st.remaining))),
            child: Container(
            color: c.timecodeBackground,
            padding: EdgeInsets.symmetric(horizontal: k.s.xl, vertical: k.s.s),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                // Its skin's size, smaller when the panel is; larger only when the operator maximises it.
                child: FittedBox(
                  fit: scope.workspace.state.maximised == PanelId.timecode ? BoxFit.contain : BoxFit.scaleDown,
                  child: Text(
                    st.timecode,
                    key: const Key('timecode'),
                    style: k.text(k.t.timecode, c.timecode, height: 1.1),
                  ),
                ),
              ),
              // (a narrow column, 0.15.0: the words give way rather than overflow)
              Row(children: [
                Flexible(
                  child: Text(s.remaining(formatClock(st.remaining)),
                      key: const Key('remaining'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: k.text(compact ? k.t.bodyLarge : k.t.title, c.timecode)),
                ),
                const Spacer(),
                if (!compact && box.maxWidth > 420) Text(s.fpsLabel(st), style: k.text(k.t.label, c.timecode)),
                SizedBox(width: k.s.xl),
                Flexible(
                  child: Text(s.filmLength(formatClock(st.output == Output.film ? st.endPosition : null)),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: k.text(compact ? k.t.bodySmall : k.t.body, c.timecode)),
                ),
              ]),
            ]),
          ));
        });
      },
    );
  }
}

/// 0.49.0 (P15, item 18): the Timecode panel while a timed start is ahead: the big countdown on the slab, NEXT and the
/// title, how it starts.
class _TimecodeWaiting extends StatelessWidget {
  const _TimecodeWaiting({required this.next, required this.compact});

  final TimedStart next;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final dy = scope.strings.dy;
    final k = Skin.of(context);
    final c = k.c;
    final countdown = formatCountdown(next.remaining);
    final how = dy.waitStarts(next.mode, clockWords(next.plannedLocal));
    return Semantics(
      label: dy.waitSemantics(next.title, countdown, how),
      child: Container(
        color: c.timecodeBackground,
        padding: EdgeInsets.symmetric(horizontal: k.s.xl, vertical: k.s.s),
        child: ExcludeSemantics(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${printCaps(dy.next)}  ·  ${next.title}',
                key: const Key('timecode-next'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: k.text(compact ? k.t.body : k.t.title, c.timecode)),
            Expanded(
              child: FittedBox(
                fit: scope.workspace.state.maximised == PanelId.timecode ? BoxFit.contain : BoxFit.scaleDown,
                child: Text(countdown,
                    key: const Key('timecode-countdown'),
                    style: k.text(k.t.timecode, next.remaining.isNegative ? c.warning : c.timecode, height: 1.1)),
              ),
            ),
            Text(how, key: const Key('timecode-how'), maxLines: 1, overflow: TextOverflow.ellipsis, style: k.text(compact ? k.t.bodySmall : k.t.body, c.timecode)),
          ]),
        ),
      ),
    );
  }
}

/// 0.56.3 (F07, our card of 2026-11-18): one alarm in plain words; mpv's own words, when it has them (its args'
/// `details`), under Details (a click opens them; no keyboard focus on the main screen).
class _AlarmLine extends StatefulWidget {
  const _AlarmLine({super.key, required this.alarm});

  final Msg alarm;

  @override
  State<_AlarmLine> createState() => _AlarmLineState();
}

class _AlarmLineState extends State<_AlarmLine> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final k = Skin.of(context);
    final a = widget.alarm;
    final details = a.args['details'];
    final lines = details is List ? [for (final d in details) '$d'] : const <String>[];
    final text = Text(s.msg(a), key: const Key('alarm-text'), style: k.text(k.t.body, k.c.warning));
    if (lines.isEmpty) return text;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      text,
      ExcludeFocus(
        child: TextButton.icon(
          key: const Key('alarm-details'),
          style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 24), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
          onPressed: () => setState(() => _open = !_open),
          icon: Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 16),
          label: Text(_open ? s.dy.hideDetails : s.dy.details, style: k.text(k.t.bodySmall, k.c.textSecondary)),
        ),
      ),
      if (_open)
        for (final (i, l) in lines.indexed) Text(l, key: Key('alarm-details-text-$i'), style: k.text(k.t.bodySmall, k.c.textSecondary)),
    ]);
  }
}

class _Alarms extends StatelessWidget {
  const _Alarms({required this.alarms});

  final List<Msg> alarms;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    if (alarms.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: EdgeInsets.fromLTRB(k.s.xl, 0, k.s.xl, k.s.l),
      padding: EdgeInsets.all(k.s.m + 2),
      decoration: BoxDecoration(
        color: k.c.panelRaised,
        border: Border.all(color: k.c.warning),
        borderRadius: BorderRadius.circular(k.r.m),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.warning_amber_rounded, size: 18, color: k.c.warning),
          SizedBox(width: k.s.s),
          Text(s.alarms, style: k.text(k.t.bodySmall, k.c.warning, spacing: k.t.tracking)),
          const Spacer(),
          SkinButton(label: s.clearAlarms, onPressed: scope.playback.commands.clearAlarms),
        ]),
        SizedBox(height: k.s.xs),
        Expanded(
          child: ListView(children: [
            for (final (i, a) in alarms.reversed.indexed) _AlarmLine(key: Key('alarm-$i'), alarm: a),
          ]),
        ),
      ]),
    );
  }
}
