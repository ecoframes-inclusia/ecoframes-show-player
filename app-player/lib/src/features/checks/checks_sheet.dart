// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The pre-show checks on the screen (the design notes of the player "Pre-show checks"): a summary in the
/// header, the sheet (C) with every check, its finding and the fix in plain words, and the same
/// list as the Checks panel (P5).
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';
import '../../ui/dialog_footer.dart';
import '../../ui/key_tooltip.dart';
import '../safety/confirm.dart';
import '../shortcuts/action_runner.dart';
import '../shortcuts/key_map.dart';
import 'prepare_laptop.dart';
import 'readiness.dart';

Tone checkTone(CheckStatus s) => switch (s) {
      CheckStatus.pass => Tone.success,
      CheckStatus.warn => Tone.warning,
      CheckStatus.fail => Tone.danger,
      CheckStatus.info => Tone.neutral,
    };

/// "Checks: 2 to fix, 3 to look at" in the header; a click opens the sheet.
class ChecksSummary extends StatelessWidget {
  const ChecksSummary({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([scope.checks, scope.kit, scope.playback]),
      builder: (context, _) {
        final c = scope.checks;
        final sum = c.summary;
        // 0.47.0 (P13, spec item 14d): one answer with the Inclusia panel's verdict (the checks and Inclusia now).
        final r = readinessOf(scope);
        // (nothing left, but the checks never ran: no tick)
        final tone = c.running || (r.ready && !r.checksRun) ? Tone.neutral : r.tone;
        final text = c.running
            ? s.checksSummary(true, false, sum)
            : (r.ready
                ? (r.checksRun ? s.us.readyForDoors : s.checksSummary(false, true, sum))
                : s.us.toFix(r.items.length)); // 0.47.0 (item 22): short; the verdict line says the first
        // 0.17.0: its key (C) in the tooltip, no longer in its words.
        return ExcludeFocus(
          child: KeyTooltip(
            message: '${s.us.checksChipTip}\n${s.keyTooltip(s.actionLabel(PlayerAction.checks), keyLabel(PlayerAction.checks))}',
            child: InkWell(
              key: const Key('checks-summary'),
              borderRadius: BorderRadius.circular(k.r.s),
              onTap: () => runAction(context, PlayerAction.checks),
              child: StatusChip(text, tone: tone, symbol: true),
            ),
          ),
        );
      },
    );
  }
}

/// The checks by section, each with its state, finding and fix. 0.56.5 (F17, our card of 2026-11-18): what
/// needs the operator comes first ("Needs me": every FAIL, then every WARN), the sections keep what was not checked
/// here (INFO), and the passes are folded into one line ("26 passed: show") until it is clicked.
class ChecksList extends StatefulWidget {
  const ChecksList({super.key});

  @override
  State<ChecksList> createState() => _ChecksListState();
}

