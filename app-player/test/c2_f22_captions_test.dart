// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.56.5 (F22, our card of 2026-11-18): Captions on phones: a reader file's chip ("Reader text (for the spoken
/// subtitles): not a caption list, ...") sits on its own line under the file's name, never in the name's row (its long
/// words squeezed the name out); the per-caption "Spoken version..." is "Voice over the film (old)..." with a tooltip while
/// Settings > Spoken subtitles is on (that one makes the phones' version now). EN + EL.
library;

import 'package:ecoframes_show_player/src/features/captions/captions_section.dart';
import 'package:ecoframes_show_player/src/l10n/captions_strings.dart';
import 'package:ecoframes_show_player/src/l10n/captions_strings_el.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

void main() {
  test('the spoken button: "Voice over the film (old)" while Settings > Spoken subtitles is on, EN + EL', () {
    const en = CaptionsText(), el = CaptionsTextEl();
    expect(spokenButtonOf(en, spokenOn: false), ('Spoken version…', null));
    expect(spokenButtonOf(en, spokenOn: true).$1, 'Voice over the film (old)…');
    expect(spokenButtonOf(en, spokenOn: true).$2, contains('Settings > Spoken subtitles'));
    expect(spokenButtonOf(el, spokenOn: true).$1, 'Φωνή πάνω στην ταινία (παλιό)…');
    expect(spokenButtonOf(el, spokenOn: false).$1, el.spoken);
  });

  testWidgets("the reader's chip under the file's name; the name keeps its row", (t) async {
    await pumpScreen(t, idleState(), size: const Size(1440, 900));
    const reader = CaptionChoice(source: 'file', file: r'D:\shows\Silver_Robins_2026.ell.reader.srt', lang: 'ell', kind: 'reader', on: false);
    const full = CaptionChoice(source: 'file', file: r'D:\shows\Silver_Robins_2026.ell.srt', lang: 'ell');
    final ctx = t.element(find.byType(Scaffold).first);
    showDialog<void>(
        context: ctx,
        builder: (_) => Dialog(
            child: SizedBox(
                width: 760,
                child: SingleChildScrollView(child: CaptionsSection(item: demoShow.items.first, choices: const [reader, full], onChanged: (_) {})))));
    await t.pumpAndSettle();
    final name = find.text('Silver_Robins_2026.ell.reader.srt');
    expect(name, findsOneWidget);
    final chip = find.byKey(Key('captions-waits-${reader.id}'));
    expect(chip, findsOneWidget);
    expect(t.getTopLeft(chip).dy, greaterThanOrEqualTo(t.getBottomLeft(name).dy - 1), reason: 'under the name');
    expect(t.getTopLeft(chip).dx, greaterThan(t.getTopLeft(find.byKey(Key('captions-on-${reader.id}'))).dx), reason: 'indented with the row');
    // the name is not cut: its whole width fits
    final tp = TextPainter(text: TextSpan(text: 'Silver_Robins_2026.ell.reader.srt', style: t.widget<Text>(name).style), textDirection: TextDirection.ltr)..layout();
    expect(t.getSize(name).width, greaterThanOrEqualTo(tp.width - 1));
    // the full list has no such line; its spoken button keeps its words with Settings > Spoken subtitles off (no host)
    expect(find.byKey(Key('captions-waits-${full.id}')), findsNothing);
    expect(find.descendant(of: find.byKey(Key('captions-spoken-${full.id}')), matching: find.text('Spoken version…')), findsOneWidget);
  });
}
