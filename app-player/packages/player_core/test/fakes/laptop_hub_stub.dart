// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// P11v: a loopback hub for the laptop encoder's tests: the input port (docs/multicast.md "The input
/// port and its messages") answering HELLO and BYE with STATUS by the source rule (the first K of
/// the laptop's streams by the hub, the rest wanted from the laptop; the first K as standby when the
/// laptop offers it and the stub takes hand-offs), and checking every AUDIO on arrival: its tag, the
/// 960 grid, +960 and sequence +1 per stream, never a position that is not after the last one, one
/// 20 ms mono Opus frame of at most 512 bytes. Plus a control API with `info.laptop_input`, the key
/// read (`GET /api/v1/laptop-input`, PIN rules) and a status with the routes.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:player_core/src/laptop/laptop_proto.dart';
import 'package:player_core/src/laptop/pcm_tap.dart';

class StubFrame {
  StubFrame(this.msg, this.arrivalQpc);
  final LaptopMsg msg;
  final int arrivalQpc;
}

class LaptopHubStub {
  LaptopHubStub._(this._sock, this.key, {this.k = 4, this.takesStandby = true});

  static Future<LaptopHubStub> start({required Uint8List key, int k = 4, bool takesStandby = true}) async {
    final s = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    final stub = LaptopHubStub._(s, key, k: k, takesStandby: takesStandby);
    s.listen(stub._onEvent);
    return stub;
  }

  final RawDatagramSocket _sock;
  Uint8List key;
  int k;
  bool takesStandby;

  /// The input off (STATUS `off`).
  bool off = false;

  /// A fixed want mask instead of the rule.
  int? wantOverride;

  int get port => _sock.port;

  final hellos = <LaptopMsg>[];
  final byes = <LaptopMsg>[];
  final frames = <int, List<StubFrame>>{};
  final problems = <String>[];
  int badTags = 0;

  /// AUDIO lost between the sender and the stub (sequence gaps).
  int lostInTransit = 0;
  int malformed = 0;
  int statusSent = 0;
  int _lastHelloStreams = 0;
  int _lastHelloFlags = 0;

  int get wantMask {
    if (wantOverride != null) return wantOverride!;
    final mine = LaptopMsg.streamList(_lastHelloStreams);
    return LaptopMsg.maskOf(mine.skip(k));
  }

  int get standbyMask {
    if (!takesStandby || _lastHelloFlags & laptopFlagStandby == 0) return 0;
    return LaptopMsg.maskOf(LaptopMsg.streamList(_lastHelloStreams).take(k));
  }

  /// All frames of [stream] (received so far).
  List<StubFrame> of(int stream) => frames[stream] ?? const [];

  void _onEvent(RawSocketEvent e) {
    if (e != RawSocketEvent.read) return;
    final d = _sock.receive();
    if (d == null) return;
    final now = qpcNow();
    LaptopMsg m;
    try {
      m = parseLaptop(d.data, key);
    } on LaptopFormatException catch (x) {
      if (x.error == 'tag') {
        badTags++;
        // The hub's only answer to a wrong key: an untagged bad_key.
        if (d.data.length >= 5 && (d.data[4] == LaptopType.hello.code || d.data[4] == LaptopType.bye.code)) {
          _answer(LaptopMsg(type: LaptopType.status, code: LaptopCode.badKey), d.address, d.port);
        }
      } else {
        malformed++;
      }
      return;
    }
    switch (m.type) {
      case LaptopType.hello:
        hellos.add(m);
        _lastHelloStreams = m.streams;
        _lastHelloFlags = m.flags;
        _status(m.epoch, d.address, d.port);
      case LaptopType.bye:
        byes.add(m);
        _status(m.epoch, d.address, d.port);
      case LaptopType.audio:
        _audio(m, now);
      case LaptopType.status:
        break;
    }
  }

  void _audio(LaptopMsg m, int now) {
    final l = frames.putIfAbsent(m.stream, () => []);
    if (m.position % laptopFrame != 0) problems.add('s${m.stream}: position ${m.position} off the grid');
    if (m.payload.length > laptopHubPayloadMax) problems.add('s${m.stream}: ${m.payload.length} bytes');
    if (l.isNotEmpty) {
      final p = l.last.msg;
      if (p.epoch == m.epoch && m.position <= p.position) problems.add('s${m.stream}: position ${m.position} not after ${p.position}');
      final d = (m.seq - p.seq) & 0xffffffff;
      if (d == 0 || d > 0x7fffffff) {
        problems.add('s${m.stream}: seq ${m.seq} after ${p.seq}');
      } else if (d > 1) {
        // Datagrams lost on the way (a loaded PC drops UDP even on the loopback): the sender's
        // numbers went on; its positions must have moved at least as far.
        lostInTransit += d - 1;
        if (p.epoch == m.epoch && m.position - p.position < d * laptopFrame) problems.add('s${m.stream}: seq +$d but position +${m.position - p.position}');
      }
    }
    l.add(StubFrame(m, now));
  }

