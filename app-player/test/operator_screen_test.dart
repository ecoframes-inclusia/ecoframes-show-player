// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:ecoframes_show_player/src/workspace/workspace.dart' show LanguageChoice, UserLevel;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

String _text(WidgetTester t, String key) => (t.widget(find.byKey(Key(key))) as Text).data ?? '';

void main() {
  testWidgets('idle: the playlist, the projector state, the kit, the safety bar', (t) async {
    await pumpScreen(t, idleState());
    expect(find.text('EcoFrames 2026, day 1, main hall'), findsOneWidget);
    expect(find.text('The River Remembers'), findsOneWidget);
    expect(find.text('21:00'), findsOneWidget);
    expect(_text(t, 'projector-state'), 'HOLDING PICTURE');
    expect(_text(t, 'timecode'), '--:--:--:--');
    expect(_text(t, 'lock'), 'Projector free', reason: '0.47.0 (item 22): plain words');
    expect(_text(t, 'clock'), '21:47:03');
    expect(find.text('ON AIR'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('kit-row-1')), matching: find.text('Greek')), findsOneWidget, reason: 'Cinema EL, ell: the language in the UI language (item 16)');
    expect(find.textContaining('37 listening'), findsOneWidget);
    // 0.47.0 (P13): the Operator reads plain words; the lead's arithmetic and mpv's words are the Technician's
    expect(find.textContaining('lead 440 ms'), findsNothing);
    expect(find.byKey(const Key('engine-line')), findsNothing, reason: 'item 22: the Operator sees only a problem');
    expect((t.widget(find.byKey(const Key('outputs'))) as Text).textSpan!.toPlainText(), contains('Picture'));
    expect(find.descendant(of: find.byKey(const Key('level-label')), matching: find.text('Operator')), findsOneWidget);
  });

  testWidgets('idle at the Technician level: the lead line and the engine in mpv words', (t) async {
    await pumpScreen(t, idleState(), level: UserLevel.technician);
    expect(find.textContaining('lead 440 ms = T 500 (show file) - projector 60'), findsOneWidget);
    expect(find.textContaining('Engine: mpv v0.40.0 ready'), findsOneWidget);
  });

  testWidgets('playing: timecode, remaining time, next item, output locked', (t) async {
    await pumpScreen(t, playingState());
    expect(_text(t, 'projector-state'), 'FILM PLAYING');
    expect(_text(t, 'timecode'), '01:12:44:17');
    expect(_text(t, 'remaining'), 'remaining 0:23:15');
    expect(find.text('next: Short 1: Salt'), findsOneWidget);
    expect(_text(t, 'lock'), 'Projector kept for the show');
    expect(find.byKey(const Key('film-ends')), findsOneWidget, reason: 'film ends HH:MM by the clock');
    expect(find.text('Pause'), findsOneWidget);
    expect(find.text('playing'), findsOneWidget);
  });

  testWidgets('Space plays at once when nothing plays', (t) async {
    final h = await pumpScreen(t, idleState());
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pump();
    expect(h.commands.performed, [PlayerAction.playPause]);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('interrupting a running film asks first; 0.56.4 (D3, F27): Keep playing is the default (Enter, Space, Esc), '
      'stopping is a click', (t) async {
    final h = await pumpScreen(t, playingState());
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.period);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pump();
    expect(find.text('Stop the film and go to black?'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(find.byType(AlertDialog), findsNothing);
    expect(h.commands.performed, isEmpty);

    await t.sendKeyEvent(LogicalKeyboardKey.keyH);
    await t.pump();
    expect(find.text('Stop the film and show the holding picture?'), findsOneWidget);
    // other keys do nothing inside the dialog; Enter keeps the film playing (a second Enter never stops it)
    await t.sendKeyEvent(LogicalKeyboardKey.keyN);
    await t.pump();
    expect(h.commands.performed, isEmpty);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(h.commands.performed, isEmpty, reason: 'Enter = Keep playing');
    // Space too
    await t.sendKeyEvent(LogicalKeyboardKey.keyH);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(h.commands.performed, isEmpty, reason: 'Space = Keep playing');
    // the stop is a click on its button
    await t.sendKeyEvent(LogicalKeyboardKey.keyH);
    await t.pump();
    await t.tap(find.byKey(const Key('confirm-yes')));
    await t.pumpAndSettle();
    expect(h.commands.performed, [PlayerAction.holding]);
    expect(find.byType(AlertDialog), findsNothing);
  });

  for (final el in [false, true]) {
    testWidgets('0.56.4 (D3, F27): another item selected and Enter during a film: the question keeps the film by default'
        '${el ? ' (Greek)' : ''}', (t) async {
      final h = await pumpScreen(t, playingState(), language: el ? LanguageChoice.el : LanguageChoice.en);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      expect(find.byType(AlertDialog), findsOneWidget);
      final no = t.widget<FilledButton>(find.byKey(const Key('confirm-no')));
      expect(no.autofocus, isTrue, reason: 'Keep playing is the default, filled and focused');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(h.commands.performed, isEmpty, reason: 'a second Enter never stops the film');
      expect(find.byType(AlertDialog), findsNothing);
    });
  }

  testWidgets('Pause asks during a film (0.49.0, item 29: Enter = yes, Esc = no); what ends the film asks, saying what will happen',
      (t) async {
    final h = await pumpScreen(t, playingState());
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pump();
    expect(find.text('Pause the film?'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(h.commands.performed, isEmpty, reason: 'Esc = no');
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(h.commands.performed, [PlayerAction.playPause]);
    await t.tap(find.text('Next'));
    await t.pump();
    expect(find.text('Stop the film and cue the next item?'), findsOneWidget);
    expect(find.textContaining('The River Remembers stops at 1:12:44.'), findsOneWidget);
    // the buttons say what they do
    await t.tap(find.text('Cue the next item'));
    await t.pump();
    expect(h.commands.performed, [PlayerAction.playPause, PlayerAction.next]);
  });

  testWidgets('BLACKOUT never asks, also with a dialog open (0.49.0, item 29: B twice)', (t) async {
    final h = await pumpScreen(t, playingState());
    await pressB(t);
    expect(find.byType(AlertDialog), findsNothing);
    expect(h.commands.performed, [PlayerAction.blackout]);
    await t.sendKeyEvent(LogicalKeyboardKey.keyH);
    await t.pump();
    expect(find.byType(AlertDialog), findsOneWidget);
    await pressB(t, shift: true);
    expect(h.commands.performed, [PlayerAction.blackout, PlayerAction.blackoutSilent]);
    // The mouse reaches the BLACKOUT key once the dialog is closed (its barrier is modal).
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    await t.tap(find.byKey(const Key('blackout')));
    await t.tap(find.byKey(const Key('blackout')));
    await t.pump();
    expect(h.commands.performed.last, PlayerAction.blackout);
  });

  testWidgets('blackout shows everywhere', (t) async {
    final h = await pumpScreen(t, playingState());
    await h.push(t, playingState(blackout: true));
    expect(_text(t, 'projector-state'), 'BLACKOUT (sound on)');
    expect(find.textContaining('BLACKOUT ON', findRichText: true), findsOneWidget);
  });

  testWidgets('F1 lists every key; Esc closes it', (t) async {
    await pumpScreen(t, idleState());
    await t.sendKeyEvent(LogicalKeyboardKey.f1);
    await t.pump();
    expect(find.text('Keys'), findsOneWidget);
    for (final k in ['Space', 'B', 'Shift+B', 'Ctrl+.', 'H', 'N', 'Up', 'Down', 'Enter', 'Ctrl+K', 'K', 'J', 'L', 'Q', 'T', 'Alt+X',
      'Shift+I', 'Shift+F11', 'Ctrl+O', 'F1', 'Ctrl+Q']) {
      expect(find.descendant(of: find.byType(AlertDialog), matching: find.text(k)), findsOneWidget, reason: k);
    }
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(find.text('Keys'), findsNothing);
  });

  testWidgets('Up, Down and Enter work the playlist; a double click opens the film in the source viewer (P11b), never cues', (t) async {
    final h = await pumpScreen(t, idleState());
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    expect(h.commands.selected, [2, 0]);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(h.commands.performed, [PlayerAction.cueSelected]);
    await t.tap(find.text('Short 2: Olive Trees'));
    await t.pump(const Duration(milliseconds: 50));
    await t.tap(find.text('Short 2: Olive Trees'));
    await t.pump(const Duration(milliseconds: 400));
    expect(h.commands.cued, isEmpty);
    expect(h.sourceEngine.calls, ['open s2 s2.mkv']);
  });

  testWidgets('a refusal is shown under the transport', (t) async {
    final h = await pumpScreen(t, idleState());
    h.commands.refuse = 'There is no next item.';
    await t.sendKeyEvent(LogicalKeyboardKey.keyN);
    await t.pump();
    expect(_text(t, 'message'), 'There is no next item.');
  });

  testWidgets('another show cannot be opened while the output is locked', (t) async {
    final h = await pumpScreen(t, playingState(paused: true));
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyO);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pump();
    expect(h.commands.performed, isEmpty);
    expect(_text(t, 'message'), startsWith('Stop the film first'));
  });

  testWidgets('kit offline: loud, with the reason and the time; last values stay', (t) async {
    final h = await pumpScreen(t, idleState());
    h.kitViews.add(kitOffline());
    await t.pump();
    // 0.40.0 (P12g): a timeout is a slow (perhaps busy) hub, not a lost one
    expect(find.text('INCLUSIA SLOW TO ANSWER'), findsOneWidget);
    expect(_text(t, 'kit-offline'), 'since 21:46:40: no answer within 1.5 s (its status may be busy)');
    // 0.47.0 (P13): the last view stays, greyed, row by row
    expect(find.descendant(of: find.byKey(const Key('kit-row-0')), matching: find.text('English')), findsOneWidget);
  });

  testWidgets('Ctrl+K opens the kit web page (the backup); alarms can be cleared', (t) async {
    final h = await pumpScreen(t, idleState());
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyK);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pump();
    expect(h.commands.performed, [PlayerAction.openKit]);
    await h.push(
        t,
        PlayerState(
          engine: readyEngine,
          show: demoShow,
          lead: computeLead(demoShow.sync),
          alarms: const [Msg('mpv.ended', 'ENGINE STOPPED: mpv ended (pid 1234)', {'pid': 1234})],
        ));
    expect(find.text('ENGINE STOPPED: mpv ended (pid 1234)'), findsOneWidget);
    await t.tap(find.text('Clear'));
    expect(h.commands.cleared, 1);
  });

  testWidgets('no show file: the hint', (t) async {
    await pumpScreen(t, PlayerState(engine: readyEngine, show: const Show(), lead: computeLead(const SyncConfig())),
        kit: KitView.notConfigured);
    expect(find.text('No show file open'), findsOneWidget);
    expect(find.text('Ctrl+O opens a show file.'), findsOneWidget);
    // 0.49.0 (item 32): the presentation card instead of a complaint
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pump();
    expect(find.byKey(const Key('inclusia-card')), findsOneWidget);
  });
}
