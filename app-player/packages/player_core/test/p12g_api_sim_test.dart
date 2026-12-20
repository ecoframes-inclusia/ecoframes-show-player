// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.40.0 (P12g, ADR-0028 points 3, 6, 7) against tools/api_sim --mono8 --plan --laptop --load --stall: the film
/// audio plan always (the next film's while nothing is loaded; a show whose names do not follow the films sends
/// the plan alone), the kit's load line and each stream's sound, the stall's cause in the alarm instead of "the
/// hub's encoder misses its deadline", a stream the governor shed, and the shortfall that turns the laptop
/// encoder on by itself.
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

final _auracast = [
  _v('INT', 1, 'original', 'eng', 'Cinema P12G INT', 'Original version'),
  _v('EL', 2, 'dub', 'ell', 'Cinema P12G EL', 'Ελληνικά - μεταγλώττιση'),
  _v('AD', 3, 'ad', 'ell', 'Cinema P12G AD', 'Ακουστική περιγραφή'),
  _v('KIDS', 4, 'kids', 'ell', 'Cinema P12G KIDS', 'Παιδική εκδοχή'),
];

Show _show({bool names = true}) => Show(extra: {if (!names) 'auto_broadcast_names': false}, items: [
      // Film N: the four Auracast versions only
      _film('Film N', _auracast),
      // Film M: two phone-only versions (CLEAR on USB 5, Spanish on USB 6)
      _film('Film M', [
        ..._auracast,
        _v('CLEAR', 5, 'hoh', 'ell', 'Cinema P12G CLEAR', 'Καθαροί διάλογοι', phone: 1),
        _v('ES', 6, 'dub', 'spa', 'Cinema P12G ES', 'Versión en español', phone: 2),
      ]),
    ]);

Future<void> _post(Uri base, String path, String form) async {
  final http = HttpClient();
  try {
    final req = await http.postUrl(base.resolve(path));
    req.headers.set('X-Hub-Client', 'test/1');
    req.headers.contentType = ContentType('application', 'x-www-form-urlencoded');
    final body = utf8.encode(form);
    req.contentLength = body.length;
    req.add(body);
    final r = await req.close();
    final text = await r.transform(utf8.decoder).join();
    expect(r.statusCode, 200, reason: text);
  } finally {
    http.close();
  }
}

