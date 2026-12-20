// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.56.4 (D5, F28, our card of 2026-11-18): Inspector > Start and end offers all three ways at the Operator level
/// (it offered "At a time, with GO" only at the Technician level): "By hand (GO)", "At a time, waits for GO" (armed on
/// time, a person starts it: the safest for a festival day), "By itself at a time", in that order. EN + EL.
library;

import 'package:ecoframes_show_player/src/l10n/day_strings.dart';
import 'package:ecoframes_show_player/src/l10n/day_strings_el.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  for (final el in [false, true]) {
    testWidgets('the Operator: the three ways, the timed GO before "by itself"${el ? ' (Greek)' : ''}', (t) async {
      await pumpScreen(t, idleState(),
          editor: FakeEditor(demoShow),
          size: const Size(1920, 1080),
          layout: NamedLayout.setup,
          level: UserLevel.operator,
          language: el ? LanguageChoice.el : LanguageChoice.en);
      // Start and end
      await t.tap(find.byKey(const Key('edit-tab-playback')).first);
      await t.pumpAndSettle();
      final dy = el ? const DayTextEl() : const DayText();
      final menu = find.byKey(const Key('edit-start-mode'));
      expect(menu, findsOneWidget);
      final labels = [dy.byHand, dy.goAtTime, dy.byItself];
      // the choices as the panel shows them (a menu in a short panel, buttons in a tall one)
      await t.ensureVisible(menu);
      await t.tap(menu);
      await t.pumpAndSettle();
      final xs = [for (final l in labels) t.getTopLeft(find.text(l).last)];
      expect(xs, hasLength(3), reason: 'all three at the Operator level');
      expect(xs[0].dy < xs[1].dy || xs[0].dx < xs[1].dx, isTrue, reason: 'By hand first');
      expect(xs[1].dy < xs[2].dy || xs[1].dx < xs[2].dx, isTrue, reason: 'then At a time, waits for GO, then By itself');
      expect(dy.goAtTime, el ? 'Σε μια ώρα, περιμένει το GO' : 'At a time, waits for GO');
    });
  }
}
