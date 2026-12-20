// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The words of 0.33.0 (P11y; ADR-0027 points 2-3): the Show file menu's programme and playlist tools,
/// the exports, Settings > Before each film, the template editor and the film's pre-show (Edit film > Playback).
/// English here, Greek in [ProgrammeTextEl] (programme_strings_el.dart: every member overridden;
/// test/preshow_settings_test.dart checks it).
library;

import 'package:player_core/player_core.dart';

import '../features/programme/programme_tools.dart' show ShowFileTool;

class ProgrammeText {
  const ProgrammeText();

  /// The exports' own words (the run sheet, the usher sheet, the staff calendar).
  SheetText get sheet => const SheetText();

  // ---- the Show file menu -------------------------------------------------------------------------

  String toolName(ShowFileTool t) => switch (t) {
        ShowFileTool.importProgramme => 'Import a programme (CSV, Excel, calendar)…',
        ShowFileTool.importPlaylist => 'Add a playlist (M3U, XSPF, PLS, ASX)…',
        ShowFileTool.exportRunSheet => 'Export the run sheet (PDF, CSV)…',
        ShowFileTool.exportUsherSheet => 'Export the usher sheet (PDF)…',
        ShowFileTool.exportStaffCalendar => 'Export the staff calendar (ICS)…',
        ShowFileTool.exportPlaylist => 'Export as a playlist (M3U8, XSPF)…',
      };
  String get notHere => 'Not available here.';
  String notWritten(String why) => 'Not written: $why';
  String notRead(String path, String why) => 'Could not read $path: $why';
  String get programmeFiles => 'Programmes (CSV, Excel, calendar)';
  String get playlistFiles => 'Playlists';
  String get chooseFolder => 'Choose the folder';
  String get noEdge => 'no PDF: Microsoft Edge was not found (open the page and print it)';

  // ---- the programme import -------------------------------------------------------------------------

  String importTitle(String file) => 'Import the programme $file';
  String importLead(int rows, int shows, String encoding) =>
      '$rows ${rows == 1 ? 'row' : 'rows'} read${encoding.isEmpty ? '' : ' ($encoding)'}: $shows show ${shows == 1 ? 'file' : 'files'}, one per venue and '
      'show day (a screening after midnight belongs to the evening before). Tick the ones to write.';
  String ignoredColumns(List<String> c) => 'Columns not used: ${c.join(', ')}';
  String showLine(String file, String venue, int screenings, int films) =>
      '$file: $venue, $screenings ${screenings == 1 ? 'screening' : 'screenings'}, $films ${films == 1 ? 'film' : 'films'}';
  String venueKnown(String id) => 'venue "$id" from this laptop\'s venues';
  String venueUnknown(String id) => 'venue "$id" is not on this laptop yet (Settings > Halls): the show names it anyway';
  String preShowNamed(String t) => 'pre-show $t';
  String get problemsHeading => 'Rows not imported';
  String folderLine(String f) => 'Written into $f (a file already there is kept as .bak)';
  String writeFiles(int n) => 'Write $n ${n == 1 ? 'show file' : 'show files'}';
  String programmeWritten(int n, String folder) => '$n show ${n == 1 ? 'file' : 'files'} written in $folder.';
  String get openWrittenTitle => 'Open the first show file?';
  String openWrittenBody(String name) => '$name: open it now (the show open now closes)?';
  String get openIt => 'Open it';
  String get notNow => 'Not now';

  // ---- the playlist import --------------------------------------------------------------------------

  String get playlistEmpty => 'No film in this playlist';
  String addPlaylistTitle(String name) => 'Add the playlist $name?';
  String addPlaylistBody(int n) => '$n ${n == 1 ? 'film is' : 'films are'} added at the end of the playlist (Ctrl+Z takes them out):';
  String get addThem => 'Add them';
  String get playlistWord => 'playlist';
  String playlistAdded(int n, String name) => '$n ${n == 1 ? 'item' : 'items'} added from $name.';

  // ---- the exports --------------------------------------------------------------------------------

