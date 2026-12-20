// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// 0.57.3 (Q1, a request of 2026-11-23): a Fix button on every check the player can fix itself, with what it
// will do in plain words, and "Fix the safe ones" for all of them (never while a film is loaded); EN + EL.
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:ecoframes_show_player/src/features/checks/checks_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

CheckResult _r(String id, String title, CheckStatus st, String detail) => CheckResult.of(
      id: id,
      section: id == 'refresh' ? CheckSection.projector : CheckSection.laptop,
      title: Msg('check.text', title),
      status: st,
      detail: Msg('check.text', detail),
      fix: const Msg('check.text', 'by hand in Settings'),
    );

List<CheckResult> _warnings() => withFixActions([
      _r('sleep', 'Sleep and hibernate: never', CheckStatus.fail, 'the laptop sleeps after 30 min on mains'),
      _r('refresh', "The projector's refresh rate suits the films", CheckStatus.warn, 'display 2 runs at 60 Hz'),
      _r('clock', 'The laptop clock is right', CheckStatus.warn, '1.5 s off'),
    ], prep: true, projectorFind: true);

Future<void> _openSheet(WidgetTester t) async {
  await t.sendKeyEvent(LogicalKeyboardKey.keyC);
  await t.pumpAndSettle();
}

void main() {
  for (final (lang, fixWord, rateWord, will, safe) in [
    (LanguageChoice.en, 'Fix', 'Switch the rate', 'The button sets sleep to never and sets hibernate to never', 'Fix the safe ones'),
    (LanguageChoice.el, 'Διόρθωση', 'Αλλαγή συχνότητας', 'Το κουμπί ορίζει την αναστολή σε «ποτέ» και ορίζει την αδρανοποίηση', 'Διόρθωση των ασφαλών'),
  ]) {
    testWidgets('${lang.name}: each fixable warning has its button and says what it does; the clock has none', (t) async {
      final fixed = <String?>[];
      final c = ChecksController(results: _warnings(), runner: (_) async => const [], fixer: (r) async {
        fixed.add(r.fixAction);
        return null;
      });
      await pumpScreen(t, idleState(), checks: c, language: lang);
      await _openSheet(t);
      expect(find.descendant(of: find.byKey(const Key('check-fix-sleep')), matching: find.text(fixWord)), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('check-fix-refresh')), matching: find.text(rateWord)), findsOneWidget);
      expect(find.byKey(const Key('check-fix-clock')), findsNothing, reason: 'the player never sets the clock');
      expect(find.textContaining(will), findsOneWidget);
      await t.tap(find.byKey(const Key('check-fix-sleep')));
      await t.pumpAndSettle();
      expect(fixed, ['prep:sleep,hibernate']);
      expect(find.text(safe), findsNothing, reason: 'the checks ran again and found nothing more to fix');
    });
  }

  testWidgets('Fix the safe ones: every fix one after the other, then the checks once; not while a film is loaded', (t) async {
    final fixed = <String?>[];
    var runs = 0;
    final c = ChecksController(
        results: _warnings(),
        runner: (_) async {
          runs++;
          return const [];
        },
        fixer: (r) async {
          fixed.add(r.fixAction);
          return r.id == 'refresh' ? 'Windows refused 50 Hz (code -2)' : null;
        });
    expect(c.fixable.map((r) => r.id), ['sleep', 'refresh']);
    await pumpScreen(t, idleState(), checks: c);
    await _openSheet(t);
    await t.tap(find.byKey(const Key('checks-sheet-fix-safe')));
    await t.pumpAndSettle();
    expect(fixed, ['prep:sleep,hibernate', 'prep:refresh']);
    expect(runs, 1);
    expect(c.fixProblem, 'Windows refused 50 Hz (code -2)', reason: 'the first problem is kept');
  });

  testWidgets('with a film loaded Fix the safe ones is greyed', (t) async {
    final c = ChecksController(results: _warnings(), fixer: (r) async => fail('not while a film is loaded'));
    await pumpScreen(t, playingState(), checks: c);
    await _openSheet(t);
    await t.tap(find.byKey(const Key('checks-sheet-fix-safe')), warnIfMissed: false);
    await t.pumpAndSettle();
    expect(c.fixing, isFalse);
  });
}
