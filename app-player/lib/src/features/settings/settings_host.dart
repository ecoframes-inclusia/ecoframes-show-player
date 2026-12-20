// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// What the Settings window asks the app besides the controllers (0.20.0, P11i): the laptop's
/// outputs, the folders and files, the kit's PIN. AppServices does it; widget tests use a fake; none
/// (most widget tests) = those rows say "not available here".
library;

import 'package:player_core/player_core.dart';

import '../spoken/spoken_controller.dart';

abstract class SettingsHost {
  /// The state folder (the laptop's settings, logs, skins, the music list, caches).
  String get stateDir;

  /// The show logs and their reports.
  String get logsDir;

  /// The Radio / Music panel's list file.
  String get musicListPath;

  /// The names of the laptop outputs the source viewer and the previews may use now: never the hub's
  /// card, never the show's own device.
  Future<List<String>> laptopOutputs();

  /// [path] (a folder) in File Explorer.
  Future<void> openFolder(String path);

  /// [path] (a text file) in Notepad.
  Future<void> editFile(String path);

  /// The kit's PIN was given this run (kept in memory only).
  bool get pinGiven;

  /// The PIN forgotten at once (the next change that needs it asks again).
  void forgetPin();

  // ---- 0.32.0 (P11x, ADR-0027): venue profiles ------------------------------------------------------

  /// This laptop's venue library (Settings > Halls); null = none here (the group says so).
  VenueLibrary? get venues;

  /// Why the open show's venue (or the venue it uses) cannot change now: a film loaded or armed, an
  /// intermission running; null = it can.
  Msg? get venueBlocked;

  /// Venue [id] of the library was saved, imported or removed ([how]: `saved`, `imported`,
  /// `duplicated`, `deleted`): logged; the open show that uses it reads it again.
  Future<void> venueChanged(String id, String how);

  /// The Open dialog for a venue file to import; null = cancelled.
  Future<String?> pickVenueFile();

  /// The Save dialog for a venue file to export; null = cancelled.
  Future<String?> pickVenueExport(String suggestedName);

  // ---- 0.33.0 (P11y, ADR-0027 point 3): pre-show templates -------------------------------------------

  /// This laptop's pre-show templates (Settings > Before each film, Edit film > Playback); null = none here.
  PreShowLibrary? get preShows;

  /// Template [id] was saved, copied or removed ([how]): the open show's pre-shows follow.
  Future<void> preShowsChanged(String id, String how);

  /// Each feature's pre-show as the last expansion planned it.
  List<PreShowPlan> get preShowPlans;

  // ---- 0.33.0 (P11y, ADR-0027 point 2): programme and playlist files (the Show file menu) ------------

  /// The Open dialog for a programme (CSV, XLSX, ICS) or a playlist ([playlist]); null = cancelled.
  Future<String?> pickImportFile({required bool playlist});

  /// A folder for the show files a programme makes; null = cancelled.
  Future<String?> pickFolder({String? initial});

  /// The Save dialog for an export named [suggestedName] of the kind [extensions]; null = cancelled. 0.56.5 (F25): [label]
  /// names the kind in the dialog (the formats it writes: "Run sheet: HTML, PDF and CSV"); null = the first extension.
  Future<String?> pickSaveFile(String suggestedName, List<String> extensions, {String? label});

  /// Writes [text] to [path] (an export); an existing file is replaced.
  Future<void> writeTextFile(String path, String text);

  /// The printable page [htmlPath] as a PDF next to it (Microsoft Edge, headless); null = not made (why
  /// in [pdfProblem]).
  Future<String?> pdfOf(String htmlPath);
  String? get pdfProblem;

  /// Opens the show file at [path] (as Ctrl+O does).
  Future<void> openShowFile(String path);

  // ---- 0.56.0: spoken subtitles made by the laptop ------------------------------------------------------

  /// Settings > Inclusia > Spoken subtitles; null = none here (the button is not shown).
  SpokenController? get spoken;
}
