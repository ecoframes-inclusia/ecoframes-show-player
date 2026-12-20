// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.53.1 (P21): the hall row read back against the REAL tools/api_sim on 127.0.0.1 only (`--hall --line-out`:
/// contract/p4-ctl-line-out writes `status.profile.line_out`, the simulated PCM5122 plays the live profile's
/// `[line_out]`). The player's own path before a film (BroadcastNamer.prepareFor -> applyFilmNames -> profile_save +
/// profile_apply), then the read back: the hub has the hall row, `status.line_out` says it in the hub's words, the namer
/// logs `hall_line_taken` and says nothing; a hand edit afterwards (the test bench console's `hub dac src`) changes what plays,
/// not the profile.
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import '../fakes/api_sim_process.dart';

Map<String, Object?> _v(String slot, List<int> usb, String lang, String role) => {
      'slot': slot,
      'usb': usb,
      'role': role,
      'language': lang,
      'status': 'ok',
      'how': 'ok',
      'name': 'Cinema $slot',
      'program_info': '$slot info',
      'el': '',
    };

/// A master for the 8-channel card's four pairs: INT on USB 1+2 (the hall's).
final _item = ShowItem(id: 'P', film: 'P.mkv', title: 'Pairs', extra: {
  'film_tracks': {
    'confirmed': true,
    'read_by': 'ffprobe+tracks.json',
    'master': true,
    'broadcasts': [
      _v('INT', [1, 2], 'eng', 'original'),
      _v('EL', [3, 4], 'ell', 'dub'),
      _v('AD', [5, 6], 'ell', 'ad'),
      _v('KIDS', [7, 8], 'ell', 'kids'),
    ],
  },
});

void main() {
  final skip = apiSimSkip();
  const t = Timeout(Duration(seconds: 180));
  const show = Show(audio: AudioConfig(channels: 8), items: [], extra: {
    'hall_line_out': {'level_db': -6},
  });
  final st = PlayerState(engine: const EngineStatus(EngineHealth.ready), show: show, lead: const LeadInfo(leadMs: 0, tMs: 0, tFromHub: false, lagMs: 0));

  test('applied between films, read back: status.profile.line_out is the hall row; the line out plays it in the hub\'s words', () async {
    final sim = await ApiSim.start(['--channels', '8', '--no-pin', '--scenario', 'idle', '--hall', '--line-out']);
    final client = KitClient(sim.base);
    final control = KitControl(client, log: (t, d) {});
    final logs = <String>[];
    final said = <Msg>[];
    try {
      await sim.until(client, (h) => !pushRunning(h));
      Future<KitView> view() async =>
          KitView(configured: true, url: sim.base, online: true, profiles: true, hub: await sim.status(client), state: 'on_air', onAir: true);
      final before = await view();
      expect(before.hub!.lineOut!.present, isTrue, reason: '--line-out');
      expect(before.hub!.profile.lineOut, isNotNull, reason: '--hall writes status.profile.line_out');
      expect(before.hub!.profile.lineOut!.isDefault, isTrue, reason: 'the sim boots without the section: stream 1');

      final namer = BroadcastNamer(
          control: () => control,
          report: (m, {required ok}) => said.add(m),
          log: (t, d) => logs.add(t),
          planOf: (s, k) => planSettingsOf(s, k.hub));
      final r = await namer.prepareFor(_item, before, show: show, deadline: DateTime.now().add(const Duration(seconds: 8)));
      expect(r!.kind, NamesResultKind.applied, reason: '${r.why?.en}');
      final want = r.plan!.lineOut!;
      expect(lineOutText(want), 'Line out: USB 1+2 in stereo, -6 dB');

      await sim.until(client, (h) => h.profile.lineOut?.playsSame(want) ?? false);
      final after = await view();
      final lo = after.hub!.lineOut!;
      expect([lo.source, lo.ch, lo.chR, lo.mono, lo.levelDb], ['usb', 0, 1, false, -6]);
      expect(lo.words, 'Line out: USB 1+2 in stereo, -6 dB.');
      namer.onState(st, after, show: show);
      expect(logs, contains('hall_line_taken'));
      expect(said.where((m) => m.code == 'names.hall_line_not_taken'), isEmpty);

      // the same film again: nothing to send (the profile from the status keeps [line_out] too)
      expect(namer.hasPlanFor(_item, after, show: show), isTrue);
    } finally {
      client.close();
      await control.dispose();
      await sim.stop();
    }
  }, skip: skip, timeout: t);
}
