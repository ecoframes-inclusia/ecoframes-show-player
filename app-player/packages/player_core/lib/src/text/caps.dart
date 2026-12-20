// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Capitals as Greek prints them (the design notes of the player "Languages"): a word in capitals carries no
/// accent ("Σινέ Θησείο" -> "ΣΙΝΕ ΘΗΣΕΙΟ"); where the accent kept two vowels apart, the second gets
/// a dialytika instead ("Μάιος" -> "ΜΑΪΟΣ", "ρολόι" -> "ΡΟΛΟΪ", "άυλος" -> "ΑΫΛΟΣ"); a dialytika
/// stays ("ΐ" -> "Ϊ", "Ϊ́" -> "Ϊ"). Other scripts as [String.toUpperCase]. 0.49.0 (item 31, our answer of
/// 2026-10-28): the box's name is INCLUSIA inside capitals too (it was kept "Inclusia" since P11k, U15); a screen
/// reader is given [spokenCaps], where it is Inclusia again (never spelt letter by letter).
library;

/// [s] in capitals, the Greek way.
String printCaps(String s) {
  final runes = s.runes.toList();
  final out = StringBuffer();
  for (var i = 0; i < runes.length; i++) {
    final r = runes[i];
    // A combining acute or the spacing tonos: dropped (the precomposed letters come below).
    if (r == 0x0301 || r == 0x0384) continue;
    final plain = _plain[r];
    if (plain == null) {
      out.write(String.fromCharCode(r).toUpperCase());
      continue;
    }
    out.write(plain);
    // An accented first vowel of what would read as a diphthong (αι, ει, οι, υι, αυ, ευ, ηυ, ου):
    // the next ι or υ is a vowel of its own, which capitals show with a dialytika.
    final next = i + 1 < runes.length ? runes[i + 1] : null;
    final second = next == null ? null : _diphthongSecond[next];
    if (second != null && (_pairs[plain]?.contains(second) ?? false)) {
      out.write(second == 'Ι' ? 'Ϊ' : 'Ϋ');
      i++;
    }
  }
  return out.toString();
}

/// Capitals as a screen reader should say them: the box's name in mixed case ("THE SOUND AND INCLUSIA" -> "THE SOUND
/// AND Inclusia"); other words as they are.
String spokenCaps(String s) => s.replaceAllMapped(_brandCaps, (m) => m[1] == null ? 'Inclusia' : "Inclusia's");

/// [spokenCaps] when it differs from [s] (a Text's semanticsLabel), else null.
String? spokenCapsLabel(String s) => s.contains('INCLUSIA') ? spokenCaps(s) : null;

/// Accented Greek vowels (small and capital) as plain capitals; ΐ and ΰ keep their dialytika.
const _plain = {
  0x03AC: 'Α', 0x0386: 'Α', // ά Ά
  0x03AD: 'Ε', 0x0388: 'Ε', // έ Έ
  0x03AE: 'Η', 0x0389: 'Η', // ή Ή
  0x03AF: 'Ι', 0x038A: 'Ι', // ί Ί
  0x03CC: 'Ο', 0x038C: 'Ο', // ό Ό
  0x03CD: 'Υ', 0x038E: 'Υ', // ύ Ύ
  0x03CE: 'Ω', 0x038F: 'Ω', // ώ Ώ
  0x0390: 'Ϊ', 0x03B0: 'Ϋ', // ΐ ΰ
};

/// An unaccented ι or υ after an accented vowel.
const _diphthongSecond = {0x03B9: 'Ι', 0x0399: 'Ι', 0x03C5: 'Υ', 0x03A5: 'Υ'};

/// The Greek diphthongs by their first vowel.
const _pairs = {
  'Α': {'Ι', 'Υ'},
  'Ε': {'Ι', 'Υ'},
  'Ο': {'Ι', 'Υ'},
  'Η': {'Υ'},
  'Υ': {'Ι'},
};

final _brandCaps = RegExp(r"\bINCLUSIA('S\b)?");
