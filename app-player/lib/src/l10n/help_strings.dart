// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.48.0 (P14, our item 10d): the words of the ? help mode, the first-start tour and the Help menu. English
/// here, Greek in [HelpTextEl] (help_strings_el.dart: every member overridden; test/help_test.dart checks it).
library;

import '../workspace/layout.dart' show PanelId, PanelTabs;

/// The parts of the screen the help mode explains beyond their panel (features/help/help_layer.dart [HelpTarget]).
enum HelpTopic {
  verdict,
  statusAuracast,
  statusWifi,
  statusSpeaker,
  statusUsb,
  statusCaptions,
  alarms,
  channelRow,
  auracastChips,
  boardLine,
  broadcastRow,
  blackout,
  lightsUp,
  transport,
  outputs,
  clock,
  workspaceTabs,
  panelsButton,
  levelLabel,
  readiness,
  engineLine,
  showMenu,
  settings,
  help,
  dayStrip,
  waiting,
}

class HelpText {
  const HelpText();

  // ---- the help mode -----------------------------------------------------------------------------------

  String get modeBanner => 'Help: click any part of the screen to see what it is.';
  String get modeLeave => 'Leave help';
  String get modeLeaveKeys => 'Esc or ?';
  String get modeNothing => 'Nothing to explain here: click a panel, a button or a line.';
  String get close => 'Close';
  String inPanel(String panel) => 'In the $panel panel';
  String get thisPart => 'This';
  String get tryTour => 'The tour shows the main screen in 2 minutes (Help menu).';

  // ---- the Help menu (the ? button in the title bar) -----------------------------------------------------

  String get menuTip => 'Help: what each part of the screen is, the keys, the 2-minute tour.';
  String get menuHelpMode => 'What is this? (click any part)';
  String get menuKeys => 'Every key';
  String get menuTour => 'The 2-minute tour';
  String get menuGuide => 'The operator guide (PDF)';
  String get guideMissing => "The operator guide's PDF is not next to the app (docs/operator-guide.pdf in the package).";

  // ---- the tour --------------------------------------------------------------------------------------------

  String get tourNext => 'Next';
  String get tourBack => 'Back';
  String get tourSkip => 'Skip the tour';
  String get tourDone => 'Done';
  String tourStep(int i, int n) => '$i of $n';
  String get tourAgain => 'You can see the tour again from the Help menu (the ? at the top right).';

  /// The steps: (title, text).
  List<(String, String)> get tourSteps => const [
        (
          'Welcome to the Show Player',
          'It plays the films on the projector and sends every language to Inclusia: headphones, phones and the '
              "hall's speaker. This tour shows the main screen in 2 minutes. Nothing you click now changes the show."
        ),
        (
          'The safety buttons',
          'BLACKOUT (key B) takes the picture off at once; the sound goes on. LIGHTS UP (U) brings the house lights '
              'up. They never ask and are always here. Each button shows its key under its name.'
        ),
        (
          'The film buttons',
          'Pause or play (Space) and the next film (N). Holding picture, Stop the film and Intermission end the film: '
              'during a film they first say what will happen and ask.'
        ),
        (
          'The playlist',
          'The films of the day, in order. Each says how it starts, its length and what happens after it. Double-click '
              'a film to edit it; Enter gets the selected one ready.'
        ),
        (
          'Now playing and the timecode',
          'What plays now, how much is left and what comes next. Before a timed start the timecode shows the '
              'countdown.'
        ),
        (
          'Inclusia: one answer',
          'The top line says All good, or the first problem with what to do. Under it, one line each for headphones, '
              'phones, the speaker and the film sound.'
        ),
        (
          'One row per language',
          'Each row is one language: its level, and where it goes (headphones, phones with how many listen, the '
              'speaker). Click a row to follow that language from the film to the guests.'
        ),
        (
          'The top bar',
          'The workspaces as tabs (Setup, Rehearsal, Show, Auracast & Wi-Fi), the Panels list, the readiness chip '
              '(Ready for the doors, or what is left), your user level and Settings.'
        ),
        (
          'Help is always here',
          'Press ? and click any part of the screen to see what it is. F1 lists every key. The ? button at the top '
              'right has this tour and the guide.'
        ),
      ];

  // ---- what each part is -----------------------------------------------------------------------------------

