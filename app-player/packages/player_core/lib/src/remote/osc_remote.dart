// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// OSC in (P8, the design notes of the player "Remote control (OSC in)"): a remote such as a Stream Deck with
/// Bitfocus Companion, or a lighting desk, sends GO, play, pause, BLACKOUT, the playlist's next and
/// previous item and the holding picture as OSC 1.0 messages over UDP.
///
/// - **Off by default.** When on it listens on 127.0.0.1 only, unless the show file (`osc_in.lan`)
///   or the Settings allow the network, with a list of the allowed addresses.
/// - **The keys' rules.** Every command does what its key does, with the same refusals: a command
///   that would need the operator's confirmation (pausing or interrupting a film that plays) is
///   refused with the reason and never answered remotely; while the operator has a window open (an
///   editor, a question, the settings) only BLACKOUT is taken. **BLACKOUT is always taken.**
/// - Every command and every refusal goes to the show log (`remote`), and so into the report.
/// - Optional replies to the sender for Companion's buttons: the outcome of each command, and the
///   state, the item, the timecode and BLACKOUT, pushed when they change.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import '../cues/osc.dart';
import '../engine/player_state.dart';
import '../engine/show_engine.dart';
import '../msg.dart';
import '../timecode.dart';

/// The address space: `/showplayer/<command>`.
const remotePrefix = '/showplayer/';

/// The commands a remote can send.
enum RemoteCommand {
  /// Space when no film plays: the armed or due timed start, the paused film, else the selected item.
  go('go'),

  /// The same as [go] (Companion's Play button).
  play('play'),

  /// Space while a film plays: refused, because the key asks the operator first.
  pause('pause'),

  /// BLACKOUT: argument 1 = on, 0 = off, none = toggle. Always taken.
  blackout('blackout'),

  /// The playlist's selection one item down / up (Down / Up); the projector does not change.
  next('next'),
  previous('previous'),

  /// The holding picture (H).
  holding('holding'),

  /// Only the replies: the state, the item, the timecode, BLACKOUT.
  state('state');

  const RemoteCommand(this.word);

  final String word;

  String get path => '$remotePrefix$word';

  static RemoteCommand? byWord(String w) {
    for (final c in values) {
      if (c.word == w) return c;
    }
    return null;
  }
}

/// One message from a remote, understood.
class RemoteRequest {
  const RemoteRequest(this.command, {this.on});

  final RemoteCommand command;

  /// For BLACKOUT: true on, false off, null toggle.
  final bool? on;

  /// The request in [m], or null with the reason in [why] for anything else.
  static RemoteRequest? parse(OscMessage m, {void Function(Msg why)? why}) {
    if (!m.path.startsWith(remotePrefix)) {
      why?.call(Msg('remote.unknown', 'not a Show Player command: ${m.path}', {'path': m.path}));
      return null;
    }
    final c = RemoteCommand.byWord(m.path.substring(remotePrefix.length));
    if (c == null) {
      why?.call(Msg('remote.unknown', 'not a Show Player command: ${m.path}', {'path': m.path}));
      return null;
    }
    if (c == RemoteCommand.blackout && m.args.isNotEmpty) {
      final a = m.args.first;
      final on = switch (a) {
        int() => a != 0,
        double() => a != 0,
        String() => const {'1', 'on', 'true'}.contains(a.toLowerCase()) ? true : (const {'0', 'off', 'false'}.contains(a.toLowerCase()) ? false : null),
        _ => null,
      };
      if (on == null) {
        why?.call(Msg('remote.bad_arg', 'BLACKOUT takes 1 (on), 0 (off) or nothing (toggle), not "$a"', {'arg': '$a'}));
        return null;
      }
      return RemoteRequest(c, on: on);
    }
    return RemoteRequest(c);
  }
}

/// What the rules make of a request in a state.
class RemoteDecision {
  const RemoteDecision.run(this.action, {this.select})
      : refusal = null,
        nothing = null;
  const RemoteDecision.refuse(Msg this.refusal)
      : action = null,
        select = null,
        nothing = null;
  const RemoteDecision.nothing(Msg this.nothing)
      : action = null,
        select = null,
        refusal = null;

  /// The operator action to run (as its key would), or null.
  final PlayerAction? action;

  /// A new selection (next, previous) instead of an action.
  final int? select;

