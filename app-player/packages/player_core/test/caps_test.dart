// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Capitals as Greek prints them (P6, the design notes of the player "Languages").
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  test('no accent on a capital', () {
    expect(printCaps('Σινέ Θησείο'), 'ΣΙΝΕ ΘΗΣΕΙΟ');
    expect(printCaps('Επόμενη ταινία'), 'ΕΠΟΜΕΝΗ ΤΑΙΝΙΑ');
    expect(printCaps('Ώρα έναρξης'), 'ΩΡΑ ΕΝΑΡΞΗΣ');
    expect(printCaps('Άνοιξη'), 'ΑΝΟΙΞΗ');
    expect(printCaps('προβολέας'), 'ΠΡΟΒΟΛΕΑΣ');
  });

  test('the accent that kept two vowels apart becomes a dialytika', () {
    expect(printCaps('Μάιος'), 'ΜΑΪΟΣ');
    expect(printCaps('ρολόι'), 'ΡΟΛΟΪ');
    expect(printCaps('κορόιδο'), 'ΚΟΡΟΪΔΟ');
    expect(printCaps('άυλος'), 'ΑΫΛΟΣ');
    expect(printCaps('Άιντα'), 'ΑΪΝΤΑ');
    // a real diphthong, the accent elsewhere: nothing added
    expect(printCaps('παιδί'), 'ΠΑΙΔΙ');
    expect(printCaps('αυτοκίνητο'), 'ΑΥΤΟΚΙΝΗΤΟ');
    expect(printCaps('Ευρώπη'), 'ΕΥΡΩΠΗ');
    // ή before ι is no diphthong pair: plain
    expect(printCaps('ήιο'), 'ΗΙΟ');
  });

  test('a dialytika stays', () {
    expect(printCaps('προϊόν'), 'ΠΡΟΪΟΝ');
    expect(printCaps('Ϊ́'), 'Ϊ');
    expect(printCaps('ΐ ΰ'), 'Ϊ Ϋ');
    expect(printCaps('τρόλεϊ'), 'ΤΡΟΛΕΪ');
  });

  test('a combining tonos is dropped; Latin and digits as toUpperCase', () {
    expect(printCaps('ταινία'), 'ΤΑΙΝΙΑ');
    expect(printCaps('Now playing 2: Salt'), 'NOW PLAYING 2: SALT');
    expect(printCaps('café'), 'CAFÉ');
    expect(printCaps(''), '');
  });

  test('the holding slide uses it', () {
    expect(HoldingSlideContent.caps('Μάιος στο Σινέ'), 'ΜΑΪΟΣ ΣΤΟ ΣΙΝΕ');
  });

  test("0.49.0 (item 31): the box's name is INCLUSIA in capitals; a screen reader hears Inclusia", () {
    expect(printCaps('Inclusia setup'), 'INCLUSIA SETUP');
    expect(printCaps('Ρυθμίσεις Inclusia'), 'ΡΥΘΜΙΣΕΙΣ INCLUSIA');
    expect(printCaps('Το Inclusia'), 'ΤΟ INCLUSIA');
    expect(printCaps("Inclusia's card"), "INCLUSIA'S CARD");
    expect(spokenCaps('INCLUSIA SETUP'), 'Inclusia SETUP');
    expect(spokenCaps('ΡΥΘΜΙΣΕΙΣ INCLUSIA'), 'ΡΥΘΜΙΣΕΙΣ Inclusia');
    expect(spokenCaps("INCLUSIA'S CARD"), "Inclusia's CARD");
    expect(spokenCaps('LINCLUSIAA'), 'LINCLUSIAA', reason: 'only the word');
    expect(spokenCapsLabel('THE SOUND AND INCLUSIA'), 'THE SOUND AND Inclusia');
    expect(spokenCapsLabel('PLAYLIST'), isNull, reason: 'no label where nothing changes');
    expect(spokenCaps('Inclusia is offline'), 'Inclusia is offline', reason: 'mixed case keeps Inclusia');
  });
}
