// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// An SNTP server on 127.0.0.1 whose clock is [offset] ahead of the real one.
library;

import 'dart:io';
import 'dart:typed_data';

class FakeSntpServer {
  FakeSntpServer._(this._socket, this.offset, this.stratum);

  final RawDatagramSocket _socket;
  Duration offset;
  int stratum;

  /// Never answers when true.
  bool silent = false;

  /// Requests seen.
  int requests = 0;

  int get port => _socket.port;

  static Future<FakeSntpServer> start({Duration offset = Duration.zero, int stratum = 2}) async {
    final s = FakeSntpServer._(await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0), offset, stratum);
    s._socket.listen((e) {
      if (e != RawSocketEvent.read) return;
      final d = s._socket.receive();
      if (d == null) return;
      s.requests++;
      if (s.silent) return;
      final r = Uint8List(48);
      r[0] = 0x24; // version 4, mode 4 (server)
      r[1] = s.stratum;
      r.setRange(24, 32, d.data, 40); // originate = the client's transmit time
      final now = DateTime.now().toUtc().add(s.offset);
      _write(r, 32, now);
      _write(r, 40, now);
      s._socket.send(r, d.address, d.port);
    });
    return s;
  }

  static void _write(Uint8List b, int at, DateTime t) {
    final us = t.microsecondsSinceEpoch;
    final v = ByteData.sublistView(b);
    v.setUint32(at, (us ~/ 1000000 + 2208988800) & 0xFFFFFFFF);
    v.setUint32(at + 4, (((us % 1000000) * 4294967296) ~/ 1000000) & 0xFFFFFFFF);
  }

  void close() => _socket.close();
}