  /// Why it is refused (logged, and in the reply).
  final Msg? refusal;

  /// Taken, but there was nothing to do (BLACKOUT already on, pause while paused).
  final Msg? nothing;
}

/// The rules, the same as the keys' (the design notes of the player "Remote control (OSC in)").
abstract final class RemoteRules {
  static const dialogOpen = Msg('remote.dialog',
      'The operator has a window open (an editor, a question or the settings): only BLACKOUT is taken now.');

  static RemoteDecision decide(RemoteRequest r, PlayerState s,
      {required bool dialogOpen, required bool Function(PlayerAction a) needsConfirmation}) {
    // BLACKOUT is always taken: the safety key never asks and works in every window.
    if (r.command == RemoteCommand.blackout) {
      final want = r.on ?? !s.blackout;
      if (want == s.blackout) {
        return RemoteDecision.nothing(Msg(want ? 'remote.blackout_already_on' : 'remote.blackout_already_off',
            want ? 'BLACKOUT is already on' : 'BLACKOUT is already off'));
      }
      return const RemoteDecision.run(PlayerAction.blackout);
    }
    if (r.command == RemoteCommand.state) return const RemoteDecision.nothing(Msg('remote.state', 'the state'));
    if (dialogOpen) return const RemoteDecision.refuse(RemoteRules.dialogOpen);
    switch (r.command) {
      case RemoteCommand.go || RemoteCommand.play:
        if (s.filmPlaying) {
          return const RemoteDecision.nothing(Msg('remote.already_playing', 'the film is already playing'));
        }
        return const RemoteDecision.run(PlayerAction.playPause);
      case RemoteCommand.pause:
        if (!s.filmPlaying) return const RemoteDecision.nothing(Msg('remote.not_playing', 'no film is playing'));
        // Pausing a film that plays asks the operator first: never answered remotely.
        return RemoteDecision.refuse(_asks(PlayerAction.playPause, needsConfirmation));
      case RemoteCommand.holding:
        if (needsConfirmation(PlayerAction.holding)) return RemoteDecision.refuse(_asks(PlayerAction.holding, needsConfirmation));
        return const RemoteDecision.run(PlayerAction.holding);
      case RemoteCommand.next || RemoteCommand.previous:
        final n = s.show.items.length;
        if (n == 0) return const RemoteDecision.refuse(Msg('engine.playlist_empty', 'The playlist is empty.'));
        final to = (s.selected + (r.command == RemoteCommand.next ? 1 : -1)).clamp(0, n - 1);
        if (to == s.selected) {
          return RemoteDecision.nothing(Msg(r.command == RemoteCommand.next ? 'remote.last_item' : 'remote.first_item',
              r.command == RemoteCommand.next ? 'the selection is on the last item' : 'the selection is on the first item'));
        }
        return RemoteDecision.run(null, select: to);
      case RemoteCommand.blackout || RemoteCommand.state:
        throw StateError('handled above');
    }
  }

  static Msg _asks(PlayerAction a, bool Function(PlayerAction a) needs) => Msg('remote.needs_operator',
      'A film is playing: ${a == PlayerAction.playPause ? 'pausing it' : 'interrupting it'} asks the operator first, so a remote cannot do it. Press the key on the laptop.',
      {'action': a.name});
}

/// What a command became: for the log, the reply and the tests.
class RemoteOutcome {
  const RemoteOutcome(this.request, {this.done = false, this.reason});

  final RemoteRequest request;

  /// Carried out (or nothing to do): true; refused: false.
  final bool done;

  /// The refusal, or what "nothing to do" meant.
  final Msg? reason;
}

/// The app's side: the state, the operator's open windows and the commands, as the keys run them.
abstract class RemoteHost {
  PlayerState get remoteState;

  /// The operator has a dialog or an editor open (the keys are off but BLACKOUT).
  bool get dialogOpen;

  bool needsConfirmation(PlayerAction a);

  /// Runs [a] as its key does (logged as an action). Throws [EngineRefused] with the reason.
  Future<void> perform(PlayerAction a);

  void select(int index);
}

/// The input's settings (the show file's `osc_in`, or the Settings').
class OscInConfig {
  const OscInConfig({this.on = false, this.port = defaultPort, this.lan = false, this.allow = const [], this.reply = true, this.replyPort});

