// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The kit's event stream and its fallback (P3): meters every 200 ms from `GET /api/v1/events`,
/// polling `/status` after BUSY (the hub serves at most 2 streams), a stream that breaks or goes
/// silent, and back to the stream when it can be had again. Against a small HTTP server made here.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'load_wait.dart' show loadTimeout;

Map<String, Object?> status(double rms) => {
      'api': 1,
      'state': 'on_air',
      'on_air': true,
      'usb': {
        'state': 'streaming',
        'channels': 4,
        'card': 'Auracast Hub 4ch',
        'underruns': 0,
        'inputs': [
          for (var c = 0; c < 4; c++)
            {'ch': c, 'rms_dbfs': rms - c, 'peak_dbfs': rms + 10, 'hold_dbfs': rms + 12, 'clips': c == 3 ? 2 : 0, //
             'clipping': c == 3, 'silent': false},
        ],
      },
      'broadcasts': [
        {'index': 1, 'name': 'Cinema INT', 'lang': 'eng', 'air': 'on_air', 'enabled': true, 'route': {'ch': 0, 'ch2': -1}},
        {'index': 2, 'name': 'Cinema EL', 'lang': 'ell', 'air': 'on_air', 'enabled': true, 'route': {'ch': 1, 'ch2': 2}},
      ],
    };

/// A hub: /info, /status, /events (as [eventsMode] says).
class FakeHub {
  late HttpServer server;
  var eventsMode = 'stream'; // stream, busy, unsupported, one (one event, then silence), close (3 events, then closed)
  var eventRequests = 0;
  var statusRequests = 0;
  var rms = -20.0;

  /// 0.47.0 (P13): /status answers 503 BUSY (p4-web's request budget), with this Retry-After when not null.
  var statusBusy = false;
  String? retryAfter;
  final _open = <HttpResponse>[];

  Uri get base => Uri.parse('http://127.0.0.1:${server.port}');

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final res = req.response;
      switch (req.uri.path) {
        case '/api/v1/info':
          res.headers.contentType = ContentType.json;
          res.write(jsonEncode({'api': 1, 'firmware': 'test', 'features': {'events': true}}));
          await res.close();
        case '/api/v1/status':
          statusRequests++;
          if (statusBusy) {
            res.statusCode = 503;
            if (retryAfter != null) res.headers.set('Retry-After', retryAfter!);
            res.headers.contentType = ContentType.json;
            res.write(jsonEncode({'ok': false, 'error': 'BUSY', 'message': 'Too many requests: slow down.'}));
            await res.close();
            return;
          }
          res.headers.contentType = ContentType.json;
          res.write(jsonEncode(status(rms)));
          await res.close();
        case '/api/v1/events':
          eventRequests++;
          if (eventsMode == 'busy' || eventsMode == 'unsupported') {
            res.statusCode = eventsMode == 'busy' ? 503 : 501;
            res.headers.contentType = ContentType.json;
            res.write(jsonEncode({'ok': false, 'error': eventsMode == 'busy' ? 'BUSY' : 'NOT_SUPPORTED', 'message': 'no'}));
            await res.close();
            return;
          }
          res.headers.set('Content-Type', 'text/event-stream');
          res.bufferOutput = false;
          _open.add(res);
          final mode = eventsMode;
          for (var i = 0; mode == 'stream' || (mode == 'one' && i < 1) || (mode == 'close' && i < 3); i++) {
            try {
              res.write(': a comment\n\nevent: hello\ndata: {"x": 1}\n\nevent: status\ndata: ${jsonEncode(status(rms))}\n\n');
              await res.flush();
            } catch (_) {
              return; // the client went away
            }
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
          if (mode == 'close') {
            _open.remove(res);
            await res.close();
          }
      }
    });
  }

  Future<void> stop() async {
    for (final r in _open) {
      try {
        await r.close();
      } catch (_) {}
    }
    await server.close(force: true);
  }
}

