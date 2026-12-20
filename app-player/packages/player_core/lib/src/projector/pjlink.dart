// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// PJLink class 1 (JBMIA's projector control over the network, TCP 4352; the design notes of the player
/// "Projector"): the commands, the projector's answers in types, and a client that opens one
/// connection per exchange, sends its commands and closes it again, every step under a timeout.
///
/// The protocol in short: the projector greets with `PJLINK 0` (no password) or `PJLINK 1 <random>`
/// (authentication on: the first command on the connection is prefixed with md5(random + password)
/// as 32 lower-case hex digits); a command is `%1POWR ?` or `%1POWR 1` and a CR, at most 136 bytes;
/// the answer is `%1POWR=1`, `%1POWR=OK` or `%1POWR=ERR3`; a wrong password is answered
/// `PJLINK ERRA` and the projector closes the connection.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../msg.dart';

/// What `POWR ?` answers.
enum ProjectorPower {
  off(0),
  on(1),
  cooling(2),
  warming(3);

  const ProjectorPower(this.code);

  final int code;

  static ProjectorPower? fromCode(String s) => switch (s.trim()) {
        '0' => off,
        '1' => on,
        '2' => cooling,
        '3' => warming,
        _ => null,
      };
}

/// What `AVMT ?` answers: the picture and the sound muted or not.
class AvMute {
  const AvMute({required this.video, required this.audio});

  final bool video;
  final bool audio;

  bool get any => video || audio;

  /// `11` picture muted, `21` sound muted, `31` both; `10`, `20`, `30` the same unmuted (the
  /// other part as it is: PJLink class 1 reports `30` for "nothing muted").
  static AvMute? parse(String s) => switch (s.trim()) {
        '11' => const AvMute(video: true, audio: false),
        '21' => const AvMute(video: false, audio: true),
        '31' => const AvMute(video: true, audio: true),
        '10' || '20' || '30' => const AvMute(video: false, audio: false),
        _ => null,
      };

  @override
  bool operator ==(Object other) => other is AvMute && other.video == video && other.audio == audio;

  @override
  int get hashCode => Object.hash(video, audio);

  @override
  String toString() => 'AvMute(video: $video, audio: $audio)';
}

/// A projector input: two digits, the type (1 RGB, 2 VIDEO, 3 DIGITAL, 4 STORAGE, 5 NETWORK) and
/// the number of that type (`31` = DIGITAL 1, usually the first HDMI).
class PjlinkInput {
  const PjlinkInput(this.code);

  final String code;

  static final _re = RegExp(r'^[1-5][1-9]$');

  static bool valid(String code) => _re.hasMatch(code);

  int get type => int.parse(code[0]);
  int get number => int.parse(code[1]);

  String get typeName => switch (type) {
        1 => 'RGB',
        2 => 'VIDEO',
        3 => 'DIGITAL',
        4 => 'STORAGE',
        5 => 'NETWORK',
        _ => '?',
      };

  /// `DIGITAL 1`.
  String get label => '$typeName $number';

  static PjlinkInput? parse(String s) => valid(s.trim()) ? PjlinkInput(s.trim()) : null;

  /// `INST ?`: the inputs, separated by spaces.
  static List<PjlinkInput> parseList(String s) =>
      [for (final c in s.trim().split(RegExp(r'\s+'))) if (valid(c)) PjlinkInput(c)];

  @override
  bool operator ==(Object other) => other is PjlinkInput && other.code == code;

  @override
  int get hashCode => code.hashCode;

  @override
  String toString() => label;
}

/// One lamp of `LAMP ?`: its hours and whether it is lit.
class PjlinkLamp {
  const PjlinkLamp({required this.hours, required this.on});

  final int hours;
  final bool on;

  /// `1200 1` or `1200 1 300 0` (two lamps); null when it is not that.
  static List<PjlinkLamp>? parseList(String s) {
    final parts = s.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.length.isOdd) return null;
    final out = <PjlinkLamp>[];
    for (var i = 0; i < parts.length; i += 2) {
      final h = int.tryParse(parts[i]);
      final on = parts[i + 1];
      if (h == null || h < 0 || (on != '0' && on != '1')) return null;
      out.add(PjlinkLamp(hours: h, on: on == '1'));
    }
    return out;
  }

  @override
  bool operator ==(Object other) => other is PjlinkLamp && other.hours == hours && other.on == on;

  @override
  int get hashCode => Object.hash(hours, on);
}

