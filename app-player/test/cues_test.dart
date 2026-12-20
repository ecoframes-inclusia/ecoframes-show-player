// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Cues on the screen (P4): the prompt banner (the oldest first, how many more, D acknowledges it,
/// also with the Done button), the loaded film's cue line. A golden of a prompt during a film.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

final _prompts = [
  PromptView(seq: 1, text: 'House lights down', title: 'The River Remembers', at: 'start', shown: fixedClock()),
  PromptView(seq: 2, text: 'Doors close', title: 'Short 1: Salt', at: 'start-5:00', shown: fixedClock()),
];

/// The main feature with three cues.
PlayerState _withCues() {
  final p = playingState();
  final show = ShowFile.parse('''{"format": "ecoframes-show", "version": 1,
    "cue_targets": {"lights": {"address": "192.168.1.50", "port": 8000}},
    "items": [{"id": "x", "film": "x.mkv", "cues": [
      {"at": "start", "osc": {"target": "lights", "path": "/house/down"}},
      {"at": "end-60", "prompt": "Ushers to the doors"},
      {"at": "end", "osc": {"target": "lights", "path": "/house/up"}}]}]}''');
  final item = p.show.items[1];
  final cued = ShowItem(id: item.id, title: item.title, film: item.film, endAction: item.endAction, cues: show.items[0].cues);
  return withShow(p, p.show.withItem(1, cued));
}

void main() {
  testWidgets('a prompt: big, the oldest first, how many more; D acknowledges it', (t) async {
    final h = await pumpScreen(t, playingState());
    h.playback.prompts = _prompts;
    await t.pump();
    expect(find.byKey(const Key('prompt-banner')), findsOneWidget);
    expect(find.text('House lights down'), findsOneWidget);
    expect(find.textContaining('The River Remembers, at start, since 21:47:03  ·  1 more after this one'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.keyD);
    await t.pumpAndSettle();
    expect(h.commands.performed, [PlayerAction.ackPrompt], reason: 'never asks, even while a film plays');
  });

  testWidgets('the Done button does the same; no prompt: no banner', (t) async {
    final h = await pumpScreen(t, playingState());
    expect(find.byKey(const Key('prompt-banner')), findsNothing);
    h.playback.prompts = _prompts.take(1).toList();
    await t.pump();
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    expect(h.commands.performed, [PlayerAction.ackPrompt]);
  });

  testWidgets('the loaded film\'s cues in one line under the lead', (t) async {
    await pumpScreen(t, _withCues());
    expect(find.text('cues: 2 OSC, 1 prompt (start, end-60, end)'), findsOneWidget);
  });

  testWidgets('golden: a cue prompt during a film', (t) async {
    final h = await pumpScreen(t, _withCues());
    h.playback.prompts = _prompts;
    await t.pump();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/cue_prompt.png'));
  }, tags: ['golden']);
}