  String exported(List<String> paths, String? pdfProblem) => 'Written: ${paths.join(', ')}${pdfProblem == null ? '' : ' ($pdfProblem)'}';
  String get exportPlaylistTitle => 'Export the show as a playlist';
  String get formatM3u => 'M3U8 (VLC, most players)';
  String get formatXspf => 'XSPF (VLC; the Show Player reads it back whole)';
  String get m3uKeeps => 'An M3U8 keeps the films, their titles and their in and out points (VLC reads them).';
  String get xspfKeeps => 'An XSPF keeps everything for the Show Player (our own extension), and the films, titles, in and out '
      'points for other players.';
  String get nothingLost => 'This show has nothing a playlist cannot carry.';
  String get lostHeading => 'What the playlist cannot carry';
  String get lostElsewhere => 'What other players ignore';
  String lostKind(String k) => switch (k) {
        'timed_starts' => 'timed starts',
        'cues' => 'cues',
        'versions' => 'the sound versions and tracks',
        'intermissions' => 'intermissions',
        'end_actions' => 'end actions',
        'subtitles' => 'subtitle files',
        'pre_shows' => 'pre-shows',
        'fades' => 'fades',
        _ => k,
      };
  String get exportIt => 'Export';

  // ---- Settings > Before each film ----------------------------------------------------------------------------

  String get noTemplates => 'The pre-show templates are not available here.';
  String get thisShowHeading => 'This show\'s pre-shows';
  String get thisShowHint => 'As planned now: when each begins, how long the elastic entry plays.';
  String planLine(String feature, String template, {String? startsAt, int? elasticS, int overS = 0, bool missing = false}) {
    if (missing) return '$feature: "$template" is not on this laptop (the items stay as the show file has them)';
    final parts = [
      if (startsAt != null) 'from $startsAt',
      if (elasticS != null) elasticS == 0 ? 'no room for the elastic entry' : 'elastic ${_mmss(elasticS)}',
      if (overS > 0) 'too long by ${_mmss(overS)}',
    ];
    return '$feature: $template${parts.isEmpty ? '' : ', ${parts.join(', ')}'}';
  }

