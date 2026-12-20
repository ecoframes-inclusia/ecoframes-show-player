// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// PJLink class 1 (P6, the design notes of the player "Projector") against the small projector of
/// pjlink_sim.dart: the greeting with and without a password, a wrong or missing password, ERR3
/// while warming up, the cool-down, AV mute, the inputs, the lamps, ERST, and the timeouts.
library;

import 'dart:async';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'load_wait.dart' show loadTimeout;

void main() {
  late PjlinkSimulator sim;
  const fast = Duration(milliseconds: 300);

  PjlinkClient client({String? password, Duration timeout = const Duration(seconds: 2)}) =>
      PjlinkClient('127.0.0.1', port: sim.port, password: password, timeout: timeout);

  Future<void> until(bool Function() ok, {Duration within = loadTimeout}) async {
    final end = DateTime.now().add(within);
    while (!ok()) {
      if (DateTime.now().isAfter(end)) fail('condition not met within $within');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  setUp(() async {
    sim = PjlinkSimulator(warmUp: fast, coolDown: fast);
    await sim.start();
  });
  tearDown(() => sim.stop());

  group('the answers in types', () {
    test('power, AV mute, inputs, lamps, ERST', () {
      expect(ProjectorPower.fromCode('3'), ProjectorPower.warming);
      expect(ProjectorPower.fromCode('9'), isNull);
      expect(AvMute.parse('11'), const AvMute(video: true, audio: false));
      expect(AvMute.parse('21'), const AvMute(video: false, audio: true));
      expect(AvMute.parse('31')!.any, isTrue);
      expect(AvMute.parse('30')!.any, isFalse);
      expect(AvMute.parse('41'), isNull);
      expect(PjlinkInput.parse('31')!.label, 'DIGITAL 1');
      expect(PjlinkInput.parse('12')!.label, 'RGB 2');
      expect(PjlinkInput.parse('52')!.label, 'NETWORK 2');
      expect(PjlinkInput.parse('61'), isNull);
      expect(PjlinkInput.parseList('11 31 32').map((i) => i.code), ['11', '31', '32']);
      expect(PjlinkLamp.parseList('1200 1'), [const PjlinkLamp(hours: 1200, on: true)]);
      expect(PjlinkLamp.parseList('1200 1 300 0')!.last, const PjlinkLamp(hours: 300, on: false));
      expect(PjlinkLamp.parseList('1200'), isNull);
      final e = PjlinkErrors.parse('020001')!;
      expect(e.of(ProjectorPart.lamp), PartStatus.error);
      expect(e.warnings, [ProjectorPart.other]);
      expect(e.errors, [ProjectorPart.lamp]);
      expect(PjlinkErrors.parse('000000')!.allOk, isTrue);
      expect(PjlinkErrors.parse('00000'), isNull);
    });

    test('the digest is md5(random + password) in lower-case hex', () {
      // The JBMIA specification's own example.
      expect(PjlinkClient.digest('498e4a67', 'JBMIAProjectorLink'), '5d8409bc1c3fa39749434aa3a5c38682');
    });
  });

  test('no password: several commands on one connection', () async {
    final r = await client().run([PjlinkCommand.power, PjlinkCommand.projectorClass, PjlinkCommand.projectorName]);
    expect(r.map((x) => x.answer), ['0', '1', 'Hall 1']);
    expect(sim.connections, 1);
    expect(sim.commands, ['%1POWR ?', '%1CLSS ?', '%1NAME ?']);
  });

  test('with a password: only its digest travels, on the first command', () async {
    sim.password = 'secret12';
    final r = await client(password: 'secret12').run([PjlinkCommand.power, PjlinkCommand.inputs]);
    expect(r.map((x) => x.answer), ['0', '11 31 32']);
    expect(sim.commands, ['%1POWR ?', '%1INST ?']);
    expect(sim.raw.toString(), isNot(contains('secret12')));
    expect(sim.raw.toString(), contains('%1POWR ?'));
  });

  test('a wrong password: PJLINK ERRA -> auth_failed', () async {
    sim.password = 'secret12';
    await expectLater(
        client(password: 'wrong').run([PjlinkCommand.power]),
        throwsA(isA<PjlinkException>()
            .having((e) => e.msg.code, 'code', 'projector.auth_failed')
            .having((e) => e.msg.en, 'en', isNot(contains('wrong')))));
  });

  test('a password the show file does not have: password_needed', () async {
    sim.password = 'secret12';
    await expectLater(client().run([PjlinkCommand.power]),
        throwsA(isA<PjlinkException>().having((e) => e.msg.code, 'code', 'projector.password_needed')));
    expect(sim.commands, isEmpty);
  });

  test('power on: warming (3), ERR3 for AV mute and input meanwhile, then on (1)', () async {
    final c = client();
    expect((await c.send(PjlinkCommand.powerSet(true))).answer, 'OK');
    expect(sim.power, ProjectorPower.warming);
    final during = await c.run([PjlinkCommand.power, PjlinkCommand.avMuteSet(true), PjlinkCommand.inputSet('32')]);
    expect(during[0].answer, '3');
    expect(during[1].error, 3);
    expect(during[1].problem!.code, 'projector.err3');
    expect(during[1].problem!.args['command'], '%1AVMT 31');
    expect(during[2].error, 3);
    await until(() => sim.power == ProjectorPower.on);
    final after = await c.run([PjlinkCommand.power, PjlinkCommand.lamp]);
    expect(after.map((x) => x.answer), ['1', '1234 1']);
  });

  test('power off: cooling (2), POWR 1 meanwhile is ERR3, then off (0)', () async {
    sim.setPower(ProjectorPower.on);
    final c = client();
    expect((await c.send(PjlinkCommand.powerSet(false))).answer, 'OK');
    final during = await c.run([PjlinkCommand.power, PjlinkCommand.powerSet(true)]);
    expect(during[0].answer, '2');
    expect(during[1].error, 3);
    await until(() => sim.power == ProjectorPower.off);
    expect((await c.send(PjlinkCommand.power)).answer, '0');
  });

  test('AV mute on and off; input set and read', () async {
    sim.setPower(ProjectorPower.on);
    final c = client();
    expect((await c.send(PjlinkCommand.avMuteSet(true))).answer, 'OK');
    expect(AvMute.parse((await c.send(PjlinkCommand.avMute)).value!), const AvMute(video: true, audio: true));
    expect((await c.send(PjlinkCommand.avMuteSet(false))).answer, 'OK');
    expect(AvMute.parse((await c.send(PjlinkCommand.avMute)).value!)!.any, isFalse);
    expect((await c.send(PjlinkCommand.inputSet('32'))).answer, 'OK');
    expect(PjlinkInput.parse((await c.send(PjlinkCommand.input)).value!)!.label, 'DIGITAL 2');
    final bad = await c.send(PjlinkCommand.inputSet('51'));
    expect(bad.error, 2);
    expect(bad.problem!.code, 'projector.err2');
  });

  test('no lamp (a laser): ERR1; an unknown command: ERR1; ERST', () async {
    sim
      ..lampHours = null
      ..errors = '000200';
    final r = await client().run([PjlinkCommand.lamp, const PjlinkCommand('ABCD', '?'), PjlinkCommand.errors]);
    expect(r[0].error, 1);
    expect(r[1].problem!.code, 'projector.err1');
    expect(PjlinkErrors.parse(r[2].value!)!.errors, [ProjectorPart.cover]);
  });

  test('a projector that never greets: timeout within the time given', () async {
    sim.silent = true;
    final sw = Stopwatch()..start();
    await expectLater(client(timeout: const Duration(milliseconds: 400)).run([PjlinkCommand.power]),
        throwsA(isA<PjlinkException>().having((e) => e.msg.code, 'code', 'projector.timeout').having(
            (e) => e.msg.args['step'], 'step', 'greeting')));
    expect(sw.elapsedMilliseconds, lessThan(1500));
  });

  test('a projector that greets but never answers: timeout', () async {
    sim.silentAnswers = true;
    final sw = Stopwatch()..start();
    await expectLater(client(timeout: const Duration(milliseconds: 400)).run([PjlinkCommand.power]),
        throwsA(isA<PjlinkException>().having((e) => e.msg.args['step'], 'step', 'answer to %1POWR ?')));
    expect(sw.elapsedMilliseconds, lessThan(1500));
  });

  test('a connection closed after the greeting: closed', () async {
    sim.closeAfterGreeting = true;
    await expectLater(client().run([PjlinkCommand.power]),
        throwsA(isA<PjlinkException>().having((e) => e.msg.code, 'code', 'projector.closed')));
  });

  test('nothing listens on the port: refused (or a timeout), within the time given', () async {
    final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = s.port;
    await s.close();
    final sw = Stopwatch()..start();
    await expectLater(
        PjlinkClient('127.0.0.1', port: port, timeout: const Duration(seconds: 1)).run([PjlinkCommand.power]),
        throwsA(isA<PjlinkException>()
            .having((e) => e.msg.code, 'code', anyOf('projector.refused', 'projector.timeout', 'projector.unreachable'))));
    expect(sw.elapsedMilliseconds, lessThan(4000));
  });

  test('the client never shows its password', () {
    final c = PjlinkClient('10.0.0.5', password: 'topsecret');
    expect(c.toString(), isNot(contains('topsecret')));
    expect(c.hasPassword, isTrue);
  });
}
