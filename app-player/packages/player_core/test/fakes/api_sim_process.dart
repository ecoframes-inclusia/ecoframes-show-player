// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// tools/api_sim (p4-ctl's simulated hub, run here, never edited) on a free port of this PC, for the
/// P9 tests: its options as the hub's builds and scenarios (`--channels 8`, `--scenario mixup`,
/// `--direct --phones N`, `--presentation-ms 500`, `--card auto`, `--control-ini`, ...).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';

String? apiSimPath() {
  // P11v: another api_sim (a contract branch's, before it is on main)
  final env = Platform.environment['AURACAST_API_SIM'];
  if (env != null && File(env).existsSync()) return env;
  var d = Directory.current.absolute;
  for (var i = 0; i < 6; i++) {
    final f = File('${d.path}${Platform.pathSeparator}tools${Platform.pathSeparator}api_sim${Platform.pathSeparator}api_sim.py');
    if (f.existsSync()) return f.path;
    d = d.parent;
  }
  return null;
}

String? apiSimPython() {
  final env = Platform.environment['AURACAST_PY'];
  if (env != null && File(env).existsSync()) return env;
  const venv = r'C:\tools\python\python.exe';
  if (Platform.isWindows && File(venv).existsSync()) return venv;
  if (!Platform.isWindows) return 'python3';
  return null;
}

/// The reason to skip api_sim tests on this PC, or false.
Object apiSimSkip() {
  if (apiSimPath() == null) return 'tools/api_sim/api_sim.py not found';
  if (apiSimPython() == null) return 'no Python for api_sim';
  return false;
}

Future<int> freePort() async {
  final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final p = s.port;
  await s.close();
  return p;
}

class ApiSim {
  ApiSim._(this.process, this.base, this.output);

  final Process process;
  final Uri base;
  final StringBuffer output;

  /// Starts api_sim with [args] and waits until it answers.
  static Future<ApiSim> start(List<String> args) async {
    final port = await freePort();
    final proc = await Process.start(apiSimPython()!, [apiSimPath()!, '--port', '$port', '--quiet', ...args]);
    final out = StringBuffer();
    proc.stdout.transform(utf8.decoder).listen(out.write);
    proc.stderr.transform(utf8.decoder).listen(out.write);
    final base = Uri.parse('http://127.0.0.1:$port');
    final c = KitClient(base);
    try {
      for (var i = 0; i < 100; i++) {
        try {
          await c.info();
          return ApiSim._(proc, base, out);
        } on KitException {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }
    } finally {
      c.close();
    }
    proc.kill();
    throw StateError('api_sim did not start: $out');
  }

  /// The whole status as the panels read it.
  Future<HubStatus> status(KitClient c) async => HubStatus.fromJson(await c.status(), await c.info());

  /// Polls (at most 4 times a second, as contract_test) until [ok] holds or [timeout] passes.
  Future<HubStatus> until(KitClient c, bool Function(HubStatus h) ok, {Duration timeout = const Duration(seconds: 20)}) async {
    final end = DateTime.now().add(timeout);
    final info = await c.info();
    for (;;) {
      final h = HubStatus.fromJson(await c.status(), info);
      if (ok(h)) return h;
      if (DateTime.now().isAfter(end)) throw TimeoutException('api_sim: the state did not come', timeout);
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  Future<void> stop() async {
    process.kill();
    await process.exitCode;
  }
}
