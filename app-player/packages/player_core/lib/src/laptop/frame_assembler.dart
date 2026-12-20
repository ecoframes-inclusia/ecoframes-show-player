// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// From the tap's blocks to 20 ms mono frames per phone stream (docs/multicast.md "Positions and
/// epochs (the laptop's side)"): every stream's frames start on the shared grid (multiples of 960
/// from the card stream's first frame), follow each other by +960, and carry the hub's own mono of
/// its route: one USB channel, or the mix (a + b) / 2 of two (router.h, ADR-0009; ADR-0036's rule 3, and
/// 0.51.0 (P17) a stereo version's L/R pair beside its mono), from the exact
/// samples mpv handed to the card. A gap or a rewind in the positions (a lost block, a seek that
/// dropped the card's buffer) starts again at the next grid line after both the gap and the last
/// frame made; a new epoch starts from its first grid line. Pure Dart.
library;

import 'dart:math';
import 'dart:typed_data';

import 'laptop_proto.dart' show laptopFrame;
import 'pcm_tap.dart';

/// What one hub stream plays: [ch] a USB channel (0-based) or -1 (silence), [ch2] the second
/// channel of a mono mix or -1 (control-api.md "Routing").
///
/// 0.51.0 (P17, ADR-0036): [stereo] true = a stereo version (the film plan's `stereo`): [left] is [ch] (the
/// version's `usb_channel`), [right] is [ch2], or `ch + 1` when [ch2] is -1. The pair goes as a stereo frame when
/// the hub takes codec 2, else as the mono mix by rule 3 ((L + R) at -6 dB, as every mix of two channels).
class StreamRoute {
  const StreamRoute(this.stream, this.ch, [this.ch2 = -1, this.stereo = false]);

  /// The hub's stream number: 1..4 the broadcasts, 5.. the phone-only streams.
  final int stream;
  final int ch;
  final int ch2;

  /// 0.51.0 (P17): keep the pair apart (a stereo version).
  final bool stereo;

  /// 0.51.0 (P17): a stereo version with a channel (silence stays silence, mono).
  bool get isStereo => stereo && ch >= 0;
  int get left => ch;
  int get right => !isStereo ? -1 : (ch2 >= 0 && ch2 != ch ? ch2 : ch + 1);

  /// The mono of two channels by rule 3: a mix route, or a stereo version as mono.
  bool get mix => ch >= 0 && ((ch2 >= 0 && ch2 != ch) || isStereo);

  /// The second channel of the mono mix ([mix]), or -1.
  int get mixWith => isStereo ? right : (mix ? ch2 : -1);

  /// 0.51.0 (P17): the same route as a stereo version or not (the film plan says).
  StreamRoute withStereo(bool on) => on == stereo ? this : StreamRoute(stream, ch, ch2, on);

  Map<String, Object?> toJson() => {'stream': stream, 'ch': ch, 'ch2': ch2, if (stereo) 'stereo': true};
  static StreamRoute fromJson(Map<String, Object?> j) =>
      StreamRoute(j['stream'] as int, j['ch'] as int? ?? -1, j['ch2'] as int? ?? -1, j['stereo'] == true);

  @override
  bool operator ==(Object other) => other is StreamRoute && other.stream == stream && other.ch == ch && other.ch2 == ch2 && other.stereo == stereo;
  @override
  int get hashCode => Object.hash(stream, ch, ch2, stereo);
  @override
  String toString() => 's$stream=${ch < 0 ? 'silence' : isStereo ? 'USB ${left + 1}/${right + 1} stereo' : mix ? 'USB ${ch + 1}+${ch2 + 1}' : 'USB ${ch + 1}'}';
}

/// 0.51.0 (P17, ADR-0036 point 3): rule 3, the one merge rule of a stereo version to mono: (L + R) at -6 dB, the
/// router's rule since ADR-0009 (`(a + b) / 2`). Every mono mix of two channels here uses it.
double monoOfPair(double l, double r) => (l + r) * 0.5;

/// How positions count across a stop and a start of the card inside one mpv output (ADR-0023's
/// contract: from the card stream's start). [device]: from mpv's opening of the card (the contract's
/// reading: a pause keeps the USB stream); [start]: from each start (if Windows closes the USB stream
/// at a pause). The encoder service picks by the hub's answers ("auto", the design notes of the player P11v).
enum EpochMode { device, start }

/// One 20 ms frame of every routed stream.
class PcmFrame {
  const PcmFrame({required this.epoch, required this.position, required this.lastQpc, required this.mono, required this.fresh, this.stereo = const {}});

  /// The epoch and the position of its first sample as the hub reads them.
  final int epoch;
  final int position;

  /// The tap's stamp of the block that completed it (QueryPerformanceCounter).
  final int lastQpc;

