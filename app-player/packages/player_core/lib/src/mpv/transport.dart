// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The byte connection to mpv's JSON IPC: a Windows named pipe or a Unix socket.
library;

import 'dart:async';
import 'dart:io';

import 'transport_unix.dart';
import 'transport_windows.dart';

/// One connection to mpv. [input] ends when mpv closes the connection (or [close] was called).
abstract class MpvTransport {
  /// The bytes mpv sends; single subscription; done when the connection is gone.
  Stream<List<int>> get input;

  /// Sends [bytes]. Never waits for mpv to send anything: a waiting read does not hold it up.
  Future<void> write(List<int> bytes);

  /// Closes the connection; [input] ends.
  Future<void> close();
}

/// Nothing answered at the endpoint (no mpv, or it is still starting).
class MpvConnectException implements Exception {
  MpvConnectException(this.endpoint, this.reason);

  final String endpoint;
  final String reason;

  @override
  String toString() => 'cannot connect to mpv at $endpoint: $reason';
}

/// Connects to mpv's IPC endpoint; tries again until [timeout] (zero = one try).
typedef MpvConnector = Future<MpvTransport> Function(String endpoint, {Duration timeout});

/// The platform's transport: a named pipe (`\\.\pipe\...`) on Windows, else a Unix socket.
Future<MpvTransport> connectMpv(String endpoint, {Duration timeout = Duration.zero}) {
  if (Platform.isWindows) return NamedPipeTransport.connect(endpoint, timeout: timeout);
  return UnixSocketTransport.connect(endpoint, timeout: timeout);
}
