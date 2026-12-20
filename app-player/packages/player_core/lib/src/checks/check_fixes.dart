// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.3 (Q1, a request of 2026-11-23: "fix buttons in the warnings"): which pre-show checks the player can
/// fix itself at the operator's click, as [CheckResult.fixAction] strings the app runs, and what each fix does in plain
/// words.
///
/// The checks stay read only (preshow.dart): the app adds the actions it can make ([withFixActions]) after a run.
/// - `power_plan:<guid>` (0.12.0, power_plan.dart): the power plan.
/// - `prep:<item>,<item>`: Prepare this laptop's no-admin items (laptop_prep.dart): the old values saved first, so
///   Restore my laptop puts them back; each change logged.
/// - `projector:find`: look for the projector now (the address of last time, the network's own answer, a scan).
/// - `projector:fullscreen`, `pjlink:power_on`, `pjlink:open`, `pjlink:input:<code>` (preshow.dart's projector checks).
///
/// Every fix runs only with nothing loaded or playing (the app refuses it otherwise) and is logged (`check_fix`).
library;

import 'check.dart';

/// The fix that runs Prepare this laptop's [items].
String prepFixAction(List<String> items) => 'prep:${items.join(',')}';

/// The Prepare-this-laptop items of a `prep:` action, else null.
List<String>? prepItemsOfAction(String? action) => action != null && action.startsWith('prep:')
    ? [for (final x in action.substring('prep:'.length).split(',')) if (x.isNotEmpty) x]
    : null;

/// Look for the projector now (PJLink: the address of last time, the class 2 search, a scan of this network).
const projectorFindAction = 'projector:find';

/// 0.57.3 (Q3): the projector's window full screen again (mpv `fullscreen`).
const projectorFullScreenAction = 'projector:fullscreen';

/// 0.57.3 (Q3): PJLink: power on, the picture open (AV mute off), the venue's input.
const pjlinkPowerOnAction = 'pjlink:power_on';
const pjlinkOpenAction = 'pjlink:open';
String pjlinkInputAction(String code) => 'pjlink:input:$code';

/// The input code of a `pjlink:input:` action, else null.
String? pjlinkInputOfAction(String? action) =>
    action != null && action.startsWith('pjlink:input:') ? action.substring('pjlink:input:'.length) : null;

/// The checks a Prepare-this-laptop fix answers, and its items (the same ids where they match).
const prepItemsOfCheck = <String, List<String>>{
  'sleep': ['sleep', 'hibernate'],
  'display_off': ['display_off'],
  'lid': ['lid'],
  'usb_suspend': ['usb_suspend'],
  'screensaver': ['screensaver'],
  'refresh': ['refresh'],
  'disk_idle': ['disk_idle'],
  'resolution': ['resolution'],
};

/// [results] with a fix on every warning or failure the player can fix itself: [prep] = Prepare this laptop works
/// here (Windows), [projectorFind] = the projector finder runs here. A result with its own action keeps it.
List<CheckResult> withFixActions(List<CheckResult> results, {required bool prep, required bool projectorFind}) => [
      for (final r in results) _withFix(r, prep: prep, projectorFind: projectorFind),
    ];

CheckResult _withFix(CheckResult r, {required bool prep, required bool projectorFind}) {
  if (r.fixAction != null || (r.status != CheckStatus.warn && r.status != CheckStatus.fail)) return r;
  final items = prep ? prepItemsOfCheck[r.id] : null;
  if (items != null) return r.withFixAction(prepFixAction(items));
  if (projectorFind && r.id == 'projector_found') return r.withFixAction(projectorFindAction);
  return r;
}
