// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:async';

import 'package:flutter/foundation.dart';

/// The show log's latest lines for the Show log panel (P5): the day's file as it was at start, then
/// every line as it is written. The position lines (every 5 s while a film plays) are left out.
class LogController extends ChangeNotifier {
  LogController({List<Map<String, Object?>> initial = const [], Stream<Map<String, Object?>>? lines, this.keep = 400}) {
    reset(initial);
    if (lines != null) _sub = lines.listen(add);
  }

  final int keep;
  final _lines = <Map<String, Object?>>[];
  StreamSubscription<Map<String, Object?>>? _sub;

  static const hidden = {'position'};

  /// Oldest first.
  List<Map<String, Object?>> get lines => List.unmodifiable(_lines);

  /// A new day's file (or another show): its lines instead.
  void reset(List<Map<String, Object?>> lines) {
    _lines
      ..clear()
      ..addAll(lines.where((l) => !hidden.contains(l['type'])));
    _trim();
    notifyListeners();
  }

  void add(Map<String, Object?> line) {
    if (hidden.contains(line['type'])) return;
    _lines.add(line);
    _trim();
    notifyListeners();
  }

  void _trim() {
    if (_lines.length > keep) _lines.removeRange(0, _lines.length - keep);
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }
}
