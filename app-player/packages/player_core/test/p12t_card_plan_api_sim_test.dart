// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.46.3 (P12t, the decision of 2026-10-25, contract/hub-api-encoder-plan) against tools/api_sim --mono16
/// --enc-card (the contract branch's api_sim: `AURACAST_API_SIM` = the archive's `tools\api_sim\api_sim.py`): a film with sixteen
/// versions plans sixteen phone streams while the encoder card carries them (no `hub_encode_max` written, nothing "not
/// sent"); the card lost: today's eight-stream plan for the next film; no card (api_sim without --enc-card): unchanged.
/// Every profile the player writes carries `[show] presentation_ms` (our bench finding of 2026-10-25).
/// the design notes of the player "Version 0.46.3 (P12t)".
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/api_sim_process.dart';

const _lead = LeadInfo(leadMs: 0, tMs: 0, tFromHub: false, lagMs: 0);

Map<String, Object?> _v(String slot, int usb, String role, String lang, String name, String info, {int? phone}) => {
      'slot': slot,
      'usb': [usb],
      'role': role,
      'language': lang,
      'status': 'ok',
      'how': 'ok',
      'name': name,
      'program_info': info,
      'el': '',
      if (phone != null) 'auracast': false,
      'phone': ?phone,
    };

ShowItem _film(String id, List<Map<String, Object?>> bs) => ShowItem(id: id, film: '$id.mkv', title: id, extra: {
      'film_tracks': {'confirmed': true, 'read_by': 'ffprobe+tracks.json', 'master': true, 'broadcasts': bs},
    });

const _langs = ['spa', 'fra', 'deu', 'ita', 'por', 'nld', 'pol', 'ces', 'ron', 'bul', 'tur', 'ara'];

/// Sixteen versions: the four Auracast ones and twelve phone-only ones on USB 5..16.
final _sixteen = [
  _v('INT', 1, 'original', 'eng', 'Cinema INT', 'Original version'),
  _v('EL', 2, 'dub', 'ell', 'Cinema EL', 'Ελληνικά - μεταγλώττιση'),
  _v('AD', 3, 'ad', 'ell', 'Cinema AD', 'Ακουστική περιγραφή'),
  _v('KIDS', 4, 'kids', 'ell', 'Cinema KIDS', 'Παιδική εκδοχή'),
  for (var i = 0; i < 12; i++) _v('V${i + 5}', i + 5, 'dub', _langs[i], 'Cinema ${_langs[i].toUpperCase()}', 'Dub ${_langs[i]}', phone: i + 1),
];

PlayerState _st(Show show, {Output output = Output.film, bool paused = true}) => PlayerState(
      engine: const EngineStatus(EngineHealth.ready),
      show: show,
      lead: _lead,
      output: output,
      itemIndex: output == Output.film ? 0 : null,
      paused: paused,
    );

/// The api_sim in use knows the encoder card (the contract branch's, until it is on main).
bool _hasCard() {
  final p = apiSimPath();
  return p != null && File(p).readAsStringSync().contains('--enc-card');
}

