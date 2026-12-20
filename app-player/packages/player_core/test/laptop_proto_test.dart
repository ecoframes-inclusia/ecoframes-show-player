// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// The laptop-encoded streams' messages against the hub's own byte vectors (vectors.json key `laptop`,
// written from np_laptop.c; docs/multicast.md "Byte vectors"). P11v.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:player_core/src/laptop/laptop_proto.dart';
import 'package:test/test.dart';

const repo = '../../..';

/// vectors.json: the repo's, or LAPTOP_VECTORS (a copy, before the contract branch is merged).
Map<String, Object?>? _laptopVectors() {
  final path = Platform.environment['LAPTOP_VECTORS'] ?? '$repo/common/components/net_proto/vectors/vectors.json';
  final f = File(path);
  if (!f.existsSync()) return null;
  final all = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
  return all['laptop'] as Map<String, Object?>?;
}

Uint8List _hex(String h) => Uint8List.fromList([for (var i = 0; i < h.length; i += 2) int.parse(h.substring(i, i + 2), radix: 16)]);

LaptopMsg _msgOf(Map<String, Object?> m) {
  final type = switch (m['type']) { 'audio' => LaptopType.audio, 'hello' => LaptopType.hello, 'bye' => LaptopType.bye, _ => LaptopType.status };
  int pos() => int.parse(m['position'] as String, radix: 16);
  return switch (type) {
    LaptopType.audio => LaptopMsg(
        type: type,
        stream: m['stream'] as int,
        codec: m['codec'] as int,
        flags: m['flags'] as int,
        epoch: m['epoch'] as int,
        position: pos(),
        seq: m['seq'] as int,
        lookahead: m['lookahead'] as int,
        payload: _hex(m['payload'] as String)),
    LaptopType.hello || LaptopType.bye => LaptopMsg(
        type: type,
        flags: m['flags'] as int,
        codec: m['codec'] as int,
        epoch: m['epoch'] as int,
        position: pos(),
        streams: m['streams'] as int,
        lookahead: m['lookahead'] as int,
        name: m['name'] as String),
    LaptopType.status => LaptopMsg(
        type: type,
        code: LaptopCode.named(m['code'] as String)!,
        flags: m['flags'] as int,
        hubEncodeMax: m['hub_encode_max'] as int,
        epoch: m['epoch'] as int,
        offsetUs: m['offset_us'] as int,
        want: m['want'] as int,
        standby: m['standby'] as int,
        timeoutMs: m['timeout_ms'] as int,
        streamsMax: m['streams_max'] as int,
        capacity: m['capacity'] as int,
        source: [for (final s in m['source'] as List) StreamSource.named(s as String)],
        health: [for (final s in m['health'] as List) StreamHealth.named(s as String)]),
  };
}

