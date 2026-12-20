// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// P11q (ADR-0019 point 2, U16): the phone-only streams follow each film between films, against
/// tools/api_sim --mono8 (four broadcasts on USB 1..4, four phone-only streams on USB 5..8, multicast
/// on): a film with two phone-only versions names two streams and switches the other two off (Applies
/// `phone`: nothing restarts for them, the hub's question names them), the next film without any
/// switches them off, the status shows them with their phones; in show mode only the texts change; a kit
/// without S31 boards (scenario no_boards) and with a faulty board (faults) changes the phone streams
/// at once. the design notes of the player "Version 0.26.0 (P11q)".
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

  test('mono8: the phone-only streams follow the films; the status shows them with their phones', () async {
    await start(['--scenario', 'idle']);
    try {
      var h = await sim.status(client);
      expect([for (final p in h.phoneStreams!) (p.index, p.stream, p.name, p.air)], [
        (1, 5, 'Cinema CLEAR', 'on_air'),
        (2, 6, 'Cinema EASY', 'on_air'),
        (3, 7, 'Cinema FR', 'on_air'),
        (4, 8, 'Cinema COMM', 'on_air'),
      ]);
      expect(h.phoneStreams!.first.route.ch, 4);
      expect(h.direct!.perPhoneStream, hasLength(4));
      expect(h.multicast!.phoneStreams, hasLength(4));
      // the live profile through the port: byte for byte the hub's file
      final file = (await control.readProfile('profile.ini')).text!;
      expect(serializeProfile(parseProfile(file).profile), file);
      expect(serializeProfile(profileFromStatus(h.profileJson)), file);

      // Film M cued: CLEAR renamed (program info), ES on stream 2, streams 3 and 4 switched off
      st = _st();
      await feed();
      expect(logged('film_names_applied'), hasLength(1), reason: '$logs');
      final asked = logged('kit_asked');
      expect(asked, isNotEmpty);
      expect(asked.last['impact'], contains('phone'));
      expect(asked.last['phone_changes'], [1, 2, 3, 4]);
      expect(said.last.code, 'names.applied', reason: "the broadcasts' program info changes too");
      h = await sim.status(client);
      expect([for (final p in h.phoneStreams!) (p.enabled, p.name, p.lang)], [
        (true, 'Cinema CLEAR', 'ell'),
        (true, 'Cinema ES', 'spa'),
        (false, 'Cinema FR', 'fra'),
        (false, 'Cinema COMM', 'eng'),
      ]);
      expect(h.phoneStreams![0].programInfo, 'Καθαροί διάλογοι για βαρήκοους');
      expect([for (final p in h.phoneStreams!) p.air], ['on_air', 'on_air', 'off', 'off']);
      await sim.until(client, (h) => (h.apply == null || h.apply!.finished) && h.broadcasts.every((b) => b.air == 'on_air'));

      // Film N: no phone-only versions: streams 1 and 2 off too
      st = _st(item: 1);
      await feed();
      expect(logged('film_names_applied'), hasLength(2), reason: '$logs');
      expect(said.last.code, 'names.applied_phones', reason: 'the broadcasts already have their names: nothing restarts');
      expect(logged('kit_asked').last['restarts'], isNull);
      h = await sim.status(client);
      expect(h.broadcasts.every((b) => b.air == 'on_air'), isTrue, reason: 'no Auracast broadcast restarted');
      expect([for (final p in h.phoneStreams!) p.enabled], [false, false, false, false]);
      expect(h.phoneStreams!.first.name, 'Cinema CLEAR', reason: 'kept in the file: the next film switches it on again');

      // and Film M again: both on
      st = _st();
      await feed();
      h = await sim.status(client);
      expect([for (final p in h.phoneStreams!) p.enabled], [true, true, false, false]);
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('mono8 in show mode: only the texts; an unused stream says "not in this film"', () async {
    await start(['--scenario', 'idle']);
    try {
      expect((await client.action('show_mode', {'on': '1'})).ok, isTrue);
      await sim.until(client, (h) => h.showMode && (h.apply == null || h.apply!.finished));
      await Future<void>.delayed(const Duration(milliseconds: 2200));
      st = _st();
      await feed(6);
      expect(logged('film_names_applied'), hasLength(1), reason: '$logs');
      final h = await sim.status(client);
      expect(h.showMode, isTrue);
      expect([for (final p in h.phoneStreams!) (p.enabled, p.name)], [
        (true, 'Cinema CLEAR'),
        (true, 'Cinema ES'),
        (true, 'Cinema FR'),
        (true, 'Cinema COMM'),
      ]);
      expect([for (final p in h.phoneStreams!.skip(2)) p.programInfo], ['Δεν υπάρχει σε αυτή την ταινία', 'Δεν υπάρχει σε αυτή την ταινία']);
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('no S31 boards (our kit), then a faulty board: the phone-only streams change at once', () async {
    await start(['--scenario', 'no_boards']);
    try {
      silentUsb = true;
      st = _st();
      await feed();
      expect(logged('film_names_applied'), hasLength(1), reason: '$logs');
      var h = await sim.status(client);
      expect(h.transmitters.every((x) => !x.linkUp), isTrue);
      expect([for (final p in h.phoneStreams!) p.enabled], [true, true, false, false]);
      expect(h.phoneStreams![1].air, 'on_air', reason: 'a phone-only stream needs no board');
      // the faults scenario (a board with problems): the next film's phone changes still go
      await client.simScenario('faults');
      await sim.until(client, (h) => h.scenario == 'faults');
      await sim.until(client, (h) => !pushRunning(h), timeout: const Duration(seconds: 30));
      // faults plays a programme on the USB too: the player's own view of a paused film is quiet
      st = _st(item: 1);
      final before = logged('film_names_applied').length;
      await feed(6);
      expect(logged('film_names_applied').length, before + 1, reason: '$logs');
      h = await sim.status(client);
      expect([for (final p in h.phoneStreams!) p.enabled], [false, false, false, false]);
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);
}