void main() {
  final skip = apiSimSkip();
  const t = Timeout(Duration(seconds: 120));

  late ApiSim sim;
  late KitClient client;
  late KitControl control;
  late BroadcastNamer namer;
  final logs = <(String, Map<String, Object?>)>[];
  final said = <Msg>[];
  var clock = DateTime.utc(2026, 10, 8, 21);
  late Show show;
  late PlayerState st;

  PlayerState state({Output output = Output.holding, int? item, int? lastPlayed}) => PlayerState(
        engine: const EngineStatus(EngineHealth.ready),
        show: show,
        lead: _lead,
        output: output,
        itemIndex: output == Output.film ? item : null,
        lastPlayed: lastPlayed,
        paused: true,
      );

  Future<void> start(List<String> args, {bool names = true, bool idle = true}) async {
    sim = await ApiSim.start(['--mono8', '--direct', '--no-pin', if (idle) ...['--scenario', 'idle'], ...args]);
    client = KitClient(sim.base);
    logs.clear();
    said.clear();
    show = _show(names: names);
    control = KitControl(client, log: (t, d) => logs.add((t, d)));
    namer = BroadcastNamer(
      control: () => control,
      report: (m, {required ok}) => said.add(m),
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

  test('nothing loaded: the next film\'s plan and names go between films; loading it then changes nothing', () async {
    await start(['--plan']);
    try {
      // nothing played yet: the next film is Film N (no phone-only versions)
      st = state();
      expect(nextFilmOf(st)?.id, 'Film N');
      await feed();
      expect(logged('film_names_applied'), hasLength(1), reason: '$logs');
      expect(logged('film_names_applied').single['item'], 'Film N');
      var h = await sim.until(client, (h) => h.plan!.streams == 4);
      expect([for (final p in h.phoneStreams!) p.enabled], [false, false, false, false]);
      expect(h.broadcasts.first.name, 'Cinema P12G INT');
      // Film N loaded: the same load, nothing again
      st = state(output: Output.film, item: 0);
      await feed(3);
      expect(logged('film_names_applied'), hasLength(1));
      // played, then back to the holding slide: the next is Film M, its two streams on before it is loaded
      await sim.until(client, (h) => !pushRunning(h));
      st = state(lastPlayed: 0);
      expect(nextFilmOf(st)?.id, 'Film M');
      await feed();
      expect(logged('film_names_applied'), hasLength(2), reason: [for (final (k, d) in logs) if (k.startsWith('film_names')) '$k ${d['why'] ?? d['item']}'].join(' | '));
      h = await sim.until(client, (h) => h.plan!.streams == 6);
      expect([for (final p in h.phoneStreams!) p.enabled], [true, true, false, false]);
      // a film playing: no next film, nothing is sent
      st = PlayerState(engine: const EngineStatus(EngineHealth.ready), show: show, lead: _lead, output: Output.film, itemIndex: 1, paused: false, started: true);
      expect(nextFilmOf(st), isNull);
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('names that do not follow the films: the plan alone (the phone-only streams), the broadcasts keep their names', () async {
    await start(['--plan'], names: false);
    try {
      final before = [for (final b in (await sim.status(client)).broadcasts) b.name];
      st = state(output: Output.film, item: 0);
      await feed();
      expect(logged('film_names_applied'), hasLength(1), reason: '$logs');
      final h = await sim.until(client, (h) => h.plan!.streams == 4);
      expect([for (final p in h.phoneStreams!) p.enabled], [false, false, false, false]);
      expect([for (final b in h.broadcasts) b.name], before, reason: 'names untouched');
      expect(said.last.code, 'names.applied_plan_only');
      expect(said.last.en, startsWith('The film audio plan for Film N went to Inclusia'));
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('the load line, each stream\'s sound, the governor short (a stream not sent), the stall\'s cause in the alarm', () async {
    // a programme on the USB inputs (the idle scenario has none: every stream would sleep)
    await start(['--plan', '--laptop', '--load', '--stall'], idle: false);
    try {
      var h = await sim.status(client);
      expect(h.load, isNotNull);
      expect(h.stall, isNotNull);
      expect(h.stall!.behind, isFalse);
      expect(loadLine(h.load!).en, h.load!.text);
      expect(h.load!.text, startsWith('Kit load '));
      // K = 4 of 8 streams and no laptop yet: streams 5..8 wait for it (the hub says quiet)
      expect(laptopShortfall(h)?.code, 'laptop.auto.quiet');
      // the film has 2 versions, the others carry the original: their streams share stream 1
      await _post(sim.base, '/api/v1/sim/load', 'versions=2&copy=1');
      h = await sim.until(client, (h) => (h.load?.shared ?? 0) > 0);
      expect(h.multicast!.soundOf(3)?.sound, 'shared');
      expect(h.multicast!.soundOf(3)?.sharedWith, 1);
      expect(soundMsg(h.multicast!.soundOf(3)!)!.en, "sound: shares stream 1's encode");
      // the governor short: one stream not sent, an alarm for it, and the laptop encoder would turn itself on
      await _post(sim.base, '/api/v1/sim/load', 'versions=0&copy=0&state=short');
      h = await sim.until(client, (h) => h.load?.short == true && h.multicast!.notSent.isNotEmpty);
      final alarms = laptopAlarms(h, null);
      expect([for (final a in alarms) a.code], contains('kit.alarm.not_sent'));
      expect(laptopShortfall(h)?.code, 'laptop.auto.short');
      // the audio task behind real time: its cause, not "the hub's encoder misses its deadline"
      await _post(sim.base, '/api/v1/sim/stall', 'state=behind');
      h = await sim.until(client, (h) => h.stall?.behind == true);
      final stall = laptopAlarms(h, null).where((a) => a.code == 'kit.alarm.stall').single;
      expect(stall.en, h.stall!.text);
      expect(stall.en, contains('BEHIND real time'));
      expect(stall.args['cause_words'], 'taps: stream');
      expect([for (final a in laptopAlarms(h, null)) a.code], isNot(contains('laptop.alarm.overload')));
      await _post(sim.base, '/api/v1/sim/stall', 'state=ok');
      h = await sim.until(client, (h) => h.stall?.behind == false);
      expect([for (final a in laptopAlarms(h, null)) a.code], isNot(contains('kit.alarm.stall')));
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);
}
