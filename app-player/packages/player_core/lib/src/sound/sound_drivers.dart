// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The sound processors' protocols (0.35.0, P12b; ADR-0027 point 6): each driver sets and reads the level in
/// the device's units, mutes and chooses the input, over one slow persistent connection (TCP: commands one at
/// a time with a gap, reconnected after a failure; UDP: OSC). Read back where the device can say its level.
///
/// - Dolby CP750 (`cp750.sys.fader 70`, the fader x 10) and CP850/950 (`sys.fader 70`), TCP 61408.
/// - Datasat AP2x, TCP 14500, and USL JSD-100, TCP 10001: line protocols as noted below (to be confirmed with
///   the device's manual on the test bench).
/// - Q-SYS QRC: JSON-RPC 2.0 over TCP 1710, null-terminated, named controls; NoOp keeps it open.
/// - Behringer X32: OSC over UDP 10023, the fader's 0..1 by the X32's dB law.
/// - Yamaha RCP: TCP 49280, `set MIXER:Current/St/Fader/Level 0 0 -1000` (dB x 100).
/// - Bitfocus Companion: OSC over UDP 12321 (a custom variable for the level, buttons for mute and inputs);
///   it cannot read the level back.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../cues/osc.dart';
import '../msg.dart';
import '../venue/venue.dart' show SoundVia;
import 'sound_config.dart';

class SoundFailed implements Exception {
  SoundFailed(this.msg);

  final Msg msg;

  @override
  String toString() => msg.en;
}

abstract class SoundDriver {
  /// The device can say its level (the read-back).
  bool get canRead;

  /// The level now (the device's units); null = it cannot say.
  Future<double?> readLevel();
  Future<void> setLevel(double v);
  Future<void> setMute(bool on);
  Future<void> setInput(String name);
  Future<void> close();
}

/// One persistent TCP connection, commands one at a time with at least [gap] between them, an answer per
/// command read until [terminator]; reconnected after a failure.
class _Line {
  _Line(this.host, this.port, {this.terminator = '\n', this.gap = const Duration(milliseconds: 150)});

  final String host;
  final int port;
  final String terminator;
  final Duration gap;
  static const timeout = Duration(seconds: 3);
  Socket? _s;
  final _buf = StringBuffer();
  final _lines = StreamController<String>.broadcast(sync: true);
  Future<void> _queue = Future.value();
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);

  Future<Socket> _socket() async {
    final s = _s;
    if (s != null) return s;
    final n = await Socket.connect(host, port, timeout: timeout);
    n.setOption(SocketOption.tcpNoDelay, true);
    n.cast<List<int>>().transform(utf8.decoder).listen((t) {
      _buf.write(t);
      var all = _buf.toString();
      var i = all.indexOf(terminator);
      while (i >= 0) {
        final line = all.substring(0, i).trim();
        if (line.isNotEmpty) _lines.add(line);
        all = all.substring(i + terminator.length);
        i = all.indexOf(terminator);
      }
      _buf
        ..clear()
        ..write(all);
    }, onError: (_) => _drop(), onDone: _drop, cancelOnError: true);
    return _s = n;
  }

  void _drop() {
    _s?.destroy();
    _s = null;
  }

  /// Sends [cmd]; the first line [answer] accepts (null = none awaited).
  Future<String?> send(String cmd, {bool Function(String line)? answer}) {
    final c = Completer<String?>();
    _queue = _queue.then((_) async {
      final wait = gap - DateTime.now().difference(_last);
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      try {
        final s = await _socket();
        final got = answer == null ? null : _lines.stream.firstWhere(answer).timeout(timeout);
        s.write('$cmd$terminator');
        await s.flush();
        _last = DateTime.now();
        c.complete(got == null ? null : await got);
      } catch (e) {
        _drop();
        c.completeError(e);
      }
    });
    return c.future;
  }

  Future<void> close() async {
    _drop();
    await _lines.close();
  }
}

SoundFailed _failed(String what, Object e) => SoundFailed(Msg('sound.failed', '$what: $e', {'what': what, 'error': '$e'}));

