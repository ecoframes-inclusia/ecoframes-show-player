// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, our item 27): the player's built-in protocol engines that run a profile's functions
/// (projector_profile.dart): `pjlink` (class 1/2, through [PjlinkClient]), `text` over TCP (templates, a line end, a
/// reply end such as Epson's `:` prompt; the ESC/VP.net hello, NTCONTROL's and ADCP's password schemes) and `bytes`
/// over TCP (hex templates with a named checksum, a reply by length or end byte). One connection per function, every
/// step under a timeout, the password never logged. Item 27c's Test each function ([testProfileFunctions]) runs them
/// one by one and writes a short report.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../msg.dart';
import 'pjlink.dart';
import 'projector_profile.dart';

/// How a function went.
enum FunctionOutcome {
  /// Sent and answered as expected.
  ok,

  /// The projector answered an error (ERR3, ERR, a NAK).
  error,

  /// It answered something the profile does not expect.
  unexpected,

  /// No answer, refused, closed, a wrong password.
  failed,

  /// The profile says the model has no such function.
  unsupported,

  /// The test left it out (it turns the projector off, moves the lens, a film is loaded...).
  skipped,
}

/// One function's result: what was sent, the answer, its value and word, the time.
class FunctionResult {
  const FunctionResult({
    required this.function,
    required this.outcome,
    this.sent = '',
    this.answer,
    this.value,
    this.word,
    this.ms = 0,
    this.problem,
    this.confirmed = true,
  });

  final String function;
  final FunctionOutcome outcome;

  /// As sent (text, or hex for bytes), never a password or a digest.
  final String sent;

  /// The answer as it came (text, or hex).
  final String? answer;

  /// The expect pattern's group 1 (decoded), and its word from the profile's map.
  final String? value;
  final String? word;
  final int ms;
  final Msg? problem;

  /// The profile marks the command as not checked against the maker's document.
  final bool confirmed;

  bool get ok => outcome == FunctionOutcome.ok;

  @override
  String toString() => '$function: ${outcome.name}${answer == null ? '' : ' "$answer"'}${word == null ? '' : ' = $word'} ($ms ms)';
}

/// The PJLink command of a function on a `pjlink` connection without its own `send`.
PjlinkCommand? pjlinkCommandOf(String function, {String? code, int cls = 1}) => switch (function) {
      'power.on' => PjlinkCommand.powerSet(true),
      'power.off' => PjlinkCommand.powerSet(false),
      'power.state' => PjlinkCommand.power,
      'input.select' => code == null ? null : PjlinkCommand.inputSet(code),
      'input.state' => PjlinkCommand.input,
      'mute.av.on' => const PjlinkCommand('AVMT', '31'),
      'mute.av.off' => const PjlinkCommand('AVMT', '30'),
      'mute.picture.on' => const PjlinkCommand('AVMT', '11'),
      'mute.picture.off' => const PjlinkCommand('AVMT', '10'),
      'mute.sound.on' => const PjlinkCommand('AVMT', '21'),
      'mute.sound.off' => const PjlinkCommand('AVMT', '20'),
      'mute.state' => PjlinkCommand.avMute,
      'hours.light' => PjlinkCommand.lamp,
      'errors' => PjlinkCommand.errors,
      'model' => PjlinkCommand.model,
      'serial' => cls == 2 ? PjlinkCommand.serialNumber : null,
      'status' => PjlinkCommand.power,
      _ => null,
    };

/// The default answer pattern of a PJLink function: OK for a change, anything for a question.
final _pjOk = RegExp(r'^OK$', caseSensitive: false);
final _pjPower = {'0': 'standby', '1': 'on', '2': 'cooling', '3': 'warming'};

/// Runs one profile's functions on one projector.
class ProfileRunner {
  ProfileRunner(this.profile, this.host, {this.password, this.portOverride = const {}});

  final ProjectorProfile profile;
  final String host;

  /// The show's password (PJLink, ESC/VP.net, NTCONTROL, ADCP); never logged.
  final String? password;

