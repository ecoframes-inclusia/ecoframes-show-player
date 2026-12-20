// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// OSC in (P8): the show file's `osc_in` and `layout`, the allowed senders, the Settings over the
/// show file, the rules (the keys' own: a confirmation is never answered remotely, BLACKOUT is always
/// taken, nothing but BLACKOUT while the operator has a window open), and the UDP input itself with
/// a sender made in the test: commands, refusals, the log lines and the replies.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'load_wait.dart' show loadTimeout;

const _engine = EngineStatus(EngineHealth.ready, message: 'ready');

final _show = ShowFile.parse(jsonEncode({
  'format': 'ecoframes-show',
  'version': 1,
  'items': [
    {'id': 'one', 'title': 'First film', 'film': 'one.mkv'},
    {'id': 'two', 'title': 'Second film', 'film': 'two.mkv'},
    {'id': 'three', 'film': 'three.mkv'},
  ],
}));

PlayerState _state({Output output = Output.holding, bool paused = true, bool ended = false, bool blackout = false, int selected = 0, int? item, bool started = false, int? armed, double position = 0}) =>
    PlayerState(
      engine: _engine,
      show: _show,
      output: output,
      itemIndex: output == Output.film ? (item ?? 0) : null,
      selected: selected,
      paused: paused,
      ended: ended,
      blackout: blackout,
      started: started,
      armedIndex: armed,
      position: position,
      rate: FrameRate.fps25,
      duration: 90,
      lead: computeLead(_show.sync),
    );

final _playing = _state(output: Output.film, paused: false, started: true, position: 61.5);

/// The app's side, recorded: the confirmations as the engine has them.
class _Host implements RemoteHost {
  _Host(this.remoteState);

  @override
  PlayerState remoteState;
  @override
  bool dialogOpen = false;
  final performed = <PlayerAction>[];
  final selected = <int>[];
  Msg? refuse;

  @override
  bool needsConfirmation(PlayerAction a) => switch (a) {
        PlayerAction.playPause || PlayerAction.holding || PlayerAction.next || PlayerAction.stopToBlack => remoteState.filmPlaying,
        _ => false,
      };

  @override
  Future<void> perform(PlayerAction a) async {
    if (refuse != null) throw EngineRefused.of(refuse!);
    performed.add(a);
  }

  @override
  void select(int index) => selected.add(index);
}

/// BLACKOUT that takes 100 ms to apply, as on a busy PC.
class _SlowBlackoutHost extends _Host {
  _SlowBlackoutHost(super.remoteState);

  @override
  Future<void> perform(PlayerAction a) async {
    performed.add(a);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    if (a == PlayerAction.blackout) remoteState = _state(blackout: !remoteState.blackout);
  }
}

RemoteDecision _decide(RemoteCommand c, PlayerState s, {bool? on, bool dialog = false}) => RemoteRules.decide(RemoteRequest(c, on: on), s,
    dialogOpen: dialog, needsConfirmation: _Host(s).needsConfirmation);

