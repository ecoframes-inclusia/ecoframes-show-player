// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// Sixteen versions, the film plan's keys and the touchscreen's language (contract/show-profile-plan,
// ADR-0025 / ADR-0020 / ADR-0022, 2026-10-06) in the Dart port of the show profile: test_show_profile.c's
// cases of that round (test_default_mono16 .. test_largest_sixteen_version_profile_fits), ported case
// for case against show_profile.c's messages, plus the show-mode rules of hub_api (names only, plan).
import 'dart:convert';
import 'dart:io';

import 'package:player_core/src/kit/hub_status.dart';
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

// test_show_profile.c's MONO8_HEAD and MONO16_HEAD: 14 lines, so a key right after it is on line 16.
const mono8Head = '[show]\ninput_channels = 8\n'
    '[broadcast.1]\nname = Hall INT\nlang = eng\n[broadcast.2]\nname = Hall EL\nlang = ell\n'
    '[broadcast.3]\nname = Hall AD\nlang = ell\n[broadcast.4]\nname = Hall KIDS\nlang = ell\n';
const mono16Head = '[show]\ninput_channels = 16\n'
    '[broadcast.1]\nname = Hall INT\nlang = eng\n[broadcast.2]\nname = Hall EL\nlang = ell\n'
    '[broadcast.3]\nname = Hall AD\nlang = ell\n[broadcast.4]\nname = Hall KIDS\nlang = ell\n';

/// roundtrip(): written, read back, the same profile.
String roundtrip(ShowProfile p) {
  final out = serializeProfile(p);
  final r = parseProfile(out);
  expect(r.ok, isTrue, reason: r.message);
  expect(j(r.profile), j(p));
  return out;
}