  /// A connection's port for this projector (connection id -> port; the tests' simulators).
  final Map<String, int> portOverride;

  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);

  /// Runs [function] ([code]: input.select's input code; [n]: lens.memory's memory).
  Future<FunctionResult> call(String function, {String? code, int? n}) async {
    final f = profile.functions[function];
    if (f == null) {
      return FunctionResult(
          function: function, outcome: FunctionOutcome.unsupported, problem: const Msg('projector_test.not_in_profile', 'not in this profile'));
    }
    if (f.unsupported != null) {
      return FunctionResult(
          function: function,
          outcome: FunctionOutcome.unsupported,
          confirmed: f.confirmed,
          problem: Msg('projector_test.unsupported', 'not on this model: ${f.unsupported}', {'why': f.unsupported}));
    }
    final c = profile.connections[f.via]!;
    final gap = c.minGapMs - DateTime.now().difference(_last).inMilliseconds;
    if (gap > 0) await Future<void>.delayed(Duration(milliseconds: gap));
    try {
      return switch (c.engine) {
        'pjlink' => await _pjlink(f, c, code: code),
        'text' => await _text(f, c, code: code, n: n),
        _ => await _bytes(f, c, code: code, n: n),
      };
    } on SocketException catch (e) {
      final why = e.osError?.message.trim().isNotEmpty == true ? e.osError!.message.trim() : e.message;
      return FunctionResult(
          function: function,
          outcome: FunctionOutcome.failed,
          confirmed: f.confirmed,
          problem: Msg('projector_test.unreachable', 'cannot connect to $host:${_port(c)}: $why', {'host': host, 'port': _port(c), 'error': why}));
    } finally {
      _last = DateTime.now();
    }
  }

  int _port(ProfileConnection c) => portOverride[c.id] ?? c.port;
  Duration _timeout(ProfileFunction f, ProfileConnection c) => Duration(milliseconds: f.timeoutMs ?? c.timeoutMs);

  // ---- pjlink ----

  Future<FunctionResult> _pjlink(ProfileFunction f, ProfileConnection c, {String? code}) async {
    PjlinkCommand? cmd;
    final send = f.send;
    if (send != null) {
      final t = send.replaceAll('{code}', code ?? '');
      cmd = PjlinkCommand(t.substring(2, 6).toUpperCase(), t.substring(7), cls: int.parse(t[1]));
    } else {
      cmd = pjlinkCommandOf(f.name, code: code, cls: c.pjlinkClass);
    }
    if (cmd == null) {
      return FunctionResult(function: f.name, outcome: FunctionOutcome.unsupported, problem: const Msg('projector_test.no_pjlink', 'PJLink has no such command'));
    }
    final client = PjlinkClient(host, port: _port(c), password: c.auth == 'none' ? null : password, timeout: _timeout(f, c));
    final sw = Stopwatch()..start();
    try {
      final r = await client.send(cmd);
      if (!r.ok) {
        return FunctionResult(function: f.name, outcome: FunctionOutcome.error, sent: cmd.text, answer: r.answer, ms: r.ms, problem: r.problem, confirmed: f.confirmed);
      }
      final expect = f.expect ?? (cmd.isQuery ? null : _pjOk);
      final map = f.map.isNotEmpty ? f.map : (cmd.name == 'POWR' && cmd.isQuery ? _pjPower : const <String, String>{});
      return _judge(f, cmd.text, r.value ?? '', r.ms, expect: expect, map: map);
    } on PjlinkException catch (e) {
      return FunctionResult(function: f.name, outcome: FunctionOutcome.failed, sent: cmd.text, ms: sw.elapsedMilliseconds, problem: e.msg, confirmed: f.confirmed);
    }
  }

  FunctionResult _judge(ProfileFunction f, String sent, String answer, int ms, {RegExp? expect, Map<String, String>? map, String decode = 'text'}) {
    final ex = expect ?? f.expect;
    String? value = answer.trim();
    if (ex != null) {
      final m = ex.firstMatch(answer.trim());
      if (m == null) {
        return FunctionResult(
            function: f.name,
            outcome: FunctionOutcome.unexpected,
            sent: sent,
            answer: answer,
            ms: ms,
            confirmed: f.confirmed,
            problem: Msg('projector_test.unexpected', 'the answer "${answer.trim()}" is not the expected one (${ex.pattern})', {'answer': answer.trim(), 'expect': ex.pattern}));
      }
      value = m.groupCount >= 1 ? m[1] : null;
    }
    if (value != null && decode != 'text') value = decodeHex(value, decode);
    final words = map ?? f.map;
    return FunctionResult(
        function: f.name, outcome: FunctionOutcome.ok, sent: sent, answer: answer, value: value, word: value == null ? null : words[value], ms: ms, confirmed: f.confirmed);
  }

  // ---- text ----

  Future<FunctionResult> _text(ProfileFunction f, ProfileConnection c, {String? code, int? n}) async {
    final cmd = _fill(f.send!, code: code, n: n);
    final sw = Stopwatch()..start();
    final timeout = _timeout(f, c);
    final s = _Conn(await _connect(c, timeout, f));
    try {
      var prefix = '';
      if (c.preamble != null) s.add(c.preamble!);
      switch (c.auth) {
        case 'escvpnet-header':
          final pw = password;
          final hello = [...latin1.encode('ESC/VP.net'), 0x10, 0x03, 0, 0, 0, pw == null ? 0 : 1];
          if (pw != null) {
            final p = List<int>.filled(16, 0)..setRange(0, pw.length.clamp(0, 16), latin1.encode(pw).take(16));
            hello.addAll([0x01, 0x01, ...p]);
          }
          s.add(hello);
          final r = await s.readBytes(16, timeout);
          if (r == null) return _fail(f, cmd, sw, Msg('projector_test.no_hello', 'no ESC/VP.net answer to the hello'));
          final status = r[14];
          if (status == 0x41) return _fail(f, cmd, sw, const Msg('projector_test.password_needed', 'the projector asks for a password (the show has none)'));
          if (status == 0x43) return _fail(f, cmd, sw, const Msg('projector_test.password_wrong', 'the projector refused the password'));
          if (status != 0x20) {
            return _fail(f, cmd, sw, Msg('projector_test.hello_refused', 'ESC/VP.net refused the hello (status ${status.toRadixString(16)})', {'status': status}));
          }
        case 'ntcontrol-md5':
          final g = await s.readUntil('\r', timeout);
          if (g == null) return _fail(f, cmd, sw, const Msg('projector_test.no_greeting', 'no greeting from the projector'));
          final m = RegExp(r'^NTCONTROL 1 (\S+)').firstMatch(g.trim());
          if (m != null) {
            if (password == null) return _fail(f, cmd, sw, const Msg('projector_test.password_needed', 'the projector asks for a password (the show has none)'));
            prefix = md5.convert(latin1.encode('${c.user}:$password:${m[1]}')).toString();
          }
        case 'adcp-sha256':
          final g = await s.readUntil('\r\n', timeout);
          if (g == null) return _fail(f, cmd, sw, const Msg('projector_test.no_greeting', 'no greeting from the projector'));
          if (g.trim() != 'NOKEY') {
            if (password == null) return _fail(f, cmd, sw, const Msg('projector_test.password_needed', 'the projector asks for a password (the show has none)'));
            s.add(latin1.encode('${sha256.convert(latin1.encode('${g.trim()}$password'))}\r\n'));
            final ok = await s.readUntil('\r\n', timeout);
            if (ok == null || ok.trim().toLowerCase() != 'ok') {
              return _fail(f, cmd, sw, const Msg('projector_test.password_wrong', 'the projector refused the password'));
            }
          }
      }
      final t = Stopwatch()..start();
      s.add(utf8.encode('${c.sendPrefix}$prefix$cmd${c.lineEnd}'));
      String? answer;
      while (true) {
        answer = await s.readUntil(c.replyEnd, timeout);
        if (answer == null) break;
        final a = answer.trim();
        if (c.replyIgnore != null && a.isNotEmpty && c.replyIgnore!.hasMatch(a)) continue;
        break;
      }
      final ms = t.elapsedMilliseconds;
      if (answer == null) return _fail(f, cmd, sw, Msg('projector_test.no_answer', 'no answer within ${timeout.inMilliseconds} ms', {'ms': timeout.inMilliseconds}));
      final a = answer.trim();
      if (c.replyError != null && c.replyError!.hasMatch(a)) {
        return FunctionResult(
            function: f.name, outcome: FunctionOutcome.error, sent: cmd, answer: a, ms: ms, confirmed: f.confirmed,
            problem: Msg('projector_test.error_answer', 'the projector answered an error: "$a"', {'answer': a}));
      }
      return _judge(f, cmd, a, ms);
    } finally {
      s.close();
    }
  }

  // ---- bytes ----

  Future<FunctionResult> _bytes(ProfileFunction f, ProfileConnection c, {String? code, int? n}) async {
    final bytes = buildBytes(f.send!, checksum: c.checksum, code: code, n: n);
    final sent = hexOf(bytes);
    final sw = Stopwatch()..start();
    final timeout = _timeout(f, c);
    final s = _Conn(await _connect(c, timeout, f));
    try {
      if (c.preamble != null) s.add(c.preamble!);
      final t = Stopwatch()..start();
      s.add(bytes);
      List<int>? r;
      if (c.replyLength != null) {
        r = await s.readBytes(c.replyLength!, timeout);
      } else if (c.replyLengthAt != null) {
        final head = await s.readBytes(c.replyLengthAt! + 1, timeout);
        if (head != null) {
          final rest = await s.readBytes(head.last + c.replyLengthAdd - head.length, timeout);
          r = rest == null ? null : [...head, ...rest];
        }
      } else {
        r = await s.readUntilByte(c.replyEndByte!, timeout);
      }
      final ms = t.elapsedMilliseconds;
      if (r == null) return _fail(f, sent, sw, Msg('projector_test.no_answer', 'no answer within ${timeout.inMilliseconds} ms', {'ms': timeout.inMilliseconds}));
      final hex = hexOf(r);
      if (c.replyError != null && c.replyError!.hasMatch(hex)) {
        return FunctionResult(
            function: f.name, outcome: FunctionOutcome.error, sent: sent, answer: hex, ms: ms, confirmed: f.confirmed,
            problem: Msg('projector_test.error_answer', 'the projector answered an error: "$hex"', {'answer': hex}));
      }
      return _judge(f, sent, hex, ms, decode: f.decode);
    } finally {
      s.close();
    }
  }

  Future<Socket> _connect(ProfileConnection c, Duration timeout, ProfileFunction f) => Socket.connect(host, _port(c), timeout: timeout);

  FunctionResult _fail(ProfileFunction f, String sent, Stopwatch sw, Msg why) =>
      FunctionResult(function: f.name, outcome: FunctionOutcome.failed, sent: sent, ms: sw.elapsedMilliseconds, problem: why, confirmed: f.confirmed);

  static String _fill(String t, {String? code, int? n}) => t.replaceAll('{code}', code ?? '').replaceAll('{n}', n == null ? '' : '$n');
}

