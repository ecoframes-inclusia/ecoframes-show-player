// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, our items 14b and 12): the TRAINING banner under the title bar, always visible in a
/// `--training` run (nothing hides it, show mode neither): the word TRAINING on the warning colour (with its symbol, never
/// colour alone), what the run is doing (the next task, the task's question and its time, or why it cannot start), and
/// its buttons: Start task N, Answer..., Give up, Sheet... The answers window (a wrong answer counts as a mistake; the
/// right one ends the task, with its time and where the screen showed it) and the sheet window (the trainee, what the run
/// is for, the times; Save and print; Print a blank sheet) are here too.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/training_strings.dart';
import '../../theme/skin.dart';
import '../../theme/skin_check.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';
import '../../ui/dialog_footer.dart';
import '../../ui/toggle_row.dart';
import '../safety/confirm.dart';
import 'training_controller.dart';

class TrainingStrip extends StatelessWidget {
  const TrainingStrip({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final t = scope.training;
    if (t == null) return const SizedBox.shrink();
    final w = trainingTextOf(scope.strings);
    final k = Skin.of(context);
    return ListenableBuilder(
      listenable: t,
      builder: (context, _) {
        final n = t.tasks.length;
        final cur = t.current;
        final (String line, Color color) = switch (t.phase) {
          TrainingPhase.starting => (w.starting, k.c.textSecondary),
          TrainingPhase.failed => ('${w.failedHead}: ${w.problem(t.session.problem!)}', k.c.danger),
          TrainingPhase.task when cur != null => ('${w.task(cur.number, n)}: ${w.question(cur.task)}', k.c.textPrimary),
          TrainingPhase.ended => ('', k.c.textSecondary),
          _ => (t.next < n ? w.nextTask(t.next + 1, n, w.taskTitle(t.tasks[t.next].id)) : w.allDone(n), k.c.textPrimary),
        };
        final busy = t.phase == TrainingPhase.starting;
        // (its own layer: the goldens show the banner alone)
        return RepaintBoundary(
            key: const Key('training-strip'),
            child: Container(
          decoration: BoxDecoration(
            color: k.c.panelRaised,
            border: Border(bottom: BorderSide(color: k.c.warning, width: 2)),
          ),
          padding: EdgeInsets.symmetric(horizontal: k.s.l, vertical: k.s.xs),
          child: Row(children: [
            Tooltip(
              message: w.bannerTip,
              child: Semantics(
                label: w.bannerTip,
                excludeSemantics: true,
                child: Container(
                  key: const Key('training-banner'),
                  padding: EdgeInsets.symmetric(horizontal: k.s.m, vertical: k.s.xs),
                  decoration: BoxDecoration(color: k.c.warning, borderRadius: BorderRadius.circular(k.r.s)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.school_rounded, size: 18, color: onWarningFill(k)),
                    SizedBox(width: k.s.xs),
                    CapsText(w.banner, style: k.text(k.t.bodySmall, onWarningFill(k), spacing: 1.2)),
                  ]),
                ),
              ),
            ),
            SizedBox(width: k.s.l),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(line, key: const Key('training-line'), maxLines: 2, overflow: TextOverflow.ellipsis, style: k.text(k.t.bodySmall, color)),
              ),
            ),
            if (t.phase == TrainingPhase.task) ...[
              SizedBox(width: k.s.m),
              _Elapsed(controller: t),
            ],
            SizedBox(width: k.s.m),
            if (t.phase == TrainingPhase.task) ...[
              SkinButton(
                key: const Key('training-answer'),
                label: w.answerButton,
                tooltip: w.answerTip,
                kind: ButtonKind.primary,
                onPressed: () => unawaited(showTrainingAnswers(context)),
              ),
              SizedBox(width: k.s.s),
              SkinButton(key: const Key('training-give-up'), label: w.giveUp, tooltip: w.giveUpTip, onPressed: t.giveUp),
            ] else if (t.phase == TrainingPhase.failed)
              SkinButton(
                key: const Key('training-retry'),
                label: w.retry,
                onPressed: () => unawaited(t.next < n ? t.begin(t.next) : t.start()),
              )
            else if (t.phase != TrainingPhase.ended && t.next < n)
              SkinButton(
                key: const Key('training-start'),
                label: w.startTask(t.next + 1),
                tooltip: w.startTaskTip,
                kind: ButtonKind.primary,
                onPressed: busy ? null : () => unawaited(t.begin()),
              ),
            SizedBox(width: k.s.s),
            SkinButton(key: const Key('training-sheet'), label: w.sheet, tooltip: w.sheetTip, onPressed: () => unawaited(showTrainingSheet(context))),
          ]),
        ));
      },
    );
  }
}

