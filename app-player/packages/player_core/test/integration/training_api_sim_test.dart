// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, item 14b): training mode on the REAL api_sim (tools/api_sim, never edited here), on 127.0.0.1 only:
/// the launcher starts it with a task's options, the task's fault shows in the status the panels read, the encoder card
/// task's `POST /api/v1/sim/encoder state=lost` arrives, and every api_sim started here ends (its port answers no more).
/// Optional: `--exclude-tags api_sim` skips it; it skips itself without Python 3 or tools/api_sim.
@Tags(['api_sim'])
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  late Object skip;
  setUpAll(() async {
    skip = ApiSimLauncher.findScript() == null
        ? 'tools/api_sim/api_sim.py not found'
        : (await ApiSimLauncher.findPython()) == null
            ? 'no Python 3'
            : false;
  });

  test('three tasks on the real api_sim: their faults, the loopback, and every api_sim stopped', () async {
    if (skip != false) {
      markTestSkipped('$skip');
      return;
    }
    final hubs = <Uri?>[];
    final s = TrainingSession(launcher: ApiSimLauncher(), onHub: hubs.add);
    addTearDown(s.dispose);
    await s.start();
    expect(s.phase, TrainingPhase.between, reason: '${s.problem}');
    final base = s.base!;
    expect(base.host, '127.0.0.1');

    Future<HubStatus> status() async {
      final c = KitClient(s.base!);
      try {
        return HubStatus.fromJson(await c.status(), await c.info());
      } finally {
        c.close();
      }
    }

    // 1: board B has no link (the faults scenario)
    await s.begin(0);
    expect(s.phase, TrainingPhase.task, reason: '${s.problem}');
    expect(s.base, base, reason: 'the same port for every task of a run');
    final st = await status();
    expect(st.transmitters.map((t) => t.linkUp), [true, false]);
    expect(s.answer('board_b'), isTrue);
    // 3: the encoder card lost
    await s.begin(2);
    expect(s.phase, TrainingPhase.task, reason: '${s.problem}');
    final enc = await status();
    expect(enc.multicast?.encoderCard?.state, 'lost');
    s.giveUp();
    // 4: the phones full (250 of 250, after the audience arrived)
    await s.begin(3);
    HubStatus? full;
    for (var i = 0; i < 40; i++) {
      full = await status();
      if (full.direct?.full ?? false) break;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    expect(full?.direct?.full, isTrue);
    await s.end();
    expect(hubs.last, isNull);
    final gone = KitClient(base, timeout: const Duration(seconds: 1));
    addTearDown(gone.close);
    await expectLater(gone.info(), throwsA(isA<KitException>()), reason: 'the pretend Inclusia ended');
  }, timeout: const Timeout(Duration(minutes: 2)));
}

