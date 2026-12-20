// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// The cases are op-app's (app-operator/test/profile.test.js), ported case for case with the same
// names, so both ports of common/components/show_profile (docs/show-profile.md) stay in step: a case
// added there belongs here too. Profiles are compared through toJson() (deep equality).
import 'dart:convert';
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

int byteLength(String s) => utf8.encode(s).length;

Map<String, Object?> j(ShowProfile? p) => p!.toJson();

// Both cards: [routes.<n>ch], forCard() and setOtherCard() (test_show_profile.c, 2026-09-29).
List<List<int>> routes(ShowProfile p) =>
    [for (final b in p.broadcasts) b.mix ? [b.usbChannel, b.mixWith] : [b.usbChannel]];

// The presentation time: [show] presentation_ms (ADR-0015; test_show_profile.c, 2026-09-30).
const oneBcast = '[broadcast.1]\nname = Hall INT\nlang = eng\n';

// 0.51.0 (P17): stereo versions and roles (ADR-0036 S1 / S2), ported from test_show_profile.c (2026-10-29 / -30).
const mono16Head = '[show]\ninput_channels = 16\n'
    '[broadcast.1]\nname = Hall INT\nlang = eng\n[broadcast.2]\nname = Hall EL\nlang = ell\n'
    '[broadcast.3]\nname = Hall AD\nlang = ell\n[broadcast.4]\nname = Hall KIDS\nlang = ell\n';
// Layout S on board A: INT stereo (slots 0-2), as LAYOUT_S_HEAD and S_INT.
const layoutSHead = '[show]\ninput_channels = 16\nauracast_layout = S\n';
const sInt = '[broadcast.1]\nname = Hall INT\nlang = eng\nboard = A\nslot = 0\nusb_channel = 0\nmix_with = 1\nstereo = 1\n';
// The example profiles written before the stereo keys.
const oldProfiles = [
  'festival_8ch',
  'festival_el',
  'festival_mono16',
  'festival_mono8',
  'festival_usbauto',
  'kit_one_s31',
  'kit_one_s31_16',
];

// run_bad_cases(): each text is refused at that line with that message.
void expectRefused(List<(String, int, String)> cases) {
  for (final (text, line, message) in cases) {
    final r = parseProfile(text);
    expect([r.ok, r.line, r.message], [false, line, message], reason: text);
  }
}

// roundtrip(): parse(serialize(p)) gives p back; returns the text written.
String roundtrip(ShowProfile p) {
  final text = serializeProfile(p);
  final r = parseProfile(text);
  expect(r.ok, isTrue, reason: r.message);
  expect(j(r.profile), j(p));
  return text;
}

