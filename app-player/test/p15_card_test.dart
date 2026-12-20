// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, item 32): without Inclusia the panel presents it (one line in show mode) and the pre-show check is
/// INFO, never a failure. Goldens EN/EL. `flutter test --update-goldens test/p15_card_test.dart`.
library;

import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

void main() {
  for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
    testWidgets('${prefix}no Inclusia: the presentation card', (t) async {
      await pumpScreen(t, idleState(), kit: KitView.notConfigured, size: const Size(1920, 1080), language: lang);
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('inclusia-card')), findsOneWidget);
      expect(find.byKey(const Key('inclusia-card-learn')), findsOneWidget);
      await expectLater(find.byKey(const Key('inclusia-card')), matchesGoldenFile('goldens/p15_${prefix}inclusia_card.png'));
    });
  }

  testWidgets('show mode: one calm line', (t) async {
    final h = await pumpScreen(t, idleState(), kit: KitView.notConfigured, size: const Size(1920, 1080), showMode: true);
    h.showMode!.setAlways(true);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pumpAndSettle();
    expect(h.showMode!.on, isTrue);
    expect(find.byKey(const Key('inclusia-card')), findsNothing);
    expect(find.byKey(const Key('inclusia-card-line')), findsOneWidget);
  });
}
