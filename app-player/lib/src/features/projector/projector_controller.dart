// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:player_core/player_core.dart';

import '../../l10n/strings.dart';

/// The projector's commands (P6, PJLink) as the screen sees them: AppServices runs them through the
/// core's [ProjectorControl] (the design notes of the player "Projector").
abstract class ProjectorCommands {
  /// Sends [k] ([input]: the input's two digits); [confirmed]: the operator said yes while a film is
  /// loaded. Null when the show has no projector control.
  Future<ProjectorExchange?> projectorCommand(ProjectorCommandKind k, {String? input, bool confirmed = false});

  /// A film is loaded (playing, paused or armed): every command asks first.
  bool get projectorFilmLoaded;
}

/// The Projector panel's state: the core's [ProjectorView]s.
class ProjectorController extends ChangeNotifier {
  ProjectorController(ProjectorView initial, Stream<ProjectorView>? views, {this.commands, this.finding}) : _view = initial {
    _sub = views?.listen((v) {
      _view = v;
      notifyListeners();
    });
  }

  /// No projector control (most tests, `--smoke`).
  ProjectorController.none() : this(ProjectorView.notConfigured, null);

  StreamSubscription<ProjectorView>? _sub;
  ProjectorView _view;

  /// Null: no commands (the panel only shows).
  final ProjectorCommands? commands;

  /// 0.49.0 (P15, items 26 and 27): the projector found by itself, its profile; null = none here.
  final ProjectorFinding? finding;

  ProjectorView get view => _view;

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }
}

/// 0.49.0 (P15, items 26, 26b, 27): the projector found by itself and its profile, as the screens see it: the search's
/// line, Find now, Undo of an automatic choice, the list with Identify, the profiles with Import, Test each function.
/// AppServices gives one (ProjectorFindingService); none in most widget tests and --smoke.
abstract class ProjectorFinding implements Listenable {
  ProjectorLocatorState get state;

  /// The show controls a projector (an address or auto); false = nothing to find.
  bool get active;

  Future<void> findNow();
  void use(FoundProjector p);
  void undo();
  void dismissTold();
  void dismiss();
  Future<void> identify(FoundProjector p);

  /// The profile that fits the projector in use (or the HDMI display); null = none.
  ProjectorProfile? get profile;
  List<ProjectorProfile> get profiles;
  List<ProfileProblem> get problems;

  /// What to set on the projector when none answered (for this model).
  List<Msg> get fixes;

  /// Settings > Picture and projector > Import: a projector pack chosen and imported; null = cancelled.
  Future<ProfileFileResult?> importPack();

  /// The last Test each function (running, its results, the report's path).
  ProjectorTestRun get test;
  Future<void> runTest({bool includePower = false, bool includeLens = false});

  /// Windows' displays now (Settings > Picture and projector: the screen by name and number).
  Future<List<DisplayInfo>> displays();

  /// The calm line of item 26a (The projector is now display 2); null = nothing to tell.
  Msg? get screenNote;
  void dismissScreenNote();
}

/// Test each function's state.
class ProjectorTestRun {
  const ProjectorTestRun({this.running = false, this.results = const [], this.reportPath, this.profile, this.problem, this.host});

  static const none = ProjectorTestRun();

  final bool running;
  final List<FunctionResult> results;
  final String? reportPath;
  final ProjectorProfile? profile;
  final String? host;

  /// Why it could not run (no projector, no profile, a film).
  final Msg? problem;
}
