// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Cues (P4): OSC 1.0 bytes (the specification's own example), the show file's `cue_targets` and
/// `cues` with every rule, and the runner on the engine's events and positions, sending to an OSC
/// receiver made in the test (a UDP socket on 127.0.0.1); the operator prompts; the clock cues
/// before a timed start.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'load_wait.dart' show loadTimeout;

/// An OSC receiver: every datagram on 127.0.0.1:[port], decoded.
class OscReceiver {
  OscReceiver._(this._socket) {
    _socket.listen((e) {
      if (e != RawSocketEvent.read) return;
      // Every datagram waiting: two may come with one read event.
      for (var d = _socket.receive(); d != null; d = _socket.receive()) {
        messages.add(OscMessage.decode(d.data));
        _got.add(null);
      }
    });
  }

  final RawDatagramSocket _socket;
  final messages = <OscMessage>[];
  final _got = StreamController<void>.broadcast();

  int get port => _socket.port;

  static Future<OscReceiver> start() async => OscReceiver._(await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0));

  /// Waits until [n] messages came (at most 2 s).
  Future<void> waitFor(int n) async {
    final sw = Stopwatch()..start();
    while (messages.length < n && sw.elapsed < loadTimeout) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  void close() {
    _socket.close();
    unawaited(_got.close());
  }
}

String _show(int port, {List<Object?>? cues, Object? startAt}) => jsonEncode({
      'format': 'ecoframes-show',
      'version': 1,
      'cue_targets': {
        'lights': {'address': '127.0.0.1', 'port': port, 'note': 'the desk in the booth'},
      },
      'items': [
        {
          'id': 'opening',
          'film': 'opening.mkv',
          'in_s': 2.0,
          'start_at': startAt,
          'cues': cues ??
              [
                {'at': 'start', 'osc': {'target': 'lights', 'path': '/house/down', 'args': [1, 0.5, 'fade', true]}},
                {'at': 'start+1', 'prompt': 'Check the subtitles'},
                {'at': 'end-2', 'osc': {'target': 'lights', 'path': '/house/half'}},
                {'at': 'end', 'osc': {'target': 'lights', 'path': '/house/up'}, 'label': 'House lights up'},
                {'at': 'end', 'artnet': {'universe': 1}},
              ],
        },
        {'id': 'main', 'film': 'main.mkv'},
      ],
    });

const _engine = EngineStatus(EngineHealth.ready, message: 'ready');

PlayerState _at(Show show, double pos, {int item = 0, double? duration = 12, Output output = Output.film}) => PlayerState(
      engine: _engine,
      show: show,
      output: output,
      itemIndex: output == Output.film ? item : null,
      position: pos,
      duration: duration,
      lead: computeLead(show.sync),
    );

