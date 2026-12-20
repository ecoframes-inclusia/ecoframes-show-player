// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  const sync = SyncConfig(presentationMs: 500, projectorLagMs: 60);

  test('T from the show file until the hub reports one', () {
    for (final hub in [null, 0]) {
      final l = computeLead(sync, hubPresentationMs: hub);
      expect(l.leadMs, 440);
      expect(l.tFromHub, isFalse);
      expect(l.toString(), 'lead 440 ms = T 500 (show file) - projector 60');
    }
  });

  test('the hub\'s T wins', () {
    final l = computeLead(sync, hubPresentationMs: 700);
    expect(l.leadMs, 640);
    expect(l.tMs, 700);
    expect(l.tFromHub, isTrue);
  });

  test('limited to 0..2000 ms', () {
    expect(computeLead(const SyncConfig(presentationMs: 30, projectorLagMs: 60)).leadMs, 0);
    expect(computeLead(const SyncConfig(presentationMs: 30, projectorLagMs: 60)).clamped, isTrue);
    expect(computeLead(sync, hubPresentationMs: 2500).leadMs, 2000);
    expect(computeLead(const SyncConfig()).leadMs, 0);
  });

  test('applied as a negative audio-delay, as show.ps1', () {
    expect(computeLead(sync).audioDelay, -0.44);
    expect(audioDelayArg(440), '-0.440');
    expect(audioDelayArg(0), '0.000'); // show.ps1 writes -0/1000 the same way
    expect(buildMpvArgs(const MpvLaunchConfig(ipcPath: 'x', leadMs: 85)), contains('--audio-delay=-0.085'));
  });
}
