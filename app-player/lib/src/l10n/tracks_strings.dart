// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The words of the film's sound and subtitles (0.23.0, P11l; the design notes of the player "Version 0.23.0
/// (P11l)"): the Sound and subtitles dialog, the Check film report, the Film tab's line, the messages
/// after a film is added, the Profiles panel's names from a film. English here, Greek in
/// [TracksTextEl] (tracks_strings_el.dart: every member overridden; test/film_tracks_test.dart checks
/// it). The recogniser's reasons and conflicts stay in media's words (English).
library;

import 'package:player_core/player_core.dart';

class TracksText {
  const TracksText();

  // ---- the dialog -----------------------------------------------------------------------------------

  String title(String film) => 'Sound and languages: $film';
  String readBy(String via) => switch (via) {
        'mpv' => 'read by mpv (no ffprobe on this laptop: the original, dub and commentary flags cannot be seen)',
        'mpv+tracks.json' => "read by mpv and prepare_film's tracks.json",
        'ffprobe+tracks.json' => "read by ffprobe and prepare_film's tracks.json",
        _ => 'read by $via',
      };
  String get hallLanguage => "The hall's language";

  /// 0.56.4 (F21): whose hall language the dialog shows.
  String hallOwn(String showHall) => "This film's own (confirmed); the show's, for the films not confirmed yet: $showHall";
  String get hallShow => "The show's: the films not confirmed yet take it; a confirmed film keeps its own";
  String get hallTip => 'The audience reads this language: the subtitles are proposed for it. It is saved in the show file (hall_language); a film confirmed in Sound and languages keeps its own (its record).';
  String get reading => "Reading the film's sound and subtitles...";
  String get notRead => 'A film is on the projector: the film is read only when you ask.';
  String get readNow => 'Read now';
  String cannotRead(String why) => 'Not read: $why';
  String get rulesMissing => "media's rules file tracks_rules.json is missing (it belongs in the data folder next to the app)";