/// The parts `ERST ?` reports on, in its order.
enum ProjectorPart { fan, lamp, temperature, cover, filter, other }

enum PartStatus { ok, warning, error }

/// What `ERST ?` answers: six digits, one per [ProjectorPart] (0 fine, 1 a warning, 2 an error).
class PjlinkErrors {
  const PjlinkErrors(this.parts);

  final Map<ProjectorPart, PartStatus> parts;

  static const none = PjlinkErrors({});

  PartStatus of(ProjectorPart p) => parts[p] ?? PartStatus.ok;

  List<ProjectorPart> get warnings => [for (final p in ProjectorPart.values) if (of(p) == PartStatus.warning) p];
  List<ProjectorPart> get errors => [for (final p in ProjectorPart.values) if (of(p) == PartStatus.error) p];
  bool get allOk => warnings.isEmpty && errors.isEmpty;

  static PjlinkErrors? parse(String s) {
    final t = s.trim();
    if (!RegExp(r'^[0-2]{6}$').hasMatch(t)) return null;
    return PjlinkErrors({
      for (var i = 0; i < 6; i++) ProjectorPart.values[i]: PartStatus.values[int.parse(t[i])],
    });
  }

  @override
  bool operator ==(Object other) =>
      other is PjlinkErrors && ProjectorPart.values.every((p) => other.of(p) == of(p));

  @override
  int get hashCode => Object.hashAll([for (final p in ProjectorPart.values) of(p)]);
}

/// One class 1 command: a four-letter name and its parameter (`?` asks).
class PjlinkCommand {
  const PjlinkCommand(this.name, this.param, {this.cls = 1});

  final String name;
  final String param;

  /// 0.49.0 (P15): the PJLink class of the command (2 for INNM: the input's own name).
  final int cls;

  static const power = PjlinkCommand('POWR', '?');
  static const avMute = PjlinkCommand('AVMT', '?');
  static const input = PjlinkCommand('INPT', '?');
  static const inputs = PjlinkCommand('INST', '?');
  static const lamp = PjlinkCommand('LAMP', '?');
  static const errors = PjlinkCommand('ERST', '?');
  static const projectorName = PjlinkCommand('NAME', '?');
  static const maker = PjlinkCommand('INF1', '?');
  static const model = PjlinkCommand('INF2', '?');
  static const info = PjlinkCommand('INFO', '?');
  static const projectorClass = PjlinkCommand('CLSS', '?');

  /// 0.49.0 (P15, item 26): class 2 `SNUM ?`: the serial number (the projector's identity, remembered per venue).
  static const serialNumber = PjlinkCommand('SNUM', '?', cls: 2);

  static PjlinkCommand powerSet(bool on) => PjlinkCommand('POWR', on ? '1' : '0');

  /// `AVMT 31` mutes the picture and the sound, `AVMT 30` lifts both.
  static PjlinkCommand avMuteSet(bool on) => PjlinkCommand('AVMT', on ? '31' : '30');
  static PjlinkCommand inputSet(String code) => PjlinkCommand('INPT', code);

  /// 0.49.0 (P15, the screening test of 2026-10-28): class 2 `INNM ?32`: the input's own name (HDMI1 on the
  /// EB-L530U, where class 1 says only DIGITAL 2).
  static PjlinkCommand inputName(String code) => PjlinkCommand('INNM', '?$code', cls: 2);

  bool get isQuery => param == '?';

  /// As sent, without the CR (and never with the password's digest).
  String get text => '%$cls$name $param';

  @override
  bool operator ==(Object other) => other is PjlinkCommand && other.name == name && other.param == param && other.cls == cls;

  @override
  int get hashCode => Object.hash(name, param, cls);

  @override
  String toString() => text;
}

/// The answer to one command: its value (`1`, `OK`, `Room 1`), or ERR1..ERR4.
class PjlinkReply {
  const PjlinkReply(this.command, {this.value, this.error, this.ms = 0});

  final PjlinkCommand command;

  /// The text after `=`; null when the projector answered an error.
  final String? value;

  /// 1..4 for ERR1..ERR4; null when it answered a value.
  final int? error;

  /// How long the answer took (from sending the command).
  final int ms;

  bool get ok => error == null;

  /// The answer as the projector wrote it after `=` (`1`, `OK`, `ERR3`).
  String get answer => error == null ? value ?? '' : 'ERR$error';

