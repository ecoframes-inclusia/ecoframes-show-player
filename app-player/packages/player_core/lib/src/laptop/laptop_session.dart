// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The laptop's side of the hub's input port (docs/multicast.md "How the player knows"): HELLO once
/// a second with the streams it can send, AUDIO only while the newest STATUS (at most 3 s old) says
/// `ok`, and only for the streams in its `want` (and its `standby`, when the laptop offered standby
/// and the hub takes hand-offs), BYE on purpose. A `bad_key` STATUS asks for the key again. Pure:
/// the clock and the bytes come in, the bytes go out (the encoder service sends them).
///
/// 0.51.0 (P17, ADR-0036; docs/multicast.md "The laptop's stereo frame: codec 2"): with stereo streams
/// ([stereoMask], from the film plan) the HELLO says codec 2; a hub that answers `bad_codec` (every hub up to the
/// stereo round S2) gets HELLO codec 1 at once and every stream mono by rule 3 ((L + R) at -6 dB), remembered for
/// this hub connection (its key) and logged once. Without stereo streams the HELLO stays codec 1, today's bytes.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'laptop_proto.dart';

class LaptopSession {
  LaptopSession({required this.name, this.standbyOffer = true, Random? random, this.log}) : _rnd = random ?? Random() {
    _idleEpoch = _nonZero();
  }

  final Random _rnd;

  /// The sender's name in HELLO (32 bytes at most): "Inclusia Player 0.30.0".
  String name;

  /// HELLO flag standby: the laptop also sends the hub's own streams for a hand-off on overload.
  bool standbyOffer;

  /// The key of this hub's boot (control API), null = none yet: nothing is sent.
  Uint8List? key;

  /// OPUS_GET_LOOKAHEAD of the encoders (AUDIO and HELLO).
  int lookahead = 312;

  /// The streams this laptop can send now (their routes are known): HELLO's `streams`.
  int streamsMask = 0;

  /// 0.51.0 (P17): the streams to send in stereo when the hub takes codec 2 (the film plan's stereo versions;
  /// bit s-1 for stream s). The others are always mono.
  int stereoMask = 0;

  /// 0.51.0 (P17): a line for the service's log (the codec fallback); null = silent.
  void Function(String)? log;

  /// 0.51.0 (P17): this hub connection (its key) answered `bad_codec` to a codec-2 HELLO: HELLO codec 1 and every
  /// stream mono until a new key (the hub restarted, perhaps with a newer build).
  bool stereoRefused = false;

  /// The codec of the last HELLO sent, when it left with codec 1, and whether an `ok` answered a codec-2 HELLO.
  int _helloCodec = laptopCodecOpus;
  DateTime? _monoHelloAt;
  bool _stereoOk = false;

  /// An `ok` within this time of a codec-1 HELLO may still answer that one (a plan just turned a stream stereo):
  /// it is not taken as the hub's yes to codec 2. Mono frames go meanwhile; a stereo hub takes them too.
  static const _staleMs = 500;

  late int _idleEpoch;
  int _nonZero() {
    int v;
    do {
      v = _rnd.nextInt(1 << 32);
    } while (v == 0);
    return v;
  }

  LaptopMsg? lastStatus;
  DateTime? lastStatusAt;
  DateTime? _lastHelloAt;

  /// Set by a `bad_key` STATUS: read the key again (cleared by a new key).
  bool needKey = false;

  // counters
  int hellos = 0;
  int statuses = 0;
  int malformed = 0;
  int tagErrors = 0;
  int foreign = 0;

  /// 0.51.0 (P17): `bad_codec` answers.
  int badCodecs = 0;
  final Map<int, int> sent = {};
  final Map<int, int> _seq = {};

  void setKey(Uint8List? k) {
    if (k != null && key != null && _same(k, key!)) return;
    key = k;
    needKey = false;
    // A STATUS read with the old key says nothing about the new one.
    lastStatus = null;
    lastStatusAt = null;
    _lastHelloAt = null;
    // 0.51.0 (P17): a new hub connection (a new boot, perhaps a newer build): codec 2 is asked again.
    stereoRefused = false;
    _stereoOk = false;
    _helloCodec = laptopCodecOpus;
    _monoHelloAt = null;
  }

