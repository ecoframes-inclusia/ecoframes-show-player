// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The laptop-encoded streams' wire format (ADR-0023 plan B; docs/multicast.md "Laptop-encoded
/// streams", "The input port and its messages"): AUDIO, HELLO and BYE from the laptop to the hub's
/// UDP port 5100, STATUS back, each ending in a SipHash-2-4 tag made with the hub's key of this boot.
/// Byte for byte as common/components/net_proto/src/np_laptop.c (checked against its vectors, key
/// `laptop` of vectors.json, in test/laptop_proto_test.dart; 0.51.0 (P17, ADR-0036): the stereo frame, codec 2,
/// against `stereo.laptop` in test/laptop_stereo_test.dart). Pure Dart.
library;

import 'dart:convert';
import 'dart:typed_data';

const laptopVersion = 1;
const laptopPortDefault = 5100;
const laptopMaxStreams = 16;
const laptopTagLen = 8;
const laptopAudioHdr = 32;
const laptopPayloadMax = 1275;
const laptopMsgLen = 68;
const laptopNameMax = 32;
const laptopFrame = 960;
const laptopLookaheadMax = 960;
const laptopHelloMs = 1000;
const laptopGoneMs = 3000;
const laptopTimeoutMs = 200;
const laptopCodecOpus = 1;

/// 0.51.0 (P17, ADR-0036; docs/multicast.md "The laptop's stereo frame: codec 2"): AUDIO carries one 20 ms
/// **stereo** Opus frame (TOC code 0, s bit 1); a HELLO with codec 2 says the laptop sends its stereo streams in
/// stereo. A hub without stereo (every hub up to the stereo round S2) answers `bad_codec`.
const laptopCodecOpusStereo = 2;
const laptopFlagStandby = 1;

/// The TOC byte's stereo bit (RFC 6716 3.1, `NP_OPUS_TOC_STEREO`).
const opusTocStereo = 0x04;

/// The largest frame the hub takes (its RTP packet size, 204 kbit/s); longer ones are dropped.
const laptopHubPayloadMax = 512;

const _magic = [0x41, 0x43, 0x4c]; // "ACL"

enum LaptopType {
  audio(1),
  hello(2),
  bye(3),
  status(16);

  const LaptopType(this.code);
  final int code;

  static LaptopType? of(int c) => switch (c) { 1 => audio, 2 => hello, 3 => bye, 16 => status, _ => null };
}

/// STATUS codes (byte 5).
enum LaptopCode {
  ok,
  off,
  badKey,
  badCodec,
  version;

  String get wire => const ['ok', 'off', 'bad_key', 'bad_codec', 'version'][index];
  static LaptopCode? of(int c) => c >= 0 && c < values.length ? values[c] : null;
  static LaptopCode? named(String s) => values.where((v) => v.wire == s).firstOrNull;
}

/// Where a stream's frames come from, in STATUS and the control API.
enum StreamSource {
  off,
  hub,
  laptop,

  /// Should come from the laptop and nothing usable came: quiet (announced, no audio).
  none,

  /// 0.46.2 (P12s, contract/multicast-encoder-source): the frames come from the encoder card (the second P4,
  /// `hub_api_stream_source_t` 4, `np_laptop_source_name` "encoder"). Status only: the laptop protocol keeps its four
  /// values 0..3 ([of]); [ofStatus] and [named] read all five.
  encoder;

  String get wire => name;

  /// The laptop wire's STATUS byte: 0..3 only (an encoder source is never written on that wire).
  static StreamSource of(int c) => c >= 0 && c <= none.index ? values[c] : off;

  /// The control API's number (0..4, `encoder` is 4).
  static StreamSource ofStatus(int c) => c >= 0 && c < values.length ? values[c] : off;
  static StreamSource named(String? s) => values.where((v) => v.wire == s).firstOrNull ?? off;
}

enum StreamHealth {
  ok,
  waiting,
  late,
  missing,
  unmapped,
  overload;

  String get wire => name;
  static StreamHealth of(int c) => c >= 0 && c < values.length ? values[c] : ok;
  static StreamHealth named(String? s) => values.where((v) => v.wire == s).firstOrNull ?? ok;
}

class LaptopFormatException implements Exception {
  const LaptopFormatException(this.error, [this.why = '']);

  /// `malformed`, `tag` or `invalid` (np_proto's error names in the vectors).
  final String error;
  final String why;

  @override
  String toString() => 'LaptopFormatException($error${why.isEmpty ? '' : ': $why'})';
}

// ---- SipHash-2-4 (np_siphash24) --------------------------------------------------------------

int _rotl(int x, int b) => (x << b) | (x >>> (64 - b));

