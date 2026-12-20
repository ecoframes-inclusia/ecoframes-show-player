// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// OSC 1.0 over UDP (P4, the design notes of the player "Cues"): the message format of the Open Sound
/// Control 1.0 specification (an address pattern, a type tag string, the arguments; every part
/// padded to 4 bytes, numbers big-endian), sent as one UDP datagram per message. The decoder is
/// for the tests' receiver (and a later "OSC in").
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class OscMessage {
  const OscMessage(this.path, [this.args = const []]);

  final String path;

  /// int (`i`, 32-bit), double (`f`, 32-bit float), String (`s`), Uint8List (`b`, blob). A bool is
  /// sent as int 1 / 0 (OSC 1.0 has no boolean type; `T` and `F` are later additions some receivers
  /// lack).
  final List<Object> args;

  /// The type tag string, e.g. `,ifs`.
  String get typeTags => ',${args.map(_tag).join()}';

  static String _tag(Object a) => switch (a) {
        int() || bool() => 'i',
        double() => 'f',
        String() => 's',
        Uint8List() => 'b',
        _ => throw ArgumentError('OSC 1.0 cannot send ${a.runtimeType}'),
      };

  Uint8List encode() {
    final b = BytesBuilder();
    _string(b, path);
    _string(b, typeTags);
    for (final a in args) {
      switch (a) {
        case bool():
          b.add(_int32(a ? 1 : 0));
        case int():
          b.add(_int32(a));
        case double():
          b.add((ByteData(4)..setFloat32(0, a)).buffer.asUint8List());
        case String():
          _string(b, a);
        case Uint8List():
          b.add(_int32(a.length));
          b.add(a);
          b.add(Uint8List((4 - a.length % 4) % 4));
        default:
          throw ArgumentError('OSC 1.0 cannot send ${a.runtimeType}');
      }
    }
    return b.toBytes();
  }

  static Uint8List _int32(int v) => (ByteData(4)..setInt32(0, v)).buffer.asUint8List();

  /// A string: UTF-8 (OSC 1.0 says ASCII; UTF-8 keeps Greek prompts readable where it is shown), a
  /// zero byte, padded to 4.
  static void _string(BytesBuilder b, String s) {
    final bytes = utf8.encode(s);
    b.add(bytes);
    b.add(Uint8List(4 - bytes.length % 4));
  }

  /// One message from a datagram; throws [FormatException] for anything else (a bundle, a broken
  /// packet).
  static OscMessage decode(Uint8List data) {
    var at = 0;
    String str() {
      final end = data.indexOf(0, at);
      if (end < 0) throw const FormatException('OSC: a string without its zero byte');
      final s = utf8.decode(data.sublist(at, end));
      at = (end + 4) & ~3;
      return s;
    }

    final path = str();
    if (!path.startsWith('/')) throw FormatException('OSC: not a message ("$path")');
    if (at >= data.length) return OscMessage(path);
    final tags = str();
    if (!tags.startsWith(',')) throw FormatException('OSC: no type tags ("$tags")');
    final bd = ByteData.sublistView(data);
    final args = <Object>[];
    for (final t in tags.substring(1).split('')) {
      if (at > data.length) throw const FormatException('OSC: the message is cut');
      switch (t) {
        case 'i':
          args.add(bd.getInt32(at));
          at += 4;
        case 'f':
          args.add(bd.getFloat32(at));
          at += 4;
        case 's':
          args.add(str());
        case 'b':
          final n = bd.getInt32(at);
          at += 4;
          args.add(Uint8List.fromList(data.sublist(at, at + n)));
          at += (n + 3) & ~3;
        default:
          throw FormatException('OSC: type "$t" is not OSC 1.0');
      }
    }
    return OscMessage(path, args);
  }

  @override
  String toString() => '$path $typeTags ${args.join(' ')}';
}

/// Sends OSC messages as UDP datagrams from one socket (bound to any local port).
class OscSender {
  OscSender({this.lookupTimeout = const Duration(seconds: 2)});

  final Duration lookupTimeout;
  RawDatagramSocket? _socket;
  final _addresses = <String, InternetAddress>{};

  /// Sends [m] to [address]:[port]. Throws [OscSendError] with the reason.
  Future<void> send(OscMessage m, String address, int port) async {
    final to = await _resolve(address);
    final s = _socket ??= await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    final bytes = m.encode();
    var n = s.send(bytes, to, port);
    // Windows takes nothing (0) when its buffer is full for a moment (several cues at once): a few
    // tries a few ms apart before it counts as failed (P8).
    for (var i = 0; n == 0 && i < 10; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 3));
      n = s.send(bytes, to, port);
    }
    if (n != bytes.length) throw OscSendError('the network did not take the message (sent $n of ${bytes.length} bytes)');
  }

  Future<InternetAddress> _resolve(String address) async {
    final known = _addresses[address] ?? InternetAddress.tryParse(address);
    if (known != null) return known;
    try {
      final all = await InternetAddress.lookup(address, type: InternetAddressType.IPv4).timeout(lookupTimeout);
      if (all.isEmpty) throw OscSendError('$address: no such host');
      return _addresses[address] = all.first;
    } on TimeoutException {
      throw OscSendError('$address: the name did not resolve within ${lookupTimeout.inSeconds} s');
    } on SocketException catch (e) {
      throw OscSendError('$address: ${e.osError?.message.trim() ?? e.message}');
    }
  }

  void close() {
    _socket?.close();
    _socket = null;
  }
}

class OscSendError implements Exception {
  OscSendError(this.reason);

  final String reason;

  @override
  String toString() => reason;
}
