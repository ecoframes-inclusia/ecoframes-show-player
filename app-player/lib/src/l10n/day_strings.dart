// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, items 18 and 21; our choices of 2026-10-26 "as drawn"): the words of the day's programme (the
/// day strip, running late and its one shift, each playlist item in plain words, the readiness chips, the waiting
/// screen, the missed start) and of the one Inspector (its summary, sections, buttons, easy time typing, subtitles by
/// language). English here, Greek in [DayTextEl] (day_strings_el.dart: every member overridden; test/p15_day_test.dart
/// checks it).
library;

import 'package:player_core/player_core.dart';

/// The Inspector's sections (item 21), in their order.
enum InspectorSection { whatPlays, sound, subtitles, startEnd, beforeFilm, intermission }

class DayText {
  const DayText();

  // ---- item 18: the day strip ------------------------------------------------------------------------

  String get dayLabel => 'The day';
  String get onTime => 'On time';
  String runningLate(int min) => 'Running $min min late';
  String dayEnds(String t) => 'ends $t';
  String get nowMark => 'now';
  String blockTip(String title, String? from, String? to) =>
      from == null ? title : (to == null ? '$title: from $from' : '$title: $from to $to');
  String daySemantics(int items, String? ends, bool onTime, int late) =>
      'The day: $items items${ends == null ? '' : ', ends $ends'}, ${onTime ? 'on time' : 'running $late min late'}';

  /// What running late does to the next start.
  String lateLine(String title, String planned, String expected, int min) =>
      '$title would start at $expected, not $planned ($min min late).';
  String shiftButton(int min) => 'Shift the next start by $min min';
  String shiftTip(String title, String from, String to) =>
      'The start of $title moves from $from to $to (written into the show file and the show log; Ctrl+Z undoes it).';
  String get keepButton => 'Keep the time';
  String keepTip(String title, String at) => '$title keeps $at: it starts when the film before it ends, or waits for GO.';
  String shifted(String title, String to) => 'The start of $title is now $to';
  String kept(String title, String at) => '$title keeps its time $at';

  // ---- item 18: each item in plain words ----------------------------------------------------------------

  String startHow(StartHow h, String? at) => switch (h) {
        StartHow.byItselfAt => 'Starts by itself at $at',
        StartHow.goAt => 'At $at it waits for GO',
        StartHow.afterPrevious => 'After the previous film',
        StartHow.byHand => 'By hand (GO)',
      };
  String after(AfterIt a) => switch (a) {
        AfterIt.holding => 'then the holding picture',
        AfterIt.getsReady => 'then the next film gets ready',
        AfterIt.nextPlays => 'then the next film',
        AfterIt.black => 'then black',
        AfterIt.lastFrame => 'then the last frame stays',
        AfterIt.waitsForGo => 'then it waits for GO',
        AfterIt.last => 'the last item',
      };
  String lengthEnds(String length, String? end) => end == null ? length : '$length, ends $end';
  String get lengthUnknown => 'length not known yet';

  /// The item's readiness chip.
  String get ready => 'Ready';
  String get notChecked => 'Not checked yet';
  String get checking => 'Being checked';
  String problemKind(String kind) => switch (kind) {
        'film' => 'film file',
        'audio' => 'sound',
        'filmtracks' => 'sound and languages',
        'names' || 'promise' => 'languages for guests',
        'subs' || 'filmsubs' || 'subnorms' => 'subtitles',
        'picture' => 'picture',
        'preshow' => 'pre-show',
        'intermission' || 'intermission_picture' => 'intermission',
        _ => 'check',
      };
  String problemChip(String kind, {required bool fix}) => fix ? '${problemKind(kind)}: to fix' : '${problemKind(kind)}: to check';
  String filmCheckChip(int errors, int warnings) => errors > 0 ? 'film: $errors to fix' : 'film: $warnings to check';

