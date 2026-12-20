// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.51.0 (P17): the film's level (rules 1.11) and the other new words of 0.51.0. Greek: p17_strings_el.dart.
library;

import 'package:player_core/player_core.dart' show FilmLevel, gainText;

class P17Text {
  const P17Text();

  String get filmLevel => 'Festival level';
  String get filmLevelOn => 'Even it out';
  String get filmLevelOff => 'Its own level';
  String get filmLevelTip => 'One gain for the whole film on every output (the hall, Inclusia, the laptop), to -27 LUFS, '
      'never above -2 dBTP; no limiter. Its own level: the film plays as it is.';

  /// "+3.8 dB to the festival level" / "+2.6 dB: short of the festival level by 1.2 dB (the loudest peak)" / not measured.
  String filmLevelLine(FilmLevel f) {
    if (f.gainDb == null) return 'Festival level: not measured yet (Check film measures it)';
    if (!f.on) return 'Festival level off: plays at its own level (${gainText(f.gainDb!)} would even it out)';
    if (f.shortDb > 0) {
      return 'Festival level: ${gainText(f.gainDb!)}, short by ${f.shortDb.toStringAsFixed(1)} dB (its loudest peak would go over -2 dBTP)';
    }
    return 'Festival level: ${gainText(f.gainDb!)} to -27 LUFS';
  }
}
