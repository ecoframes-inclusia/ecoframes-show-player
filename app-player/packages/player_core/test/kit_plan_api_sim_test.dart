// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// P11w (ADR-0025): the film audio plan between films in Inclusia's show mode, against tools/api_sim
/// --mono8 --plan (`info.features.show_plan`: the hub's plan rule): the phone-only streams the film does
/// not use are switched off and the ones it uses on, also in show mode (the hub answers rule `plan`);
/// the hub's `status.plan` counts the streams it sends. Without --plan (a hub before the plan rule) show
/// mode keeps the streams as they are (P11q). the design notes of the player "Version 0.31.0 (P11w)".
library;

import 'dart:async';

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
  _v('INT', 1, 'original', 'eng', 'Cinema INT', 'Original version'),
  _v('EL', 2, 'dub', 'ell', 'Cinema EL', 'Ελληνικά - μεταγλώττιση'),
  _v('AD', 3, 'ad', 'ell', 'Cinema AD', 'Ακουστική περιγραφή'),
  _v('KIDS', 4, 'kids', 'ell', 'Cinema KIDS', 'Παιδική εκδοχή'),
];

final _show = Show(items: [
  // Film M: two phone-only versions (CLEAR on USB 5, Spanish on USB 6)
  _film('Film M', [
    ..._auracast,
    _v('CLEAR', 5, 'hoh', 'ell', 'Cinema CLEAR', 'Καθαροί διάλογοι για βαρήκοους', phone: 1),
    _v('ES', 6, 'dub', 'spa', 'Cinema ES', 'Versión en español', phone: 2),
  ]),
  // Film N: the four Auracast versions only
  _film('Film N', _auracast),
]);

PlayerState _st({Output output = Output.film, int item = 0}) => PlayerState(
      engine: const EngineStatus(EngineHealth.ready),
      show: _show,
      lead: _lead,
      output: output,
      itemIndex: output == Output.film ? item : null,
      paused: true,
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
  var clock = DateTime.utc(2026, 10, 5, 21);
  var st = _st(output: Output.holding);

  /// The laptop's USB inputs read as silence (scenarios other than idle play a programme on them; a
  /// paused player sends nothing).
  var silentUsb = false;

  Future<void> start(List<String> args) async {
    sim = await ApiSim.start(['--mono8', '--direct', '--no-pin', ...args]);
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
      planOf: (show, kit) => planSettingsOf(show, kit.hub),
    );
    silentUsb = false;
    // the push of the start (a board without a link does not hold it: pushRunning)
    await sim.until(client, (h) => !pushRunning(h));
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
      usb['inputs'] = [for (final m in (usb['inputs'] as List? ?? const [])) {...(m as Map).cast<String, Object?>(), 'peak_dbfs': -120.0, 'hold_dbfs': -120.0}];
      hub = HubStatus.fromJson({...s, 'usb': usb}, await client.info());
    }
    return KitView(configured: true, url: sim.base, online: true, profiles: true, hub: hub, state: 'on_air', onAir: true);
  }

  Future<void> feed([int n = 4]) async {
    for (var i = 0; i < n; i++) {
      namer.onState(st, await view(), show: _show);
      clock = clock.add(const Duration(milliseconds: 900));
      for (var w = 0; w < 400 && namer.busy; w++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    }
  }

  List<Map<String, Object?>> logged(String type) => [for (final (k, d) in logs) if (k == type) d];

  Future<void> showMode() async {
    expect((await client.action('show_mode', {'on': '1'})).ok, isTrue);
    await sim.until(client, (h) => h.showMode && (h.apply == null || h.apply!.finished));
    await Future<void>.delayed(const Duration(milliseconds: 2200));
  }

  test('show mode with the plan rule: the streams the film does not use are switched off, then on again', () async {
    await start(['--scenario', 'idle', '--plan']);
    try {
      var h = await sim.status(client);
      expect(h.features.showPlan, isTrue);
      expect(h.plan!.streams, 8);
      await showMode();
      st = _st();
      await feed(6);
      expect(logged('film_names_applied'), hasLength(1), reason: '$logs');
      expect(logged('film_names_applied').single['show_mode'], isTrue);
      h = await sim.status(client);
      expect(h.showMode, isTrue);
      expect([for (final p in h.phoneStreams!) (p.enabled, p.name)], [
        (true, 'Cinema CLEAR'),
        (true, 'Cinema ES'),
        (false, 'Cinema FR'),
        (false, 'Cinema COMM'),
      ]);
      await sim.until(client, (h) => h.plan!.streams == 6);
      // Film N: no phone-only versions, the hub sends the four broadcasts' streams only
      st = _st(item: 1);
      await Future<void>.delayed(const Duration(milliseconds: 2200));
      await feed(6);
      expect(logged('film_names_applied'), hasLength(2), reason: '$logs');
      h = await sim.until(client, (h) => h.plan!.streams == 4);
      expect([for (final p in h.phoneStreams!) p.enabled], [false, false, false, false]);
      expect(said.last.en, contains('Film audio plan: 4 phone streams'));
      // and Film M again: its two streams on in show mode
      st = _st();
      await Future<void>.delayed(const Duration(milliseconds: 2200));
      await feed(6);
      h = await sim.until(client, (h) => h.plan!.streams == 6);
      expect([for (final p in h.phoneStreams!) p.enabled], [true, true, false, false]);
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('show mode on a hub without the plan rule: the streams stay as they are (only texts)', () async {
    await start(['--scenario', 'idle']);
    try {
      expect((await sim.status(client)).features.showPlan, isFalse);
      await showMode();
      st = _st();
      await feed(6);
      expect(logged('film_names_applied'), hasLength(1), reason: '$logs');
      final h = await sim.status(client);
      expect([for (final p in h.phoneStreams!) p.enabled], [true, true, true, true]);
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);
}
