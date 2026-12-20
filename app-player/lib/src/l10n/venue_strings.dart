// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The venues' words (0.32.0, P11x; ADR-0027 point 1): Settings > Halls, the venue editor, the
/// import's diff, the operator line. English here, Greek in [VenueTextEl] (venue_strings_el.dart: every
/// member overridden; test/venue_settings_test.dart checks it).
library;

import 'package:player_core/player_core.dart';

class VenueText {
  const VenueText();

  // ---- Settings > Halls ----------------------------------------------------------------------------

  String get noLibrary => 'The venue library is not available here.';
  String get thisShowHeading => 'This show';
  String get thisShowHint => "The hall this show plays in. The venue gives the show its projector, Inclusia, T and house rules "
      'wherever the show file does not set them itself.';
  String get noVenue => "No venue: the show file's own settings";
  String useLabel(String name, String place) => place.isEmpty ? name : '$name  ·  $place';
  String missing(String id) => 'The show names the venue "$id", which this laptop does not have: the show file\'s own settings '
      'are used. Import its file below, or choose another venue.';
  String gives(String what) => 'This venue gives: ${what.isEmpty ? 'nothing yet (edit it below)' : what}.';
  String get switchAtSave => 'The venue changes at Save; the pre-show checks then run again.';
  String get precedence => 'Which value counts: a value the show file sets itself, then the venue\'s, then this laptop\'s '
      'defaults. The show file is never rewritten with the venue\'s values.';
  String get libraryHeading => 'Venues on this laptop';
  String libraryHint(String dir) => 'Kept in $dir (one file per venue). Passwords stay in this laptop\'s protected settings, never '
      'in a venue file. Changes here are made at once.';
  String get newVenue => 'New venue';
  String get importVenue => 'Import a venue file';
  String get empty => 'No venue yet. New venue makes one; Import reads a venue file from another laptop.';
  String badFile(String file, String problems) => 'Not used: $file ($problems)';
  String get secretsUnreadable => "This laptop's protected settings for the venues could not be opened (another Windows user's "
      'copy?): type the PJLink passwords again in each venue.';
  String givesDisplay(int n) => 'display $n';
  String givesLag(int ms) => 'projector lag $ms ms';
  String givesPjlink(String host) => 'PJLink $host';
  String givesKit(String url) => 'Inclusia $url';
  String givesT(int ms) => 'T $ms ms';
  String givesNames(String word) => 'broadcast names "$word ..."';
  String givesProfile(String name) => 'Inclusia profile "$name"';
  String givesIntermission(int min) => 'intermissions of $min min';
  String get givesWalkIn => 'the walk-in picture';
  String get inUse => 'THIS SHOW';
  String get passwordKept => 'PJLink password kept on this laptop';
  String get edit => 'Edit';
  String get duplicate => 'Duplicate';
  String get export => 'Export';
  String get delete => 'Delete';
  String saved(String name) => 'Venue "$name" saved.';
  String copyName(String name) => '$name (copy)';
  String duplicated(String name) => 'Venue "$name" made (a copy).';
  String exported(String name, String path) => 'Venue "$name" exported to $path (without its password).';
  String notWritten(String why) => 'Not written: $why';
  String deleteTitle(String name) => 'Delete the venue "$name"?';
  String deleteBody(String dir) => 'Its file moves to $dir\\deleted (it can be imported again from there); its password is '
      'forgotten. Shows that name it then use their own settings.';
  String deleted(String name) => 'Venue "$name" deleted.';
  String get importRefused => 'This venue file cannot be used';
  String importSame(String name) => 'Venue "$name" is already in the library: nothing changed.';
  String imported(String name) => 'Venue "$name" imported.';
  String replaced(String name) => 'Venue "$name" replaced by the file.';
  String get venueFiles => 'Venue files';

  // ---- the import's diff --------------------------------------------------------------------------

