// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// P11v (ADR-0023 plan B): the pure parts of the laptop encoder: the tap's ring as mpv writes it, the
// frames on the 960 grid, the session's rules (want, standby, off, bad_key, a silent hub).
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:player_core/player_core.dart';
import 'package:player_core/src/laptop/frame_assembler.dart';
import 'package:player_core/src/laptop/laptop_proto.dart';
import 'package:player_core/src/laptop/laptop_session.dart';
import 'package:player_core/src/laptop/pcm_tap.dart';
import 'package:test/test.dart';

/// [frames] of interleaved s16 where channel c, frame n carries (c + 1) * 1000 + (n % 1000).
Uint8List s16Block(int channels, int frames, {int start = 0}) {
  final v = Int16List(channels * frames);
  for (var n = 0; n < frames; n++) {
    for (var c = 0; c < channels; c++) {
      v[n * channels + c] = (c + 1) * 1000 + ((start + n) % 1000);
    }
  }
  return v.buffer.asUint8List();
}

double s16(int c, int n) => ((c + 1) * 1000 + (n % 1000)) / 32768.0;

List<TapRecord> all(TapReader r) {
  final out = <TapRecord>[];
  for (;;) {
    final p = r.poll();
    if (p.records.isEmpty) return out;
    out.addAll(p.records);
  }
}

