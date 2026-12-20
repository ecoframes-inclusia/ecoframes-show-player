// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Golden screenshots of the four built-in layouts of 0.15.0 (P11d, the design notes of the player "Version
/// 0.15.0 (P11d)"), each at the festival laptop's 1920 x 1080 and at 1440 x 900, in English and
/// Greek, during a film that started (the transport in the bottom bar with Intermission now), on the
/// busy kit: `layout_<layout>_<width>.png` and `el_layout_<layout>_<width>.png` (also in
/// app-player/docs/shots for us). Show: the film with subtitles; Rehearsal: the confidence
/// monitor on and the show log; Setup: the in and out points, the checks; Auracast & Wi-Fi: the
/// kit's panels with the kit log; 0.16.0: Setup with the Edit panel under the Preview. `flutter test --update-goldens test/layouts_golden_test.dart`
/// renews them.
@Tags(['golden'])
library;

import 'dart:async';
import 'dart:io';

import 'package:ecoframes_show_player/src/features/checks/checks_controller.dart';
import 'package:ecoframes_show_player/src/features/monitor/monitor_controller.dart';
import 'package:ecoframes_show_player/src/features/playlist/thumb_controller.dart';
import 'package:ecoframes_show_player/src/features/showlog/log_controller.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'kit_fixtures.dart';
import 'kit_panels_test.dart' show RecKit, RecReads;
import 'kit_profiles_test.dart' show logLines;
import 'support.dart';

/// The layout's name in a golden's file name.
String _name(NamedLayout l) => l == NamedLayout.auracast ? 'auracast' : l.json;

void main() {
  Future<ThumbController> posters() async {
    final c = ThumbController();
    final bytes = File('test/assets/monitor_frame.jpg').readAsBytesSync();
    for (final it in demoShow.items.take(3)) {
      c.put(demoShow.resolve(it.film), bytes);
    }
    return c;
  }

  Future<void> decodePosters(WidgetTester t, ThumbController c) async {
    await t.runAsync(() async {
      final ctx = t.element(find.byType(Scaffold).first);
      for (final it in demoShow.items.take(3)) {
        final b = c.of(demoShow.resolve(it.film));
        if (b != null) await precacheImage(ResizeImage(MemoryImage(b), width: 128), ctx);
      }
    });
    await t.pump();
  }

  LogController dayLog() => LogController(initial: [
        {'local': '20:40:12', 'type': 'app_start', 'version': '0.15.0'},
        {'local': '20:40:13', 'type': 'show_open', 'title': 'EcoFrames 2026, day 1, main hall'},
        {'local': '20:41:02', 'type': 'checks'},
        {'local': '21:00:00', 'type': 'started', 'title': 'Opening'},
        {'local': '21:06:41', 'type': 'ended', 'title': 'Opening'},
        {'local': '21:10:00', 'type': 'started', 'title': 'The River Remembers'},
      ]);

  for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
    for (final size in const [Size(1920, 1080), Size(1440, 900)]) {
      for (final l in [NamedLayout.show, NamedLayout.rehearsal, NamedLayout.setup, NamedLayout.auracast]) {
        final file = '${prefix}layout_${_name(l)}_${size.width.toInt()}';
        testWidgets(file, (t) async {
          final th = await posters();
          final views = StreamController<MonitorView>.broadcast(sync: true);
          addTearDown(views.close);
          final monitor = l == NamedLayout.rehearsal ? MonitorController(const MonitorView(on: true), views.stream) : null;
          final reads = RecReads(lines: logLines);
          final st = subtitledState(started: true);
          await pumpScreen(t, st,
              layout: l,
              // 0.16.0 (P11e): Setup's Edit panel shows the selected film's settings.
              editor: l == NamedLayout.setup ? FakeEditor(st.show) : null,
              size: size,
              language: lang,
              thumbs: th,
              log: dayLog(),
              monitor: monitor,
              kit: viewOf(busyStatusJson(), busyInfoJson()),
              kitCommands: RecKit(),
              kitReads: reads,
              checks: ChecksController(results: sampleChecks, ranAt: DateTime.utc(2026, 10, 1, 17, 40, 12)));
          if (monitor != null) views.add(MonitorView(on: true, frame: await monitorFrame(t)));
          await decodePosters(t, th);
          await t.pumpAndSettle();
          await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$file.png'));
        });
      }
    }
  }
}
