// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Every string of the operator screen, in one place (the design notes of the player "Languages"): English
/// here, Greek in [AppStringsEl] (strings_el.dart: the same members, every one overridden; a test
/// checks that). The language is chosen in Settings and remembered; the default follows Windows.
///
/// Messages from player_core (alarms, refusals, the checks, the scheduler's notes) carry a
/// language-neutral code: [msg] shows them in this language (English: the core's own text; Greek:
/// el_messages.dart, el_checks.dart, el_projector.dart by code, English for a code without one).
library;

import 'package:flutter/widgets.dart' show Locale;
import 'package:player_core/player_core.dart';

import '../features/playback/timeline_bar.dart';
import '../theme/skin.dart';
import '../theme/skin_check.dart';
import '../ui/chips.dart';
import '../workspace/layout.dart';
import '../workspace/workspace.dart' show UserLevel;
import '../workspace/workspace_keys.dart' show WorkspaceIntent;
import 'kit_strings.dart';
import 'p17_strings.dart';
import 'part_c_strings.dart';
import 'settings_strings.dart';
import 'lights_strings.dart';
import 'programme_strings.dart';
import 'captions_strings.dart';
import 'dcp_strings.dart';
import 'sound_strings.dart';
import 'card_strings.dart';
import 'venue_strings.dart';
import 'playlist_strings.dart';
import 'projector_find_strings.dart';
import 'day_strings.dart';
import 'tracks_strings.dart';
import 'usability_strings.dart';
import 'help_strings.dart';
import 'spoken_strings.dart';
import 'voice_strings.dart';

class AppStrings {
  const AppStrings();

  // ---- the language (P6) --------------------------------------------------------------------------

  /// `en` or `el`: the show log's `lang`, the report's.
  String get code => 'en';
  Locale get locale => const Locale('en');

  /// A core message in this language.
  String msg(Msg m) => m.en;

  /// A message from the show log (its `msg`: code and values) in this language; [en] when none.
  String msgJson(Object? json, String en) {
    final m = Msg.fromJson(json);
    return m == null ? en : msg(m);
  }

  /// Capitals as this language prints them (Greek: no accents; [printCaps]).
  String caps(String s) => printCaps(s);

  /// A number with [digits] decimals as this language writes it in sentences (Greek: a comma).
  String dec(num v, int digits) => v.toStringAsFixed(digits);

  /// "Thu 1 Oct 2026" (Greek: "Πέμπτη 1 Οκτωβρίου 2026").
  String date(AthensTime t) => t.dateLabel;

  /// EEST or EET.
  String zone(AthensTime t) => t.zone;

  /// The kit's offline reason or feed note (English from the kit client; the OS's own words stay).
  /// 0.40.0 (P12g): a timeout says the hub may be busy (not lost).
  String kitReason(String r) => kitSlowAnswer(r) ? '$r (its status may be busy)' : r;

  /// The report's words (show-YYYY-MM-DD.html and .csv).
  ReportText get report => const ReportText();

  /// The kit panels' words (P9: Broadcasts, Routing, Transmitters, Kit tools, Profiles, Kit log).
  KitText get kt => const KitText();

  /// 0.47.0 (P13): the user levels, the verdict, the Inclusia and Auracast panels' new words.
  UsText get us => const UsText();

  /// 0.48.0 (P14): the ? help mode, the tour and the Help menu.
  HelpText get hp => const HelpText();

  /// The Settings window's words (0.20.0, P11i).
  SettingsText get se => const SettingsText();

  /// 0.32.0 (P11x): the venues' words (Settings > Halls, the venue editor).
  VenueText get ve => const VenueText();

  /// 0.33.0 (P11y): the programme, playlists, exports and pre-show templates.
  ProgrammeText get pg => const ProgrammeText();

  /// 0.34.0 (P12a): the lights.
  LightsText get li => const LightsText();

  /// 0.35.0 (P12b): the sound processor.
  SoundText get so => const SoundText();

  /// 0.49.0 (P15, item 33): a multichannel sound card (Settings > Sound, the Routing view).
  CardText get sc => const CardText();

  /// 0.36.0 (P12c): captions on phones.
  CaptionsText get cc => const CaptionsText();

  /// 0.37.0 (P12d): DCPs.
  DcpText get dcp => const DcpText();

  /// 0.21.0 (P11j): the festival's voice: announcements, idents (voice_strings.dart).
  VoiceText get vo => const VoiceText();

  /// 0.56.0: spoken subtitles made by the laptop (spoken_strings.dart).
  SpokenText get sp => const SpokenText();

  /// 0.23.0 (P11l): the film's sound and subtitles.
  TracksText get tk => const TracksText();

  /// 0.28.0 (P11t): the playlist's right-click menu, PLAY NOW, the Edit film window.
  PlaylistText get pl => const PlaylistText();

  /// 0.49.0 (P15, items 26 and 27): the projector found by itself, the screen by its name, the profiles.
  ProjectorFindText get pf => const ProjectorFindText();

  /// 0.49.0 (P15, items 18 and 21): the day's programme and the one Inspector.
  DayText get dy => const DayText();

  /// 0.50.0 (P16, part C): Settings search, first start, adding films, menus, undo and redo, keys sheet, text size.
  PartCText get pc => const PartCText();

  /// 0.51.0 (P17): the film's level and the other new words.
  P17Text get p17 => const P17Text();

  String get appTitle => 'EcoFrames Show Player';
  String get noShowTitle => 'No show file open';
  String get noShowHint => 'Ctrl+O opens a show file.';

  // Header and engine
  String engineLine(EngineStatus e) => switch (e.health) {
        EngineHealth.stopped => 'Engine: off',
        EngineHealth.starting => 'Engine: starting',
        EngineHealth.ready => 'Engine: ${e.version ?? 'mpv'} ready${e.reattached ? ' (found running)' : ''}',
        EngineHealth.lost => 'Engine: LOST',
        EngineHealth.foreign => 'Engine: another mpv holds the pipe',
      };

  // Playlist
  String get playlist => 'PLAYLIST';
  String get playlistEmpty => 'No items in this show.';
  String get cued => 'cued';
  String get playing => 'playing';
  String get paused => 'paused';
  String get ended => 'ended';
  String endActionShort(EndAction a) => switch (a) {
        EndAction.next => 'then next',
        EndAction.cueNext => 'then cue next',
        EndAction.hold => 'then hold',
        EndAction.black => 'then black',
        EndAction.holding => 'then holding',
      };

  // Now playing
  String get nowPlaying => 'NOW PLAYING';
  String projectorState(PlayerState s) {
    if (s.blackout) return s.blackoutSilent ? 'BLACKOUT (sound stopped)' : 'BLACKOUT (sound on)';
    if (s.intermission != null && !s.locked) return 'INTERMISSION';
    return switch (s.output) {
      Output.black => 'BLACK',
      Output.holding => 'HOLDING PICTURE',
      Output.film => s.ended ? 'LAST FRAME' : (s.paused ? 'FILM PAUSED' : 'FILM PLAYING'),
      Output.test => s.test == null ? 'TEST PATTERN' : projectorTestState(s.test!),
    };
  }

  String itemOf(int index, int count) => '${index + 1}/$count';
  String get nothingLoaded => 'No film loaded';
  String fpsLabel(PlayerState s) => s.rate == null ? 'HH:MM:SS:FF, fps unknown' : 'HH:MM:SS:FF, ${s.rate!.label} fps';
  String remaining(String t) => 'remaining $t';
  String filmLength(String t) => 'film $t';
  String nextLine(ShowItem? next, EndAction? thenAction) =>
      next == null ? 'next: none' : 'next: ${next.displayTitle}${next.startAt == null ? '' : ' at ${next.startAt}'}';
  String leadLine(LeadInfo l) => l.direct
      ? 'lead 0 ms: the hall output, no Inclusia (nothing to wait for)'
      : 'lead ${l.leadMs} ms = T ${l.tMs} (${l.tFromHub ? 'Inclusia' : 'show file'}) - projector ${l.lagMs}'
      '${l.clamped ? ' (limited to 0..2000)' : ''}';
  String leadNextFilm(LeadInfo l) => 'next film: lead ${l.leadMs} ms';
  String get alarms => 'ALARMS';
  String get clearAlarms => 'Clear';

  // Transport and actions (buttons, the shortcut sheet)
  String actionLabel(PlayerAction a) => switch (a) {
        PlayerAction.playPause => 'Play / Pause',
        PlayerAction.stopToBlack => 'Stop the film', // 0.47.0 (item 22; the OSC address stays /stop)
        PlayerAction.blackout => 'BLACKOUT',
        PlayerAction.blackoutSilent => 'BLACKOUT, sound stopped',
        PlayerAction.holding => 'Holding picture',
        PlayerAction.next => 'Next',
        PlayerAction.cueSelected => 'Cue the selected item',
        PlayerAction.selectUp => 'Select the item above',
        PlayerAction.selectDown => 'Select the item below',
        PlayerAction.openKit => 'Inclusia web page (backup)',
        PlayerAction.openShow => 'Open a show file',
        PlayerAction.help => 'This shortcut sheet',
        PlayerAction.quit => 'Quit the Show Player',
        PlayerAction.toggleArm => 'Arm / disarm the next timed start',
        PlayerAction.dismiss => 'Dismiss the big timed-start message; take a setup pattern or sound check down',
        PlayerAction.report => 'Write the show report and open it',
        PlayerAction.checks => 'The pre-show checks',
        PlayerAction.resume => 'Resume the film that was running (after a restart)',
        PlayerAction.subBottomEarlier => 'Bottom subtitles 0.1 s earlier',
        PlayerAction.subBottomLater => 'Bottom subtitles 0.1 s later',
        PlayerAction.subBottomToggle => 'Bottom subtitles on / off',
        PlayerAction.subTopEarlier => 'Top subtitles 0.1 s earlier',
        PlayerAction.subTopLater => 'Top subtitles 0.1 s later',
        PlayerAction.subTopToggle => 'Top subtitles on / off',
        PlayerAction.setIn => 'Set the in point here',
        PlayerAction.setOut => 'Set the out point here',
        PlayerAction.clearIn => 'Clear the in point (the film starts at its start)',
        PlayerAction.clearOut => 'Clear the out point (the film plays to its end)',
        PlayerAction.jumpOut10 => 'Jump to 10 s before the out point',
        PlayerAction.jumpOut20 => 'Jump to 20 s before the out point',
        PlayerAction.jumpOut30 => 'Jump to 30 s before the out point',
        PlayerAction.monitor => 'The confidence monitor on / off (a small picture of the projector)',
        PlayerAction.addFilms => 'Add films after the selected item (or drop them on the playlist)',
        PlayerAction.removeItem => 'Remove the selected item from the playlist',
        PlayerAction.moveUp => 'Move the selected item up',
        PlayerAction.moveDown => 'Move the selected item down',
        PlayerAction.editItem => 'The selected item in the Inspector',
        PlayerAction.newShow => 'A new show file',
        PlayerAction.saveShowAs => 'Save the show as another file',
        PlayerAction.showSettings => "The show's settings (projector, sound, Inclusia, sync, holding picture)",
        PlayerAction.kitOnAir => 'Inclusia: start / stop the broadcasts (Inclusia asks first on air)',
        PlayerAction.kitShowMode => "Inclusia: show mode on / off (leaving it waits for a tap on Inclusia's touchscreen)",
        PlayerAction.kitPresentation => 'Inclusia: change the presentation time T',
        PlayerAction.ackPrompt => 'Done: acknowledge the cue prompt on the screen',
        PlayerAction.joinParts => 'Join the selected part with the next part of its film (undo: Ctrl+Z)',
        PlayerAction.addIntermission => 'Add an intermission after the selected item',
        PlayerAction.intermissionNow => 'INTERMISSION NOW: a break in the film that plays (asks first)',
        PlayerAction.intermissionLater => 'The intermission: one minute longer',
        PlayerAction.intermissionEarlier => 'The intermission: one minute shorter',
        PlayerAction.selectExtendUp => 'Select the item above too (a range: the Inspector changes them together)',
        PlayerAction.selectExtendDown => 'Select the item below too (a range: the Inspector changes them together)',
        PlayerAction.selectAll => 'Select every item of the playlist',
        PlayerAction.autoPlayAll => 'Auto-play all: every film then the next, but the last (undo: Ctrl+Z)',
        PlayerAction.playNow => 'PLAY NOW: the selected item at once (a film that plays fades out; in show mode press twice)',
        PlayerAction.playNext => 'Play next: the selected item moves after the film that plays',
        PlayerAction.itemMenu => "The selected item's menu (Play now, Cue, Inspector, Remove and more)",
        PlayerAction.lightsUp => 'LIGHTS UP',
        PlayerAction.lightsRelease => 'Release LIGHTS UP',
        PlayerAction.dismissWarnings => 'Dismiss the warnings at the top until the player restarts (a new problem shows again)',
        PlayerAction.quitCloseProjector => 'Quit the Show Player and close the projector',
        PlayerAction.resetRehearsal => 'Reset after rehearsal...',
      };
  String get play => 'Play';
  String get pause => 'Pause';
  String get blackoutOn => 'BLACKOUT ON';

  // Confirmations
  String confirmTitle(PlayerAction a) => switch (a) {
        PlayerAction.playPause => 'Pause the film?',
        PlayerAction.stopToBlack => 'Stop the film and go to black?',
        PlayerAction.holding => 'Stop the film and show the holding picture?',
        PlayerAction.next => 'Stop the film and cue the next item?',
        PlayerAction.cueSelected => 'Stop the film and cue the selected item?',
        PlayerAction.openShow => 'A film is playing',
        PlayerAction.jumpOut10 || PlayerAction.jumpOut20 || PlayerAction.jumpOut30 => 'Move the film that is playing?',
        PlayerAction.quit => 'Quit the Show Player?',
        _ => 'Are you sure?',
      };
  String confirmBody(PlayerAction a) => switch (a) {
        PlayerAction.quit => 'The film keeps playing: mpv and the projector stay as they are. '
            'Start the Show Player again to take over.',
        PlayerAction.openShow => 'Stop the film first: another show cannot be opened while a film plays.',
        _ => 'The audience will see and hear it at once.',
      };
  String get confirmYes => 'Yes';
  String get confirmNo => 'No';
  String get ok => 'OK';

  // The confidence monitor (P3)
  String get monitorTitle => 'CONFIDENCE MONITOR';
  String get monitorHint => 'about 1 s behind the projector; M: off';
  String get monitorWaiting => 'waiting for the first picture';
  String monitorTaken(int ms) => 'taken in $ms ms';
  String monitorOff(Msg reason) => 'Confidence monitor off: ${msg(reason)}';

