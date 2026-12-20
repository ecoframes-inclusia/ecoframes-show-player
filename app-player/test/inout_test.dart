// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

String _text(WidgetTester t, String key) => t.widget<Text>(find.byKey(Key(key))).data!;

void main() {
  testWidgets('the in and out points as timecode; not set: the film\'s start and end', (t) async {
    final h = await pumpScreen(t, withPoints());
    expect(_text(t, 'in-point'), '00:00:05:00');
    expect(_text(t, 'out-point'), '01:35:00:00');
    expect(find.byKey(const Key('out-pending')), findsNothing);
    await h.push(t, playingState());
    expect(_text(t, 'in-point'), "the film's start");
    expect(_text(t, 'out-point'), "the film's end");
    await h.push(t, idleState());
    expect(find.byKey(const Key('in-out')), findsNothing);
  });

  testWidgets('an out point mpv does not play to yet says when it will', (t) async {
    await pumpScreen(t, withPoints(outActive: null));
    expect(_text(t, 'out-pending'), 'applies at the next load, or after a jump (1, 2, 3)');
  });

  testWidgets('keys: I, O, Alt+I, Alt+O never ask (P11b: Alt clears, as in Resolve); 1, 2, 3 ask while the film plays', (t) async {
    final h = await pumpScreen(t, withPoints());
    await t.sendKeyEvent(LogicalKeyboardKey.keyI);
    await t.sendKeyEvent(LogicalKeyboardKey.keyO);
    await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyI);
    await t.sendKeyEvent(LogicalKeyboardKey.keyO);
    await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await t.pump();
    expect(h.commands.performed, [PlayerAction.setIn, PlayerAction.setOut, PlayerAction.clearIn, PlayerAction.clearOut]);
    await t.sendKeyEvent(LogicalKeyboardKey.digit1);
    await t.pumpAndSettle();
    expect(find.text('Move the film that is playing?'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(h.commands.performed.last, PlayerAction.jumpOut10);
    // Paused: the jumps go at once (numpad too).
    await h.push(t, withPoints(paused: true));
    await t.sendKeyEvent(LogicalKeyboardKey.numpad2);
    await t.sendKeyEvent(LogicalKeyboardKey.digit3);
    await t.pump();
    expect(h.commands.performed.sublist(h.commands.performed.length - 2), [PlayerAction.jumpOut20, PlayerAction.jumpOut30]);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('Ctrl+O still opens a show (O alone sets the out point)', (t) async {
    final h = await pumpScreen(t, idleState());
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyO);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pump();
    expect(h.commands.performed, [PlayerAction.openShow]);
  });
}
