// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.11.1 (2026-10-02: "what about the open operator app button?"): the kit's functions
/// are the player's own panels since P9, so the Kit panel has no button for the kit's web page any
/// more; Ctrl+K (K until 0.13.0, now Resolve's stop) and Workspace > Kit web page (backup) open it
/// for an emergency. A collapsed panel's header
/// shows its key, so the closed kit panels of the Setup layout are easy to find.
library;

import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'kit_panels_test.dart' show RecKit, RecReads;
import 'support.dart';

void main() {
  for (final (lang, entry, gone) in [
    (LanguageChoice.en, 'Inclusia web page (backup)', 'Open operator app'),
    (LanguageChoice.el, 'Ιστοσελίδα του Inclusia (εφεδρεία)', 'Εφαρμογή χειριστή'),
  ]) {
    group(lang.name, () {
      testWidgets('the Kit panel has no button for the kit web page', (t) async {
        await pumpScreen(t, level: UserLevel.technician, idleState(), language: lang);
        expect(find.byKey(const Key('panel-kit')), findsOneWidget);
        expect(find.text(gone), findsNothing);
        expect(find.text(entry), findsNothing);
        expect(find.byIcon(Icons.open_in_new_rounded), findsNothing);
      });

      testWidgets('Workspace > Kit web page (backup), with its key Ctrl+K, opens the kit page', (t) async {
        final h = await pumpScreen(t, level: UserLevel.technician, idleState(), language: lang, layout: NamedLayout.setup);
        await t.tap(find.byKey(const Key('workspace-menu')));
        await t.pumpAndSettle();
        expect(find.text(entry), findsOneWidget);
        expect(find.descendant(of: find.ancestor(of: find.text(entry), matching: find.byType(Row)).first, matching: find.text('Ctrl+K')),
            findsOneWidget);
        await t.tap(find.text(entry));
        await t.pumpAndSettle();
        expect(h.commands.performed, [PlayerAction.openKit]);
      });

      testWidgets('without a kit in the show the entry is greyed and does nothing', (t) async {
        final h = await pumpScreen(t, level: UserLevel.technician, idleState(), language: lang, kit: KitView.notConfigured);
        await t.tap(find.byKey(const Key('workspace-menu')));
        await t.pumpAndSettle();
        await t.tap(find.text(entry), warnIfMissed: false);
        await t.pumpAndSettle();
        expect(h.commands.performed, isEmpty);
      });

      testWidgets('Ctrl+K opens the kit page (K alone is Resolve\'s stop since 0.13.0); the F1 sheet names it', (t) async {
        final h = await pumpScreen(t, level: UserLevel.technician, idleState(), language: lang);
        await t.sendKeyEvent(LogicalKeyboardKey.keyK);
        await t.pump();
        expect(h.commands.performed, isEmpty);
        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await t.sendKeyEvent(LogicalKeyboardKey.keyK);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await t.pump();
        expect(h.commands.performed, [PlayerAction.openKit]);
        await t.sendKeyEvent(LogicalKeyboardKey.f1);
        await t.pumpAndSettle();
        expect(find.text(entry), findsOneWidget);
      });
    });
  }

  for (final size in const [Size(1920, 1080), Size(1440, 900), Size(1366, 768)]) {
    testWidgets('Setup at ${size.width.toInt()} x ${size.height.toInt()}: every collapsed panel shows its header, its key in the tooltip',
        (t) async {
      final h = await pumpScreen(t, level: UserLevel.technician, playingState(), kitCommands: RecKit(), kitReads: RecReads(), layout: NamedLayout.setup, size: size);
      // 0.15.0: the Projector, Kit setup and Logs collapsed in Setup (the kit's detail panels live in
      // Auracast & Wi-Fi).
      final collapsed = {
        PanelId.projector: 'Ctrl+P',
        PanelId.kitSetup: 'Ctrl+Shift+4',
        PanelId.logs: 'Ctrl+8',
      };
      for (final MapEntry(key: p, value: keys) in collapsed.entries) {
        expect(h.workspace.state.layout.slot(p).collapsed, isTrue, reason: p.json);
        // 0.17.0: the key in the title's tooltip ("Projector (Ctrl+P)"), not drawn in the header.
        expect(find.byKey(Key('panel-key-${p.json}')), findsNothing, reason: p.json);
        final tip = find.byKey(Key('panel-tip-${p.json}'));
        expect(t.widget<Tooltip>(tip).message, endsWith('($keys)'), reason: p.json);
        // On the screen, not cut off by the column.
        final r = t.getRect(find.byKey(Key('panel-header-${p.json}')));
        expect(r.bottom, lessThanOrEqualTo(size.height), reason: p.json);
        expect(t.getRect(tip).right, lessThanOrEqualTo(r.right), reason: p.json);
      }
      // Open panels show no key in their header; the key opens a collapsed one.
      expect(find.byKey(const Key('panel-key-kit')), findsNothing);
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.digit4);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      expect(h.workspace.state.layout.slot(PanelId.kitSetup).collapsed, isFalse);
      expect(find.byKey(const Key('panel-key-kit_setup')), findsNothing, reason: 'open, kept open in a short column');
    });
  }
}
