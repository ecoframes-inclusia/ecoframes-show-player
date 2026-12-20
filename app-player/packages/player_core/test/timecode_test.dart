// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  group('frameAt and format', () {
    test('25 fps', () {
      const r = FrameRate.fps25;
      expect(Timecode.ofSeconds(0, r), '00:00:00:00');
      expect(Timecode.ofSeconds(0.04, r), '00:00:00:01');
      expect(Timecode.ofSeconds(0.0399, r), '00:00:00:00');
      expect(Timecode.ofSeconds(0.84, r), '00:00:00:21', reason: '0.84 * 25 is 20.9999...: the slack makes it 21');
      expect(Timecode.ofSeconds(0.999, r), '00:00:00:24');
      expect(Timecode.ofSeconds(1.0, r), '00:00:01:00');
      expect(Timecode.ofSeconds(3600, r), '01:00:00:00');
      expect(Timecode.ofSeconds(36000 + 59 * 60 + 59 + 24 / 25, r), '10:59:59:24');
    });

    test('24 and 30 fps', () {
      expect(Timecode.ofSeconds(1 / 24 * 23, FrameRate.fps24), '00:00:00:23');
      expect(Timecode.ofSeconds(1.0, FrameRate.fps24), '00:00:01:00');
      expect(Timecode.ofSeconds(59.99, FrameRate.fps30), '00:00:59:29');
      expect(Timecode.ofSeconds(7200, FrameRate.fps30), '02:00:00:00');
    });

    test('23.976 counts 24 labels per second of film time, non-drop', () {
      const r = FrameRate.fps23976;
      // Frame 24 starts at 24 * 1001 / 24000 = 1.001 s.
      expect(Timecode.ofSeconds(1.0, r), '00:00:00:23');
      expect(Timecode.ofSeconds(1.001, r), '00:00:01:00');
      // One hour of timecode is 86400 frames = 3603.6 s of real time.
      expect(Timecode.ofSeconds(3603.6, r), '01:00:00:00');
      expect(Timecode.ofSeconds(3600, r), '00:59:56:09'); // frame 86313.69 -> 86313
      expect(Timecode.frameAt(Timecode.secondsOf(123456, r), r), 123456);
    });

    test('29.97 non-drop', () {
      const r = FrameRate.fps2997;
      expect(Timecode.ofSeconds(1.001, r), '00:00:01:00');
      expect(Timecode.ofSeconds(1.0, r), '00:00:00:29');
      expect(Timecode.ofSeconds(3603.6, r), '01:00:00:00');
    });

    test('every frame start maps to its own frame (float slack) for every rate', () {
      for (final r in FrameRate.all) {
        for (final f in [0, 1, 2, 23, 24, 25, 29, 30, 1001, 86399, 86400, 2159999]) {
          expect(Timecode.frameAt(Timecode.secondsOf(f, r), r), f, reason: '$r frame $f');
        }
      }
    });

    test('negative and NaN times are frame 0', () {
      expect(Timecode.frameAt(-1, FrameRate.fps25), 0);
      expect(Timecode.frameAt(double.nan, FrameRate.fps25), 0);
    });
  });

  test('fromFps snaps container rates', () {
    expect(FrameRate.fromFps(23.976025), FrameRate.fps23976);
    expect(FrameRate.fromFps(23.976), FrameRate.fps23976);
    expect(FrameRate.fromFps(24.0), FrameRate.fps24);
    expect(FrameRate.fromFps(25), FrameRate.fps25);
    expect(FrameRate.fromFps(29.97003), FrameRate.fps2997);
    expect(FrameRate.fromFps(30), FrameRate.fps30);
    expect(FrameRate.fromFps(50), FrameRate.fps50);
    expect(FrameRate.fromFps(12.5), isNull);
  });

  test('parse', () {
    expect(Timecode.parse('01:00:00:00', FrameRate.fps25), 90000);
    expect(Timecode.parse('00:00:01:24', FrameRate.fps25), 49);
    expect(Timecode.parse('00:00:01;29', FrameRate.fps2997), 59);
    expect(Timecode.parse('00:00:01:25', FrameRate.fps25), isNull);
    expect(Timecode.parse('0:00:01:00', FrameRate.fps25), isNull);
    expect(Timecode.parse('00:60:00:00', FrameRate.fps25), isNull);
  });

  test('formatClock', () {
    expect(formatClock(null), '-:--:--');
    expect(formatClock(0), '0:00:00');
    expect(formatClock(59.9), '0:00:59');
    expect(formatClock(3725), '1:02:05');
    expect(formatClock(-3), '0:00:00');
  });
}
