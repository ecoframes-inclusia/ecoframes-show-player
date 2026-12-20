// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'inclusia_fixtures.dart';
import 'support.dart';

// 0.47.0 (P13): the USB input meters are the Inclusia panel's rows (0.52.0: one per version, with the language it
// carries and where it goes); the feed's note is no longer shown (a busy hub is calm: the last view stays).
void main() {
  testWidgets('a meter per version, in its row; a spare channel: no row at the Operator level, one line for the Technician', (t) async {
    await pumpScreen(t, playingState());
    for (var c = 0; c < 3; c++) {
      expect(find.byKey(Key('meter-$c')), findsOneWidget);
    }
    expect(find.descendant(of: find.byKey(const Key('kit-row-0')), matching: find.text('English')), findsOneWidget, reason: 'Cinema Original, eng: in the UI language (item 16)');
    expect(find.byKey(const Key('kit-row-3')), findsNothing, reason: 'the kids broadcast is not enabled: its channel carries nothing');
    expect(find.byKey(const Key('kit-not-used')), findsNothing, reason: 'Operator');
    expect(find.byKey(const Key('meter-feed')), findsNothing, reason: 'no feed line: polling after BUSY is calm');
  });

  testWidgets('the Technician sees the spare channel in one line, without a row', (t) async {
    await pumpScreen(t, playingState(), level: UserLevel.technician);
    expect(find.descendant(of: find.byKey(const Key('kit-not-used')), matching: find.text('Not used: USB 4')), findsOneWidget);
    expect(find.byKey(const Key('meter-3')), findsNothing);
  });

  testWidgets('a clipping channel shows CLIP in its row (steady, nothing blinks)', (t) async {
    await pumpScreen(t, playingState(), kit: inclusiaKit(channels: 4, fx: {Fx.clip}));
    expect(find.byKey(const Key('kit-row-clip-1')), findsOneWidget);
    expect(find.byKey(const Key('kit-row-clip-0')), findsNothing);
  });

  testWidgets('offline: no meters (old levels would look live), the rows stay; new levels repaint', (t) async {
    final h = await pumpScreen(t, playingState(), kit: kitOffline());
    expect(find.byKey(const Key('meter-0')), findsNothing);
    expect(find.byKey(const Key('kit-row-0')), findsOneWidget, reason: 'the last view, greyed');
    h.kitViews.add(kitOnline);
    await t.pump();
    expect(find.byKey(const Key('meter-0')), findsOneWidget);
    h.kitViews.add(KitView(
        configured: true, online: true, url: kitOnline.url, broadcasts: kitOnline.broadcasts, feed: KitFeed.events, //
        inputs: const [MeterView(ch: 0, rmsDbfs: -30, peakDbfs: -20, holdDbfs: -18)]));
    await t.pump();
    expect(find.byKey(const Key('meter-0')), findsOneWidget);
    expect(find.byKey(const Key('meter-1')), findsNothing);
  });
}
