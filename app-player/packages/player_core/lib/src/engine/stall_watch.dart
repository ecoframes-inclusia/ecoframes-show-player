// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, a request 5 from our screening test of 2026-10-28): at 16:05:22-27 mpv's audio clock
/// lost about 80-110 ms (its position went 53.08 -> 58.0 in 5 s of wall clock: every Inclusia stream got ~100 ms of
/// digital silence, then the film ran 110 ms later than before) and the player logged nothing. On every position tick
/// the film's advance is compared with the wall clock: the film's lag (wall clock minus position) against its
/// baseline; a lag that grows by more than 40 ms and stays is a sound stall: logged (ms, film time, wall time), in the
/// end-of-show report and the Technician's line; never a pop-up during a film.
///
/// 0.56.5 (D16, F24 re-checked on the real hub 2026-11-18 21:10): "stays" means for [StallWatch.confirmMs] (300 ms) of
/// ticks, not two ticks. The ticks are read on the player's UI isolate: while it is busy (a save, a big rebuild) mpv's
/// positions wait, then arrive together, late, and two of them looked like a stall although the film's sound never
/// stopped. The walkthrough's ten Settings saves logged 8 such "stalls" (86-319 ms) while the film's lag measured every
/// 5 s stayed at 21-28 ms (a real stall leaves the film later for good: 1.1 s in all would have shown). A real stall
/// stays, so it is still found (300 ms later, logged from where it began); a lag that comes back is [StallWatch.onLate]
/// (the player was late reading the position, not the sound).
library;

/// One stall.
class SoundStall {
  const SoundStall({required this.ms, required this.position, required this.at, required this.item});

  /// How much later the film is now (ms).
  final int ms;

  /// The film's time where it happened (s).
  final double position;
  final DateTime at;
  final int item;

  Map<String, Object?> toJson() => {'ms': ms, 'position': double.parse(position.toStringAsFixed(3)), 'wall': at.toIso8601String(), 'item': item};
}

/// Watches the film's clock against the wall clock (no network, no mpv command).
class StallWatch {
  StallWatch({this.thresholdMs = 40, this.confirmMs = 300, this.onStall, this.onLate});

  final int thresholdMs;

  /// 0.56.5 (D16): how long (wall clock, ms) a grown lag must stay before it is a stall.
  final int confirmMs;
  final void Function(SoundStall s)? onStall;

  /// 0.56.5 (D16): a lag grown over the threshold that came back before [confirmMs]: the player read the film's
  /// position late (its UI isolate busy), the sound did not stop. [ms] the largest lag seen, [position] and [at] where
  /// it began.
  final void Function(int ms, double position, DateTime at)? onLate;

  int? _item;
  double? _baseline; // seconds: wall - position while it plays smoothly
  double? _pending; // the smallest lag above the threshold since it rose
  double _pendingMax = 0; // the largest
  double? _pendingPos;
  DateTime? _pendingAt;
  double? _lastPos;
  DateTime? _lastAt;

  /// This film's stalls so far.
  final stalls = <SoundStall>[];

  /// The lag grown since the baseline, at its largest (ms), for the Technician's line.
  int get totalMs => stalls.fold(0, (a, s) => a + s.ms);

  void _reset() {
    _baseline = null;
    _pending = null;
    _lastPos = null;
    _lastAt = null;
  }

  /// A grown lag came back before it stayed: late ticks, not a stall.
  void _cameBack() {
    final p = _pending, base = _baseline;
    if (p != null && base != null) onLate?.call(((_pendingMax - base) * 1000).round(), _pendingPos!, _pendingAt!);
    _pending = null;
  }

  /// A position tick: [playing] (a film plays, not paused, at speed 1), the film [item] and its [position] (s) at the
  /// wall clock [at].
  void tick({required bool playing, required int? item, required double position, required DateTime at}) {
    if (!playing || item == null) {
      _reset();
      return;
    }
    if (item != _item) {
      _item = item;
      stalls.clear();
      _reset();
    }
    final lp = _lastPos, la = _lastAt;
    _lastPos = position;
    _lastAt = at;
    if (lp == null || la == null) {
      _baseline = at.microsecondsSinceEpoch / 1e6 - position;
      return;
    }
    final dPos = position - lp, dWall = at.difference(la).inMicroseconds / 1e6;
    // a seek, a jump or a frozen clock (a paused tick): start again
    if (dPos < -0.05 || dPos > dWall + 1.0 || dWall > 30) {
      _baseline = at.microsecondsSinceEpoch / 1e6 - position;
      _pending = null;
      return;
    }
    final lag = at.microsecondsSinceEpoch / 1e6 - position;
    final base = _baseline!;
    // the baseline follows the smallest lag (the ticks arrive a little late, never early)
    if (lag < base) {
      _cameBack();
      _baseline = lag;
      return;
    }
    final grown = lag - base;
    if (grown * 1000 <= thresholdMs) {
      _cameBack();
      return;
    }
    final p = _pending;
    if (p == null) {
      _pending = lag; // it rose: a stall only if it stays
      _pendingMax = lag;
      _pendingPos = position;
      _pendingAt = at;
      return;
    }
    if (lag < p) _pending = lag;
    if (lag > _pendingMax) _pendingMax = lag;
    if (at.difference(_pendingAt!).inMilliseconds < confirmMs) return;
    final s = SoundStall(ms: ((_pending! - base) * 1000).round(), position: _pendingPos!, at: _pendingAt!, item: item);
    stalls.add(s);
    onStall?.call(s);
    _baseline = _pending; // the new normal
    _pending = null;
  }
}