  // P11q: the USB layout (ADR-0019 point 3) and the phone-only versions (point 2)
  String get usbLayout => 'USB layout';
  String get usbLayoutTip => "How the show's films reach Inclusia on the 8-channel card, for every film of the show (usb_layout in "
      "the show file). Inclusia's profile must route the same way (Profiles > Mono 8 layout); films confirmed for the other layout "
      'are confirmed again.';
  String layoutName(String layout) => switch (layout) {
        'mono8' => 'Eight mono versions (4 Auracast + 4 phones only)',
        'mono16' => 'Sixteen mono versions (4 Auracast + 12 phones only)',
        'hall16' => "The hall's pair shared, USB 1+2, and 15 mono versions (4 Auracast + 11 phones only)",
        'hall16c' => "The hall's pair and a copy for Auracast 1, and 14 mono versions (4 Auracast + 10 phones only)",
        'mono4' => 'Four mono versions (4-channel card)',
        _ => 'Four stereo pairs (4 versions)',
      };
  String get versionsHeadingMono8 => 'Sound versions: four on Auracast, up to four more to the phones only';
  // P11w (ADR-0025): the 16-channel card, twelve phone-only places
  String versionsHeadingMono(int phones) =>
      phones == 4 ? versionsHeadingMono8 : 'Sound versions: four on Auracast, up to $phones more to the phones only';
  String get liveNoteMono16 => "Plays live, sixteen mono versions on the 16-channel card: tick Auracast for the (at most four) versions "
      'that also go to headsets and hearing aids (USB 1..4); the others go to the phones only (USB 5..16, Inclusia\'s phone-only '
      'streams 1..12). Inclusia encodes up to eight phone streams itself; with more, turn on the laptop encoder (Settings > Inclusia). '
      'A missing Auracast version carries the original.';
  // 0.54.0 (P24): the layouts with the hall's own stereo pair (Settings > Inclusia > The hall's line out); 0.55.0: [hall] =
  // the first row's name when it is not the Original (another version plays in the hall)
  String liveNoteHall(String layout, {String? hall}) {
    final rest = layout == 'hall16'
        ? "Auracast 1 plays the same pair as its mono mix; the other Auracast versions on USB 3..5, the phones only on USB 6..16 "
            "(Inclusia's phone-only streams 1..11)"
        : "Auracast 1 has the Original's mono copy on USB 3; the other Auracast versions on USB 4..6, the phones only on USB 7..16 "
            "(Inclusia's phone-only streams 1..10)";
    if (hall != null) {
      return 'Hall: USB 1+2, $hall in stereo (the first row; a mono version on both sides). $rest. Tick Auracast for the (at most '
          'four) versions that also go to headsets and hearing aids. Every version but $hall is mono in this layout for now. A missing '
          'Auracast version carries the original.';
    }
    return 'Hall: USB 1+2, the Original in stereo (a mono Original on both sides). $rest. Tick Auracast for the (at most four) '
        'versions that also go to headsets and hearing aids. Every version but the Original is mono in this layout for now. A missing '
        'Auracast version carries the original.';
  }
  String get masterMono16Note => 'A mono16 master made by prepare_film: four versions on Auracast (USB 1..4) and the phone-only ones on '
      'USB 5..16, as prepare_film placed them.';
  String phonesFullOf(int n) => n == 4 ? phonesFull : 'At most $n versions to the phones only: set one of them to none first.';
  String get liveNoteMono8 => "Plays live, eight mono versions: tick Auracast for the (at most four) versions that also go to headsets "
      'and hearing aids (USB 1..4); the others go to the phones only (USB 5..8, Inclusia\'s phone-only streams). A missing Auracast '
      'version carries the original. prepare_film stays the safe route for difficult files (the command below).';
  String get masterMono8Note => 'A mono8 master made by prepare_film: four versions on Auracast (USB 1..4) and the phone-only ones on '
      'USB 5..8, as prepare_film placed them (its -Set V5=... moves a version).';
  String get colAuracast => 'Auracast';
  String get colAuracastTip => 'Ticked: also on Auracast (headsets and hearing aids), at most four. Unticked: to the phones only (Wi-Fi).';
  String get auracastFull => 'At most four versions on Auracast: untick one first.';
  String get phonesFull => 'At most four versions to the phones only: set one of them to none first.';
  String rowAuracast(int n, int usb) => 'Auracast $n\nUSB $usb';
  String rowPhones(int n, int usb) => 'Phones only $n\nUSB $usb';
  String get rowUnused => 'not used';
  // 0.52.1 (P19, our card of 2026-11-03): an Auracast place without a version is off, never a copy
  String filledAuracast(int n, int usb) =>
      'Auracast $n · USB $usb: not used in this film (no row goes there): off between films; Inclusia keeps it on air in show mode.';
  String get noVersion => 'none (not used)';
  String get phonesOnly => 'phones only';
  String sameNames(List<String> names) =>
      'Two versions have the same name (${names.join(', ')}): Inclusia needs a name of its own for each. Rename one, or take one off.';
  /// 0.56.5 (F04): the rows that share [name], by what the audience hears.
  String sameNamesRows(String name, List<String> rows) =>
      'Two versions have the same name ($name): ${rows.join(' and ')}. Inclusia needs a name of its own for each. Rename one, or take one off.';
  String tooManyAuracast(String why) => 'Not possible: $why';

  // the sound versions
  String get versionsHeading => 'Sound versions: the four broadcasts';
  String get masterNote => "A master made by prepare_film: its one audio track carries the four versions in this order.";
  String get notMasterNote => 'Not a master: the player plays one audio track of it on the first broadcast. A master made with prepare_film '
      'gives each broadcast its own version (the command below, with the tracks chosen here).';
  String get plays => 'The player plays';