void main() {
  test('SipHash-2-4: the reference vectors (key 00..0f, messages 00, 00 01, ...)', () {
    final key = List.generate(16, (i) => i);
    // From the SipHash paper's vectors.h (the first two and the 15-byte one), little endian.
    int le(String h) => _hex(h).reversed.fold(0, (v, b) => (v << 8) | b);
    expect(siphash24(key, const []), le('310e0edd47db6f72'));
    expect(siphash24(key, const [0]), le('fd67dc93c539f874'));
    expect(siphash24(key, List.generate(15, (i) => i)), le('e545be4961ca29a1'));
    expect(siphash24(key, List.generate(63, (i) => i)), le('724506eb4c328a95'));
  });

  test('opusFrameSamples: one mono frame by its TOC byte', () {
    expect(opusFrameSamples(const [0xf8]), 960); // CELT FB 20 ms
    expect(opusFrameSamples(const [0xfc]), 0); // stereo
    expect(opusFrameSamples(const [0xf9]), 0); // two frames
    expect(opusFrameSamples(const [0x08]), 960); // SILK 20 ms
    expect(opusFrameSamples(const [0x78]), 960); // hybrid 20 ms
    expect(opusFrameSamples(const []), 0);
  });

  test('keyFromHex', () {
    expect(keyFromHex('000102030405060708090a0b0c0d0e0f'), List.generate(16, (i) => i));
    expect(() => keyFromHex('0001'), throwsFormatException);
    expect(hexOf(keyFromHex('ffeeddccbbaa99887766554433221100')), 'ffeeddccbbaa99887766554433221100');
  });

  final v = _laptopVectors();
  group('vectors.json laptop', () {
    late List<int> key;
    setUpAll(() => key = keyFromHex((v!['constants'] as Map)['key'] as String));

    test('constants', () {
      final c = v!['constants'] as Map;
      expect(c['version'], laptopVersion);
      expect(c['port_default'], laptopPortDefault);
      expect(c['max_streams'], laptopMaxStreams);
      expect(c['audio_hdr'], laptopAudioHdr);
      expect(c['msg_len'], laptopMsgLen);
      expect(c['name_max'], laptopNameMax);
      expect(c['frame'], laptopFrame);
      expect(c['hello_ms'], laptopHelloMs);
      expect(c['timeout_ms'], laptopTimeoutMs);
      expect(c['payload_max'], laptopPayloadMax);
      expect(c['flag_standby'], laptopFlagStandby);
      expect((c['types'] as Map)['status'], LaptopType.status.code);
      for (final e in (c['codes'] as Map).entries) {
        expect(LaptopCode.named(e.key as String)!.index, e.value, reason: '${e.key}');
      }
      for (final e in (c['sources'] as Map).entries) {
        expect(StreamSource.named(e.key as String).index, e.value);
      }
      for (final e in (c['health'] as Map).entries) {
        expect(StreamHealth.named(e.key as String).index, e.value);
      }
    });

    test('messages: our bytes are the hub\'s, and read back', () {
      for (final e in (v!['messages'] as List).cast<Map<String, Object?>>()) {
        final m = _msgOf(e['msg'] as Map<String, Object?>);
        final bytes = buildLaptop(m, m.untagged ? null : key);
        expect(hexOf(bytes), e['hex'], reason: e['name'] as String);
        expect(bytes.length, e['len']);
        final back = parseLaptop(bytes, key);
        expect(back.type, m.type);
        expect(back.epoch, m.epoch);
        if (m.type == LaptopType.audio) {
          expect(back.position, m.position, reason: e['name'] as String);
          expect(back.payload, m.payload);
        }
        if (m.type == LaptopType.status) {
          expect(back.want, m.want);
          expect(back.source, m.source);
          expect(back.health, m.health);
          expect(back.authentic, !m.untagged);
        }
        if (m.type == LaptopType.hello) expect(back.name, m.name);
      }
    });

    test('parse: every case as np_laptop_parse reads it', () {
      final other = List.generate(16, (i) => 0xf0 ^ i);
      for (final e in (v!['parse'] as List).cast<Map<String, Object?>>()) {
        final bytes = _hex(e['hex'] as String);
        final k = e['vector_key'] == true ? key : other;
        if (e['ok'] == true) {
          final m = parseLaptop(bytes, k);
          expect(m.authentic, e['authentic'], reason: e['name'] as String);
          final want = e['msg'] as Map<String, Object?>?;
          if (want != null && want['type'] == 'audio') {
            expect(m.stream, want['stream']);
            expect(m.position, int.parse(want['position'] as String, radix: 16));
            expect(hexOf(m.payload), want['payload']);
          }
        } else {
          expect(() => parseLaptop(bytes, k), throwsA(isA<LaptopFormatException>().having((x) => x.error, 'error', e['error'])),
              reason: e['name'] as String);
        }
      }
    });

    test('opus_frame_samples', () {
      for (final e in (v!['opus_frame_samples'] as List).cast<Map<String, Object?>>()) {
        expect(opusFrameSamples(_hex(e['toc'] as String)), e['samples'], reason: e['toc'] as String);
      }
    });
  }, skip: v == null ? 'vectors.json has no `laptop` key yet (contract/multicast-laptop-encoded not merged; LAPTOP_VECTORS names a copy)' : null);

  test('build refuses what the hub would not read', () {
    final key = List.generate(16, (i) => i);
    expect(() => buildLaptop(LaptopMsg.audio(stream: 0, epoch: 1, position: 0, seq: 0, lookahead: 312, payload: Uint8List.fromList([0xf8])), key),
        throwsA(isA<LaptopFormatException>()));
    expect(() => buildLaptop(LaptopMsg.audio(stream: 5, epoch: 0, position: 0, seq: 0, lookahead: 312, payload: Uint8List.fromList([0xf8])), key),
        throwsA(isA<LaptopFormatException>()));
    expect(() => buildLaptop(LaptopMsg(type: LaptopType.hello, epoch: 1, name: 'x' * 33), key), throwsA(isA<LaptopFormatException>()));
    // A full 32-byte name has no NUL and reads back whole.
    final h = buildLaptop(LaptopMsg(type: LaptopType.hello, epoch: 1, name: 'y' * 32), key);
    expect(parseLaptop(h, key).name, 'y' * 32);
  });
}
