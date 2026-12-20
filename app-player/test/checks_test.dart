// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:async';

import 'package:ecoframes_show_player/src/features/checks/checks_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

String _text(WidgetTester t, Finder f) => (t.widget(f) as Text).data ?? '';

void main() {
  testWidgets('the header sums the checks up; C opens the sheet by section with the fixes', (t) async {
    await pumpScreen(t, idleState(), checks: ChecksController(results: sampleChecks));
    // 0.47.0 (P13, spec item 14d): one answer with the Inclusia panel's verdict: what is left before the doors
    expect(_text(t, find.descendant(of: find.byKey(const Key('checks-summary')), matching: find.byType(Text))),
        '4 to fix');
    expect(t.widget<Semantics>(find.byKey(const Key('kit-verdict'))).properties.label, startsWith('4 left before the doors: '));
    await t.sendKeyEvent(LogicalKeyboardKey.keyC);
    await t.pumpAndSettle();
    expect(find.text('Pre-show checks'), findsOneWidget);
    // 0.56.5 (F17): what needs me first, FAIL then WARN, whatever their section; the passes folded
    expect(find.text('NEEDS ME (4)'), findsOneWidget);
    double y(String id) => t.getTopLeft(find.byKey(Key('check-$id'))).dy;
    expect(y('display_off') < y('subs:main') && y('subs:main') < y('notifications') && y('notifications') < y('refresh'), isTrue,
        reason: 'FAIL (the laptop, the films), then WARN (the laptop, the projector)');
    expect(find.text('THE LAPTOP'), findsNothing, reason: 'its passes are folded');
    expect(find.byKey(const Key('check-sleep')), findsNothing);
    expect(find.text('FAIL'), findsWidgets);
    expect(find.textContaining('Fix: Settings > System > Power & sleep'), findsOneWidget);
    expect(find.textContaining('no Windows setting changes without your click'), findsOneWidget, reason: 'it says the checks only read');
    expect(find.textContaining('river.el.srt: not UTF-8'), findsOneWidget);
    final passes = find.byKey(const Key('checks-passes'));
    await t.scrollUntilVisible(passes, 200, scrollable: find.byType(Scrollable).last);
    expect(find.descendant(of: passes, matching: find.text('8 passed: show')), findsOneWidget);
    await t.tap(passes);
    await t.pumpAndSettle();
    expect(find.descendant(of: passes, matching: find.text('8 passed: hide')), findsOneWidget);
    await t.scrollUntilVisible(find.byKey(const Key('check-sleep')), 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('THE LAPTOP'), findsOneWidget);
    await t.scrollUntilVisible(find.byKey(const Key('check-film:main')), 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('THE FILMS'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('Pre-show checks'), findsNothing);
  });

  testWidgets('Enter in the sheet runs them again, with the progress; BLACKOUT still works', (t) async {
    final gate = Completer<List<CheckResult>>();
    String? said;
    final c = ChecksController(
      results: sampleChecks,
      runner: (progress) {
        progress(const Msg('check.progress.film', 'film 1 of 2: Opening', {'n': 1, 'count': 2, 'title': 'Opening'}));
        said = 'asked';
        return gate.future;
      },
    );
    final h = await pumpScreen(t, idleState(), checks: c);
    await t.sendKeyEvent(LogicalKeyboardKey.keyC);
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(said, 'asked');
    expect(_text(t, find.byKey(const Key('checks-headline'))), 'Checking: film 1 of 2: Opening ...');
    await pressB(t);
    await t.pump();
    expect(h.commands.performed, [PlayerAction.blackout]);
    gate.complete(sampleChecks.where((r) => r.status == CheckStatus.pass).toList());
    await t.pumpAndSettle();
    expect(_text(t, find.byKey(const Key('checks-headline'))), startsWith('0 to fix, 0 to look at, 8 passed'));
  });

  testWidgets('before the first run: "not run yet"', (t) async {
    await pumpScreen(t, idleState());
    expect(find.text('Checks: not run yet'), findsOneWidget);
  });
}
