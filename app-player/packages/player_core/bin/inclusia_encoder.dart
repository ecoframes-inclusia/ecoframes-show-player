// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// The laptop encoder service (ADR-0023 point 2, P11v): `inclusia_encoder.exe` in the Show Player's
// package (dart compile exe), started by the player, its own process so an app crash does not stop
// the phone streams. lib/src/laptop/encoder_service.dart; the design notes of the player "Version 0.30.0 (P11v)".
//
//   inclusia_encoder.exe [--port 47110] [--opus <libopus-0.dll>] [--log <file>] [--idle-exit-min 10]
//   inclusia_encoder.exe --version
import 'dart:io';

import 'package:player_core/src/kit/kit_client.dart' show showPlayerVersion;
import 'package:player_core/src/laptop/encoder_service.dart';

Future<void> main(List<String> args) async {
  String? opt(String name) {
    final i = args.indexOf(name);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  if (args.contains('--version')) {
    stdout.writeln('inclusia_encoder $showPlayerVersion');
    return;
  }
  final service = EncoderService(
    controlPort: int.tryParse(opt('--port') ?? '') ?? encoderControlPortDefault,
    opusPath: opt('--opus'),
    logPath: opt('--log'),
    idleExit: Duration(minutes: int.tryParse(opt('--idle-exit-min') ?? '') ?? 10),
  );
  exitCode = await service.run();
  exit(exitCode);
}
