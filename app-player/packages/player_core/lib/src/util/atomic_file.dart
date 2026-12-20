// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:convert';
import 'dart:io';

/// Writes [text] to [path] in one step: a temporary file in the same folder, flushed to the disk,
/// then renamed over [path]. A crash leaves the old file or the new one, never half of one (a
/// rename within one folder is atomic on NTFS, APFS and ext4).
Future<void> writeFileAtomic(String path, String text) => writeBytesAtomic(path, utf8.encode(text));

/// [writeFileAtomic] for bytes (the holding slide's PNG, P4).
Future<void> writeBytesAtomic(String path, List<int> bytes) async {
  final tmp = File('$path.tmp');
  final raf = await tmp.open(mode: FileMode.write);
  try {
    await raf.writeFrom(bytes);
    await raf.flush(); // FlushFileBuffers / fsync: on the disk before the rename
  } finally {
    await raf.close();
  }
  try {
    await tmp.rename(path);
  } catch (_) {
    try {
      await tmp.delete();
    } catch (_) {}
    rethrow;
  }
}

/// [writeFileAtomic] in one synchronous step: the playlist editor (P3b) checks, writes and hands the
/// result to the engine with nothing else running in between (a show file is a few kilobytes).
void writeFileAtomicSync(String path, String text) {
  final tmp = File('$path.tmp');
  final raf = tmp.openSync(mode: FileMode.write);
  try {
    raf.writeFromSync(utf8.encode(text));
    raf.flushSync();
  } finally {
    raf.closeSync();
  }
  try {
    tmp.renameSync(path);
  } catch (_) {
    try {
      tmp.deleteSync();
    } catch (_) {}
    rethrow;
  }
}
