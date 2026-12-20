// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.56.5 (F06, our card of 2026-11-18): the playlist shows one colour and one word per state, the same in every
/// skin, never colour alone: PLAYING green (edge and a light tint), CUED / PAUSED / ARMED amber, NEXT (the item that
/// starts by itself: after the loaded film whose end action plays the next one, or a timed start by itself) a blue dashed
/// edge with its reason; a held start (F08) says "waits for Play"; the selection is an outline of its own. EN + EL.
library;

import 'package:ecoframes_show_player/src/features/playlist/playlist_panel.dart' show autoChainOf, autoNextOf;
import 'package:ecoframes_show_player/src/workspace/workspace.dart' show LanguageChoice;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

/// [s] with item [id]'s end action [a].
Show _endAction(Show s, String id, EndAction a) =>
    s.copyWith(items: [for (final it in s.items) it.id == id ? it.copyWith(endAction: a) : it]);

PlayerState _on(Show show, {bool paused = false, StartHeld? held}) {
  final b = playingState(paused: paused);
  return PlayerState(
      engine: b.engine,
      show: show,
      showPath: b.showPath,
      output: Output.film,
      itemIndex: 1,
      selected: 3,
      paused: paused,
      position: paused ? 0 : 100,
      duration: b.duration,
      lead: b.lead,
      startHeld: held);
}

Finder _state(String id, String s) => find.byKey(Key('row-state-$id-$s'));
String _text(WidgetTester t, String key) => t.widget<Text>(find.byKey(Key(key))).data!;

void main() {
  testWidgets('playing: green; the next item (its end action is next): NEXT after this film; the others none', (t) async {
    final show = _endAction(demoShow, 'main', EndAction.next);
    await pumpScreen(t, _on(show), size: const Size(1920, 1080));
    expect(_state('main', 'playing'), findsOneWidget);
    expect(_state('s1', 'next'), findsOneWidget);
    expect(_text(t, 'row-next-s1'), 'next: plays by itself after this film');
    expect(_state('opening', 'none'), findsOneWidget);
    expect(_text(t, 'row-status-main'), 'playing');
  });

  testWidgets('cued (paused at its start): amber; cue_next keeps the next one waiting for GO (no NEXT mark)', (t) async {
    await pumpScreen(t, _on(demoShow, paused: true), size: const Size(1920, 1080));
    expect(_state('main', 'cued'), findsOneWidget);
    expect(find.byKey(const Key('row-next-s1')), findsNothing, reason: 'main ends with cue_next: s1 waits for GO');
  });

  testWidgets('a held start (F08): "waits for Play" in the row', (t) async {
    await pumpScreen(t, _on(demoShow, paused: true, held: const StartHeld(title: 'The River Remembers', how: 'auto', why: Msg('text', 'x'))),
        size: const Size(1920, 1080));
    expect(_text(t, 'row-status-main'), 'waits for Play');
  });

  testWidgets('a timed start by itself: NEXT at its time; Greek words', (t) async {
    await pumpScreen(t, timedIdleState(),
        schedule: scheduleView(opening: StartStatus.started, main: StartStatus.waiting), size: const Size(1920, 1080), language: LanguageChoice.el);
    expect(_state('main', 'next'), findsOneWidget);
    expect(_text(t, 'row-next-main'), 'επόμενη: παίζει μόνη της στις 22:00');
  });

  testWidgets('the selection is an outline of its own (no fill): a selected row never looks cued or playing', (t) async {
    await pumpScreen(t, _on(demoShow), size: const Size(1920, 1080));
    final sel = t.widget<Container>(find.descendant(of: _state('s2', 'none'), matching: find.byType(Container)).first);
    expect(sel.foregroundDecoration, isNotNull, reason: 's2 (index 3) is selected');
    expect((sel.decoration! as BoxDecoration).color, Colors.transparent, reason: 'no selection fill');
    final other = t.widget<Container>(find.descendant(of: _state('s1', 'none'), matching: find.byType(Container)).first);
    expect(other.foregroundDecoration, isNull);
  });

  test('autoNextOf: after a film whose end action is next; not after the last item; a timed start by itself', () {
    final show = _endAction(demoShow, 'main', EndAction.next);
    expect(autoNextOf(_on(show), null)?.index, 2);
    expect(autoNextOf(_on(demoShow), null), isNull, reason: 'cue_next waits for GO');
    expect(autoNextOf(timedIdleState(), scheduleView(opening: StartStatus.started, main: StartStatus.waiting))?.at, '22:00');
  });

  // 0.57.0 (J, our word of 2026-11-22): the dashed edge goes on through every item that plays by itself
  test('autoChainOf: next ends go on, the first other end stops it (that item included), the last item ends it', () {
    // main next -> s1 next -> s2 holding: s1 and s2 play by themselves, close waits for GO
    expect(autoChainOf(_on(_endAction(demoShow, 'main', EndAction.next)), null), [2, 3]);
    // every end next: to the last item
    var all = demoShow;
    for (final id in ['main', 's1', 's2', 'close']) {
      all = _endAction(all, id, EndAction.next);
    }
    expect(autoChainOf(_on(all), null), [2, 3, 4]);
    // s1 cue_next: s1 alone (s2 waits for GO)
    expect(autoChainOf(_on(_endAction(_endAction(demoShow, 'main', EndAction.next), 's1', EndAction.cueNext)), null), [2]);
    // nothing by itself: empty
    expect(autoChainOf(_on(demoShow), null), isEmpty);
    // a timed start by itself first: main (cue_next) alone
    final timed = scheduleView(opening: StartStatus.started, main: StartStatus.waiting);
    expect(autoChainOf(timedIdleState(), timed), [1]);
    // ... and its chain when its end is next
    final st = timedIdleState();
    final mainNext = PlayerState(
        engine: st.engine,
        show: _endAction(st.show, 'main', EndAction.next),
        showPath: st.showPath,
        output: st.output,
        selected: st.selected,
        lastPlayed: st.lastPlayed,
        lead: st.lead);
    expect(autoChainOf(mainNext, timed), [1, 2, 3]);
  });

  testWidgets('J: the rows after NEXT that play by themselves get the dashed edge too, without words; the chain ends there',
      (t) async {
    final show = _endAction(demoShow, 'main', EndAction.next);
    await pumpScreen(t, _on(show), size: const Size(1920, 1080));
    expect(_state('s1', 'next'), findsOneWidget);
    expect(_text(t, 'row-next-s1'), 'next: plays by itself after this film');
    expect(_state('s2', 'chain'), findsOneWidget, reason: 's1 ends with next: s2 plays by itself after it');
    expect(find.byKey(const Key('row-next-s2')), findsNothing, reason: 'only the first row has words');
    expect(_state('close', 'none'), findsOneWidget, reason: 's2 ends with holding: close waits for GO');
  });
}