Future<void> until(bool Function() c, {Duration timeout = loadTimeout}) async {
  final sw = Stopwatch()..start();
  while (!c()) {
    if (sw.elapsed > timeout) throw TimeoutException('condition', timeout);
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  late FakeHub hub;
  KitPoller? poller;
  setUp(() async {
    hub = FakeHub();
    await hub.start();
  });
  tearDown(() async {
    await poller?.stop();
    poller = null;
    await hub.stop();
  });

  KitPoller make() => poller = KitPoller(
        KitClient(hub.base, timeout: const Duration(milliseconds: 800)),
        useEvents: true,
        fastInterval: const Duration(milliseconds: 60),
        eventsRetry: const Duration(milliseconds: 400),
        eventsSilence: const Duration(milliseconds: 300),
      );

  test('the SSE decoder: status events only, data over several lines, comments skipped', () async {
    final lines = Stream.fromIterable([
      ': hello', '', 'event: status', 'data: {"a":', 'data: 1}', '', 'event: other', 'data: {"b": 2}', '', //
      'event: status', 'data: not json', '', 'event:status', 'data:{"c": 3}', '',
    ]);
    expect(await lines.transform(const SseStatusDecoder()).toList(), [
      {'a': 1},
      {'c': 3},
    ]);
  });

  test('the event stream: meters per USB channel every 200 ms (here 50), the feed says events', () async {
    final p = make()..start();
    await until(() => p.view.inputs.length == 4);
    final v = p.view;
    expect(v.feed, KitFeed.events);
    expect(v.feedNote, isNull);
    expect(v.online, isTrue);
    expect(v.inputs[0].rmsDbfs, -20);
    expect(v.inputs[1].rmsDbfs, -21);
    expect(v.inputs[0].peakDbfs, -10);
    expect(v.inputs[0].holdDbfs, -8);
    expect(v.inputs[3].clipping, isTrue);
    expect(v.inputs[3].clips, 2);
    expect(v.broadcasts[1].routeCh, 1);
    expect(v.broadcasts[1].routeCh2, 2);
    hub.rms = -30;
    await until(() => p.view.inputs.first.rmsDbfs == -30);
    expect(hub.statusRequests, 0, reason: 'no polling while the stream runs');
  });

  test('BUSY: polling instead (meters from /status), the stream again when it is free', () async {
    hub.eventsMode = 'busy';
    final p = make()..start();
    await until(() => p.view.inputs.isNotEmpty && hub.statusRequests >= 2);
    expect(p.view.feed, KitFeed.polling);
    expect(p.view.feedNote, contains('BUSY'));
    expect(p.view.online, isTrue);
    hub.eventsMode = 'stream';
    await until(() => p.view.feed == KitFeed.events);
    final polls = hub.statusRequests;
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(hub.statusRequests, polls, reason: 'polling stops once the stream runs');
  });

  test('a stream that ends or goes silent: polling at once, the stream again later', () async {
    hub.eventsMode = 'close';
    final p = make()..start();
    await until(() => hub.eventRequests >= 1 && p.view.feed == KitFeed.polling);
    expect(p.view.feedNote, 'the event stream ended');
    await until(() => hub.statusRequests >= 1);
    hub.eventsMode = 'one';
    await until(() => hub.eventRequests >= 2);
    await until(() => p.view.feedNote?.startsWith('no event for') ?? false);
    expect(p.view.online, isTrue);
  });

  test('NOT_SUPPORTED (the cable): polling', () async {
    hub.eventsMode = 'unsupported';
    final p = make()..start();
    await until(() => p.view.feedNote != null && p.view.inputs.isNotEmpty);
    expect(p.view.feedNote, contains('NOT_SUPPORTED'));
    expect(p.view.inputs, hasLength(4));
  });

  test('the hub goes away: KIT OFFLINE without meters, the last values stale', () async {
    final p = make()..start();
    await until(() => p.view.feed == KitFeed.events && p.view.inputs.isNotEmpty);
    await hub.stop();
    await until(() => !p.view.online);
    expect(p.view.inputs, isEmpty, reason: 'old levels would look live');
    expect(p.view.card, 'Auracast Hub 4ch', reason: 'the last values stay, stale');
    expect(p.view.feed, KitFeed.polling);
  });

  // 0.47.0 (P13, p4-web's request budget): a BUSY read keeps the last view and waits as asked; no KIT OFFLINE
  test('BUSY with Retry-After on /status: the last view stays, the next read waits for Retry-After', () async {
    hub.eventsMode = 'unsupported';
    final p = make()..start();
    await until(() => p.view.online && p.view.inputs.isNotEmpty);
    hub
      ..statusBusy = true
      ..retryAfter = '1';
    await until(() => p.busyAnswers >= 1);
    final n = hub.statusRequests;
    final shown = <bool>[];
    final sub = p.views.listen((v) => shown.add(v.online));
    await Future<void>.delayed(const Duration(milliseconds: 700));
    expect(hub.statusRequests, n, reason: 'no read before Retry-After (the fallback polls every 60 ms here)');
    expect(p.view.online, isTrue);
    expect(p.calm, isTrue);
    expect(p.view.inputs, hasLength(4), reason: 'the last view, as it was');
    expect(shown, isNot(contains(false)), reason: 'no KIT OFFLINE for a BUSY');
    hub.statusBusy = false;
    await until(() => !p.calm);
    expect(p.view.online, isTrue);
    await sub.cancel();
  });

  test('BUSY without Retry-After: 1 s, 2 s, ... between reads; offline only after busyOffline', () async {
    hub.eventsMode = 'unsupported';
    final p = poller = KitPoller(KitClient(hub.base, timeout: const Duration(milliseconds: 800)),
        useEvents: true,
        fastInterval: const Duration(milliseconds: 60),
        eventsRetry: const Duration(seconds: 30),
        busyOffline: const Duration(milliseconds: 2500))
      ..start();
    await until(() => p.view.online && p.view.inputs.isNotEmpty);
    hub.statusBusy = true;
    final n = hub.statusRequests;
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    expect(hub.statusRequests - n, inInclusiveRange(1, 2), reason: 'one refused read, then a wait of 1 s, then 2 s');
    expect(p.view.online, isTrue);
    await until(() => !p.view.online, timeout: const Duration(seconds: 10));
    expect(p.view.error, contains('BUSY'));
  });

  test('Retry-After: seconds read, at most a minute; anything else none', () {
    expect(parseRetryAfter('2'), const Duration(seconds: 2));
    expect(parseRetryAfter(' 0.5 '), const Duration(milliseconds: 500));
    expect(parseRetryAfter('3600'), const Duration(minutes: 1));
    expect(parseRetryAfter(null), isNull);
    expect(parseRetryAfter('Wed, 21 Oct 2026 07:28:00 GMT'), isNull);
    expect(parseRetryAfter('-1'), isNull);
  });
}
