// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:player_core/player_core.dart';

/// The timed starts for the widgets: the scheduler's [ScheduleView]s (4 a second).
class ScheduleController extends ChangeNotifier {
  ScheduleController(ScheduleView initial, Stream<ScheduleView>? views) : _view = initial {
    _sub = views?.listen((v) {
      _view = v;
      notifyListeners();
    });
  }

  StreamSubscription<ScheduleView>? _sub;
  ScheduleView _view;

  ScheduleView get view => _view;

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }
}