void main() {
  group('the tap ring', () {
    test('records as written: open, audio with positions, start, stop, reset with its discard', () {
      final view = Uint8List(tapMappingBytes);
      final w = TapWriter(view, channels: 8, epoch: 0x1234);
      final r = TapReader(view);
      expect(r.poll().records, isEmpty); // a reader starts at the end
      w.write(s16Block(8, 480));
      w.started(480);
      w.write(s16Block(8, 480, start: 480));
      w.stopped();
      w.reset(300);
      w.write(s16Block(8, 100, start: 660));
      final rs = all(r);
      expect(rs.map((x) => x.type == TapRecType.audio ? 'a${x.position}+${x.frames}' : '${x.event!.name}@${x.position}'),
          ['a0+480', 'start@480', 'a480+480', 'stop@960', 'reset@660', 'a660+100']);
      expect(rs[3].discarded, 0);
      expect(rs[4].discarded, 300);
      expect(rs[1].startId, 1);
      expect(rs[1].startPos, 0); // the 480 frames written before the start play first
      expect(rs[2].channels, 8);
      expect(rs[2].bits, 16);
      expect(rs.every((x) => x.epoch == 0x1234), isTrue);
      final h = r.header();
      expect(h.valid, isTrue);
      expect(h.open, isTrue);
      expect(h.position, 760);
      expect(Int16List.view(rs[0].data!.buffer)[3], 4000);
    });

    test('the ring wraps with a PAD record, and a reader that falls behind loses blocks but no garbage', () {
      final view = Uint8List(tapMappingBytes);
      final w = TapWriter(view, channels: 16, bits: 32);
      final r = TapReader(view);
      final block = Uint8List(16 * 4 * 480); // 30 KB
      var got = 0;
      // 3 ring lengths, read as it goes: every block arrives, in order.
      for (var i = 0; i < 3 * tapRingBytes ~/ block.length; i++) {
        w.write(block);
        for (final x in r.poll().records) {
          expect(x.position, got * 480);
          got++;
        }
      }
      expect(got, 3 * tapRingBytes ~/ block.length);
      // Now 2 ring lengths unread: the reader skips to the newest and says how much was lost.
      for (var i = 0; i < 2 * tapRingBytes ~/ block.length; i++) {
        w.write(block);
      }
      final p = r.poll();
      expect(p.lostBytes, greaterThan(0));
      w.write(block);
      final next = r.poll().records.single;
      expect(next.position, w.position - 480);
    });

    test('a new writer keeps the write position (a reader holding the mapping goes on)', () {
      final view = Uint8List(tapMappingBytes);
      final w1 = TapWriter(view, channels: 2);
      final r = TapReader(view);
      w1.write(s16Block(2, 100));
      w1.close();
      expect(all(r).length, 2);
      final w2 = TapWriter(view, channels: 2);
      w2.write(s16Block(2, 50));
      final p = r.poll();
      expect(p.writerChanged, isTrue);
      expect(p.records.map((x) => x.type), [TapRecType.event, TapRecType.audio]);
      expect(p.records.first.event, TapEvent.open);
      expect(p.records.last.epoch, w2.epoch);
      expect(w2.epoch, isNot(w1.epoch));
    });

    test('the named mapping on Windows: mpv\'s side made by a writer, read by another handle', () {
      final name = 'InclusiaTapTest-$pid';
      final m = TapMapping.create(name);
      final w = TapWriter(m.view, channels: 4, qpc: qpcNow, qpcFreq: qpcFrequency());
      final m2 = TapMapping.open(name)!;
      final r = m2.reader();
      w.write(s16Block(4, 960));
      final rs = all(r);
      expect(rs.single.frames, 960);
      expect(r.header().qpcFreq, qpcFrequency());
      expect(m2.loadWritePos(), m.loadWritePos());
      m2.close();
      m.close();
      expect(TapMapping.open(name), isNull);
    }, skip: Platform.isWindows ? null : 'Windows only');
  });

  group('frames on the grid', () {
    TapRecord audio(int pos, Uint8List data, {int ch = 8, int epoch = 7, int startId = 0, int startPos = 0, int bits = 16, bool isFloat = false, int rate = 48000}) =>
        TapRecord(
            type: TapRecType.audio,
            epoch: epoch,
            startId: startId,
            position: pos,
            startPos: startPos,
            qpc: 0,
            count: data.length ~/ (ch * bits ~/ 8),
            channels: ch,
            bits: bits,
            validBits: bits,
            isFloat: isFloat,
            rate: rate,
            discarded: 0,
            data: data);

    test('a channel and a mono mix, frames at 0, 960, ... from blocks of 441', () {
      final a = FrameAssembler(routes: const [StreamRoute(5, 4), StreamRoute(6, 6, 7), StreamRoute(7, -1)]);
      final frames = <PcmFrame>[];
      for (var p = 0; p < 441 * 10; p += 441) {
        frames.addAll(a.add(audio(p, s16Block(8, 441, start: p))));
      }
      expect(frames.map((f) => f.position), [0, 960, 1920, 2880]);
      expect(frames.first.fresh, isTrue);
      expect(frames[1].fresh, isFalse);
      final f = frames[1];
      for (final n in [0, 1, 500, 959]) {
        expect(f.mono[5]![n], closeTo(s16(4, 960 + n), 1e-9));
        expect(f.mono[6]![n], closeTo((s16(6, 960 + n) + s16(7, 960 + n)) / 2, 1e-9));
        expect(f.mono[7]![n], 0);
      }
    });

    test('the first frame of a card stream that starts off the grid is the next grid line', () {
      final a = FrameAssembler(routes: const [StreamRoute(5, 0)]);
      final fs = [...a.add(audio(500, s16Block(8, 3000, start: 500)))];
      expect(fs.map((f) => f.position), [960, 1920]); // 2880..3840 needs more than 3500
      expect(fs.first.mono[5]![0], closeTo(s16(0, 960), 1e-9));
    });

    test('a gap (lost block) starts again at the next grid line; a rewind (a seek) after the last frame made', () {
      final a = FrameAssembler(routes: const [StreamRoute(5, 0)]);
      expect(a.add(audio(0, s16Block(8, 1500))).map((f) => f.position), [0]);
      // block 1500..1980 lost
      final g = a.add(audio(1980, s16Block(8, 2000, start: 1980)));
      expect(g.map((f) => f.position), [2880]);
      expect(g.first.fresh, isTrue);
      expect(a.gaps, 1);
      // the card's buffer dropped 300 frames: positions go back from 3980 to 3680
      final r = a.add(audio(3680, s16Block(8, 2200, start: 3680)));
      expect(r.map((f) => f.position), [3840, 4800]);
      expect(a.rewinds, 1);
    });

    test('a new epoch starts its own grid', () {
      final a = FrameAssembler(routes: const [StreamRoute(5, 0)]);
      a.add(audio(0, s16Block(8, 1000)));
      final fs = a.add(audio(0, s16Block(8, 1000), epoch: 8));
      expect(fs.single.epoch, 8);
      expect(fs.single.position, 0);
      expect(a.epochs, 2);
    });

    test('24-in-32 and float samples read as -1..1', () {
      final i32 = Int32List(16 * 960);
      final f32 = Float32List(16 * 960);
      for (var n = 0; n < 960; n++) {
        i32[n * 16 + 9] = (0.25 * 2147483648).toInt() & ~0xff;
        f32[n * 16 + 9] = -0.5;
      }
      final a = FrameAssembler(routes: const [StreamRoute(10, 9)]);
      expect(a.add(audio(0, i32.buffer.asUint8List(), ch: 16, bits: 32)).single.mono[10]![10], closeTo(0.25, 1e-6));
      final b = FrameAssembler(routes: const [StreamRoute(10, 9)]);
      expect(b.add(audio(0, f32.buffer.asUint8List(), ch: 16, bits: 32, isFloat: true)).single.mono[10]![10], -0.5);
    });

    test('a card at 44.1 kHz gives no frames and says why', () {
      final a = FrameAssembler(routes: const [StreamRoute(5, 0)]);
      expect(a.add(audio(0, s16Block(8, 2000), rate: 44100)), isEmpty);
      expect(a.problem, contains('44100'));
    });

    test('start mode: positions from each start, its own epoch', () {
      final a = FrameAssembler(mode: EpochMode.start, routes: const [StreamRoute(5, 0)]);
      // position 5000 is 100 after the start at 4900: the first grid line is 960
      expect(a.add(audio(5000, s16Block(8, 2000), startId: 2, startPos: 4900)).single.position, 960);
      final e = FrameAssembler.startEpoch(7, 2);
      expect(a.current!.$1, e);
      expect(e, isNot(FrameAssembler.startEpoch(7, 3)));
    });

    test('routes of the hub\'s status: the enabled broadcasts (playing now) and phone-only streams', () {
      final h = HubStatus.fromJson({
        'broadcasts': [
          {'index': 1, 'enabled': true, 'usb_channel': 0, 'route': {'ch': 2, 'ch2': -1}},
          {'index': 2, 'enabled': false, 'usb_channel': 1},
          {'index': 3, 'enabled': true, 'usb_channel': 2, 'mix': true, 'mix_with': 3},
        ],
        'phone_streams': [
          {'index': 1, 'stream': 5, 'enabled': true, 'usb_channel': 4},
          {'index': 2, 'stream': 6, 'enabled': true, 'usb_channel': 5, 'mix': true, 'mix_with': 6},
          {'index': 3, 'stream': 7, 'enabled': false, 'usb_channel': 6},
        ],
      }, null);
      expect(laptopRoutesOf(h), const [StreamRoute(1, 2), StreamRoute(3, 2, 3), StreamRoute(5, 4), StreamRoute(6, 5, 6)]);
    });
  });

  group('the session', () {
    final key = Uint8List.fromList(List.generate(16, (i) => i));
    Uint8List status({LaptopCode code = LaptopCode.ok, int want = 0, int standby = 0, int flags = 1, List<int>? k}) => buildLaptop(
        LaptopMsg(type: LaptopType.status, code: code, flags: flags, hubEncodeMax: 4, epoch: 1, offsetUs: 32000, want: want, standby: standby, timeoutMs: 200, streamsMax: 8),
        code == LaptopCode.badKey ? null : (k ?? key));

    test('no key: no HELLO; HELLO once a second with the streams, the standby flag and the name', () {
      final s = LaptopSession(name: 'Inclusia Player 0.30.0', random: Random(1));
      final t0 = DateTime(2026, 10, 6, 20);
      expect(s.helloIfDue(t0), isNull);
      s.setKey(key);
      s.streamsMask = LaptopMsg.maskOf([1, 2, 3, 4, 5, 6, 7, 8]);
      final h = parseLaptop(s.helloIfDue(t0, epoch: 99, position: 4800)!, key);
      expect(h.type, LaptopType.hello);
      expect(h.flags, laptopFlagStandby);
      expect(h.streams, 0xff);
      expect(h.epoch, 99);
      expect(h.position, 4800);
      expect(h.name, 'Inclusia Player 0.30.0');
      expect(s.helloIfDue(t0.add(const Duration(milliseconds: 999))), isNull);
      expect(s.helloIfDue(t0.add(const Duration(milliseconds: 1000))), isNotNull);
      // before any card stream: an epoch of its own, never 0
      expect(parseLaptop(s.helloNow(t0)!, key).epoch, isNot(0));
    });

    test('frames only after STATUS ok, for want (and standby when the hub takes hand-offs), until the hub is silent for 3 s', () {
      final s = LaptopSession(name: 'p')..setKey(key);
      s.streamsMask = LaptopMsg.maskOf([1, 2, 3, 4, 5, 6]);
      final t0 = DateTime(2026, 10, 6, 20);
      expect(s.sendMask(t0), 0);
      s.onDatagram(status(want: LaptopMsg.maskOf([5, 6, 7]), standby: LaptopMsg.maskOf([1, 2, 3, 4])), t0);
      expect(LaptopMsg.streamList(s.sendMask(t0)), [1, 2, 3, 4, 5, 6]); // 7 has no route here
      s.standbyOffer = false;
      expect(LaptopMsg.streamList(s.sendMask(t0)), [5, 6]);
      s.standbyOffer = true;
      s.onDatagram(status(want: LaptopMsg.maskOf([5]), standby: LaptopMsg.maskOf([1]), flags: 0), t0);
      expect(LaptopMsg.streamList(s.sendMask(t0)), [5]); // the hub takes no hand-offs
      expect(s.sendMask(t0.add(const Duration(milliseconds: 2999))), isNot(0));
      expect(s.sendMask(t0.add(const Duration(seconds: 3))), 0);
      s.onDatagram(status(code: LaptopCode.off), t0);
      expect(s.sendMask(t0), 0);
    });

    test('bad_key (untagged) asks for the key again; a STATUS with another key is not taken', () {
      final s = LaptopSession(name: 'p')..setKey(key);
      s.streamsMask = 1 << 4;
      final t0 = DateTime(2026, 10, 6, 20);
      s.onDatagram(status(want: 1 << 4, k: List.filled(16, 9)), t0);
      expect(s.tagErrors, 1);
      expect(s.sendMask(t0), 0);
      s.onDatagram(status(code: LaptopCode.badKey), t0);
      expect(s.needKey, isTrue);
      expect(s.sendMask(t0), 0);
      s.setKey(Uint8List.fromList(List.filled(16, 3)));
      expect(s.needKey, isFalse);
    });

    test('AUDIO: sequence +1 per stream, the lookahead, the hub reads it back', () {
      final s = LaptopSession(name: 'p')..setKey(key);
      s.lookahead = 312;
      final pkt = Uint8List.fromList([0xf8, ...List.filled(319, 7)]);
      final a0 = parseLaptop(s.audio(5, 77, 0, pkt), key);
      final a1 = parseLaptop(s.audio(5, 77, 960, pkt), key);
      final b0 = parseLaptop(s.audio(6, 77, 0, pkt), key);
      expect([a0.seq, a1.seq, b0.seq], [0, 1, 0]);
      expect(a1.position, 960);
      expect(a1.lookahead, 312);
      expect(s.sent, {5: 2, 6: 1});
    });

    test('BYE carries no streams', () {
      final s = LaptopSession(name: 'p')..setKey(key);
      s.streamsMask = 0xf0;
      final b = parseLaptop(s.bye(epoch: 5, position: 960)!, key);
      expect(b.type, LaptopType.bye);
      expect(b.streams, 0);
    });
  });

  group('the epoch mode guard', () {
    test('placed, then all unmapped for 2 s right after a restart: count from each start (once)', () {
      final g = EpochModeGuard();
      final t = DateTime(2026, 10, 6, 20);
      expect(g.status(t, anyPlaced: true, allUnmapped: false), isNull);
      // unmapped without a restart: no change (the hub's own trouble)
      expect(g.status(t.add(const Duration(seconds: 5)), anyPlaced: false, allUnmapped: true), isNull);
      expect(g.status(t.add(const Duration(seconds: 8)), anyPlaced: false, allUnmapped: true), isNull);
      g.restarted(t.add(const Duration(seconds: 10)));
      expect(g.status(t.add(const Duration(seconds: 10, milliseconds: 500)), anyPlaced: false, allUnmapped: true), isNull);
      expect(g.status(t.add(const Duration(seconds: 12, milliseconds: 600)), anyPlaced: false, allUnmapped: true), EpochMode.start);
      expect(g.mode, EpochMode.start);
      expect(g.switches, 1);
    });

    test('never placed (a hub without USB positions yet): never switches', () {
      final g = EpochModeGuard();
      final t = DateTime(2026, 10, 6, 20);
      g.restarted(t);
      for (var i = 0; i < 20; i++) {
        expect(g.status(t.add(Duration(seconds: i)), anyPlaced: false, allUnmapped: true), isNull);
      }
    });
  });

  test('settings: JSON both ways; the PIN and the key never in the safe copy', () {
    const s = EncoderSettings(on: true, api: 'http://192.168.50.10/', pin: '1234', keyHex: '000102030405060708090a0b0c0d0e0f', routes: [StreamRoute(5, 4)]);
    final back = EncoderSettings.fromJson(s.toJson());
    expect(back.on, isTrue);
    expect(back.pin, '1234');
    expect(back.routes, const [StreamRoute(5, 4)]);
    expect(back.bitrate, 128000);
    expect(s.safeJson['pin'], isNull);
    expect(s.safeJson['key'], 'fixed');
  });
}
