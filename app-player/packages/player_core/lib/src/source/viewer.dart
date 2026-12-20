// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Resolve keys of P11b (the design notes of the player "Version 0.13.0 (P11b)"): the actions they stand
/// for, the J K L shuttle, the marks (start, in, out, end), frame-accurate in and out points, and
/// the safety rules for the PROGRAM (the film the audience sees and hears). Pure Dart: the app's
/// key table and screens use it, the tests check it without Flutter.
library;

import '../engine/player_state.dart';
import '../msg.dart';
import '../timecode.dart';

/// Which viewer the Resolve keys act on: the source viewer (a film of the list, never on the
/// projector) or the program (the projector's film). Q switches.
enum ViewerFocus { program, source }

/// Every action of the Resolve keys. On the source viewer each one does what its name says; on the
/// program [programRule] decides.
enum ViewerAction {
  /// J: play backwards; again faster (2x, 4x, 8x).
  reverse,

  /// K: stop. Held with J or L: one frame back or forward (a tap), slow (held).
  stop,

  /// L: play forwards; again faster (2x, 4x, 8x).
  forward,

  /// Left / Right: one frame back / forward.
  frameBack,
  frameForward,

  /// Shift+Left / Shift+Right: one second back / forward.
  secondBack,
  secondForward,

  /// Up / Down on the source viewer: the previous / next mark (start, in, out, end).
  prevMark,
  nextMark,

  /// Home / End: the film's first / last frame.
  toStart,
  toEnd,

  /// Alt+I / Alt+O / Alt+X: clear the in point, the out point, both.
  clearIn,
  clearOut,
  clearBoth,

  /// Shift+I / Shift+O: go to the in / out point.
  goToIn,
  goToOut,

  /// T: open the playlist's selected item in the source viewer.
  openSource,

  /// Page Up / Page Down (source viewer): the previous / next item of the playlist in it.
  prevItem,
  nextItem,

  /// Q: the keys to the other viewer.
  switchViewer,

  /// Ctrl+W: close the source viewer.
  closeSource,

  /// Ctrl+Z: undo the last in or out point the Resolve keys or the scrubber's marks set (P11c: or the
  /// last split, join or added intermission).
  undo,

  /// 0.38.0 (P12e, Resolve's redo): Ctrl+Shift+Z makes again what Ctrl+Z took back.
  redo,

  /// 0.38.0 (P12e, Resolve's Cinema Viewer): Ctrl+F, the Preview panel over the whole operator screen; again
  /// (or Esc) it goes back. Never the projector.
  cinemaViewer,

  /// Ctrl+B (Resolve's blade): SPLIT HERE, the film open in the source viewer cut at the frame on
  /// screen (P11c). Never on the program.
  split,

  /// 0.39.0 (P12f): Alt+C, the credits start at the frame on screen (the source viewer's film, or the
  /// projector's): kept with the item for a lights credits cue and an earlier end, never applied by itself.
  markCredits,

  /// Shift+F11: the projector window full screen or a window (P11b, one screen).
  projectorWindow,

  // The source viewer's meaning of keys the program already has (Space, I, O, 1 2 3): with the keys
  // on the source viewer they act there instead; and the source viewer's sound (Shift+M).

  /// Space: play forwards at 1x, or stop.
  playStop,

  /// I / O: the in / out point at the frame on screen.
  setIn,
  setOut,

  /// Shift+M: the source viewer's sound on the laptop on or off (M stays the program's confidence
  /// monitor).
  toggleSound,

  /// 1 / 2 / 3: 10, 20, 30 s before the out point (or the end).
  jumpOut10,
  jumpOut20,
  jumpOut30,
}

/// The actions that move the program's position (frames, seconds, marks, the start and the end):
/// on the program they work only under [programSeekRefusal]'s rule.
const programSeekActions = {
  ViewerAction.frameBack,
  ViewerAction.frameForward,
  ViewerAction.secondBack,
  ViewerAction.secondForward,
  ViewerAction.toStart,
  ViewerAction.toEnd,
  ViewerAction.goToIn,
  ViewerAction.goToOut,
};

/// Where the operator works: the layout in use (Rehearsal and Setup are not for a running show) and
/// whether this run is a rehearsal (`--rehearsal`: a window, no sound).
class ProgramContext {
  const ProgramContext({this.rehearsalLayout = false, this.rehearsalRun = false});

  /// The layout in use is Rehearsal or Setup.
  final bool rehearsalLayout;

  /// The app was started with `--rehearsal`.
  final bool rehearsalRun;

  bool get rehearsing => rehearsalLayout || rehearsalRun;
}

/// Why a seek key ([programSeekActions], the program's scrubber, its mouse wheel) may not move the
/// program now; null = it may. SAFETY: the audience sees the program, so its position moves only
/// when nothing plays (a frame step would also pause a playing film), no timed start is armed (the
/// film waits at its in point for its start), and the operator is rehearsing or setting up (the
/// Rehearsal or Setup layout, or a `--rehearsal` run), never in the Show layout.
Msg? programSeekRefusal(PlayerState s, ProgramContext c) {
  if (s.output != Output.film || s.itemIndex == null) {
    return const Msg('viewer.program_no_film', 'No film is loaded on the projector.');
  }
  if (s.armed) {
    return const Msg('viewer.program_armed', 'The film is armed for its timed start: it waits at its in point.');
  }
  if (s.filmPlaying) {
    return const Msg('viewer.program_playing',
        'The film is playing to the audience: stop it first (K or Space), or trim in the source viewer (T).');
  }
  if (!c.rehearsing) {
    return const Msg('viewer.program_show_layout',
        'On the projector the frame and seek keys work in the Rehearsal and Setup layouts (Alt+2, Alt+3); in a show, trim in the source viewer (T).');
  }
  return null;
}

