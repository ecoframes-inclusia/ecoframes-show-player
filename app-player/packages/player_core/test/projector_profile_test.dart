// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// 0.49.0 (P15, item 27): projector profiles as data files: every shipped file reads; a bad file disables only itself
// with a problem naming the file and the line; the library prefers this laptop's import; the engines (PJLink through
// the simulator, text and bytes through fake projectors on 127.0.0.1) and Test each function with its report.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

const _shipped = '../../projectors';

/// A fake projector on 127.0.0.1: [answer] gets each received chunk (the socket's text) and returns the reply.
class _FakeTcp {
  _FakeTcp(this.answer, {this.greeting});
  final List<int>? Function(List<int> data, List<int> all) answer;
  final List<int>? greeting;
  late ServerSocket server;
  final received = <int>[];
  int get port => server.port;

  Future<void> start() async {
    server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((s) {
      if (greeting != null) s.add(greeting!);
      s.listen((d) {
        received.addAll(d);
        final r = answer(d, received);
        if (r != null) s.add(r);
      }, onError: (_) {});
    });
  }

  Future<void> stop() => server.close();
}

String _profile(Map<String, Object?> over) => const JsonEncoder.withIndent('  ').convert({
      'format': 'inclusia-projector-profile',
      'formatVersion': 1,
      'id': 'test-one',
      'maker': 'Acme',
      'connections': [
        {'id': 'pjlink', 'engine': 'pjlink', 'port': 4352},
      ],
      'functions': {'power.state': {'via': 'pjlink'}},
      ...over,
    });

