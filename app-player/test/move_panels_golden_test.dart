// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Golden screenshots of 0.12.0 (P11a, moving panels) at the festival laptop's 1920 x 1080, in
/// English and Greek: the Show layout with the Kit moved to the left column under the playlist, as
/// it stays during a film (locked; the header says "panels moved"), and the same layout while the
/// panels are unlocked (the strip, the grips and keys on the headers, the chosen Kit framed).
/// `flutter test --update-goldens test/move_panels_golden_test.dart` renews them.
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
    testWidgets('${prefix}the Show layout with the Kit moved, during a film', (t) async {
      final ws = testWorkspace(layout: NamedLayout.show, language: lang)..apply(const MovePanel(PanelId.kit, 0, 1));
      await pumpScreen(t, playingState(),
          kit: viewOf(busyStatusJson(), busyInfoJson()),
          kitCommands: RecKit(),
          kitReads: RecReads(),
          workspace: ws,
          size: const Size(1920, 1080));
      await shot(t, '${prefix}layout_moved');
    });

    testWidgets('${prefix}the panels unlocked for moving, the Kit chosen', (t) async {
      final ws = testWorkspace(layout: NamedLayout.show, language: lang)..apply(const MovePanel(PanelId.kit, 0, 1));
      await pumpScreen(t, idleState(),
          kit: viewOf(busyStatusJson(), busyInfoJson()),
          kitCommands: RecKit(),
          kitReads: RecReads(),
          workspace: ws,
          size: const Size(1920, 1080));
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyL);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.digit4);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      expect(ws.arranging, isTrue);
      expect(ws.chosen, PanelId.kit);
      await shot(t, '${prefix}arranging');
    });
  }
}
