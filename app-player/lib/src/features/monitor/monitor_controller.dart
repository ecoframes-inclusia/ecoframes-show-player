// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:player_core/player_core.dart';

/// The confidence monitor's state for the preview (P3): the core's [MonitorView]s.
class MonitorController extends ChangeNotifier {
  MonitorController(MonitorView initial, Stream<MonitorView>? views) : _view = initial {
    _sub = views?.listen((v) {
      _view = v;
      notifyListeners();
    });
  }

  /// Off and never turned on (widget tests, --smoke).
  MonitorController.off() : this(MonitorView.off, null);

  StreamSubscription<MonitorView>? _sub;
  MonitorView _view;

  MonitorView get view => _view;

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }
}