  String topicTitle(HelpTopic t) => switch (t) {
        HelpTopic.verdict => 'The verdict line',
        HelpTopic.statusAuracast => 'Headphones (Auracast)',
        HelpTopic.statusWifi => 'Phones (Wi-Fi)',
        HelpTopic.statusSpeaker => 'The speaker',
        HelpTopic.statusUsb => 'The film sound (USB card)',
        HelpTopic.statusCaptions => 'Subtitles on phones',
        HelpTopic.alarms => 'Alarms',
        HelpTopic.channelRow => 'A language row',
        HelpTopic.auracastChips => 'Auracast at a glance',
        HelpTopic.boardLine => 'An Auracast board',
        HelpTopic.broadcastRow => 'A broadcast',
        HelpTopic.blackout => 'BLACKOUT',
        HelpTopic.lightsUp => 'LIGHTS UP',
        HelpTopic.transport => 'The film buttons',
        HelpTopic.outputs => 'Where the picture and sound go',
        HelpTopic.clock => 'The clock',
        HelpTopic.workspaceTabs => 'The workspaces',
        HelpTopic.panelsButton => 'Panels',
        HelpTopic.levelLabel => 'The user level',
        HelpTopic.readiness => 'Ready for the doors',
        HelpTopic.engineLine => 'The film player',
        HelpTopic.showMenu => 'Show file',
        HelpTopic.settings => 'Settings',
        HelpTopic.help => 'Help',
        HelpTopic.dayStrip => "The day's programme",
        HelpTopic.waiting => 'Waiting for the next film',
      };

  String topicText(HelpTopic t) => switch (t) {
        HelpTopic.verdict => 'One answer for Inclusia: All good (how many languages play, how many phones listen), or '
            'the first problem in plain words with What to do. It agrees with the readiness chip at the top. A problem '
            'shows after about 3 seconds; the show log has it at once.',
        HelpTopic.statusAuracast => 'How many headphone broadcasts are on air, whether the Auracast boards are '
            'connected, and the sync delay. Headphones never report back, so there is no listener count for them.',
        HelpTopic.statusWifi => 'How many phones listen, and whether the Wi-Fi has room (airtime). OVER means the access '
            "point's multicast rate is too low: the Technician sets it higher.",
        HelpTopic.statusSpeaker => "What the hub's own speaker plays, and its volume (local listening); and what the line "
            'out plays, on a hub with the DAC board.',
        HelpTopic.statusUsb => "The film's sound from this laptop to Inclusia: how many channels, whether it streams, and "
            'any gaps (underruns).',
        HelpTopic.statusCaptions => 'The subtitle and audio description texts phones get now, by kind and language. It '
            'shows once Inclusia keeps a list.',
        HelpTopic.alarms => "Inclusia's alarms on one line. Click it for the full texts, each with what to do, and a "
            'short history of what recovered and when.',
        HelpTopic.channelRow => 'One version: its name, what it is (AD, HOH, kids, original), Stereo or Mono, its level '
            '(two bars for stereo: left on top, right below), and its routes: headphones (Auracast), phones (with how many '
            'listen), the speaker and the line out. A tick means it gets there; ! or a cross says what is wrong. Click the '
            'row to follow the language from the film to the guests.',
        HelpTopic.auracastChips => 'How many broadcasts are on air, the sync delay, the measured path and a warning '
            'when the phones are full.',
        HelpTopic.boardLine => 'One Auracast board: connected or no link, its firmware, and its load. Click for the '
            'details (link counters, drift, input).',
        HelpTopic.broadcastRow => "One headphone broadcast: its slot, name, level and state (on air, no link, CLIP, "
            'ROUTE?). Click for the details and the routing check.',
        HelpTopic.blackout => 'Takes the picture off the projector (key B); the film and its sound go on, so guests '
            'still hear their language. Hold B or the button for half a second (a fill shows it) or press twice: no '
            'accidental blackout, still fast. The same brings the picture back. It never asks.',
        HelpTopic.lightsUp => 'Brings the house lights up to full (key U) and holds them there; the light cues wait. '
            'Shift+U releases them.',
        HelpTopic.transport => 'Pause or play (Space), the next film (N), and the buttons that end the film: Holding '
            'picture (H), Stop the film (Ctrl+.) and Intermission (Ctrl+I). During a film these ask first, Pause too, and '
            'say what will happen (Enter = yes, Esc = no).',
        HelpTopic.outputs => 'Where the picture goes (the projector or a window) and where the sound goes (Inclusia, the '
            'hall, this laptop). A tick means as planned; ! means something to check.',
        HelpTopic.clock => "Athens time, the schedule's clock. During a film it also says when the film ends.",
        HelpTopic.workspaceTabs => 'Four ready layouts of the panels: Setup, Rehearsal, Show and Auracast & Wi-Fi '
            '(Alt+1..Alt+4). A dot means you changed that layout; Panels > Reset puts it back.',
        HelpTopic.panelsButton => 'Every panel by its job, with what it is for: open or close one, find one, or reset '
            'this workspace.',
        HelpTopic.levelLabel => 'Operator (plain words) or Technician (codes, setup and tools). Click to change it in '
            'Settings > You and this laptop; no PIN. Every panel follows it at once.',
        HelpTopic.readiness => 'The one readiness answer: Ready for the doors, or how many things are left. Click for the '
            'list, each with what to do. It agrees with the Inclusia verdict.',
        HelpTopic.engineLine => 'The film player (mpv). At the Operator level it shows only when it has a problem, with '
            'what to do.',
        HelpTopic.showMenu => 'Open, start or save a show file; import a programme; print the run sheet.',
        HelpTopic.settings => 'This laptop and this show: language, user level, the halls, the projector, sound, '
            'Inclusia (Ctrl+,).',
        HelpTopic.help => 'This help: what each part is (press ?), every key (F1), the 2-minute tour and the guide.',
        HelpTopic.dayStrip => "The day's items as blocks with the end of the day, and On time or Running late. When "
            'late, one button offers to shift the next start; nothing shifts by itself.',
        HelpTopic.waiting => 'The next film, a big countdown to its start, and what happens at the get-ready time.',
      };

