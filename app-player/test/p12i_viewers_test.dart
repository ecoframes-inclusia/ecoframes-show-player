// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// 0.42.0 (P12i, a request of 2026-10-09): SOURCE and PROGRAM aligned. Side by side, the two pictures
// have the same size and height, the title, the timecode (under the picture, PROGRAM's too) and the remaining
// time are on the same lines, the transport buttons (J, Play, K, L, the frame steps) in the same row and order;
// in both looks (Cinema, High contrast), both languages and the festival laptop's wide and a narrower window.
// PROGRAM alone or in a tab: the timecode under its picture.
import 'dart:async';

import 'package:ecoframes_show_player/src/features/monitor/monitor_controller.dart';
import 'package:ecoframes_show_player/src/features/source/viewer_rows.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'kit_fixtures.dart';
import 'kit_panels_test.dart' show RecKit, RecReads;
import 'support.dart';

/// The Setup layout with Short 1 in the source viewer (its in and out set) while the main film plays, the
/// confidence monitor on with a picture.
Future<Harness> dualScreen(WidgetTester t, {required String skin, required LanguageChoice lang, required Size size}) async {
  final views = StreamController<MonitorView>.broadcast(sync: true);
  addTearDown(views.close);
  final monitor = MonitorController(const MonitorView(on: true), views.stream);
  final h = await pumpScreen(t, playingState(),
      kit: viewOf(busyStatusJson(), busyInfoJson()),
      kitCommands: RecKit(),
      kitReads: RecReads(),
      monitor: monitor,
      workspace: testWorkspace(skin: skin, layout: NamedLayout.setup, language: lang),
      editor: FakeEditor(demoShow),
      surface: FakeSurfaceHost(),
      size: size);
  views.add(MonitorView(on: true, frame: await monitorFrame(t)));
  h.playback.commands.select(2);
  await h.source.openItem(2);
  await t.pump();
  h.sourceEngine.at(12.5);
  await t.sendKeyEvent(LogicalKeyboardKey.keyI);
  await t.pump();
  h.sourceEngine.at(1410);
  await t.sendKeyEvent(LogicalKeyboardKey.keyO);
  await t.pump();
  h.sourceEngine.at(705.25);
  await t.pumpAndSettle();
  return h;
}

Rect _r(WidgetTester t, String key) => t.getRect(find.byKey(Key(key)));

