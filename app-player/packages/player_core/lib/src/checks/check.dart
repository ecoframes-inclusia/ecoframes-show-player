// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// One pre-show check's answer (the design notes of the player "Pre-show checks").
library;

import '../msg.dart';

enum CheckStatus {
  pass,

  /// Worth a look; the show can go on.
  warn,

  /// Fix it before the show.
  fail,

  /// Not checked here (not applicable, waits, or a stub of P5); says what to check by hand.
  info,
}

enum CheckSection {
  laptop,
  projector,
  sound,
  films,

  /// 0.32.0 (P11x, ADR-0027): the venue the show names, its lights and sound outputs.
  hall,
}

class CheckResult {
  /// A result in English words only (tests, older callers): its messages carry the code
  /// `check.text` and show the English in every language.
  const CheckResult({
    required this.id,
    required this.section,
    required this.title,
    required this.status,
    required this.detail,
    this.fix,
    this.fixAction,
  })  : _titleMsg = null,
        _detailMsg = null,
        _fixMsg = null;

  /// A result from messages with codes (the design notes of the player "Languages"): the String fields are
  /// their English.
  CheckResult.of({
    required this.id,
    required this.section,
    required Msg title,
    required this.status,
    required Msg detail,
    Msg? fix,
    this.fixAction,
  })  : title = title.en,
        detail = detail.en,
        fix = fix?.en,
        _titleMsg = title,
        _detailMsg = detail,
        _fixMsg = fix;

  CheckResult._withAction(CheckResult r, this.fixAction)
      : id = r.id,
        section = r.section,
        title = r.title,
        status = r.status,
        detail = r.detail,
        fix = r.fix,
        _titleMsg = r._titleMsg,
        _detailMsg = r._detailMsg,
        _fixMsg = r._fixMsg;

  /// 0.57.3 (Q1): this result with a fix the player makes itself ([fixAction]; check_fixes.dart).
  CheckResult withFixAction(String action) => CheckResult._withAction(this, action);

  /// Stable, for the log and tests (`sleep`, `film:opening`, ...).
  final String id;
  final CheckSection section;
  final String title;
  final CheckStatus status;

  /// What was found, in plain words ("the laptop sleeps after 30 min on mains").
  final String detail;

  /// What to do, in plain words with the Windows path; null when nothing is to be done.
  final String? fix;

  /// A fix the player can make itself when the operator clicks for it (0.12.0: `power_plan:<guid>`,
  /// checks/power_plan.dart); null for every other check.
  final String? fixAction;

  final Msg? _titleMsg;
  final Msg? _detailMsg;
  final Msg? _fixMsg;

  /// [title], [detail] and [fix] as messages, for the operator's language.
  Msg get titleMsg => _titleMsg ?? Msg('check.text', title);
  Msg get detailMsg => _detailMsg ?? Msg('check.text', detail);
  Msg? get fixMsg => _fixMsg ?? (fix == null ? null : Msg('check.text', fix!));

  Map<String, Object?> toJson() => {
        'id': id,
        'status': status.name,
        'detail': detail,
        if (fix != null) 'fix': fix,
        if (fixAction != null) 'fix_action': fixAction,

        'code': detailMsg.code,
        if (detailMsg.args.isNotEmpty) 'args': detailMsg.args,
      };
}

/// How many results have each status.
class CheckSummary {
  CheckSummary(Iterable<CheckResult> results)
      : fail = results.where((r) => r.status == CheckStatus.fail).length,
        warn = results.where((r) => r.status == CheckStatus.warn).length,
        pass = results.where((r) => r.status == CheckStatus.pass).length,
        info = results.where((r) => r.status == CheckStatus.info).length;

  final int fail;
  final int warn;
  final int pass;
  final int info;
}