void main() {
  test('the default profile serializes exactly as the example in show-profile.md', () {
    expect(serializeProfile(defaultProfile('Cinema')), docExamples()[0]);
    expect(serializeProfile(defaultProfile('Cinema', 4)), docExamples()[0]);
  });

  test('the 8-channel default serializes exactly as the second example (four stereo pairs mixed)', () {
    final p = defaultProfile('Cinema', 8);
    expect(serializeProfile(p), docExamples()[1]);
    expect(byteLength(serializeProfile(p)), 1204);
    expect([for (final b in p.broadcasts) [b.usbChannel, b.mix, b.mixWith]], [
      [0, true, 1],
      [2, true, 3],
      [4, true, 5],
      [6, true, 7],
    ]);
    final r = parseProfile(docExamples()[1]);
    expect(r.ok, isTrue, reason: r.message);
    expect(j(r.profile), j(p));
  });

  test('defaults for small cards disable the broadcasts without a channel, as show_profile_default_ch', () {
    expect([for (final b in defaultProfile('Cinema', 2).broadcasts) b.enabled], [true, true, false, false]);
    expect(defaultProfile('Cinema', 6).broadcasts.every((b) => b.enabled && !b.mix), isTrue);
    expect(defaultProfile('Cinema', 1).inputChannels, 2);
    // clamped to 2..16 (2..8 until 2026-10-06); above 8 the mono layout
    expect(defaultProfile('Cinema', 200).inputChannels, 16);
    expect(defaultProfile('Cinema', 200).broadcasts[0].mix, isFalse);
    expect(validateProfile(defaultProfile('Cinema', 200)), '');
  });

  test('the 8-channel Greek profile of the touchscreen preview parses', () {
    final r = parseProfile(readRepo('tools/ui_sim/profiles/festival_8ch.ini'));
    expect(r.ok, isTrue, reason: r.message);
    expect(r.profile.inputChannels, 8);
    expect(r.profile.broadcasts.any((b) => b.mix), isTrue);
  });

  test('mix_with: parse, checks and messages of show_profile.c', () {
    String base(String b2) =>
        '[show]\ninput_channels = 8\n[broadcast.1]\nname = Hall INT\nlang = eng\nusb_channel = 0\nmix_with = 1\n'
        '[broadcast.2]\nname = Hall EL\nlang = ell\n$b2';
    var r = parseProfile(base('usb_channel = 2\nmix_with =\n'));
    expect(r.ok, isTrue, reason: r.message);
    expect([r.profile.broadcasts[0].mix, r.profile.broadcasts[0].mixWith], [true, 1]);
    expect([r.profile.broadcasts[1].mix, r.profile.broadcasts[1].mixWith], [false, 0]);
    const cases = [
      ('usb_channel = 2\nmix_with = 16\n', 12, 'broadcast.2.mix_with: empty (mono) or an integer 0..15'),
      ('usb_channel = 2\nmix_with = x\n', 12, 'broadcast.2.mix_with: empty (mono) or an integer 0..15'),
      ('usb_channel = 2\nmix_with = 2\n', 0, 'broadcast.2.mix_with 2: must differ from usb_channel'),
      ('usb_channel = 2\nmix_with = 1\n', 0, 'broadcast.1 and broadcast.2 both use USB channel 1 (mix_with)'),
      ('usb_channel = 1\n', 0, 'broadcast.1 and broadcast.2 both use USB channel 1 (mix_with)'),
      ('usb_channel = 0\nmix_with = 3\n', 0, 'broadcast.1 and broadcast.2 both use usb_channel 0'),
    ];
    for (final (b2, line, message) in cases) {
      r = parseProfile(base(b2));
      expect([r.ok, r.line, r.message], [false, line, message], reason: b2);
    }
    r = parseProfile(base('usb_channel = 2\nmix_with = 3\n')
        .replaceFirst('input_channels = 8', 'input_channels = 4')
        .replaceFirst('mix_with = 1', 'mix_with = 5'));
    expect(r.message, 'broadcast.1.mix_with 5: must be below input_channels (4)');
  });

  test('mix_with is written only for a broadcast that mixes, right after usb_channel', () {
    final p = defaultProfile('Cinema', 8);
    p.broadcasts[2].mix = false; // AD mono from USB 5
    final text = serializeProfile(p);
    expect(RegExp(r'^mix_with = ', multiLine: true).allMatches(text).length, 3);
    expect(text, contains('usb_channel = 0\nmix_with = 1\nencrypted = false'));
    expect(text, contains('usb_channel = 4\nencrypted = false'));
  });

  test('the canonical default is 1152 bytes, as the doc says', () {
    expect(byteLength(serializeProfile(defaultProfile('Cinema'))), 1152);
  });

  test('parse(serialize(p)) gives p back', () {
    final p = defaultProfile('Αίθουσα 1');
    p.broadcasts[2].broadcastId = 0x00abcd;
    p.broadcasts[3].enabled = false;
    p.broadcasts[1].programInfo = '  spaced  ';
    p.multicast.enabled = true;
    final r = parseProfile(serializeProfile(p));
    expect(r.ok, isTrue, reason: r.message);
    expect(j(r.profile), j(p));
  });

  test('the Greek festival profile of the touchscreen preview parses', () {
    final r = parseProfile(readRepo('tools/ui_sim/profiles/festival_el.ini'));
    expect(r.ok, isTrue, reason: r.message);
    expect(r.profile.name, 'Φεστιβάλ EcoFrames – Αίθουσα 1');
    expect([for (final b in r.profile.broadcasts) b.name],
        ['EcoFrames INT', 'EcoFrames EL', 'EcoFrames AD', 'EcoFrames KIDS']);
  });

  test('syntax: BOM, CRLF, comments, quotes, case, hex, unknown keys', () {
    final r = parseProfile(
      '${String.fromCharCode(0xfeff)}; c\r\n# c\r\n[SHOW]\r\nName = "  Hall #1 "\r\nMODE = Show\r\nfoo = 1\r\n[broadcast.1]\r\nname = Hall INT\r\n'
      'lang = ENG\r\nbroadcast_id = 0x1F\r\n[extra]\r\nx = 1\r\n',
    );
    expect(r.ok, isTrue, reason: r.message);
    expect(r.profile.name, '  Hall #1 ');
    expect(r.profile.mode, 'show');
    expect(r.profile.broadcasts[0].lang, 'eng');
    expect(r.profile.broadcasts[0].broadcastId, 0x1f);
    expect(r.profile.broadcasts[1].enabled, isFalse);
    expect(r.warnings, 2);
  });

  test('errors carry the hub messages and line numbers', () {
    const cases = [
      ('name = x\n', 1, 'key outside of a section'),
      ('[show\n', 1, 'malformed section header'),
      ('[show]\nnoequals\n', 2, "expected 'key = value'"),
      ('[show]\nextra_delay_ms = 501\n', 2, 'show.extra_delay_ms: integer 0..500'),
      ('[broadcast.1]\nname = Hall INT\npreset = 24_3_1\n', 3, "broadcast.1.preset: unknown BAP preset '24_3_1'"),
      // "en" until 2026-10-24, when ISO 639-1 became valid (contract/show-profile-slots4)
      ('[broadcast.2]\nlang = xx\n', 2, 'broadcast.2.lang: 3-letter ISO 639-3 code (or 639-2/B gre, 639-1 el)'),
      (
        '[multicast]\ngroup.2 = 10.0.0.1:5000\n',
        2,
        'multicast.group.2: expected a multicast address a.b.c.d:port (224.0.0.0/4)'
      ),
      (
        '[broadcast.1]\nname = Hall INT\nlang = eng\n[broadcast.2]\nname = Hall EL\nlang = ell\nboard = A\nslot = 0\n',
        0,
        'broadcast.1 and broadcast.2 both use board A slot 0'
      ),
      ('[show]\nname = x\n', 0, 'no broadcast is enabled'),
      (
        '[broadcast.1]\nname = Hall INT\nlang = eng\nusb_channel = 5\n',
        0,
        'broadcast.1.usb_channel 5: must be below input_channels (4)'
      ),
      (
        '[broadcast.1]\nname = Hall INT\nlang = eng\nencrypted = yes\nbroadcast_code = abc\n',
        0,
        'broadcast.1.broadcast_code: 4..16 bytes required when encrypted'
      ),
    ];
    for (final (text, line, message) in cases) {
      final r = parseProfile(text);
      expect(r.ok, isFalse, reason: text);
      expect(r.message, message, reason: text);
      expect(r.line, line, reason: text);
    }
  });

  test('names are limited in UTF-8 bytes, not characters', () {
    final p = defaultProfile('Cinema');
    p.broadcasts[0].name = 'Ελληνικά ΑΒΓΔΕΖΗ'; // 16 characters, 31 bytes
    expect(validateProfile(p), '');
    p.broadcasts[0].name += 'Θ'; // 33 bytes
    expect(validateProfile(p), 'broadcast.1.name: 4..32 bytes of UTF-8 text');
  });

  test('form values that are not whole numbers are refused', () {
    // The JS form may hold 1.5 or NaN; here the fields are int, so a form keeps a half-typed number
    // in its text field. The intent kept: a form value outside the hub's range gets its message,
    // through a deep copy too, and a status value that is not a whole number is not taken.
    final p = defaultProfile('Cinema');
    p.extraDelayMs = 501;
    expect(validateProfile(p), startsWith('show.extra_delay_ms'));
    final q = cloneProfile(defaultProfile('Cinema'));
    q.broadcasts[1].broadcastId = 0x1000000;
    expect(validateProfile(cloneProfile(q)), 'broadcast.2.broadcast_id: 24-bit value');
    q.broadcasts[1].broadcastId = -1;
    expect(validateProfile(q), 'broadcast.2.broadcast_id: 24-bit value');
    expect(profileFromStatus({'extra_delay_ms': 1.5}).extraDelayMs, 0);
  });

  test('the USB card check: show_profile_check_card()\'s rule (equality) and text', () {
    final four = parseProfile(docExamples()[0]).profile;
    final eight = parseProfile(docExamples()[1]).profile;
    expect(checkCard(four, 4), '');
    expect(checkCard(eight, 8), '');
    expect(checkCard(four, 8), 'profile for the 4-channel USB card; this Inclusia has the 8-channel card');
    expect(checkCard(eight, 4), 'profile for the 8-channel USB card; this Inclusia has the 4-channel card');
    // A file without input_channels is a 4-channel profile (test_show_profile.c).
    final old = parseProfile('[broadcast.1]\nname = Hall INT\nlang = eng\n').profile;
    expect(checkCard(old, 4), '');
    expect(checkCard(old, 8), 'profile for the 4-channel USB card; this Inclusia has the 8-channel card');
    expect(checkCard(defaultProfile('Cinema', 6), 8), isNot(''));
  });

  test('files over 8192 bytes are refused, as the hub does', () {
    expect(profileMaxBytes, 8192);
    expect(sizeError('x' * 8192), '');
    expect(sizeError('x' * 8193), 'larger than 8192 bytes');
    expect(sizeError('α' * 4097), 'larger than 8192 bytes'); // bytes, not characters
  });

  test('moving a profile to the other card moves the routes with it (the layout table)', () {
    final r8 = moveToCard(defaultProfile('Cinema', 4), 8);
    expect(j(r8.profile), j(defaultProfile('Cinema', 8)));
    final r4 = moveToCard(defaultProfile('Cinema', 8), 4);
    expect(j(r4.profile), j(defaultProfile('Cinema', 4)));
    // A mono track on one half of a pair becomes that pair's version; order of the pair is free.
    final p = defaultProfile('Cinema', 8);
    p.broadcasts[2]
      ..usbChannel = 4
      ..mix = false; // AD on USB 5 alone
    p.broadcasts[3]
      ..usbChannel = 7
      ..mixWith = 6;
    expect([for (final b in moveToCard(p, 4).profile!.broadcasts) [b.usbChannel, b.mix]], [
      [0, false],
      [1, false],
      [2, false],
      [3, false],
    ]);
    final g = parseProfile(readRepo('tools/ui_sim/profiles/festival_8ch.ini')).profile;
    final g4 = moveToCard(g, 4).profile!;
    expect(validateProfile(g4), '');
    expect([for (final b in moveToCard(g4, 8).profile!.broadcasts) b.name], [for (final b in g.broadcasts) b.name]);
    expect(checkCard(g4, 4), '');
    // The caller's profile stays as it was.
    expect(g.inputChannels, 8);
  });

  test('moving a profile refuses routes without a counterpart on the other card', () {
    final mix4 = defaultProfile('Cinema', 4);
    mix4.broadcasts[0]
      ..mix = true
      ..mixWith = 3;
    mix4.broadcasts[3].enabled = false;
    expect(moveToCard(mix4, 8).message, 'broadcast.1 mixes USB 1+4 of the 4-channel card: make it one channel first');
    final across = defaultProfile('Cinema', 8);
    across.broadcasts[0]
      ..usbChannel = 1
      ..mixWith = 2;
    across.broadcasts[1].enabled = false;
    expect(moveToCard(across, 4).message,
        'broadcast.1 mixes USB 2+3, not one stereo pair: make it one pair or one channel first');
    final halves = defaultProfile('Cinema', 8); // INT and EL on the two halves of USB 1+2
    halves.broadcasts[0]
      ..usbChannel = 0
      ..mix = false;
    halves.broadcasts[1]
      ..usbChannel = 1
      ..mix = false;
    expect(moveToCard(halves, 4).message, 'on the 4-channel card: broadcast.1 and broadcast.2 both use usb_channel 0');
    expect(moveToCard(defaultProfile('Cinema', 6), 8).message, startsWith('only between the 4-, 8- and 16-channel cards'));
    final bad = defaultProfile('Cinema', 4);
    bad.broadcasts[0].name = 'x';
    expect(moveToCard(bad, 8).message, 'not valid yet: broadcast.1.name: 4..32 bytes of UTF-8 text');
  });

  test('the live profile of status (no broadcast codes) as an editor profile', () {
    final p = defaultProfile('Αίθουσα 1', 8);
    p.broadcasts[1]
      ..encrypted = true
      ..broadcastCode = 'secret12';
    final status = jsonDecode(jsonEncode(p.toJson())) as Map<String, Object?>;
    final sb = status['broadcasts']! as List<Object?>;
    (sb[1]! as Map<String, Object?>)['broadcast_code'] = '';
    (sb[0]! as Map<String, Object?>)['future_field'] = 1;
    final q = profileFromStatus(status);
    final want = p.copy();
    want.broadcasts[1].broadcastCode = '';
    expect(j(q), j(want));
    expect(validateProfile(q), 'broadcast.2.broadcast_code: 4..16 bytes required when encrypted');
    expect(profileFromStatus(null).inputChannels, 4);
    expect(profileFromStatus({'name': 5, 'broadcasts': 'x'}).name, '');
  });

  test('festival_usbauto.ini: its own card as it is, the 4-channel card with [routes.4ch]', () {
    final r = parseProfile(readRepo('tools/ui_sim/profiles/festival_usbauto.ini'));
    expect(r.ok, isTrue, reason: r.message);
    expect(r.warnings, 0);
    final asRead = r.profile;
    expect([asRead.inputChannels, asRead.other.inputChannels], [8, 4]);
    expect(j(forCard(asRead, 8).profile), j(asRead));
    expect(checkCard(asRead, 4), 'profile for the 8-channel USB card; this Inclusia has the 4-channel card');

    final four = forCard(asRead, 4).profile!;
    expect(four.inputChannels, 4);
    expect(routes(four), [
      [0],
      [1],
      [2],
      [3],
    ]);
    expect([for (final b in four.broadcasts) [b.name, b.programInfo]],
        [for (final b in asRead.broadcasts) [b.name, b.programInfo]]);
    expect(validateProfile(four), '');
    expect(checkCard(four, 4), '');
    // It keeps the 8-channel routes: a saved copy still works on both cards.
    expect(four.other.inputChannels, 8);
    expect([for (final r in four.other.routes) r.toJson()],
        [for (final i in [0, 1, 2, 3]) {'usb_channel': 2 * i, 'mix': true, 'mix_with': 2 * i + 1}]);
    final again = parseProfile(serializeProfile(four));
    expect(again.ok, isTrue, reason: again.message);
    expect(j(again.profile), j(four));
    // Swapping back gives the file as read; the caller's profile is not changed.
    expect(j(forCard(four, 8).profile), j(asRead));
    expect(asRead.inputChannels, 8);
    // A third card: refused with the card check's message.
    final third = forCard(asRead, 6);
    expect([third.profile, third.message], [null, 'profile for the 8-channel USB card; this Inclusia has the 6-channel card']);
    // A file without the section keeps the rule of 2026-09-26: refused on the other card.
    final one = parseProfile(readRepo('tools/ui_sim/profiles/festival_8ch.ini')).profile;
    expect(one.other.inputChannels, 0);
    final refused = forCard(one, 4);
    expect([refused.profile, refused.message], [null, 'profile for the 8-channel USB card; this Inclusia has the 4-channel card']);
  });

  test('[routes.<n>ch]: defaults, usb_channel.N alone is mono, repeated section, unknown names', () {
    const head = '[show]\ninput_channels = 4\n[broadcast.1]\nname = Hall INT\nlang = eng\n[broadcast.2]\nname = Hall EL\n'
        'lang = ell\n[broadcast.3]\nname = Hall AD\nlang = ell\n[broadcast.4]\nname = Hall KIDS\nlang = ell\n';
    var r = parseProfile('$head[Routes.8CH]\n'); // an empty section: the 8-channel default; any case
    expect(r.ok, isTrue, reason: r.message);
    expect(r.warnings, 0);
    expect(routes(forCard(r.profile, 8).profile!), [
      [0, 1],
      [2, 3],
      [4, 5],
      [6, 7],
    ]);

    r = parseProfile('$head[routes.8ch]\nusb_channel.3 = 4\nmix_with.2 = 5\nusb_channel.2 = 2\nmix_with.1 = 7\nmix_with.4 =\n');
    expect(r.ok, isTrue, reason: r.message);
    final on8 = forCard(r.profile, 8).profile!;
    expect(routes(on8), [
      [0, 7],
      [2, 5],
      [4],
      [6],
    ]);
    expect(validateProfile(on8), '');

    r = parseProfile('$head[routes.8ch]\nusb_channel.1 = 1\n[broadcast.1]\nrtn = 2\n[routes.8ch]\nmix_with.1 = 0\nlevel.1 = 3\n');
    expect(r.ok, isTrue, reason: r.message);
    expect(r.warnings, 1);
    expect(r.profile.other.routes[0].toJson(), {'usb_channel': 1, 'mix': true, 'mix_with': 0});

    r = parseProfile('$head[routes.17ch]\nusb_channel.1 = 1\n[routes.4]\n[routes.1ch]\n');
    expect(r.ok, isTrue, reason: r.message);
    expect(r.warnings, 3);
    expect(r.profile.other.inputChannels, 0);

    // A disabled broadcast's route for the other card is not checked, as in [broadcast.N].
    r = parseProfile('$head[broadcast.4]\nenabled = false\n[routes.8ch]\nusb_channel.4 = 0\n');
    expect(r.ok, isTrue, reason: r.message);
  });

  test('[routes.<n>ch]: the messages and line numbers of show_profile.c', () {
    const head = '[show]\ninput_channels = 8\n[broadcast.1]\nname = Hall INT\nlang = eng\nusb_channel = 0\nmix_with = 1\n'
        '[broadcast.2]\nname = Hall EL\nlang = ell\nusb_channel = 2\nmix_with = 3\n';
    const cases = [
      ('[routes.8ch]\n', 0, 'routes.8ch: the [broadcast.N] routes are for 8 channels already (input_channels)'),
      ('[routes.4ch]\n[routes.6ch]\n', 14, 'routes.6ch: one [routes.<n>ch] section per file (routes.4ch is there already)'),
      ('[routes.4ch]\nusb_channel.1 = 16\n', 14, 'routes.4ch.usb_channel.1: integer 0..15'),
      ('[routes.4ch]\nmix_with.2 = x\n', 14, 'routes.4ch.mix_with.2: empty (mono) or an integer 0..15'),
      ('[routes.4ch]\nusb_channel.2 = 5\n', 0, 'routes.4ch.usb_channel.2 5: must be below 4'),
      ('[routes.4ch]\nmix_with.1 = 4\n', 0, 'routes.4ch.mix_with.1 4: must be below 4'),
      ('[routes.4ch]\nmix_with.1 = 0\n', 0, 'routes.4ch.mix_with.1 0: must differ from usb_channel.1'),
      ('[routes.4ch]\nusb_channel.2 = 0\n', 0, 'routes.4ch: broadcast.1 and broadcast.2 both use USB channel 0'),
      ('[routes.4ch]\nmix_with.1 = 1\n', 0, 'routes.4ch: broadcast.1 and broadcast.2 both use USB channel 1'),
    ];
    for (final (tail, line, message) in cases) {
      final r = parseProfile(head + tail);
      expect([r.ok, r.line, r.message], [false, line, message], reason: tail);
    }
    final p = defaultProfile('Cinema', 8); // validate() checks a hand-built other too
    p.other.inputChannels = 17;
    expect(validateProfile(p), 'routes.17ch: a card of 2..16 channels');
  });

  test('setOtherCard(): the default routes of another card, written only when set', () {
    final p = defaultProfile('Cinema'); // 4 channels, no other card
    expect(setOtherCard(p, 4), isNull); // its own card
    expect(setOtherCard(p, 17), isNull);
    expect(setOtherCard(p, 1), isNull);
    final oneCard = serializeProfile(p);
    final both = setOtherCard(p, 8)!;
    expect(p.other.inputChannels, 0); // p is not changed
    expect(validateProfile(both), '');
    // Every route mixed: the largest section, 146 bytes as the doc says.
    expect(byteLength(serializeProfile(both)), byteLength(oneCard) + 146);
    final again = parseProfile(serializeProfile(both));
    expect(again.ok, isTrue, reason: again.message);
    expect(j(again.profile), j(both));
    // On the 8-channel card it is exactly the 8-channel default with the 4-channel routes kept.
    expect(j(forCard(both, 8).profile), j(setOtherCard(defaultProfile('Cinema', 8), 4)));
    // Removed: written as a one-card profile again.
    expect(serializeProfile(setOtherCard(both, 0)!), oneCard);
    expect(j(setOtherCard(both, 0)), j(p));
  });

  test('the both-cards example of show-profile.md is the section the code writes', () {
    final snippet = docExamples()[2];
    final text = serializeProfile(setOtherCard(defaultProfile('Cinema', 8), 4)!);
    // the 8-channel example, a blank line, the snippet
    expect(byteLength(text), 1204 + 1 + byteLength(snippet));
    expect(byteLength(text), 1290);
    expect(text, docExamples()[1].replaceFirst('\n[multicast]\n', '\n$snippet\n[multicast]\n'));
  });

  test('moving a both-cards profile to its other card takes its routes (no layout table)', () {
    final p = parseProfile(readRepo('tools/ui_sim/profiles/festival_usbauto.ini')).profile;
    p.other.routes[3] = ProfileRoute(usbChannel: 3, mix: true, mixWith: 2); // a routing the table would not give
    p.other.routes[2] = ProfileRoute(usbChannel: 1);
    p.other.routes[1] = ProfileRoute(usbChannel: 0);
    p.other.routes[0] = ProfileRoute(usbChannel: 2);
    expect(validateProfile(p), 'routes.4ch: broadcast.1 and broadcast.4 both use USB channel 2');
    p.other.routes[3] = ProfileRoute(usbChannel: 3);
    expect(routes(moveToCard(p, 4).profile!), [
      [2],
      [0],
      [1],
      [3],
    ]);
    expect(moveToCard(p, 4).profile!.other.inputChannels, 8);
  });

  test('every BAP preset of show_preset_valid() is offered', () {
    expect(presets.length, 5 * 2 * 2 + 6 * 2);
    expect(presets.contains('441_2_2') && presets.contains('48_6_1') && !presets.contains('48_7_1'), isTrue);
  });

  test('the presentation time example of show-profile.md is the [show] section the code writes', () {
    final snippet = docExamples()[3];
    final p = defaultProfile('Cinema');
    p.presentationMs = 500;
    final text = serializeProfile(p);
    expect(byteLength(text), 1174);
    expect(text, contains(snippet));
    expect(text, docExamples()[0].replaceFirst('input_channels = 4\n', 'input_channels = 4\npresentation_ms = 500\n'));
    final r = parseProfile(text);
    expect(r.ok, isTrue, reason: r.message);
    expect(j(r.profile), j(p));
    // A hand-written file only needs the one line.
    final q = parseProfile('[show]\nPresentation_MS = 500\n$oneBcast');
    expect(q.ok, isTrue, reason: q.message);
    expect(q.warnings, 0);
    expect(q.profile.presentationMs, 500);
  });

  test('presentation_ms off is never written: every existing file stays byte for byte the same', () {
    for (final p in [defaultProfile('Cinema'), defaultProfile('Cinema', 8), setOtherCard(defaultProfile('Cinema', 8), 4)!]) {
      expect(p.presentationMs, 0);
      expect(serializeProfile(p), isNot(contains('presentation')));
    }
    expect(parseProfile(oneBcast).profile.presentationMs, 0);
    final p = defaultProfile('Cinema');
    p.presentationMs = 2000;
    expect(validateProfile(p), '');
    expect(byteLength(serializeProfile(p)), 1152 + 23); // the line is at most 23 bytes
  });

  test('presentation_ms: the limits, hexadecimal, and the values that mean off', () {
    for (final (value, ms) in [('100', 100), ('2000', 2000), ('0x1F4', 500), ('0', 0), ('', 0), ('""', 0)]) {
      final r = parseProfile('[show]\npresentation_ms = 700\npresentation_ms = $value\n$oneBcast');
      expect(r.ok, isTrue, reason: '$value: ${r.message}');
      expect(r.profile.presentationMs, ms, reason: value);
    }
    // extra_delay_ms keeps its meaning while T is off.
    final r = parseProfile('[show]\nextra_delay_ms = 500\npresentation_ms = 0\n$oneBcast');
    expect(r.ok, isTrue, reason: r.message);
    expect(r.profile.extraDelayMs, 500);
  });

  test('presentation_ms: the messages and line numbers of show_profile.c', () {
    const syntax = 'show.presentation_ms: 0 (off) or an integer 100..2000';
    final cases = [
      for (final v in ['99', '1', '2001', '-500', '0.5', '500 ms', '65536'])
        ('[show]\npresentation_ms = $v\n$oneBcast', 2, syntax),
      ('[show]\nextra_delay_ms = 40\npresentation_ms = 500\n$oneBcast', 0,
          'show.extra_delay_ms 40: must be 0 when presentation_ms is set'),
      ('[show]\npresentation_ms = 500\nextra_delay_ms = 1\n$oneBcast', 0,
          'show.extra_delay_ms 1: must be 0 when presentation_ms is set'),
    ];
    for (final (text, line, message) in cases) {
      final r = parseProfile(text);
      expect(r.ok, isFalse, reason: text);
      expect(r.message, message, reason: text);
      expect(r.line, line, reason: text);
    }
    // validate() checks a form's profile the same way. (The JS also tries 1.5 and NaN, which an int
    // field cannot hold: 1 and -1 stand in for them.)
    final p = defaultProfile('Cinema');
    for (final ms in [99, 2001, 1, -1]) {
      p.presentationMs = ms;
      expect(validateProfile(p), 'show.presentation_ms: 0 (off) or 100..2000', reason: '$ms');
    }
    p.presentationMs = 500;
    p.extraDelayMs = 40;
    expect(validateProfile(p), 'show.extra_delay_ms 40: must be 0 when presentation_ms is set');
    // show-profile.md quotes the three messages as the code writes them.
    final md = readRepo('docs/show-profile.md');
    for (final m in [syntax, 'show.presentation_ms: 0 (off) or 100..2000', validateProfile(p)]) {
      expect(md.contains('`$m`'), isTrue, reason: m);
    }
  });

  test('presentation_ms is shared by both cards and read from the status profile when present', () {
    final p = setOtherCard(defaultProfile('Cinema', 8), 4)!;
    p.presentationMs = 450;
    expect(forCard(p, 4).profile!.presentationMs, 450);
    expect(moveToCard(p, 4).profile!.presentationMs, 450);
    final r = parseProfile(serializeProfile(p));
    expect(r.ok, isTrue, reason: r.message);
    expect(j(r.profile), j(p));
    final status = jsonDecode(jsonEncode(defaultProfile('Cinema').toJson())) as Map<String, Object?>;
    expect(profileFromStatus({...status, 'presentation_ms': 500}).presentationMs, 500);
    expect(profileFromStatus(status).presentationMs, 0); // a hub that does not report it yet
  });

  // ---- 0.51.0 (P17): stereo versions and the Auracast layout S (ADR-0036 S1, contract/profile-stereo) ----

  test('stereo: every existing profile is mono and layout A, and is written without the keys', () {
    for (final f in oldProfiles) {
      final r = parseProfile(readRepo('tools/ui_sim/profiles/$f.ini'));
      expect(r.ok, isTrue, reason: '$f: ${r.message}');
      final p = r.profile;
      expect(p.auracastLayout, auracastLayoutA, reason: f);
      for (var i = 0; i < maxBroadcasts; i++) {
        expect([p.broadcasts[i].stereo, p.bcastAirStereo(i)], [false, false], reason: '$f broadcast.${i + 1}');
      }
      expect(p.phones.any((ph) => ph.stereo), isFalse, reason: f);
      final text = serializeProfile(p);
      expect(text, isNot(contains('stereo')), reason: f);
      expect(text, isNot(contains('auracast_layout')), reason: f);
    }
    // The defaults (the 8-channel one mixes four pairs to mono) are mono too; "A" and empty mean A.
    final p8 = defaultProfile('Cinema', 8);
    expect(p8.broadcasts[0].stereo, isFalse);
    expect(stereoPairOk(p8.broadcasts[0].usbChannel, p8.broadcasts[0].mix, p8.broadcasts[0].mixWith), isTrue);
    var r = parseProfile('[show]\nauracast_layout = a\n[broadcast.1]\nname = Hall INT\nlang = eng\nstereo = 0\n');
    expect(r.ok, isTrue, reason: r.message);
    expect([r.profile.auracastLayout, r.profile.broadcasts[0].stereo], [auracastLayoutA, false]);
    r = parseProfile('[show]\nauracast_layout =\n$oneBcast');
    expect(r.ok, isTrue, reason: r.message);
    expect(r.profile.auracastLayout, auracastLayoutA);
    // toJson() carries the keys only when set: the maps of such profiles are what they were.
    expect(p8.toJson().containsKey('auracast_layout'), isFalse);
    expect(p8.broadcasts[0].toJson().containsKey('stereo'), isFalse);
    expect(p8.phones[0].toJson().containsKey('stereo'), isFalse);
  });

  test('stereo: the pair rule, the messages and line numbers of show_profile.c', () {
    expect(stereoPairOk(0, true, 1), isTrue);
    expect(stereoPairOk(14, true, 15), isTrue);
    expect(stereoPairOk(0, false, 1), isFalse); // no mix: mono
    expect(stereoPairOk(1, true, 2), isFalse); // USB 2+3: starts on an even channel
    expect(stereoPairOk(1, true, 0), isFalse); // USB 2+1: right before left
    expect(stereoPairOk(0, true, 2), isFalse); // not adjacent

    const head16 = '[show]\ninput_channels = 16\n';
    expectRefused(const [
      // Syntax (the line of the key).
      ('[broadcast.1]\nstereo = maybe\n', 2, 'broadcast.1.stereo: 0 (mono) or 1 (stereo)'),
      ('[phone.3]\nstereo = 2\n', 2, 'phone.3.stereo: 0 (mono) or 1 (stereo)'),
      // Not a pair (line 0): refused, never silently mono.
      (
        '$head16[broadcast.1]\nname = Hall INT\nlang = eng\nusb_channel = 0\nstereo = 1\n',
        0,
        'broadcast.1 stereo: USB 1 is not a pair; use usb_channel = 0, mix_with = 1 (USB 1+2)'
      ),
      (
        '$head16[broadcast.1]\nname = Hall INT\nlang = eng\nusb_channel = 1\nmix_with = 2\nstereo = 1\n',
        0,
        'broadcast.1 stereo: USB 2+3 is not a pair; use usb_channel = 0, mix_with = 1 (USB 1+2)'
      ),
      (
        '$head16[broadcast.2]\nname = Hall EL\nlang = ell\nusb_channel = 3\nmix_with = 2\nstereo = 1\n',
        0,
        'broadcast.2 stereo: USB 4+3 is not a pair; use usb_channel = 2, mix_with = 3 (USB 3+4)'
      ),
      (
        '$mono16Head[phone.1]\nname = Hall FR\nlang = fra\nstereo = 1\n',
        0,
        'phone.1 stereo: USB 5 is not a pair; use usb_channel = 4, mix_with = 5 (USB 5+6)'
      ),
      (
        '$mono16Head[phone.1]\nname = Hall FR\nlang = fra\nusb_channel = 5\nmix_with = 6\nstereo = 1\n',
        0,
        'phone.1 stereo: USB 6+7 is not a pair; use usb_channel = 4, mix_with = 5 (USB 5+6)'
      ),
      (
        '$mono16Head[phone.12]\nname = Hall FR\nlang = fra\nusb_channel = 15\nmix_with = 14\nstereo = 1\n',
        0,
        'phone.12 stereo: USB 16+15 is not a pair; use usb_channel = 14, mix_with = 15 (USB 15+16)'
      ),
      // The other card's route of a stereo version must be a pair too (an empty section: the default).
      (
        '$head16[broadcast.1]\nname = Hall INT\nlang = eng\nusb_channel = 0\nmix_with = 1\nstereo = 1\n[routes.4ch]\n',
        0,
        'routes.4ch: broadcast.1 stereo: USB 1 is not a pair (use USB 1+2)'
      ),
      (
        '$mono16Head[phone.2]\nname = Hall FR\nlang = fra\nusb_channel = 6\nmix_with = 7\nstereo = 1\n'
            '[routes.8ch]\nusb_channel.p2 = 7\nmix_with.p2 = 6\n',
        0,
        'routes.8ch: phone.2 stereo: USB 8+7 is not a pair (use USB 7+8)'
      ),
    ]);

    // A good pair, on both cards; disabled versions are not checked.
    final r = parseProfile('$head16[broadcast.1]\nname = Hall INT\nlang = eng\nusb_channel = 0\nmix_with = 1\nstereo = yes\n'
        '[broadcast.2]\nenabled = false\nusb_channel = 3\nstereo = 1\n'
        '[phone.1]\nname = Hall FR\nlang = fra\nusb_channel = 6\nmix_with = 7\nstereo = 1\n'
        '[routes.8ch]\nusb_channel.p1 = 4\nmix_with.p1 = 5\n');
    expect(r.ok, isTrue, reason: r.message);
    expect(r.warnings, 0);
    final p = r.profile;
    // an older reader plays the pair's mono mix
    expect([p.broadcasts[0].stereo, p.broadcasts[0].mix, p.broadcasts[0].mixWith], [true, true, 1]);
    expect(p.phones[0].stereo, isTrue);
    expect(p.bcastAirStereo(0), isFalse); // layout A: phones only
    final text = roundtrip(p);
    expect(text, contains('usb_channel = 0\nmix_with = 1\nstereo = 1\nencrypted = false\n'));
    expect(text, contains('usb_channel = 6\nmix_with = 7\nstereo = 1\n'));
    final on8 = forCard(p, 8).profile!; // the 8-channel routes swap in; stereo stays with the version
    expect(validateProfile(on8), '');
    expect([on8.phones[0].usbChannel, on8.phones[0].stereo], [4, true]);
    expect(stereoPairOk(on8.phones[0].usbChannel, on8.phones[0].mix, on8.phones[0].mixWith), isTrue);

    // A hand-built profile: the same rule in validateProfile().
    final q = defaultMono16('Cinema');
    q.phones[0]
      ..enabled = true
      ..name = 'Cinema FR'
      ..lang = 'fra'
      ..stereo = true;
    expect(validateProfile(q), 'phone.1 stereo: USB 5 is not a pair; use usb_channel = 4, mix_with = 5 (USB 5+6)');
    q.phones[0]
      ..mix = true
      ..mixWith = 5;
    expect(validateProfile(q), '');

    // show-profile.md quotes these messages as the code writes them.
    final md = readRepo('docs/show-profile.md');
    for (final m in [
      'broadcast.2 stereo: USB 4+3 is not a pair; use usb_channel = 2, mix_with = 3 (USB 3+4)',
      'phone.1 stereo: USB 6+7 is not a pair; use usb_channel = 4, mix_with = 5 (USB 5+6)',
      'broadcast.1 stereo: USB 1 is not a pair; use usb_channel = 0, mix_with = 1 (USB 1+2)',
      'routes.4ch: broadcast.1 stereo: USB 1 is not a pair (use USB 1+2)',
    ]) {
      expect(md, contains(m));
    }
  });

  test('layout S: the rules and messages of show_profile.c, festival_stereo.ini', () {
    expectRefused(const [
      ('[show]\nauracast_layout = B\n', 2, 'show.auracast_layout: A or S (B is reserved)'),
      ('[show]\nauracast_layout = stereo\n', 2, 'show.auracast_layout: A or S (B is reserved)'),
      (
        '$layoutSHead[broadcast.1]\nname = Hall INT\nlang = eng\nslot = 1\nusb_channel = 0\nmix_with = 1\nstereo = 1\n',
        0,
        'broadcast.1 stereo (layout S): slot must be 0 (left 0, right 1, mono copy 2)'
      ),
      (
        '$layoutSHead$sInt[broadcast.2]\nname = Hall EL\nlang = ell\nboard = A\nslot = 3\nusb_channel = 2\nmix_with = 3\nstereo = 1\n',
        0,
        'broadcast.1 and broadcast.2: layout S takes one stereo broadcast per board'
      ),
      (
        '$layoutSHead$sInt[broadcast.2]\nname = Hall EL\nlang = ell\nboard = A\nslot = 2\nusb_channel = 2\n',
        0,
        "broadcast.2: board A slot 2 is broadcast.1's (layout S: stereo on slots 0..2)"
      ),
      (
        '$layoutSHead$sInt[broadcast.2]\nname = Hall EL\nlang = ell\nboard = A\nslot = 1\nusb_channel = 2\n',
        0,
        "broadcast.2: board A slot 1 is broadcast.1's (layout S: stereo on slots 0..2)"
      ),
      (
        '$layoutSHead$sInt[broadcast.2]\nname = Hall INT mono\nlang = eng\nboard = A\nslot = 3\nusb_channel = 2\n',
        0,
        "broadcast.1's mono copy has the name of broadcast.2"
      ),
      ('$layoutSHead$sInt[phone.1]\nname = Hall INT mono\nlang = eng\n', 0, "broadcast.1's mono copy has the name of phone.1"),
      // two 28-byte names cut to the same 27 bytes before " mono"
      (
        '$layoutSHead[broadcast.1]\nname = ABCDEFGHIJKLMNOPQRSTUVWXYZ0x\nlang = eng\nusb_channel = 0\nmix_with = 1\nstereo = 1\n'
            '[broadcast.3]\nname = ABCDEFGHIJKLMNOPQRSTUVWXYZ0y\nlang = eng\nusb_channel = 2\nmix_with = 3\nstereo = 1\n',
        0,
        'broadcast.1 and broadcast.3: their mono copies have the same name'
      ),
    ]);

    // Under layout A the same stereo broadcasts have no slot rule: each is one mono slot on Auracast.
    var r = parseProfile('[show]\ninput_channels = 16\n$sInt'
        '[broadcast.2]\nname = Hall EL\nlang = ell\nboard = A\nslot = 1\nusb_channel = 2\nmix_with = 3\nstereo = 1\n'
        '[phone.1]\nname = Hall INT mono\nlang = eng\n');
    expect(r.ok, isTrue, reason: r.message);
    expect(r.profile.bcastAirStereo(0), isFalse);
    expect(checkSlots(r.profile, 2), '');

    // The example: board A in layout S, board B as layout A.
    r = parseProfile(readRepo('tools/ui_sim/profiles/festival_stereo.ini'));
    expect(r.ok, isTrue, reason: r.message);
    expect([r.warnings, r.langNormalised], [0, 0]);
    final p = r.profile;
    expect(p.auracastLayout, auracastLayoutS);
    expect(p.bcastAirStereo(0), isTrue);
    for (var i = 1; i < maxBroadcasts; i++) {
      expect([p.broadcasts[i].stereo, p.bcastAirStereo(i)], [false, false], reason: 'broadcast.${i + 1}');
    }
    expect([p.broadcasts[0].slot, p.broadcasts[1].slot], [layoutSSlotLeft, layoutSSlotMono]);
    expect([p.phones[0].stereo, p.phones[0].usbChannel, p.phones[1].stereo], [true, 6, false]);
    expect(checkCard(p, 16), '');
    expect(checkSlots(p, 4), '');
    expect(checkSlots(p, 2), 'broadcast.1 stereo needs slots 0..2; this Inclusia sends slots 0..1 per board');
    expect(roundtrip(p), contains('ui_lang = ell\nauracast_layout = S\n\n[broadcast.1]\n'));
    expect(p.toJson()['auracast_layout'], 'S');

    // setOtherCard() gives the default routes: on the 8-channel card a stereo phone stream on its blank route
    // (USB 5, mono) must be moved by the caller, as any phone stream there.
    expect(validateProfile(setOtherCard(p, 8)!), 'routes.8ch: phone.1 stereo: USB 5 is not a pair (use USB 5+6)');

    // validateProfile() on a hand-built profile: the layout's value.
    final q = defaultProfile('Cinema')..auracastLayout = 'B';
    expect(validateProfile(q), 'show.auracast_layout: A or S (B is reserved)');
    expect([q.bcastAirStereo(-1), q.bcastAirStereo(maxBroadcasts)], [false, false]);

    final md = readRepo('docs/show-profile.md');
    for (final m in [
      'broadcast.1 stereo (layout S): slot must be 0 (left 0, right 1, mono copy 2)',
      'broadcast.1 and broadcast.2: layout S takes one stereo broadcast per board',
      "broadcast.2: board A slot 2 is broadcast.1's (layout S: stereo on slots 0..2)",
      "broadcast.1's mono copy has the name of phone.1",
      'broadcast.1 stereo needs slots 0..2; this Inclusia sends slots 0..1 per board',
      'show.auracast_layout: A or S (B is reserved)',
    ]) {
      expect(md, contains(m));
    }
  });

  test('the stereo example of show-profile.md (block 7) is what the code writes', () {
    // defaultMono16() with layout S, INT in stereo on USB 1+2 (board A slots 0-2), EL on board A slot 3 (USB 3), AD
    // and KIDS on USB 4 and 5.
    final p = defaultMono16('Cinema')..auracastLayout = auracastLayoutS;
    p.broadcasts[0]
      ..mix = true
      ..mixWith = 1
      ..stereo = true;
    p.broadcasts[1]
      ..slot = 3
      ..usbChannel = 2;
    p.broadcasts[2].usbChannel = 3;
    p.broadcasts[3].usbChannel = 4;
    expect(validateProfile(p), '');
    final text = serializeProfile(p);
    expect(byteLength(text), 1197); // as the doc says
    expect(text, contains(docExamples()[7]));
    roundtrip(p);
  });

  // ---- 0.51.0 (P17): each version's role and the film's original language (ADR-0036 S2, contract/profile-roles) ----

  test('roles: the names and numbers of show_role_t', () {
    // The numbers of hub_api_role_t and net_proto's np_role_t: 0 unknown, then media's audio_roles order.
    expect(roleNames, ['unknown', 'original', 'dub', 'ad', 'hoh', 'kids', 'easy', 'commentary', 'spoken']);
    for (var i = 0; i < roleNames.length; i++) {
      expect([roleName(i), roleParse(roleNames[i])], [roleNames[i], i]);
    }
    expect(roleRule, '${roleNames.sublist(1).join(', ')} or unknown'); // HUB_API_ROLE_RULE's text
    expect([roleName(-1), roleName(roleNames.length)], ['?', '?']);
    expect(roleParse(''), 0);
    expect(roleParse('AD'), 3); // any case, as the profile's other words
    expect([roleParse('describer'), roleParse('a')], [-1, -1]);
  });

  test('roles: every existing profile reads every role and the original language unknown, written without them', () {
    for (final f in [...oldProfiles, 'festival_stereo']) {
      final r = parseProfile(readRepo('tools/ui_sim/profiles/$f.ini'));
      expect(r.ok, isTrue, reason: '$f: ${r.message}');
      final p = r.profile;
      expect(p.originalLang, '', reason: f);
      expect(p.broadcasts.every((b) => b.role == roleUnknown), isTrue, reason: f);
      expect(p.phones.every((ph) => ph.role == roleUnknown), isTrue, reason: f);
      final text = serializeProfile(p);
      expect(text, isNot(contains('role')), reason: f);
      expect(text, isNot(contains('original_lang')), reason: f);
      expect(p.toJson().containsKey('original_lang'), isFalse, reason: f);
    }
    // Empty values mean unknown, as no key.
    var r = parseProfile('[show]\noriginal_lang =\n[broadcast.1]\nname = Hall INT\nlang = eng\nrole =\n');
    expect(r.ok, isTrue, reason: r.message);
    expect([r.warnings, r.profile.originalLang, r.profile.broadcasts[0].role], [0, '', roleUnknown]);
    // A later line wins; original_lang in [broadcast.N] is an unknown key there.
    r = parseProfile('[show]\noriginal_lang = eng\n[broadcast.1]\nname = Hall INT\nlang = eng\n'
        'role = commentary\nrole = unknown\noriginal_lang = x\n');
    expect(r.ok, isTrue, reason: r.message);
    expect([r.warnings, r.profile.broadcasts[0].role, r.profile.originalLang], [1, roleUnknown, 'eng']);
  });

  test('roles: parse, round trip and where the writer puts role and original_lang', () {
    var r = parseProfile('$mono16Head[show]\noriginal_lang = GRE\n'
        '[broadcast.1]\nrole = Original\n'
        '[broadcast.2]\nrole = DUB\n'
        '[broadcast.3]\nenabled = false\nrole = ad\n'
        '[phone.1]\nname = Hall CLEAR\nlang = ell\nrole = hoh\n'
        '[phone.2]\nenabled = false\nrole = spoken\n'
        '[phone.12]\nname = Hall FR\nlang = fra\nrole = dub\n');
    expect(r.ok, isTrue, reason: r.message);
    expect(r.warnings, 0);
    var p = r.profile;
    expect(p.originalLang, 'ell');
    expect([r.langNormalised, r.notes], [1, 'show.original_lang GRE -> ell']);
    expect([for (final b in p.broadcasts) b.role], ['original', 'dub', 'ad', 'unknown']);
    expect([p.phones[0].role, p.phones[1].role, p.phones[11].role], ['hoh', 'spoken', 'dub']);
    // A disabled phone stream with only a role is in use, so its role is written and read back.
    expect([p.phoneInUse(1), p.phoneInUse(2)], [true, false]);
    var text = roundtrip(p);
    // Where the writer puts them: role after stereo (before encrypted; last in [phone.N]), original_lang after
    // auracast_layout; lowercase.
    expect(text, contains('input_channels = 16\noriginal_lang = ell\n\n[broadcast.1]\n'));
    expect(text, contains('usb_channel = 0\nrole = original\nencrypted = false\n'));
    expect(text, contains('usb_channel = 2\nrole = ad\nencrypted = false\n'));
    expect(text, contains('[phone.2]\nenabled = false\nname =\nlang =\nprogram_info =\nusb_channel = 5\nrole = spoken\n'));
    expect(text, contains('usb_channel = 15\nrole = dub\n'));

    // With stereo and layout S.
    r = parseProfile('[show]\ninput_channels = 16\nauracast_layout = S\noriginal_lang = el\n'
        '[broadcast.1]\nname = Hall INT\nlang = eng\nusb_channel = 0\nmix_with = 1\nstereo = 1\nrole = original\n');
    expect(r.ok, isTrue, reason: r.message);
    expect(r.notes, 'show.original_lang el -> ell');
    text = roundtrip(r.profile);
    expect(text, contains('auracast_layout = S\noriginal_lang = ell\n'));
    expect(text, contains('mix_with = 1\nstereo = 1\nrole = original\nencrypted = false\n'));

    // The card swap and the one-board move keep the roles (they belong to the version, not its route).
    r = parseProfile('$mono16Head[broadcast.4]\nrole = kids\n[phone.1]\nname = Hall FR\nlang = fra\nrole = dub\n'
        '[routes.8ch]\nusb_channel.1 = 0\nusb_channel.2 = 1\nusb_channel.3 = 2\nusb_channel.4 = 3\nusb_channel.p1 = 4\n');
    expect(r.ok, isTrue, reason: r.message);
    p = forCard(r.profile, 8).profile!;
    expect([p.broadcasts[3].role, p.phones[0].role], ['kids', 'dub']);
    expect(ontoOneBoard(p, 'A'), isTrue);
    expect(p.broadcasts[3].role, 'kids');
  });

  test('roles: the messages and line numbers of show_profile.c', () {
    expectRefused(const [
      ('[broadcast.1]\nrole = describer\n', 2, 'broadcast.1.role: original, dub, ad, hoh, kids, easy, commentary, spoken or unknown'),
      (
        '[broadcast.4]\nname = Hall KIDS\nrole = kids, easy\n',
        3,
        'broadcast.4.role: original, dub, ad, hoh, kids, easy, commentary, spoken or unknown'
      ),
      ('[phone.12]\nrole = 3\n', 2, 'phone.12.role: original, dub, ad, hoh, kids, easy, commentary, spoken or unknown'),
      ('[show]\noriginal_lang = greek\n', 2, 'show.original_lang: empty or a 3-letter ISO 639-3 code (or 639-2/B gre, 639-1 el)'),
      ('[show]\nname = x\noriginal_lang = e1l\n', 3, 'show.original_lang: empty or a 3-letter ISO 639-3 code (or 639-2/B gre, 639-1 el)'),
    ]);

    // A hand-built profile: validateProfile() checks every version's role, enabled or not, and original_lang. (The C
    // test sets a number past SHOW_ROLES; here a text that is not a key value stands in for it.)
    final p = defaultProfile('Cinema');
    expect(validateProfile(p), '');
    p.broadcasts[3]
      ..enabled = false
      ..role = 'describer';
    expect(validateProfile(p), 'broadcast.4.role: original, dub, ad, hoh, kids, easy, commentary, spoken or unknown');
    p.broadcasts[3].role = 'spoken';
    p.phones[11].role = 'AD'; // stored lowercase by the parser: anything else is not a role
    expect(validateProfile(p), 'phone.12.role: original, dub, ad, hoh, kids, easy, commentary, spoken or unknown');
    p.phones[11].role = roleUnknown;
    expect(validateProfile(p), '');
    for (final bad in ['EL', 'Ell', 'el', 'e', 'ell1']) {
      p.originalLang = bad;
      expect(validateProfile(p), 'show.original_lang: empty or 3 lowercase letters (ISO 639-3)', reason: bad);
    }
    p.originalLang = 'ell';
    expect(validateProfile(p), '');

    // show-profile.md quotes these messages as the code writes them.
    final md = readRepo('docs/show-profile.md');
    for (final m in [
      'broadcast.1.role: original, dub, ad, hoh, kids, easy, commentary, spoken or unknown',
      'show.original_lang: empty or a 3-letter ISO 639-3 code (or 639-2/B gre, 639-1 el)',
      'show.original_lang: empty or 3 lowercase letters (ISO 639-3)',
      'show.original_lang el -> ell',
    ]) {
      expect(md, contains(m));
    }
  });

  test('festival_roles.ini: every version with its role, the film in English', () {
    final r = parseProfile(readRepo('tools/ui_sim/profiles/festival_roles.ini'));
    expect(r.ok, isTrue, reason: r.message);
    expect(r.warnings, 0);
    final p = r.profile;
    expect(p.originalLang, 'eng');
    expect(p.broadcasts.every((b) => b.enabled), isTrue);
    expect([for (final b in p.broadcasts) b.role], ['original', 'dub', 'ad', 'kids']);
    expect([for (final ph in p.phones.take(3)) ph.role], ['hoh', 'spoken', 'dub']);
    expect([p.phones[2].enabled, p.phoneInUse(3)], [true, false]);
    expect(checkCard(p, 16), '');
    expect(checkSlots(p, 2), '');
    roundtrip(p);
  });

  test('the roles example of show-profile.md (block 8) is what the code writes', () {
    // defaultProfile() for a film made in English: INT the original, EL a dub, AD the audio description, KIDS the
    // children's version.
    final p = defaultProfile('Cinema')..originalLang = 'eng';
    for (final (i, role) in ['original', 'dub', 'ad', 'kids'].indexed) {
      p.broadcasts[i].role = role;
    }
    expect(validateProfile(p), '');
    final text = serializeProfile(p);
    expect(byteLength(text), 1221); // as the doc says
    expect(text, contains(docExamples()[8]));
    roundtrip(p);
  });

  test('status.profile: stereo, role and original_lang read back; a later role reads as unknown', () {
    final p = parseProfile(readRepo('tools/ui_sim/profiles/festival_stereo.ini')).profile..originalLang = 'eng';
    p.broadcasts[2].role = 'ad';
    p.phones[1].role = 'hoh';
    final status = jsonDecode(jsonEncode(p.toJson())) as Map<String, Object?>;
    expect(j(profileFromStatus(status)), j(p));
    final sb = status['broadcasts']! as List<Object?>;
    (sb[2]! as Map<String, Object?>)['role'] = 'narration'; // a value a later hub adds
    expect(profileFromStatus(status).broadcasts[2].role, roleUnknown);
    // A hub that reports every key (stereo false, role unknown) reads as one that writes them only when set.
    final full = jsonDecode(jsonEncode(defaultProfile('Cinema').toJson())) as Map<String, Object?>;
    for (final b in full['broadcasts']! as List<Object?>) {
      (b! as Map<String, Object?>)
        ..['stereo'] = false
        ..['role'] = 'unknown';
    }
    full['original_lang'] = '';
    expect(j(profileFromStatus(full)), j(defaultProfile('Cinema')));
  });
}
