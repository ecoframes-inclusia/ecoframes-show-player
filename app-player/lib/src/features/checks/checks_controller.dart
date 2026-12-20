// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:flutter/foundation.dart';
import 'package:player_core/player_core.dart';

/// Runs the pre-show checks; [progress] hears what runs now (a [Msg]: the sheet shows it in the
/// operator's language).
typedef ChecksRunner = Future<List<CheckResult>> Function(void Function(Msg progress) progress);

/// Makes a check's fix ([CheckResult.fixAction], 0.12.0: the power plan): null when done, else why
/// not.
typedef CheckFixer = Future<String?> Function(CheckResult result);

/// The pre-show checks for the widgets: the last results, and whether they run now.
class ChecksController extends ChangeNotifier {
  // ignore: prefer_initializing_formals
  ChecksController({this.runner, this.fixer, List<CheckResult> results = const [], this.ranAt, this.laptopPrep, this.prepContext})
      // ignore: prefer_initializing_formals
      : _results = results;

  /// 0.49.0 (P15, item 30): Prepare this laptop (Windows); null = not here (the button says so).
  final LaptopPrep? laptopPrep;

  /// The films' frame rates, the projector display and whether a film plays, for the laptop tool's list.
  final PrepContext Function()? prepContext;

  final ChecksRunner? runner;

  /// The fixes the player can make itself at the operator's click; null = none (the buttons stay
  /// away).
  final CheckFixer? fixer;

  /// A fix runs now; the last fix's problem (null when it worked).
  bool get fixing => _fixing;
  bool _fixing = false;
  String? get fixProblem => _fixProblem;
  String? _fixProblem;

  /// Makes [r]'s fix, then runs the checks again (a new power plan has its own sleep, screen and USB
  /// settings).
  Future<void> fix(CheckResult r) async {
    final f = fixer;
    if (f == null || r.fixAction == null || _fixing) return;
    _fixing = true;
    _fixProblem = null;
    notifyListeners();
    try {
      _fixProblem = await f(r);
    } catch (e) {
      _fixProblem = '$e';
    } finally {
      _fixing = false;
      notifyListeners();
    }
    if (_fixProblem == null) await run();
  }

  /// 0.57.3 (Q1): the results the player can fix itself now (a warning or a failure with an action).
  List<CheckResult> get fixable => fixer == null
      ? const []
      : [for (final r in _results) if (r.fixAction != null && (r.status == CheckStatus.warn || r.status == CheckStatus.fail)) r];

  /// 0.57.3 (Q1): Fix the safe ones: every [fixable] fix, one after the other (each logged by the app), then the checks
  /// once again; the first problem is kept.
  Future<void> fixAll() async {
    final f = fixer;
    final todo = fixable;
    if (f == null || todo.isEmpty || _fixing) return;
    _fixing = true;
    _fixProblem = null;
    notifyListeners();
    try {
      for (final r in todo) {
        String? p;
        try {
          p = await f(r);
        } catch (e) {
          p = '$e';
        }
        _fixProblem ??= p;
      }
    } finally {
      _fixing = false;
      notifyListeners();
    }
    await run();
  }

  List<CheckResult> _results;
  bool _running = false;
  Msg? _progress;
  String? _error;

  /// When the results were made (the wall clock).
  DateTime? ranAt;

  List<CheckResult> get results => _results;
  bool get running => _running;
  Msg? get progress => _progress;
  String? get error => _error;
  CheckSummary get summary => CheckSummary(_results);

  /// Runs them again (one run at a time).
  Future<void> run() async {
    final r = runner;
    if (_running || r == null) return;
    _running = true;
    _error = null;
    _progress = null;
    notifyListeners();
    try {
      _results = await r((p) {
        _progress = p;
        notifyListeners();
      });
      ranAt = DateTime.now();
    } catch (e) {
      _error = '$e';
    } finally {
      _running = false;
      _progress = null;
      notifyListeners();
    }
  }
}
