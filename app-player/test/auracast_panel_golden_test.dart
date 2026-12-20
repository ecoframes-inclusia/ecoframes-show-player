// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.47.0 (P13, spec item 9): the compact Auracast panel (Broadcasts and Transmitters in one): one board and two,
/// English and Greek, Operator and Technician, with no link, a firmware mismatch, CLIP and the phones full; the
/// details a click opens; its height at 1920 x 1080. `flutter test --update-goldens test/auracast_panel_golden_test.dart`
/// renews the goldens.
@Tags(['golden'])
library;

import 'package:ecoframes_show_player/src/features/kit/auracast_panel.dart' show auracastRowH;
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'inclusia_fixtures.dart';
import 'kit_panels_test.dart' show RecKit;
import 'support.dart';

void main() {
  Future<Harness> pump(WidgetTester t, {int boards = 1, Set<Fx> fx = const {}, LanguageChoice language = LanguageChoice.en, bool tech = false}) async {
    final h = await pumpScreen(t, playingState(),
        kit: inclusiaKit(channels: 16, boards: boards, fx: fx),
        kitCommands: RecKit(),
        size: const Size(1920, 1080),
        layout: NamedLayout.auracast,
        language: language,
        level: tech ? UserLevel.technician : UserLevel.operator);
    await t.pumpAndSettle();
    return h;
  }

  Future<void> shot(String name) => expectLater(find.byKey(const Key('panel-broadcasts')), matchesGoldenFile('goldens/$name.png'));

  testWidgets('one board: chips, the board line, four short rows; about 180 px', (t) async {
    await pump(t);
    expect(find.byKey(const Key('auracast-onair')), findsOneWidget);
    expect(find.byKey(const Key('auracast-board-A')), findsOneWidget);
    expect(find.byKey(const Key('auracast-board-B')), findsNothing);
    for (var i = 1; i <= 4; i++) {
      expect(t.getSize(find.byKey(Key('auracast-bc-$i'))).height, auracastRowH);
    }
    final top = t.getRect(find.byKey(const Key('auracast-onair'))).top;
    final bottom = t.getRect(find.byKey(const Key('auracast-bc-4'))).bottom;
    expect(bottom - top, lessThan(200), reason: 'about 180 px with one board (today about 650)');
    await shot('p13_auracast_one_board');
  });

  for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
    for (final tech in [false, true]) {
      testWidgets('${prefix}two boards with no link, a firmware mismatch, CLIP and the phones full (${tech ? 'Technician' : 'Operator'})',
          (t) async {
        await pump(t, boards: 2, fx: {Fx.noLinkB, Fx.firmwareA, Fx.clip, Fx.phonesFull}, language: lang, tech: tech);
        expect(find.byKey(const Key('auracast-board-B')), findsOneWidget);
        expect(find.byKey(const Key('auracast-fw-A')), findsOneWidget, reason: 'problems stay in the board line');
        expect(find.byKey(const Key('auracast-phones-full')), findsOneWidget);
        expect(find.byKey(const Key('auracast-bc-8')), findsOneWidget);
        expect(find.byKey(const Key('auracast-details')), tech ? findsOneWidget : findsNothing);
        final top = t.getRect(find.byKey(const Key('auracast-onair'))).top;
        final bottom = t.getRect(find.byKey(const Key('auracast-bc-8'))).bottom;
        expect(bottom - top, lessThan(300), reason: 'about 270 px with two boards');
        await shot('p13_${prefix}auracast_two_boards_${tech ? 'tech' : 'op'}');
      });
    }
  }

  testWidgets("a board's details: the Transmitters card; a broadcast's: its tile; the phones full explained", (t) async {
    await pump(t, boards: 2, fx: {Fx.noLinkB, Fx.phonesFull}, tech: true);
    await t.tap(find.byKey(const Key('auracast-board-A')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('tx-A')), findsOneWidget);
    await t.tap(find.byKey(const Key('auracast-close')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('auracast-bc-2')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('bc-tile-2')), findsOneWidget);
    await t.tap(find.byKey(const Key('auracast-close')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('auracast-phones-full')));
    await t.pumpAndSettle();
    expect(find.textContaining('The phones are full: 116 of 116.'), findsOneWidget);
  });
}
