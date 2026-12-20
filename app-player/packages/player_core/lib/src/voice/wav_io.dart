// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// WAV files for the voice (0.21.0, P11j): reading the recorded clips (PCM 8, 16, 24 or 32 bits, or
/// 32-bit float; mono or several channels mixed to mono) and writing 16-bit files, mono (the levelled
/// clip before FLAC) or one signal per channel of the hub's card (the sound check, the idents, the
/// announcements).
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../testsignals/sound_check.dart' show channelMask;

/// A WAV's samples as -1..1 (mono: the mean of its channels).
class PcmClip {
  const PcmClip(this.samples, {required this.rate, required this.bits, required this.channels, this.float = false});

  final Float64List samples;
  final int rate;
  final int bits;
  final int channels;
  final bool float;

  double get seconds => rate == 0 ? 0 : samples.length / rate;
}

/// Reads a PCM or float WAV (WAVE_FORMAT_PCM, _IEEE_FLOAT or _EXTENSIBLE); null when it is not one.
PcmClip? readPcmWav(Uint8List bytes) {
  if (bytes.length < 44 || ascii.decode(bytes.sublist(0, 4), allowInvalid: true) != 'RIFF') return null;
  if (ascii.decode(bytes.sublist(8, 12), allowInvalid: true) != 'WAVE') return null;
  final d = ByteData.sublistView(bytes);
  var o = 12;
  int? format, channels, rate, bits;
  while (o + 8 <= bytes.length) {
    final id = ascii.decode(bytes.sublist(o, o + 4), allowInvalid: true);
    final size = d.getUint32(o + 4, Endian.little);
    final body = o + 8;
    if (id == 'fmt ' && size >= 16) {
      format = d.getUint16(body, Endian.little);
      channels = d.getUint16(body + 2, Endian.little);
      rate = d.getUint32(body + 4, Endian.little);
      bits = d.getUint16(body + 14, Endian.little);
      if (format == 0xFFFE && size >= 40) format = d.getUint16(body + 24, Endian.little); // the sub-format's first two bytes
    } else if (id == 'data') {
      if (format == null || channels == null || rate == null || bits == null || channels == 0) return null;
      final isFloat = format == 3;
      if (!(format == 1 || isFloat) || (isFloat && bits != 32 && bits != 64) || (!isFloat && ![8, 16, 24, 32].contains(bits))) return null;
      final bytesPer = bits ~/ 8;
      final end = math.min(bytes.length, body + size);
      final n = (end - body) ~/ (bytesPer * channels);
      final out = Float64List(n);
      for (var i = 0; i < n; i++) {
        var sum = 0.0;
        for (var c = 0; c < channels; c++) {
          final p = body + (i * channels + c) * bytesPer;
          sum += switch ((isFloat, bits)) {
            (true, 32) => d.getFloat32(p, Endian.little),
            (true, _) => d.getFloat64(p, Endian.little),
            (false, 8) => (bytes[p] - 128) / 128,
            (false, 16) => d.getInt16(p, Endian.little) / 32768,
            (false, 24) => (((bytes[p] | (bytes[p + 1] << 8) | (bytes[p + 2] << 16)) << 40) >> 40) / 8388608,
            _ => d.getInt32(p, Endian.little) / 2147483648,
          };
        }
        out[i] = sum / channels;
      }
      return PcmClip(out, rate: rate, bits: bits, channels: channels, float: isFloat);
    }
    o = body + size + (size & 1);
  }
  return null;
}

/// [x] (-1..1) as 16-bit samples, with TPDF dither from a fixed seed (the same file every time).
Int16List toPcm16(Float64List x, {int seed = 0x0E1F}) {
  var s = seed & 0x7FFFFFFF;
  double rnd() {
    s ^= (s << 13) & 0xFFFFFFFF;
    s ^= s >> 17;
    s ^= (s << 5) & 0xFFFFFFFF;
    s &= 0xFFFFFFFF;
    return s / 0xFFFFFFFF;
  }

  final out = Int16List(x.length);
  for (var i = 0; i < x.length; i++) {
    final v = x[i] * 32768 + (rnd() - rnd());
    out[i] = v.round().clamp(-32768, 32767);
  }
  return out;
}

/// A 16-bit WAV of [channels] channels at [rate] Hz from interleaved [samples]
/// (WAVE_FORMAT_EXTENSIBLE with the card's channel mask for 4 and 8 channels, and 0.45.0 the hall's 5.1; plain PCM
/// for mono and stereo).
Uint8List wav16(Int16List samples, {int channels = 1, int rate = 48000}) {
  final ext = channels > 2;
  final data = samples.buffer.asUint8List(samples.offsetInBytes, samples.lengthInBytes);
  final b = BytesBuilder(copy: false);
  void tag(String t) => b.add(ascii.encode(t));
  void u32(int v) => b.add((ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List());
  void u16(int v) => b.add((ByteData(2)..setUint16(0, v, Endian.little)).buffer.asUint8List());
  final fmtSize = ext ? 40 : 16;
  tag('RIFF');
  u32(4 + 8 + fmtSize + 8 + data.length);
  tag('WAVE');
  tag('fmt ');
  u32(fmtSize);
  u16(ext ? 0xFFFE : 1);
  u16(channels);
  u32(rate);
  u32(rate * channels * 2);
  u16(channels * 2);
  u16(16);
  if (ext) {
    u16(22);
    u16(16);
    u32(channelMask(channels));
    b.add(const [0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10, 0x00, 0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71]);
  }
  tag('data');
  u32(data.length);
  b.add(Uint8List.fromList(data));
  return b.takeBytes();
}

/// One signal per channel ([perChannel]: -1..1, null = silence), all starting together, as a 16-bit
/// WAV of the card ([channels]: 4 = quad, 8 = 7.1): the longest sets the length.
Uint8List wavOfChannels(int channels, List<Float64List?> perChannel, {int rate = 48000}) {
  final frames = perChannel.fold(0, (a, s) => math.max(a, s?.length ?? 0));
  final out = Int16List(frames * channels);
  for (var c = 0; c < channels && c < perChannel.length; c++) {
    final s = perChannel[c];
    if (s == null) continue;
    for (var i = 0; i < s.length; i++) {
      // (x 32768: a clip decoded from 16 bits goes back bit for bit)
      out[i * channels + c] = (s[i] * 32768).round().clamp(-32768, 32767);
    }
  }
  return wav16(out, channels: channels, rate: rate);
}