void main() {
  group('the show file', () {
    Show parse(Map<String, Object?> extra) => ShowFile.parse(jsonEncode({'format': 'ecoframes-show', 'version': 1, ...extra}));

    test('absent: no input, no layout; written back unchanged (no keys added)', () {
      final s = parse({});
      expect(s.oscIn, isNull);
      expect(s.layout, isNull);
      final text = ShowFile.encode(s);
      expect(text, isNot(contains('osc_in')));
      expect(text, isNot(contains('"layout"')));
    });

    test('osc_in and layout read and written back the same', () {
      final s = parse({
        'osc_in': {'on': true, 'port': 7710, 'lan': true, 'allow': ['192.168.1.20', '10.0.0.0/24'], 'reply': true, 'reply_port': 12321},
        'layout': 'rehearsal',
      });
      expect(s.oscIn, const OscInConfig(on: true, port: 7710, lan: true, allow: ['192.168.1.20', '10.0.0.0/24'], replyPort: 12321));
      expect(s.layout, 'rehearsal');
      final again = ShowFile.parse(ShowFile.encode(s));
      expect(again.oscIn, s.oscIn);
      expect(again.layout, 'rehearsal');
    });

    test('the layout auracast_wifi (0.11.1) read and written back the same', () {
      final s = parse({'layout': 'auracast_wifi'});
      expect(s.layout, 'auracast_wifi');
      expect(ShowFile.parse(ShowFile.encode(s)).layout, 'auracast_wifi');
    });

    test('defaults: off, port 7700, this laptop only, replies on', () {
      final s = parse({'osc_in': {}});
      expect(s.oscIn, const OscInConfig());
      expect(s.oscIn!.port, 7700);
      expect(s.oscIn!.on, isFalse);
      expect(s.oscIn!.reply, isTrue);
    });

    test('every problem by its field', () {
      try {
        parse({
          'osc_in': {'on': 'yes', 'port': 80, 'lan': true, 'allow': ['192.168.1', 'example.org', '10.0.0.0/4'], 'reply_port': 70000},
          'layout': 'cinema',
        });
        fail('parsed');
      } on ShowFileException catch (e) {
        expect(e.problems, contains('osc_in.on: must be true or false'));
        expect(e.problems, contains('osc_in.port: must be a whole number from 1024 to 65535'));
        expect(e.problems, contains('osc_in.reply_port: must be a whole number from 1024 to 65535'));
        expect(e.problems.where((p) => p.startsWith('osc_in.allow[')), hasLength(3));
        expect(e.problems, contains('layout: "cinema" is not one of show, rehearsal, setup, auracast_wifi, mine'));
      }
    });

    test('the network without a list of allowed addresses is refused', () {
      expect(() => parse({'osc_in': {'on': true, 'lan': true}}),
          throwsA(isA<ShowFileException>().having((e) => e.problems, 'problems', ['osc_in.allow: list the addresses allowed on the network (lan is true)'])));
      expect(() => parse({'osc_in': {'on': true, 'lan': true, 'allow': []}}), throwsA(isA<ShowFileException>()));
    });
  });

  group('who may send', () {
    test('127.0.0.1 always; the network only from the list, addresses and networks', () {
      const local = OscInConfig(on: true);
      expect(local.allows(InternetAddress.loopbackIPv4), isTrue);
      expect(local.allows(InternetAddress('192.168.1.20')), isFalse);
      const lan = OscInConfig(on: true, lan: true, allow: ['192.168.1.20', '10.1.2.0/24']);
      expect(lan.allows(InternetAddress('192.168.1.20')), isTrue);
      expect(lan.allows(InternetAddress('192.168.1.21')), isFalse);
      expect(lan.allows(InternetAddress('10.1.2.200')), isTrue);
      expect(lan.allows(InternetAddress('10.1.3.1')), isFalse);
      expect(lan.allows(InternetAddress.loopbackIPv4), isTrue);
      expect(lan.allows(InternetAddress('fe80::1')), isFalse);
    });

    test('the rules of an address', () {
      expect(AllowRule.tryParse('192.168.1.20'), isNotNull);
      expect(AllowRule.tryParse('192.168.1.0/24'), isNotNull);
      for (final bad in ['192.168.1', '192.168.1.256', 'a.b.c.d', '10.0.0.0/7', '10.0.0.0/33', '1.2.3.4/x', '']) {
        expect(AllowRule.tryParse(bad), isNull, reason: bad);
      }
    });

    test('the Settings over the show file', () {
      const fromShow = OscInConfig(on: true, port: 7710, lan: true, allow: ['192.168.1.20']);
      expect(effectiveOscIn(mode: RemoteMode.show, fromShow: fromShow), fromShow);
      expect(effectiveOscIn(mode: RemoteMode.show), const OscInConfig());
      expect(effectiveOscIn(mode: RemoteMode.off, fromShow: fromShow).on, isFalse);
      final local = effectiveOscIn(mode: RemoteMode.local, fromShow: fromShow);
      expect([local.on, local.lan, local.port], [true, false, 7710]);
      final lan = effectiveOscIn(mode: RemoteMode.lan, allow: ['10.0.0.5'], port: 7800);
      expect([lan.on, lan.lan, lan.port, lan.allow], [true, true, 7800, ['10.0.0.5']]);
      // The network without addresses stays on this laptop.
      expect(effectiveOscIn(mode: RemoteMode.lan).lan, isFalse);
      expect(RemoteMode.byJson('lan'), RemoteMode.lan);
      expect(RemoteMode.byJson('nonsense'), RemoteMode.show);
    });
  });

  group('the rules (the keys\' own)', () {
    test('BLACKOUT is always taken: during a film, with a window open; on, off, toggle', () {
      expect(_decide(RemoteCommand.blackout, _playing, on: true).action, PlayerAction.blackout);
      expect(_decide(RemoteCommand.blackout, _playing, on: true, dialog: true).action, PlayerAction.blackout);
      expect(_decide(RemoteCommand.blackout, _state(blackout: true), on: false, dialog: true).action, PlayerAction.blackout);
      expect(_decide(RemoteCommand.blackout, _playing).action, PlayerAction.blackout, reason: 'no argument: toggle');
      expect(_decide(RemoteCommand.blackout, _state(blackout: true), on: true).nothing?.code, 'remote.blackout_already_on');
      expect(_decide(RemoteCommand.blackout, _state(), on: false).nothing?.code, 'remote.blackout_already_off');
    });

    test('a confirmation is never answered remotely: pause and the holding picture during a film', () {
      final pause = _decide(RemoteCommand.pause, _playing);
      expect(pause.action, isNull);
      expect(pause.refusal?.code, 'remote.needs_operator');
      expect(pause.refusal?.en, contains('pausing it asks the operator first'));
      final hold = _decide(RemoteCommand.holding, _playing);
      expect(hold.refusal?.code, 'remote.needs_operator');
      // Not during a film: as the key, at once.
      expect(_decide(RemoteCommand.holding, _state(output: Output.black)).action, PlayerAction.holding);
      expect(_decide(RemoteCommand.pause, _state()).nothing?.code, 'remote.not_playing');
    });

    test('GO and play: Space when no film plays (an armed start, a paused film, the selection)', () {
      expect(_decide(RemoteCommand.go, _state(output: Output.film, armed: 0)).action, PlayerAction.playPause);
      expect(_decide(RemoteCommand.go, _state(output: Output.film, started: true)).action, PlayerAction.playPause);
      expect(_decide(RemoteCommand.play, _state()).action, PlayerAction.playPause);
      expect(_decide(RemoteCommand.go, _playing).nothing?.code, 'remote.already_playing');
    });

    test('next and previous move the selection only; at the ends nothing', () {
      expect(_decide(RemoteCommand.next, _state(selected: 0)).select, 1);
      expect(_decide(RemoteCommand.previous, _state(selected: 2)).select, 1);
      expect(_decide(RemoteCommand.next, _state(selected: 2)).nothing?.code, 'remote.last_item');
      expect(_decide(RemoteCommand.previous, _state(selected: 0)).nothing?.code, 'remote.first_item');
      // During a film too: the projector does not change.
      expect(_decide(RemoteCommand.next, _playing).select, 1);
    });

    test('a window open (an editor, a question, the settings): everything but BLACKOUT refused', () {
      for (final c in [RemoteCommand.go, RemoteCommand.play, RemoteCommand.next, RemoteCommand.previous, RemoteCommand.holding, RemoteCommand.pause]) {
        expect(_decide(c, _state(), dialog: true).refusal, RemoteRules.dialogOpen, reason: c.word);
      }
      expect(_decide(RemoteCommand.state, _state(), dialog: true).nothing, isNotNull);
    });

    test('the messages understood: paths, BLACKOUT\'s argument, anything else refused with the reason', () {
      expect(RemoteRequest.parse(const OscMessage('/showplayer/go'))!.command, RemoteCommand.go);
      expect(RemoteRequest.parse(const OscMessage('/showplayer/blackout', [1]))!.on, isTrue);
      expect(RemoteRequest.parse(const OscMessage('/showplayer/blackout', [0.0]))!.on, isFalse);
      expect(RemoteRequest.parse(const OscMessage('/showplayer/blackout', ['off']))!.on, isFalse);
      expect(RemoteRequest.parse(const OscMessage('/showplayer/blackout'))!.on, isNull);
      Msg? why;
      expect(RemoteRequest.parse(const OscMessage('/showplayer/blackout', ['maybe']), why: (w) => why = w), isNull);
      expect(why?.code, 'remote.bad_arg');
      expect(RemoteRequest.parse(const OscMessage('/showplayer/quit'), why: (w) => why = w), isNull);
      expect(why?.code, 'remote.unknown');
      expect(RemoteRequest.parse(const OscMessage('/other/go'), why: (w) => why = w), isNull);
    });

    test('the state word remotes see', () {
      expect(remoteStateWord(_playing), 'playing');
      expect(remoteStateWord(_state(output: Output.film, started: true)), 'paused');
      expect(remoteStateWord(_state(output: Output.film)), 'cued');
      expect(remoteStateWord(_state(output: Output.film, armed: 0)), 'armed');
      expect(remoteStateWord(_state(output: Output.film, ended: true, started: true)), 'ended');
      expect(remoteStateWord(_state()), 'holding');
      expect(remoteStateWord(_state(output: Output.black)), 'black');
    });
  });

  group('the UDP input, with a sender made in the test', () {
    late _Host host;
    late OscRemote remote;
    late RawDatagramSocket sender;
    final logged = <(String, Map<String, Object?>)>[];
    final received = <OscMessage>[];

    setUp(() async {
      logged.clear();
      received.clear();
      host = _Host(_state());
      remote = OscRemote(host: host, log: (t, d) => logged.add((t, d)));
      sender = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
      sender.listen((e) {
        if (e != RawSocketEvent.read) return;
        for (var d = sender.receive(); d != null; d = sender.receive()) {
          received.add(OscMessage.decode(d.data));
        }
      });
    });

    tearDown(() async {
      sender.close();
      await remote.dispose();
    });

    /// Sends [bytes] to [port] until Windows takes them. A second `send` right after the first on the
    /// same socket usually answers 0 there (the first is still on its way: measured 2026-10-02, 290 of
    /// 300 back-to-back pairs), and the datagram is then simply not sent: the app's own senders queue
    /// and retry (OscRemote's replies, OscSender), so must the test's (P9: our gate lost the second
    /// BLACKOUT of "commands in the order they came" this way; nothing sent was ever lost).
    Future<void> sendRaw(List<int> bytes, int port) async {
      final sw = Stopwatch()..start();
      while (sender.send(bytes, InternetAddress.loopbackIPv4, port) == 0) {
        if (sw.elapsed > const Duration(seconds: 2)) fail('the UDP send of the test was never taken');
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
    }

    Future<void> send(OscMessage m) => sendRaw(m.encode(), remote.boundPort!);

    Future<void> until(bool Function() ok) async {
      final sw = Stopwatch()..start();
      while (!ok() && sw.elapsed < loadTimeout) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }

    Future<void> listenOnFreePort({bool reply = true}) async {
      // Port 0: the system gives a free one (a port probed and released could be taken meanwhile
      // by another test running at the same time).
      await remote.configure(OscInConfig(on: true, port: 0, reply: reply));
      expect(remote.listening, '127.0.0.1:${remote.boundPort}');
    }

    test('off by default: nothing listens', () async {
      await remote.configure(const OscInConfig());
      expect(remote.listening, isNull);
      expect(logged.single.$1, 'osc_in');
      expect(logged.single.$2['on'], isFalse);
    });

    test('BLACKOUT from the remote: carried out, logged, answered with the state', () async {
      await listenOnFreePort();
      await send(const OscMessage('/showplayer/blackout', [1]));
      await until(() => received.length >= 6);
      expect(host.performed, [PlayerAction.blackout]);
      final line = logged.firstWhere((l) => l.$1 == 'remote').$2;
      expect(line['command'], 'blackout');
      expect(line['on'], isTrue);
      expect(line['result'], 'done');
      expect(line['from'], startsWith('127.0.0.1:'));
      final reply = received.firstWhere((m) => m.path == '/showplayer/reply');
      expect(reply.args, ['/showplayer/blackout', 1, '']);
      expect(received.map((m) => m.path), containsAll(['/showplayer/state', '/showplayer/item', '/showplayer/timecode', '/showplayer/remaining', '/showplayer/blackout']));
    });

    test('pause during a film: refused with the reason, never carried out, logged', () async {
      host.remoteState = _playing;
      await listenOnFreePort();
      await send(const OscMessage('/showplayer/pause'));
      // The answer is several datagrams, each sent when Windows takes it: wait for the ones checked.
      await until(() => received.any((m) => m.path == '/showplayer/reply') && received.any((m) => m.path == '/showplayer/timecode'));
      expect(host.performed, isEmpty);
      final line = logged.firstWhere((l) => l.$1 == 'remote').$2;
      expect(line['result'], 'refused');
      expect((line['reason']! as Msg).code, 'remote.needs_operator');
      final reply = received.firstWhere((m) => m.path == '/showplayer/reply');
      expect(reply.args[1], 0);
      expect(reply.args[2] as String, contains('asks the operator first'));
      final tc = received.firstWhere((m) => m.path == '/showplayer/timecode');
      expect(tc.args, ['00:01:01:12']);
    });

    test('the engine\'s own refusal comes back as the reason', () async {
      host.refuse = const Msg('engine.not_started', 'mpv is not running');
      await listenOnFreePort();
      await send(const OscMessage('/showplayer/go'));
      await until(() => logged.any((l) => l.$1 == 'remote'));
      final line = logged.firstWhere((l) => l.$1 == 'remote').$2;
      expect(line['result'], 'refused');
      expect((line['reason']! as Msg).code, 'engine.not_started');
    });

    test('commands in the order they came: BLACKOUT 1 then 0 at once ends off, both carried out', () async {
      final slow = _SlowBlackoutHost(_state());
      final r = OscRemote(host: slow, log: (t, d) => logged.add((t, d)));
      addTearDown(r.dispose);
      await r.configure(const OscInConfig(on: true, port: 0, reply: false));
      final port = r.boundPort!;
      // Back to back: the second is in the remote's socket while the first is still carried out.
      await sendRaw(const OscMessage('/showplayer/blackout', [1]).encode(), port);
      await sendRaw(const OscMessage('/showplayer/blackout', [0]).encode(), port);
      await until(() => logged.where((l) => l.$1 == 'remote').length >= 2);
      expect(logged.where((l) => l.$1 == 'remote').map((l) => l.$2['result']), ['done', 'done']);
      expect(slow.performed, [PlayerAction.blackout, PlayerAction.blackout]);
      expect(slow.remoteState.blackout, isFalse);
    });

    test('an unknown command and a broken packet: logged, nothing done', () async {
      await listenOnFreePort();
      await send(const OscMessage('/showplayer/quit'));
      await sendRaw([1, 2, 3], remote.boundPort!);
      await until(() => logged.where((l) => l.$1 == 'remote').length >= 2);
      final lines = logged.where((l) => l.$1 == 'remote').map((l) => l.$2).toList();
      expect(lines.map((l) => l['result']), containsAll(['refused', 'unreadable']));
      expect(host.performed, isEmpty);
    });

    test('next and previous select; replies off: nothing sent back', () async {
      await listenOnFreePort(reply: false);
      await send(const OscMessage('/showplayer/next'));
      await until(() => host.selected.isNotEmpty);
      expect(host.selected, [1]);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(received, isEmpty);
    });

    test('the state is pushed to a recent sender when it changes', () async {
      await listenOnFreePort();
      await send(const OscMessage('/showplayer/state'));
      await until(() => received.length >= 5);
      remote.onState(_playing);
      await until(() => received.any((m) => m.path == '/showplayer/state' && m.args.first == 'playing'));
      await until(() => received.any((m) => m.path == '/showplayer/item' && m.args.first == 1));
      expect(received.lastWhere((m) => m.path == '/showplayer/state').args, ['playing']);
      expect(received.lastWhere((m) => m.path == '/showplayer/item').args, [1, 'one', 'First film']);
      // The state command itself is not an operator action: not in the log as one.
      expect(logged.where((l) => l.$1 == 'remote'), isEmpty);
    });

    test('a port in use: the reason, nothing else breaks', () async {
      final taken = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0, reuseAddress: false);
      try {
        // Never shared (P8): another program on the port is the reason, not a silent split.
        await remote.configure(OscInConfig(on: true, port: taken.port));
        expect(remote.listening, isNull);
        expect(remote.problem?.code, 'remote.cannot_listen');
      } finally {
        taken.close();
      }
    });
  });

  test('the report lists every remote command and every refusal', () {
    final lines = <Map<String, Object?>>[
      {'t': '2026-10-03T18:00:00Z', 'local': '21:00:00', 'type': 'app_start', 'computer': 'LAPTOP'},
      {'t': '2026-10-03T18:01:00Z', 'local': '21:01:00', 'type': 'remote', 'from': '192.168.1.20:53000', 'path': '/showplayer/blackout',
        'command': 'blackout', 'on': true, 'result': 'done'},
      {'t': '2026-10-03T18:02:00Z', 'local': '21:02:00', 'type': 'remote', 'from': '192.168.1.20:53000', 'path': '/showplayer/pause',
        'command': 'pause', 'result': 'refused', 'reason': const Msg('remote.needs_operator', 'A film is playing: pausing it asks the operator first.').toJson()},
      {'t': '2026-10-03T18:03:00Z', 'local': '21:03:00', 'type': 'remote_refused_sender', 'from': '10.0.0.9:4000'},
    ];
    final d = ShowReport.build(lines);
    expect(d.incidents, contains('21:01:00  Remote control: BLACKOUT on (192.168.1.20:53000)'));
    expect(d.incidents, contains('21:02:00  Remote control refused: pause (192.168.1.20:53000): A film is playing: pausing it asks the operator first.'));
    expect(d.incidents, contains('21:03:00  OSC from 10.0.0.9:4000 ignored: not an allowed address'));
  });

  test('the remote\'s state while nothing is loaded names the selection', () {
    final r = OscRemote(host: _Host(_state(selected: 1)), log: (_, _) {});
    final m = r.statusMessages(_state(selected: 1));
    expect(m[1].args, [2, 'two', 'Second film']);
    expect(m[2].args, ['--:--:--:--']);
    unawaited(r.dispose());
  });
}