  // In and out points (P3)
  String get inOut => 'IN / OUT';
  String get inLabel => 'In';
  String get outLabel => 'Out';
  String get inNotSet => 'the film\'s start';
  String get outNotSet => 'the film\'s end';
  String get outPending => 'applies at the next load, or after a jump (1, 2, 3)';
  // 0.49.0 (item 31, fix 7): button words in sentence case
  String get setIn => 'Set in';
  String get setOut => 'Set out';
  String jumpBefore(int s) => '-$s s';
  String inOutTime(double s, FrameRate? r) {
    if (r != null) return Timecode.ofSeconds(s, r);
    final t = s.floor();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(t ~/ 3600)}:${two(t ~/ 60 % 60)}:${two(t % 60)}.${((s - t) * 1000).round().toString().padLeft(3, '0')}';
  }

  // The metadata strip (P3)
  String get stripPictureLabel => 'PICTURE';
  String get stripSoundLabel => 'SOUND';
  String stripPicture(MediaView m, {required bool armed, required bool blackout}) {
    final v = m.video;
    final fps = m.fps == null ? null : '${_n(m.fps!)} fps';
    if (v == null) {
      final why = armed ? 'shown at GO' : (blackout ? 'not shown (BLACKOUT)' : 'none');
      return [why, ?fps].join('  ·  ');
    }
    final aspect = v.aspectName ?? (v.aspect == null ? null : '${v.aspect!.toStringAsFixed(2)}:1');
    final colour = [v.colormatrix, v.colorlevels, if (v.primaries != null) '${v.primaries} primaries']
        .whereType<String>()
        .join(' ');
    return [
      '${v.width ?? '?'}x${v.height ?? '?'}',
      ?aspect,
      ?fps,
      if (colour.isNotEmpty) colour,
      if (m.hwdec != null) m.hwdec == 'no' ? 'software decoding' : 'hw ${m.hwdec}',
    ].join('  ·  ');
  }

  String stripSound(MediaView m) {
    final out = m.audioOut == null ? 'output closed' : '-> ${m.audioOut} (${m.ao ?? '?'})';
    final drops = 'dropped frames ${m.frameDrops ?? 0}${(m.decoderDrops ?? 0) > 0 ? ' + ${m.decoderDrops} by the decoder' : ''}';
    return ['${m.audioIn ?? 'no sound'} $out', drops].join('  ·  ');
  }

  static String _n(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(3);

  /// P11p: which way the loaded film's sound reaches Inclusia (the SOUND line, the technical line).
  String soundWay(SoundWay? w, LiveAudio? live) => switch (w) {
        SoundWay.master => 'a prepare_film master',
        SoundWay.live => "live: the film's ${live?.versions ?? '?'} version(s) to the broadcasts"
            "${live?.usbLayout == 'pairs' ? ' (stereo pairs)' : ' (mono)'}${live?.gains == true ? ", gains to the film's level" : ''}",
        SoundWay.track => 'one track on the first broadcast',
        SoundWay.silent || null => '',
      };

  // Dual subtitles (P3)
  String get subtitles => 'SUBTITLES';
  String subRole(SubRole r) => r == SubRole.bottom ? 'Bottom' : 'Top';
  String subDelay(double s) => '${s < 0 ? '-' : '+'}${s.abs().toStringAsFixed(2)} s';
  String get subOn => 'ON';
  String get subOff => 'OFF';
  String get subNone => 'no track';

  /// A film track in the Subtitles panel (P10): "film #2 eng (picture)"; [auto]: mpv chose it.
  String subFilmTrack(FilmSubTrack t, {bool auto = false}) =>
      '${auto ? "film's own " : 'film '}#${t.index + 1}${t.lang == null ? '' : ' ${t.lang}'}'
      '${t.title == null ? '' : ' "${t.title}"'} (${[subKind(t.kind), if (t.forced) 'forced'].join(', ')})';
  String get subFilmGone => 'film track not found';
  String get earlier => 'Earlier';
  String get later => 'Later';
  String get onOff => 'On/off';
  String get subSaveHint => 'offsets and on/off are saved in the show file';

  // 0.57.0 (B): the subtitles' place and colour, next to Earlier / Later
  String get subHigher => 'Higher';
  String get subLower => 'Lower';
  String get subColour => 'Colour';
  String subHigherTip(SubRole r) => '${subRole(r)} subtitles higher on the picture, for this film only (saved with it in the show file)';
  String subLowerTip(SubRole r) => '${subRole(r)} subtitles lower on the picture, for this film only (saved with it in the show file)';
  String subColourName(String hex) => switch (hex.toUpperCase()) {
        '#FFFFFF' => 'white',
        '#FFE38A' => 'yellow',
        '#A9C4EE' => 'light blue',
        '#6CC08A' => 'green',
        _ => hex.toUpperCase(),
      };
  String subColourTip(SubRole r, String now, String next) =>
      '${subRole(r)} subtitles: ${subColourName(now)}. Click for ${subColourName(next)}, for this film only (saved with it in the show file)';

  /// Why the top line's colour cannot change: a track inside the film at the top is drawn in the bottom line's text look.
  String get subColourFilmTop => "A subtitle track inside the film at the top is drawn in the bottom line's colour: the player "
      '(mpv 0.40) has no colour of its own for it. The top colour applies to subtitle files.';

  /// A picture-based track (PGS, DVD) is drawn as it was made.
  String get subLookPicture => 'A picture-based subtitle track is shown as it was made: its place and colour cannot change.';

  /// mpv's own choice (the item chooses none): the look follows a choice.
  String get subLookAuto => 'The film shows this track by itself: choose it in the Inspector (E) to change its place and colour.';
  String get subLookEnd => 'It cannot go further.';

  // 0.57.0 (E): the show file changed on the disk; Reload
  String showFileChangedOnDisk(bool filmOn) => filmOn
      ? 'The show file changed on disk (another tool wrote it). Reload takes it; the film on the projector keeps playing. '
          'Until then the player does not save over it.'
      : 'The show file changed on disk (another tool wrote it). Reload takes it. Until then the player does not save over it.';
  String get showFileReload => 'Reload';
  String showReloaded(String? film, {required bool outputsKept}) => [
        'The show file was reloaded.',
        if (film != null) '$film keeps playing as it is (a sound change in the file: Apply now in Sound and languages).',
        if (outputsKept) 'The file has another projector or sound output: it applies after the film.',
      ].join(' ');

  // 0.57.0 (F, our 11-22 request): Reset after rehearsal
  String get rehearsalResetTitle => 'Reset after rehearsal?';
  String rehearsalResetBody(String? first) => [
        'The player forgets what the rehearsal played: Next and Now playing start again from the first item'
            '${first == null ? '' : ' ($first)'}, the played marks go and today\'s timed starts are planned again',
        '(a start still ahead is armed at its time as usual; one whose time has passed stays missed). The show file does not change.',
      ].join(' ');
  String get rehearsalResetYes => 'Reset';
  String rehearsalResetDone(String? first) =>
      'Reset after rehearsal: Next cues ${first ?? 'the first item'}; today\'s timed starts are planned again.';

  // 0.57.0 (B2): the letters' size
  String get subBigger => 'Bigger';
  String get subSmaller => 'Smaller';
  String subBiggerTip(SubRole r, double size) =>
      '${subRole(r)} subtitles bigger (now ${size.round()} px of 1080), for this film only (saved with it in the show file)';
  String subSmallerTip(SubRole r, double size) =>
      '${subRole(r)} subtitles smaller (now ${size.round()} px of 1080), for this film only (saved with it in the show file)';

  /// Why the top line's size cannot change: a track inside the film at the top is drawn in the bottom line's text look.
  String get subSizeFilmTop => "A subtitle track inside the film at the top is drawn in the bottom line's size: the player "
      '(mpv 0.40) has no size of its own for it. The top size applies to subtitle files.';

  /// The status line after a change: "Top subtitles: lower (saved in the show file)."
  String subLookSet(SubRole r, String what) => '${subRole(r)} subtitles: $what (saved in the show file).';
  String subLookTitle(SubRole r) => '${subRole(r)} subtitles';

  // Timed starts
  // 0.49.0 (item 31, fix 6): section labels and panel titles are written in sentence case; the widget makes capitals
  String get timedStart => 'Timed start';
  String get noMoreStarts => 'No more timed starts in this show.';
  String startStatus(StartStatus s) => switch (s) {
        StartStatus.waiting => 'WAITING',
        StartStatus.blocked => 'BLOCKED',
        StartStatus.armed => 'ARMED',
        StartStatus.due => 'GO NOW',
        StartStatus.started => 'STARTED',
        StartStatus.missed => 'MISSED',
        StartStatus.disarmed => 'DISARMED',
        StartStatus.failed => 'ARM FAILED',
      };
  String startMode(StartMode m) =>
      m == StartMode.auto ? 'starts by itself at the time' : 'waits for GO (Space) at the time';
  String plannedTime(AthensTime t) => '${t.hms} ${zone(t)}, ${date(t)}';
  String startDetail(TimedStart t, PlayerState st, int armMin) => switch (t.status) {
        StartStatus.waiting =>
          'arms at ${AthensTime(t.planned.subtract(Duration(minutes: armMin))).hms}: the film is loaded paused, '
              'the projector stays on ${st.show.holdingPicture == null && !st.show.slideOn ? 'black' : 'the holding picture'}',
        StartStatus.armed => 'film loaded at its first frame${st.audioOk ? ', sound checked' : ''}; '
            'the projector shows ${st.armedOnHolding ? 'the holding picture' : 'black'}; A disarms',
        StartStatus.due => t.why == null ? 'Space starts it now' : msg(t.why!),
        _ => t.why == null ? '' : msg(t.why!),
      };
  String dayNote(AthensTime t) => 'no date in the show file: the times are for ${date(t)}';
  String clockLine(ClockStatus? c) => c == null ? 'clock: not checked yet' : 'clock: ${msg(c.summaryMsg)}';
  String goTitle(TimedStart t) => heldWhyOf(t) != null ? '${t.title} did not start by itself at ${t.plannedLocal.hm}' : 'GO: ${t.title}';
  String goBody(TimedStart t) {
    // 0.56.4 (D4, F29, with F08): a start that was to start by itself and was held says why, and that Space starts it
    final held = heldWhyOf(t);
    if (held != null) return '${heldTimed(held)} Space starts it.';
    return t.why == null ? 'Its time ${t.plannedLocal.hms} has come. Space starts it.' : msg(t.why!);
  }

  /// 0.56.4 (D4): the engine's refusal behind a timed start that could not start by itself (`sched.auto_refused`), or null.
  static Msg? heldWhyOf(TimedStart t) {
    final w = t.why;
    if (w == null || w.code != 'sched.auto_refused') return null;
    final inner = w.args['why'];
    return inner is Msg ? inner : Msg('text', w.s('why'));
  }

  /// 0.56.4 (D4): [why] (the engine's refusal) as one sentence.
  String heldTimed(Msg why) {
    final problem = why.args['problem'];
    if (why.code == 'engine.audio_failed' && problem is Msg) return 'The sound check found a problem: ${_noStop(msg(problem))}.';
    return '${_noStop(msg(why))}.';
  }
  String missedTitle(ScheduleAlert a) => 'MISSED START: ${a.title}';
  String missedBody(ScheduleAlert a, {required bool canStart}) =>
      'It was due at ${a.plannedLocal.hms} and did not start: ${msg(a.why)}. Nothing starts by itself now. '
      '${canStart ? 'Space starts it now. ' : ''}Esc dismisses this message.';
  String disarmedTitle(ScheduleAlert a) => 'DISARMED: ${a.title}';
  String disarmedBody(ScheduleAlert a) => 'Due at ${a.plannedLocal.hms}: ${msg(a.why)} Esc dismisses this message.';
  String moreAlerts(int n) => '$n more in the playlist';
  String timedRowStatus(TimedStart t) => switch (t.status) {
        StartStatus.started => t.why == null ? 'started' : msg(t.why!),
        _ => startStatusWord(t.status),
      };

  /// The clock change moved a timed start (a time in the spring gap or the autumn overlap).
  String timeNote(TimedStart t) => t.timeWhy == null ? '' : msg(t.timeWhy!);

  // Crash resume
  String resumeTitle(ResumePoint p) => 'RESUME? ${p.title}';
  String resumeBody(ResumePoint p) =>
      'It was at ${formatClock(p.position)} when the Show Player or mpv stopped (logged at ${AthensTime(p.at).hms}). '
      'R loads it there, paused, with BLACKOUT on; then B shows the picture and Space plays it. Esc: no.';

  String get nothingToResume => 'There is nothing to resume.';

  // Pre-show checks
  String get checksTitle => 'Pre-show checks';
  String get checksRunAgain => 'Run again';
  String get checksReadOnly => 'The checks only read: no Windows setting changes without your click.';
  String checksSummary(bool running, bool none, CheckSummary s) {
    if (running) return 'Checks: running';
    if (none) return 'Checks: not run yet';
    if (s.fail == 0 && s.warn == 0) return 'Checks: all passed';
    return 'Checks: ${[if (s.fail > 0) '${s.fail} to fix', if (s.warn > 0) '${s.warn} to look at'].join(', ')}';
  }

  String checksRunning(String what) => 'Checking${what.isEmpty ? '' : ': $what'} ...';
  String checksHeadline(CheckSummary s, String? at) =>
      '${s.fail} to fix, ${s.warn} to look at, ${s.pass} passed${s.info > 0 ? ', ${s.info} not checked here' : ''}'
      '${at == null ? '' : ' (checked at $at)'}';
  String checkStatus(CheckStatus s) => switch (s) {
        CheckStatus.pass => 'PASS',
        CheckStatus.warn => 'WARN',
        CheckStatus.fail => 'FAIL',
        CheckStatus.info => 'INFO',
      };
  String checkSection(CheckSection s) => switch (s) {
        CheckSection.laptop => 'The laptop',
        CheckSection.projector => 'The projector',
        CheckSection.sound => 'The sound and Inclusia',
        CheckSection.films => 'The films',
        CheckSection.hall => 'The hall',
      };
  String checkFix(String fix) => 'Fix: $fix';

  /// 0.12.0: the button of a fix the player makes itself (the power plan).
  String checkFixButton(String action) {
    final to = powerPlanOfAction(action);
    if (to != null) return 'Switch to ${PowerPlanIds.nameOf(to) ?? to}';
    // 0.57.3 (Q1)
    if (action == projectorFindAction) return 'Find it now';
    if (action == projectorFullScreenAction) return 'Full screen';
    if (action == pjlinkPowerOnAction) return 'Switch it on';
    if (action == pjlinkOpenAction) return 'Open the picture';
    if (pjlinkInputOfAction(action) != null) return 'Switch the input';
    if (prepItemsOfAction(action)?.contains('refresh') ?? false) return 'Switch the rate';
    return 'Fix';
  }

  /// 0.57.3 (Q1): what a fix button does, in plain words (under the check's own line).
  String checkFixWill(String action) {
    final to = powerPlanOfAction(action);
    if (to != null) return 'The button switches the power plan to ${PowerPlanIds.nameOf(to) ?? to}.';
    if (action == projectorFindAction) {
      return "The button looks for the projector now: the address of last time, the network's own answer, then a scan.";
    }
    if (action == projectorFullScreenAction) return "The button puts the projector's picture full screen on its display.";
    if (action == pjlinkPowerOnAction) return 'The button switches the projector on over the network (PJLink); it warms up for a minute.';
    if (action == pjlinkOpenAction) return "The button opens the projector's picture over the network (PJLink AV mute off).";
    if (pjlinkInputOfAction(action) case final c?) {
      return "The button switches the projector to the venue's input $c (${PjlinkInput(c).label}) over the network (PJLink).";
    }
    final items = prepItemsOfAction(action) ?? const [];
    final what = [
      for (final i in items)
        switch (i) {
          'sleep' => 'sets sleep to never',
          'hibernate' => 'sets hibernate to never',
          'display_off' => 'sets the screens never to turn off',
          'lid' => 'sets closing the lid to do nothing',
          'usb_suspend' => 'turns USB selective suspend off',
          'screensaver' => 'turns the screen saver off',
          'refresh' => "switches the projector's display to the lowest refresh rate that suits every film",
          'disk_idle' => 'sets hard disks never to turn off',
          'resolution' => "sets the projector's display to 1920x1080",
          _ => i,
        },
    ];
    if (what.isEmpty) return '';
    return 'The button ${what.join(' and ')} (on mains and on battery where it applies); Restore my laptop puts it back.';
  }

  /// 0.57.3 (Q1): the button that makes every fix the player can make itself.
  String get checkFixSafe => 'Fix the safe ones';
  String checkFixSafeTip(int n) => n == 1
      ? 'Makes the 1 fix the player can make itself (nothing needs administrator rights)'
      : 'Makes the $n fixes the player can make itself (nothing needs administrator rights)';

  String checkFixFailed(String why) => 'The switch did not work: $why';
  String get checkFixNotDuringFilm => 'Not while a film is loaded: switch after it.';


  // Show log
  String get reportFailed => 'There is no show log for today yet, or the report could not be written.';

  // Kit panel
  String get kit => 'Inclusia';
  String get kitNone => 'No Inclusia in this show file.';
  String kitState(KitView k) => switch (k.state) {
        'on_air' => 'ON AIR',
        'show' => k.onAir ? 'SHOW, ON AIR' : 'SHOW',
        'setup' => 'SETUP',
        _ => k.state == null ? '-' : caps(k.state!),
      };
  String get kitOffline => 'INCLUSIA OFFLINE';

  /// 0.40.0 (P12g): the chip for [error]: a hub that did not answer in time is SLOW, not OFFLINE.
  String kitOfflineFor(String? error) => kitSlowAnswer(error) ? 'INCLUSIA SLOW TO ANSWER' : kitOffline;
  String kitOfflineSince(String time, String reason) => 'since $time: ${kitReason(reason)}';
  String get kitStale => 'Last known values:';
  String get card => 'Card';
  String cardLine(KitView k) => k.hub?.usb.waitingForLaptop == true
      ? 'waiting for a laptop:\nUSB-A port 1 (8 ch) or H2 (4 ch)'
      : '${k.card ?? '-'}${k.hub?.usb.port == null ? '' : ' on ${k.hub!.usb.port}'}\n'
          '${k.usbState ?? '-'}${k.underruns == null ? '' : ', ${k.underruns} underruns'}';
  String get streams => 'Streams';
  String air(String a) => switch (a) {
        'on_air' => 'on air',
        'starting' => 'starting',
        'error' => 'ERROR',
        'no_link' => 'NO LINK',
        _ => 'off',
      };
  String get phones => 'Phones listening';
  String phonesValue(KitView k) => k.directOn
      ? (k.hub?.direct == null ? '${k.phones ?? 0}' : '${k.phones ?? 0} (room for ${k.hub!.direct!.cap})')
      : 'direct copies off';
  String get audienceWifi => 'Audience Wi-Fi';
  String get kitAlarms => 'Alarms';
  String get none => 'none';
  String get presentationT => 'Presentation T';
  String presentationValue(int? t) => t == null || t == 0 ? 'not reported' : '$t ms';

  /// 0.46.0 (P12q, contract/hub-api-chain): the Inclusia panel's chain lines.
  String get auracastLatency => 'Auracast latency';
  String get bluetoothChannels => 'Bluetooth channels';

  /// 0.46.3 (P12t, contract/hub-api-encoder-plan): the encoder card's line (Inclusia panel, Broadcasts panel).
  String get encoderCard => 'Encoder card';
  String get phonePlan => 'Phone streams';
  String encoderCardLine(String text) => 'Encoder card: $text';
  String get usbInput => 'USB input (dBFS)';
  String meterFeed(KitView k) => switch (k.feed) {
        KitFeed.events => 'live, every 0.2 s',
        KitFeed.polling => 'polled: ${k.feedNote == null ? 'no event stream' : kitReason(k.feedNote!)}',
        null => '',
      };
  String get noMeters => 'no meters from Inclusia';
  String get metersOffline => 'no meters while Inclusia is offline';

  // The holding slide (P4)
  String get holdingSlide => 'Make the holding picture from the template (the holding slide)';
  String get holdingSlideHint => 'the title, the next film and its time, the Wi-Fi and the app as QR codes (from Inclusia), '
      'in Greek and English; made again when the next film changes. Off: the holding picture above';

  // Cues (P4)
  String get promptTitle => 'CUE';
  String get promptDone => 'Done';
  String promptSemantics(String text) => 'Cue prompt: $text. Press D when done.';
  String promptWhere(String title, String at, String time, int more) =>
      '$title, at $at, since $time${more > 0 ? '  ·  $more more after this one' : ''}';
  String get noPrompt => 'No cue prompt to acknowledge.';
  String cueLine(ShowItem item) {
    final osc = item.cues.where((c) => c.osc != null).length;
    final prompts = item.cues.where((c) => c.prompt != null).length;
    final other = item.cues.length - osc - prompts;
    return 'cues: ${[
      if (osc > 0) '$osc OSC',
      if (prompts > 0) '$prompts prompt${prompts == 1 ? '' : 's'}',
      if (other > 0) '$other not supported here',
    ].join(', ')} (${item.cues.map((c) => c.at.text).join(', ')})';
  }

  // The kit's controls (P4)
  String get kitControl => 'Control';
  String get kitStart => 'Start broadcasts';
  String get kitStop => 'Stop broadcasts';
  String get kitShowOn => 'Show mode on';
  String get kitShowOff => 'Leave show mode';
  String get kitT => 'Change T';
  String get kitShowLocked => 'Show mode: Inclusia\'s settings are locked (only STOP and leaving show mode).';
  String get kitControlOffline => 'Inclusia is offline: nothing can be sent to it.';
  String kitPending(KitPending p) =>
      'Waiting for a tap on Inclusia\'s touchscreen: "${p.what}"${p.expiresMs == null ? '' : ' (${(p.expiresMs! / 1000).ceil()} s left)'}'
      '${p.origin == null ? '' : ', asked by ${p.origin}'}';
  String directSetting(KitView k) =>
      'Phone copies: ${k.directSettingOn! ? 'on${k.directMaxCopies == null ? '' : ', up to ${k.directMaxCopies}'}' : 'off'} '
      '(set in Inclusia\'s control.ini; the control API cannot change it)';
  String get hubAsks => 'Inclusia asks';
  String get filmLoadedAsks => 'A film is on the projector';
  String hubImpact(List<String> impact, List<int> restarts) =>
      'What it changes: ${impact.join(', ')}${restarts.isEmpty ? '' : '; broadcasts that restart: ${restarts.join(', ')}'}';
  String get presentationTitle => 'The presentation time T';
  String get presentationApply => 'Apply';
  String get presentationRange => '0 = off, else 100..2000 ms';
  String presentationExplain(int current) =>
      'T is Inclusia\'s: everything the audience hears plays T after the sound leaves this laptop (ADR-0015). '
      'Now ${current == 0 ? 'off' : '$current ms'}. The player reads the live profile, writes it with the new T to the '
      'Inclusia\'s profile library as show-player.ini and applies it; on air Inclusia asks first. The next film gets the new lead.';
  String get kitPinTitle => 'Inclusia\'s PIN';
  String get kitPin => 'PIN (6 to 12 digits)';
  String get kitPinHint => 'kept until the player closes, never saved';
  String get kitPinSend => 'Send';
  String get silent => 'silent';
  String get clip => 'CLIP';
  String get simulated => 'simulated Inclusia';

  // Safety bar
  // 0.47.0 (P13, item 22): plain words (OUTPUT LOCKED, output free before)
  String get outputLocked => 'Projector kept for the show';
  String get outputFree => 'Projector free';
  String projectorLine(ProjectorConfig p) =>
      'projector: ${p.screen == null ? 'default display' : 'display ${p.screen}'}${p.fullscreen ? '' : ', windowed'}';
  String audioLine(AudioConfig a) => switch (a.output) {
        AudioOutput.none => 'audio: NULL (no sound)',
        // 0.42.1: a rehearsal on the laptop's own output, never the kit
        AudioOutput.laptop => 'audio: LAPTOP ${a.laptopOutput ?? '(headphones, else speakers)'}, version 1 in stereo - NOT Inclusia',
        // 0.43.0 (P12l): a show that chooses its output itself says which one it took
        AudioOutput.hub when a.isAuto => 'Sound: ${a.deviceName ?? "Inclusia's card (not found)"}',
        AudioOutput.hub => 'audio: Inclusia ${a.channels}ch exclusive',
        // (the reason first: the bar cuts a long device name)
        AudioOutput.hall => 'Sound (no Inclusia): ${a.deviceName ?? 'no sound device'}',
        AudioOutput.auto => 'Sound: automatic (not chosen: no sound)',
        // 0.49.0 (P15, item 33)
        AudioOutput.card => 'Sound card: ${a.card?.name ?? 'not chosen'}${a.card == null ? '' : ', ${a.card!.channels} outputs, exclusive'}',
      };

  /// 0.43.0: the sound line's tooltip: where the sound goes and why, and what waits. 0.45.0: where each kind of
  /// sound goes, and the venue's level [gainDb] on the hall output.
  String audioWhy(AudioConfig a, Msg? note, {double gainDb = 0}) {
    final why = switch (a.output) {
      AudioOutput.hub when a.isAuto => a.device == null
          ? "Automatic: something like Inclusia's card is connected, but not which one: see the pre-show check."
          : "Automatic: Inclusia's USB card is connected (found by its USB ID): the films play to Inclusia, exclusive, "
              '${a.channels} channels; the phones and Auracast get their versions.',
      AudioOutput.hall => '${a.isAuto ? "Automatic: Inclusia's USB card is not connected" : 'The hall output only'}: each film plays its '
          "own main sound (a prepared master: its first version) to ${a.deviceName ?? 'no sound device'}, ${a.hallLayout}, shared, "
          '${hallHowWords(a)}; no lead. The phones and Auracast get nothing.'
          '${a.isAuto ? ' Connect Inclusia: the sound goes to it between films.' : ''}',
      // 0.49.0 (P15, item 33)
      AudioOutput.card => '${a.card == null ? 'A multichannel sound card, not chosen yet' : a.device == null ? '${a.card!.name} is not connected' : a.card!.name}: '
          "each film's versions go to the card's outputs as its Routing says (Settings > Sound), exclusive, 48 kHz; no lead. "
          'The phones and Auracast get nothing (they need Inclusia).',
      _ => audioLine(a),
    };
    final routes = soundRoutes(a, gainDb);
    final all = routes == null ? why : '$why\n$routes';
    return note == null ? all : '$all\n${msg(note)}';
  }

  /// 0.45.0 (P12n): where each kind of sound goes (the safety bar's tooltip); null for no sound or a laptop output.
  String? soundRoutes(AudioConfig a, double gainDb) {
    if (a.output == AudioOutput.hub) {
      return "Every sound goes to Inclusia's card: the films, the house and pre-show music, the announcements, the sound check."
          '${gainDb != 0 ? " The venue's level (${gainText(gainDb)}) is for the hall output: not applied." : ''}';
    }
    if (!a.isHall || a.device == null) return null;
    final surround = hallLayoutCount(a.hallLayout) >= 6;
    return 'Every sound goes to ${a.deviceName}: the films; the house, pre-show and slide music '
        '(${surround ? 'front left and right' : 'both sides'}); the announcements (${surround ? 'the centre' : 'both sides'}); '
        "the sound check (the hall's speakers). The venue's level: ${gainText(gainDb)}${gainDb > 0 ? ' (a limiter keeps the peaks at -1 dBFS)' : ''}.";
  }

  /// How the hall device was chosen.
  String hallHowWords(AudioConfig a) => switch (a.hallHow) {
        'chosen' => 'the output chosen in Settings > Sound',
        'chosen_missing' => '"${a.hallOutput}" is not connected: Windows\' default output',
        'first' => 'the first output (Windows names no default)',
        'none' => "no output apart from Inclusia's card",
        _ => "Windows' default output",
      };

  /// P11b: the projector's window when it is on this screen or not full screen.
  String projectorWindowLine(bool fullScreen) =>
      fullScreen ? 'projector: full screen on this screen (Esc in it: a window)' : 'projector: a window (Shift+F11: full screen)';

  // Shortcut sheet
  String get shortcutsTitle => 'Keys';
  String get shortcutsAsks => 'asks first while a film plays';
  String get close => 'Close';

  // Show files
  String get openShowTitle => 'Open a show file';
  String get showFiles => 'Show files';
  String showProblems(String path) => 'This show file cannot be used: $path';

  // The playlist editor (P3b)
  String get showMenu => 'Show file';
  String get showMenuHint => 'The show file: open, new, save as, settings';
  String get add => 'Add';
  String get edit => 'Edit';
  String get remove => 'Remove';
  String get up => 'Up';
  String get down => 'Down';
  String get filmFiles => 'Films and sound';
  String get subtitleFiles => 'Subtitles';
  String get pictureFiles => 'Pictures';
  String get allFiles => 'All files';
  String get choose => 'Choose...';
  String get clear => 'Clear';
  String get noShowToEdit => 'Open a show file (Ctrl+O) or make a new one (Ctrl+N) first.';
  String get nothingSelected => 'Select an item first (Up, Down).';
  String get editingOff => 'The playlist editor is not available here.';
  String lockedForShows(PlayerAction a) => switch (a) {
        PlayerAction.newShow => 'Stop the film first: a new show cannot be opened while a film is loaded.',
        _ => 'Stop the film first: the show cannot be saved as another file and opened while a film is loaded.',
      };
  String added(int n, String? first) => n == 1 ? 'Added: $first' : 'Added $n films';
  String droppedSkipped(List<String> names) =>
      'Not added (not a film or sound file, or a folder): ${names.join(', ')}. Films and sound: ${filmExtensions.join(', ')}';
  String get dropHere => 'Drop films here';
  String removeTitle(ShowItem it) => 'Remove "${it.displayTitle}" from the playlist?';
  String get removeBody => 'The film file stays on the disk. The show file is saved at once.';
  String get saved => 'Saved in the show file.';
  String editTitle(ShowItem it) => 'Inspector: ${it.displayTitle}';
  String itemId(String id) => 'id $id';
  String get title => 'Title';
  String get titleHint => "empty = the film's file name";
  String get film => 'Film';
  String filmLocked(bool armed) => armed
      ? 'OUTPUT LOCKED: armed for its timed start, the film cannot change'
      : 'OUTPUT LOCKED: on the projector, the film cannot change until it stops';
  String get subtitleFilesLabel => 'Subtitle files';
  String get noSubtitles => 'none';
  String get addSubtitles => 'Add subtitles...';
  String trackLabel(SubRole r) => r == SubRole.bottom ? 'Bottom track' : 'Top track';
  String get trackNone => 'none';

  // The film's own subtitle tracks (P10)
  String get trackFilmDefault => "the film's own choice (a forced or default track)";
  String trackFileItem(int n, String name) => 'File $n: $name';
  String filmTrackItem(FilmSubTrack t) => 'Film track #${t.index + 1}: ${filmTrackWords(t.lang, t.title, t.codec, forced: t.forced, isDefault: t.isDefault)}';
  String filmTrackGoneItem(EmbeddedSub e) =>
      'Film track #${e.index + 1}: ${filmTrackWords(e.lang, e.title, e.codec)} (not found in the film)';

  /// "Greek (ell), "Ελληνικά", text: SubRip, forced".
  String filmTrackWords(String? lang, String? title, String? codec, {bool forced = false, bool isDefault = false}) => [
        lang == null ? 'no language' : '${langName(lang)} ($lang)',
        if (title != null) '"$title"',
        '${subKind(subKindOf(codec))}: ${subCodecName(codec)}',
        if (forced) 'forced',
        if (isDefault) 'default',
      ].join(', ');
  String subKind(SubKind k) => k == SubKind.picture ? 'picture' : 'text';

  /// A language's name from its tag (ISO 639-2 or -1, as films carry them); the tag when unknown.
  String langName(String code) => _langNames[code.toLowerCase()] ?? code;
  static const _langNames = {
    'ell': 'Greek', 'gre': 'Greek', 'el': 'Greek', 'eng': 'English', 'en': 'English', //
    'fra': 'French', 'fre': 'French', 'fr': 'French', 'deu': 'German', 'ger': 'German', 'de': 'German',
    'spa': 'Spanish', 'es': 'Spanish', 'ita': 'Italian', 'it': 'Italian', 'por': 'Portuguese', 'pt': 'Portuguese',
    'tur': 'Turkish', 'tr': 'Turkish', 'ara': 'Arabic', 'ar': 'Arabic', 'rus': 'Russian', 'ru': 'Russian',
    'ukr': 'Ukrainian', 'uk': 'Ukrainian', 'bul': 'Bulgarian', 'bg': 'Bulgarian', 'alb': 'Albanian', 'sqi': 'Albanian',
    'sq': 'Albanian', 'srp': 'Serbian', 'sr': 'Serbian', 'ron': 'Romanian', 'rum': 'Romanian', 'ro': 'Romanian',
    'heb': 'Hebrew', 'he': 'Hebrew', 'fas': 'Persian', 'per': 'Persian', 'fa': 'Persian', 'zho': 'Chinese',
    'chi': 'Chinese', 'zh': 'Chinese', 'jpn': 'Japanese', 'ja': 'Japanese', 'kor': 'Korean', 'ko': 'Korean',
    'nld': 'Dutch', 'dut': 'Dutch', 'nl': 'Dutch', 'pol': 'Polish', 'pl': 'Polish', 'swe': 'Swedish', 'sv': 'Swedish',
  };
  String get filmTracksLabel => 'Subtitle tracks in the film';
  String get filmTracksReading => "Reading the film's tracks...";
  String get filmTracksNone => 'The film has no subtitle tracks of its own.';
  String filmTracksCount(int n) => n == 1 ? '1 subtitle track in the film' : '$n subtitle tracks in the film';
  String filmTracksError(String e) => "The film's tracks could not be read: $e";
  String get filmTracksNotRead =>
      "Not read by themselves while a film is on the projector (a short mpv reads the file's start).";
  String get readFilmTracks => "Read the film's tracks";
  String get notFoundShort => 'the file is not there';
  String get filmDefaultNote =>
      "Nothing chosen: mpv shows a track the film flags default, or a forced one in the sound's language (as before).";
  String get bottomFilmLookNote =>
      "A film text track at the bottom gets the show's bottom look (font, size, colour, outline or box, margin) through "
      "mpv's text options.";
  String get topFilmLookNote =>
      "The top track keeps mpv's look at the top: mpv 0.40 has no style options for the top track (with a film text "
      'track at the bottom too, it shares the bottom look).';
  String get pictureTrackNote => 'A picture-based track (PGS, VobSub, DVB) is shown as authored: no look reaches it.';
  String get filmTrackGoneNote => 'This track is not in the film any more: choose again.';
  String filmTrackMovedNote(int n) => 'Found as film track #$n now (the film was muxed again): Save keeps the new place.';
  String get endAction => 'At the end';
  String endActionLong(EndAction a) => switch (a) {
        EndAction.next => 'the next item starts',
        EndAction.cueNext => 'the next item is cued (paused)',
        EndAction.hold => 'the last frame stays',
        EndAction.black => 'stop to black',
        EndAction.holding => 'the holding picture',
      };
  String get startTime => 'Start time';
  String get startTimeHint => 'HH:MM, Athens time; empty = no timed start';

  /// 0.49.0 (item 31, the design audit's fix 10): the start time's problem under its field, never the file's key.
  String get startTimeProblem => 'Write the time as 21:07 (24 hours)';
  // 0.49.0 (item 31, fix 4): one wording for GO in every window (and sentence case on the toggles)
  String get startModeGo => 'Waits for GO';
  String get startModeAuto => 'Starts by itself';
  String get inPoint => 'In point';
  String get outPoint => 'Out point';
  String get timeHint => "seconds or H:MM:SS.mmm; empty = the film's start / end";
  String get fps => 'Frame rate';
  String get fpsHint => "empty = the film's own (for the timecode)";
  String get audioTrack => 'Audio track';
  String get audioTrackHint => '1 = the first';
  String get cancel => 'Cancel';
  String get save => 'Save';
  String get blackoutButton => 'BLACKOUT';
  String get problemsTitle => 'To fix before saving:';
  String get editorKeysHint => 'Tab moves between the fields; B is BLACKOUT outside the text fields.';

  // Show settings, New show, Save as (P3b)
  String settingsTitle(PlayerAction a) => switch (a) {
        PlayerAction.newShow => 'New show',
        PlayerAction.saveShowAs => 'Save the show as',
        _ => 'Show settings',
      };
  String settingsSave(PlayerAction a) => a == PlayerAction.showSettings ? save : 'Choose the file...';
  String get showTitle => 'Show title';
  String get projectorDisplay => 'Projector display';
  String get projectorDisplayHint => "0 = the first display; empty = mpv's choice";
  String get fullscreen => 'Full screen on the projector';
  String get soundOutput => 'Sound';
  String get soundHub => "Inclusia's USB sound card (exclusive)";
  String get soundNone => 'no sound (rehearsals)';

  /// 0.43.0 (P12l): the Sound list's automatic choice and the hall output only; the Hall output list.
  String get soundAuto => "Automatic: Inclusia's card when connected, else the hall output";
  String get soundHall => 'The hall output only (no Inclusia: no phones, no Auracast)';
  String get hallOutput => 'Hall output (without Inclusia)';
  String get hallDefault => "Windows' default output";
  String hallMissing(String name) => '$name (not connected now)';

  /// 0.42.1: a laptop output in the Sound list (rehearsals and demos), clearly not the kit.
  String soundLaptop(String name) => 'Laptop: $name - rehearsals, NOT Inclusia';

  /// 0.42.1: the laptop output without a name: the app takes headphones, else the speakers.
  String get soundLaptopAny => 'Laptop: headphones, else speakers - rehearsals, NOT Inclusia';
  String get channels => "Inclusia's card channels";
  String channelsLabel(int n) => n == 16 ? '16 (24 bit)' : (n == 8 ? '8 (7.1)' : '4 (quad)');
  String get kitAddress => 'Inclusia address';
  String get kitAddressHint => "auto = found by itself; or http://<Inclusia's address>; empty = no Inclusia panel";
  String get presentationMs => 'Presentation time T (ms)';
  String get presentationHint => '0..2000, used until Inclusia reports its own';
  String get projectorLag => 'Projector lag (ms)';
  String get projectorLagHint => '0..500, measured';
  String get holdingPicture => 'Holding picture';
  String get holdingNone => 'none: black between items';
  String get armMinutes => 'Arm minutes';
  String get armMinutesHint => '1..120 before a timed start';
  String get showDay => 'Show day';
  String get showDayHint => 'YYYY-MM-DD; empty = the day the show is opened';
  String get outputsLocked => 'OUTPUT LOCKED: the projector and the sound cannot change while a film is loaded.';
  String suggestedShowName(String title) {
    final t = title.trim().replaceAll(RegExp(r'[\\/:*?"<>|]+'), '-');
    return '${t.isEmpty ? 'show' : t}.show.json';
  }

  // ---- The workspace and the skins (P5) -----------------------------------------------------------

  /// A panel's header (small capitals).
  String panelTitle(PanelId p) => caps(panelName(p));

  /// A panel's name in menus and sentences.
  String panelName(PanelId p) => switch (p) {
        PanelId.playlist => 'Playlist',
        PanelId.nowPlaying => 'Now playing',
        PanelId.timecode => 'Timecode',
        PanelId.kit => 'Inclusia',
        PanelId.subtitles => 'Subtitles',
        PanelId.cues => 'Cues',
        PanelId.logs => 'Logs',
        PanelId.checks => 'Checks',
        PanelId.preview => 'Preview',
        PanelId.edit => 'Inspector',
        PanelId.projector => 'Projector',
        PanelId.broadcasts => 'Auracast', // 0.47.0 (P13): Broadcasts and Transmitters in one compact panel
        PanelId.routing => 'Routing',
        PanelId.transmitters => 'Auracast boards', // 0.47.0: the boards' details (Technician)
        PanelId.kitSetup => 'Inclusia setup',
        PanelId.patterns => 'Setup patterns',
        PanelId.music => 'Radio / Music',
        PanelId.announcements => 'Announcements',
      };

  /// 0.15.0: a tab of Logs or Kit setup.
  String tabName(PanelId p, String tab) => switch (tab) {
        PanelTabs.showLog => 'SHOW',
        PanelTabs.kitLog => 'Inclusia',
        PanelTabs.tools => 'TOOLS',
        PanelTabs.profiles => 'PROFILES',
        PanelTabs.patterns => 'PATTERNS',
        PanelTabs.sound => 'SOUND CHECK',
        _ => tab,
      };

  /// 0.15.0: a panel in the Workspace menu (a panel with tabs: on its first tab).
  String panelMenuName(PanelId p) => switch (p) {
        PanelId.logs => 'Logs: the show log',
        PanelId.kitSetup => 'Inclusia setup: tools',
        _ => panelName(p),
      };

  /// 0.15.0: a panel's second tab in the Workspace menu.
  String tabMenuName(PanelId p, String tab) => switch (tab) {
        PanelTabs.kitLog => 'Logs: the Inclusia log',
        PanelTabs.profiles => 'Inclusia setup: profiles',
        PanelTabs.sound => 'Setup patterns: sound check',
        _ => panelMenuName(p),
      };

  /// 0.15.0: Ctrl+5 in the Workspace menu (the Meters panel before).
  String get metersMenu => 'Inclusia: the USB meters';

  /// 0.15.0: the keys of the panels merged into others, on the F1 sheet.
  String aliasAction(WorkspaceIntent i) => switch ((i.panel, i.tab)) {
        (PanelId.kit, _) => 'The Inclusia panel with its USB meters (was the Meters panel)',
        (PanelId.kitSetup, PanelTabs.profiles) => 'Inclusia setup on its Profiles tab (was the Profiles panel)',
        (PanelId.logs, PanelTabs.kitLog) => 'Logs on its Inclusia tab (was the Kit log panel)',
        _ => togglePanel(panelName(i.panel ?? PanelId.kit)),
      };

  // ---- 0.18.0 (P11g): the Setup patterns panel ------------------------------------------------------

  /// A pattern's name (the panel's button; in capitals on the pattern itself).
  String patternName(PatternId p) => switch (p) {
        PatternId.grid => 'Grid',
        PatternId.circles => 'Circles and corners',
        PatternId.frame185 => 'Frame 1.85',
        PatternId.frame239 => 'Frame 2.39',
        PatternId.frame169 => 'Frame 16:9',
        PatternId.frame43 => 'Frame 4:3',
        PatternId.focus => 'Focus',
        PatternId.bars => 'Colour bars',
        PatternId.ramp => 'Grey ramp',
        PatternId.levels => 'Black and white levels',
        PatternId.white => 'Full white',
        PatternId.black => 'Full black',
      };

  /// What a pattern is for (its button's tooltip; Narrator).
  String patternHint(PatternId p) => switch (p) {
        PatternId.grid => 'Square cells from the centre and a border on the edge pixels: geometry, keystone, the picture\'s edges',
        PatternId.circles => 'A circle of 90 % of the height, circles in the corners, the diagonals, overscan marks at 2.5 % and 5 %',
        PatternId.frame185 || PatternId.frame239 || PatternId.frame169 || PatternId.frame43 =>
          'The frame of ${p.ratioLabel} with its action safe (93 %) and title safe (90 %) areas: the masking and the zoom',
        PatternId.focus => 'Siemens stars in the middle and the corners, one-pixel lines and a checkerboard: focus across the screen',
        PatternId.bars => '75 % and 100 % colour bars: the colours and the projector\'s colour mode',
        PatternId.ramp => 'A smooth ramp and eleven steps of 10 %: banding and the grey scale',
        PatternId.levels => 'Near-black patches on black and near-white ones on white: brightness and contrast (and the RGB range)',
        PatternId.white => 'The whole picture white: brightness and evenness',
        PatternId.black => 'The whole picture black: the black level and light leaks',
      };

  /// The output's mode as the patterns name it: "1920 x 1080 at 60 Hz · display 2".
  String patternMode(ProjectorMode m) {
    final hz = m.refreshHz == null ? '' : ' at ${hzLabel(m.refreshHz!)} Hz';
    final d = m.display == null ? '' : ' · display ${m.display}';
    return m.known ? '${m.width} x ${m.height}$hz$d' : '${m.width} x ${m.height} (the projector\'s mode is not known)';
  }

  static String hzLabel(double hz) {
    final r = (hz * 100).round() / 100;
    return r == r.roundToDouble() ? r.toStringAsFixed(0) : '$r';
  }

  /// The words drawn on a pattern.
  PatternWords patternWords(PatternId p, ProjectorMode m) =>
      PatternWords(title: caps(patternName(p)), mode: patternMode(m));

  /// The panel's first line: the laptop's output to the projector.
  String projectorModeLine(ProjectorMode? m) => m == null
      ? 'Projector output: not read yet'
      : 'Projector output: ${patternMode(m)}${switch (m.source) {
          ModeSource.mpv => '',
          ModeSource.windows => ' (from Windows)',
          ModeSource.unknown => '',
        }}';

  String get patternsTabHint => 'The pattern goes on the projector at once; a click on it again, Take down or Esc takes it down.';
  String get takeDown => 'Take down';
  String get takeDownTip => 'Take the pattern or the sound down: the projector shows what it showed before';
  String get makingPattern => 'Making it…';

  /// What is on the projector now (the panel, the bottom bar, Now playing).
  String testOnProjector(TestSignal t) {
    final parts = <String>[
      if (t.sync) 'SYNC TEST',
      if (t.pattern != null) caps(patternName(t.pattern!)),
      if (t.sound != null) soundShort(t.sound!, t.channel),
    ];
    return parts.join(' + ');
  }

  /// The bottom bar's chip while a test is on the projector.
  String testChip(TestSignal t) => t.sync || (t.pattern == null && t.sound != null)
      ? (t.sync ? 'SYNC TEST ON THE PROJECTOR' : 'SOUND CHECK: ${soundShort(t.sound!, t.channel)}')
      : 'PATTERN ON THE PROJECTOR: ${testOnProjector(t)}';

  String projectorTestState(TestSignal t) => t.sync ? 'SYNC TEST' : (t.pattern != null ? 'TEST PATTERN' : 'SOUND CHECK');

  /// A sound in a few words: "PINK NOISE, USB 2 CINEMA EL", "1 KHZ TONE, ALL CHANNELS".
  String soundShort(SoundChoice c, ChannelName? ch) => caps('${soundKindName(c.kind)}, ${c.kind == SoundKind.ident ? vo.identsWhere : c.walk ? 'all channels' : 'USB ${c.channel! + 1}${ch == null ? '' : ' ${ch.name}'}'}');

  String soundKindName(SoundKind k) => switch (k) {
        SoundKind.voice => 'Voice',
        SoundKind.noise => 'Pink noise',
        SoundKind.tone => '1 kHz tone',
        SoundKind.ident => vo.identsName,
      };

  /// The sound check's buttons, short.
  String soundKindButton(SoundKind k) => switch (k) {
        SoundKind.voice => 'Voice',
        SoundKind.noise => 'Noise',
        SoundKind.tone => '1 kHz',
        SoundKind.ident => vo.identsButton,
      };

  /// A channel's row: "USB 2  Cinema EL (Greek)", "USB 3  Cinema EL, left".
  String channelLabel(ChannelName c) => c.detail == 'Hall output'
      ? '${c.usb}  ${c.name}${c.side == null ? '' : (c.side == 'L' ? ', left' : ', right')}'
      : 'USB ${c.usb}  ${c.name}${c.side == null ? '' : (c.side == 'L' ? ', left' : ', right')}${c.detail == null ? '' : ' (${c.detail})'}';

  /// A channel's broadcast and side, short: "Cinema EL, left".
  String channelName(ChannelName c) => '${c.name}${c.side == null ? '' : (c.side == 'L' ? ', left' : ', right')}';

  /// A channel's language or programme, or null.
  String? channelDetail(ChannelName c) => c.detail;

  /// The sound check's first column.
  String get usbColumn => 'USB';

  /// 0.45.0 (P12n): the sound check on the hall output (no Inclusia).
  String get hallSpeakerColumn => 'Hall speaker';
  String get soundHallNote => "Without Inclusia: the sound check plays on the hall output's own speakers (left and right; in 5.1 and 7.1 "
      "also the centre, the LFE and the surrounds). The idents are Inclusia's broadcasts: not here.";

  String get walkLabel => 'All channels in turn';
  String get walkHint => 'Each channel says its name, then plays the sound, one channel after the other, again and again';
  String get syncTest => 'Sync test';
  String get syncTestHint => 'A white flash on the projector and a beep on every channel together every 2 s, with the film\'s lead: '
      'the phones and Inclusia\'s speaker against the picture';
  String get stopSound => 'Stop sound';

  /// The levels, said once in the Sound check tab.
  String get soundLevels => 'Pink noise and the 1 kHz tone at -20 dBFS RMS (the tone\'s peaks -17 dBFS), the voice at -23 LUFS (the films\' '
      'loudness, as the announcements), the sync beep at -17 dBFS peak: the cinema\'s reference level, never near full scale.';
  String get soundNoCard => 'This run\'s sound goes nowhere (a rehearsal, or the show\'s audio output is none): nothing will be heard.';

  /// A sound button's words for Narrator and its tooltip.
  String soundButtonHint(SoundKind k, ChannelName? c) => k == SoundKind.ident
      ? vo.identsHint
      : '${soundKindName(k)} ${c == null ? 'on every channel in turn' : 'on ${channelLabel(c)}'}';

  /// A sound check alone in words (the test's `osd`). 0.57.0 (H): no longer drawn on the projector: the screen stays as
  /// it was (the holding picture or black); kept for a restarted app.
  String soundOsd(SoundChoice c, ChannelName? ch) => 'SOUND CHECK · ${soundShort(c, ch)} · ${switch (c.kind) {
        SoundKind.voice => 'voice',
        SoundKind.noise => '-20 dBFS RMS',
        SoundKind.tone => '-20 dBFS RMS',
        SoundKind.ident => 'each in its language',
      }}';

  /// The sync test's words on the projector.
  String syncOsd(LeadInfo l) => 'SYNC TEST · flash and beep every 2 s · lead ${l.leadMs} ms';

  /// "on the projector" for a button that shows what is there (Narrator).
  String get onTheProjector => 'on the projector';

  // ---- 0.19.0 (P11h): the Radio / Music panel -----------------------------------------------------

  /// A genre's name (the filter's buttons); a genre the app does not know as written.
  String genreName(String g) => switch (g) {
        MusicGenres.ambient => 'Ambient',
        MusicGenres.classical => 'Classical',
        MusicGenres.piano => 'Piano',
        MusicGenres.jazz => 'Jazz',
        MusicGenres.world => 'World',
        MusicGenres.electronicCalm => 'Calm electronic',
        MusicGenres.acoustic => 'Acoustic',
        MusicGenres.soundtrack => 'Soundtrack',
        MusicGenres.nature => 'Nature sounds',
        MusicGenres.other => 'Other',
        _ => g.replaceAll('_', ' '),
      };
  String get musicAllGenres => 'All';
  String musicKind(MusicKind k) => switch (k) {
        MusicKind.stream => 'Radio stream',
        MusicKind.folder => 'Folder',
        MusicKind.playlist => 'Playlist (M3U)',
      };
  String musicTarget(MusicTarget t) => switch (t) {
        MusicTarget.hall => 'Hall',
        MusicTarget.laptop => 'Laptop',
      };
  String musicTargetTip(MusicTarget t) => switch (t) {
        MusicTarget.hall => 'Through Inclusia\'s card to the hall, on every channel: Inclusia and the phones hear it, as the intermission\'s house music',
        MusicTarget.laptop => 'Only on the laptop (one of its own outputs, never Inclusia\'s card): to listen first',
      };
  String get musicLevel => 'Level';
  String musicLevelValue(int v) => '$v %';
  String get musicSearchHint => 'Search: name, genre, licence';
  String get musicSearchTip => 'While the cursor is here the letters are text: Esc or Enter gives the keys back (B is BLACKOUT again)';

  /// What plays now, on one line: "IN THE HALL: Kevin MacLeod: jazz · 02 Swing · 60 %".
  String musicPlaying(MusicView v) {
    final where = v.target == MusicTarget.hall ? 'IN THE HALL' : 'ON THE LAPTOP';
    final track = v.cue.isStream ? '' : ' · ${v.trackName}';
    final state = v.fading ? ' · fading out' : switch (v.status) {
      MusicStatus.playing => '',
      MusicStatus.reconnecting => ' · the stream dropped: asking again',
      MusicStatus.fallback => ' · the stream ${v.from?.name ?? ''} dropped: its fallback plays',
    };
    return '$where: ${v.cue.name}$track · ${v.volume} %$state';
  }

  /// The bottom bar's chip while music plays in the hall.
  String musicChip(MusicView v) => 'MUSIC IN THE HALL: ${v.cue.name}';
  String get musicNothing => 'Nothing plays. The music plays before the programme and in the intermission, never over a film.';
  String get musicStop => 'Stop';
  String get musicStopTip => 'The music fades out (2 s); the projector keeps its picture';
  String get musicPlayButton => 'Play';
  String musicPlayHint(MusicEntry e, MusicTarget t) => 'Play ${e.name} ${t == MusicTarget.hall ? 'in the hall' : 'on the laptop'}';
  String get musicTestButton => 'Test';
  String musicTestHint(MusicEntry e) => e.kind == MusicKind.stream
      ? 'Does ${e.name} answer? (asks the stream over the internet; nothing is played)'
      : 'Has ${e.name} music to play? (looks at its files on the disk)';
  String get musicNotTested => 'not tested';
  String get musicTesting => 'testing…';
  String musicLicence(String l) => 'Licence: $l';
  String musicCredit(String c) => 'Credit: $c';
  String musicSource(String u) => 'Source: $u';
  String musicChecked(String d) => 'Licence checked $d';

  /// An entry's whole description (its tooltip; Narrator).
  String musicEntryDetail(MusicEntry e, MusicCheck? c) => [
        e.name,
        e.genres.map(genreName).join(', '),
        musicKind(e.kind),
        c == null ? musicNotTested : msg(c.msg),
        musicLicence(e.licence),
        if (e.credit != null) musicCredit(e.credit!),
        if (e.checked != null) musicChecked(e.checked!),
        if (e.sourceUrl != null) musicSource(e.sourceUrl!),
        ?e.note,
      ].join('. ');
  String get musicReload => 'Reload';
  String get musicReloadTip => 'Read the list file again (after it was edited)';
  String get musicEditList => 'Edit list';
  String get musicEditListTip => 'The list file in Notepad: add a stream or a folder (each needs its licence), save, then Reload';
  String get musicOpenFolder => 'Open folder';
  String get musicOpenFolderTip => 'The chosen entry\'s folder in Explorer: put its music files there';
  String get musicEmpty => 'No entry matches.';
  String musicListFile(String path) => 'List: $path';
  String musicProblems(int errors, int warnings) => [
        if (errors > 0) errors == 1 ? '1 entry left out' : '$errors entries left out',
        if (warnings > 0) warnings == 1 ? '1 warning' : '$warnings warnings',
      ].join(', ');
  String get musicNoLaptopOutput => 'No laptop output apart from Inclusia\'s card was found: the laptop player stays silent.';
  String get musicNoCard => 'This run\'s sound goes nowhere (a rehearsal, or the show\'s audio output is none): the hall hears nothing.';
  String musicLaptopOutput(String name) => 'Laptop: $name';

  /// The show log's words for a `music` line.
  String musicLogLine(Map<String, Object?> l) {
    String v(String k) => l[k] == null ? '' : '${l[k]}';
    final where = l['target'] == 'laptop' ? ' (laptop)' : '';
    return switch (v('event')) {
      'reconnect' => 'Music$where: ${v('name')} dropped, asked again (${v('attempt')})',
      'reconnected' => 'Music$where: ${v('name')} back',
      'fallback' => 'Music$where: ${v('from_name')} did not come back, ${v('name')} plays instead',
      'skip' => 'Music$where: ${v('track')} could not be played, the next track',
      _ => l['on'] == true ? 'Music$where: ${v('name')}' : 'Music$where off (${v('how')})',
    };
  }

  /// 0.15.0: the Kit panel's meters.
  String get usbInputs => 'USB INPUT';

  /// 0.15.0: Now playing's technical line (the Metadata panel before).
  String get technicalLabel => 'TECHNICAL';
  String stripSummary(MediaView m, {required bool armed, required bool blackout}) {
    final v = m.video;
    final picture = v != null
        ? '${v.width ?? '?'}x${v.height ?? '?'}'
        : (armed ? 'picture at GO' : (blackout ? 'picture hidden (BLACKOUT)' : 'no picture'));
    return [
      picture,
      if (m.fps != null) '${_n(m.fps!)} fps',
      m.audioIn == null ? 'no sound' : '${m.audioIn}',
      if (m.audioOut == null) 'output closed',
      'dropped ${(m.frameDrops ?? 0) + (m.decoderDrops ?? 0)}',
    ].join('  ·  ');
  }

  /// 0.15.0: the Preview's slim line.
  String get previewSlim => 'M: monitor  ·  T: open a film';

  /// 0.15.0: the transport in the bottom bar (a screen reader's name for it).
  String get transportLabel => 'Transport';
  String layoutName(NamedLayout l) => switch (l) {
        NamedLayout.show => 'Show',
        NamedLayout.rehearsal => 'Rehearsal',
        NamedLayout.setup => 'Setup',
        NamedLayout.auracast => 'Auracast & Wi-Fi',
        NamedLayout.mine => 'My layout',
      };
  String get workspaceMenu => 'Workspace';
  String layoutLabel(String name) => 'Layout: $name';
  String get workspaceMenuHint => 'Panels and layouts (Ctrl+1 .. Ctrl+0, Ctrl+Shift+1 .. 6, Alt+1 .. 5); Settings (Ctrl+,)';
  String get panelsHeading => 'PANELS';
  String get kitPanelsHeading => 'Inclusia';
  String get layoutsHeading => 'Layouts';
  String get saveAsMine => 'Save as My layout';
  String resetLayout(String name) => 'Reset layout ($name)';
  String get restorePanels => 'Restore the maximised panel';
  String get settingsMenu => 'Settings';
  String get appSettingsTitle => 'Settings';
  String get skinHeading => 'Skin';
  String get skinHint => 'The look of this screen. The projector, the holding slide and BLACKOUT do not change.';
  String get settingsSaved => 'Remembered on this laptop at once.';
  String get hideNowPlayingTitle => 'Hide Now playing during the film?';
  String get hideNowPlayingBody =>
      'A film is loaded. Without Now playing you do not see the timeline, the in and out points, the timed start '
      'or the alarms in full (the banners at the top still show GO, a missed start and the alarms; the transport '
      'and BLACKOUT stay at the bottom). Ctrl+2 brings it back.';
  String get hideNowPlayingYes => 'Hide it';
  String get keepNowPlaying => 'Keep it';
  String togglePanel(String name) => 'Show or hide the panel $name';
  String useLayout(String name) => 'The layout $name';
  String get shortcutsAsksFilm => 'asks while a film is loaded';
  String get workspaceEmpty => 'Every panel is hidden: the Workspace menu (or Ctrl+1 .. Ctrl+0) brings them back.';
  String collapsePanel(String title) => 'Collapse ${title.toLowerCase()} to its header';
  String openPanel(String title) => 'Open ${title.toLowerCase()}';
  String maximisePanel(String title) => 'Maximise ${title.toLowerCase()} (double click on the header)';
  String restorePanel(String title) => 'Restore the layout (double click on the header)';
  String hidePanel(String title) => 'Hide ${title.toLowerCase()} (the Workspace menu shows it again)';
  String bringBack(String name, String? key) => key == null ? 'Workspace > $name' : '$key shows $name';

  // ---- Moving panels (P11a) -----------------------------------------------------------------------

  /// The header's layout name once a panel of a built-in layout was moved.
  String layoutLabelMoved(String name) => 'Layout: $name (panels moved)';

  /// The Workspace menu's entry and the F1 sheet's line (Ctrl+Shift+L).
  String get arrangeMenu => 'Move panels (unlock)';
  String get arrangeAction => 'Unlock the panels to move them, or lock them again';

  /// The F1 sheet: Ctrl+Shift+arrows.
  String get arrangeMoveKeys => 'Ctrl+Shift+arrows';
  String get arrangeMoveAction => 'Move the chosen panel: to the left or right column, up or down';
  String get arrangeMoveNote => 'while the panels are unlocked';

  /// The Workspace menu: the layout in use back as built (not for My layout).
  String resetThisLayout(String name) => 'Reset $name as built';

  /// The strip over the panels while they can move.
  String arrangeTitle(String layout) => 'MOVING PANELS · ${caps(layout)}';
  String get arrangeHint =>
      'Drag a panel by its header: a line shows where it lands. Keys: a panel\'s own key chooses it, '
      'Ctrl+Shift+arrows move it. Ctrl+Shift+L locks the panels again.';
  String get arrangeLock => 'Lock panels';
  String get arrangeDropHere => 'Empty column: drop a panel here';
  String dragPanel(String title) => 'Drag ${title.toLowerCase()} to another place (or Ctrl+Shift+arrows)';

  /// What a screen reader hears (and the strip shows).
  String get arrangeOn => 'Panels unlocked for moving.';
  String get arrangeOff => 'Panels locked.';
  String get arrangeLockedByFilm => 'Panels locked: a film is loaded or a timed start is armed.';
  String get arrangeRefused => 'The panels stay where they are while a film is loaded or a timed start is armed.';
  String get arrangeNeedsUnlock => 'The panels are locked: Ctrl+Shift+L unlocks them for moving.';
  String columnName(int c) => switch (c) { 0 => 'left column', 1 => 'centre column', _ => 'right column' };
  String panelPlace(String name, int column, int place, int count) =>
      '$name: ${columnName(column)}, place ${place + 1} of $count';
  String panelChosen(String place) => 'Chosen: $place. Ctrl+Shift+arrows move it.';
  String panelMoved(String place) => 'Moved. $place';
  String cannotMove(String name, MoveDirection d) => switch (d) {
        MoveDirection.up => '$name is already at the top of its column.',
        MoveDirection.down => '$name is already at the bottom of its column.',
        MoveDirection.left => '$name is already in the left column.',
        MoveDirection.right => '$name is already in the right column.',
      };
  String layoutReset(String name) => '$name is back as built.';

  String attentionAlarms(int n, Msg last) => '${n == 1 ? 'Alarm' : '$n alarms'}: ${msg(last)}';
  String attentionKitOffline(String why) =>
      kitSlowAnswer(why) ? 'INCLUSIA DID NOT ANSWER: ${kitReason(why)}' : 'INCLUSIA OFFLINE${why.isEmpty ? '' : ': ${kitReason(why)}'}';
  String attentionKitAlarms(List<Msg> alarms) => 'Inclusia: ${alarms.map((a) => _noStop(msg(a))).join('; ')}';

  /// 0.56.3 (F08, our card of 2026-11-18): a film that was to start by itself waits paused at its start.
  String heldTitle(String title) => '$title did not start by itself';
  String heldWhy(Msg why) => why.code == 'engine.held_blackout' ? '${_noStop(msg(why))}.' : 'The sound check found a problem: ${_noStop(msg(why))}.';
  String get heldKeys => 'Space: play it anyway';

  /// 0.56.2 (F01, our card of 2026-11-18): a warning strip's Dismiss button (its tooltip and screen-reader name)
  /// and what is said once it is dismissed.
  String get stripDismiss => 'Dismiss until the player restarts (Shift+Esc: every warning shown; a new problem shows again)';
  String get stripDismissed =>
      'Warning dismissed until the player restarts. It shows again if the problem comes back; the pre-show checks still list it.';

  /// A sentence without its full stop, before the next one in a list (a routing check's finding ends with one).
  static String _noStop(String s) => s.endsWith('.') ? s.substring(0, s.length - 1) : s;

  // The timeline (P5)
  String get noTimeline => 'No film loaded: the timeline shows when one is.';
  String nextStartInFilm(String title, String at) => 'timed start of $title would come at $at of this film';
  String timelineSemantics(PlayerState st, TimelineMarks m) => [
        'Film timeline: ${formatClock(m.position)} of ${formatClock(m.duration)}',
        if (m.inS != null) 'in point ${formatClock(m.inS)}',
        if (m.outS != null) 'out point ${formatClock(m.outS)}',
        if (m.nextStart != null) 'the next timed start would come at ${formatClock(m.nextStart)}',
      ].join(', ');

  // Panels' own lines (P5)
  String itemCount(int n) => n == 1 ? '1 item' : '$n items';
  String get metersNoKit => 'No Inclusia in the show file: no meters.';
  String get metadataNone => 'No film loaded: the picture and sound formats show when one is.';
  String get subtitlesNone => 'The loaded film has no subtitles (or no film is loaded).';
  String get monitorIsOff => 'The confidence monitor is off. M turns it on (a small picture of the projector, about 1 s behind).';
  String meterSemantics(int ch, String langs, MeterView m) =>
      'USB input $ch${langs.isEmpty ? '' : ' ($langs)'}: ${m.silent || m.rmsDbfs == null ? 'silent' : '${m.rmsDbfs!.round()} dBFS'}'
      '${m.clipping ? ', clipping' : ''}';
  String get promptsWaiting => 'Prompts waiting';
  String get cuesTitle => 'Cues';
  String cuesOf(String title) => 'CUES OF ${caps(title)}';
  String get cuesNone => 'No cues for this item.';
  String promptsCount(int n) => n == 1 ? '1 prompt' : '$n prompts';
  String get logEmpty => 'Nothing in the show log yet today.';

  /// A show log line in words, with its tone (alarms and refusals in amber, starts in green).
  (String, Tone) logLine(Map<String, Object?> l) {
    final type = '${l['type']}';
    final title = l['title'] is String ? ' ${l['title']}' : '';
    String v(String k) => l[k] == null ? '' : '${l[k]}';
    return switch (type) {
      'app_start' => ('Show Player ${v('version')} started${l['rehearsal'] == true ? ' (rehearsal)' : ''}', Tone.neutral),
      'app_exit' => ('Show Player closed', Tone.neutral),
      // 0.47.0 (P13): the user level changed (Settings > You and this laptop); the probe players of a closed app ended at start.
      'user_level' => (us.levelLogged(UserLevel.fromJson(l['level'])), Tone.neutral),
      'stale_probes' => ('Ended ${(l['ended'] as List?)?.length ?? 0} probe players left by a closed Show Player', Tone.neutral),
      'show_open' => ('Show opened: ${v('title').isEmpty ? v('path') : v('title')}', Tone.neutral),
      'show_edit' => ('Playlist edited (${v('edit')})', Tone.neutral),
      // 0.57.5: what an edit changed and when it applies
      'live_edit' => ('Change: ${[
          for (final c in (l['changes'] as List?) ?? const [])
            if (c is Map)
              '${c['title'] ?? 'show settings'} ${(c['keys'] as List?)?.join(', ') ?? ''} '
                  '(${switch (c['applied']) { 'live' => 'now, nothing stopped', 'next_load' => 'at its next cue', _ => 'when it plays' }})',
        ].join('; ')}', Tone.neutral),
      'action' => ('${actionWords(v('action'))}$title', Tone.neutral),
      'refused' => ('Refused: ${actionWords(v('action'))}: ${msgJson(l['msg'], v('reason'))}', Tone.warning),
      'started' => ('Started$title', Tone.success),
      'ended' => ('Ended$title', Tone.neutral),
      'cued' => ('Cued$title', Tone.neutral),
      'armed' => ('Armed$title', Tone.accent),
      'paused' => ('Paused$title', Tone.neutral),
      'resumed' => ('Playing again$title', Tone.neutral),
      'stopped' => ('Stopped to black$title', Tone.neutral),
      'holding' => ('Holding picture', Tone.neutral),
      'blackout' => (l['on'] == true ? 'BLACKOUT on' : 'BLACKOUT lifted', l['on'] == true ? Tone.warning : Tone.neutral),
      'alarm' => ('Alarm: ${msgJson(l['msg'], v('text'))}', Tone.warning),
      'engine_lost' => ('Engine lost$title', Tone.warning),
      'kit' when l['configured'] == false =>
        (l['auto'] == true ? 'Inclusia: looking for it on this network (not found yet)' : 'No Inclusia in this show file', Tone.neutral),
      'kit' => (
          l['online'] == false
              ? (kitSlowAnswer(v('error')) ? 'Inclusia did not answer: ${kitReason(v('error'))}' : 'Inclusia offline: ${v('error')}')
              : 'Inclusia: ${v('state')}${l['on_air'] == true ? ', on air' : ''}',
          l['online'] == false ? Tone.warning : Tone.neutral),
      'cue_fired' => ('Cue$title: ${v('cue')}', Tone.neutral),
      'cue_failed' || 'cue_skipped' =>
        ('Cue ${type == 'cue_failed' ? 'failed' : 'skipped'}$title: ${msgJson(l['msg'], v(type == 'cue_failed' ? 'error' : 'reason'))}',
            Tone.warning),
      'projector' => (projectorLogLine(l), l['sent'] == false || l['online'] == false || l['code'] != null ? Tone.warning : Tone.neutral),
      'clock' => (l['warn'] == true ? 'Clock: ${v('error').isEmpty ? '${v('offset_s')} s off' : v('error')}' : 'Clock checked',
          l['warn'] == true ? Tone.warning : Tone.neutral),
      // P7: the mpv this run starts, show mode on and off.
      'mpv' => ('mpv: ${v('path')} (${mpvSourceWords(v('source'))})', Tone.neutral),
      'show_mode' => (l['on'] == true ? 'Show mode on (${showModeWhy(v('why'))})' : 'Show mode off', Tone.neutral),
      // P8: OSC in.
      'remote' => (remoteLogLine(l), l['result'] == 'refused' || l['result'] == 'unreadable' ? Tone.warning : Tone.neutral),
      'osc_in' => (oscInLogLine(l), l['error'] != null ? Tone.warning : Tone.neutral),
      'remote_refused_sender' => (remoteSenderRefused(v('from')), Tone.warning),
      // P11c: the intermission.
      'intermission' => ('Intermission${l['unplanned'] == true ? ' (unplanned)' : ''}: back at ${v('ends').length >= 5 ? v('ends').substring(0, 5) : v('ends')}', Tone.accent),
      'intermission_now' => ('INTERMISSION NOW$title', Tone.warning),
      'intermission_due' => ("The intermission's time came", Tone.accent),
      'intermission_changed' => ('Intermission: back at ${v('ends').length >= 5 ? v('ends').substring(0, 5) : v('ends')}', Tone.neutral),
      'intermission_end' => ('Intermission over (${v('how')})', Tone.neutral),
      // P11h: the Radio / Music panel.
      'music' => (musicLogLine(l), l['event'] == 'reconnect' || l['event'] == 'fallback' || l['how'] == 'gave_up' ? Tone.warning : Tone.neutral),
      // 0.21.0 (P11j): announcements, the automatic ones, a refusal, the kit speaker's choice.
      'announcement' || 'announce_auto' => (vo.logLine(l, announceLogName(vo, l)), l['played'] == false ? Tone.warning : Tone.neutral),
      'announce_refused' => ('${vo.logLine({...l, 'on': true}, announceLogName(vo, l))}: ${msgJson(l['msg'], v('reason'))}', Tone.warning),
      'announce_hall' => ('${vo.hallHeading}: ${vo.hallChoice(HallVoice.fromJson(l['hall']))}', Tone.neutral),
      _ when type.contains('missed') || type.contains('failed') || type.contains('disarm') =>
        ('${logType(type)}$title${l['reason'] == null ? '' : ': ${msgJson(l['msg'], v('reason'))}'}', Tone.warning),
      _ => ('${logType(type)}$title', Tone.neutral),
    };
  }

  /// A log line's type in words when no sentence of its own is written for it.
  String logType(String type) => switch (type) {
        'projector_auto_on' => 'Projector turned on for the timed start of',
        _ => type.replaceAll('_', ' '),
      };

  /// The show log's words for a line (written next to its codes, the design notes of the player "Languages").
  String logWords(Map<String, Object?> line) => logLine(line).$1;

  /// An operator action's name from the log (`blackout`, ...) in words.
  String actionWords(String name) {
    final a = PlayerAction.values.where((x) => x.name == name).firstOrNull;
    return a == null ? name : actionLabel(a);
  }

  /// A projector line of the show log in words (P6).
  String projectorLogLine(Map<String, Object?> l) =>
      report.projector(l) ??
      (l['av_mute_video'] != null ? 'projector: AV mute ${l['av_mute_video'] == true || l['av_mute_audio'] == true ? 'on' : 'off'}' : 'projector');

  // ---- the language (P6) ----------------------------------------------------------------------------

  String get languageHeading => 'Language';
  String get languageHint => 'The words of this screen, its dialogs, the show log and the report. '
      'The projector and the holding slide do not change.';

  /// "Follow Windows (English)".
  String languageSystem(String now) => 'Follow Windows ($now)';

  /// The languages by their own names (the same in every language).
  String languageName(String code) => code == 'el' ? 'Ελληνικά' : 'English';

  /// A skin's name and description (the built-in ones in this language; others as their file says).
  String skinName(Skin k) => k.name;
  String skinDescription(Skin k) => k.description;

  // ---- the kit's questions in this language (P6) ------------------------------------------------------

  /// What the operator asks the kit for ("Start the broadcasts").
  String kitRequestLabel(KitRequest r) => kt.requestLabel(r);

  /// The player's own question while a film is loaded (the hub's stay as the hub words them).
  String kitQuestion(KitQuestion q) => q is FilmLoadedQuestion ? msg(q.msg) : q.text;

  // ---- more of P6: strings the screen wrote in English before -------------------------------------

  /// A timed start's status as a word inside a row ("armed").
  String startStatusWord(StartStatus st) => startStatus(st).toLowerCase();
  String dragToMove(String title) => 'Drag to move $title (Alt+Up, Alt+Down)';

  /// A button's words for a screen reader: its label and its key.
  String keySemantics(String label, String key) => '$label, key $key';
  String get tNotANumber => 'a whole number of milliseconds: 0 (off) or 100..2000';
  String tOutOfRange(int t) => '$t: 0 (off) or 100..2000';
  String get engineNotStarted => 'The engine (mpv) is not started.';
  String get openButton => 'Open';
  String showFileChangedKept(Msg reason) =>
      'The show file was changed but the player keeps its playlist: ${msg(reason)} Open the show file again (Ctrl+O) after the film.';
  String reportNotWritten(Object e) => 'The show report could not be written: $e';

  /// One problem of a show file ("items[2].fps: 300 must be 1..240"; the key stays as the file has it).
  String showProblem(String p) => p;

  /// A show file that cannot be used: its path and its problems.
  String showFileProblems(ShowFileException e) => '${e.path ?? 'show file'}: ${e.problems.map(showProblem).join('; ')}';

  // ---- the projector (P6, PJLink) ---------------------------------------------------------------------

  String get projectorNone => 'No projector control in this show file. Show settings (Ctrl+E): the projector\'s '
      'network address (PJLink).';
  String projectorAt(ProjectorView v) => '${v.host}${v.port == 4352 ? '' : ':${v.port}'}';
  String projectorModel(ProjectorView v) =>
      [v.name, [v.maker, v.model].whereType<String>().join(' ')].where((x) => x != null && x.isNotEmpty).join('  ·  ');
  String projectorPower(ProjectorView v) {
    if (!v.online) return v.connecting ? 'CONNECTING' : 'NO ANSWER';
    return switch (v.power) {
      ProjectorPower.on => 'ON',
      ProjectorPower.off => 'OFF',
      ProjectorPower.warming => 'WARMING UP',
      ProjectorPower.cooling => 'COOLING DOWN',
      null => '-',
    };
  }

  String projectorOfflineSince(String time) => 'no answer since $time';
  String get projectorPowerLabel => 'Power';
  String get projectorOn => 'On';
  String get projectorOff => 'Off';
  String get projectorAvMute => 'AV mute';
  String avMuteState(AvMute? m) => m == null
      ? '-'
      : (m.video && m.audio)
          ? 'ON: picture and sound muted'
          : m.video
              ? 'ON: picture muted'
              : m.audio
                  ? 'ON: sound muted'
                  : 'off';
  String get muteOn => 'Mute';
  String get muteOff => 'Unmute';
  String get projectorInput => 'Input';
  /// 0.49.0 (P15): [name] = the projector's own name of the input (class 2 INNM: HDMI1).
  String inputLabel(PjlinkInput i, {String? name}) => name != null ? '$name (${i.code})' : '${switch (i.type) {
        1 => 'RGB',
        2 => 'Video',
        3 => 'Digital',
        4 => 'Storage',
        5 => 'Network',
        _ => '?',
      }} ${i.number} (${i.code})';
  String get projectorLamp => 'Lamp hours';
  String lampLine(List<PjlinkLamp>? lamps) => lamps == null
      ? '-'
      : lamps.isEmpty
          ? 'not reported (no lamp, or a laser)'
          : [
              for (var i = 0; i < lamps.length; i++)
                '${lamps.length > 1 ? 'lamp ${i + 1}: ' : ''}${lamps[i].hours} h${lamps[i].on ? '' : ' (off)'}'
            ].join(', ');
  String get projectorErrors => 'Errors';
  String partName(ProjectorPart p) => switch (p) {
        ProjectorPart.fan => 'fan',
        ProjectorPart.lamp => 'lamp',
        ProjectorPart.temperature => 'temperature',
        ProjectorPart.cover => 'cover',
        ProjectorPart.filter => 'filter',
        ProjectorPart.other => 'other',
      };
  String errorsLine(PjlinkErrors? e) {
    if (e == null) return '-';
    if (e.allOk) return 'none reported';
    return [
      for (final p in e.errors) '${partName(p)}: ERROR',
      for (final p in e.warnings) '${partName(p)}: warning',
    ].join(', ');
  }

  String get projectorCommands => 'Commands and answers';
  String get projectorNoCommands => 'No command sent yet (the panel asks the projector every few seconds).';
  String exchangeLine(ProjectorExchange x) =>
      '${x.command}  ->  ${!x.sent ? 'not sent' : (x.answer ?? (x.ok ? 'OK' : 'no answer'))}${x.sent ? '  (${x.ms} ms)' : ''}';
  String exchangeProblem(ProjectorExchange x) => x.problem == null ? '' : msg(x.problem!);
  String get projectorBusy => 'sending ...';

  /// What a projector command does, for the question and the log panel.
  String projectorCommandName(ProjectorCommandKind k, {String? input}) => switch (k) {
        ProjectorCommandKind.powerOn => 'Turn the projector on',
        ProjectorCommandKind.powerOff => 'Turn the projector off',
        ProjectorCommandKind.muteOn => 'AV mute on (picture and sound)',
        ProjectorCommandKind.muteOff => 'AV mute off',
        ProjectorCommandKind.input => 'Switch the projector to input ${input ?? ''}',
      };
  String get projectorAskTitle => 'Send it to the projector?';
  String projectorAskBody(ProjectorCommandKind k, {required bool film, String? input}) => [
        if (film) 'A film is loaded: the audience may see it.',
        switch (k) {
          ProjectorCommandKind.powerOff => 'The projector goes dark and needs its cool-down before it can be turned on '
              'again (often 1 to 2 minutes, then its warm-up).',
          ProjectorCommandKind.muteOn => 'The picture goes black on the projector itself.',
          ProjectorCommandKind.input => 'The projector looks for a picture on the other input.',
          _ => '',
        },
        '${projectorCommandName(k, input: input)} now?',
      ].where((x) => x.isNotEmpty).join(' ');
  String get projectorSend => 'Send';
  String get projectorPrerollTitle => 'PROJECTOR';
  String get projectorOfflineBanner => 'PROJECTOR: NO ANSWER';

  // Show settings: the projector's network control (P6)
  String get pjlinkHeading => 'PROJECTOR CONTROL (PJLink)';
  String get pjlinkHost => 'Projector address';
  String get pjlinkHostHint => 'IP address or name, e.g. 192.168.1.60; empty = no projector control';
  String get pjlinkPort => 'Port';
  String get pjlinkPortHint => '4352 (PJLink)';
  String get pjlinkPassword => 'Password';
  String get pjlinkPasswordHint => 'the projector\'s PJLink password; empty = none';
  String get pjlinkPowerOnAtArm => 'Turn the projector on by itself when a timed start arms (if it is off)';
  String get pjlinkPowerOnAtArmHint => 'Off: the player only warns. It never changes AV mute by itself.';

  // Show mode for this window and the festival build (P7)
  String get showModeHeading => 'Show mode (this window)';
  String get showModeHint => 'While it is on, the close button, Alt+F4 and Ctrl+Q ask before quitting, and this window '
      'cannot be resized or maximised by accident. Not Inclusia\'s show mode (Ctrl+Shift+M).';
  String get showModeWhileFilm => 'On while a film is loaded (playing, paused or armed)';
  String get showModeAlways => 'Always on';
  String get operatorFullScreen => 'This window full screen on the laptop\'s own display ($fullScreenKey)';
  String get operatorFullScreenHint => 'The main display in Windows\' display settings: the laptop\'s screen, never the '
      'projector. $fullScreenKey again or this switch brings the window back.';
  String get fullScreenKey => 'F11';
  String get fullScreenAction => 'This window full screen, or back';
  String get showModeChip => 'SHOW MODE';

  /// Why show mode is on (`setting`, `film`), for the chip's hint and the log.
  String showModeWhy(String why) => why == 'setting' ? 'always on in Settings' : 'a film is loaded';
  String showModeChipHint(String why) => 'Show mode is on ($why): quitting asks first, the window keeps its size. '
      'Settings (Ctrl+,) changes it.';
  String get quitShowModeBody => 'Show mode is on. The projector keeps what it shows now and mpv stays; the timed starts, '
      'the cues and the Inclusia panel wait until the Show Player is started again.';
  String get quitYes => 'Quit';
  String get quitNo => 'Keep it open';

  /// 0.56.5 (F13, our card of 2026-11-18): the Quit question's answers and what each does.
  String get quitStay => 'Keep the Show Player open';
  String get quitKeepProjector => 'Quit, keep the projector as it is';
  String get quitCloseProjector => 'Quit and close the projector';
  String quitBody({required bool filmOn, String? title, required bool showMode}) =>
      '${filmOn ? '${title ?? 'A film'} is on the projector. Keep the projector as it is: the film goes on, and starting the Show '
          'Player again takes it over. Close the projector: mpv quits and the projector screen shows the desktop.' : 'Close the '
          'projector: mpv quits and the projector screen shows the desktop. Keep it: the projector keeps what it shows, and '
          'starting the Show Player again takes it over.'}'
      '${showMode ? ' Show mode is on: the timed starts, the cues and the Inclusia panel wait until the Show Player is started again.' : ''}';

  /// Where the player's mpv came from (player_core's MpvSource).
  String mpvSourceWords(String source) => switch (source) {
        'command_line' => 'given with --mpv',
        'bundled' => 'next to the app',
        'show_file' => 'the show file\'s "mpv"',
        'environment' => 'AURACAST_MPV',
        'pinned' => 'the pinned folder',
        _ => 'from the PATH',
      };

  // ---- P8: OSC in (remote control), imported skins ---------------------------------------------------

  String get remoteHeading => 'Remote control (OSC in)';
  String get remoteHint => 'A Stream Deck with Bitfocus Companion, or a lighting desk, sends GO, play, pause, BLACKOUT, '
      'the next and previous item and the holding picture as OSC. Every command follows its key\'s rules: what would ask '
      'you first is refused, and BLACKOUT is always taken. The addresses are in the operator guide.';
  String remoteModeLabel(RemoteMode m, OscInConfig? fromShow) => switch (m) {
        RemoteMode.show => 'As the show file says (now: ${fromShow == null || !fromShow.on ? 'off' : fromShow.lan ? 'on, from the network' : 'on, this laptop only'})',
        RemoteMode.off => 'Off',
        RemoteMode.local => 'On, from this laptop only (127.0.0.1)',
        RemoteMode.lan => 'On, from the network: only the addresses below',
      };
  String get remotePortLabel => 'Port (empty: the show file\'s, else 7700)';
  String get remoteAllowLabel => 'Allowed addresses (192.168.1.20 or 192.168.1.0/24, separated by spaces or commas)';
  String get remoteAllowNeeded => 'List at least one address: until then only this laptop is heard.';
  String remoteListening(String where) => 'Listening on $where.';
  String get remoteOffNow => 'Off: no remote is heard.';
  String remoteBadAddress(String a) => '"$a" is not an IPv4 address or network';
  String get remoteBadPort => 'A port from 1024 to 65535';
  String get remoteApply => 'Use these';
  String get remoteChip => 'REMOTE';
  String remoteChipHint(String where) => 'OSC in listens on $where: a remote can send GO, BLACKOUT and more (Settings, Ctrl+,).';

  /// A remote command's name (`go`, `blackout`, ...).
  String remoteCommandWords(String c) => switch (c) {
        'go' => 'GO',
        'play' => 'play',
        'pause' => 'pause',
        'blackout' => 'BLACKOUT',
        'next' => 'next item',
        'previous' => 'previous item',
        'holding' => 'holding picture',
        _ => c,
      };

  /// A `remote` line of the show log in words.
  String remoteLogLine(Map<String, Object?> l) {
    String v(String k) => l[k] == null ? '' : '${l[k]}';
    final what = l['command'] == null ? v('path') : remoteCommandWords(v('command'));
    final on = l['on'] == null ? '' : (l['on'] == true ? ' on' : ' off');
    final reason = msgJson(l['reason'], v('reason'));
    return switch (v('result')) {
      'done' => 'Remote: $what$on (${v('from')})',
      'nothing' => 'Remote: $what$on (${v('from')}): $reason',
      'unreadable' => 'Remote: an unreadable message from ${v('from')}',
      _ => 'Remote refused: $what$on (${v('from')}): $reason',
    };
  }

  String oscInLogLine(Map<String, Object?> l) => l['on'] == true
      ? 'OSC in listening on ${l['address']}:${l['port']}'
      : (l['error'] != null ? 'OSC in: ${msgJson(l['error'], '')}' : 'OSC in off');
  String remoteSenderRefused(String from) => 'OSC from $from ignored: not an allowed address';

  String get skinImport => 'Import a skin file ...';
  String get skinFiles => 'Skin files';
  String skinImported(String name, bool replaced) =>
      replaced
          ? 'Imported again: $name (it replaced the earlier file of the same id). Chosen: Save puts it in use.'
          : 'Imported: $name. Chosen: Save puts it in use.';
  String get skinImportRefused => 'This skin file cannot be used';
  String get skinImportRefusedLead => 'Every colour role is checked with the rules of the built-in skins. Fix these in the file '
      'and import it again:';
  String skinProblem(SkinProblem p) => '${p.safety ? 'Safety colour: ' : ''}${p.en}';
  String skinRemove(String name) => 'Remove the imported skin $name';
  String get skinImportedTag => 'imported';

  // ---- the source viewer and the Resolve keys (P11b) ---------------------------------------------

  /// Which viewer has the Resolve keys (the header's indicator).
  String get keysSource => 'KEYS: SOURCE';
  String get sourceLabel => 'SOURCE';
  String get programLabel => 'PROGRAM';
  String get keysProgram => 'KEYS: PROGRAM';
  String get keysHint => 'Q gives the Resolve keys (J K L, the arrows, I O) to the source viewer or the projector\'s film';
  String get keysChipSemantics => 'Resolve keys';
  String get sourceEmpty => 'No film open. Select one in the playlist and press T, or double-click it.';
  String get sourceNoPicture => 'No picture on this system: the time, the marks and the keys still work.';
  String get sourceStarting => 'starting the source viewer ...';
  String get sourceOpening => 'opening ...';
  String sourceSpeed(double speed) => speed == 0
      ? 'stopped'
      : (speed > 0 ? 'playing ${speedLabel(speed)}' : 'backwards ${speedLabel(-speed)}');
  String get sourceNoMarks => 'No in or out point: the film plays from its start to its end.';
  String sourceSoundOn(String device) => 'Sound: $device';
  String get sourceSoundOff => 'Sound off';
  String get sourceSoundNone => 'No laptop output apart from Inclusia\'s card: silent';
  String get sourceLight => 'light decoding: a film is on the projector';
  String get sourceClose => 'Close';
  String get sourceOpenButton => 'Source';
  String get sourceOpenHint => 'Open the selected film in the source viewer (T, or double-click it): never on the projector';
  String get sourceScrubLabel => 'Source viewer position';
  String get programScrubLabel => 'Projector film position';
  String get inLabelShort => 'IN';
  String get outLabelShort => 'OUT';
  String get durationLabel => 'Length';
  String get trimmedLabel => 'Plays';

  /// The scrubber's label under the pointer: the timecode and the clock time.
  String scrubLabel(double t, FrameRate? r) => '${Timecode.ofSeconds(t, r ?? fallbackRate)}  ${formatClock(t)}';

  /// What a screen reader reads for the source viewer's scrubber.
  String sourceScrubValue(SourceState s) => [
        'position ${s.timecode}',
        'in ${s.inS == null ? 'none' : inOutTime(s.inS!, s.frameRate)}',
        'out ${s.outS == null ? 'none' : inOutTime(s.outS!, s.frameRate)}',
      ].join(', ');

  /// What Narrator hears after a key on the source viewer ([what]: open, in, out, clear_in,
  /// clear_out, clear_both, undo, source, program, closed).
  String sourceAnnounce(String what, SourceState s) => switch (what) {
        'source' => 'Keys on the source viewer${s.title == null ? '' : ': ${s.title}'}',
        'program' => 'Keys on the projector\'s film',
        'open' => 'Source viewer: ${s.title ?? ''}',
        'in' => 'In point ${s.inS == null ? 'none' : inOutTime(s.inS!, s.frameRate)}',
        'out' => 'Out point ${s.outS == null ? 'none' : inOutTime(s.outS!, s.frameRate)}',
        'clear_in' => 'In point cleared',
        'clear_out' => 'Out point cleared',
        'clear_both' => 'In and out points cleared',
        'undo' => 'Undone',
        'closed' => 'Source viewer closed',
        'split' => 'Split here, after ${s.timecode}. SMART CUT is looking around it. Enter: the details; Esc: cancel',
        'smart_cut' => 'SMART CUT has looked: the buttons offer its cuts; the frame on screen stays chosen until you pick one',
        'split_done' => 'Split: the parts and the intermission are in the playlist. Ctrl+Z undoes it',
        'split_cancelled' => 'Split cancelled',
        _ => '',
      };
  String get viewerKeysHeading => 'RESOLVE KEYS (Q: the viewer that has them)';

  // ---- 0.38.0 (P12e): the keys changed to DaVinci Resolve's
  String get resolveChangesHeading => 'CHANGED IN 0.38.0 (AS IN DAVINCI RESOLVE)';
  String get allKeysHeading => 'ALL KEYS';
  String resolveWas(String old) => old.isEmpty ? 'new' : 'also $old, as before';
  String get cinemaViewerEsc => 'Leave the cinema viewer (Ctrl+F)';
  String viewerActionLabel(ViewerAction a) => switch (a) {
        ViewerAction.reverse => 'Play backwards; again: faster (2x, 4x, 8x)',
        ViewerAction.stop => 'Stop; held with J or L: one frame (tap) or slow (hold)',
        ViewerAction.forward => 'Play; again: faster (2x, 4x, 8x)',
        ViewerAction.frameBack => 'One frame back',
        ViewerAction.frameForward => 'One frame forward',
        ViewerAction.secondBack => 'One second back',
        ViewerAction.secondForward => 'One second forward',
        ViewerAction.prevMark => 'The previous mark (start, in, out, end)',
        ViewerAction.nextMark => 'The next mark (start, in, out, end)',
        ViewerAction.toStart => 'The film\'s first frame',
        ViewerAction.toEnd => 'The film\'s last frame',
        ViewerAction.clearIn => 'Clear the in point',
        ViewerAction.clearOut => 'Clear the out point',
        ViewerAction.clearBoth => 'Clear the in and out points',
        ViewerAction.goToIn => 'Go to the in point',
        ViewerAction.goToOut => 'Go to the out point',
        ViewerAction.openSource => 'Open the selected film in the source viewer',
        ViewerAction.prevItem => 'The previous film of the list in the source viewer',
        ViewerAction.nextItem => 'The next film of the list in the source viewer',
        ViewerAction.switchViewer => 'The Resolve keys to the source viewer or the projector\'s film',
        ViewerAction.closeSource => 'Close the source viewer',
        ViewerAction.undo => 'Undo the last in or out point',
        ViewerAction.redo => 'Redo what Ctrl+Z took back',
        ViewerAction.cinemaViewer => 'Cinema viewer: the preview over the whole screen, or back',
        ViewerAction.projectorWindow => 'The projector window full screen or a window',
        ViewerAction.split => 'SPLIT HERE: two parts with an intermission, cut after the frame on screen',
        ViewerAction.markCredits => 'The credits start at the frame on screen (kept with the film)',
        ViewerAction.playStop => 'Play or stop',
        ViewerAction.setIn => 'The in point at the frame on screen',
        ViewerAction.setOut => 'The out point after the frame on screen',
        ViewerAction.toggleSound => 'The source viewer\'s sound on the laptop on or off',
        ViewerAction.jumpOut10 => '10 s before the out point',
        ViewerAction.jumpOut20 => '20 s before the out point',
        ViewerAction.jumpOut30 => '30 s before the out point',
      };

  /// The F1 sheet's note: what the key does on the projector's film.
  String viewerProgramNote(ViewerAction a) => switch (a) {
        ViewerAction.reverse => 'projector: never',
        ViewerAction.stop => 'projector: Pause (asks)',
        ViewerAction.forward => 'projector: Play at 1x',
        ViewerAction.clearBoth || ViewerAction.undo || ViewerAction.projectorWindow || ViewerAction.openSource ||
              ViewerAction.switchViewer || ViewerAction.closeSource =>
          '',
        ViewerAction.prevItem || ViewerAction.nextItem => 'projector: the playlist\'s selection',
        ViewerAction.split => 'source viewer only',
        _ when programSeekActions.contains(a) => 'projector: stopped film, Rehearsal or Setup',
        _ => '',
      };
  String get viewerSourceOnly => 'source viewer';
  String get viewerSharedKeys => 'With the keys on SOURCE, Space (play or stop), I and O (in, out), Alt+I and Alt+O, Up and Down '
      '(the marks), Enter (open the selected film) and 1 2 3 act on the source viewer, never on the projector.';
  String get projectorWindowMenu => 'Projector window full screen';
  String get projectorWindowAskTitle => 'Make the projector window a window?';
  String get projectorWindowAskBody => 'A film is loaded and the projector shows it: the audience will see the desktop around a '
      'smaller picture.';
  String get projectorWindowAskYes => 'Make it a window';
  String get projectorWindowAskNo => 'Keep it full screen';
  String get projectorWindowed => 'window on this screen';
  // 0.45.1 (P12o): the banner while the projector's window is minimized
  String projectorMinimized({required bool filmLoaded}) => filmLoaded
      ? 'The projector window is minimized while a film is loaded: the audience may see the desktop. Shift+F11 brings it back'
      : 'The projector window is minimized: the audience may see the desktop. Shift+F11 brings it back';
  String get itemNoMarks => 'No in or out point: the film plays whole. T opens it in the source viewer to set them by eye.';
  String get inOutChip => 'IN/OUT';
  String inOutChipSemantics(double? inS, double? outS) =>
      'in ${inS == null ? 'start' : FilmTime.format(inS)}, out ${outS == null ? 'end' : FilmTime.format(outS)}';
  String get undoButton => 'Undo';
  String get clearButton => 'Clear';

  // ---- 0.14.0 (P11c): split, intermission, INTERMISSION NOW -------------------------------------------

  /// The last frame of the part before a cut at [cut] (the cut is where the next frame starts).
  String cutTimecode(double cut, FrameRate r) => Timecode.format(Timecode.frameAt(cut - 0.5 / r.fps, r), r);
  String timecodeOf(double cut, FrameRate r) => 'last frame of part 1: ${cutTimecode(cut, r)}';
  String get splitButton => 'Split here';
  String get splitSourceOnly =>
      'SPLIT HERE works in the source viewer: T opens the selected film there (the film the audience sees is never cut under it).';
  String splitStripTitle(String where) => 'SPLIT HERE: $where. Part 2 begins with the next frame.';
  String get smartCutLooking => 'SMART CUT: looking 5 s either side for a scene change or a quiet moment ...';
  String smartCutFailed(String e) => 'SMART CUT could not look ($e). The frame on screen is a fine cut.';
  String get smartCutNothing => 'SMART CUT: no clear scene change or quiet moment within 5 s. The frame on screen is a fine cut.';
  String smartCutFound(int n) => 'SMART CUT found ${n == 1 ? 'a better place' : '$n better places'}: a click shows it in the picture.';
  String get cutExact => 'The frame on screen';
  String cutCandidate(CutCandidate c, FrameRate r) {
    final what = switch (c.kind) {
      CutKind.sceneQuiet => 'Scene change, quiet',
      CutKind.scene => 'Scene change',
      CutKind.quiet => 'Quiet moment',
    };
    final sign = c.offsetS >= 0 ? '+' : '-';
    final db = c.kind == CutKind.scene || c.levelDb == null ? '' : ', ${c.levelDb!.round()} dB';
    return '$what $sign${c.offsetS.abs().toStringAsFixed(1)} s$db';
  }

  String get splitNext => 'Split ...';
  String splitDialogTitle(String title) => 'Split "$title"';
  String get splitSave => 'Split';
  String splitCutLine(double cut, FrameRate r, CutCandidate? c) => c == null
      ? 'The cut: after ${cutTimecode(cut, r)}, the frame you chose. Part 1 ends with it; part 2 begins with the next frame.'
      : 'The cut: after ${cutTimecode(cut, r)}, SMART CUT\'s choice (${cutCandidate(c, r)}). Part 1 ends with that frame.';
  String splitPartTitle(int n) => 'Title of part $n (the playlist, Inclusia\'s screen, the phones)';
  String get splitIntermission => 'An intermission between the parts';
  String get splitIntermissionOn => 'The slide with its countdown on the projector; Inclusia and the phones say INTERMISSION.';
  String get splitIntermissionOff => 'No intermission: part 1 stops gently and part 2 waits, cued, for Play.';
  String get splitGentle => 'GENTLE STOP AND RESTART';
  String get splitFadeOut => 'Part 1 fades out (s)';
  String get splitFadeOutHint => 'to black and silence at its end';
  String get splitOverlap => 'Part 2 starts earlier (s)';
  String get splitOverlapHint => 'before the cut, so the audience finds its place again';
  String get splitFadeIn => 'Part 2 fades in (s)';
  String get splitFadeInHint => 'from black and silence';
  String get splitUndoNote => 'Ctrl+Z undoes the split; JOIN PARTS (Ctrl+J) makes one film again at any time.';
  String secondsProblem(double max) => 'a number of seconds, 0..${max.round()}';
  String splitDone(String title, int? lengthS) => lengthS == null
      ? 'Split: "$title" is two parts. Ctrl+Z undoes it.'
      : 'Split: "$title" is two parts with an intermission of ${(lengthS / 60).round()} min between them. Ctrl+Z undoes it.';

  String get intermissionWord => 'INTERMISSION';
  String get intermissionUnplanned => 'INTERMISSION NOW';
  String get intermissionMinutes => 'Length (minutes)';
  String get intermissionMinutesHint => '1 to 120; a minute more or less while it runs';
  String get intermissionMinutesProblem => 'a number of minutes, 1..120';
  String get intermissionEndLabel => 'At its end';
  String get intermissionEndGo => 'Waits for GO';
  String get intermissionEndAuto => 'Starts by itself';
  String get intermissionSilence => 'None: silence';
  String get intermissionSilenceButton => 'Silence';

  /// 0.45.1 (P12o): the house music's label by where the show's sound goes now ([out]: the output the app
  /// chose; `auto` only before it chose).
  String intermissionMusicOn(AudioOutput out) => switch (out) {
        AudioOutput.hall => 'House music in the hall',
        AudioOutput.laptop => "House music on the laptop's output",
        AudioOutput.none => 'House music (no sound: rehearsal)',
        AudioOutput.auto => 'House music (Inclusia, else the hall)',
        AudioOutput.hub => 'House music on Inclusia',
        AudioOutput.card => 'House music on the sound card',
      };

  /// 0.45.1 (P12o): what happens to the house music on [out] ([device]: the hall device's Windows name).
  String intermissionMusicHintOn(AudioOutput out, {String? device}) => switch (out) {
        AudioOutput.hall =>
          'Played on the hall output${device == null ? '' : ' ($device)'} while the slide shows; it fades out before the film',
        AudioOutput.laptop => "Played on the laptop's output (a rehearsal) while the slide shows; it fades out before the film",
        AudioOutput.none => 'Not heard: the show plays without sound (a rehearsal); with sound it fades out before the film',
        AudioOutput.auto =>
          'Played on Inclusia when it is connected, else on the hall output, while the slide shows; it fades out before the film',
        AudioOutput.hub => 'Played on every broadcast while the slide shows; it fades out before the film',
        AudioOutput.card => "Played on the sound card's routed outputs while the slide shows; it fades out before the film",
      };
  // 0.44.0 (P12m): an intermission's own picture
  String get intermissionPicture => 'Picture on the projector';
  String get intermissionPictureNone => 'None: the intermission slide';
  String get intermissionPictureSlideButton => 'The slide';
  String get intermissionPictureHint => 'Your own picture (PNG or JPG) instead of the intermission slide; "Back at" and the '
      'countdown are drawn over it';
  String get intermissionPictureMissing => 'not found: the intermission slide instead';
  // 0.45.1 (P12o): an example template's entry shows the player's own holding slide
  String get intermissionPictureHolding => "The holding slide (the player's own)";
  String get intermissionLevel => 'Music level (1..100)';
  String get intermissionLevelProblem => 'a whole number, 1..100';
  String get musicFiles => 'Music';
  String get intermissionEditorTitle => 'Intermission';
  String get intermissionTitleHint => 'The playlist\'s and Inclusia\'s words; the slide on the projector says ΔΙΑΛΕΙΜΜΑ · INTERMISSION';
  String get intermissionEditorNote =>
      'The slide shows "Back at" and the countdown; 15 s before the end the next film waits behind it, ready.';
  String get intermissionButton => 'Intermission';
  String get joinButton => 'Join parts';
  String intermissionRowLine(IntermissionConfig c) =>
      '${(c.lengthS / 60).round()} min, then ${c.end == IntermissionEnd.go ? 'GO' : 'by itself'}${c.music == null ? '' : ', music'}${c.picture == null ? '' : ', own picture'}';
  String intermissionRunningShort(IntermissionView v) => v.due ? 'its time came' : '${v.remainingText} left';
  String partChip(ShowItem it) => '${it.split!.part}/${it.split!.of}';
  String partChipSemantics(ShowItem it) => 'part ${it.split!.part} of ${it.split!.of} of ${it.split!.title}';
  String partInfo(ShowItem it) {
    final sp = it.split!;
    final cut = sp.cutS;
    final overlap = cut != null && it.inS != null ? cut - it.inS! : null;
    return 'Part ${sp.part} of ${sp.of} of "${sp.title}"'
        '${cut == null ? '' : ', cut at ${FilmTime.format(cut)}'}'
        '${overlap == null ? '' : ', starting ${overlap.toStringAsFixed(1)} s before it'}.'
        ' Subtitles and sound changes are offered for every part.';
  }

  String get fadeInField => 'Fade in (s)';
  String get fadeOutField => 'Fade out (s)';
  String get fadeHint => 'from or to black and silence; empty = none';
  String linkedAskTitle(String title) => 'Every part of "$title"?';
  String linkedAskBody(int n) => 'You changed the subtitles or the sound of one part. The $n parts play the same film: '
      'apply the change to every part?';
  String get linkedAskAll => 'Every part';
  String get linkedAskOne => 'This part only';
  String linkedSaved(int n) => 'Saved in the show file, for all $n parts.';
  String get joinNotPart => 'The selected item is not a part of a split film.';
  String get joinLastPart => 'This is the last part: select the part before it to join the two.';
  String joined(String title, int partsLeft) =>
      partsLeft <= 1 ? 'Joined: "$title" is one film again. Ctrl+Z undoes it.' : 'Joined: "$title" has $partsLeft parts now. Ctrl+Z undoes it.';
  String get intermissionAdded => 'Intermission added after the selected item: E edits it.';
  String get intermissionAlready => 'An intermission is already running.';
  String get intermissionNowNoFilm => 'INTERMISSION NOW stops a film that plays (or is paused) on the projector: none is.';
  String get noIntermission => 'No intermission is running.';
  String get intermissionNowButton => 'Intermission now';
  String get intermissionNowTitle => 'Intermission now?';
  String get intermissionNowBody =>
      'The film fades to black and silence (2 s) and stops; the intermission slide shows its countdown. At its end the film '
      'starts again 5 s before where it stopped, from black. The show report notes it as an incident.';
  String get intermissionNowYes => 'Intermission';
  String get intermissionNowBegan => 'Intermission now: the film reached its end before the answer, and its own intermission began.';
  String get intermissionNowGone => 'Intermission now: the film is not playing any more (it ended or was stopped); nothing was changed.';
  String intermissionEndAskTitle(PlayerAction a) => a == PlayerAction.playPause ? 'End the intermission now?' : 'End the intermission?';
  String intermissionEndAskBody(IntermissionView v) => v.due
      ? 'Its time has come.'
      : 'The audience has ${v.remainingText} of the intermission left (back at ${v.backAt}); the slide says so.';
  String get intermissionEndAskYes => 'End it';
  String get intermissionEndAskNo => 'Keep the intermission';
  String intermissionBackAt(String t) => 'Back at $t';
  String get intermissionDueShort => 'TIME';
  String intermissionNext(IntermissionView v) => v.nextTitle == null
      ? 'Nothing follows: the holding picture at its end.'
      : 'Next: ${v.nextTitle}${v.prepared ? ' (ready behind the slide)' : ''}'
          '${v.unplanned && v.resumeAt != null ? ', from ${FilmTime.format(v.resumeAt!)}' : ''}';
  String intermissionDueLine(IntermissionView v) => v.end == IntermissionEnd.auto
      ? 'Its time has come: the film starts by itself.'
      : 'Its time has come: GO (Space) starts ${v.nextTitle ?? 'the film'}.';
  String get minuteLess => '-1 min';
  String get minuteMore => '+1 min';
  String get fiveMinutesMore => '+5 min';
  String get intermissionGo => 'GO';
  String get intermissionResumeNow => 'Resume now';
  String intermissionCardSemantics(IntermissionView v) =>
      '${v.unplanned ? 'Intermission now' : 'Intermission'}, back at ${v.backAt}, ${v.remainingText} left';
  String announceIntermission(IntermissionView v) => 'Intermission, back at ${v.backAt}';
  String get announceIntermissionMinute => 'One minute of the intermission left';
  String announceIntermissionDue(IntermissionView v) => intermissionDueLine(v);

  // ---- 0.16.0 (P11e): the Edit panel, the multi-selection, Auto-play all ----------------------------

  String editingTitle(ShowItem it) => 'Inspector: ${it.displayTitle}';
  String get editPanelEmpty => 'Select an item of the playlist (Up, Down, a click) to edit it here.';
  String get editPanelHint => 'Saved in the show file as you go: Enter or Tab keeps a typed value, Esc puts it back. '
      'Ctrl+Z undoes (outside a text field).';
  String editSourceShows(String title) => 'SOURCE shows "$title": the Inspector follows the playlist\'s selection.';
  String get editSourceFilm => 'The SOURCE film in the Inspector';
  String editSaved(String field) => '$field: saved';
  String editNotSaved(String field, String why) => '$field: not saved. $why';
  String get setFromSource => 'From SOURCE';
  String setFromSourceHint(bool isIn) => isIn
      ? 'The in point at the frame on screen in the source viewer'
      : 'The out point after the frame on screen in the source viewer';
  String get setFromSourceOff => 'T opens this film in SOURCE: then From SOURCE sets the points by eye.';
  String subOffsetLabel(SubRole r) => r == SubRole.bottom ? 'Bottom offset (s)' : 'Top offset (s)';
  String get subOffsetHint => 'seconds: + later, - earlier';
  String get subOffsetProblem => 'A number of seconds (for example -0.3).';
  String partsAll(int n) => 'Subtitles, sound and frame rate: for all $n parts';
  String get overlapLabel => 'Overlap (s)';
  String get overlapHint => 'how much of the part before it this part plays again';
  String get undoEdit => 'Undo';
  String undoEditHint(bool can) => can ? 'Undo the last change (Ctrl+Z)' : 'Nothing to undo';
  String get noFilmTitle => 'no film chosen';
  String get startModeLabel => 'At the start time';
  String get startModeAutoShort => 'by itself';

  // The multi-selection
  String selectedCount(int n) => n == 1 ? 'One item selected' : '$n items selected';
  String multiTitle(int n) => '$n items selected';
  String get multiEndAction => 'At the end, for all of them';
  String get multiMixed => 'not the same: choose one for all';
  String multiIntermissions(int n) =>
      n == 1 ? 'The intermission among them keeps its own end (GO or by itself).' : 'The $n intermissions among them keep their own end (GO or by itself).';
  String get multiHint => 'Shift+click or Shift+Up/Down: a range. Ctrl+click: one more or one less. Ctrl+A: all. '
      'Esc or a plain click: one item again. Every other setting: one item at a time.';
  String endActionsSet(int n, EndAction a) =>
      'At the end: ${endActionLong(a)}, for ${n == 1 ? 'one film' : '$n films'}. Ctrl+Z undoes it.';
  String get endActionsSame => 'They all have it already: nothing changed.';
  String get multiSelectMouseKeys => 'Shift/Ctrl + click';
  String get multiSelectMouse => 'In the playlist: select a range (Shift) or one more or one less item (Ctrl)';

  // Auto-play all
  String get autoPlayButton => 'Auto-play all';
  String get autoPlayHint => 'Every film then the next (the next item starts at once), but the last item, which keeps its own';
  String autoPlayDone(EndActionPlan p) => [
        'Auto-play all: ${p.changed.length == 1 ? 'one film' : '${p.changed.length} films'} now go on to the next item.',
        'The last item keeps its own end.',
        if (p.keptTimed.isNotEmpty)
          p.keptTimed.length == 1
              ? 'One film keeps its own end: the item after it has a start time.'
              : '${p.keptTimed.length} films keep their own end: the items after them have a start time.',
        if (p.intermissions.isNotEmpty) multiIntermissions(p.intermissions.length),
        'Ctrl+Z undoes it.',
      ].join(' ');
  String get autoPlayNothing => 'Auto-play all: every film already goes on to the next (the last item keeps its own).';

  // ---- 0.17.0 (P11f): the Edit panel's tabs, keys in tooltips, the monitor's ON/OFF button --------

  /// A button's tooltip: its name and its key (the keys are not drawn on the buttons any more).
  String keyTooltip(String label, String key) => '$label ($key)';
  String editTabName(String tab) => switch (tab) {
        'playback' => 'Playback',
        'subtitles' => 'Subtitles',
        'intermission' => 'Intermission',
        _ => 'Film',
      };
  String editTabSemantics(String name, int i, int n) => '$name tab, $i of $n';
  String get editTabsHint => 'Ctrl+Tab, Ctrl+Shift+Tab or the arrows on the tabs switch tabs';
  String editTabShown(String name) => '$name tab';
  String get editTabsLabel => 'Inspector tabs';
  String get editTabsKeysAction => 'The Inspector: the next / the previous tab (also the arrows on its tabs)';
  String get blackoutLiftTip => 'Lift BLACKOUT';
  /// The Edit panel's From SOURCE button inside the in and out fields (its tooltip says the rest).
  String get setFromSourceShort => 'From SOURCE';
  String partsAllShort(int n) => 'All $n parts';
  String editSourceShowsShort(String title) => 'SOURCE shows "$title"';
  String monitorButtonTip(bool on, Msg? off) => on
      ? 'Confidence monitor on: a click (or M) turns it off'
      : off == null
          ? 'Confidence monitor off: a click (or M) turns it on (a small picture of the projector, about 1 s behind)'
          : 'Confidence monitor off: ${msg(off)}. A click (or M) turns it on again';
  String monitorButtonSemantics(bool on, Msg? off) =>
      on ? 'Confidence monitor on. Button: turns it off, key M' : 'Confidence monitor off${off == null ? '' : ': ${msg(off)}'}. Button: turns it on, key M';

  // ---- 0.39.0 (P12f): the film's own metadata ---------------------------------------------------------------
  String get creditsNoFilm => 'Alt+C marks where the credits start: open a film in the source viewer (T), or load one on the projector.';
  String creditsMarked(String title, String at) =>
      'The credits of $title start at $at: kept with the film (the Inspector offers a lights cue and an earlier end).';
  String get filmInfoButton => 'Film information';
  String filmInfoTip(String title, String source) => 'Film information. The title "$title" comes from ${metaSource(source)}';
  String filmInfoTitle(String title) => 'Film information: $title';
  String metaSource(String source) => switch (source) {
        'operator' => 'what was typed here',
        'programme' => 'the programme',
        'nfo' => 'the Kodi NFO beside the film',
        'dcp' => "the DCP's title",
        'tags' => "the file's tags",
        'file name' => 'the file name',
        _ => source,
      };
  String get infoTitle => 'Title';
  String get infoOriginalTitle => 'Original title';
  String get infoYear => 'Year';
  String get infoDirector => 'Director';
  String get infoCountry => 'Country';
  String get infoGenre => 'Genre';
  String get infoSynopsis => 'Synopsis';
  String get infoNotRead =>
      'Not read yet: the film is read by itself after it is added (or with Check film in its menu), never while a film is on the projector.';
  String get infoPicture => 'Picture';
  String infoHdr(String kind, {required bool projectorHdr}) =>
      kind == 'SDR' ? 'SDR' : (projectorHdr ? '$kind: sent as HDR to the projector' : '$kind: tone-mapped to SDR for the projector');
  String get infoDv5 => 'Dolby Vision without an HDR10 or SDR base: convert it with prepare_film (the pre-show check fails)';
  String infoInterlaced(String? order) => 'interlaced${order == null ? '' : ' ($order)'}: mpv deinterlaces it';
  String get infoCover => 'Cover';
  String infoCoverFrom(String kind) => switch (kind) {
        'poster' => 'a poster beside the film',
        'embedded' => "the film's own cover",
        _ => 'a frame of the film',
      };
  String get infoSound => 'Sound';
  String audioNote(String kind, int track, String profile) => switch (kind) {
        'atmos' => 'track $track: Dolby Atmos ($profile): plays as its 5.1 or 7.1 bed, the height sounds are not sent',
        'dtsx' => 'track $track: DTS:X ($profile): plays as its 5.1 or 7.1 bed, the height sounds are not sent',
        _ => 'track $track: Dolby TrueHD (lossless): decoded to PCM',
      };
  String dialnormHint(int track, int db) =>
      'track $track: Dolby dialnorm $db dB: its dialogue sits near $db LUFS as mixed (a hint for the loudness measure)';
  String get infoChapters => 'Chapters';
  String get infoNone => 'none';
  String infoChapter(String at, String title) => '$at  $title';
  String get creditsHeading => 'Credits';
  String creditsAt(String at, String source, String? chapter) =>
      source == 'operator' ? 'start at $at (marked with Alt+C)' : 'start at $at (the chapter "${chapter ?? ''}")';
  String get creditsNone => 'not known: Alt+C at the first frame of the credits marks them (in the source viewer or on the projector)';
  String get creditsCue => 'Add a lights cue (credits)';
  String get creditsCueTip => "A cue at the credits that sets the venue's credits light scene; nothing is added by itself";
  String get creditsEnd => 'End the film there';
  String get creditsEndTip => "The out point at the credits: the film's end action comes there (the credits are not shown)";
  String creditsCueAdded(String at) => 'A lights cue (credits) at $at was added.';
  String creditsEndSet(String at) => 'The out point is at the credits ($at).';
  String get creditsCueThere => 'a credits lights cue is there';
  String get placesHeading => 'Intermission places';
  String placesNote(int n) => n == 0
      ? 'none from the film (no chapter or DCP reel between 40 and 60 % of it)'
      : 'from its chapters and DCP reels: in the source viewer (T), go there, then SPLIT HERE (Ctrl+B)';
  String place(String kind, String label, String at) => kind == 'reel' ? '$at  reel $label' : '$at  "$label"';
  String get placesStrip => 'From the film:';
  String placeTip(String kind, String label) => kind == 'reel' ? 'The cut at the start of reel $label' : 'The cut at the chapter "$label"';
}

/// A projector command the operator gives (the panel's buttons).
enum ProjectorCommandKind { powerOn, powerOff, muteOn, muteOff, input }

/// 0.45.1 (P12o): the house music's label and hint for the show [AudioConfig] plays to now (the words are
/// [AppStrings.intermissionMusicOn] and [AppStrings.intermissionMusicHintOn], in each language).
extension IntermissionMusicWords on AppStrings {
  String intermissionMusicFor(AudioConfig audio) => intermissionMusicOn(audio.output);
  String intermissionMusicHintFor(AudioConfig audio) =>
      intermissionMusicHintOn(audio.output, device: audio.isHall ? audio.deviceName : null);
}