  /// stream -> 960 samples, -1..1. A stereo version's: its mono by rule 3 ([monoOfPair]).
  final Map<int, Float32List> mono;

  /// 0.51.0 (P17): stereo version's stream ([StreamRoute.isStereo]) -> 960 sample frames interleaved L, R (1920
  /// values, -1..1), for a stereo encoder. Its mono is in [mono] too.
  final Map<int, Float32List> stereo;

  /// The first frame after a break (a new epoch, a gap, a rewind): the encoders start afresh.
  final bool fresh;
}

class FrameAssembler {
  FrameAssembler({this.mode = EpochMode.device, List<StreamRoute> routes = const []}) {
    this.routes = routes;
  }

  EpochMode mode;
  List<StreamRoute> _routes = const [];
  final Map<int, Float32List> _buf = {};
  final Map<int, Float32List> _sbuf = {};

  int? _epoch;
  int _next = 0;
  int _skipUntil = 0;
  int _lastEnd = 0;
  int _gridStart = 0;
  int _fill = 0;
  bool _fresh = true;

  /// Counters for the logs and the panel.
  int gaps = 0;
  int rewinds = 0;
  int epochs = 0;
  int unsupported = 0;

  /// Why no frames come out of the tap's blocks (a rate other than 48 kHz), or null.
  String? problem;

  List<StreamRoute> get routes => _routes;
  set routes(List<StreamRoute> r) {
    final same = r.length == _routes.length && [for (var i = 0; i < r.length; i++) r[i] == _routes[i]].every((x) => x);
    if (same) return;
    _routes = List.unmodifiable(r);
    _buf
      ..clear()
      ..addAll({for (final s in _routes) s.stream: Float32List(laptopFrame)});
    _sbuf
      ..clear()
      ..addAll({for (final s in _routes) if (s.isStereo) s.stream: Float32List(2 * laptopFrame)});
    // A frame half made with the old routes is dropped.
    if (_fill > 0) _breakAt(_next, count: false);
  }

  /// The epoch and the next position as the hub reads them (HELLO), null before any block.
  (int, int)? get current => _epoch == null ? null : (_epoch!, _next);

  static int _ceilGrid(int p) => ((p + laptopFrame - 1) ~/ laptopFrame) * laptopFrame;

  /// The start mode's epoch: the card stream's epoch and the start's id mixed, never 0.
  static int startEpoch(int epoch, int startId) {
    var x = (epoch ^ (startId * 0x9E3779B1)) & 0xffffffff;
    x = ((x ^ (x >>> 16)) * 0x45d9f3b) & 0xffffffff;
    x = ((x ^ (x >>> 16)) * 0x45d9f3b) & 0xffffffff;
    x = (x ^ (x >>> 16)) & 0xffffffff;
    return x == 0 ? 1 : x;
  }

  (int, int) _wire(TapRecord r) => switch (mode) {
        EpochMode.device => (r.epoch, r.position),
        EpochMode.start => (startEpoch(r.epoch, r.startId), r.position - r.startPos),
      };

  void _newEpoch(int e, int p) {
    _epoch = e;
    epochs++;
    _fill = 0;
    _lastEnd = 0;
    _skipUntil = _ceilGrid(max(0, p));
    _next = p;
    _fresh = true;
  }

  void _breakAt(int p, {bool count = true}) {
    if (count) {
      if (p < _next) {
        rewinds++;
      } else {
        gaps++;
      }
    }
    _fill = 0;
    _skipUntil = max(_ceilGrid(max(0, p)), _lastEnd);
    _fresh = true;
  }

  /// Forgets the epoch (the tap closed, the mode changed): the next block starts a new one.
  void reset() {
    _epoch = null;
    _fill = 0;
    _fresh = true;
  }