int _le64(Uint8List b, int o) {
  var v = 0;
  for (var i = 7; i >= 0; i--) {
    v = (v << 8) | b[o + i];
  }
  return v;
}

/// SipHash-2-4 of [data] with the 16-byte [key], as a 64-bit number (Dart's int holds its bits).
int siphash24(List<int> key, List<int> data) {
  final k = Uint8List.fromList(key);
  if (k.length != 16) throw ArgumentError('the key has 16 bytes');
  final k0 = _le64(k, 0), k1 = _le64(k, 8);
  var v0 = 0x736f6d6570736575 ^ k0;
  var v1 = 0x646f72616e646f6d ^ k1;
  var v2 = 0x6c7967656e657261 ^ k0;
  var v3 = 0x7465646279746573 ^ k1;
  void round() {
    v0 += v1;
    v1 = _rotl(v1, 13);
    v1 ^= v0;
    v0 = _rotl(v0, 32);
    v2 += v3;
    v3 = _rotl(v3, 16);
    v3 ^= v2;
    v0 += v3;
    v3 = _rotl(v3, 21);
    v3 ^= v0;
    v2 += v1;
    v1 = _rotl(v1, 17);
    v1 ^= v2;
    v2 = _rotl(v2, 32);
  }

  final d = data is Uint8List ? data : Uint8List.fromList(data);
  final n = d.length;
  final end = n - n % 8;
  for (var o = 0; o < end; o += 8) {
    final m = _le64(d, o);
    v3 ^= m;
    round();
    round();
    v0 ^= m;
  }
  var b = n << 56;
  for (var i = n % 8 - 1; i >= 0; i--) {
    b |= d[end + i] << (8 * i);
  }
  v3 ^= b;
  round();
  round();
  v0 ^= b;
  v2 ^= 0xff;
  round();
  round();
  round();
  round();
  return v0 ^ v1 ^ v2 ^ v3;
}

/// The key from the control API's 32 lowercase hex digits (`GET /api/v1/laptop-input`).
Uint8List keyFromHex(String hex) {
  final h = hex.trim();
  if (!RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(h)) throw const FormatException('the key is 32 hex digits');
  return Uint8List.fromList([for (var i = 0; i < 32; i += 2) int.parse(h.substring(i, i + 2), radix: 16)]);
}