  // P11p: how an unprepared film plays (ADR-0019 point 4)
  String get wayLabel => 'How the film plays';
  String get wayLive => 'Each broadcast its own version';
  String get wayTrack => 'One track on the first broadcast';
  String get wayLiveTip => "The player maps the film's own tracks to Inclusia's USB channels while it plays: no master needed";
  String get wayTrackTip => 'The track chosen below on the first broadcast; the others carry nothing in this film (0.41.0)';
  String get liveNote => "Plays live: each broadcast carries the version chosen for it, straight from the film's tracks (stereo pairs "
      'on the 8-channel card, mono on the 4-channel one). Any version can go to any broadcast; a broadcast without a version of its '
      'own carries the original. prepare_film stays the safe route for difficult files (the command below).';
  // P11u: the way chosen by the player, and the downmix of 5.1 and 7.1 versions
  String get wayAutoNote => 'The player chose this way itself: the film has two or more sure versions, so each goes to its own '
      'broadcast and Inclusia gets their names between films. Change it here if you want; your choice is kept.';
  String get downmix => 'Downmix';
  String get downmixStandard => 'Standard (centre and surrounds -3 dB, no LFE)';
  String get downmixDialogue => 'Dialogue boost (centre +3 dB, the rest -3 dB)';
  String get downmixStandardShort => 'Standard';
  String get downmixDialogueShort => 'Dialogue boost';
  String downmixNone(int? channels) => channels == 1 ? 'Downmix: none (mono)' : 'Downmix: none (stereo)';
  String get downmixBed => 'Downmix: standard (the original under the voice)';
  String get downmixTip => 'How a 5.1 or 7.1 version becomes the stereo pair (or mono) a broadcast carries. Standard: the centre '
      '(dialogue) at -3 dB to both sides, the surrounds at -3 dB, the LFE (sub-bass effects) left out. Dialogue boost, for '
      'hard-of-hearing listeners: the centre 3 dB louder, everything else 3 dB softer. A limiter keeps the peaks under full scale, '
      'so it never clips.';
  String get downmixChanged => 'The downmix changed: measure the loudness again for its gain.';
  String get originalAgain => 'not used: off (no own version)';
  String get noOwnVersion => 'no own version';
  String get liveNeedsInt => "Choose the original's track for the first broadcast: the live mapping needs it.";
  String get colGain => 'Gain';
  String get colGainTip => "The gain that brings this version to the film's level (the original's loudness, measured with ffmpeg)";
  String gain(double? db) => db == null ? '-' : '${db.isNegative ? '' : '+'}${db.toStringAsFixed(1)} dB';
  String get measure => 'Measure the loudness';
  String get measureTip => "Each version's loudness as listeners hear it (EBU R128 with ffmpeg, one pass over the film: about a "
      'minute for a feature film)';
  String get measuring => 'Measuring the loudness (ffmpeg)...';
  String measuredLine(double? film) => film == null ? 'Measured.' : "Measured: the film's level ${film.toStringAsFixed(1)} LUFS.";
  String get notMeasured => 'Not measured: no gains.';
  String get noFfmpeg => 'ffmpeg is not on this laptop: the loudness cannot be measured (the versions play as the file has them).';
  String measureFailed(String why) => 'The loudness was not measured: $why';
  String get gains => "Even out the loudness (gains to the film's level)";
  String get gainsTip => "On: each version plays at the film's level (none louder than the film). Off: as the file has them.";
  String get colBroadcast => 'Broadcast';
  String get colVersion => 'Version';
  String get colTrack => 'Track';
  String get colName => 'Name';
  String get colInfo => 'Program info';
  String get colNameTip => "The broadcast's name on the receivers (Latin letters, offered to the kit profile)";
  String get colInfoTip => "The program info phones show (63 bytes, Greek fine): the track's own title when it says something, "
      "else the rules' words";
  String trackTitle(String t) => 'The title in the film: $t';
  String get autoNamesNote => 'Inclusia gets these names, program info and languages by itself when the film is loaded or armed '
      'and nothing plays (Settings > Inclusia); only the broadcasts that change restart.';
  String usb(List<int> ch) => 'USB ${ch.join('+')}';
  /// 0.54.2: a position's word on screen (the Original for INT, [slotWord]); the id stays in the files.
  String slot(String id) => slotWord(id);
  String role(String? r) => switch (r) {
        'original' => 'original version',
        'dub' => 'dub',
        'ad' => 'audio description',
        'hoh' => 'hard of hearing (clear dialogue)',
        'kids' => 'kids version',
        'easy' => 'easy to understand',
        'commentary' => 'commentary',
        'spoken' => 'spoken subtitles',
        null => 'none',
        _ => 'unknown',
      };
  String status(String s) => switch (s) {
        'ok' => 'sure',
        'fallback' => 'another version',
        'proposal' => 'probable',
        'guess' => 'a guess',
        'conflict' => 'conflict',
        'missing' => 'missing',
        'operator' => 'chosen',
        _ => s,
      };
  String how(String? h) => switch (h) {
        'ok' => 'decided by prepare_film',
        'operator' => 'chosen when the master was made',
        'proposal accepted' => 'a probable track accepted when the master was made',
        'fallback' => 'another version: the film has no own one',
        'filled from INT' => 'not used: the film has no own version (off)',
        null => 'not decided',
        _ => h,
      };
  String language(String? code, TrackRules? rules) => code == null ? 'language unknown' : '${rules?.nameEn(code) ?? code} ($code)';
  String get noTrack => 'none';
  String trackItem(String label, String role, String? lang) => '$label: $role${lang == null ? '' : ', $lang'}';
  String unplaced(List<String> list) => 'Not on a broadcast: ${list.join('; ')}';
  String get conflictsHeading => 'Conflicts: nothing here is routed by itself';
  String get notesHeading => 'Notes';
  String get prepareHeading => 'Make a master with these versions (PowerShell, in the repo folder)';
  String get copyCommand => 'Copy the command';
  String get commandCopied => 'The prepare_film command is on the clipboard.';
  String reasonsTip(List<String> r) => r.isEmpty ? 'No evidence' : r.join('\n');

