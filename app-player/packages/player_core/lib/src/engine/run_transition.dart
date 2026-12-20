// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.7 (2026-11-25 14:1x: in a run of spots the next one's start was cut): every item that starts by itself
/// after the item before ended (its end action: the next plays) is logged as one `run_transition` line: how long the
/// gap was (`gap_ms`, the end to the start), Inclusia's USB at the start (`usb`: streaming, buffering, idle; as the hub
/// last said), and what became of the names (`names`: kept, applied, same, not_applied, none).
library;

import 'show_event.dart';

class RunTransitions {
  ({int item, DateTime at})? _ended;

  /// An item that ended longer ago than this before the next started is not a run (an operator's start).
  static const maxGap = Duration(seconds: 60);

  /// [e] at [now]: the data of a `run_transition` line when [e] is the start of the item right after one that ended
  /// with end action next; null otherwise. [usb] and [names] are read only then.
  Map<String, Object?>? onEvent(ShowEvent e, DateTime now,
      {required String? Function() usb, required String Function(int item) names, String? Function(int item)? title}) {
    switch (e.type) {
      case ShowEvent.ended:
        final i = e.item;
        _ended = i != null && e.data['end_action'] == 'next' ? (item: i, at: now) : null;
        return null;
      case ShowEvent.started:
        final was = _ended;
        _ended = null;
        final i = e.item;
        if (was == null || i == null || i != was.item + 1 || now.difference(was.at) > maxGap) return null;
        return {
          'from': was.item,
          'to': i,
          if (title?.call(i) != null) 'title': title!(i),
          'gap_ms': now.difference(was.at).inMilliseconds,
          'usb': usb() ?? 'unknown',
          'names': names(i),
          if (e.data['mode'] != null) 'mode': e.data['mode'],
        };
      default:
        return null;
    }
  }
}
