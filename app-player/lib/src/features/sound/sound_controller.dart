// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The hall's sound processor as the screen sees it (0.35.0, P12b; ADR-0027 point 6): the venue's route, the
/// level now, muted or not, the input, the last failure; the scenes from the show's events (inputs, mute at
/// intermission); the level from the operator (a rise above the reference asks first). AppServices gives it
/// the engine of the open show's venue; null when the venue has no sound route.
library;

import 'package:flutter/foundation.dart';
import 'package:player_core/player_core.dart';

class SoundController extends ChangeNotifier {
  SoundController({this.onResult});

  /// Every result (the log, the banner, the alarm) and what it was for (`operator`, `auto`, `test`).
  final void Function(SoundResult r, String what, String why)? onResult;

  SoundEngine? _engine;
  SoundEngine? get engine => _engine;
  SoundConfig get config => _engine?.config ?? const SoundConfig();
  double? get level => _engine?.level;
  bool get muted => _engine?.muted ?? false;
  String? get input => _engine?.input;
  Msg? get failure => _engine?.lastFailure;

  Future<void> setEngine(SoundEngine? e) async {
    final old = _engine;
    if (identical(old, e)) return;
    _engine = e;
    e?.changes.listen((_) => notifyListeners());
    notifyListeners();
    await old?.close();
  }

  Future<SoundResult?> setLevel(double v, {bool confirmed = false, String why = 'operator'}) async {
    final e = _engine;
    if (e == null) return null;
    final r = await e.setLevel(v, confirmed: confirmed, manual: why == 'operator');
    onResult?.call(r, 'level', why);
    return r;
  }

  Future<SoundResult?> mute(bool on, {String why = 'operator'}) async {
    final e = _engine;
    if (e == null) return null;
    final r = await e.mute(on);
    onResult?.call(r, on ? 'mute' : 'unmute', why);
    return r;
  }

  Future<void> scene(LightsScene s) async {
    final e = _engine;
    if (e == null) return;
    for (final r in await e.scene(s)) {
      onResult?.call(r, 'scene ${s.json}', 'auto');
    }
  }

  Future<double?> read() async => _engine?.read();
}
