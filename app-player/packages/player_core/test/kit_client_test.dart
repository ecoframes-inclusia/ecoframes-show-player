// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

Map<String, Object?> _status({String usbState = 'streaming', int underruns = 0, int? t, String air2 = 'on_air'}) => {
      'api': 1,
      'simulated': true,
      'state': 'on_air',
      'on_air': true,
      'usb': {'state': usbState, 'channels': 4, 'card': 'Auracast Hub 4ch', 'underruns': underruns},
      'broadcasts': [
        {'index': 1, 'enabled': true, 'name': 'Cinema INT', 'lang': 'eng', 'air': 'on_air', 'finding': null},
        {'index': 2, 'enabled': true, 'name': 'Cinema EL', 'lang': 'ell', 'air': air2, 'finding': null},
        {'index': 3, 'enabled': false, 'name': 'AD', 'lang': 'ell', 'air': 'off', 'finding': null},
        {
          'index': 4, 'enabled': true, 'name': 'Kids', 'lang': 'ell', 'air': 'on_air',
          'finding': {'kind': 'silent', 'dismissed': false, 'text': 'USB 4 is silent'},
        },
      ],
      'transmitters': [
        {'board': 'A', 'state': 'ready'},
        {'board': 'B', 'state': 'offline'},
      ],
      'profile': {'name': 'Cinema', 'presentation_ms': ?t},
      'direct': {'on': true, 'copies': 37, 'per_broadcast': [14, 18, 5, 0]},
      'microsd': {'mounted': true, 'read_only': true},
    };

void main() {
  final url = Uri.parse('http://127.0.0.1:1');
  final now = DateTime(2026, 10, 1, 21);

  group('kitViewFrom', () {
    test('the panel\'s fields', () {
      final v = kitViewFrom(_status(t: 500), {'firmware': '0.9.1'}, url: url, now: now);
      expect(v.online, isTrue);
      expect(v.state, 'on_air');
      expect(v.onAir, isTrue);
      expect(v.card, 'Auracast Hub 4ch');
      expect(v.usbState, 'streaming');
      expect(v.broadcasts.map((b) => b.name), ['Cinema INT', 'Cinema EL', 'AD', 'Kids']);
      expect(v.phones, 37);
      expect(v.phonesPerBroadcast, [14, 18, 5, 0]);
      expect(v.presentationMs, 500);
      expect(v.firmware, '0.9.1');
      expect(v.simulated, isTrue);
    });

    test('alarms', () {
      final v = kitViewFrom(_status(usbState: 'idle', underruns: 5, t: 600, air2: 'no_link'), null,
          url: url, now: now, filmPlaying: true, showFileT: 500, lastUnderruns: 2);
      expect(v.alarms, containsAll([
        'Cinema EL: no link to its transmitter',
        'Kids: USB 4 is silent',
        'Transmitter B: offline',
        'Inclusia hears no sound from the laptop (USB idle)',
        'USB underruns: 3 new (5 in all)',
        'The microSD card cannot be written',
        "Inclusia's presentation time is 600 ms, the show file says 500 ms (Inclusia's is used)",
      ]));
      final quiet = kitViewFrom(_status(usbState: 'idle'), null, url: url, now: now);
      expect(quiet.alarms.where((a) => a.contains('USB idle')), isEmpty, reason: 'idle is normal without a film');
    });

    test('a hub without the newer fields (older firmware) still works', () {
      final v = kitViewFrom({'state': 'setup', 'on_air': false}, null, url: url, now: now);
      expect(v.state, 'setup');
      expect(v.broadcasts, isEmpty);
      expect(v.phones, isNull);
      expect(v.presentationMs, isNull);
    });
  });

  group('against a small HTTP server', () {
    late HttpServer server;
    late Uri base;
    var mode = 'ok';
    var release = Completer<void>();
    final headers = <String?>[];

    setUp(() async {
      mode = 'ok';
      release = Completer<void>();
      headers.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      base = Uri.parse('http://127.0.0.1:${server.port}');
      server.listen((req) async {
        headers.add(req.headers.value('X-Hub-Client'));
        // (slow: no answer until the test lets it go, so the client's own limit is what is tested)
        if (mode == 'slow') await release.future;
        if (mode == 'error') {
          req.response.statusCode = 503;
          req.response.write(jsonEncode({'ok': false, 'error': 'BUSY', 'message': 'Not now.'}));
        } else {
          req.response.write(jsonEncode(req.uri.path.endsWith('/info') ? {'api': 1, 'firmware': 'sim'} : _status()));
        }
        await req.response.close();
      });
    });
    tearDown(() async {
      if (!release.isCompleted) release.complete();
      await server.close(force: true);
    });

    test('reads info and status with the client header', () async {
      final c = KitClient(base);
      expect((await c.info())['firmware'], 'sim');
      expect((await c.status())['state'], 'on_air');
      expect(headers, everyElement(startsWith('show-player/')));
      c.close();
    });

    test('offline: timeout, HTTP error and no server, each with its reason; back online', () async {
      final times = [DateTime(2026, 10, 1, 21), DateTime(2026, 10, 1, 21, 0, 1), DateTime(2026, 10, 1, 21, 0, 2), DateTime(2026, 10, 1, 21, 0, 3)];
      var i = 0;
      // 2 s: a loaded PC answers the good requests well within it (0.3 s was close; P11m).
      final p = KitPoller(KitClient(base, timeout: const Duration(seconds: 2)), clock: () => times[i]);
      await p.poll();
      expect(p.view.online, isTrue);
      expect(p.view.phones, 37);
      mode = 'slow';
      i = 1;
      await p.poll();
      expect(p.view.online, isFalse);
      expect(p.view.error, 'no answer within 2.0 s');
      expect(p.view.offlineSince, times[1]);
      expect(p.view.phones, 37, reason: 'the last values stay, marked stale');
      expect(p.view.updated, times[0]);
      mode = 'error';
      i = 2;
      release.complete();
      await p.poll();
      expect(p.view.error, 'HTTP 503 BUSY: Not now.');
      expect(p.view.offlineSince, times[1], reason: 'offline since the first failure');
      mode = 'ok';
      i = 3;
      await p.poll();
      expect(p.view.online, isTrue);
      expect(p.view.offlineSince, isNull);
      await p.stop();
    });

    test('no server at all', () async {
      final dead = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = dead.port;
      await dead.close();
      final p = KitPoller(KitClient(Uri.parse('http://127.0.0.1:$port'), timeout: const Duration(milliseconds: 500)));
      await p.poll();
      expect(p.view.online, isFalse);
      expect(p.view.error, isNotEmpty);
      expect(p.view.presentationMs, isNull);
      await p.stop();
    });
  });
}
