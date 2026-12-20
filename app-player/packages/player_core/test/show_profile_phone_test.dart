// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// Phone-only streams [phone.1..4] (ADR-0019, U17) in the Dart port of the show profile: op-app's cases
// (app-operator/test/phonestreams.test.js, op-app/phone-streams a53b6e5), ported case for case with the
// same names, against show_profile.c's messages (docs/show-profile.md "Phone-only streams").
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

const grClear = 'Καθαροί διάλογοι';

// test_show_profile.c's MONO8_HEAD: 14 lines, so a key right after it is on line 16.
const mono8Head = '[show]\ninput_channels = 8\n'
    '[broadcast.1]\nname = Hall INT\nlang = eng\n[broadcast.2]\nname = Hall EL\nlang = ell\n'
    '[broadcast.3]\nname = Hall AD\nlang = ell\n[broadcast.4]\nname = Hall KIDS\nlang = ell\n';

void name(ProfilePhone ph, {bool enabled = true, String? n, String? lang, String? info, int? usb}) {
  ph.enabled = enabled;
  if (n != null) ph.name = n;
  if (lang != null) ph.lang = lang;
  if (info != null) ph.programInfo = info;
  if (usb != null) ph.usbChannel = usb;
}

void main() {
  test('doc block 4: the mono8 default with phone stream 1 named, 1300 bytes, byte for byte at its end', () {
    final snippet = docExamples()[4];
    final p = defaultMono8('Cinema');
    name(p.phones[0], n: 'Cinema CLEAR', lang: 'ell', info: grClear);
    p.multicast.enabled = true;
    final out = serializeProfile(p);
    expect(byteLength(out), 1300);
    expect(out.endsWith(snippet), isTrue, reason: out);
    final r = parseProfile(out);
    expect(r.ok, isTrue, reason: r.message);
    expect(j(r.profile), j(p));
    final r2 = parseProfile('[show]\ninput_channels = 8\n[broadcast.1]\nname = Hall INT\nlang = eng\n$snippet');
    expect(r2.ok, isTrue, reason: r2.message);
    expect(r2.profile.phones[0].enabled, isTrue);
    expect(r2.profile.phones[0].programInfo, grClear);
  });

  test('the mono8 default: the 4-channel default with input_channels 8, no phone stream in use', () {
    final p = defaultMono8('Cinema');
    expect(validateProfile(p), '');
    expect(p.inputChannels, 8);
    expect([for (final b in p.broadcasts) [b.enabled, b.usbChannel, b.mix]], [for (final c in [0, 1, 2, 3]) [true, c, false]]);
    // twelve since 2026-10-06: the blank ones on USB 5..16
    expect([for (final ph in p.phones) [ph.enabled, ph.usbChannel, ph.mix]], [for (var c = 4; c < 16; c++) [false, c, false]]);
    expect([0, 1, 2, 3].every((i) => !p.phoneInUse(i)), isTrue);
    expect(p.anyPhoneInUse, isFalse);
    expect(checkCard(p, 8), '');
    final out = serializeProfile(p);
    expect(byteLength(out), 1152);
    expect(out, docExamples()[0].replaceFirst('input_channels = 4', 'input_channels = 8'));
    expect(RegExp(r'phone|\.p\d').hasMatch(out), isFalse);
    for (final (i, n) in ['Cinema CLEAR', 'Cinema EASY', 'Cinema FR', 'Cinema COMM'].indexed) {
      name(p.phones[i], n: n, lang: 'ell');
    }
    p.multicast.enabled = true;
    expect(validateProfile(p), '');
    expect(j(parseProfile(serializeProfile(p)).profile), j(p));
    // The stereo-pair 8-channel default leaves no channel for them.
    final pairs = defaultProfile('Cinema', 8)..phones = p.copy().phones;
    expect(validateProfile(pairs), 'broadcast.3 and phone.1 both use USB channel 4');
  });

  test('parse and write back as show_profile.c: case, unknown keys, only the streams in use', () {
    const t = '$mono8Head[Phone.1]\nname = Hall CLEAR\nlang = ELL\nprogram_info = $grClear\n'
        '[phone.3]\nname = Hall FR\nlang = fra\nusb_channel = 7\nmix_with = 6\npreset = 24_2_1\nboard = A\n'
        '[multicast]\nenabled = true\nGroup.P3 = 239.255.20.3:6000\n';
    var r = parseProfile(t);
    expect(r.ok, isTrue, reason: r.message);
    expect(r.warnings, 2); // preset and board: a phone stream has none
    final [p1, p2, p3, p4, ...] = r.profile.phones;
    expect(p1.toJson(), {'enabled': true, 'name': 'Hall CLEAR', 'lang': 'ell', 'program_info': grClear, 'usb_channel': 4, 'mix': false, 'mix_with': 0});
    expect(p2.enabled, isFalse);
    expect(p2.usbChannel, 5);
    expect([p3.enabled, p3.usbChannel, p3.mix, p3.mixWith], [true, 7, true, 6]);
    expect(p4.enabled, isFalse);
    expect(r.profile.multicast.phoneGroups.take(4), ['239.255.10.5:5012', '239.255.10.6:5014', '239.255.20.3:6000', '239.255.10.8:5018']);
    final out = serializeProfile(r.profile);
    expect(out, contains('broadcast_id = 0\n\n[phone.1]\nenabled = true\nname = Hall CLEAR\nlang = ell\nprogram_info = $grClear\nusb_channel = 4\n\n[phone.3]\n'));
    expect(out, contains('usb_channel = 7\nmix_with = 6\n\n[multicast]\n'));
    expect(out.contains('[phone.2]') || out.contains('[phone.4]'), isFalse);
    expect(out, contains('group.4 = 239.255.10.4:5010\ngroup.p1 = 239.255.10.5:5012\ngroup.p3 = 239.255.20.3:6000\nsap = true\n'));
    expect(j(parseProfile(out).profile), j(r.profile));

    // A disabled stream with a name is in use (kept in the file); "enabled = false" sticks.
    r = parseProfile('$mono8Head[phone.2]\nenabled = false\nname = Hall LATER\n');
    expect(r.ok, isTrue, reason: r.message);
    expect(r.profile.phones[1].enabled, isFalse);
    expect([for (var i = 0; i < 4; i++) r.profile.phoneInUse(i)], [false, true, false, false]);
    expect(serializeProfile(r.profile), contains('[phone.2]\nenabled = false\nname = Hall LATER\nlang =\nprogram_info =\n'));

    // Outside the pattern: unknown sections and keys, a warning each.
    r = parseProfile('$mono8Head[phone.13]\nname = Hall FIVE\n[phone.0]\n[phone]\n[multicast]\ngroup.p13 = 239.255.10.9:5020\ngroup.p = x\ngroup.5 = x\n');
    expect(r.ok, isTrue, reason: r.message);
    expect(r.warnings, 6);
    expect(r.profile.anyPhoneInUse, isFalse);
  });

  test("phone stream errors: show_profile.c's messages and lines (test_phone_stream_errors)", () {
    final cases = [
      ('$mono8Head[phone.1]\nenabled = maybe\n', 16, 'phone.1.enabled: true or false'),
      ('$mono8Head[phone.1]\nname = abc\n', 16, 'phone.1.name: 4..32 bytes of UTF-8 text'),
      ('$mono8Head[phone.2]\nname = 0123456789012345678901234567890123\n', 16, 'phone.2.name: 4..32 bytes of UTF-8 text'),
      ('$mono8Head[phone.1]\nname = Bad ${String.fromCharCode(0xd800)} name\n', 16, 'phone.1.name: 4..32 bytes of UTF-8 text'),
      ('$mono8Head[phone.3]\nlang = xx\n', 16, 'phone.3.lang: 3-letter ISO 639-3 code (or 639-2/B gre, 639-1 el)'), // "en" until 2026-10-24
      ('$mono8Head[phone.3]\nlang = e1l\n', 16, 'phone.3.lang: 3-letter ISO 639-3 code (or 639-2/B gre, 639-1 el)'),
      ('$mono8Head[phone.4]\nprogram_info = ${'0123456789' * 6}0123\n', 16, 'phone.4.program_info: up to 63 bytes of UTF-8 text'),
      ('$mono8Head[phone.1]\nusb_channel = 16\n', 16, 'phone.1.usb_channel: integer 0..15'),
      ('$mono8Head[phone.1]\nmix_with = left\n', 16, 'phone.1.mix_with: empty (mono) or an integer 0..15'),
      ('$mono8Head[multicast]\ngroup.p2 = 192.168.1.10:5004\n', 16, 'multicast.group.p2: expected a multicast address a.b.c.d:port (224.0.0.0/4)'),
      ('$mono8Head[phone.1]\nlang = ell\n', 0, 'phone.1.name: 4..32 bytes of UTF-8 text'),
      ('$mono8Head[phone.1]\nname = Hall CLEAR\n', 0, 'phone.1.lang: 3 lowercase letters (ISO 639-3)'),
      ('[broadcast.1]\nname = Hall INT\nlang = eng\n[phone.1]\nname = Hall CLEAR\nlang = ell\n', 0, 'phone.1.usb_channel 4: must be below input_channels (4)'),
      ('$mono8Head[phone.1]\nname = Hall CLEAR\nlang = ell\nusb_channel = 6\nmix_with = 6\n', 0, 'phone.1.mix_with 6: must differ from usb_channel'),
      ('[broadcast.1]\nname = Hall INT\nlang = eng\n[phone.1]\nname = Hall CLEAR\nlang = ell\nusb_channel = 1\nmix_with = 4\n', 0,
          'phone.1.mix_with 4: must be below input_channels (4)'),
      ('$mono8Head[phone.1]\nname = Hall CLEAR\nlang = ell\nusb_channel = 3\n', 0, 'broadcast.4 and phone.1 both use USB channel 3'),
      ('$mono8Head[phone.2]\nname = Hall CLEAR\nlang = ell\nmix_with = 0\n', 0, 'broadcast.1 and phone.2 both use USB channel 0'),
      ('$mono8Head[phone.1]\nname = Hall EL\nlang = ell\n', 0, 'broadcast.2 and phone.1 have the same name'),
      ('$mono8Head[phone.1]\nname = Hall CLEAR\nlang = ell\nmix_with = 6\n[phone.3]\nname = Hall FR\nlang = fra\n', 0, 'phone.1 and phone.3 both use USB channel 6'),
      ('$mono8Head[phone.1]\nname = Hall CLEAR\nlang = ell\n[phone.2]\nname = Hall CLEAR\nlang = ell\n', 0, 'phone.1 and phone.2 have the same name'),
      ('$mono8Head[phone.1]\nname = Hall CLEAR\nlang = ell\n[multicast]\nenabled = true\ngroup.p1 = 239.255.10.2:5006\n', 0,
          'multicast.group.2 and group.p1 are identical'),
      ('$mono8Head[phone.1]\nname = Hall CLEAR\nlang = ell\n[phone.4]\nname = Hall COMM\nlang = eng\n[multicast]\nenabled = true\ngroup.p4 = 239.255.10.5:5012\n', 0,
          'multicast.group.p1 and group.p4 are identical'),
    ];
    for (final (t, line, message) in cases) {
      final r = parseProfile(t);
      expect(r.ok, isFalse, reason: message);
      expect([r.line, r.message], [line, message]);
    }
    // Disabled phone streams are not cross-checked; the multicast groups only while it is enabled.
    final r = parseProfile(
        '$mono8Head[phone.1]\nenabled = false\nname = Hall EL\nusb_channel = 0\n[phone.2]\nname = Hall CLEAR\nlang = ell\n[multicast]\ngroup.p2 = 239.255.10.1:5004\n');
    expect(r.ok, isTrue, reason: r.message);
    final p = defaultMono8('Cinema');
    name(p.phones[0], n: 'Cinema CLEAR', lang: 'ell');
    p.multicast
      ..enabled = true
      ..phoneGroups[0] = '10.0.0.1:5012';
    expect(validateProfile(p), 'multicast.group.p1: not a multicast address/port');
    // An enabled phone stream does not count as a broadcast.
    expect(parseProfile('[show]\ninput_channels = 8\n[phone.1]\nname = Hall CLEAR\nlang = ell\n').message, 'no broadcast is enabled');
    // docs/show-profile.md quotes some of these messages as the code writes them.
    final doc = readRepo('docs/show-profile.md');
    for (final q in [
      'broadcast.2 and phone.1 have the same name',
      'phone.1 and phone.3 have the same name',
      'broadcast.4 and phone.1 both use USB channel 3',
      'phone.1.usb_channel 4: must be below input_channels (4)',
      'multicast.group.2 and group.p1 are identical',
    ]) {
      expect(doc, contains(q));
    }
  });

  test('phone streams on the other card: [routes.<n>ch] usb_channel.pN / mix_with.pN', () {
    const t = '$mono8Head[phone.1]\nname = Hall CLEAR\nlang = ell\n'
        '[phone.2]\nname = Hall FR\nlang = fra\nusb_channel = 7\nmix_with = 6\n'
        '[routes.4ch]\nusb_channel.p1 = 3\nmix_with.p2 = 1\nusb_channel.p2 = 2\nmix_with.p1 =\n';
    var r = parseProfile(t);
    expect([r.ok, r.line, r.message], [false, 0, 'routes.4ch: broadcast.4 and phone.1 both use USB channel 3']);
    const off = '[broadcast.3]\nenabled = false\n[broadcast.4]\nenabled = false\n';
    r = parseProfile(t + off);
    expect(r.message, 'routes.4ch: broadcast.2 and phone.2 both use USB channel 1');
    r = parseProfile('$t$off[routes.4ch]\nmix_with.p2 =\n');
    expect(r.ok, isTrue, reason: r.message);
    final asRead = r.profile;
    expect([for (final x in asRead.other.phoneRoutes.take(4)) [x.usbChannel, x.mix]], [[3, false], [2, false], [6, false], [7, false]]);
    final on4 = forCard(asRead, 4).profile!;
    expect([on4.phones[0].usbChannel, on4.phones[1].usbChannel, on4.phones[1].mix], [3, 2, false]);
    expect([on4.other.phoneRoutes[1].usbChannel, on4.other.phoneRoutes[1].mix], [7, true]);
    expect(validateProfile(on4), '');
    final out = serializeProfile(on4);
    expect(out,
        contains('[routes.8ch]\nusb_channel.1 = 0\nusb_channel.2 = 1\nusb_channel.3 = 2\nusb_channel.4 = 3\nusb_channel.p1 = 4\nusb_channel.p2 = 7\nmix_with.p2 = 6\n'));
    expect(j(parseProfile(out).profile), j(on4));
    expect(j(forCard(on4, 8).profile), j(asRead));

    const head = '[show]\ninput_channels = 8\n[broadcast.1]\nname = Hall INT\nlang = eng\n[broadcast.2]\nname = Hall EL\nlang = ell\n[phone.1]\nname = Hall CLEAR\nlang = ell\n';
    for (final (tail, message) in [
      ('[routes.4ch]\nusb_channel.p1 = 16\n', 'routes.4ch.usb_channel.p1: integer 0..15'),
      ('[routes.4ch]\nmix_with.p2 = x\n', 'routes.4ch.mix_with.p2: empty (mono) or an integer 0..15'),
      ('[routes.4ch]\nusb_channel.1 = 0\n', 'routes.4ch.usb_channel.p1 4: must be below 4'),
      ('[routes.4ch]\nusb_channel.p1 = 2\nmix_with.p1 = 4\n', 'routes.4ch.mix_with.p1 4: must be below 4'),
      ('[routes.4ch]\nusb_channel.p1 = 2\nmix_with.p1 = 2\n', 'routes.4ch.mix_with.p1 2: must differ from usb_channel.p1'),
      ('[routes.4ch]\nusb_channel.p1 = 1\n', 'routes.4ch: broadcast.2 and phone.1 both use USB channel 1'),
      ('[phone.2]\nname = Hall FR\nlang = fra\n[routes.4ch]\nusb_channel.p1 = 2\nusb_channel.p2 = 2\n', 'routes.4ch: phone.1 and phone.2 both use USB channel 2'),
    ]) {
      expect(parseProfile(head + tail).message, message, reason: tail);
    }
    // setOtherCard gives the phone streams the blank routes, and 0 removes them.
    final p = defaultMono8('Cinema');
    p.other.phoneRoutes[0].usbChannel = 77;
    final q = setOtherCard(p, 4)!;
    expect([for (final x in q.other.phoneRoutes) x.usbChannel], [for (var c = 4; c < 16; c++) c]);
    expect(validateProfile(q), ''); // none enabled
    expect(setOtherCard(q, 0)!.other.phoneRoutes[0].usbChannel, 0);
  });

  test('festival_mono8.ini: four phone streams, Greek texts, the 8-channel card only', () {
    final r = parseProfile(readRepo('tools/ui_sim/profiles/festival_mono8.ini'));
    expect(r.ok, isTrue, reason: r.message);
    expect(r.warnings, 0);
    expect(r.profile.multicast.enabled, isTrue);
    for (final (i, ph) in r.profile.phones.indexed) {
      expect([ph.enabled, ph.usbChannel, ph.mix], [i < 4, 4 + i, false]);
    }
    expect(r.profile.phones[0].name, 'EcoFrames CLEAR');
    expect(r.profile.phones[2].lang, 'fra');
    expect(forCard(r.profile, 4).message, 'profile for the 8-channel USB card; this Inclusia has the 4-channel card');
    expect(j(parseProfile(serializeProfile(r.profile)).profile), j(r.profile));
  });

  test('moving a profile with phone streams between the cards', () {
    final p = defaultProfile('Hall', 4);
    p.broadcasts[3].enabled = false;
    name(p.phones[0], n: 'Hall CLEAR', lang: 'ell', usb: 3);
    expect(validateProfile(p), '');
    final r = moveToCard(p, 8);
    expect(r.message, isNull);
    expect([r.profile!.phones[0].usbChannel, r.profile!.phones[0].mix, r.profile!.phones[0].mixWith], [6, true, 7]);
    expect(j(moveToCard(r.profile!, 4).profile), j(p));
    p.phones[0]
      ..mix = true
      ..mixWith = 2;
    p.broadcasts[2].enabled = false;
    expect(moveToCard(p, 8).message, startsWith('phone.1 mixes USB 4+3 of the 4-channel card'));
  });

  test('switching a phone stream on: its own route when free, else the first free channel', () {
    var p = defaultMono8('Cinema');
    switchPhone(p, 1, true);
    expect([p.phones[1].enabled, p.phones[1].usbChannel], [true, 5]); // USB 6: free
    p = defaultProfile('Hall', 4);
    p.broadcasts[2].enabled = false;
    switchPhone(p, 0, true); // USB 5 does not exist on the 4-channel card: the free USB 3
    expect([p.phones[0].usbChannel, p.phones[0].mix], [2, false]);
    switchPhone(p, 1, true); // nothing free: the route stays, the validation says why
    expect(p.phones[1].usbChannel, 5);
    name(p.phones[0], n: 'Hall CLEAR', lang: 'ell');
    name(p.phones[1], n: 'Hall FR', lang: 'fra');
    expect(validateProfile(p), 'phone.2.usb_channel 5: must be below input_channels (4)');
    switchPhone(p, 1, false);
    expect(validateProfile(p), '');
    p = defaultProfile('Cinema', 8); // the stereo pairs take every channel
    switchPhone(p, 0, true);
    expect(p.phones[0].usbChannel, 4);
  });

  test('names only (show mode): what else a profile changes, as hub_api_profile_names_only()', () {
    final live = defaultMono8('Cinema');
    name(live.phones[0], n: 'Cinema CLEAR', lang: 'ell');
    final next = live.copy();
    next.broadcasts[0].name = 'Cinema ORIG';
    next.broadcasts[1].programInfo = 'Μεταγλώττιση';
    next.phones[0]
      ..name = 'Cinema HI'
      ..lang = 'eng';
    next.mode = 'show';
    next.other = setOtherCard(next, 4)!.other; // the other card's routes are not compared
    expect(namesOnlyChanges(live, next), isEmpty);
    next.broadcasts[2].preset = '48_2_2';
    next.phones[1].enabled = true;
    next.phones[0].usbChannel = 6;
    next.name = 'Hall 2';
    next.multicast.enabled = true;
    expect(namesOnlyChanges(live, next), [
      "the show's name",
      "broadcast 3's Auracast settings",
      'the multicast settings',
      "phone-only stream 1's USB channel",
      'phone-only stream 2 switched on',
    ]);
    // Keys of a stream that is off before and after are not compared.
    final a = live.copy();
    a.phones[3].usbChannel = 1;
    a.broadcasts[3].enabled = false;
    final b = a.copy();
    b.broadcasts[3].preset = '16_1_1';
    b.phones[3].usbChannel = 0;
    expect(namesOnlyChanges(a, b), isEmpty);
  });

  test('Mono 8 layout: the routes of eight mono versions, every text and setting kept', () {
    final pairs = defaultProfile('Aegean', 8)..multicast.enabled = true;
    pairs.broadcasts[1].programInfo = 'Μεταγλώττιση';
    expect(isMono8Layout(pairs), isFalse);
    final m = mono8Layout(pairs);
    expect(isMono8Layout(m), isTrue);
    expect(m.inputChannels, 8);
    expect([for (final b in m.broadcasts) '${b.route}'], ['0', '1', '2', '3']);
    expect([for (final b in m.broadcasts) b.name], [for (final b in pairs.broadcasts) b.name]);
    expect(m.broadcasts[1].programInfo, 'Μεταγλώττιση');
    expect(m.multicast.enabled, isTrue);
    expect(validateProfile(m), '');
    expect(j(pairs), j(defaultProfile('Aegean', 8)..multicast.enabled = true..broadcasts[1].programInfo = 'Μεταγλώττιση'), reason: 'not changed');
    // from the 4-channel default: the same broadcasts, the card of eight; switched on, a phone stream fits
    final four = mono8Layout(defaultProfile('Cinema', 4));
    expect(j(four), j(defaultMono8('Cinema')));
    switchPhone(four, 0, true);
    expect(isMono8Layout(four), isTrue);
    four.phones[0].usbChannel = 6;
    expect(isMono8Layout(four), isFalse);
  });

  test('the status profile: the phone streams and their groups come with it', () {
    final p = defaultMono8('Cinema');
    name(p.phones[0], n: 'Cinema CLEAR', lang: 'ell', info: grClear);
    p.multicast
      ..enabled = true
      ..phoneGroups[0] = '239.255.20.5:6000';
    final status = jsonDecode(jsonEncode(p.toJson()..remove('other'))) as Map<String, Object?>;
    final back = profileFromStatus(status);
    expect(j(back), j(p));
    expect(serializeProfile(back), serializeProfile(p));
    // An older hub (no phone_streams): none in use.
    status
      ..remove('phone_streams')
      ..['multicast'] = {...(status['multicast']! as Map), 'phone_groups': null};
    expect(profileFromStatus(status).anyPhoneInUse, isFalse);
  });
}
