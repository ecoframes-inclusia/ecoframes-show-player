// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.50.0 (P16, our usability round part C; spec item 23 a-f "as drawn", item 21 turned on): the words of the
/// Inspector's Sound and languages rows, the Settings search, the first start, adding films, the menus in plain words,
/// undo and redo, the keys sheet and the text size. English here, Greek in [PartCTextEl] (part_c_strings_el.dart: every
/// member overridden; test/p16_part_c_test.dart checks it).
library;

import 'package:player_core/player_core.dart' show FilmFoundBy;

import '../features/programme/programme_tools.dart' show ShowFileTool;

/// 0.50.0 (P16, item 23f): the keys sheet's groups (safety/confirm.dart keyRows).
enum KeyGroup { show, playlist, subtitles, inclusia, undo, workspaces, panels, help }

/// 0.50.0 (P16, item 23b): the first start's five steps, in order (features/help/first_start.dart).
enum FirstStep { languageLevel, inclusia, screen, sound, guests }

class PartCText {
  const PartCText();

  // ---- item 31's leftovers -----------------------------------------------------------------------------------

  String get clearSearch => 'Clear the search';

  // ---- item 23e: undo and redo ------------------------------------------------------------------------------

  String get editMenu => 'Edit';
  String get editMenuTip => 'Undo and redo the changes to the show (Ctrl+Z, Ctrl+Y)';
  String get nothingToUndo => 'Nothing to undo';
  String get nothingToRedo => 'Nothing to redo';
  String undoStep(String step) => 'Undo: $step';
  String redoStep(String step) => 'Redo: $step';
  String get undoLeavesOut => "Not in the undo history: this laptop's settings and Inclusia's actions.";
  String stepMoved(String title) => 'Moved $title';
  String stepAdded(int n, String? first) => n == 1 ? 'Added ${first ?? 'a film'}' : 'Added $n films';
  String get stepSettings => "The show's settings";
  String removedNote(String title) => 'Removed $title';
  String get undoAction => 'Undo (Ctrl+Z)';
  // ---- item 23f: the keys sheet and the text size ----------------------------------------------------------

  String get textSizeHeading => 'Text size';
  String textSizeHint(String keys, String reset) =>
      'The size of the whole Show Player on this laptop (words, buttons and spaces together). Also $keys, and $reset '
      'for 100 %. Never more than the screen has room for (a 1920 x 1080 screen at Windows'' 100 %: up to 140 %).';
  String percent(int p) => '$p %';
  String textSizeNow(int p) => 'Text size $p %';
  String textSizeHeld(int p) => 'Text size $p %: the largest this screen has room for';
  String get textSizeKeys => 'Text bigger / smaller (the whole app)';
  String get textSizeReset => 'Text size back to 100 %';
  String keyGroup(KeyGroup g) => switch (g) {
        KeyGroup.show => 'The show',
        KeyGroup.playlist => 'Playlist and show file',
        KeyGroup.subtitles => 'Subtitles',
        KeyGroup.inclusia => 'Inclusia',
        KeyGroup.undo => 'Undo',
        KeyGroup.workspaces => 'Workspaces and windows',
        KeyGroup.panels => 'Panels',
        KeyGroup.help => 'Help',
      };
  String get keysPrint => 'Save to print...';
  String get keysPrintTip => 'Every key on one page (and a PDF) to print and keep by the laptop';
  String get keysFileName => 'Show Player keys';
  // ---- item 23d: the menus in plain words --------------------------------------------------------------------

  String get menuPlayNext => 'Play after this one';
  String get menuCue => 'Get it ready (paused)';
  String get menuOpenViewer => 'Look at it in Preview';
  String get menuEdit => 'Edit...';
  String get menuCheckAgain => 'Check it again';
  String get menuRemove => 'Remove from the show';
  String get menuNewShow => 'New show';
  String get menuOpen => 'Open...';
  String get menuRecent => 'Open recent';
  String get menuRecentNone => 'No other show opened on this laptop yet';
  String get menuSaved => 'Save: every change is saved at once';
  String get menuSaveCopy => 'Save a copy...';
  String get menuShowSettings => "The show's settings...";
  String? menuTool(ShowFileTool t) => switch (t) {
        ShowFileTool.importProgramme => 'Import a programme... (CSV, Excel, calendar)',
        ShowFileTool.exportRunSheet => 'Print the run sheet... (PDF, CSV)',
        ShowFileTool.exportUsherSheet => 'Print the usher sheet... (PDF)',
        _ => null,
      };
  // ---- item 23a: Settings ---------------------------------------------------------------------------------