/// Dolby CP750 / CP850 / CP950: the fader 0.0..10.0 sent as 0..100.
class DolbyCpDriver implements SoundDriver {
  DolbyCpDriver(SoundConfig c) : _p = c.model == 'cp850' ? 'sys' : 'cp750.sys', _l = _Line(c.host!, c.portOrDefault, terminator: '\r\n');

  final String _p;
  final _Line _l;

  @override
  bool get canRead => true;

  @override
  Future<double?> readLevel() async {
    try {
      final a = await _l.send('$_p.fader ?', answer: (l) => l.startsWith('$_p.fader '));
      final v = int.tryParse(a!.split(' ').last);
      return v == null ? null : v / 10;
    } catch (e) {
      throw _failed('Dolby $_p.fader', e);
    }
  }

  @override
  Future<void> setLevel(double v) async {
    try {
      await _l.send('$_p.fader ${(v * 10).round()}', answer: (l) => l.startsWith('$_p.fader '));
    } catch (e) {
      throw _failed('Dolby $_p.fader', e);
    }
  }

  @override
  Future<void> setMute(bool on) async {
    try {
      await _l.send('$_p.mute ${on ? 1 : 0}', answer: (l) => l.startsWith('$_p.mute '));
    } catch (e) {
      throw _failed('Dolby $_p.mute', e);
    }
  }

  @override
  Future<void> setInput(String name) async {
    try {
      await _l.send('$_p.input_mode $name', answer: (l) => l.startsWith('$_p.input_mode '));
    } catch (e) {
      throw _failed('Dolby $_p.input_mode', e);
    }
  }

  @override
  Future<void> close() => _l.close();
}

/// A line protocol `<get> -> <name>=<value>` / `<set>=<value>` (Datasat AP2x on 14500: `MasterFader`, `Mute`,
/// `Input`, dB; USL JSD-100 on 10001: `fader`, `mute`, `input`, the fader 0.0..10.0). To be confirmed on the
/// test bench with the device's manual: the names are parameters of [_KeyValueDriver].
class _KeyValueDriver implements SoundDriver {
  _KeyValueDriver(SoundConfig c, this.label, {required this.fader, required this.mute, required this.input, this.terminator = '\r'})
      : _l = _Line(c.host!, c.portOrDefault, terminator: terminator);

  final String label;
  final String fader;
  final String mute;
  final String input;
  final String terminator;
  final _Line _l;

  @override
  bool get canRead => true;

  @override
  Future<double?> readLevel() async {
    try {
      final a = await _l.send('Get$fader', answer: (l) => l.startsWith('$fader='));
      return double.tryParse(a!.substring(fader.length + 1));
    } catch (e) {
      throw _failed('$label $fader', e);
    }
  }

  @override
  Future<void> setLevel(double v) async {
    try {
      await _l.send('Set$fader=${v.toStringAsFixed(1)}', answer: (l) => l.startsWith('$fader='));
    } catch (e) {
      throw _failed('$label $fader', e);
    }
  }

  @override
  Future<void> setMute(bool on) async {
    try {
      await _l.send('Set$mute=${on ? 1 : 0}', answer: (l) => l.startsWith('$mute='));
    } catch (e) {
      throw _failed('$label $mute', e);
    }
  }

  @override
  Future<void> setInput(String name) async {
    try {
      await _l.send('Set$input=$name', answer: (l) => l.startsWith('$input='));
    } catch (e) {
      throw _failed('$label $input', e);
    }
  }

  @override
  Future<void> close() => _l.close();
}

/// Datasat AP2x (TCP 14500, dB).
class DatasatDriver extends _KeyValueDriver {
  DatasatDriver(SoundConfig c) : super(c, 'Datasat', fader: 'MasterFader', mute: 'Mute', input: 'Input');
}

/// USL JSD-100 (TCP 10001, the fader 0.0..10.0).
class UslDriver extends _KeyValueDriver {
  UslDriver(SoundConfig c) : super(c, 'USL', fader: 'Fader', mute: 'Mute', input: 'Input');
}

