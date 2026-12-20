// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// A FLAC decoder (0.21.0, P11j; the design notes of the player "Version 0.21.0 (P11j)"): the voice clips are
/// shipped as FLAC and the app mixes them onto the hub card's channels itself (the sound check, the
/// channel idents, the announcements in two languages at once), so it needs their samples, not only
/// mpv playing them. The whole format as libFLAC and ffmpeg write it: STREAMINFO, frames with fixed
/// or variable block sizes, CONSTANT, VERBATIM, FIXED and LPC subframes, wasted bits, Rice and escaped
/// partitions, the stereo decorrelations; CRC-8 and CRC-16 checked. Pure Dart, a few milliseconds a clip.
library;

import 'dart:typed_data';

class FlacException implements Exception {
  FlacException(this.message);

  final String message;

  @override
  String toString() => 'FLAC: $message';
}

/// A decoded FLAC file: its samples per channel as integers of [bitsPerSample] bits.
class FlacAudio {
  const FlacAudio({required this.sampleRate, required this.bitsPerSample, required this.channels});

  final int sampleRate;
  final int bitsPerSample;

  /// One list of samples per channel.
  final List<Int32List> channels;

  int get frames => channels.isEmpty ? 0 : channels.first.length;
  double get seconds => sampleRate == 0 ? 0 : frames / sampleRate;

  /// The first channel (or the mean of all) as -1..1.
  Float64List mono() {
    final scale = 1 / (1 << (bitsPerSample - 1));
    final out = Float64List(frames);
    final n = channels.length;
    for (var i = 0; i < frames; i++) {
      var s = 0;
      for (final c in channels) {
        s += c[i];
      }
      out[i] = s * scale / n;
    }
    return out;
  }
}

/// Decodes a whole FLAC file. Throws [FlacException] for anything that is not valid FLAC.
FlacAudio decodeFlac(Uint8List bytes) {
  if (bytes.length < 42 || bytes[0] != 0x66 || bytes[1] != 0x4C || bytes[2] != 0x61 || bytes[3] != 0x43) {
    throw FlacException('not a FLAC file (no "fLaC")');
  }
  var o = 4;
  int? rate, channels, bps, total;
  var last = false;
  while (!last) {
    if (o + 4 > bytes.length) throw FlacException('the metadata ends early');
    last = bytes[o] & 0x80 != 0;
    final type = bytes[o] & 0x7F;
    final len = (bytes[o + 1] << 16) | (bytes[o + 2] << 8) | bytes[o + 3];
    final body = o + 4;
    if (body + len > bytes.length) throw FlacException('a metadata block runs past the end');
    if (type == 0) {
      if (len < 34) throw FlacException('STREAMINFO is too short');
      final b = bytes;
      rate = (b[body + 10] << 12) | (b[body + 11] << 4) | (b[body + 12] >> 4);
      channels = ((b[body + 12] >> 1) & 0x07) + 1;
      bps = (((b[body + 12] & 0x01) << 4) | (b[body + 13] >> 4)) + 1;
      total = ((b[body + 13] & 0x0F) << 32) | (b[body + 14] << 24) | (b[body + 15] << 16) | (b[body + 16] << 8) | b[body + 17];
    }
    o = body + len;
  }
  if (rate == null || channels == null || bps == null) throw FlacException('no STREAMINFO');
  final out = [for (var c = 0; c < channels; c++) <int>[]];
  final r = _Bits(bytes, o);
  while (r.bytePos + 2 <= bytes.length) {
    // Frames start on a byte with the sync code 0xFFF8 / 0xFFF9; anything else after the last frame
    // (an ID3 tag, zeros) ends the stream.
    if (bytes[r.bytePos] != 0xFF || (bytes[r.bytePos + 1] & 0xFE) != 0xF8) break;
    _frame(r, bytes, out, streamBps: bps, streamRate: rate, streamChannels: channels);
  }
  if (total != null && total > 0 && out.first.length > total) {
    for (final c in out) {
      c.length = total;
    }
  }
  return FlacAudio(sampleRate: rate, bitsPerSample: bps, channels: [for (final c in out) Int32List.fromList(c)]);
}

