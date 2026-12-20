// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.0 (E, our 14:19 request): the show file changed on the disk while the player has it open: a warning line
/// over the workspace says so with Reload (the editor's [EditCommands.reloadShow]); a refusal (the film's item gone from
/// the file) is said in the status line, the film keeps playing. EN and EL.
library;

import 'package:ecoframes_show_player/src/l10n/strings.dart';
import 'package:ecoframes_show_player/src/l10n/strings_el.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

void main() {
  testWidgets('0.57.0 the show file changed on the disk: the warning with Reload, while a film plays', (t) async {
    final st = playingState();
    final ed = FakeEditor(st.show);
    final h = await pumpScreen(t, st, editor: ed);
    expect(find.byKey(const Key('attention-show-disk')), findsNothing);
    h.playback.showFileChanged = true;
    await t.pumpAndSettle();
    expect(find.byKey(const Key('attention-show-disk')), findsOneWidget);
    expect(find.textContaining('The show file changed on disk'), findsOneWidget);
    expect(find.textContaining('the film on the projector keeps playing'), findsOneWidget);
    await t.tap(find.byKey(const Key('attention-show-reload')));
    await t.pumpAndSettle();
    expect(ed.reloads, 1);
    expect(h.commands.performed, isEmpty, reason: 'nothing stops the film');
    h.playback.showFileChanged = false;
    await t.pumpAndSettle();
    expect(find.byKey(const Key('attention-show-disk')), findsNothing);
  });

  testWidgets('0.57.0 the words, EN and EL', (t) async {
    const en = AppStrings(), el = AppStringsEl();
    expect(en.showReloaded('Naza', outputsKept: true), allOf(contains('Naza keeps playing'), contains('after the film')));
    expect(el.showFileReload, 'Επαναφόρτωση');
    expect(el.showFileChangedOnDisk(false), contains('άλλαξε στον δίσκο'));
    expect(ShowDisk.keptAside(r'D:\shows\day1.show.json', r'D:\shows\day1.show.player-144005.json').en,
        contains('day1.show.player-144005.json'));
  });
}
