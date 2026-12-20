// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.56.5 (F23, our card of 2026-11-18): each layout keeps its own confidence monitor this session (Rehearsal
/// starts with it on; Show and the others off unless it was turned on there; before, the monitor stayed on from
/// Rehearsal into Show), and the Inclusia panel's introduction folds to one line (More...) when the panel is short
/// because another panel needs the room. EN + EL.
library;

import 'dart:async';

import 'package:ecoframes_show_player/src/features/kit/inclusia_panel.dart';
import 'package:ecoframes_show_player/src/features/monitor/monitor_controller.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:ecoframes_show_player/src/workspace/workspace_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

Future<void> _altDigit(WidgetTester t, LogicalKeyboardKey digit) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  await t.sendKeyEvent(digit);
  await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  await t.pumpAndSettle();
}

void main() {
  test('a layout wants the monitor as it was left there, else on in Rehearsal only', () {
    expect(monitorWantedIn({}, NamedLayout.show), isFalse);
    expect(monitorWantedIn({}, NamedLayout.rehearsal), isTrue);
    expect(monitorWantedIn({}, NamedLayout.setup), isFalse);
    expect(monitorWantedIn({NamedLayout.show: true}, NamedLayout.show), isTrue);
    expect(monitorWantedIn({NamedLayout.rehearsal: false}, NamedLayout.rehearsal), isFalse);
  });

  testWidgets('Rehearsal turns it on, Show turns it off again, each layout as it was left', (t) async {
    final views = StreamController<MonitorView>();
    addTearDown(views.close);
    final monitor = MonitorController(MonitorView.off, views.stream);
    final h = await pumpScreen(t, idleState(), monitor: monitor, size: const Size(1920, 1080));
    // the fake commands record M; the monitor follows as the real one would
    Future<void> follow(bool on) async {
      views.add(MonitorView(on: on));
      await t.pumpAndSettle();
    }

    expect(h.workspace.state.active, NamedLayout.show);
    await _altDigit(t, LogicalKeyboardKey.digit2); // Rehearsal: on
    expect(h.commands.performed, [PlayerAction.monitor]);
    await follow(true);
    await _altDigit(t, LogicalKeyboardKey.digit1); // Show: off (it was off there)
    expect(h.commands.performed, [PlayerAction.monitor, PlayerAction.monitor]);
    await follow(false);
    await _altDigit(t, LogicalKeyboardKey.digit2); // Rehearsal again: on, as it was left
    expect(h.commands.performed, hasLength(3));
    await follow(true);
    await _altDigit(t, LogicalKeyboardKey.digit3); // Setup: off
    expect(h.commands.performed, hasLength(4));
    await follow(false);
    // M in Setup turns it on there; Show keeps its own (off), Setup gives it back
    await t.sendKeyEvent(LogicalKeyboardKey.keyM);
    await t.pumpAndSettle();
    expect(h.commands.performed, hasLength(5));
    await follow(true);
    await _altDigit(t, LogicalKeyboardKey.digit1);
    expect(h.commands.performed, hasLength(6), reason: 'Show: off');
    await follow(false);
    await _altDigit(t, LogicalKeyboardKey.digit3);
    expect(h.commands.performed, hasLength(7), reason: 'Setup: on, as it was left');
    expect(h.commands.performed.toSet(), {PlayerAction.monitor});
  });

  for (final el in [false, true]) {
    testWidgets('the Inclusia panel short: the introduction in one line, More opens it${el ? ' (Greek)' : ''}', (t) async {
      await pumpScreen(t, idleState(), kit: KitView.notConfigured, size: const Size(1920, 1080), language: el ? LanguageChoice.el : LanguageChoice.en);
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pumpAndSettle();
      final ctx = t.element(find.byType(Scaffold).first);
      showDialog<void>(context: ctx, builder: (_) => const Dialog(child: SizedBox(width: 640, height: inclusiaIntroFullH - 100, child: InclusiaPanel())));
      await t.pumpAndSettle();
      final dialog = find.byType(Dialog);
      final folded = find.descendant(of: dialog, matching: find.byKey(const Key('inclusia-card-folded')));
      expect(folded, findsOneWidget);
      expect(find.descendant(of: dialog, matching: find.byKey(const Key('inclusia-card'))), findsNothing);
      expect(t.getSize(folded).height, lessThan(48), reason: 'one line');
      expect(find.descendant(of: folded, matching: find.text(el ? 'Περισσότερα…' : 'More…')), findsOneWidget);
      await t.tap(find.descendant(of: dialog, matching: find.byKey(const Key('inclusia-card-more'))));
      await t.pumpAndSettle();
      expect(find.descendant(of: dialog, matching: find.byKey(const Key('inclusia-card'))), findsOneWidget);
      expect(folded, findsNothing);
    });
  }

  testWidgets('a tall Inclusia panel keeps the whole introduction', (t) async {
    await pumpScreen(t, idleState(), kit: KitView.notConfigured, size: const Size(1920, 1080));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pumpAndSettle();
    final ctx = t.element(find.byType(Scaffold).first);
    showDialog<void>(context: ctx, builder: (_) => const Dialog(child: SizedBox(width: 640, height: inclusiaIntroFullH + 200, child: InclusiaPanel())));
    await t.pumpAndSettle();
    expect(find.descendant(of: find.byType(Dialog), matching: find.byKey(const Key('inclusia-card'))), findsOneWidget);
    expect(find.descendant(of: find.byType(Dialog), matching: find.byKey(const Key('inclusia-card-folded'))), findsNothing);
  });
}
