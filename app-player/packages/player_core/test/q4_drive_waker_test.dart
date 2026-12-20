// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.3 (Q4): the film drives kept awake between films. A round reads one 64 KB block of the next coming film on each
/// drive at a varying offset (beyond Windows' cache), logged once per break; a film playing ends the break; before a
/// film loads its first MB is read. Fakes only (no drive is touched).
library;

import 'dart:math';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  late List<(String, int, int)> reads;
  late List<(String, Map<String, Object?>)> log;
  late Set<String> broken;
  late DriveWaker w;

  setUp(() {
    reads = [];
    log = [];
    broken = {};
    w = DriveWaker(
      log: (t, d) => log.add((t, d)),
      random: Random(7),
      size: (p) async => 4 << 30, // 4 GB films
      read: (p, o, n) async {
        if (broken.any(p.startsWith)) throw const FileSystemLikeError('the device is not ready');
        reads.add((p, o, n));
        return n;
      },
    );
  });

  test('a round: one block of the first coming film on each drive, at varying offsets; logged once per break', () async {
    final coming = [r'F:\films\a.mkv', r'F:\films\b.mkv', r'E:\spots\c.mp4', r'F:\films\d.mkv'];
    await w.round(coming);
    expect([for (final r in reads) (r.$1, r.$3)], [(r'F:\films\a.mkv', 64 << 10), (r'E:\spots\c.mp4', 64 << 10)]);
    await w.round(coming);
    expect(reads, hasLength(4));
    expect(reads[0].$2, isNot(reads[2].$2), reason: 'another offset each time: not from the cache');
    expect(reads.every((r) => r.$2 % (64 << 10) == 0 && r.$2 < (4 << 30)), isTrue);
    expect(log.where((l) => l.$1 == 'drive_wake'), hasLength(1), reason: 'once per break');
    expect(log.first.$2['drives'], ['F:', 'E:']);
    w.filmPlays();
    expect((log.last.$1, log.last.$2['rounds']), ('drive_wake_end', 2));
    w.filmPlays();
    expect(log.where((l) => l.$1 == 'drive_wake_end'), hasLength(1));
    await w.round(coming);
    expect(log.where((l) => l.$1 == 'drive_wake'), hasLength(2), reason: 'a new break');
  });

  test('a film that starts during a round stops it; nothing coming: no read; a drive gone: said once per break', () async {
    var quiet = true;
    await w.round([r'F:\a.mkv', r'E:\b.mkv'], stillQuiet: () {
      final q = quiet;
      quiet = false;
      return q;
    });
    expect(reads, hasLength(1));
    reads.clear();
    await w.round(const []);
    expect(reads, isEmpty);
    broken.add('G:');
    await w.round([r'G:\x.mkv', r'F:\a.mkv']);
    await w.round([r'G:\x.mkv', r'F:\a.mkv']);
    expect(log.where((l) => l.$1 == 'drive_wake_failed'), hasLength(1));
    expect(reads.map((r) => r.$1), [r'F:\a.mkv', r'F:\a.mkv'], reason: 'the other drive still read');
  });

  test("before a film loads: its first MB, with the time it took; an error is logged, never thrown", () async {
    await w.ahead(r'F:\films\a.mkv');
    expect(reads.single, (r'F:\films\a.mkv', 0, 1 << 20));
    expect(log.single.$1, 'drive_ahead');
    expect(log.single.$2, containsPair('bytes', 1 << 20));
    broken.add('F:');
    await w.ahead(r'F:\films\a.mkv');
    expect(log.last.$2['error'], contains('not ready'));
  });

  test('the drive of a path', () {
    expect(driveOf(r'f:\films\a.mkv'), 'F:');
    expect(driveOf('F:/films/a.mkv'), 'F:');
    expect(driveOf(r'\\nas\films\a.mkv'), r'\\nas\films');
    expect(driveOf('/media/a.mkv'), '/');
  });
}

class FileSystemLikeError implements Exception {
  const FileSystemLikeError(this.message);
  final String message;
  @override
  String toString() => message;
}
