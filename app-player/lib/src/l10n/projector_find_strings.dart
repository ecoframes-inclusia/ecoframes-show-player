// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, items 26, 26a, 26b, 27): the words of the projector found by itself, the screen by its name, the
/// projector profiles and Test each function. English here, Greek in [ProjectorFindTextEl] (projector_find_strings_el.dart:
/// every member overridden; test/p15_projector_find_test.dart checks it).
library;

import 'package:player_core/player_core.dart';

class ProjectorFindText {
  const ProjectorFindText();

  // ---- the search (the Projector panel, Settings > Picture and projector) ---------------------------------------------

  String get searching => 'Looking for the projector on this network...';
  String get notFound => 'No projector answered on this network (PJLink): is it connected to the network, and its network control on?';
  String get fixHead => 'On the projector, set:';
  String get findNow => 'Find now';
  String get findNowTip => 'Looks for the projector: the one of last time, then the PJLink search, then this network (never during a film)';
  String get undo => 'Undo';
  String get undoTip => 'Goes back to the projector used before (or to none)';
  String get gotIt => 'OK';
  String askTitle(int n) => n == 1 ? 'A projector answers: use it?' : '$n projectors answer: which one is this hall\'s?';
  String get askBody => 'A projector is used only after your click. Identify blinks its picture for a moment (AV mute) so you see which one it is.';
  String get askByScreen => 'Only the ones of the same maker as the projector display are listed.';
  String get identify => 'Identify';
  String get identifyTip => 'Blinks this projector\'s picture for a moment (AV mute on, then off); never during a film';
  String get identifying => 'Blinking...';
  String get use => 'Use this one';
  String get notNow => 'Not now';
  String get needsPassword => 'asks for a password: set the show\'s projector password in Settings > Picture and projector';
  String serial(String s) => 'serial $s';

  String via(ProjectorVia v) => switch (v) {
        ProjectorVia.show => "the show's address",
        ProjectorVia.last => 'the address of last time',
        ProjectorVia.search => 'the PJLink search',
        ProjectorVia.scan => 'a search of the network',
      };

  /// Settings > Picture and projector: the projector in use and how it was found.
  String foundLine(FoundProjector p) => 'Projector: ${p.label} at ${p.address}${p.serial.isEmpty ? '' : ' (serial ${p.serial})'}, found by ${via(p.via)}';
  String get notActive => 'No projector control in this show: type auto (found by itself) or its address.';
  String get hostHint => 'auto = found by itself (PJLink); or the projector\'s address; empty = no projector control';

  // ---- the screen by its name (26a) ----------------------------------------------------------------------

  String get screenLabel => 'Projector display (by its name)';
  String get screenHint => 'Choosing a display records its number and its name: a renumbered display is still found.';
  String get screenNone => 'Not chosen';
  String get screenUnknownName => 'name unknown';
  String screenItem(DisplayInfo d) =>
      'Display ${d.index}: ${d.identity == null || d.identity!.isEmpty ? screenUnknownName : d.identity!.label}${d.primary ? ' (main)' : ''}';
  String screenRecorded(ScreenIdentity id, int? n) => 'Recorded: ${id.label}${n == null ? '' : ', display $n'}';
  String get screenRead => 'Read the displays';

  // ---- the profiles (27) ----------------------------------------------------------------------------------

  String get profilesHeading => 'Projector profiles';
  String get profilesHint => 'Data files that describe projector models: a new model needs no new Show Player. '
      "This laptop's imports win over the shipped profiles with the same id.";
  String profilesCount(int shipped, int imported) => '$shipped shipped, $imported imported on this laptop';
  String profileInUse(ProjectorProfile? p) =>
      p == null ? 'No profile fits the projector yet' : 'Profile in use: ${p.label} (${p.tested ? 'tested' : 'not tested on a real projector yet'})';
  String get importButton => 'Import...';
  String get importTip => 'Imports a projector pack (a JSON file with one or more profiles): kept on this laptop, no internet needed';
  String imported(List<String> ids) => 'Imported: ${ids.join(', ')}';
  String get importedNothing => 'Nothing imported: the file has no profile that reads';
  String get problemsHead => 'Left out (a problem in the file):';
  String problemLine(ProfileProblem p, String msg) => '${p.file}${p.line > 0 ? ', line ${p.line}' : ''}: $msg';

  // ---- Test each function (27c) ---------------------------------------------------------------------------

  String get testHeading => 'Test each function';
  String get testHint => "Tries every function of the profile on the connected projector: the questions, then mute on and off, the "
      'shutter, the input it already shows. Power and lens only when ticked. A short report is saved to share.';
  String get testButton => 'Test each function';
  String get testRunning => 'Testing...';
  String get includePower => 'Also power off and on (several minutes)';
  String get includeLens => 'Also lens memory 1 (moves the lens)';
  String testSummary(int ok, int n) => '$ok of $n functions answered as expected';
  String reportSaved(String path) => 'Report saved: $path';
  String get notChecked => 'command not checked against the maker\'s document';

  String outcome(FunctionOutcome o) => switch (o) {
        FunctionOutcome.ok => 'OK',
        FunctionOutcome.error => 'error',
        FunctionOutcome.unexpected => 'unexpected answer',
        FunctionOutcome.failed => 'no answer',
        FunctionOutcome.unsupported => 'not on this model',
        FunctionOutcome.skipped => 'left out',
      };

  String function(String f) => switch (f) {
        'model' => 'Model',
        'serial' => 'Serial number',
        'power.state' => 'Power state',
        'input.state' => 'Input shown',
        'mute.state' => 'Mute state',
        'shutter.state' => 'Shutter state',
        'hours.light' => 'Light source hours',
        'errors' => 'Errors',
        'temperature' => 'Temperature',
        'status' => 'Status',
        'mute.av.on' => 'AV mute on',
        'mute.av.off' => 'AV mute off',
        'mute.picture.on' => 'Picture mute on',
        'mute.picture.off' => 'Picture mute off',
        'mute.sound.on' => 'Sound mute on',
        'mute.sound.off' => 'Sound mute off',
        'shutter.close' => 'Shutter close',
        'shutter.open' => 'Shutter open',
        'input.select' => 'Input select',
        'lens.memory' => 'Lens memory',
        'power.off' => 'Power off',
        'power.on' => 'Power on',
        _ => f,
      };
}
