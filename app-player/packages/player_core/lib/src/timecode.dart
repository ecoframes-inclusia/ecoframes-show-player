// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Timecode HH:MM:SS:FF for the film's frame rate, non-drop (the design notes of the player).
///
/// **Counting.** The frame on screen at media time t (seconds) is
/// `floor(t * rate + 0.001)`: the last frame whose start time is at or before t. The 0.001 frame of
/// slack absorbs floating-point error in mpv's `time-pos` (0.84 s at 25 fps is 20.999999... frames,
/// which must read as frame 21); it is 42 microseconds at 24 fps, far below a frame.
///
/// **Labels.** A frame number is written with the rate's *nominal* frames per second (24 for
/// 23.976, 30 for 29.97): non-drop timecode, as editing systems count it. So for 23.976 and 29.97
/// the timecode runs 0.1 % slower than the clock (01:00:00:00 is reached at 1:00:03.6 of real
/// time); the remaining time on the operator screen is real time and uses [formatClock].
library;

/// A film frame rate. [num]/[den] is the exact rate; [nominal] labels the frames.
class FrameRate {
  const FrameRate._(this.num, this.den, this.nominal, this.label);

  final int num;
  final int den;
  final int nominal;
  final String label;

  static const fps23976 = FrameRate._(24000, 1001, 24, '23.976');
  static const fps24 = FrameRate._(24, 1, 24, '24');
  static const fps25 = FrameRate._(25, 1, 25, '25');
  static const fps2997 = FrameRate._(30000, 1001, 30, '29.97');
  static const fps30 = FrameRate._(30, 1, 30, '30');
  static const fps50 = FrameRate._(50, 1, 50, '50');
  static const fps5994 = FrameRate._(60000, 1001, 60, '59.94');
  static const fps60 = FrameRate._(60, 1, 60, '60');

  static const all = [fps23976, fps24, fps25, fps2997, fps30, fps50, fps5994, fps60];

  double get fps => num / den;

  /// The known rate within 0.01 fps of [fps] (containers report 23.976 or 23.976023...), else null.
  static FrameRate? fromFps(double fps) {
    for (final r in all) {
      if ((r.fps - fps).abs() < 0.01) return r;
    }
    return null;
  }

  @override
  String toString() => '$label fps';
}

class Timecode {
  Timecode._();

  /// The frame shown at media time [seconds] (see the library comment); 0 before the start.
  static int frameAt(double seconds, FrameRate rate) {
    if (seconds.isNaN || seconds <= 0) return 0;
    return (seconds * rate.num / rate.den + 0.001).floor();
  }

  /// "HH:MM:SS:FF" for frame [frame] (non-drop, nominal rate).
  static String format(int frame, FrameRate rate) {
    if (frame < 0) frame = 0;
    final ff = frame % rate.nominal;
    final totalS = frame ~/ rate.nominal;
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(totalS ~/ 3600)}:${two(totalS ~/ 60 % 60)}:${two(totalS % 60)}:${two(ff)}';
  }

  /// "HH:MM:SS:FF" at media time [seconds].
  static String ofSeconds(double seconds, FrameRate rate) => format(frameAt(seconds, rate), rate);

  /// The frame number of "HH:MM:SS:FF" (FF below the nominal rate); null when [tc] is not one.
  static int? parse(String tc, FrameRate rate) {
    final m = RegExp(r'^(\d{2,}):([0-5]\d):([0-5]\d)[:;](\d{2})$').firstMatch(tc);
    if (m == null) return null;
    final ff = int.parse(m[4]!);
    if (ff >= rate.nominal) return null;
    return ((int.parse(m[1]!) * 60 + int.parse(m[2]!)) * 60 + int.parse(m[3]!)) * rate.nominal + ff;
  }

  /// The media time where frame [frame] starts.
  static double secondsOf(int frame, FrameRate rate) => frame * rate.den / rate.num;
}

/// A real-time duration as "H:MM:SS" (the remaining time), rounded down to the second; "-:--:--"
/// for null.
String formatClock(double? seconds) {
  if (seconds == null || seconds.isNaN) return '-:--:--';
  final s = seconds < 0 ? 0 : seconds.floor();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${s ~/ 3600}:${two(s ~/ 60 % 60)}:${two(s % 60)}';
}
