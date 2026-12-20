// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// P11o (U16): the broadcast names follow each film between films, against tools/api_sim (8-channel
/// card, the laptop's USB silent: scenario idle, as a paused player sends nothing): a film cued and
/// quiet gets its names (the hall's word kept), a broadcast restart measured, the next film with other
/// versions changes only the broadcasts whose texts differ (the hub's own question: impact bcast,
/// those restarts), a film that started at once changes nothing, the same film twice applies once,
/// sound on the USB makes it wait; in show mode (0.26.0, the hub's U16 rules) the names go between
/// films and the S31s keep their Auracast names until show mode is left. the design notes of the player "Version
/// 0.24.0 (P11o)", "Version 0.26.0 (P11q)".
library;

import 'dart:async';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/api_sim_process.dart';

const _lead = LeadInfo(leadMs: 0, tMs: 0, tFromHub: false, lagMs: 0);

Map<String, Object?> _b(String slot, List<int> usb, String role, String lang, String name, String info, {String how = 'ok'}) =>
    {'slot': slot, 'usb': usb, 'role': role, 'language': lang, 'status': 'ok', 'how': how, 'name': name, 'program_info': info, 'el': ''};

ShowItem _film(String id, List<Map<String, Object?>> bs) => ShowItem(id: id, film: '$id.mkv', title: id, extra: {
      'film_tracks': {'confirmed': true, 'read_by': 'ffprobe+tracks.json', 'master': true, 'broadcasts': bs},
    });

final _show = Show(items: [
  _film('Film A', [
    _b('INT', [1, 2], 'original', 'eng', 'Cinema INT', 'Original version'),
    _b('EL', [3, 4], 'dub', 'ell', 'Cinema EL', 'Ελληνικά - μεταγλώττιση'),
    _b('AD', [5, 6], 'ad', 'ell', 'Cinema AD', 'Ακουστική περιγραφή'),
    _b('KIDS', [7, 8], 'kids', 'ell', 'Cinema KIDS', 'Παιδική εκδοχή'),
  ]),
  _film('Film B', [
    _b('INT', [1, 2], 'original', 'fra', 'Cinema INT', 'Version originale'),
    _b('EL', [3, 4], 'dub', 'ell', 'Cinema EL', 'Ελληνικά - μεταγλώττιση'),
    _b('AD', [5, 6], 'original', 'fra', 'Cinema AD', 'Πρωτότυπη εκδοχή (χωρίς δική της)', how: 'filled from INT'),
    _b('KIDS', [7, 8], 'hoh', 'ell', 'Cinema CLEAR', 'Καθαρός διάλογος (βαρήκοοι)'),
  ]),
]);

PlayerState _st({Output output = Output.film, int item = 0, bool paused = true, bool started = false}) => PlayerState(
      engine: const EngineStatus(EngineHealth.ready),
      show: _show,
      lead: _lead,
      output: output,
      itemIndex: output == Output.film ? item : null,
      paused: paused,
      started: started,
    );