  String get technicianHeading => 'Technician';
  // 0.56.5 (F15): examples that find something at the Operator level too
  String get settingsSearchHint => 'Find a setting (language, intermission, monitor...)';
  String get onlyChanged => 'Only what I changed';
  String get onlyChangedTip => 'Only the groups with a setting that is not as it comes, or changed in this window';
  String get settingsNone => 'No setting matches.';
  String foundIn(String section, String group) => '$section ($group)';

  /// 0.56.5 (F15): a find in a Technician group at the Operator level: where it is, and the switch.
  String foundAtTechnician(String section, String group) => '$section ($group, Technician level)';
  String get switchToTechnician => 'Switch to Technician';
  String get switchToTechnicianTip => 'The Technician level lists every group (You and this laptop > User level); Save keeps it.';
  String get fixTheMarked => 'fix the marked fields';
  String get prepHint => "Windows' sleep, the screen, the lid and the display's rate for a show: the list, then Fix selected "
      '(nothing changes before; Restore puts it back).';
  // ---- item 23c: adding films --------------------------------------------------------------------------------

  String addingFilms(int n) => n == 1 ? 'Added 1 film' : 'Added $n films';
  String get checkWaiting => 'waiting to be checked';

  /// 0.56.5 (F12): why a film's check waits (it runs while a film is paused or the holding picture shows).
  String get checkWaitsFilm => 'waits: a film is playing (it is checked when the film pauses or ends)';
  String get checkWaitsArmed => 'waits: a timed start is armed (it is checked after the start)';
  String get checkWaitsPlaying => 'waits: something plays to the hall (an intermission, a test, an announcement)';
  String get checkWaitsLoaded => 'waits: this film is on the projector (it is checked after it)';

  /// 0.56.5 (F17): the pre-show checks: what needs the operator first (FAIL, then WARN), the passes folded.
  String needsMe(int n) => 'Needs me ($n)';
  String passesFold(int n, {required bool shown}) => '$n passed: ${shown ? 'hide' : 'show'}';
  String get passesFoldTip => 'The checks that passed, by section';

  /// 0.56.5 (F20): a version in the Inspector's Sound and languages rows: its language and its role.
  String roleWords(String role) => switch (role) {
        'original' => 'original',
        'ad' => 'with audio description',
        'hoh' => 'clear dialogue',
        'kids' => 'for children',
        'easy' => 'easy to understand',
        'easy_ad' => 'easy, with audio description',
        'commentary' => 'commentary',
        'spoken' => 'spoken subtitles',
        _ => '',
      };
  String versionRow(String language, String role) {
    final w = roleWords(role);
    return w.isEmpty ? language : '$language, $w';
  }

  /// 0.56.5 (F25): the Save dialog's kind for the day sheets: every format written.
  String sheetFormats({required bool usher}) => usher ? 'Usher sheet: HTML and PDF' : 'Run sheet: HTML, PDF and CSV';

  /// 0.56.5 (F26): Import a programme: the films folder, and each film found.
  String readingFilms(String dir) => 'Looking for the films in $dir…';
  String filmsFolderLine(String dir, int n) => 'Films folder: $dir (${n == 1 ? '1 film' : '$n films'} in it)';
  String get chooseFilmsFolder => 'Films folder…';
  String foundBy(FilmFoundBy by) => switch (by) {
        FilmFoundBy.openShow => 'as in the open show',
        FilmFoundBy.titleTag => 'by its title tag',
        FilmFoundBy.filmId => 'by its film id',
        FilmFoundBy.fileName => 'by its file name',
      };
  String filmFound(String title, String file, FilmFoundBy by) => '$title: $file (${foundBy(by)})';

  /// 0.56.6 (our report of 2026-11-19): Sound and languages' Speaker switch, per version.
  String get speakerVersionTip => "The hall's speaker plays this version: it goes to the first place (the hall's pair) and the "
      'version there takes its place, nothing is lost. During a film it changes at the next film.';
  String get speakerNoVersionTip => 'No version of its own here (a copy of the Original, or switched off): the speaker '
      'plays a version; switch it on on a row with one.';

