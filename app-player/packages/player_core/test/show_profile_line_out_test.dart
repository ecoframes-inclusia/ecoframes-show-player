// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// 0.53.0 (P20): the hall's line out ([line_out], contract/profile-line-out), ported case for case from
// common/components/show_profile/test/test_show_profile.c (test_line_out_*, test_example_profile_hall_pair,
// test_doc_line_out_snippet; 2026-11-04), as op-app's test/line_out.test.js does for profile.js.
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

Map<String, Object?> j(ShowProfile p) => p.toJson();

String roundtrip(ShowProfile p) {
  final text = serializeProfile(p);
  final r = parseProfile(text);
  expect(r.ok, isTrue, reason: r.message);
  expect(j(r.profile), j(p));
  return text;
}

void expectRefused(List<(String, int, String)> cases) {
  for (final (text, line, message) in cases) {
    final r = parseProfile(text);
    expect([r.ok, r.line, r.message], [false, line, message], reason: text);
  }
}

// LINE_BASE
const lineBase = '[show]\ninput_channels = 8\n[broadcast.1]\nname = Hall INT\nlang = eng\nusb_channel = 2\n';
ProfileParse parseLine(String section) => parseProfile('$lineBase$section');

void expectLineDefault(LineOut lo) {
  expect([lo.source, lo.stream, lo.usbChannel, lo.usbChannelR, lo.mono, lo.levelDb, lo.otherUsbChannel, lo.otherUsbChannelR],
      [lineSrcStream, 1, lineNone, lineNone, false, null, lineSame, lineSame]);
  expect(lo.isDefault, isTrue);
}

