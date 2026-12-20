// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The kit's controls on the screen (P4): the buttons by the kit's state, the keys, the hub's
/// question shown as the hub words it, the player's question while a film is loaded, T in its
/// dialog, the PIN, a request waiting for a tap on the hub, the kit offline. A golden of the panel.
library;

import 'package:ecoframes_show_player/src/features/kit/kit_controller.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart' show UserLevel;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

/// The kit's commands: records the requests and asks what [script] says.
class FakeKit implements KitCommands {
  FakeKit({this.film, this.script});

  String? film;
  final requests = <KitRequest>[];
  final answers = <bool>[];
  final pins = <String?>[];
  Future<KitOutcome> Function(KitRequest r, Future<bool> Function(KitQuestion) ask, Future<String?> Function(Msg)? askPin)?
      script;

  @override
  String? get filmLoaded => film;

  @override
  Future<KitOutcome> runKit(KitRequest r,
      {required Future<bool> Function(KitQuestion q) ask, Future<String?> Function(Msg reason)? askPin}) async {
    requests.add(r);
    final s = script;
    if (s != null) return s(r, ask, askPin);
    if (film != null) {
      final yes = await ask(FilmLoadedQuestion(r, film: film!));
      answers.add(yes);
      if (!yes) return const KitOutcome(KitOutcomeKind.declined, 'Not sent: the operator said no.');
    }
    return const KitOutcome(KitOutcomeKind.done, 'done');
  }
}

const _stopText = 'Stop all broadcasts? Everyone listening loses the sound until START.';

KitView _kit({String state = 'on_air', bool onAir = true, KitPending? pending, bool online = true}) => KitView(
      configured: true,
      url: kitOnline.url,
      online: online,
      error: online ? null : 'no answer within 1.5 s',
      offlineSince: online ? null : DateTime(2026, 10, 1, 21, 46, 40),
      updated: kitOnline.updated,
      state: state,
      onAir: onAir,
      card: kitOnline.card,
      usbState: 'streaming',
      usbChannels: 4,
      underruns: 0,
      broadcasts: kitOnline.broadcasts,
      directOn: true,
      phones: 37,
      presentationMs: 500,
      inputs: online ? demoMeters : const [],
      feed: KitFeed.events,
      pending: pending,
      directSettingOn: true,
      directMaxCopies: 250,
    );

