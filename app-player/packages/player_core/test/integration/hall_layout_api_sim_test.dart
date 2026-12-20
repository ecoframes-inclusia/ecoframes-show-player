// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.54.0 (P24): the hall's own pair against the REAL tools/api_sim on 127.0.0.1 only (`--channels 16 --mono16 --hall
/// --line-out`: the 16-channel card with its mono16 profile, `status.profile.line_out`, a simulated line out). The
/// player's own path before a film (BroadcastNamer.prepareFor -> applyFilmNames): outside show mode the hub's routes move
/// to the show's layout (the shared pair by default, ADR-0036 point 6; the copy, its fallback) with the film's names and
/// its hall row; in show mode nothing goes and the operator hears why.
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import '../fakes/api_sim_process.dart';

/// A confirmed live record of [layout]: shared, INT on USB 1+2 and EL 3 ...; copy, INT's mono copy on USB 3, EL 4 ...
ShowItem _item(String layout) {
  Map<String, Object?> v(int n, String slot, String lang, String role, {bool aur = true}) => {
        'slot': slot,
        'usb': usbOf(layout, n),
        'role': role,
        'language': lang,
        'stream': n - 1,
        'status': 'operator',
        'how': 'operator',
        'name': 'Cinema $slot',
        'program_info': '$slot info',
        if (n == 1) 'track_channels': 2,
        if (n == 1 && layout == 'hall16') 'stereo': true,
        if (!aur) 'auracast': false,
        if (!aur) 'phone': n - 4,
      };
  return ShowItem(id: 'H', film: 'H.mkv', title: 'Hall', extra: {
    'film_tracks': {
      'confirmed': true,
      'read_by': 'ffprobe',
      'play': 'live',
      'live': {'lavfi_complex': '[aid1]anull[ao]', 'usb_layout': layout, 'audio_channels': outLayout(16), 'versions': 5},
      'broadcasts': [
        v(1, 'INT', 'eng', 'original'),
        v(2, 'EL', 'ell', 'dub'),
        v(3, 'AD', 'ell', 'ad'),
        v(4, 'KIDS', 'ell', 'kids'),
        v(5, 'FR', 'fra', 'dub', aur: false),
      ],
    },
  });
}

void main() {
  final skip = apiSimSkip();
  const t = Timeout(Duration(seconds: 180));

  for (final (layout, way) in [('hall16', null), ('hall16c', HallPairWay.copy)]) {
    test('$layout: outside show mode the routes move with the names and the hall row; in show mode nothing goes, said', () async {
      final sim = await ApiSim.start(['--channels', '16', '--mono16', '--no-pin', '--scenario', 'idle', '--hall', '--line-out']);
      final client = KitClient(sim.base);
      final control = KitControl(client, log: (t, d) {});
      final said = <Msg>[];
      final item = _item(layout);
      final show = Show(audio: const AudioConfig(channels: 16), items: [item], extra: {
        'hall_line_out': {'level_db': -6, if (way != null) 'pair': way.json},
      });
      expect(usbLayoutOf(show), layout);
      try {
        await sim.until(client, (h) => !pushRunning(h));
        Future<KitView> view() async =>
            KitView(configured: true, url: sim.base, online: true, profiles: true, hub: await sim.status(client), state: 'on_air', onAir: true);
        final before = await view();
        expect(sixteenLayoutOf(profileFromStatus(before.hub!.profileJson)), 'mono16', reason: '--mono16');
        final namer = BroadcastNamer(
            control: () => control, report: (m, {required ok}) => said.add(m), log: (t, d) {}, planOf: (s, k) => planSettingsOf(s, k.hub));
        final r = await namer.prepareFor(item, before, show: show, deadline: DateTime.now().add(const Duration(seconds: 8)));
        expect(r!.kind, NamesResultKind.applied, reason: '${r.why?.en}');
        expect(r.layoutMoved, layout);
        expect(lineOutText(r.plan!.lineOut!), 'Line out: USB 1+2 in stereo, -6 dB');
        final h = await sim.until(client, (h) => sixteenLayoutOf(profileFromStatus(h.profileJson)) == layout);
        final p = profileFromStatus(h.profileJson);
        expect(p.broadcasts.first.name, 'Cinema INT');
        expect(p.broadcasts.first.route.toString(), layout == 'hall16' ? '0+1' : '2');
        final lo = (await sim.until(client, (h) => h.lineOut?.ch == 0 && h.lineOut?.chR == 1)).lineOut!;
        expect([lo.source, lo.ch, lo.chR, lo.mono], ['usb', 0, 1, false]);

        // show mode with the other layout chosen: the routes stay, nothing goes, the operator hears why
        expect((await client.action('show_mode', {'on': '1'})).ok, isTrue);
        await sim.until(client, (h) => h.showMode);
        final other = Show(audio: const AudioConfig(channels: 16), items: [item], extra: {
          'hall_line_out': {'pair': layout == 'hall16' ? 'copy' : 'shared'},
        });
        final s = await applyFilmNames(control, filmNamesOf(item, show: other),
            statusProfile: (await sim.status(client)).profileJson, showMode: true, showPlan: true, layout: usbLayoutOf(other));
        expect([s.kind, s.layoutKept, s.layoutHub], [NamesResultKind.notApplied, usbLayoutOf(other), layout]);
        expect(s.why!.en, startsWith("The hall's layout waits: Inclusia keeps its routes in show mode"));
        expect(sixteenLayoutOf(profileFromStatus((await sim.status(client)).profileJson)), layout, reason: 'never the routes in show mode');
      } finally {
        client.close();
        await control.dispose();
        await sim.stop();
      }
    }, skip: skip, timeout: t);
  }
}
