// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Windows named-pipe transport against a pipe server made here (mpv-like: it answers only
/// after it has read three lines). Proves that a read waiting in the transport never holds up a
/// write. Windows only.
@TestOn('windows')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:player_core/player_core.dart';
import 'package:player_core/src/mpv/transport_windows.dart';
import 'package:player_core/src/mpv/win32.dart';
import 'package:test/test.dart';

import 'load_wait.dart' show loadTimeout;

/// Server isolate: a synchronous pipe; reads until three lines came, answers, then waits for the
/// client to go and reports what it read.
void _server(List<Object> a) {
  final name = (a[0] as String).toNativeUtf16();
  final port = a[1] as SendPort;
  final h = createNamedPipe(name.cast(), pipeAccessDuplex, pipeTypeByte | pipeWait, 1, 4096, 4096, 0, nullptr);
  port.send('listening');
  connectNamedPipe(h, nullptr);
  final buf = calloc<Uint8>(4096);
  final n = calloc<Uint32>();
  var text = '';
  while ('\n'.allMatches(text).length < 3) {
    if (readFileBlocking(h, buf, 4096, n, nullptr) == 0) break;
    text += utf8.decode(buf.asTypedList(n.value));
  }
  final reply = utf8.encode('{"got":${'\n'.allMatches(text).length}}\n');
  final out = calloc<Uint8>(reply.length);
  out.asTypedList(reply.length).setAll(0, reply);
  writeFileBlocking(h, out, reply.length, n, nullptr);
  // Until the client closes its end.
  while (readFileBlocking(h, buf, 4096, n, nullptr) != 0) {}
  closeHandle(h);
  port.send(text);
}

var _count = 0;

Future<(String, ReceivePort)> _startServer() async {
  final name = '\\\\.\\pipe\\player-core-test-$pid-${_count++}';
  final rp = ReceivePort();
  final ready = Completer<void>();
  final done = StreamController<Object?>();
  rp.listen((m) => m == 'listening' ? ready.complete() : done.add(m));
  await Isolate.spawn(_server, [name, rp.sendPort]);
  await ready.future;
  return (name, rp);
}

void main() {
  test('writes go out while a read waits; replies come in', () async {
    final (name, rp) = await _startServer();
    final t = await NamedPipeTransport.connect(name, timeout: loadTimeout);
    final lines = t.input.transform(const Utf8Decoder()).transform(const LineSplitter());
    final first = lines.first;
    // The transport's reader has a read pending from the start; the server sends nothing yet.
    await Future<void>.delayed(const Duration(milliseconds: 100));
    for (var i = 0; i < 3; i++) {
      await t.write(utf8.encode('{"command":["get_property","pause"],"request_id":$i}\n'))
          .timeout(loadTimeout);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(await first.timeout(loadTimeout), '{"got":3}');
    await t.close();
    rp.close();
  });

  test('close ends a pending read at once; the input stream is done', () async {
    final (name, rp) = await _startServer();
    final t = await NamedPipeTransport.connect(name, timeout: loadTimeout);
    final done = t.input.drain<void>();
    final sw = Stopwatch()..start();
    await t.close();
    await done.timeout(loadTimeout);
    expect(sw.elapsedMilliseconds, lessThan(1500));
    await expectLater(t.write([1]), throwsA(isA<MpvConnectException>()));
    rp.close();
  });

  test('no server: MpvConnectException saying so', () async {
    await expectLater(
        NamedPipeTransport.connect('\\\\.\\pipe\\player-core-test-none-$pid'),
        throwsA(isA<MpvConnectException>().having((e) => e.reason, 'reason', contains('not running'))));
  });

  test('a reply is read in full, then close ends the input', () async {
    final (name, rp) = await _startServer();
    final t = await NamedPipeTransport.connect(name, timeout: loadTimeout);
    final got = <String>[];
    final done = t.input.transform(const Utf8Decoder()).listen(got.add).asFuture<void>();
    for (var i = 0; i < 3; i++) {
      await t.write(utf8.encode('x\n'));
    }
    // The server answers, then waits for us to close.
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await t.close();
    await done.timeout(loadTimeout);
    expect(got.join(), '{"got":3}\n');
    rp.close();
  });
}
