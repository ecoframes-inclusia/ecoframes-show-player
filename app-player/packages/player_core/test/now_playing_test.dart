// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Now playing to the kit (P9 step 3, control-api.md "Now playing"): the report made from the
/// player's state (every state, the item, the times, the rate's label, the next item and its timed
/// start, the newest alarm, the clock in Athens time), the fields left out at their defaults; the
/// reporter against tools/api_sim (the hub's `status.now_playing` as the screens see it, a change
/// sent at once, never faster than 2 a second, nothing while offline, `off` at the end, the
/// simulated player replaced by the newest sender) and against a small hub of the test's own (a hub
/// that does not take reports is asked once a minute; BUSY is never repeated).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/api_sim_process.dart';
import 'load_wait.dart';

const _engine = EngineStatus(EngineHealth.ready, message: 'ready');

final _show = ShowFile.parse(jsonEncode({
  'format': 'ecoframes-show',
  'version': 1,
  'title': 'EcoFrames 2026, day 1',
  'items': [
    {'id': 'opening', 'title': 'Ο δρόμος του νερού', 'film': 'one.mkv'},
    {'id': 'salt', 'title': 'Salt', 'film': 'two.mkv', 'start_at': '21:00'},
    {'id': 'short', 'film': 'three.mkv'},
  ],
}));

PlayerState _state(
        {Output output = Output.black,
        bool paused = true,
        bool ended = false,
        bool blackout = false,
        bool silent = false,
        int? item,
        int? armed,
        double position = 0,
        double? out,
        List<Msg> alarms = const []}) =>
    PlayerState(
      engine: _engine,
      show: _show,
      output: output,
      itemIndex: output == Output.film || armed != null ? (item ?? armed ?? 0) : null,
      paused: paused,
      ended: ended,
      blackout: blackout,
      blackoutSilent: silent,
      armedIndex: armed,
      position: position,
      rate: output == Output.film || armed != null ? FrameRate.fps23976 : null,
      duration: 5520,
      outActive: out,
      alarms: alarms,
      lead: computeLead(_show.sync),
    );

/// 20:02:05.250 in Athens (EEST) on 3 Oct 2026.
final _now = DateTime.utc(2026, 10, 3, 17, 2, 5, 250);