/// J on the program: never (the projector never plays backwards).
const programReverseRefusal =
    Msg('viewer.program_reverse', 'The projector never plays backwards or fast: use the source viewer (T) for that.');

// ---- the shuttle (J K L) --------------------------------------------------------------------------

/// The speeds J and L step through.
const shuttleSpeeds = [1.0, 2.0, 4.0, 8.0];

/// The slow speed of K held with J or L.
const slowSpeed = 0.25;

/// The source viewer's speed after J ([forward] false) or L ([forward] true) at [speed] (negative
/// = backwards, 0 = stopped): the same direction goes one step faster (up to 8x), the other direction
/// starts at 1x (Resolve's rule).
double shuttleAfter(double speed, {required bool forward}) {
  final sameWay = forward ? speed > 0 : speed < 0;
  if (!sameWay) return forward ? 1 : -1;
  final a = speed.abs();
  final next = shuttleSpeeds.firstWhere((s) => s > a + 1e-9, orElse: () => shuttleSpeeds.last);
  return forward ? next : -next;
}

/// "2x", "-1x", "1/4x".
String speedLabel(double speed) {
  if (speed == 0) return '0';
  final a = speed.abs();
  final t = a == slowSpeed ? '1/4' : (a == a.roundToDouble() ? a.toInt().toString() : a.toString());
  return '${speed < 0 ? '-' : ''}${t}x';
}

// ---- frames and marks -------------------------------------------------------------------------------

/// The frame rate used when the film's is not known (frames are then 1/25 s).
const fallbackRate = FrameRate.fps25;

/// Where frame [frame] starts, rounded UP to the millisecond: mpv and the timecode then both show
/// that frame there (rounding down could land in the frame before: 4.1704 s at 23.976 fps is the
/// start of frame 100; 4.170 s is still frame 99).
double frameStartMs(int frame, FrameRate rate) {
  if (frame <= 0) return 0;
  return (Timecode.secondsOf(frame, rate) * 1000 - 1e-6).ceil() / 1000;
}

/// The frame on screen at [seconds].
int frameAt(double seconds, FrameRate rate) => Timecode.frameAt(seconds, rate);

/// The in point for the frame on screen at [position]: where that frame starts (it is the first
/// frame the audience sees).
double inPointAt(double position, FrameRate rate) => frameStartMs(frameAt(position, rate), rate);

/// The out point for the frame on screen at [position]: where the next frame starts, so the frame
/// on screen is the last one the audience sees (Resolve's out point includes its frame; mpv's
/// `end` stops before the frame that starts there). Never past [duration].
double outPointAt(double position, FrameRate rate, {double? duration}) {
  final t = frameStartMs(frameAt(position, rate) + 1, rate);
  return duration != null && t > duration ? (duration * 1000).round() / 1000 : t;
}

/// The last frame's start of a film [duration] seconds long.
double lastFrameAt(double duration, FrameRate rate) {
  final n = frameAt(duration, rate);
  // A duration that ends exactly on a frame boundary: that frame is not part of the film.
  final last = (Timecode.secondsOf(n, rate) >= duration - 1e-6) ? n - 1 : n;
  return frameStartMs(last < 0 ? 0 : last, rate);
}

/// The marks Up and Down step through: the start, the in point, the out point's last frame, the
/// last frame; sorted, each once.
List<double> marksOf({double? inS, double? outS, double? duration, required FrameRate rate}) {
  final m = <double>{0};
  if (inS != null) m.add(inS);
  // The out point is where the next frame starts: its own last frame is one frame before.
  if (outS != null) m.add(frameStartMs(frameAt(outS - 0.5 / rate.fps, rate), rate));
  if (duration != null && duration > 0) m.add(lastFrameAt(duration, rate));
  return m.toList()..sort();
}

/// The mark after ([forward]) or before [position] (half a frame of slack: a position on a mark
/// is on it), or null.
double? markFrom(List<double> marks, double position, {required bool forward, required FrameRate rate}) {
  final half = 0.5 / rate.fps;
  if (forward) {
    for (final m in marks) {
      if (m > position + half) return m;
    }
  } else {
    for (final m in marks.reversed) {
      if (m < position - half) return m;
    }
  }
  return null;
}

/// Why [inS] and [outS] cannot be a film's in and out points (the in point at or after the out point),
/// or null.
Msg? marksProblem(double? inS, double? outS) {
  if (inS != null && outS != null && inS >= outS) {
    return const Msg('viewer.in_after_out', 'The in point must come before the out point.');
  }
  return null;
}

/// One change of an item's in and out points, for Ctrl+Z.
class MarkChange {
  const MarkChange({required this.itemId, required this.title, this.inBefore, this.outBefore, this.inAfter, this.outAfter});

  final String itemId;
  final String title;
  final double? inBefore;
  final double? outBefore;
  final double? inAfter;
  final double? outAfter;
}