  /// A panel's explanation (the help mode, a click anywhere in it): what it is for, then how to use it.
  String panelText(PanelId p, String? tab) => switch ((p, tab)) {
        (PanelId.playlist, _) => 'The films and items of the show, in order. Each says how it starts (by hand, by '
            'itself at a time, after the previous one), its length and end, and what happens after it. Click to select, '
            'double-click to edit, drag to reorder; Enter gets the selected item ready.',
        (PanelId.nowPlaying, _) => 'What plays now: its state, the progress, what comes next. Waiting for a timed '
            'start, it shows the countdown and what happens at the get-ready time.',
        (PanelId.timecode, _) => 'The big timecode of the film and the time left; before a timed start, the countdown.',
        (PanelId.kit, _) => 'Inclusia, the box that sends every language to the guests. The top line is the one answer '
            '(All good, or what to do); then headphones, phones, the speaker and the film sound; then one row per '
            'language with where it goes. Click a row to follow that language.',
        (PanelId.subtitles, _) => "The film's subtitles at the bottom and the top: on or off, and earlier or later "
            '([ and ], Shift for the top ones).',
        (PanelId.cues, _) => 'Prompts and cues during the film (lights, sound, notes) and what to do now.',
        (PanelId.logs, PanelTabs.kitLog) => "Inclusia's own log (Technician).",
        (PanelId.logs, _) => 'What happened today, with the time: every start, stop, alarm and change. It goes into '
            'the day report.',
        (PanelId.checks, _) => 'The checks before the doors open: the power plan, the films, Inclusia, the phones. Each '
            'line says what to do; the top says Ready for the doors or what is left.',
        (PanelId.preview, _) => 'The program monitor (what the projector shows) and a preview of any film without '
            'touching the projector. M turns the monitor on or off.',
        (PanelId.edit, _) => "The Inspector: the selected item's settings: what plays, sound and languages, subtitles, "
            'start and end, before the film, the intermission.',
        (PanelId.projector, _) => 'The projector over the network: power, picture mute and input.',
        (PanelId.patterns, _) => 'Test pictures on the projector and the sound check through Inclusia, for setting up '
            'the hall.',
        (PanelId.music, _) => 'Radio streams and music for before the show and the intermission.',
        (PanelId.announcements, _) => "The festival's recorded announcements, each in its own language.",
        (PanelId.broadcasts, _) => 'Auracast, the headphone broadcasts: the boards and one short row per broadcast. '
            'Click a board or a row for the details.',
        (PanelId.routing, _) => 'Which USB channel each broadcast plays, and the routing check (Technician).',
        (PanelId.transmitters, _) => "The Auracast boards' details: link counters, firmware, input, drift, CPU "
            '(Technician).',
        (PanelId.kitSetup, PanelTabs.profiles) => "Inclusia's profiles (Technician).",
        (PanelId.kitSetup, _) => "Inclusia's tools: firmware, sync time, tests (Technician).",
      };

  String get helpKeyName => 'Help: what is this';
}
