// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.46.0 (P12q, step C; a request of 2026-10-24, contract/hub-api-chain) against tools/api_sim --chain:
/// the Inclusia panel's chain lines read from the status: the Auracast path's latency and its source
/// (`status.presentation.auracast`; `late_us` > 0 = Auracast plays after T: an alarm), the Bluetooth channel map
/// (`status.chan_map`), and each transmitter slot whose `health[].state` is not `ok` (an alarm).
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/api_sim_process.dart';

Future<Map<String, Object?>> _post(Uri base, String path, String form) async {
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
    return jsonDecode(text) as Map<String, Object?>;
  } finally {
    http.close();
  }
}

void main() {
  final skip = apiSimSkip();
  const t = Timeout(Duration(seconds: 120));

  test('a hub without --chain: no chain lines, no chain alarms', () async {
    final sim = await ApiSim.start(['--no-pin']);
    final client = KitClient(sim.base);
    try {
      final h = await sim.status(client);
      expect(h.auracastPath, isNull);
      expect(h.chanMap, isNull);
      expect(h.transmitters.every((x) => x.health.isEmpty), isTrue);
    } finally {
      client.close();
      await sim.stop();
    }
  }, skip: skip, timeout: t);

  test('--chain: the estimate, then a measured latency slower than T (a warning); the channel map; slot health', () async {
    final sim = await ApiSim.start(['--no-pin', '--chain', '--presentation-ms', '200']);
    final client = KitClient(sim.base);
    try {
      var h = await sim.status(client);
      final p = h.auracastPath!;
      expect(p.source, 'estimate');
      expect(p.latencyUs, 125500);
      expect(p.late, isFalse);
      expect(p.delayUs, greaterThan(0), reason: 'T 200 ms minus the latency');
      expect(auracastPathMsg(p).en, startsWith('125.5 ms estimated (not measured yet) (delay 74.5 ms)'));
      final chan = h.chanMap!;
      expect(chan.channels, 37);
      expect(chanMapMsg(chan).en, chan.text);
      expect(chanMapMsg(chan).en, startsWith('Bluetooth channels: all 37'));
      // every slot the S31s report, with its broadcast or "not fed" (a transmitter reports once it is ready: a few
      // seconds of handshake after the hub starts)
      h = await sim.until(client, (h) => h.transmitters.any((x) => x.health.isNotEmpty));
      final health = [for (final x in h.transmitters) ...x.health];
      expect(health, isNotEmpty);
      for (final x in h.transmitters) {
        for (final s in x.health) {
          expect(['ok', 'clipping', 'silent', 'no_input', 'not_fed'], contains(s.state));
          if (!s.ok) expect(txHealthMsg(x, s).en, startsWith('Transmitter module ${x.number} slot ${s.slot}'));
        }
      }

      // the test bench measured 231 ms: Auracast plays 31 ms after T
      final a = await _post(sim.base, '/api/v1/action/auracast_latency', 'us=231000&confirm=1');
      expect(a['source'], 'measured');
      h = await sim.until(client, (h) => h.auracastPath?.source == 'measured');
      final m = h.auracastPath!;
      expect(m.latencyUs, 231000);
      expect(m.lateUs, 31000);
      expect(m.delayUs, 0);
      expect(auracastPathMsg(m).en, '231.0 ms measured');
      final view = kitViewFrom(await client.status(), await client.info(), url: sim.base, now: DateTime.utc(2026, 10, 24, 22));
      final late = view.alarmNotes.where((x) => x.code == 'kit.auracast_late').single;
      expect(late.en, 'Auracast plays 31.0 ms after the picture: its path is slower than T (raise T)');
      // the slots that are not ok are alarms too (one each), never the ok ones
      final bad = [
        for (final x in h.transmitters)
          if (x.linkUp)
            for (final s in x.health)
              if (!s.ok) s
      ];
      expect(view.alarmNotes.where((x) => x.code == 'kit.tx_health'), hasLength(bad.length));

      // Wi-Fi 1 and 6 avoided: 16 channels, crowded
      final c = await _post(sim.base, '/api/v1/action/chan_map', 'avoid_wifi=1,6');
      expect(c['channels'], 16);
      h = await sim.until(client, (h) => h.chanMap?.channels == 16);
      expect(h.chanMap!.avoidWifi, [1, 6]);
      expect(h.chanMap!.crowded, isTrue);
      expect(chanMapMsg(h.chanMap!).en, startsWith('Bluetooth channels: 16 of 37, avoiding Wi-Fi 1 and 6'));
      // without the hub's words: made from the fields
      const made = HubChanMap(avoidWifi: [1], channels: 27, applied: 'waiting');
      expect(chanMapMsg(made).en, 'Bluetooth channels: 27 of 37, avoiding Wi-Fi 1. The transmitters take it at their next start.');

      // back to the estimate
      await _post(sim.base, '/api/v1/action/auracast_latency', 'us=0&confirm=1');
      h = await sim.until(client, (h) => h.auracastPath?.source == 'estimate');
      expect(h.auracastPath!.late, isFalse);
    } finally {
      client.close();
      await sim.stop();
    }
  }, skip: skip, timeout: t);

  test('a slot that is not ok: the alarm names the module, slot, broadcast and what is wrong', () {
    const tx = HubTransmitter(board: 'A', state: 'ready', linkUp: true);
    expect(txHealthMsg(tx, const HubTxHealth(slot: 2, broadcast: 3, state: 'silent', rmsDbfs: -72.4)).en,
        'Transmitter module 1 slot 2 (broadcast 3): silent (-72.4 dBFS)');
    expect(txHealthMsg(tx, const HubTxHealth(slot: 3, state: 'not_fed')).en, 'Transmitter module 1 slot 3: not fed (it sends silence)');
    expect(txHealthMsg(tx, const HubTxHealth(slot: 0, broadcast: 1, state: 'no_input', input: 'locking')).en,
        'Transmitter module 1 slot 0 (broadcast 1): no input clock (locking)');
    expect(txHealthMsg(tx, const HubTxHealth(slot: 1, broadcast: 2, state: 'clipping', clips: 12)).en,
        'Transmitter module 1 slot 1 (broadcast 2): clipping (12 full-scale samples)');
    final h = HubTxHealth.fromJson({'slot': 1, 'broadcast': null, 'source': null, 'input': 'locked', 'state': 'ok', 'rms_dbfs': -20.1}, 0);
    expect((h.slot, h.broadcast, h.ok, h.rmsDbfs), (1, null, true, -20.1));
    expect(HubPath.fromJson({'latency_us': 41500, 'source': 'reported', 'delay_us': 458500, 'late_us': 0})!.stored, isNull);
    expect(HubPath.fromJson({'source': 'estimate'}), isNull, reason: 'an older hub: no figures');
  });
}
