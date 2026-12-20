// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.56.2 (F01, our card of 2026-11-18; walkthrough finding F01): the warning strips at the top have a Dismiss (x)
/// button, "until the player restarts". A dismissed strip comes back by itself when a problem it did not hold appears (a
/// new alarm) or when its condition clears and then returns (the projector connected, then lost again). The strips that
/// stop a show have no Dismiss button: the start banner (a missed start), Inclusia lost while a film is on the projector,
/// the projector's window minimized with a film. Keyboard (focus, Enter) and the screen reader (the button's name), EN +
/// EL. The pre-show checks never read the dismissals (the strip's own state).
library;

import 'package:ecoframes_show_player/src/app/attention.dart';
import 'package:ecoframes_show_player/src/features/shortcuts/key_map.dart';
import 'package:ecoframes_show_player/src/l10n/strings.dart';
import 'package:ecoframes_show_player/src/l10n/strings_el.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

const _en = AppStrings();

final _oneScreenNote = placeProjector(const ProjectorConfig(screen: 1), [
  const DisplayInfo(index: 0, device: r'\\.\DISPLAY1', left: 0, top: 0, right: 1920, bottom: 1080, primary: true),
]).note;

/// The idle (or, [film], playing) state with [alarms] and, [oneScreen], the projector's window on this screen.
PlayerState _state({bool film = false, bool oneScreen = false, bool minimized = false, List<Msg> alarms = const []}) {
  final b = film ? playingState() : idleState();
  return PlayerState(
    engine: b.engine,
    show: b.show,
    showPath: b.showPath,
    output: b.output,
    itemIndex: b.itemIndex,
    selected: b.selected,
    lead: b.lead,
    alarms: alarms,
    projectorFullScreen: false,
    projectorOneScreen: oneScreen,
    projectorMinimized: minimized,
    projectorNote: oneScreen ? _oneScreenNote : null,
  );
}

Finder _strip(String id) => find.byKey(Key('attention-$id'));
Finder _x(String id) => find.byKey(Key('attention-dismiss-$id'));