void main() {
  for (final skin in ['cinema', 'high_contrast']) {
    for (final (lang, prefix) in [(LanguageChoice.en, 'en'), (LanguageChoice.el, 'el')]) {
      for (final size in const [Size(1920, 1080), Size(1440, 900)]) {
        testWidgets('$skin $prefix ${size.width.toInt()}: SOURCE and PROGRAM on the same lines', (t) async {
          await dualScreen(t, skin: skin, lang: lang, size: size);
          final sp = _r(t, 'source-picture'), pp = _r(t, 'program-picture');
          expect(pp.top, sp.top, reason: 'the pictures start on the same line');
          expect(pp.height, sp.height, reason: 'the same height');
          expect(pp.width, closeTo(sp.width, 1), reason: 'the same size');
          // 0.42.2 (P12k): a short Preview no longer keeps 140 px and scrolls its buttons away: the picture takes what the
          // rows leave, at least 56 px, and every button is in sight (test/p12k_viewers_fit_test.dart)
          expect(sp.height, greaterThanOrEqualTo(viewerMinPicture));
          expect(_r(t, 'source-split').bottom, lessThanOrEqualTo(t.getRect(find.byType(DualViewer)).bottom), reason: 'SPLIT HERE in sight');
          // The texts.
          expect(_r(t, 'program-title').top, _r(t, 'source-title').top);
          expect(_r(t, 'program-timecode').top, _r(t, 'source-timecode').top, reason: 'the timecodes on one line');
          expect(_r(t, 'program-timecode').top, greaterThan(pp.bottom), reason: 'PROGRAM\'s timecode under its picture');
          expect(_r(t, 'program-timecode').left - pp.left, _r(t, 'source-timecode').left - sp.left, reason: 'in SOURCE\'s place');
          expect(_r(t, 'program-remaining').top, _r(t, 'source-remaining').top);
          final a = t.widget<Text>(find.byKey(const Key('source-timecode'))).style!;
          final b = t.widget<Text>(find.byKey(const Key('program-timecode'))).style!;
          expect((b.fontSize, b.color, b.fontWeight), (a.fontSize, a.color, a.fontWeight), reason: 'the same style');
          // The transport: the same buttons in the same row and order.
          for (final (src, prg) in [
            ('source-reverse', 'program-reverse'),
            ('source-playStop', 'program-playPause'),
            ('source-stop', 'program-stop'),
            ('source-forward', 'program-forward'),
            ('source-frameBack', 'program-frameBack'),
            ('source-frameForward', 'program-frameForward'),
          ]) {
            expect(_r(t, prg).top, _r(t, src).top, reason: '$prg on $src\'s row');
            expect(_r(t, prg).size, _r(t, src).size, reason: '$prg as $src');
            expect(_r(t, prg).left - pp.left, closeTo(_r(t, src).left - sp.left, 0.5), reason: '$prg in $src\'s place');
          }
          expect(t.takeException(), isNull);
        });
      }
    }
  }

  testWidgets('PROGRAM alone (Rehearsal): the bar, then the timecode\'s line, then the buttons, under the picture', (t) async {
    final views = StreamController<MonitorView>.broadcast(sync: true);
    addTearDown(views.close);
    await pumpScreen(t, playingState(paused: true),
        monitor: MonitorController(const MonitorView(on: true), views.stream), layout: NamedLayout.rehearsal, size: const Size(1440, 900));
    views.add(MonitorView(on: true, frame: await monitorFrame(t)));
    await t.pumpAndSettle();
    final pic = _r(t, 'program-picture');
    final tc = _r(t, 'program-timecode');
    expect(_r(t, 'program-scrubber').top, greaterThanOrEqualTo(pic.bottom));
    expect(tc.top, greaterThanOrEqualTo(_r(t, 'program-scrubber').bottom));
    expect(_r(t, 'program-reverse').top, greaterThan(tc.bottom), reason: 'the buttons under the timecode\'s line');
    expect(t.widget<Text>(find.byKey(const Key('program-remaining'))).data, 'remaining 0:23:15');
  });

  testWidgets('PROGRAM in the narrow Preview\'s tab: the timecode under the picture; the source note never moves PROGRAM', (t) async {
    final h = await pumpScreen(t, playingState(), layout: NamedLayout.show, size: const Size(1920, 1080), editor: FakeEditor(demoShow));
    await h.source.openItem(3);
    await t.pump();
    await t.tap(find.byKey(const Key('viewer-tab-program')));
    await t.pumpAndSettle();
    expect(_r(t, 'program-timecode').top, greaterThan(_r(t, 'program-picture').bottom));
    expect(t.takeException(), isNull);
  });

  testWidgets('a 1366 x 768 screen\'s short Preview: both viewers\' rows and buttons in sight, without a film in SOURCE too', (t) async {
    await pumpScreen(t, playingState(), workspace: testWorkspace(layout: NamedLayout.setup), size: const Size(1366, 768));
    await t.pumpAndSettle();
    final dual = t.getRect(find.byType(DualViewer));
    for (final key in ['source-timecode', 'program-timecode', 'source-frameForward', 'program-frameForward']) {
      expect(_r(t, key).bottom, lessThanOrEqualTo(dual.bottom), reason: '$key in the panel, no scrolling');
    }
    expect(_r(t, 'source-timecode').top, _r(t, 'program-timecode').top);
    expect(_r(t, 'source-reverse').top, _r(t, 'program-reverse').top);
    expect(_r(t, 'program-picture').height, greaterThanOrEqualTo(viewerMinPicture));
    expect(t.takeException(), isNull);
  });

  testWidgets('SOURCE\'s Play button is Space\'s Play / Stop on the source viewer, never the projector', (t) async {
    final h = await dualScreen(t, skin: 'cinema', lang: LanguageChoice.en, size: const Size(1920, 1080));
    await t.tap(find.byKey(const Key('source-playStop')));
    await t.pump();
    expect(h.sourceEngine.speeds.last, 1);
    expect(h.commands.performed, isEmpty);
  });
}