void main() {
  final skip = apiSimSkip() != false ? apiSimSkip() : (_hasCard() ? false : 'this api_sim has no --enc-card (AURACAST_API_SIM)');
  const t = Timeout(Duration(seconds: 180));
  final show = Show(items: [_film('Film X', _sixteen)]);

  late ApiSim sim;
  late KitClient client;
  late KitControl control;
  late BroadcastNamer namer;
  final logs = <(String, Map<String, Object?>)>[];
  var clock = DateTime.utc(2026, 10, 25, 23);
  var st = _st(show, output: Output.holding);

  Future<void> start(List<String> args) async {
    sim = await ApiSim.start(['--mono16', '--direct', '--no-pin', '--scenario', 'idle', ...args]);
    client = KitClient(sim.base);
    logs.clear();
    control = KitControl(client, log: (t, d) => logs.add((t, d)));
    namer = BroadcastNamer(
      control: () => control,
      report: (m, {required ok}) {},
      log: (t, d) => logs.add((t, d)),
      now: () => clock,
      stillQuiet: () => !st.filmPlaying && !st.started,
      planOf: (show, kit) => planSettingsOf(show, kit.hub),
    );
    await sim.until(client, (h) => !pushRunning(h));
  }

  Future<void> stop() async {
    client.close();
    await control.dispose();
    await sim.stop();
  }

  Future<KitView> view() async =>
      KitView(configured: true, url: sim.base, online: true, profiles: true, hub: await sim.status(client), state: 'on_air', onAir: true);

  Future<void> feed([int n = 6]) async {
    for (var i = 0; i < n; i++) {
      namer.onState(st, await view(), show: show);
      clock = clock.add(const Duration(milliseconds: 900));
      for (var w = 0; w < 400 && namer.busy; w++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    }
  }

  List<Map<String, Object?>> logged(String type) => [for (final (k, d) in logs) if (k == type) d];

  Future<void> encoder(String state) async {
    final http = HttpClient();
    try {
      final req = await http.postUrl(sim.base.resolve('/api/v1/sim/encoder'));
      req.headers.set('X-Hub-Client', 'test/1');
      req.headers.contentType = ContentType('application', 'x-www-form-urlencoded');
      final body = utf8.encode('state=$state');
      req.contentLength = body.length;
      req.add(body);
      final r = await req.close();
      expect(r.statusCode, 200, reason: await r.transform(utf8.decoder).join());
    } finally {
      http.close();
    }
  }

  PlanChange? planOfResult() => namer.results['Film X']?.result.plan;

  test('the card up: sixteen versions, sixteen streams on, K not written, nothing "not sent"; T written', () async {
    await start(['--enc-card']);
    try {
      var h = await sim.status(client);
      expect(h.features.encoderCard, isTrue);
      expect(h.multicast!.encoderCard!.state, 'up');
      expect(h.encoderCardPlan, isTrue);
      final k0 = h.profile.hubEncodeMax;
      expect(planSettingsOf(show, h).card, isTrue);
      expect(encoderCardMsg(h)!.en, startsWith('16 phone streams at 128 kbit/s, load 42 %'));
      st = _st(show);
      await feed();
      expect(logged('film_names_applied'), hasLength(1), reason: '$logs');
      expect(logged('film_names_applied').single['presentation_ms_added'], defaultPresentationMs);
      final plan = planOfResult()!;
      expect((plan.card, plan.streams, plan.hubEncoded, plan.hubEncodeMax), (true, 16, 0, null));
      expect(plan.notSent, isEmpty);
      expect(plan.en, 'Film audio plan: 16 phone streams, all by the encoder card at 128 kbit/s');
      h = await sim.until(client, (h) => h.plan!.cardEncoded == 16 && h.phoneStreams!.every((p) => p.enabled));
      expect(h.profile.hubEncodeMax, k0, reason: 'K is not written while the card carries the streams');
      expect(h.profile.presentationMs, defaultPresentationMs, reason: 'the profile the player wrote carries T');
      expect([for (final p in h.phoneStreams!) p.name], [for (final l in _langs) 'Cinema ${l.toUpperCase()}']);
      expect(h.plan!.text, '16 phone streams - 128 kbit/s (by stream count); 16 by the encoder card.');

      // the card lost while the film plays: no rewrite during the film; the alarm names the streams that stopped
      st = _st(show, paused: false);
      await encoder('lost');
      h = await sim.until(client, (h) => h.multicast!.encoderCard!.lost);
      expect(h.encoderCardPlan, isFalse);
      await feed(3);
      expect(logged('film_names_applied'), hasLength(1), reason: 'nothing is written during a film');
      final alarm = encoderLostAlarm(h)!;
      expect(alarm.en, startsWith('The encoder card is lost: phone streams 9 (Cinema POR), 10 (Cinema NLD)'));
      expect((alarm.args['streams']! as List).length, 8, reason: 'streams 9..16 end');
      expect(encoderCardMsg(h)!.code, 'kit.encoder_card.lost');
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('the card lost before the film: the eight-stream plan of before (K 8, four phone-only versions not sent)', () async {
    await start(['--enc-card']);
    try {
      await encoder('lost');
      var h = await sim.until(client, (h) => h.multicast!.encoderCard!.lost);
      expect(planSettingsOf(show, h).card, isFalse);
      st = _st(show);
      await feed();
      expect(logged('film_names_applied'), hasLength(1), reason: '$logs');
      final plan = planOfResult()!;
      expect((plan.card, plan.streams, plan.notSent.length), (false, 8, 8));
      expect(plan.en, contains('not sent (without the laptop encoder Inclusia sends at most 8 phone streams)'));
      h = await sim.until(client, (h) => h.phoneStreams!.where((p) => p.enabled).length == 4);
      if (h.profile.hubEncodeMax != null) expect(h.profile.hubEncodeMax, 8);
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  // contract/hub-api-encoder-plan 8db18d94 (2026-10-26): api_sim --air-rate runs the hub's airtime guard
  final airSkip = skip != false ? skip : (File(apiSimPath()!).readAsStringSync().contains('--air-rate') ? false : 'this api_sim has no --air-rate');
  for (final (rate, kbps, permille, over) in [(6, 64, 354, true), (24, 128, 206, false)]) {
    test('the airtime guard at $rate Mbit/s: $kbps kbit/s, ${permille / 10} % of the channel${over ? ', OVER' : ''}', () async {
      await start(['--enc-card', '--air-rate', '$rate']);
      try {
        final h = await sim.until(client, (h) => h.plan!.airRateMbps == rate && h.plan!.cardEncoded == 16);
        final p = h.plan!;
        expect((p.cardKbps, p.airPermille, p.airOver), (kbps, permille, over));
        final m = airRateMsg(p, uptimeMs: h.uptimeMs)!;
        expect(m.code, over ? 'kit.air_over' : 'kit.air_rate');
        expect(m.en, startsWith('Wi-Fi multicast at $rate Mbit/s'));
        expect(m.en, contains('${(permille / 10).toStringAsFixed(1)} % of the channel'));
        if (over) expect(m.en, contains('OVER the airtime limit, 35.4 % of the channel at 64 kbit/s'));
        // the film's plan line says the card's rate after the guard
        expect(planSettingsOf(show, h).cardKbps, kbps);
        st = _st(show);
        await feed();
        expect(planOfResult()!.kbps, kbps);
      } finally {
        await stop();
      }
    }, skip: airSkip, timeout: t);
  }

  test('no card (a hub without the encoder card): unchanged, the eight-stream plan', () async {
    await start(['--plan']);
    try {
      var h = await sim.status(client);
      expect(h.features.encoderCard, isFalse);
      expect(h.multicast!.encoderCard, isNull);
      expect(encoderCardMsg(h), isNull);
      expect(encoderLostAlarm(h), isNull);
      st = _st(show);
      await feed();
      final plan = planOfResult()!;
      expect((plan.card, plan.streams, plan.notSent.length), (false, 8, 8));
      h = await sim.until(client, (h) => h.phoneStreams!.where((p) => p.enabled).length == 4);
      expect(h.plan!.cardEncoded, 0);
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);
}