void main() {
  Future<void> key(WidgetTester t, LogicalKeyboardKey k, {bool control = false, bool shift = false}) async {
    if (control) await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(k);
    if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    if (control) await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
  }

  testWidgets('the buttons follow the kit: on air -> Stop broadcasts, Show mode on, Change T; the setting of the phone copies',
      (t) async {
    await pumpScreen(t, level: UserLevel.technician, idleState(), kit: _kit(), kitCommands: FakeKit());
    expect(find.textContaining('Stop broadcasts'), findsOneWidget);
    expect(find.textContaining('Show mode on'), findsOneWidget);
    expect(find.textContaining('Change T'), findsOneWidget);
    // 0.47.0 (P13): the phone copies' setting in the Wi-Fi line's details
    await t.tap(find.byKey(const Key('kit-line-wifi')));
    await t.pumpAndSettle();
    expect(find.textContaining('Phone copies: on, up to 250'), findsOneWidget);
  });

  testWidgets('no kit commands (other tests, --smoke): no controls', (t) async {
    await pumpScreen(t, level: UserLevel.technician, idleState(), kit: _kit());
    expect(find.textContaining('Stop broadcasts'), findsNothing);
  });

  testWidgets('Ctrl+Shift+A on air: the hub\'s question exactly as the hub words it; Cancel is the default (P9): Enter '
      'cancels, Tab then Enter sends; the result shows', (t) async {
    final questions = <KitQuestion>[];
    final fake = FakeKit(script: (r, ask, _) async {
      final q = HubQuestion(r, confirmText: _stopText);
      questions.add(q);
      if (!await ask(q)) return const KitOutcome(KitOutcomeKind.declined, 'Not done: the operator said no to the hub\'s question.');
      return const KitOutcome(KitOutcomeKind.done, 'The broadcasts are stopped.');
    });
    await pumpScreen(t, level: UserLevel.technician, idleState(), kit: _kit(), kitCommands: fake);
    await key(t, LogicalKeyboardKey.keyA, control: true, shift: true);
    expect(fake.requests.single.command, KitCommand.stop);
    expect(find.text('Inclusia asks'), findsOneWidget);
    expect(find.byKey(const Key('kit-question')), findsOneWidget);
    expect((t.widget(find.byKey(const Key('kit-question'))) as Text).data, _stopText);
    // Enter presses the focused button: Cancel.
    await key(t, LogicalKeyboardKey.enter);
    expect(find.text('Inclusia asks'), findsNothing);
    expect(find.textContaining('the operator said no'), findsOneWidget);
    // Again: Tab to the hub's button, Enter.
    await key(t, LogicalKeyboardKey.keyA, control: true, shift: true);
    expect(find.text('Inclusia asks'), findsOneWidget);
    expect(find.text('Stop broadcasts'), findsWidgets, reason: 'the button says what it does (op-app\'s words)');
    await key(t, LogicalKeyboardKey.tab);
    await key(t, LogicalKeyboardKey.enter);
    expect(find.text('Inclusia asks'), findsNothing);
    expect(find.text('The broadcasts are stopped.'), findsOneWidget);
    expect(fake.requests, hasLength(2));
  });

  testWidgets('Esc says no to the hub; B is still BLACKOUT in the question', (t) async {
    final fake = FakeKit(script: (r, ask, _) async {
      final yes = await ask(HubQuestion(r, confirmText: _stopText));
      return yes
          ? const KitOutcome(KitOutcomeKind.done, 'done')
          : const KitOutcome(KitOutcomeKind.declined, 'Not done: the operator said no to the hub\'s question.');
    });
    final h = await pumpScreen(t, level: UserLevel.technician, playingState(), kit: _kit(), kitCommands: fake);
    await t.tap(find.byKey(const Key('kit-onair')));
    await t.pumpAndSettle();
    await key(t, LogicalKeyboardKey.keyB);
    await key(t, LogicalKeyboardKey.keyB);
    expect(h.commands.performed, [PlayerAction.blackout]);
    await key(t, LogicalKeyboardKey.escape);
    expect(find.textContaining('the operator said no'), findsOneWidget);
  });

  testWidgets('while a film is loaded the player asks first: its words name the film', (t) async {
    final fake = FakeKit(film: 'The River Remembers');
    await pumpScreen(t, level: UserLevel.technician, playingState(), kit: _kit(), kitCommands: fake);
    await key(t, LogicalKeyboardKey.keyM, control: true, shift: true);
    expect(fake.requests.single.command, KitCommand.showModeOn);
    expect(find.text('A film is on the projector'), findsOneWidget);
    expect(find.textContaining('The River Remembers is on the projector'), findsOneWidget);
    await key(t, LogicalKeyboardKey.escape);
    expect(fake.answers, [false]);
    expect(find.text('Not sent: the operator said no.'), findsOneWidget);
  });

  testWidgets('T: the dialog checks the value as the operator types; Enter applies it', (t) async {
    final fake = FakeKit();
    await pumpScreen(t, level: UserLevel.technician, idleState(), kit: _kit(), kitCommands: fake);
    await key(t, LogicalKeyboardKey.keyT, control: true, shift: true);
    expect(find.text('The presentation time T'), findsOneWidget);
    await t.enterText(find.byKey(const Key('kit-t-field')), '50');
    await t.pump();
    expect(find.text('50: 0 (off) or 100..2000'), findsOneWidget);
    await t.enterText(find.byKey(const Key('kit-t-field')), '700');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(fake.requests.single.command, KitCommand.presentation);
    expect(fake.requests.single.presentationMs, 700);
  });

  testWidgets('show mode: T is off, Leave show mode instead; a request waiting for a tap on the hub is shown', (t) async {
    await pumpScreen(t, level: UserLevel.technician, idleState(),
        kit: _kit(state: 'show', pending: const KitPending(id: 3, what: 'Leave show mode', origin: 'lan 127.0.0.1 show-player/0.5.0', expiresMs: 52000)),
        kitCommands: FakeKit());
    expect(find.text('Leave show mode'), findsOneWidget);
    // 0.17.0: the key in the tooltip, not on the button.
    expect(find.byTooltip('Leave show mode (Ctrl+Shift+M)'), findsOneWidget);
    expect(t.widget<OutlinedButton>(find.descendant(of: find.byKey(const Key('kit-t')), matching: find.byType(OutlinedButton))).onPressed,
        isNull);
    expect(find.textContaining('Waiting for a tap on Inclusia\'s touchscreen: "Leave show mode" (52 s left)'), findsOneWidget);
  });

  testWidgets('the PIN dialog: asked when the hub wants one, at least 6 digits', (t) async {
    String? given;
    final fake = FakeKit(script: (r, ask, askPin) async {
      given = await askPin!(const Msg('kit.pin_needed', 'The kit needs its PIN for changes from the laptop.'));
      return const KitOutcome(KitOutcomeKind.done, 'The broadcasts are on air.');
    });
    await pumpScreen(t, level: UserLevel.technician, idleState(), kit: _kit(state: 'setup', onAir: false), kitCommands: fake);
    expect(find.textContaining('Start broadcasts'), findsOneWidget);
    await key(t, LogicalKeyboardKey.keyA, control: true, shift: true);
    expect(find.text('Inclusia\'s PIN'), findsOneWidget);
    await t.enterText(find.byKey(const Key('kit-pin-field')), '24681');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    expect(find.text('Inclusia\'s PIN'), findsOneWidget, reason: 'five digits are not a PIN');
    await t.enterText(find.byKey(const Key('kit-pin-field')), '246810');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(given, '246810');
    expect(find.text('The broadcasts are on air.'), findsOneWidget);
  });

  testWidgets('the kit offline: nothing is sent, the panel says why', (t) async {
    final fake = FakeKit();
    await pumpScreen(t, level: UserLevel.technician, idleState(), kit: _kit(online: false), kitCommands: fake);
    await key(t, LogicalKeyboardKey.keyA, control: true, shift: true);
    expect(fake.requests, isEmpty);
    expect(find.text('Inclusia is offline: nothing can be sent to it.'), findsOneWidget);
  });

  testWidgets('the F1 sheet lists the kit\'s keys', (t) async {
    await pumpScreen(t, level: UserLevel.technician, idleState(), kit: _kit(), kitCommands: FakeKit());
    await key(t, LogicalKeyboardKey.f1);
    expect(find.text('Ctrl+Shift+A'), findsOneWidget);
    expect(find.text('Ctrl+Shift+T'), findsOneWidget);
  });

  testWidgets('golden: the kit panel with its controls and a request waiting on the hub', (t) async {
    final h = await pumpScreen(t, level: UserLevel.technician, playingState(),
        kit: _kit(pending: const KitPending(id: 3, what: 'Leave show mode', origin: 'lan 127.0.0.1 show-player/0.5.0', expiresMs: 52000)),
        kitCommands: FakeKit());
    h.kit.note('The kit now runs show-player.ini with T 700 ms (sync); the next film gets the new lead.');
    await t.pump();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/kit_controls.png'));
  }, tags: ['golden']);
}
