// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Settings window's words (0.20.0, P11i; the design notes of the player "Version 0.20.0 (P11i)"). English
/// here, Greek in [SettingsTextEl] (settings_strings_el.dart: every member overridden;
/// test/settings_window_test.dart checks it). The settings that were in the old dialogs keep their
/// words in AppStrings (the language, the skins, show mode, OSC in, the show's fields).
library;

import 'package:player_core/player_core.dart' show HallPairWay, LaptopEncoderMode, ReportOrigin, hallPairSharedTested;

import '../features/settings/settings_model.dart';

class SettingsText {
  const SettingsText();

  String get title => 'Settings';
  String get gearTip => 'Settings: the laptop and the show file';

  String groupName(SettingsGroup g) => switch (g) {
        SettingsGroup.general => 'You and this laptop',
        SettingsGroup.guests => 'Languages for guests',
        SettingsGroup.venues => 'Halls',
        SettingsGroup.projector => 'Picture and projector',
        SettingsGroup.audio => 'Sound',
        SettingsGroup.kit => 'Inclusia',
        SettingsGroup.playback => 'Playing films',
        SettingsGroup.showDay => "The day's programme",
        SettingsGroup.preShow => 'Before each film',
        SettingsGroup.files => 'Files',
        SettingsGroup.keyboard => 'Keys',
      };

  String groupHint(SettingsGroup g) => switch (g) {
        SettingsGroup.general => "The show's title, the language and the look of this screen, the confidence monitor, show mode.",
        SettingsGroup.guests => 'The festival plan: which languages go to the headphones, in order, and what the speaker plays. Every new film follows it.',
        SettingsGroup.venues => "The halls this laptop knows: each one's projector, sound, Inclusia and house rules; which one this show uses.",
        SettingsGroup.projector => 'The projector display, the picture when nothing plays, PJLink over the network.',
        SettingsGroup.audio => "The hall's sound through Inclusia's card, and the laptop's own output for the previews.",
        SettingsGroup.kit => "EcoFrames Inclusia Hub: its address, the sync lead T, the PIN.",
        SettingsGroup.playback => 'How new films, split films and intermissions start out; Auto-play all.',
        SettingsGroup.showDay => 'The time zone, the timed starts, the pre-show checks, the remote control.',
        SettingsGroup.preShow => 'The templates of what plays before a film (music, slides, announcements, trailers, prompts), timed back from its start.',
        SettingsGroup.files => 'Where the player keeps its files. Read only: the buttons open them.',
        SettingsGroup.keyboard => "Every key, as on the F1 sheet. Read only.",
      };

  /// The group list for a screen reader.
  String get groupsLabel => 'Settings groups. Up and Down choose a group, Tab goes into it.';
  String groupRow(String name, int n, int of, {required bool changed, required bool problem}) =>
      '$name, group $n of $of${changed ? ', changed' : ''}${problem ? ', something to fix' : ''}';

  String get homeLaptop => 'Laptop';
  String get homeShow => 'Show file';
  String get homeLaptopTip => 'Kept on this laptop (workspace.json in the state folder), for every show';
  String get homeShowTip => 'Kept in the show file: it travels with the show to another laptop';
  String get legend => 'Each setting says where it is kept: Laptop (this computer, every show) or Show file (saved '
      'with the show, on any laptop that opens it).';
  String get noShow => "No show file is open: the show file's settings show a new show's values and cannot change. "
      'Ctrl+O opens a show, Ctrl+N makes one.';
  String get noEditor => "The show file's settings cannot be changed here.";
  String showUnreadable(String problems) => "The show file's settings could not be read: $problems";

  String get changedMark => 'changed';
  String get problemMark => 'to fix';
  String resetGroup(String group) => 'Reset $group';
  String get resetTip => "This group's settings back to their defaults (written at Save; the show's title stays)";
  String get keysHint => 'Up and Down: groups. Tab: into the group. Ctrl+S saves, Esc cancels. B is BLACKOUT outside '
      'the text fields.';
  String get saved => 'Settings saved.';
  String get savedNothing => 'Nothing changed.';
  String get notHere => 'Not available here.';

  // ---- General ----------------------------------------------------------------------------------

