// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:async';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_mpv.dart';

void main() {
  late Directory dir;
  late FakeMpv mpv;
  late ConfidenceMonitor m;
  final views = <MonitorView>[];

  setUp(() async {
    views.clear();
    dir = await Directory.systemTemp.createTemp('monitor_test');
    mpv = FakeMpv();
    m = ConfidenceMonitor(
      connect: () async => MpvIpc(mpv.connect()),
      dir: '${dir.path}${Platform.pathSeparator}monitor',
      every: const Duration(milliseconds: 40),
      // 0.42.0 (our loaded gate): a picture's time is real time; on a loaded PC 150 ms turned it off by
      // itself before three pictures. The test of a slow picture makes its own picture slower than this.
      maxShot: const Duration(seconds: 2),
    );
    m.views.listen(views.add);
    // A film shows: a picture to take.
    final engineSide = MpvIpc(mpv.connect());
    await engineSide.command(['loadfile', '${dir.path}${Platform.pathSeparator}film.mkv', 'replace', -1, <String, Object?>{}]);
    await settle();
  });
  tearDown(() async {
    await m.dispose();
    // 0.49.0 (our p4-ctl gate): on Windows a picture's read can still hold its file for a moment after the
    // monitor stops (errno 32): a few tries, then the temp folder is left to the system.
    for (var i = 0;; i++) {
      try {
        await dir.delete(recursive: true);
        return;
      } on FileSystemException {
        if (i >= 9) return;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  });

  test('off by default; on: a picture about every interval, on a connection of its own; off closes it', () async {
    expect(m.on, isFalse);
    expect(mpv.connections, hasLength(1));
    await m.start();
    await waitFor(() => mpv.screenshots >= 3);
    expect(mpv.connections, hasLength(2), reason: 'its own connection, not the engine\'s');
    final shot = mpv.commands.lastWhere((c) => c[0] == 'screenshot-to-file');
    expect(shot[2], 'window', reason: 'what the audience sees: the film with its subtitles');
    expect(shot[1] as String, endsWith('.jpg'));
    expect(m.view.frame!.bytes, hasLength(5));
    expect(m.view.frame!.note, isNull);
    await m.toggle();
    expect(m.on, isFalse);
    expect(m.view.offReason, isNull);
    final n = mpv.screenshots;
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(mpv.screenshots, n, reason: 'no more pictures');
    await waitFor(() => mpv.connections.length == 1);
  });

  test('no picture (black, BLACKOUT): says so, goes on', () async {
    await mpv.connections.first.write('{"command": ["set_property", "vid", "no"], "request_id": 99}\n'.codeUnits);
    await settle();
    await m.start();
    await waitFor(() => m.view.frame != null);
    expect(m.view.frame!.bytes, isNull);
    expect(m.view.frame!.note, 'no picture (black)');
    expect(m.on, isTrue);
  });

  test('a picture that takes too long turns it off, with the reason', () async {
    mpv.screenshotDelay = const Duration(seconds: 5);
    await m.start();
    await waitFor(() => !m.on);
    expect(m.view.offReason, contains('BLACKOUT could have waited'));
  });

  test('dropped frames while it runs turn it off; a new film\'s count starts again', () async {
    await m.start();
    m.filmDrops(4); // the count when it started
    m.filmDrops(4);
    expect(m.on, isTrue);
    m.filmDrops(0); // another film: its own count
    m.filmDrops(0);
    expect(m.on, isTrue);
    m.filmDrops(2);
    await waitFor(() => !m.on);
    expect(m.view.offReason, contains('mpv dropped 2 frame(s)'));
    await m.start();
    expect(m.view.offReason, isNull, reason: 'on again: the reason goes');
  });

  test('mpv goes away: it connects again when mpv is back', () async {
    await m.start();
    await waitFor(() => mpv.screenshots >= 1);
    await mpv.crash();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(m.on, isTrue);
    mpv.dead = false;
    final n = mpv.screenshots;
    // (the fake's video track is gone with the crash: "no picture")
    await waitFor(() => m.view.frame?.note != null || mpv.screenshots > n);
    expect(m.on, isTrue);
  });
}
