// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.46.3 (P12t): pure tests of the round: the film audio plan with the encoder card (up to 16 phone streams, K not
/// written, nothing "not sent"; absent / identifying / lost / 8 wide: the rules of before), the card's words and the
/// lost alarm, the multicast rate line, `[show] presentation_ms` in every profile the player writes, the default of
/// "do not write Inclusia's profile" for rehearsals and test shows, a remux's own order and compressor, and the
/// ISO 639-2/B and /T subtitle keys. the design notes of the player "Version 0.46.3 (P12t)".
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'tracks_support.dart';

Map<String, Object?> _v(String slot, int usb, String role, String lang, {int? phone}) => {
      'slot': slot,
      'usb': [usb],
      'role': role,
      'language': lang,
      'status': 'ok',
      'how': 'ok',
      'name': 'Cinema $slot',
      'program_info': '$slot version',
      'el': '',
      if (phone != null) 'auracast': false,
      'phone': ?phone,
    };

ShowItem _film(String id, int phones) => ShowItem(id: id, film: '$id.mkv', title: id, extra: {
      'film_tracks': {
        'confirmed': true,
        'read_by': 'ffprobe+tracks.json',
        'master': true,
        'broadcasts': [
          _v('INT', 1, 'original', 'eng'),
          _v('EL', 2, 'dub', 'ell'),
          _v('AD', 3, 'ad', 'ell'),
          _v('KIDS', 4, 'kids', 'ell'),
          for (var i = 1; i <= phones; i++) _v('V${4 + i}', 4 + i, 'dub', 'fra', phone: i),
        ],
      },
    });

ShowProfile _mono16() {
  final p = defaultMono16('Cinema');
  p.multicast.enabled = true;
  return p;
}

/// A status of a hub with the encoder card's code ([state], [channels] wide) and the plan's card fields.
HubStatus _hub({String? state = 'up', int channels = 16, bool feature = true, List<String>? sources, int cardKbps = 128}) {
  final src = sources ?? List.filled(16, state == 'up' ? 'encoder' : 'hub');
  final card = src.where((s) => s == 'encoder').length;
  Map<String, Object?> s(int i) => {'enabled': src[i] != 'off', 'packets': 0, 'errors': 0, 'source': src[i], 'health': 'ok'};
  return HubStatus.fromJson({
    'state': 'running',
    'broadcasts': [
      for (var i = 0; i < 4; i++) {'index': i + 1, 'enabled': true, 'name': 'Cinema B${i + 1}', 'lang': 'ell', 'air': 'on_air'},
    ],
    'phone_streams': [
      for (var i = 0; i < 12; i++) {'index': i + 1, 'stream': i + 5, 'enabled': true, 'name': 'Cinema P${i + 1}', 'lang': 'fra'},
    ],
    'multicast': {
      'enabled': true,
      'streams': [for (var i = 0; i < 4; i++) s(i)],
      'phone_streams': [for (var i = 4; i < 16; i++) s(i)],
      if (feature && state != null)
        'encoder': {
          'state': state,
          'channels': state == 'absent' ? 0 : channels,
          'streams': card,
          'kbps': state == 'up' ? cardKbps : 0,
          'load_permille': state == 'up' ? 420 : 0,
          'losses': state == 'lost' ? 1 : 0,
        },
    },
    'plan': {
      'streams': src.where((x) => x != 'off').length,
      'planned': 16,
      'hub_encoded': src.where((x) => x == 'hub').length,
      'laptop_encoded': 0,
      'quiet': 0,
      'bitrate_kbps': 64,
      'complexity': 2,
      'quality': 'auto',
      'reason': 'cpu',
      'laptop': 'off',
      'text': 'x.',
      if (feature) ...{'card_encoded': card, 'card_kbps': card > 0 ? cardKbps : 0, 'air_rate_mbps': 6},
    },
  }, {
    'features': {'show_plan': true, if (feature) 'encoder_card': true},
  });
}