  /// 0.56.5 (F23): the Inclusia panel's introduction folded to one line.
  String get introMore => 'More…';
  String get introMoreTip => 'What Inclusia does, its benefits and Learn more';
  String checkReading(int? pct) => pct == null ? 'checking the languages...' : 'checking the languages... $pct %';
  String checkFailed(String why) => why.isEmpty ? 'could not be read' : 'could not be read: $why';
  String get notReadYet => 'not read yet';
  String languagesFound(int n) => n == 1 ? '1 language found' : '$n languages found';
  String get noSoundTrack => 'no sound track found';
  String subtitlesOf(List<String> names) => 'subtitles: ${names.join(', ')}';
  String get noSubtitlesFound => 'no subtitles';
  String unsureCount(int n) => n == 1 ? '1 language unsure' : '$n languages unsure';
  String mayBe(int track, List<String> langs) =>
      'Track $track may be ${langs.length < 2 ? langs.join() : '${langs.sublist(0, langs.length - 1).join(', ')} or ${langs.last}'}: check it';
  String notKnown(int track) => 'Track $track: its language is not known: check it';
  String probably(int track, String lang) => 'Track $track is probably $lang: check it';
  String get checkIt => 'Check it';
  // ---- item 23b: the first start -----------------------------------------------------------------------------

  String get firstStartTitle => 'First start';
  String get menuFirstStart => 'First start (5 steps)...';
  String get firstStartIntro => 'About 3 minutes. Skip any step; run it again from Help > First start.';
  String get firstStartNever => "It never changes Inclusia's profile, and the picture and sound tests never run during a film.";
  String stepName(FirstStep s) => switch (s) {
        FirstStep.languageLevel => 'Language and level',
        FirstStep.inclusia => 'Find Inclusia on the network',
        FirstStep.screen => 'Which screen is the projector?',
        FirstStep.sound => 'A sound test through Inclusia',
        FirstStep.guests => 'Languages for guests',
      };
  String stepHint(FirstStep s) => switch (s) {
        FirstStep.languageLevel => "The words of this screen, and the level: Operator (plain words) or Technician (the codes too). "
            'Both are kept on this laptop; Settings > You and this laptop changes them later.',
        FirstStep.inclusia => 'The Show Player finds Inclusia by itself (the last address, its announcements, this network). '
            'No Inclusia today? Rehearse without it: the film plays on this laptop\'s sound.',
        FirstStep.screen => 'Show the test picture, then choose the screen it appears on. The show file keeps the screen by its name.',
        FirstStep.sound => 'Every language says what it is through Inclusia (without Inclusia: a tone on this laptop).',
        FirstStep.guests => 'Which languages go to the headphones, in order, and what the speaker plays: every new film follows it.',
      };
  String get stepDone => 'done';
  String get stepNow => 'now';
  String get stepSkipped => 'skipped';
  String get back => 'Back';
  String get next => 'Next';
  String get finish => 'Finish';
  String get skipStep => 'Skip this step';
  String get skipFirstStart => 'Skip the first start';
  String get finishWithTour => 'Finish and take the 2-minute tour';
  String get inclusiaHint => 'Found: its line names it and how. Several Inclusias: the Show Player asks which one.';
  String get rehearseWithout => 'Rehearse without Inclusia';
  String get screenNeedsShow => 'Open or make a show first (Show file): the projector screen is kept in the show file. '
      'You can choose it later in Settings > Picture and projector.';
  String get showTestPicture => 'Show the test picture';
  String get takeDown => 'Take it down';
  String get notDuringFilm => 'Not while a film is loaded.';
  String get seenQuestion => 'Does the projector show the test picture?';
  String get seenNo => 'Choose another screen above and show it again; is the projector on, on the right input?';
  String get soundIdentHint => 'Each language says its name on its own channel: listen on headphones or a phone, or at Inclusia.';
  String get soundToneHint => 'No Inclusia: a 1 kHz tone on this laptop\'s sound.';
  String get playIdent => 'Play the languages\' names';
  String get playTone => 'Play a tone';
  String get stopSound => 'Stop the sound';
  String get heardQuestion => 'Did you hear it?';
  String get heardNo => "Look at Inclusia's line (is it on air?) and Settings > Sound; the speaker may be off.";
  String get yes => 'Yes';
  String get no => 'No';
  String get stepScreen => 'The projector screen';
  // ---- item 21: the Inspector's Sound and languages ----------------------------------------------------------

  String get soundNotRead => 'Not read yet: Sound and languages reads the film and plans where each language goes.';
  String get soundProposed => 'Proposed, not confirmed yet: check the rows in Sound and languages.';
  String get soundChanged => 'The film changed since it was read: read it again in Sound and languages.';
  String get soundRowsTip => 'As saved in the show file. The switches are in Sound and languages.';
  String get speakerMark => 'speaker';
  String get onMark => 'yes';
  String get offMark => 'no';
  String get masterCommandHere => 'The make-a-master command for this film is in Sound and languages (Technician).';
  String preShowDetails(String id, int entries, int cues, bool startGo) =>
      'Template $id: $entries ${entries == 1 ? 'entry' : 'entries'}, $cues ${cues == 1 ? 'cue' : 'cues'}, '
      '${startGo ? 'begins with GO' : 'begins by itself'}';
}
