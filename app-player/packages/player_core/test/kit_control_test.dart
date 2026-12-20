// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The kit's controls (P4): the profile text with a new T, and every flow against tools/api_sim
/// (p4-ctl's simulated hub, run here, never edited): the PIN, the hub's own questions as it words
/// them, the player's question while a film is loaded, show mode's refusals, leaving show mode with
/// a tap on the hub, T with the impact `sync`. The api_sim part is skipped without Python.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'load_wait.dart' show loadTimeout;

String? _apiSim() {
  var d = Directory.current.absolute;
  for (var i = 0; i < 6; i++) {
    final f = File('${d.path}${Platform.pathSeparator}tools${Platform.pathSeparator}api_sim${Platform.pathSeparator}api_sim.py');
    if (f.existsSync()) return f.path;
    d = d.parent;
  }
  return null;
}

String? _python() {
  final env = Platform.environment['AURACAST_PY'];
  if (env != null && File(env).existsSync()) return env;
  const venv = r'C:\tools\python\python.exe';
  if (Platform.isWindows && File(venv).existsSync()) return venv;
  if (!Platform.isWindows) return 'python3';
  return null;
}

Future<int> _freePort() async {
  final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final p = s.port;
  await s.close();
  return p;
}

const _profile = '''# Cinema, written by op-app
[show]
name = Cinema
extra_delay_ms = 40
mode = normal

[broadcast.1]
name = Cinema INT
''';

