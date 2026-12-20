// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// 0.49.0 (P15, item 28): the desk ballistics on a fake clock (instant attack, about 1.5 s fall over 60 dB, the
// 300 ms short-term level, the peak held 2 s), the tap's PCM decoded per channel, and the meters read from a tap
// ring as mpv writes it (TapWriter), with no network.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  final t0 = DateTime(2026, 10, 28, 16, 40);
  DateTime at(int ms) => t0.add(Duration(milliseconds: ms));

  test('instant attack, a fall of 40 dB a second, the mark held 2 s', () {
    final m = DeskMeters(2);
    m.add([1.0, 0.1], [0.5, 0.005], 0.02, at(0));
    var v = m.read(at(0));
    expect(v[0].peakDbfs, closeTo(0, 0.01));
    expect(v[1].peakDbfs, closeTo(-20, 0.01));
    v = m.read(at(750));
    expect(v[0].peakDbfs, closeTo(-30, 0.01), reason: 'half of the 60 dB in 0.75 s');
    v = m.read(at(1500));
    expect(v[0].peakDbfs, closeTo(-60, 0.01), reason: 'the whole meter in 1.5 s');
    expect(v[0].holdDbfs, closeTo(0, 0.01), reason: 'the mark stays');
    expect(v[0].clipping, isTrue, reason: 'full scale within the hold');
    expect(m.read(at(2100))[0].holdDbfs, isNull, reason: 'gone after 2 s');
  });

  test('the short-term level follows a steady tone within about 300 ms, and fades without blocks', () {
    final m = DeskMeters(1);
    // a sine of amplitude 0.5: mean square 0.125 = -9.03 dBFS
    for (var k = 0; k <= 60; k++) {
      m.add([0.5], [0.125], 0.01, at(k * 10));
    }
    expect(m.read(at(600))[0].rmsDbfs, closeTo(-9.03, 0.2));
    expect(m.read(at(1600))[0].rmsDbfs!, lessThan(-20), reason: 'no sound: it falls');
  });

  test('a louder block raises the peak at once; a quieter one does not lower it', () {
    final m = DeskMeters(1);
    m.add([0.1], [0.001], 0.01, at(0));
    m.add([1.0], [0.1], 0.01, at(10));
    expect(m.read(at(10))[0].peakDbfs, closeTo(0, 0.01));
    m.add([0.1], [0.001], 0.01, at(20));
    expect(m.read(at(20))[0].peakDbfs, closeTo(-0.4, 0.01));
  });

  group('the tap\'s PCM', () {
    TapRecord rec(Uint8List data, {required int bits, bool isFloat = false, int ch = 2}) => TapRecord(
        type: TapRecType.audio, epoch: 1, startId: 1, position: 0, startPos: 0, qpc: 0, count: data.length ~/ (ch * bits ~/ 8), channels: ch,
        bits: bits, validBits: bits, isFloat: isFloat, rate: 48000, discarded: 0, data: data);

    test('s16: per channel peak and mean square', () {
      final b = ByteData(8)
        ..setInt16(0, 16384, Endian.little)
        ..setInt16(2, -32768, Endian.little)
        ..setInt16(4, -16384, Endian.little)
        ..setInt16(6, 0, Endian.little);
      final (p, ms) = blockLevels(rec(b.buffer.asUint8List(), bits: 16))!;
      expect(p, [0.5, 1.0]);
      expect(ms[0], closeTo(0.25, 1e-9));
      expect(ms[1], closeTo(0.5, 1e-9));
    });

    test('s24 packed and float', () {
      final s24 = Uint8List.fromList([0x00, 0x00, 0xC0, 0xFF, 0xFF, 0x7F]); // -0.5, ~1.0 (two channels, one frame)
      final (p, _) = blockLevels(rec(s24, bits: 24))!;
      expect(p[0], closeTo(0.5, 1e-6));
      expect(p[1], closeTo(1.0, 1e-6));
      final f = ByteData(8)
        ..setFloat32(0, 0.25, Endian.little)
        ..setFloat32(4, -0.75, Endian.little);
      final (pf, _) = blockLevels(rec(f.buffer.asUint8List(), bits: 32, isFloat: true))!;
      expect(pf, [0.25, 0.75]);
    });
  });

  test('from a tap ring: 16 channels at 30 updates a second, nothing when mpv writes nothing', () {
    final ring = Uint8List(tapMappingBytes);
    final w = TapWriter(ring, channels: 16, bits: 16);
    var now = t0;
    final src = TapMeterSource(open: () => TapReader(ring), clock: () => now);
    final seen = <List<MeterView>?>[];
    src.views.listen(seen.add);
    src.tick(); // opens the ring
    // 10 ms of a tone on channel 3 (USB 4) at -6 dBFS, silence elsewhere
    final b = ByteData(480 * 16 * 2);
    for (var f = 0; f < 480; f++) {
      b.setInt16((f * 16 + 3) * 2, (16384 * math.sin(2 * math.pi * 1000 * f / 48000)).round(), Endian.little);
    }
    w.write(b.buffer.asUint8List());
    now = now.add(const Duration(milliseconds: 33));
    src.tick();
    return Future<void>.delayed(Duration.zero, () {
      final v = seen.last!;
      expect(v, hasLength(16));
      expect(v[3].peakDbfs, closeTo(-6, 0.1));
      expect(v[0].peakDbfs, lessThan(-100));
      now = now.add(const Duration(seconds: 3));
      src.tick();
      return Future<void>.delayed(Duration.zero, () {
        expect(seen.last, isNull, reason: 'no blocks for 2 s: the hub\'s meters again');
        src.dispose();
      });
    });
  });
}
