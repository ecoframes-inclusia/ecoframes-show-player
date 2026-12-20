// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:ecoframes_show_player/src/features/schedule/schedule_card.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart' show UserLevel;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

String _text(WidgetTester t, String key) => (t.widget(find.byKey(Key(key))) as Text).data ?? '';

ScheduleAlert _missed() => ScheduleAlert(
      index: 0,
      title: 'Opening',
      planned: DateTime.utc(2026, 10, 1, 18),
      missed: true,
      reason: "the laptop's clock moved 47 min while 0.3 s passed (the laptop slept, or its clock was changed)",
    );

void main() {
  testWidgets('no timed starts: no card, no banner', (t) async {
    await pumpScreen(t, idleState());
    expect(find.byKey(const Key('schedule-card')), findsNothing);
    expect(find.byKey(const Key('start-banner')), findsNothing);
  });

  // 0.49.0 (P15, item 18): nothing plays and a timed start is ahead: the waiting screen
  testWidgets('countdown: the waiting screen: next, the title, how it starts, when it gets ready', (t) async {
    await pumpScreen(t, timedIdleState(), schedule: scheduleView(armMin: 10));
    expect(_text(t, 'start-status'), 'WAITING');
    expect(_text(t, 'countdown'), '0:12:57');
    expect(_text(t, 'waiting-title'), 'The River Remembers');
    expect(_text(t, 'waiting-how'), 'Starts by itself at 22:00');
    expect(_text(t, 'start-detail'), 'At 21:50 the film gets ready, paused; the screen keeps the holding picture.');
    expect(find.byKey(const Key('clock-check')), findsNothing, reason: "the clock's offset is the Technician's (it warns to both)");
    expect(find.byKey(const Key('waiting-lead')), findsNothing);
    expect(_text(t, 'timecode-countdown'), '0:12:57', reason: 'the Timecode panel counts down instead of dashes');
    expect(find.byKey(const Key('start-banner')), findsNothing);
  });

  testWidgets('the waiting screen at the Technician level: the lead and the clock offset', (t) async {
    await pumpScreen(t, timedIdleState(), schedule: scheduleView(armMin: 10), level: UserLevel.technician);
    expect(_text(t, 'clock-check'), 'clock: +0.12 s against gr.pool.ntp.org');
    expect(_text(t, 'waiting-lead'), startsWith('lead '));
  });

  testWidgets('armed: the film waits behind the holding picture; the playlist says so', (t) async {
    await pumpScreen(t, armedState(), schedule: scheduleView(main: StartStatus.armed));
    expect(_text(t, 'start-status'), 'ARMED');
    expect(_text(t, 'start-detail'), 'The film is ready, paused; the screen shows the holding picture.');
    expect(find.text('armed'), findsWidgets);
    expect(_text(t, 'projector-state'), 'FILM PAUSED');
  });

  testWidgets('due: GO big; Space is GO (play)', (t) async {
    final h = await pumpScreen(t, armedState(), schedule: scheduleView(main: StartStatus.due));
    expect(_text(t, 'banner-title'), 'GO: The River Remembers');
    expect(find.textContaining('Space starts it'), findsWidgets);
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pump();
    expect(h.commands.performed, [PlayerAction.playPause]);
  });

  testWidgets('missed: big, with the reason; Esc dismisses, A arms, Space would start it', (t) async {
    final h = await pumpScreen(t, timedIdleState(), schedule: scheduleView(opening: StartStatus.missed, alerts: [_missed()]));
    // 0.49.0 (P15, item 18): three short lines (what, why, the keys); the full text under Details
    expect(_text(t, 'banner-title'), 'Opening did not start at 21:00');
    expect(_text(t, 'banner-body'), contains('laptop slept'));
    expect(_text(t, 'banner-keys'), 'Space: start it now  ·  Esc: skip it');
    expect(find.byKey(const Key('banner-details-text')), findsNothing);
    await t.tap(find.byKey(const Key('banner-details')));
    await t.pump();
    expect(_text(t, 'banner-details-text'), contains('Nothing starts by itself now'));
    expect(find.text('missed'), findsOneWidget, reason: 'the playlist row');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(h.commands.performed, [PlayerAction.dismiss]);
    await t.sendKeyEvent(LogicalKeyboardKey.keyA);
    await t.pump();
    expect(h.commands.performed, [PlayerAction.dismiss, PlayerAction.toggleArm]);
  });

  testWidgets('missed while a film plays: no "Space starts it" (it would interrupt the film)', (t) async {
    await pumpScreen(t, playingState(), schedule: scheduleView(opening: StartStatus.missed, alerts: [_missed()]));
    expect(_text(t, 'banner-title'), 'Opening did not start at 21:00');
    expect(_text(t, 'banner-keys'), 'Esc: skip it (a film plays now)');
  });

  testWidgets('disarmed by a sleep with its time still ahead: big, A arms it again', (t) async {
    final a = ScheduleAlert(
      index: 1,
      title: 'The River Remembers',
      planned: DateTime.utc(2026, 10, 1, 19),
      missed: false,
      reason: 'the Show Player did not run for 4 min 10 s (the laptop slept?). It will not start by itself: A arms it again.',
    );
    await pumpScreen(t, armedState(), schedule: scheduleView(main: StartStatus.disarmed, alerts: [a], mainNote: 'disarmed: slept'));
    expect(_text(t, 'banner-title'), 'DISARMED: The River Remembers');
    expect(find.textContaining('A arms it again'), findsOneWidget);
    expect(_text(t, 'start-status'), 'DISARMED');
  });

  testWidgets('a clock that could not be checked or is off is shown in amber words', (t) async {
    final bad = ClockStatus(error: 'gr.pool.ntp.org: no answer within 2 s', checkedAt: fixedClock());
    await pumpScreen(t, timedIdleState(), schedule: scheduleView(clock: bad));
    expect(_text(t, 'clock-check'), startsWith('clock: not checked: gr.pool.ntp.org'));
  });

  testWidgets('the smallest window (1100 x 640) fits the banner and the card', (t) async {
    await pumpScreen(t, timedIdleState(),
        size: const Size(1100, 640), schedule: scheduleView(opening: StartStatus.missed, alerts: [_missed()]));
    expect(t.takeException(), isNull);
    expect(find.byKey(const Key('countdown')), findsOneWidget);
  });

  test('countdown format', () {
    expect(formatCountdown(const Duration(minutes: 14, seconds: 31, milliseconds: 200)), '0:14:32');
    expect(formatCountdown(const Duration(milliseconds: 1)), '0:00:01');
    expect(formatCountdown(Duration.zero), '+0:00');
    expect(formatCountdown(const Duration(seconds: -65)), '+1:05');
    expect(formatCountdown(const Duration(hours: 2, minutes: 3)), '2:03:00');
  });
}