  /// Not a well-known port of QLab (53000), Companion (12321), Eos (8000/3032) or TouchOSC (8000/9000).
  static const defaultPort = 7700;

  final bool on;
  final int port;

  /// Listen on every network of the laptop (else 127.0.0.1 only); only [allow]'s senders are heard.
  final bool lan;

  /// IPv4 addresses (`192.168.1.20`) or networks (`192.168.1.0/24`) allowed when [lan] is on;
  /// 127.0.0.1 is always allowed.
  final List<String> allow;

  /// Replies to the sender: the outcome of each command, and the state when it changes.
  final bool reply;

  /// The port the replies go to on the sender (Companion's feedback port); null = where it sent from.
  final int? replyPort;

  static const keys = {'on', 'port', 'lan', 'allow', 'reply', 'reply_port'};

  /// The show file's `osc_in` (absent or null = none); problems by field into [p].
  static OscInConfig? parse(Object? raw, List<String> p, {String at = 'osc_in'}) {
    if (raw == null) return null;
    if (raw is! Map<String, Object?>) {
      p.add('$at: must be an object');
      return null;
    }
    final before = p.length;
    bool flag(String k, bool def) {
      final v = raw[k];
      if (v == null) return def;
      if (v is bool) return v;
      p.add('$at.$k: must be true or false');
      return def;
    }

    int? port(String k, int? def) {
      final v = raw[k];
      if (v == null) return def;
      if (v is int && v >= 1024 && v <= 65535) return v;
      p.add('$at.$k: must be a whole number from 1024 to 65535');
      return def;
    }

    final on = flag('on', false);
    final lan = flag('lan', false);
    final reply = flag('reply', true);
    final pt = port('port', defaultPort)!;
    final rp = port('reply_port', null);
    final allow = <String>[];
    final a = raw['allow'];
    if (a != null) {
      if (a is! List<Object?>) {
        p.add('$at.allow: must be a list of addresses');
      } else {
        for (var i = 0; i < a.length; i++) {
          final v = a[i];
          if (v is! String || AllowRule.tryParse(v) == null) {
            p.add('$at.allow[$i]: "$v" is not an IPv4 address or network (192.168.1.20, 192.168.1.0/24)');
          } else {
            allow.add(v);
          }
        }
      }
    }
    if (lan && allow.isEmpty && p.length == before) {
      p.add('$at.allow: list the addresses allowed on the network (lan is true)');
    }
    return OscInConfig(on: on, port: pt, lan: lan, allow: allow, reply: reply, replyPort: rp);
  }

  Map<String, Object?> toJson() => {
        'on': on,
        'port': port,
        'lan': lan,
        'allow': [...allow],
        'reply': reply,
        if (replyPort != null) 'reply_port': replyPort,
      };

  /// [address] may send commands.
  bool allows(InternetAddress address) {
    if (address.isLoopback) return true;
    if (!lan) return false;
    for (final a in allow) {
      if (AllowRule.tryParse(a)?.matches(address) ?? false) return true;
    }
    return false;
  }

  @override
  bool operator ==(Object other) =>
      other is OscInConfig &&
      other.on == on &&
      other.port == port &&
      other.lan == lan &&
      other.reply == reply &&
      other.replyPort == replyPort &&
      other.allow.join(',') == allow.join(',');

  @override
  int get hashCode => Object.hash(on, port, lan, reply, replyPort, allow.join(','));

  @override
  String toString() => on ? '${lan ? 'the network' : '127.0.0.1'}:$port${lan ? ' (${allow.join(', ')})' : ''}' : 'off';
}

/// Where the Settings put the input (they win over the show file).
enum RemoteMode {
  /// As the show file says (its `osc_in`; absent = off). The default.
  show('show'),
  off('off'),

  /// On, 127.0.0.1 only (a Companion on this laptop).
  local('local'),

  /// On, the network, the Settings' allowed addresses.
  lan('lan');

  const RemoteMode(this.json);

  final String json;

  static RemoteMode byJson(Object? j) => values.firstWhere((m) => m.json == j, orElse: () => RemoteMode.show);
}