  /// The operator's words for an error answer; null for a value.
  Msg? get problem => error == null ? null : PjlinkException.errMsg(command, error!);

  @override
  String toString() => '${command.text} -> $answer';
}

/// The projector cannot be reached, does not answer in time, refuses the password or answers
/// something that is not PJLink. [msg] says it in words.
class PjlinkException implements Exception {
  PjlinkException(this.msg);

  final Msg msg;

  static Msg errMsg(PjlinkCommand c, int err) => switch (err) {
        1 => Msg('projector.err1', 'The projector does not know ${c.text} (ERR1)', {'command': c.text}),
        2 => Msg('projector.err2', 'The projector refused the value of ${c.text} (ERR2)', {'command': c.text}),
        3 => Msg('projector.err3',
            'The projector cannot do ${c.text} now (ERR3: busy, e.g. warming up or cooling down)', {'command': c.text}),
        _ => Msg('projector.err4', 'The projector reports a failure for ${c.text} (ERR4)', {'command': c.text}),
      };

  @override
  String toString() => msg.en;
}

/// Talks to one projector: [run] connects, reads the greeting, sends the commands one by one on that
/// connection (the first with the password's digest when authentication is on) and closes it.
/// Every step waits at most [timeout].
class PjlinkClient {
  PjlinkClient(this.host, {this.port = 4352, String? password, this.timeout = const Duration(seconds: 5)})
      : _password = password; // ignore: prefer_initializing_formals

  final String host;
  final int port;
  final Duration timeout;

  /// Never in a message, a log line or [toString].
  final String? _password;

  bool get hasPassword => _password != null;

  /// PJLink's longest command line, the digest and the CR included.
  static const maxCommandBytes = 136;

  /// The digest for the greeting's [random] and the [password]: md5 as 32 lower-case hex digits.
  static String digest(String random, String password) => md5.convert(latin1.encode('$random$password')).toString();

  String get _where => '$host:$port';

  /// Sends [commands] on one connection. An ERR1..ERR4 answer is a [PjlinkReply] with its error (the
  /// next commands are still sent); a timeout, a refused connection, a wrong password or an answer
  /// that is not PJLink throws [PjlinkException].
  Future<List<PjlinkReply>> run(List<PjlinkCommand> commands) async {
    final ms = timeout.inMilliseconds;
    final Socket socket;
    final sw = Stopwatch()..start();
    try {
      socket = await Socket.connect(host, port, timeout: timeout);
    } on SocketException catch (e) {
      final code = e.osError?.errorCode;
      // ECONNREFUSED: Linux 111, macOS 61, Windows WSAECONNREFUSED 10061.
      if (code == 111 || code == 61 || code == 10061) {
        throw PjlinkException(Msg('projector.refused',
            'The projector at $_where refused the connection (is its network control (PJLink) on, and the address right?)',
            {'host': host, 'port': port}));
      }
      if (sw.elapsed >= timeout || e.message.toLowerCase().contains('timed out')) {
        throw PjlinkException(_timeoutMsg('connect', ms));
      }
      final why = e.osError?.message.trim().isNotEmpty == true ? e.osError!.message.trim() : e.message;
      throw PjlinkException(Msg('projector.unreachable', 'The projector at $_where cannot be reached: $why',
          {'host': host, 'port': port, 'error': why}));
    }
    final lines = _LineReader(socket);
    try {
      final greeting = await lines.next(timeout);
      if (greeting == null) throw PjlinkException(_closedMsg());
      if (greeting == _timedOut) throw PjlinkException(_timeoutMsg('greeting', ms));
      String? prefix;
      if (greeting == 'PJLINK 0') {
        prefix = null;
      } else if (greeting.startsWith('PJLINK 1 ')) {
        final random = greeting.substring(9).trim();
        final pw = _password;
        if (pw == null) {
          throw PjlinkException(Msg('projector.password_needed',
              'The projector at $_where asks for a password (PJLink authentication is on) but the show file has none '
                  '(projector.pjlink.password)',
              {'host': host, 'port': port}));
        }
        prefix = digest(random, pw);
      } else if (greeting == 'PJLINK ERRA') {
        throw PjlinkException(_authMsg());
      } else {
        throw PjlinkException(Msg('projector.bad_answer', 'The answer from $_where is not PJLink: "${_short(greeting)}"',
            {'host': host, 'command': 'greeting', 'answer': _short(greeting)}));
      }
      final out = <PjlinkReply>[];
      for (final c in commands) {
        final line = '${prefix ?? ''}${c.text}\r';
        prefix = null;
        final bytes = latin1.encode(line);
        if (bytes.length > maxCommandBytes) throw ArgumentError('PJLink command too long: ${c.text}');
        final t = Stopwatch()..start();
        socket.add(bytes);
        await socket.flush();
        String? answer;
        // Class 2 projectors may send notices (`%2LKUP=...`) between answers: they are skipped.
        do {
          answer = await lines.next(timeout);
        } while (answer != null &&
            answer != _timedOut &&
            answer.startsWith('%2') &&
            !(c.cls == 2 && answer.toUpperCase().startsWith('%2${c.name}=')));
        if (answer == _timedOut) throw PjlinkException(_timeoutMsg('answer to ${c.text}', ms));
        if (answer == null) throw PjlinkException(_closedMsg());
        if (answer == 'PJLINK ERRA') throw PjlinkException(_authMsg());
        out.add(_parse(c, answer, t.elapsedMilliseconds));
      }
      return out;
    } finally {
      lines.cancel();
      socket.destroy();
    }
  }

