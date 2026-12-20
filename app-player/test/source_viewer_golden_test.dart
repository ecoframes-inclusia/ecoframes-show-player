// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Golden screenshots of 0.13.0 (P11b, the source viewer and the Resolve keys) at the festival
/// laptop's 1920 x 1080, in English and Greek: the Setup layout with a film open in the source viewer
/// next to the program's confidence monitor (the Preview panel, side by side), its in and out points
/// set, the keys on SOURCE, while another film plays to the audience (light decoding); and the Show
/// layout, where the narrow Preview shows the two viewers as tabs.
/// `flutter test --update-goldens test/source_viewer_golden_test.dart` renews them.
@Tags(['golden'])
library;

import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kit_fixtures.dart';
import 'kit_panels_test.dart' show RecKit, RecReads;
import 'support.dart';

void main() {
  Future<void> shot(WidgetTester t, String name) async {
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
  }

  for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
    testWidgets('${prefix}the source viewer next to the program, Setup layout, a film on the projector', (t) async {
      final h = await pumpScreen(t, playingState(),
          kit: viewOf(busyStatusJson(), busyInfoJson()),
          kitCommands: RecKit(),
          kitReads: RecReads(),
          workspace: testWorkspace(layout: NamedLayout.setup, language: lang),
          editor: FakeEditor(demoShow),
          surface: FakeSurfaceHost(),
          size: const Size(1920, 1080));
      // Short 1 into the source viewer (T on the selection), its in and out set at frames.
      h.playback.commands.select(2);
      await h.source.openItem(2);
      await t.pump();
      h.sourceEngine.at(12.5);
      await t.sendKeyEvent(LogicalKeyboardKey.keyI);
      await t.pump();
      h.sourceEngine.at(1410);
      await t.sendKeyEvent(LogicalKeyboardKey.keyO);
      await t.pump();
      h.sourceEngine.at(705.25);
      await t.pumpAndSettle();
      expect(find.text(prefix.isEmpty ? 'KEYS: SOURCE' : 'ΠΛΗΚΤΡΑ: ΠΗΓΗ'), findsWidgets);
      await shot(t, '${prefix}source_viewer');
    });

    testWidgets('${prefix}the Show layout: the Preview as two tabs, SOURCE open', (t) async {
      final h = await pumpScreen(t, playingState(),
          kit: viewOf(busyStatusJson(), busyInfoJson()),
          kitCommands: RecKit(),
          kitReads: RecReads(),
          workspace: testWorkspace(layout: NamedLayout.show, language: lang),
          editor: FakeEditor(demoShow),
          surface: FakeSurfaceHost(),
          size: const Size(1920, 1080));
      await h.source.openItem(3);
      await t.pump();
      h.sourceEngine.at(64.5);
      await t.pumpAndSettle();
      await shot(t, '${prefix}source_tabs');
    });
  }
}
