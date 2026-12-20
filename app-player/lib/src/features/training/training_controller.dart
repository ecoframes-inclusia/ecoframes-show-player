// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, our items 14b and 12): training mode for the screen: player_core's [TrainingSession] (the
/// pretend Inclusia on 127.0.0.1, the five tasks, their time, mistakes and steps) and the sheet saved in the training
/// state folder. Only a `--training` run has one (AppScope.training); the screen shows the TRAINING banner then.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:player_core/player_core.dart';

/// The kit commands that write Inclusia's profile (the live one or the card's library): a training run refuses them, even
/// on the pretend Inclusia (spec item 14b: training never writes a kit profile).
const trainingRefusedCommands = {KitCommand.presentation, KitCommand.profileApply, KitCommand.profileSave, KitCommand.profileDelete};

class TrainingController extends ChangeNotifier {
  TrainingController(this.session, {required this.store, this.openPage, DateTime Function()? clock}) : _clock = clock ?? DateTime.now {
    _sub = session.changes.listen((_) => notifyListeners());
  }

  final TrainingSession session;

  /// The sheets' folder (`<state>\training\sheets`).
  final TrainingStore store;

  /// Opens a saved page (the browser prints it); null in tests.
  final Future<void> Function(String path)? openPage;
  final DateTime Function() _clock;
  StreamSubscription<void>? _sub;

  TrainingPhase get phase => session.phase;
  TrainingSheet get sheet => session.sheet;
  TrainingRecord? get current => session.current;
  List<TrainingTask> get tasks => session.tasks;

  /// The next task's index (== tasks.length: all done).
  int get next => session.next;
  Duration get elapsed => session.elapsed;

  /// The last save's path, or why it failed (shown in the sheet window).
  String? get saved => _saved;
  String? _saved;
  String? get saveError => _saveError;
  String? _saveError;

  /// The last answer of the task under way was wrong (the answers window says so).
  bool get lastWrong => _lastWrong;
  bool _lastWrong = false;

  /// The task just finished (the answers window shows its time and where the screen showed it).
  TrainingRecord? get finished => _finished;
  TrainingRecord? _finished;

  Future<void> start() => session.start();

  Future<void> begin([int? index]) async {
    _lastWrong = false;
    _finished = null;
    await session.begin(index);
  }

  /// The trainee's answer; true = right (the task ended).
  bool answer(String id) {
    final r = session.current;
    final right = session.answer(id);
    _lastWrong = !right;
    if (right) _finished = r;
    notifyListeners();
    return right;
  }

  void giveUp() {
    _lastWrong = false;
    _finished = null;
    session.giveUp();
  }

  /// A step during a task (a panel opened, an action from the show log).
  void step(String kind, String what) => session.step(kind, what);

  void setParticipant(String name) {
    sheet.participant = name.trim();
    notifyListeners();
  }

  void setRun(TrainingRun r) {
    sheet.run = r;
    notifyListeners();
  }

  /// Saves the sheet in [w]'s words and opens its page; the path, or null (why: [saveError]).
  Future<String?> save(TrainingWords w) => _write(() => store.save(sheet, w));

  /// The blank sheet (item 12's run on an older player), opened to print.
  Future<String?> saveBlank(TrainingWords w) => _write(() => store.saveBlank(w, _clock()));

  Future<String?> _write(Future<String> Function() f) async {
    try {
      final p = await f();
      _saved = p;
      _saveError = null;
      notifyListeners();
      await openPage?.call(p);
      return p;
    } catch (e) {
      _saveError = '$e';
      notifyListeners();
      return null;
    }
  }

  /// Ends the run (the pretend Inclusia stops).
  Future<void> end() => session.end();

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }
}
