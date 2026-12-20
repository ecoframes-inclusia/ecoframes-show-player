// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The laptop's clock against time servers (the design notes of the player "The clock check").
///
/// A stand-alone Windows PC syncs its clock about once a week, and `w32tm /resync` needs admin
/// rights (our research). So the player measures the offset itself with one SNTP request
/// (RFC 4330: a 48-byte UDP packet to port 123) and only warns: it never sets the clock.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../msg.dart';
import 'clocks.dart';

/// Above this the operator is warned.
const clockWarnLimit = Duration(seconds: 1);

/// Time servers in order: the Greek pool first, then Microsoft's and the world pool.
const defaultTimeServers = ['gr.pool.ntp.org', 'time.windows.com', 'pool.ntp.org'];

class ClockOffset {
  const ClockOffset({required this.offset, required this.roundTrip, required this.server, required this.measuredAt});

  /// How far the laptop's clock is behind the server's (positive = the laptop is slow).
  final Duration offset;
  final Duration roundTrip;
  final String server;
  final DateTime measuredAt;

  double get seconds => offset.inMicroseconds / 1e6;
}

/// The result of a clock check, for the screen and the log.
class ClockStatus {
  const ClockStatus({this.offset, this.error, required this.checkedAt});

  final ClockOffset? offset;

  /// No server answered (offline venue): the reasons.
  final String? error;
  final DateTime checkedAt;

  /// The operator should look: the clock is off by more than [clockWarnLimit], or it could not be
  /// checked.
  bool get warn => offset == null || offset!.offset.abs() > clockWarnLimit;

  /// "+0.12 s (gr.pool.ntp.org)", "3.40 s slow", "not checked: ...".
  String get summary {
    final o = offset;
    if (o == null) return 'not checked: ${error ?? 'no answer'}';
    final s = o.seconds;
    if (s.abs() <= clockWarnLimit.inMicroseconds / 1e6) {
      return '${s >= 0 ? '+' : ''}${s.toStringAsFixed(2)} s against ${o.server}';
    }
    return 'the laptop clock is ${s.abs().toStringAsFixed(2)} s ${s > 0 ? 'slow' : 'fast'} (${o.server})';
  }

  /// [summary] with its code (the error, the server and the numbers as they are).
  Msg get summaryMsg {
    final o = offset;
    if (o == null) return Msg('clock.not_checked', summary, {'error': error ?? 'no answer'});
    final s = o.seconds;
    final args = {'s': s.abs().toStringAsFixed(2), 'signed': '${s >= 0 ? '+' : ''}${s.toStringAsFixed(2)}', 'server': o.server};
    if (s.abs() <= clockWarnLimit.inMicroseconds / 1e6) return Msg('clock.ok', summary, args);
    return s > 0 ? Msg('clock.slow', summary, args) : Msg('clock.fast', summary, args);
  }
}

class SntpException implements Exception {
  SntpException(this.reason);

  final String reason;

  @override
  String toString() => reason;
}

class SntpClient {
  SntpClient({Clocks? clocks, this.timeout = const Duration(seconds: 2), this.port = 123})
      : clocks = clocks ?? SystemClocks();

  final Clocks clocks;
  final Duration timeout;
  final int port;

  /// NTP counts seconds from 1900-01-01; Unix time from 1970-01-01.
  static const _ntpToUnix = 2208988800;

  /// One request to [host] (a name or an address).
  Future<ClockOffset> query(String host) async {
    final InternetAddress addr;
    final parsed = InternetAddress.tryParse(host);
    if (parsed != null) {
      addr = parsed;
    } else {
      final List<InternetAddress> found;
      try {
        found = await InternetAddress.lookup(host, type: InternetAddressType.IPv4).timeout(timeout);
      } on TimeoutException {
        throw SntpException('$host: no name lookup within ${timeout.inSeconds} s');
      } on SocketException catch (e) {
        throw SntpException('$host: ${e.osError?.message.trim() ?? e.message}');
      }
      if (found.isEmpty) throw SntpException('$host: no address');
      addr = found.first;
    }
    final socket = await RawDatagramSocket.bind(
        addr.type == InternetAddressType.IPv6 ? InternetAddress.anyIPv6 : InternetAddress.anyIPv4, 0);
    try {
      final request = Uint8List(48);
      request[0] = 0x23; // leap 0, version 4, mode 3 (client)
      final t1 = clocks.nowUtc();
      _writeTimestamp(request, 40, t1);
      final reply = Completer<Uint8List>();
      final sub = socket.listen((e) {
        if (e != RawSocketEvent.read) return;
        final d = socket.receive();
        if (d != null && d.data.length >= 48 && !reply.isCompleted) reply.complete(d.data);
      });
      try {
        if (socket.send(request, addr, port) != 48) throw SntpException('$host: the request could not be sent');
        final Uint8List r;
        try {
          r = await reply.future.timeout(timeout);
        } on TimeoutException {
          throw SntpException('$host: no answer within ${timeout.inSeconds} s');
        }
        final t4 = clocks.nowUtc();
        final mode = r[0] & 7, leap = r[0] >> 6, stratum = r[1];
        if (mode != 4) throw SntpException('$host: not a server answer (mode $mode)');
        if (stratum == 0 || stratum > 15) throw SntpException('$host: the server is not synchronised (stratum $stratum)');
        if (leap == 3) throw SntpException('$host: the server says its clock is not set');
        for (var i = 0; i < 8; i++) {
          if (r[24 + i] != request[40 + i]) throw SntpException('$host: an answer to another request');
        }
        final t2 = _readTimestamp(r, 32), t3 = _readTimestamp(r, 40);
        final offset = (t2.difference(t1) + t3.difference(t4)) ~/ 2;
        final rtt = t4.difference(t1) - t3.difference(t2);
        return ClockOffset(offset: offset, roundTrip: rtt, server: host, measuredAt: t4);
      } finally {
        await sub.cancel();
      }
    } finally {
      socket.close();
    }
  }

  /// The first of [servers] that answers.
  Future<ClockStatus> check([List<String> servers = defaultTimeServers]) async {
    final reasons = <String>[];
    for (final s in servers) {
      try {
        return ClockStatus(offset: await query(s), checkedAt: clocks.nowUtc());
      } on SntpException catch (e) {
        reasons.add(e.reason);
      } on SocketException catch (e) {
        reasons.add('$s: ${e.message}');
      }
    }
    return ClockStatus(error: reasons.join('; '), checkedAt: clocks.nowUtc());
  }

  static void _writeTimestamp(Uint8List b, int at, DateTime t) {
    final us = t.toUtc().microsecondsSinceEpoch;
    final secs = us ~/ 1000000 + _ntpToUnix;
    final frac = ((us % 1000000) * 4294967296) ~/ 1000000;
    final v = ByteData.sublistView(b);
    v.setUint32(at, secs & 0xFFFFFFFF);
    v.setUint32(at + 4, frac & 0xFFFFFFFF);
  }

  static DateTime _readTimestamp(Uint8List b, int at) {
    final v = ByteData.sublistView(b);
    final secs = v.getUint32(at), frac = v.getUint32(at + 4);
    final us = (secs - _ntpToUnix) * 1000000 + (frac * 1000000) ~/ 4294967296;
    return DateTime.fromMicrosecondsSinceEpoch(us, isUtc: true);
  }
}