void _frame(_Bits r, Uint8List bytes, List<List<int>> out,
    {required int streamBps, required int streamRate, required int streamChannels}) {
  final start = r.bytePos;
  r.read(14); // sync
  r.read(1); // reserved
  r.read(1); // blocking strategy
  final bsCode = r.read(4);
  final rateCode = r.read(4);
  final chCode = r.read(4);
  final sizeCode = r.read(3);
  r.read(1);
  // The frame or sample number, UTF-8 style (up to 7 bytes).
  var first = r.read(8);
  var more = 0;
  while (first & 0x80 != 0 && more < 7) {
    first = (first << 1) & 0xFF;
    more++;
  }
  for (var i = 1; i < more; i++) {
    r.read(8);
  }
  var block = switch (bsCode) {
    1 => 192,
    2 || 3 || 4 || 5 => 576 << (bsCode - 2),
    6 => -1,
    7 => -2,
    >= 8 => 256 << (bsCode - 8),
    _ => throw FlacException('reserved block size'),
  };
  if (block == -1) block = r.read(8) + 1;
  if (block == -2) block = r.read(16) + 1;
  if (rateCode == 12) {
    r.read(8);
  } else if (rateCode == 13 || rateCode == 14) {
    r.read(16);
  } else if (rateCode == 15) {
    throw FlacException('invalid sample rate code');
  }
  final bps = switch (sizeCode) {
    0 => streamBps,
    1 => 8,
    2 => 12,
    4 => 16,
    5 => 20,
    6 => 24,
    7 => 32,
    _ => throw FlacException('reserved sample size'),
  };
  final crc8 = _crc8(bytes, start, r.bytePos);
  if (r.read(8) != crc8) throw FlacException('frame header CRC mismatch at byte $start');
  final nch = chCode < 8 ? chCode + 1 : 2;
  if (chCode > 10) throw FlacException('reserved channel assignment');
  final subs = <Int64List>[];
  for (var c = 0; c < nch; c++) {
    // The side channel has one bit more.
    final extra = (chCode == 8 && c == 1) || (chCode == 9 && c == 0) || (chCode == 10 && c == 1) ? 1 : 0;
    subs.add(_subframe(r, block, bps + extra));
  }
  r.alignToByte();
  final crc16 = _crc16(bytes, start, r.bytePos);
  if (r.read(16) != crc16) throw FlacException('frame CRC mismatch at byte $start');
  if (chCode >= 8) {
    final a = subs[0], b = subs[1];
    for (var i = 0; i < block; i++) {
      switch (chCode) {
        case 8: // left, side
          b[i] = a[i] - b[i];
        case 9: // side, right
          a[i] = a[i] + b[i];
        case 10: // mid, side
          final side = b[i];
          final mid = (a[i] << 1) | (side & 1);
          a[i] = (mid + side) >> 1;
          b[i] = (mid - side) >> 1;
      }
    }
  }
  if (nch != out.length) throw FlacException('a frame has $nch channels, the stream ${out.length}');
  for (var c = 0; c < nch; c++) {
    out[c].addAll(subs[c]);
  }
}

Int64List _subframe(_Bits r, int block, int bps) {
  if (r.read(1) != 0) throw FlacException('subframe padding bit set');
  final type = r.read(6);
  var wasted = 0;
  if (r.read(1) == 1) {
    wasted = 1;
    while (r.read(1) == 0) {
      wasted++;
    }
  }
  final b = bps - wasted;
  final s = Int64List(block);
  if (type == 0) {
    final v = r.readSigned(b);
    for (var i = 0; i < block; i++) {
      s[i] = v;
    }
  } else if (type == 1) {
    for (var i = 0; i < block; i++) {
      s[i] = r.readSigned(b);
    }
  } else if (type >= 8 && type <= 12) {
    final order = type - 8;
    for (var i = 0; i < order; i++) {
      s[i] = r.readSigned(b);
    }
    _residual(r, s, block, order);
    for (var i = order; i < block; i++) {
      s[i] += switch (order) {
        0 => 0,
        1 => s[i - 1],
        2 => 2 * s[i - 1] - s[i - 2],
        3 => 3 * s[i - 1] - 3 * s[i - 2] + s[i - 3],
        _ => 4 * s[i - 1] - 6 * s[i - 2] + 4 * s[i - 3] - s[i - 4],
      };
    }
  } else if (type >= 32) {
    final order = type - 31;
    for (var i = 0; i < order; i++) {
      s[i] = r.readSigned(b);
    }
    final precision = r.read(4) + 1;
    if (precision == 16) throw FlacException('invalid LPC precision');
    final shift = r.readSigned(5);
    if (shift < 0) throw FlacException('negative LPC shift');
    final coef = [for (var i = 0; i < order; i++) r.readSigned(precision)];
    _residual(r, s, block, order);
    for (var i = order; i < block; i++) {
      var sum = 0;
      for (var j = 0; j < order; j++) {
        sum += coef[j] * s[i - j - 1];
      }
      s[i] += sum >> shift;
    }
  } else {
    throw FlacException('reserved subframe type $type');
  }
  if (wasted > 0) {
    for (var i = 0; i < block; i++) {
      s[i] <<= wasted;
    }
  }
  return s;
}