  void _status(int epoch, InternetAddress to, int port) {
    final src = List.filled(laptopMaxStreams, StreamSource.off);
    final health = List.filled(laptopMaxStreams, StreamHealth.ok);
    final want = off ? 0 : wantMask;
    for (final s in LaptopMsg.streamList(_lastHelloStreams)) {
      final w = want & (1 << (s - 1)) != 0;
      src[s - 1] = w ? (of(s).isEmpty ? StreamSource.none : StreamSource.laptop) : StreamSource.hub;
      health[s - 1] = w && of(s).isEmpty ? StreamHealth.waiting : StreamHealth.ok;
    }
    _answer(
        LaptopMsg(
          type: LaptopType.status,
          code: off ? LaptopCode.off : LaptopCode.ok,
          flags: takesStandby ? laptopFlagStandby : 0,
          hubEncodeMax: k,
          epoch: epoch,
          offsetUs: 32000,
          want: want,
          standby: off ? 0 : standbyMask,
          timeoutMs: 200,
          streamsMax: 8,
          capacity: 8,
          source: src,
          health: health,
        ),
        to,
        port);
  }

  void _answer(LaptopMsg m, InternetAddress to, int port) {
    statusSent++;
    _sock.send(buildLaptop(m, m.untagged ? null : key), to, port);
  }

  void close() => _sock.close();
}

/// The control API's part the encoder reads.
class LaptopApiStub {
  LaptopApiStub._(this._server, this.hub);

  static Future<LaptopApiStub> start(LaptopHubStub hub, {String pin = '1234', int streams = 8}) async {
    final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final api = LaptopApiStub._(s, hub)
      ..pin = pin
      ..streams = streams;
    s.listen(api._serve);
    return api;
  }

  final HttpServer _server;
  final LaptopHubStub hub;
  late String pin;
  late int streams;
  bool accepts = true;
  int keyReads = 0;
  final clients = <String>[];

  Uri get base => Uri.parse('http://127.0.0.1:${_server.port}/');

  Future<void> _serve(HttpRequest r) async {
    final res = r.response;
    res.headers.contentType = ContentType.json;
    void err(int code, String e, String msg) {
      res.statusCode = code;
      res.write(jsonEncode({'ok': false, 'error': e, 'message': msg}));
    }

    switch (r.uri.path) {
      case '/api/v1/info':
        res.write(jsonEncode({
          'api': 1,
          'laptop_input': {'accepts': accepts, 'port': accepts ? hub.port : 0, 'hub_encode_max': accepts ? hub.k : 0},
        }));
      case '/api/v1/laptop-input':
        final client = r.headers.value('X-Hub-Client');
        if (client == null) {
          err(400, 'BAD_REQUEST', 'X-Hub-Client');
        } else if (!accepts) {
          err(501, 'NOT_SUPPORTED', 'The hub takes no laptop-encoded streams now.');
        } else if (r.headers.value('X-Hub-Pin') != pin) {
          err(403, 'PIN_REQUIRED', 'PIN required');
        } else {
          keyReads++;
          clients.add(client);
          res.headers.set('Cache-Control', 'no-store');
          res.write(jsonEncode({'port': hub.port, 'key': hexOf(hub.key), 'hub_encode_max': hub.k}));
        }
      case '/api/v1/status':
        res.write(jsonEncode({
          'state': 'show',
          'broadcasts': [
            for (var i = 0; i < 4; i++) {'index': i + 1, 'enabled': true, 'usb_channel': i, 'route': {'ch': i, 'ch2': -1}},
          ],
          'phone_streams': [
            for (var i = 0; i < 4; i++) {'index': i + 1, 'stream': 5 + i, 'enabled': 4 + i < streams, 'usb_channel': 4 + i},
          ],
        }));
      default:
        err(404, 'NOT_FOUND', r.uri.path);
    }
    await res.close();
  }

  Future<void> close() => _server.close(force: true);
}

/// A fake projector mpv: writes the tap in real time, 480 frames every 10 ms (as WASAPI asks), the
/// channel c a sine of 250 * (c + 1) Hz at -12 dBFS; remembers when each frame was written.
class RealtimeTapWriter {
  RealtimeTapWriter(this.name, {this.channels = 8}) : map = TapMapping.create(name) {
    w = TapWriter(map.view, channels: channels, qpc: qpcNow, qpcFreq: qpcFrequency(), pid: pid);
  }

  final String name;
  final int channels;
  final TapMapping map;
  late final TapWriter w;
  Timer? _t;
  final _sw = Stopwatch();
  int _written = 0;

  /// (position after the block, QPC of its write)
  final blocks = <(int, int)>[];

  void start() {
    w.started(0);
    _sw.start();
    _t = Timer.periodic(const Duration(milliseconds: 5), (_) => _step());
  }

  void _step() {
    final due = _sw.elapsedMicroseconds * 48 ~/ 1000;
    while (_written + 480 <= due) {
      final v = Int16List(480 * channels);
      for (var n = 0; n < 480; n++) {
        final t = (_written + n) / 48000.0;
        for (var c = 0; c < channels; c++) {
          v[n * channels + c] = (8191 * sin(2 * pi * 250 * (c + 1) * t)).round();
        }
      }
      w.write(v.buffer.asUint8List());
      _written += 480;
      blocks.add((w.position, qpcNow()));
    }
  }

  /// QPC of the write that completed frame position [end].
  int? qpcOfEnd(int end) {
    for (final (p, q) in blocks) {
      if (p >= end) return q;
    }
    return null;
  }

  void pause() {
    _t?.cancel();
    _sw.stop();
    w.stopped();
  }

  void resume() {
    w.started(0);
    _sw.start();
    _t = Timer.periodic(const Duration(milliseconds: 5), (_) => _step());
  }

  void stop() {
    _t?.cancel();
    w.close();
  }

  void dispose() {
    stop();
    map.close();
  }
}