  static bool _same(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// A STATUS within the last 3 s (laptopGoneMs).
  bool hubPresent(DateTime now) => lastStatusAt != null && now.difference(lastStatusAt!).inMilliseconds < laptopGoneMs;

  /// The hub takes frames now.
  bool accepting(DateTime now) => hubPresent(now) && lastStatus!.code == LaptopCode.ok && lastStatus!.authentic;

  /// The streams to send frames of now.
  int sendMask(DateTime now) {
    if (!accepting(now)) return 0;
    final s = lastStatus!;
    var m = s.want;
    if (standbyOffer && s.flags & laptopFlagStandby != 0) m |= s.standby;
    return m & streamsMask;
  }

  bool shouldSend(int stream, DateTime now) => sendMask(now) & (1 << (stream - 1)) != 0;

  /// The streams the hub wants from the laptop (needed, not standby).
  int wantMask(DateTime now) => accepting(now) ? lastStatus!.want : 0;

  /// 0.51.0 (P17): the codec the next HELLO says: 2 while this laptop has stereo streams to send and the hub has
  /// not refused it, else 1.
  int get helloCodec => !stereoRefused && stereoMask & streamsMask != 0 ? laptopCodecOpusStereo : laptopCodecOpus;

  /// 0.51.0 (P17): the hub takes frames now and said `ok` to a codec-2 HELLO.
  bool stereoAccepted(DateTime now) => _stereoOk && _helloCodec == laptopCodecOpusStereo && accepting(now);

  /// 0.51.0 (P17): the streams to send in stereo (codec 2) now: the ones of [sendMask] in [stereoMask], when the
  /// hub took codec 2. Every other stream of [sendMask] goes mono (rule 3 for a stereo version).
  int stereoSendMask(DateTime now) => stereoAccepted(now) ? sendMask(now) & stereoMask : 0;

  bool sendsStereo(int stream, DateTime now) => stereoSendMask(now) & (1 << (stream - 1)) != 0;

  /// HELLO when a second has passed since the last one (and a key is there).
  Uint8List? helloIfDue(DateTime now, {int? epoch, int position = 0}) {
    if (key == null) return null;
    if (_lastHelloAt != null && now.difference(_lastHelloAt!).inMilliseconds < laptopHelloMs) return null;
    _lastHelloAt = now;
    hellos++;
    final codec = helloCodec;
    // Another codec: the hub's answer to it is awaited before stereo frames go (or stop at once, for codec 1).
    if (codec != _helloCodec) _stereoOk = false;
    _helloCodec = codec;
    if (codec == laptopCodecOpus) _monoHelloAt = now;
    return buildLaptop(_hello(LaptopType.hello, epoch, position), key);
  }

  /// HELLO now (a key or a plan arrived): the hub answers at once.
  Uint8List? helloNow(DateTime now, {int? epoch, int position = 0}) {
    _lastHelloAt = null;
    return helloIfDue(now, epoch: epoch, position: position);
  }

  Uint8List? bye({int? epoch, int position = 0}) => key == null ? null : buildLaptop(_hello(LaptopType.bye, epoch, position), key);

  LaptopMsg _hello(LaptopType t, int? epoch, int position) => LaptopMsg(
        type: t,
        flags: t == LaptopType.hello && standbyOffer ? laptopFlagStandby : 0,
        codec: t == LaptopType.hello ? _helloCodec : helloCodec,
        epoch: epoch == null || epoch == 0 ? _idleEpoch : epoch,
        position: position,
        streams: t == LaptopType.hello ? streamsMask : 0,
        lookahead: t == LaptopType.hello ? lookahead : 0,
        name: _fit(name),
      );

  static String _fit(String s) {
    var t = s;
    while (t.isNotEmpty && utf8.encode(t).length > laptopNameMax) {
      t = t.substring(0, t.length - 1);
    }
    return t;
  }

  /// A datagram from the hub's port. Returns the STATUS when it was one.
  LaptopMsg? onDatagram(Uint8List bytes, DateTime now) {
    final LaptopMsg m;
    try {
      m = parseLaptop(bytes, key);
    } on LaptopFormatException catch (e) {
      if (e.error == 'tag') {
        tagErrors++;
      } else {
        malformed++;
      }
      return null;
    }
    if (m.type != LaptopType.status) {
      foreign++;
      return null;
    }
    statuses++;
    lastStatus = m;
    lastStatusAt = now;
    if (m.code == LaptopCode.badKey) needKey = true;
    if (m.authentic) _codecAnswer(m.code, now);
    return m;
  }

  /// 0.51.0 (P17): what a tagged STATUS says about codec 2.
  void _codecAnswer(LaptopCode code, DateTime now) {
    if (code == LaptopCode.badCodec) {
      badCodecs++;
      _stereoOk = false;
      if (_helloCodec != laptopCodecOpusStereo || stereoRefused) return;
      stereoRefused = true;
      _lastHelloAt = null; // the codec-1 HELLO goes at once
      log?.call('encoder: the hub takes no stereo frames (bad_codec to HELLO codec 2): HELLO codec 1, '
          'every stream mono ((L + R) at -6 dB) until the hub restarts');
    } else if (code == LaptopCode.ok) {
      if (_helloCodec != laptopCodecOpusStereo) {
        _stereoOk = false;
      } else if (_monoHelloAt == null || now.difference(_monoHelloAt!).inMilliseconds >= _staleMs) {
        _stereoOk = true;
      }
    }
  }

  /// AUDIO of [stream] with the next sequence number; [codec] 0.51.0 (P17): [laptopCodecOpusStereo] for a
  /// stereo frame ([sendsStereo]).
  Uint8List audio(int stream, int epoch, int position, Uint8List payload, {int codec = laptopCodecOpus}) {
    final seq = _seq[stream] ?? 0;
    final b = buildLaptop(
        LaptopMsg.audio(stream: stream, epoch: epoch, position: position, seq: seq, lookahead: lookahead, payload: payload, codec: codec), key);
    _seq[stream] = (seq + 1) & 0xffffffff;
    sent[stream] = (sent[stream] ?? 0) + 1;
    return b;
  }
}
