// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// A small PJLink class 1 projector on 127.0.0.1 (the design notes of the player "Projector"): for the tests
/// and for trying the Projector panel without a projector (`dart run bin/pjlink_sim.dart`).
///
/// It answers like one: the greeting (`PJLINK 0`, or `PJLINK 1 <random>` with a password), `PJLINK
/// ERRA` and a closed connection for a wrong or missing digest, a power state with a warm-up and a
/// cool-down (`POWR ?` answers 3 and 2 meanwhile; POWR 1 while cooling, AV mute and input changes
/// while not on answer ERR3), AV mute, the inputs, the lamp hours (none: ERR1, like a laser), ERST,
/// NAME, INF1, INF2, INFO, CLSS 1; ERR1 for an unknown command, ERR2 for a value out of range.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'pjlink.dart';

class PjlinkSimulator {
  PjlinkSimulator({
    this.password,
    this.warmUp = const Duration(seconds: 2),
    this.coolDown = const Duration(seconds: 2),
    ProjectorPower power = ProjectorPower.off,
    this.inputs = const ['11', '31', '32'],
    String input = '31',
    this.lampHours = 1234,
    this.errors = '000000',
    this.name = 'Hall 1',
    this.maker = 'EcoFrames',
    this.model = 'PJLink simulator',
    this.onExchange,
    this.inputNames = const {},
    this.serial,
  })  : _power = power, // ignore: prefer_initializing_formals
        _input = input; // ignore: prefer_initializing_formals

  /// PJLink's password; null = authentication off.
  String? password;
  Duration warmUp;
  Duration coolDown;
  final List<String> inputs;

  /// The lamp's hours; null = no lamp (a laser): `LAMP ?` answers ERR1.
  int? lampHours;

  /// `ERST ?`'s six digits (fan, lamp, temperature, cover, filter, other).
  String errors;
  String name;
  String maker;
  String model;

  /// 0.49.0 (P15): a class 2 projector (CLSS 2) naming its inputs (`INNM`): code -> name; empty = class 1.
  final Map<String, String> inputNames;

  /// 0.49.0 (P15, item 26): the class 2 serial number (`SNUM ?`); a serial makes the simulator class 2 too.
  String? serial;

  bool get _class2 => inputNames.isNotEmpty || serial != null;

  /// Every command (without the digest) and its answer, for the CLI's print-out.
  final void Function(String command, String answer)? onExchange;

  /// Test hooks: [silent] never sends anything (not even the greeting); [silentAnswers] greets but
  /// never answers; [closeAfterGreeting] closes the connection after the greeting.
  bool silent = false;
  bool silentAnswers = false;
  bool closeAfterGreeting = false;

  /// 0.49.0 (P15, item 26c): AV mute off is answered OK but the projector stays muted.
  bool stuckMute = false;

  /// The commands received, without digests (`%1POWR ?`).
  final commands = <String>[];

  /// How many connections were made.
  int connections = 0;

  /// What the sockets received before any parsing, for checking that a password never travels in
  /// clear (only its digest).
  final raw = StringBuffer();

  ProjectorPower _power;
  String _input;
  bool _videoMuted = false;
  bool _audioMuted = false;
  Timer? _transition;
  ServerSocket? _server;
  final _sockets = <Socket>{};
  final _random = Random();

  ProjectorPower get power => _power;
  String get input => _input;
  bool get videoMuted => _videoMuted;
  bool get audioMuted => _audioMuted;

  int get port => _server!.port;

  /// Listens on 127.0.0.1:[port] (0 = any free port).
  Future<void> start({int port = 0, InternetAddress? address}) async {
    _server = await ServerSocket.bind(address ?? InternetAddress.loopbackIPv4, port);
    _server!.listen(_serve);
  }

  Future<void> stop() async {
    _transition?.cancel();
    for (final s in _sockets.toList()) {
      s.destroy();
    }
    _sockets.clear();
    await _server?.close();
    _server = null;
  }

  /// Sets the state at once (tests): no warm-up or cool-down.
  void setPower(ProjectorPower p) {
    _transition?.cancel();
    _power = p;
  }

  void setMute({bool? video, bool? audio}) {
    _videoMuted = video ?? _videoMuted;
    _audioMuted = audio ?? _audioMuted;
  }

