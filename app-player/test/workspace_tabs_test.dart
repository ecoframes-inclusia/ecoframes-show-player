// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.47.0 (P13, our item 20): the workspaces as tabs in the title bar and the Panels list. The title bar at
/// 1920 x 1080, 1440 x 900 and 1366 x 768 (no tab cut), a changed workspace with its dot, the Panels list in English and
/// Greek at both levels, the search, a row that opens a panel, Reset this workspace with what changed.
/// `flutter test --update-goldens test/workspace_tabs_test.dart` renews the goldens.
library;

import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:ecoframes_show_player/src/workspace/workspace_tabs.dart' show workspaceTabs;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  for (final size in const [Size(1920, 1080), Size(1440, 900), Size(1366, 768)]) {
    testWidgets('the four tabs at ${size.width.round()} x ${size.height.round()}: whole, the one in use highlighted', (t) async {
      final h = await pumpScreen(t, idleState(), size: size, layout: NamedLayout.show, language: LanguageChoice.en);
      for (final l in workspaceTabs) {
        final r = t.getRect(find.byKey(Key('workspace-tab-${l.json}')));
        expect(r.right, lessThanOrEqualTo(size.width), reason: l.json);
        expect(t.getSize(find.byKey(Key('workspace-tab-${l.json}'))).width, greaterThan(20), reason: '${l.json} not cut');
      }
      expect(find.descendant(of: find.byKey(const Key('workspace-tab-show')), matching: find.text('Show')), findsOneWidget);
      expect(find.byKey(const Key('layout-name')), findsNothing, reason: 'the tabs say which one is in use');
      await t.tap(find.byKey(const Key('workspace-tab-setup')));
      await t.pumpAndSettle();
      expect(h.workspace.state.active, NamedLayout.setup);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/p13_workspace_tabs_${size.width.round()}.png'));
    });
  }

  testWidgets('a workspace changed from its default has a dot; the Panels list says what changed and resets it', (t) async {
    final h = await pumpScreen(t, idleState(), size: const Size(1920, 1080), layout: NamedLayout.show, language: LanguageChoice.en);
    expect(find.byKey(const Key('workspace-dot-show')), findsNothing);
    h.workspace.apply(const SetPanelVisible(PanelId.music, false));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('workspace-dot-show')), findsOneWidget);
    await t.tap(find.byKey(const Key('panels-button')));
    await t.pumpAndSettle();
    expect(t.widget<Text>(find.byKey(const Key('panels-changes'))).data, 'Changed: Radio / Music hidden');
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/p13_panels_changed.png'));
    await t.tap(find.byKey(const Key('panels-reset')));
    await t.pumpAndSettle();
    expect(h.workspace.layout, Layouts.show);
    expect(find.byKey(const Key('workspace-dot-show')), findsNothing);
  });

  for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
    for (final tech in [false, true]) {
      testWidgets('${prefix}the Panels list (${tech ? 'Technician' : 'Operator'}): groups, what each is for, ticks, keys', (t) async {
        await pumpScreen(t, idleState(),
            size: const Size(1920, 1080), layout: NamedLayout.show, language: lang, level: tech ? UserLevel.technician : UserLevel.operator);
        await t.tap(find.byKey(const Key('panels-button')));
        await t.pumpAndSettle();
        expect(find.byKey(const Key('panels-row-playlist')), findsOneWidget);
        expect(find.byKey(const Key('panels-row-routing')), tech ? findsOneWidget : findsNothing, reason: 'the Technician group');
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/p13_${prefix}panels_${tech ? 'tech' : 'op'}.png'));
      });
    }
  }

  testWidgets('the search finds a panel by its name or what it is for; a row opens it', (t) async {
    final h = await pumpScreen(t, idleState(), size: const Size(1920, 1080), layout: NamedLayout.show, language: LanguageChoice.en);
    await t.tap(find.byKey(const Key('panels-button')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('panels-search')), 'projector');
    await t.pump();
    expect(find.byKey(const Key('panels-row-projector')), findsOneWidget);
    expect(find.byKey(const Key('panels-row-playlist')), findsNothing);
    expect(find.byKey(const Key('panels-row-patterns')), findsOneWidget, reason: 'test pictures on the projector');
    expect(h.workspace.state.inSight(PanelId.projector), isFalse);
    await t.tap(find.byKey(const Key('panels-row-projector')));
    await t.pumpAndSettle();
    expect(h.workspace.state.inSight(PanelId.projector), isTrue);
    expect(find.bySemanticsLabel(RegExp(r'^Projector: The projector: power, picture mute, input\. Open, key Ctrl\+P$')), findsOneWidget);
  });
}