void main() {
  const keys = PlanSettings(keys: true);

  group('the plan with the encoder card', () {
    test('up with 16 channels: 16 streams, the twelve phone-only versions on, K not written, nothing not sent', () {
      final hub = _hub();
      expect(hub.encoderCardPlan, isTrue);
      final ps = planSettingsOf(Show(items: const []), hub);
      expect((ps.card, ps.cardKbps), (true, 128));
      final plan = PlanSettings(keys: true, card: ps.card, cardKbps: ps.cardKbps, encoderCard: ps.encoderCard);
      final live = _mono16();
      final r = namesChanges(live, filmNamesOf(_film('A', 12)), plan: plan);
      final on = [for (final c in r.changes) if (c.phone && c.enable == true) c.broadcast];
      expect(on, [for (var i = 1; i <= 12; i++) i]);
      expect(r.plan!.notSent, isEmpty);
      expect(r.unplaced, isEmpty);
      expect((r.plan!.streams, r.plan!.hubEncoded, r.plan!.laptopEncoded, r.plan!.kbps), (16, 0, 0, 128));
      expect(r.plan!.hubEncodeMax, isNull, reason: 'K is not written in card mode');
      expect(r.plan!.card, isTrue);
      expect(r.plan!.toJson()['card'], isTrue);
      expect(r.plan!.en, 'Film audio plan: 16 phone streams, all by the encoder card at 128 kbit/s');
      // the profile written: every [phone.N] on, no hub_encode_max line added
      final text = setProfileTexts(serializeProfile(live), r.changes, plan: r.plan);
      expect(text, isNot(contains('hub_encode_max')));
      expect(parseProfile(text).profile.phones.where((p) => p.enabled), hasLength(12));
    });

    test('the laptop encoder switched on changes nothing while the card carries the streams', () {
      final r = namesChanges(_mono16(), filmNamesOf(_film('A', 12)),
          plan: const PlanSettings(keys: true, card: true, laptopEncoder: true, hubEncodeMax: 4));
      expect((r.plan!.streams, r.plan!.laptopEncoded, r.plan!.hubEncodeMax, r.plan!.laptop), (16, 0, null, false));
    });

    test('a forced quality goes on as before; the card at that rate', () {
      final r = namesChanges(_mono16(), filmNamesOf(_film('A', 12)), plan: const PlanSettings(keys: true, card: true, qualityKbps: 96));
      expect((r.plan!.qualityKbps, r.plan!.kbps, r.plan!.hubEncodeMax), (96, 96, null));
    });

    for (final (what, hub) in [
      ('absent', _hub(state: 'absent')),
      ('identifying', _hub(state: 'identifying')),
      ('lost', _hub(state: 'lost', sources: [...List.filled(8, 'hub'), ...List.filled(8, 'off')])),
      ('8 channels wide', _hub(channels: 8)),
      ('no feature', _hub(feature: false, state: null)),
    ]) {
      test('$what: the rules of before (at most 8 streams, K raised, the rest not sent)', () {
        expect(hub.encoderCardPlan, isFalse);
        final ps = planSettingsOf(Show(items: const []), hub);
        expect(ps.card, isFalse);
        final r = namesChanges(_mono16(), filmNamesOf(_film('A', 12)), plan: PlanSettings(keys: true, card: ps.card));
        final before = namesChanges(_mono16(), filmNamesOf(_film('A', 12)), plan: keys);
        expect(r.plan!.toJson(), before.plan!.toJson());
        expect((r.plan!.streams, r.plan!.hubEncodeMax, r.plan!.notSent.length), (8, 8, 8));
      });
    }
  });

  group('the card in words', () {
    test('up, back after a loss, identifying, absent', () {
      expect(encoderCardMsg(_hub())!.en, '16 phone streams at 128 kbit/s, load 42 %');
      final back = HubStatus.fromJson({
        'multicast': {
          'encoder': {'state': 'up', 'channels': 16, 'streams': 16, 'kbps': 128, 'load_permille': 905, 'losses': 2},
        },
      }, {
        'features': {'encoder_card': true},
      });
      expect(encoderCardMsg(back)!.en, '16 phone streams at 128 kbit/s, load 91 %; it came back (lost 2 times since Inclusia started)');
      expect(encoderCardMsg(_hub(state: 'identifying'))!.code, 'kit.encoder_card.identifying');
      expect(encoderCardMsg(_hub(state: 'absent'))!.en, 'not there: Inclusia encodes the phone streams itself');
      expect(encoderCardMsg(_hub(channels: 8))!.en, contains('(8 channels: up to 8 streams)'));
      expect(encoderCardMsg(_hub(feature: false, state: null)), isNull);
    });

    test('lost: a calm line, and the alarm names the streams that stopped', () {
      final hub = _hub(state: 'lost', sources: [...List.filled(8, 'hub'), ...List.filled(8, 'off')]);
      expect(encoderCardMsg(hub)!.en, startsWith('lost (once): Inclusia carries phone streams 1 to 8 itself'));
      final a = encoderLostAlarm(hub)!;
      expect(a.code, 'kit.alarm.encoder_lost');
      expect(a.en, startsWith('The encoder card is lost: phone streams 9 (Cinema P5), 10 (Cinema P6), 11 (Cinema P7)'));
      expect(a.en, contains('16 (Cinema P12) stopped'));
      expect([for (final s in a.args['streams']! as List) (s as Map)['stream']], [9, 10, 11, 12, 13, 14, 15, 16]);
      expect(encoderLostAlarm(_hub()), isNull);
    });

    test('the multicast rate and the airtime guard', () {
      expect(airRateMsg(_hub().plan)!.en, 'Wi-Fi multicast at 6 Mbit/s');
      const guarded = HubPlan(reason: 'airtime', bitrateKbps: 64, cardEncoded: 16, cardKbps: 64, airRateMbps: 6);
      expect(airRateMsg(guarded)!.en, startsWith('Wi-Fi multicast at 6 Mbit/s: the airtime guard lowered the phone streams to 64 kbit/s'));
      expect(airRateMsg(const HubPlan()), isNull, reason: 'a hub that does not report the rate');
      final p = HubPlan.fromJson({'card_encoded': 16, 'card_kbps': 128, 'air_rate_mbps': 24})!;
      expect((p.cardEncoded, p.cardKbps, p.airRateMbps, p.airPermille, p.airOver), (16, 128, 24, 0, false));
      // OVER is the hub's flag (control-api.md "The airtime guard in the plan"), with how long it holds
      final o = HubPlan.fromJson({
        'reason': 'airtime', 'card_encoded': 16, 'card_kbps': 64, 'air_rate_mbps': 6, //
        'air_permille': 354, 'air_over': true, 'air_since_ms': 86420,
      })!;
      final m = airRateMsg(o, uptimeMs: 86420 + 300000)!;
      expect(m.code, 'kit.air_over');
      expect(m.en, startsWith('Wi-Fi multicast at 6 Mbit/s: OVER the airtime limit, 35.4 % of the channel at 64 kbit/s, for 5 min:'));
      expect(m.args['since_s'], 300);
      expect(airRateMsg(o)!.en, isNot(contains(', for ')), reason: 'no uptime: no "for"');
      final g = HubPlan.fromJson({'reason': 'airtime', 'bitrate_kbps': 96, 'air_rate_mbps': 12, 'air_permille': 270})!;
      expect(airRateMsg(g)!.en, startsWith('Wi-Fi multicast at 12 Mbit/s, 27.0 % of the channel: the airtime guard lowered the phone streams to 96'));
    });
  });

  group('[show] presentation_ms in every profile written', () {
    test('a profile without T gets the show\'s, else 800 (0.54.2; 500 before); one with T keeps it', () {
      final none = serializeProfile(_mono16()..presentationMs = 0);
      final a = ensurePresentationMs(none, 0);
      expect(a.added, 800);
      expect(parseProfile(a.text).profile.presentationMs, 800);
      expect(ensurePresentationMs(none, 320).added, 320);
      expect(ensurePresentationMs(none, 50).added, 800, reason: 'below 100 ms is not a T the hub takes');
      final has = serializeProfile(_mono16()..presentationMs = 400);
      final b = ensurePresentationMs(has, 500);
      expect((b.added, b.text), (null, has));
    });
  });

  group('rehearsals and test shows do not write the profile by default', () {
    test('the switch absent: on for --rehearsal and a test show, off for a festival show; written, it wins', () {
      final festival = Show(items: const []);
      expect(kitProfileHandsOffBy(festival), isNull);
      expect(kitProfileHandsOffBy(festival, rehearsal: true), 'rehearsal');
      final test = Show(items: const [], extra: const {testShowKey: true});
      expect(kitProfileHandsOffBy(test), 'test');
      final on = Show(items: const [], extra: const {noKitProfileWriteKey: true});
      expect(kitProfileHandsOffBy(on), 'setting');
      final off = Show(items: const [], extra: const {noKitProfileWriteKey: false, testShowKey: true});
      expect(kitProfileHandsOffBy(off, rehearsal: true), isNull, reason: 'the show says it writes the profile');
      expect(handsOffWords('rehearsal'), 'a rehearsal run does not write it unless the show says so');
    });
  });

  group("a remux's own order and compressor (a request of 2026-10-25, the episodes16 build)", () {
    final rules = TrackRules.load('test/fixtures/tracks/rules.json');
    Map<String, Object?> fixture() =>
        jsonDecode(File('test/fixtures/tracks/remux_v1_three_remux.json').readAsStringSync()) as Map<String, Object?>;
    Future<TrackPlan?> plan(Map<String, Object?> f) async {
      final tj = (f['tracks_json']! as Map).cast<String, Object?>();
      final rx = MasterTracks.fromJson(tj, path: 'v1_three_remux.tracks.json');
      final res = await recogniseFixture(rules, {...f, 'subtitle_text': const {}});
      final p = buildProposal('${f['film']}', res, rules, master: rx, channels: 8, layout: 'mono8');
      return remuxLivePlan(p, rules);
    }

    test('as prepare_film placed it (the player would place it the same): the same order, AD compressed', () async {
      final live = (await plan(fixture()))!;
      expect([for (final v in live.versions.take(3)) v.track?.stream], [0, 1, 2]);
      expect([for (final v in live.versions.take(3)) v.compress], [false, false, true]);
      expect(live.live!.lavfiComplex, contains('acompressor'));
    });

    test('pinned with --set (EL first, then the original) and --no-compression: kept, no compressor', () async {
      final f = fixture();
      final tj = (f['tracks_json']! as Map).cast<String, Object?>();
      final vs = [for (final v in tj['versions']! as List) (v as Map).cast<String, Object?>()];
      // EL on broadcast 1, INT on 2 (the operator's pin), AD on 3 without the compressor, KIDS the original again
      vs[0] = {...vs[1], 'n': 1, 'usb_channel': 1, 'usb': [1], 'priority': 'operator', 'compress': false};
      final orig = (fixture()['tracks_json']! as Map)['versions'] as List;
      vs[1] = {...((orig[0] as Map).cast<String, Object?>()), 'n': 2, 'usb_channel': 2, 'usb': [2], 'priority': 'operator'};
      vs[2] = {...vs[2], 'compress': false};
      vs[3] = {...vs[3], 'same_as': 2};
      final rx = (tj['remux']! as Map).cast<String, Object?>();
      final audio = [for (final a in rx['audio']! as List) (a as Map).cast<String, Object?>()];
      audio[0] = {...audio[0], 'versions': [2, 4]};
      audio[1] = {...audio[1], 'versions': [1]};
      final changed = {
        ...f,
        'tracks_json': {...tj, 'versions': vs, 'remux': {...rx, 'audio': audio}},
      };
      final live = (await plan(changed))!;
      expect([for (final v in live.versions.take(3)) v.track?.stream], [1, 0, 2], reason: "the remux's own order, not the priority list");
      expect([for (final v in live.versions.take(3)) v.compress], [false, false, false]);
      expect(live.live!.lavfiComplex, isNot(contains('acompressor')), reason: 'the master asks for no compressor');
    });
  });

  group('subtitle keys: ISO 639-2/B and /T are one language', () {
    test('gre = ell, ger = deu, fre = fra, chi = zho, el = ell; subtags kept; und none', () {
      expect(subLangKey('gre'), subLangKey('ell'));
      expect(subLangKey('ger'), 'deu');
      expect(subLangKey('fre'), 'fra');
      expect(subLangKey('chi'), 'zho');
      expect(subLangKey('el'), 'ell');
      expect(subLangKey('ELL'), 'ell');
      expect(subLangKey('pt-BR'), 'por-br');
      expect(subLangKey('pt-BR') == subLangKey('pt-PT'), isFalse);
      expect(subLangKey('und'), isNull);
      expect(subLangKey('Greek'), 'Greek', reason: 'not a code: compared as it is');
    });

    test("a key made by the recogniser ('ell') finds mpv's MKV track ('gre')", () {
      const want = EmbeddedSub(index: 0, lang: 'ell', title: 'Ελληνικά');
      const mkv = FilmSubTrack(id: 3, index: 0, lang: 'gre', title: 'Ελληνικά');
      expect(want.findIn(const [mkv]).how, EmbeddedFound.same);
      const other = FilmSubTrack(id: 4, index: 1, lang: 'fre', title: 'Ελληνικά');
      expect(want.findIn(const [other]).how, EmbeddedFound.missing);
    });
  });
}
