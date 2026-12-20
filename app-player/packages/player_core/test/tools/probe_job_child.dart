// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// probe_reaper_test.dart's helper: starts a long child (as a probe mpv would run), puts it in the app's job
/// (ProbeJob) unless told not to, prints its pid and exits at once, as a killed Show Player would.
library;

import 'dart:io';

import 'package:player_core/player_core.dart';

Future<void> main(List<String> args) async {
  final child = await Process.start('ping', ['-n', '60', '127.0.0.1']);
  final joined = args.contains('--no-job') ? false : ProbeJob.adopt(child.pid);
  stdout.writeln('${child.pid} $joined');
  await stdout.flush();
  exit(0);
}
