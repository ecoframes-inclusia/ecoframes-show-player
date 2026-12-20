// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, item 18; our choices of 2026-10-26 "as drawn", running late = tell and suggest): THE DAY STRIP
/// at the top of the playlist: the day's items as blocks on one line (the one playing in green, the timed ones in the
/// accent, the played ones dim, a mark at now), the day's end, and On time / Running N min late. Running late says how
/// late and what it does to the next start, and offers ONE button: shift the next start by N minutes, or keep the
/// time. Nothing shifts by itself; a shift (and a keep) is written to the show log; Ctrl+Z undoes a shift.
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';
import '../../workspace/arrange.dart' show announce;
import '../playlist/item_readiness.dart';

class DayStrip extends StatefulWidget {
  const DayStrip({super.key});

  @override
  State<DayStrip> createState() => _DayStripState();
}

class _DayStripState extends State<DayStrip> {
  /// The lateness the operator chose to keep (its item and minutes): its suggestion stays away until it grows.
  String? _kept;
  bool _busy = false;

  Future<void> _shift(AppScope scope, DayLate l) async {
    final s = scope.strings;
    final ed = scope.editor;
    if (ed == null || _busy) return;
    final from = l.planned.toString(), to = l.suggested.toString();
    setState(() => _busy = true);
    try {
      final r = await ed.apply(EditItem(l.item.id, {'start_at': to}));
      scope.source.rememberEdit(r, s.dy.shiftButton(l.minutes));
      scope.playback.commands.note('day_shift', {'item': l.item.id, 'from': from, 'to': to, 'late_min': l.minutes});
      scope.playback.message = s.dy.shifted(l.item.displayTitle, to);
    } on EngineRefused catch (e) {
      scope.playback.message = s.msg(e.msg);
    } on ShowFileException catch (e) {
      scope.playback.message = [for (final p in e.problems) s.showProblem(p)].join(' ');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && scope.playback.message != null) announce(context, scope.playback.message!);
  }

