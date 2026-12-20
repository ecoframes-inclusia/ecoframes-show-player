// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// P11s (0.27.0; our test of 0.26.0, his log show-2026-10-05.jsonl 00:46-00:48): a film cued
/// before its versions were read gets no names at the cue; when the Sound and subtitles dialog then
/// reads or confirms that loaded film, its names are tried again ([BroadcastNamer.retry]) and the
/// operator line says applied, waiting (and for what) or why not. Names made by the rules 1.4
/// (ADR-0022) take the show's venue in front of their code. Against tools/api_sim (8-channel card,
/// scenario idle). the design notes of the player "Version 0.27.0 (P11s)".
library;

import 'dart:async';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/api_sim_process.dart';

const _lead = LeadInfo(leadMs: 0, tMs: 0, tFromHub: false, lagMs: 0);

/// A broadcast of a record made with the rules 1.4: its name after the venue kept.
Map<String, Object?> _b(String slot, List<int> usb, String role, String lang, String rest, String info) => {
      'slot': slot,
      'usb': usb,
      'role': role,
      'language': lang,
      'status': 'ok',
      'how': 'ok',
      'name': 'Cinema $rest',
      'program_info': info,
      'el': '',
      'naming': {'code': rest.split(' ').first, 'program_info_from': 'words', 'name_rest': rest},
    };

final _read = {
  'confirmed': true,
  'read_by': 'ffprobe+tracks.json',
  'master': true,
  'broadcasts': [
    _b('INT', [1, 2], 'original', 'eng', 'EN', 'English · original'),
    _b('PT', [3, 4], 'dub', 'por', 'PT-BR', 'Português (Brasil) · dublagem'),
    _b('AD', [5, 6], 'ad', 'por', 'PT-BR AD', 'Português (Brasil) · audiodescrição'),
    _b('KIDS', [7, 8], 'kids', 'por', 'PT-BR KIDS', 'Português (Brasil) · infantil'),
  ],
};

Show _show({bool read = false}) => Show(items: [
      ShowItem(id: 'F', film: 'F.mkv', title: 'F', extra: {if (read) 'film_tracks': _read}),
    ]);

PlayerState _st(Show show, {bool paused = true, bool started = false}) => PlayerState(
      engine: const EngineStatus(EngineHealth.ready),
      show: show,
      lead: _lead,
      output: Output.film,
      itemIndex: 0,
      paused: paused,
      started: started,
    );

