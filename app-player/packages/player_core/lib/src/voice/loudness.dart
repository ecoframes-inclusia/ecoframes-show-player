// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Loudness as ITU-R BS.1770-4 / EBU R 128 measure it (0.21.0, P11j): the integrated loudness of a
/// mono signal in LUFS (K-weighting, 400 ms blocks every 100 ms, the absolute gate at -70 LUFS and the
/// relative gate 10 LU below), and its true peak in dBTP (4 times oversampled). The voice clips are
/// levelled to [voiceTargetLufs], the films' own level (tools/media: every version at -23 LUFS).
library;

import 'dart:math' as math;
import 'dart:typed_data';

/// The voice clips' loudness: the films' (tools/media/prepare_film.ps1 brings every version to -23
/// LUFS), so an announcement is as loud as a film's programme on every broadcast and on the kit's
/// speaker, 3 LU under the sound check's pink noise (-20 dBFS RMS, about -20 LUFS).
const voiceTargetLufs = -23.0;

/// The clips' true peaks stay under this (the films' masters: -2 dBTP).
const voiceTruePeakMax = -2.0;

/// How far a shipped clip may be from [voiceTargetLufs] (the check after encoding).
const voiceLufsTolerance = 0.5;

/// The integrated loudness of [x] (-1..1 at [rate] Hz) in LUFS; -inf for silence. A signal shorter
/// than one block (400 ms) is measured as one block.
double integratedLufs(Float64List x, {int rate = 48000}) => gatedLufs(blockEnergies(x, rate: rate));

/// 0.56.0: the K-weighted mean squares of [x]'s 400 ms blocks every 100 ms (one block for a shorter signal, none for
/// silence of no length): what [gatedLufs] gates. The spoken subtitles measure their clips one by one and gate the
/// blocks of all of them together.
List<double> blockEnergies(Float64List x, {int rate = 48000}) {
  final z = _kWeighted(x, rate);
  final block = (0.4 * rate).round(), step = (0.1 * rate).round();
  final energies = <double>[];
  if (z.length < block) {
    if (z.isNotEmpty) energies.add(_meanSquare(z, 0, z.length));
  } else {
    // Running sums: blocks of 400 ms every 100 ms.
    final cum = Float64List(z.length + 1);
    for (var i = 0; i < z.length; i++) {
      cum[i + 1] = cum[i] + z[i] * z[i];
    }
    for (var s = 0; s + block <= z.length; s += step) {
      energies.add((cum[s + block] - cum[s]) / block);
    }
  }
  return energies;
}

/// 0.56.0: the integrated loudness of blocks' [energies] ([blockEnergies]): the absolute gate at -70 LUFS, the relative
/// one 10 LU below; -inf when nothing passes.
double gatedLufs(Iterable<double> energies) {
  double lufs(double e) => e <= 0 ? double.negativeInfinity : -0.691 + 10 * math.log(e) / math.ln10;
  final abs = [for (final e in energies) if (lufs(e) > -70) e];
  if (abs.isEmpty) return double.negativeInfinity;
  final rel = lufs(abs.reduce((a, b) => a + b) / abs.length) - 10;
  final gated = [for (final e in abs) if (lufs(e) > rel) e];
  if (gated.isEmpty) return double.negativeInfinity;
  return lufs(gated.reduce((a, b) => a + b) / gated.length);
}

/// The true peak of [x] in dBTP: the largest of its samples and of the values between them, found by
/// 4 times oversampling (a windowed-sinc interpolator, as BS.1770-4 annex 2 describes); -inf for silence.
double truePeakDbtp(Float64List x) {
  var peak = 0.0;
  for (final v in x) {
    final a = v.abs();
    if (a > peak) peak = a;
  }
  const taps = 12; // each side
  final phases = [
    for (var p = 1; p < 4; p++)
      [
        for (var k = -taps + 1; k <= taps; k++)
          () {
            final t = k - p / 4; // distance from the sample k to the point p/4 after sample 0
            final sinc = t == 0 ? 1.0 : math.sin(math.pi * t) / (math.pi * t);
            final w = 0.5 + 0.5 * math.cos(math.pi * t / (taps + 0.5));
            return sinc * w;
          }(),
      ],
  ];
  for (var i = 0; i < x.length; i++) {
    for (final h in phases) {
      var s = 0.0;
      for (var j = 0; j < h.length; j++) {
        final k = i + (-taps + 1 + j);
        if (k >= 0 && k < x.length) s += h[j] * x[k];
      }
      final a = s.abs();
      if (a > peak) peak = a;
    }
  }
  return peak == 0 ? double.negativeInfinity : 20 * math.log(peak) / math.ln10;
}

/// The plain sample peak in dBFS.
double samplePeakDbfs(Float64List x) {
  var peak = 0.0;
  for (final v in x) {
    final a = v.abs();
    if (a > peak) peak = a;
  }
  return peak == 0 ? double.negativeInfinity : 20 * math.log(peak) / math.ln10;
}

double _meanSquare(Float64List z, int from, int to) {
  var s = 0.0;
  for (var i = from; i < to; i++) {
    s += z[i] * z[i];
  }
  return s / math.max(1, to - from);
}

/// The K-weighting of BS.1770 (a high shelf of +4 dB above about 1.5 kHz, then a high pass at about
/// 38 Hz), its coefficients for any rate (libebur128's derivation; at 48 kHz the standard's own).
Float64List _kWeighted(Float64List x, int rate) {
  var f0 = 1681.974450955533;
  const g = 3.999843853973347;
  var q = 0.7071752369554196;
  var k = math.tan(math.pi * f0 / rate);
  final vh = math.pow(10, g / 20).toDouble();
  final vb = math.pow(vh, 0.4996667741545416).toDouble();
  var a0 = 1 + k / q + k * k;
  final sb0 = (vh + vb * k / q + k * k) / a0, sb1 = 2 * (k * k - vh) / a0, sb2 = (vh - vb * k / q + k * k) / a0;
  final sa1 = 2 * (k * k - 1) / a0, sa2 = (1 - k / q + k * k) / a0;
  f0 = 38.13547087602444;
  q = 0.5003270373238773;
  k = math.tan(math.pi * f0 / rate);
  a0 = 1 + k / q + k * k;
  final ha1 = 2 * (k * k - 1) / a0, ha2 = (1 - k / q + k * k) / a0;
  final out = Float64List(x.length);
  var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0; // the shelf
  var u1 = 0.0, u2 = 0.0, v1 = 0.0, v2 = 0.0; // the high pass
  for (var i = 0; i < x.length; i++) {
    final x0 = x[i];
    final y0 = sb0 * x0 + sb1 * x1 + sb2 * x2 - sa1 * y1 - sa2 * y2;
    x2 = x1;
    x1 = x0;
    y2 = y1;
    y1 = y0;
    final v0 = y0 - 2 * u1 + u2 - ha1 * v1 - ha2 * v2;
    u2 = u1;
    u1 = y0;
    v2 = v1;
    v1 = v0;
    out[i] = v0;
  }
  return out;
}
