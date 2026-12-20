// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:async';

import 'package:ecoframes_show_player/src/features/monitor/monitor_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

void main() {
  testWidgets('off by default: no preview; M toggles it', (t) async {
    final h = await pumpScreen(t, playingState());
    expect(find.byKey(const Key('monitor')), findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.keyM);
    await t.pump();
    expect(h.commands.performed, [PlayerAction.monitor]);
  });

  testWidgets('on: the latest picture with how long mpv took; none yet; no picture (black)', (t) async {
    final views = StreamController<MonitorView>.broadcast(sync: true);
    final mc = MonitorController(const MonitorView(on: true), views.stream);
    await pumpScreen(t, playingState(), monitor: mc);
    expect(find.byKey(const Key('monitor')), findsOneWidget);
    expect(find.text('waiting for the first picture'), findsOneWidget);
    views.add(MonitorView(on: true, frame: MonitorFrame(at: fixedClock(), noteMsg: const Msg('monitor.no_picture', 'no picture (black)'))));
    await t.pump();
    expect(find.text('no picture (black)'), findsOneWidget);
    final frame = await monitorFrame(t);
    views.add(MonitorView(on: true, frame: frame));
    await t.pump();
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('taken in 58 ms'), findsOneWidget);
  });

  testWidgets('turned itself off: the reason in amber', (t) async {
    const reason = 'mpv dropped 2 frame(s) while the confidence monitor ran: it is off (it would cost frames)';
    final mc = MonitorController(const MonitorView(offMsg: Msg('monitor.drops', reason, {'n': 2})), null);
    await pumpScreen(t, playingState(), monitor: mc);
    expect(find.byKey(const Key('monitor')), findsNothing);
    final w = t.widget<Text>(find.byKey(const Key('monitor-off')));
    expect(w.data, 'Confidence monitor off: $reason');
    expect(w.style!.color, const Color(0xFFE8A33D));
  });
}