  void _serve(Socket s) {
    connections++;
    _sockets.add(s);
    if (silent) {
      s.listen((d) => raw.write(latin1.decode(d, allowInvalid: true)), onDone: () => _sockets.remove(s), onError: (_) {});
      return;
    }
    final random = [for (var i = 0; i < 4; i++) _random.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
    final pw = password;
    s.add(latin1.encode(pw == null ? 'PJLINK 0\r' : 'PJLINK 1 $random\r'));
    if (closeAfterGreeting) {
      unawaited(s.flush().then((_) => s.destroy(), onError: (_) {}));
      _sockets.remove(s);
      return;
    }
    var authed = pw == null;
    final buf = <int>[];
    s.listen(
      (data) {
        raw.write(latin1.decode(data, allowInvalid: true));
        for (final b in data) {
          if (b != 13 && b != 10) {
            if (buf.length < 512) buf.add(b);
            continue;
          }
          if (buf.isEmpty) continue;
          var line = latin1.decode(buf);
          buf.clear();
          if (!authed) {
            // The first command carries md5(random + password) in front.
            final ok = line.length > 32 && line.substring(0, 32) == PjlinkClient.digest(random, pw!);
            if (!ok) {
              commands.add(line.length > 32 ? line.substring(32) : line);
              onExchange?.call(line.length > 32 ? line.substring(32) : line, 'PJLINK ERRA');
              s.add(latin1.encode('PJLINK ERRA\r'));
              unawaited(s.flush().then((_) => s.destroy(), onError: (_) {}));
              return;
            }
            authed = true;
            line = line.substring(32);
          }
          commands.add(line);
          if (silentAnswers) continue;
          final answer = _answer(line);
          onExchange?.call(line, answer);
          s.add(utf8.encode('$answer\r'));
        }
      },
      onDone: () => _sockets.remove(s),
      onError: (_) => _sockets.remove(s),
      cancelOnError: true,
    );
  }

  String _answer(String line) {
    final m2 = RegExp(r'^%2([A-Za-z0-9]{4}) (.*)$').firstMatch(line);
    if (m2 != null) {
      // 0.49.0 (P15): class 2, INNM only (when the simulator names its inputs)
      final cmd = m2[1]!.toUpperCase(), p = m2[2]!.trim();
      if (cmd == 'SNUM' && serial != null) return p == '?' ? '%2SNUM=$serial' : '%2SNUM=ERR2';
      if (cmd == 'INNM' && inputNames.isNotEmpty && p.startsWith('?')) {
        final n = inputNames[p.substring(1)];
        return n == null ? '%2INNM=ERR2' : '%2INNM=$n';
      }
      return '%2$cmd=ERR1';
    }
    final m = RegExp(r'^%1([A-Za-z0-9]{4}) (.*)$').firstMatch(line);
    if (m == null) {
      final name = line.length >= 6 && line.startsWith('%1') ? line.substring(2, 6) : 'XXXX';
      return '%1$name=ERR1';
    }
    final cmd = m[1]!.toUpperCase();
    final p = m[2]!.trim();
    String reply(String v) => '%1$cmd=$v';
    final q = p == '?';
    switch (cmd) {
      case 'POWR':
        if (q) return reply('${_power.code}');
        if (p == '1') {
          switch (_power) {
            case ProjectorPower.cooling:
              return reply('ERR3');
            case ProjectorPower.off:
              _go(ProjectorPower.warming, warmUp, ProjectorPower.on);
            case ProjectorPower.on || ProjectorPower.warming:
              break;
          }
          return reply('OK');
        }
        if (p == '0') {
          switch (_power) {
            case ProjectorPower.warming:
              return reply('ERR3');
            case ProjectorPower.on:
              _go(ProjectorPower.cooling, coolDown, ProjectorPower.off);
            case ProjectorPower.off || ProjectorPower.cooling:
              break;
          }
          return reply('OK');
        }
        return reply('ERR2');
      case 'AVMT':
        if (q) {
          if (_videoMuted && _audioMuted) return reply('31');
          if (_videoMuted) return reply('11');
          if (_audioMuted) return reply('21');
          return reply('30');
        }
        if (!const {'10', '11', '20', '21', '30', '31'}.contains(p)) return reply('ERR2');
        if (_power != ProjectorPower.on) return reply('ERR3');
        final on = p[1] == '1';
        if (!on && stuckMute) return reply('OK'); // 0.49.0 (P15): a projector that says OK and stays muted
        if (p[0] == '1' || p[0] == '3') _videoMuted = on;
        if (p[0] == '2' || p[0] == '3') _audioMuted = on;
        return reply('OK');
      case 'INPT':
        if (q) return _power == ProjectorPower.on ? reply(_input) : reply('ERR3');
        if (!inputs.contains(p)) return reply('ERR2');
        if (_power != ProjectorPower.on) return reply('ERR3');
        _input = p;
        return reply('OK');
      case 'INST':
        return q ? reply(inputs.join(' ')) : reply('ERR2');
      case 'LAMP':
        if (!q) return reply('ERR2');
        final h = lampHours;
        return h == null ? reply('ERR1') : reply('$h ${_power == ProjectorPower.on ? 1 : 0}');
      case 'ERST':
        return q ? reply(errors) : reply('ERR2');
      case 'NAME':
        return q ? reply(name) : reply('ERR2');
      case 'INF1':
        return q ? reply(maker) : reply('ERR2');
      case 'INF2':
        return q ? reply(model) : reply('ERR2');
      case 'INFO':
        return q ? reply('$maker $model') : reply('ERR2');
      case 'CLSS':
        return q ? reply(_class2 ? '2' : '1') : reply('ERR2');
      default:
        return reply('ERR1');
    }
  }

  void _go(ProjectorPower now, Duration d, ProjectorPower then) {
    _transition?.cancel();
    _power = now;
    _transition = Timer(d, () => _power = then);
  }
}