/// The input as this run uses it: the Settings' [mode] over the show file's [fromShow].
OscInConfig effectiveOscIn({required RemoteMode mode, OscInConfig? fromShow, int? port, List<String> allow = const []}) {
  final base = fromShow ?? const OscInConfig();
  final p = port ?? base.port;
  return switch (mode) {
    RemoteMode.show => base,
    RemoteMode.off => OscInConfig(port: p, reply: base.reply, replyPort: base.replyPort),
    RemoteMode.local => OscInConfig(on: true, port: p, reply: base.reply, replyPort: base.replyPort),
    RemoteMode.lan => OscInConfig(
        on: true, port: p, lan: allow.isNotEmpty, allow: allow, reply: base.reply, replyPort: base.replyPort),
  };
}

/// One allowed address or network.
class AllowRule {
  const AllowRule._(this.bits, this.prefix);

  final int bits;
  final int prefix;

  static AllowRule? tryParse(String s) {
    final parts = s.trim().split('/');
    if (parts.length > 2) return null;
    final ip = _ipv4(parts[0]);
    if (ip == null) return null;
    final prefix = parts.length == 2 ? int.tryParse(parts[1]) : 32;
    if (prefix == null || prefix < 8 || prefix > 32) return null;
    return AllowRule._(ip, prefix);
  }

  bool matches(InternetAddress a) {
    if (a.type != InternetAddressType.IPv4) return false;
    final ip = _ipv4(a.address);
    if (ip == null) return false;
    final mask = prefix == 0 ? 0 : (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF;
    return (ip & mask) == (bits & mask);
  }

  static int? _ipv4(String s) {
    final o = s.split('.');
    if (o.length != 4) return null;
    var v = 0;
    for (final x in o) {
      final n = int.tryParse(x);
      if (n == null || n < 0 || n > 255 || x.isEmpty || x.length > 3) return null;
      v = (v << 8) | n;
    }
    return v;
  }
}

/// The state word sent to remotes.
String remoteStateWord(PlayerState s) {
  if (s.output == Output.film) {
    if (s.armed) return 'armed';
    if (s.ended) return 'ended';
    if (!s.paused) return 'playing';
    return s.started ? 'paused' : 'cued';
  }
  return s.output == Output.holding ? 'holding' : 'black';
}

/// The UDP input: listens, checks the sender, runs the rules, logs, replies.
class OscRemote {
  OscRemote({
    required this.host,
    required this.log,
    this.words,
    this.listenerFor = const Duration(minutes: 10),
    Future<RawDatagramSocket> Function(InternetAddress address, int port)? bind,
  }) : _bind = bind ?? ((a, p) => RawDatagramSocket.bind(a, p, reuseAddress: false));
  // (not shared: Dart's default lets a second socket bind the same port, and the datagrams are then
  // split between them; another program on the port now makes it "cannot listen" with the reason, P8)

  final RemoteHost host;

  /// The show log's writer (`remote`, `remote_refused_sender`, `osc_in`).
  final void Function(String type, Map<String, Object?> data) log;

  /// A refusal in the operator's language for the reply (default: English).
  final String Function(Msg m)? words;

  /// A sender gets the state pushed for this long after its last message.
  final Duration listenerFor;
  final Future<RawDatagramSocket> Function(InternetAddress address, int port) _bind;

  RawDatagramSocket? _socket;
  StreamSubscription<RawSocketEvent>? _sub;
  OscInConfig _config = const OscInConfig();
  final _listeners = <String, ({InternetAddress address, int port, DateTime last})>{};
  final _refusedSenders = <String, DateTime>{};
  final _outcomes = StreamController<RemoteOutcome>.broadcast();
  String? _lastPushed;
  DateTime _lastTimecode = DateTime.fromMillisecondsSinceEpoch(0);

  /// Every command's outcome (tests, the screen's line).
  Stream<RemoteOutcome> get outcomes => _outcomes.stream;

  OscInConfig get config => _config;

  /// Where it listens now ("127.0.0.1:7700"), or null when off.
  String? get listening {
    final s = _socket;
    return s == null ? null : '${_config.lan ? '0.0.0.0' : '127.0.0.1'}:${s.port}';
  }

  /// The port it listens on (the one the system gave for port 0 in the tests), or null.
  int? get boundPort => _socket?.port;

  /// Why it could not listen (the port is taken), or null.
  Msg? get problem => _problem;
  Msg? _problem;

