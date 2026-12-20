// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, our item 28, 2026-10-28 during the screening test: "the audio levels are moving slowly ...
/// more real-time"): the Inclusia panel's channel meters drawn from the laptop's own PCM tap (the patched mpv16
/// writes every block it hands to the USB card into a shared ring: pcm_tap.dart) at about 30 updates a second, with
/// desk ballistics: the peak with an instant attack and a fall of about 1.5 s over the meter's 60 dB, a 300 ms
/// short-term level under it, and the peak held 2 s. No hub or network load. The hub's own meters stay as the
/// confirmation per channel (arrived at Inclusia, its silent and clipping flags).
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import '../kit/kit_client.dart' show MeterView;
import '../laptop/pcm_tap.dart';

/// The desk's ballistics.
abstract final class DeskBallistics {
  /// The meter's floor (dBFS).
  static const floorDb = -60.0;

  /// The peak falls over the meter's 60 dB in about 1.5 s.
  static const fallDbPerS = 40.0;

  /// The short-term level's window.
  static const shortTerm = Duration(milliseconds: 300);

  /// How long the peak's mark stays.
  static const hold = Duration(seconds: 2);

  /// About 30 updates a second.
  static const frame = Duration(milliseconds: 33);
}

double _db(double amp) => amp <= 0 ? -120.0 : 20 * math.log(amp) / math.ln10;

class _Channel {
  double peakDb = -120;
  DateTime? peakAt;
  double ms = 0; // the short-term mean square (an exponential average)
  DateTime? msAt;
  double holdDb = -120;
  DateTime? holdAt;
}

/// The meters of [channels] channels, fed with blocks and read at any time.
class DeskMeters {
  DeskMeters(this.channels) : _ch = List.generate(channels, (_) => _Channel());

  final int channels;
  final List<_Channel> _ch;

  /// One block: per channel its sample peak (0..1) and mean square, [seconds] long, ending at [at].
  void add(List<double> peak, List<double> meanSquare, double seconds, DateTime at) {
    for (var i = 0; i < channels && i < peak.length; i++) {
      final c = _ch[i];
      final now = _fallen(c, at);
      final p = _db(peak[i]);
      if (p >= now) {
        c.peakDb = p; // instant attack
        c.peakAt = at;
      }
      // the short-term level: an exponential average with the window's time constant
      final last = c.msAt;
      final tau = DeskBallistics.shortTerm.inMicroseconds / 1e6;
      final a = last == null ? 1.0 : 1 - math.exp(-seconds / tau);
      c.ms = c.ms + a * (meanSquare[i] - c.ms);
      c.msAt = at;
      final holdGone = c.holdAt == null || at.difference(c.holdAt!) > DeskBallistics.hold;
      if (p >= c.holdDb || holdGone) {
        c.holdDb = p;
        c.holdAt = at;
      }
    }
  }

  double _fallen(_Channel c, DateTime now) {
    final t = c.peakAt;
    if (t == null) return -120;
    final s = now.difference(t).inMicroseconds / 1e6;
    return c.peakDb - DeskBallistics.fallDbPerS * (s < 0 ? 0 : s);
  }

  /// The meters at [now] (the peak fallen since its last attack, the short-term level fading without blocks).
  List<MeterView> read(DateTime now) => [
        for (var i = 0; i < channels; i++)
          () {
            final c = _ch[i];
            final peak = _fallen(c, now);
            var ms = c.ms;
            final last = c.msAt;
            if (last != null) {
              final s = now.difference(last).inMicroseconds / 1e6;
              if (s > 0.05) ms *= math.exp(-s / (DeskBallistics.shortTerm.inMicroseconds / 1e6));
            }
            final rms = ms <= 0 ? -120.0 : 10 * math.log(ms) / math.ln10;
            final holdOn = c.holdAt != null && now.difference(c.holdAt!) <= DeskBallistics.hold;
            return MeterView(
              ch: i,
              peakDbfs: peak < -120 ? -120 : peak,
              rmsDbfs: rms < -120 ? -120 : rms,
              holdDbfs: holdOn ? c.holdDb : null,
              clipping: holdOn && c.holdDb >= -0.01,
            );
          }(),
      ];
}

/// Per channel (peak 0..1, mean square) of one tap record's interleaved PCM (s16, s24/s32 with valid bits, float);
/// null when it is not audio.
(List<double>, List<double>)? blockLevels(TapRecord r) {
  final d = r.data;
  if (r.type != TapRecType.audio || d == null || r.channels <= 0 || r.count <= 0) return null;
  final n = r.channels;
  final peak = List<double>.filled(n, 0), sq = List<double>.filled(n, 0);
  final bd = ByteData.sublistView(d);
  final bytes = r.bits ~/ 8;
  final full = r.isFloat ? 1.0 : math.pow(2, r.bits - 1).toDouble();
  for (var f = 0; f < r.count; f++) {
    for (var c = 0; c < n; c++) {
      final o = (f * n + c) * bytes;
      if (o + bytes > d.length) break;
      double v;
      if (r.isFloat && bytes == 4) {
        v = bd.getFloat32(o, Endian.little);
      } else if (bytes == 2) {
        v = bd.getInt16(o, Endian.little) / full;
      } else if (bytes == 3) {
        var x = d[o] | d[o + 1] << 8 | d[o + 2] << 16;
        if (x & 0x800000 != 0) x -= 0x1000000;
        v = x / full;
      } else if (bytes == 4) {
        v = bd.getInt32(o, Endian.little) / full;
      } else {
        return null;
      }
      final a = v.abs();
      if (a > peak[c]) peak[c] = a;
      sq[c] += v * v;
    }
  }
  return (peak, [for (final x in sq) x / r.count]);
}

/// Reads the tap about 30 times a second and sends the meters ([views]); null views when the tap is gone.
class TapMeterSource {
  TapMeterSource({required this.open, DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  /// Opens the tap's reader (the mapping mpv writes); null while it is not there.
  final TapReader? Function() open;
  final DateTime Function() _clock;

  final _out = StreamController<List<MeterView>?>.broadcast();
  Stream<List<MeterView>?> get views => _out.stream;

  TapReader? _reader;
  DeskMeters? _meters;
  Timer? _timer;
  DateTime? _lastData;
  var _openTries = 0;

  void start() {
    _timer ??= Timer.periodic(DeskBallistics.frame, (_) => tick());
  }

  /// One frame: what the tap wrote since the last one, then the meters.
  void tick() {
    final now = _clock();
    var r = _reader;
    if (r == null) {
      // the mapping appears when mpv opens the card: tried about once a second
      if (_openTries++ % 30 != 0) return;
      r = _reader = open();
      if (r == null) return;
      r.skipToEnd();
    }
    final poll = r.poll();
    for (final rec in poll.records) {
      final lv = blockLevels(rec);
      if (lv == null) continue;
      final m = _meters == null || _meters!.channels != rec.channels ? (_meters = DeskMeters(rec.channels)) : _meters!;
      m.add(lv.$1, lv.$2, rec.rate > 0 ? rec.count / rec.rate : 0.01, now);
      _lastData = now;
    }
    final m = _meters;
    final fresh = _lastData != null && now.difference(_lastData!) < const Duration(seconds: 2);
    if (!_out.isClosed) _out.add(m == null || !fresh ? null : m.read(now));
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _reader = null;
    _meters = null;
    if (!_out.isClosed) _out.add(null);
  }

  void dispose() {
    stop();
    unawaited(_out.close());
  }
}
