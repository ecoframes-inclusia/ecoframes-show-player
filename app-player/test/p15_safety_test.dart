// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, our item 29, after the screening test of 2026-10-28): during a film Pause asks first (Enter = yes,
/// Esc = no) from the key and K; 0.56.3 (F11, our card of 2026-11-18): a click on a Pause button (the bottom bar,
/// PROGRAM's transport) pauses at once; resuming does not ask; cueing another item
/// with PLAY NOW asks in show mode or not. BLACKOUT acts on a 0.5 s hold (B or the button, a fill shows the progress) or
/// on a double press within 0.4 s; a single short press does nothing; the remote stays immediate (it never passes the
/// gate).
library;

import 'package:ecoframes_show_player/src/features/playlist/item_actions.dart';
import 'package:ecoframes_show_player/src/features/safety/blackout_gate.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

void main() {
  setUp(() {
    blackoutGate.reset();
    playNowClock = DateTime.now;
  });

  group('Pause asks during a film, from every path', () {
    Future<void> yesNo(WidgetTester t, Harness h, Future<void> Function() press) async {
      await press();
      await t.pumpAndSettle();
      expect(find.text('Pause the film?'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(h.commands.performed, isEmpty, reason: 'Esc = no');
      await press();
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(h.commands.performed, [PlayerAction.playPause], reason: 'Enter = yes');
    }

    testWidgets('Space', (t) async {
      final h = await pumpScreen(t, playingState(), size: const Size(1920, 1080));
      await yesNo(t, h, () => t.sendKeyEvent(LogicalKeyboardKey.space));
    });

    // 0.56.3 (F11, our card of 2026-11-18): a click on Pause pauses at once; the keys (Space, K) still ask
    testWidgets("the bottom bar's Pause button: a click pauses at once (0.56.3, F11)", (t) async {
      final h = await pumpScreen(t, playingState(), size: const Size(1920, 1080));
      await t.tap(find.byKey(const Key('transport-playPause')));
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(h.commands.performed, [PlayerAction.playPause]);
    });

    testWidgets("PROGRAM's Pause button: a click pauses at once (0.56.3, F11)", (t) async {
      final h = await pumpScreen(t, playingState(), size: const Size(1920, 1080), layout: NamedLayout.setup);
      await t.tap(find.byKey(const Key('program-playPause')));
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(h.commands.performed, [PlayerAction.playPause]);
    });

    testWidgets('a paused film plays again without a question', (t) async {
      final h = await pumpScreen(t, playingState(paused: true), size: const Size(1920, 1080));
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(h.commands.performed, [PlayerAction.playPause]);
    });

    testWidgets('the F1 sheet says Pause asks and how B works', (t) async {
      await pumpScreen(t, idleState(), size: const Size(1920, 1080));
      await t.sendKeyEvent(LogicalKeyboardKey.f1);
      await t.pumpAndSettle();
      expect(find.text('hold 0.5 s or press twice'), findsNWidgets(2), reason: 'B and Shift+B');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
    });
  });

  group('BLACKOUT: a hold or a double press', () {
    testWidgets('B pressed once and let go: nothing', (t) async {
      final h = await pumpScreen(t, playingState(), size: const Size(1920, 1080));
      await t.sendKeyEvent(LogicalKeyboardKey.keyB);
      await t.pump(const Duration(milliseconds: 700));
      expect(h.commands.performed, isEmpty);
    });

    testWidgets('B held 0.5 s: BLACKOUT; held again: lifted', (t) async {
      final h = await pumpScreen(t, playingState(), size: const Size(1920, 1080));
      await t.sendKeyDownEvent(LogicalKeyboardKey.keyB);
      await t.pump(const Duration(milliseconds: 300));
      expect(h.commands.performed, isEmpty, reason: 'not yet');
      await t.pump(const Duration(milliseconds: 250));
      expect(h.commands.performed, [PlayerAction.blackout]);
      await t.sendKeyUpEvent(LogicalKeyboardKey.keyB);
      await t.pump(const Duration(milliseconds: 600));
      await t.sendKeyDownEvent(LogicalKeyboardKey.keyB);
      await t.pump(const Duration(milliseconds: 550));
      await t.sendKeyUpEvent(LogicalKeyboardKey.keyB);
      expect(h.commands.performed, [PlayerAction.blackout, PlayerAction.blackout]);
    });

    testWidgets('B twice within 0.4 s: BLACKOUT at once; Shift+B twice: the silent one', (t) async {
      final h = await pumpScreen(t, playingState(), size: const Size(1920, 1080));
      await pressB(t);
      expect(h.commands.performed, [PlayerAction.blackout]);
      await pressB(t, shift: true);
      expect(h.commands.performed, [PlayerAction.blackout, PlayerAction.blackoutSilent]);
    });

    testWidgets('two presses further apart than 0.4 s: nothing', (t) async {
      final gate = BlackoutGate(clock: () => now);
      var acts = 0;
      gate.down(PlayerAction.blackout, isHeld: () => false, act: () => acts++);
      gate.up();
      now = now.add(const Duration(milliseconds: 450));
      gate.down(PlayerAction.blackout, isHeld: () => false, act: () => acts++);
      gate.up();
      expect(acts, 0);
      now = now.add(const Duration(milliseconds: 300));
      gate.down(PlayerAction.blackout, isHeld: () => false, act: () => acts++);
      expect(acts, 1, reason: 'within 0.4 s of the one before');
    });

    testWidgets('the button: a tap does nothing, a hold fills it and acts, two taps act', (t) async {
      final h = await pumpScreen(t, playingState(), size: const Size(1920, 1080));
      final button = find.byKey(const Key('blackout'));
      await t.tap(button);
      await t.pump(const Duration(milliseconds: 700));
      expect(h.commands.performed, isEmpty);
      final g = await t.startGesture(t.getCenter(button));
      await t.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const Key('blackout-hold-fill')), findsOneWidget, reason: 'the fill shows the progress');
      await t.pump(const Duration(milliseconds: 300));
      expect(h.commands.performed, [PlayerAction.blackout]);
      await g.up();
      await t.pump(const Duration(milliseconds: 600));
      await t.tap(button);
      await t.tap(button);
      await t.pump();
      expect(h.commands.performed, [PlayerAction.blackout, PlayerAction.blackout]);
    });
  });

  testWidgets('PLAY NOW on another item during a film asks outside show mode too', (t) async {
    final st = playingState();
    final h = await pumpScreen(
        t,
        PlayerState(
            engine: st.engine, show: st.show, showPath: st.showPath, output: st.output, itemIndex: 1, selected: 2, lastPlayed: 1,
            paused: false, position: st.position, duration: st.duration, rate: st.rate, lead: st.lead, appliedLead: st.appliedLead, media: st.media),
        size: const Size(1920, 1080));
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.pumpAndSettle();
    expect(h.commands.playedNow, isEmpty, reason: 'the first press only asks');
    expect(h.commands.notes.map((n) => n.$1), contains('play_now_asked'));
  });
}

DateTime now = DateTime(2026, 10, 28, 16, 39);