/// The task's time (m:ss), a tick a second while it shows.
class _Elapsed extends StatefulWidget {
  const _Elapsed({required this.controller});

  final TrainingController controller;

  @override
  State<_Elapsed> createState() => _ElapsedState();
}

class _ElapsedState extends State<_Elapsed> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final s = widget.controller.elapsed.inSeconds;
    return Text('${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}',
        key: const Key('training-time'), style: k.text(k.t.body, k.c.textPrimary).copyWith(fontFeatures: const [FontFeature.tabularFigures()]));
  }
}

/// The task's answers: one to choose; a wrong one counts as a mistake and the task goes on; the right one shows the
/// time and where the screen showed it.
Future<void> showTrainingAnswers(BuildContext context) async {
  final scope = AppScope.of(context);
  final t = scope.training;
  final cur = t?.current;
  if (t == null || cur == null) return;
  final w = trainingTextOf(scope.strings);
  await showDialog<void>(
    context: context,
    builder: (ctx) => TrainingAnswers(controller: t, words: w, task: t.session.taskOf(cur.task), number: cur.number),
  );
}

class TrainingAnswers extends StatelessWidget {
  const TrainingAnswers({super.key, required this.controller, required this.words, required this.task, required this.number});

  final TrainingController controller;
  final TrainingText words;
  final TrainingTask task;
  final int number;

  @override
  Widget build(BuildContext context) {
    final w = words;
    final k = Skin.of(context);
    final t = controller;
    return ListenableBuilder(
      listenable: t,
      builder: (ctx, _) {
        final done = t.finished?.task == task.id ? t.finished : null;
        final more = t.next < t.tasks.length;
        final body = done == null
            ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(w.question(task.id), style: k.text(k.t.body, k.c.textPrimary)),
                SizedBox(height: k.s.l),
                Text(w.chooseOne, style: k.text(k.t.label, k.c.textSecondary)),
                SizedBox(height: k.s.s),
                for (final a in task.answers) ...[
                  OutlinedButton(
                    key: Key('training-answer-$a'),
                    style: OutlinedButton.styleFrom(alignment: Alignment.centerLeft),
                    onPressed: () => t.answer(a),
                    child: Text(w.answer(task.id, a), maxLines: 2),
                  ),
                  SizedBox(height: k.s.s),
                ],
                if (t.lastWrong && t.current != null)
                  Padding(
                    padding: EdgeInsets.only(top: k.s.xs),
                    child: StatusChip(w.wrong(t.current!.mistakes), tone: Tone.warning, textKey: const Key('training-wrong')),
                  ),
              ])
            : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                StatusChip(w.rightHead, tone: Tone.success),
                SizedBox(height: k.s.m),
                Text(w.done(done.seconds.toStringAsFixed(1), done.mistakes), key: const Key('training-done'), style: k.text(k.t.body, k.c.textPrimary)),
                SizedBox(height: k.s.m),
                Text(w.explain(task.id), style: k.text(k.t.bodySmall, k.c.textSecondary)),
              ]);
        void close() => Navigator.of(ctx).pop();
        return KeyedDialog(
          title: w.answerTitle(number, w.taskTitle(task.id)),
          body: SizedBox(width: 640, child: body),
          onYes: close,
          onNo: close,
          footer: DialogFooter(
            padding: DialogFooter.inside,
            cancel: DialogFooter.cancelButton(ctx, w.close, close, key: const Key('training-answers-close')),
            primary: done != null && more
                ? DialogFooter.primaryButton(ctx, w.nextTaskButton, () {
                    close();
                    unawaited(t.begin());
                  }, key: const Key('training-next'), keyName: 'Enter')
                : null,
          ),
        );
      },
    );
  }
}

