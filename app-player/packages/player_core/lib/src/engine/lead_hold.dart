// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.8 (2026-11-26: "the lost word at the beginning of spot not fixed (the sound start later)"):
/// the sync lead's hold.
///
/// The sound leads the picture by the lead (ADR-0015 point 4: mpv `audio-delay = -lead`). At every start of an item
/// and after every seek mpv lines the sound up with the first frame (`initial-audio-sync`) and so DROPS the first
/// `lead` seconds of sound (measured it on 11-26: 0.8 s of the spot's voice). The hold instead keeps the
/// first frame on the screen for the lead while the sound plays from its first sample: mpv's per-file `vf` gives
/// only that frame a timestamp `lead` earlier, so mpv's own sync starts the sound at the start point and the picture
/// moves on at the lead, at normal speed. Everything else keeps the film's own time.
///
/// Measured on the pinned mpv 0.40.0 (the design notes of the player "Version 0.57.8"): a start at 0 (no `start`), an in point
/// or resume point S >= lead (`start` = S - lead, an exact seek; the frames before S dropped by `select`), 0 < S <
/// lead (no `start`), a seek (the filter reset by the seek itself), the armed GO (the picture's track switched on,
/// then the seek below), and a `lavfi-complex` set after the load (then the seek below). The filters take the GPU's
/// d3d11 frames as they are (no copy back).
library;

/// The hold of one start of a film at [fromS] (s, the film's time) with a lead of [leadMs].
class LeadHold {
  const LeadHold(this.fromS, this.leadMs);

  /// The film's time the sound starts at (the in point, the resume point, the jump's target, or 0).
  final double fromS;
  final int leadMs;

  double get leadS => leadMs / 1000.0;

  static String _n(double v) {
    final s = v.toStringAsFixed(3);
    return s == '-0.000' ? '0.000' : s;
  }

  /// mpv's per-file `vf`: the frames before [fromS] dropped (1 ms of slack for the timestamps' rounding), the first
  /// one after it shown the lead earlier (it stays until the next frame's time: the hold).
  String get vf => 'lavfi=[select=gte(t\\,${_n(fromS - 0.001)}),setpts=if(eq(PTS\\,STARTPTS)\\,PTS-${_n(leadS)}/TB\\,PTS)]';

  /// mpv's `start` for the load: the lead before [fromS]; null = from the file's first frame (mpv cannot start
  /// before 0: `select` drops what comes before [fromS]).
  double? get start => fromS >= leadS ? double.parse(_n(fromS - leadS)) : null;

  /// The seek that starts the hold again after mpv re-synced the picture by itself (a track or graph change, GO).
  /// A seek to 0 must not be exact: an exact seek would drop the held frame, whose time is before 0.
  List<Object> get seek {
    final s = start;
    return s == null ? ['seek', 0, 'absolute+keyframes'] : ['seek', s, 'absolute+exact'];
  }

  /// The picture's position shown for mpv's `time-pos` [v] while the hold lasts (mpv reports the held frame's earlier
  /// time): never before [fromS].
  double position(double v) => v < fromS ? fromS : v;

  @override
  String toString() => 'hold $leadMs ms at ${_n(fromS)}';
}

/// The hold for a start at [fromS], or null when there is no lead (the hall output, a lead of 0).
LeadHold? leadHoldFor(double fromS, int leadMs) => leadMs > 0 ? LeadHold(fromS < 0 ? 0 : fromS, leadMs) : null;
