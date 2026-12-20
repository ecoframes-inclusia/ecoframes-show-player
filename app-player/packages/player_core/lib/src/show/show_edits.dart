// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The operator's edits during a show (subtitle offsets and on/off, in and out points: P3) written
/// into the show file: [delay] after the last one, only the keys edited ([ShowFile.patchItem]).
library;

import 'dart:async';

import '../engine/show_event.dart';
import '../msg.dart';
import 'show.dart';
import 'show_disk.dart';
import 'show_file.dart';

class ShowEditWriter {
  ShowEditWriter({required this.path, required this.onProblem, this.delay = const Duration(seconds: 1), this.disk, this.now});

  /// 0.57.0 (E): the file as the player last read or wrote it: a file another tool changed since is never written
  /// over; the edits go next to it ([ShowDisk.writeAside]) and the operator is told. Null: no guard (tests, before 0.57.0).
  final ShowDisk? disk;
  final DateTime Function()? now;

  /// The show file being played; null = none open (the edits cannot be kept).
  final String? Function() path;

  /// Tells the operator what could not be written.
  final void Function(Msg) onProblem;
  final Duration delay;

  final _edits = <String, Map<String, Object?>>{};
  Timer? _timer;
  Future<void> _writing = Future.value();

  bool get pending => _edits.isNotEmpty;

  /// An engine event: [ShowEvent.edited] edits of [show]'s items are queued, others ignored.
  void add(ShowEvent e, Show show) {
    final i = e.item;
    final key = e.data['key'];
    if (e.type != ShowEvent.edited || i == null || key is! String || i < 0 || i >= show.items.length) return;
    (_edits[show.items[i].id] ??= {})[key] = e.data['value'];
    _timer?.cancel();
    _timer = Timer(delay, () => unawaited(flush()));
  }

  /// Writes the queued edits now (also before another show opens and when the app quits).
  Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    final edits = Map.of(_edits);
    _edits.clear();
    if (edits.isEmpty) return _writing;
    return _writing = _writing.then((_) => _write(edits));
  }

  Future<void> _write(Map<String, Map<String, Object?>> edits) async {
    final p = path();
    if (p == null) {
      onProblem(const Msg('edits.no_show', 'The change is not saved: no show file is open (Ctrl+O).'));
      return;
    }
    final d = disk;
    if (d != null && d.path == p && d.changedOnDisk()) {
      // 0.57.0 (E): the player's version (the file it knew with these edits) next to the newer file, never over it
      final root = d.root;
      if (root != null) {
        final items = root['items'];
        for (final e in edits.entries) {
          if (items is List) {
            for (final it in items) {
              if (it is Map<String, Object?> && it['id'] == e.key) it.addAll(e.value);
            }
          }
        }
        try {
          final aside = ShowDisk.writeAside(p, root, (now ?? DateTime.now)());
          onProblem(ShowDisk.keptAside(p, aside));
        } catch (err) {
          onProblem(Msg('edits.cannot_write', 'The show file could not be written ($p): $err', {'path': p, 'error': '$err'}));
        }
      }
      return;
    }
    for (final e in edits.entries) {
      try {
        await ShowFile.patchItem(p, e.key, e.value);
      } catch (err) {
        onProblem(Msg('edits.cannot_write', 'The show file could not be written ($p): $err', {'path': p, 'error': '$err'}));
      }
    }
    if (d != null && d.path == p) d.remember(p);
  }

  void dispose() => _timer?.cancel();
}
