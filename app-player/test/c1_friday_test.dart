// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.56.3 (our cards of 2026-11-18, walkthrough findings F07-F11; step C1 of the Friday fixes):
/// F08 a film that was to start by itself and was held says so over Now playing (and in the top strip when Now playing is
/// hidden), with "Space: play it anyway"; F07 one alarm per cause in plain words, mpv's own words under Details;
/// F09 the keys go back to PROGRAM when a film is cued or loaded on the projector and when the Show layout is chosen (Q
/// or a click gives them to the source viewer again); F10 PROGRAM's square button is the real Stop the film (asks as
/// Ctrl+.); F11 a click on Pause pauses at once (p15_safety_test, p12e_test; Space and K still ask). EN + EL.
library;

import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

const _card = Msg(
    'audio.no_hub_card',
    "Inclusia's USB sound card was not found: the film plays on this laptop's own sound (Windows' default output), and "
        "Inclusia, the headphones and the phones get nothing. Connect Inclusia's USB cable, then cue the film again",
    {
      'details': [
        'no audio.device in the show file and no Inclusia card by its USB ID',
        'mpv converts the audio: decoded 48000 Hz 16ch -> output 44100 Hz stereo',
      ],
    });

/// The playing state of [playingState] with [itemIndex], paused, [startHeld] and [alarms].
PlayerState _st({int itemIndex = 1, bool paused = false, StartHeld? held, List<Msg> alarms = const []}) {
  final b = playingState(paused: paused);
  return PlayerState(
    engine: b.engine,
    show: b.show,
    showPath: b.showPath,
    output: Output.film,
    itemIndex: itemIndex,
    selected: itemIndex,
    paused: paused,
    position: 0,
    duration: b.duration,
    rate: b.rate,
    lead: b.lead,
    appliedLead: b.appliedLead,
    alarms: alarms,
    startHeld: held,
  );
}

String _text(WidgetTester t, String key) => t.widget<Text>(find.byKey(Key(key))).data!;

