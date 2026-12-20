// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.48.0 (P14, our item 10d): the ? help mode (a click explains, nothing under it acts, BLACKOUT still works),
/// the Help menu, the 2-minute tour (remembered once seen), the F1 sheet's help row; every help word in Greek.
/// `flutter test --update-goldens test/help_p14_test.dart` renews the goldens.
library;

import 'dart:io';

import 'package:ecoframes_show_player/src/features/help/help_layer.dart';
import 'package:ecoframes_show_player/src/l10n/help_strings.dart';
import 'package:ecoframes_show_player/src/l10n/help_strings_el.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'inclusia_fixtures.dart';
import 'kit_panels_test.dart' show RecKit;
import 'support.dart';

Set<String> _members(String source, String className) {
  final start = source.indexOf('class $className ');
  final body = source.substring(start);
  final end = body.indexOf('\n}\n');
  final re = RegExp(r'^  (?! |static|final|const|//|@)[A-Za-z_<>?,() ]+?\s(?:get\s+)?([a-zA-Z]\w*)\s*(?:\(|=>|\{)', multiLine: true);
  return {for (final m in re.allMatches(body.substring(0, end))) m[1]!};
}

void main() {
  test('every help word has its Greek; one tour target per step', () {
    final en = _members(File('lib/src/l10n/help_strings.dart').readAsStringSync(), 'HelpText');
    final el = _members(File('lib/src/l10n/help_strings_el.dart').readAsStringSync(), 'HelpTextEl');
    expect(en.length, greaterThan(20));
    expect(en.difference(el), isEmpty);
    expect(const HelpText().tourSteps.length, tourTargets.length);
    expect(const HelpTextEl().tourSteps.length, tourTargets.length);
    for (final p in PanelId.values) {
      expect(const HelpTextEl().panelText(p, null), isNot(const HelpText().panelText(p, null)), reason: '$p in Greek');
    }
  });

  Future<(Harness, HelpController)> pump(WidgetTester t, {LanguageChoice language = LanguageChoice.en, Size size = const Size(1920, 1080)}) async {
    final help = HelpController();
    addTearDown(help.dispose);
    final ws = testWorkspace(layout: NamedLayout.show, language: language, level: UserLevel.operator);
    final h = await pumpScreen(t, playingState(), kit: inclusiaKit(channels: 4), kitCommands: RecKit(), size: size, workspace: ws, language: language, help: help);
    await t.pumpAndSettle();
    return (h, help);
  }

  Future<void> shot(String name) => expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));

  for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
    testWidgets('$prefix? turns help on; a click on the verdict explains it and the panel', (t) async {
      final (h, help) = await pump(t, language: lang);
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.f1);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.pump();
      expect(help.on, isTrue);
      expect(find.byKey(const Key('help-banner')), findsOneWidget);
      await t.tapAt(t.getCenter(find.byKey(const Key('kit-verdict'))));
      await t.pump();
      final hp = lang == LanguageChoice.en ? const HelpText() : const HelpTextEl();
      expect(find.text(hp.topicTitle(HelpTopic.verdict)), findsOneWidget);
      expect(find.byKey(const Key('help-card-panel')), findsOneWidget, reason: 'the panel it is in, too');
      await shot('p14_${prefix}help_mode_verdict');
    });
  }

  testWidgets('in help mode a click on a button explains it and does nothing; B still blacks out; Esc leaves', (t) async {
    final (h, help) = await pump(t);
    help.enter();
    await t.pump();
    await t.tapAt(t.getCenter(find.byKey(const Key('transport-stopToBlack'))));
    await t.pump();
    expect(find.text(const HelpText().topicTitle(HelpTopic.transport)), findsOneWidget);
    expect(find.byKey(const Key('help-card-tip')), findsOneWidget, reason: "the button's own words");
    expect(h.commands.performed, isEmpty, reason: 'nothing under the click acts');
    expect(find.textContaining('The projector goes black'), findsNothing, reason: 'no question either');
    await pressB(t);
    await t.pump();
    expect(h.commands.performed, [PlayerAction.blackout]);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(help.on, isFalse);
    expect(find.byKey(const Key('help-banner')), findsNothing);
  });

  testWidgets('a click on a panel without a part of its own: what the panel is for', (t) async {
    final (_, help) = await pump(t);
    help.enter();
    await t.pump();
    final r = t.getRect(find.byKey(const Key('panel-playlist')));
    await t.tapAt(Offset(r.center.dx, r.bottom - 20));
    await t.pump();
    expect(find.text(const HelpText().panelText(PanelId.playlist, null)), findsOneWidget);
  });

  testWidgets('the Help menu: help mode, keys, the tour', (t) async {
    final (_, help) = await pump(t);
    await t.tap(find.byKey(const Key('help-menu')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('help-menu-tour')), findsOneWidget);
    await t.tap(find.byKey(const Key('help-menu-mode')));
    await t.pumpAndSettle();
    expect(help.on, isTrue);
    help.leave();
    await t.pump();
    await t.tap(find.byKey(const Key('help-menu')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('help-menu-tour')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('tour-card')), findsOneWidget);
  });

  testWidgets('the F1 sheet lists the help key', (t) async {
    await pump(t);
    await t.sendKeyEvent(LogicalKeyboardKey.f1);
    await t.pumpAndSettle();
    expect(find.text(helpModeKeyLabel), findsOneWidget);
  });

  for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
    testWidgets('${prefix}the tour: nine steps, the part lit, remembered when done', (t) async {
      final (h, help) = await pump(t, language: lang);
      help.onTourEnd = h.workspace.setTourDone;
      help.startTour();
      await t.pumpAndSettle();
      expect(find.byKey(const Key('tour-card')), findsOneWidget);
      await shot('p14_${prefix}tour_1');
      for (var i = 1; i < 6; i++) {
        await t.tap(find.byKey(const Key('tour-next')));
        await t.pumpAndSettle();
      }
      expect(help.tourStep, 5);
      await shot('p14_${prefix}tour_verdict');
      await t.tap(find.byKey(const Key('tour-back')));
      await t.pumpAndSettle();
      expect(help.tourStep, 4);
      for (var i = 0; i < 5; i++) {
        await t.tap(find.byKey(const Key('tour-next')));
        await t.pumpAndSettle();
      }
      expect(find.byKey(const Key('tour-card')), findsNothing);
      expect(h.workspace.state.tourDone, isTrue);
      expect(h.commands.performed, isEmpty, reason: 'the tour changes nothing');
    });
  }

  testWidgets('Skip ends the tour and remembers it; Esc too', (t) async {
    final (h, help) = await pump(t);
    help.onTourEnd = h.workspace.setTourDone;
    help.startTour();
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('tour-skip')));
    await t.pumpAndSettle();
    expect(help.tourStep, isNull);
    expect(h.workspace.state.tourDone, isTrue);
    expect(WorkspaceState.fromJson(h.workspace.state.toJson()).tourDone, isTrue, reason: 'kept in workspace.json');
    expect(WorkspaceState.fromJson(<String, Object?>{'format': 'show-player-workspace'}).tourDone, isFalse);
  });
}