/// Yamaha RCP (TCP 49280): dB x 100 on the fader's address; `On` 0 = muted.
class YamahaRcpDriver implements SoundDriver {
  YamahaRcpDriver(this.c) : _l = _Line(c.host!, c.portOrDefault);

  final SoundConfig c;
  final _Line _l;

  @override
  bool get canRead => true;

  @override
  Future<double?> readLevel() async {
    try {
      final a = await _l.send('get ${c.yamahaFader} 0 0', answer: (l) => l.startsWith('OK get ${c.yamahaFader}') || l.startsWith('ERROR'));
      if (a!.startsWith('ERROR')) throw StateError(a);
      final v = int.tryParse(a.split(' ').last);
      return v == null ? null : v / 100;
    } catch (e) {
      throw _failed('Yamaha ${c.yamahaFader}', e);
    }
  }

  Future<void> _set(String addr, int v) async {
    final a = await _l.send('set $addr 0 0 $v', answer: (l) => l.startsWith('OK set $addr') || l.startsWith('ERROR'));
    if (a!.startsWith('ERROR')) throw StateError(a);
  }

  @override
  Future<void> setLevel(double v) async {
    try {
      await _set(c.yamahaFader, (v * 100).round());
    } catch (e) {
      throw _failed('Yamaha ${c.yamahaFader}', e);
    }
  }

  @override
  Future<void> setMute(bool on) async {
    try {
      await _set(c.yamahaOn, on ? 0 : 1);
    } catch (e) {
      throw _failed('Yamaha ${c.yamahaOn}', e);
    }
  }

  @override
  Future<void> setInput(String name) async => throw SoundFailed(const Msg('sound.no_inputs', 'this device has no input choice here'));

  @override
  Future<void> close() => _l.close();
}

/// Q-SYS QRC: JSON-RPC 2.0 over TCP 1710, each message ended by a NUL; named controls `gain` (dB), `mute`,
/// `input`.
class QsysDriver implements SoundDriver {
  QsysDriver(this.c) : _l = _Line(c.host!, c.portOrDefault, terminator: '\u0000', gap: const Duration(milliseconds: 50));

  final SoundConfig c;
  final _Line _l;
  var _id = 0;

  @override
  bool get canRead => true;

  Future<Map<String, Object?>> _rpc(String method, Object params) async {
    final id = ++_id;
    final a = await _l.send(jsonEncode({'jsonrpc': '2.0', 'method': method, 'params': params, 'id': id}),
        answer: (l) => l.contains('"id":$id'));
    final j = jsonDecode(a!) as Map<String, Object?>;
    if (j['error'] != null) throw StateError('${(j['error'] as Map)['message'] ?? j['error']}');
    return j;
  }

  String _ctl(String k) => c.qsysControls[k] ?? (throw SoundFailed(Msg('sound.qsys_control', 'no Q-SYS control named for $k', {'control': k})));

  @override
  Future<double?> readLevel() async {
    try {
      final r = await _rpc('Control.Get', [_ctl('gain')]);
      final list = r['result'];
      final first = list is List && list.isNotEmpty ? list.first : null;
      return first is Map && first['Value'] is num ? (first['Value'] as num).toDouble() : null;
    } on SoundFailed {
      rethrow;
    } catch (e) {
      throw _failed('Q-SYS ${c.qsysControls['gain']}', e);
    }
  }

  Future<void> _set(String k, Object value) async {
    try {
      await _rpc('Control.Set', {'Name': _ctl(k), 'Value': value});
    } on SoundFailed {
      rethrow;
    } catch (e) {
      throw _failed('Q-SYS ${c.qsysControls[k]}', e);
    }
  }

  @override
  Future<void> setLevel(double v) => _set('gain', v);
  @override
  Future<void> setMute(bool on) => _set('mute', on ? 1 : 0);
  @override
  Future<void> setInput(String name) => _set('input', name);

  @override
  Future<void> close() => _l.close();
}

/// Behringer X32: OSC over UDP 10023; the fader as 0..1 (the X32's law), `on` 0 = muted.
class X32Driver implements SoundDriver {
  X32Driver(this.c);

