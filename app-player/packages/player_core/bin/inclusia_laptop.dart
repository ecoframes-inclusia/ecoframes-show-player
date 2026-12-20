// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// 0.49.0 (P15, item 30b): the administrator's part of Prepare this laptop. The Show Player starts it ONCE with the
// runas verb (one UAC question) for the admin items only; it applies them and exits. The Show Player itself never
// runs elevated. Built with `dart compile exe bin/inclusia_laptop.dart` (app-player/tools/package.ps1).
//
//   inclusia_laptop.exe <job.json> <result.json>
import 'dart:io';

import 'package:player_core/src/laptop_prep/admin_actions.dart';

Future<void> main(List<String> args) async {
  if (args.length != 2) {
    stderr.writeln('usage: inclusia_laptop <job.json> <result.json>');
    exit(64);
  }
  exit(await runAdminJob(args[0], args[1], Process.run));
}
