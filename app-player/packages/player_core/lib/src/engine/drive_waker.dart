// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.3 (Q4, we 16:0x, our disk theory): keeps the film drives awake between films.
///
/// With Windows' disk timeout at never (change M) the afternoon of 2026-11-23 had no freezes, but the first item after a
/// 35-minute holding break (21:37:40, a trailer on F:) still stalled 3.9 s: most likely the USB drive's own firmware
/// standby, which Windows' setting does not reach. So while no film plays (the holding picture, black, a film cued or
/// armed) the app reads a small block (64 KB) at a varying offset of the next coming film on each drive every two
/// minutes ([round]): an offset far into a large film is not in Windows' cache, so the read reaches the drive. And
/// before a film loads it reads the film's first megabyte ([ahead]), so the drive is awake before mpv opens it.
///
/// Every read is asynchronous (Dart's file I/O runs off the app's isolate): a sleeping drive never blocks the UI. Logged
/// once per break (`drive_wake` when it starts, `drive_wake_end` with its rounds when a film plays), a failure once per
/// break per drive.
library;

import 'dart:io';
import 'dart:math';

/// Reads [length] bytes of [path] at [offset]; returns how many it read (a fake in the tests).
typedef BlockReader = Future<int> Function(String path, int offset, int length);

/// The size of [path] in bytes (a fake in the tests).
typedef FileSizer = Future<int> Function(String path);

Future<int> _read(String path, int offset, int length) async {
  final f = await File(path).open();
  try {
    await f.setPosition(offset);
    return (await f.read(length)).length;
  } finally {
    await f.close();
  }
}

Future<int> _size(String path) => File(path).length();

/// The drive of [path]: `F:` for `F:\films\a.mkv`, `\\server\share` for a share, '/' elsewhere.
String driveOf(String path) {
  final p = path.replaceAll('/', r'\');
  final m = RegExp(r'^([A-Za-z]:)').firstMatch(p);
  if (m != null) return m[1]!.toUpperCase();
  final u = RegExp(r'^(\\\\[^\\]+\\[^\\]+)').firstMatch(p);
  return u?[1]!.toLowerCase() ?? '/';
}

class DriveWaker {
  DriveWaker({required this.log, BlockReader? read, FileSizer? size, Random? random, this.block = 64 << 10, this.aheadBytes = 1 << 20})
      : _read_ = read ?? _read,
        _size_ = size ?? _size,
        _random = random ?? Random();

  /// The show log.
  final void Function(String type, Map<String, Object?> data) log;
  final BlockReader _read_;
  final FileSizer _size_;
  final Random _random;

  /// The block a round reads from each drive, and what [ahead] reads from a film's start.
  final int block, aheadBytes;

  bool _inBreak = false;
  int _rounds = 0;
  final _failedDrives = <String>{};

  /// A break is on (at least one round since the last film played).
  bool get inBreak => _inBreak;

  /// One round while no film plays: [coming] = the films of the coming items in the day's order (resolved paths). Reads
  /// one block of the first of them on each drive, at a varying offset. [stillQuiet] is asked before each read (a film
  /// that starts meanwhile stops the round).
  Future<void> round(List<String> coming, {bool Function()? stillQuiet}) async {
    final byDrive = <String, String>{};
    for (final f in coming) {
      byDrive.putIfAbsent(driveOf(f), () => f);
    }
    if (byDrive.isEmpty) return;
    if (!_inBreak) {
      _inBreak = true;
      _rounds = 0;
      _failedDrives.clear();
      log('drive_wake', {'drives': [...byDrive.keys], 'files': [...byDrive.values], 'block': block});
    }
    _rounds++;
    for (final e in byDrive.entries) {
      if (stillQuiet != null && !stillQuiet()) return;
      try {
        final size = await _size_(e.value);
        final blocks = size ~/ block;
        final offset = blocks <= 1 ? 0 : _random.nextInt(blocks - 1) * block;
        await _read_(e.value, offset, block);
      } catch (err) {
        if (_failedDrives.add(e.key)) log('drive_wake_failed', {'drive': e.key, 'file': e.value, 'error': '$err'});
      }
    }
  }

  /// A film plays: the break ends (logged with its rounds).
  void filmPlays() {
    if (!_inBreak) return;
    log('drive_wake_end', {'rounds': _rounds});
    _inBreak = false;
    _rounds = 0;
  }

  /// Before [film] loads: its first [aheadBytes], so its drive is awake; logged with the time it took (a sleeping drive
  /// shows here). Never throws.
  Future<void> ahead(String film) async {
    final sw = Stopwatch()..start();
    try {
      final n = await _read_(film, 0, aheadBytes);
      log('drive_ahead', {'file': film, 'bytes': n, 'ms': sw.elapsedMilliseconds});
    } catch (err) {
      log('drive_ahead', {'file': film, 'ms': sw.elapsedMilliseconds, 'error': '$err'});
    }
  }
}
