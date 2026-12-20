// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Golden screenshots of the kit inside the player (P9): each new panel maximised on the busy kit
/// (the routing check's findings, a live route, a clipping broadcast, the hub full of phones, an S31
/// without its link), in English and Greek; Kit tools in show mode with a request waiting for a tap on
/// the hub; a panel with the kit offline; the Setup layout with the kit panels at the festival
/// laptop's 1920 x 1080. `flutter test --update-goldens test/kit_panels_golden_test.dart` renews them.
@Tags(['golden'])
library;

import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'kit_fixtures.dart';
import 'kit_panels_test.dart' show RecKit, RecReads;
import 'kit_profiles_test.dart' show cinemaIni, eightIni, logLines;
import 'support.dart';

void main() {
  Future<void> shot(WidgetTester t, String name) async {
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
  }

  Future<void> panel(WidgetTester t, PanelId p, String name,
      {KitView? kit, LanguageChoice language = LanguageChoice.en, Future<void> Function()? then, String? tab}) async {
    final h = await pumpScreen(t, level: UserLevel.technician, idleState(),
        kit: kit ?? viewOf(busyStatusJson(), busyInfoJson()),
        kitCommands: RecKit(),
        kitReads: RecReads(files: {'cinema.ini': cinemaIni, 'eight.ini': eightIni, 'show-player.ini': cinemaIni}, lines: logLines),
        layout: NamedLayout.setup,
        language: language);
    if (tab != null) h.workspace.apply(SetPanelTab(p, tab));
    h.workspace.apply(ToggleMaximised(p));
    await t.pumpAndSettle();
    if (then != null) await then();
    await shot(t, name);
  }

  for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
    testWidgets('${prefix}broadcasts', (t) => panel(t, PanelId.broadcasts, '${prefix}p9_broadcasts', language: lang));
    testWidgets('${prefix}routing', (t) => panel(t, PanelId.routing, '${prefix}p9_routing', language: lang));
    // P11s: the loaded film's planned names and their state (the guide's section 21)
    testWidgets('${prefix}broadcasts with the planned names', (t) async {
      final h = await pumpScreen(t, level: UserLevel.technician, idleState(),
          kit: viewOf(busyStatusJson(), busyInfoJson()), kitCommands: RecKit(), kitReads: RecReads(), layout: NamedLayout.setup, language: lang);
      h.workspace.apply(const ToggleMaximised(PanelId.broadcasts));
      h.kit.setPlanned(demoNamesPlan);
      await t.pumpAndSettle();
      await shot(t, '${prefix}p11s_planned_names');
    });
    testWidgets('${prefix}transmitters', (t) => panel(t, PanelId.transmitters, '${prefix}p9_transmitters', language: lang));
    testWidgets('${prefix}kit tools', (t) => panel(t, PanelId.kitSetup, '${prefix}p9_kit_tools', language: lang));
    testWidgets('${prefix}profiles', (t) => panel(t, PanelId.kitSetup, tab: PanelTabs.profiles, '${prefix}p9_profiles', language: lang));
    testWidgets('${prefix}the profile editor, a file for the other card',
        (t) => panel(t, PanelId.kitSetup, tab: PanelTabs.profiles, '${prefix}p9_profile_editor', language: lang, then: () async {
              await t.tap(find.byKey(const Key('profile-open-eight.ini')));
              await t.pumpAndSettle();
            }));
    testWidgets('${prefix}kit log', (t) => panel(t, PanelId.logs, tab: PanelTabs.kitLog, '${prefix}p9_kit_log', language: lang));
    testWidgets('${prefix}the Setup layout at 1920 x 1080 with the kit panels', (t) async {
      await pumpScreen(t, level: UserLevel.technician, playingState(),
          kitCommands: RecKit(), kitReads: RecReads(), layout: NamedLayout.setup, language: lang, size: const Size(1920, 1080));
      await shot(t, '${prefix}p9_setup');
    });
  }

  testWidgets('kit tools in show mode, leaving it waits for a tap on the hub (api_sim)', (t) async {
    await panel(t, PanelId.kitSetup, 'p9_kit_tools_show',
        kit: viewOf(busyStatusJson(show: true)..['simulated'] = true, busyInfoJson(simulated: true)));
  });

  testWidgets("the profile editor's INI text with the hub's refusal", (t) async {
    await panel(t, PanelId.kitSetup, tab: PanelTabs.profiles, 'p9_profile_editor_text', then: () async {
      await t.tap(find.byKey(const Key('profile-open-cinema.ini')));
      await t.pumpAndSettle();
      await t.tap(find.text('INI text').first);
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('pe-text')), cinemaIni.replaceFirst('lang = eng', 'lang = english'));
      await t.pumpAndSettle();
    });
  });

  testWidgets('routing with the kit offline: the last status greyed', (t) async {
    await panel(t, PanelId.routing, 'p9_routing_offline', kit: viewOf(busyStatusJson(), busyInfoJson(), online: false));
  });
}
