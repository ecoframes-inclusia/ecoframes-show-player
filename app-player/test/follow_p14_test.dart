// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.48.0 (P14, our item 14a): FOLLOW A LANGUAGE, the Inclusia row's click: each step with a tick or a cross,
/// the break with what to do, what to tell a guest with the QR codes; EN and EL, Operator and Technician; no link,
/// Inclusia offline. `flutter test --update-goldens test/follow_p14_test.dart` renews the goldens.
@Tags(['golden'])
library;

import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'inclusia_fixtures.dart';
import 'kit_panels_test.dart' show RecKit;
import 'support.dart';

void main() {
  Future<Harness> follow(WidgetTester t, KitView kit, int row,
      {LanguageChoice language = LanguageChoice.en, bool tech = false, PlayerState? state}) async {
    final ws = testWorkspace(layout: NamedLayout.show, language: language, level: tech ? UserLevel.technician : UserLevel.operator);
    final h = await pumpScreen(t, state ?? playingState(), kit: kit, kitCommands: RecKit(), size: const Size(1920, 1080), workspace: ws, language: language);
    await t.pumpAndSettle();
    await t.tap(find.byKey(Key('kit-row-$row')));
    await t.pumpAndSettle();
    return h;
  }

  Future<void> shot(String name) => expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));

  for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
    testWidgets('${prefix}Operator: every step ok, what to tell a guest, the QR codes', (t) async {
      await follow(t, inclusiaKit(channels: 4), 0, language: lang);
      expect(find.byKey(const Key('follow-answer')), findsOneWidget);
      expect(find.byKey(const Key('follow-film')), findsOneWidget);
      expect(find.byKey(const Key('follow-usb')), findsOneWidget);
      expect(find.byKey(const Key('follow-tell-phones')), findsOneWidget);
      expect(find.byKey(const Key('follow-qr-wifi')), findsOneWidget);
      expect(find.byKey(const Key('follow-qr-app')), findsOneWidget);
      if (lang == LanguageChoice.en) {
        expect(find.text('Guests hear this language.'), findsOneWidget);
        expect(find.textContaining('Join the Wi-Fi "Cinema Wi-Fi"'), findsOneWidget);
        expect(find.textContaining('USB'), findsNothing, reason: 'no codes at the Operator level');
      }
      await shot('p14_${prefix}follow_ok');
    });
  }

  testWidgets('board B without a link: the break says what to do; phones still reach guests', (t) async {
    final kit = inclusiaKit(boards: 2, fx: {Fx.noLinkB});
    // USB 5: the first broadcast on board B (inclusia_fixtures.dart)
    await follow(t, kit, 4);
    expect(find.byKey(const Key('follow-why')), findsOneWidget);
    expect(find.textContaining('Board B has no link: check its cable and its power'), findsOneWidget);
    await shot('p14_follow_no_link');
  });

  testWidgets('Technician: the codes in the same lines', (t) async {
    await follow(t, inclusiaKit(channels: 4), 0, tech: true);
    expect(find.textContaining('USB 1'), findsWidgets);
    expect(find.textContaining('Auracast A1'), findsOneWidget);
    await shot('p14_follow_tech');
  });

  testWidgets('Inclusia offline: the path breaks at the laptop, no guest hears it', (t) async {
    await follow(t, inclusiaKit(channels: 4, online: false), 0);
    expect(find.text('This language reaches no guest now.'), findsOneWidget);
    expect(find.textContaining('Inclusia does not answer'), findsWidgets);
    await shot('p14_follow_offline');
  });
}