  // 0.49.0 (item 31, fix 6): the section headings in sentence case; the Settings window makes them capitals
  String get thisShow => 'This show';
  String get monitorHeading => 'Confidence monitor';
  String get monitorHint => "The small picture of what the projector shows, in the Preview panel. M turns it on and off at "
      "any time; the player turns it off by itself when the projector's frames drop.";
  String get monitorOff => 'Off when the player starts (M turns it on)';
  String get monitorOn => 'On when the player starts';

  // ---- Projector --------------------------------------------------------------------------------

  String get displayHeading => 'The projector display';
  String get idleHeading => 'When nothing plays';
  String get epsonHeading => "The festival's projector: Epson EB-L530U";

  // 0.44.0 (P12m): the festival's look on the player's slides
  String get lookHeading => "The slides' look";
  String get lookHint => "The festival's own look on the slides the player makes (the holding slide, the intermission slide): "
      "a logo, colours, a background picture; the Greek and English words stay. An empty field takes the venue's, else the "
      "player's own. The words stay readable: the picture lies under a scrim, and a text colour too close to the background "
      "becomes white or black.";
  String get lookVenueHint => "The festival's look on the player's slides in this hall: a logo, colours, a background picture. "
      "A show's own look wins, field by field; empty = the player's own.";
  String get lookLogo => 'Logo';
  String get lookLogoHint => 'PNG (its transparency kept) or JPG, at the top left, the venue\'s name after it';
  String get lookPicture => 'Background picture';
  String get lookPictureHint => 'PNG or JPG filling the slide (cropped to fit), under a scrim of the background colour';
  String get lookNone => "None: the player's own";
  String lookFromVenue(String what) => "From the venue: $what";
  String get lookBackground => 'Background colour';
  String get lookText => 'Text colour';
  String get lookColourHint => "#RRGGBB, for example #0B3D2E; empty = the venue's, else the player's";
  String get lookAccent => 'Lines colour';
  String get lookAccentHint => 'The lines under the title and above the phones line (#RRGGBB)';
  String get lookScrim => 'Scrim over the picture (%)';
  String get lookScrimHint => '0..90, empty = 60; made stronger by itself when the words need it';
  String lookTextReplaced(String was, String now) => 'The text colour $was is hard to read on this background: the slides use $now';
  String get lookPreview => 'Preview';
  String get lookPreviewTitle => "The slides with this look";
  String get lookPreviewNote => 'As the projector will show them. On the intermission slide mpv draws "Back at" and the '
      'countdown in the middle band (also over an intermission\'s own picture).';
  String lookPreviewFailed(String why) => 'The preview could not be made: $why';
  String get lookPreviewHolding => 'The holding slide';
  String get lookPreviewIntermission => 'The intermission slide';
  List<String> get epsonNotes => const [
        'PJLink works with it: power, the input, AV mute, the laser hours and the errors (port 4352).',
        'On the projector: Network > Network Settings, then Standby Mode = Communication On, so it answers when off.',
        "A PJLink password set on the projector goes in the password field above; empty = authentication off.",
        "ESC/VP.net (Epson's own control) is on the Later list: nothing is built for it yet.",
      ];

  // ---- Audio ------------------------------------------------------------------------------------

  String get hallHeading => "The hall's sound (Inclusia's card, or the hall output without it)";
  /// 0.43.0: the hint under the Hall output list.
  /// 0.45.0 (P12n): the venue's level under the hall output (from the venue [name]).
  String levelFromVenue(String name) => "From the venue $name (Settings > Halls > Edit, the hall's sound); Inclusia's card never takes it.";
  String get hallOutputHint => "Without Inclusia's card every sound goes here, the films, the music, the announcements and the sound check (the laptop's headphone jack, HDMI to "
      'the projector or receiver, a USB sound card): stereo, or 5.1 / 7.1 when Windows mixes that for the device (Sound > '
      'Configure). Automatic switches to Inclusia between films when its card is connected.';
  String hubDevice(String? device) => device == null
      ? "The card: found by its name and USB ID at every start (the show file names no device)."
      : 'The card: the show file names the device $device.';
  String get laptopHeading => "The laptop's own sound";
  String get laptopOutput => 'The laptop output for the source viewer and the previews';
  String get laptopOutputHint => 'The source viewer and the Radio / Music panel\'s laptop player. Never Inclusia\'s card: '
      'the audience never hears a preview.';
  String get laptopAuto => 'Chosen by itself (headphones first, then speakers)';
  String laptopMissing(String name) => '$name (not there now: chosen by itself until it is)';
  String get laptopLookAgain => 'Look again';
  String get laptopNone => "No laptop output found besides Inclusia's card: the previews stay silent.";
  String get soundCheckHeading => "The sound check's level";
  String get soundCheckFixed => "Fixed at the cinema's reference level, so the hall is set the same way every time: the "
      "hall's volume is turned on the amplifier, not here.";

