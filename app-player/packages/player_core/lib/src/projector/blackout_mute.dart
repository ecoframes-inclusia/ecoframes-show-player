// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, our item 26c, 2026-10-28: "set av mute to the blackout if projector is set; find the best way
/// to do both work with or without projector connected"): the player's own black stays the base and is always instant
/// (no network); with a controlled projector its AV mute is added. ON: the player's black at once, then `AVMT 31`. OFF:
/// `AVMT 30` first, its confirmation awaited at most 1 s (`AVMT ?` = 30), then the player's black is lifted (no flash,
/// never a long wait). After OFF the projector is asked again: still muted after 2 s = one retry, then an alarm (The
/// projector is still muted), so the audience is never left dark by mistake. Without a projector, with the setting off
/// or the network down, BLACKOUT works exactly as before. The sound (Inclusia, phones, Auracast) is unchanged.
library;

import 'dart:async';

import '../msg.dart';
import '../show/show.dart' show PjlinkConfig;
import 'projector_control.dart';

class BlackoutMute {
  BlackoutMute(this.control, {this.confirmWait = const Duration(seconds: 1), this.checkAfter = const Duration(seconds: 2), this.alarm, this.log});

  final ProjectorControl control;
  final Duration confirmWait;
  final Duration checkAfter;

  /// The projector stayed muted after OFF and its retry.
  final void Function(Msg m)? alarm;
  final void Function(String type, Map<String, Object?> data)? log;

  Timer? _check;

  bool get _usable => control.view.online;

  bool get _muted => control.view.avMute?.video ?? false;

  /// After the player's black is on: the projector's AV mute too (not awaited by the caller: the black is already there).
  Future<void> on() async {
    _check?.cancel();
    if (!_usable) return;
    final ex = await control.avMute(true, confirmed: true);
    log?.call('blackout_projector', {'mute': true, 'answer': ex.answer, 'ms': ex.ms, if (ex.problem != null) 'problem': ex.problem!.code});
  }

  /// Before the player's black is lifted: AVMT 30 and its confirmation, at most [confirmWait]; returns at once without
  /// a projector, or when it does not answer in time (the picture must come back).
  Future<void> offBefore() async {
    _check?.cancel();
    if (!_usable || !_muted) return;
    final sw = Stopwatch()..start();
    try {
      await control.avMute(false, confirmed: true).timeout(confirmWait);
      final left = confirmWait - sw.elapsed;
      if (left > Duration.zero) await control.poll().timeout(left);
    } on TimeoutException {
      // the projector is slow: the player's black goes anyway
    }
    log?.call('blackout_projector', {'mute': false, 'confirmed': !_muted, 'ms': sw.elapsedMilliseconds});
  }

  /// After the player's black is lifted: the projector checked [checkAfter] later; still muted = one retry, then the
  /// alarm.
  void checkAfterOff() {
    _check?.cancel();
    if (!_usable) return;
    _check = Timer(checkAfter, () async {
      await control.poll();
      if (!_muted) return;
      await control.avMute(false, confirmed: true);
      await control.poll();
      if (_muted) {
        log?.call('blackout_projector', {'still_muted': true});
        alarm?.call(const Msg('projector.still_muted', 'The projector is still muted (AV mute): lift it in the Projector panel'));
      }
    });
  }

  void dispose() => _check?.cancel();
}

/// Whether the show wants BLACKOUT to mute the projector too (`projector.pjlink.blackout_mute`, true when absent).
bool blackoutMutes(PjlinkConfig? c) => c != null && c.extra['blackout_mute'] != false;