  /// One record of the tap; the frames it completes.
  List<PcmFrame> add(TapRecord r) {
    final out = <PcmFrame>[];
    if (r.type == TapRecType.event) {
      final ev = r.event;
      if (ev == TapEvent.open || ev == TapEvent.close) {
        reset();
      } else if (ev == TapEvent.start && mode == EpochMode.start) {
        reset();
      }
      return out;
    }
    final data = r.data;
    if (data == null || r.frames == 0) return out;
    if (r.rate != 48000) {
      unsupported++;
      problem = 'the card runs at ${r.rate} Hz, not 48000';
      reset();
      return out;
    }
    if (!(r.bits == 16 || r.bits == 32 || r.bits == 24)) {
      unsupported++;
      problem = '${r.bits}-bit samples';
      reset();
      return out;
    }
    problem = null;
    final (we, wp) = _wire(r);
    if (wp < 0) return out;
    if (we != _epoch) {
      _newEpoch(we, wp);
    } else if (wp != _next) {
      _breakAt(wp);
    }
    final n = r.frames;
    final read = _reader(r, data);
    var f = 0;
    while (f < n) {
      final p = wp + f;
      if (p < _skipUntil) {
        f += min(n - f, _skipUntil - p);
        continue;
      }
      if (_fill == 0) _gridStart = p;
      final take = min(n - f, laptopFrame - _fill);
      for (final s in _routes) {
        final buf = _buf[s.stream]!;
        final c1 = s.ch >= 0 && s.ch < r.channels ? s.ch : -1;
        final c2 = s.mix && s.mixWith < r.channels ? s.mixWith : -1;
        final sb = _sbuf[s.stream];
        if (c1 < 0) {
          buf.fillRange(_fill, _fill + take, 0);
          sb?.fillRange(2 * _fill, 2 * (_fill + take), 0);
        } else if (c2 < 0) {
          for (var i = 0; i < take; i++) {
            final v = read((f + i) * r.channels + c1);
            buf[_fill + i] = v;
            if (sb != null) {
              // a stereo version whose right channel the card does not have: left only
              sb[2 * (_fill + i)] = v;
              sb[2 * (_fill + i) + 1] = 0;
            }
          }
        } else {
          for (var i = 0; i < take; i++) {
            final o = (f + i) * r.channels;
            final a = read(o + c1), b = read(o + c2);
            buf[_fill + i] = monoOfPair(a, b);
            if (sb != null) {
              sb[2 * (_fill + i)] = a;
              sb[2 * (_fill + i) + 1] = b;
            }
          }
        }
      }
      _fill += take;
      f += take;
      if (_fill == laptopFrame) {
        out.add(PcmFrame(
          epoch: _epoch!,
          position: _gridStart,
          lastQpc: r.qpc,
          mono: {for (final s in _routes) s.stream: Float32List.fromList(_buf[s.stream]!)},
          stereo: {for (final e in _sbuf.entries) e.key: Float32List.fromList(e.value)},
          fresh: _fresh,
        ));
        _fresh = false;
        _fill = 0;
        _lastEnd = _gridStart + laptopFrame;
      }
    }
    _next = wp + n;
    return out;
  }

  /// Sample i of the block (interleaved) as -1..1.
  static double Function(int) _reader(TapRecord r, Uint8List data) {
    if (r.bits == 16) {
      final v = Int16List.view(data.buffer, data.offsetInBytes, data.length ~/ 2);
      return (i) => v[i] / 32768.0;
    }
    if (r.bits == 32 && r.isFloat) {
      final v = Float32List.view(data.buffer, data.offsetInBytes, data.length ~/ 4);
      return (i) => v[i];
    }
    if (r.bits == 32) {
      final v = Int32List.view(data.buffer, data.offsetInBytes, data.length ~/ 4);
      return (i) => v[i] / 2147483648.0;
    }
    // 24 bits packed in 3 bytes
    return (i) {
      final o = i * 3;
      var x = data[o] | (data[o + 1] << 8) | (data[o + 2] << 16);
      if (x & 0x800000 != 0) x -= 0x1000000;
      return x / 8388608.0;
    };
  }
}

/// Picks the epoch mode from the hub's answers (EpochMode, "auto"): a card stream that was placed
/// (frames ok or late) and turns `unmapped` for every laptop stream within seconds of a start after
/// a stop means the hub saw a new USB stream at the start: count from each start; and the reverse.
/// Remembered for the rest of the encoder's run (Windows' behaviour does not change between films).
class EpochModeGuard {
  EpochModeGuard({this.mode = EpochMode.device, this.after = const Duration(seconds: 2)});

  EpochMode mode;
  final Duration after;
  bool _placed = false;
  DateTime? _startAt;
  DateTime? _unmappedSince;
  int switches = 0;

  /// The card started again after a stop (a pause ended).
  void restarted(DateTime now) {
    _startAt = now;
    _unmappedSince = null;
  }

  /// A new device epoch (mpv opened the card).
  void opened() {
    _placed = false;
    _startAt = null;
    _unmappedSince = null;
  }

  /// A STATUS about the streams the laptop sends: placed (ok/late) or all unmapped. Returns the new
  /// mode when it should change.
  EpochMode? status(DateTime now, {required bool anyPlaced, required bool allUnmapped}) {
    if (anyPlaced) {
      _placed = true;
      _unmappedSince = null;
      return null;
    }
    if (!allUnmapped || !_placed || _startAt == null) {
      _unmappedSince = null;
      return null;
    }
    _unmappedSince ??= now;
    if (now.difference(_unmappedSince!) >= after && now.difference(_startAt!) < after * 5) {
      mode = mode == EpochMode.device ? EpochMode.start : EpochMode.device;
      switches++;
      _placed = false;
      _startAt = null;
      _unmappedSince = null;
      return mode;
    }
    return null;
  }
}
