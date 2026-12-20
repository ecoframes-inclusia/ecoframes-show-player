// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:ecoframes_show_player/src/features/playback/timeline_bar.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

void main() {
  test('the marks of the loaded film: in, out, cues by film time; the next timed start projected onto it', () {
    final p = withPoints();
    final item = p.show.items[1].copyWith(cues: [
      Cue(at: CueAt.tryParse('start+60')!, prompt: 'Doors', json: const {}),
      Cue(at: CueAt.tryParse('end-30')!, prompt: 'Lights', json: const {}),
      Cue(at: CueAt.tryParse('start-300')!, prompt: 'Before', json: const {}),
    ]);
    final st = PlayerState(
        engine: p.engine, show: p.show.withItem(1, item), output: Output.film, itemIndex: 1, position: 4364.73, duration: 5760,
        lead: p.lead, outActive: 5700, paused: false);
    // The next timed start (item 2) 600 s from now: at 4964.73 s of this film, before its out point.
    final next = TimedStart(index: 2, id: 's1', title: 'Short 1: Salt', planned: DateTime.utc(2026, 10, 1, 19),
        mode: StartMode.go, status: StartStatus.waiting, remaining: const Duration(seconds: 600));
    final m = TimelineMarks.of(st, next: next)!;
    expect(m.duration, 5760);
    expect(m.inS, 5);
    expect(m.outS, 5700);
    expect(m.cues, [65, 5670], reason: 'start-300 is wall-clock time before a timed start: not on the film');
    expect(m.nextStart, closeTo(4964.73, 1e-6));
    expect(m.nextStartLabel, 'Short 1: Salt');
    // After the out point it is not on this film's bar; nor is the loaded item's own start.
    final late = TimedStart(index: 2, id: 's1', title: 'x', planned: DateTime.utc(2026, 10, 1, 19), mode: StartMode.go,
        status: StartStatus.waiting, remaining: const Duration(hours: 1));
    expect(TimelineMarks.of(st, next: late)!.nextStart, isNull);
    final own = TimedStart(index: 1, id: 'main', title: 'x', planned: DateTime.utc(2026, 10, 1, 19), mode: StartMode.go,
        status: StartStatus.waiting, remaining: const Duration(seconds: 10));
    expect(TimelineMarks.of(st, next: own)!.nextStart, isNull);
    expect(TimelineMarks.of(idleState()), isNull);
  });

  testWidgets('the timeline says what it shows to a screen reader', (t) async {
    await pumpScreen(t, withPoints());
    final label = t.getSemantics(find.byKey(const Key('timeline'))).label;
    expect(label, contains('Film timeline: 1:12:44 of 1:36:00'));
    expect(label, contains('in point 0:00:05'));
    expect(label, contains('out point 1:35:00'));
  });
}