void main() {
  group('F08: a held start says why', () {
    const held = StartHeld(title: 'The River Remembers', how: 'auto', why: _card);

    testWidgets('over Now playing: the title, why, Space plays it anyway', (t) async {
      await pumpScreen(t, _st(paused: true, held: held, alarms: const [_card]), size: const Size(1920, 1080));
      expect(find.byKey(const Key('start-banner')), findsOneWidget);
      expect(_text(t, 'banner-title'), 'The River Remembers did not start by itself');
      expect(_text(t, 'banner-body'), startsWith("The sound check found a problem: Inclusia's USB sound card was not found"));
      expect(_text(t, 'banner-keys'), 'Space: play it anyway');
    });

    testWidgets('Now playing hidden: in the top strip, with no Dismiss (it stops the show)', (t) async {
      final h = await pumpScreen(t, _st(paused: true, held: held), size: const Size(1920, 1080));
      h.workspace.apply(const SetPanelVisible(PanelId.nowPlaying, false));
      await t.pump();
      expect(find.byKey(const Key('attention-start')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('attention-start')), matching: find.text('The River Remembers did not start by itself')),
          findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('attention-start')), matching: find.byIcon(Icons.close_rounded)), findsNothing);
    });

    testWidgets('BLACKOUT with the sound off; in Greek', (t) async {
      await pumpScreen(t, _st(paused: true, held: const StartHeld(title: 'Salt', how: 'auto', why: Msg('engine.held_blackout', 'BLACKOUT with the sound off is on'))),
          size: const Size(1920, 1080), language: LanguageChoice.el);
      expect(_text(t, 'banner-title'), 'Η «Salt» δεν ξεκίνησε μόνη της');
      expect(_text(t, 'banner-body'), 'Το BLACKOUT χωρίς ήχο είναι ενεργό.');
      expect(_text(t, 'banner-keys'), startsWith('Space: παίξτε την'));
    });

    testWidgets('in Greek: the sound check', (t) async {
      await pumpScreen(t, _st(paused: true, held: held), size: const Size(1920, 1080), language: LanguageChoice.el);
      expect(_text(t, 'banner-body'), startsWith('Ο έλεγχος ήχου βρήκε πρόβλημα: Η κάρτα ήχου USB του Inclusia δεν βρέθηκε'));
    });

    testWidgets('Space plays it (a paused film: no question)', (t) async {
      final h = await pumpScreen(t, _st(paused: true, held: held), size: const Size(1920, 1080));
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(h.commands.performed, [PlayerAction.playPause]);
    });
  });

  group('F07: one alarm per cause, mpv under Details', () {
    testWidgets("the card's alarm in plain words; Details opens mpv's words", (t) async {
      final h = await pumpScreen(t, _st(alarms: const [_card]), size: const Size(1920, 1080));
      expect(find.byKey(const Key('alarm-text')), findsOneWidget);
      expect(_text(t, 'alarm-text'), startsWith("Inclusia's USB sound card was not found: the film plays on this laptop's own sound"));
      expect(find.byKey(const Key('alarm-details-text-0')), findsNothing);
      await t.tap(find.byKey(const Key('alarm-details')));
      await t.pump();
      expect(find.byKey(const Key('alarm-details-text-0')), findsOneWidget);
      expect(find.byKey(const Key('alarm-details-text-1')), findsOneWidget);
      expect(find.text('mpv converts the audio: decoded 48000 Hz 16ch -> output 44100 Hz stereo'), findsOneWidget);
      // the top strip with Now playing hidden: one alarm, its cause
      h.workspace.apply(const SetPanelVisible(PanelId.nowPlaying, false));
      await t.pump();
      expect(find.textContaining("Alarm: Inclusia's USB sound card was not found"), findsOneWidget);
    });

    testWidgets('in Greek', (t) async {
      await pumpScreen(t, _st(alarms: const [_card]), size: const Size(1920, 1080), language: LanguageChoice.el);
      expect(_text(t, 'alarm-text'), startsWith('Η κάρτα ήχου USB του Inclusia δεν βρέθηκε: η ταινία παίζει στον ήχο αυτού του φορητού'));
      expect(find.text('Λεπτομέρειες'), findsOneWidget);
    });
  });

  group('F09: the keys follow the projector', () {
    Future<Harness> screen(WidgetTester t, PlayerState st) =>
        pumpScreen(t, st, size: const Size(1920, 1080), layout: NamedLayout.setup, editor: FakeEditor(demoShow));

    testWidgets('a film cued on the projector takes the keys back to PROGRAM; Q gives them to SOURCE again; another film: back',
        (t) async {
      final h = await screen(t, idleState());
      await t.sendKeyEvent(LogicalKeyboardKey.keyT);
      await t.pump();
      expect(h.source.focus, ViewerFocus.source);
      expect(_text(t, 'keys-chip'), 'KEYS: SOURCE');
      await h.push(t, _st(paused: true));
      expect(h.source.focus, ViewerFocus.program, reason: 'a film cued on the projector');
      expect(_text(t, 'keys-chip'), 'KEYS: PROGRAM');
      expect(h.source.message?.code, 'source.keys_film');
      await t.sendKeyEvent(LogicalKeyboardKey.keyQ);
      await t.pump();
      expect(h.source.focus, ViewerFocus.source, reason: 'Q gives them to the source viewer');
      await h.push(t, _st());
      expect(h.source.focus, ViewerFocus.source, reason: 'the same film playing: the operator chose SOURCE');
      await h.push(t, _st(itemIndex: 2, paused: true));
      expect(h.source.focus, ViewerFocus.program, reason: 'the next film cued (the end action, the walkthrough at 16:09)');
    });

    testWidgets('the Show layout gives the keys to PROGRAM', (t) async {
      final h = await screen(t, idleState());
      await t.sendKeyEvent(LogicalKeyboardKey.keyT);
      await t.pump();
      expect(h.source.focus, ViewerFocus.source);
      await t.tap(find.byKey(const Key('workspace-tab-show')));
      await t.pumpAndSettle();
      expect(h.workspace.state.active, NamedLayout.show);
      expect(h.source.focus, ViewerFocus.program);
      expect(h.source.message?.code, 'source.keys_show_layout');
    });
  });

  group("F10: PROGRAM's square is Stop the film", () {
    testWidgets('it asks as Ctrl+. and stops; its tooltip says Stop the film (Ctrl+.); K stays Pause', (t) async {
      final h = await pumpScreen(t, playingState(), size: const Size(1920, 1080), layout: NamedLayout.setup);
      final b = find.byKey(const Key('program-stop'));
      expect(b, findsOneWidget);
      expect(find.byTooltip('Stop the film (Ctrl+.)'), findsWidgets);
      await t.tap(b);
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Pause the film?'), findsNothing, reason: 'no more Pause behind a Stop icon');
      // (0.56.4, D3: Keep playing is the question's default; the stop is a click)
      await t.tap(find.byKey(const Key('confirm-yes')));
      await t.pumpAndSettle();
      expect(h.commands.performed, [PlayerAction.stopToBlack]);
    });
  });
}
