// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:async';
import 'dart:convert';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

/// A transport whose far end the test plays by hand.
class _Wire implements MpvTransport {
  final _in = StreamController<List<int>>();
  final sent = <Map<String, Object?>>[];
  var closed = false;

  @override
  Stream<List<int>> get input => _in.stream;

  @override
  Future<void> write(List<int> bytes) async {
    if (closed) throw MpvConnectException('wire', 'closed');
    for (final l in const LineSplitter().convert(utf8.decode(bytes))) {
      sent.add(jsonDecode(l) as Map<String, Object?>);
    }
  }

  void line(String s) => _in.add(utf8.encode('$s\n'));
  void raw(String s) => _in.add(utf8.encode(s));

  @override
  Future<void> close() async {
    closed = true;
    await _in.close();
  }
}

/// A transport whose writes complete only when the test says so (the reply can come first).
class _SlowWire extends _Wire {
  final _go = Completer<void>();

  void release() => _go.complete();

  @override
  Future<void> write(List<int> bytes) async {
    await super.write(bytes);
    await _go.future;
  }
}

Future<void> _tick() => Future<void>.delayed(Duration.zero);

void main() {
  late _Wire w;
  late MpvIpc ipc;
  setUp(() {
    w = _Wire();
    ipc = MpvIpc(w, timeout: const Duration(milliseconds: 200));
  });

  test('request ids count up; replies may come out of order', () async {
    final a = ipc.get('pause');
    final b = ipc.get('time-pos');
    await _tick();
    expect(w.sent.map((m) => m['request_id']), [1, 2]);
    expect(w.sent[0]['command'], ['get_property', 'pause']);
    w.line('{"data":12.5,"request_id":2,"error":"success"}');
    w.line('{"data":true,"request_id":1,"error":"success"}');
    expect(await a, true);
    expect(await b, 12.5);
  });

  test('a reply split over several reads, and two in one read', () async {
    final a = ipc.get('a');
    final b = ipc.get('b');
    await _tick();
    w.raw('{"data":1,"requ');
    w.raw('est_id":1,"error":"success"}\n{"data":2,"request_id":2,"error":"success"}\n');
    expect(await a, 1);
    expect(await b, 2);
  });

  test('errors: MpvError with mpv\'s text; tryGet gives null for "property unavailable"', () async {
    final a = ipc.get('path');
    final b = ipc.tryGet('path');
    final c = ipc.command(['bogus']);
    await _tick();
    w.line('{"request_id":1,"error":"property unavailable"}');
    w.line('{"request_id":2,"error":"property unavailable"}');
    w.line('{"request_id":3,"error":"invalid parameter"}');
    await expectLater(a, throwsA(isA<MpvError>().having((e) => e.error, 'error', 'property unavailable')));
    expect(await b, isNull);
    await expectLater(c, throwsA(isA<MpvError>().having((e) => e.error, 'error', 'invalid parameter')));
  });

  test('an error reply before the write completes (a loaded PC): no uncaught error, the caller gets it (P8)', () async {
    final slow = _SlowWire();
    final ipc = MpvIpc(slow, timeout: const Duration(seconds: 2));
    // The reply comes while the write is still on its way: before the fix this was reported as an
    // uncaught error (the test fails on one), although tryGet handled it.
    final a = ipc.tryGet('video-params');
    final b = ipc.get('video-params');
    await _tick();
    slow.line('{"request_id":1,"error":"property unavailable"}');
    slow.line('{"request_id":2,"error":"property unavailable"}');
    await _tick();
    await _tick();
    slow.release();
    expect(await a, isNull);
    await expectLater(b, throwsA(isA<MpvError>()));
  });

  test('a command without a reply times out; a late reply is ignored', () async {
    final a = ipc.get('pause');
    await expectLater(a, throwsA(isA<MpvTimeout>()));
    w.line('{"data":true,"request_id":1,"error":"success"}');
    final b = ipc.get('pause', );
    await _tick();
    w.line('{"data":false,"request_id":2,"error":"success"}');
    expect(await b, false);
  });

  test('events and property changes, in between replies', () async {
    final events = <String>[];
    final changes = <String>[];
    ipc.events.listen((e) => events.add(e.name));
    ipc.propertyChanges.listen((c) => changes.add('$c'));
    final o = ipc.observe('pause');
    await _tick();
    expect(w.sent.single['command'], [ 'observe_property', 1, 'pause']);
    w.line('{"event":"property-change","id":1,"name":"pause","data":true}');
    w.line('{"request_id":1,"error":"success"}');
    w.line('{"event":"file-loaded"}');
    w.line('{"event":"end-file","reason":"eof","playlist_entry_id":1}');
    w.line('{"event":"property-change","id":1,"name":"time-pos"}');
    w.line('garbage that is not json');
    w.line('{"event":"playback-restart"}');
    await o;
    await _tick();
    expect(events, ['file-loaded', 'end-file', 'playback-restart']);
    expect(changes, ['pause=true', 'time-pos=null']);
  });

  test('a closed connection fails every pending request and completes closed', () async {
    final a = ipc.get('pause');
    await _tick();
    await w.close();
    await expectLater(a, throwsA(isA<MpvDisconnected>()));
    await ipc.closed;
    expect(ipc.isClosed, isTrue);
    await expectLater(ipc.get('x'), throwsA(isA<MpvDisconnected>()));
  });

  test('set and command send what mpv expects', () async {
    unawaited(ipc.set('user-data/ecoframes/item', '3').catchError((Object _) {}));
    unawaited(ipc.command(['loadfile', 'a b.mkv', 'replace', -1, {'start': '5'}]).catchError((Object _) => null));
    await _tick();
    expect(w.sent[0]['command'], ['set_property', 'user-data/ecoframes/item', '3']);
    expect(w.sent[1]['command'], ['loadfile', 'a b.mkv', 'replace', -1, {'start': '5'}]);
    await ipc.close();
  });
}
