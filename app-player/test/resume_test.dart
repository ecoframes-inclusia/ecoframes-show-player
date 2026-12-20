// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

void main() {
  testWidgets('after a restart: RESUME? big, with the logged position; R resumes, Esc declines', (t) async {
    final h = await pumpScreen(t, idleState());
    h.playback.resumeOffer = ResumePoint(
        index: 1, id: 'main', title: 'The River Remembers', position: 4364.7, at: DateTime.utc(2026, 10, 1, 18, 46, 58));
    await t.pump();
    expect((t.widget(find.byKey(const Key('banner-title'))) as Text).data, 'RESUME? The River Remembers');
    expect(find.textContaining('It was at 1:12:44'), findsOneWidget);
    expect(find.textContaining('logged at 21:46:58'), findsOneWidget);
    expect(find.textContaining('BLACKOUT on'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.keyR);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(h.commands.performed, [PlayerAction.resume, PlayerAction.dismiss]);
  });

  testWidgets('the resume offer comes before a timed-start alert', (t) async {
    final h = await pumpScreen(t, timedIdleState(), schedule: scheduleView(opening: StartStatus.missed, alerts: [
      ScheduleAlert(index: 0, title: 'Opening', planned: DateTime.utc(2026, 10, 1, 18), missed: true, reason: 'slept'),
    ]));
    expect((t.widget(find.byKey(const Key('banner-title'))) as Text).data, 'Opening did not start at 21:00', reason: '0.49.0 (item 18): the missed start in plain words');
    h.playback.resumeOffer = ResumePoint(index: 1, id: 'main', title: 'The River Remembers', position: 60, at: DateTime.utc(2026, 10, 1, 18, 40));
    await t.pump();
    expect((t.widget(find.byKey(const Key('banner-title'))) as Text).data, 'RESUME? The River Remembers');
  });
}
