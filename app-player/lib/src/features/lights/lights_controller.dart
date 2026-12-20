// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The hall's lights as the screen sees them (0.34.0, P12a; ADR-0027 point 5): the venue's route, the scene
/// sent last, LIGHTS UP held or not, the last failure; LIGHTS UP, its release and the scenes asked from the
/// buttons, the keys, the show's events and the `lights` cues. AppServices gives it the engine of the open
/// show's venue (a prompt engine when the venue has no route: LIGHTS UP then asks for the hand).
library;

import 'package:flutter/foundation.dart';
import 'package:player_core/player_core.dart';

class LightsController extends ChangeNotifier {
  LightsController({this.onResult});

  /// Every result (the log, the banner, the alarm): what it was for (`operator`, `auto`, `cue`, `test`, ...).
  final void Function(LightsResult r, String why)? onResult;

  LightsEngine? _engine;
  String _venue = '';

  LightsEngine? get engine => _engine;
  LightsConfig get config => _engine?.config ?? const LightsConfig();
  LightsVia get via => config.via;
  String get venue => _venue;
  bool get held => _engine?.held ?? false;
  LightsScene? get scene => _engine?.scene;
  int? get level => _engine?.level;
  Msg? get failure => _engine?.lastFailure;

  /// A route that sends (not none, not by hand).
  bool get sends => via != LightsVia.none && via != LightsVia.prompt;

  /// The engine of the open show's venue (the old one closed).
  Future<void> setEngine(LightsEngine? e, {String venue = ''}) async {
    final old = _engine;
    if (identical(old, e)) return;
    _engine = e;
    _venue = venue;
    e?.changes.listen((_) => notifyListeners());
    notifyListeners();
    await old?.close();
  }

  Future<LightsResult?> _run(Future<LightsResult> Function(LightsEngine e) f, String why) async {
    final e = _engine;
    if (e == null) return null;
    final r = await f(e);
    onResult?.call(r, why);
    notifyListeners();
    return r;
  }

  Future<LightsResult?> cue(LightsScene s, {String why = 'operator', double? fadeS}) => _run((e) => e.cue(s, fadeS: fadeS), why);

  Future<LightsResult?> lightsUp({String why = 'operator'}) => _run((e) => e.lightsUp(), why);

  void release() {
    _engine?.release();
    notifyListeners();
  }

  /// Never end dark: the `end` scene unless the house is up already.
  Future<LightsResult?> endOfShow({String why = 'end'}) async {
    final e = _engine;
    if (e == null || !sends) return null;
    final r = await e.endOfShow();
    if (r != null) onResult?.call(r, why);
    notifyListeners();
    return r;
  }

  Future<LightsResult?> reapply(Map<String, Object?> state) async {
    final e = _engine;
    if (e == null || !sends) return null;
    final r = await e.reapply(state);
    if (r != null) onResult?.call(r, 'resume');
    notifyListeners();
    return r;
  }
}
