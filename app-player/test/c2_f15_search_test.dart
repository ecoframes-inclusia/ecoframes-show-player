// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.56.5 (F15, our card of 2026-11-18): the Settings search looks through every group whatever the level; at the
/// Operator level a find in a Technician group comes after the others, says where it is ("(Audio, Technician level)")
/// and opens that group on a click, and Switch to Technician is offered; the placeholder's examples find something at
/// the Operator level. EN + EL.
library;

import 'package:ecoframes_show_player/src/l10n/part_c_strings.dart';
import 'package:ecoframes_show_player/src/l10n/part_c_strings_el.dart';
import 'package:ecoframes_show_player/src/ui/buttons.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

Future<void> _open(WidgetTester t) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await t.sendKeyEvent(LogicalKeyboardKey.comma);
  await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await t.pumpAndSettle();
  expect(find.byKey(const Key('settings-window')), findsOneWidget);
}

List<String> _finds(WidgetTester t) => [
      for (final b in t.widgetList<SkinButton>(find.descendant(of: find.byKey(const Key('settings-found')), matching: find.byType(SkinButton))))
        b.label,
    ];

void main() {
  testWidgets('the Operator: a Technician find says where it is, opens its group; Switch to Technician', (t) async {
    await pumpScreen(t, idleState(), editor: FakeEditor(demoShow), size: const Size(1920, 1080));
    await _open(t);
    await t.enterText(find.byKey(const Key('settings-search')), 'pjlink');
    await t.pumpAndSettle();
    expect(_finds(t), ['PROJECTOR CONTROL (PJLink) (Picture and projector, Technician level)', 'Switch to Technician'], reason: 'before: nothing, and a note');
    await t.tap(find.byKey(const Key('settings-found-projector-0')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('settings-pane-projector')), findsOneWidget, reason: 'opened as a link opens it');
    expect(find.byKey(const Key('settings-group-audio')), findsNothing, reason: 'still the Operator level');
    await t.tap(find.byKey(const Key('settings-switch-technician')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('settings-switch-technician')), findsNothing);
    expect(_finds(t), ['PROJECTOR CONTROL (PJLink) (Picture and projector)']);
    // the search cleared: the Technician groups listed
    await t.enterText(find.byKey(const Key('settings-search')), '');
    await t.pumpAndSettle();
    expect(find.byKey(const Key('settings-group-audio')), findsOneWidget, reason: 'the Technician level');
  });

  for (final el in [false, true]) {
    testWidgets("the placeholder's examples find something at the Operator level${el ? ' (Greek)' : ''}", (t) async {
      await pumpScreen(t, idleState(), editor: FakeEditor(demoShow), size: const Size(1920, 1080), language: el ? LanguageChoice.el : LanguageChoice.en);
      await _open(t);
      final hint = (el ? const PartCTextEl() : const PartCText()).settingsSearchHint;
      final examples = RegExp(r'\((.*)\.\.\.\)').firstMatch(hint)![1]!.split(', ');
      expect(examples, hasLength(3));
      for (final w in examples) {
        await t.enterText(find.byKey(const Key('settings-search')), w);
        await t.pumpAndSettle();
        final finds = _finds(t);
        expect(finds, isNotEmpty, reason: w);
        expect(finds.first, isNot(contains(el ? 'Τεχνικός' : 'Technician')), reason: '$w: an Operator group first');
      }
    });
  }

  testWidgets('a Technician sees the same finds without the level words, operator and technician groups in order', (t) async {
    await pumpScreen(t, idleState(), level: UserLevel.technician, editor: FakeEditor(demoShow), size: const Size(1920, 1080));
    await _open(t);
    await t.enterText(find.byKey(const Key('settings-search')), 'pjlink');
    await t.pumpAndSettle();
    expect(_finds(t), ['PROJECTOR CONTROL (PJLink) (Picture and projector)']);
  });
}