/// The sheet window: who practises, what the run is for, each task's time, mistakes and result; Save and print, Print a
/// blank sheet.
Future<void> showTrainingSheet(BuildContext context) async {
  final scope = AppScope.of(context);
  final t = scope.training;
  if (t == null) return;
  await showDialog<void>(context: context, builder: (ctx) => TrainingSheetWindow(controller: t, words: trainingTextOf(scope.strings)));
}

class TrainingSheetWindow extends StatefulWidget {
  const TrainingSheetWindow({super.key, required this.controller, required this.words});

  final TrainingController controller;
  final TrainingText words;

  @override
  State<TrainingSheetWindow> createState() => _TrainingSheetWindowState();
}

class _TrainingSheetWindowState extends State<TrainingSheetWindow> {
  late final _name = TextEditingController(text: widget.controller.sheet.participant);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.words;
    final t = widget.controller;
    final k = Skin.of(context);
    return ListenableBuilder(
      listenable: t,
      builder: (ctx, _) {
        final done = t.sheet.done.toList();
        TableRow row(List<String> cells, {bool head = false}) => TableRow(children: [
              for (final (i, c) in cells.indexed)
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: k.s.s, vertical: k.s.xs),
                  child: Text(c,
                      textAlign: i == 2 || i == 3 ? TextAlign.right : TextAlign.left,
                      style: k.text(head ? k.t.label : k.t.bodySmall, head ? k.c.textSecondary : k.c.textPrimary)),
                ),
            ]);
        final cols = w.sheetColumns;
        final body = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            key: const Key('training-trainee'),
            controller: _name,
            decoration: InputDecoration(labelText: w.trainee, hintText: w.traineeHint),
            onChanged: t.setParticipant,
          ),
          SizedBox(height: k.s.l),
          Text(w.runLabel, style: k.text(k.t.label, k.c.textSecondary)),
          SizedBox(height: k.s.xs),
          Align(
            alignment: Alignment.centerLeft,
            child: ToggleRow<TrainingRun>(
              segments: [for (final r in TrainingRun.values) ToggleSegment(value: r, label: w.runName(r))],
              selected: {t.sheet.run},
              onSelectionChanged: (v) => t.setRun(v.first),
            ),
          ),
          SizedBox(height: k.s.l),
          if (done.isEmpty)
            Text(w.none, key: const Key('training-sheet-empty'), style: k.text(k.t.bodySmall, k.c.textSecondary))
          else
            Table(
              key: const Key('training-sheet-table'),
              border: TableBorder.all(color: k.c.border),
              columnWidths: const {0: IntrinsicColumnWidth(), 1: FlexColumnWidth(), 2: IntrinsicColumnWidth(), 3: IntrinsicColumnWidth(), 4: IntrinsicColumnWidth()},
              children: [
                row([cols[0], cols[1], cols[3], cols[4], cols[5]], head: true),
                for (final r in done) row(['${r.number}', w.taskTitle(r.task), r.seconds.toStringAsFixed(1), '${r.mistakes}', w.resultName(r.result!)]),
              ],
            ),
          if (t.saved != null || t.saveError != null) ...[
            SizedBox(height: k.s.m),
            Text(t.saveError != null ? w.notSaved(t.saveError!) : w.saved(t.saved!),
                key: const Key('training-saved'), style: k.text(k.t.label, t.saveError != null ? k.c.danger : k.c.textSecondary)),
          ],
        ]);
        void close() => Navigator.of(ctx).pop();
        return KeyedDialog(
          title: w.sheetWindowTitle,
          body: SizedBox(width: 720, child: body),
          onYes: () => unawaited(t.save(w)),
          onNo: close,
          footer: DialogFooter(
            padding: DialogFooter.inside,
            secondary: [
              Tooltip(
                message: w.blankSheetTip,
                child: OutlinedButton(key: const Key('training-blank'), onPressed: () => unawaited(t.saveBlank(w)), child: Text(w.blankSheet)),
              ),
            ],
            cancel: DialogFooter.cancelButton(ctx, w.close, close, key: const Key('training-sheet-close')),
            primary: Tooltip(
              message: w.saveSheetTip,
              child: DialogFooter.primaryButton(ctx, w.saveSheet, () => unawaited(t.save(w)), key: const Key('training-save')),
            ),
          ),
        );
      },
    );
  }
}