  String importTitle(String name) => 'Import "$name": it differs from this laptop\'s';
  String importLead(String name, int n) => 'This laptop already has "$name". $n ${n == 1 ? 'setting differs' : 'settings differ'}: '
      'Replace takes the file\'s, Keep both adds the file as another venue, Cancel changes nothing.';
  String get diffKey => 'Setting';
  String get diffLibrary => 'On this laptop';
  String get diffFile => 'In the file';
  String get diffNone => '(none)';
  String get importSecrets => "The file has a PJLink password: it goes to this laptop's protected settings, not into the venue file.";
  String get keepBoth => 'Keep both';
  String get replace => 'Replace';

  // ---- the editor ---------------------------------------------------------------------------------

  String get newTitle => 'New venue';
  String get editTitle => 'Edit venue';
  String get saveVenue => 'Save venue';
  String idTaken(String id) => 'id: "$id" is another venue\'s; choose another';
  String get hallHeading => 'The hall';
  String get hallHint => 'A name for the operator, an id for the files (it never changes).';
  String get name => 'Name';
  String get id => 'Id';
  String get idHint => 'Lowercase letters, digits, - and _; the file is <id>.venue.json; show files name it';
  String get place => 'Address or city';
  String get notes => 'Notes for the operator';
  String get projectorHeading => 'Projector';
  String get display => 'Display';
  String get displayHint => '0 = the first display; empty = the player chooses';
  String get lag => 'Projector lag (ms)';
  String get lagHint => "The projector's own picture delay, 0..500 (the sync test measures it)";
  String get resolution => 'Resolution';
  String get aspect => 'Aspect';
  String get colourMode => 'Colour mode';
  String get input => 'Input';
  String get passwordHint => "Kept in this laptop's protected settings, never in the venue file or a show file";
  String get screenHeading => 'Screen';
  String get ratio => 'Screen ratio';
  String get ratioHint => 'Applied: every picture stays inside the screen (1.85 flat, 2.39 scope, 1.78 16:9); empty = the whole projector picture';
  String get masking => 'Masking';
  String get scopeMode => 'Scope films';
  String get soundHeading => "The hall's sound";
  String get pa => 'Sound system';
  String paName(PaKind k) => switch (k) {
        PaKind.unknown => 'not known',
        PaKind.analogue => 'analogue mixer or amplifier',
        PaKind.digitalMixer => 'digital mixer',
        PaKind.cinemaProcessor => 'cinema processor',
        PaKind.kitSpeaker => "Inclusia's speaker output",
      };
  String get gain => 'Sound level of the hall output (dB)';
  String get reference => 'Reference level';
  String get referenceHint => 'What gives the right loudness here (e.g. "mixer channels 3-4 at 0 dB, master at -6")';
  String get outputsHeading => 'Lights and sound control';
  String get outputsHint => 'How this hall\'s lights and sound processor will be driven. Recorded now; the player drives them in '
      'a later version: until then they are run by hand, and the pre-show checks say "not tested in this hall yet".';
  String get lightsVia => 'Lights';
  String lightsName(LightsVia v) => switch (v) {
        LightsVia.none => 'none (a wall switch)',
        LightsVia.prompt => 'by hand, with a banner',
        LightsVia.oscDesk => 'lighting desk (OSC)',
        LightsVia.sacn => 'sACN (house channels)',
        LightsVia.artnet => 'Art-Net (house channels)',
        LightsVia.usbDmx => 'USB-DMX widget',
        LightsVia.shelly => 'Shelly lamps',
        LightsVia.homeAssistant => 'Home Assistant',
        LightsVia.hue => 'Hue bridge',
        LightsVia.kit => 'Inclusia (ADR-0018)',
      };
  String get soundVia => 'Sound processor';
  String soundName(SoundVia v) => switch (v) {
        SoundVia.none => 'none (by hand)',
        SoundVia.companion => 'Bitfocus Companion (OSC)',
        SoundVia.dolbyCp => 'Dolby CP650-950',
        SoundVia.datasat => 'Datasat',
        SoundVia.usl => 'USL JSD-100',
        SoundVia.qsys => 'Q-SYS',
        SoundVia.x32 => 'Behringer X32',
        SoundVia.yamahaRcp => 'Yamaha (RCP)',
      };
  String get kitHeading => 'Inclusia';
  String get presentation => 'Sync lead T (ms)';
  String get presentationHint => 'T for this hall until Inclusia reports its own, 0..2000';
  String get namesVenue => 'Broadcast names start with';
  String get namesVenueHint => 'e.g. Aegli: "Aegli EL", "Aegli EN"; empty = the rules\' word (Cinema)';
  String get hubProfile => 'Inclusia profile';
  String get hubProfileHint => 'The profile this hall expects, by name; the pre-show checks compare it';
  String cueTargets(List<String> names) => 'cue targets: ${names.join(', ')}';
  String get houseHeading => 'House rules';
  String get intermissionMin => 'Intermission (min)';
  String get intermissionMinHint => "A new intermission's length here (over the laptop's setting), 1..120";
  String get walkIn => 'Walk-in picture';
  String get walkInHint => "The holding picture while the audience comes in (a path; relative = in the venues folder)";
  String get contactsHeading => 'Contacts';
  String get contacts => 'One per line';
  String get contactsHint => 'role; name; phone; email';
  String get measuredHeading => 'Measured';
  String get measuredHint => 'When each value was measured in this hall (YYYY-MM-DD); a changed lag or T is dated today.';
  String get measuredLag => 'Projector lag';
  String get measuredT => 'T';
  String get measuredLights => 'Lights';
  String get measuredSound => 'Sound';