  /// One command alone (its own connection).
  Future<PjlinkReply> send(PjlinkCommand c) async => (await run([c])).single;

  PjlinkReply _parse(PjlinkCommand c, String answer, int ms) {
    final head = '%${c.cls}${c.name}=';
    if (!answer.toUpperCase().startsWith(head)) {
      throw PjlinkException(Msg('projector.bad_answer',
          'The projector\'s answer to ${c.text} is not understood: "${_short(answer)}"',
          {'host': host, 'command': c.text, 'answer': _short(answer)}));
    }
    final v = answer.substring(head.length);
    final m = RegExp(r'^ERR([1-4])$').firstMatch(v.trim());
    if (m != null) return PjlinkReply(c, error: int.parse(m[1]!), ms: ms);
    return PjlinkReply(c, value: v, ms: ms);
  }

  Msg _timeoutMsg(String step, int ms) => Msg('projector.timeout',
      'No answer from the projector at $_where within $ms ms ($step)', {'host': host, 'port': port, 'ms': ms, 'step': step});

  Msg _closedMsg() => Msg('projector.closed', 'The projector at $_where closed the connection', {'host': host, 'port': port});

  Msg _authMsg() => Msg(
      'projector.auth_failed',
      'The projector at $_where refused the password (PJLINK ERRA): check projector.pjlink.password in the show file',
      {'host': host, 'port': port});

  static String _short(String s) => s.length > 60 ? '${s.substring(0, 60)}...' : s;

  @override
  String toString() => 'PjlinkClient($_where${hasPassword ? ', password set' : ''})';
}

const _timedOut = '\u0000timeout';

/// The connection's lines (CR, LF or CR LF), one at a time.
class _LineReader {
  _LineReader(Stream<List<int>> s) {
    _sub = s.listen(_onData, onError: (Object _) => _finish(), onDone: _finish, cancelOnError: true);
  }

  late final StreamSubscription<List<int>> _sub;
  final _bytes = <int>[];
  final _lines = Queue<String>();
  Completer<String?>? _waiter;
  var _done = false;

  void _onData(List<int> data) {
    for (final b in data) {
      if (b == 13 || b == 10) {
        if (_bytes.isNotEmpty) {
          _push(utf8.decode(_bytes, allowMalformed: true));
          _bytes.clear();
        }
      } else if (_bytes.length < 4096) {
        _bytes.add(b);
      }
    }
  }

  void _push(String line) {
    final w = _waiter;
    if (w != null && !w.isCompleted) {
      _waiter = null;
      w.complete(line);
    } else {
      _lines.add(line);
    }
  }

  void _finish() {
    _done = true;
    final w = _waiter;
    _waiter = null;
    if (w != null && !w.isCompleted) w.complete(null);
  }

  /// The next line; null when the connection closed; [_timedOut] after [timeout].
  Future<String?> next(Duration timeout) async {
    if (_lines.isNotEmpty) return _lines.removeFirst();
    if (_done) return null;
    final w = Completer<String?>();
    _waiter = w;
    return w.future.timeout(timeout, onTimeout: () {
      if (identical(_waiter, w)) _waiter = null;
      return _timedOut;
    });
  }

  void cancel() => unawaited(_sub.cancel());
}
