// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// 0.46.0 (P12q; a request of 2026-10-24, contract/show-profile-slots4): four slots per board
// (Option A) and ISO 639-3 language codes, ported case for case from test_show_profile.c's test_four_slots_per_board,
// test_doc_one_board_snippet, test_example_profile_one_board and test_lang_codes (op-app had not ported them yet on
// 2026-10-24); the language tables are checked against show_profile.c itself.
import 'dart:io';

import 'package:player_core/src/kit/show_profile.dart';
import 'package:test/test.dart';

// dart test runs in the package root (app-player/packages/player_core).
const repo = '../../..';
String readRepo(String path) => File('$repo/$path').readAsStringSync();

List<String> docExamples() {
  final md = readRepo('docs/show-profile.md').replaceAll('\r\n', '\n');
  return [for (final m in RegExp(r'```ini\n([\s\S]*?)```').allMatches(md)) m[1]!];
}

const mono8Head = '[show]\ninput_channels = 8\n';
const mono16Head = '[show]\ninput_channels = 16\n';

void expectRefused(String text, int line, String message) {
  final r = parseProfile(text);
  expect(r.ok, isFalse, reason: text);
  expect(r.line, line, reason: text);
  expect(r.message, message, reason: text);
}

void main() {
  group('four slots per board (Option A)', () {
    const oneBoard = '[broadcast.1]\nname = Hall INT\nlang = eng\nboard = A\nslot = 0\n'
        '[broadcast.2]\nname = Hall EL\nlang = ell\nboard = A\nslot = 1\n'
        '[broadcast.3]\nname = Hall AD\nlang = ell\nboard = A\nslot = 2\n'
        '[broadcast.4]\nname = Hall KIDS\nlang = ell\nboard = A\nslot = 3\n';

    test('all four broadcasts on board A, slots 0..3; the hub build\'s slot check', () {
      final r = parseProfile(oneBoard);
      expect(r.ok, isTrue, reason: r.message);
      expect(r.warnings, 0);
      final p = r.profile;
      for (var i = 0; i < maxBroadcasts; i++) {
        expect(p.broadcasts[i].board, 'A');
        expect(p.broadcasts[i].slot, i);
        expect(p.broadcasts[i].usbChannel, i);
      }
      expect(parseProfile(serializeProfile(p)).profile.toJson(), p.toJson(), reason: 'round trip');
      expect(checkSlots(p, 4), '');
      expect(checkSlots(p, 2), 'broadcast.3: board A slot 2, but this Inclusia sends slots 0..1 per board');
      expect(checkSlots(p, 0), 'broadcast.3: board A slot 2, but this Inclusia sends slots 0..1 per board');
      expect(checkSlots(p, 3), 'broadcast.4: board A slot 3, but this Inclusia sends slots 0..2 per board');
      p.broadcasts[2].enabled = p.broadcasts[3].enabled = false; // disabled broadcasts are not checked
      expect(checkSlots(p, 2), '');
      final d = defaultProfile('Cinema');
      expect(checkSlots(d, 2), '');
      expect(checkSlots(d, 0), '');
      // the longest message fits show_parse_result_t.message
      d.broadcasts[3]
        ..slot = 3
        ..board = 'B';
      final m = checkSlots(d, 1);
      expect(m, 'broadcast.2: board A slot 1, but this Inclusia sends slots 0..0 per board');
      expect(m.length, lessThanOrEqualTo(80));
    });

    test('slots 4..5 (Option B) and above refused at their line; validate refuses a hand-built one', () {
      expectRefused('[broadcast.1]\nslot = 4\n', 2, 'broadcast.1.slot: integer 0..3');
      expectRefused('[broadcast.2]\nslot = 5\n', 2, 'broadcast.2.slot: integer 0..3');
      expectRefused('[broadcast.3]\nslot = -1\n', 2, 'broadcast.3.slot: integer 0..3');
      expectRefused(
          '[broadcast.1]\nname = Hall INT\nlang = eng\nboard = A\nslot = 2\n'
              '[broadcast.4]\nname = Hall KIDS\nlang = ell\nboard = A\nslot = 2\n',
          0,
          'broadcast.1 and broadcast.4 both use board A slot 2');
      // the same slot on the other board, or on a disabled broadcast: accepted
      final ok = parseProfile('[broadcast.1]\nname = Hall INT\nlang = eng\nboard = A\nslot = 3\n'
          '[broadcast.2]\nname = Hall EL\nlang = ell\nboard = B\nslot = 3\n'
          '[broadcast.3]\nenabled = false\nboard = A\nslot = 3\n');
      expect(ok.ok, isTrue, reason: ok.message);
      final p = defaultProfile('Cinema');
      p.broadcasts[1].slot = slotMax;
      expect(validateProfile(p), 'broadcast.2: board must be A or B and slot 0..3');
      p.broadcasts[1].slot = -1; // (op-app/chain's slots4.test.js)
      expect(validateProfile(p), 'broadcast.2: board must be A or B and slot 0..3');
      p.broadcasts[1].slot = 3;
      expect(validateProfile(p), '');
    });

    test('ontoOneBoard(): broadcast i on slot i, nothing else; a bad board leaves the profile as it was', () {
      final p = defaultProfile('Cinema');
      final before = p.copy().toJson();
      expect(ontoOneBoard(p, 'C'), isFalse);
      expect(p.toJson(), before);
      p.broadcasts[3].enabled = false;
      final copy = p.copy();
      expect(ontoOneBoard(p, 'B'), isTrue);
      for (var i = 0; i < maxBroadcasts; i++) {
        expect(p.broadcasts[i].board, 'B');
        expect(p.broadcasts[i].slot, i);
        expect(p.broadcasts[i].name, copy.broadcasts[i].name);
        expect(p.broadcasts[i].usbChannel, copy.broadcasts[i].usbChannel);
      }
      expect(validateProfile(p), '');
      expect(checkSlots(p, 4), '');
      expect(checkSlots(p, 3), '', reason: 'broadcast 4 (slot 3) is off');
      expect(isOnOneBoard(p, 'B'), isTrue);
      expect(isOnOneBoard(defaultProfile('Cinema'), 'A'), isFalse);
    });

    test('block 6 of show-profile.md: the default after ontoOneBoard(A) (1152 bytes)', () {
      final snippet = docExamples()[6];
      final p = defaultProfile('Cinema');
      expect(ontoOneBoard(p, 'A'), isTrue);
      final out = serializeProfile(p);
      expect(utf8Bytes(out), 1152);
      expect(out, contains(snippet));
      expect(out, contains('[broadcast.2]\n'));
      expect(out, contains('\nboard = A\nslot = 1\nusb_channel = 1\n'));
      expect(parseProfile(out).profile.toJson(), p.toJson());
    });

    test('tools/ui_sim/profiles/kit_one_s31.ini: four Auracast languages on board A, four phone streams', () {
      final r = parseProfile(readRepo('tools/ui_sim/profiles/kit_one_s31.ini'));
      expect(r.ok, isTrue, reason: r.message);
      expect(r.warnings, 0);
      expect(r.langNormalised, 0);
      expect(r.notes, '');
      final p = r.profile;
      expect(p.inputChannels, 16);
      for (var i = 0; i < maxBroadcasts; i++) {
        final b = p.broadcasts[i];
        expect(b.enabled, isTrue);
        expect(b.board, 'A');
        expect(b.slot, i);
        expect(b.usbChannel, i);
        expect(b.mix, isFalse);
      }
      for (var i = 0; i < maxPhoneStreams; i++) {
        expect(p.phones[i].enabled, isTrue);
        expect(p.phones[i].usbChannel, 4 + i);
      }
      expect(p.phones[maxPhoneStreams].inUse, isFalse);
      expect(p.phones[1].lang, 'deu');
      expect(p.multicast.enabled, isTrue);
      expect(forCard(p, 16).message, isNull);
      expect(checkSlots(p, 4), '');
      expect(checkSlots(p, 2), 'broadcast.3: board A slot 2, but this Inclusia sends slots 0..1 per board');
      expect(parseProfile(serializeProfile(p)).profile.toJson(), p.toJson());
      expect(isOnOneBoard(p, 'A'), isTrue);
    });
  });

  group('language codes (ISO 639-3)', () {
    test('show_lang_to_639_3()\'s cases', () {
      const good = {
        'ell': ('ell', LangResult.kept), 'ELL': ('ell', LangResult.kept), 'und': ('und', LangResult.kept), //
        'xyz': ('xyz', LangResult.kept), // no full ISO 639-3 table: three letters are kept
        // our list (2026-10-24): 639-2/B and 639-1
        'gre': ('ell', LangResult.normalised), 'el': ('ell', LangResult.normalised), 'ger': ('deu', LangResult.normalised),
        'de': ('deu', LangResult.normalised), 'fre': ('fra', LangResult.normalised), 'fr': ('fra', LangResult.normalised),
        'dut': ('nld', LangResult.normalised), 'nl': ('nld', LangResult.normalised), 'chi': ('zho', LangResult.normalised),
        'zh': ('zho', LangResult.normalised), 'cze': ('ces', LangResult.normalised), 'cs': ('ces', LangResult.normalised),
        'rum': ('ron', LangResult.normalised), 'ro': ('ron', LangResult.normalised), 'slo': ('slk', LangResult.normalised),
        'sk': ('slk', LangResult.normalised), 'per': ('fas', LangResult.normalised), 'fa': ('fas', LangResult.normalised),
        'arm': ('hye', LangResult.normalised), 'hy': ('hye', LangResult.normalised), 'geo': ('kat', LangResult.normalised),
        'ka': ('kat', LangResult.normalised), 'alb': ('sqi', LangResult.normalised), 'sq': ('sqi', LangResult.normalised),
        'baq': ('eus', LangResult.normalised), 'eu': ('eus', LangResult.normalised), 'ice': ('isl', LangResult.normalised),
        'is': ('isl', LangResult.normalised), 'mac': ('mkd', LangResult.normalised), 'mk': ('mkd', LangResult.normalised),
        'may': ('msa', LangResult.normalised), 'ms': ('msa', LangResult.normalised), 'bur': ('mya', LangResult.normalised),
        'my': ('mya', LangResult.normalised), 'wel': ('cym', LangResult.normalised), 'cy': ('cym', LangResult.normalised),
        'tib': ('bod', LangResult.normalised), 'bo': ('bod', LangResult.normalised), 'mao': ('mri', LangResult.normalised),
        'mi': ('mri', LangResult.normalised), 'en': ('eng', LangResult.normalised),
        // other common 2-letter codes, the table's ends and the withdrawn ones
        'es': ('spa', LangResult.normalised), 'it': ('ita', LangResult.normalised), 'pt': ('por', LangResult.normalised),
        'ru': ('rus', LangResult.normalised), 'uk': ('ukr', LangResult.normalised), 'ar': ('ara', LangResult.normalised),
        'tr': ('tur', LangResult.normalised), 'he': ('heb', LangResult.normalised), 'ur': ('urd', LangResult.normalised),
        'ja': ('jpn', LangResult.normalised), 'aa': ('aar', LangResult.normalised), 'zu': ('zul', LangResult.normalised),
        'iw': ('heb', LangResult.normalised), 'in': ('ind', LangResult.normalised), 'ji': ('yid', LangResult.normalised),
        'mo': ('ron', LangResult.normalised), 'sh': ('hbs', LangResult.normalised), 'EL': ('ell', LangResult.normalised),
        // BCP 47: subtags dropped
        'pt-BR': ('por', LangResult.normalised), 'pt_br': ('por', LangResult.normalised), 'zh-Hant': ('zho', LangResult.normalised),
        'es-419': ('spa', LangResult.normalised), 'sr-Latn-RS': ('srp', LangResult.normalised),
        'eng-US': ('eng', LangResult.normalised), 'gre-GR': ('ell', LangResult.normalised),
        'sr-Latn-RS-123': ('srp', LangResult.normalised), // 14 characters
        'ell-a-b-c-d-e-f': ('ell', LangResult.normalised), // 15, the most
      };
      for (final e in good.entries) {
        expect(langTo6393(e.key), (e.value.$2, e.value.$1), reason: e.key);
      }
      const bad = [
        '', 'e', 'xx', 'qq', 'ellx', 'e1l', 'el-', 'el--gr', 'el-123456789', '1el', '-el', 'el gr', 'el.gr', //
        'eλ', 'ελ', 'ell_', 'bh', 'sr-Latn-RS-12345',
      ];
      for (final b in bad) {
        expect(langTo6393(b), (LangResult.bad, ''), reason: b);
      }
      expect(profileLang('gre'), 'ell');
      expect(profileLang(' pt-BR '), 'por');
      expect(profileLang('Greek'), '');
      expect(profileLang(null), '');
    });

    test('the tables are show_profile.c\'s, entry for entry (188 ISO 639-1 codes with the withdrawn five, 20 ISO 639-2/B)', () {
      final c = readRepo('common/components/show_profile/src/show_profile.c');
      List<String> table(String name) {
        final body = RegExp('$name\\[\\]\\[\\d\\] = \\{([\\s\\S]*?)\\};').firstMatch(c)![1]!;
        return [for (final m in RegExp(r'"([a-z]+)"').allMatches(body)) m[1]!];
      }

      final one = table('LANG_1_TO_3');
      final b = table('LANG_B_TO_3');
      expect(one, hasLength(188));
      expect(b, hasLength(20));
      expect([for (final e in lang639_1To3.entries) '${e.key}${e.value}'], one);
      expect([for (final e in lang639bTo3.entries) '${e.key}${e.value}'], b);
    });

    test('the parser rewrites [broadcast.N] and [phone.N] lang and reports it; a case change is not reported', () {
      final r = parseProfile('[show]\ninput_channels = 8\n[broadcast.1]\nname = Hall INT\nlang = EN\n'
          '[broadcast.2]\nname = Hall EL\nlang = gre\n'
          '[broadcast.3]\nname = Hall AD\nlang = ELL\n'
          '[phone.1]\nname = Hall PT-BR\nlang = pt-BR\n'
          '[phone.2]\nenabled = false\nlang = de\n');
      expect(r.ok, isTrue, reason: r.message);
      expect(r.message, '');
      expect(r.warnings, 0);
      expect(r.langNormalised, 4);
      expect(r.notes, 'broadcast.1.lang EN -> eng; broadcast.2.lang gre -> ell; phone.1.lang pt-BR -> por; phone.2.lang de -> deu');
      final p = r.profile;
      expect([for (final b in p.broadcasts.take(3)) b.lang], ['eng', 'ell', 'ell']);
      expect(p.phones[0].lang, 'por');
      expect(p.phones[1].lang, 'deu');
      final out = serializeProfile(p);
      expect(out, contains('name = Hall EL\nlang = ell\n'), reason: 'written back as ISO 639-3');
      expect(out, contains('name = Hall PT-BR\nlang = por\n'));
      final again = parseProfile(out);
      expect(again.profile.toJson(), p.toJson());
      expect(again.langNormalised, 0, reason: 'the file the hub writes back reports nothing');
      expect(again.notes, '');
    });

    test("op-app's editor case: the notes of a two-broadcast file", () {
      final r = parseProfile('[broadcast.1]\nname = Hall INT\nlang = en\n[broadcast.2]\nname = Hall EL\nlang = gre\n');
      expect(r.notes, 'broadcast.1.lang en -> eng; broadcast.2.lang gre -> ell');
    });

    test('more rewrites than fit: the notes end in "...", the count has them all', () {
      final t = StringBuffer('$mono16Head[broadcast.1]\nname = Hall INT\nlang = eng\n');
      for (var i = 1; i <= maxPhoneStreamsAll; i++) {
        t.write('[phone.$i]\nenabled = false\nlang = sr-Latn-RS\n');
      }
      final r = parseProfile('$t');
      expect(r.ok, isTrue, reason: r.message);
      expect(r.langNormalised, maxPhoneStreamsAll);
      expect(utf8Bytes(r.notes), lessThan(128));
      expect(r.notes, endsWith('; ...'));
      expect(r.notes, startsWith('phone.1.lang sr-Latn-RS -> srp; phone.2.lang sr-Latn-RS -> srp; '));
      expect(r.notes, isNot(contains('phone.12')));
    });

    test('refused at the line; the messages as show_profile.c writes them', () {
      const msg = 'lang: 3-letter ISO 639-3 code (or 639-2/B gre, 639-1 el)';
      expectRefused('[broadcast.2]\nlang = xx\n', 2, 'broadcast.2.$msg');
      expectRefused('[broadcast.1]\nlang = english\n', 2, 'broadcast.1.$msg');
      expectRefused('$mono16Head[phone.12]\nlang = pt-\n', 4, 'phone.12.$msg');
      expectRefused('$mono8Head[phone.3]\nlang = xx\n', 4, 'phone.3.$msg');
      expectRefused('$mono8Head[phone.3]\nlang = e1l\n', 4, 'phone.3.$msg');
      expectRefused('$mono16Head[phone.12]\nlang = italian\n', 4, 'phone.12.$msg');
      // show-profile.md quotes the message as the code writes it
      expect(readRepo('docs/show-profile.md').replaceAll(RegExp(r'\s+'), ' '), contains('broadcast.N.$msg'));
    });

    test('validate is unchanged: a hand-built 639-2/B code still passes, a 2-letter one does not', () {
      final p = defaultProfile('Cinema');
      p.broadcasts[1].lang = 'gre';
      expect(validateProfile(p), '');
      p.broadcasts[1].lang = 'el';
      expect(validateProfile(p), 'broadcast.2.lang: 3 lowercase letters (ISO 639-3)');
    });
  });
}
