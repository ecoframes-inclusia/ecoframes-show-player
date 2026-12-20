// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.47.0 (P13): the Inclusia panel's model from the hub's status: 0.52.0 a row per version with its routes (4, 8, 13 and
/// 16 versions, stereo pairs, one or two boards), the status lines, the caption sessions on air, the line out, and each
/// trouble state of the spec.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'inclusia_fixtures.dart';

void main() {
  InclusiaView viewOf({int channels = 16, int boards = 1, Set<Fx> fx = const {}, bool online = true, Map<int, Duration> silent = const {}}) =>
      inclusiaViewOf(inclusiaKit(channels: channels, boards: boards, fx: fx, online: online), silentFor: silent);

  test('16 channels, one board: broadcasts on A1..A4 with their phone copies, phone-only streams on 5..16', () {
    final v = viewOf();
    expect(v.rows, hasLength(16));
    expect(v.rows[0].name, 'English');
    expect([for (final a in v.rows[0].auracast) a.code], ['A1']);
    expect(v.rows[3].auracast.single.code, 'A4');
    expect(v.rows[0].wifi.single.stream, 1);
    expect(v.rows[0].wifi.single.phones, 14);
    expect(v.rows[4].auracast, isEmpty);
    expect(v.rows[4].wifi.single.stream, 5);
    expect(v.rows[15].name, 'Magyar');
    expect(v.rows[1].speaker, isTrue, reason: 'the speaker plays broadcast 2');
    expect(v.rows.where((r) => r.speaker), hasLength(1));
    expect(v.auracast.onAir, 4);
    expect(v.auracast.boards.single.board, 'A');
    expect(v.auracast.delayMs, 500);
    expect(v.wifi.card?.up, isTrue);
    expect(v.wifi.airPermille, 460);
    expect(v.speaker.plays, 'Ελληνικά');
    expect(v.languagesPlaying, 16);
    expect(v.troubles, isEmpty);
  });

  test('8 and 4 channels', () {
    expect(viewOf(channels: 8).rows, hasLength(8));
    expect(viewOf(channels: 8).rows[7].wifi.single.stream, 8);
    final four = viewOf(channels: 4);
    expect(four.rows, hasLength(4));
    expect(four.rows.every((r) => r.auracast.length == 1 && r.wifi.length == 1), isTrue);
  });

  test('two boards: B without a link: its four languages reach no headphones, the other four are fine', () {
    final v = viewOf(channels: 8, boards: 2, fx: {Fx.noLinkB});
    expect(v.rows[4].auracast.single.code, 'B1');
    expect(v.rows[4].auracast.single.state, AuracastState.noLink);
    final t = v.troubles.firstWhere((t) => t.kind == TroubleKind.boardNoLink);
    expect(t.board, 'B');
    expect(t.names, ['Deutsch', 'Français', 'Español', 'Italiano']);
    expect(t.fine, ['English', 'Ελληνικά', 'English AD', 'Ελληνικά AD']);
    expect(t.danger, isTrue);
    expect(v.troubles.where((t) => t.kind == TroubleKind.hubAlarm && t.hub!.code == 'kit.transmitter'), isEmpty, reason: 'said once');
  });

  test('firmware, CLIP, phones full, airtime OVER', () {
    final v = viewOf(fx: {Fx.firmwareA, Fx.clip, Fx.phonesFull, Fx.airOver});
    final kinds = {for (final t in v.troubles) t.kind};
    expect(kinds, containsAll([TroubleKind.firmware, TroubleKind.clip, TroubleKind.phonesFull, TroubleKind.airOver]));
    expect(v.troubles.firstWhere((t) => t.kind == TroubleKind.clip).names, ['Ελληνικά']);
    expect(v.troubles.firstWhere((t) => t.kind == TroubleKind.phonesFull).cap, 116);
    expect(v.wifi.full, isTrue);
  });

  test('the encoder card lost: stream 1 back at once, 2..4 waiting, 5.. stopped (from the status, as it says)', () {
    final v = viewOf(fx: {Fx.cardLost});
    expect(v.rows[0].wifi.single.state, WifiState.onAir);
    expect([for (final r in v.rows.sublist(1, 4)) r.wifi.single.state], everyElement(WifiState.waiting));
    expect([for (final r in v.rows.sublist(4)) r.wifi.single.state], everyElement(WifiState.stopped));
    final t = v.troubles.firstWhere((t) => t.kind == TroubleKind.encoderLost);
    expect(t.waiting, ['Ελληνικά', 'English AD', 'Ελληνικά AD']);
    expect(t.stopped, hasLength(12));
    expect(v.rows[0].auracast.single.state, AuracastState.onAir, reason: 'Auracast does not need the card');
  });

  test('silent N s, quiet laptop stream, offline', () {
    final v = viewOf(fx: {Fx.silent}, silent: {5: const Duration(seconds: 14)});
    expect(v.troubles.firstWhere((t) => t.kind == TroubleKind.silent).seconds, 14);
    expect(v.troubles.firstWhere((t) => t.kind == TroubleKind.silent).names, ['Français']);
    final q = viewOf(fx: {Fx.quiet});
    expect(q.rows[1].wifi.single.state, WifiState.quiet);
    expect(q.troubles.firstWhere((t) => t.kind == TroubleKind.wifiQuiet).names, ['Ελληνικά']);
    final off = viewOf(online: false);
    expect(off.troubles.first.kind, TroubleKind.kitOffline);
    expect(off.rows, hasLength(16), reason: 'the last view, kept');
  });

  // ---- 0.52.0 (P18): one row per version -------------------------------------------------------------------

  InclusiaView stereoView({Set<int> sentMono = const {}, Set<Fx> fx = const {}}) => inclusiaViewOf(inclusiaKit(stereo: {0, 2}, unused: {15}, roles: true, sentMono: sentMono, fx: fx));

  test('13 versions on 15 channels: a stereo pair is one row with both meters, the 16th channel is not used', () {
    final v = stereoView();
    expect(v.rows, hasLength(13));
    expect(v.notUsed, [15]);
    expect([v.rows[0].ch, v.rows[0].chR, v.rows[0].stereo], [0, 1, true]);
    expect([v.rows[0].meter?.ch, v.rows[0].meterR?.ch], [0, 1]);
    expect([v.rows[1].ch, v.rows[1].chR, v.rows[1].stereo], [2, 3, true]);
    expect([v.rows[2].ch, v.rows[2].chR, v.rows[2].stereo], [4, -1, false]);
    expect(v.rows[2].meterR, isNull);
    expect(v.rows.last.ch, 14);
    expect(v.languagesPlaying, 13, reason: 'the verdict counts versions on the air, a pair once');
    expect(v.rows[0].sentMono, isFalse);
  });

  test('the roles come from the plan; without one, from the words of the name', () {
    final v = stereoView();
    expect([v.rows[0].role, v.rows[0].kind], ['original', VersionKind.original]);
    expect([v.rows[2].role, v.rows[2].kind], ['ad', VersionKind.audioDescription]);
    final old = viewOf();
    expect([old.rows[2].role, old.rows[2].kind], ['unknown', VersionKind.audioDescription], reason: 'English AD');
    expect(old.rows[0].kind, VersionKind.unknown);
  });

  test('planned in stereo, sent in mono now: the row says so; the stream is stereo otherwise', () {
    final v = stereoView(sentMono: {2});
    expect(v.rows[1].sentMono, isTrue);
    expect(v.rows[0].sentMono, isFalse);
    expect(v.wifi.stereoSentMono, [v.rows[1].heard]);
  });

  test('a mono mix of two channels (no stereo in the plan) is one row with one word Mono, the louder meter', () {
    final s = inclusiaStatus(channels: 4);
    final b0 = (s['broadcasts']! as List)[0] as Map<String, Object?>;
    b0['mix'] = true;
    b0['mix_with'] = 1;
    b0['route'] = {'ch': 0, 'ch2': 1};
    final bc = s['broadcasts']! as List;
    bc.removeAt(1);
    final v = inclusiaViewOf(kitViewFrom(s, inclusiaInfo(channels: 4), url: Uri.parse('http://127.0.0.1:8810'), now: DateTime(2026, 10, 26), filmPlaying: true));
    expect([v.rows[0].ch, v.rows[0].chR, v.rows[0].stereo], [0, 1, false]);
    expect(louderMeter(v.rows[0].meter, v.rows[0].meterR)?.ch, 0, reason: "the fixture's channel 0 is the louder");
    expect(v.notUsed, isEmpty);
  });

  test('the speaker on one side of a pair marks its one row, and names it', () {
    final s = inclusiaStatus(channels: 8, stereo: {4});
    (s['monitor']! as Map<String, Object?>)
      ..['broadcast'] = 0
      ..['channel'] = 5;
    (s['tools']! as Map<String, Object?>)
      ..['monitor_broadcast'] = 0
      ..['monitor_channel'] = 5;
    final v = inclusiaViewOf(kitViewFrom(s, inclusiaInfo(channels: 8), url: Uri.parse('http://127.0.0.1:8810'), now: DateTime(2026, 10, 26), filmPlaying: true));
    expect([for (final r in v.rows) if (r.speaker) r.ch], [4]);
    expect(v.speaker.plays, fixtureNames[4]);
  });

  test('two versions on one route are one row with both chips', () {
    final s = inclusiaStatus(channels: 8, stereo: {4});
    final phones = s['phone_streams']! as List;
    final p = phones[0] as Map<String, Object?>;
    p['usb_channel'] = 0;
    p['mix'] = false;
    p['mix_with'] = -1;
    (s['monitor']! as Map<String, Object?>)
      ..['broadcast'] = 0
      ..['channel'] = 5;
    (s['tools']! as Map<String, Object?>)
      ..['monitor_broadcast'] = 0
      ..['monitor_channel'] = 5;
    final v = inclusiaViewOf(kitViewFrom(s, inclusiaInfo(channels: 8), url: Uri.parse('http://127.0.0.1:8810'), now: DateTime(2026, 10, 26), filmPlaying: true));
    expect([for (final w in v.rows[0].wifi) w.stream], [1, 5], reason: 'the broadcast copy and the phone stream on USB 1');
    expect(v.notUsed, [4, 5], reason: "the phone stream's own pair is now free");
    expect(v.rows.where((r) => r.speaker), isEmpty, reason: 'no version plays USB 6 now');
    expect(v.speaker.plays, '');
  });

  test('CLIP and silence: either side of a pair clips; a pair is silent only when both sides are', () {
    final clip = stereoView(fx: {Fx.clip});
    expect(clip.rows[0].clipping, isTrue, reason: 'USB 2 is the right side of the first version');
    expect(clip.rows[1].clipping, isFalse);
    expect(clip.troubles.firstWhere((t) => t.kind == TroubleKind.clip).names, [clip.rows[0].name]);
    const leftQuiet = VersionRow(ch: 0, chR: 1, meter: MeterView(ch: 0, rmsDbfs: -120, silent: true), meterR: MeterView(ch: 1, rmsDbfs: -20));
    const bothQuiet = VersionRow(ch: 0, chR: 1, meter: MeterView(ch: 0, rmsDbfs: -120, silent: true), meterR: MeterView(ch: 1, rmsDbfs: -120, silent: true));
    expect(leftQuiet.quietNow, isFalse);
    expect(bothQuiet.quietNow, isTrue);
  });

  test('the caption sessions on air: the film that plays, each kind and language once; absent without a list', () {
    expect(viewOf().captions.present, isFalse);
    Map<String, Object?> s(int n, String kind, String lang, {String air = 'on_air', bool plays = true, int film = 7}) =>
        {'session': n, 'kind': kind, 'lang': lang, 'label': lang, 'film': film, 'hash': '0', 'bytes': 1, 'cues': 1, 'pieces': 1, 'air': air, 'plays': plays};
    CaptionsLine line(List<Map<String, Object?>> ss) => inclusiaViewOf(inclusiaKit(captions: ss)).captions;
    final c = line([s(1, 'subtitles', 'ell'), s(2, 'sdh', 'ell'), s(3, 'ad', 'eng'), s(4, 'subtitles', 'eng', air: 'waiting'), s(5, 'subtitles', 'deu', plays: false, film: 8), s(6, 'live', 'fra', plays: false, film: 0)]);
    expect(c.present, isTrue);
    expect(c.stored, 6);
    expect([for (final x in c.onAir) '${x.kind} ${x.lang}'], ['subtitles ell', 'sdh ell', 'ad eng', 'live fra'], reason: "not the next film's, not one waiting");
    final between = line([s(1, 'subtitles', 'ell', plays: false), s(2, 'subtitles', 'ell', plays: false, film: 8)]);
    expect([for (final x in between.onAir) x.lang], ['ell'], reason: 'no film plays: what is announced, once');
    final none = line([s(1, 'subtitles', 'ell', air: 'waiting')]);
    expect(none.present, isTrue);
    expect(none.onAir, isEmpty);
  });

  test('the line out: on the row it plays, by stream or by USB channels; off and error; absent on an older hub', () {
    expect(viewOf().speaker.lineOut, isNull);
    expect(viewOf().rows.where((r) => r.lineOut != null), isEmpty);
    InclusiaView on(Map<String, Object?> l) => inclusiaViewOf(inclusiaKit(stereo: {0, 2}, lineOut: l));
    final s = on({'state': 'on', 'source': 'stream', 'stream': 2, 'name': 'Ελληνικά', 'usb_channel': 2, 'usb_channel_r': 3, 'level_db': -6});
    expect([for (final r in s.rows) if (r.lineOut != null) r.ch], [2]);
    expect(s.rows[1].lineOut!.levelDb, -6);
    expect(s.rows[1].lineOut!.level, isTrue, reason: 'info.line_out.level');
    expect(s.speaker.lineOutPlays, 'Ελληνικά');
    final u = on({'state': 'on', 'source': 'usb', 'usb_channel': 5, 'usb_channel_r': -1, 'mono': true});
    expect([for (final r in u.rows) if (r.lineOut != null) r.ch], [5]);
    final e = on({'state': 'error', 'source': 'none'});
    expect(e.speaker.lineOut?.error, isTrue);
    expect(e.rows.where((r) => r.lineOut != null), isEmpty);
    final offLine = on({'state': 'off'});
    expect(offLine.rows.where((r) => r.lineOut != null), isEmpty);
    expect(offLine.speaker.lineOut?.state, 'off');
    final absent = on({'state': 'absent'});
    expect(absent.speaker.lineOut, isNull);
  });

  test("0.53.1: the hall's own pair: USB channels no version plays get a row of their own with the line out's chip", () {
    // our hall layout: USB 1+2 for the hall only, the versions after them
    final lo = {'state': 'on', 'source': 'usb', 'usb_channel': 0, 'usb_channel_r': 1, 'mono': false, 'level_db': -6, 'text': 'Line out: USB 1+2 in stereo, -6 dB.'};
    final v = inclusiaViewOf(inclusiaKit(unused: {0, 1}, lineOut: lo));
    final hall = v.rows.first;
    expect([hall.ch, hall.chR, hall.hall, hall.stereo, hall.name, hall.auracast, hall.wifi], [0, 1, true, true, '', isEmpty, isEmpty]);
    expect(hall.lineOut!.words, 'Line out: USB 1+2 in stereo, -6 dB.');
    expect(v.rows.where((r) => r.hall), hasLength(1));
    expect(v.notUsed, isNot(contains(0)), reason: 'the hall plays them');
    expect(v.speaker.lineOutPlays, '');
    // a mono PA: one bar, no word Stereo; a version on those channels carries the chip itself (no hall row)
    final mono = inclusiaViewOf(inclusiaKit(unused: {0, 1}, lineOut: {...lo, 'mono': true})).rows.first;
    expect([mono.hall, mono.stereo, mono.lineOut!.mono], [true, false, true]);
    final onVersion = inclusiaViewOf(inclusiaKit(stereo: {0}, lineOut: lo));
    expect([for (final r in onVersion.rows) if (r.lineOut != null) (r.ch, r.hall)], [(0, false)]);
    // off, or a stream source: no hall row
    expect(inclusiaViewOf(inclusiaKit(unused: {0, 1}, lineOut: {'state': 'off'})).rows.where((r) => r.hall), isEmpty);
  });
}
