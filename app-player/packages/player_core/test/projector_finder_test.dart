// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// 0.49.0 (P15, items 26, 26a, 26b): the projector found by itself, with FAKE displays and a FAKE network: every
// "address" of the fake network is a PJLink simulator on 127.0.0.1 (no socket to the LAN, no real projector); the
// class 2 search (SRCH/ACKN) is a list. The screen by its EDID name (renumbered, missing, duplicated, two identical),
// the pairing with the HDMI display by maker, exactly one = used and told with Undo, several = a list with Identify,
// remembered by serial (a new address = switch and tell, also during a film; a different one only after a click).
import 'dart:async';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

/// The fake network: address -> a simulator on 127.0.0.1.
class _Net implements ProjectorProbe, SrchSource {
  final sims = <String, PjlinkSimulator>{};
  final srch = <SrchAnswer>[];
  final asked = <String>[];
  var searches = 0;
  final _real = const PjlinkProjectorProbe();

  @override
  Future<FoundProjector?> identify(String host, {int port = 4352, String? password, Duration timeout = const Duration(seconds: 2)}) async {
    asked.add(host);
    final s = sims[host];
    if (s == null) return null;
    final p = await _real.identify('127.0.0.1', port: s.port, password: password, timeout: timeout);
    return p?.copyWith(host: host, port: 4352);
  }

  @override
  Future<Msg?> blink(FoundProjector p, {String? password, Duration hold = const Duration(milliseconds: 1500)}) {
    final s = sims[p.host]!;
    return _real.blink(
        FoundProjector(host: '127.0.0.1', port: s.port), password: password, hold: const Duration(milliseconds: 30));
  }

  @override
  Future<List<SrchAnswer>> search(Duration wait) async {
    searches++;
    return List.of(srch);
  }

  Future<PjlinkSimulator> add(String host,
      {String maker = 'EPSON', String model = 'EPSON L530U', String name = 'Hall 1', String? serial, String? password}) async {
    final s = PjlinkSimulator(
        maker: maker,
        model: model,
        name: name,
        serial: serial,
        password: password,
        power: ProjectorPower.on,
        inputs: const ['31', '32'],
        input: '32',
        inputNames: serial == null ? const {} : const {'31': 'Computer', '32': 'HDMI1'});
    await s.start();
    sims[host] = s;
    return s;
  }

  Future<void> stop() async {
    for (final s in sims.values) {
      await s.stop();
    }
  }
}


class _Sys implements SystemProbe {
  _Sys(this.ds);
  final List<DisplayInfo> ds;
  @override
  String get os => 'windows';
  @override
  Duration get localOffset => const Duration(hours: 3);
  @override
  Future<PowerSetting?> power(PowerKey key) async => const PowerSetting(0, 0);
  @override
  Future<bool?> hasLid() async => false;
  @override
  Future<PowerPlans?> powerPlans() async => null;
  @override
  Future<Map<String, String>?> registry(String key) async => null;
  @override
  Future<NotificationState?> notificationState() async => null;
  @override
  Future<List<DisplayInfo>> displays() async => ds;
  @override
  Future<List<AudioEndpoint>> audioEndpoints() async => const [];
}

DisplayInfo _d(int i, {ScreenIdentity? id, bool primary = false}) =>
    DisplayInfo(index: i, device: '\\\\.\\DISPLAY${i + 1}', left: i * 1920, top: 0, right: (i + 1) * 1920, bottom: 1080, primary: primary, identity: id);

const _epson = ScreenIdentity(name: 'EPSON PJ', maker: 'SEC', product: '0A12');
const _laptop = ScreenIdentity(name: '', maker: 'BOE', product: '0812');
const _dell = ScreenIdentity(name: 'DELL U2419H', maker: 'DEL', product: 'A0C3', serial: 'ABC123');