void main() {
  setUp(attentionDismissals.reset);
  tearDown(attentionDismissals.reset);

  testWidgets('one display: the strip has a Dismiss button; dismissed it stays away; the projector connected then lost again: back',
      (t) async {
    final h = await pumpScreen(t, _state(oneScreen: true));
    expect(_strip('projector-window'), findsOneWidget);
    expect(find.textContaining('Windows has one display'), findsOneWidget);
    expect(_x('projector-window'), findsOneWidget);
    expect(find.byTooltip(_en.stripDismiss), findsOneWidget, reason: 'the button says what it does (its screen-reader name)');
    await t.tap(_x('projector-window'));
    await t.pump();
    expect(_strip('projector-window'), findsNothing, reason: 'dismissed');
    // the same condition again (any state change): still away, until the player restarts
    await h.push(t, _state(oneScreen: true));
    expect(_strip('projector-window'), findsNothing);
    // the projector connected (the condition clears), then lost again: a new problem, shown
    await h.push(t, _state());
    expect(_strip('projector-window'), findsNothing);
    await h.push(t, _state(oneScreen: true));
    expect(_strip('projector-window'), findsOneWidget, reason: 'the projector was lost again: never hidden');
  });

  testWidgets('the alarms strip: dismissed; a new alarm brings it back; all clear then one again: back', (t) async {
    const a = Msg('text', 'mpv converts the audio: decoded 48000 Hz');
    const b = Msg('text', 'audio: the hub card is gone');
    final h = await pumpScreen(t, _state(alarms: const [a]));
    h.workspace.apply(const SetPanelVisible(PanelId.nowPlaying, false));
    await t.pump();
    expect(_strip('alarms'), findsOneWidget);
    await t.tap(_x('alarms'));
    await t.pump();
    expect(_strip('alarms'), findsNothing);
    await h.push(t, _state(alarms: const [a, b]));
    expect(_strip('alarms'), findsOneWidget, reason: 'a new alarm is never hidden');
    expect(find.textContaining('the hub card is gone'), findsOneWidget);
    await t.tap(_x('alarms'));
    await t.pump();
    expect(_strip('alarms'), findsNothing);
    await h.push(t, _state());
    await h.push(t, _state(alarms: const [a]));
    expect(_strip('alarms'), findsOneWidget, reason: 'cleared, then back');
  });

  testWidgets('strips that stop a show have no Dismiss button: a missed start; Inclusia lost during a film; the window minimized with a film',
      (t) async {
    final st = timedIdleState();
    final h = await pumpScreen(
        t, PlayerState(engine: st.engine, show: st.show, showPath: st.showPath, output: st.output, selected: 0, lead: st.lead),
        kit: kitOffline(),
        schedule: scheduleView(opening: StartStatus.missed, armMin: 10, alerts: [
          ScheduleAlert(index: 0, title: 'Opening', planned: DateTime.utc(2026, 10, 1, 18), missed: true, reason: 'the laptop slept'),
        ]));
    h.workspace.apply(const SetPanelVisible(PanelId.nowPlaying, false));
    h.workspace.apply(const SetPanelVisible(PanelId.kit, false));
    await t.pump();
    expect(find.byKey(const Key('attention-start')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('attention-start')), matching: find.byIcon(Icons.close_rounded)), findsNothing,
        reason: 'a missed start stops the show');
    // Inclusia offline without a film: a warning that can be dismissed
    expect(_strip('kit'), findsOneWidget);
    expect(_x('kit'), findsOneWidget);
    // during a film: it stops the show, no button, and a dismissal made before does not hide it
    await t.tap(_x('kit'));
    await t.pump();
    expect(_strip('kit'), findsNothing);
    await h.push(t, _state(film: true, minimized: true));
    expect(_strip('kit'), findsOneWidget, reason: 'Inclusia lost during a film is never hidden');
    expect(_x('kit'), findsNothing);
    expect(_strip('projector-minimized'), findsOneWidget);
    expect(_x('projector-minimized'), findsNothing, reason: 'the audience may see the desktop');
    // without a film the minimized window is a warning that can be dismissed
    await h.push(t, _state(minimized: true));
    expect(_x('projector-minimized'), findsOneWidget);
  });

  testWidgets('keyboard: Shift+Esc dismisses every warning shown (never a strip that stops a show); the screen reader reads the name',
      (t) async {
    final sem = t.ensureSemantics();
    const a = Msg('text', 'mpv converts the audio: decoded 48000 Hz');
    final h = await pumpScreen(t, _state(film: true, oneScreen: true, alarms: const [a]), kit: kitOffline());
    h.workspace.apply(const SetPanelVisible(PanelId.nowPlaying, false));
    h.workspace.apply(const SetPanelVisible(PanelId.kit, false));
    await t.pump();
    expect(find.bySemanticsLabel(RegExp('^${RegExp.escape(_en.stripDismiss)}')), findsNWidgets(2), reason: 'the alarms and the one display');
    expect(keyLabel(PlayerAction.dismissWarnings), 'Shift+Esc');
    expect(t.widget<IconButton>(_x('projector-window')).focusNode, isNull);
    expect(find.ancestor(of: _x('projector-window'), matching: find.byType(ExcludeFocus)), findsWidgets,
        reason: 'as every button of the main screen: no focus, so Space and Enter keep their meaning');
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.pump();
    expect(_strip('projector-window'), findsNothing);
    expect(_strip('alarms'), findsNothing);
    expect(_strip('kit'), findsOneWidget, reason: 'Inclusia lost during a film stays');
    expect(attentionDismissals.ids, {'projector-window', 'alarms'});
    expect(h.commands.performed, isEmpty, reason: 'Shift+Esc reached no engine command (Esc would)');
    sem.dispose();
  });

  testWidgets('in Greek: the button says it in Greek; the words of both languages', (t) async {
    await pumpScreen(t, _state(oneScreen: true), language: LanguageChoice.el);
    const el = AppStringsEl();
    expect(find.byTooltip(el.stripDismiss), findsOneWidget);
    expect(el.stripDismiss, isNot(_en.stripDismiss));
    expect(el.stripDismissed, contains('ξανά'));
    expect(_en.stripDismissed, contains('pre-show checks still list it'));
  });
}
