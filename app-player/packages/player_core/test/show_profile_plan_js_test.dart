// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// a request of 2026-10-07 (op-app/plan-packs 20eba08, app-operator/test/plan.test.js): the
// profile cases of profile.js's film audio plan ported case for case: sixteen versions, phone streams
// 5..12 on both cards, [multicast] hub_encode_max / quality, [show] ui_lang, the largest profile, moving
// between the 4-, 8- and 16-channel cards, the show-mode plan rule and phoneSwitches(). (The view and
// api_sim cases are op-app's own screens; the player's are in laptop_health_test and kit_plan_api_sim_test.)
import 'dart:convert';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

const _mono8Head = '[show]\ninput_channels = 8\n'
    '[broadcast.1]\nname = Hall INT\nlang = eng\n[broadcast.2]\nname = Hall EL\nlang = ell\n'
    '[broadcast.3]\nname = Hall AD\nlang = ell\n[broadcast.4]\nname = Hall KIDS\nlang = ell\n';
final _mono16Head = _mono8Head.replaceFirst('input_channels = 8', 'input_channels = 16');

int _bytes(String s) => utf8.encode(s).length;
String _j(ShowProfile p) => jsonEncode(p.toJson());

void main() {
  test('the 16-channel default: the 4-channel default with input_channels 16, twelve blank phone streams on USB 5..16', () {
    final p = defaultMono16('Cinema');
    expect(validateProfile(p), '');
    expect(p.inputChannels, 16);
    expect([for (final b in p.broadcasts) [b.enabled, b.usbChannel, b.mix]], [for (var c = 0; c < 4; c++) [true, c, false]]);
    expect([for (final ph in p.phones) [ph.enabled, ph.usbChannel]], [for (var i = 0; i < 12; i++) [false, 4 + i]]);
    expect(p.multicast.phoneGroups[11], '239.255.10.16:5034');
    expect(_bytes(serializeProfile(p)), 1153);
    expect(_j(defaultProfile('Cinema', 16)), _j(p));
    expect(forCard(p, 8).message, 'profile for the 16-channel USB card; this Inclusia has the 8-channel card');
    for (var i = 0; i < 12; i++) {
      p.phones[i]
        ..enabled = true
        ..name = 'Cinema V${'${i + 5}'.padLeft(2, '0')}'
        ..lang = 'ell';
    }
    p.multicast.enabled = true;
    expect(validateProfile(p), '');
    final out = serializeProfile(p);
    expect(_j(parseProfile(out).profile), _j(p));
    expect(out, contains('usb_channel = 12\n\n[phone.10]\nenabled = true\nname = Cinema V14\n'));
    expect(out, contains('[phone.12]\nenabled = true\nname = Cinema V16\nlang = ell\nprogram_info =\nusb_channel = 15\n\n[multicast]\n'));
    expect(out, contains('group.p9 = 239.255.10.13:5028\ngroup.p10 = 239.255.10.14:5030\n'));
    expect(out, contains('group.p12 = 239.255.10.16:5034\nsap = true\n'));
    p.phones[11].name = 'Cinema V05';
    expect(validateProfile(p), 'phone.1 and phone.12 have the same name');
    p.phones[11].name = 'Cinema V16';
    p.phones[10].usbChannel = 15;
    expect(validateProfile(p), 'phone.11 and phone.12 both use USB channel 15');
    p.phones[10].usbChannel = 14;
    p.multicast.phoneGroups[11] = p.multicast.phoneGroups[10];
    expect(validateProfile(p), 'multicast.group.p11 and group.p12 are identical');
    final m8 = defaultMono8('Cinema');
    m8.phones[4]
      ..enabled = true
      ..name = 'Cinema V09'
      ..lang = 'ell';
    expect(validateProfile(m8), 'phone.5.usb_channel 8: must be below input_channels (8)');
  });

  test('phone streams 5..12 parse, route on the other card and write back as show_profile.c', () {
    final t = '$_mono16Head'
        '[phone.10]\nname = Hall TEN\nlang = deu\nusb_channel = 13\nmix_with = 12\n'
        '[PHONE.12]\nname = Hall TWELVE\nlang = ita\n'
        '[multicast]\nenabled = true\nGroup.P10 = 239.255.20.10:6010\n'
        '[routes.8ch]\nusb_channel.1 = 0\nusb_channel.2 = 1\nusb_channel.3 = 2\nusb_channel.4 = 3\n'
        'usb_channel.p10 = 7\nUSB_CHANNEL.P12 = 6\nmix_with.p12 = 5\n';
    final r = parseProfile(t);
    expect(r.ok, isTrue, reason: r.message);
    expect(r.warnings, 0);
    final p10 = r.profile.phones[9], p12 = r.profile.phones[11];
    expect([p10.enabled, p10.lang, p10.usbChannel, p10.mix, p10.mixWith], [true, 'deu', 13, true, 12]);
    expect(r.profile.multicast.phoneGroups[9], '239.255.20.10:6010');
    expect([p12.enabled, p12.usbChannel], [true, 15]);
    expect(r.profile.other.phoneRoutes[11].toJson(), {'usb_channel': 6, 'mix': true, 'mix_with': 5});
    final out = serializeProfile(r.profile);
    expect(out, contains('broadcast_id = 0\n\n[phone.10]\n'));
    expect(out, contains('usb_channel = 13\nmix_with = 12\n\n[phone.12]\n'));
    expect(out, contains('[routes.8ch]\nusb_channel.1 = 0\nusb_channel.2 = 1\nusb_channel.3 = 2\nusb_channel.4 = 3\nusb_channel.p10 = 7\n'
        'usb_channel.p12 = 6\nmix_with.p12 = 5\n\n[multicast]\n'));
    expect(_j(parseProfile(out).profile), _j(r.profile));
    final on8 = forCard(r.profile, 8).profile!;
    expect([on8.inputChannels, on8.phones[9].usbChannel, on8.phones[11].usbChannel], [8, 7, 6]);
    expect(validateProfile(on8), '');
    expect(_j(forCard(on8, 16).profile!), _j(r.profile));
    final r16 = parseProfile('$_mono8Head[phone.1]\nname = Hall CLEAR\nlang = ell\n[phone.9]\nenabled = false\nname = Hall NINE\nusb_channel = 5\n[routes.16ch]\n');
    expect(r16.ok, isTrue, reason: r16.message);
    expect([r16.profile.other.inputChannels, r16.profile.other.routes[0].mix, r16.profile.other.phoneRoutes[8].usbChannel], [16, false, 12]);
    expect(serializeProfile(r16.profile),
        contains('[routes.16ch]\nusb_channel.1 = 0\nusb_channel.2 = 1\nusb_channel.3 = 2\nusb_channel.4 = 3\nusb_channel.p1 = 4\nusb_channel.p9 = 12\n'));
    expect(forCard(r16.profile, 16).profile!.inputChannels, 16);
    for (final (tt, line, message) in [
      ('$_mono16Head[phone.11]\nusb_channel = 16\n', 16, 'phone.11.usb_channel: integer 0..15'),
      ('$_mono16Head[phone.12]\nlang = italian\n', 16, 'phone.12.lang: 3-letter ISO 639-3 code (or 639-2/B gre, 639-1 el)'),
      ('$_mono16Head[multicast]\ngroup.p12 = 10.0.0.1:5004\n', 16, 'multicast.group.p12: expected a multicast address a.b.c.d:port (224.0.0.0/4)'),
      ('$_mono16Head[phone.10]\nname = Hall TEN\nlang = deu\nusb_channel = 2\n', 0, 'broadcast.3 and phone.10 both use USB channel 2'),
      ('$_mono16Head[routes.8ch]\nusb_channel.p11 = x\n', 16, 'routes.8ch.usb_channel.p11: integer 0..15'),
      ('$_mono8Head[routes.16ch]\nmix_with.p9 = 16\n', 16, 'routes.16ch.mix_with.p9: empty (mono) or an integer 0..15'),
    ]) {
      final x = parseProfile(tt);
      expect([x.ok, x.line, x.message], [false, line, message], reason: tt);
    }
  });

  test('[multicast] hub_encode_max and quality: parse, messages, written only when not the default', () {
    final p = defaultProfile('Cinema');
    expect([p.hubEncodeMax, p.qualityKbps], [0, qualityAuto]);
    expect(serializeProfile(p), isNot(matches(RegExp('hub_encode_max|quality'))));
    var r = parseProfile('$_mono8Head[multicast]\nHub_Encode_Max = 6\nquality = 96\n');
    expect(r.ok, isTrue, reason: r.message);
    expect(r.warnings, 0);
    expect([r.profile.hubEncodeMax, r.profile.qualityKbps], [6, 96]);
    final out = serializeProfile(r.profile);
    expect(out, endsWith('sap = true\ndouble_send = true\nhub_encode_max = 6\nquality = 96\n'));
    expect(_j(parseProfile(out).profile), _j(r.profile));
    final plain = r.profile.copy()
      ..hubEncodeMax = 0
      ..qualityKbps = qualityAuto;
    expect(_bytes(serializeProfile(plain)), _bytes(out) - 19 - 13);
    for (final (line, max, q) in [
      ('hub_encode_max = 0', 0, 'auto'),
      ('hub_encode_max =', 0, 'auto'),
      ('hub_encode_max = 8', 8, 'auto'),
      ('quality = auto', 0, 'auto'),
      ('quality = AUTO', 0, 'auto'),
      ('quality =', 0, 'auto'),
      ('quality = 64', 0, '64'),
      ('quality = 128', 0, '128'),
      ('hub_encode_max = 1\nquality = 64', 1, '64'),
    ]) {
      r = parseProfile('$_mono8Head[multicast]\n$line\n');
      expect(r.ok, isTrue, reason: line);
      expect([r.profile.hubEncodeMax, qualityText(r.profile.qualityKbps)], [max, q], reason: line);
    }
    for (final (line, message) in [
      ('hub_encode_max = 9', 'multicast.hub_encode_max: integer 0..8 (0 = the build default)'),
      ('hub_encode_max = -1', 'multicast.hub_encode_max: integer 0..8 (0 = the build default)'),
      ('hub_encode_max = all', 'multicast.hub_encode_max: integer 0..8 (0 = the build default)'),
      ('quality = 100', 'multicast.quality: auto, 64, 96 or 128 (kbit/s)'),
      ('quality = 32', 'multicast.quality: auto, 64, 96 or 128 (kbit/s)'),
      ('quality = 256', 'multicast.quality: auto, 64, 96 or 128 (kbit/s)'),
      ('quality = high', 'multicast.quality: auto, 64, 96 or 128 (kbit/s)'),
      ('quality = 128k', 'multicast.quality: auto, 64, 96 or 128 (kbit/s)'),
    ]) {
      r = parseProfile('$_mono8Head[multicast]\n$line\n');
      expect([r.ok, r.line, r.message], [false, 16, message], reason: line);
    }
    final q = defaultProfile('Cinema')..hubEncodeMax = 9;
    expect(validateProfile(q), 'multicast.hub_encode_max: 0..8');
    q
      ..hubEncodeMax = 8
      ..qualityKbps = 100;
    expect(validateProfile(q), 'multicast.quality: auto, 64, 96 or 128 (kbit/s)');
    q.qualityKbps = 128;
    expect(validateProfile(q), '');
    expect([for (var n = 0; n <= 16; n++) autoKbps(n)], [128, 128, 128, 128, 128, 96, 96, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64]);
    q.qualityKbps = qualityAuto;
    expect([mcastKbps(q, 4, false), mcastKbps(q, 6, false), mcastKbps(q, 8, false), mcastKbps(q, 8, true)], [128, 96, 64, 128]);
    q.qualityKbps = 64;
    expect([mcastKbps(q, 2, false), mcastKbps(q, 8, true)], [64, 64]);
    final st = jsonDecode(jsonEncode(defaultMono8('Cinema').toJson())) as Map<String, Object?>;
    (st['multicast']! as Map)
      ..['hub_encode_max'] = 6
      ..['quality'] = '96';
    st['ui_lang'] = 'ell';
    final fs = profileFromStatus(st);
    expect([fs.hubEncodeMax, qualityText(fs.qualityKbps), fs.uiLang], [6, '96', 'ell']);
    (st['multicast']! as Map)['quality'] = 128; // a number is taken as the INI text
    expect(profileFromStatus(st).qualityKbps, 128);
    (st['multicast']! as Map).remove('quality');
    expect(profileFromStatus(st).qualityKbps, qualityAuto); // a hub without the key
  });

  test('[show] ui_lang: the codes show_profile.c takes, stored with the language in lower case', () {
    String head(String v) => '[show]\nui_lang = $v\n[broadcast.1]\nname = Hall INT\nlang = eng\n';
    for (final (v, stored) in [
      ('ell', 'ell'), ('EL', 'el'), ('pt-BR', 'pt-BR'), ('PT-br', 'pt-br'), ('es-419', 'es-419'), ('zh_Hant', 'zh_Hant'), //
      ('Ell-GR-x1', 'ell-GR-x1'), ('"fra"', 'fra'), ('', ''), ('sr-Latn-RS', 'sr-Latn-RS'),
    ]) {
      final r = parseProfile(head(v));
      expect(r.ok, isTrue, reason: v);
      expect(r.profile.uiLang, stored, reason: v);
      expect(_j(parseProfile(serializeProfile(r.profile)).profile), _j(r.profile), reason: v);
    }
    const msg = 'show.ui_lang: a language code such as ell, el or pt-BR (up to 11 characters)';
    for (final v in ['e', 'ellx', 'el-', 'el--gr', 'el-123456789', 'pt-BRA-ZILIAN', 'el gr', '1el', '-el', 'el-g!', 'eλ', 'ελ', 'ell_']) {
      final r = parseProfile(head(v));
      expect([r.ok, r.line, r.message], [false, 2, msg], reason: v);
    }
    final p = defaultProfile('Cinema')..uiLang = 'ell';
    final out = serializeProfile(p);
    expect(_bytes(out), 1152 + 14);
    expect(out, contains('input_channels = 4\nui_lang = ell\n\n[broadcast.1]\n'));
    p.presentationMs = 800;
    expect(serializeProfile(p), contains('input_channels = 4\npresentation_ms = 800\nui_lang = ell\n\n'));
    p.uiLang = 'e';
    expect(validateProfile(p), msg);
    p.uiLang = 'a' * 12;
    expect(validateProfile(p), msg);
    p.uiLang = 'pt-BR';
    expect(validateProfile(p), '');
  });

  test('the largest sixteen-version profile is 4760 bytes, as the doc says', () {
    final p = defaultMono16('Cinema')
      ..name = 'n' * 63
      ..presentationMs = 2000
      ..txPowerDbm = -30
      ..uiLang = 'sr-Latn-RS1'
      ..hubEncodeMax = 8
      ..qualityKbps = 128;
    for (var i = 0; i < 4; i++) {
      p.broadcasts[i]
        ..name = String.fromCharCode(97 + i) * 32
        ..programInfo = 'p' * 63
        ..preset = '441_2_2'
        ..rtn = 15
        ..encrypted = true
        ..broadcastCode = 'c' * 16
        ..broadcastId = 0xfffff0 + i;
    }
    final q = setOtherCard(p, 8)!;
    q.other.routes = [for (var i = 0; i < 4; i++) ProfileRoute(usbChannel: i)];
    for (var i = 0; i < 12; i++) {
      q.phones[i]
        ..enabled = i < 6
        ..name = String.fromCharCode(65 + i) * 32
        ..lang = 'ell'
        ..programInfo = 'q' * 63
        ..usbChannel = 4 + 2 * (i % 6)
        ..mix = true
        ..mixWith = 5 + 2 * (i % 6);
      q.multicast.phoneGroups[i] = '239.255.100.${100 + i}:${60000 + 2 * i}';
      q.other.phoneRoutes[i] = i < 4 ? ProfileRoute(usbChannel: 4 + i) : ProfileRoute(usbChannel: 10 + (i % 6), mix: true, mixWith: 15);
    }
    q.phones[4].enabled = false;
    q.phones[5].enabled = false;
    q.multicast.groups = [for (var g = 0; g < 4; g++) '239.255.200.${200 + g}:${60010 + 2 * g}'];
    q.multicast.enabled = true;
    q.multicast.doubleSend = false;
    expect(validateProfile(q), '');
    final out = serializeProfile(q);
    expect(_bytes(out), 4760);
    expect(_j(parseProfile(out).profile), _j(q));
  });

  test('moving between the 4-, 8- and 16-channel cards', () {
    final p = defaultProfile('Hall', 4);
    final p16 = moveToCard(p, 16).profile!;
    expect(p16.inputChannels, 16);
    expect([for (final b in p16.broadcasts) [b.usbChannel, b.mix]], [[0, false], [1, false], [2, false], [3, false]]);
    expect(_j(moveToCard(p16, 4).profile!), _j(p));
    final m = defaultMono16('Hall');
    m.phones[5]
      ..enabled = true
      ..name = 'Hall TEN'
      ..lang = 'deu'; // USB 10
    expect(moveToCard(m, 4).message, 'on the 4-channel card: phone.6.usb_channel 9: must be below input_channels (4)');
    final p8 = moveToCard(p16, 8).profile!;
    expect([for (final b in p8.broadcasts) [b.usbChannel, b.mix, b.mixWith]], [[0, true, 1], [2, true, 3], [4, true, 5], [6, true, 7]]);
    expect(_j(moveToCard(p8, 16).profile!), _j(p16));
    // A mix of two channels cannot become a pair: the message names the card it came from.
    final mix16 = defaultMono16('Hall');
    mix16.broadcasts[0]
      ..mix = true
      ..mixWith = 5;
    expect(moveToCard(mix16, 8).message, 'broadcast.1 mixes USB 1+6 of the 16-channel card: make it one channel first');
  });

  test('show mode: the plan rule takes phone-only streams on and off and the plan keys (hint, as hub_api_profile_plan_only())', () {
    final live = defaultMono8('Cinema');
    for (final (i, name) in ['Cinema CLEAR', 'Cinema EASY', 'Cinema FR', 'Cinema COMM'].indexed) {
      live.phones[i]
        ..enabled = true
        ..name = name
        ..lang = 'ell';
    }
    live.multicast.enabled = true;
    final next = live.copy();
    next.phones[3].enabled = false; // this film has no COMM
    next
      ..qualityKbps = 96
      ..hubEncodeMax = 6
      ..uiLang = 'ell'; // counts with the names
    next.broadcasts[0].name = 'Cinema ORIG';
    expect(planOnlyChanges(live, next), isEmpty);
    expect(namesOnlyChanges(live, next), ["the phone streams' quality or the streams Inclusia encodes", 'phone-only stream 4 switched off']);
    final sw = phoneSwitches(live, next);
    expect([sw.on, sw.off], [<int>[], [4]]);
    next.phones[3]
      ..enabled = true
      ..usbChannel = 4
      ..mix = false;
    next.phones[0].enabled = false;
    expect(planOnlyChanges(live, next), ["phone-only stream 4's USB channel"]);
    next.phones[3].usbChannel = 7;
    next.phones[1].usbChannel = 0;
    next.multicast.phoneGroups[2] = '239.255.20.3:6000';
    expect(planOnlyChanges(live, next), ["phone-only stream 2's USB channel", "phone-only stream 3's multicast group"]);
    final b = live.copy();
    b.broadcasts[3].enabled = false;
    expect(planOnlyChanges(live, b), ['broadcast 4 switched off']);
  });
}