/// A bytes template (`hex:02 00 00 00 00 {cks}`) as bytes: `{code}` = the input's hex byte(s), `{n}` = one byte, `{cks}`
/// = [checksum] of the bytes before it (`sum8`: their sum's low byte, NEC; `sum8-skip1`: without the first, Barco).
List<int> buildBytes(String template, {String checksum = 'none', String? code, int? n}) {
  final out = <int>[];
  final t = template.startsWith('hex:') ? template.substring(4) : template;
  for (final part in t.trim().split(RegExp(r'\s+'))) {
    if (part.isEmpty) continue;
    if (part == '{cks}') {
      final from = checksum == 'sum8-skip1' ? 1 : 0;
      var sum = 0;
      for (var i = from; i < out.length; i++) {
        sum += out[i];
      }
      out.add(sum & 0xff);
    } else if (part == '{code}') {
      out.addAll(hexBytes('hex:${(code ?? '00').trim()}') ?? const [0]);
    } else if (part == '{n}') {
      out.add((n ?? 0) & 0xff);
    } else {
      out.add(int.parse(part, radix: 16));
    }
  }
  return out;
}

String hexOf(List<int> b) => [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join(' ');

/// Group 1's hex (`e8 03`) read as [decode] (`u16le` = 1000).
String decodeHex(String hex, String decode) {
  final b = hexBytes('hex:${hex.trim()}');
  if (b == null || b.isEmpty) return hex;
  int le(int n) {
    var v = 0;
    for (var i = n - 1; i >= 0; i--) {
      v = (v << 8) | (i < b.length ? b[i] : 0);
    }
    return v;
  }

  int be(int n) {
    var v = 0;
    for (var i = 0; i < n; i++) {
      v = (v << 8) | (i < b.length ? b[i] : 0);
    }
    return v;
  }

  return switch (decode) {
    'u8' => '${b.first}',
    'u16le' => '${le(2)}',
    'u16be' => '${be(2)}',
    'u32le' => '${le(4)}',
    'u32be' => '${be(4)}',
    _ => hex,
  };
}

/// A socket's bytes, read as needed.
class _Conn {
  _Conn(this.socket) {
    _sub = socket.listen((d) {
      _buf.addAll(d);
      _wake();
    }, onDone: () {
      _done = true;
      _wake();
    }, onError: (Object _) {
      _done = true;
      _wake();
    }, cancelOnError: true);
  }

  final Socket socket;
  late final StreamSubscription<List<int>> _sub;
  final _buf = <int>[];
  var _done = false;
  Completer<void>? _waiter;

  void _wake() {
    final w = _waiter;
    _waiter = null;
    if (w != null && !w.isCompleted) w.complete();
  }

  void add(List<int> b) => socket.add(b);

  Future<bool> _more(DateTime until) async {
    if (_done) return false;
    final left = until.difference(DateTime.now());
    if (left <= Duration.zero) return false;
    final w = _waiter = Completer<void>();
    try {
      await w.future.timeout(left);
      return true;
    } on TimeoutException {
      return false;
    }
  }

  Future<List<int>?> readBytes(int n, Duration timeout) async {
    final until = DateTime.now().add(timeout);
    while (_buf.length < n) {
      if (!await _more(until)) return null;
    }
    final out = _buf.sublist(0, n);
    _buf.removeRange(0, n);
    return out;
  }

  Future<List<int>?> readUntilByte(int end, Duration timeout) async {
    final until = DateTime.now().add(timeout);
    while (true) {
      final i = _buf.indexOf(end);
      if (i >= 0) {
        final out = _buf.sublist(0, i + 1);
        _buf.removeRange(0, i + 1);
        return out;
      }
      if (!await _more(until)) return null;
    }
  }

  /// The text before [end] (the end taken off); null after the timeout or a close.
  Future<String?> readUntil(String end, Duration timeout) async {
    final until = DateTime.now().add(timeout);
    final e = utf8.encode(end);
    while (true) {
      final i = _indexOf(e);
      if (i >= 0) {
        final out = utf8.decode(_buf.sublist(0, i), allowMalformed: true);
        _buf.removeRange(0, i + e.length);
        return out;
      }
      if (!await _more(until)) return null;
    }
  }

  int _indexOf(List<int> e) {
    outer:
    for (var i = 0; i + e.length <= _buf.length; i++) {
      for (var k = 0; k < e.length; k++) {
        if (_buf[i + k] != e[k]) continue outer;
      }
      return i;
    }
    return -1;
  }

  void close() {
    unawaited(_sub.cancel());
    socket.destroy();
  }
}

// ---- Test each function (item 27c) ------------------------------------------------------------------------

/// What the test may do: the reversible changes always (mute on then off, shutter close then open, the input set to
/// the one it shows); the lens and power only when asked; nothing at all that changes the projector while a film is
/// loaded (the queries only).
class ProfileTestPlan {
  const ProfileTestPlan({this.includePower = false, this.includeLens = false, this.filmLoaded = false});
  final bool includePower;
  final bool includeLens;
  final bool filmLoaded;
}

/// Tries every function of [runner]'s profile in [profileFunctions]' order; [progress] hears each result.
Future<List<FunctionResult>> testProfileFunctions(ProfileRunner runner, {ProfileTestPlan plan = const ProfileTestPlan(), void Function(FunctionResult)? progress}) async {
  final out = <FunctionResult>[];
  final p = runner.profile;
  String? currentInput;
  FunctionResult skip(String fn, Msg why) => FunctionResult(function: fn, outcome: FunctionOutcome.skipped, problem: why, confirmed: p.functions[fn]?.confirmed ?? true);
  for (final fn in profileFunctions) {
    if (!p.functions.containsKey(fn)) continue;
    FunctionResult r;
    if (plan.filmLoaded && !profileQueries.contains(fn)) {
      r = skip(fn, const Msg('projector_test.skip_film', 'not while a film is loaded'));
    } else if ((fn == 'power.off' || fn == 'power.on') && !plan.includePower) {
      r = skip(fn, const Msg('projector_test.skip_power', 'turns the projector off (tick "power off and on" to include it)'));
    } else if (fn == 'lens.memory' && !plan.includeLens) {
      r = skip(fn, const Msg('projector_test.skip_lens', 'moves the lens (tick "lens" to include it)'));
    } else if (fn == 'input.select') {
      final f = p.functions[fn]!;
      final code = currentInput == null ? null : _inputCode(f, currentInput);
      r = code == null
          ? skip(fn, const Msg('projector_test.skip_input', 'the input shown now is not known: not changed'))
          : await runner(fn, code: code);
    } else if (fn == 'lens.memory') {
      r = await runner(fn, n: 1);
    } else {
      r = await runner(fn);
    }
    if (fn == 'input.state' && r.ok) currentInput = r.value ?? r.answer;
    out.add(r);
    progress?.call(r);
  }
  return out;
}

/// The code of the input [shown] (as input.state answered it): one of the profile's inputs, or the answer itself.
String? _inputCode(ProfileFunction f, String shown) {
  final s = shown.trim();
  if (s.isEmpty) return null;
  for (final i in f.inputs) {
    if (i.code.toLowerCase() == s.toLowerCase()) return i.code;
  }
  return f.inputs.isEmpty ? s : null;
}

/// The short report to share: the projector, the profile, each function's outcome, answer and time.
String profileTestReport(ProjectorProfile p, String host, List<FunctionResult> results, {required DateTime at, String model = '', String serial = ''}) {
  final b = StringBuffer()
    ..writeln('EcoFrames Show Player - projector function test')
    ..writeln('When:     ${at.toIso8601String()}')
    ..writeln('Address:  $host')
    ..writeln('Model:    ${model.isEmpty ? '-' : model}${serial.isEmpty ? '' : '  serial $serial'}')
    ..writeln('Profile:  ${p.id} (${p.label}; ${p.tested ? 'tested' : 'NOT TESTED on a real projector'}; ${p.user ? 'imported' : 'shipped'}: ${p.file})')
    ..writeln();
  final ok = results.where((r) => r.ok).length;
  b.writeln('$ok of ${results.length} functions answered as expected.');
  b.writeln();
  for (final r in results) {
    b.write('${r.function.padRight(18)} ${r.outcome.name.toUpperCase().padRight(11)} ${'${r.ms} ms'.padLeft(8)}');
    if (r.sent.isNotEmpty) b.write('  sent "${r.sent}"');
    if (r.answer != null) b.write('  answer "${r.answer!.trim()}"');
    if (r.word != null) b.write(' = ${r.word}');
    if (!r.confirmed) b.write('  (command not checked against the maker\'s document)');
    if (r.problem != null) b.write('  - ${r.problem!.en}');
    b.writeln();
  }
  return b.toString();
}
