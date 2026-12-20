// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// 0.49.0 (P15, item 26c): BLACKOUT also mutes the projector, against the PJLink simulator (127.0.0.1): ON mutes after
// the player's black; OFF unmutes first and waits for the confirmation (at most 1 s); a projector left muted gets one
// retry, then the alarm; no projector, nothing changes.
import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'load_wait.dart' show loadTimeout;

void main() {
  late PjlinkSimulator sim;
  late ProjectorControl pc;

  Future<void> until(bool Function() ok) async {
    final end = DateTime.now().add(loadTimeout);
    while (!ok()) {
      if (DateTime.now().isAfter(end)) fail('not met');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  setUp(() async {
    sim = PjlinkSimulator(warmUp: const Duration(milliseconds: 50), coolDown: const Duration(milliseconds: 50));
    await sim.start();
    sim.setPower(ProjectorPower.on);
    pc = ProjectorControl(PjlinkClient('127.0.0.1', port: sim.port, timeout: const Duration(milliseconds: 800)),
        pollInterval: const Duration(hours: 1), filmLoaded: () => true)
      ..start();
    await until(() => pc.view.online);
  });
  tearDown(() async {
    await pc.stop();
    await sim.stop();
  });

  test('ON mutes (sent while a film is loaded: BLACKOUT is the confirmation); OFF unmutes and confirms first', () async {
    final m = BlackoutMute(pc);
    await m.on();
    await pc.poll();
    expect(pc.view.avMute?.video, isTrue);
    final sw = Stopwatch()..start();
    await m.offBefore();
    expect(sw.elapsedMilliseconds, lessThan(1100), reason: 'never a long wait');
    expect(pc.view.avMute?.video, isFalse, reason: 'confirmed before the picture comes back');
    expect(sim.commands, containsAllInOrder(['%1AVMT 31', '%1AVMT 30', '%1AVMT ?']));
  });

  test('a projector left muted: one retry, then the alarm', () async {
    final alarms = <Msg>[];
    final m = BlackoutMute(pc, checkAfter: const Duration(milliseconds: 100), confirmWait: const Duration(milliseconds: 300), alarm: alarms.add);
    await m.on();
    await pc.poll();
    sim.stuckMute = true;
    await m.offBefore();
    m.checkAfterOff();
    await until(() => alarms.isNotEmpty);
    expect(alarms.single.code, 'projector.still_muted');
    expect(sim.commands.where((c) => c == '%1AVMT 30').length, 2, reason: 'one retry');
  });

  test('the show can turn it off; without a projector nothing is sent', () async {
    expect(blackoutMutes(null), isFalse);
    expect(blackoutMutes(const PjlinkConfig(host: '127.0.0.1')), isTrue, reason: 'on by default');
    expect(blackoutMutes(const PjlinkConfig(host: '127.0.0.1', extra: {'blackout_mute': false})), isFalse);
    await sim.stop();
    await pc.stop();
    pc = ProjectorControl(PjlinkClient('127.0.0.1', port: 1, timeout: const Duration(milliseconds: 200)), pollInterval: const Duration(hours: 1));
    final m = BlackoutMute(pc);
    await m.on();
    await m.offBefore();
    expect(pc.view.online, isFalse);
    sim = PjlinkSimulator();
    await sim.start();
  });
}