void main() {
  group('OSC 1.0', () {
    test('the specification\'s example: /oscillator/4/frequency ,f 440.0', () {
      final b = const OscMessage('/oscillator/4/frequency', [440.0]).encode();
      expect(b, [
        0x2f, 0x6f, 0x73, 0x63, 0x69, 0x6c, 0x6c, 0x61, 0x74, 0x6f, 0x72, 0x2f, 0x34, 0x2f, 0x66, 0x72, //
        0x65, 0x71, 0x75, 0x65, 0x6e, 0x63, 0x79, 0x00, 0x2c, 0x66, 0x00, 0x00, 0x43, 0xdc, 0x00, 0x00,
      ]);
    });

    test('ints, floats, strings, a blob and booleans (as 1 / 0); padding to 4; decode is the inverse', () {
      final m = OscMessage('/foo', [1000, -1, 'hello', 1.234, true, false, Uint8List.fromList([1, 2, 3])]);
      expect(m.typeTags, ',iisfiib');
      final b = m.encode();
      expect(b.length % 4, 0);
      final d = OscMessage.decode(b);
      expect(d.path, '/foo');
      expect(d.args[0], 1000);
      expect(d.args[1], -1);
      expect(d.args[2], 'hello');
      expect((d.args[3] as double), closeTo(1.234, 1e-6));
      expect(d.args[4], 1);
      expect(d.args[5], 0);
      expect(d.args[6], [1, 2, 3]);
      expect(OscMessage.decode(const OscMessage('/a').encode()).args, isEmpty);
      expect(() => OscMessage.decode(Uint8List.fromList(utf8.encode('#bundle\x00'))), throwsFormatException);
    });
  });

  group('the show file', () {
    test('cue_targets and cues are read; unknown keys and a cue of an unknown kind are kept and written back', () {
      final s = ShowFile.parse(_show(9000));
      expect(s.cueTargets['lights']!.address, '127.0.0.1');
      expect(s.cueTargets['lights']!.port, 9000);
      final cues = s.items[0].cues;
      expect(cues, hasLength(5));
      expect(cues[0].at.anchor, CueAnchor.start);
      expect(cues[0].osc!.args, [1, 0.5, 'fade', true]);
      expect(cues[1].at.offsetS, 1);
      expect(cues[1].prompt, 'Check the subtitles');
      expect(cues[2].at.anchor, CueAnchor.end);
      expect(cues[2].at.offsetS, 2);
      expect(cues[3].name, 'House lights up');
      expect(cues[4].kind, 'artnet');
      expect(cues[4].supported, isFalse);
      final again = jsonDecode(ShowFile.encode(s)) as Map<String, Object?>;
      expect((again['cue_targets'] as Map)['lights'], {'note': 'the desk in the booth', 'address': '127.0.0.1', 'port': 9000});
      expect(((again['items'] as List)[0] as Map)['cues'], ((jsonDecode(_show(9000)) as Map)['items'] as List)[0]['cues']);
      expect(((again['items'] as List)[1] as Map).containsKey('cues'), isFalse);
    });

    test('the times: start, end, start+S, end-S, start-S in seconds, M:SS or H:MM:SS', () {
      expect(CueAt.tryParse('start+1:30')!.offsetS, 90);
      expect(CueAt.tryParse('end - 0:01:05.5')!.offsetS, 65.5);
      expect(CueAt.tryParse('start-5:00')!.anchor, CueAnchor.beforeStart);
      expect(CueAt.tryParse('start-0')!.anchor, CueAnchor.start);
      expect(CueAt.tryParse('end+5'), isNull, reason: 'after the end: the next item\'s start');
      expect(CueAt.tryParse('start+1:75'), isNull);
      expect(CueAt.tryParse('middle'), isNull);
    });

    test('every problem names its field', () {
      ShowFileException? e;
      try {
        ShowFile.parse(_show(70000, cues: [
          {'at': 'soon', 'prompt': 'x'},
          {'at': 'start', 'osc': {'target': 'sound', 'path': 'no slash', 'args': [4294967296, null]}},
          {'at': 'start-5:00', 'prompt': 'Doors close'},
          {'at': 'end', 'prompt': 'a', 'osc': {'target': 'lights', 'path': '/a'}},
          {'at': 'end'},
        ]));
      } on ShowFileException catch (x) {
        e = x;
      }
      final p = e!.problems.join('\n');
      expect(p, contains('cue_targets.lights.port: 70000 must be a UDP port 1..65535'));
      expect(p, contains('items[0].cues[0].at: "soon" must be start, end, start+S, end-S or start-S'));
      expect(p, contains('items[0].cues[1].osc.target: "sound" is not in cue_targets'));
      expect(p, contains('items[0].cues[1].osc.path: "no slash" must be an OSC address'));
      expect(p, contains('items[0].cues[1].osc.args[0]: 4294967296 does not fit an OSC integer'));
      expect(p, contains('items[0].cues[1].osc.args[1]: null must be a number, a text or true/false'));
      expect(p, contains('items[0].cues[2].at: "start-5:00" counts back from the item\'s start time: give the item a start_at'));
      expect(p, contains('items[0].cues[3]: one action per cue'));
      expect(p, contains('items[0].cues[4]: needs "osc" (a message to send) or "prompt" (a reminder)'));
    });

    test('the example show file loads, with its cues', () async {
      final s = await ShowFile.load('../../example/example.show.json');
      expect(s.cueTargets.keys, ['lights']);
      expect(s.items.first.cues.map((c) => c.at.text), ['start-2:00', 'start', 'end-5', 'end']);
    });

    test('the item editor checks an item\'s OSC cues against the show\'s targets', () {
      final s = ShowFile.parse(_show(9000));
      expect(ItemDraft(s.items[0], cueTargets: s.cueTargets).problems, isEmpty);
      expect(ItemDraft(s.items[0]).problems.join(), contains('is not in cue_targets'));
    });
  });

  group('the runner', () {
    late OscReceiver rx;
    late Show show;
    late CueRunner runner;
    late PromptBoard prompts;
    late List<(String, Map<String, Object?>)> lines;
    late List<String> problems;
    var now = DateTime.utc(2026, 10, 3, 17, 0);

    setUp(() async {
      rx = await OscReceiver.start();
      show = ShowFile.parse(_show(rx.port));
      lines = [];
      problems = [];
      prompts = PromptBoard(now: () => now, log: (t, d) => lines.add((t, d)));
      runner = CueRunner(
        adapters: [OscCueAdapter(), prompts],
        log: (t, d) => lines.add((t, d)),
        onProblem: (m) => problems.add(m.en),
        nowUtc: () => now,
      )..setShow(show);
    });

    tearDown(() => rx.close());

    List<String> types() => [for (final l in lines) l.$1];

    test('a whole run: start, a prompt 1 s in, 2 s before the end, the end; the unknown kind is not fired', () async {
      runner.onEvent(const ShowEvent(ShowEvent.cued, item: 0, data: {'position': 2.0}));
      runner.onEvent(const ShowEvent(ShowEvent.started, item: 0, data: {'position': 2.0}));
      await runner.settle();
      await rx.waitFor(1);
      expect(rx.messages.single.path, '/house/down');
      expect(rx.messages.single.args.take(3), [1, closeTo(0.5, 1e-6), 'fade']);
      expect(rx.messages.single.args[3], 1, reason: 'true as int 1 (OSC 1.0)');
      for (final p in [2.4, 2.9, 3.05, 3.3]) {
        runner.onState(_at(show, p));
      }
      await runner.settle();
      expect(prompts.active.single.text, 'Check the subtitles');
      expect(prompts.active.single.at, 'start+1');
      // the film runs on: 8.0 is not yet 2 s before the end (12 s)
      for (final p in [4.0, 5.5, 7.5, 9.0, 9.9, 10.1, 11.0]) {
        runner.onState(_at(show, p));
      }
      await runner.settle();
      await rx.waitFor(2);
      expect(rx.messages.map((m) => m.path), ['/house/down', '/house/half']);
      runner.onEvent(const ShowEvent(ShowEvent.ended, item: 0, data: {'position': 12.0}));
      await runner.settle();
      await rx.waitFor(3);
      expect(rx.messages.map((m) => m.path), ['/house/down', '/house/half', '/house/up']);
      expect(types().where((t) => t == 'cue_fired'), hasLength(4));
      final skipped = lines.where((l) => l.$1 == 'cue_skipped').single.$2;
      expect(skipped['kind'], 'artnet');
      expect(skipped['reason'], 'this player cannot fire "artnet" cues');
      final up = lines.lastWhere((l) => l.$1 == 'cue_fired').$2;
      expect(up['name'], 'House lights up');
      expect(up['reason'], 'end');
      expect(up['port'], rx.port);
      // the end again (a held film stopped later) fires nothing new
      runner.onEvent(const ShowEvent(ShowEvent.stopped, item: 0));
      await runner.settle();
      expect(rx.messages, hasLength(3));
      expect(problems, isEmpty);
    });

    test('a prompt waits for D: acknowledged oldest first, with how long it waited', () async {
      runner.onEvent(const ShowEvent(ShowEvent.started, item: 0, data: {'position': 2.0}));
      runner.onState(_at(show, 2.0));
      runner.onState(_at(show, 3.5));
      await runner.settle();
      now = now.add(const Duration(seconds: 12));
      final p = prompts.acknowledge();
      expect(p!.text, 'Check the subtitles');
      expect(prompts.active, isEmpty);
      final ack = lines.firstWhere((l) => l.$1 == 'prompt_ack').$2;
      expect(ack['waited_s'], 12);
      expect(prompts.acknowledge(), isNull);
    });

    test('a jump across a cue skips it (and says so); a jump back fires nothing twice', () async {
      runner.onEvent(const ShowEvent(ShowEvent.started, item: 0, data: {'position': 2.0}));
      runner.onState(_at(show, 2.5));
      runner.onState(_at(show, 10.5)); // across start+1 (3.0) and end-2 (10.0)
      await runner.settle();
      expect(lines.where((l) => l.$1 == 'cue_skipped').map((l) => l.$2['at']), ['start+1', 'end-2']);
      expect(problems.single, contains('/house/half'), reason: 'an OSC cue not sent is an alarm');
      runner.onState(_at(show, 9.5));
      runner.onState(_at(show, 10.2));
      await runner.settle();
      await rx.waitFor(1);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(rx.messages.map((m) => m.path), ['/house/down']);
    });

    test('a film started later (a crash resume) does not fire the cues before its position', () async {
      runner.onEvent(const ShowEvent(ShowEvent.started, item: 0, data: {'position': 6.0}));
      await runner.settle();
      expect(lines.where((l) => l.$1 == 'cue_skipped').single.$2['at'], 'start+1');
    });

    test('a stop, the holding picture or another film ends the run: the end cues fire once', () async {
      runner.onEvent(const ShowEvent(ShowEvent.started, item: 0, data: {'position': 2.0}));
      runner.onEvent(const ShowEvent(ShowEvent.holding, item: 0, data: {'position': 5.0}));
      await runner.settle();
      await rx.waitFor(2);
      expect(rx.messages.map((m) => m.path), ['/house/down', '/house/up']);
      expect(lines.lastWhere((l) => l.$1 == 'cue_fired').$2['reason'], 'stopped');
      runner.onEvent(const ShowEvent(ShowEvent.started, item: 0, data: {'position': 2.0}));
      runner.onEvent(const ShowEvent(ShowEvent.cued, item: 1));
      await runner.settle();
      await rx.waitFor(4);
      expect(rx.messages.map((m) => m.path), ['/house/down', '/house/up', '/house/down', '/house/up']);
      expect(lines.lastWhere((l) => l.$1 == 'cue_fired').$2['reason'], 'replaced');
    });

    test('a film that never started fires no end cues', () async {
      runner.onEvent(const ShowEvent(ShowEvent.cued, item: 0));
      runner.onEvent(const ShowEvent(ShowEvent.stopped, item: 0));
      await runner.settle();
      expect(rx.messages, isEmpty);
    });

    test('start-S before a timed start: on time, once; long after (the app was closed): skipped', () async {
      final s = ShowFile.parse(_show(rx.port, startAt: '21:00', cues: [
        {'at': 'start-5:00', 'prompt': 'Doors close'},
        {'at': 'start-2', 'osc': {'target': 'lights', 'path': '/house/preset', 'args': [3]}},
      ]));
      final planned = DateTime.utc(2026, 10, 3, 18, 0); // 21:00 in Athens
      final r = CueRunner(
        adapters: [OscCueAdapter(), prompts],
        log: (t, d) => lines.add((t, d)),
        nowUtc: () => now,
        plannedStart: (id) => id == 'opening' ? planned : null,
      )..setShow(s);
      now = planned.subtract(const Duration(minutes: 6));
      r.tick();
      expect(prompts.active, isEmpty);
      now = planned.subtract(const Duration(minutes: 5));
      r.tick();
      r.tick();
      await r.settle();
      expect(prompts.active.single.text, 'Doors close');
      now = planned.subtract(const Duration(seconds: 1));
      r.tick();
      await r.settle();
      await rx.waitFor(1);
      expect(rx.messages.single.path, '/house/preset');
      expect(rx.messages.single.args, [3]);
      // another day's run (the same item planned again later) fires again; a start long missed skips
      final late = CueRunner(
        adapters: [OscCueAdapter(), prompts],
        log: (t, d) => lines.add((t, d)),
        nowUtc: () => planned.subtract(const Duration(minutes: 1)),
        plannedStart: (id) => planned,
      )..setShow(s);
      late.tick();
      expect(lines.where((l) => l.$1 == 'cue_skipped').single.$2['reason'], contains('passed while the player was not running'));
    });

    test('a target that does not resolve: cue_failed and an alarm', () async {
      final s = ShowFile.parse(_show(rx.port, cues: [
        {'at': 'start', 'osc': {'target': 'lights', 'path': '/x'}},
      ]).replaceFirst('"127.0.0.1"', '"no-such-host.invalid"'));
      runner.setShow(s);
      runner.onEvent(const ShowEvent(ShowEvent.started, item: 0));
      await runner.settle();
      expect(types(), contains('cue_failed'));
      expect(problems.single, startsWith('Cue "/x" of opening.mkv failed: OSC to no-such-host.invalid:'));
    });
  });
}
