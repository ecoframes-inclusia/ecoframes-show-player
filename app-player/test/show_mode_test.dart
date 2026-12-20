// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// Show mode for the operator window (P7, the design notes of the player "Show mode"): on with the setting or
// while a film is loaded; the close button, Alt+F4 and Ctrl+Q ask before quitting; the window's frame
// through the runner's channel; F11 and the Settings section; the SHOW MODE chip; the goldens.
import 'dart:async';
import 'dart:convert';
import 'dart:ui' show AppExitResponse;

import 'package:ecoframes_show_player/src/features/showmode/show_mode.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

/// Records what the window was asked to be.
class FakeWindow implements WindowControl {
  final applied = <WindowMode>[];

  @override
  Future<Map<String, Object?>?> apply(WindowMode m) async {
    applied.add(m);
    return {'locked': m.locked, 'fullScreen': m.fullScreen};
  }

  /// 0.45.2 (P12p): how often the window was asked to come to the front.
  int fronts = 0;

  @override
  Future<bool> front() async {
    fronts++;
    return true;
  }
}

void main() {
  group('the workspace keeps the choices', () {
    test('show mode and the full-screen window survive a restart; older files read as off', () {
      final s = WorkspaceState.initial().copyWith(showMode: true, operatorFullScreen: true);
      final back = WorkspaceState.fromJson(jsonDecode(jsonEncode(s.toJson())));
      expect(back.showMode, isTrue);
      expect(back.operatorFullScreen, isTrue);
      final old = WorkspaceState.initial().toJson()
        ..remove('show_mode')
        ..remove('operator_full_screen');
      final read = WorkspaceState.fromJson(old);
      expect(read.showMode, isFalse);
      expect(read.operatorFullScreen, isFalse);
    });
  });

  group('ShowModeController', () {
    testWidgets('on while a film is loaded, always with the setting; the window follows; the log hears it', (t) async {
      final window = FakeWindow();
      final h = await pumpScreen(t, idleState(), showMode: true, window: window);
      final sm = h.showMode!;
      final changes = <(bool, ShowModeWhy?)>[];
      // (the harness made it; a second one with a log callback on the same controllers)
      final logged = ShowModeController(workspace: h.workspace, playback: h.playback, onChange: (on, why) => changes.add((on, why)));
      addTearDown(logged.dispose);
      expect(sm.on, isFalse);
      expect(window.applied, [const WindowMode(locked: false, fullScreen: false)]);

      await h.push(t, playingState());
      expect(sm.on, isTrue);
      expect(sm.why, ShowModeWhy.film);
      expect(window.applied.last, const WindowMode(locked: true, fullScreen: false));
      await h.push(t, playingState(paused: true));
      expect(sm.on, isTrue, reason: 'a paused film is loaded too');
      await h.push(t, armedState());
      expect(sm.on, isTrue, reason: 'an armed film is loaded too');
      await h.push(t, idleState());
      expect(sm.on, isFalse);
      expect(window.applied.last.locked, isFalse);

      sm.setAlways(true);
      expect(sm.on, isTrue);
      expect(sm.why, ShowModeWhy.setting);
      expect(h.workspace.state.showMode, isTrue);
      await h.push(t, playingState());
      expect(sm.why, ShowModeWhy.setting, reason: 'the setting is the reason while it is on');
      sm.setAlways(false);
      expect(sm.why, ShowModeWhy.film);
      await h.push(t, idleState());
      expect(changes, [(true, ShowModeWhy.film), (false, null), (true, ShowModeWhy.setting), (false, null)]);

      final before = window.applied.length;
      sm.toggleFullScreen();
      expect(window.applied.last, const WindowMode(locked: false, fullScreen: true));
      sm.toggleFullScreen();
      expect(window.applied.last, const WindowMode(locked: false, fullScreen: false));
      expect(window.applied.length, before + 2, reason: 'one call per change, none while nothing changes');
      await h.push(t, idleState(output: Output.black));
      expect(window.applied.length, before + 2);
    });

    testWidgets('the channel to the Windows runner: apply with both flags; no runner = nothing', (t) async {
      const channel = MethodChannel('ecoframes/window-test');
      final calls = <MethodCall>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
        calls.add(c);
        return {'locked': true, 'fullScreen': false, 'resizable': false};
      });
      addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
      final r = await ChannelWindowControl(channel).apply(const WindowMode(locked: true, fullScreen: false));
      expect(calls.single.method, 'apply');
      expect(calls.single.arguments, {'locked': true, 'fullScreen': false});
      expect(r, {'locked': true, 'fullScreen': false, 'resizable': false});
      // A runner without the channel (macOS, Linux, an older build): no answer, no error.
      t.binding.defaultBinaryMessenger.setMockMessageHandler('ecoframes/none', (_) async => null);
      addTearDown(() => t.binding.defaultBinaryMessenger.setMockMessageHandler('ecoframes/none', null));
      expect(await ChannelWindowControl(const MethodChannel('ecoframes/none')).apply(const WindowMode(locked: true, fullScreen: true)),
          isNull);
    });
  });

  group('quitting in show mode', () {
    // 0.56.5 (F13, our card of 2026-11-18): Quit always asks: keep the app open (Esc), quit and keep the projector,
    // or quit and close it (mpv quits); the default (Enter) keeps it with a film on it, closes it without
    testWidgets('the close button (and Alt+F4) asks with no film loaded; Esc keeps the app; Enter quits and closes the projector',
        (t) async {
      final h = await pumpScreen(t, idleState(), showMode: true, window: FakeWindow());
      h.showMode!.setAlways(true);
      await t.pump();
      final asking = t.binding.handleRequestAppExit();
      await t.pumpAndSettle();
      expect(find.text('Quit the Show Player?'), findsOneWidget);
      expect(find.textContaining('Show mode is on'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(await asking, AppExitResponse.cancel);
      expect(h.commands.performed, isEmpty, reason: 'Esc kept the app open');

      final again = t.binding.handleRequestAppExit();
      await t.pumpAndSettle();
      expect(t.widget<FilledButton>(find.byKey(const Key('quit-close'))).autofocus, isTrue, reason: 'no film: closing is the default');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(await again, AppExitResponse.cancel, reason: 'Quit ends the process itself');
      expect(h.commands.performed, [PlayerAction.quitCloseProjector]);
    });

    testWidgets('Ctrl+Q asks, show mode on or off; Quit, keep the projector', (t) async {
      final h = await pumpScreen(t, idleState(), showMode: true, window: FakeWindow());
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyQ);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      expect(find.text('Quit the Show Player?'), findsOneWidget, reason: 'show mode off, no film: it asks too (close or keep)');
      await t.tap(find.byKey(const Key('quit-keep')));
      await t.pumpAndSettle();
      expect(h.commands.performed, [PlayerAction.quit]);

      h.showMode!.setAlways(true);
      await t.pump();
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyQ);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      expect(find.text('Quit the Show Player?'), findsOneWidget);
      await t.tap(find.byKey(const Key('quit-stay')));
      await t.pumpAndSettle();
      expect(h.commands.performed, [PlayerAction.quit]);
    });

    testWidgets('while a film plays the question asks once; keeping the projector is the default', (t) async {
      final h = await pumpScreen(t, playingState(), showMode: true, window: FakeWindow());
      final asking = t.binding.handleRequestAppExit();
      await t.pumpAndSettle();
      expect(find.text('Quit the Show Player?'), findsOneWidget);
      expect(find.textContaining('is on the projector'), findsOneWidget);
      expect(t.widget<FilledButton>(find.byKey(const Key('quit-keep'))).autofocus, isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      await asking;
      expect(find.text('Quit the Show Player?'), findsNothing, reason: 'one question, not two');
      expect(h.commands.performed, [PlayerAction.quit], reason: 'the film goes on; a restart takes it over');
    });

    testWidgets('in Greek', (t) async {
      await pumpScreen(t, playingState(), showMode: true, window: FakeWindow(), language: LanguageChoice.el);
      unawaited(t.binding.handleRequestAppExit());
      await t.pumpAndSettle();
      expect(find.text('Έξοδος, ο προβολέας μένει όπως είναι'), findsOneWidget);
      expect(find.text('Έξοδος και κλείσιμο του προβολέα'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
    });

    testWidgets('BLACKOUT still goes through the question', (t) async {
      final h = await pumpScreen(t, idleState(), showMode: true, window: FakeWindow());
      h.showMode!.setAlways(true);
      await t.pump();
      final asking = t.binding.handleRequestAppExit();
      await t.pumpAndSettle();
      await pressB(t);
      await t.pump();
      expect(h.commands.performed, [PlayerAction.blackout]);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      await asking;
    });
  });

  group('on the screen', () {
    testWidgets('the SHOW MODE chip shows while it is on; none without show mode', (t) async {
      final h = await pumpScreen(t, idleState(), showMode: true, window: FakeWindow());
      expect(find.byKey(const Key('show-mode-chip')), findsNothing);
      await h.push(t, playingState());
      expect(find.byKey(const Key('show-mode-chip')), findsOneWidget);
      expect(find.text('SHOW MODE'), findsOneWidget);
      await h.push(t, idleState());
      expect(find.byKey(const Key('show-mode-chip')), findsNothing);
    });

    testWidgets('F11 toggles the full-screen window, not in a text field or a dialog', (t) async {
      final window = FakeWindow();
      final h = await pumpScreen(t, idleState(), showMode: true, window: window);
      await t.sendKeyEvent(LogicalKeyboardKey.f11);
      await t.pump();
      expect(h.workspace.state.operatorFullScreen, isTrue);
      expect(window.applied.last.fullScreen, isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.f11);
      await t.pump();
      expect(h.workspace.state.operatorFullScreen, isFalse);
      // In the Settings dialog F11 does nothing (the dialog's keys).
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.comma);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.f11);
      await t.pump();
      expect(h.workspace.state.operatorFullScreen, isFalse);
    });

    testWidgets('Settings: always or with a film, and the full-screen switch; at Save (0.20.0), remembered', (t) async {
      final store = MemoryWorkspaceStore();
      final ws = testWorkspace(store: store);
      final h = await pumpScreen(t, idleState(), showMode: true, window: FakeWindow(), workspace: ws);
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.comma);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      expect(find.text('SHOW MODE (THIS WINDOW)'), findsOneWidget);
      await t.ensureVisible(find.byKey(const Key('show-mode-always')));
      await t.tap(find.byKey(const Key('show-mode-always')));
      await t.pump();
      expect(h.showMode!.on, isFalse, reason: 'at Save');
      await t.ensureVisible(find.byKey(const Key('operator-full-screen')));
      await t.tap(find.descendant(of: find.byKey(const Key('operator-full-screen')), matching: find.byType(Switch)));
      await t.pump();
      expect(h.workspace.state.operatorFullScreen, isFalse, reason: 'at Save');
      await t.tap(find.byKey(const Key('settings-save')));
      await t.pumpAndSettle();
      expect(h.showMode!.on, isTrue);
      expect(h.workspace.state.operatorFullScreen, isTrue);
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.comma);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const Key('show-mode-film')));
      await t.tap(find.byKey(const Key('show-mode-film')));
      await t.pump();
      await t.tap(find.byKey(const Key('settings-save')));
      await t.pumpAndSettle();
      expect(h.showMode!.on, isFalse);
      await ws.flush();
      final saved = jsonDecode(store.text!) as Map<String, Object?>;
      expect(saved['show_mode'], isFalse);
      expect(saved['operator_full_screen'], isTrue);
    });

    testWidgets('the F1 sheet lists F11 when show mode is there', (t) async {
      await pumpScreen(t, idleState(), showMode: true, window: FakeWindow());
      await t.sendKeyEvent(LogicalKeyboardKey.f1);
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text('This window full screen, or back'), 200, scrollable: find.byType(Scrollable).last);
      expect(find.text('F11'), findsOneWidget);
    });
  });

  group('goldens', () {
    testWidgets('show mode: the chip while a film plays, the quit question in show mode', (t) async {
      final h = await pumpScreen(t, idleState(), showMode: true, window: FakeWindow());
      h.showMode!.setAlways(true);
      await t.pump();
      unawaited(t.binding.handleRequestAppExit());
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/show_mode_quit.png'));
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
    });

    testWidgets('show mode in Greek: the chip and the Settings section', (t) async {
      final h = await pumpScreen(t, playingState(), showMode: true, window: FakeWindow(), language: LanguageChoice.el);
      expect(h.showMode!.on, isTrue);
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.comma);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const Key('operator-full-screen')));
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/el_show_mode_settings.png'));
    });
  });
}