  // ---- Kit --------------------------------------------------------------------------------------

  String get kitHeading => 'Inclusia';
  // 0.57.1 (I)
  String get idleChannels => 'Idle channels play their ident';
  // 0.57.3 (P): every channel the film does not use, all the time
  String get idleChannelsHint => 'Every channel the film does not use stays on air with a fixed name (a later film\'s, else the '
      "hall's language and a role, as EL - DUB) and plays quiet music with its channel voice every 20 s, during films and between them, "
      "so staff can set up headsets at any time. Never on the hall's speakers. Off: such channels stay silent.";
  // 0.57.3 (Q2)
  String get displayRate => "Match the projector display's rate to each film";
  String get displayRateHint => "Before each film (never during one) the projector's display goes to the film's rate: 25 fps "
      'at 50 Hz, 24 at 24 (or 48), 23.976 at 23.976, 29.97 and 30 at 59.94 or 60. The projector shows black for 1 to 3 s '
      "while it follows. Cards and spots under a minute take the next film's rate. At the end the display's own rate comes "
      'back. Off: the player never changes it.';
  // 0.57.4 (T)
  String get holdingIdents => 'Test sound on the holding picture';
  String get holdingIdentsHint => 'The channels the next film uses play their test sound under the holding picture too. It '
      "stops for a few seconds whenever the next film's names go to Inclusia, which needs silence. Never on the hall's "
      'speakers. Off: the holding picture is silent.';
  // 0.57.2 (N)
  String get quietRestart => 'Names may restart every broadcast between films';
  String get quietRestartHint => "When Inclusia's profile differs in more than the names, the next film's names still go "
      "between films, but only with no film loaded or playing and no sound on Inclusia's USB: every broadcast restarts "
      'for a few seconds. Off: they wait (apply them by hand in Profiles).';
  String get autoNames => 'Broadcast names follow each film';
  String get autoNamesHint => "Between films (a film loaded or armed, nothing playing), its confirmed versions' names, program "
      'info and language go to Inclusia; only the broadcasts that change restart, for a few seconds. Never during a film '
      'or an intermission.';
  // 0.46.2 (P12s)
  String get noProfileWrite => "Do not write Inclusia's profile (rehearsals and tests)";
  String get noProfileWriteHint => "Off in a festival show. On: when a film is cued, its names, program info, languages and film audio plan are not "
      "sent to Inclusia, so a test show with this kit address leaves the kit's own profile as it is. The player says so once per film.";
  // 0.30.0 (P11v, ADR-0023 plan B)
  String get laptopEncoder => 'The laptop encodes the phone streams the hub cannot';
  String get laptopEncoderHint => "Plan B: the phone streams after the hub's own four come from this laptop, encoded at 128 "
      'kbit/s from exactly the sound mpv sends to the USB card. Needs the patched mpv with the tap and an Inclusia that '
      "takes laptop frames (and the kit's PIN on a closed network). Automatic: on by itself, between films, when "
      'Inclusia says it is short (its load, or a stream waiting for the laptop). Never: the hub encodes every stream '
      'itself. Starts between films (mpv may restart once).';
  // 0.40.0 (P12g, ADR-0028 point 6)
  String laptopEncoderMode(LaptopEncoderMode m) => switch (m) {
        LaptopEncoderMode.auto => 'Automatic (when Inclusia is short)',
        LaptopEncoderMode.always => 'Always',
        LaptopEncoderMode.never => 'Never',
      };
  // 0.31.0 (P11w, ADR-0025): the film audio plan's settings
  String get phoneQuality => 'Phone streams quality';
  String get phoneQualityHint => "Sent to Inclusia with each film's plan, between films. Automatic: by how many streams Inclusia "
      'encodes itself (128 kbit/s up to 4, 96 up to 6, 64 up to 8; the laptop encodes its streams at 128). A number forces it '
      'for every phone stream (a hall with little Wi-Fi airtime, a listening test).';
  String get phoneQualityAuto => 'Automatic (by the number of streams)';
  String get hubEncodeMax => 'Phone streams Inclusia encodes itself';
  String get hubEncodeMaxHint => 'With the laptop encoder on: Inclusia encodes this many phone streams (the broadcasts first), the '
      'laptop the rest. Without it the player asks Inclusia to encode every stream of the film (at most 8). Sent between films.';
  String get hubEncodeMaxDefault => "Inclusia's own (4 today)";
  // 0.53.0 (P20): the hall's line out (the hall row)
  String get hallLineHeading => "The hall's line out";
  String get hallLineHint => "The hall's speakers on Inclusia's line out (its DAC): with each film's names, between films, the line out "
      "takes the film's hall version, its Original (USB 1, or the pair USB 1+2), as a stereo pair or one channel. Only an "
      'Inclusia with a line out; in show mode only an Inclusia that takes the film audio plan; never during a film.';
  String get hallLineFollow => "The line out follows each film's hall version";
  // 0.54.0 (P24, our cards of 2026-11-09): the hall's own stereo pair on the 16-channel card
  String get hallPair => "The hall's line out (16-channel card)";
  String hallPairWay(HallPairWay w) => switch (w) {
        HallPairWay.shared => 'Its own stereo pair, USB 1+2, shared with Auracast 1 (15 versions)',
        HallPairWay.copy => 'Fallback: its own stereo pair, USB 1+2, and a mono copy for Auracast 1 on USB 3 (14 versions)',
        HallPairWay.none => 'The Auracast channel 1 feed (mono, USB 1; 16 versions)',
      };
  String hallPairDefaultLabel(HallPairWay w, {bool byFilms = false}) =>
      'Default: ${hallPairWay(w)}${byFilms ? " (this show's films are made for it)" : ''}';
  String get hallPairHint => "The film's Original in stereo on USB 1+2 for the hall's speakers. "
      '${hallPairSharedTested ? '' : 'The bench tests the shared pair before a show uses it; until then the copy is the fallback. '}'
      "Inclusia's routes follow between films, outside show mode only: choose before show mode, and confirm the films "
      'made for another layout again in Sound and languages.';
  String get hallLineFollowHint => "Off: the player leaves Inclusia's line out as its profile has it.";
  String get hallLineMono => 'Mono PA';
  String get hallLineMonoHint => "Both sides play the pair's mix (left + right at -6 dB), for a hall with one speaker or a mono amplifier.";
  String get hallLineLevel => 'Line out level';
  String get hallLineLevelHint => "Below the DAC's full scale (2.1 V RMS), written with each film's hall version.";
  String get hallLineLevelBuild => "Inclusia's own (-6 dB)";
  // 0.27.0 (P11s, ADR-0022): names from each film's languages.
  String get namesHeading => 'Broadcast names';
  // 0.56.5 (F16, our card of 2026-11-18): today's names (our rule of 2026-11-13, 0.54.2): no venue word
  String get namesHint => "Each version's Broadcast Name is its language code and its role (EL - ORIG, EN - DUB, EL - AD; an "
      'original without a language: ORIG) and its program info its language and role in that language (English · '
      'original, Ελληνικά · ακουστική περιγραφή); a film can keep its own names in Sound and languages.';
  String get venue => 'Venue (not used in the Broadcast Names since 0.54.2)';
  String get venueHint => 'Kept for older show files: the names are the language code and the role (EL - ORIG), with no venue word.';
  String get festivalLanguage => "Festival's language";
  String get festivalLanguageHint => 'The words of the program info for a language without words of its own (Japanese '
      'in a Greek festival: Ιαπωνικά · μεταγλώττιση).';
  String get festivalLanguageDefault => 'The rules\' default (Greek)';
  String festivalLanguageName(String code) => switch (code) {
        'ell' => 'Greek',
        'eng' => 'English',
        'spa' => 'Spanish',
        'fra' => 'French',
        'deu' => 'German',
        'ita' => 'Italian',
        'por' => 'Portuguese',
        _ => code,
      };
  String get pinHeading => "Inclusia's PIN";
  String get pinGiven => 'Given this run: the changes from the laptop use it. It is never written to the disk.';
  String get pinNotGiven => 'Not given: the player asks for it when Inclusia needs it, and never writes it to the disk.';
  String get forgetPin => 'Forget the PIN';
  String get forgetPinTip => 'At once: the next change that needs it asks again';
  String get pinForgotten => 'Forgotten: the next change that needs it asks again.';
  String get lightsHeading => 'Lights';
  String get lightsLater => "Later: the hall's lights from Inclusia (ADR-0018, proposed) wait for the owner's decision. "
      'Nothing to set yet.';

  // ---- Playback ---------------------------------------------------------------------------------

  String get newFilmsHeading => 'New films';
  String get newFilmsEnd => 'New films end with';
  String get newFilmsEndHint => 'Films added to the playlist (Insert, a drop). Each item keeps its own end action.';
  String get autoPlayHeading => 'Auto-play all';
  String get autoPlayHint => 'Every film then the next one, but the last item and a film before a timed start. It '
      'changes the open show at once, not at Save; Ctrl+Z undoes it.';
  String get splitHeading => 'A film split in two (SPLIT HERE)';
  String get splitHint => "The split dialog's values at the start; each split can change them.";
  String get intermissionHeading => 'A new intermission';
  String get intermissionHint => 'The playlist\'s Intermission button, SPLIT HERE and INTERMISSION NOW start with these.';

  // ---- Show day ---------------------------------------------------------------------------------

  String get timeZoneHeading => 'Time zone';
  String timeZoneLine(String zone) => "$zone: the festival's time. The timed starts and the show day use it whatever "
      "the laptop's own zone is; the check below says whether the laptop is on it too.";
  String get timedHeading => 'Timed starts';
  String get checksHeading => 'Pre-show checks';
  // 0.45.1 (P12o): the day report's header
  String get reportHeading => 'The day report';
  String get reportHint => 'The report of each show day (show-YYYY-MM-DD.html next to the log, made when the player quits or by '
      '"Write the show report and open it") names in its header where it was made. Choose what it names, to share a report '
      "without the laptop's name.";
  String reportOriginLabel(ReportOrigin o) => switch (o) {
        ReportOrigin.computer => "The laptop's computer name (as before)",
        ReportOrigin.venue => "The venue's name (the show's venue)",
        ReportOrigin.name => "A name you type (the festival's)",
        ReportOrigin.none => 'Nothing',
      };
  String get reportNameLabel => 'The name in the header';
  String get reportNameHint => 'For example: EcoFrames 2026, Cine Aegli. Empty = nothing.';
  String get runChecks => 'Run the checks';
  String get openChecks => 'Open the checks';
  String get checksNotRun => 'Not run yet.';

  // ---- Folders and files ------------------------------------------------------------------------

  String get stateFolder => 'The state folder';
  String get stateFolderHint => "The laptop's settings, the logs, the imported skins, the music list and the caches. "
      "Fixed: the user's local application data.";
  String get logsFolder => 'Logs and reports';
  String get logsFolderHint => 'show-YYYY-MM-DD.jsonl (the show log) and its report (.html and .csv, Ctrl+R) side by side.';
  String get showFile => 'The show file';
  String get showFileNone => 'none open';
  String get musicList => 'The station list (Radio / Music)';
  String get musicListHint => 'Every entry needs its licence; Reload in the panel reads it again.';
  String get openFolder => 'Open folder';
  String get editFile => 'Edit';

  // ---- Keyboard ---------------------------------------------------------------------------------

  String get keySearch => 'Search the keys';
  String get keySearchHint => 'a key (Ctrl+E) or what it does (blackout)';
  String get keyNoMatch => 'No key matches.';
  String keyCount(int n, int of) => n == of ? '$of keys' : '$n of $of keys';
  String get keyColumn => 'Key';
  String get keyWhat => 'What it does';
}