/// The residual after the warm-up samples: written into [s] from [order] on (added to by the predictor).
void _residual(_Bits r, Int64List s, int block, int order) {
  final method = r.read(2);
  if (method > 1) throw FlacException('reserved residual coding method');
  final paramBits = method == 0 ? 4 : 5;
  final escape = method == 0 ? 15 : 31;
  final partOrder = r.read(4);
  final parts = 1 << partOrder;
  if (block % parts != 0 || (block >> partOrder) < order) throw FlacException('bad partition order');
  var i = order;
  for (var p = 0; p < parts; p++) {
    final n = (block >> partOrder) - (p == 0 ? order : 0);
    final k = r.read(paramBits);
    if (k == escape) {
      final bits = r.read(5);
      for (var j = 0; j < n; j++) {
        s[i++] = bits == 0 ? 0 : r.readSigned(bits);
      }
    } else {
      for (var j = 0; j < n; j++) {
        final q = r.readUnary();
        final v = k == 0 ? q : ((q << k) | r.read(k));
        s[i++] = (v >> 1) ^ -(v & 1);
      }
    }
  }
}

/// A big-endian bit reader.
class _Bits {
  _Bits(this.b, int byte) : _pos = byte * 8;

  final Uint8List b;
  int _pos;

  int get bytePos => _pos >> 3;

  void alignToByte() => _pos = (_pos + 7) & ~7;

  int read(int n) {
    if (n == 0) return 0;
    if (_pos + n > b.length * 8) throw FlacException('the data ends inside a frame');
    var v = 0;
    var left = n;
    while (left > 0) {
      final byte = b[_pos >> 3];
      final off = _pos & 7;
      final take = left < 8 - off ? left : 8 - off;
      final bits = (byte >> (8 - off - take)) & ((1 << take) - 1);
      v = (v << take) | bits;
      _pos += take;
      left -= take;
    }
    return v;
  }

  int readSigned(int n) {
    if (n == 0) return 0;
    final v = read(n);
    return v & (1 << (n - 1)) != 0 ? v - (1 << n) : v;
  }

  /// Zeros before the next one.
  int readUnary() {
    var q = 0;
    while (true) {
      if (_pos >= b.length * 8) throw FlacException('the data ends inside a residual');
      final off = _pos & 7;
      final rest = (b[_pos >> 3] << off) & 0xFF;
      if (rest == 0) {
        q += 8 - off;
        _pos += 8 - off;
        continue;
      }
      // The first one bit of what is left of this byte.
      var z = 0;
      while (rest & (0x80 >> z) == 0) {
        z++;
      }
      q += z;
      _pos += z + 1;
      return q;
    }
  }
}

int _crc8(Uint8List b, int from, int to) {
  var crc = 0;
  for (var i = from; i < to; i++) {
    crc ^= b[i];
    for (var k = 0; k < 8; k++) {
      crc = crc & 0x80 != 0 ? ((crc << 1) ^ 0x07) & 0xFF : (crc << 1) & 0xFF;
    }
  }
  return crc;
}

final _crc16Table = Uint16List.fromList([
  for (var i = 0; i < 256; i++)
    () {
      var c = i << 8;
      for (var k = 0; k < 8; k++) {
        c = c & 0x8000 != 0 ? ((c << 1) ^ 0x8005) & 0xFFFF : (c << 1) & 0xFFFF;
      }
      return c;
    }(),
]);

int _crc16(Uint8List b, int from, int to) {
  var crc = 0;
  for (var i = from; i < to; i++) {
    crc = ((crc << 8) & 0xFFFF) ^ _crc16Table[(crc >> 8) ^ b[i]];
  }
  return crc;
}
