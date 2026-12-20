// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_sntp.dart';

void main() {
  late FakeSntpServer server;
  setUp(() async => server = await FakeSntpServer.start());
  tearDown(() => server.close());

  test('measures the offset to a server whose clock is 3.5 s ahead: the laptop is slow, a warning', () async {
    server.offset = const Duration(milliseconds: 3500);
    final c = SntpClient(port: server.port);
    final o = await c.query('127.0.0.1');
    expect(o.seconds, closeTo(3.5, 0.1));
    expect(o.roundTrip.inMilliseconds, lessThan(500));
    final st = await c.check(['127.0.0.1']);
    expect(st.warn, isTrue);
    expect(st.summary, contains('slow'));
  });

  test('a clock within 1 s passes; a fast laptop is called fast', () async {
    server.offset = const Duration(milliseconds: -300);
    final st = await SntpClient(port: server.port).check(['127.0.0.1']);
    expect(st.warn, isFalse);
    expect(st.offset!.seconds, closeTo(-0.3, 0.1));
    expect(st.summary, startsWith('-0.'));
    server.offset = const Duration(seconds: -2);
    final fast = await SntpClient(port: server.port).check(['127.0.0.1']);
    expect(fast.summary, contains('fast'));
  });

  test('no answer: a timeout with the server named; a warning, not an error', () async {
    server.silent = true;
    final c = SntpClient(port: server.port, timeout: const Duration(milliseconds: 300));
    await expectLater(c.query('127.0.0.1'), throwsA(isA<SntpException>().having((e) => e.reason, 'reason', contains('no answer'))));
    final st = await c.check(['127.0.0.1']);
    expect(st.offset, isNull);
    expect(st.warn, isTrue);
    expect(st.summary, startsWith('not checked'));
  });

  test('a server that is not synchronised (stratum 0) is refused', () async {
    server.stratum = 0;
    await expectLater(SntpClient(port: server.port).query('127.0.0.1'),
        throwsA(isA<SntpException>().having((e) => e.reason, 'reason', contains('stratum'))));
  });

  test('the first server that answers wins', () async {
    final st = await SntpClient(port: server.port, timeout: const Duration(seconds: 2))
        .check(['no-such-host.invalid', '127.0.0.1']);
    expect(st.offset?.server, '127.0.0.1');
    expect(server.requests, 1);
  });
}
