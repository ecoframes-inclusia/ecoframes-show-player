// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// 0.51.0 (P17, ADR-0036; docs/multicast.md "The laptop's stereo frame: codec 2"): the laptop encoder's stereo:
// codec 2 against the hub's vectors (vectors.json `stereo.laptop`, `stereo.toc`, written from np_laptop.c), the
// session's HELLO codec 2 and its fallback to codec 1 on `bad_codec`, rule 3 ((L + R) at -6 dB) numerically, and
// which streams go stereo. Pure Dart (no libopus, no sockets).
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:player_core/src/laptop/encoder_service.dart';
import 'package:player_core/src/laptop/frame_assembler.dart';
import 'package:player_core/src/laptop/laptop_proto.dart';
import 'package:player_core/src/laptop/laptop_session.dart';
import 'package:player_core/src/laptop/pcm_tap.dart';
import 'package:test/test.dart';

const repo = '../../..';

/// vectors.json: the repo's, or LAPTOP_VECTORS (a copy).
Map<String, Object?>? _vectors() {
  final path = Platform.environment['LAPTOP_VECTORS'] ?? '$repo/common/components/net_proto/vectors/vectors.json';
  final f = File(path);
  if (!f.existsSync()) return null;
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

Uint8List _hex(String h) => Uint8List.fromList([for (var i = 0; i < h.length; i += 2) int.parse(h.substring(i, i + 2), radix: 16)]);

/// [frames] of interleaved s16 where channel c, frame n carries (c + 1) * 1000 + (n % 1000).
Uint8List _s16Block(int channels, int frames, {int start = 0}) {
  final v = Int16List(channels * frames);
  for (var n = 0; n < frames; n++) {
    for (var c = 0; c < channels; c++) {
      v[n * channels + c] = (c + 1) * 1000 + ((start + n) % 1000);
    }
  }
  return v.buffer.asUint8List();
}

double _s16(int c, int n) => ((c + 1) * 1000 + (n % 1000)) / 32768.0;

TapRecord _audio(int position, Uint8List data, {int ch = 8, int epoch = 7}) => TapRecord(
    type: TapRecType.audio,
    epoch: epoch,
    startId: 0,
    position: position,
    startPos: 0,
    qpc: 0,
    count: data.length ~/ (2 * ch),
    channels: ch,
    bits: 16,
    validBits: 16,
    isFloat: false,
    rate: 48000,
    discarded: 0,
    data: data);

void main() {
  final all = _vectors();
  final st = all?['stereo'] as Map<String, Object?>?;
  final lv = all?['laptop'] as Map<String, Object?>?;

  group('vectors.json stereo', () {
    late List<int> key;
    setUpAll(() => key = keyFromHex((lv!['constants'] as Map)['key'] as String));

    test('constants: codec 2 and the TOC bits', () {
      final c = st!['constants'] as Map;
      expect(c['laptop_codec_opus'], laptopCodecOpus);
      expect(c['laptop_codec_opus_stereo'], laptopCodecOpusStereo);
      expect(c['toc_stereo'], opusTocStereo);
      expect(opusChannels([c['toc_silence_mono'] as int]), 1);
      expect(opusChannels([c['toc_silence_stereo'] as int]), 2);
    });

    test('laptop: our bytes are the hub\'s (codec 2 AUDIO, HELLO codec 2) and every case reads as np_laptop_parse', () {
      for (final e in (st!['laptop'] as List).cast<Map<String, Object?>>()) {
        final name = e['name'] as String;
        final bytes = _hex(e['hex'] as String);
        if (e['ok'] != true) {
          expect(() => parseLaptop(bytes, key), throwsA(isA<LaptopFormatException>().having((x) => x.error, 'error', e['error'])), reason: name);
          continue;
        }
        final m = e['msg'] as Map<String, Object?>;
        final pos = int.parse(m['position'] as String, radix: 16);
        final LaptopMsg ours;
        if (m['type'] == 'audio') {
          ours = LaptopMsg.audio(
              stream: m['stream'] as int,
              epoch: m['epoch'] as int,
              position: pos,
              seq: m['seq'] as int,
              lookahead: m['lookahead'] as int,
              payload: _hex(m['payload'] as String),
              codec: m['codec'] as int);
        } else {
          ours = LaptopMsg(
              type: LaptopType.hello,
              flags: m['flags'] as int,
              codec: m['codec'] as int,
              epoch: m['epoch'] as int,
              position: pos,
              streams: m['streams'] as int,
              lookahead: m['lookahead'] as int,
              name: m['name'] as String);
        }
        expect(hexOf(buildLaptop(ours, key)), e['hex'], reason: name);
        final back = parseLaptop(bytes, key);
        expect(back.authentic, e['authentic'], reason: name);
        expect(back.codec, m['codec'], reason: name);
        if (m['type'] == 'audio') {
          expect(back.stream, m['stream']);
          expect(hexOf(back.payload), m['payload']);
          expect(opusChannels(back.payload), 2);
        } else {
          expect(back.type, LaptopType.hello);
          expect(back.streams, m['streams']);
          expect(back.name, m['name']);
        }
      }
    });

    test('toc: channels and samples as np_opus_channels / np_opus_frame_samples_ch', () {
      for (final e in (st!['toc'] as List).cast<Map<String, Object?>>()) {
        final toc = [e['toc'] as int];
        expect(opusChannels(toc), e['channels'], reason: '${e['toc']}');
        expect(opusFrameSamplesCh(toc, 1), e['samples_mono'], reason: '${e['toc']} mono');
        expect(opusFrameSamplesCh(toc, 2), e['samples_stereo'], reason: '${e['toc']} stereo');
        expect(opusFrameSamplesCh(toc, 1), opusFrameSamples(toc));
        expect(opusFrameSamplesCh(toc, 3), 0);
      }
    });
  }, skip: st == null || lv == null ? 'vectors.json has no `stereo` key (contract p4-mcast stereo not merged; LAPTOP_VECTORS names a copy)' : null);

  test('codec 2 by hand: a stereo frame reads, a mono one under codec 2 and a stereo one under codec 1 are malformed', () {
    final key = List.generate(16, (i) => i);
    Uint8List frame(int toc) => Uint8List.fromList([toc, ...List.filled(159, 0x55)]);
    Uint8List msg(int codec, int toc) =>
        buildLaptop(LaptopMsg.audio(stream: 5, epoch: 7, position: 960, seq: 1, lookahead: 312, payload: frame(toc), codec: codec), key);
    expect(parseLaptop(msg(laptopCodecOpusStereo, 0xfc), key).codec, laptopCodecOpusStereo);
    expect(parseLaptop(msg(laptopCodecOpus, 0xf8), key).codec, laptopCodecOpus);
    expect(() => parseLaptop(msg(laptopCodecOpusStereo, 0xf8), key), throwsA(isA<LaptopFormatException>()));
    expect(() => parseLaptop(msg(laptopCodecOpus, 0xfc), key), throwsA(isA<LaptopFormatException>()));
    expect(() => parseLaptop(msg(laptopCodecOpusStereo, 0xfd), key), throwsA(isA<LaptopFormatException>())); // two frames
    // another codec value: the mono rule, as before
    expect(parseLaptop(msg(9, 0xf8), key).codec, 9);
  });

  group('the session: HELLO codec 2 and the fallback', () {
    final key = Uint8List.fromList(List.generate(16, (i) => i));
    final t0 = DateTime(2026, 10, 30, 20);
    Uint8List status({LaptopCode code = LaptopCode.ok, int want = 0, List<int>? k}) => buildLaptop(
        LaptopMsg(type: LaptopType.status, code: code, flags: 1, hubEncodeMax: 4, epoch: 1, offsetUs: 32000, want: want, timeoutMs: 200, streamsMax: 8),
        code == LaptopCode.badKey ? null : (k ?? key));

    LaptopSession session(List<String> log) => LaptopSession(name: 'p', random: Random(1), log: log.add)
      ..setKey(key)
      ..streamsMask = LaptopMsg.maskOf([5, 6, 7, 8]);

    test('no stereo streams: HELLO codec 1, today\'s bytes; nothing in stereo', () {
      final s = session([]);
      expect(s.helloCodec, laptopCodecOpus);
      expect(parseLaptop(s.helloIfDue(t0)!, key).codec, laptopCodecOpus);
      s.onDatagram(status(want: LaptopMsg.maskOf([5, 6])), t0);
      expect(s.stereoSendMask(t0), 0);
      expect(s.sendsStereo(5, t0), isFalse);
    });

    test('stereo streams: HELLO codec 2; the hub\'s ok -> those streams in stereo (of the wanted ones), the others mono', () {
      final s = session([])..stereoMask = LaptopMsg.maskOf([5, 7]);
      expect(s.helloCodec, laptopCodecOpusStereo);
      final h = parseLaptop(s.helloIfDue(t0)!, key);
      expect(h.codec, laptopCodecOpusStereo);
      expect(h.streams, LaptopMsg.maskOf([5, 6, 7, 8]));
      expect(s.sendsStereo(5, t0), isFalse, reason: 'not before the hub\'s answer');
      s.onDatagram(status(want: LaptopMsg.maskOf([5, 6])), t0.add(const Duration(milliseconds: 3)));
      final t1 = t0.add(const Duration(milliseconds: 4));
      expect(s.stereoAccepted(t1), isTrue);
      expect(LaptopMsg.streamList(s.stereoSendMask(t1)), [5], reason: '7 is stereo but not wanted; 6 is mono');
      expect(s.sendsStereo(6, t1), isFalse);
      expect(s.stereoRefused, isFalse);
      // the hub goes silent: nothing at all
      expect(s.stereoSendMask(t0.add(const Duration(seconds: 4))), 0);
    });

    test('bad_codec: HELLO codec 1 at once, every stream mono, logged once, remembered until a new key', () {
      final log = <String>[];
      final s = session(log)..stereoMask = LaptopMsg.maskOf([5]);
      expect(parseLaptop(s.helloIfDue(t0)!, key).codec, laptopCodecOpusStereo);
      s.onDatagram(status(code: LaptopCode.badCodec), t0.add(const Duration(milliseconds: 2)));
      expect(s.stereoRefused, isTrue);
      expect(s.badCodecs, 1);
      expect(s.accepting(t0), isFalse, reason: 'bad_codec is not ok: no frames until the codec-1 answer');
      expect(log.where((l) => l.contains('bad_codec')), hasLength(1));
      // the codec-1 HELLO is due at once (not a second later)
      final t1 = t0.add(const Duration(milliseconds: 4));
      final h = s.helloIfDue(t1);
      expect(h, isNotNull);
      expect(parseLaptop(h!, key).codec, laptopCodecOpus);
      s.onDatagram(status(want: LaptopMsg.maskOf([5, 6])), t1.add(const Duration(milliseconds: 600)));
      final t2 = t1.add(const Duration(milliseconds: 601));
      expect(LaptopMsg.streamList(s.sendMask(t2)), [5, 6]);
      expect(s.stereoSendMask(t2), 0, reason: 'stream 5 goes mono by rule 3');
      // later HELLOs stay codec 1 on this hub connection, and a second bad_codec logs nothing more
      expect(parseLaptop(s.helloIfDue(t2.add(const Duration(seconds: 1)))!, key).codec, laptopCodecOpus);
      s.onDatagram(status(code: LaptopCode.badCodec), t2.add(const Duration(seconds: 1)));
      expect(log.where((l) => l.contains('bad_codec')), hasLength(1));
      // the hub restarted (a new key, perhaps a newer build): codec 2 is asked again
      s.setKey(Uint8List.fromList(List.filled(16, 3)));
      expect(s.stereoRefused, isFalse);
      expect(s.helloCodec, laptopCodecOpusStereo);
    });

    test('an ok right after a codec-1 HELLO is not taken as the yes to codec 2 (a plan just turned a stream stereo)', () {
      final s = session([]);
      s.helloIfDue(t0); // codec 1
      s.onDatagram(status(want: LaptopMsg.maskOf([5])), t0.add(const Duration(milliseconds: 2)));
      s.stereoMask = LaptopMsg.maskOf([5]);
      final t1 = t0.add(const Duration(milliseconds: 100));
      expect(parseLaptop(s.helloNow(t1)!, key).codec, laptopCodecOpusStereo);
      // the codec-1 HELLO's answer, late: mono goes on
      s.onDatagram(status(want: LaptopMsg.maskOf([5])), t1.add(const Duration(milliseconds: 1)));
      expect(s.sendsStereo(5, t1.add(const Duration(milliseconds: 2))), isFalse);
      expect(s.shouldSend(5, t1.add(const Duration(milliseconds: 2))), isTrue, reason: 'mono frames meanwhile');
      // the next HELLO (codec 2) and its ok: stereo
      final t2 = t0.add(const Duration(milliseconds: 1200));
      expect(parseLaptop(s.helloIfDue(t2)!, key).codec, laptopCodecOpusStereo);
      s.onDatagram(status(want: LaptopMsg.maskOf([5])), t2.add(const Duration(milliseconds: 2)));
      expect(s.sendsStereo(5, t2.add(const Duration(milliseconds: 3))), isTrue);
      // the plan drops the stereo version: HELLO codec 1, mono at once
      s.stereoMask = 0;
      final t3 = t2.add(const Duration(milliseconds: 1000));
      expect(parseLaptop(s.helloIfDue(t3)!, key).codec, laptopCodecOpus);
      expect(s.sendsStereo(5, t3), isFalse);
    });

    test('AUDIO with codec 2 from the session: the hub reads a stereo frame; BYE says the codec of the HELLOs', () {
      final s = session([])..stereoMask = LaptopMsg.maskOf([5]);
      final pkt = Uint8List.fromList([0xfc, ...List.filled(319, 7)]);
      final a = parseLaptop(s.audio(5, 77, 960, pkt, codec: laptopCodecOpusStereo), key);
      expect(a.codec, laptopCodecOpusStereo);
      expect(a.seq, 0);
      expect(parseLaptop(s.bye(epoch: 77)!, key).codec, laptopCodecOpusStereo);
      s.stereoRefused = true;
      expect(parseLaptop(s.bye(epoch: 77)!, key).codec, laptopCodecOpus);
    });
  });

  group('rule 3 and the stereo routes', () {
    test('monoOfPair is (L + R) at -6 dB: the centre keeps its level, one side alone is 6 dB down', () {
      expect(monoOfPair(0.5, 0.5), 0.5); // centre (dialogue): its exact level
      expect(monoOfPair(0.8, 0), 0.4);
      expect(20 * log(monoOfPair(1, 0)) / ln10, closeTo(-6.02, 0.01));
      expect(monoOfPair(0.3, -0.3), 0); // opposite phase cancels, as the router
      expect(monoOfPair(-1, -1), -1);
    });

    test('a stereo route: L = its channel, R = the next (or ch2); the mono is rule 3, the pair stays apart', () {
      const r = StreamRoute(5, 2, -1, true);
      expect([r.isStereo, r.left, r.right, r.mix, r.mixWith], [true, 2, 3, true, 3]);
      const r2 = StreamRoute(6, 4, 5, true);
      expect([r2.left, r2.right], [4, 5]);
      const silence = StreamRoute(7, -1, -1, true);
      expect([silence.isStereo, silence.mix, silence.right], [false, false, -1]);
      expect(const StreamRoute(5, 2).withStereo(true), r);
      expect(r.withStereo(false), const StreamRoute(5, 2));
      expect(r, isNot(const StreamRoute(5, 2)));
      expect(StreamRoute.fromJson(r.toJson()), r);
      expect(const StreamRoute(5, 2).toJson().containsKey('stereo'), isFalse, reason: 'mono routes: today\'s JSON');
    });

    test('the assembler: a stereo version\'s frame carries L, R interleaved and its mono by rule 3; mono routes as before', () {
      final a = FrameAssembler(routes: const [StreamRoute(5, 2, -1, true), StreamRoute(6, 6, 7), StreamRoute(7, 4)]);
      final frames = <PcmFrame>[];
      for (var p = 0; p < 441 * 7; p += 441) {
        frames.addAll(a.add(_audio(p, _s16Block(8, 441, start: p))));
      }
      expect(frames.map((f) => f.position), [0, 960, 1920]);
      final f = frames[1];
      expect(f.stereo.keys, [5], reason: 'only the stereo version has a pair');
      expect(f.stereo[5]!.length, 2 * laptopFrame);
      for (final n in [0, 1, 500, 959]) {
        final l = _s16(2, 960 + n), r = _s16(3, 960 + n);
        expect(f.stereo[5]![2 * n], closeTo(l, 1e-6));
        expect(f.stereo[5]![2 * n + 1], closeTo(r, 1e-6));
        expect(f.mono[5]![n], closeTo((l + r) * 0.5, 1e-6), reason: 'rule 3');
        expect(f.mono[6]![n], closeTo((_s16(6, 960 + n) + _s16(7, 960 + n)) / 2, 1e-6), reason: 'a mix route: the same rule');
        expect(f.mono[7]![n], closeTo(_s16(4, 960 + n), 1e-6));
      }
    });

    test('a stereo version whose right channel the card does not have: left only, never a crash', () {
      final a = FrameAssembler(routes: const [StreamRoute(5, 7, -1, true)]); // right would be USB 9 of 8
      final f = a.add(_audio(0, _s16Block(8, 960))).single;
      expect(f.stereo[5]![0], closeTo(_s16(7, 0), 1e-6));
      expect(f.stereo[5]![1], 0);
      expect(f.mono[5]![0], closeTo(_s16(7, 0), 1e-6));
    });

    test('settings: the stereo streams both ways in JSON; none = today\'s JSON', () {
      const s = EncoderSettings(on: true, stereo: [5, 7], routes: [StreamRoute(5, 4), StreamRoute(6, 6, 7, true)]);
      final back = EncoderSettings.fromJson(s.toJson());
      expect(back.stereo, [5, 7]);
      expect(back.routes, const [StreamRoute(5, 4), StreamRoute(6, 6, 7, true)]);
      expect(const EncoderSettings().toJson().containsKey('stereo'), isFalse);
      expect(EncoderSettings.fromJson({'stereo': [0, 3, 17, 'x']}).stereo, [3], reason: 'only stream numbers 1..16');
    });
  });
}
