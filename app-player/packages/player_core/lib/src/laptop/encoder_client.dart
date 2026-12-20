// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Show Player's side of the laptop encoder service (P11v): finds the running service on its
/// local port or starts it (detached: it outlives the app), sends the settings and reads its status
/// twice a second. One service per PC: a second player, or the player after a crash, attaches to
/// the one that runs. the design notes of the player "Version 0.30.0 (P11v)".
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../kit/kit_client.dart' show showPlayerVersion;
import 'encoder_service.dart';
import 'laptop_proto.dart';

/// One stream as the service reports it.
class EncoderStreamView {
  const EncoderStreamView({
    required this.stream,
    required this.ch,
    required this.ch2,
    required this.want,
    required this.standby,
    required this.sending,
    required this.source,
    required this.health,
    required this.sent,
    required this.latencyMsMax,
    this.stereo = false,
    this.channels = 1,
  });

  final int stream;
  final int ch;
  final int ch2;
  final bool want;
  final bool standby;
  final bool sending;
  final StreamSource source;
  final StreamHealth health;
  final int sent;
  final double latencyMsMax;

  /// 0.51.0 (P17, ADR-0036): a stereo version (the film plan's), and what goes now: 2 = stereo frames (the hub took
  /// codec 2), 1 = mono (a mono version, or a stereo one as mono by rule 3 on a hub without stereo).
  final bool stereo;
  final int channels;

  static EncoderStreamView fromJson(Map<String, Object?> j) => EncoderStreamView(
        stream: j['stream'] as int? ?? 0,
        ch: j['ch'] as int? ?? -1,
        ch2: j['ch2'] as int? ?? -1,
        want: j['want'] == true,
        standby: j['standby'] == true,
        sending: j['sending'] == true,
        source: StreamSource.named(j['source'] as String?),
        health: StreamHealth.named(j['health'] as String?),
        sent: j['sent'] as int? ?? 0,
        latencyMsMax: (j['latency_ms_max'] as num?)?.toDouble() ?? 0,
        stereo: j['stereo'] == true,
        channels: j['channels'] as int? ?? 1,
      );
}

/// The service's status as the panel shows it.
class EncoderReport {
  const EncoderReport({
    required this.version,
    required this.pid,
    required this.on,
    required this.state,
    required this.why,
    required this.streams,
    required this.hubPresent,
    required this.hubCode,
    required this.tapOpen,
    required this.lastBlockMs,
    required this.json,
  });

  final String version;
  final int pid;
  final bool on;

  /// off, error, no_kit, no_key, no_input, waiting_hub, refused, idle, no_sound, sending
  final String state;
  final String why;
  final List<EncoderStreamView> streams;
  final bool hubPresent;
  final String? hubCode;
  final bool tapOpen;
  final int? lastBlockMs;
  final Map<String, Object?> json;

  /// Something the operator must see: on, and not sending or idle by the hub's choice.
  bool get trouble => on && !(state == 'sending' || state == 'idle' || state == 'no_sound');

  EncoderStreamView? stream(int s) => streams.where((x) => x.stream == s).firstOrNull;

  static EncoderReport fromJson(Map<String, Object?> j) {
    final hub = j['hub'] is Map ? (j['hub'] as Map).cast<String, Object?>() : const <String, Object?>{};
    final tap = j['tap'] is Map ? (j['tap'] as Map).cast<String, Object?>() : const <String, Object?>{};
    return EncoderReport(
      version: j['version'] as String? ?? '',
      pid: j['pid'] as int? ?? 0,
      on: j['on'] == true,
      state: j['state'] as String? ?? 'off',
      why: j['why'] as String? ?? '',
      streams: [for (final s in (j['streams'] as List? ?? const [])) if (s is Map) EncoderStreamView.fromJson(s.cast<String, Object?>())],
      hubPresent: hub['present'] == true,
      hubCode: hub['code'] as String?,
      tapOpen: tap['open'] == true,
      lastBlockMs: tap['last_block_ms'] as int?,
      json: j,
    );
  }
}

