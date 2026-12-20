// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, our items 14b and 12): the words of training mode: the TRAINING banner, the tasks' answers
/// window, the sheet window, and (from player_core's [TrainingWords]) the tasks, their answers and the sheet. English
/// here, Greek in [TrainingTextEl] (training_strings_el.dart: every member overridden, the core's too;
/// test/p15_training_test.dart checks it).
library;

import 'package:player_core/player_core.dart';

import 'strings.dart';
import 'training_strings_el.dart';

/// The training words in [s]'s language.
TrainingText trainingTextOf(AppStrings s) => s.locale.languageCode == 'el' ? const TrainingTextEl() : const TrainingText();

class TrainingText extends TrainingWords {
  const TrainingText();

  // ---- the banner (always visible in a training run) ------------------------------------------------------

  String get banner => 'Training';
  String get bannerTip => 'Training mode: a pretend Inclusia runs on this laptop. Nothing reaches the guests, nothing is '
      "written to Inclusia, and the film's sound goes nowhere (or to this laptop's own output). Close the player to end it.";
  String get starting => 'Starting the pretend Inclusia...';
  String nextTask(int n, int of, String title) => 'Next: task $n of $of - $title';
  String allDone(int n) => 'All $n tasks done: save the sheet.';
  String task(int n, int of) => 'Task $n of $of';
  String startTask(int n) => 'Start task $n';
  String get startTaskTip => 'Starts the pretend Inclusia with this task\'s problem; the time counts from then';
  String get answerButton => 'Answer...';
  String get answerTip => 'Choose your answer: a wrong one counts as a mistake and the task goes on';
  String get giveUp => 'Give up';
  String get giveUpTip => 'Ends this task without its answer (recorded as given up)';
  String get sheet => 'Sheet...';
  String get sheetTip => "The tasks' times, mistakes and steps; save and print them";
  String get retry => 'Try again';
  String get failedHead => 'Training cannot start';

  // ---- the answers window ---------------------------------------------------------------------------------

  String answerTitle(int n, String title) => 'Task $n: $title';
  String get chooseOne => 'Choose one answer:';
  String wrong(int mistakes) => 'Not this one: look at the screen again. Mistakes so far: $mistakes.';
  String get rightHead => 'Right';
  String done(String seconds, int mistakes) => 'Done in $seconds s, ${mistakes == 0 ? 'with no mistake' : mistakes == 1 ? 'with 1 mistake' : 'with $mistakes mistakes'}.';
  String get close => 'Close';
  String get nextTaskButton => 'Next task';

  // ---- the sheet window -----------------------------------------------------------------------------------

  String get sheetWindowTitle => 'Training sheet';
  String get trainee => 'Trainee';
  String get traineeHint => 'Name or initials';
  String get runLabel => 'What this run is for';
  String get saveSheet => 'Save and print';
  String get saveSheetTip => 'Saves this run (JSON, CSV and a printable page) in the training folder, adds it to '
      'training-all.csv and opens the page to print';
  String get blankSheet => 'Print a blank sheet';
  String get blankSheetTip => 'The same tasks on paper, for a player without training mode (the run before a change)';
  String saved(String path) => 'Saved: $path';
  String notSaved(String why) => 'Not saved: $why';
  String get none => 'No task done yet.';

  // ---- the steps the trainee took -------------------------------------------------------------------------

  /// A step's words: the panel opened.
  String panelStep(String panel) => panel;

  /// An action on Inclusia (the control API's action name).
  String kitStep(String action) => 'Inclusia: ${switch (action) {
        'start' => 'start the broadcasts',
        'stop' => 'stop the broadcasts',
        'show_mode' => 'show mode',
        'monitor' => 'listen on the speaker',
        'monitor_volume' => 'speaker volume',
        'route' || 'route_reset' => 'change a source',
        'suggestion_apply' || 'suggestion_dismiss' => 'the routing check',
        'routing_test' => 'the routing test',
        _ => action,
      }}';

  /// Training refuses what would write Inclusia's profile.
  String get noProfileWrites => 'Training does not change profiles: on the real Inclusia this is a Technician\'s job '
      'between films.';
}
