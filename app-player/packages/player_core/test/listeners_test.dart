// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// 0.49.0 (P15, spec item 6): the phones per version from GET /api/v1/listeners on a fake hub (127.0.0.1 only): with
// the feature, an older hub (404) and a build without phone streams (501 NOT_SUPPORTED); the panel's rows and its
// Wi-Fi total follow the reports, else the direct copies as before.
import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  late HttpServer server;
  late int status;
  final asked = <String>[];

  setUp(() async {
    asked.clear();
    status = 200;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      asked.add(r.uri.toString());
      r.response.statusCode = status;
      r.response.headers.contentType = ContentType.json;
      r.response.write(jsonEncode(switch (status) {
        404 => {'error': 'NOT_FOUND', 'message': 'Unknown request /api/v1/listeners.'},
        501 => {'error': 'NOT_SUPPORTED', 'message': "This hub's build has no phone streams: no listener reports."},
        _ => {
            'on': true,
            'totals': {'phones': 37, 'direct': 30, 'multicast': 7, 'left': 2, 'silent': 1, 'known': 40},
            'streams': [
              {'stream': 1, 'name': 'Cinema INT', 'phones': 14, 'direct': 12, 'multicast': 2, 'left': 1, 'silent': 0,
               'loss_pct': {'median': 0.0, 'p95': 0.8}, 'behind_ms': {'median': 0, 'p95': 120}},
              {'stream': 5, 'name': 'Cinema FR', 'phones': 3, 'direct': 3, 'multicast': 0, 'left': 0, 'silent': 1,
               'loss_pct': null, 'behind_ms': null},
            ],
            'text': 'Listeners: 37 phones (30 direct copy, 7 shared stream); 1 stopped reporting.',
          },
      }));
      await r.response.close();
    });
  });
  tearDown(() => server.close(force: true));

  KitClient client() => KitClient(Uri.parse('http://127.0.0.1:${server.port}'));

  test('the reports: per stream and in all; the per-stream figures only (n=0)', () async {
    final v = await readListeners(client());
    expect(asked.single, '/api/v1/listeners?n=0');
    expect(v.unsupported, isNull);
    expect(v.phones, 37);
    expect(v.phonesOf(1), 14);
    expect(v.phonesOf(5), 3);
    expect(v.phonesOf(2), 0, reason: 'a stream the hub sends with nobody on it');
    expect(v.of(1)!.behindP95, 120);
    expect(v.of(5)!.lossMedian, isNull);
    expect(v.text, startsWith('Listeners: 37 phones'));
  });

  test('an older hub (404) and a build without phone streams (501): none, and the poller stops asking', () async {
    status = 404;
    expect((await readListeners(client())).unsupported, 'old');
    status = 501;
    expect((await readListeners(client())).unsupported, 'off');
    final seen = <ListenersView?>[];
    final p = ListenersPoller(read: () => readListeners(client()), wanted: () => true, every: const Duration(hours: 1));
    p.views.listen(seen.add);
    await p.poll();
    await p.poll();
    expect(asked.where((a) => a.startsWith('/api/v1/listeners')).length, 3, reason: 'the second poll is not sent');
    expect(seen.single!.unsupported, 'off');
    p.stop();
  });

  test('not wanted (the panel closed, no film): nothing asked', () async {
    final p = ListenersPoller(read: () => readListeners(client()), wanted: () => false, every: const Duration(hours: 1));
    await p.poll();
    expect(asked, isEmpty);
    p.stop();
  });

  test('the panel: the rows and the total from the reports when the hub has them, else the direct copies', () {
    const v = ListenersView(on: true, phones: 37, streams: [ListenerStream(stream: 1, phones: 14)], text: 'Listeners: 37 phones.');
    expect(v.phonesOf(1), 14);
    expect(const ListenersView(unsupported: 'old').phonesOf(1), isNull, reason: 'the direct copies then');
    expect(const ListenersView(on: false).phonesOf(1), isNull);
  });
}
