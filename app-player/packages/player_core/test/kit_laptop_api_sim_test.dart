// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// P11v against api_sim --laptop (p4-ctl's simulated hub; control-api.md "Film audio plan and laptop-encoded
// streams"): info.laptop_input, the key read with the PIN rules, each stream's source and health, the plan
// line, a quiet stream's alarm; the encoder service reading the key and the routes from it (api_sim has no
// UDP input: the service then waits for the hub's port). Skipped with an api_sim without --laptop.
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:player_core/src/laptop/encoder_service.dart';
import 'package:test/test.dart';

import 'fakes/api_sim_process.dart';
import 'laptop_encoder_test.dart' show libopusPath;
import 'load_wait.dart';

const _pin = '246810'; // api_sim's DEFAULT_PIN
const _key = '000102030405060708090a0b0c0d0e0f';

Object _skip() {
  final s = apiSimSkip();
  if (s != false) return s;
  final help = Process.runSync(apiSimPython()!, [apiSimPath()!, '--help']);
  return '${help.stdout}'.contains('--laptop') ? false : 'api_sim has no --laptop yet (contract/control-api-plan not merged)';
}

void main() {
  final skip = _skip();

  test('the key with the PIN, the sources, the plan line, a quiet stream; the service reads the key and the routes', () async {
    final sim = await ApiSim.start(['--mono8', '--laptop', '--laptop-key', _key]);
    final c = KitClient(sim.base, timeout: const Duration(seconds: 5));
    final port = await freePort();
    // The service only with a libopus of the build folder (never one from the PATH or the Dart SDK's
    // folder, 0.30.0): without one the hub's side is still checked.
    final opus = libopusPath();
    final service = opus == null ? null : EncoderService(controlPort: port, opusPath: opus, idleExit: const Duration(minutes: 5), realtime: false);
    final run = service?.run();
    try {
      final h = await sim.until(c, (h) => h.laptopInput?.accepts == true);
      expect(h.laptopInput!.port, 5100);
      expect(h.laptopInput!.hubEncodeMax, 4);
      await expectLater(c.laptopInput(), throwsA(isA<KitException>().having((e) => e.code, 'code', 'PIN_REQUIRED')));
      final k = await c.laptopInput(pin: _pin);
      expect(k.key, _key);
      expect(k.port, 5100);
      expect(k.hubEncodeMax, 4);

      // The simulated player: streams 1..4 from the hub, 5..8 from the laptop.
      final h2 = await sim.until(c, (h) => h.multicast?.sourceOf(5)?.source == StreamSource.laptop);
      expect(h2.multicast!.sourceOf(1)!.source, StreamSource.hub);
      expect(h2.multicast!.laptop!.on, isTrue);
      expect(h2.plan!.text, contains('by the laptop'));
      expect(laptopRoutesOf(h2).map((r) => r.stream), [1, 2, 3, 4, 5, 6, 7, 8]);
      final ls = {for (final l in phoneSources(h2, null)) l.stream: l};
      expect(ls[5]!.msg!.en, 'phones: from the laptop');
      expect(ls[1]!.msg!.en, 'phones: from the hub');

      // Its laptop gone: 5..8 quiet, the alarm.
      await c.simLaptop('absent');
      final h3 = await sim.until(c, (h) => h.multicast?.sourceOf(5)?.quiet == true);
      expect(h3.multicast!.laptop!.quietStreams, containsAll([5, 6, 7, 8]));
      expect(laptopAlarms(h3, null).map((m) => m.code).toSet(), {'laptop.alarm.quiet'});
      expect(h3.plan!.quiet, 4);

      // The service: the key and eight routes from api_sim; no UDP input there, so it waits for the port.
      if (service == null) return; // (no libopus in this build folder: app-player/tools/mpv16/build.ps1)
      service.configure(EncoderSettings(on: true, api: sim.base.toString(), pin: _pin, tap: 'InclusiaApiSim-$pid'));
      // (the key read sets waiting_hub before the status read sets the routes: wait for both)
      await until(() => service.report()['state'] == 'waiting_hub' && (service.report()['streams'] as List).length == 8,
          'the key read, the routes read, then waiting for the hub\'s port');
      expect((service.report()['streams'] as List).length, 8);
      expect((service.report()['hub'] as Map)['port'], 5100);
    } finally {
      await service?.stop();
      await run;
      c.close();
      await sim.stop();
    }
  }, skip: skip == false ? null : '$skip', timeout: const Timeout(Duration(minutes: 3)));
}
