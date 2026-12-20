// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// 0.49.0 (P15, item 25): Inclusia found by itself, with a FAKE network (no socket, no real hub): the address of
// last time, the SAP announcements, the scan; switch and tell when the SAME box moves (also during a film), a
// question for another box or several.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

class _Net implements HubInfoProbe, SapSource {
  /// address -> hub_id ('' = a hub without hub_id)
  final hubs = <String, String>{};
  final announce = <String>[];
  final asked = <String>[];

  @override
  Future<FoundHub?> probe(String host, {int port = 80, Duration timeout = const Duration(seconds: 2)}) async {
    asked.add(host);
    final id = hubs[host];
    if (id == null) return null;
    return hubFromInfo(host, port, {'api': 1, 'usb_channels': 16, 'features': {}, 'usb_card': 'Inclusia Hub 16ch', if (id.isNotEmpty) 'hub_id': id});
  }

  @override
  Stream<SapPacket> packets() => Stream.fromIterable([for (final a in announce) (data: _sap(a), source: a)]);
}

Uint8List _sap(String origin) {
  final o = origin.split('.').map(int.parse).toList();
  final sdp = utf8.encode('v=0\r\no=- 1 1 IN IP4 $origin\r\ns=Cinema EL\r\na=x-venue-name:Cine Thission\r\nm=audio 5004 RTP/AVP 96\r\n');
  return Uint8List.fromList([0x20, 0, 0x12, 0x34, ...o, ...utf8.encode('application/sdp'), 0, ...sdp]);
}

