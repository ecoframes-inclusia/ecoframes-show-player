// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The hall's sound processor (0.35.0, P12b; ADR-0027 point 6): the venue's sound block and its problems,
/// a simulator per protocol on loopback (Dolby CP750 and CP850, Datasat, USL, Q-SYS QRC, Yamaha RCP, X32,
/// Bitfocus Companion: what each driver sends and reads), the X32's fader law, and the engine's rules: a rise
/// ramps (never a jump), down at once, never above the ceiling, a rise above the reference waits for the
/// operator's yes, the read-back's mismatch is an alarm never retried upward, the level unknown, mute at
/// intermission and the input per scene, one slow connection reconnected after a failure; the pre-show check.
/// Loopback only, no real device (busy-PC safe).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

SoundConfig _cfg(Map<String, Object?> sound) {
  final p = <String>[];
  final c = SoundConfig.parse(sound, p);
  expect(p, isEmpty);
  return c;
}

/// A TCP device: its lines in, the answers [answer] gives.
class _TcpSim {
  _TcpSim._(this.server, this.terminator);

  final ServerSocket server;
  final String terminator;
  final got = <String>[];
  String? Function(String line) answer = (_) => null;
  var connections = 0;
  final _sockets = <Socket>[];

  static Future<_TcpSim> start({String terminator = '\n'}) async {
    final s = _TcpSim._(await ServerSocket.bind(InternetAddress.loopbackIPv4, 0), terminator);
    s.server.listen((c) {
      s.connections++;
      s._sockets.add(c);
      var buf = '';
      c.cast<List<int>>().transform(utf8.decoder).listen((t) {
        buf += t;
        var i = buf.indexOf(terminator);
        while (i >= 0) {
          final line = buf.substring(0, i).trim();
          buf = buf.substring(i + terminator.length);
          if (line.isNotEmpty) {
            s.got.add(line);
            final a = s.answer(line);
            if (a != null) c.write('$a$terminator');
          }
          i = buf.indexOf(terminator);
        }
      }, onError: (_) {});
    });
    return s;
  }

  int get port => server.port;

  /// Drops every connection (the device restarted).
  void drop() {
    for (final c in _sockets) {
      c.destroy();
    }
    _sockets.clear();
  }

  Future<void> close() async {
    drop();
    await server.close();
  }
}

/// An OSC device over UDP: the messages in; [reply] may answer.
class _UdpSim {
  _UdpSim._(this.socket);

  final RawDatagramSocket socket;
  final got = <OscMessage>[];
  OscMessage? Function(OscMessage m)? reply;

  static Future<_UdpSim> start() async {
    final s = _UdpSim._(await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0));
    s.socket.listen((e) {
      if (e != RawSocketEvent.read) return;
      final d = s.socket.receive();
      if (d == null) return;
      final m = OscMessage.decode(d.data);
      s.got.add(m);
      final r = s.reply?.call(m);
      if (r != null) s.socket.send(r.encode(), d.address, d.port);
    });
    return s;
  }

  int get port => socket.port;
}