String hexOf(List<int> b) => [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();

/// Samples of one mono Opus frame from its TOC byte (np_opus_frame_samples): 0 when the packet is
/// empty, stereo or holds more than one frame.
int opusFrameSamples(List<int> pkt) {
  if (pkt.isEmpty || (pkt[0] & 0x07) != 0) return 0;
  final config = pkt[0] >> 3;
  const silk = [480, 960, 1920, 2880];
  const celt = [120, 240, 480, 960];
  if (config < 12) return silk[config % 4];
  if (config < 16) return config.isOdd ? 960 : 480;
  return celt[config % 4];
}

/// 0.51.0 (P17): the channels a packet's TOC says (np_opus_channels): 1, 2 (s bit), 0 for an empty packet.
int opusChannels(List<int> pkt) => pkt.isEmpty ? 0 : (pkt[0] & opusTocStereo != 0 ? 2 : 1);

/// 0.51.0 (P17): samples of one frame of [channels] (1 or 2) by its TOC (np_opus_frame_samples_ch): 0 when the s
/// bit says other channels, else as [opusFrameSamples]. `opusFrameSamplesCh(p, 1) == opusFrameSamples(p)`.
int opusFrameSamplesCh(List<int> pkt, int channels) {
  if ((channels != 1 && channels != 2) || opusChannels(pkt) != channels) return 0;
  return opusFrameSamples([pkt[0] & ~opusTocStereo]);
}

// ---- messages -------------------------------------------------------------------------------

/// One message (np_laptop_msg_t): the fields of its [type]; the others stay 0.
class LaptopMsg {
  LaptopMsg({
    required this.type,
    this.version = laptopVersion,
    this.stream = 0,
    this.codec = laptopCodecOpus,
    this.flags = 0,
    this.epoch = 0,
    this.position = 0,
    this.seq = 0,
    this.lookahead = 0,
    Uint8List? payload,
    this.streams = 0,
    this.name = '',
    this.code = LaptopCode.ok,
    this.hubEncodeMax = 0,
    this.offsetUs = 0,
    this.want = 0,
    this.standby = 0,
    this.timeoutMs = 0,
    this.streamsMax = 0,
    this.capacity = 0,
    List<StreamSource>? source,
    List<StreamHealth>? health,
    this.authentic = true,
  })  : payload = payload ?? Uint8List(0),
        source = source ?? List.filled(laptopMaxStreams, StreamSource.off),
        health = health ?? List.filled(laptopMaxStreams, StreamHealth.ok);

  final LaptopType type;
  final int version;

  // AUDIO
  final int stream;
  final int codec;
  final int flags;
  final int epoch;
  final int position;
  final int seq;
  final int lookahead;
  final Uint8List payload;

  // HELLO / BYE (flags, codec, epoch, position, lookahead as above)
  final int streams;
  final String name;

  // STATUS
  final LaptopCode code;
  final int hubEncodeMax;
  final int offsetUs;
  final int want;
  final int standby;
  final int timeoutMs;
  final int streamsMax;
  final int capacity;
  final List<StreamSource> source;
  final List<StreamHealth> health;

  /// False for the untagged `bad_key` STATUS.
  final bool authentic;

  bool get untagged => type == LaptopType.status && code == LaptopCode.badKey;

  /// [codec] 0.51.0 (P17): [laptopCodecOpusStereo] for a stereo frame.
  static LaptopMsg audio(
          {required int stream,
          required int epoch,
          required int position,
          required int seq,
          required int lookahead,
          required Uint8List payload,
          int codec = laptopCodecOpus}) =>
      LaptopMsg(type: LaptopType.audio, stream: stream, codec: codec, epoch: epoch, position: position, seq: seq, lookahead: lookahead, payload: payload);

  /// Streams as a list of numbers 1..16 from a bit mask.
  static List<int> streamList(int mask) => [for (var s = 1; s <= laptopMaxStreams; s++) if (mask & (1 << (s - 1)) != 0) s];
  static int maskOf(Iterable<int> streams) => streams.fold(0, (m, s) => s >= 1 && s <= laptopMaxStreams ? m | (1 << (s - 1)) : m);
}

void _be16(Uint8List b, int o, int v) {
  b[o] = (v >> 8) & 0xff;
  b[o + 1] = v & 0xff;
}

void _be32(Uint8List b, int o, int v) {
  for (var i = 0; i < 4; i++) {
    b[o + i] = (v >> (24 - 8 * i)) & 0xff;
  }
}

void _be64(Uint8List b, int o, int v) {
  for (var i = 0; i < 8; i++) {
    b[o + i] = (v >>> (56 - 8 * i)) & 0xff;
  }
}

int _g16(Uint8List b, int o) => (b[o] << 8) | b[o + 1];
int _g32(Uint8List b, int o) => (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
int _g64(Uint8List b, int o) {
  var v = 0;
  for (var i = 0; i < 8; i++) {
    v = (v << 8) | b[o + i];
  }
  return v;
}

/// The message's bytes with its tag (np_laptop_build); `invalid` for fields out of range.
Uint8List buildLaptop(LaptopMsg m, List<int>? key) {
  void invalid(String why) => throw LaptopFormatException('invalid', why);
  if (key == null && !m.untagged) invalid('no key');
  if (m.type != LaptopType.status && m.epoch == 0) invalid('epoch 0');
  final nameBytes = utf8.encode(m.name);
  var len = laptopMsgLen;
  if (m.type == LaptopType.audio) {
    if (m.stream < 1 || m.stream > laptopMaxStreams) invalid('stream ${m.stream}');
    if (m.payload.isEmpty || m.payload.length > laptopPayloadMax) invalid('payload of ${m.payload.length} bytes');
    if (m.lookahead < 0 || m.lookahead > laptopLookaheadMax) invalid('lookahead ${m.lookahead}');
    len = laptopAudioHdr + m.payload.length + laptopTagLen;
  } else if (m.type != LaptopType.status) {
    if (m.lookahead < 0 || m.lookahead > laptopLookaheadMax) invalid('lookahead ${m.lookahead}');
    if (nameBytes.length > laptopNameMax) invalid('name of ${nameBytes.length} bytes');
  }
  final out = Uint8List(len);
  out.setRange(0, 3, _magic);
  out[3] = laptopVersion;
  out[4] = m.type.code;
  int body;
  switch (m.type) {
    case LaptopType.audio:
      out[5] = m.stream;
      out[6] = m.codec;
      out[7] = m.flags;
      _be32(out, 8, m.epoch);
      _be64(out, 12, m.position);
      _be32(out, 20, m.seq);
      _be16(out, 24, m.lookahead);
      _be16(out, 26, m.payload.length);
      out.setRange(laptopAudioHdr, laptopAudioHdr + m.payload.length, m.payload);
      body = laptopAudioHdr + m.payload.length;
    case LaptopType.hello || LaptopType.bye:
      out[5] = m.flags;
      out[6] = m.codec;
      _be32(out, 8, m.epoch);
      _be64(out, 12, m.position);
      _be32(out, 20, m.streams);
      _be16(out, 24, m.lookahead);
      out.setRange(28, 28 + nameBytes.length, nameBytes);
      body = laptopMsgLen - laptopTagLen;
    case LaptopType.status:
      out[5] = m.code.index;
      out[6] = m.flags;
      out[7] = m.hubEncodeMax;
      _be32(out, 8, m.epoch);
      _be32(out, 12, m.offsetUs);
      _be32(out, 16, m.want);
      _be32(out, 20, m.standby);
      _be16(out, 24, m.timeoutMs);
      out[26] = m.streamsMax;
      out[27] = m.capacity;
      for (var s = 0; s < laptopMaxStreams; s++) {
        out[28 + 2 * s] = m.source[s].index;
        out[29 + 2 * s] = m.health[s].index;
      }
      body = laptopMsgLen - laptopTagLen;
      if (m.untagged) return out;
  }
  _be64(out, body, siphash24(key!, Uint8List.sublistView(out, 0, body)));
  return out;
}

/// Reads one message and checks its tag (np_laptop_parse): `malformed` or `tag` otherwise. An
/// untagged `bad_key` STATUS reads with [LaptopMsg.authentic] false, whatever the key.
LaptopMsg parseLaptop(List<int> bytes, List<int>? key) {
  final b = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  Never malformed(String why) => throw LaptopFormatException('malformed', why);
  if (b.length < 5 || b[0] != _magic[0] || b[1] != _magic[1] || b[2] != _magic[2]) malformed('magic');
  final type = LaptopType.of(b[4]) ?? malformed('type ${b[4]}');
  int body;
  if (type == LaptopType.audio) {
    if (b.length < laptopAudioHdr + 1 + laptopTagLen) malformed('short');
    final pl = _g16(b, 26);
    if (pl == 0 || pl > laptopPayloadMax || b.length != laptopAudioHdr + pl + laptopTagLen) malformed('length');
    if (b[5] == 0 || b[5] > laptopMaxStreams) malformed('stream ${b[5]}');
    if (_g32(b, 8) == 0) malformed('epoch 0');
    // 0.51.0 (P17): codec 2 is one 20 ms stereo frame; any other codec value is read with the mono rule, as before.
    final ch = b[6] == laptopCodecOpusStereo ? 2 : 1;
    if (opusFrameSamplesCh(Uint8List.sublistView(b, laptopAudioHdr, laptopAudioHdr + pl), ch) != laptopFrame) {
      malformed(ch == 2 ? 'not one 20 ms stereo frame' : 'not one 20 ms mono frame');
    }
    body = laptopAudioHdr + pl;
  } else {
    if (b.length < laptopMsgLen) malformed('short');
    if (type != LaptopType.status && _g32(b, 8) == 0) malformed('epoch 0');
    body = laptopMsgLen - laptopTagLen;
  }
  final untagged = type == LaptopType.status && b[5] == LaptopCode.badKey.index;
  if (!untagged && (key == null || _g64(b, body) != siphash24(key, Uint8List.sublistView(b, 0, body)))) {
    throw const LaptopFormatException('tag');
  }
  switch (type) {
    case LaptopType.audio:
      final pl = _g16(b, 26);
      return LaptopMsg(
        type: type,
        version: b[3],
        stream: b[5],
        codec: b[6],
        flags: b[7],
        epoch: _g32(b, 8),
        position: _g64(b, 12),
        seq: _g32(b, 20),
        lookahead: _g16(b, 24),
        payload: Uint8List.fromList(b.sublist(laptopAudioHdr, laptopAudioHdr + pl)),
      );
    case LaptopType.hello || LaptopType.bye:
      final raw = b.sublist(28, 28 + laptopNameMax);
      final nul = raw.indexOf(0);
      return LaptopMsg(
        type: type,
        version: b[3],
        flags: b[5],
        codec: b[6],
        epoch: _g32(b, 8),
        position: _g64(b, 12),
        streams: _g32(b, 20),
        lookahead: _g16(b, 24),
        name: utf8.decode(nul < 0 ? raw : raw.sublist(0, nul), allowMalformed: true),
      );
    case LaptopType.status:
      return LaptopMsg(
        type: type,
        version: b[3],
        // A code this version does not know: a later hub's answer this player cannot follow.
        code: LaptopCode.of(b[5]) ?? LaptopCode.version,
        flags: b[6],
        hubEncodeMax: b[7],
        epoch: _g32(b, 8),
        offsetUs: _g32(b, 12),
        want: _g32(b, 16),
        standby: _g32(b, 20),
        timeoutMs: _g16(b, 24),
        streamsMax: b[26],
        capacity: b[27],
        source: [for (var s = 0; s < laptopMaxStreams; s++) StreamSource.of(b[28 + 2 * s])],
        health: [for (var s = 0; s < laptopMaxStreams; s++) StreamHealth.of(b[29 + 2 * s])],
        authentic: !untagged,
      );
  }
}
