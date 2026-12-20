// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// P11b (the design notes of the player "Version 0.13.0 (P11b)"): the source viewer in the Preview panel and
// the Resolve keys: which viewer has the keys (SOURCE / PROGRAM), J K L and the frames on the source
// viewer, the program's safety rules, in and out points written into the show file with undo, the
// scrubber, the keys back on the program before a timed start, the projector window, the narrow
// panel's tabs.
import 'package:ecoframes_show_player/src/features/source/source_surface.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart' show UserLevel;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

String _text(WidgetTester t, String key) => t.widget<Text>(find.byKey(Key(key))).data!;

Future<void> _key(WidgetTester t, LogicalKeyboardKey k, {LogicalKeyboardKey? mod}) async {
  if (mod != null) await t.sendKeyDownEvent(mod);
  await t.sendKeyEvent(k);
  if (mod != null) await t.sendKeyUpEvent(mod);
  await t.pump();
}

/// The Setup layout at 1920 x 1080 (the Preview at the top of the centre: both viewers side by side).
Future<Harness> _screen(WidgetTester t, PlayerState st,
    {NamedLayout layout = NamedLayout.setup,
    FakeEditor? editor,
    ScheduleView schedule = ScheduleView.empty,
    FakeSurfaceHost? surface,
    UserLevel level = UserLevel.operator}) =>
    pumpScreen(t, st,
        size: const Size(1920, 1080), layout: layout, editor: editor ?? FakeEditor(demoShow), schedule: schedule, surface: surface, level: level);

