// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.28.0 (P11t; our requests of 2026-10-06, the design notes of the player "Version 0.28.0 (P11t)"):
/// the playlist's right-click menu, PLAY NOW and the Edit film window. English here, Greek in
/// [PlaylistTextEl] (playlist_strings_el.dart: every member overridden; test/p11t_test.dart checks it).
library;

/// The Edit film window's groups (the Settings window's look).
enum EditGroup { film, sound, subtitles, playback, intermission }

class PlaylistText {
  const PlaylistText();

  // ---- the right-click menu -------------------------------------------------------------------------

  /// The menu's name for a screen reader (Shift+F10 or the menu key open it too).
  String menuLabel(String title) => 'Actions for $title';
  String get menuHint => 'Right-click a film (or Shift+F10) for its actions: Play now, Cue, Inspector, Remove and more';
  String get playNow => 'Play now';
  String get playNext => 'Play next';
  String get cue => 'Cue';
  String get openViewer => 'Open in the viewer';
  String get edit => 'Inspector...';
  String get soundSubs => 'Sound and languages...';
  // 0.45.1 (P12o): the Spoken version window from the menu
  String get spoken => 'Spoken version...';
  String spokenWhich(String title) => 'Spoken version of $title: which subtitles?';
  String spokenNone(String title) => '$title has no subtitles with a language to speak (forced and picture subtitles are not '
      'spoken): Sound and languages... shows them';
  String get checkFilm => 'Check film...';

  /// 0.56.5 (F06): the playlist row of the item that starts by itself next ([at] = its time, null = after this film), and
  /// of a film whose start was held (F08).
  String nextByItself(String? at) => at == null ? 'next: plays by itself after this film' : 'next: plays by itself at $at';
  String get waitsForPlay => 'waits for Play';
  String get showInFolder => 'Show in folder';
  String get remove => 'Remove';

  /// An intermission's own words for Play now.
  String get startNow => 'Start now';

  // ---- PLAY NOW --------------------------------------------------------------------------------------

  /// The first Shift+Enter in show mode while a film plays.
  String playNowAgain(String title) => 'Press Shift+Enter again within 2 s to play $title now (the film that plays fades out and stops)';
  String get playNowAskTitle => 'Play this film now?';
  String playNowAskBody(String title, String playing) =>
      '$playing fades out and stops; $title starts at once with a short fade in. '
      'The broadcast names stay as they are until the next pause between films.';
  String get playNowYes => 'Play now';
  String get playNowNo => 'No';
  String playNowDone(String title) => 'Play now: $title';

  /// After it interrupted a film: U16's names do not change under a film.
  String playNowCut(String title, String was) =>
      'Play now: $title (it interrupted $was). The broadcast names stay as they are until the next pause between films.';
  String get playNowNothing => 'Nothing selected to play';

  // ---- Play next, Show in folder, Check film, Remove -----------------------------------------------

  String playNextDone(String title, String after) => '$title plays next, after $after';
  String playNextFirst(String title) => '$title is now the first item';
  String playNextAlready(String title) => '$title is already next';
  String get playNextLocked => 'The film that plays stays where it is: Play next moves the selected item, not that one';
  String fileMissing(String path) => 'The film file is not there: $path';
  String get checkReading => 'Reading the film for Check film...';
  String checkUnread(String why) => 'Check film: the film could not be read ($why)';

  // ---- 0.38.0 (P12e): Check film by itself
  String checkingPct(int? pct) => pct == null ? 'Reading the film…' : 'Reading the film: $pct %';
  String get checkingWaits => 'Waiting to be checked';
  String checkBadge(FilmCheckBadgeWords b, int errors, int warnings) => switch (b) {
        FilmCheckBadgeWords.ok => 'Film checked: nothing to fix',
        FilmCheckBadgeWords.warnings => 'Film checked: $warnings ${warnings == 1 ? 'warning' : 'warnings'}',
        FilmCheckBadgeWords.problems => 'Film checked: $errors ${errors == 1 ? 'problem' : 'problems'}',
      };
  String get checkFailed => 'The film could not be read for its check';
  String get cancel => 'Cancel';
  String slowDrive(double? mbPerS) => mbPerS == null
      ? 'The film is on a removable drive: copy it to the laptop\'s own disk before the show.'
      : 'The film is on a slow drive (it read at about ${mbPerS.round()} MB/s): copy it to the laptop\'s own disk before the show.';
  String removed(String title) => 'Removed $title. Ctrl+Z puts it back.';

  // ---- the Edit film window ----------------------------------------------------------------------------

  String get windowTitle => 'Inspector';
  String get groupsLabel => 'Inspector groups. Up and Down choose a group, Tab goes into it.';
  String groupRow(String name, int n, int of, {required bool changed, required bool problem}) =>
      '$name, group $n of $of${changed ? ', changed' : ''}${problem ? ', needs fixing' : ''}';
  String get homeLegend => 'everything here is kept in the show file';

  String groupName(EditGroup g) => switch (g) {
        EditGroup.film => 'Film',
        EditGroup.sound => 'Sound',
        EditGroup.subtitles => 'Subtitles',
        EditGroup.playback => 'Playback',
        EditGroup.intermission => 'Intermission',
      };

  String groupHint(EditGroup g) => switch (g) {
        EditGroup.film => 'The title on the screen, the film file, the in and out points, the frame rate.',
        EditGroup.sound => 'Which of the film\'s audio tracks plays, and its versions on the broadcasts.',
        EditGroup.subtitles => 'Subtitle files, the film\'s own tracks, what shows at the bottom and at the top, the offsets.',
        EditGroup.playback => 'What happens at the end, and a timed start.',
        EditGroup.intermission => 'The fades for a break (any film may have them) and the parts of a film in two parts.',
      };

  String get resetTip => "This group's settings as a new film has them (written at Save; the film file and the subtitle files stay)";
  String get keysHint => 'Up and Down: groups. Tab: into the group. Ctrl+S saves, Esc cancels. B is BLACKOUT outside the text fields.';

  // The sections inside the groups.
  String get sectionFilm => 'The film';
  String get sectionMarks => 'In and out points';
  String get sectionTrack => 'Audio track';
  String get sectionVersions => 'Versions and broadcasts';
  String get versionsHint => 'Sound and languages reads the film and plans its versions for the broadcasts (and the phones).';
  String get sectionFiles => 'Subtitle files';
  String get sectionOwnTracks => "The film's own subtitle tracks";
  String get sectionOnScreen => 'On the screen';
  String get sectionEnd => 'At the end';

  /// 0.49.0 (item 31, the design audit's fix 10): the end action's field under "At the end" (never the heading twice).
  String get endActionField => 'What follows';
  String get sectionTimed => 'Timed start';
  String get sectionFades => 'Fades';
  String get fadesHint => 'The gentle stop before a break and the gentle restart after it (seconds; empty = none).';
  String get sectionParts => 'Parts';
  String get notAPart => 'This film is in one part. SPLIT HERE in the source viewer (Ctrl+B) makes two parts with an intermission between them.';
  String get addIntermissionAfter => 'Add an intermission after this film';
  String get joinNext => 'Join with the next part';
  String get actsAtOnce => 'Acts at once (Ctrl+Z undoes it); save or cancel your changes first';
}

/// 0.38.0 (P12e): the badge's kinds, for the words (film_checks.dart's FilmCheckBadge).
enum FilmCheckBadgeWords { ok, warnings, problems }
