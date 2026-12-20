// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The DMX sender (0.34.0, P12a): sACN (E1.31), Art-Net 4 or an ENTTEC DMX USB Pro, in an isolate of its
/// own so the frames keep their pace whatever the screen does. It fades the house channels from the level
/// it has to the level asked over the time asked (timed by a Stopwatch), sends about 35 frames a second
/// while it fades and one a second otherwise (the keep-alive that keeps a receiver from timing out), and
/// reports each fade's end and any error. Stopping sends sACN's stream-terminated frames, so the desk
/// takes over at once (or 2.5 s after the laptop is gone).
library;

import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'lights_config.dart';

/// Where and how the frames go (sendable to the isolate).
class DmxTarget {
  const DmxTarget({
    required this.kind,
    required this.channels,
    this.universe = 1,
    this.priority = 150,
    this.host,
    this.port,
    this.serial,
    this.source = 'EcoFrames Show Player',
    this.cid = const [],
    this.fadeHz = 35,
    this.keepAlive = const Duration(seconds: 1),
  });

  /// `sacn`, `artnet` or `enttec`.
  final String kind;
  final List<DmxChannel> channels;
  final int universe;
  final int priority;
  final String? host;
  final int? port;
  final String? serial;
  final String source;

  /// sACN's component id (16 bytes, the same for the laptop's life: a desk sees one source).
  final List<int> cid;
  final int fadeHz;
  final Duration keepAlive;

  Map<String, Object?> toMessage() => {
        'kind': kind,
        'channels': [for (final c in channels) [c.address, c.bits, c.curve.json]],
        'universe': universe,
        'priority': priority,
        'host': host,
        'port': port,
        'serial': serial,
        'source': source,
        'cid': cid,
        'fade_hz': fadeHz,
        'keep_alive_ms': keepAlive.inMilliseconds,
      };

  static DmxTarget fromMessage(Map<Object?, Object?> m) => DmxTarget(
        kind: m['kind']! as String,
        channels: [
          for (final c in m['channels']! as List)
            DmxChannel(address: (c as List)[0] as int, bits: c[1] as int, curve: DmxCurve.fromJson(c[2]) ?? DmxCurve.linear),
        ],
        universe: m['universe']! as int,
        priority: m['priority']! as int,
        host: m['host'] as String?,
        port: m['port'] as int?,
        serial: m['serial'] as String?,
        source: m['source']! as String,
        cid: [for (final x in m['cid']! as List) x as int],
        fadeHz: m['fade_hz']! as int,
        keepAlive: Duration(milliseconds: m['keep_alive_ms']! as int),
      );
}

/// A random 16-byte component id.
List<int> newCid() {
  final r = Random.secure();
  return [for (var i = 0; i < 16; i++) r.nextInt(256)];
}

/// The sender as the main isolate holds it.
class DmxSender {
  DmxSender._(this._isolate, this._to, this._events);

  final Isolate _isolate;
  final SendPort _to;
  final Stream<Map<Object?, Object?>> _events;

  /// The level the last fade reached (percent).
  double level = 0;

  /// The last error the sender reported (a send that failed); null = none.
  String? error;

  /// Frames sent so far.
  int frames = 0;

  static Future<DmxSender> start(DmxTarget target) async {
    final fromIsolate = ReceivePort();
    final iso = await Isolate.spawn(_main, [fromIsolate.sendPort, target.toMessage()], debugName: 'dmx-sender');
    final events = fromIsolate.cast<Object?>().asBroadcastStream();
    final to = await events.first as SendPort;
    final s = DmxSender._(iso, to, events.where((e) => e is Map).cast<Map<Object?, Object?>>());
    s._events.listen((e) {
      if (e['level'] is num) s.level = (e['level']! as num).toDouble();
      if (e['frames'] is int) s.frames = e['frames']! as int;
      s.error = e['error'] as String?;
    });
    return s;
  }

  /// Fades to [pct] over [fade]; completes when the fade has ended (or failed).
  Future<void> fadeTo(double pct, Duration fade) async {
    final done = _events.firstWhere((e) => e['done'] == true || e['error'] != null);
    _to.send({'cmd': 'fade', 'to': pct, 'ms': fade.inMilliseconds});
    final r = await done.timeout(fade + const Duration(seconds: 5), onTimeout: () => {'error': 'the sender did not answer'});
    if (r['error'] != null) throw StateError('${r['error']}');
  }

