// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// 0.49.0 (P15, a request 5): the sound stall of the screening test (16:05:22-27: the position 53.08 -> 58.0
// in 5 s) on a fake clock; jitter, pauses and seeks are not stalls.
import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  final t0 = DateTime(2026, 10, 28, 16, 5, 0);
  DateTime at(double s) => t0.add(Duration(microseconds: (s * 1e6).round()));

  test("the screening test's stall: about 80 ms lost, logged once", () {
    final seen = <SoundStall>[];
    final w = StallWatch(onStall: seen.add);
    // ticks every 100 ms, film time = wall time - 31.0 (from 16:05:00 at 31.00 s ... smooth)
    for (var k = 0; k <= 300; k++) {
      final wall = k * 0.1;
      var pos = 31.0 + wall;
      if (wall >= 22.3) pos -= 0.08; // 16:05:22.3: the clock lost 80 ms and runs on from there
      w.tick(playing: true, item: 1, position: pos, at: at(wall));
    }
    expect(seen, hasLength(1));
    expect(seen.single.ms, closeTo(80, 2));
    expect(seen.single.position, closeTo(53.3, 0.2));
    expect(seen.single.toJson()['wall'], startsWith('2026-10-28T16:05:22'));
  });

  test('tick jitter up to 30 ms, a pause, a seek and the next film are not stalls', () {
    final seen = <SoundStall>[];
    final w = StallWatch(onStall: seen.add);
    for (var k = 0; k < 100; k++) {
      final wall = k * 0.1;
      final late = (k % 3) * 0.015; // the tick arrives up to 30 ms late
      w.tick(playing: true, item: 1, position: 10 + wall, at: at(wall + late));
    }
    // paused for 5 s: no ticks counted
    w.tick(playing: false, item: 1, position: 19.9, at: at(12));
    w.tick(playing: true, item: 1, position: 19.9, at: at(15));
    w.tick(playing: true, item: 1, position: 20.0, at: at(15.1));
    // a seek forward 60 s
    w.tick(playing: true, item: 1, position: 80.0, at: at(15.2));
    w.tick(playing: true, item: 1, position: 80.1, at: at(15.3));
    // the next film
    w.tick(playing: true, item: 2, position: 0, at: at(16));
    w.tick(playing: true, item: 2, position: 0.1, at: at(16.1));
    w.tick(playing: true, item: 2, position: 0.2, at: at(16.2));
    expect(seen, isEmpty);
  });

  test('0.56.5 (D16): the UI busy 300 ms (a Settings save): the positions arrive together, late: no stall, said late', () {
    final seen = <SoundStall>[];
    final late = <int>[];
    final w = StallWatch(onStall: seen.add, onLate: (ms, pos, at) => late.add(ms));
    // mpv's time-pos every 42 ms, the film = wall - 100 s; read at once, except while the isolate is busy
    var wall = 0.0;
    void fresh(int n) {
      for (var k = 0; k < n; k++) {
        wall += 0.042;
        w.tick(playing: true, item: 1, position: wall + 100, at: at(wall));
      }
    }

    fresh(50);
    for (var save = 0; save < 10; save++) {
      // busy 300 ms: the 7 positions mpv sent meanwhile are read together at its end
      final from = wall;
      wall += 0.300;
      for (var k = 1; k <= 7; k++) {
        w.tick(playing: true, item: 1, position: from + k * 0.042 + 100, at: at(wall + k * 0.0005));
      }
      fresh(100);
    }
    expect(seen, isEmpty, reason: 'the film never ran later: the lag came back at the next fresh position');
    expect(late, hasLength(10));
    expect(late.every((ms) => ms > 200 && ms <= 300), isTrue, reason: '$late');
  });

  test('0.56.5 (D16): a real stall stays: found 300 ms later, logged from where it began, with its size', () {
    final seen = <SoundStall>[];
    final late = <int>[];
    final w = StallWatch(onStall: seen.add, onLate: (ms, pos, at) => late.add(ms));
    var wall = 0.0;
    for (var k = 0; k < 400; k++) {
      wall += 0.042;
      // at 8.0 s the sound stops 150 ms (the position stands still), then runs on: the film is 150 ms later from then
      if (wall >= 8.0 && wall < 8.15) continue;
      final pos = 50 + wall - (wall >= 8.15 ? 0.15 : 0);
      w.tick(playing: true, item: 1, position: pos, at: at(wall));
    }
    expect(seen, hasLength(1));
    expect(seen.single.ms, closeTo(150, 45));
    expect(seen.single.at.difference(at(8.15)).inMilliseconds.abs(), lessThan(50));
    expect(late, isEmpty);
  });

  test('a single late tick is not a stall (it must stay)', () {
    final seen = <SoundStall>[];
    final w = StallWatch(onStall: seen.add);
    for (var k = 0; k < 30; k++) {
      final wall = k * 0.1;
      w.tick(playing: true, item: 1, position: wall, at: at(wall + (k == 15 ? 0.2 : 0)));
    }
    expect(seen, isEmpty);
  });
}