  /// 0.56.5 (F05): the film's check read and marked Checked (its notes stay in the report).
  String filmChecked(int notes) => 'film: checked ($notes ${notes == 1 ? 'note' : 'notes'})';
  String get filmCheckedTip =>
      "The film's check was read and marked Checked (or its Sound and languages confirmed). It asks again when the film or "
      'its notes change; a point to fix is never cleared this way.';

  /// 0.56.5 (F05): the Check film report's button.
  String get checkedButton => 'Checked';
  String get checkedButtonTip => "I read the notes: the playlist shows the film as checked until the film or its notes change";
  String checkedSaved(String title) => '$title: the check is marked checked';
  String chipTip(String what, String todo) => todo.isEmpty ? what : '$what\nWhat to do: $todo';
  String rowSemantics(String title, String how, String length, String after, String ready) => '$title. $how. $length. $after. $ready.';

  // ---- item 18: the waiting screen ------------------------------------------------------------------------

  String get next => 'Next';
  String waitStarts(StartMode m, String at) => m == StartMode.auto ? 'Starts by itself at $at' : 'At $at it waits for GO (Space)';
  String armLine(String arm, {required bool holding}) =>
      'At $arm the film gets ready, paused; the screen keeps ${holding ? 'the holding picture' : 'black'}.';
  String armedLine({required bool holding}) =>
      'The film is ready, paused; the screen shows ${holding ? 'the holding picture' : 'black'}.';
  String get dueLine => 'Its time has come: Space starts it.';
  String waitSemantics(String title, String countdown, String how) => 'Next: $title, in $countdown. $how';

  // ---- item 18: the missed start ----------------------------------------------------------------------------

  String missedWhat(String title, String at) => '$title did not start at $at';
  /// The missed start's why in one line (the full text under Details); [full] makes a core message's own words.
  String missedWhy(Msg why, String Function(Msg) full) => whyShort(rootWhy(why).code) ?? '${full(why)}.';
  String? whyShort(String code) => switch (code) {
        'sched.stalled' => 'The laptop was asleep.',
        'sched.clock_moved' => "The laptop's clock changed (or it slept).",
        'sched.opened_after' => 'The show was opened after its time.',
        'sched.blocked_at_time' || 'sched.other_loaded' => 'Another film was still on.',
        'sched.arm_failed_at_time' => 'The film could not be made ready.',
        'sched.not_armed' => 'It was not ready in time.',
        'sched.disarmed' || 'sched.disarmed_operator' || 'sched.disarmed_other' => 'It was set not to start by itself.',
        'sched.restarted' => 'The Show Player restarted before it.',
        _ => null,
      };
  String missedKeys({required bool canStart}) => canStart ? 'Space: start it now  ·  Esc: skip it' : 'Esc: skip it (a film plays now)';
  String get details => 'Details';
  String get hideDetails => 'Hide details';

  /// The reason inside a missed or disarmed note (`sched.missed`: "missed: why").
  static Msg rootWhy(Msg m) {
    var x = m;
    for (var i = 0; i < 4; i++) {
      final w = x.args['why'];
      if (w is Msg && const {'sched.missed', 'sched.disarmed_by', 'sched.disarmed_alert'}.contains(x.code)) {
        x = w;
        continue;
      }
      break;
    }
    return x;
  }

  // ---- item 21: the Inspector ----------------------------------------------------------------------------

  String section(InspectorSection s) => switch (s) {
        InspectorSection.whatPlays => 'What plays',
        InspectorSection.sound => 'Sound and languages',
        InspectorSection.subtitles => 'Subtitles',
        InspectorSection.startEnd => 'Start and end',
        InspectorSection.beforeFilm => 'Before the film',
        InspectorSection.intermission => 'Intermission',
      };

  String sectionHint(InspectorSection s) => switch (s) {
        InspectorSection.whatPlays => 'The title on the screen, the film file, the in and out points.',
        InspectorSection.sound => "The film's languages: which go to the headphones, the phones and the speaker.",
        InspectorSection.subtitles => 'Which subtitles show at the bottom and at the top, earlier or later; the subtitle files.',
        InspectorSection.startEnd => 'How the film starts and what happens at its end.',
        InspectorSection.beforeFilm => 'What plays before this film (a pre-show), timed back from its start.',
        InspectorSection.intermission => 'The fades for a break (any film may have them) and the parts of a film in two parts.',
      };