void main() {
  test('no section means stream 1 at the build\'s level, and nothing is written', () {
    for (final f in [
      'festival_8ch',
      'festival_el',
      'festival_mono16',
      'festival_mono8',
      'festival_usbauto',
      'kit_one_s31',
      'kit_one_s31_16',
      'festival_stereo',
      'festival_roles',
    ]) {
      final r = parseProfile(readRepo('tools/ui_sim/profiles/$f.ini'));
      expect(r.ok, isTrue, reason: '$f: ${r.message}');
      expectLineDefault(r.profile.lineOut);
      expect(serializeProfile(r.profile), isNot(contains('line_out')), reason: f);
      expect(r.profile.toJson().containsKey('line_out'), isFalse, reason: f);
    }
    expectLineDefault(blankProfile().lineOut);
    expectLineDefault(defaultProfile('Cinema', 8).lineOut);
    expectLineDefault(defaultMono16().lineOut);
    expectLineDefault(setOtherCard(defaultProfile('Cinema', 16), 8)!.lineOut);
    expect(LineOut(stream: 0).isDefault, isTrue); // zero-filled in C: stream 1

    // An empty section is the default too, and is not written back.
    var r = parseLine('[line_out]\n');
    expect(r.ok, isTrue, reason: r.message);
    expectLineDefault(r.profile.lineOut);
    r = parseLine('[LINE_OUT]\nsource =\nstream =\nusb_channel =\nusb_channel_r =\nmono = no\nlevel_db =\n');
    expect(r.ok, isTrue, reason: r.message);
    expect(r.warnings, 0);
    expectLineDefault(r.profile.lineOut);
    expect(serializeProfile(r.profile), isNot(contains('line_out')));

    // show_line_src_name()'s words, in audio_hub_line_src_t's order
    expect(lineSources, ['stream', 'usb', 'off']);
    expect([lineNone, lineSame], [-1, -2]);
  });

  test('parse and round trip: our layout, a pair either way round, mono, one channel, a stream, off', () {
    // Our layout: USB 1+2 to the hall, a channel no version reads.
    var r = parseLine('[line_out]\nsource = USB\nusb_channel = 0\nusb_channel_r = 1\nlevel_db = -6\n');
    expect(r.ok, isTrue, reason: r.message);
    expect(r.warnings, 0);
    final lo = r.profile.lineOut;
    expect([lo.source, lo.usbChannel, lo.usbChannelR, lo.mono, lo.levelDb, lo.isDefault], [lineSrcUsb, 0, 1, false, -6, false]);
    final text = serializeProfile(r.profile);
    expect(text.substring(text.indexOf('\n[line_out]\n')), '\n[line_out]\nsource = usb\nusb_channel = 0\nusb_channel_r = 1\nlevel_db = -6\n');
    roundtrip(r.profile);
    // status.profile.line_out's shape (control-api.md "The hall's own pair")
    expect(r.profile.toJson()['line_out'], {'source': 'usb', 'stream': 1, 'usb_channel': 0, 'usb_channel_r': 1, 'mono': false, 'level_db': -6});

    for (final good in [
      '[line_out]\nsource = usb\nusb_channel = 3\nusb_channel_r = 2\n',
      '[line_out]\nsource = usb\nusb_channel = 0\nusb_channel_r = 1\nmono = 1\nlevel_db = 0\n',
      '[line_out]\nsource = usb\nusb_channel = 7\n',
      '[line_out]\nsource = usb\nusb_channel = 7\nmono = yes\n', // accepted, nothing to mix
      '[line_out]\nsource = stream\nstream = 16\nlevel_db = -60\n',
      '[line_out]\nsource = Off\n',
      '[line_out]\nstream = 3\nusb_channel = 15\nusb_channel_r = 15\n', // stream: the channels kept, not checked
    ]) {
      r = parseLine(good);
      expect(r.ok, isTrue, reason: '$good: ${r.message}');
      expect(r.warnings, 0, reason: good);
      roundtrip(r.profile);
    }
    r = parseLine('[line_out]\nsource = usb\nusb_channel = 0\nusb_channel_r = 1\nmono = true\n');
    expect(r.profile.lineOut.mono, isTrue);
    r = parseLine('[line_out]\nsource = off\n');
    expect(r.profile.lineOut.source, lineSrcOff);
    expect(serializeProfile(r.profile), contains('\n[line_out]\nsource = off\n'));

    // An unknown key is a warning, as everywhere.
    r = parseLine('[line_out]\nsource = usb\nusb_channel = 0\nvolume = 3\n');
    expect(r.ok, isTrue, reason: r.message);
    expect(r.warnings, 1);

    // A hand-built profile, as the hall row makes it.
    final p = defaultMono8();
    p.lineOut
      ..source = lineSrcUsb
      ..usbChannel = 6
      ..usbChannelR = 7;
    expect(validateProfile(p), '');
    roundtrip(p);

    // The longest section (two-digit channels, the mono mix, -60 dB) and both [routes.8ch] keys: 85 + 52 bytes.
    final q = defaultMono16();
    q.lineOut = LineOut(source: lineSrcUsb, usbChannel: 15, usbChannelR: 14, mono: true, levelDb: -60);
    final withRoutes = setOtherCard(q, 8)!;
    withRoutes.lineOut
      ..otherUsbChannel = 7
      ..otherUsbChannelR = 6;
    expect(validateProfile(withRoutes), '');
    final t = roundtrip(withRoutes);
    expect(utf8.encode(t.substring(t.indexOf('\n[line_out]\n'))).length, 85);
    expect(t, contains('mix_with.4 = 7\nline_out.usb_channel = 7\nline_out.usb_channel_r = 6\n\n[multicast]'));
  });

  test('errors: the key\'s line, line 0 across keys, and a hand-built profile', () {
    expectRefused([
      ('[line_out]\nsource = dac\n', 2, 'line_out.source: stream, usb or off'),
      ('[line_out]\nsource = usb 1\n', 2, 'line_out.source: stream, usb or off'),
      ('[line_out]\nstream = 0\n', 2, 'line_out.stream: 1..16'),
      ('[line_out]\nstream = 17\n', 2, 'line_out.stream: 1..16'),
      ('[line_out]\nusb_channel = 16\n', 2, 'line_out.usb_channel: empty or an integer 0..15'),
      ('[line_out]\nusb_channel = -1\n', 2, 'line_out.usb_channel: empty or an integer 0..15'),
      ('[line_out]\nusb_channel_r = x\n', 2, 'line_out.usb_channel_r: empty, or another channel than usb_channel'),
      ('[line_out]\nmono = stereo\n', 2, 'line_out.mono: true or false'),
      ('[line_out]\nlevel_db = 1\n', 2, 'line_out.level_db: -60..0'),
      ('[line_out]\nlevel_db = -61\n', 2, 'line_out.level_db: -60..0'),
      ('[line_out]\nlevel_db = -6.5\n', 2, 'line_out.level_db: -60..0'),
      ('[show]\ninput_channels = 8\n[broadcast.1]\nname = Hall INT\nlang = eng\n[line_out]\nsource = usb\n', 0,
          'line_out: source usb needs usb_channel'),
      ('[show]\ninput_channels = 8\n[broadcast.1]\nname = Hall INT\nlang = eng\n[line_out]\nsource = usb\nusb_channel_r = 1\n', 0,
          'line_out: source usb needs usb_channel'),
      ('[show]\ninput_channels = 8\n[broadcast.1]\nname = Hall INT\nlang = eng\n[line_out]\nsource = usb\nusb_channel = 8\n', 0,
          'line_out.usb_channel: USB 1..8 on this 8-channel profile'),
      ('[broadcast.1]\nname = Hall INT\nlang = eng\n[line_out]\nsource = usb\nusb_channel = 0\nusb_channel_r = 4\n', 0,
          'line_out.usb_channel_r: USB 1..4 on this 4-channel profile'),
      ('[show]\ninput_channels = 8\n[broadcast.1]\nname = Hall INT\nlang = eng\n[line_out]\nsource = usb\nusb_channel = 1\nusb_channel_r = 1\n', 0,
          'line_out.usb_channel_r: empty, or another channel than usb_channel'),
    ]);

    // validateProfile() checks every field.
    final p = defaultProfile('Cinema');
    expect(validateProfile(p), '');
    p.lineOut.source = 'dac';
    expect(validateProfile(p), 'line_out.source: stream, usb or off');
    p.lineOut
      ..source = lineSrcStream
      ..stream = 0; // zero-filled in C: stream 1
    expect(validateProfile(p), '');
    p.lineOut.stream = 17;
    expect(validateProfile(p), 'line_out.stream: 1..16');
    p.lineOut
      ..stream = 1
      ..levelDb = 1;
    expect(validateProfile(p), 'line_out.level_db: -60..0');
    p.lineOut
      ..levelDb = null
      ..usbChannelR = 16; // not used with a stream
    expect(validateProfile(p), '');
    p.lineOut
      ..source = lineSrcUsb
      ..usbChannel = 0;
    expect(validateProfile(p), 'line_out.usb_channel: empty or an integer 0..15');
    p.lineOut.usbChannelR = lineSame; // only the other card's values may be "the same"
    expect(validateProfile(p), 'line_out.usb_channel: empty or an integer 0..15');
    p.lineOut.usbChannelR = lineNone;
    expect(validateProfile(p), '');

    // docs/show-profile.md quotes these messages as the code writes them.
    final md = readRepo('docs/show-profile.md');
    for (final m in [
      'line_out.source: stream, usb or off',
      'line_out.stream: 1..16',
      'line_out.usb_channel: empty or an integer 0..15',
      'line_out.mono: true or false',
      'line_out.level_db: -60..0',
      'line_out: source usb needs usb_channel',
      'line_out.usb_channel: USB 1..8 on this 8-channel profile',
      'line_out.usb_channel_r: empty, or another channel than usb_channel',
      'routes.4ch: line_out.usb_channel: USB 1..4 on this 4-channel profile',
    ]) {
      expect(md, contains(m));
    }
  });

  test('[routes.<n>ch] line_out.usb_channel(_r): the line out\'s channels on the other card', () {
    const both = '[show]\ninput_channels = 8\n[broadcast.1]\nname = Hall INT\nlang = eng\nusb_channel = 2\n'
        '[line_out]\nsource = usb\nusb_channel = 0\nusb_channel_r = 1\n'
        '[routes.4ch]\nusb_channel.1 = 2\n';

    // No line_out keys there: [line_out]'s USB 1+2 on the 4-channel card too.
    var r = parseProfile(both);
    expect(r.ok, isTrue, reason: r.message);
    expect([r.profile.lineOut.otherUsbChannel, r.profile.lineOut.otherUsbChannelR], [lineSame, lineSame]);
    expect(serializeProfile(r.profile), isNot(contains('line_out.usb_channel')));
    var c = forCard(r.profile, 4).profile!;
    expect([c.lineOut.usbChannel, c.lineOut.usbChannelR], [0, 1]);
    expect(validateProfile(c), '');

    // Its own pair on the 4-channel card: swapped in, and back.
    r = parseProfile('${both}line_out.usb_channel = 3\nline_out.usb_channel_r = 0\n');
    expect(r.ok, isTrue, reason: r.message);
    expect(r.warnings, 0);
    expect([r.profile.lineOut.otherUsbChannel, r.profile.lineOut.otherUsbChannelR], [3, 0]);
    expect(roundtrip(r.profile), contains('\nline_out.usb_channel = 3\nline_out.usb_channel_r = 0\n'));
    c = forCard(r.profile, 4).profile!;
    expect([c.lineOut.usbChannel, c.lineOut.usbChannelR, c.lineOut.otherUsbChannel, c.lineOut.otherUsbChannelR], [3, 0, 0, 1]);
    expect(validateProfile(c), '');
    roundtrip(c);
    final back = forCard(c, 8).profile!;
    expect([back.lineOut.usbChannel, back.lineOut.usbChannelR, back.lineOut.otherUsbChannel], [0, 1, 3]);
    expect(r.profile.lineOut.usbChannel, 0); // forCard() leaves its profile as it is

    // line_out.usb_channel alone: one channel on both sides there, whatever the order.
    r = parseProfile('${both}line_out.usb_channel = 3\n');
    expect(r.ok, isTrue, reason: r.message);
    expect([r.profile.lineOut.otherUsbChannel, r.profile.lineOut.otherUsbChannelR], [3, lineNone]);
    roundtrip(r.profile);
    // line_out.usb_channel_r alone: the left channel stays [line_out]'s.
    r = parseProfile('${both}line_out.usb_channel_r = 3\n');
    expect(r.ok, isTrue, reason: r.message);
    expect([r.profile.lineOut.otherUsbChannel, r.profile.lineOut.otherUsbChannelR], [lineSame, 3]);
    c = forCard(r.profile, 4).profile!;
    expect([c.lineOut.usbChannel, c.lineOut.usbChannelR], [0, 3]);

    // Checked against that card as the routes are.
    const head = '[show]\ninput_channels = 8\n[broadcast.1]\nname = Hall INT\nlang = eng\n[line_out]\nsource = usb\n';
    expectRefused([
      ('${head}usb_channel = 6\nusb_channel_r = 7\n[routes.4ch]\n', 0, 'routes.4ch: line_out.usb_channel: USB 1..4 on this 4-channel profile'),
      ('${head}usb_channel = 0\nusb_channel_r = 1\n[routes.4ch]\nline_out.usb_channel_r = 5\n', 0,
          'routes.4ch: line_out.usb_channel_r: USB 1..4 on this 4-channel profile'),
      ('${head}usb_channel = 0\nusb_channel_r = 1\n[routes.4ch]\nline_out.usb_channel = 1\nline_out.usb_channel_r = 1\n', 0,
          'routes.4ch: line_out.usb_channel_r: empty, or another channel than usb_channel'),
      ('${head}usb_channel = 0\n[routes.4ch]\nline_out.usb_channel =\n', 0, 'routes.4ch: line_out: source usb needs usb_channel'),
      ('[show]\ninput_channels = 8\n[routes.4ch]\nline_out.usb_channel_r = 16\n', 4, 'routes.4ch.line_out.usb_channel_r: empty or an integer 0..15'),
    ]);

    // With a stream the other card's channels are kept, not checked.
    r = parseProfile('[show]\ninput_channels = 8\n[broadcast.1]\nname = Hall INT\nlang = eng\n[line_out]\nusb_channel = 6\n[routes.4ch]\n');
    expect(r.ok, isTrue, reason: r.message);

    // setOtherCard(): [line_out]'s channels on the new card; 0 removes the other card's values.
    r = parseLine('[line_out]\nsource = usb\nusb_channel = 0\nusb_channel_r = 1\n');
    final o = setOtherCard(r.profile, 4)!;
    expect(o.lineOut.otherUsbChannel, lineSame);
    expect(validateProfile(o), '');
    o.lineOut.otherUsbChannel = 2;
    final none = setOtherCard(o, 0)!;
    expect([none.lineOut.otherUsbChannel, none.lineOut.otherUsbChannelR], [lineSame, lineSame]);
    // the mono layouts drop a [routes.<n>ch] for their own card, and its line out values
    final m8 = mono8Layout(setOtherCard(defaultMono16(), 8)!..lineOut.otherUsbChannel = 2);
    expect([m8.other.inputChannels, m8.lineOut.otherUsbChannel], [0, lineSame]);
  });

  test('festival_hall_pair.ini: our layout, USB 1+2 to the hall, the broadcasts on USB 3..6', () {
    final r = parseProfile(readRepo('tools/ui_sim/profiles/festival_hall_pair.ini'));
    expect(r.ok, isTrue, reason: r.message);
    expect(r.warnings, 0);
    final p = r.profile;
    expect(p.inputChannels, 8);
    for (var i = 0; i < maxBroadcasts; i++) {
      expect([p.broadcasts[i].enabled, p.broadcasts[i].usbChannel, p.broadcasts[i].mix], [true, 2 + i, false]);
    }
    expect([p.lineOut.source, p.lineOut.usbChannel, p.lineOut.usbChannelR, p.lineOut.mono, p.lineOut.levelDb], [lineSrcUsb, 0, 1, false, -6]);
    expect(checkCard(p, 8), '');
    roundtrip(p);
  });

  test('the line out example of show-profile.md (block 9) is the end of what the code writes', () {
    final p = defaultMono8();
    p.lineOut
      ..source = lineSrcUsb
      ..usbChannel = 0
      ..usbChannelR = 1
      ..levelDb = -6;
    expect(validateProfile(p), '');
    final text = serializeProfile(p);
    final snippet = docExamples()[9];
    expect(snippet, startsWith('[line_out]\n'));
    expect(text.endsWith('\n$snippet'), isTrue, reason: text);
    roundtrip(p);
  });

  // 0.53.1 (P21): contract/p4-ctl-line-out is on main: status.profile.line_out is read (before, the default here)
  test('a profile from the status keeps its line out (status.profile.line_out); without the field: the default', () {
    final p = parseProfile(readRepo('tools/ui_sim/profiles/festival_hall_pair.ini')).profile;
    final status = jsonDecode(jsonEncode(p.toJson())) as Map<String, Object?>;
    expect(status['line_out'], isNotNull);
    expect(profileFromStatus(status).lineOut.toJson(), p.lineOut.toJson());
    expectLineDefault(profileFromStatus(status..remove('line_out')).lineOut);
  });
}