  /// Stops sending (sACN: stream-terminated frames first).
  Future<void> stop() async {
    final done = _events.firstWhere((e) => e['stopped'] == true).timeout(const Duration(seconds: 3), onTimeout: () => const {});
    _to.send({'cmd': 'stop'});
    await done;
    _isolate.kill(priority: Isolate.immediate);
  }
}

// ---- the isolate --------------------------------------------------------------------------------------

Future<void> _main(List<Object?> args) async {
  final back = args[0]! as SendPort;
  final t = DmxTarget.fromMessage(args[1]! as Map<Object?, Object?>);
  final inbox = ReceivePort();
  back.send(inbox.sendPort);
  RawDatagramSocket? udp;
  RandomAccessFile? serial;
  InternetAddress? dest;
  int destPort = 0;
  try {
    if (t.kind == 'enttec') {
      final p = t.serial!;
      serial = File(Platform.isWindows && RegExp(r'^COM\d+$', caseSensitive: false).hasMatch(p) ? r'\\.\' + p : p).openSync(mode: FileMode.writeOnlyAppend);
    } else {
      udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      if (t.kind == 'artnet') {
        udp.broadcastEnabled = true;
        dest = InternetAddress(t.host ?? '255.255.255.255');
        destPort = t.port ?? 6454;
      } else {
        udp.multicastHops = 8;
        dest = InternetAddress(t.host ?? sacnMulticast(t.universe));
        destPort = t.port ?? 5568;
      }
    }
  } catch (e) {
    back.send({'error': 'cannot open the ${t.kind} output: $e'});
  }

  var from = 0.0, to = 0.0, current = 0.0;
  var fadeMs = 0;
  var fading = false;
  final sw = Stopwatch()..start();
  var started = 0;
  var seq = 0;
  var frames = 0;
  var stopping = false;
  var lastSend = -1 << 30;

  void send({bool terminate = false}) {
    final slots = dmxSlots(t.channels, current);
    try {
      switch (t.kind) {
        case 'artnet':
          udp!.send(artDmx(t.universe, seq = (seq % 255) + 1, slots), dest!, destPort);
        case 'sacn':
          udp!.send(sacnPacket(t.universe, seq = (seq + 1) & 0xFF, t.priority, t.cid, t.source, slots, terminate: terminate), dest!, destPort);
        default:
          serial!.writeFromSync(enttecPacket(slots));
      }
      frames++;
    } catch (e) {
      back.send({'error': 'send failed: $e'});
    }
  }

  inbox.listen((m) {
    if (m is! Map) return;
    if (m['cmd'] == 'fade') {
      from = current;
      to = (m['to'] as num).toDouble();
      fadeMs = m['ms'] as int;
      started = sw.elapsedMilliseconds;
      fading = true;
    } else if (m['cmd'] == 'stop') {
      stopping = true;
    }
  });

  final fadeEvery = 1000 ~/ t.fadeHz;
  while (!stopping) {
    final now = sw.elapsedMilliseconds;
    if (fading) {
      final x = fadeMs <= 0 ? 1.0 : ((now - started) / fadeMs).clamp(0.0, 1.0);
      current = from + (to - from) * x;
      if (x >= 1) {
        fading = false;
        current = to;
        send();
        lastSend = now;
        back.send({'done': true, 'level': current, 'frames': frames});
      } else if (now - lastSend >= fadeEvery) {
        send();
        lastSend = now;
      }
    } else if (now - lastSend >= t.keepAlive.inMilliseconds) {
      send();
      lastSend = now;
      back.send({'level': current, 'frames': frames});
    }
    await Future<void>.delayed(Duration(milliseconds: fading ? max(1, fadeEvery ~/ 2) : 20));
  }
  if (t.kind == 'sacn') {
    for (var i = 0; i < 3; i++) {
      send(terminate: true);
    }
  }
  udp?.close();
  serial?.closeSync();
  back.send({'stopped': true, 'frames': frames});
}