void main() {
  final skip = apiSimSkip();
  const t = Timeout(Duration(seconds: 120));

  late ApiSim sim;
  late KitClient client;
  late KitControl control;
  late BroadcastNamer namer;
  final logs = <(String, Map<String, Object?>)>[];
  final said = <Msg>[];
  var clock = DateTime.utc(2026, 10, 5, 18);
  var st = _st(output: Output.holding);

  /// [silentUsb]: the laptop's USB inputs read as silence (api_sim's scenarios other than idle play a
  /// programme on them; a paused player sends nothing).
  var silentUsb = false;

  Future<void> start(List<String> args, {bool waitOnAir = true}) async {
    silentUsb = false;
    sim = await ApiSim.start(['--channels', '8', '--no-pin', ...args]);
    client = KitClient(sim.base);
    logs.clear();
    said.clear();
    control = KitControl(client, log: (t, d) => logs.add((t, d)));
    namer = BroadcastNamer(
      control: () => control,
      report: (m, {required ok}) => said.add(m),
      log: (t, d) => logs.add((t, d)),
      now: () => clock,
      stillQuiet: () => !st.filmPlaying && !st.started,
    );
    // the broadcasts on air first (api_sim starts them)
    if (waitOnAir) await sim.until(client, (h) => h.broadcasts.every((b) => !b.enabled || b.air == 'on_air'));
  }

  Future<void> stop() async {
    client.close();
    await control.dispose();
    await sim.stop();
  }

  Future<KitView> view() async {
    var hub = await sim.status(client);
    if (silentUsb) {
      final s = await client.status();
      final usb = (s['usb']! as Map).cast<String, Object?>();
      usb['inputs'] = [
        for (final m in (usb['inputs'] as List? ?? const [])) {...(m as Map).cast<String, Object?>(), 'peak_dbfs': -120.0, 'hold_dbfs': -120.0},
      ];
      hub = HubStatus.fromJson({...s, 'usb': usb}, await client.info());
    }
    return KitView(configured: true, url: sim.base, online: true, profiles: true, hub: hub, state: 'on_air', onAir: true);
  }

  /// The namer sees [n] snapshots, 0.6 s apart on its clock (and waits for each apply it starts).
  Future<void> feed([int n = 4]) async {
    for (var i = 0; i < n; i++) {
      namer.onState(st, await view(), show: _show);
      clock = clock.add(const Duration(milliseconds: 600));
      for (var w = 0; w < 400 && namer.busy; w++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    }
  }

  List<Map<String, Object?>> logged(String type) => [for (final (k, d) in logs) if (k == type) d];

  test('two films with different versions: names between them, only the changed broadcasts, never during a film', () async {
    await start(['--scenario', 'idle']);
    try {
      final before = await sim.status(client);
      expect(before.broadcasts.map((b) => b.name), ['EcoFrames INT', 'EcoFrames EL', 'EcoFrames AD', 'EcoFrames KIDS']);

      // Film A cued, nothing plays: after a quiet second its names go to the hub
      st = _st();
      await feed();
      final a = logged('film_names_applied');
      expect(a, hasLength(1), reason: '$logs');
      final asked = DateTime.now();
      var h = await sim.until(client, (h) => h.apply != null && h.apply!.finished && h.broadcasts.every((b) => b.air == 'on_air'));
      final restartMs = DateTime.now().difference(asked).inMilliseconds;
      // ignore: avoid_print
      print('api_sim: the push and the restart took about $restartMs ms after the apply answered (budget ${namesRestartBudget.inSeconds} s)');
      expect(restartMs, lessThan(namesRestartBudget.inMilliseconds));
      expect(h.broadcasts.map((b) => b.name), ['EcoFrames INT', 'EcoFrames EL', 'EcoFrames AD', 'EcoFrames KIDS'],
          reason: "the hall's word stays");
      expect(h.broadcasts.map((b) => b.programInfo), ['Original version', 'Ελληνικά', 'Ακουστική περιγραφή', 'Παιδική εκδοχή']);
      expect(h.profile.source, KitControl.profileName);
      expect(said.last.code, 'names.applied');

      // Film A plays: nothing more goes to the hub
      final requests = logged('kit_request').length;
      st = _st(paused: false, started: true);
      await feed();
      expect(logged('kit_request'), hasLength(requests));

      // Film B loaded and started at once (Play from the playlist): its names would change, but it
      // plays: nothing goes to the hub and the operator hears why
      st = _st(output: Output.holding);
      await feed(1);
      st = _st(item: 1, paused: false, started: true);
      await feed();
      expect(logged('kit_request'), hasLength(requests));
      expect(said.last.code, 'names.not_applied');
      expect((said.last.args['why']! as Map)['code'], 'names.gate.playing');
      expect((await sim.status(client)).broadcasts[3].name, 'EcoFrames KIDS');

      // between films: Film B cued; only INT, AD and KIDS change: INT and KIDS restart, AD (no own version) is switched
      // off (0.52.1, our card of 2026-11-03)
      st = _st(output: Output.holding);
      await feed(1);
      st = _st(item: 1);
      await feed();
      final b = logged('film_names_applied');
      expect(b, hasLength(2), reason: '$logs');
      expect([for (final c in b.last['changes']! as List) (c as Map)['broadcast']], [1, 3, 4]);
      final q = logged('kit_asked').last;
      expect(q['by'], 'hub');
      expect(q['impact'], ['bcast']);
      expect(q['restarts'], [1, 3, 4]);
      h = await sim.until(client, (h) => h.apply != null && h.apply!.finished);
      expect(h.broadcasts.map((b) => b.name), ['EcoFrames INT', 'EcoFrames EL', 'EcoFrames AD', 'EcoFrames CLEAR']);
      expect(h.broadcasts.map((b) => b.enabled), [true, true, false, true]);
      expect(h.broadcasts.map((b) => b.lang), ['fra', 'ell', 'ell', 'ell'], reason: "the AD keeps the hub's texts");
      expect(h.broadcasts[1].programInfo, 'Ελληνικά');
      expect(h.broadcasts[2].programInfo, 'Ακουστική περιγραφή');

      // Film B armed after the cue is the same load: nothing again
      final n = logged('kit_request').length;
      st = PlayerState(engine: const EngineStatus(EngineHealth.ready), show: _show, lead: _lead, output: Output.film, itemIndex: 1, armedIndex: 1);
      await feed();
      expect(logged('kit_request'), hasLength(n));
      // the same film cued again later: the hub already has its names
      st = _st(output: Output.black);
      await feed(1);
      st = _st(item: 1);
      await feed();
      expect(logged('kit_request'), hasLength(n), reason: 'nothing to change: no save, no apply');
      expect(said.last.code, 'names.same');
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test("a board without a link: its push waits for ever, the names still go (our kit, 2026-10-05)", () async {
    // api_sim's faults: S31 #2 has lost its link, so every push waits on board B (finished_ms stays 0)
    await start(['--scenario', 'faults'], waitOnAir: false);
    try {
      silentUsb = true;
      final h0 = await sim.until(client,
          (h) => h.apply != null && h.apply!.boards.map((b) => b.state).join(',') == 'done,waiting');
      expect(h0.apply!.finished, isFalse);
      expect(pushRunning(h0), isFalse);
      st = _st(item: 1);
      await feed();
      expect(logged('film_names_applied'), hasLength(1), reason: '$logs');
      expect(said.last.code, 'names.applied', reason: 'board A is up: the broadcasts on it restart');
      final h = await sim.status(client);
      expect(h.broadcasts.map((b) => b.name).last, 'EcoFrames CLEAR');
      expect(h.apply!.finished, isFalse, reason: 'board B still waits; the names are in the profile all the same');
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('sound on the USB makes it wait; in show mode the names go between films (U16) and Auracast keeps its names until show mode ends', () async {
    await start(['--scenario', 'normal']);
    try {
      // sound on the USB (api_sim's laptop plays): the names wait
      st = _st();
      await feed();
      expect(logged('film_names_apply'), isEmpty);
      expect(logged('film_names_wait').single['msg'], containsPair('code', 'names.gate.usb_sound'));
      // show mode on, the laptop goes quiet: the names go (2.5 s of quiet: the hub's 2 s rule)
      expect((await client.action('show_mode', {'on': '1'})).ok, isTrue);
      await client.simScenario('idle');
      await sim.until(client, (h) => h.showMode && h.usb.inputs.every((m) => (m.holdDbfs ?? -120) <= namesUsbQuietDbfs));
      await Future<void>.delayed(const Duration(milliseconds: 2200)); // the hub's own 2 s of silence
      await feed(6);
      expect(logged('film_names_applied'), hasLength(1), reason: '$logs');
      expect(logged('film_names_applied').single['show_mode'], isTrue);
      expect(said.last.code, 'names.applied');
      expect(logged('kit_asked'), isNotEmpty, reason: 'on air: the hub asked and the player answered for the names alone');
      var h = await sim.status(client);
      expect(h.showMode, isTrue, reason: 'the hub stays in show mode');
      expect(h.broadcasts.map((b) => b.programInfo), contains('Original version'));
      // the S31s refuse the renamed broadcasts in show mode (until s31-app's change): logged
      h = await sim.until(client, (h) => h.apply != null && h.apply!.finished);
      expect(h.apply!.boards.map((b) => b.state), contains('rejected'));
      await feed(2);
      expect(logged('film_names_auracast_after_show'), hasLength(1), reason: '$logs');
      expect(said.last.code, 'names.auracast_after_show', reason: 'api_sim: an S31 in show mode keeps its name (S31_SHOW_LOCK)');
      expect(said.last.en, contains('The Auracast names follow when show mode is left'));
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test("show mode: the hub's refusal (rule sound) is said and tried once more, not in a loop", () async {
    await start(['--scenario', 'normal']);
    try {
      expect((await client.action('show_mode', {'on': '1'})).ok, isTrue);
      await sim.until(client, (h) => h.showMode && (h.apply == null || h.apply!.finished)); // entering show mode pushes the profile
      // the player's view hears nothing (its own rule holds), the hub hears its laptop: rule sound
      silentUsb = true;
      st = _st();
      await feed(8);
      final refused = logged('film_names_show_refused');
      expect(refused, hasLength(1), reason: '$logs');
      expect(refused.single['rule'], 'sound');
      expect(said.first.code, 'names.show_wait');
      expect(said.first.en, contains('the USB input carries sound'));
      clock = clock.add(const Duration(seconds: 11));
      await feed(8);
      final notApplied = logged('film_names_not_applied');
      expect(notApplied, hasLength(1), reason: 'the second refusal ends it: $logs');
      expect(notApplied.single['msg'], containsPair('code', 'names.fail.show_rule'));
      expect(logged('film_names_apply'), hasLength(2));
      clock = clock.add(const Duration(seconds: 30));
      await feed(4);
      expect(logged('film_names_apply'), hasLength(2), reason: 'not in a loop');
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);
}