  /// The summary's one sentence.
  String get thisFilm => 'This film';
  String languages(int n, int headphones) => '$n ${n == 1 ? 'language' : 'languages'} ($headphones to headphones, all to phones)';
  String get soundNotRead => 'its sound not read yet';
  String subtitlesAt(String? bottom, String? top) => bottom == null && top == null
      ? 'no subtitles'
      : [if (bottom != null) '$bottom subtitles at the bottom', if (top != null) '$top at the top'].join(', ');
  String sentence(List<String> parts) => '$thisFilm: ${parts.join(' - ')}';
  String problems(int n) => n == 1 ? '1 to fix' : '$n to fix';
  String goTo(String section) => 'Go to $section';
  String get noFile => 'no film file';

  /// Few choices as buttons, with the playlist's words.
  String get howStarts => 'How does it start?';
  String get byHand => 'By hand (GO)';
  String get byItself => 'By itself at a time';
  String get goAtTime => 'At a time, waits for GO';
  String get atTime => 'At';
  String get timeHint => '2200, 22.00 or 22:00';
  String get timeError => 'Write the time like 22:00';
  String getsReadyAt(String arm, {required bool holding}) =>
      'It gets ready at $arm, paused, behind ${holding ? 'the holding picture' : 'black'}.';
  String get whatAtEnd => 'What happens at the end?';
  String endChoice(EndAction a) => switch (a) {
        EndAction.holding => 'Holding picture',
        EndAction.cueNext => 'The next film gets ready',
        EndAction.next => 'The next film plays',
        EndAction.black => 'Black',
        EndAction.hold => 'The last frame stays',
      };
  String get fadeIn => 'Fade the picture in';
  String get fadeOut => 's and out';
  String get seconds => 's';
  String fadeSemantics(String which) => 'Fade $which, seconds';

  /// Subtitles by language.
  String role(SubRole r) => r == SubRole.bottom ? 'Bottom' : 'Top';
  String roleLine(SubRole r, String? language) => '${role(r)}: ${language ?? 'none'}';
  String get anotherLanguage => 'a language not known';
  String get earlier => 'Earlier';
  String get later => 'Later';
  String earlierTip(SubRole r) => '${role(r)} subtitles 0.1 s earlier (Shift: 1 s)';
  String laterTip(SubRole r) => '${role(r)} subtitles 0.1 s later (Shift: 1 s)';
  String shiftShown(String v) => 'shift $v s';

  /// Save always pressable.
  String get changedDot => 'Changed, not saved yet';
  String fixFirst(String section, String what) => 'Save waits: $section: $what';
  String get keysIcon => 'Keys';

  /// The docked panel and the window.
  String get toWindow => 'Open as a window';
  String get toPanel => 'Dock as a panel';
  String several(int n) => '$n films selected: a change applies to all';

  // ---- 0.56.8: how it starts and what happens at the end, from the playlist row ---------------------------

  /// The row's right-click menu: its two entries.
  String get menuStart => 'How it starts...';
  String get menuEnd => 'At the end...';

  /// The row's start and end words are buttons (screen readers hear this after the words).
  String get changeIt => 'click or Enter: change it';

  /// "After the previous film" is not a choice of its own: the end of the item before it decides it.
  String afterPreviousHint(String previous) => 'It starts when $previous ends: change the end of $previous...';
  String changeTime(String at) => 'Change the time ($at)...';

  /// The film on the projector: its end may change while it plays, its start may not.
  String get startLocked => 'OUTPUT LOCKED: on the projector, its start cannot change until it stops (its end can)';

  /// An intermission's end, as its row says it (strings.dart intermissionRowLine).
  String interThen(IntermissionEnd e) => e == IntermissionEnd.go ? 'then GO' : 'then by itself';

  /// The status line after a change from the row.
  String rowSet(String title, String words) => '$title: $words. Ctrl+Z undoes it.';
}