void main() {
  group('the shipped files', () {
    test('every file reads with no problem; the makers of item 27b are there', () {
      final lib = ProjectorLibrary(shippedDir: _shipped)..reload();
      expect(lib.problems, isEmpty, reason: lib.problems.join('\n'));
      final ids = [for (final p in lib.profiles) p.id];
      expect(ids, containsAll(['pjlink-generic', 'epson-eb-l530u', 'epson-escvp21', 'nec-pa-pv', 'panasonic-ntcontrol', 'sony-adcp', 'benq-lu-lk', 'optoma-zu', 'christie-hs', 'barco-pjlink']));
      expect(lib.profiles.where((p) => p.tested), isEmpty, reason: 'none tested on a real projector yet');
      for (final p in lib.profiles) {
        for (final f in p.functions.keys) {
          expect(profileFunctions, contains(f));
        }
      }
    });

    test("our EB-L530U is matched by PJLink and by its HDMI display; an unknown projector gets the generic one", () {
      final lib = ProjectorLibrary(shippedDir: _shipped)..reload();
      expect(lib.match(inf1: 'EPSON', inf2: 'EPSON L530U')!.id, 'epson-eb-l530u');
      expect(lib.match(edidMaker: 'SEC', edidName: 'EPSON PJ')!.maker, 'Epson');
      expect(lib.match(inf1: 'EPSON', inf2: 'EPSON L790U')!.id, 'epson-escvp21');
      expect(lib.match(inf1: 'NEC', inf2: 'NP-PA1004UL')!.id, 'nec-pa-pv');
      expect(lib.match(inf1: 'Acme', inf2: 'X1')!.id, 'pjlink-generic');
      expect(lib.edidCodes['SEC'], 'epson');
    });

    test('how to fix it when no projector answers: the Epson settings (Standby Mode = Communication On)', () {
      final lib = ProjectorLibrary(shippedDir: _shipped)..reload();
      final fixes = lib.fixesFor(edidMaker: 'SEC', edidName: 'EPSON PJ');
      expect(fixes.map((m) => m.en), contains('Epson: Management > Operation > Standby Mode = Communication On'));
      expect(lib.fixesFor(inf1: 'Acme'), isEmpty, reason: 'the generic profile gives no model advice');
    });
  });

  group('a bad file disables only itself, naming the file and the line', () {
    test('not JSON: the line of the mistake', () {
      final r = parseProfileFile('broken.json', '{\n  "format": "inclusia-projector-profile",\n  "id": oops\n}');
      expect(r.profiles, isEmpty);
      expect(r.problems.single.file, 'broken.json');
      expect(r.problems.single.line, 3);
    });

    test('an engine this Show Player does not have: the line of "engine"', () {
      final text = _profile({
        'connections': [
          {'id': 'pulse', 'engine': 'jsonrpc', 'port': 9090},
        ],
        'functions': {'power.state': {'via': 'pulse'}},
      });
      final r = parseProfileFile('barco.json', text);
      expect(r.profiles, isEmpty);
      final p = r.problems.firstWhere((p) => p.msg.code == 'projector_profile.engine_later');
      expect(p.line, text.split('\n').indexWhere((l) => l.contains('"engine"')) + 1);
      expect(p.en, startsWith('barco.json line '));
      expect(p.en, contains('needs a newer Show Player'));
    });

    test('a function not in the fixed list, a via naming no connection, a pattern that is not one', () {
      final r = parseProfileFile('x.json', _profile({
        'functions': {
          'make.coffee': {'via': 'pjlink'},
          'power.on': {'via': 'nowhere'},
          'model': {'via': 'pjlink', 'expect': '(['},
        },
      }));
      expect(r.profiles, isEmpty);
      expect({for (final p in r.problems) p.msg.code}, containsAll(['projector_profile.function', 'projector_profile.via', 'projector_profile.pattern']));
      expect(r.problems.every((p) => p.line > 1), isTrue);
    });

    test('a newer format version: refused with a reason', () {
      final r = parseProfileFile('new.json', _profile({'formatVersion': 2}));
      expect(r.problems.single.msg.code, 'projector_profile.version');
    });

    test('a pack: the good profiles load, the bad one names its line', () {
      final good = jsonDecode(_profile({'id': 'good'}));
      final bad = jsonDecode(_profile({'id': 'bad', 'connections': 'none'}));
      final text = const JsonEncoder.withIndent('  ').convert({'format': 'inclusia-projector-pack', 'formatVersion': 1, 'profiles': [good, bad]});
      final r = parseProfileFile('pack.json', text);
      expect([for (final p in r.profiles) p.id], ['good']);
      final badAt = text.split('\n').indexWhere((l) => l.contains('"bad"'));
      expect(r.problems, isNotEmpty);
      expect(r.problems.every((p) => p.line > badAt), isTrue, reason: r.problems.join('; '));
    });

    test('unknown keys are kept', () {
      final r = parseProfileFile('x.json', _profile({'futureKey': {'a': 1}}));
      expect(r.profiles.single.json['futureKey'], {'a': 1});
    });

    test('the library: one bad file, the others load; an import wins over a shipped profile with the same id', () {
      final tmp = Directory.systemTemp.createTempSync('profiles_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final shipped = Directory('${tmp.path}/shipped')..createSync();
      final user = Directory('${tmp.path}/user');
      File('${shipped.path}/a.json').writeAsStringSync(_profile({'id': 'acme-x', 'maker': 'Acme shipped'}));
      File('${shipped.path}/b.json').writeAsStringSync('{ not json');
      final lib = ProjectorLibrary(shippedDir: shipped.path, userDir: user.path)..reload();
      expect([for (final p in lib.profiles) p.id], ['acme-x']);
      expect(lib.problems.single.file, 'b.json');
      final pack = File('${tmp.path}/venue-pack.json')
        ..writeAsStringSync(jsonEncode({'format': 'inclusia-projector-pack', 'formatVersion': 1, 'profiles': [jsonDecode(_profile({'id': 'acme-x', 'maker': 'Acme imported'}))]}));
      final r = lib.import(pack.path);
      expect(r.profiles.single.id, 'acme-x');
      expect(File('${user.path}/venue-pack.json').existsSync(), isTrue, reason: 'kept per laptop in the user folder');
      expect(lib.byId('acme-x')!.maker, 'Acme imported');
      expect(lib.byId('acme-x')!.user, isTrue);
    });
  });

  group('the engines', () {
    test('bytes: the named checksums (NEC sum8, Barco without the first byte), hex, decode', () {
      expect(hexOf(buildBytes('hex:02 00 00 00 00 {cks}', checksum: 'sum8')), '02 00 00 00 00 02');
      expect(hexOf(buildBytes('hex:00 85 00 00 01 04 {cks}', checksum: 'sum8')), '00 85 00 00 01 04 8a');
      expect(hexOf(buildBytes('hex:02 03 00 00 02 01 {code} {cks}', checksum: 'sum8', code: 'A1')), '02 03 00 00 02 01 a1 a9');
      expect(hexOf(buildBytes('hex:FE 00 76 {cks} FF', checksum: 'sum8-skip1')), 'fe 00 76 76 ff');
      expect(decodeHex('e8 03 00 00', 'u32le'), '1000');
      expect(decodeHex('03 e8', 'u16be'), '1000');
    });

    test('PJLink through the simulator: Test each function of the generic profile, power left out', () async {
      final sim = PjlinkSimulator(power: ProjectorPower.on, inputs: const ['31', '32'], input: '32');
      await sim.start();
      addTearDown(sim.stop);
      final lib = ProjectorLibrary(shippedDir: _shipped)..reload();
      final runner = ProfileRunner(lib.byId('pjlink-generic')!, '127.0.0.1', portOverride: {'pjlink': sim.port});
      final results = await testProfileFunctions(runner);
      final by = {for (final r in results) r.function: r};
      expect(by['power.state']!.word, 'on');
      expect(by['mute.av.on']!.ok, isTrue);
      expect(by['mute.av.off']!.ok, isTrue);
      expect(sim.videoMuted, isFalse, reason: 'mute on, then off');
      expect(by['input.select']!.sent, '%1INPT 32', reason: 'the input it already shows');
      expect(by['power.off']!.outcome, FunctionOutcome.skipped);
      expect(sim.power, ProjectorPower.on);
      expect(by['temperature']!.outcome, FunctionOutcome.unsupported);
      expect(by['hours.light']!.answer, '1234 1');
      final report = profileTestReport(runner.profile, '127.0.0.1', results, at: DateTime.utc(2026, 10, 28, 18));
      expect(report, contains('pjlink-generic'));
      expect(report, contains('power.off'));
      expect(report, contains('SKIPPED'));
    });

    test('a film loaded: the test only asks', () async {
      final sim = PjlinkSimulator(power: ProjectorPower.on);
      await sim.start();
      addTearDown(sim.stop);
      final lib = ProjectorLibrary(shippedDir: _shipped)..reload();
      final runner = ProfileRunner(lib.byId('pjlink-generic')!, '127.0.0.1', portOverride: {'pjlink': sim.port});
      final results = await testProfileFunctions(runner, plan: const ProfileTestPlan(filmLoaded: true));
      expect(sim.commands.where((c) => !c.endsWith('?')), isEmpty);
      expect(results.where((r) => r.function == 'mute.av.on').single.outcome, FunctionOutcome.skipped);
    });

    test("text: the Epson profile's ESC/VP.net hello, PWR? -> 01 = on, ERR answered as an error", () async {
      var hello = false;
      final fake = _FakeTcp((d, all) {
        if (!hello) {
          if (all.length < 16) return null;
          hello = true;
          expect(latin1.decode(all.sublist(0, 10)), 'ESC/VP.net');
          return [...latin1.encode('ESC/VP.net'), 0x10, 0x03, 0, 0, 0x20, 0];
        }
        final cmd = latin1.decode(d).trim();
        return latin1.encode(switch (cmd) { 'PWR?' => 'PWR=01\r:', 'LAMP?' => 'LAMP=574\r:', _ => 'ERR\r:' });
      });
      await fake.start();
      addTearDown(fake.stop);
      final lib = ProjectorLibrary(shippedDir: _shipped)..reload();
      final runner = ProfileRunner(lib.byId('epson-eb-l530u')!, '127.0.0.1', portOverride: {'escvp': fake.port});
      final p = await runner('power.state');
      expect(p.word, 'on');
      expect(p.confirmed, isFalse, reason: 'marked not checked against the document');
      hello = false;
      expect((await runner('hours.light')).value, '574');
      hello = false;
      final e = await runner('errors');
      expect(e.outcome, FunctionOutcome.error);
    });

    test('text: a wrong ESC/VP.net password is said so; the password travels only in the hello', () async {
      final fake = _FakeTcp((d, all) => all.length >= 34 ? [...latin1.encode('ESC/VP.net'), 0x10, 0x03, 0, 0, 0x43, 0] : null);
      await fake.start();
      addTearDown(fake.stop);
      final lib = ProjectorLibrary(shippedDir: _shipped)..reload();
      final r = await ProfileRunner(lib.byId('epson-eb-l530u')!, '127.0.0.1', password: 'pw', portOverride: {'escvp': fake.port})('power.state');
      expect(r.outcome, FunctionOutcome.failed);
      expect(r.problem!.code, 'projector_test.password_wrong');
      expect(r.sent, 'PWR?');
    });

    test('text: NTCONTROL with a password: md5(user:password:random) in front of the command', () async {
      final fake = _FakeTcp((d, all) {
        final line = latin1.decode(d).trim();
        final want = md5.convert(latin1.encode('admin1:secret:abcd1234')).toString();
        return latin1.encode(line == '${want}00QPW' ? '00001\r' : 'ERRA\r');
      }, greeting: latin1.encode('NTCONTROL 1 abcd1234\r'));
      await fake.start();
      addTearDown(fake.stop);
      final lib = ProjectorLibrary(shippedDir: _shipped)..reload();
      final r = await ProfileRunner(lib.byId('panasonic-ntcontrol')!, '127.0.0.1', password: 'secret', portOverride: {'nt': fake.port})('power.state');
      expect(r.word, 'on');
      expect(r.sent, '00QPW', reason: 'never the digest');
    });

    test('text: ADCP with sha256(random + password), answers in quotes', () async {
      var authed = false;
      final fake = _FakeTcp((d, all) {
        final line = latin1.decode(d).trim();
        if (!authed) {
          authed = line == sha256.convert(latin1.encode('n0nce' 'pw')).toString();
          return latin1.encode(authed ? 'ok\r\n' : 'err_auth\r\n');
        }
        return latin1.encode(line == 'power_status ?' ? '"standby"\r\n' : 'err_cmd\r\n');
      }, greeting: latin1.encode('n0nce\r\n'));
      await fake.start();
      addTearDown(fake.stop);
      final lib = ProjectorLibrary(shippedDir: _shipped)..reload();
      final r = await ProfileRunner(lib.byId('sony-adcp')!, '127.0.0.1', password: 'pw', portOverride: {'adcp': fake.port})('power.state');
      expect(r.word, 'standby');
    });

    test('bytes: NEC picture mute ACK, a NAK as an error, hours decoded', () async {
      final fake = _FakeTcp((d, all) {
        final h = hexOf(d);
        if (h.startsWith('02 10')) return [0x22, 0x10, 0x00, 0x01, 0x00, 0x33];
        if (h.startsWith('02 16')) return [0xA2, 0x16, 0x00, 0x01, 0x02, 0x00, 0x01, 0xBC];
        if (h.startsWith('03 96')) return [0x23, 0x96, 0x00, 0x01, 0x06, 0x00, 0x01, 0xe8, 0x03, 0x00, 0x00, 0x00];
        return null;
      });
      await fake.start();
      addTearDown(fake.stop);
      final lib = ProjectorLibrary(shippedDir: _shipped)..reload();
      final run = ProfileRunner(lib.byId('nec-pa-pv')!, '127.0.0.1', portOverride: {'nec': fake.port});
      final m = await run('mute.picture.on');
      expect(m.ok, isTrue, reason: '${m.problem?.en}');
      expect(m.sent, '02 10 00 00 00 12');
      expect((await run('shutter.close')).outcome, FunctionOutcome.error);
      expect((await run('hours.light')).value, '1000');
    });

    test('nothing listens: failed, said in words', () async {
      final lib = ProjectorLibrary(shippedDir: _shipped)..reload();
      final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = s.port;
      await s.close();
      final r = await ProfileRunner(lib.byId('nec-pa-pv')!, '127.0.0.1', portOverride: {'nec': port})('mute.picture.on');
      expect(r.outcome, FunctionOutcome.failed);
    });
  });
}