void main() {
  testWidgets('T opens the selected film in the source viewer and gives it the keys; Q switches; Ctrl+W closes', (t) async {
    final h = await _screen(t, idleState());
    expect(find.byKey(const Key('keys-chip')), findsNothing, reason: 'the indicator shows only with a film in the source viewer');
    expect(find.byKey(const Key('source-empty')), findsOneWidget, reason: 'Setup: the source half waits for a film');
    await _key(t, LogicalKeyboardKey.keyT);
    expect(h.sourceEngine.calls, ['open main main.mkv']);
    expect(_text(t, 'source-title'), 'The River Remembers');
    expect(_text(t, 'keys-chip'), 'KEYS: SOURCE');
    expect(_text(t, 'source-keys'), 'KEYS: SOURCE');
    expect(_text(t, 'program-keys'), 'PROGRAM');
    await _key(t, LogicalKeyboardKey.keyQ);
    expect(_text(t, 'keys-chip'), 'KEYS: PROGRAM');
    expect(_text(t, 'program-keys'), 'KEYS: PROGRAM');
    expect(_text(t, 'source-keys'), 'SOURCE');
    await _key(t, LogicalKeyboardKey.keyQ);
    expect(_text(t, 'keys-chip'), 'KEYS: SOURCE');
    await _key(t, LogicalKeyboardKey.keyW, mod: LogicalKeyboardKey.controlLeft);
    expect(h.sourceEngine.calls.last, 'close');
    expect(find.byKey(const Key('keys-chip')), findsNothing);
    expect(h.source.focus, ViewerFocus.program);
  });

  testWidgets('on the source viewer: Space, J K L (again: faster), the frames, the seconds, Home and End; nothing reaches the projector', (t) async {
    final h = await _screen(t, idleState());
    await _key(t, LogicalKeyboardKey.keyT);
    final e = h.sourceEngine;
    await _key(t, LogicalKeyboardKey.space);
    await _key(t, LogicalKeyboardKey.space);
    await _key(t, LogicalKeyboardKey.keyL);
    await _key(t, LogicalKeyboardKey.keyL);
    await _key(t, LogicalKeyboardKey.keyL);
    await _key(t, LogicalKeyboardKey.keyJ);
    await _key(t, LogicalKeyboardKey.keyJ);
    await _key(t, LogicalKeyboardKey.keyK);
    expect(e.speeds, [1, 0, 1, 2, 4, -1, -2, 0]);
    expect(_text(t, 'source-speed'), 'stopped');
    await _key(t, LogicalKeyboardKey.arrowRight);
    await _key(t, LogicalKeyboardKey.arrowLeft);
    expect(e.steps, [1, -1]);
    e.at(100);
    await _key(t, LogicalKeyboardKey.arrowRight, mod: LogicalKeyboardKey.shiftLeft);
    expect(e.seeks.last, (101.0, false));
    await _key(t, LogicalKeyboardKey.home);
    expect(e.seeks.last, (0.0, false));
    await _key(t, LogicalKeyboardKey.end);
    expect(e.seeks.last.$1, lastFrameAt(5760, FrameRate.fps24));
    expect(h.commands.performed, isEmpty, reason: 'Space and the rest never went to the projector');
    expect(h.commands.programKeys, isEmpty);
  });

  testWidgets('K held with L: one frame on a tap', (t) async {
    final h = await _screen(t, idleState());
    await _key(t, LogicalKeyboardKey.keyT);
    await t.sendKeyDownEvent(LogicalKeyboardKey.keyK);
    await t.sendKeyEvent(LogicalKeyboardKey.keyL);
    await t.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await t.sendKeyUpEvent(LogicalKeyboardKey.keyK);
    await t.pump();
    expect(h.sourceEngine.steps, [1, -1]);
    expect(h.sourceEngine.speeds, [0], reason: 'K itself stops; K+L and K+J are frames, not speeds');
  });

  testWidgets('I and O write the item\'s in and out points (frame-accurate) into the show file; Alt+X clears; Ctrl+Z undoes', (t) async {
    final ed = FakeEditor(demoShow);
    final h = await _screen(t, idleState(), editor: ed);
    await _key(t, LogicalKeyboardKey.keyT);
    final e = h.sourceEngine;
    e.at(12.51); // frame 300 at 24 fps
    await _key(t, LogicalKeyboardKey.keyI);
    e.at(80.0); // frame 1920
    await _key(t, LogicalKeyboardKey.keyO);
    await t.pump();
    final edits = [for (final a in ed.applied) (a as EditItem).changes];
    expect(edits, [
      {'in_s': 12.5},
      {'out_s': 80.042},
    ], reason: 'in: where the frame on screen starts; out: after it (the frame on screen is the last one shown)');
    expect((ed.applied.first as EditItem).id, 'main');
    expect(_text(t, 'source-in'), '00:00:12:12');
    expect(_text(t, 'source-out'), '00:01:20:01');
    expect(find.byKey(const Key('inout-main')), findsOneWidget, reason: 'the playlist marks a trimmed film');
    await _key(t, LogicalKeyboardKey.keyX, mod: LogicalKeyboardKey.altLeft);
    expect((ed.applied.last as EditItem).changes, {'in_s': deleteKey, 'out_s': deleteKey});
    expect(find.byKey(const Key('source-no-marks')), findsOneWidget);
    await _key(t, LogicalKeyboardKey.keyZ, mod: LogicalKeyboardKey.controlLeft);
    expect((ed.applied.last as EditItem).changes, {'in_s': 12.5, 'out_s': 80.042});
    expect(ed.show.items[1].inS, 12.5);
    await _key(t, LogicalKeyboardKey.keyZ, mod: LogicalKeyboardKey.controlLeft);
    expect(ed.show.items[1].outS, isNull, reason: 'the undo before: O undone');
    // An in point after the out point is refused, with the reason in the viewer.
    e.at(4000);
    await _key(t, LogicalKeyboardKey.keyO);
    e.at(4100);
    final n = ed.applied.length;
    await _key(t, LogicalKeyboardKey.keyI);
    expect(ed.applied.length, n);
    expect(_text(t, 'source-message'), 'The in point must come before the out point.');
  });

  testWidgets('Shift+I and Shift+O go to the points; Up and Down step through the marks', (t) async {
    final ed = FakeEditor(demoShow);
    final h = await _screen(t, idleState(), editor: ed);
    await _key(t, LogicalKeyboardKey.keyT);
    final e = h.sourceEngine;
    await _key(t, LogicalKeyboardKey.keyI, mod: LogicalKeyboardKey.shiftLeft);
    expect(_text(t, 'source-message'), 'This film has no in point: it starts at its beginning.');
    e.setMarks(10, 20);
    await t.pump();
    await _key(t, LogicalKeyboardKey.keyO, mod: LogicalKeyboardKey.shiftLeft);
    expect(e.seeks.last.$1, 19.959, reason: 'the out point\'s own last frame');
    await _key(t, LogicalKeyboardKey.keyI, mod: LogicalKeyboardKey.shiftLeft);
    expect(e.seeks.last.$1, 10);
    await _key(t, LogicalKeyboardKey.arrowDown);
    expect(e.seeks.last.$1, 19.959);
    await _key(t, LogicalKeyboardKey.arrowUp);
    await _key(t, LogicalKeyboardKey.arrowUp);
    expect(e.seeks.last.$1, 0);
    expect(h.commands.selected, isEmpty, reason: 'Up and Down are marks on the source viewer, not the playlist');
  });

  group('the program (what the audience sees)', () {
    testWidgets('Show layout: the frame and seek keys are refused, even on a stopped film; J never; clearing works', (t) async {
      final h = await _screen(t, playingState(paused: true), layout: NamedLayout.show);
      await _key(t, LogicalKeyboardKey.arrowLeft);
      expect(h.commands.programKeys, isEmpty);
      expect(_text(t, 'message'), startsWith('On the projector the frame and seek keys work in the Rehearsal and Setup layouts'));
      await _key(t, LogicalKeyboardKey.home);
      await _key(t, LogicalKeyboardKey.keyI, mod: LogicalKeyboardKey.shiftLeft);
      expect(h.commands.programKeys, isEmpty);
      await _key(t, LogicalKeyboardKey.keyJ);
      expect(_text(t, 'message'), startsWith('The projector never plays backwards'));
      await _key(t, LogicalKeyboardKey.keyI, mod: LogicalKeyboardKey.altLeft);
      await _key(t, LogicalKeyboardKey.keyO, mod: LogicalKeyboardKey.altLeft);
      expect(h.commands.performed, [PlayerAction.clearIn, PlayerAction.clearOut]);
      await _key(t, LogicalKeyboardKey.keyX, mod: LogicalKeyboardKey.altLeft);
      expect(h.commands.programKeys.single.$1, ViewerAction.clearBoth);
    });

    testWidgets('Rehearsal layout: a stopped film steps and seeks; a playing one is refused; K asks before it pauses (0.49.0, item 29)', (t) async {
      final h = await _screen(t, playingState(paused: true), layout: NamedLayout.rehearsal);
      await _key(t, LogicalKeyboardKey.arrowRight);
      await _key(t, LogicalKeyboardKey.arrowLeft, mod: LogicalKeyboardKey.shiftLeft);
      await _key(t, LogicalKeyboardKey.end);
      expect([for (final k in h.commands.programKeys) k.$1], [ViewerAction.frameForward, ViewerAction.secondBack, ViewerAction.toEnd]);
      expect(h.commands.programKeys.first.$2.rehearsalLayout, isTrue);
      await h.push(t, playingState());
      await _key(t, LogicalKeyboardKey.arrowRight);
      expect(h.commands.programKeys, hasLength(3), reason: 'a playing film never moves');
      expect(_text(t, 'message'), startsWith('The film is playing to the audience'));
      await _key(t, LogicalKeyboardKey.keyK);
      await t.pumpAndSettle();
      expect(find.text('Pause the film?'), findsOneWidget, reason: 'K is Pause on the projector: it asks, as Space');
      await _key(t, LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(h.commands.performed, [PlayerAction.playPause]);
      // L on a stopped film: Play (no question); never faster.
      await h.push(t, playingState(paused: true));
      await _key(t, LogicalKeyboardKey.keyL);
      expect(h.commands.performed, [PlayerAction.playPause, PlayerAction.playPause]);
    });

    testWidgets('the program\'s scrubber in Rehearsal: a click seeks (under the rule); the Show layout has none', (t) async {
      final h = await _screen(t, playingState(paused: true), layout: NamedLayout.rehearsal);
      final bar = find.byKey(const Key('timeline'));
      final r = t.getRect(bar);
      await t.tapAt(Offset(r.left + r.width / 2, r.center.dy));
      await t.pump();
      expect(h.commands.programSeeks.single, closeTo(2880, 1), reason: 'half of the 5760 s film');
      await h.push(t, playingState());
      await t.tapAt(Offset(r.left + r.width / 4, r.center.dy));
      await t.pump();
      expect(h.commands.programSeeks, hasLength(1), reason: 'playing: refused');
    });

    testWidgets('the Show layout has the plain timeline (no scrubber)', (t) async {
      await _screen(t, playingState(paused: true), layout: NamedLayout.show);
      expect(t.getRect(find.byKey(const Key('timeline'))).height, 26);
    });

    testWidgets('Enter cues to the projector on PROGRAM; on SOURCE it opens the selected film there', (t) async {
      final h = await _screen(t, idleState());
      await _key(t, LogicalKeyboardKey.enter);
      expect(h.commands.performed, [PlayerAction.cueSelected]);
      await _key(t, LogicalKeyboardKey.keyT);
      await _key(t, LogicalKeyboardKey.enter);
      expect(h.commands.performed, [PlayerAction.cueSelected], reason: 'not again on the source viewer');
      expect(h.sourceEngine.calls.where((c) => c.startsWith('open')), hasLength(2));
    });
  });

  testWidgets('a double click on a playlist row opens it in the source viewer (never the projector); its menu\'s Open in the viewer too', (t) async {
    final h = await _screen(t, idleState());
    await t.tap(find.text('Short 1: Salt'));
    await t.pump(kDoubleTapMinTime);
    await t.tap(find.text('Short 1: Salt'));
    await t.pumpAndSettle();
    expect(h.sourceEngine.calls, ['open s1 s1.mkv']);
    expect(h.commands.cued, isEmpty);
    expect(h.commands.selected, [2], reason: 'the double click selects the row too');
    // 0.28.0 (P11t): the row's Source button became its right-click menu's Open in the viewer.
    expect(find.byKey(const Key('source-open-main')), findsNothing);
    await t.tap(find.text('The River Remembers').first, buttons: kSecondaryButton);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('item-menu-openViewer')));
    await t.pump(const Duration(milliseconds: 500));
    expect(h.sourceEngine.calls, ['open s1 s1.mkv', 'open main main.mkv']);
  });

  testWidgets('the source scrubber: a click seeks the exact frame, a drag seeks keyframes then exact, the wheel steps frames, a bracket dragged writes the point', (t) async {
    final ed = FakeEditor(demoShow);
    final h = await _screen(t, idleState(), editor: ed);
    await _key(t, LogicalKeyboardKey.keyT);
    final e = h.sourceEngine;
    final bar = find.byKey(const Key('source-scrubber'));
    final r = t.getRect(bar);
    await t.tapAt(Offset(r.left + r.width / 4, r.bottom - 8));
    await t.pump();
    expect(e.seeks.last.$2, isFalse);
    expect(e.seeks.last.$1, closeTo(1440, 6));
    final g = await t.startGesture(Offset(r.left + r.width / 2, r.bottom - 8));
    await g.moveBy(const Offset(40, 0));
    await g.moveBy(const Offset(40, 0));
    await g.up();
    await t.pump();
    expect(e.seeks.where((s) => s.$2), isNotEmpty, reason: 'keyframes while dragging');
    expect(e.seeks.last.$2, isFalse, reason: 'the exact frame when let go');
    final steps = e.steps.length;
    final ptr = TestPointer(99, PointerDeviceKind.mouse);
    t.binding.handlePointerEvent(ptr.hover(r.center));
    t.binding.handlePointerEvent(ptr.scroll(const Offset(0, 40)));
    await t.pump();
    expect(e.steps.sublist(steps), [1]);
    t.binding.handlePointerEvent(ptr.removePointer());
    // A bracket: set an in point, then drag it.
    e.setMarks(1000, null);
    await t.pump();
    final inX = r.left + r.width * 1000 / 5760;
    final d = await t.startGesture(Offset(inX, r.bottom - 8));
    await d.moveBy(const Offset(60, 0));
    await d.up();
    await t.pump();
    final last = ed.applied.last as EditItem;
    expect(last.id, 'main');
    expect((last.changes['in_s']! as double), greaterThan(1000));
  });

  testWidgets('a timed start within a minute: the keys go back to the projector (Space must be GO) and stay there', (t) async {
    final planned = DateTime.utc(2026, 10, 1, 18, 48);
    final armed = ScheduleView(starts: [
      TimedStart(index: 0, id: 'opening', title: 'Opening', planned: planned, mode: StartMode.go, status: StartStatus.armed,
          remaining: const Duration(seconds: 30)),
    ]);
    final h = await _screen(t, idleState());
    await _key(t, LogicalKeyboardKey.keyT);
    expect(h.source.focus, ViewerFocus.source);
    h.scheduleViews.add(armed);
    await t.pump();
    expect(h.source.focus, ViewerFocus.program);
    expect(_text(t, 'keys-chip'), 'KEYS: PROGRAM');
    await _key(t, LogicalKeyboardKey.keyQ);
    expect(h.source.focus, ViewerFocus.program);
    expect(_text(t, 'message'), startsWith('A timed start comes within a minute'));
    await _key(t, LogicalKeyboardKey.space);
    expect(h.commands.performed, [PlayerAction.playPause], reason: 'Space is the program\'s (GO)');
  });

  testWidgets('a film starting on the projector turns the source\'s laptop sound off', (t) async {
    final h = await _screen(t, idleState());
    await _key(t, LogicalKeyboardKey.keyT);
    await _key(t, LogicalKeyboardKey.keyM, mod: LogicalKeyboardKey.shiftLeft);
    expect(h.sourceEngine.state.soundOn, isTrue);
    expect(h.commands.performed, isEmpty, reason: 'Shift+M is not the confidence monitor (M)');
    await h.push(t, playingState());
    await t.pump();
    expect(h.sourceEngine.state.soundOn, isFalse);
    expect(h.sourceEngine.state.light, isTrue, reason: 'light decoding while a film plays');
    expect(_text(t, 'source-message'), startsWith('A film started on the projector'));
    await _key(t, LogicalKeyboardKey.keyM);
    expect(h.commands.performed, [PlayerAction.monitor], reason: 'M stays the program\'s confidence monitor');
  });

  testWidgets('Shift+F11: the projector window; asks first when the audience would see the desktop', (t) async {
    final h = await _screen(t, idleState());
    await _key(t, LogicalKeyboardKey.f11, mod: LogicalKeyboardKey.shiftLeft);
    expect(h.commands.projectorWindow, [false], reason: 'no film: at once');
    await h.push(t, playingState());
    await _key(t, LogicalKeyboardKey.f11, mod: LogicalKeyboardKey.shiftLeft);
    await t.pumpAndSettle();
    expect(find.text('Make the projector window a window?'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(h.commands.projectorWindow, [false]);
  });

  testWidgets('one screen: the projector window\'s note at the top with Shift+F11', (t) async {
    final pl = placeProjector(const ProjectorConfig(screen: 1), [
      const DisplayInfo(index: 0, device: r'\\.\DISPLAY1', left: 0, top: 0, right: 1920, bottom: 1080, primary: true),
    ]);
    final st = idleState();
    final one = PlayerState(
        engine: st.engine,
        show: st.show,
        showPath: st.showPath,
        output: st.output,
        selected: st.selected,
        lead: st.lead,
        projectorFullScreen: false,
        projectorOneScreen: true,
        projectorNote: pl.note);
    // (0.47.0, P13: the Technician's line; the Operator's safety bar says it in plain words)
    await _screen(t, one, level: UserLevel.technician);
    expect(find.byKey(const Key('attention-projector-window')), findsOneWidget);
    expect(find.textContaining('projector: a window (Shift+F11: full screen)'), findsOneWidget);
  });

  testWidgets('the Preview panel: side by side when wide, tabs when narrow; the Show layout keeps the program alone', (t) async {
    final h = await _screen(t, idleState(), layout: NamedLayout.show);
    expect(find.byKey(const Key('viewer-tab-source')), findsNothing, reason: 'Show: the confidence monitor alone, as before');
    expect(find.byKey(const Key('source-empty')), findsNothing, reason: 'Show: no source half until one is opened');
    await _key(t, LogicalKeyboardKey.keyT);
    // The Show layout's Preview is narrow (the left column): tabs, the source's shown.
    expect(find.byKey(const Key('viewer-tab-source')), findsOneWidget);
    expect(find.byKey(const Key('source-panel')), findsOneWidget);
    expect(find.byKey(const Key('program-viewer')), findsNothing);
    await t.tap(find.byKey(const Key('viewer-tab-program')));
    await t.pump();
    expect(find.byKey(const Key('program-viewer')), findsOneWidget);
    expect(h.source.focus, ViewerFocus.program, reason: 'the tab clicked has the keys');
    await _key(t, LogicalKeyboardKey.keyQ);
    expect(find.byKey(const Key('source-panel')), findsOneWidget, reason: 'Q shows the tab of the viewer with the keys');
  });

  testWidgets('the native picture goes where the panel is, and hides behind a dialog', (t) async {
    final surface = FakeSurfaceHost();
    await _screen(t, idleState(), surface: surface);
    await _key(t, LogicalKeyboardKey.keyT);
    await t.pump();
    expect(surface.last.visible, isTrue);
    final r = t.getRect(find.byKey(const Key('source-picture')));
    expect(surface.last, SurfacePlace(x: r.left.round(), y: r.top.round(), w: r.width.floor(), h: r.height.floor(), visible: true));
    expect(r.height, greaterThan(180), reason: 'the picture keeps most of the panel at 1920 x 1080');
    await _key(t, LogicalKeyboardKey.f1);
    await t.pumpAndSettle();
    expect(surface.last.visible, isFalse, reason: 'Flutter cannot draw over it: hidden while the F1 sheet is open');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(surface.last.visible, isTrue);
  });

  testWidgets('Ctrl+K opens the kit web page (K is stop now)', (t) async {
    final h = await _screen(t, idleState());
    await _key(t, LogicalKeyboardKey.keyK);
    expect(h.commands.performed, isEmpty);
    await _key(t, LogicalKeyboardKey.keyK, mod: LogicalKeyboardKey.controlLeft);
    expect(h.commands.performed, [PlayerAction.openKit]);
  });
}
