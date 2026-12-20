// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.7: the `run_transition` line (an item started by itself after the one before ended).
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  final t0 = DateTime(2026, 11, 25, 14, 1, 52, 490);
  String? usb = 'streaming';
  final asked = <int>[];
  Map<String, Object?>? on(ShowEvent e, int ms) => RunTransitions().onEvent(e, t0, usb: () => usb, names: (i) => 'x');

  test('the next item after an end with end action next: gap, USB, names, titles', () {
    final r = RunTransitions();
    Map<String, Object?>? at(ShowEvent e, int ms) => r.onEvent(e, t0.add(Duration(milliseconds: ms)),
        usb: () => usb, names: (i) => (asked..add(i)).isEmpty ? '' : 'kept', title: (i) => 'item $i');
    expect(at(const ShowEvent(ShowEvent.ended, item: 3, data: {'end_action': 'next'}), 0), isNull);
    final d = at(const ShowEvent(ShowEvent.started, item: 4, data: {'mode': 'play'}), 1200)!;
    expect(d, {'from': 3, 'to': 4, 'title': 'item 4', 'gap_ms': 1200, 'usb': 'streaming', 'names': 'kept', 'mode': 'play'});
    expect(asked, [4]);
    // once only
    expect(at(const ShowEvent(ShowEvent.started, item: 4), 1300), isNull);
  });

  test('not a run: another end action, another item, an operator start long after, other events', () {
    final r = RunTransitions();
    Map<String, Object?>? at(ShowEvent e, int ms) =>
        r.onEvent(e, t0.add(Duration(milliseconds: ms)), usb: () => usb, names: (i) => 'none');
    at(const ShowEvent(ShowEvent.ended, item: 1, data: {'end_action': 'holding'}), 0);
    expect(at(const ShowEvent(ShowEvent.started, item: 2), 500), isNull, reason: 'the holding picture came between');
    at(const ShowEvent(ShowEvent.ended, item: 1, data: {'end_action': 'next'}), 0);
    expect(at(const ShowEvent(ShowEvent.started, item: 5), 500), isNull, reason: 'not the next item');
    at(const ShowEvent(ShowEvent.ended, item: 1, data: {'end_action': 'next'}), 0);
    expect(at(const ShowEvent(ShowEvent.started, item: 2), 61000), isNull, reason: 'over a minute: not a run');
    at(const ShowEvent(ShowEvent.ended, item: 1, data: {'end_action': 'next'}), 0);
    expect(at(const ShowEvent(ShowEvent.paused, item: 1), 100), isNull);
    usb = null;
    expect(at(const ShowEvent(ShowEvent.started, item: 2), 900)?['usb'], 'unknown', reason: 'no hub status');
    expect(on(const ShowEvent(ShowEvent.started, item: 2), 0), isNull, reason: 'nothing ended before');
  });
}