void main() {
  test('the mono16 default: sixteen versions, twelve phone streams off on USB 5..16 (test_default_mono16)', () {
    expect(maxPhoneStreams, 4); // what the consumers written before loop to
    expect(maxPhoneStreamsAll, 12);
    expect(maxStreams, 16);

    final p = defaultMono16('Cinema');
    expect(validateProfile(p), '');
    expect(p.inputChannels, 16);
    expect([for (final b in p.broadcasts) [b.enabled, b.usbChannel, b.mix]], [for (var c = 0; c < 4; c++) [true, c, false]]);
    expect(p.phones.length, 12);
    for (final (i, ph) in p.phones.indexed) {
      expect([ph.enabled, p.phoneInUse(i), ph.usbChannel, ph.mix], [false, false, 4 + i, false]);
      expect(p.multicast.phoneGroups[i], '239.255.10.${5 + i}:${5012 + 2 * i}');
    }
    expect(p.multicast.phoneGroups[11], '239.255.10.16:5034');
    expect(checkCard(p, 16), '');
    expect(checkCard(p, 8), 'profile for the 16-channel USB card; this Inclusia has the 8-channel card');
    expect(isMono16Layout(p), isTrue);
    expect(isMono8Layout(p), isFalse);

    // The 4-channel default with input_channels = 16, and defaultProfile(.., 16).
    expect(byteLength(serializeProfile(p)), 1153);
    expect(j(defaultProfile('Cinema')..inputChannels = 16), j(p));
    expect(j(defaultProfile('Cinema', 16)), j(p));
    final p12 = defaultProfile('Cinema', 12); // any count above 8 but the 8-channel card: mono
    expect(p12.inputChannels, 12);
    expect(p12.broadcasts[3].mix, isFalse);
    expect(validateProfile(p12), '');

    // Naming and enabling the twelve phone streams is all sixteen versions need.
    for (final (i, ph) in p.phones.indexed) {
      ph
        ..enabled = true
        ..name = 'Cinema V${'${i + 5}'.padLeft(2, '0')}'
        ..lang = 'ell';
    }
    p.multicast.enabled = true;
    expect(validateProfile(p), '');
    final out = roundtrip(p);
    expect(out, contains('usb_channel = 12\n\n[phone.10]\nenabled = true\nname = Cinema V14\n'));
    expect(out, contains('[phone.12]\nenabled = true\nname = Cinema V16\nlang = ell\nprogram_info =\nusb_channel = 15\n\n[multicast]\n'));
    expect(out, contains('group.p9 = 239.255.10.13:5028\ngroup.p10 = 239.255.10.14:5030\n'));
    expect(out, contains('group.p12 = 239.255.10.16:5034\nsap = true\n'));

    // Two of them with one name, or one USB channel, are refused as for streams 1..4.
    p.phones[11].name = 'Cinema V05';
    expect(validateProfile(p), 'phone.1 and phone.12 have the same name');
    p.phones[11].name = 'Cinema V16';
    p.phones[10].usbChannel = 15;
    expect(validateProfile(p), 'phone.11 and phone.12 both use USB channel 15');
    p.phones[10].usbChannel = 14;
    p.multicast.phoneGroups[11] = p.multicast.phoneGroups[10];
    expect(validateProfile(p), 'multicast.group.p11 and group.p12 are identical');

    // On the 8-channel card phone streams 5..12 have no channel of their own (blank: USB 9..16).
    final m8 = defaultMono8('Cinema');
    m8.phones[4] = p.phones[4].copy();
    expect(validateProfile(m8), 'phone.5.usb_channel 8: must be below input_channels (8)');
  });

  test('phone streams 5..12: parse, write, the other card, messages, unknown names (test_phone_streams_5_to_12)', () {
    const t = '$mono16Head'
        '[phone.10]\nname = Hall TEN\nlang = deu\nusb_channel = 13\nmix_with = 12\n'
        '[PHONE.12]\nname = Hall TWELVE\nlang = ita\n'
        '[multicast]\nenabled = true\nGroup.P10 = 239.255.20.10:6010\n'
        '[routes.8ch]\nusb_channel.1 = 0\nusb_channel.2 = 1\nusb_channel.3 = 2\nusb_channel.4 = 3\n'
        'usb_channel.p10 = 7\nUSB_CHANNEL.P12 = 6\nmix_with.p12 = 5\n';
    var r = parseProfile(t);
    expect(r.ok, isTrue, reason: r.message);
    expect(r.warnings, 0);
    final p10 = r.profile.phones[9], p12 = r.profile.phones[11];
    expect([p10.enabled, p10.lang, p10.usbChannel, p10.mix, p10.mixWith], [true, 'deu', 13, true, 12]);
    expect(r.profile.multicast.phoneGroups[9], '239.255.20.10:6010');
    expect([p12.enabled, p12.usbChannel], [true, 15]); // blank: USB 16
    expect(r.profile.multicast.phoneGroups[11], '239.255.10.16:5034');
    expect([for (var i = 0; i < maxPhoneStreams; i++) r.profile.phoneInUse(i)], [false, false, false, false]);
    expect(r.profile.other.phoneRoutes[9].toJson(), {'usb_channel': 7, 'mix': false, 'mix_with': 0});
    expect(r.profile.other.phoneRoutes[11].toJson(), {'usb_channel': 6, 'mix': true, 'mix_with': 5});

    final out = roundtrip(r.profile);
    expect(out, contains('broadcast_id = 0\n\n[phone.10]\n'));
    expect(out, contains('usb_channel = 13\nmix_with = 12\n\n[phone.12]\n'));
    expect(out, contains('[routes.8ch]\nusb_channel.1 = 0\nusb_channel.2 = 1\nusb_channel.3 = 2\n'
        'usb_channel.4 = 3\nusb_channel.p10 = 7\nusb_channel.p12 = 6\nmix_with.p12 = 5\n\n[multicast]\n'));

    // The hub with the 8-channel card takes those routes, and swaps back.
    final asRead = r.profile;
    final on8 = forCard(asRead, 8).profile!;
    expect([on8.inputChannels, on8.phones[9].usbChannel, on8.phones[11].usbChannel], [8, 7, 6]);
    expect(validateProfile(on8), '');
    expect(j(forCard(on8, 16).profile), j(asRead));

    // An 8-channel file with routes for the 16-channel card: an empty [routes.16ch] is its mono layout.
    r = parseProfile('$mono8Head[phone.1]\nname = Hall CLEAR\nlang = ell\n'
        '[phone.9]\nenabled = false\nname = Hall NINE\nusb_channel = 5\n[routes.16ch]\n');
    expect(r.ok, isTrue, reason: r.message);
    expect(r.profile.other.inputChannels, 16);
    expect(r.profile.other.routes[0].mix, isFalse);
    expect(r.profile.other.phoneRoutes[8].usbChannel, 12);
    expect(roundtrip(r.profile),
        contains('[routes.16ch]\nusb_channel.1 = 0\nusb_channel.2 = 1\nusb_channel.3 = 2\nusb_channel.4 = 3\nusb_channel.p1 = 4\nusb_channel.p9 = 12\n'));
    expect(forCard(r.profile, 16).profile!.inputChannels, 16);

    // Errors name the stream with two digits as with one.
    final cases = [
      ('$mono16Head[phone.11]\nusb_channel = 16\n', 16, 'phone.11.usb_channel: integer 0..15'),
      ('$mono16Head[phone.12]\nlang = italian\n', 16, 'phone.12.lang: 3-letter ISO 639-3 code (or 639-2/B gre, 639-1 el)'),
      ('$mono16Head[multicast]\ngroup.p12 = 10.0.0.1:5004\n', 16, 'multicast.group.p12: expected a multicast address a.b.c.d:port (224.0.0.0/4)'),
      ('$mono16Head[phone.10]\nname = Hall TEN\nlang = deu\nusb_channel = 2\n', 0, 'broadcast.3 and phone.10 both use USB channel 2'),
      ('$mono16Head[routes.8ch]\nusb_channel.p11 = x\n', 16, 'routes.8ch.usb_channel.p11: integer 0..15'),
      ('$mono8Head[routes.16ch]\nmix_with.p9 = 16\n', 16, 'routes.16ch.mix_with.p9: empty (mono) or an integer 0..15'),
    ];
    for (final (text, line, message) in cases) {
      final x = parseProfile(text);
      expect([x.ok, x.line, x.message], [false, line, message], reason: text);
    }

    // Outside the pattern: unknown sections and keys, a warning each (as older firmware reads them all).
    r = parseProfile('$mono16Head[phone.13]\nname = Hall 13\n[phone.012]\n[phone.1a]\n'
        '[multicast]\ngroup.p13 = 239.255.10.17:5036\ngroup.p01 = x\ngroup.p100 = x\n[routes.017ch]\n');
    expect(r.ok, isTrue, reason: r.message);
    expect(r.warnings, 7);
    expect(r.profile.anyPhoneInUse, isFalse);
    expect(r.profile.other.inputChannels, 0);
  });

  test('the film plan keys: hub_encode_max and quality, the table (test_film_plan_keys)', () {
    // Absent: 0 (the build default) and auto, and nothing is written: every profile stays as before.
    var p = defaultProfile('Cinema');
    expect([p.hubEncodeMax, p.qualityKbps], [0, qualityAuto]);
    final plain = serializeProfile(p);
    expect(byteLength(plain), 1152);
    expect(plain.contains('hub_encode_max') || plain.contains('quality'), isFalse);

    var r = parseProfile('$mono8Head[multicast]\nHub_Encode_Max = 6\nquality = 96\n');
    expect(r.ok, isTrue, reason: r.message);
    expect(r.warnings, 0);
    expect([r.profile.hubEncodeMax, r.profile.qualityKbps], [6, 96]);
    final out = roundtrip(r.profile);
    expect(out, contains('sap = true\ndouble_send = true\nhub_encode_max = 6\nquality = 96\n'));
    final copy = r.profile.copy()
      ..hubEncodeMax = 0
      ..qualityKbps = qualityAuto;
    expect(byteLength(serializeProfile(copy)), byteLength(out) - 19 - 13); // two lines

    const good = [
      ('hub_encode_max = 0\n', 0, 0),
      ('hub_encode_max =\n', 0, 0),
      ('hub_encode_max = 8\n', 8, 0),
      ('quality = auto\n', 0, 0),
      ('quality = AUTO\n', 0, 0),
      ('quality =\n', 0, 0),
      ('quality = 64\n', 0, 64),
      ('quality = 128\n', 0, 128),
      ('hub_encode_max = 1\nquality = 64\n', 1, 64),
    ];
    for (final (line, max, kbps) in good) {
      final x = parseProfile('$mono8Head[multicast]\n$line');
      expect(x.ok, isTrue, reason: '$line ${x.message}');
      expect([x.profile.hubEncodeMax, x.profile.qualityKbps], [max, kbps], reason: line);
    }
    const encodeMsg = 'multicast.hub_encode_max: integer 0..8 (0 = the build default)';
    const qualityMsg = 'multicast.quality: auto, 64, 96 or 128 (kbit/s)';
    const bad = [
      ('hub_encode_max = 9\n', encodeMsg),
      ('hub_encode_max = -1\n', encodeMsg),
      ('hub_encode_max = all\n', encodeMsg),
      ('quality = 100\n', qualityMsg),
      ('quality = 32\n', qualityMsg),
      ('quality = 256\n', qualityMsg),
      ('quality = high\n', qualityMsg),
      ('quality = 128k\n', qualityMsg),
    ];
    for (final (line, message) in bad) {
      final x = parseProfile('$mono8Head[multicast]\n$line');
      expect([x.ok, x.line, x.message], [false, 16, message], reason: line);
    }

    // validateProfile() checks a hand-built profile, multicast on or off.
    p = defaultProfile('Cinema')..hubEncodeMax = 9;
    expect(validateProfile(p), 'multicast.hub_encode_max: 0..8');
    p
      ..hubEncodeMax = 8
      ..qualityKbps = 100;
    expect(validateProfile(p), qualityMsg);
    p.qualityKbps = 128;
    expect(validateProfile(p), '');

    // ADR-0025's table by the number of hub-encoded phone streams, and the laptop's 128.
    expect([for (var n = 0; n <= 16; n++) autoKbps(n)], [128, 128, 128, 128, 128, 96, 96, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64]);
    p.qualityKbps = qualityAuto;
    expect([mcastKbps(p, 4, false), mcastKbps(p, 6, false), mcastKbps(p, 8, false), mcastKbps(p, 8, true)], [128, 96, 64, 128]);
    p.qualityKbps = 64; // forced: every stream, the laptop's too
    expect([mcastKbps(p, 2, false), mcastKbps(p, 8, true)], [64, 64]);

    // docs/show-profile.md quotes the messages as the code writes them.
    final md = readRepo('docs/show-profile.md');
    for (final q in [encodeMsg, qualityMsg, 'show.ui_lang: a language code such as ell, el or pt-BR (up to 11 characters)',
      'phone.5.usb_channel 8: must be below input_channels (8)']) {
      expect(md, contains(q));
    }
  });

  test('ui_lang: values, lowercase language, written after input_channels (test_ui_lang)', () {
    const good = [
      ('ell', 'ell'),
      ('EL', 'el'),
      ('pt-BR', 'pt-BR'),
      ('PT-br', 'pt-br'),
      ('es-419', 'es-419'),
      ('zh_Hant', 'zh_Hant'),
      ('Ell-GR-x1', 'ell-GR-x1'),
      ('"fra"', 'fra'),
      ('', ''),
      ('sr-Latn-RS', 'sr-Latn-RS'),
    ];
    for (final (value, stored) in good) {
      final r = parseProfile('[show]\nui_lang = $value\n[broadcast.1]\nname = Hall INT\nlang = eng\n');
      expect(r.ok, isTrue, reason: '$value ${r.message}');
      expect(r.profile.uiLang, stored, reason: value);
      roundtrip(r.profile);
    }
    const msg = 'show.ui_lang: a language code such as ell, el or pt-BR (up to 11 characters)';
    for (final value in ['e', 'ellx', 'el-', 'el--gr', 'el-123456789', 'pt-BRA-ZILIAN', 'el gr', '1el', '-el', 'el-g!', 'eλ', 'ελ', 'ell_']) {
      final r = parseProfile('[show]\nui_lang = $value\n[broadcast.1]\nname = Hall INT\nlang = eng\n');
      expect([r.ok, r.line, r.message], [false, 2, msg], reason: value);
    }

    // Written after input_channels (and presentation_ms), only when set.
    final p = defaultProfile('Cinema')..uiLang = 'ell';
    var out = serializeProfile(p);
    expect(byteLength(out), 1152 + 14);
    expect(out, contains('input_channels = 4\nui_lang = ell\n\n[broadcast.1]\n'));
    p.presentationMs = 800;
    out = serializeProfile(p);
    expect(out, contains('input_channels = 4\npresentation_ms = 800\nui_lang = ell\n\n'));

    // validateProfile() checks a hand-built field.
    p.uiLang = 'e';
    expect(validateProfile(p), msg);
    p.uiLang = 'a' * 12;
    expect(validateProfile(p), msg);
    p.uiLang = 'pt-BR';
    expect(validateProfile(p), '');
  });

  test('festival_mono16.ini: sixteen versions, ui_lang, hub_encode_max 8 (test_example_profile_sixteen_versions)', () {
    final r = parseProfile(readRepo('tools/ui_sim/profiles/festival_mono16.ini'));
    expect(r.ok, isTrue, reason: r.message);
    expect(r.warnings, 0);
    final p = r.profile;
    expect([p.inputChannels, p.multicast.enabled, p.uiLang, p.hubEncodeMax, p.qualityKbps], [16, true, 'ell', 8, qualityAuto]);
    expect([for (final b in p.broadcasts) [b.enabled, b.usbChannel, b.mix]], [for (var c = 0; c < 4; c++) [true, c, false]]);
    for (final (i, ph) in p.phones.indexed) {
      expect([ph.enabled, ph.usbChannel, ph.mix], [true, 4 + i, false]);
    }
    expect([p.phones[11].name, p.phones[11].lang], ['EcoFrames PT-BR', 'por']);
    expect(checkCard(p, 16), '');
    expect(forCard(p, 8).ok, isFalse);
    expect(isMono16Layout(p), isTrue);
    roundtrip(p);
  });

  test('doc block 5: the mono16 default with phone stream 12 named, 1327 bytes, byte for byte at its end', () {
    final snippet = docExamples()[5];
    final p = defaultMono16('Cinema')..uiLang = 'ell';
    p.phones[11]
      ..enabled = true
      ..name = 'Cinema PT-BR'
      ..lang = 'por'
      ..programInfo = 'Português do Brasil';
    p.multicast.enabled = true;
    p.hubEncodeMax = 8;
    final out = serializeProfile(p);
    expect(byteLength(out), 1327); // as the doc says
    expect(out.endsWith(snippet), isTrue, reason: out);
    expect(out, contains('\ninput_channels = 16\nui_lang = ell\n\n[broadcast.1]\n'));
    roundtrip(p);
  });

  test('the largest sixteen-version profile: 4760 bytes, within the 8 KB file limit', () {
    final p = defaultMono16('Cinema')
      ..name = 'n' * 63
      ..presentationMs = presentationMaxMs
      ..txPowerDbm = -30
      ..uiLang = 'sr-Latn-RS1'
      ..hubEncodeMax = 8
      ..qualityKbps = 128;
    for (final (i, b) in p.broadcasts.indexed) {
      b
        ..name = String.fromCharCode(0x61 + i) * 32
        ..programInfo = 'p' * 63
        ..preset = '441_2_2'
        ..rtn = 15
        ..encrypted = true
        ..broadcastCode = 'c' * 16
        ..broadcastId = 0xFFFFF0 + i;
    }
    final q = setOtherCard(p, 8)!;
    for (var i = 0; i < maxBroadcasts; i++) {
      q.other.routes[i] = ProfileRoute(usbChannel: i);
    }
    for (final (i, ph) in q.phones.indexed) {
      ph
        ..enabled = i < 6 // six fit with a mix each on 16 channels; the others are written for their names
        ..name = String.fromCharCode(0x41 + i) * 32
        ..lang = 'ell'
        ..programInfo = 'q' * 63
        ..usbChannel = 4 + 2 * (i % 6)
        ..mix = true
        ..mixWith = 5 + 2 * (i % 6);
      q.multicast.phoneGroups[i] = '239.255.100.${100 + i}:${60000 + 2 * i}';
      q.other.phoneRoutes[i] = ProfileRoute(usbChannel: 10 + i % 6, mix: true, mixWith: 15);
    }
    for (var i = 0; i < 4; i++) {
      q.other.phoneRoutes[i] = ProfileRoute(usbChannel: 4 + i); // on the 8-channel card, mono on USB 5..8
    }
    q.phones[4].enabled = false;
    q.phones[5].enabled = false;
    for (var g = 0; g < 4; g++) {
      q.multicast.groups[g] = '239.255.200.${200 + g}:${60010 + 2 * g}';
    }
    q.multicast
      ..enabled = true
      ..doubleSend = false;
    expect(validateProfile(q), '');
    final out = serializeProfile(q);
    expect(byteLength(out), 4760); // as the doc says
    expect(sizeError(out), ''); // hub_storage's file limit (8 KB)
    roundtrip(q);
  });

  test('Mono 16 layout: the routes of sixteen mono versions, every text and setting kept', () {
    final p = defaultProfile('Hall', 8)..uiLang = 'ell';
    p.phones[0]
      ..name = 'Hall CLEAR' // named, off: the 4-channel card has no USB 5 for it
      ..lang = 'ell';
    final q = mono16Layout(setOtherCard(p, 4)!);
    expect(q.inputChannels, 16);
    expect(isMono16Layout(q), isTrue);
    expect([for (final b in q.broadcasts) [b.usbChannel, b.mix]], [for (var c = 0; c < 4; c++) [c, false]]);
    expect(q.phones[0].usbChannel, 4);
    expect([q.uiLang, q.broadcasts[1].name, q.other.inputChannels], ['ell', 'Hall EL', 4]); // [routes.4ch] stays
    expect(validateProfile(q), '');
    expect(mono16Layout(setOtherCard(defaultMono8('Hall'), 16)!).other.inputChannels, 0); // [routes.16ch] goes
    expect(p.inputChannels, 8); // not changed
  });

  test('show mode: ui_lang counts with the names; the plan rule takes phone streams on/off and the plan keys', () {
    final live = defaultMono16('Cinema');
    live.phones[0]
      ..enabled = true
      ..name = 'Cinema FR'
      ..lang = 'fra';
    live.multicast.enabled = true;

    // ui_lang and texts: names only.
    var next = live.copy()..uiLang = 'por';
    next.phones[0].name = 'Cinema PT-BR';
    expect(namesOnlyChanges(live, next), isEmpty);
    expect(planOnlyChanges(live, next), isEmpty);

    // A phone-only stream switched on (with its route) and another off, K and quality: the plan's.
    next = live.copy();
    next.phones[0].enabled = false;
    next.phones[11]
      ..enabled = true
      ..name = 'Cinema DE'
      ..lang = 'deu'
      ..usbChannel = 6;
    next
      ..hubEncodeMax = 8
      ..qualityKbps = 96;
    expect(namesOnlyChanges(live, next), [
      "the phone streams' quality or the streams Inclusia encodes",
      'phone-only stream 1 switched off',
      'phone-only stream 12 switched on',
    ]);
    expect(planOnlyChanges(live, next), isEmpty);

    // Still refused by the plan rule: a route or a group of a stream that stays on, a broadcast off, T.
    next = live.copy();
    next.phones[0].usbChannel = 9;
    expect(planOnlyChanges(live, next), ["phone-only stream 1's USB channel"]);
    next = live.copy();
    next.multicast.phoneGroups[0] = '239.255.20.1:6000';
    expect(planOnlyChanges(live, next), ["phone-only stream 1's multicast group"]);
    next = live.copy()..presentationMs = 800;
    next.broadcasts[3].enabled = false;
    expect(planOnlyChanges(live, next), ['the presentation time', 'broadcast 4 switched off']);
  });

  test('the status profile: the plan keys, ui_lang and twelve phone streams come with it', () {
    final p = defaultMono16('Cinema')
      ..uiLang = 'pt-BR'
      ..hubEncodeMax = 6
      ..qualityKbps = 96;
    p.phones[10]
      ..enabled = true
      ..name = 'Cinema V15'
      ..lang = 'ell';
    p.multicast
      ..enabled = true
      ..phoneGroups[10] = '239.255.20.15:6000';
    final status = jsonDecode(jsonEncode(p.toJson()..remove('other'))) as Map<String, Object?>;
    expect((status['multicast']! as Map)['quality'], '96');
    final back = profileFromStatus(status);
    expect(j(back), j(p));
    expect(serializeProfile(back), serializeProfile(p));

    // HubStatus's line: null when the hub does not report them.
    final h = HubStatus.fromJson({'profile': status}, {'features': {'show_plan': true}});
    expect([h.profile.uiLang, h.profile.hubEncodeMax, h.profile.qualityKbps, h.features.showPlan], ['pt-BR', 6, 96, true]);
    final old = HubStatus.fromJson({'profile': {'name': 'x'}}, {'features': <String, Object?>{}});
    expect([old.profile.uiLang, old.profile.hubEncodeMax, old.profile.qualityKbps, old.features.showPlan], [null, null, null, false]);
    expect(qualityFromName('auto'), qualityAuto);
    expect(qualityFromName('100'), isNull);
  });
}