  // ---- the operator line --------------------------------------------------------------------------

  String operatorVenue(String name, {required bool found}) => found ? 'Venue: $name' : 'Venue: $name (not on this laptop)';

  // ---- 0.45.0 (P12n): what the venue applies ----------------------------------------------------------

  String get gainHint => "Applied to the hall output (no Inclusia), -60..20 dB: every sound. Never to Inclusia's card: the phones and "
      'Auracast keep their own loudness.';
  String get maskingHint => 'none, fixed, variable, or a shape (fixed masking at it): the pictures stay inside';
  String get scopeHint => 'A film wider than the screen: letterbox (the whole picture) or crop (the sides cut, the full height)';
  String get aspectHint => "The projector's picture: 16:9, 16:10, 17:9, 4:3; empty = the laptop's output";
  String get inputHint => 'Sent by PJLink when a film is cued or a timed start arms: 31 (DIGITAL 1, usually HDMI 1) or HDMI1, VGA, LAN';
  String inputNow(String? code, String typed) =>
      code == null ? '"$typed" is not a PJLink input: a note only' : 'PJLink input $code (${PjlinkInput(code).label})';
  String get noteHint => 'A note: set it on the projector by hand';
  String get values => 'Values';
  String get fitPreview => 'How the pictures sit on the projector (a flat film 1.85, a scope film 2.39)';
  String get fitFlat => 'flat';
  String get fitScope => 'scope';
  String choiceLabel(String field, String v) => switch ((field, v)) {
        ('screen.ratio', '1.85') => '1.85 (flat)',
        ('screen.ratio', '2.39') => '2.39 (scope)',
        ('screen.ratio', '1.78') => '1.78 (16:9)',
        ('screen.ratio', '1.90') => '1.90 (DCI full)',
        ('screen.ratio', '1.33') => '1.33 (4:3)',
        ('screen.masking', 'none') => 'none (no masking)',
        ('screen.masking', 'fixed') => "fixed (at the screen's shape)",
        ('screen.masking', 'variable') => 'variable (moved for each film)',
        ('screen.scope_mode', 'letterbox') => 'letterbox (the whole picture)',
        ('screen.scope_mode', 'crop') => 'crop (the sides cut)',
        ('projector.aspect', '') => "auto (the laptop's output)",
        _ => v,
      };
}