  // the subtitles
  String get subtitlesHeading => 'Subtitles: one or none';
  String get subNone => 'None';
  String kind(String k) => switch (k) {
        'full' => 'full',
        'sdh' => 'SDH (deaf and hard of hearing)',
        'forced' => 'forced (foreign parts only)',
        'ad' => 'AD script',
        _ => k,
      };
  String source(String s) => s == 'embedded' ? 'in the film' : 'file';
  String get proposed => 'proposed';
  String get picture => 'picture: shown as authored';

  /// 0.49.0 (P15, rules 1.9): the text's language cannot be told for sure: its top candidates, to check.
  String textCandidates(List<(String, double)> c, TrackRules? rules) =>
      'the text reads like ${c.map((x) => '${rules?.nameEn(x.$1) ?? x.$1} ${(x.$2 * 100).round()} %').join(' or ')}: check its language';
  String get noSubtitles => 'The film has no subtitle tracks and no subtitle files next to it.';
  String why(SubtitleWhy w, String? film, String hall, TrackRules? rules) {
    final h = rules?.nameEn(hall) ?? hall, f = film == null ? '?' : (rules?.nameEn(film) ?? film);
    return switch (w) {
      SubtitleWhy.languageUnknown => "The film's language is not known: choose the subtitles.",
      SubtitleWhy.hallForced => 'The film is in $h: its forced $h subtitles for the parts in other languages.',
      SubtitleWhy.hallNone => 'The film is in $h: no subtitles.',
      SubtitleWhy.full => 'The film is in $f: full $h subtitles.',
      SubtitleWhy.sdh => 'The film is in $f and has no full $h subtitles: the $h SDH ones.',
      SubtitleWhy.forcedHall => 'The film is in $f and has only forced $h subtitles.',
      SubtitleWhy.forcedOwn => "No $h subtitles: the film's forced $f subtitles (the hall hears the original).",
      SubtitleWhy.noneForeign => 'The film is in $f and has no $h subtitles.',
    };
  }

  // the buttons
  String get confirm => 'Confirm';
  String get confirmTip => 'The versions, names and subtitles as shown are saved in the show file, confirmed';
  String confirmed(String film) => '$film: sound and subtitles confirmed';

  /// 0.56.2 (F03, the player's small part): this film is loaded: what applies now and what waits for the next film.
  /// [hallNow]: Inclusia takes the hall's line out during a film (0.57.0, its live line-out flag); headphones and phones
  /// always wait.
  String whenApplies({required bool hallNow}) => hallNow
      ? 'This film is loaded: the hall (Speaker, Mono/Stereo) changes now; headphones and phones change at the next film.'
      : 'This film is loaded: nothing changes while it plays; headphones, phones and the hall change at the next film.';
  String confirmedLoaded(String film, {required bool hallNow}) => '${confirmed(film)}. ${whenApplies(hallNow: hallNow)}';