  /// Applies [c]: (re)binds when the address or port changed, closes when off.
  Future<void> configure(OscInConfig c) async {
    final rebind = _socket == null || c.on != _config.on || c.port != _config.port || c.lan != _config.lan;
    _config = c;
    if (!rebind) return;
    await close();
    if (!c.on) {
      log('osc_in', {'on': false});
      return;
    }
    try {
      final s = await _bind(c.lan ? InternetAddress.anyIPv4 : InternetAddress.loopbackIPv4, c.port);
      _socket = s;
      _problem = null;
      _sub = s.listen((e) {
        if (e == RawSocketEvent.read) _read();
      });
      log('osc_in', {'on': true, 'address': c.lan ? '0.0.0.0' : '127.0.0.1', 'port': s.port, 'lan': c.lan, 'allow': c.allow});
    } on SocketException catch (e) {
      _problem = Msg('remote.cannot_listen', 'OSC in cannot listen on port ${c.port}: ${e.osError?.message.trim() ?? e.message}',
          {'port': c.port, 'error': e.osError?.message.trim() ?? e.message});
      log('osc_in', {'on': false, 'error': _problem});
    }
  }

  /// Commands one after the other, in the order they came: BLACKOUT 1 then 0 from a quick button
  /// must not be decided on the state from before the first one.
  Future<void> _chain = Future<void>.value();

  void _read() {
    final s = _socket;
    if (s == null) return;
    for (Datagram? d = s.receive(); d != null; d = s.receive()) {
      final dg = d;
      _chain = _chain.then((_) => _datagram(dg)).catchError((Object _) {});
    }
  }

  Future<void> _datagram(Datagram d) async {
    final from = '${d.address.address}:${d.port}';
    if (!_config.allows(d.address)) {
      // Logged once a minute per sender: a stray device cannot fill the log.
      final last = _refusedSenders[d.address.address];
      final now = DateTime.now();
      if (last == null || now.difference(last) > const Duration(minutes: 1)) {
        if (_refusedSenders.length > 1000) _refusedSenders.clear(); // (never grows without end)
        _refusedSenders[d.address.address] = now;
        log('remote_refused_sender', {'from': from, 'reason': 'not in the allowed addresses'});
      }
      return;
    }
    final OscMessage m;
    try {
      m = OscMessage.decode(Uint8List.fromList(d.data));
    } on FormatException catch (e) {
      log('remote', {'from': from, 'result': 'unreadable', 'reason': e.message});
      return;
    } on RangeError catch (e) {
      log('remote', {'from': from, 'result': 'unreadable', 'reason': '$e'});
      return;
    }
    Msg? bad;
    final r = RemoteRequest.parse(m, why: (w) => bad = w);
    _listen(d.address, d.port);
    if (r == null) {
      log('remote', {'from': from, 'path': m.path, 'args': _args(m.args), 'result': 'refused', 'reason': bad});
      _reply(d.address, d.port, m.path, false, bad);
      return;
    }
    final o = await run(r, from: from, path: m.path, args: m.args);
    _reply(d.address, d.port, m.path, o.done, o.reason);
    // Every recent sender gets the state when it changed; the one that sent the command gets it in
    // any case (once).
    if (!_push() && _config.reply) {
      for (final msg in statusMessages(host.remoteState)) {
        _send(d.address, _config.replyPort ?? d.port, msg);
      }
    }
  }

  /// Runs [r] by the rules (also for the tests without a socket).
  Future<RemoteOutcome> run(RemoteRequest r, {String from = 'test', String? path, List<Object> args = const []}) async {
    final s = host.remoteState;
    final d = RemoteRules.decide(r, s, dialogOpen: host.dialogOpen, needsConfirmation: host.needsConfirmation);
    RemoteOutcome o;
    if (d.refusal != null) {
      o = RemoteOutcome(r, reason: d.refusal);
    } else if (d.nothing != null) {
      o = RemoteOutcome(r, done: true, reason: d.nothing);
    } else if (d.select != null) {
      host.select(d.select!);
      o = RemoteOutcome(r, done: true);
    } else {
      try {
        await host.perform(d.action!);
        o = RemoteOutcome(r, done: true);
      } on EngineRefused catch (e) {
        o = RemoteOutcome(r, reason: e.msg);
      }
    }
    if (r.command != RemoteCommand.state) {
      log('remote', {
        'from': from,
        'path': path ?? r.command.path,
        if (args.isNotEmpty) 'args': _args(args),
        'command': r.command.word,
        if (r.on != null) 'on': r.on,
        'result': o.done ? (d.nothing != null ? 'nothing' : 'done') : 'refused',
        if (o.reason != null) 'reason': o.reason,
      });
    }
    _outcomes.add(o);
    return o;
  }

