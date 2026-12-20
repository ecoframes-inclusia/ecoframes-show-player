// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:async';
import 'dart:io';

import 'transport.dart';

/// mpv's IPC on macOS and Linux: a Unix socket through dart:io (asynchronous by nature).
class UnixSocketTransport implements MpvTransport {
  UnixSocketTransport._(this._socket) {
    _socket.listen(_in.add, onError: (Object _) => _in.close(), onDone: _in.close, cancelOnError: true);
  }

  final Socket _socket;
  final _in = StreamController<List<int>>();

  static Future<UnixSocketTransport> connect(String path, {Duration timeout = Duration.zero}) async {
    final deadline = DateTime.now().add(timeout);
    while (true) {
      try {
        final s = await Socket.connect(InternetAddress(path, type: InternetAddressType.unix), 0,
            timeout: const Duration(seconds: 1));
        return UnixSocketTransport._(s);
      } on SocketException catch (e) {
        if (DateTime.now().isAfter(deadline)) throw MpvConnectException(path, e.message);
        await Future<void>.delayed(const Duration(milliseconds: 50));
      } on UnsupportedError catch (e) {
        throw MpvConnectException(path, '${e.message}');
      }
    }
  }

  @override
  Stream<List<int>> get input => _in.stream;

  @override
  Future<void> write(List<int> bytes) async {
    _socket.add(bytes);
    await _socket.flush();
  }

  @override
  Future<void> close() async {
    _socket.destroy();
    if (!_in.isClosed) await _in.close();
  }
}