void main() {
  late Directory tmp;
  late _Net net;
  late HubFinder finder;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('hub_finder_');
    net = _Net();
    finder = HubFinder(
      probe: net,
      sap: net,
      networks: () async => [(address: '192.168.1.20', prefix: 24)],
      times: const FinderTimes(sapWait: Duration(milliseconds: 50), sapAfterFirst: Duration(milliseconds: 20)),
    );
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('the /24 to scan: 253 addresses, not the laptop\'s own', () {
    final h = scanHosts((address: '192.168.1.20', prefix: 24));
    expect(h, hasLength(253));
    expect(h, isNot(contains('192.168.1.20')));
    expect(scanHosts((address: '10.0.0.5', prefix: 16)), hasLength(253), reason: 'a big network: its /24 only');
    expect(scanHosts((address: '10.0.0.5', prefix: 22)), hasLength(1021));
  });

  test('SAP packets: the origin is the hub; a venue name', () {
    final a = parseSap(_sap('192.168.1.7'))!;
    expect(a.origin, '192.168.1.7');
    expect(a.venueName, 'Cine Thission');
  });

  test('the address of last time first; then the announcements; then the scan', () async {
    net.hubs['192.168.1.3'] = '';
    expect((await finder.search(first: [('192.168.1.3', FoundVia.last)])).single.via, FoundVia.last);
    net.hubs
      ..clear()
      ..['192.168.1.4'] = '';
    net.announce.add('192.168.1.4');
    final s = await finder.search(first: [('192.168.1.3', FoundVia.last)]);
    expect(s.single.address, '192.168.1.4');
    expect(s.single.via, FoundVia.announcements);
    expect(s.single.name, 'Cine Thission');
    net.announce.clear();
    final sc = await finder.search();
    expect(sc.single.via, FoundVia.scan);
    expect(sc.single.address, '192.168.1.4');
  });

  group('switch and tell', () {
    test('the same hub_id at a new address: switch', () {
      final d = decideMove(inUse: '192.168.1.3', hubId: 'inclusia-a1b2c3', found: [
        const FoundHub(host: '192.168.1.4', hubId: 'inclusia-a1b2c3'),
      ]);
      expect(d, isA<MoveSwitch>());
    });

    test('another hub_id: ask (another box)', () {
      final d = decideMove(inUse: '192.168.1.3', hubId: 'inclusia-a1b2c3', found: [const FoundHub(host: '192.168.1.9', hubId: 'inclusia-ffffff')]);
      expect(d, isA<MoveAsk>());
      expect((d as MoveAsk).otherBox, isTrue);
    });

    test('no hub_id yet: the only Inclusia on the network is the same box; two: ask', () {
      expect(decideMove(inUse: '192.168.1.3', hubId: null, found: [const FoundHub(host: '192.168.1.4')]), isA<MoveSwitch>());
      final two = decideMove(inUse: '192.168.1.3', hubId: null, found: [const FoundHub(host: '192.168.1.4'), const FoundHub(host: '192.168.1.9')]);
      expect(two, isA<MoveAsk>());
      expect((two as MoveAsk).otherBox, isFalse);
    });
  });

  group('the locator', () {
    late List<(String, bool)> used;
    late List<(String, Map<String, Object?>)> log;
    late KitLocator loc;
    var now = DateTime(2026, 10, 28, 21);
    setUp(() {
      used = [];
      log = [];
      now = DateTime(2026, 10, 28, 21);
      loc = KitLocator(
        finder: finder,
        last: LastHubStore('${tmp.path}/inclusia-last.json'),
        onUse: (h, {required moved}) => used.add((h.address, moved)),
        log: (t, d) => log.add((t, d)),
        clock: () => now,
      );
    });
    tearDown(() => loc.dispose());

    test('auto: found by itself and remembered for this laptop', () async {
      net.hubs['192.168.1.3'] = 'inclusia-a1b2c3';
      await loc.start(auto: true);
      expect(used, [('192.168.1.3', false)]);
      expect(loc.state.current!.via, FoundVia.scan);
      expect(LastHubStore('${tmp.path}/inclusia-last.json').read()!.hubId, 'inclusia-a1b2c3');
      // the next start asks the address of last time first
      net.asked.clear();
      await loc.start(auto: true);
      expect(net.asked.first, '192.168.1.3');
      expect(loc.state.current!.via, FoundVia.last);
    });

    test('a moved hub during a film: the same box, switched at once and logged', () async {
      net.hubs['192.168.1.3'] = 'inclusia-a1b2c3';
      await loc.start(auto: true);
      // the DHCP gives the hub a new address; the poller says offline (its 30 s rule)
      net.hubs
        ..clear()
        ..['192.168.1.4'] = 'inclusia-a1b2c3';
      now = now.add(const Duration(minutes: 5));
      await loc.onOnline(false);
      expect(used.last, ('192.168.1.4', true));
      expect(log.map((l) => l.$1), contains('kit_moved'));
    });

    test('two hubs and no id to tell: the question card, nothing used', () async {
      net.hubs
        ..['192.168.1.3'] = ''
        ..['192.168.1.9'] = '';
      await loc.start(auto: true);
      expect(used, isEmpty);
      expect(loc.state.ask.map((h) => h.address), ['192.168.1.3', '192.168.1.9']);
      loc.use(loc.state.ask.last);
      expect(used, [('192.168.1.9', false)]);
      expect(loc.state.ask, isEmpty);
    });

    test('another box appears while ours is gone: asked, never used by itself', () async {
      net.hubs['192.168.1.3'] = 'inclusia-a1b2c3';
      await loc.start(auto: true);
      net.hubs
        ..clear()
        ..['192.168.1.9'] = 'inclusia-ffffff';
      now = now.add(const Duration(minutes: 1));
      await loc.onOnline(false);
      expect(used, hasLength(1));
      expect(loc.state.ask.single.address, '192.168.1.9');
      expect(loc.state.otherBox, isTrue);
    });

    test('offline searches at most once every 20 s', () async {
      net.hubs['192.168.1.3'] = 'inclusia-a1b2c3';
      await loc.start(auto: true);
      net.hubs.clear();
      now = now.add(const Duration(seconds: 25));
      await loc.onOnline(false);
      final n = net.asked.length;
      now = now.add(const Duration(seconds: 5));
      await loc.onOnline(false);
      expect(net.asked.length, n, reason: 'too soon');
    });

    test('a show with its own address: used as it is, its hub_id kept for the same-box rule', () async {
      net.hubs['192.168.1.3'] = 'inclusia-a1b2c3';
      await loc.start(auto: false, explicit: Uri.parse('http://192.168.1.3'));
      expect(used, isEmpty, reason: 'the show starts its own address');
      expect(loc.state.current!.hubId, 'inclusia-a1b2c3');
      net.hubs
        ..clear()
        ..['192.168.1.4'] = 'inclusia-a1b2c3';
      now = now.add(const Duration(minutes: 1));
      await loc.onOnline(false);
      // 0.54.1 (P25): even the same box at a new address is only offered: the show's address is the only one used
      expect(used, isEmpty);
      expect(loc.state.ask.single.address, '192.168.1.4');
      loc.use(loc.state.ask.single);
      expect(used.single, ('192.168.1.4', false));
    });

    test('0.54.1 (P25): a show at its own address that does not answer never moves to the Inclusia on the network; it is offered', () async {
      // bench 2026-11-11 21:33: kit.url http://127.0.0.1:8812, api_sim not started; the real hub answered on the LAN
      // (and was the Inclusia of last time on this laptop)
      net.hubs['192.168.1.3'] = 'inclusia-a1b2c3';
      LastHubStore('${tmp.path}/inclusia-last.json').write(const FoundHub(host: '192.168.1.3', hubId: 'inclusia-a1b2c3'));
      await loc.start(auto: false, explicit: Uri.parse('http://127.0.0.1:8812'));
      expect(loc.state.current, isNull, reason: 'nothing answers at the show address');
      for (var i = 0; i < 3; i++) {
        now = now.add(const Duration(minutes: 1));
        await loc.onOnline(false);
      }
      expect(used, isEmpty, reason: 'never used by itself');
      expect(loc.state.ask.map((h) => h.address), ['192.168.1.3'], reason: 'offered: one button');
      expect(log.map((l) => l.$1), isNot(contains('kit_moved')));
      // Find now (Settings) offers too
      loc.dismiss();
      await loc.findNow();
      expect(used, isEmpty);
      expect(loc.state.ask.map((h) => h.address), ['192.168.1.3']);
      // the show's own address answers again: the offer goes
      await loc.onOnline(true);
      expect(loc.state.ask, isEmpty);
      expect(used, isEmpty);
      // the operator's choice is the only way to the other hub
      now = now.add(const Duration(minutes: 1));
      await loc.onOnline(false);
      loc.use(loc.state.ask.single);
      expect(used, [('192.168.1.3', false)]);
    });

    test('nothing on the network: not found, said', () async {
      await loc.start(auto: true);
      expect(loc.state.notFound, isTrue);
      expect(used, isEmpty);
    });
  });

  // 0.57.5 (our card of 11-25): 0.57.0 searched at 11:20:49, 11:38:07 and 11:40:30 on 11-23, then never again
  // until a restart (the laptop joined the Cinema Wi-Fi late); the hub switched off at 23:49 must be found in the morning
  group('0.57.5: the search goes on by itself', () {
    late List<LocalNet> nets;
    late List<(String, bool)> used;
    late List<(String, Map<String, Object?>)> log;
    late KitLocator loc;
    late DateTime now;
    setUp(() {
      nets = [(address: '10.0.0.7', prefix: 24)];
      used = [];
      log = [];
      now = DateTime(2026, 11, 25, 8);
      loc = KitLocator(
        finder: HubFinder(
          probe: net,
          sap: net,
          networks: () async => nets,
          times: const FinderTimes(sapWait: Duration(milliseconds: 20), sapAfterFirst: Duration(milliseconds: 10)),
        ),
        last: LastHubStore('${tmp.path}/inclusia-last.json'),
        onUse: (h, {required moved}) => used.add((h.address, moved)),
        log: (t, d) => log.add((t, d)),
        clock: () => now,
      );
    });
    tearDown(() => loc.dispose());

    int searches() => log.where((l) => l.$1 == 'kit_search').length;

    /// Ticks every 5 s for [s] seconds (as the app's timer does).
    Future<void> run(int s) async {
      for (var t = 0; t < s; t += 5) {
        now = now.add(const Duration(seconds: 5));
        await loc.tick();
      }
    }

    test('not found at start: again after 20 s, 30 s, 45 s, then every 60 s; found once it answers, then quiet', () async {
      await loc.start(auto: true);
      expect((searches(), loc.state.notFound), (1, true));
      await run(15);
      expect(searches(), 1, reason: 'too soon');
      await run(5);
      expect(searches(), 2, reason: '20 s');
      expect(log.last.$2['why'], 'retry');
      await run(30);
      expect(searches(), 3, reason: '30 s');
      await run(45);
      expect(searches(), 4, reason: '45 s');
      await run(55);
      expect(searches(), 4);
      await run(5);
      expect(searches(), 5, reason: '60 s');
      expect(log.last.$2['next_s'], 60);
      await run(60);
      expect(searches(), 6, reason: 'every 60 s, no longer');
      // the hub answers on this network: found by the next search, used as a find at start is
      net.hubs['10.0.0.12'] = 'inclusia-a1b2c3';
      await run(60);
      expect(used, [('10.0.0.12', false)]);
      expect(log.map((l) => l.$1), contains('kit_found'));
      final n = searches();
      await run(300);
      expect(searches(), n, reason: 'found and online: no search');
    });

    test('the laptop joins another network (a new address, another Wi-Fi): a search at once', () async {
      await loc.start(auto: true);
      await run(20 + 30 + 45);
      final n = searches();
      nets = [(address: '10.0.0.7', prefix: 24), (address: '192.168.50.31', prefix: 24)];
      net.hubs['192.168.50.2'] = 'inclusia-a1b2c3';
      now = now.add(const Duration(seconds: 5));
      await loc.tick();
      expect(searches(), n + 1, reason: 'not waiting for the 60 s');
      expect(log.where((l) => l.$1 == 'kit_network_changed'), hasLength(1));
      expect(log.where((l) => l.$1 == 'kit_search').last.$2['why'], 'network');
      expect(used, [('192.168.50.2', false)]);
    });

    test('switched off at night (offline), back in the morning at a new address: found and switched without a restart',
        () async {
      net.hubs['10.0.0.12'] = 'inclusia-a1b2c3';
      await loc.start(auto: true);
      await loc.onOnline(true);
      // 23:49: switched off; the poller says offline (its 30 s rule) at every view; the ticks go on
      net.hubs.clear();
      final n = searches();
      for (var i = 0; i < 60; i++) {
        now = now.add(const Duration(seconds: 5));
        await loc.onOnline(false);
        await loc.tick();
      }
      // 5 minutes: at 20, 40, 70, 115, 175, 235 and 295 s (the waits 20, 20, 30, 45, then 60 s), never more often
      expect(searches() - n, 7);
      expect(log.where((l) => l.$1 == 'kit_search').last.$2['why'], 'offline');
      // the morning: the same box at a new address (DHCP)
      net.hubs['10.0.0.19'] = 'inclusia-a1b2c3';
      for (var i = 0; i < 12 && used.length < 2; i++) {
        now = now.add(const Duration(seconds: 5));
        await loc.onOnline(false);
        await loc.tick();
      }
      expect(used.last, ('10.0.0.19', true));
      expect(log.map((l) => l.$1), contains('kit_moved'));
    });

    test('found and online: no background search at all', () async {
      net.hubs['10.0.0.12'] = 'inclusia-a1b2c3';
      await loc.start(auto: true);
      await loc.onOnline(true);
      final n = searches();
      await run(600);
      expect(searches(), n, reason: 'online: nothing to search');
    });

    test('a show with its own address: no background search (its poller reconnects; others only offered)', () async {
      await loc.start(auto: false, explicit: Uri.parse('http://10.0.0.12'));
      await run(600);
      expect(searches(), 0);
    });
  });

  test('the show file: kit.url auto stays auto; a new show is auto', () async {
    final f = '${tmp.path}/a.show.json';
    File(f).writeAsStringSync(jsonEncode({'format': 'ecoframes-show', 'version': 1, 'title': 'T', 'kit': {'url': 'auto'}, 'items': <Object>[]}));
    final s = await ShowFile.load(f);
    expect(s.kitAuto, isTrue);
    expect(s.kitUrl, isNull);
    final found = s.withKitUrl(Uri.parse('http://192.168.1.4'));
    expect((jsonDecode(ShowFile.encode(found)) as Map)['kit'], {'url': 'auto'}, reason: 'the address found is never written');
  });
}
