// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// 0.46.2 (P12s): an Auracast broadcast's texts fit the S31's limits (Broadcast Name 32 bytes, Program_Info 40 bytes of
// UTF-8) before they are written: a shorter form first (the role's code, the language name alone), a clean cut last.
import 'dart:convert';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

int _b(String s) => utf8.encode(s).length;

/// Valid UTF-8 that decodes back to the same string (a cut in the middle of a character would not).
void _clean(String s) {
  expect(utf8.decode(utf8.encode(s), allowMalformed: false), s);
  expect(s.runes.any((r) => r >= 0xD800 && r <= 0xDFFF), isFalse, reason: 'a lone surrogate in $s');
}

void main() {
  group('fitProgramInfo: the rules\' own texts', () {
    test('a text that fits stays as it is (the byte count is the limit, not the characters)', () {
      const info = 'Português (Brasil) · dublagem';
      expect(_b(info), 31);
      expect(fitProgramInfo(info), info);
      // exactly 40 bytes stays
      final exact = 'x' * 40;
      expect(fitProgramInfo(exact), exact);
    });

    test('Greek audio description: the code, 57 bytes -> 22', () {
      const info = 'Ελληνικά · ακουστική περιγραφή';
      expect(_b(info), 57);
      final out = fitProgramInfo(info, roleCode: 'AD', from: 'words');
      expect(out, 'Ελληνικά · AD');
      expect(_b(out), 22);
    });

    test('Greek festival words for Japanese, hard of hearing: the code', () {
      const info = 'Ιαπωνικά · καθαρός διάλογος';
      expect(_b(info), greaterThan(40));
      expect(fitProgramInfo(info, roleCode: 'HI', from: 'festival'), 'Ιαπωνικά · HI');
    });

    test('Cyrillic (Russian) audio description', () {
      const info = 'Русский · audio description';
      expect(_b(info), 35); // fits as it is: nothing is shortened that does not have to be
      expect(fitProgramInfo(info, roleCode: 'AD', from: 'festival'), info);
      const long = 'Русский · описание для слепых и слабовидящих';
      expect(_b(long), greaterThan(40));
      final out = fitProgramInfo(long, roleCode: 'AD', from: 'words');
      expect(out, 'Русский · AD');
      expect(_b(out), 20);
    });

    test('CJK (Chinese traditional, Japanese, Korean): the code, or the endonym alone for an original', () {
      expect(fitProgramInfo('繁體中文 · 音訊描述 · 視障者專用的版本說明文字', roleCode: 'AD', from: 'words'), '繁體中文 · AD');
      // a dub has no code: the language name alone
      const info = '日本語 · 吹き替え版（家族向けの特別な上映のための）';
      expect(_b(info), greaterThan(40));
      final out = fitProgramInfo(info, roleCode: '', from: 'words');
      expect(out, '日本語');
      expect(_b(out), 9);
    });

    test('Arabic: the code keeps the language name whole', () {
      const info = 'العربية · الوصف الصوتي للمكفوفين';
      expect(_b(info), greaterThan(40));
      final out = fitProgramInfo(info, roleCode: 'AD', from: 'words');
      expect(out, 'العربية · AD');
      expect(_b(out), 14 + 4 + 2);
    });

    test('Portuguese (Brazil): the region in brackets goes before the language does', () {
      const info = 'Português (Brasil) · audiodescrição para cegos';
      expect(_b(info), greaterThan(40));
      expect(fitProgramInfo(info, roleCode: 'AD', from: 'words'), 'Português (Brasil) · AD');
      // an original has no code: the language name alone, with its region while that fits
      expect(fitProgramInfo('Português (Brasil) · versão original exibida', roleCode: '', from: 'words'), 'Português (Brasil)');
      // a long language name loses its region before it is cut
      const tight = 'Português do Brasil (variante carioca) · audiodescrição';
      final out = fitProgramInfo(tight, roleCode: 'AD', from: 'words');
      expect(out, 'Português do Brasil · AD');
      expect(_b(out), lessThanOrEqualTo(40));
    });

    test('every role code the rules have, on a Greek endonym that does not fit with its role word', () {
      for (final code in ['AD', 'HI', 'KIDS', 'EASY', 'COMM', 'SUB']) {
        final out = fitProgramInfo('Ελληνικά · μια πολύ μακριά λέξη ρόλου εδώ', roleCode: code, from: 'words');
        expect(out, 'Ελληνικά · $code');
        expect(_b(out), lessThanOrEqualTo(auracastInfoMaxBytes));
      }
    });

    test('a role word alone (a version without a language) gives its code', () {
      const info = 'Ακουστική περιγραφή για τυφλούς θεατές της ταινίας';
      expect(fitProgramInfo(info, roleCode: 'AD', from: 'festival'), 'AD');
    });

    test('a language name that is too long alone is cut at a word with an ellipsis, the code kept', () {
      const info = 'Ελληνική νοηματική γλώσσα για κωφούς και βαρήκοους θεατές · περιγραφή';
      final out = fitProgramInfo(info, roleCode: 'AD', from: 'words');
      expect(out, endsWith(' · AD'));
      expect(out, contains(textEllipsis));
      expect(_b(out), lessThanOrEqualTo(40));
      _clean(out);
    });

    test('the film\'s own track title is cut, never rearranged: at a word, with an ellipsis', () {
      const title = 'Το δάσος που δεν ξεχάστηκε ποτέ · σχολιασμός του σκηνοθέτη';
      final out = fitProgramInfo(title, roleCode: 'COMM', from: 'title');
      expect(out, startsWith('Το δάσος που δεν'));
      expect(out, endsWith(textEllipsis));
      expect(_b(out), lessThanOrEqualTo(40));
      _clean(out);
    });

    test('"(no own version)" stays while the rest can still be made to fit beside it', () {
      const pt = 'Português (Brasil) · dublagem (sem versão própria)';
      final kept = fitProgramInfo(pt, from: 'filled');
      expect(kept, 'Português (sem versão própria)');
      expect(_b(kept), lessThanOrEqualTo(40));
      // no room left for the words: the whole text is cut instead
      const info = 'Ελληνικά · ακουστική περιγραφή (χωρίς δική της)';
      final out = fitProgramInfo(info, from: 'filled');
      expect(out, startsWith('Ελληνικά'));
      expect(_b(out), lessThanOrEqualTo(40));
      _clean(out);
      expect(fitProgramInfo('English · original (no own version)', from: 'filled'), 'English · original (no own version)');
    });
  });

  test('a record from the 1.3 days with a spaced dash: the language name alone, not a cut word', () {
    const info = 'Ελληνικά - μεταγλώττιση';
    expect(_b(info), 43);
    expect(fitProgramInfo(info), 'Ελληνικά');
    expect(fitProgramInfo('Ελληνικά - μεταγλώττιση', roleCode: 'AD', from: 'words'), 'Ελληνικά - AD');
  });

  group('ellipsisCut: never in the middle of a character', () {
    test('every cut length of Greek, Cyrillic, CJK, an emoji and Arabic with vowel signs is valid UTF-8 within the limit', () {
      const texts = [
        'Ελληνικά και ακόμη πολλά ελληνικά γράμματα',
        'Русский язык и ещё много русских букв',
        '日本語の長いタイトルで切れ目がありません',
        'Fun 👨‍👩‍👧‍👦 family 🎬 night at the cinema',
        'اَلْعَرَبِيَّةُ لُغَةٌ جَمِيلَةٌ جِدًّا وَطَوِيلَةٌ',
      ];
      for (final t in texts) {
        for (var max = 4; max <= 60; max++) {
          final out = ellipsisCut(t, max);
          expect(_b(out), lessThanOrEqualTo(max), reason: '$t at $max');
          _clean(out);
          if (_b(t) > max && max >= 6) {
            // it ends at a whole letter: no combining mark or joiner first in what was cut off
            expect(out.endsWith(textEllipsis) || _b(out) <= max, isTrue);
            expect(RegExp(r'[‍؀-؅]$').hasMatch(out.replaceAll(textEllipsis, '')), isFalse, reason: '$t at $max: $out');
          }
        }
      }
    });

    test('the Arabic cut leaves no vowel sign without its letter', () {
      const t = 'اَلْعَرَبِيَّةُ لُغَةٌ';
      for (var max = 6; max < _b(t); max++) {
        final out = ellipsisCut(t, max).replaceAll(textEllipsis, '');
        if (out.isEmpty) continue;
        expect(RegExp(r'^\p{M}', unicode: true).hasMatch(out), isFalse);
      }
    });

    test('an emoji family is never split', () {
      const t = 'Family night 👨‍👩‍👧‍👦 tonight';
      for (var max = 10; max < _b(t); max++) {
        final out = ellipsisCut(t, max);
        expect(out.endsWith('‍$textEllipsis'), isFalse);
        expect(out.contains('‍') ? out.contains('👦') || out.contains('👨‍👩‍👧‍👦') : true, isTrue, reason: out);
      }
    });
  });

  group('fitBroadcastName', () {
    test('32 bytes stay, 33 are cut cleanly', () {
      final ok = 'N' * 32;
      expect(fitBroadcastName(ok), ok);
      final out = fitBroadcastName('${'Ελληνικός Κινηματογράφος'} Αιγαίου');
      expect(_b(out), lessThanOrEqualTo(32));
      _clean(out);
      expect(out, endsWith(textEllipsis));
    });
  });

  group('the names a film writes to Inclusia', () {
    FilmBroadcastName slot(String info, {String? role, String? from, bool auracast = true, bool silent = false}) => FilmBroadcastName(
        slot: 'EL', usbChannel: 0, name: 'Cinema EL AD', programInfo: info, lang: 'ell', roleCode: role, infoFrom: from, auracast: auracast, silent: silent);

    test('an Auracast version sends the fitted program info, a phone-only stream the record\'s 63 bytes', () {
      const info = 'Ελληνικά · ακουστική περιγραφή';
      expect(slot(info, role: 'AD', from: 'words').programInfoOnAir, 'Ελληνικά · AD');
      expect(slot(info, role: 'AD', from: 'words', auracast: false).programInfoOnAir, info);
    });

    test('"Not in this film" fits an Auracast broadcast in Greek too (40 bytes), the phone-only words stay', () {
      expect(_b(notInThisFilm('ell', auracast: true)), lessThanOrEqualTo(auracastInfoMaxBytes));
      expect(_b(notInThisFilm('ell')), greaterThan(auracastInfoMaxBytes));
      expect(notInThisFilm('eng', auracast: true), 'Not in this film');
    });
  });
}
