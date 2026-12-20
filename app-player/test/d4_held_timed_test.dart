// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.56.4 (D4, F29 with F08, our card of 2026-11-18): a timed start "by itself" that the sound check held (the
/// walkthrough at 17:44) says so in the big banner, in plain words, as a warning (not the GO fill): "(the film) did not start
/// by itself at 22:00 / The sound check found a problem: (the cause). Space starts it." EN + EL. The scheduler logs such a
/// start once, as started late with why (player_core scheduler_test), and the report's row says so (show_log_test).
library;

import 'package:ecoframes_show_player/src/workspace/workspace.dart' show LanguageChoice;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

const _card = Msg('audio.no_hub_card', "Inclusia's USB sound card was not found: the film plays on this laptop's own sound");
const _held = Msg('sched.auto_refused', 'did not start by itself: the audio check failed. GO by hand (Space)', {
  'why': Msg('engine.audio_failed', 'the audio check failed', {'problem': _card}),
});

String _text(WidgetTester t, String key) => t.widget<Text>(find.byKey(Key(key))).data!;

void main() {
  testWidgets('the held "by itself" start: the banner says why and that Space starts it; a warning, not the GO fill', (t) async {
    await pumpScreen(t, armedState(), schedule: scheduleView(main: StartStatus.due, mainNote: _held), size: const Size(1920, 1080));
    expect(find.byKey(const Key('start-banner')), findsOneWidget);
    expect(_text(t, 'banner-title'), endsWith('did not start by itself at 22:00'));
    expect(_text(t, 'banner-body'),
        "The sound check found a problem: Inclusia's USB sound card was not found: the film plays on this laptop's own sound. Space starts it.");
  });

  testWidgets('in Greek', (t) async {
    await pumpScreen(t, armedState(),
        schedule: scheduleView(main: StartStatus.due, mainNote: _held), size: const Size(1920, 1080), language: LanguageChoice.el);
    expect(_text(t, 'banner-title'), contains('δεν ξεκίνησε μόνη της στις 22:00'));
    expect(_text(t, 'banner-body'), startsWith('Ο έλεγχος ήχου βρήκε πρόβλημα: Η κάρτα ήχου USB του Inclusia δεν βρέθηκε'));
    expect(_text(t, 'banner-body'), endsWith('Το Space την ξεκινά.'));
  });

  testWidgets('a plain GO (nothing held) keeps its words', (t) async {
    await pumpScreen(t, armedState(), schedule: scheduleView(main: StartStatus.due), size: const Size(1920, 1080));
    expect(_text(t, 'banner-title'), startsWith('GO: '));
  });
}
