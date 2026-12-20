// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The hall's lights (0.34.0, P12a; ADR-0027 point 5, ADR-0018 v2's rules): the venue's lights block and
/// its problems, DMX frames byte for byte (Art-Net 4, E1.31 sACN, ENTTEC DMX USB Pro, 8 and 16 bits, the
/// square law), the sender isolate fading to a local receiver (frames while fading, the keep-alive, the
/// stream-terminated frames), an ENTTEC "port" that is a file, the OSC desk, Shelly / Home Assistant / Hue
/// against a local HTTP server, the Hue pairing, a rehearsal never touching the hall, and the engine's
/// rules (LIGHTS UP wins, the minimum fade, one cue a second, never ending dark, the state after a crash);
/// the `lights` cue kind; the pre-show check. Loopback only, generous time bounds (busy-PC safe).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

LightsConfig _cfg(Map<String, Object?> lights) {
  final p = <String>[];
  final c = LightsConfig.parse(lights, p);
  expect(p, isEmpty);
  return c;
}

/// A UDP receiver on loopback: the datagrams it got.
Future<(RawDatagramSocket, List<Uint8List>)> _receiver() async {
  final s = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
  final got = <Uint8List>[];
  s.listen((e) {
    if (e == RawSocketEvent.read) {
      final d = s.receive();
      if (d != null) got.add(d.data);
    }
  });
  return (s, got);
}