void main() {
  group('the screen by its name (26a)', () {
    test('the identity on the display of that number: matched, nothing to tell', () {
      final c = chooseScreen(number: 1, identity: _epson, displays: [_d(0, id: _laptop, primary: true), _d(1, id: _epson)]);
      expect(c.index, 1);
      expect(c.how, ScreenHow.matched);
      expect(c.note, isNull);
    });

    test('Windows renumbered the screens: the projector is used where it is now, one calm line', () {
      final c = chooseScreen(number: 1, identity: _epson, displays: [_d(0, id: _laptop, primary: true), _d(1, id: _dell), _d(2, id: _epson)]);
      expect(c.index, 2);
      expect(c.how, ScreenHow.renumbered);
      expect(c.note!.code, 'projector.screen_moved');
      expect(c.note!.en, 'The projector is now display 2');
    });

    test('missing: the number as before, and a WARN naming the other screen', () {
      final c = chooseScreen(number: 1, identity: _epson, displays: [_d(0, id: _laptop, primary: true), _d(1, id: _dell)]);
      expect(c.index, 1);
      expect(c.how, ScreenHow.missing);
      expect(c.warn!.en, 'The projector EPSON PJ (SEC 0A12) is not connected; display 1 is another screen (DELL U2419H (DEL A0C3))');
    });

    test('duplicated or two identical projectors: the number decides', () {
      final c = chooseScreen(number: 2, identity: _epson, displays: [_d(0, id: _laptop, primary: true), _d(1, id: _epson), _d(2, id: _epson)]);
      expect(c.index, 2);
      expect(c.how, ScreenHow.several);
      expect(chooseScreen(number: null, identity: _epson, displays: [_d(0), _d(1, id: _epson), _d(2, id: _epson)]).index, 1);
    });

    test('two identical projectors told apart by their EDID serial', () {
      const a = ScreenIdentity(name: 'EPSON PJ', maker: 'SEC', product: '0A12', serial: 'S1'), b = ScreenIdentity(name: 'EPSON PJ', maker: 'SEC', product: '0A12', serial: 'S2');
      final c = chooseScreen(number: 1, identity: b, displays: [_d(0, id: _laptop), _d(1, id: a), _d(2, id: b)]);
      expect(c.index, 2);
      expect(c.how, ScreenHow.renumbered);
    });

    test('no identity kept (an old show file), or the displays unknown: the number as before', () {
      expect(chooseScreen(number: 1, identity: null, displays: [_d(0), _d(1, id: _epson)]).how, ScreenHow.number);
      expect(chooseScreen(number: 1, identity: _epson, displays: const []).index, 1);
    });

    test('projector.screen_id read and written; an unknown shape is ignored', () {
      expect(ScreenIdentity.fromJson(_epson.toJson()), _epson);
      expect(ScreenIdentity.fromJson('EPSON'), isNull);
      expect(ScreenIdentity.fromJson({'other': 1}), isNull);
      const show = Show(projector: ProjectorConfig(screen: 1, extra: {'screen_id': {'name': 'EPSON PJ', 'maker': 'sec', 'product': '0a12'}}));
      expect(show.projector.screenId, _epson);
      final again = ShowFile.parse(ShowFile.encode(show));
      expect(again.projector.screenId, _epson, reason: 'kept by addition next to projector.screen');
    });

    test('EDID: the maker word, the serial descriptor, the 32-bit serial, the device path', () {
      // "SEC": S=19, E=5, C=3 -> 0 10011 00101 00011
      expect(edidMakerFromWord((19 << 10) | (5 << 5) | 3), 'SEC');
      expect(edidMakerFromWord(0), '');
      final edid = List<int>.filled(128, 0);
      edid[12] = 0x39;
      edid[13] = 0x30;
      expect(edidSerial(edid), '${0x3039}');
      edid.setRange(90, 95, [0, 0, 0, 0xff, 0]);
      edid.setRange(95, 107, 'X9PX290156L\n'.codeUnits);
      expect(edidSerial(edid), 'X9PX290156L');
      expect(makerFromDevicePath(r'\\?\DISPLAY#SEC0a12#5&1a2b&0&UID4352#{e6f07b5f-ee97-4a90-b076-33f57bf4eaa7}'), (maker: 'SEC', product: '0A12'));
      expect(makerFromDevicePath('nothing'), isNull);
    });

    test('the same maker: the EDID name or its code against PJLink INF1', () {
      expect(sameMaker(_epson, 'EPSON'), isTrue);
      expect(sameMaker(const ScreenIdentity(maker: 'SEC'), 'EPSON'), isTrue, reason: 'SEC = Seiko Epson');
      expect(sameMaker(_epson, 'NEC'), isFalse);
      expect(sameMaker(const ScreenIdentity(maker: 'ZZZ'), 'Acme', extraCodes: {'ZZZ': 'acme'}), isTrue, reason: "a profile's code");
      expect(sameMaker(null, 'EPSON'), isFalse);
    });
  });

  group('asking one address (the simulator on 127.0.0.1)', () {
    late _Net net;
    setUp(() => net = _Net());
    tearDown(() => net.stop());

    test('class 1: maker, model, name; no serial', () async {
      await net.add('10.0.0.5', maker: 'NEC', model: 'NP-PA1004UL', name: 'Room 2');
      final p = (await net.identify('10.0.0.5'))!;
      expect([p.maker, p.model, p.name, p.cls, p.serial], ['NEC', 'NP-PA1004UL', 'Room 2', '1', '']);
      expect(p.identityKey, 'id:Room 2|NEC|NP-PA1004UL');
      expect(p.label, 'NEC NP-PA1004UL');
    });

    test("class 2: the serial (SNUM) and the input's own name (INNM)", () async {
      await net.add('10.0.0.7', serial: 'X9PX290156L');
      final p = (await net.identify('10.0.0.7'))!;
      expect([p.cls, p.serial, p.input, p.inputName], ['2', 'X9PX290156L', '32', 'HDMI1']);
      expect(p.identityKey, 'sn:X9PX290156L');
      expect(p.label, 'EPSON L530U');
    });

    test('a password: without it the projector is found but not known; with it, known', () async {
      await net.add('10.0.0.7', serial: 'SN1', password: 'secret');
      expect((await net.identify('10.0.0.7'))!.needsPassword, isTrue);
      expect((await net.identify('10.0.0.7', password: 'secret'))!.serial, 'SN1');
    });

    test('nothing at an address: null', () async {
      expect(await net.identify('10.0.0.99'), isNull);
    });

    test('ACKN: the MAC in lower case', () {
      expect(parseAckn('%2ACKN=00:26:AB:12:34:56\r'), '00:26:ab:12:34:56');
      expect(parseAckn('%2ACKN=00-26-AB-12-34-56'), '00:26:ab:12:34:56');
      expect(parseAckn('%1POWR=1'), isNull);
    });
  });

  group('the search: remembered, then SRCH, then the scan', () {
    late _Net net;
    late ProjectorFinder finder;
    var networksAsked = 0;
    setUp(() {
      net = _Net();
      networksAsked = 0;
      finder = ProjectorFinder(
        probe: net,
        srch: net,
        networks: () async {
          networksAsked++;
          return [(address: '192.168.1.20', prefix: 24)];
        },
        times: const ProjectorFinderTimes(srchWait: Duration.zero, scanParallel: 32),
      );
    });
    tearDown(() => net.stop());

    test('the remembered address answering with its serial: nothing else asked', () async {
      await net.add('192.168.1.61', serial: 'SN1');
      final f = await finder.search(first: [('192.168.1.61', ProjectorVia.last)], wanted: 'sn:SN1');
      expect(f.single.via, ProjectorVia.last);
      expect(net.searches, 0);
      expect(networksAsked, 0);
    });

    test('the old address answers with ANOTHER projector (DHCP moved them): the search goes on', () async {
      await net.add('192.168.1.7', serial: 'OTHER');
      await net.add('192.168.1.61', serial: 'SN1');
      net.srch.add((host: '192.168.1.61', mac: '00:26:ab:00:00:01'));
      final f = await finder.search(first: [('192.168.1.7', ProjectorVia.last)], wanted: 'sn:SN1');
      expect([for (final p in f) p.serial], ['OTHER', 'SN1']);
      expect(f.last.mac, '00:26:ab:00:00:01');
      expect(f.last.via, ProjectorVia.search);
    });

    test('no class 2 answer: the /24 scanned on TCP 4352 (a class 1 projector found)', () async {
      await net.add('192.168.1.40', maker: 'NEC', model: 'NP-P506QL');
      final f = await finder.search();
      expect(f.single.host, '192.168.1.40');
      expect(f.single.via, ProjectorVia.scan);
      expect(net.asked.length, greaterThan(250));
      expect(net.asked, isNot(contains('192.168.1.20')), reason: "never the laptop's own address");
    });

    test('a film loaded: no scan', () async {
      await net.add('192.168.1.40');
      expect(await finder.search(scan: false), isEmpty);
      expect(networksAsked, 0);
    });
  });

  group('the locator (26b): pair, use and tell with Undo, a list with Identify, switch and tell', () {
    late _Net net;
    late Directory tmp;
    late ProjectorMemory memory;
    var film = false;
    final used = <(String?, bool)>[];
    final remembered = <(String, RememberedProjector)>[];
    ProjectorLocator make() => ProjectorLocator(
          finder: ProjectorFinder(
              probe: net,
              srch: net,
              networks: () async => [(address: '192.168.1.20', prefix: 24)],
              times: const ProjectorFinderTimes(srchWait: Duration.zero, scanParallel: 32)),
          memory: memory,
          onUse: (p, {required moved}) => used.add((p?.address, moved)),
          onRemember: (v, r) => remembered.add((v, r)),
          filmLoaded: () => film,
          retry: Duration.zero,
        );
    setUp(() {
      net = _Net();
      tmp = Directory.systemTemp.createTempSync('proj_finder_');
      memory = ProjectorMemory('${tmp.path}/projector-found.json');
      film = false;
      used.clear();
      remembered.clear();
    });
    tearDown(() async {
      await net.stop();
      tmp.deleteSync(recursive: true);
    });

    test('exactly one projector: used and told (with the input name), Undo goes back to none', () async {
      await net.add('192.168.1.7', serial: 'X9PX290156L');
      net.srch.add((host: '192.168.1.7', mac: '00:26:ab:00:00:07'));
      final loc = make();
      await loc.start(auto: true, venue: 'cine-thission', screen: _epson);
      expect(used.single, ('192.168.1.7', false));
      expect(loc.state.told!.en, 'Projector found: EPSON L530U at 192.168.1.7 (HDMI1), using it');
      expect(memory.read('cine-thission')!.serial, 'X9PX290156L', reason: 'remembered per venue, by serial');
      expect(remembered.single.$1, 'cine-thission');
      loc.undo();
      expect(used.last, (null, false));
      expect(loc.state.current, isNull);
    });

    test('an Epson and a NEC: the HDMI display (EPSON PJ / SEC) picks the Epson', () async {
      await net.add('192.168.1.7', serial: 'E1');
      await net.add('192.168.1.8', maker: 'NEC', model: 'NP-PA1004UL', serial: 'N1');
      net.srch.addAll([(host: '192.168.1.7', mac: '00:00:00:00:00:07'), (host: '192.168.1.8', mac: '00:00:00:00:00:08')]);
      final loc = make();
      await loc.start(auto: true, screen: const ScreenIdentity(maker: 'SEC', product: '0A12'));
      expect(used.single.$1, '192.168.1.7');
      expect(loc.state.byScreen, isTrue);
    });

    test('two projectors of the same maker: a list, never chosen by itself; Identify blinks one', () async {
      final a = await net.add('192.168.1.7', serial: 'E1');
      await net.add('192.168.1.9', serial: 'E2', name: 'Hall 2');
      net.srch.addAll([(host: '192.168.1.7', mac: '00:00:00:00:00:07'), (host: '192.168.1.9', mac: '00:00:00:00:00:09')]);
      final loc = make();
      await loc.start(auto: true, screen: _epson);
      expect(used, isEmpty);
      expect([for (final p in loc.state.ask) p.serial], ['E1', 'E2']);
      await loc.identify(loc.state.ask.first);
      expect(a.commands, containsAllInOrder(['%1AVMT 31', '%1AVMT 30']));
      expect(a.videoMuted, isFalse, reason: 'the blink ends unmuted');
      expect(loc.state.blinkProblem, isNull);
      loc.use(loc.state.ask.last);
      expect(used.single.$1, '192.168.1.9');
      expect(loc.state.told, isNull, reason: "the operator's own choice needs no line");
      expect(memory.read('')!.serial, 'E2');
    });

    test('Identify: never while a film is loaded; a projector in standby says so', () async {
      final a = await net.add('192.168.1.7', serial: 'E1');
      await net.add('192.168.1.9', serial: 'E2');
      net.srch.addAll([(host: '192.168.1.7', mac: ''), (host: '192.168.1.9', mac: '')]);
      final loc = make();
      await loc.start(auto: true);
      film = true;
      await loc.identify(loc.state.ask.first);
      expect(loc.state.blinkProblem!.code, 'projector.identify_film');
      expect(a.commands.where((c) => c.startsWith('%1AVMT')), isEmpty);
      film = false;
      a.setPower(ProjectorPower.off);
      await loc.identify(loc.state.ask.first);
      expect(loc.state.blinkProblem!.code, 'projector.identify_standby');
    });

    test('remembered by serial: at a new address it is switched to and told (DHCP)', () async {
      memory.write('cine', const RememberedProjector(address: '192.168.1.7', serial: 'X9PX290156L'));
      await net.add('192.168.1.61', serial: 'X9PX290156L');
      net.srch.add((host: '192.168.1.61', mac: '00:26:ab:00:00:61'));
      final loc = make();
      await loc.start(auto: true, venue: 'cine');
      expect(used.single, ('192.168.1.61', true));
      expect(loc.state.told!.en, 'Projector moved to 192.168.1.61');
    });

    test("the venue preset's remembered projector wins over this laptop's", () async {
      memory.write('cine', const RememberedProjector(address: '192.168.1.7', serial: 'OLD'));
      await net.add('192.168.1.61', serial: 'VENUE');
      await net.add('192.168.1.62', serial: 'OLD');
      net.srch.addAll([(host: '192.168.1.61', mac: ''), (host: '192.168.1.62', mac: '')]);
      final loc = make();
      await loc.start(auto: true, venue: 'cine', venueRemembered: const RememberedProjector(serial: 'VENUE'));
      expect(used.single.$1, '192.168.1.61');
    });

    test("the show's own address answering is used as it is", () async {
      await net.add('192.168.1.7', serial: 'E1');
      final loc = make();
      await loc.start(auto: false, explicit: '192.168.1.7');
      expect(used.single, ('192.168.1.7', false));
      expect(loc.state.current!.via, ProjectorVia.show);
      expect(loc.state.told, isNull);
      expect(net.searches, 0);
    });

    test('a projector moved DURING A FILM: switched to at once (no scan), told; a different one not offered', () async {
      final a = await net.add('192.168.1.7', serial: 'E1');
      final loc = make();
      await loc.start(auto: false, explicit: '192.168.1.7');
      film = true;
      await a.stop();
      net.sims.remove('192.168.1.7');
      await net.add('192.168.1.61', serial: 'E1');
      await net.add('192.168.1.62', serial: 'OTHER');
      net.srch.addAll([(host: '192.168.1.61', mac: ''), (host: '192.168.1.62', mac: '')]);
      final asked = net.asked.length;
      await loc.onOnline(false);
      expect(used.last, ('192.168.1.61', true));
      expect(loc.state.told!.code, 'projector.moved');
      expect(net.asked.length - asked, lessThan(5), reason: 'no scan of the network during a film');
      expect(loc.state.ask, isEmpty);
    });

    test('in use and gone, only a different projector answers: offered after the film, never used by itself', () async {
      final a = await net.add('192.168.1.7', serial: 'E1');
      final loc = make();
      await loc.start(auto: false, explicit: '192.168.1.7');
      await a.stop();
      net.sims.remove('192.168.1.7');
      await net.add('192.168.1.62', serial: 'OTHER');
      net.srch.add((host: '192.168.1.62', mac: ''));
      film = true;
      await loc.onOnline(false);
      expect(loc.state.ask, isEmpty, reason: 'nothing offered during a film');
      film = false;
      await loc.onOnline(false);
      expect(loc.state.ask.single.serial, 'OTHER');
      expect(used.length, 1, reason: 'a different projector only after a click');
    });

    test('none found: notFound, and the check line with the fix for this model', () async {
      final loc = make();
      await loc.start(auto: true);
      expect(loc.state.notFound, isTrue);
      final m = projectorFoundMsg(loc.state, fixes: const [Msg('x', 'Epson: Network > PJLink On')]);
      expect(m!.code, 'check.projector_found.none');
      expect(m.en, contains('Epson: Network > PJLink On'));
    });

    test('no projector control in the show (no host, not auto): nothing searched', () async {
      final loc = make();
      await loc.start(auto: false);
      expect(net.searches, 0);
      expect(loc.state.notFound, isFalse);
    });
  });

  group('the pre-show check (26a, 26b)', () {
    Future<Map<String, CheckResult>> run(Show show, List<DisplayInfo> ds, {Msg? found, bool warn = false}) async {
      final r = await PreShowChecks(system: _Sys(ds)).run(PreShowInput(show: show, now: DateTime.utc(2026, 10, 28, 16), projectorFound: found, projectorFoundWarn: warn));
      return {for (final x in r) x.id: x};
    }

    const show = Show(projector: ProjectorConfig(screen: 1, extra: {'screen_id': {'name': 'EPSON PJ', 'maker': 'SEC', 'product': '0A12'}}));

    test('renumbered: the projector checked where it is now, the calm line', () async {
      final r = await run(show, [_d(0, id: _laptop, primary: true), _d(1, id: _dell), _d(2, id: _epson)]);
      expect(r['projector_screen']!.status, CheckStatus.info);
      expect(r['projector_screen']!.detail, 'The projector is now display 2');
      expect(r['projector']!.status, CheckStatus.pass);
    });

    test('not connected: a WARN naming the projector and the other screen', () async {
      final r = await run(show, [_d(0, id: _laptop, primary: true), _d(1, id: _dell)]);
      expect(r['projector_screen']!.status, CheckStatus.warn);
      expect(r['projector_screen']!.detail, contains('EPSON PJ'));
    });

    test('which projector, and how it was found (a WARN with the fix when none answered)', () async {
      final r = await run(show, [_d(0, id: _laptop, primary: true), _d(1, id: _epson)],
          found: const Msg('check.projector_found.none', 'no projector answered'), warn: true);
      expect(r['projector_found']!.status, CheckStatus.warn);
      expect((await run(const Show(), [_d(0)])).containsKey('projector_found'), isFalse);
    });
  });
}
