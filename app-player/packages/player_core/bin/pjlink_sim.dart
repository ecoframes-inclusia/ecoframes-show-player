// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// A PJLink class 1 projector on this PC, for trying the Show Player's Projector panel without a
/// projector (the design notes of the player "Projector", "Try it"):
///
///     dart run bin/pjlink_sim.dart --port 4352 --password secret --warmup 20 --cooldown 20
///
/// Then the show file's `projector.pjlink` is `{"host": "127.0.0.1", "port": 4352, "password":
/// "secret"}`. Every command and its answer is printed; Ctrl+C ends it.
library;

import 'dart:async';
import 'dart:io';

import 'package:player_core/player_core.dart';

Future<void> main(List<String> args) async {
  String? arg(String name) {
    final i = args.indexOf('--$name');
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  if (args.contains('--help') || args.contains('-h')) {
    stdout.writeln('pjlink_sim [--port 4352] [--password <text>] [--warmup <s>] [--cooldown <s>] [--laser] '
        '[--errors 000000] [--on]');
    return;
  }
  final port = int.tryParse(arg('port') ?? '') ?? 4352;
  final sim = PjlinkSimulator(
    password: arg('password'),
    warmUp: Duration(seconds: int.tryParse(arg('warmup') ?? '') ?? 20),
    coolDown: Duration(seconds: int.tryParse(arg('cooldown') ?? '') ?? 20),
    power: args.contains('--on') ? ProjectorPower.on : ProjectorPower.off,
    lampHours: args.contains('--laser') ? null : 1234,
    errors: arg('errors') ?? '000000',
    onExchange: (c, a) => stdout.writeln('${DateTime.now().toIso8601String().substring(11, 23)}  $c  ->  $a'),
  );
  await sim.start(port: port, address: InternetAddress.anyIPv4);
  stdout.writeln('PJLink simulator on port ${sim.port}${sim.password == null ? '' : ' (password on)'}; '
      'warm-up ${sim.warmUp.inSeconds} s, cool-down ${sim.coolDown.inSeconds} s. Ctrl+C ends it.');
  final done = Completer<void>();
  ProcessSignal.sigint.watch().listen((_) {
    if (!done.isCompleted) done.complete();
  });
  await done.future;
  await sim.stop();
}