Future<void> _until(bool Function() ok, {Duration max = const Duration(seconds: 10)}) async {
  final end = DateTime.now().add(max);
  while (!ok() && DateTime.now().isBefore(end)) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  group('the venue\'s lights block', () {
    test('read: the route, scenes (fades never under the minimum), channels, confirmations', () {
      final c = _cfg({
        'via': 'sacn',
        'fade_min_s': 4,
        'scenes': {'film': {'level': 5, 'fade_s': 8}, 'end': {'level': 90, 'fade_s': 4}},
        'channels': [
          {'address': 1, 'bits': 16, 'curve': 'square', 'name': 'House dimmers'},
          {'address': 10},
        ],
        'universe': 7,
        'house_confirmed': '2026-10-07',
      });
      expect([c.via, c.fadeMinS, c.universe, c.priority, c.channels.length, c.houseConfirmed], [LightsVia.sacn, 4, 7, 150, 2, '2026-10-07']);
      expect([c.scene(LightsScene.film).level, c.scene(LightsScene.film).fadeS], [5, 8]);
      expect(c.scene(LightsScene.walkIn).fadeS, 5, reason: 'a default scene');
      expect(c.scene(LightsScene.credits).level, 30);
      expect(c.missing, isEmpty);
      expect(_cfg({'via': 'enttec_pro', 'channels': [{'address': 1}]}).via, LightsVia.usbDmx, reason: 'the ADR\'s name');
      final p = <String>[];
      LightsConfig.parse({
        'via': 'artnet',
        'fade_min_s': 1,
        'scenes': {'film': {'level': 120, 'fade_s': 1}, 'dance': {'level': 1}},
        'channels': [{'address': 512, 'bits': 16}, {'address': 3}, {'address': 3}],
        'house_confirmed': 'yesterday',
      }, p);
      expect(p, [
        'lights.fade_min_s: 1 must be a number 3..60',
        'lights.scenes.film.level: 120 must be a number 0..100',
        'lights.scenes.film.fade_s: 1 must be a number 3..60',
        'lights.scenes.dance: not one of walk_in, pre_show, film, credits, intermission, end',
        'lights.channels[0].address: 512 must be a number 1..511',
        'lights.channels[2].address: channel 3 is used twice',
        'lights.house_confirmed: "yesterday" must be a date "YYYY-MM-DD"',
      ]);
      // and the venue file checks it
      expect(() => VenueFile.fromJson({'format': 'ecoframes-venue', 'version': 1, 'id': 'x', 'name': 'X', 'lights': {'via': 'sacn', 'universe': 0}}),
          throwsA(isA<VenueFileException>().having((e) => e.problems.single, 'p', 'lights.universe: 0 must be a number 1..63999')));
    });

    test('the `lights` cue: a scene of the venue; one action per cue', () {
      final p = <String>[];
      final cues = CueRules.cues([
        {'at': 'end-5:00', 'lights': 'credits'},
        {'at': 'end', 'lights': 'disco'},
        {'at': 'end', 'lights': 'end', 'prompt': 'x'},
      ], 'items[0]', const {}, false, p);
      expect(cues.single.kind, 'lights');
      expect(cues.single.supported, isTrue);
      expect(cues.single.name, 'lights: credits');
      expect(p, [
        'items[0].cues[1].lights: "disco" is not one of walk_in, pre_show, film, credits, intermission, end',
        'items[0].cues[2]: one action per cue: "osc", "prompt" or "lights" (make two cues)',
      ]);
    });
  });

  group('DMX frames', () {
    test('slots: 8 bits, 16 bits (coarse, fine), the square law', () {
      final s = dmxSlots(const [
        DmxChannel(address: 1),
        DmxChannel(address: 2, bits: 16),
        DmxChannel(address: 5, curve: DmxCurve.square),
      ], 50);
      expect(s.sublist(0, 6), [128, 128, 0, 0, 64, 0]); // 50 % -> 127.5 ~ 128; 16-bit 32768 = 0x8000; square 25 % = 64
      expect(dmxSlots(const [DmxChannel(address: 512)], 100)[511], 255);
    });

    test('Art-Net 4 ArtDmx, E1.31 sACN, ENTTEC Pro label 6, byte for byte', () {
      final slots = List<int>.filled(512, 0)..[0] = 255;
      final a = artDmx(0x123, 7, slots);
      expect(a.sublist(0, 18), [...ascii.encode('Art-Net'), 0, 0x00, 0x50, 0, 14, 7, 0, 0x23, 0x01, 0x02, 0x00]);
      expect(a.length, 18 + 512);
      final cid = List<int>.generate(16, (i) => i);
      final s = sacnPacket(1, 9, 150, cid, 'EcoFrames Show Player', slots);
      expect(s.length, 638);
      expect(s.sublist(0, 16), [0x00, 0x10, 0x00, 0x00, ...ascii.encode('ASC-E1.17'), 0, 0, 0]);
      expect(s.sublist(16, 22), [0x72, 0x6E, 0, 0, 0, 4], reason: 'root flags and length 622, vector 4');
      expect(s.sublist(22, 38), cid);
      expect(s[108], 150, reason: 'the priority, above a desk\'s 100');
      expect([s[111], s[112], s[113], s[114]], [9, 0, 0, 1], reason: 'sequence, options, universe 1');
      expect(s.sublist(115, 125), [0x72, 0x0B, 0x02, 0xA1, 0, 0, 0, 1, 0x02, 0x01]);
      expect([s[125], s[126]], [0, 255], reason: 'start code, slot 1');
      expect(sacnPacket(1, 0, 150, cid, 's', slots, terminate: true)[112], 0x40);
      expect(sacnMulticast(0x0102), '239.255.1.2');
      expect(enttecPacket(slots).sublist(0, 6), [0x7E, 6, 0x01, 0x02, 0, 255]);
      expect(enttecPacket(slots).last, 0xE7);
    });
  });

  group('the sender', () {
    test('sACN to a receiver: frames while fading, the level reached, the keep-alive, terminated at the stop', () async {
      final (rx, got) = await _receiver();
      addTearDown(rx.close);
      final s = await DmxSender.start(DmxTarget(
        kind: 'sacn',
        channels: const [DmxChannel(address: 1)],
        host: '127.0.0.1',
        port: rx.port,
        cid: List<int>.filled(16, 1),
        keepAlive: const Duration(milliseconds: 300),
      ));
      await s.fadeTo(100, const Duration(milliseconds: 600));
      expect(s.level, 100);
      await _until(() => got.isNotEmpty && got.last[126] == 255);
      final during = got.length;
      expect(during, greaterThan(5), reason: 'about 35 frames a second while fading');
      expect(got.map((d) => d[126]).toList(), containsAllInOrder([255]));
      await _until(() => got.length >= during + 2, max: const Duration(seconds: 5));
      expect(got.length, greaterThanOrEqualTo(during + 2), reason: 'the keep-alive');
      await s.stop();
      await _until(() => got.any((d) => d[112] == 0x40));
      expect(got.where((d) => d[112] == 0x40).length, greaterThanOrEqualTo(1), reason: 'stream terminated');
    });

    test('Art-Net to a receiver; an ENTTEC Pro "port" that is a file', () async {
      final (rx, got) = await _receiver();
      addTearDown(rx.close);
      final a = await DmxSender.start(DmxTarget(kind: 'artnet', channels: const [DmxChannel(address: 2)], universe: 3, host: '127.0.0.1', port: rx.port));
      await a.fadeTo(40, const Duration(milliseconds: 300));
      // the fade's last frames may still be on their way (a busy PC): wait for the level reached
      await _until(() => got.isNotEmpty && got.last.length > 19 && got.last[19] == 102);
      expect(ascii.decode(got.last.sublist(0, 7)), 'Art-Net');
      expect(got.last[14], 3);
      expect(got.last[19], 102, reason: '40 % of 255 on channel 2');
      await a.stop();
      final dir = Directory.systemTemp.createTempSync('enttec');
      addTearDown(() => dir.deleteSync(recursive: true));
      final port = '${dir.path}${Platform.pathSeparator}COM-test';
      File(port).writeAsBytesSync(const []);
      final e = await DmxSender.start(DmxTarget(kind: 'enttec', channels: const [DmxChannel(address: 1)], serial: port));
      await e.fadeTo(100, const Duration(milliseconds: 200));
      await e.stop();
      final bytes = File(port).readAsBytesSync();
      expect(bytes.sublist(0, 4), [0x7E, 6, 0x01, 0x02]);
      expect(bytes.sublist(bytes.length - 518), [0x7E, 6, 0x01, 0x02, 0, 255, ...List<int>.filled(511, 0), 0xE7]);
    });
  });

  group('the routes', () {
    test('the OSC desk: one message per scene (cue numbers on Eos, ChamSys, grandMA3); a rehearsal to the test host', () async {
      final (rx, got) = await _receiver();
      addTearDown(rx.close);
      final c = _cfg({
        'via': 'osc_desk',
        'osc': {'address': '127.0.0.1', 'port': rx.port, 'desk': 'eos', 'scenes': {'film': 3, 'end': {'path': '/eos/macro/9/fire'}}},
      });
      final o = OscDeskLightsOutput(c);
      addTearDown(o.close);
      expect((await o.apply(LightsScene.film, 0, 8))['osc'], '/eos/cue/1/3/fire');
      expect((await o.apply(null, 100, 2))['osc'], '/eos/macro/9/fire', reason: 'LIGHTS UP fires the end scene');
      await _until(() => got.length == 2);
      expect(OscMessage.decode(got[0]).path, '/eos/cue/1/3/fire');
      expect(OscDesk.chamsys.messageFor(4).path, '/pb/4/go');
      expect(OscDesk.ma3.messageFor(4).args, ['Go+ Sequence 1 Cue 4']);
      await expectLater(o.apply(LightsScene.credits, 30, 10), throwsA(isA<LightsFailed>()));
      final rehearsal = OscDeskLightsOutput(_cfg({...c.json, 'rehearsal_host': '127.0.0.1', 'osc': {...(c.json['osc']! as Map<String, Object?>), 'address': '10.255.255.1'}}), rehearsal: true);
      addTearDown(rehearsal.close);
      expect((await rehearsal.apply(LightsScene.film, 0, 8))['to'], '127.0.0.1:${rx.port}');
    });

    group('HTTP lamps against a local server', () {
      late HttpServer server;
      final calls = <String>[];
      var answer = '{}';
      setUp(() async {
        calls.clear();
        answer = '{}';
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((r) async {
          final body = await utf8.decoder.bind(r).join();
          calls.add('${r.method} ${r.uri} ${r.headers.value('authorization') ?? r.headers.value('hue-application-key') ?? ''} $body'.trim());
          r.response
            ..headers.contentType = ContentType.json
            ..write(answer);
          await r.response.close();
        });
      });
      tearDown(() => server.close(force: true));

      test('Shelly Gen 2 and Gen 1; Home Assistant with its token; Hue CLIP v2 with its key; a rehearsal sends nothing', () async {
        final h = '127.0.0.1:${server.port}';
        final sh2 = HttpLightsOutput(_cfg({'via': 'shelly', 'shelly': {'devices': [{'host': h, 'id': 0}]}}));
        await sh2.apply(LightsScene.preShow, 40, 8);
        final sh1 = HttpLightsOutput(_cfg({'via': 'shelly', 'shelly': {'gen': 1, 'devices': [{'host': h, 'id': 1}]}}));
        await sh1.apply(LightsScene.film, 0, 8);
        final ha = HttpLightsOutput(_cfg({'via': 'home_assistant', 'home_assistant': {'url': 'http://$h/', 'entities': ['light.house']}}), secret: 'TOKEN');
        await ha.apply(LightsScene.end, 100, 5);
        await ha.apply(LightsScene.film, 0, 8);
        final hue = HttpLightsOutput(_cfg({'via': 'hue', 'hue': {'bridge': h, 'scheme': 'http', 'lights': ['a1']}}), secret: 'KEY');
        await hue.apply(LightsScene.credits, 30, 10);
        expect(calls, [
          'GET /rpc/Light.Set?id=0&on=true&brightness=40&transition_duration=8.0',
          'GET /light/1?turn=off&brightness=0&transition=8000',
          'POST /api/services/light/turn_on Bearer TOKEN {"entity_id":["light.house"],"brightness_pct":100,"transition":5.0}',
          'POST /api/services/light/turn_off Bearer TOKEN {"entity_id":["light.house"],"transition":8.0}',
          'PUT /clip/v2/resource/light/a1 KEY {"on":{"on":true},"dimming":{"brightness":30},"dynamics":{"duration":10000}}',
        ]);
        // The bridge refuses inside a 200 answer: a failure.
        answer = '{"errors":[{"description":"unauthorized user"}],"data":[]}';
        await expectLater(hue.apply(LightsScene.end, 100, 5), throwsA(isA<LightsFailed>().having((e) => e.msg.code, 'code', 'lights.http_failed')));
        final r = HttpLightsOutput(_cfg({'via': 'shelly', 'shelly': {'devices': [{'host': h, 'id': 0}]}}), rehearsal: true);
        final n = calls.length;
        expect((await r.apply(LightsScene.film, 0, 8))['rehearsal'], isTrue);
        expect(calls.length, n, reason: 'a rehearsal never touches the hall\'s lamps');
        for (final o in [sh2, sh1, ha, hue, r]) {
          await o.close();
        }
      });

      test('Hue pairing: the key after the link button; the bridge\'s refusal said', () async {
        final h = '127.0.0.1:${server.port}';
        answer = '[{"error":{"type":101,"address":"","description":"link button not pressed"}}]';
        await expectLater(huePair(h, scheme: 'http'),
            throwsA(isA<LightsFailed>().having((e) => e.msg.en, 'en', 'the bridge said: link button not pressed')));
        answer = '[{"success":{"username":"abcdef123","clientkey":"00"}}]';
        expect(await huePair(h, scheme: 'http'), 'abcdef123');
        expect(calls.last, 'POST /api  {"devicetype":"ecoframes_show_player#laptop","generateclientkey":true}');
      });
    });

    test('the kit\'s route is not available yet; a lamp that does not answer fails with the prompt', () async {
      await expectLater(KitLightsOutput().apply(LightsScene.film, 0, 8), throwsA(isA<LightsFailed>()));
      final dead = HttpLightsOutput(_cfg({'via': 'shelly', 'shelly': {'devices': [{'host': '127.0.0.1:9', 'id': 0}]}}));
      addTearDown(dead.close);
      await expectLater(dead.apply(LightsScene.film, 0, 8), throwsA(isA<LightsFailed>()));
    });
  });

  group('the rules', () {
    late List<(LightsScene?, int, double)> sent;
    late _Rec out;
    setUp(() {
      sent = [];
      out = _Rec(sent);
    });

    LightsEngine engine({bool fail = false}) => LightsEngine(
          config: _cfg({'via': 'sacn', 'fade_min_s': 4, 'channels': [{'address': 1}], 'scenes': {'film': {'level': 0, 'fade_s': 8}}}),
          output: out..fail = fail,
          minGap: const Duration(milliseconds: 50),
        );

    test('a scene with its fade, never under the minimum; LIGHTS UP latches and wins; released, cues go again', () async {
      final e = engine();
      expect((await e.cue(LightsScene.film)).ok, isTrue);
      await e.cue(LightsScene.credits);
      expect(sent, [(LightsScene.film, 0, 8.0), (LightsScene.credits, 30, 10.0)]);
      await e.cue(LightsScene.end, fadeS: 2);
      expect(sent.last.$3, 4, reason: 'never under the hall\'s minimum');
      final up = await e.lightsUp();
      expect([up.scene, up.level, e.held], [null, 100, true]);
      expect(sent.last, (null, 100, 2.0), reason: 'LIGHTS UP over about 2 s');
      final r = await e.cue(LightsScene.film);
      expect(r.refused?.code, 'lights.held');
      expect(sent.length, 4, reason: 'refused: nothing sent');
      e.release();
      expect((await e.cue(LightsScene.film)).ok, isTrue);
    });

    test('one cue a second at most; never end dark; the state again after a crash; a failure asks for the hand', () async {
      final e = engine();
      final t = Stopwatch()..start();
      await e.cue(LightsScene.walkIn);
      await e.cue(LightsScene.preShow);
      expect(t.elapsedMilliseconds, greaterThanOrEqualTo(45), reason: 'the second cue waited');
      await e.cue(LightsScene.film);
      expect((await e.endOfShow())!.scene, LightsScene.end);
      expect(await e.endOfShow(), isNull, reason: 'already up');
      expect(e.state, {'scene': 'end', 'level': 100, 'held': false});
      final again = engine();
      await again.reapply({'scene': 'film', 'level': 0, 'held': false});
      expect(sent.last, (LightsScene.film, 0, 8.0));
      final f = engine(fail: true);
      final r = await f.cue(LightsScene.film);
      expect(r.failed?.code, 'lights.dmx_failed');
      expect(f.lastFailure, isNotNull);
    });
  });

  test("the show's events set the scenes: walk-in, pre-show, film, intermission, end", () {
    const items = [
      ShowItem(id: 'f-pre1', film: '', kind: ItemKind.intermission, extra: {'from_template': {'template': 't', 'for': 'f', 'entry': 0}}),
      ShowItem(id: 'f-pre2', film: 'trailer.mkv', endAction: EndAction.next, extra: {'from_template': {'template': 't', 'for': 'f', 'entry': 1}}),
      ShowItem(id: 'f', film: 'f.mkv', endAction: EndAction.next),
      ShowItem(id: 'i', film: '', kind: ItemKind.intermission),
      ShowItem(id: 'g', film: 'g.mkv'),
    ];
    LightsScene? at(String type, int? i) => lightsSceneFor(ShowEvent(type, item: i), items);
    expect([
      at(ShowEvent.intermission, 0), at(ShowEvent.started, 1), at(ShowEvent.started, 2), at(ShowEvent.ended, 2), //
      at(ShowEvent.intermission, 3), at(ShowEvent.started, 4), at(ShowEvent.ended, 4), at(ShowEvent.stopped, null), at(ShowEvent.paused, 4),
    ], [
      LightsScene.walkIn, LightsScene.preShow, LightsScene.film, null, LightsScene.intermission, LightsScene.film, LightsScene.end,
      LightsScene.end, null,
    ]);
  });

  test('the pre-show check: set up, confirmed by the technician, tested here', () async {
    Venue v(Map<String, Object?> lights, {Map<String, Object?>? measured}) => VenueFile.fromJson({
          'format': 'ecoframes-venue', 'version': 1, 'id': 'hall', 'name': 'Hall', 'lights': lights, 'measured': ?measured, //
        });
    Future<CheckResult> run(Venue venue) async {
      final show = ShowFile.parse(jsonEncode({'format': 'ecoframes-show', 'version': 1, 'venue': 'hall', 'items': []}), venues: MemoryVenues([venue]));
      final r = await PreShowChecks(system: _Sys()).run(PreShowInput(show: show, now: DateTime.utc(2026, 10, 7, 15)));
      return r.firstWhere((x) => x.id == 'venue.lights');
    }

    expect((await run(v({'via': 'prompt'}))).status, CheckStatus.info);
    expect((await run(v({'via': 'sacn'}))).detail, 'through sacn: not set up (lights.channels)');
    expect((await run(v({'via': 'sacn', 'channels': [{'address': 1}]}))).detail, contains('has not confirmed'));
    expect((await run(v({'via': 'sacn', 'channels': [{'address': 1}], 'house_confirmed': '2026-10-06'}))).detail,
        'through sacn: not tested in this hall yet');
    final ok = await run(v({'via': 'sacn', 'channels': [{'address': 1}], 'house_confirmed': '2026-10-06', 'cable_confirmed': '2026-10-06'},
        measured: {'lights': '2026-10-07'}));
    expect([ok.status, ok.detail], [CheckStatus.pass, 'through sacn: tested on 2026-10-07; house channels confirmed on 2026-10-06; cable test on 2026-10-06']);
  });
}

class _Rec implements LightsOutput {
  _Rec(this.sent);

  final List<(LightsScene?, int, double)> sent;
  bool fail = false;

  @override
  bool get byHand => false;

  @override
  Future<Map<String, Object?>> apply(LightsScene? scene, int level, double fadeS) async {
    if (fail) throw LightsFailed(const Msg('lights.dmx_failed', 'sacn: no network'));
    sent.add((scene, level, fadeS));
    return {'level': level};
  }

  @override
  Future<void> close() async {}
}

class _Sys implements SystemProbe {
  @override
  String os = 'linux';
  @override
  Duration localOffset = const Duration(hours: 3);
  @override
  Future<PowerSetting?> power(PowerKey key) async => null;
  @override
  Future<bool?> hasLid() async => null;
  @override
  Future<PowerPlans?> powerPlans() async => null;
  @override
  Future<Map<String, String>?> registry(String key) async => null;
  @override
  Future<NotificationState?> notificationState() async => null;
  @override
  Future<List<DisplayInfo>> displays() async => const [];
  @override
  Future<List<AudioEndpoint>> audioEndpoints() async => const [];
}
