// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.47.0 (P13, spec items 10a, 10b, 14c, 14d): one readiness answer. The pre-show checks (their fails and warnings)
/// and Inclusia's problems that lasted 3 s (the calm board) make one list; the Inclusia panel's verdict line and the
/// title bar's Checks chip both say it: "Ready for the doors", or how many are left with the first one and what to
/// do. Every item says what is wrong and what to do (EN and EL), with a safe button where one exists (a check's own
/// fix). Colour always comes with a symbol and a word.
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/strings.dart';
import '../../theme/skin.dart';
import '../../ui/chips.dart';
import '../safety/confirm.dart';

/// One thing left: from a pre-show check or one of Inclusia's problems.
class ReadyItem {
  const ReadyItem({required this.what, required this.todo, required this.danger, this.check, this.trouble, this.since});

  final String what;
  final String todo;
  final bool danger;
  final CheckResult? check;
  final Trouble? trouble;
  final DateTime? since;
}

/// The one answer.
class Readiness {
  const Readiness({this.items = const [], this.checksRun = false, this.checksRunning = false, this.kit = false, this.kitOnline = false, this.languages = 0, this.phones, this.recovered});

  /// Inclusia's problems first (the danger ones first), then the checks' fails, then their warnings.
  final List<ReadyItem> items;
  final bool checksRun;
  final bool checksRunning;

  /// The show has an Inclusia, and it answers.
  final bool kit;
  final bool kitOnline;
  final int languages;
  final int? phones;
  final Recovered? recovered;

  bool get ready => items.isEmpty;
  Tone get tone => items.isEmpty ? (checksRun || kitOnline ? Tone.success : Tone.neutral) : (items.any((i) => i.danger) ? Tone.danger : Tone.warning);
}

Readiness readinessOf(AppScope scope) {
  final s = scope.strings;
  final us = s.us;
  final kit = scope.kit;
  final checks = scope.checks;
  final items = <ReadyItem>[
    for (final t in kit.calm.shown)
      ReadyItem(
        what: us.troubleWhat(t, hub: t.hub == null ? '' : s.msg(t.hub!)),
        todo: us.troubleTodo(t),
        danger: t.danger,
        trouble: t,
        since: kit.calm.since(t.key),
      ),
    for (final st in const [CheckStatus.fail, CheckStatus.warn])
      for (final r in checks.results)
        if (r.status == st)
          ReadyItem(
            what: '${s.msg(r.titleMsg)}: ${s.msg(r.detailMsg)}',
            todo: r.fixMsg == null ? '' : s.msg(r.fixMsg!),
            danger: st == CheckStatus.fail,
            check: r,
          ),
  ];
  final v = kit.view;
  final iv = kit.inclusia;
  return Readiness(
    items: items,
    checksRun: checks.results.isNotEmpty,
    checksRunning: checks.running,
    kit: v.configured,
    kitOnline: v.configured && v.online,
    languages: iv.languagesPlaying,
    phones: iv.wifi.phones,
    recovered: kit.calm.lastRecovered,
  );
}

/// The verdict's words: "Ready for the doors" / "All good: ..." or "N left before the doors: (the first)".
String verdictText(AppStrings s, Readiness r, {bool filmLoaded = false}) {
  final us = s.us;
  if (!r.ready) {
    final head = filmLoaded ? us.problems(r.items.length) : us.leftBeforeDoors(r.items.length);
    return '$head: ${r.items.first.what}';
  }
  final good = r.kitOnline ? us.allGood(r.languages, r.phones) : '';
  if (filmLoaded || !r.checksRun) return good.isEmpty ? (r.checksRun ? us.readyForDoors : us.checksNotRun) : good;
  return good.isEmpty ? us.readyForDoors : '${us.readyForDoors} · $good';
}

/// The list of what is left (each with what to do and its safe button), and what recovered today.
Future<void> showReadiness(BuildContext context) async {
  final scope = AppScope.of(context);
  final s = scope.strings;
  await showDialog<void>(
    context: context,
    builder: (ctx) => KeyedDialog(
      title: s.us.alarmsHeading,
      body: SizedBox(width: 640, child: ReadinessList(scope: scope)),
      onYes: () => Navigator.of(ctx).pop(),
      onNo: () => Navigator.of(ctx).pop(),
      actions: [keyedButton(ctx, s.us.close, 'Esc', FilledButton(key: const Key('readiness-close'), onPressed: () => Navigator.of(ctx).pop(), child: Text(s.us.close)))],
    ),
  );
}

/// The items and the recovered history, live.
class ReadinessList extends StatelessWidget {
  const ReadinessList({super.key, required this.scope});

  final AppScope scope;

  @override
  Widget build(BuildContext context) {
    final s = scope.strings;
    final us = s.us;
    final k = Skin.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([scope.kit, scope.checks]),
      builder: (context, _) {
        final r = readinessOf(scope);
        final hist = scope.kit.calm.history;
        return ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 560),
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (r.ready)
                Padding(
                  padding: EdgeInsets.only(bottom: k.s.m),
                  child: StatusChip(verdictText(s, r), tone: r.tone, symbol: true),
                ),
              for (final (i, it) in r.items.indexed)
                Padding(
                  key: Key('readiness-item-$i'),
                  padding: EdgeInsets.only(bottom: k.s.m),
                  child: MergeSemantics(
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(toneSymbol(it.danger ? Tone.danger : Tone.warning), size: 16, color: it.danger ? k.c.danger : k.c.warning),
                      ),
                      SizedBox(width: k.s.s),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(it.what, style: k.text(k.t.body, k.c.textPrimary)),
                          if (it.todo.isNotEmpty) Text('${us.whatToDo}: ${it.todo}', style: k.text(k.t.bodySmall, k.c.accentForeground)),
                          if (it.since != null) Text(us.since(it.since!), style: k.text(k.t.caption, k.c.textSecondary)),
                          if (it.check?.fixAction != null && scope.checks.fixer != null)
                            Padding(
                              padding: EdgeInsets.only(top: k.s.xs),
                              child: OutlinedButton(
                                key: Key('readiness-fix-$i'),
                                onPressed: scope.checks.fixing || scope.checks.running || scope.playback.state.locked ? null : () => scope.checks.fix(it.check!),
                                child: Text(s.checkFixButton(it.check!.fixAction!)),
                              ),
                            ),
                        ]),
                      ),
                    ]),
                  ),
                ),
              CapsText(us.historyHeading, header: true),
              SizedBox(height: k.s.xs),
              if (hist.isEmpty) Text(us.historyNone, style: k.text(k.t.bodySmall, k.c.textSecondary)),
              for (final h in hist)
                Text(us.recovered(us.troubleWhat(h.trouble, hub: h.trouble.hub == null ? '' : s.msg(h.trouble.hub!)), h.at),
                    style: k.text(k.t.bodySmall, k.c.textSecondary)),
            ]),
          ),
        );
      },
    );
  }
}
