// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Windows power plan (0.12.0; the design notes of the player "Pre-show checks"; bench round 4 in
/// measurements/soundfix-2026-10-02.md): on the Balanced plan Windows left up to 14 % of the USB
/// audio slots to the kit empty while the laptop was busy (the kit conceals them, but the sound is
/// better without); with High performance it left none, even with a film playing. The pre-show
/// check reads the active plan (WindowsProbe.powerPlans); the one change the player makes to a
/// Windows setting is here, and only when the operator clicks the check's button: the active plan
/// switched with `powercfg /setactive`, which needs no administrator rights (unless a policy of the
/// laptop fixes the plan; then powercfg says so and the check shows its words).
library;

import 'dart:io';

/// The plans' GUIDs, as `powercfg /list` prints them.
abstract final class PowerPlanIds {
  static const balanced = '381b4222-f694-41f0-9685-ff5bb260df2e';
  static const powerSaver = 'a1841308-3541-4fab-bc81-f71556f20b4a';
  static const highPerformance = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c';
  static const ultimate = 'e9a42b02-d5df-448d-aa00-03f14749eb61';

  /// The plans the test bench found right for the show (Ultimate Performance is High performance with
  /// even less power saving).
  static const good = {highPerformance, ultimate};

  /// The English name of a plan Windows brings, else null.
  static String? nameOf(String guid) => switch (guid.toLowerCase()) {
        balanced => 'Balanced',
        powerSaver => 'Power saver',
        highPerformance => 'High performance',
        ultimate => 'Ultimate Performance',
        _ => null,
      };
}

/// The check's action (CheckResult.fixAction) that switches to [guid]: `power_plan:<guid>`.
String powerPlanAction(String guid) => 'power_plan:$guid';

/// The plan a `power_plan:<guid>` action switches to, else null.
String? powerPlanOfAction(String? action) =>
    action != null && action.startsWith('power_plan:') ? action.substring('power_plan:'.length) : null;

/// Runs a program and waits for it (a fake in the tests).
typedef CommandRunner = Future<ProcessResult> Function(String executable, List<String> arguments);

Future<ProcessResult> _run(String exe, List<String> args) => Process.run(exe, args);

/// Makes [guid] the active power plan with `powercfg /setactive` (no administrator rights needed).
/// Null when done, else what went wrong in powercfg's own words.
Future<String?> setActivePowerPlan(String guid, {CommandRunner run = _run}) async {
  try {
    final r = await run('powercfg', ['/setactive', guid]);
    if (r.exitCode == 0) return null;
    final err = '${r.stderr}'.trim(), out = '${r.stdout}'.trim();
    final words = err.isNotEmpty ? err : out;
    return 'powercfg /setactive $guid: exit ${r.exitCode}${words.isEmpty ? '' : ': $words'}';
  } on ProcessException catch (e) {
    return 'powercfg: ${e.message}';
  }
}