class _ChecksListState extends State<ChecksList> {
  var _passes = false;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([scope.checks, scope.kit]),
      builder: (context, _) {
        final c = scope.checks;
        final sum = c.summary;
        final kitNow = [for (final i in readinessOf(scope).items) if (i.trouble != null) i];
        // 0.56.5 (F17): FAIL, then WARN, each in the sections' order; the rest by section
        final needs = [
          for (final st in const [CheckStatus.fail, CheckStatus.warn])
            for (final section in CheckSection.values) ...c.results.where((r) => r.status == st && r.section == section),
        ];
        final passed = c.results.where((r) => r.status == CheckStatus.pass).length;
        bool rest(CheckResult r) => r.status == CheckStatus.info || (_passes && r.status == CheckStatus.pass);
        // 0.19.0: the headline and the note scroll with the list (in a short panel, and in Greek, they
        // overflowed the panel when it was given only its smallest body).
        return ListView(children: [
          Text(
            c.running ? s.checksRunning(c.progress == null ? '' : s.msg(c.progress!)) : s.checksHeadline(sum, c.ranAt == null ? null : AthensTime(c.ranAt!).hms),
            key: const Key('checks-headline'),
            style: k.text(k.t.bodyLarge, k.c.textSecondary),
          ),
          if (c.error != null) Text(c.error!, style: k.text(k.t.body, k.c.danger)),
          Text(s.checksReadOnly, style: k.text(k.t.label, k.c.textSecondary)),
          SizedBox(height: k.s.m),
          // 0.47.0 (P13, spec item 14d): Inclusia's problems now count among what is left before the doors.
          if (kitNow.isNotEmpty) ...[
            Padding(
              padding: EdgeInsets.only(top: k.s.m + 2, bottom: k.s.xs),
              child: CapsText(s.us.inclusiaNow, header: true),
            ),
            for (final (i, it) in kitNow.indexed)
              Padding(
                key: Key('checks-kit-$i'),
                padding: EdgeInsets.symmetric(vertical: k.s.xs),
                child: MergeSemantics(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(it.what, style: k.text(k.t.bodyLarge, it.danger ? k.c.danger : k.c.warning)),
                    Text('${s.us.whatToDo}: ${it.todo}', style: k.text(k.t.bodySmall, k.c.accentForeground)),
                  ]),
                ),
              ),
          ],
          if (needs.isNotEmpty) ...[
            Padding(
              key: const Key('checks-needs-me'),
              padding: EdgeInsets.only(top: k.s.m + 2, bottom: k.s.xs),
              child: CapsText(s.pc.needsMe(needs.length), header: true),
            ),
            for (final r in needs) _CheckRow(r),
          ],
          if (passed > 0)
            Padding(
              padding: EdgeInsets.only(top: k.s.m),
              child: Align(
                alignment: Alignment.centerLeft,
                child: SkinButton(
                  key: const Key('checks-passes'),
                  label: s.pc.passesFold(passed, shown: _passes),
                  tooltip: s.pc.passesFoldTip,
                  icon: _passes ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                  // (Tab reaches it in the sheet, a dialog; on the main screen no button takes the focus)
                  focusable: !(ModalRoute.of(context)?.isFirst ?? true),
                  onPressed: () => setState(() => _passes = !_passes),
                ),
              ),
            ),
          for (final section in CheckSection.values)
            if (c.results.any((r) => r.section == section && rest(r))) ...[
              Padding(
                padding: EdgeInsets.only(top: k.s.m + 2, bottom: k.s.xs),
                child: CapsText(s.checkSection(section), header: true),
              ),
              for (final r in c.results.where((r) => r.section == section && rest(r))) _CheckRow(r),
            ],
        ]);
      },
    );
  }
}

/// 0.57.3 (Q1): Fix the safe ones: every fix the player can make itself, one click; absent when there is none, greyed
/// while a film is loaded, a fix or the checks run (it follows the checks and the player as they change).
class FixSafeButton extends StatelessWidget {
  const FixSafeButton({super.key, this.dialog = false});

  /// In a dialog's footer (its size; Tab reaches it).
  final bool dialog;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final checks = scope.checks;
    return ListenableBuilder(
      listenable: Listenable.merge([checks, scope.playback]),
      builder: (context, _) {
        final n = checks.fixable.length;
        if (n == 0) return const SizedBox.shrink();
        final s = scope.strings;
        return SkinButton(
          label: s.checkFixSafe,
          icon: Icons.bolt_rounded,
          size: dialog ? ButtonSize.dialog : ButtonSize.small,
          focusable: dialog,
          tooltip: s.checkFixSafeTip(n),
          onPressed: scope.playback.state.locked || checks.fixing || checks.running ? null : checks.fixAll,
        );
      },
    );
  }
}

/// The Checks panel's body: the list, and Run again.
class ChecksPanel extends StatelessWidget {
  const ChecksPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final k = Skin.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(k.s.l, k.s.m, k.s.l, k.s.m),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Expanded(child: ChecksList()),
        SizedBox(height: k.s.s),
        Wrap(alignment: WrapAlignment.end, spacing: k.s.m, runSpacing: k.s.s, children: [
          // 0.57.3 (Q1): every fix the player can make itself, in one click (never while a film is loaded)
          const FixSafeButton(key: Key('checks-fix-safe')),
          // 0.49.0 (P15, item 30): fix the laptop's problems on the operator's approval
          SkinButton(
            key: const Key('checks-prepare-laptop'),
            label: scope.strings.us.prepButton,
            icon: Icons.build_circle_outlined,
            onPressed: () => showPrepareLaptop(context),
          ),
          SkinButton(
            key: const Key('checks-run'),
            label: scope.strings.checksRunAgain,
            icon: Icons.refresh_rounded,
            onPressed: () => scope.checks.run(),
          ),
        ]),
      ]),
    );
  }
}

