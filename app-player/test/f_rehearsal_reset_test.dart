// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.0 (F, our 11-22 request): Reset after rehearsal in the Show file menu: a question first (Cancel keeps
/// everything), then the editor's [EditCommands.resetAfterRehearsal] and the words in the status line; greyed while a
/// film is loaded. EN and EL.
library;

import 'package:ecoframes_show_player/src/l10n/strings.dart';
import 'package:ecoframes_show_player/src/l10n/strings_el.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

void main() {
  testWidgets('0.57.0 Reset after rehearsal: the Show file menu, the question, the reset; greyed with a film loaded', (t) async {
    final st = idleState();
    final ed = FakeEditor(st.show);
    final h = await pumpScreen(t, st, editor: ed);
    Future<void> openIt() async {
      await t.tap(find.byKey(const Key('show-menu')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('show-menu-reset-rehearsal')));
      await t.pumpAndSettle();
    }

    await openIt();
    expect(find.text('Reset after rehearsal?'), findsOneWidget);
    expect(find.textContaining('start again from the first item'), findsOneWidget);
    await t.tap(find.byKey(const Key('ask-no')));
    await t.pumpAndSettle();
    expect(ed.rehearsalResets, 0, reason: 'Cancel keeps everything');
    await openIt();
    await t.tap(find.byKey(const Key('ask-yes')));
    await t.pumpAndSettle();
    expect(ed.rehearsalResets, 1);
    expect(h.playback.message, startsWith('Reset after rehearsal: Next cues '));
    // a film loaded: the entry is greyed (the engine refuses it too)
    await h.push(t, playingState());
    await t.tap(find.byKey(const Key('show-menu')));
    await t.pumpAndSettle();
    expect(t.widget<PopupMenuItem<Object>>(find.byKey(const Key('show-menu-reset-rehearsal'))).enabled, isFalse);
  });

  test('0.57.0 the words, EN and EL', () {
    const en = AppStrings(), el = AppStringsEl();
    expect(en.actionLabel(PlayerAction.resetRehearsal), 'Reset after rehearsal...');
    expect(el.actionLabel(PlayerAction.resetRehearsal), 'Επαναφορά μετά την πρόβα...');
    expect(en.rehearsalResetBody('Opening'), allOf(contains('(Opening)'), contains('stays missed'), contains('does not change')));
    expect(el.rehearsalResetDone('Opening'), contains('«Opening»'));
    expect(el.rehearsalResetTitle, 'Επαναφορά μετά την πρόβα;');
  });
}
