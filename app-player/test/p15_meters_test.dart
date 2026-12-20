// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, item 28): the Inclusia panel's bars from the laptop's own tap (the kit's localMeters), the hub's
/// meter as the small tick per channel (arrived at Inclusia); without the tap, the hub's meters as before.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

void main() {
  testWidgets('with the tap: local bars and the arrived tick; without it: the hub\'s bars', (t) async {
    final h = await pumpScreen(t, playingState(), size: const Size(1920, 1080));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('meter-0')), findsOneWidget, reason: "no tap: the hub's meters");
    expect(find.byKey(const Key('meter-local-0')), findsNothing);
    h.kit.localMeters.value = [for (var i = 0; i < 4; i++) MeterView(ch: i, peakDbfs: -6, rmsDbfs: -12)];
    await t.pump();
    expect(find.byKey(const Key('meter-local-0')), findsOneWidget);
    expect(find.byKey(const Key('meter-arrived-0')), findsOneWidget);
    h.kit.localMeters.value = null;
    await t.pump();
    expect(find.byKey(const Key('meter-local-0')), findsNothing);
  });
}