/// The sheet: every check by section; Enter runs them again, Esc closes.
Future<void> showChecksSheet(BuildContext context) async {
  final scope = AppScope.of(context);
  final s = scope.strings;
  await showDialog<void>(
    context: context,
    builder: (ctx) {
      void close() => Navigator.of(ctx).pop();
      return KeyedDialog(
        title: s.checksTitle,
        onYes: () => scope.checks.run(),
        onNo: close,
        body: const SizedBox(width: 1000, height: 600, child: ChecksList()),
        // 0.49.0 (item 31, fix 2): the shared footer, BLACKOUT in reach as in every window.
        footer: DialogFooter(
          padding: DialogFooter.inside,
          secondary: [
            // 0.57.3 (Q1)
            const FixSafeButton(key: Key('checks-sheet-fix-safe'), dialog: true),
            SkinButton(
                key: const Key('checks-sheet-prepare-laptop'),
                label: s.us.prepButton,
                size: ButtonSize.dialog,
                focusable: true,
                onPressed: () => showPrepareLaptop(context)),
          ],
          cancel: DialogFooter.cancelButton(context, s.close, close),
          primary: DialogFooter.primaryButton(context, s.checksRunAgain, () => scope.checks.run(), keyName: 'Enter'),
        ),
      );
    },
  );
}

class _CheckRow extends StatelessWidget {
  const _CheckRow(this.r);

  final CheckResult r;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final checks = scope.checks;
    // 0.12.0: a fix the player makes itself (the power plan), never while a film is loaded.
    final canFix = r.fixAction != null && checks.fixer != null;
    final filmLoaded = scope.playback.state.locked;
    return Container(
      key: Key('check-${r.id}'),
      padding: EdgeInsets.symmetric(vertical: k.s.s - 1),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: k.c.border))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 112, child: StatusChip(s.checkStatus(r.status), tone: checkTone(r.status), tooltip: s.us.checkStatusTip(r.status))),
        SizedBox(width: k.s.l),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.msg(r.titleMsg), style: k.text(k.t.bodyLarge, k.c.textPrimary)),
            Text(s.msg(r.detailMsg), style: k.text(k.t.bodySmall, k.c.textSecondary)),
            if (r.fixMsg != null) Text(s.checkFix(s.msg(r.fixMsg!)), style: k.text(k.t.bodySmall, k.c.accentForeground)),
            // 0.57.3 (Q1): what the button does, in plain words
            if (canFix && s.checkFixWill(r.fixAction!).isNotEmpty)
              Text(s.checkFixWill(r.fixAction!), key: Key('check-fix-will-${r.id}'), style: k.text(k.t.bodySmall, k.c.textSecondary)),
            if (canFix && checks.fixProblem != null)
              Text(s.checkFixFailed(checks.fixProblem!), key: Key('check-fix-problem-${r.id}'), style: k.text(k.t.bodySmall, k.c.danger)),
            if (canFix && filmLoaded) Text(s.checkFixNotDuringFilm, style: k.text(k.t.bodySmall, k.c.textSecondary)),
          ]),
        ),
        if (canFix) ...[
          SizedBox(width: k.s.l),
          SkinButton(
            key: Key('check-fix-${r.id}'),
            label: s.checkFixButton(r.fixAction!),
            icon: Icons.bolt_rounded,
            kind: ButtonKind.primary,
            // (Tab reaches it in the sheet, a dialog; on the main screen no button takes the focus)
            focusable: !(ModalRoute.of(context)?.isFirst ?? true),
            onPressed: filmLoaded || checks.fixing || checks.running ? null : () => checks.fix(r),
          ),
        ],
      ]),
    );
  }
}