  static String _mmss(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  String get libraryHeading => 'Templates on this laptop';
  String libraryHint(String dir) => 'Kept in $dir (one file per template), shared by every show. A film chooses its template in the '
      'Inspector > Playback. Changes here are made at once; the open show\'s pre-shows follow.';
  String get newTemplate => 'New template';
  String get noTemplateYet => 'No template yet. New template makes one.';
  String badTemplate(String file, String problems) => 'Not used: $file ($problems)';
  String venueCopiesHeading(String venue) => '$venue\'s own copies';
  String get venueCopiesHint => 'A venue\'s own copy of a template wins in that venue (a longer walk-in, its sponsor\'s slide).';
  String get noVenueCopies => 'None: this venue uses the shared templates.';
  String summary(int lengthMin, int entries, int fixedS, bool elastic) =>
      '$lengthMin min, $entries ${entries == 1 ? 'entry' : 'entries'}, fixed ${_mmss(fixedS)}${elastic ? ', one elastic' : ''}';
  String kindName(EntryKind k) => switch (k) {
        EntryKind.film => 'Film',
        EntryKind.slide => 'Slide',
        EntryKind.announcement => 'Announcement',
        EntryKind.music => 'Music',
        EntryKind.prompt => 'Prompt',
      };
  String get edit => 'Edit';
  // 0.45.1 (P12o): the examples the player writes into a new library
  String get exampleBadge => 'EXAMPLE';
  String get exampleHint => 'An example the player made: its pictures are the player\'s holding slide, its announcements '
      'the voice library. Choose its house music (Edit, the music entry), or Duplicate it and make it your own; '
      'once deleted it does not come back.';
  String get noMusicYet => 'No music file yet: the picture shows in silence';
  String get duplicate => 'Duplicate';
  String get copyForVenue => 'Copy for this venue';
  String get delete => 'Delete';
  String templateSaved(String name) => 'Template "$name" saved.';
  String copyName(String name) => '$name (copy)';
  String copiedForVenue(String name) => '"$name" copied for this venue.';
  String deleteTemplateTitle(String name) => 'Delete the template "$name"?';
  String deleteTemplateBody(String dir) => 'Its file moves to $dir\\deleted. Films that name it keep their pre-show items as they are.';
  String templateDeleted(String name) => 'Template "$name" deleted.';

  // ---- the template editor ----------------------------------------------------------------------------

  String get newTemplateTitle => 'New pre-show template';
  String get editTemplateTitle => 'Edit the pre-show template';
  String venueCopy(String venue) => 'the copy of $venue';
  String get saveTemplate => 'Save template';
  String templateIdTaken(String id) => 'id: "$id" is another template\'s; choose another';
  String get templateHeading => 'The template';
  String get templateHint => 'It ends exactly when the film starts: its length counts back from the film\'s start time.';
  String get templateName => 'Name';
  String get templateId => 'Id (never changes)';
  String get lengthMin => 'Length (minutes)';
  String get lengthMinHint => 'From the first entry to the film\'s start, 1..180; a film may give its own';
  String timing(int lengthS, int fixedS, bool elastic) => fixedS > lengthS
      ? 'The fixed entries take ${_mmss(fixedS)}: ${_mmss(fixedS - lengthS)} more than the length: the film would start late.'
      : 'Fixed entries ${_mmss(fixedS)} of ${_mmss(lengthS)}${elastic ? '; the elastic entry takes the other ${_mmss(lengthS - fixedS)}' : '; no elastic entry: ${_mmss(lengthS - fixedS)} of nothing'}.';
  String get entriesHeading => 'Entries, in order';
  String get entriesHint => 'Each with its length in seconds; one slide or music entry may be elastic (it takes what is left, and ends at '
      'its time even when the pre-show began late).';
  String get entryKind => 'Kind';
  String get durationS => 'Length (s)';
  String get elastic => 'Elastic';
  String get waitsForGo => 'Waits for GO';
  String get moveUp => 'Up';
  String get moveDown => 'Down';
  String get removeEntry => 'Remove the entry';
  String get titleEn => 'Title (English)';
  String get titleEl => 'Title (Greek)';
  String get filmFile => 'Film file';
  String get musicFile => 'Music file';
  String get pathHint => 'A path; relative = next to the show file';
  String get picture => 'Picture on the projector';
  String get pictureHint => 'A picture (PNG, JPG); empty = the intermission slide; $playerHoldingPicture = the holding slide';
  String get announcement => 'Announcement';
  String get announcementHint => 'The voice library\'s announcement: welcome, goodbye, or one line (pre_silent, ...)';
  String get promptEn => 'Prompt to the operator (English)';
  String get promptEl => 'Prompt to the operator (Greek)';
  String get addEntry => 'Add an entry';
  String get cuesHeading => 'Cues';
  String get cuesHint => 'One per line: when, then the prompt. "start+1:00 Doors open", "end-0:30 Lights to half" (the end = the '
      'film\'s start). They go on the film as cues before its start.';
  String get cues => 'Prompt cues';
  String oscKept(int n) => '$n OSC ${n == 1 ? 'cue' : 'cues'} of the file kept as they are';
  String get placeholdersHeading => 'Placeholders';
  String get placeholdersHint => 'In the titles and prompts: replaced with the film\'s (from the programme), the venue\'s and Inclusia\'s '
      'words, in the festival\'s language.';

  // ---- the film's pre-show (Edit film > Playback) -------------------------------------------------------

  String get itemPreShowHeading => 'Pre-show';
  String get itemPreShowHint => 'What plays before this film, timed back from its start time (Settings > Before each film has the templates).';
  String get itemPreShow => 'Pre-show template';
  String get itemPreShowNone => 'None';
  String itemPreShowMissing(String id) => '"$id" is not on this laptop';
  String get itemPreShowLength => 'Its length (minutes)';
  String get itemPreShowLengthHint => 'Empty = the template\'s';
}
