// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.45.2 (P12p, our "Intermission now does not work" in 0.45.1, the rehearsal sandbox with a split show): the
/// cases where INTERMISSION NOW could seem dead. Ctrl+I with a field of the Inspector focused (the keys were off in a
/// text field); the question coming to the front (it could open under the projector's own window on the same screen);
/// a key in that projector window (Ctrl+I asks, any other key brings the operator window up); the question closing by
/// itself when the film reaches its end before the answer (a part's last seconds: its own intermission began), with
/// the reason under the transport. English and Greek words.
library;

import 'dart:async';

import 'package:ecoframes_show_player/src/features/showmode/show_mode.dart';
import 'package:ecoframes_show_player/src/l10n/strings.dart';
import 'package:ecoframes_show_player/src/l10n/strings_el.dart' show stringsFor;
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

/// Counts the requests to bring the operator window to the front.
class _Window implements WindowControl {
  int fronts = 0;

  @override
  Future<Map<String, Object?>?> apply(WindowMode m) async => {'locked': m.locked, 'fullScreen': m.fullScreen};

  @override
  Future<bool> front() async {
    fronts++;
    return true;
  }
}

/// The film that plays (it started), or [inter] running after it.
PlayerState _state({IntermissionView? inter}) => PlayerState(
      engine: readyEngine,
      show: demoShow,
      showPath: r'D:\shows\day1.show.json',
      output: inter == null ? Output.film : Output.holding,
      itemIndex: inter == null ? 1 : null,
      selected: 1,
      lastPlayed: 1,
      paused: false,
      started: inter == null,
      position: 4364.73,
      duration: 5760,
      rate: FrameRate.fps24,
      lead: computeLead(demoShow.sync, hubPresentationMs: 500),
      appliedLead: computeLead(demoShow.sync, hubPresentationMs: 500),
      media: demoMedia,
      intermission: inter,
    );

final _inter = IntermissionView(
  title: 'Intermission',
  startedUtc: fixedClock(),
  endsUtc: fixedClock().add(const Duration(minutes: 15)),
  nowUtc: fixedClock(),
  lengthS: 900,
  nextIndex: 2,
  nextTitle: 'Part 2',
);

Future<void> _ctrlI(WidgetTester t) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await t.sendKeyEvent(LogicalKeyboardKey.keyI);
  await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await t.pumpAndSettle();
}

void main() {
  const en = AppStrings();

  testWidgets('Ctrl+I with a field of the Inspector focused asks "Intermission now?" (the keys were off in a text field)', (t) async {
    final ed = FakeEditor(demoShow.copyWith(baseDir: r'D:\shows'));
    await pumpScreen(t, _state(), editor: ed, layout: NamedLayout.setup, size: const Size(1920, 1080), language: LanguageChoice.en);
    final field = find.byKey(const Key('edit-field-title'));
    expect(field, findsOneWidget);
    await t.tap(field);
    await t.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>(), isNotNull,
        reason: 'the title field has the keyboard');
    // A letter is still text there (I = the in point elsewhere).
    await t.sendKeyEvent(LogicalKeyboardKey.keyI);
    await t.pumpAndSettle();
    expect(find.text(en.intermissionNowTitle), findsNothing);
    await _ctrlI(t);
    expect(find.text(en.intermissionNowTitle), findsOneWidget);
  });

  testWidgets('the question comes to the front when it opens (the button, Ctrl+I) and so do the other questions', (t) async {
    final w = _Window();
    final h = await pumpScreen(t, _state(), showMode: true, window: w, language: LanguageChoice.en);
    final before = w.fronts;
    await t.tap(find.byKey(const Key('transport-intermissionNow')));
    await t.pumpAndSettle();
    expect(find.text(en.intermissionNowTitle), findsOneWidget);
    expect(w.fronts, greaterThan(before));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text(en.intermissionNowTitle), findsNothing);
    // Stop to black on a film that plays asks too (safety/confirm.dart): in front as well.
    final n = w.fronts;
    await t.tap(find.byKey(const Key('transport-stopToBlack')));
    await t.pumpAndSettle();
    expect(find.text(en.confirmTitle(PlayerAction.stopToBlack)), findsOneWidget);
    expect(w.fronts, greaterThan(n));
    expect(h.commands.performed, isEmpty);
  });

  testWidgets("a key in the projector's own window: Ctrl+I asks here, any other key brings this window up", (t) async {
    final w = _Window();
    final keys = StreamController<ProjectorKey>.broadcast(sync: true);
    addTearDown(keys.close);
    await pumpScreen(t, _state(), showMode: true, window: w, projectorKeys: keys.stream, language: LanguageChoice.en);
    keys.add(ProjectorKey.front);
    await t.pumpAndSettle();
    expect(w.fronts, 1);
    expect(find.text(en.intermissionNowTitle), findsNothing);
    keys.add(ProjectorKey.intermissionNow);
    await t.pumpAndSettle();
    expect(find.text(en.intermissionNowTitle), findsOneWidget);
    expect(w.fronts, greaterThanOrEqualTo(3), reason: 'the key, the action and the question');
    // A second Ctrl+I there with the question open: no second question.
    keys.add(ProjectorKey.intermissionNow);
    await t.pumpAndSettle();
    expect(find.text(en.intermissionNowTitle), findsOneWidget);
  });

  for (final lang in [LanguageChoice.en, LanguageChoice.el]) {
    testWidgets('the question closes by itself when the film reaches its end first and its intermission begins (${lang.name})', (t) async {
      final s = stringsFor(lang.name);
      final h = await pumpScreen(t, _state(), language: lang);
      await t.tap(find.byKey(const Key('transport-intermissionNow')));
      await t.pumpAndSettle();
      expect(find.text(s.intermissionNowTitle), findsOneWidget);
      // The part's end: its own intermission (the end action) is on the projector before the answer.
      await h.push(t, _state(inter: _inter));
      await t.pumpAndSettle();
      expect(find.text(s.intermissionNowTitle), findsNothing);
      expect(h.playback.message, s.intermissionNowBegan);
      expect(find.text(s.intermissionNowBegan), findsOneWidget);
      expect(h.commands.intermissionsNow, isEmpty);
      // The button is gone with the film.
      expect(find.byKey(const Key('transport-intermissionNow')), findsNothing);
    });
  }

  testWidgets('the question closes by itself when the film is stopped meanwhile (nothing changed)', (t) async {
    final h = await pumpScreen(t, _state(), language: LanguageChoice.en);
    await t.tap(find.byKey(const Key('transport-intermissionNow')));
    await t.pumpAndSettle();
    await h.push(t, idleState(output: Output.black));
    await t.pumpAndSettle();
    expect(find.text(en.intermissionNowTitle), findsNothing);
    expect(h.playback.message, en.intermissionNowGone);
    expect(h.commands.intermissionsNow, isEmpty);
  });
}