class EncoderClient {
  EncoderClient({this.port = encoderControlPortDefault, this.exePath, this.exeArgs = const [], this.startTimeout = const Duration(seconds: 20)});

  final int port;

  /// `inclusia_encoder.exe` (next to the app in the package); null: attach only, never start.
  final String? exePath;
  final List<String> exeArgs;
  final Duration startTimeout;

  Socket? _sock;
  final _reports = StreamController<EncoderReport>.broadcast();
  Stream<EncoderReport> get reports => _reports.stream;
  EncoderReport? last;

  /// The running service's version (from `hello`), null before.
  String? serviceVersion;
  int? servicePid;
  Completer<Map<String, Object?>>? _hello;
  EncoderSettings? _settings;

  bool get connected => _sock != null;

  /// Connects to the running service; false when none answers on the port.
  Future<bool> attach({Duration timeout = const Duration(seconds: 2)}) async {
    if (_sock != null) return true;
    Socket s;
    try {
      s = await Socket.connect(InternetAddress.loopbackIPv4, port, timeout: timeout);
    } on SocketException {
      return false;
    }
    _sock = s;
    final hello = _hello = Completer<Map<String, Object?>>();
    s.cast<List<int>>().transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
      Object? j;
      try {
        j = jsonDecode(line);
      } on FormatException {
        return;
      }
      if (j is! Map<String, Object?>) return;
      if (j['type'] == 'hello' && !(_hello?.isCompleted ?? true)) _hello!.complete(j);
      if (j['type'] == 'status') {
        last = EncoderReport.fromJson(j);
        _reports.add(last!);
      }
    }, onDone: _gone, onError: (_) => _gone(), cancelOnError: true);
    _write({'cmd': 'hello'});
    try {
      final h = await hello.future.timeout(timeout);
      serviceVersion = h['version'] as String?;
      servicePid = h['pid'] as int?;
    } on TimeoutException {
      // not our service on that port
      _sock?.destroy();
      _sock = null;
      return false;
    }
    if (_settings != null) _write({'cmd': 'config', 'settings': _settings!.toJson()});
    return true;
  }

  void _gone() {
    _sock = null;
  }

  void _write(Map<String, Object?> m) {
    try {
      _sock?.writeln(jsonEncode(m));
    } on Object {
      _sock = null;
    }
  }

  /// Attaches, or starts the service (detached) and attaches; false when neither worked.
  Future<bool> ensureRunning() async {
    if (await attach()) return true;
    final exe = exePath;
    if (exe == null || !File(exe).existsSync()) return false;
    await Process.start(exe, ['--port', '$port', ...exeArgs], mode: ProcessStartMode.detached);
    final sw = Stopwatch()..start();
    while (sw.elapsed < startTimeout) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      if (await attach(timeout: const Duration(seconds: 1))) return true;
    }
    return false;
  }

  /// The running service is this app's version.
  bool get sameVersion => serviceVersion == showPlayerVersion;

  /// New settings (sent again after every reconnect).
  void configure(EncoderSettings s) {
    _settings = s;
    _write({'cmd': 'config', 'settings': s.toJson()});
  }

  /// Asks for a status now (it also comes twice a second by itself).
  void poll() => _write({'cmd': 'status'});

  /// Stops the service (BYE to the hub) and waits until it has closed the connection.
  Future<void> stopService({Duration timeout = const Duration(seconds: 5)}) async {
    final s = _sock;
    if (s == null) return;
    _write({'cmd': 'stop'});
    try {
      await s.done.timeout(timeout);
    } on Object {
      s.destroy();
    }
    _sock = null;
  }

  /// Drops the connection; the service keeps running.
  void detach() {
    _sock?.destroy();
    _sock = null;
  }

  Future<void> dispose() async {
    detach();
    await _reports.close();
  }
}