void main() {
  group('the report from the player\'s state', () {
    test('stopped and holding: no item; the playlist\'s count; the clock in Athens time', () {
      final r = NowPlayingReport.of(_state(), nowUtc: _now);
      expect(r.state, 'stopped');
      expect(r.fields, {
        'state': 'stopped',
        'show': 'EcoFrames 2026, day 1',
        'items': '3',
        'item': '0',
        'next_title': 'Ο δρόμος του νερού',
        'clock': '2026-10-03T20:02:05.250',
      });
      expect(NowPlayingReport.of(_state(output: Output.holding), nowUtc: _now).state, 'holding');
    });

    test('a film: playing with its times, the rate\'s label, the next item and its start; paused; at its end', () {
      final r = NowPlayingReport.of(_state(output: Output.film, paused: false, position: 125.42, out: 5490), nowUtc: _now);
      expect(r.fields, {
        'state': 'playing',
        'show': 'EcoFrames 2026, day 1',
        'item_id': 'opening',
        'title': 'Ο δρόμος του νερού',
        'item': '1',
        'items': '3',
        'position_ms': '125420',
        'duration_ms': '5520000',
        'out_ms': '5490000',
        'fps': '23.976',
        'next_title': 'Salt',
        'next_at': '21:00',
        'clock': '2026-10-03T20:02:05.250',
        // 0.36.0 (P12c): the film's number in the cue lists (no tap here: no epoch, no USB position)
        'film': '${captionFilmNumber(NowPlayingReport.filmKey(_show.resolve(_show.items[0].film)))}',
      });
      expect(NowPlayingReport.of(_state(output: Output.film, paused: true), nowUtc: _now).state, 'paused');
      expect(NowPlayingReport.of(_state(output: Output.film, paused: false, ended: true), nowUtc: _now).state, 'paused',
          reason: 'held at its end');
    });

    test('BLACKOUT: running while the film plays on under it, not when it paused it', () {
      final on = NowPlayingReport.of(_state(output: Output.film, paused: false, blackout: true), nowUtc: _now);
      expect(on.state, 'blackout');
      expect(on.fields['running'], '1');
      final silent = NowPlayingReport.of(_state(output: Output.film, paused: true, blackout: true, silent: true), nowUtc: _now);
      expect(silent.state, 'blackout');
      expect(silent.fields.containsKey('running'), isFalse);
    });

    test('armed: the countdown to its timed start (negative when late); the newest alarm', () {
      final view = ScheduleView(starts: [
        TimedStart(
          index: 1,
          id: 'salt',
          title: 'Salt',
          planned: DateTime.utc(2026, 10, 3, 18),
          mode: StartMode.go,
          status: StartStatus.armed,
          remaining: const Duration(minutes: 57, seconds: 54, milliseconds: 750),
        ),
      ]);
      final r = NowPlayingReport.of(
          _state(output: Output.holding, armed: 1, alarms: const [Msg('a', 'first'), Msg('b', 'The kit is offline')]),
          schedule: view,
          nowUtc: _now);
      expect(r.state, 'armed');
      expect(r.fields['item_id'], 'salt');
      expect(r.fields['item'], '2');
      expect(r.fields['countdown_ms'], '${(57 * 60 + 54) * 1000 + 750}');
      expect(r.fields['alarm'], 'The kit is offline');
      expect(r.fields['next_title'], 'three.mkv', reason: 'a film without a title: its file name');
      expect(r.fields.containsKey('next_at'), isFalse, reason: 'it starts after this one');
    });

    test('off: the state alone; what counts as a change', () {
      expect(NowPlayingReport.off.fields, {'state': 'off'});
      final a = NowPlayingReport.of(_state(output: Output.film, paused: false, position: 10), nowUtc: _now);
      final b = NowPlayingReport.of(_state(output: Output.film, paused: false, position: 11), nowUtc: _now.add(const Duration(seconds: 1)));
      expect(a.changeKey, b.changeKey, reason: 'the position and the clock move by themselves');
      final c = NowPlayingReport.of(_state(output: Output.film, paused: true, position: 11), nowUtc: _now);
      expect(c.changeKey, isNot(a.changeKey));
    });
  });

  group('against api_sim', () {
    final skip = apiSimSkip();
    late ApiSim sim;
    late KitClient client;

    Future<Map<String, Object?>?> np() async => (await client.status())['now_playing'] as Map<String, Object?>?;

    test('the hub shows what the player reports; a change at once; at most 2 a second; off at the end; the simulated '
        'player gives way', () async {
      sim = await ApiSim.start(['--lan-open', '--film']);
      client = KitClient(sim.base);
      final logs = <(String, Map<String, Object?>)>[];
      var st = _state(output: Output.film, paused: false, position: 600, out: 5490);
      var online = true;
      final rep = NowPlayingReporter(
        client: client,
        current: () => NowPlayingReport.of(st, nowUtc: DateTime.now().toUtc()),
        online: () => online,
        log: (t, d) => logs.add((t, d)),
      );
      try {
        expect((await np())?['origin'], contains('show-player-sim'), reason: 'api_sim\'s own player first');
        rep.start();
        // (polled: a loaded PC answers late; P11m)
        await untilAsync(() async => '${(await np())?['origin']}'.contains('show-player/$showPlayerVersion'), "the player's report");
        var n = await np();
        expect(n!['origin'], contains('show-player/$showPlayerVersion'), reason: 'the newest sender wins');
        expect(n['state'], 'playing');
        expect((n['item'] as Map)['title'], 'Ο δρόμος του νερού');
        expect((n['item'] as Map)['number'], 1);
        expect(n['fps'], 23.976);
        expect(n['out_ms'], 5490000);
        expect(n['remaining_ms'], lessThanOrEqualTo(5490000 - 600000));
        expect((n['next'] as Map)['title'], 'Salt');
        // a change goes at once (not after the second), and many changes stay within the rate
        final before = rep.sent;
        st = _state(output: Output.film, paused: true, position: 601);
        rep.poke();
        await untilAsync(() async => (await np())?['state'] == 'paused', 'the change');
        expect((await np())!['state'], 'paused');
        for (var i = 0; i < 20; i++) {
          st = _state(output: Output.film, paused: i.isEven, position: 601);
          rep.poke();
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        await Future<void>.delayed(const Duration(milliseconds: 600));
        final sentIn = rep.sent - before;
        expect(sentIn, lessThanOrEqualTo(6), reason: '~1.6 s of changes at most 2 a second (+1)');
        expect(rep.lastAnswer, 'ok', reason: 'the hub never answered BUSY');
        expect(logs.where((l) => l.$1 == 'now_playing_refused'), isEmpty);
        // offline: nothing is sent
        online = false;
        final quiet = rep.sent;
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        expect(rep.sent, quiet);
        online = true;
        await rep.stop(sendOff: true);
        n = await np();
        expect(n, isNull, reason: 'state=off: the hub clears the report');
        expect(logs.last.$1, 'now_playing_off');
      } finally {
        await rep.stop();
        client.close();
        await sim.stop();
      }
    }, skip: skip, timeout: const Timeout(Duration(minutes: 3)));
  });

  group('against a hub of the test\'s own', () {
    late HttpServer server;
    late KitClient client;
    final hits = <String>[];
    var answer = (404, {'ok': false, 'error': 'NOT_FOUND', 'message': 'Unknown request /api/v1/action/now_playing.'});

    final hitAt = <DateTime>[];

    setUp(() async {
      hits.clear();
      hitAt.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) => _tolerateTeardown(() async {
            hitAt.add(DateTime.now());
            hits.add('${req.method} ${req.uri.path} ${await utf8.decoder.bind(req).join()}');
            req.response.statusCode = answer.$1;
            req.response.headers.contentType = ContentType.json;
            req.response.write(jsonEncode(answer.$2));
            await req.response.close();
          }));
      client = KitClient(Uri.parse('http://127.0.0.1:${server.port}'));
    });

    tearDown(() async {
      client.close();
      await server.close(force: true);
    });

    test('a hub that does not take reports: asked again once a minute (here 1 s); logged once', () async {
      answer = (404, {'ok': false, 'error': 'NOT_FOUND', 'message': 'Unknown request /api/v1/action/now_playing.'});
      final logs = <String>[];
      final rep = NowPlayingReporter(
        client: client,
        current: () => NowPlayingReport.of(_state(output: Output.film, paused: false), nowUtc: DateTime.now().toUtc()),
        online: () => true,
        log: (t, d) => logs.add(t),
        retryMissing: const Duration(seconds: 1),
      );
      rep.start();
      // Until it asked again (polled: a loaded PC answers late; P11m), then the gap between the two.
      bool post(String h) => h.startsWith('POST /api/v1/action/now_playing');
      await until(() => hits.where(post).length >= 2, 'the second report');
      // ... and its answer taken in (a loaded PC: the hub's NOT_FOUND may still be on its way, and the
      // reporter learns from it that this hub takes no reports, not even the off; P11p)
      await until(() => rep.sent >= 2, 'the answer to the second report');
      await rep.stop(sendOff: true);
      final at = [for (var i = 0; i < hits.length; i++) if (post(hits[i])) hitAt[i]];
      expect(at.length, inInclusiveRange(2, 3), reason: 'at start, then once per retry period');
      // (1 s from when it was sent, not from when it arrived; the reporter looks every 250 ms and
      // keeps 500 ms between reports, so 700 ms tells the retry period from those)
      expect(at[1].difference(at[0]).inMilliseconds, greaterThanOrEqualTo(700), reason: 'once per retry period (1 s), not sooner');
      expect(logs.where((l) => l == 'now_playing_refused'), hasLength(1));
      expect(hits.last, isNot(contains('state=off')), reason: 'no off to a hub that takes no reports');
    });

    test('BUSY is not repeated: the next report replaces it', () async {
      answer = (503, {'ok': false, 'error': 'BUSY', 'message': 'Now playing: at most 2 reports a second from one sender.', 'retry_after_ms': 400});
      final rep = NowPlayingReporter(
        client: client,
        current: () => NowPlayingReport.of(_state(output: Output.film, paused: false), nowUtc: DateTime.now().toUtc()),
        online: () => true,
        log: (t, d) {},
      );
      rep.start();
      // The first answer (polled: a loaded PC answers late; P11m), then 1.3 s to watch.
      int posts() => hits.where((h) => h.startsWith('POST')).length;
      await until(() => rep.lastAnswer == 'BUSY', 'the first answer');
      final first = posts();
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      await rep.stop();
      // (BUSY asked again after its 400 ms would be 3 more; once a second is 1, or 2 when the first
      // answer came late)
      expect(first, 1);
      expect(posts() - first, lessThanOrEqualTo(2), reason: 'once a second, each BUSY left as it is');
      expect(rep.lastAnswer, 'BUSY');
    });
  });

  // 0.48.0 (P14, our 3-hour bench run: 7 timeouts and 2 resets): reports are patient.
  group('a hub that drops the line (timeouts, resets, 503)', () {
    late HttpServer server;
    late KitClient client;
    final posts = <(DateTime, String)>[];
    var mode = 'ok';
    var retryAfter = '2';

    setUp(() async {
      posts.clear();
      mode = 'ok';
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) => _tolerateTeardown(() async {
            final body = await utf8.decoder.bind(req).join();
            if (req.method == 'POST') posts.add((DateTime.now(), body));
            switch (mode) {
              case 'hang':
                return; // never answers: the client's timeout
              case 'reset':
                final s = await req.response.detachSocket(writeHeaders: false);
                s.destroy();
                return;
              case 'busy' || 'busy-text':
                req.response.statusCode = 503;
                req.response.headers.set('Retry-After', retryAfter);
                if (mode == 'busy') {
                  req.response.headers.contentType = ContentType.json;
                  req.response.write(jsonEncode({'ok': false, 'error': 'BUSY', 'message': 'Busy: try again shortly.'}));
                } else {
                  req.response.write('busy');
                }
              default:
                req.response.headers.contentType = ContentType.json;
                req.response.write(jsonEncode({'ok': true}));
            }
            await req.response.close();
          }));
      client = KitClient(Uri.parse('http://127.0.0.1:${server.port}'), timeout: const Duration(milliseconds: 300));
    });

    tearDown(() async {
      client.close();
      await server.close(force: true);
    });

    /// A film whose alarm text changes every 100 ms: every report is a change (the worst case for a burst).
    var tick = 0;
    Timer? changer;
    NowPlayingReport report() => NowPlayingReport.of(
        _state(output: Output.film, paused: false, alarms: [Msg('change', 'change $tick')]),
        nowUtc: DateTime.now().toUtc());

    NowPlayingReporter reporter(List<String> logs) {
      tick = 0;
      changer = Timer.periodic(const Duration(milliseconds: 100), (_) => tick++);
      return NowPlayingReporter(
        client: client,
        current: report,
        online: () => true,
        log: (t, d) => logs.add(t),
        backOffFirst: const Duration(milliseconds: 400),
        backOffMax: const Duration(milliseconds: 1600),
      );
    }

    tearDown(() => changer?.cancel());

    for (final m in ['hang', 'reset']) {
      test('$m: the waits double (never a burst), then the newest state goes once, as a change with its reason', () async {
        mode = m;
        final logs = <String>[];
        final rep = reporter(logs);
        rep.start();
        await until(() => posts.length >= 4, 'four tries');
        final tries = [for (final p in posts) p.$1];
        // 400, 800, 1600 ms after each failure (a timeout adds its 300 ms): lower bounds only (a loaded PC is late)
        for (final (i, wait) in [(1, 400), (2, 800), (3, 1600)]) {
          expect(tries[i].difference(tries[i - 1]).inMilliseconds, greaterThanOrEqualTo(wait - 30), reason: 'try $i waited');
        }
        expect(rep.failed, greaterThanOrEqualTo(3));
        expect(posts.every((p) => p.$2.contains('reason=film')), isTrue, reason: 'the first report\'s reason kept while it fails');
        final before = posts.length;
        mode = 'ok';
        await until(() => rep.lastAnswer == 'ok', 'the line back');
        final back = posts[before].$2;
        expect(back, contains('reason=film'));
        final sentTick = int.parse(RegExp(r'alarm=change\+(\d+)').firstMatch(back)!.group(1)!);
        expect(tick - sentTick, lessThanOrEqualTo(30), reason: 'the newest state, not an old one kept');
        // back to the normal rate: at most 2 a second though every report is a change
        final at = posts.length;
        await Future<void>.delayed(const Duration(milliseconds: 1000));
        await rep.stop();
        expect(posts.length - at, lessThanOrEqualTo(3));
        expect(logs.where((l) => l == 'now_playing_no_answer'), hasLength(1));
        expect(logs.where((l) => l == 'now_playing_back'), hasLength(1));
      });
    }

    for (final m in ['busy', 'busy-text']) {
      test('503 $m with Retry-After: 2: the next report waits 2 s', () async {
        mode = m;
        retryAfter = '2';
        final rep = reporter([]);
        rep.start();
        await until(() => posts.length >= 2, 'the second try');
        await rep.stop();
        expect(posts[1].$1.difference(posts[0].$1).inMilliseconds, greaterThanOrEqualTo(1970));
        expect(rep.lastAnswer, 'BUSY');
      });
    }
  });
}

/// A fake hub's handler, run so that tearDown's `server.close(force: true)` may cut a request still in
/// flight (a loaded PC): the read, write or close of that request then fails, which is the test ending,
/// not a finding (our AD train gate 10-30 00:11: 'Connection closed while receiving data').
Future<void> _tolerateTeardown(Future<void> Function() handle) async {
  try {
    await handle();
  } on HttpException {
    // the server was forced down
  } on SocketException {
    // the server was forced down
  }
}
