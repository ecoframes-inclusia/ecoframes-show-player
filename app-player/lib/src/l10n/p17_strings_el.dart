// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Greek for [P17Text] (0.51.0, P17): every member overridden.
library;

import 'package:player_core/player_core.dart' show FilmLevel, gainText;

import 'p17_strings.dart';

class P17TextEl extends P17Text {
  const P17TextEl();

  @override
  String get filmLevel => 'Στάθμη φεστιβάλ';
  @override
  String get filmLevelOn => 'Εξίσωση';
  @override
  String get filmLevelOff => 'Η δική της στάθμη';
  @override
  String get filmLevelTip => 'Ένα κέρδος για όλη την ταινία σε κάθε έξοδο (αίθουσα, Inclusia, φορητός), στα -27 LUFS, '
      'ποτέ πάνω από -2 dBTP· χωρίς limiter. Η δική της στάθμη: η ταινία παίζει όπως είναι.';
  @override
  String filmLevelLine(FilmLevel f) {
    if (f.gainDb == null) return 'Στάθμη φεστιβάλ: δεν έχει μετρηθεί ακόμη (τη μετρά ο Έλεγχος ταινίας)';
    if (!f.on) return 'Στάθμη φεστιβάλ κλειστή: παίζει στη δική της στάθμη (θα χρειαζόταν ${gainText(f.gainDb!)})';
    if (f.shortDb > 0) {
      return 'Στάθμη φεστιβάλ: ${gainText(f.gainDb!)}, λείπουν ${f.shortDb.toStringAsFixed(1)} dB (η πιο δυνατή κορυφή θα περνούσε τα -2 dBTP)';
    }
    return 'Στάθμη φεστιβάλ: ${gainText(f.gainDb!)} προς τα -27 LUFS';
  }
}