  void _keep(AppScope scope, DayLate l) {
    final at = l.planned.toString();
    scope.playback.commands.note('day_keep', {'item': l.item.id, 'at': at, 'late_min': l.minutes});
    setState(() => _kept = '${l.item.id}@${l.minutes}');
    announce(context, scope.strings.dy.kept(l.item.displayTitle, at));
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final k = Skin.of(context);
    final c = k.c;
    final dy = scope.strings.dy;
    return ListenableBuilder(
      listenable: Listenable.merge([scope.playback, scope.schedule, scope.checks, ?scope.filmChecks]),
      builder: (context, _) {
        final plan = dayPlanOf(scope);
        final first = plan.firstAt;
        if (plan.blocks.isEmpty || first == null) return const SizedBox.shrink();
        // (lengths not known yet: the starts as marks, the day at least to the last start and 10 min)
        final lastStart = plan.blocks.map((b) => b.at ?? first).reduce((a, b) => a > b ? a : b);
        final end = [plan.endAt ?? first, lastStart + 600].reduce((a, b) => a > b ? a : b);
        final late = plan.late;
        final ends = plan.endOfDay?.toString();
        final suggest = late != null && _kept != '${late.item.id}@${late.minutes}' && scope.editor != null;
        return Container(
          key: const Key('day-strip'),
          margin: EdgeInsets.fromLTRB(k.s.m, k.s.s, k.s.m, 0),
          padding: EdgeInsets.fromLTRB(k.s.m, k.s.s, k.s.m, k.s.s),
          decoration: BoxDecoration(
            color: c.panelRaised,
            border: Border.all(color: late == null ? c.border : c.warning),
            borderRadius: BorderRadius.circular(k.r.m),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Semantics(
              label: dy.daySemantics(plan.blocks.length, ends, late == null, late?.minutes ?? 0),
              child: ExcludeSemantics(
                // (two lines: the playlist may be a narrow column)
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    CapsText(dy.dayLabel),
                    SizedBox(width: k.s.s),
                    Expanded(
                      child: ends == null
                          ? const SizedBox.shrink()
                          : Text(dy.dayEnds(ends),
                              key: const Key('day-end'), maxLines: 1, overflow: TextOverflow.ellipsis, style: k.text(k.t.label, c.textSecondary)),
                    ),
                    SizedBox(width: k.s.s),
                    // (the state keeps its words: the end time gives way)
                    StatusChip(late == null ? dy.onTime : dy.runningLate(late.minutes),
                        textKey: const Key('day-state'), tone: late == null ? Tone.success : Tone.warning),
                  ]),
                  SizedBox(height: k.s.xs),
                  SizedBox(height: 14, child: _Bar(plan: plan, first: first, end: end)),
                ]),
              ),
            ),
            if (late != null) ...[
              SizedBox(height: k.s.xs),
              Semantics(
                liveRegion: true,
                child: Text(
                  dy.lateLine(late.item.displayTitle, late.planned.toString(), clockOfDay(late.expectedAt).toString(), late.minutes),
                  key: const Key('day-late-line'),
                  style: k.text(k.t.bodySmall, c.warning),
                ),
              ),
            ],
            if (suggest) ...[
              SizedBox(height: k.s.xs),
              Wrap(spacing: k.s.s, runSpacing: k.s.xs, children: [
                SkinButton(
                  key: const Key('day-shift'),
                  label: dy.shiftButton(late.minutes),
                  icon: Icons.schedule_rounded,
                  tooltip: dy.shiftTip(late.item.displayTitle, late.planned.toString(), late.suggested.toString()),
                  semanticLabel: '${dy.shiftButton(late.minutes)}. ${dy.shiftTip(late.item.displayTitle, late.planned.toString(), late.suggested.toString())}',
                  onPressed: _busy ? null : () => _shift(scope, late),
                ),
                SkinButton(
                  key: const Key('day-keep'),
                  label: dy.keepButton,
                  tooltip: dy.keepTip(late.item.displayTitle, late.planned.toString()),
                  onPressed: _busy ? null : () => _keep(scope, late),
                ),
              ]),
            ],
          ]),
        );
      },
    );
  }
}

double _atLeast(double v, double min) => v < min ? min : v;

/// The day's items as blocks between its first start and its end.
class _Bar extends StatelessWidget {
  const _Bar({required this.plan, required this.first, required this.end});

  final DayPlan plan;
  final int first;
  final int end;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final c = k.c;
    final dy = AppScope.of(context).strings.dy;
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth;
      double x(int s) => ((s - first) / (end - first)).clamp(0.0, 1.0) * w;
      final now = plan.now;
      return Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(
          child: Container(decoration: BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(k.r.s))),
        ),
        for (final b in plan.blocks)
          if (b.at != null)
            Positioned(
              left: x(b.at!),
              // (a length not known yet: a narrow mark at its start)
              width: b.endsAt == null ? 3 : _atLeast(x(b.endsAt!) - x(b.at!) - 1, 2),
              top: 0,
              bottom: 0,
              child: Tooltip(
                message: dy.blockTip(b.item.displayTitle, b.startClock?.toString(), b.endClock?.toString()),
                child: Container(
                  key: Key('day-block-${b.item.id}'),
                  decoration: BoxDecoration(
                    color: b.playing
                        ? c.success
                        : b.done
                            ? c.border
                            : b.item.isIntermission
                                ? c.panelRaised
                                : (b.timed ? c.accent : c.borderStrong),
                    border: b.item.isIntermission ? Border.all(color: c.accentForeground) : null,
                    borderRadius: BorderRadius.circular(k.r.s),
                  ),
                ),
              ),
            ),
        if (now != null && now >= first && now <= end)
          Positioned(
            left: x(now) - 1,
            width: 2,
            top: -3,
            bottom: -3,
            child: Container(key: const Key('day-now'), color: c.textPrimary),
          ),
      ]);
    });
  }
}
