// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Golden screenshots of 0.11.1: the Kit panel without the button for the kit's web page, the
/// Workspace menu open with the kit's panels and Kit web page (backup), in English and Greek (the
/// Auracast & Wi-Fi layout: test/layouts_golden_test.dart since 0.15.0).
/// `flutter test --update-goldens test/kit_web_page_golden_test.dart` renews them.
@Tags(['golden'])
library;

import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kit_panels_test.dart' show RecKit, RecReads;
import 'support.dart';

void main() {
  Future<void> shot(WidgetTester t, String name) async {
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
  }

  for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
    testWidgets('${prefix}the Kit panel', (t) async {
      final h = await pumpScreen(t, idleState(), kitCommands: RecKit(), kitReads: RecReads(), layout: NamedLayout.setup, language: lang);
      h.workspace.apply(const ToggleMaximised(PanelId.kit));
      await t.pumpAndSettle();
      await shot(t, '${prefix}kit_panel');
    });

    testWidgets('${prefix}the Workspace menu', (t) async {
      await pumpScreen(t, idleState(), kitCommands: RecKit(), kitReads: RecReads(), layout: NamedLayout.setup, language: lang);
      await t.tap(find.byKey(const Key('workspace-menu')));
      await t.pumpAndSettle();
      await shot(t, '${prefix}workspace_menu');
    });

  }
}