void main() {
  final skip = apiSimSkip();
  const t = Timeout(Duration(seconds: 120));

  test('cued before the read: nothing; read and confirmed: tried again, applied with the venue, said', () async {
    final sim = await ApiSim.start(['--channels', '8', '--no-pin', '--scenario', 'idle']);
    final client = KitClient(sim.base);
    final logs = <(String, Map<String, Object?>)>[];
    final said = <Msg>[];
    final control = KitControl(client, log: (t, d) => logs.add((t, d)));
    var clock = DateTime.utc(2026, 10, 6, 0, 46);
    var show = _show();
    var st = _st(show);
    final namer = BroadcastNamer(
      control: () => control,
      report: (m, {required ok}) => said.add(m),
      log: (t, d) => logs.add((t, d)),
      now: () => clock,
      stillQuiet: () => !st.filmPlaying && !st.started,
      venueOf: (s) => 'Aegean',
    );
    Future<KitView> view() async {
      // a paused player sends nothing: the laptop's USB inputs are silent
      final s = await client.status();
      final usb = (s['usb']! as Map).cast<String, Object?>();
      usb['inputs'] = [
        for (final m in (usb['inputs'] as List? ?? const [])) {...(m as Map).cast<String, Object?>(), 'peak_dbfs': -120.0, 'hold_dbfs': -120.0},
      ];
      return KitView(
          configured: true,
          url: sim.base,
          online: true,
          profiles: true,
          hub: HubStatus.fromJson({...s, 'usb': usb}, await client.info()),
          state: 'on_air',
          onAir: true);
    }

    Future<void> feed([int n = 4]) async {
      for (var i = 0; i < n; i++) {
        namer.onState(st, await view(), show: show);
        clock = clock.add(const Duration(milliseconds: 600));
        for (var w = 0; w < 400 && namer.busy; w++) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
      }
    }

    try {
      await sim.until(client, (h) => h.broadcasts.every((b) => !b.enabled || b.air == 'on_air'));
      // 00:46:40 the cue: not read yet, the operator hears why (and the panel shows nothing planned)
      await feed();
      expect(said.last.code, 'names.not_applied');
      expect((said.last.args['why']! as Map)['code'], 'names.why.not_read');
      expect(namer.planned?.names ?? const [], isEmpty);

      // 00:46:43 the dialog reads and confirms the loaded film: the record is there, tried again
      show = _show(read: true);
      st = _st(show);
      expect(namer.retry('F'), isTrue);
      expect(namer.retry('another film'), isFalse);
      await feed(1);
      // before the quiet second: planned, waiting for silence
      expect([for (final n in namer.planned!.names) (n.planned, n.state)], [
        ('Aegean EN', PlannedState.waiting), ('Aegean PT-BR', PlannedState.waiting), //
        ('Aegean PT-BR AD', PlannedState.waiting), ('Aegean PT-BR KIDS', PlannedState.waiting),
      ]);
      await feed();
      expect(said.last.code, 'names.applied', reason: '$logs');
      final h = await sim.until(client, (h) => h.apply != null && h.apply!.finished);
      expect(h.broadcasts.map((b) => b.name), ['Aegean EN', 'Aegean PT-BR', 'Aegean PT-BR AD', 'Aegean PT-BR KIDS']);
      expect(h.broadcasts.map((b) => b.lang), ['eng', 'por', 'por', 'por']);
      await feed(2);
      expect([for (final n in namer.planned!.names) n.state], everyElement(PlannedState.applied));

      // the film plays; the operator confirms it again: not now, and the line says why
      st = _st(show, paused: false, started: true);
      await feed(1);
      expect(namer.retry('F'), isTrue);
      await feed();
      expect(said.last.code, 'names.not_applied');
      expect((said.last.args['why']! as Map)['code'], 'names.gate.playing');
    } finally {
      client.close();
      await control.dispose();
      await sim.stop();
    }
  }, skip: skip, timeout: t);

  test('a retry while the hub hears sound: the operator hears that the names wait, and for what', () async {
    final sim = await ApiSim.start(['--channels', '8', '--no-pin', '--scenario', 'idle']);
    final client = KitClient(sim.base);
    final said = <Msg>[];
    final control = KitControl(client, log: (t, d) {});
    var clock = DateTime.utc(2026, 10, 6, 1);
    final show = _show(read: true);
    final st = _st(show);
    final namer = BroadcastNamer(control: () => control, report: (m, {required ok}) => said.add(m), log: (t, d) {}, now: () => clock);
    try {
      await sim.until(client, (h) => h.broadcasts.every((b) => !b.enabled || b.air == 'on_air'));
      Future<KitView> loud() async {
        final s = await client.status();
        final usb = (s['usb']! as Map).cast<String, Object?>();
        usb['inputs'] = [
          for (final m in (usb['inputs'] as List? ?? const [])) {...(m as Map).cast<String, Object?>(), 'peak_dbfs': -12.0, 'hold_dbfs': -12.0},
        ];
        return KitView(configured: true, url: sim.base, online: true, profiles: true, hub: HubStatus.fromJson({...s, 'usb': usb}, await client.info()));
      }

      namer.onState(st, await loud(), show: show);
      expect(said, isEmpty, reason: 'waiting without a read says nothing (as before)');
      expect(namer.retry('F'), isTrue);
      namer.onState(st, await loud(), show: show);
      clock = clock.add(const Duration(seconds: 1));
      expect(said.single.code, 'names.waiting');
      expect((said.single.args['why']! as Map)['code'], 'names.gate.usb_sound');
      expect(namer.planned!.names.first.state, PlannedState.waiting);
      expect(namer.planned!.names.first.why!.code, 'names.gate.usb_sound');
    } finally {
      client.close();
      await control.dispose();
      await sim.stop();
    }
  }, skip: skip, timeout: t);
}