void main() {
  group('setPresentationMs', () {
    test('adds the key at the end of [show], and extra_delay_ms becomes 0 with a T', () {
      final out = setPresentationMs(_profile, 500);
      expect(out, contains('extra_delay_ms = 0\n'));
      expect(out, contains('mode = normal\npresentation_ms = 500\n\n[broadcast.1]'));
      expect(out, contains('# Cinema, written by op-app'));
      expect(out, contains('name = Cinema INT'));
    });

    test('replaces the key where it is; T off keeps extra_delay_ms', () {
      final withT = setPresentationMs(_profile, 500);
      final off = setPresentationMs(withT.replaceFirst('extra_delay_ms = 0', 'extra_delay_ms = 0'), 0);
      expect(off, contains('presentation_ms = 0'));
      expect(RegExp('presentation_ms').allMatches(off), hasLength(1));
      final again = setPresentationMs(_profile.replaceFirst('mode = normal', 'presentation_ms=300\nmode = normal'), 0);
      expect(again, contains('presentation_ms = 0\nmode = normal'));
      expect(again, contains('extra_delay_ms = 40'), reason: 'T off: the extra delay keeps its meaning');
    });

    test('a profile without [show] gets one; Windows line ends stay', () {
      final out = setPresentationMs('[broadcast.1]\r\nname = A\r\n', 700);
      expect(out, '[broadcast.1]\r\nname = A\r\n\r\n[show]\r\npresentation_ms = 700\r\n');
    });

    test('only [show] is touched (a key of the same name elsewhere stays)', () {
      final out = setPresentationMs('[show]\nname = X\n[other]\npresentation_ms = 9\n', 200);
      expect(out, '[show]\nname = X\npresentation_ms = 200\n[other]\npresentation_ms = 9\n');
    });
  });

  final sim = _apiSim();
  final py = _python();
  final skip = sim == null ? 'tools/api_sim/api_sim.py not found' : (py == null ? 'no Python for api_sim' : false);

  group('against api_sim', () {
    late Process proc;
    late Uri base;
    late KitClient client;
    late KitControl control;
    late List<(String, Map<String, Object?>)> lines;
    final asked = <KitQuestion>[];
    var answer = true;
    var pins = <String>[];

    Future<void> startSim(List<String> args) async {
      final port = await _freePort();
      proc = await Process.start(py!, [sim!, '--port', '$port', '--quiet', ...args]);
      final out = StringBuffer();
      proc.stdout.transform(utf8.decoder).listen(out.write);
      proc.stderr.transform(utf8.decoder).listen(out.write);
      base = Uri.parse('http://127.0.0.1:$port');
      client = KitClient(base);
      lines = [];
      asked.clear();
      answer = true;
      pins = [];
      control = KitControl(client, log: (t, d) => lines.add((t, d)));
      // (time-bounded, not counted: a loaded PC starts api_sim late)
      for (final sw = Stopwatch()..start(); sw.elapsed < loadTimeout;) {
        try {
          await client.info();
          return;
        } on KitException {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }
      proc.kill();
      throw StateError('api_sim did not start: $out');
    }

    Future<void> stopSim() async {
      client.close();
      await control.dispose();
      proc.kill();
      await proc.exitCode;
    }

    Future<KitOutcome> run(KitRequest r, {String? film}) => control.run(r,
        filmLoaded: film,
        ask: (q) async {
          asked.add(q);
          return answer;
        },
        askPin: (why) async => pins.isEmpty ? null : pins.removeAt(0));

    Future<KitView> view() async => kitViewFrom(await client.status(), await client.info(), url: base, now: DateTime.now());

    test('STOP on air: the PIN, then the hub\'s question as it words it; START; everything logged', () async {
      await startSim([]); // the default: PIN 246810, ON AIR
      try {
        expect((await view()).onAir, isTrue);
        pins = ['111111', '246810']; // a wrong one first
        final o = await run(const KitRequest(KitCommand.stop));
        expect(o.kind, KitOutcomeKind.done, reason: '$o');
        expect(asked.single, isA<HubQuestion>());
        expect(asked.single.text, 'Stop all broadcasts? Everyone listening loses the sound until START.');
        expect(pins, isEmpty, reason: 'asked again after the wrong PIN');
        expect((await view()).state, 'setup');
        final types = [for (final l in lines) l.$1];
        expect(types, containsAllInOrder(['kit_request', 'kit_pin', 'kit_pin', 'kit_asked', 'kit_result']));
        expect(lines.any((l) => '${l.$2}'.contains('246810')), isFalse, reason: 'the PIN is never logged');
        final askedLine = lines.firstWhere((l) => l.$1 == 'kit_asked').$2;
        expect(askedLine['by'], 'hub');
        expect(askedLine['answer'], 'yes');
        asked.clear();
        final s = await run(const KitRequest(KitCommand.start));
        expect(s.kind, KitOutcomeKind.done);
        expect(asked, isEmpty, reason: 'START asks nothing (and the PIN is kept for the session)');
        expect((await view()).onAir, isTrue);
      } finally {
        await stopSim();
      }
    }, skip: skip, timeout: const Timeout(Duration(seconds: 60)));

    test('while a film is loaded the player asks first; no = nothing sent', () async {
      await startSim(['--lan-open']);
      try {
        answer = false;
        final o = await run(const KitRequest(KitCommand.stop), film: 'The River Remembers');
        expect(o.kind, KitOutcomeKind.declined);
        expect(asked.single, isA<FilmLoadedQuestion>());
        expect(asked.single.text, contains('The River Remembers is on the projector'));
        expect((await view()).onAir, isTrue, reason: 'nothing was sent');
        expect([for (final l in lines) l.$1], ['kit_request', 'kit_asked', 'kit_result']);
        // yes to the player, no to the hub: still nothing
        asked.clear();
        var n = 0;
        final o2 = await control.run(const KitRequest(KitCommand.stop),
            filmLoaded: 'The River Remembers', ask: (q) async => (n++) == 0);
        expect(o2.kind, KitOutcomeKind.declined);
        expect((await view()).onAir, isTrue);
      } finally {
        await stopSim();
      }
    }, skip: skip, timeout: const Timeout(Duration(seconds: 60)));

    test('show mode: on at once; START and T refused as the hub says; leaving it waits for a tap on the hub', () async {
      await startSim(['--lan-open']);
      try {
        expect((await run(const KitRequest(KitCommand.showModeOn))).kind, KitOutcomeKind.done);
        expect((await view()).state, 'show');
        final st = await run(const KitRequest(KitCommand.start));
        // START while on air in show mode: the guard table says refused
        expect(st.kind, KitOutcomeKind.refused);
        expect(st.code, 'SHOW_MODE');
        expect(st.message, 'Show mode is on: leave show mode first.');
        final t = await run(const KitRequest(KitCommand.presentation, presentationMs: 600));
        expect(t.kind, KitOutcomeKind.refused);
        expect(t.code, 'SHOW_MODE');
        final off = await run(const KitRequest(KitCommand.showModeOff));
        expect(off.kind, KitOutcomeKind.pending, reason: '$off');
        expect(off.message, contains('Leave show mode'));
        var v = await view();
        expect(v.pending?.what, 'Leave show mode');
        expect(control.waiting, {off.pendingId});
        final notices = <String>[];
        final sub = control.notices.listen((m) => notices.add(m.en));
        // the touchscreen's tap (simulation only)
        final http = HttpClient();
        final req = await http.postUrl(base.resolve('/api/v1/sim/hub_confirm'));
        req.headers.set('X-Hub-Client', 'test/1');
        req.headers.contentType = ContentType('application', 'x-www-form-urlencoded');
        final body = utf8.encode('id=${off.pendingId}&answer=confirm');
        req.contentLength = body.length;
        req.add(body);
        await (await req.close()).drain<void>();
        http.close();
        v = await view();
        expect(v.pending, isNull);
        expect(v.pendingResult?.result, 'confirmed');
        control.onView(v);
        control.onView(v); // once only
        await sub.cancel();
        expect(notices, ['Inclusia: "Leave show mode" confirmed']);
        expect(lines.where((l) => l.$1 == 'kit_pending_result'), hasLength(1));
        expect((await view()).state, 'on_air');
      } finally {
        await stopSim();
      }
    }, skip: skip, timeout: const Timeout(Duration(seconds: 60)));

    test('T on air: the live profile changed, saved as show-player.ini, applied after the hub\'s sync question', () async {
      await startSim(['--lan-open', '--presentation-ms', '500']);
      try {
        expect((await view()).presentationMs, 500);
        final o = await run(const KitRequest(KitCommand.presentation, presentationMs: 700));
        expect(o.kind, KitOutcomeKind.done, reason: '$o');
        final q = asked.single as HubQuestion;
        expect(q.impact, contains('sync'));
        expect(q.text, startsWith('Applying moves the presentation time'));
        final v = await view();
        expect(v.presentationMs, 700);
        expect(v.profileSource, KitControl.profileName);
        expect(await client.profileText(KitControl.profileName), contains('presentation_ms = 700'));
        expect(lines.map((l) => l.$1), containsAllInOrder(['kit_request', 'kit_profile_saved', 'kit_asked', 'kit_result']));
        // the same T again: nothing heard changes, so the hub asks nothing
        asked.clear();
        final again = await run(const KitRequest(KitCommand.presentation, presentationMs: 700));
        expect(again.kind, KitOutcomeKind.done);
        expect(asked, isEmpty);
        // out of range: refused here, nothing sent
        final bad = await run(const KitRequest(KitCommand.presentation, presentationMs: 50));
        expect(bad.kind, KitOutcomeKind.failed);
      } finally {
        await stopSim();
      }
    }, skip: skip, timeout: const Timeout(Duration(seconds: 60)));

    test('the kit gone: failed with the reason', () async {
      await startSim(['--lan-open']);
      await stopSim();
      final c = KitControl(KitClient(base, timeout: const Duration(milliseconds: 500)), log: (_, _) {});
      final o = await c.run(const KitRequest(KitCommand.start), ask: (_) async => true);
      expect(o.kind, KitOutcomeKind.failed);
      expect(o.message, startsWith('Inclusia did not answer'));
    }, skip: skip, timeout: const Timeout(Duration(seconds: 60)));
  });

  test('the view reads the pending request, the PIN, the venue and the direct-copies setting', () {
    final v = kitViewFrom(
      {
        'state': 'show',
        'pending': {'id': 7, 'action': 'show_mode', 'what': 'Leave show mode', 'origin': 'lan 1.2.3.4 x', 'expires_ms': 40000},
        'pending_result': {'id': 6, 'result': 'declined'},
        'profile_source': 'cinema.ini',
      },
      {
        'needs_pin': true,
        'lan_open': false,
        'features': {'profiles': true},
        'venue': {'wifi_name': 'Cinema Wi-Fi', 'name': 'EcoFrames', 'url': 'http://ecoframes.gr'},
        'direct': {'on': true, 'max_copies': 250},
      },
      url: Uri.parse('http://x'),
      now: DateTime.now(),
    );
    expect(v.pending?.id, 7);
    expect(v.pending?.expiresMs, 40000);
    expect(v.pendingResult, (id: 6, result: 'declined'));
    expect(v.needsPin, isTrue);
    expect(v.profiles, isTrue);
    expect(v.profileSource, 'cinema.ini');
    expect(v.venue, const KitVenue(wifiName: 'Cinema Wi-Fi', name: 'EcoFrames', url: 'http://ecoframes.gr'));
    expect(v.directSettingOn, isTrue);
    expect(v.directMaxCopies, 250);
  });
}
