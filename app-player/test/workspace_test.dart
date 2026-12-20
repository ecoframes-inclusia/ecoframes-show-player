// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The workspace on the screen (P5): panels shown, hidden, collapsed, maximised and resized; the
/// keys and the menu; the skin switch; and the safety rules: BLACKOUT can never be hidden, the
/// banners for hidden panels, a question before Now playing leaves the screen during a film.
library;

import 'dart:convert';
import 'dart:ui' show AppExitResponse;

import 'package:ecoframes_show_player/src/features/showlog/log_controller.dart';
import 'package:ecoframes_show_player/src/theme/skin.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

Future<void> ctrl(WidgetTester t, LogicalKeyboardKey k) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await t.sendKeyEvent(k);
  await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await t.pumpAndSettle();
}

Finder panel(PanelId p) => find.byKey(Key('panel-${p.json}'));

ScheduleAlert _missed() => ScheduleAlert(
      index: 0,
      title: 'Opening',
      planned: DateTime.utc(2026, 10, 1, 18),
      missed: true,
      reason: 'the laptop slept',
    );

void main() {
  testWidgets('the Show layout: its panels in their columns, the bar with BLACKOUT under them', (t) async {
    final h = await pumpScreen(t, playingState());
    for (final p in PanelId.values) {
      // (0.15.0: Cues, Subtitles and the Preview as their contents say)
      expect(panel(p), h.workspace.state.drawOf(p) != PanelDraw.hidden ? findsOneWidget : findsNothing, reason: p.json);
      if (!Layouts.show.isVisible(p)) expect(panel(p), findsNothing, reason: p.json);
    }
    expect(find.byKey(const Key('blackout')), findsOneWidget);
    // 0.47.0 (P13, item 20): the workspace tabs say which one is in use
    expect(find.descendant(of: find.byKey(const Key('workspace-tab-show')), matching: find.text('Show')), findsOneWidget);
    // The playlist on the left, the kit on the right, the timecode above now playing.
    expect(t.getTopLeft(panel(PanelId.playlist)).dx, lessThan(t.getTopLeft(panel(PanelId.timecode)).dx));
    expect(t.getTopLeft(panel(PanelId.kit)).dx, greaterThan(t.getTopLeft(panel(PanelId.nowPlaying)).dx));
    expect(t.getTopLeft(panel(PanelId.timecode)).dy, lessThan(t.getTopLeft(panel(PanelId.nowPlaying)).dy));
  });

  testWidgets('BLACKOUT can never be hidden: every panel hidden, a panel maximised, every layout', (t) async {
    final h = await pumpScreen(t, idleState());
    for (final p in PanelId.values) {
      if (h.workspace.state.layout.isVisible(p)) h.workspace.apply(SetPanelVisible(p, false));
    }
    await t.pump();
    expect(find.byKey(const Key('blackout')), findsOneWidget);
    expect(find.textContaining('Every panel is hidden'), findsOneWidget);
    // 0.49.0 (item 29): two taps (or a hold) act
    await t.tap(find.byKey(const Key('blackout')));
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const Key('blackout')));
    await t.pump();
    expect(h.commands.performed, [PlayerAction.blackout]);
    for (final l in NamedLayout.values) {
      h.workspace.apply(UseLayout(l));
      await t.pump();
      expect(find.byKey(const Key('blackout')), findsOneWidget, reason: l.json);
    }
    h.workspace.apply(const ToggleMaximised(PanelId.logs));
    await t.pump();
    expect(find.byKey(const Key('safety-bar')), findsOneWidget);
    expect(find.byKey(const Key('blackout')), findsOneWidget);
    // The bar is no panel: the menu cannot list it.
    expect(PanelId.values.map((p) => p.json), isNot(contains('safety')));
  });

  testWidgets('Ctrl+digit shows and hides a panel; Ctrl+0 the preview', (t) async {
    final h = await pumpScreen(t, idleState());
    await ctrl(t, LogicalKeyboardKey.digit3);
    expect(panel(PanelId.timecode), findsNothing);
    expect(find.byKey(const Key('timecode')), findsNothing);
    await ctrl(t, LogicalKeyboardKey.digit3);
    expect(panel(PanelId.timecode), findsOneWidget);
    await ctrl(t, LogicalKeyboardKey.digit7);
    expect(panel(PanelId.cues), findsOneWidget);
    await ctrl(t, LogicalKeyboardKey.numpad7);
    expect(panel(PanelId.cues), findsNothing);
    await ctrl(t, LogicalKeyboardKey.digit0);
    expect(h.workspace.layout.isVisible(PanelId.preview), isFalse);
    expect(h.commands.performed, isEmpty, reason: 'Ctrl+digit is not the jump keys 1 2 3');
  });

  testWidgets('hiding Now playing while a film is loaded asks; Esc keeps it, Enter hides it', (t) async {
    final h = await pumpScreen(t, playingState());
    await ctrl(t, LogicalKeyboardKey.digit2);
    expect(find.text('Hide Now playing during the film?'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(panel(PanelId.nowPlaying), findsOneWidget);
    // The header's buttons ask too: collapse, hide, and maximising another panel.
    for (final k in ['panel-collapse-now_playing', 'panel-hide-now_playing', 'panel-maximise-kit']) {
      await t.tap(find.byKey(Key(k)));
      await t.pumpAndSettle();
      expect(find.text('Hide Now playing during the film?'), findsOneWidget, reason: k);
      await t.tap(find.byKey(const Key('ask-no')));
      await t.pumpAndSettle();
      expect(h.workspace.state.inSight(PanelId.nowPlaying), isTrue, reason: k);
    }
    await ctrl(t, LogicalKeyboardKey.digit2);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(panel(PanelId.nowPlaying), findsNothing);
    expect(h.commands.performed, isEmpty, reason: 'Enter answered the question, it did not cue');
    // Bringing it back never asks.
    await ctrl(t, LogicalKeyboardKey.digit2);
    expect(panel(PanelId.nowPlaying), findsOneWidget);
  });

  testWidgets('without a film loaded Now playing hides without a question; B works in the question', (t) async {
    final h = await pumpScreen(t, idleState());
    await ctrl(t, LogicalKeyboardKey.digit2);
    expect(find.text('Hide Now playing during the film?'), findsNothing);
    expect(panel(PanelId.nowPlaying), findsNothing);
    await ctrl(t, LogicalKeyboardKey.digit2);
    await h.push(t, playingState());
    await ctrl(t, LogicalKeyboardKey.digit2);
    await pressB(t);
    expect(h.commands.performed, [PlayerAction.blackout]);
  });

  testWidgets('Now playing hidden: a missed start and the alarms show as banners at the top', (t) async {
    final st = timedIdleState();
    final h = await pumpScreen(
        t, PlayerState(engine: st.engine, show: st.show, showPath: st.showPath, output: st.output, selected: 0, lead: st.lead,
            alarms: const [Msg('text', 'audio: the hub card is gone')]),
        schedule: scheduleView(opening: StartStatus.missed, alerts: [_missed()], armMin: 10));
    expect(find.byKey(const Key('start-banner')), findsOneWidget);
    expect(find.byKey(const Key('attention-start')), findsNothing, reason: 'Now playing shows it itself');
    h.workspace.apply(const SetPanelVisible(PanelId.nowPlaying, false));
    await t.pump();
    expect(find.byKey(const Key('start-banner')), findsNothing);
    expect(find.byKey(const Key('attention-start')), findsOneWidget);
    expect(find.textContaining('did not start'), findsOneWidget, reason: '0.49.0 (item 18): the missed start in plain words');
    expect(find.byKey(const Key('attention-alarms')), findsOneWidget);
    expect(find.textContaining('the hub card is gone'), findsOneWidget);
    expect(find.text('Ctrl+2 shows Now playing'), findsOneWidget);
    // Collapsed or behind a maximised panel counts as hidden.
    h.workspace.apply(const SetPanelVisible(PanelId.nowPlaying, true));
    h.workspace.apply(const ToggleCollapsed(PanelId.nowPlaying));
    await t.pump();
    expect(find.byKey(const Key('attention-start')), findsOneWidget);
    h.workspace.apply(const ToggleCollapsed(PanelId.nowPlaying));
    h.workspace.apply(const ToggleMaximised(PanelId.playlist));
    await t.pump();
    expect(find.byKey(const Key('attention-start')), findsOneWidget);
  });

  testWidgets('Kit hidden: the kit offline and its alarms show as a banner', (t) async {
    final h = await pumpScreen(t, idleState(), kit: kitOffline());
    expect(find.byKey(const Key('attention-kit')), findsNothing);
    h.workspace.apply(const SetPanelVisible(PanelId.kit, false));
    await t.pump();
    expect(find.byKey(const Key('attention-kit')), findsOneWidget);
    expect(find.textContaining('INCLUSIA DID NOT ANSWER: no answer within 1.5 s (its status may be busy)'), findsOneWidget);
    h.kitViews.add(kitOnline);
    await t.pump();
    expect(find.byKey(const Key('attention-kit')), findsNothing, reason: 'online without alarms: quiet');
  });

  testWidgets('cue prompts show at the top whatever is hidden', (t) async {
    final h = await pumpScreen(t, playingState());
    h.playback.prompts = [PromptView(seq: 1, text: 'Lights down', title: 'The River Remembers', at: 'end-60', shown: fixedClock())];
    for (final p in PanelId.values) {
      h.workspace.apply(SetPanelVisible(p, false));
    }
    await t.pump();
    expect(find.byKey(const Key('prompt-banner')), findsOneWidget);
    expect(find.text('Lights down'), findsWidgets);
  });

  testWidgets('a double click on a header maximises the panel, again restores; collapse shows the header only', (t) async {
    final h = await pumpScreen(t, idleState());
    final header = find.byKey(const Key('panel-header-kit'));
    await t.tap(header);
    await t.pump(const Duration(milliseconds: 50));
    await t.tap(header);
    await t.pumpAndSettle();
    expect(h.workspace.state.maximised, PanelId.kit);
    expect(panel(PanelId.playlist), findsNothing);
    expect(t.getSize(panel(PanelId.kit)).width, greaterThan(1300));
    await t.tap(header);
    await t.pump(const Duration(milliseconds: 50));
    await t.tap(header);
    await t.pumpAndSettle();
    expect(h.workspace.state.maximised, isNull);
    expect(panel(PanelId.playlist), findsOneWidget);
    await t.tap(find.byKey(const Key('panel-collapse-timecode')));
    await t.pump();
    expect(t.getSize(panel(PanelId.timecode)).height, LayoutSizes.header);
    expect(find.byKey(const Key('timecode')), findsNothing);
  });

  testWidgets('splitters resize panels and columns, never below their minimum', (t) async {
    final h = await pumpScreen(t, idleState());
    final before = t.getSize(panel(PanelId.timecode)).height;
    await t.drag(find.byKey(const Key('row-splitter-1-1')), const Offset(0, -30));
    await t.pump();
    expect(t.getSize(panel(PanelId.timecode)).height, closeTo(before - 30, 1));
    await t.drag(find.byKey(const Key('row-splitter-1-1')), const Offset(0, -2000));
    await t.pump();
    expect(t.getSize(panel(PanelId.timecode)).height, closeTo(LayoutSizes.header + PanelId.timecode.minBody, 1));
    final left = t.getSize(panel(PanelId.playlist)).width;
    await t.drag(find.byKey(const Key('col-splitter-1')), const Offset(80, 0));
    await t.pump();
    expect(t.getSize(panel(PanelId.playlist)).width, closeTo(left + 80, 1));
    expect(h.workspace.layout.left, closeTo(400, 1));
    await t.drag(find.byKey(const Key('col-splitter-1')), const Offset(-2000, 0));
    await t.pump();
    expect(h.workspace.layout.left, LayoutSizes.minSide);
  });

  testWidgets('the Panels list: every panel with its key (0.47.0); the Workspace menu: the layouts, Reset', (t) async {
    // (the Technician level: every panel; the Operator's list has no Technician group, workspace_tabs_test)
    final h = await pumpScreen(t, idleState(), level: UserLevel.technician);
    await t.tap(find.byKey(const Key('panels-button')));
    await t.pumpAndSettle();
    for (final name in [
      'Playlist', 'Now playing', 'Timecode', 'Inclusia', 'Subtitles', 'Cues', 'Logs: the show log', //
      'Logs: the Inclusia log', 'Checks', 'Preview',
    ]) {
      await t.ensureVisible(find.text(name).last);
      expect(find.text(name), findsWidgets, reason: name);
    }
    expect(find.text('Metadata'), findsNothing, reason: '0.15.0: a line of Now playing');
    await t.ensureVisible(find.text('Ctrl+1'));
    expect(find.text('Ctrl+1'), findsOneWidget);
    await t.ensureVisible(find.text('Ctrl+0'));
    expect(find.text('Ctrl+0'), findsOneWidget);
    await t.tap(find.byKey(const Key('panels-close')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('workspace-menu')));
    await t.pumpAndSettle();
    await t.tap(find.text('Rehearsal'));
    await t.pumpAndSettle();
    expect(h.workspace.state.active, NamedLayout.rehearsal);
    expect(h.commands.performed, [PlayerAction.monitor], reason: 'Rehearsal turns the confidence monitor on');
    expect(panel(PanelId.logs), findsOneWidget);
    h.workspace.apply(const SetPanelVisible(PanelId.logs, false));
    await t.tap(find.byKey(const Key('workspace-menu')));
    await t.pumpAndSettle();
    // Reset goes back to the default, the Setup layout as built in (the decision, 2026-10-02).
    // (P9: with the kit panels the menu scrolls at 900 px.)
    await t.ensureVisible(find.text('Reset layout (Setup)'));
    await t.pumpAndSettle();
    await t.tap(find.text('Reset layout (Setup)'));
    await t.pumpAndSettle();
    expect(h.workspace.state.active, NamedLayout.setup);
    expect(h.workspace.layout, Layouts.setup);
    expect(h.workspace.state.layouts[NamedLayout.rehearsal]!.isVisible(PanelId.logs), isFalse,
        reason: 'Rehearsal keeps its change');
  });

  testWidgets('the settings (Ctrl+,): a skin chosen applies at Save (0.20.0) and is remembered', (t) async {
    final store = MemoryWorkspaceStore();
    final ws = testWorkspace(store: store);
    final h = await pumpScreen(t, idleState(), workspace: ws);
    await ctrl(t, LogicalKeyboardKey.comma);
    expect(find.text('Settings'), findsOneWidget);
    for (final n in ['Cinema', 'Studio', 'High contrast', 'Daylight']) {
      expect(find.text(n), findsOneWidget);
    }
    await t.ensureVisible(find.byKey(const Key('skin-studio')));
    await t.tap(find.byKey(const Key('skin-studio')));
    await t.pumpAndSettle();
    expect(Skin.of(t.element(find.byKey(const Key('blackout')))).id, Skins.defaultId, reason: 'at Save');
    // B still works in the settings (0.49.0, item 29: a double press).
    await pressB(t);
    expect(h.commands.performed, [PlayerAction.blackout]);
    await t.tap(find.byKey(const Key('settings-save')));
    await t.pumpAndSettle();
    expect(Skin.of(t.element(find.byKey(const Key('blackout')))).id, 'studio');
    await ws.flush();
    expect(WorkspaceState.fromJson(jsonDecode(store.text!)).skinId, 'studio');
  });

  testWidgets('the skin is chosen by keyboard: Tab reaches the skins with a visible focus ring, Enter picks, Ctrl+S saves', (t) async {
    final h = await pumpScreen(t, idleState());
    await ctrl(t, LogicalKeyboardKey.comma);
    final k = Skin.of(t.element(find.byKey(const Key('blackout'))));
    // the title, the user level's two choices (0.47.0), the three languages, 0.50.0's text size (7 sizes) and Prepare
    // this laptop: then the skins
    for (var i = 0; i < 14; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
    }
    final focused = FocusManager.instance.primaryFocus!.context!;
    final option = focused.findAncestorWidgetOfExactType<InkWell>() ?? focused.widget;
    expect((option as InkWell).key, isNotNull);
    final box = find.descendant(of: find.byKey(option.key!), matching: find.byType(Container)).first;
    final deco = t.widget<Container>(box).decoration! as BoxDecoration;
    expect((deco.border! as Border).top.color, k.c.focusRing);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    await ctrl(t, LogicalKeyboardKey.keyS);
    expect(h.workspace.state.skinId, (option.key! as ValueKey<String>).value.replaceFirst('skin-', ''));
  });

  testWidgets('the F1 sheet lists the workspace keys', (t) async {
    await pumpScreen(t, idleState());
    await t.sendKeyEvent(LogicalKeyboardKey.f1);
    await t.pumpAndSettle();
    expect(find.text('Show or hide the panel Now playing'), findsOneWidget);
    expect(find.text('Ctrl+,'), findsOneWidget);
  });

  testWidgets('tabular digits on every time: timecode, remaining, clock, countdown, playlist times', (t) async {
    await pumpScreen(t, timedIdleState(), schedule: scheduleView(armMin: 10));
    // 0.49.0 (item 18): before a timed start the Timecode panel is the waiting screen (its countdown)
    for (final key in ['timecode-countdown', 'clock', 'countdown']) {
      final f = find.byKey(Key(key));
      final w = t.widget(f);
      final style = (w is Text ? w : t.widget<Text>(find.descendant(of: f, matching: find.byType(Text)).first)).style!;
      expect(style.fontFeatures, contains(const FontFeature.tabularFigures()), reason: key);
    }
    // 0.49.0 (item 18): the playlist's time is inside its line ('starts by itself at 21:00')
    final time = find.textContaining('21:00').first;
    final ctx = t.element(time);
    expect(t.widget<Text>(time).style?.fontFeatures ?? DefaultTextStyle.of(ctx).style.fontFeatures,
        contains(const FontFeature.tabularFigures()));
  });

  testWidgets('the Show log panel: the day so far, new lines as they are written, positions left out', (t) async {
    final log = LogController(initial: [
      {'local': '20:58:01', 'type': 'app_start', 'version': '0.6.0'},
      {'local': '21:00:00', 'type': 'started', 'title': 'Opening'},
      {'local': '21:00:05', 'type': 'position', 'position': 5.0},
    ]);
    final h = await pumpScreen(t, idleState(), log: log);
    h.workspace.apply(const SetPanelVisible(PanelId.logs, true));
    await t.pumpAndSettle();
    expect(find.text('Started Opening'), findsOneWidget);
    expect(find.textContaining('position'), findsNothing);
    log.add({'local': '21:04:10', 'type': 'refused', 'action': 'next', 'reason': 'the output is locked'});
    await t.pumpAndSettle();
    expect(find.text('Refused: Next: the output is locked'), findsOneWidget);
  });

  testWidgets("BLACKOUT's words fit on the key, off and on, in every skin and both languages", (t) async {
    for (final (skin, language) in [for (final s in Skins.ids) for (final l in [LanguageChoice.en, LanguageChoice.el]) (s, l)]) {
      for (final on in [false, true]) {
        await pumpScreen(t, playingState(blackout: on), skin: skin, language: language);
        final para = t.renderObject<RenderParagraph>(
            find.descendant(of: find.byKey(const Key('blackout')), matching: find.byType(RichText)).first);
        expect(para.didExceedMaxLines, isFalse, reason: '$skin ${language.json} on=$on');
        expect(para.getMaxIntrinsicWidth(double.infinity), lessThanOrEqualTo(para.size.width + 0.5),
            reason: '$skin ${language.json} on=$on');
        final key = t.getRect(find.byKey(const Key('blackout')));
        final text = t.getRect(find.descendant(of: find.byKey(const Key('blackout')), matching: find.byType(RichText)).first);
        expect(key.left <= text.left && text.right <= key.right, isTrue, reason: '$skin ${language.json} on=$on: $text in $key');
      }
    }
  });

  testWidgets("the window's close button is Quit: it asks (0.56.5, F13: close the projector or keep it), also while a film plays",
      (t) async {
    final h = await pumpScreen(t, idleState());
    final idle = t.binding.handleRequestAppExit();
    await t.pumpAndSettle();
    expect(find.text('Quit the Show Player?'), findsOneWidget);
    await t.tap(find.byKey(const Key('quit-keep')));
    await t.pumpAndSettle();
    expect(await idle, AppExitResponse.cancel, reason: 'Quit ends the process itself');
    expect(h.commands.performed, [PlayerAction.quit]);
    await h.push(t, playingState());
    final asking = t.binding.handleRequestAppExit();
    await t.pumpAndSettle();
    expect(find.text('Quit the Show Player?'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(await asking, AppExitResponse.cancel);
    expect(h.commands.performed, [PlayerAction.quit], reason: 'Esc kept the app open');
  });
}
