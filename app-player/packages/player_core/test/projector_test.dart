// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The projector's control (P6, the design notes of the player "Projector"): polling against the PJLink
/// simulator, faster while it warms up, commands held back while a film is loaded unless the
/// operator confirmed them, the exchanges without the password, and the pre-roll rule.
library;

import 'dart:async';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'load_wait.dart' show loadTimeout;

void main() {
  late PjlinkSimulator sim;
  late ProjectorControl pc;
  final logged = <Map<String, Object?>>[];
  var film = false;

  Future<void> until(bool Function() ok, {Duration within = loadTimeout}) async {
    final end = DateTime.now().add(within);
    while (!ok()) {
      if (DateTime.now().isAfter(end)) fail('condition not met within $within');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  ProjectorControl control({String? password, Duration poll = const Duration(seconds: 10)}) => ProjectorControl(
        PjlinkClient('127.0.0.1', port: sim.port, password: password, timeout: const Duration(milliseconds: 800)),
        pollInterval: poll,
        fastInterval: const Duration(milliseconds: 100),
        filmLoaded: () => film,
        log: (type, data) {
          expect(type, 'projector');
          logged.add(data);
        },
      );

  setUp(() async {
    logged.clear();
    film = false;
    sim = PjlinkSimulator(warmUp: const Duration(milliseconds: 400), coolDown: const Duration(milliseconds: 400));
    await sim.start();
  });
  tearDown(() async {
    await pc.stop();
    await sim.stop();
  });

  test('the first poll reads the state and the projector\'s name, inputs and class', () async {
    sim.setPower(ProjectorPower.on);
    pc = control()..start();
    expect(pc.view.connecting, isTrue);
    await until(() => pc.view.online);
    final v = pc.view;
    expect(v.power, ProjectorPower.on);
    expect(v.avMute, const AvMute(video: false, audio: false));
    expect(v.input!.label, 'DIGITAL 1');
    expect(v.inputs.map((i) => i.code), ['11', '31', '32']);
    expect(v.lamps, [const PjlinkLamp(hours: 1234, on: true)]);
    expect(v.errors!.allOk, isTrue);
    expect((v.name, v.maker, v.model, v.projectorClass), ('Hall 1', 'EcoFrames', 'PJLink simulator', '1'));
    expect(v.lastProblem, isNull);
    // The second poll does not ask for the name again.
    final n = sim.commands.length;
    await pc.poll();
    expect(sim.commands.skip(n), ['%1POWR ?', '%1AVMT ?', '%1INPT ?', '%1ERST ?', '%1LAMP ?']);
  });

  test('0.49.0: a class 2 projector names its inputs (INNM: the EB-L530U says HDMI1 for 32), asked once', () async {
    await sim.stop();
    sim = PjlinkSimulator(
        warmUp: const Duration(milliseconds: 400),
        coolDown: const Duration(milliseconds: 400),
        inputs: const ['11', '12', '32', '33', '41', '52', '56', '57', '58'],
        input: '32',
        inputNames: const {'11': 'Computer', '32': 'HDMI1', '33': 'HDMI2', '52': 'LAN'});
    await sim.start();
    sim.setPower(ProjectorPower.on);
    pc = control()..start();
    await until(() => pc.view.online && pc.view.inputNames.isNotEmpty);
    expect(pc.view.projectorClass, '2');
    expect(pc.view.inputNames['32'], 'HDMI1');
    expect(pc.view.inputNames.containsKey('41'), isFalse, reason: 'ERR2: no name, the class 1 words stay');
    expect(sim.commands, contains('%2INNM ?32'));
    final n = sim.commands.length;
    await pc.poll();
    expect(sim.commands.skip(n).where((c) => c.startsWith('%2')), isEmpty, reason: 'once, with the other information');
  });

  test('standby: the input is not known (ERR3), a laser has no lamp hours (ERR1)', () async {
    sim.lampHours = null;
    pc = control()..start();
    await until(() => pc.view.online);
    expect(pc.view.power, ProjectorPower.off);
    expect(pc.view.input, isNull);
    expect(pc.view.lamps, isEmpty);
    expect(pc.view.lastProblem, isNull);
  });

  test('power on: the answer, warming polled fast, then on; every step in the log', () async {
    pc = control()..start();
    await until(() => pc.view.online);
    final ex = await pc.powerOn();
    expect(ex.ok, isTrue);
    expect(ex.command, '%1POWR 1');
    expect(ex.answer, 'OK');
    expect(pc.view.exchanges.single.answer, 'OK');
    await until(() => pc.view.power == ProjectorPower.warming);
    // With a 10 s poll interval only the fast polls see it come on within the warm-up + a little
    // (8 s: still short of the next slow poll, and room for a loaded PC; P11m).
    await until(() => pc.view.power == ProjectorPower.on, within: const Duration(seconds: 8));
    expect(logged.where((l) => l['command'] == '%1POWR 1' && l['answer'] == 'OK'), hasLength(1));
    expect(logged.where((l) => l['power'] == 'warming'), isNotEmpty);
    expect(logged.where((l) => l['power'] == 'on'), isNotEmpty);
  });

  test('ERR3 while warming up is the exchange\'s answer and the view\'s problem', () async {
    pc = control()..start();
    await until(() => pc.view.online);
    await pc.powerOn();
    final ex = await pc.avMute(true);
    expect(ex.answer, 'ERR3');
    expect(ex.problem!.code, 'projector.err3');
    expect(pc.view.lastProblem!.code, 'projector.err3');
    expect(logged.last['code'], 'projector.err3');
  });

  test('a film is loaded: a command is held back unless confirmed; queries still go', () async {
    sim.setPower(ProjectorPower.on);
    pc = control()..start();
    await until(() => pc.view.online);
    film = true;
    final held = await pc.avMute(true);
    expect(held.sent, isFalse);
    expect(held.problem!.code, 'projector.film_confirm');
    expect(sim.commands, isNot(contains('%1AVMT 31')));
    expect(logged.last['sent'], isFalse);
    await pc.poll(); // a query is fine
    final done = await pc.avMute(true, confirmed: true);
    expect(done.ok, isTrue);
    expect(sim.videoMuted, isTrue);
    await until(() => pc.view.avMute?.video == true);
  });

  test('a wrong password: offline with auth_failed, never the password in a view or the log', () async {
    sim.password = 'right123';
    pc = control(password: 'wrong456')..start();
    await until(() => !pc.view.connecting);
    expect(pc.view.online, isFalse);
    expect(pc.view.lastProblem!.code, 'projector.auth_failed');
    expect(pc.view.offlineSince, isNotNull);
    expect(logged.single, {'online': false, 'code': 'projector.auth_failed', 'host': '127.0.0.1'});
    final ex = await pc.powerOn();
    expect(ex.problem!.code, 'projector.auth_failed');
    expect('$logged ${pc.view.exchanges.map((e) => e.toLog())}', isNot(contains('wrong456')));
    expect('$logged', isNot(contains('right123')));
  });

  test('right password: online; offline when the projector stops answering, and back', () async {
    sim.password = 'right123';
    pc = control(password: 'right123', poll: const Duration(milliseconds: 200))..start();
    await until(() => pc.view.online);
    sim.silent = true;
    await until(() => !pc.view.online);
    expect(pc.view.lastProblem!.code, 'projector.timeout');
    sim.silent = false;
    await until(() => pc.view.online);
    expect(pc.view.lastProblem, isNull);
    expect(logged.map((l) => l['online']).whereType<bool>(), [false, true]);
  });

  test('the exchanges keep the last ones only', () async {
    sim.setPower(ProjectorPower.on);
    pc = ProjectorControl(PjlinkClient('127.0.0.1', port: sim.port), maxExchanges: 3);
    for (final c in ['11', '31', '32', '31']) {
      await pc.setInput(c);
    }
    expect(pc.view.exchanges.map((e) => e.command), ['%1INPT 31', '%1INPT 32', '%1INPT 31']);
    expect(() => pc.setInput('99'), throwsArgumentError);
  });

  group('the pre-roll rule', () {
    setUp(() => pc = ProjectorControl(PjlinkClient('127.0.0.1')));
    const base = ProjectorView(configured: true, host: '10.0.0.5', online: true, power: ProjectorPower.on,
        avMute: AvMute(video: false, audio: false), errors: PjlinkErrors.none);
    ProjectorView v({ProjectorPower? power, AvMute? mute, bool online = true, bool powerOnAtArm = false, String? errors}) =>
        ProjectorView(
          configured: true,
          host: '10.0.0.5',
          online: online,
          power: power ?? ProjectorPower.on,
          avMute: mute ?? const AvMute(video: false, audio: false),
          errors: errors == null ? PjlinkErrors.none : PjlinkErrors.parse(errors),
          powerOnAtArm: powerOnAtArm,
        );
    List<String> codes(PrerollAdvice a) => [for (final Msg m in a.banners) m.code];

    test('nothing armed, not configured, all well: nothing', () {
      final r = ProjectorPreroll();
      expect(r.check(v(power: ProjectorPower.off), armedStart: null).banners, isEmpty);
      expect(r.check(ProjectorView.notConfigured, armedStart: 'a').banners, isEmpty);
      expect(r.check(base, armedStart: 'a').banners, isEmpty);
      expect(r.check(base, armedStart: 'a').powerOn, isFalse);
    });

    test('off, cooling, warming, muted, offline, an error', () {
      final r = ProjectorPreroll();
      expect(codes(r.check(v(power: ProjectorPower.off), armedStart: 'a')), ['projector.preroll_off']);
      expect(codes(r.check(v(power: ProjectorPower.cooling), armedStart: 'a')), ['projector.preroll_cooling']);
      expect(codes(r.check(v(power: ProjectorPower.warming), armedStart: 'a')), ['projector.preroll_warming']);
      final muted = r.check(v(mute: const AvMute(video: true, audio: true)), armedStart: 'a', title: 'Film');
      expect(codes(muted), ['projector.preroll_muted']);
      expect(muted.banners.single.args, containsPair('title', 'Film'));
      expect(muted.banners.single.args['video'], isTrue);
      expect(codes(r.check(v(online: false), armedStart: 'a')), ['projector.preroll_offline']);
      final err = r.check(v(errors: '020000'), armedStart: 'a');
      expect(codes(err), ['projector.preroll_error']);
      expect(err.banners.single.args['parts'], ['lamp']);
      expect(r.check(v(errors: '010000'), armedStart: 'a').banners, isEmpty, reason: 'a warning is not a banner');
    });

    test('never powers on unless the show file says so', () {
      final r = ProjectorPreroll();
      for (var i = 0; i < 3; i++) {
        expect(r.check(v(power: ProjectorPower.off), armedStart: 'a').powerOn, isFalse);
      }
    });

    test('power_on_at_arm: once per armed start, only when off (not while cooling)', () {
      final r = ProjectorPreroll();
      expect(r.check(v(power: ProjectorPower.cooling, powerOnAtArm: true), armedStart: 'a').powerOn, isFalse);
      final first = r.check(v(power: ProjectorPower.off, powerOnAtArm: true), armedStart: 'a');
      expect(first.powerOn, isTrue);
      expect(codes(first), ['projector.preroll_powering']);
      // Still off (it refused): not again for this start, the banner says turn it on.
      final again = r.check(v(power: ProjectorPower.off, powerOnAtArm: true), armedStart: 'a');
      expect(again.powerOn, isFalse);
      expect(codes(again), ['projector.preroll_off']);
      // The next start may.
      expect(r.check(v(power: ProjectorPower.off, powerOnAtArm: true), armedStart: 'b').powerOn, isTrue);
      // Disarmed and armed again: a new arming.
      r.check(v(power: ProjectorPower.off, powerOnAtArm: true), armedStart: null);
      expect(r.check(v(power: ProjectorPower.off, powerOnAtArm: true), armedStart: 'b').powerOn, isTrue);
      // Offline: never.
      final r2 = ProjectorPreroll();
      expect(r2.check(v(power: ProjectorPower.off, online: false, powerOnAtArm: true), armedStart: 'a').powerOn, isFalse);
    });

    test('ProjectorControl.forConfig carries power_on_at_arm and the timings', () {
      final c = ProjectorControl.forConfig(const PjlinkConfig(host: '10.0.0.5', powerOnAtArm: true, timeoutMs: 1500, pollS: 30));
      expect(c.view.powerOnAtArm, isTrue);
      expect(c.view.configured, isTrue);
      expect(c.client.timeout, const Duration(milliseconds: 1500));
      expect(c.pollInterval, const Duration(seconds: 30));
      unawaited(c.stop());
    });
  });
}
