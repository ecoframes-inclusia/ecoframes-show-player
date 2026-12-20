// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// SHA-256 of the films (the design notes of the player "Pre-show checks"): read in a background isolate,
/// 1 MB at a time, and remembered in `checksums.json` in the state folder by path, size and
/// modification time, so a second check of an unchanged film is instant.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart' as c;

import '../util/atomic_file.dart';
import 'probes.dart';

class CachedFileHasher implements FileHasher {
  CachedFileHasher({this.cacheFile});

  /// Where the known checksums are kept; null = no cache.
  final String? cacheFile;
  Map<String, Object?>? _cache;

  @override
  Future<String> sha256(String path) async {
    final f = File(path);
    final st = await f.stat();
    if (st.type == FileSystemEntityType.notFound) throw FileSystemException('not found', path);
    final key = f.absolute.path;
    final cache = _load();
    final known = cache[key];
    if (known is Map && known['size'] == st.size && known['modified'] == st.modified.toUtc().toIso8601String() && known['sha256'] is String) {
      return known['sha256'] as String;
    }
    final hex = await Isolate.run(() => hashFile(key));
    cache[key] = {'size': st.size, 'modified': st.modified.toUtc().toIso8601String(), 'sha256': hex};
    final cf = cacheFile;
    if (cf != null) {
      try {
        await writeFileAtomic(cf, const JsonEncoder.withIndent(' ').convert(cache));
      } catch (_) {
        // only a cache
      }
    }
    return hex;
  }

  Map<String, Object?> _load() {
    if (_cache != null) return _cache!;
    final cf = cacheFile;
    try {
      final j = cf == null ? null : jsonDecode(File(cf).readAsStringSync());
      _cache = j is Map<String, Object?> ? j : <String, Object?>{};
    } catch (_) {
      _cache = <String, Object?>{};
    }
    return _cache!;
  }

  /// The SHA-256 of [path] in lower-case hex (runs where it is called; [sha256] runs it in an
  /// isolate).
  static String hashFile(String path) {
    final out = _Sink();
    final input = c.sha256.startChunkedConversion(out);
    final raf = File(path).openSync();
    try {
      final buf = List<int>.filled(1 << 20, 0);
      while (true) {
        final n = raf.readIntoSync(buf);
        if (n <= 0) break;
        input.add(n == buf.length ? buf : buf.sublist(0, n));
      }
    } finally {
      raf.closeSync();
    }
    input.close();
    return out.value.toString();
  }
}

class _Sink implements Sink<c.Digest> {
  late c.Digest value;

  @override
  void add(c.Digest data) => value = data;

  @override
  void close() {}
}