Future<void> _until(bool Function() ok) async {
  final end = DateTime.now().add(const Duration(seconds: 10));
  while (!ok() && DateTime.now().isBefore(end)) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  group('the venue\'s sound block', () {
    test('read; problems by field; the units and the defaults per device', () {
      final c = _cfg({'via': 'dolby_cp', 'host': '10.0.0.5', 'reference': 7.0, 'ceiling': 8.5, 'inputs': {'film': 'dig_1', 'intermission': 'non_sync'}});
      expect([c.units, c.portOrDefault, c.ramp, c.tol, c.intermissionMute, c.inputs[LightsScene.film]], ['fader', 61408, 0.15, 0.05, true, 'dig_1']);
      expect(c.missing, isEmpty);
      final x = _cfg({'via': 'x32', 'host': '10.0.0.6', 'reference': -10, 'ceiling': -4});
      expect([x.units, x.portOrDefault, x.ramp], ['dB', 10023, 0.5]);
      expect(_cfg({'via': 'qsys', 'host': 'core'}).missing, ['sound.reference', 'sound.ceiling', 'sound.qsys_controls.gain']);
      final p = <String>[];
      SoundConfig.parse({'via': 'dolby_cp', 'model': 'cp650', 'reference': 12, 'ceiling': 5, 'inputs': {'dance': 'x'}, 'companion_buttons': {'mute': '1-2-3'}}, p);
      expect(p, [
        'sound.model: "cp650" is not one of cp750, cp850',
        'sound.reference: 12 must be a number 0..10',
        'sound.inputs.dance: not one of walk_in, pre_show, film, credits, intermission, end',
        'sound.companion_buttons.mute: "1-2-3" must be page/row/column',
      ]);
      expect(() => VenueFile.fromJson({'format': 'ecoframes-venue', 'version': 1, 'id': 'x', 'name': 'X', 'sound': {'via': 'x32', 'ceiling': 30}}),
          throwsA(isA<VenueFileException>().having((e) => e.problems.single, 'p', 'sound.ceiling: 30 must be a number -90..10')));
    });

    test('the X32\'s fader law, both ways', () {
      for (final db in [-90.0, -70.0, -40.0, -20.0, -10.0, 0.0, 10.0]) {
        expect(x32DbOf(x32FaderOf(db)), closeTo(db, 0.001));
      }
      expect(x32FaderOf(0), 0.75);
      expect(x32FaderOf(-10), 0.5);
    });
  });

  group('the protocols, each against its simulator', () {
    test('Dolby CP750: cp750.sys.fader x 10, mute, input; read back; one connection', () async {
      final sim = await _TcpSim.start(terminator: '\r\n');
      addTearDown(sim.close);
      var fader = 70;
      sim.answer = (l) {
        if (l == 'cp750.sys.fader ?') return 'cp750.sys.fader $fader';
        if (l.startsWith('cp750.sys.fader ')) return 'cp750.sys.fader ${fader = int.parse(l.split(' ').last)}';
        if (l.startsWith('cp750.sys.mute ')) return l;
        if (l.startsWith('cp750.sys.input_mode ')) return l;
        return null;
      };
      final d = DolbyCpDriver(_cfg({'via': 'dolby_cp', 'host': '127.0.0.1', 'port': sim.port}));
      addTearDown(d.close);
      expect(await d.readLevel(), 7.0);
      await d.setLevel(6.5);
      await d.setMute(true);
      await d.setInput('dig_1');
      expect(sim.got, ['cp750.sys.fader ?', 'cp750.sys.fader 65', 'cp750.sys.mute 1', 'cp750.sys.input_mode dig_1']);
      expect(sim.connections, 1, reason: 'one persistent connection');
      // the device restarted: the next command connects again
      sim.drop();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      try {
        await d.readLevel();
      } on SoundFailed {
        // the dropped connection may fail the first command
      }
      expect(await d.readLevel(), 6.5);
      expect(sim.connections, 2);
    });

    test('Dolby CP850 (sys.*), Datasat, USL, Yamaha RCP', () async {
      final sim = await _TcpSim.start(terminator: '\r\n');
      addTearDown(sim.close);
      sim.answer = (l) => l.startsWith('sys.fader') ? 'sys.fader 70' : null;
      final cp850 = DolbyCpDriver(_cfg({'via': 'dolby_cp', 'model': 'cp850', 'host': '127.0.0.1', 'port': sim.port}));
      addTearDown(cp850.close);
      expect(await cp850.readLevel(), 7.0);
      expect(sim.got.single, 'sys.fader ?');

      final ds = await _TcpSim.start(terminator: '\r');
      addTearDown(ds.close);
      ds.answer = (l) => l == 'GetMasterFader' ? 'MasterFader=-12.5' : (l.startsWith('Set') ? l.substring(3) : null);
      final datasat = DatasatDriver(_cfg({'via': 'datasat', 'host': '127.0.0.1', 'port': ds.port}));
      addTearDown(datasat.close);
      expect(await datasat.readLevel(), -12.5);
      await datasat.setLevel(-10);
      await datasat.setInput('dcp');
      expect(ds.got, ['GetMasterFader', 'SetMasterFader=-10.0', 'SetInput=dcp']);

      final us = await _TcpSim.start(terminator: '\r');
      addTearDown(us.close);
      us.answer = (l) => l == 'GetFader' ? 'Fader=7.0' : (l.startsWith('Set') ? l.substring(3) : null);
      final usl = UslDriver(_cfg({'via': 'usl', 'host': '127.0.0.1', 'port': us.port}));
      addTearDown(usl.close);
      expect(await usl.readLevel(), 7.0);
      await usl.setMute(false);
      expect(us.got.last, 'SetMute=0');

      final ym = await _TcpSim.start();
      addTearDown(ym.close);
      var level = -1000;
      ym.answer = (l) {
        final p = l.split(' ');
        if (p[0] == 'get') return 'OK get ${p[1]} 0 0 $level';
        if (p[0] == 'set') {
          if (p[1].endsWith('Level')) level = int.parse(p[4]);
          return 'OK set ${p[1]} 0 0 ${p[4]}';
        }
        return 'ERROR unknown';
      };
      final y = YamahaRcpDriver(_cfg({'via': 'yamaha_rcp', 'host': '127.0.0.1', 'port': ym.port}));
      addTearDown(y.close);
      expect(await y.readLevel(), -10);
      await y.setLevel(-8.5);
      await y.setMute(true);
      expect(ym.got, ['get MIXER:Current/St/Fader/Level 0 0', 'set MIXER:Current/St/Fader/Level 0 0 -850', 'set MIXER:Current/St/Fader/On 0 0 0']);
      await expectLater(y.setInput('x'), throwsA(isA<SoundFailed>()));
    });

    test('Q-SYS QRC: JSON-RPC over TCP, NUL-terminated, named controls', () async {
      final sim = await _TcpSim.start(terminator: '\u0000');
      addTearDown(sim.close);
      num gain = -20;
      sim.answer = (l) {
        final j = jsonDecode(l) as Map<String, Object?>;
        if (j['method'] == 'Control.Get') {
          return jsonEncode({'jsonrpc': '2.0', 'id': j['id'], 'result': [{'Name': 'MainGain', 'Value': gain, 'String': '${gain}dB'}]});
        }
        if (j['method'] == 'Control.Set') {
          final p = j['params']! as Map;
          if (p['Name'] == 'MainGain') gain = p['Value']! as num;
          return jsonEncode({'jsonrpc': '2.0', 'id': j['id'], 'result': true});
        }
        return jsonEncode({'jsonrpc': '2.0', 'id': j['id'], 'error': {'code': -32601, 'message': 'no method'}});
      };
      final q = QsysDriver(_cfg({'via': 'qsys', 'host': '127.0.0.1', 'port': sim.port, 'qsys_controls': {'gain': 'MainGain', 'mute': 'MainMute'}}));
      addTearDown(q.close);
      expect(await q.readLevel(), -20);
      await q.setLevel(-12);
      await q.setMute(true);
      expect(await q.readLevel(), -12);
      expect(jsonDecode(sim.got[1]), {'jsonrpc': '2.0', 'method': 'Control.Set', 'params': {'Name': 'MainGain', 'Value': -12.0}, 'id': 2});
      expect((jsonDecode(sim.got[2]) as Map)['params'], {'Name': 'MainMute', 'Value': 1});
      await expectLater(q.setInput('x'), throwsA(isA<SoundFailed>().having((e) => e.msg.code, 'code', 'sound.qsys_control')));
    });

    test('X32 over UDP: the fader by its law, read back; Companion: a variable and buttons, no read-back', () async {
      final sim = await _UdpSim.start();
      addTearDown(sim.socket.close);
      var f = 0.75;
      sim.reply = (m) {
        if (m.path == '/main/st/mix/fader' && m.args.isEmpty) return OscMessage('/main/st/mix/fader', [f]);
        if (m.path == '/main/st/mix/fader') f = (m.args.first as num).toDouble();
        return null;
      };
      final x = X32Driver(_cfg({'via': 'x32', 'host': '127.0.0.1', 'port': sim.port}));
      addTearDown(x.close);
      expect(await x.readLevel(), closeTo(0, 0.01));
      await x.setLevel(-10);
      await _until(() => sim.got.length >= 2);
      expect(sim.got[1].args.single, closeTo(0.5, 0.001));
      await x.setMute(true);
      await _until(() => sim.got.length >= 3);
      expect([sim.got[2].path, sim.got[2].args], ['/main/st/mix/on', [0]]);

      final comp = await _UdpSim.start();
      addTearDown(comp.socket.close);
      final c = CompanionDriver(_cfg({'via': 'companion', 'host': '127.0.0.1', 'port': comp.port, 'companion_buttons': {'mute': '1/0/0', 'unmute': '1/0/1', 'input:film': '1/1/0'}}));
      addTearDown(c.close);
      expect(c.canRead, isFalse);
      await c.setLevel(7);
      await c.setMute(true);
      await c.setInput('film');
      await _until(() => comp.got.length == 3);
      expect([for (final m in comp.got) m.path], ['/custom-variable/cinema_fader/value', '/location/1/0/0/press', '/location/1/1/0/press']);
      expect(comp.got.first.args, ['7.0']);
      await expectLater(c.setMute(false).then((_) => c.setInput('dcp')), throwsA(isA<SoundFailed>()));
    });
  });

  group('the rules', () {
    late _Fake dev;
    SoundEngine engine({Map<String, Object?> extra = const {}}) => SoundEngine(
          config: _cfg({'via': 'x32', 'host': '127.0.0.1', 'reference': -10, 'ceiling': -4, 'ramp_per_s': 2, ...extra}),
          driver: dev,
          stepEvery: const Duration(milliseconds: 10),
        );
    setUp(() => dev = _Fake());

    test('up ramps (never a jump), down at once; never above the ceiling; above the reference only with a yes', () async {
      dev.level = -20;
      final e = engine();
      final r = await e.setLevel(-10, manual: false);
      expect(r.ok, isTrue);
      expect(dev.sets.length, greaterThan(400), reason: '10 dB at 2 dB/s in 10 ms steps = 500 steps');
      expect(dev.sets.first, closeTo(-19.98, 0.001));
      for (var i = 1; i < dev.sets.length; i++) {
        expect(dev.sets[i] - dev.sets[i - 1], lessThanOrEqualTo(0.0201), reason: 'no step bigger than the ramp');
      }
      dev.sets.clear();
      await e.setLevel(-30);
      expect(dev.sets, [-30], reason: 'down at once, the safe direction');
      expect((await e.setLevel(-2)).refused?.code, 'sound.over_ceiling');
      final ask = await e.setLevel(-6);
      expect([ask.needsConfirm, ask.refused?.code], [true, 'sound.confirm_rise']);
      expect(dev.sets, [-30], reason: 'nothing sent before the yes');
      expect((await e.setLevel(-6, confirmed: true)).ok, isTrue);
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('the read-back: a mismatch is an alarm, never retried upward; the level unknown refuses a rise', () async {
      dev
        ..level = -20
        ..lies = -15;
      final e = engine(extra: {'ramp_per_s': 3});
      final r = await e.setLevel(-19, manual: false);
      expect(r.mismatch?.code, 'sound.mismatch');
      expect(r.mismatch!.en, 'set -19.0, the device says -15.0');
      final n = dev.sets.length;
      expect(dev.sets.last, -19, reason: 'never sent again upward');
      expect(e.level, -15);
      expect(dev.sets.length, n);
      final blind = SoundEngine(config: _cfg({'via': 'companion', 'host': '127.0.0.1', 'reference': 7, 'ceiling': 8}), driver: _Fake()..read = false);
      expect((await blind.setLevel(7.5, confirmed: true)).refused?.code, 'sound.unknown_level');
      expect((await blind.setLevel(6.5)).ok, isTrue, reason: 'at or under the reference: allowed once');
    });

    test('scenes: the input per scene, mute at intermission and unmute at the next film; the level never raised by a scene', () async {
      dev.level = -10;
      final e = engine(extra: {'inputs': {'film': 'dcp', 'intermission': 'non_sync'}});
      await e.scene(LightsScene.film);
      await e.scene(LightsScene.intermission);
      await e.scene(LightsScene.film);
      expect(dev.log, ['input dcp', 'input non_sync', 'mute true', 'input dcp', 'mute false']);
      expect(dev.sets, isEmpty);
      final noMute = engine(extra: {'intermission_mute': false});
      dev.log.clear();
      await noMute.scene(LightsScene.intermission);
      expect(dev.log, isEmpty);
    });

    test('a failure is said (the prompt), the level stays', () async {
      dev
        ..level = -10
        ..fail = true;
      final e = engine();
      final r = await e.setLevel(-12);
      expect(r.failed?.code, 'sound.failed');
      expect(e.lastFailure, isNotNull);
    });
  });

  test('the pre-show check: set up, confirmed, tested here', () async {
    Venue v(Map<String, Object?> sound, {Map<String, Object?>? measured}) => VenueFile.fromJson({
          'format': 'ecoframes-venue', 'version': 1, 'id': 'hall', 'name': 'Hall', 'sound': sound, 'measured': ?measured, //
        });
    Future<CheckResult> run(Venue venue) async {
      final show = ShowFile.parse(jsonEncode({'format': 'ecoframes-show', 'version': 1, 'venue': 'hall', 'items': []}), venues: MemoryVenues([venue]));
      final r = await PreShowChecks(system: _Sys()).run(PreShowInput(show: show, now: DateTime.utc(2026, 10, 7, 15)));
      return r.firstWhere((x) => x.id == 'venue.sound');
    }

    expect((await run(v({'via': 'x32'}))).detail, 'through x32: not set up (sound.host, sound.reference, sound.ceiling)');
    final base = {'via': 'x32', 'host': '10.0.0.6', 'reference': -10, 'ceiling': -4};
    expect((await run(v(base))).detail, contains('has not confirmed'));
    expect((await run(v({...base, 'confirmed': '2026-10-06'}))).detail, 'through x32: not tested in this hall yet');
    final ok = await run(v({...base, 'confirmed': '2026-10-06'}, measured: {'sound': '2026-10-07'}));
    expect([ok.status, ok.detail], [CheckStatus.pass, 'through x32: tested on 2026-10-07; reference -10.0 dB, ceiling -4.0 dB (confirmed on 2026-10-06)']);
  });
}

class _Fake implements SoundDriver {
  double? level;
  double? lies;
  bool read = true;
  bool fail = false;
  final sets = <double>[];
  final log = <String>[];

  @override
  bool get canRead => read;
  @override
  Future<double?> readLevel() async => read ? (lies ?? level) : null;
  @override
  Future<void> setLevel(double v) async {
    if (fail) throw SoundFailed(const Msg('sound.failed', 'X32 /main/st/mix/fader: no answer'));
    sets.add(double.parse(v.toStringAsFixed(4)));
    level = v;
  }

  @override
  Future<void> setMute(bool on) async => log.add('mute $on');
  @override
  Future<void> setInput(String name) async => log.add('input $name');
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