  static List<Object> _args(List<Object> a) => [for (final x in a) x is Uint8List ? 'blob(${x.length})' : x];

  String _key(InternetAddress a, int port) => '${a.address}:${_config.replyPort ?? port}';

  void _listen(InternetAddress a, int port) {
    if (!_config.reply) return;
    _listeners[_key(a, port)] = (address: a, port: _config.replyPort ?? port, last: DateTime.now());
  }

  void _reply(InternetAddress a, int port, String path, bool ok, Msg? reason) {
    if (!_config.reply) return;
    final text = reason == null ? '' : (words?.call(reason) ?? reason.en);
    _send(a, _config.replyPort ?? port, OscMessage('${remotePrefix}reply', [path, ok ? 1 : 0, text]));
  }

  /// Datagrams waiting to go, in order: Windows takes none (send answers 0) when its buffer is
  /// full for a moment, e.g. a reply and the five state messages at once; they go a moment later.
  final _outbox = Queue<(InternetAddress, int, Uint8List)>();
  Timer? _retry;

  void _send(InternetAddress a, int port, OscMessage m) {
    if (_socket == null) return;
    if (_outbox.length >= 500) _outbox.removeFirst(); // (never grows without end)
    _outbox.add((a, port, m.encode()));
    _flush();
  }

  void _flush() {
    final s = _socket;
    if (s == null) {
      _outbox.clear();
      return;
    }
    while (_outbox.isNotEmpty) {
      final (a, port, bytes) = _outbox.first;
      int n;
      try {
        n = s.send(bytes, a, port);
      } catch (_) {
        n = bytes.length; // (an address the network refuses: dropped, as UDP is)
      }
      if (n == 0) {
        _retry ??= Timer(const Duration(milliseconds: 2), () {
          _retry = null;
          _flush();
        });
        return;
      }
      _outbox.removeFirst();
    }
  }

  /// The engine's state changed: pushed to the listeners when what remotes see changed (the
  /// timecode at most once a second).
  void onState(PlayerState s) {
    _state = s;
    _push();
  }

  PlayerState? _state;

  List<OscMessage> statusMessages(PlayerState s) {
    final i = s.itemIndex ?? (s.output == Output.film ? null : s.selected);
    final it = i != null && i < s.show.items.length ? s.show.items[i] : null;
    return [
      OscMessage('${remotePrefix}state', [remoteStateWord(s)]),
      OscMessage('${remotePrefix}item', [it == null ? 0 : i! + 1, it?.id ?? '', it?.displayTitle ?? '']),
      OscMessage('${remotePrefix}timecode', [s.timecode]),
      OscMessage('${remotePrefix}remaining', [formatClock(s.remaining)]),
      OscMessage('${remotePrefix}blackout', [s.blackout ? 1 : 0]),
    ];
  }

  /// Sends the state to the recent senders when it changed; true when it did.
  bool _push() {
    final s = _state ?? host.remoteState;
    if (_socket == null || !_config.reply || _listeners.isEmpty) return false;
    final now = DateTime.now();
    _listeners.removeWhere((_, l) => now.difference(l.last) > listenerFor);
    final msgs = statusMessages(s);
    final sig = '${remoteStateWord(s)}|${s.itemIndex}|${s.selected}|${s.blackout}';
    final tcDue = now.difference(_lastTimecode) >= const Duration(seconds: 1);
    if (sig == _lastPushed && !(tcDue && s.output == Output.film)) return false;
    _lastPushed = sig;
    _lastTimecode = now;
    for (final e in _listeners.entries) {
      for (final m in msgs) {
        _send(e.value.address, e.value.port, m);
      }
    }
    return true;
  }

  Future<void> close() async {
    _retry?.cancel();
    _retry = null;
    _outbox.clear();
    await _sub?.cancel();
    _sub = null;
    _socket?.close();
    _socket = null;
  }

  Future<void> dispose() async {
    await close();
    await _outcomes.close();
  }
}