  final SoundConfig c;
  RawDatagramSocket? _s;
  final _in = StreamController<OscMessage>.broadcast(sync: true);

  Future<RawDatagramSocket> _socket() async {
    final s = _s;
    if (s != null) return s;
    final n = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    n.listen((e) {
      if (e != RawSocketEvent.read) return;
      final d = n.receive();
      if (d == null) return;
      try {
        _in.add(OscMessage.decode(d.data));
      } catch (_) {}
    });
    return _s = n;
  }

  Future<void> _send(OscMessage m) async {
    final s = await _socket();
    s.send(m.encode(), InternetAddress(c.host!), c.portOrDefault);
  }

  @override
  bool get canRead => true;

  @override
  Future<double?> readLevel() async {
    try {
      final path = '${c.x32Path}/fader';
      final got = _in.stream.firstWhere((m) => m.path == path).timeout(const Duration(seconds: 3));
      await _send(OscMessage(path));
      final m = await got;
      return m.args.isEmpty ? null : x32DbOf((m.args.first as num).toDouble());
    } catch (e) {
      throw _failed('X32 ${c.x32Path}/fader', e);
    }
  }

  @override
  Future<void> setLevel(double v) async {
    try {
      await _send(OscMessage('${c.x32Path}/fader', [x32FaderOf(v)]));
    } catch (e) {
      throw _failed('X32 ${c.x32Path}/fader', e);
    }
  }

  @override
  Future<void> setMute(bool on) async {
    try {
      await _send(OscMessage('${c.x32Path}/on', [on ? 0 : 1]));
    } catch (e) {
      throw _failed('X32 ${c.x32Path}/on', e);
    }
  }

  @override
  Future<void> setInput(String name) async => throw SoundFailed(const Msg('sound.no_inputs', 'this device has no input choice here'));

  @override
  Future<void> close() async {
    _s?.close();
    await _in.close();
  }
}

/// Bitfocus Companion (OSC over UDP 12321): the level into a custom variable (its buttons and triggers drive
/// the device), mute, unmute and inputs as buttons; no read-back.
class CompanionDriver implements SoundDriver {
  CompanionDriver(this.c, {OscSender? sender}) : sender = sender ?? OscSender();

  final SoundConfig c;
  final OscSender sender;

  @override
  bool get canRead => false;

  @override
  Future<double?> readLevel() async => null;

  Future<void> _press(String name) async {
    final b = c.companionButtons[name];
    if (b == null) throw SoundFailed(Msg('sound.companion_button', 'no Companion button for $name', {'button': name}));
    try {
      await sender.send(OscMessage('/location/$b/press'), c.host!, c.portOrDefault);
    } catch (e) {
      throw _failed('Companion $name', e);
    }
  }

  @override
  Future<void> setLevel(double v) async {
    try {
      await sender.send(OscMessage('/custom-variable/${c.companionFaderVariable}/value', [v.toStringAsFixed(1)]), c.host!, c.portOrDefault);
    } catch (e) {
      throw _failed('Companion ${c.companionFaderVariable}', e);
    }
  }

  @override
  Future<void> setMute(bool on) => _press(on ? 'mute' : 'unmute');
  @override
  Future<void> setInput(String name) => _press('input:$name');

  @override
  Future<void> close() async => sender.close();
}

/// The driver for [c]'s route; null for none.
SoundDriver? soundDriverFor(SoundConfig c) => c.via == SoundVia.none || c.host == null
    ? null
    : switch (c.via) {
        SoundVia.dolbyCp => DolbyCpDriver(c),
        SoundVia.datasat => DatasatDriver(c),
        SoundVia.usl => UslDriver(c),
        SoundVia.qsys => QsysDriver(c),
        SoundVia.x32 => X32Driver(c),
        SoundVia.yamahaRcp => YamahaRcpDriver(c),
        SoundVia.companion => CompanionDriver(c),
        SoundVia.none => null,
      };

/// (for the simulators: an OSC message's bytes)
Uint8List oscBytes(OscMessage m) => m.encode();
