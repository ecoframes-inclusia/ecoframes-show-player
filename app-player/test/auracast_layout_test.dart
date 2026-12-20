// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The fifth built-in layout, Auracast & Wi-Fi (0.11.1, a request of 2026-10-02): for the
/// person who runs the sound broadcasts and the phones during a show, not the film. 0.15.0 (P11d):
/// the Kit panel (with the meters) and Kit setup, a compact Now playing over a large Broadcasts,
/// Transmitters, Routing and Logs on the Kit tab; no playlist.
library;

import 'dart:convert';

import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'kit_fixtures.dart';
import 'kit_panels_test.dart' show RecKit, RecReads;
import 'support.dart';

// 0.47.0 (P13): the Transmitters' boards are in the compact Auracast panel; their details panel is hidden
const _large = [PanelId.kit, PanelId.broadcasts];
const _smaller = [PanelId.routing, PanelId.kitSetup, PanelId.logs];
const _hidden = [PanelId.playlist, PanelId.timecode, PanelId.subtitles, PanelId.preview, PanelId.checks, PanelId.projector, PanelId.transmitters];

Future<void> _altDigit(WidgetTester t, LogicalKeyboardKey digit) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  await t.sendKeyEvent(digit);
  await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  await t.pumpAndSettle();
}

void main() {
  test('the panels as we asked: the sound and the phones open, the film hidden but Now playing', () {
    final l = Layouts.of(NamedLayout.auracast);
    expect(NamedLayout.auracast.json, 'auracast_wifi');
    expect(NamedLayout.fromJson('auracast_wifi'), NamedLayout.auracast);
    for (final p in [..._large, ..._smaller, PanelId.nowPlaying]) {
      expect(l.slot(p).open, isTrue, reason: p.json);
    }
    for (final p in _hidden) {
      expect(l.slot(p).visible, isFalse, reason: p.json);
    }
    expect(l.slot(PanelId.logs).activeTab, PanelTabs.kitLog, reason: 'the kit log for the sound operator');
    expect(l.where(PanelId.nowPlaying), (1, 0), reason: 'Now playing at the top of the centre');
    expect(l.slot(PanelId.cues).auto, isTrue, reason: 'cues only when there are some');
  });

  test('kept in the settings file like the others; an older file without it gets the built-in one', () {
    final s = WorkspaceState.initial()
        .apply(const UseLayout(NamedLayout.auracast))
        .apply(const ToggleCollapsed(PanelId.routing))
        .apply(Resize(Layouts.auracast.withWidths(left: 444).withCollapsed(PanelId.routing, true)));
    final back = WorkspaceState.fromJson(jsonDecode(jsonEncode(s.toJson())));
    expect(back.active, NamedLayout.auracast);
    expect(back.layout, s.layout);
    expect(back.layout.left, 444);
    expect(back.layout.slot(PanelId.routing).collapsed, isTrue);

    final older = jsonDecode(jsonEncode(s.toJson())) as Map<String, Object?>;
    older['layout'] = 'setup';
    (older['layouts']! as Map<String, Object?>).remove('auracast_wifi');
    final fromOld = WorkspaceState.fromJson(jsonDecode(jsonEncode(older)));
    expect(fromOld.layouts[NamedLayout.auracast], Layouts.auracast);
    // Reset layout takes only the default (Setup) back; this one keeps the operator's changes.
    expect(s.apply(const ResetLayout()).layouts[NamedLayout.auracast], s.layout);
  });

  for (final (lang, name) in [(LanguageChoice.en, 'Auracast & Wi-Fi'), (LanguageChoice.el, 'Auracast και Wi-Fi')]) {
    testWidgets('${lang.name}: in the Workspace menu with Alt+4; chosen from it', (t) async {
      final h = await pumpScreen(t, level: UserLevel.technician, idleState(), language: lang, layout: NamedLayout.setup);
      await t.tap(find.byKey(const Key('workspace-menu')));
      await t.pumpAndSettle();
      expect(find.text(name), findsOneWidget);
      expect(find.descendant(of: find.ancestor(of: find.text(name), matching: find.byType(Row)).first, matching: find.text('Alt+4')),
          findsOneWidget);
      // (0.18.0: the menu is longer than the screen: it scrolls to the layouts)
      await t.ensureVisible(find.text(name));
      await t.pumpAndSettle();
      await t.tap(find.text(name));
      await t.pumpAndSettle();
      expect(h.workspace.state.active, NamedLayout.auracast);
    });

    testWidgets('${lang.name}: the F1 sheet lists the layouts\' keys', (t) async {
      await pumpScreen(t, level: UserLevel.technician, idleState(), language: lang);
      await t.sendKeyEvent(LogicalKeyboardKey.f1);
      await t.pumpAndSettle();
      expect(find.text('Alt+4'), findsOneWidget);
      expect(find.textContaining(name), findsOneWidget);
    });
  }

  testWidgets('Alt+1 .. Alt+5 choose the layouts in the menu\'s order', (t) async {
    final h = await pumpScreen(t, level: UserLevel.technician, idleState(), layout: NamedLayout.setup, size: const Size(1920, 1080));
    final digits = [
      LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2, LogicalKeyboardKey.digit3, LogicalKeyboardKey.digit4, //
      LogicalKeyboardKey.digit5,
    ];
    for (final l in NamedLayout.values) {
      await _altDigit(t, digits[l.index]);
      expect(h.workspace.state.active, l);
    }
    // The plain digits (the out point's jumps) are not taken; Rehearsal turned the monitor on (0.15.0).
    expect(h.commands.performed, [PlayerAction.monitor]);
  });

  testWidgets('at 1920 x 1080 on the busy kit: the large panels larger, Now playing compact, the Wi-Fi and the cap',
      (t) async {
    final h = await pumpScreen(t, level: UserLevel.technician, playingState(),
        kit: viewOf(busyStatusJson(), busyInfoJson()),
        kitCommands: RecKit(),
        kitReads: RecReads(),
        layout: NamedLayout.auracast,
        size: const Size(1920, 1080));
    double height(PanelId p) => t.getRect(find.byKey(Key('panel-${p.json}'))).height;
    expect(height(PanelId.broadcasts), greaterThan(height(PanelId.routing)));
    expect(height(PanelId.kit), greaterThan(height(PanelId.kitSetup)));
    expect(height(PanelId.nowPlaying), lessThan(height(PanelId.broadcasts)));
    for (final p in [..._large, ..._smaller, PanelId.nowPlaying]) {
      expect(t.getRect(find.byKey(Key('panel-${p.json}'))).bottom, lessThanOrEqualTo(1080), reason: p.json);
    }
    for (final p in _hidden) {
      expect(find.byKey(Key('panel-${p.json}')), findsNothing, reason: p.json);
    }
    // Now playing: the film, its state, where it is; the kit log's tab; the meters in the Inclusia panel's rows.
    expect(find.byKey(const Key('projector-state')), findsOneWidget);
    expect(find.byKey(const Key('position')), findsOneWidget);
    expect(find.byKey(const Key('tab-body-logs-kit')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('panel-kit')), matching: find.byKey(const Key('meter-0'))), findsOneWidget);
    // 0.47.0 (P13): the Wi-Fi line: the phones against the cap (Technician); its details: the audience Wi-Fi's name.
    final kit = find.byKey(const Key('panel-kit'));
    expect(find.descendant(of: kit, matching: find.textContaining('phones 30/30')), findsOneWidget);
    await t.tap(find.byKey(const Key('kit-line-wifi')));
    await t.pumpAndSettle();
    expect(find.textContaining('Audience Wi-Fi: Σινέ Θησείο Wi-Fi'), findsOneWidget);
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    // The Auracast panel: the phones full as one chip.
    expect(find.byKey(const Key('auracast-phones-full')), findsOneWidget);
    // BLACKOUT as in every layout.
    expect(find.textContaining('BLACKOUT'), findsWidgets);
    expect(h.workspace.state.active, NamedLayout.auracast);
  });

  testWidgets('the banners for hidden panels keep working: Now playing hidden shows the alarms at the top', (t) async {
    final h = await pumpScreen(t, level: UserLevel.technician, idleState(), layout: NamedLayout.auracast, size: const Size(1920, 1080));
    h.workspace.apply(const SetPanelVisible(PanelId.nowPlaying, false));
    await h.push(
        t,
        PlayerState(
          engine: readyEngine,
          show: demoShow,
          lead: computeLead(demoShow.sync),
          alarms: const [Msg('mpv.ended', 'ENGINE STOPPED: mpv ended (pid 1234)', {'pid': 1234})],
        ));
    expect(find.byKey(const Key('attention-alarms')), findsOneWidget);
  });

  testWidgets('a show file may name it (layout: auracast_wifi)', (t) async {
    final h = await pumpScreen(t, level: UserLevel.technician, idleState(), layout: NamedLayout.setup);
    h.workspace.showOpened(r'D:\shows\sound.show.json', 'auracast_wifi');
    await t.pumpAndSettle();
    expect(h.workspace.state.active, NamedLayout.auracast);
  });
}