  /// 0.57.0 (C, our 11-20 request): the film on the projector loaded again here with the new sound.
  String get applyNow => 'Apply now';
  String get applyNowTip => 'Confirm what is shown here and load this film again at its place with it: the hall and the '
      'phones lose sound for about 2-3 s';
  String get applyNowNothing => 'Nothing to apply: the film already plays with this sound. Change something first.';
  String get applyNowTitle => 'Apply the new sound now?';
  String applyNowBody(String film, String at) => '$film stops for a moment and plays on from $at with the new sound, '
      'versions and names. The hall and the phones lose sound for about 2-3 s; the picture is black meanwhile.';
  String get applyNowYes => 'Apply now';
  String applyNowDone(String film) => '$film: loaded again at its place with the new sound.';
  String get checkFilm => 'Check film';
  String get checkFilmTip => "media's check of the file against the delivery specification v1.2, in Greek and English";

  // ---- the check report ---------------------------------------------------------------------------

  String checkTitle(String film) => 'Check film: $film';
  String get reportGreek => 'Ελληνικά';
  String get reportEnglish => 'English';
  String get reportBoth => 'Both';
  String reportResult(bool ready, int errors, int warnings) =>
      ready ? 'Ready to send ($warnings remark(s))' : 'Needs fixing: $errors point(s) marked X, $warnings remark(s)';
  String get copyReport => 'Copy';
  String get reportCopied => 'The report is on the clipboard.';
  String get close => 'Close';

  // ---- the Film tab, the playlist, the profile -------------------------------------------------------

  String get button => 'Sound and languages';
  String get buttonTip => "The film's sound versions, the broadcast names and the subtitles, proposed from the film: check and confirm";
  String get saveFirst => 'Save or cancel the changes first: Sound and languages writes the item itself';
  String get open => 'Open...';
  String get stateNone => 'not read';
  String get stateProposed => 'to confirm';
  String stateConflicts(int n) => n == 1 ? '1 conflict' : '$n conflicts';
  String get stateConfirmed => 'confirmed';
  String get stateLive => 'plays live';
  String statePhones(int n) => n == 1 ? '1 version to the phones only' : '$n versions to the phones only';
  String get stateChanged => 'the film changed';
  String addedRead(int n) => n == 1
      ? "the film's sound and subtitles proposed: check and confirm them in Sound and languages"
      : "$n films' sound and subtitles proposed: check and confirm each in Sound and languages";
  String get addedNotRead => 'a film is on the projector: the new films are read later (Sound and languages, or the pre-show checks)';
  String get applyWhat => "Sound and languages proposed";
  String namesFromFilm(String film) => 'Names from $film';
  String get namesFromFilmTip => "The selected film's broadcast names (Sound and languages) into this profile's broadcasts on their USB "
      'channels (and its phone-only versions into the phone-only streams); save to keep them';
  String get namesFromFilmNone => 'The selected film has no broadcast names yet: open Sound and languages first';
  String namesFilled(int n) => '$n broadcast name(s) filled in from the film: check them and save';

  // ---- 0.49.0 (P15, item 15): Listen per version ------------------------------------------------------------
  String get listen => 'Listen';
  String listenTip(String version) => 'Listen to $version on this laptop (the source viewer in the Preview panel); never on '
      'Inclusia or the projector';
  String get listenStop => 'Stop listening';
  String get listenNotHere => 'Not from the film itself (a separate sound file): open that file to listen';
  String get listenNoSound => "This laptop has no sound output apart from Inclusia's card: listening is not possible";

  // ---- 0.51.0 (P17, ADR-0036): the Sound switch per version ---------------------------------------------------
  String get colSound => 'Sound';
  String get colSoundTip => 'Auto, Mono or Stereo for each version, chosen before the film starts (never during it). Auto: stereo '
      "when the version's track is stereo and there is room; each row says what it became and why.";
  String soundChoice(SoundSwitch v) => switch (v) {
        SoundSwitch.auto => 'Auto',
        SoundSwitch.mono => 'Mono',
        SoundSwitch.stereo => 'Stereo',
      };
  String soundShort(SoundSwitch v) => soundChoice(v);
}
