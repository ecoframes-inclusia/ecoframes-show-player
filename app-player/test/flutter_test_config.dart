// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// The tests' set-up for every file (flutter_test runs testExecutable first).
import 'dart:async';

import 'package:ecoframes_show_player/src/features/safety/blackout_gate.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  // 0.49.0 (item 29): the BLACKOUT gate's double press and hold on the widget tests' fake clock.
  blackoutGate.clock = () => TestWidgetsFlutterBinding.instance.clock.now();
  await testMain();
}
