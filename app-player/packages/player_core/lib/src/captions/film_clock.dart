// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The film position for the captions' timeline (0.36.0, P12c; ADR-0026 point 1 "Timing", control-api.md
/// "The film position"): "film ms X at USB position N of card stream E". X is mpv's `audio-pts` (the film's
/// time of the sound the laptop's card plays now); N and E come from the PCM tap of the projector mpv (P11v,
/// ADR-0023 "Positions and epochs": the frames mpv handed to the hub's card since it opened it), read right
/// after mpv answered and moved on by the performance counter since the tap's last write (at most 50 ms).
/// mpv's `audio-pts` already allows for the card's own buffer, the tap's position does not: N is a few
/// milliseconds early (the card's buffer, about 10 ms in exclusive mode), well under what a caption needs.
/// Without a tap the report has no epoch and the hub places it by its arrival (`approx`).
library;

import '../laptop/pcm_tap.dart';

/// One reading.
class FilmClockSample {
  const FilmClockSample({required this.positionMs, this.epoch = 0, this.usbPos = 0, required this.atUtc});

  final int positionMs;

  /// 0 = no tap (the hub places the report by its arrival).
  final int epoch;
  final int usbPos;
  final DateTime atUtc;

  bool get placed => epoch != 0;

  @override
  String toString() => 'FilmClockSample($positionMs ms at $epoch/$usbPos)';
}

/// Reads [audioPts] and the tap's header ([tapHeader]; null = no tap) together.
class FilmClock {
  FilmClock({required this.audioPts, this.tapHeader, int Function()? qpc, DateTime Function()? nowUtc, this.rate = 48000})
      : _qpc = qpc ?? qpcNow,
        _now = nowUtc ?? (() => DateTime.now().toUtc());

  final Future<double?> Function() audioPts;
  final TapHeader? Function()? tapHeader;
  final int rate;
  final int Function() _qpc;
  final DateTime Function() _now;

  /// The longest the tap's position is moved on by the clock (its writes come every 10-20 ms).
  static const maxExtrapolateS = 0.05;

  Future<FilmClockSample?> sample() async {
    final pts = await audioPts();
    if (pts == null || pts.isNaN || pts < 0) return null;
    final ms = (pts * 1000).round();
    final at = _now();
    final h = tapHeader?.call();
    if (h == null || !h.valid || !h.open || h.epoch == 0 || h.qpcFreq <= 0) return FilmClockSample(positionMs: ms, atUtc: at);
    final dt = ((_qpc() - h.lastQpc) / h.qpcFreq).clamp(0.0, maxExtrapolateS);
    final n = h.position + (dt * rate).round();
    return FilmClockSample(positionMs: ms, epoch: h.epoch, usbPos: n.clamp(0, 999999999999), atUtc: at);
  }
}
