// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The power plan in the pre-show checks (0.12.0, bench round 4; the design notes of the player "Pre-show
/// checks"): a warning unless High performance (or Ultimate Performance) is active, a Switch button
/// that makes the change at the operator's click and runs the checks again, never while a film is
/// loaded; in English and Greek.
library;

import 'package:ecoframes_show_player/src/features/checks/checks_controller.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

final _balanced = CheckResult.of(
  id: 'power_plan',
  section: CheckSection.laptop,
  title: const Msg('check.power_plan.title', 'Power plan: High performance'),
  status: CheckStatus.warn,
  detail: const Msg('check.power_plan.other', 'Balanced is active: ...', {'plan': 'Balanced', 'guid': PowerPlanIds.balanced}),
  fix: const Msg('check.power_plan.fix', 'Click "Switch" on this line ...'),
  fixAction: powerPlanAction(PowerPlanIds.highPerformance),
);

final _high = CheckResult.of(
  id: 'power_plan',
  section: CheckSection.laptop,
  title: const Msg('check.power_plan.title', 'Power plan: High performance'),
  status: CheckStatus.pass,
  detail: const Msg('check.power_plan.ok', 'High performance is active', {'plan': 'High performance', 'guid': PowerPlanIds.highPerformance}),
);

Future<void> _openSheet(WidgetTester t) async {
  await t.sendKeyEvent(LogicalKeyboardKey.keyC);
  await t.pumpAndSettle();
}

void main() {
  for (final (lang, button, detail) in [
    (LanguageChoice.en, 'Switch to High performance', 'Balanced is active: ...'),
    (LanguageChoice.el, 'Αλλαγή σε Υψηλές επιδόσεις', 'ενεργό: Ισορροπημένο. Με το Ισορροπημένο τα Windows'),
  ]) {
    testWidgets('${lang.name}: Balanced warns with the Switch button; a click switches and runs the checks again', (t) async {
      final fixed = <String?>[];
      var runs = 0;
      final c = ChecksController(
        results: [_balanced],
        runner: (_) async {
          runs++;
          return [_high];
        },
        fixer: (r) async {
          fixed.add(r.fixAction);
          return null;
        },
      );
      await pumpScreen(t, idleState(), checks: c, language: lang);
      await _openSheet(t);
      // (the check's own detail; 0.47.0's verdict line above repeats it after "1 left before the doors")
      expect(find.byWidgetPredicate((w) => w is Text && '${w.data}'.startsWith(detail)), findsOneWidget);
      expect(find.text(button), findsOneWidget);
      await t.tap(find.byKey(const Key('check-fix-power_plan')));
      await t.pumpAndSettle();
      expect(fixed, ['power_plan:${PowerPlanIds.highPerformance}']);
      expect(runs, 1, reason: 'the checks run again: a plan has its own sleep and screen settings');
      expect(c.results.single.status, CheckStatus.pass);
      expect(find.byKey(const Key('check-fix-power_plan')), findsNothing);
    });
  }

  testWidgets('a refused switch shows powercfg\'s words; the checks do not run again', (t) async {
    var runs = 0;
    final c = ChecksController(
      results: [_balanced],
      runner: (_) async {
        runs++;
        return [_balanced];
      },
      fixer: (r) async => 'powercfg /setactive ${PowerPlanIds.highPerformance}: exit 1: set by the administrator',
    );
    await pumpScreen(t, idleState(), checks: c);
    await _openSheet(t);
    await t.tap(find.byKey(const Key('check-fix-power_plan')));
    await t.pumpAndSettle();
    expect(find.textContaining('The switch did not work: powercfg /setactive'), findsOneWidget);
    expect(runs, 0);
  });

  testWidgets('not while a film is loaded: the button is greyed and says why', (t) async {
    final c = ChecksController(results: [_balanced], fixer: (r) async => fail('not while a film is loaded'));
    await pumpScreen(t, playingState(), checks: c);
    await _openSheet(t);
    expect(find.text('Not while a film is loaded: switch after it.'), findsOneWidget);
    final b = find.descendant(of: find.byKey(const Key('check-fix-power_plan')), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton || w is InkWell));
    await t.tap(find.byKey(const Key('check-fix-power_plan')), warnIfMissed: false);
    await t.pumpAndSettle();
    expect(b, findsWidgets);
  });

  testWidgets('without a fixer (or another check) no button', (t) async {
    await pumpScreen(t, idleState(), checks: ChecksController(results: [_balanced]));
    await _openSheet(t);
    expect(find.byKey(const Key('check-fix-power_plan')), findsNothing);
    expect(find.textContaining('Fix: Click'), findsOneWidget, reason: 'the way by hand stays');
  });
}
