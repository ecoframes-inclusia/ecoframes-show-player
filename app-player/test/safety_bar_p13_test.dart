// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.47.0 (P13, our item 22): the bottom bar in groups (safety, the film, ending the film), "Stop the film",
/// the plain status by the clock (Operator) and the devices (Technician), film ends HH:MM; no button cut at 1920 x 1080,
/// 1440 x 900 and 1366 x 768; the questions say what will happen. `flutter test --update-goldens
/// test/safety_bar_p13_test.dart` renews the goldens.
library;

import 'package:ecoframes_show_player/src/features/lights/lights_controller.dart';
import 'package:ecoframes_show_player/src/features/safety/transport_strip.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

/// The lights' output for the held golden (nothing leaves the test).
class _Out implements LightsOutput {
  @override
  bool get byHand => false;
  @override
  Future<Map<String, Object?>> apply(LightsScene? scene, int level, double fadeS) async => {'level': level};

  @override
  Future<void> close() async {}
}

void main() {
  for (final size in const [Size(1920, 1080), Size(1440, 900), Size(1366, 768)]) {
    for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
      testWidgets('${prefix}playing at ${size.width.round()} x ${size.height.round()}: the groups whole, the plain status', (t) async {
        final h = await pumpScreen(t, playingState(), size: size, language: lang);
        final bar = t.getRect(find.byKey(const Key('safety-bar')));
        for (final a in TransportStrip.actionsFor(h.playback.state)) {
          final r = t.getRect(find.byKey(Key('transport-${a.name}')));
          expect(r.left >= bar.left && r.right <= bar.right, isTrue, reason: '${a.name} whole');
        }
        expect(t.getRect(find.byKey(const Key('transport-next'))).left, lessThan(t.getRect(find.byKey(const Key('transport-holding'))).left),
            reason: 'the film, then ending the film');
        await expectLater(find.byKey(const Key('safety-bar')), matchesGoldenFile('goldens/p13_${prefix}safety_bar_${size.width.round()}.png'));
      });
    }
  }

  testWidgets('Operator: plain words by the clock; Technician: the display and the audio device', (t) async {
    await pumpScreen(t, playingState(), size: const Size(1920, 1080), language: LanguageChoice.en);
    expect((t.widget(find.byKey(const Key('outputs'))) as Text).textSpan!.toPlainText(), contains('Sound to Inclusia'));
    expect(find.text('Stop the film'), findsOneWidget);
    expect(find.byKey(const Key('film-ends')), findsOneWidget);
  });

  // 0.48.0 (P14, item 22): the key under each name; BLACKOUT ON says what goes on
  for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
    testWidgets('${prefix}BLACKOUT ON: B again, the film and its sound go on', (t) async {
      await pumpScreen(t, playingState(blackout: true), size: const Size(1920, 1080), language: lang);
      expect(find.byKey(const Key('blackout-line')), findsOneWidget);
      expect(find.byKey(const Key('outputs')), findsNothing);
      if (lang == LanguageChoice.en) {
        expect(find.text('B held or twice: picture back'), findsOneWidget);
        expect(find.text('The film and its sound go on; the projector shows black. Guests still hear their language.'), findsOneWidget);
      }
      await expectLater(find.byKey(const Key('safety-bar')), matchesGoldenFile('goldens/p14_${prefix}safety_bar_blackout_on.png'));
    });
  }

  // 0.49.0 (P15, item 31, the design audit's fix 10): LIGHTS UP while held: the words dark on the amber fill (they were
  // white, about 2.2 : 1); skin_check.dart checks the pair (onWarningFill on warning) in every skin
  for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
    testWidgets('${prefix}LIGHTS UP held: dark words on the warning fill', (t) async {
      final lights = LightsController();
      await lights.setEngine(LightsEngine(config: LightsConfig.parse({'via': 'sacn', 'channels': [{'address': 1}]}, []), output: _Out()));
      await pumpScreen(t, withShow(idleState(), demoShow), size: const Size(1440, 900), language: lang, lights: lights);
      await t.runAsync(() => lights.lightsUp());
      await t.pumpAndSettle();
      expect(lights.held, isTrue);
      await expectLater(find.byKey(const Key('safety-bar')), matchesGoldenFile('goldens/p15_${prefix}lights_up_held.png'));
    });
  }

  testWidgets('every show button shows its key under its name', (t) async {
    final h = await pumpScreen(t, playingState(), size: const Size(1366, 768), language: LanguageChoice.en);
    for (final a in TransportStrip.actionsFor(h.playback.state)) {
      expect(find.descendant(of: find.byKey(Key('transport-${a.name}')), matching: find.byKey(const Key('key-under'))), findsOneWidget, reason: a.name);
    }
    expect(find.text('B - hold or press twice'), findsOneWidget);
    expect(find.text('Space'), findsOneWidget);
    expect(find.text('N'), findsOneWidget);
    expect(find.text('Ctrl+.'), findsOneWidget);
  });

  testWidgets('Technician: the devices as before', (t) async {
    await pumpScreen(t, playingState(), size: const Size(1920, 1080), language: LanguageChoice.en, level: UserLevel.technician);
    expect((t.widget(find.byKey(const Key('outputs'))) as Text).textSpan!.toPlainText(), contains('audio: Inclusia'));
  });

  testWidgets('Stop the film asks with what will happen; BLACKOUT does not', (t) async {
    final h = await pumpScreen(t, playingState(), size: const Size(1920, 1080), language: LanguageChoice.en);
    await t.tap(find.byKey(const Key('transport-stopToBlack')));
    await t.pump();
    expect(find.textContaining('The River Remembers stops at 1:12:44. The projector goes black'), findsOneWidget);
    await t.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/p13_ask_stop_the_film.png'));
    await t.tap(find.text('Keep playing'));
    await t.pump();
    expect(h.commands.performed, isEmpty);
    // 0.49.0 (item 29): pressed twice (or held 0.5 s), never asks
    await t.tap(find.byKey(const Key('blackout')));
    await t.tap(find.byKey(const Key('blackout')));
    await t.pump();
    expect(h.commands.performed, [PlayerAction.blackout]);
  });
}
