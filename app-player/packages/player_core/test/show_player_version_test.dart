// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.52.0: the version the app says (`showPlayerVersion`: the hub's X-Hub-Client, the show log, the encoder) is the
/// app's own in pubspec.yaml, without its +build part. package.ps1 refused the 0.52.0 package on main 2163bf1b for
/// this ("the packaged exe is 0.51.1, the package 0.52.0") and no gate step had noticed.
library;

import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  test('showPlayerVersion is the version of app-player/pubspec.yaml without its +build part', () {
    final line = RegExp(r'^version:\s*(\S+)\s*$', multiLine: true).firstMatch(File('../../pubspec.yaml').readAsStringSync());
    expect(line, isNotNull, reason: 'app-player/pubspec.yaml has a version line');
    expect(showPlayerVersion, line!.group(1)!.split('+').first);
  });
}
