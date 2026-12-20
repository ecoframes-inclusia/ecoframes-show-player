// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Fades to and from black and silence (P11c, the design notes of the player "Version 0.14.0 (P11c)"): the
/// gentle stop at the end of a part and the gentle restart of the next one. mpv does them with two
/// properties the engine sets while the film plays: `contrast` (-100 = black; measured on the pinned
/// mpv 0.40: the picture multiplied by 1 + contrast/100, every colour, so a true fade to black) and
/// `volume` (0..100, mpv's cubic curve). Both are per-file options of the load, so mpv puts them
/// back after the film whatever happens. Pure Dart: the engine asks [FadePlan] for the levels at
/// each position mpv reports.
library;

/// The fades of one load of a film.
class FadePlan {
  const FadePlan({this.fadeInFrom, this.fadeInS = 0, this.fadeOutS = 0, this.leadS = 0});

  /// Where the fade in starts (the film's position at the load: its in point, or the resume point).
  final double? fadeInFrom;
  final double fadeInS;

  /// The fade out ends at the film's end (its out point, else its length).
  final double fadeOutS;

  /// The sound leads the picture by this much (the sync lead, ADR-0015): the sound's fade out ends
  /// this much earlier in the picture's time, so the last sound mpv sends before its end is silent.
  final double leadS;

  bool get any => (fadeInS > 0 && fadeInFrom != null) || fadeOutS > 0;

  static double _clamp(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

  double _in(double p) => fadeInS > 0 && fadeInFrom != null ? _clamp((p - fadeInFrom!) / fadeInS) : 1;
  double _out(double p, double? end) => fadeOutS > 0 && end != null ? _clamp((end - p) / fadeOutS) : 1;

  /// The picture's level at the picture's position [p], 0 (black) .. 1, for a film ending at [end].
  double picture(double p, double? end) => _min(_in(p), _out(p, end));

  /// The sound's level at the picture's position [p], 0 (silence) .. 1.
  double sound(double p, double? end) => _min(_in(p), _out(p + leadS, end));

  /// 0.45.2 (P12p): whether the subtitles show at the picture's position [p]. mpv's `contrast` dims the picture only,
  /// never the subtitles drawn over it (our take on 0.45.1: both lines fully lit through the fade and on the
  /// black after it), so they go at a fade out's first step and come back half way through a fade in.
  bool subtitlesShown(double p, double? end) => _out(p, end) >= 1 && _in(p) >= 0.5;

  static double _min(double a, double b) => a < b ? a : b;
}

/// mpv's `contrast` for a picture level (1 = 0, 0 = -100).
int contrastFor(double level) => -((1 - level) * 100).round();

/// mpv's `volume` for a sound level.
int volumeFor(double level) => (level * 100).round();

/// A fade the operator starts on a playing film (INTERMISSION NOW): from [from] (film position)
/// over [seconds].
class ManualFade {
  const ManualFade(this.from, this.seconds);

  final double from;
  final double seconds;

  double get end => from + seconds;

  double level(double p) {
    if (seconds <= 0) return 0;
    final v = (end - p) / seconds;
    return v < 0 ? 0 : (v > 1 ? 1 : v);
  }
}
