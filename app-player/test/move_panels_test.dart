// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Moving panels (P11a, 0.12.0; the design notes of the player "Moving panels"): a panel dragged by its header
/// to another column or place with a drop line, or chosen by its key and moved with
/// Ctrl+Shift+arrows, said in words in English and Greek; kept by the layout in use in
/// workspace.json with Reset (the layout) as built; never while a film is loaded or a start is armed.
library;

import 'dart:convert';

import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

/// What screen readers were told (SemanticsService announcements).
List<String> _listen(WidgetTester t) {
  final said = <String>[];
  t.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<dynamic>(SystemChannels.accessibility, (m) async {
    if (m is Map && m['type'] == 'announce') said.add('${(m['data'] as Map)['message']}');
    return null;
  });
  addTearDown(() => t.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<dynamic>(SystemChannels.accessibility, null));
  return said;
}

Future<void> _keys(WidgetTester t, List<LogicalKeyboardKey> mods, LogicalKeyboardKey key) async {
  for (final m in mods) {
    await t.sendKeyDownEvent(m);
  }
  await t.sendKeyEvent(key);
  for (final m in mods.reversed) {
    await t.sendKeyUpEvent(m);
  }
  await t.pumpAndSettle();
}

const _ctrlShift = [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.shiftLeft];
Future<void> _unlock(WidgetTester t) => _keys(t, _ctrlShift, LogicalKeyboardKey.keyL);

/// A point on [id]'s header title (left of its status chip).
Offset _grip(WidgetTester t, PanelId id) => t.getTopLeft(find.byKey(Key('panel-header-${id.json}'))) + const Offset(24, 14);

void main() {
  group('the model', () {
    test('a move to another column keeps the size, the collapsed state and the visibility; hidden panels keep their places', () {
      final l = Layouts.show.withCollapsed(PanelId.kit, true);
      final m = l.withMoved(PanelId.kit, 0, 1);
      expect([for (final s in m.visibleIn(0)) s.id], [PanelId.playlist, PanelId.kit, PanelId.preview, PanelId.cues]);
      expect(m.slot(PanelId.kit).weight, 600);
      expect(m.slot(PanelId.kit).collapsed, isTrue);
      expect(m.columns[2].any((s) => s.id == PanelId.kit), isFalse);
      // Every panel exactly once.
      expect([for (final c in m.columns) ...c].length, PanelId.values.length);
      // Past the last: after the last visible panel, before the hidden ones.
      final end = Layouts.show.withMoved(PanelId.subtitles, 0, 99);
      expect(end.columns[0].indexWhere((s) => s.id == PanelId.subtitles), 3);
      expect(end.placeOf(PanelId.subtitles), (0, 3, 4));
      // Its own place: the same layout.
      expect(identical(Layouts.show.withMoved(PanelId.kit, 2, 0), Layouts.show), isTrue);
    });

    test('the keys\' steps: up and down past the visible neighbour, left and right at the same place; none past an edge', () {
      final l = Layouts.show;
      expect(l.placeOf(PanelId.nowPlaying), (1, 1, 3));
      expect(l.stepTarget(PanelId.nowPlaying, MoveDirection.up), (1, 0));
      expect(l.stepTarget(PanelId.nowPlaying, MoveDirection.down), (1, 2));
      expect(l.stepTarget(PanelId.nowPlaying, MoveDirection.left), (0, 1));
      expect(l.stepTarget(PanelId.nowPlaying, MoveDirection.right), (2, 1));
      expect(l.stepTarget(PanelId.kit, MoveDirection.right), isNull);
      expect(l.stepTarget(PanelId.kit, MoveDirection.up), isNull);
      expect(l.stepTarget(PanelId.subtitles, MoveDirection.down), isNull);
      expect(l.stepTarget(PanelId.playlist, MoveDirection.left), isNull);
      expect(l.stepTarget(PanelId.logs, MoveDirection.up), isNull, reason: 'hidden');
      final (c, p) = l.stepTarget(PanelId.nowPlaying, MoveDirection.down)!;
      expect([for (final s in l.withMoved(PanelId.nowPlaying, c, p).visibleIn(1)) s.id],
          [PanelId.timecode, PanelId.subtitles, PanelId.nowPlaying]);
      final (c2, p2) = l.stepTarget(PanelId.nowPlaying, MoveDirection.up)!;
      expect([for (final s in l.withMoved(PanelId.nowPlaying, c2, p2).visibleIn(1)) s.id].first, PanelId.nowPlaying);
    });

    test('kept by the layout in use like its sizes, saved and read back; Reset (the layout) as built; My layout is its own', () {
      final s = WorkspaceState.initial().apply(const UseLayout(NamedLayout.show)).apply(const MovePanel(PanelId.kit, 0, 1));
      expect(s.panelsMoved, isTrue);
      expect(s.layouts[NamedLayout.setup], Layouts.setup, reason: 'the other layouts keep theirs');
      final back = WorkspaceState.fromJson(jsonDecode(jsonEncode(s.toJson())));
      expect(back.layout, s.layout);
      expect(back.panelsMoved, isTrue);
      expect(back.layout.placeOf(PanelId.kit), (0, 1, 4));
      // Reset (the layout) as built: places, sizes and states.
      final reset = back.apply(const ResetThisLayout());
      expect(reset.layout, Layouts.show);
      expect(reset.panelsMoved, isFalse);
      // Reset layout (Setup) still takes Setup back only.
      expect(s.apply(const ResetLayout()).layouts[NamedLayout.show], s.layout);
      // My layout: a move is the operator's own; never "moved", never reset as built.
      final mine = s.apply(const SaveAsMine()).apply(const MovePanel(PanelId.subtitles, 1, 0));
      expect(mine.active, NamedLayout.mine);
      expect(mine.panelsMoved, isFalse);
      expect(mine.apply(const ResetThisLayout()).layout, mine.layout);
    });

    test('a show file\'s layout and Alt+1 .. 5 choose the moved layout as the operator left it', () {
      final ws = testWorkspace(layout: NamedLayout.setup);
      ws.apply(const UseLayout(NamedLayout.show));
      ws.apply(const MovePanel(PanelId.kit, 0, 1));
      ws.apply(const UseLayout(NamedLayout.setup));
      ws.showOpened(r'D:\shows\day1.show.json', 'show');
      expect(ws.state.active, NamedLayout.show);
      expect(ws.layout.placeOf(PanelId.kit), (0, 1, 4));
    });
  });

  group('locked by default', () {
    testWidgets('no grips; dragging a header moves nothing', (t) async {
      final h = await pumpScreen(t, idleState(), size: const Size(1920, 1080));
      expect(h.workspace.arranging, isFalse);
      expect(find.byKey(const Key('panel-grip-kit')), findsNothing);
      expect(find.byKey(const Key('arrange-strip')), findsNothing);
      await t.dragFrom(_grip(t, PanelId.kit), const Offset(-1400, -200));
      await t.pumpAndSettle();
      expect(h.workspace.layout, Layouts.show);
    });

    testWidgets('Ctrl+Shift+arrows while locked say how to unlock', (t) async {
      final said = _listen(t);
      final h = await pumpScreen(t, idleState());
      await _keys(t, _ctrlShift, LogicalKeyboardKey.arrowLeft);
      expect(h.workspace.layout, Layouts.show);
      expect(h.playback.message, contains('Ctrl+Shift+L'));
      expect(said.last, contains('Ctrl+Shift+L'));
    });
  });

  group('drag and drop', () {
    testWidgets('Ctrl+Shift+L unlocks: the strip, the grips, the first panel chosen; said to the screen reader', (t) async {
      final said = _listen(t);
      final h = await pumpScreen(t, idleState(), size: const Size(1920, 1080));
      await _unlock(t);
      expect(h.workspace.arranging, isTrue);
      expect(find.byKey(const Key('arrange-strip')), findsOneWidget);
      expect(find.byKey(const Key('panel-grip-kit')), findsOneWidget);
      expect(find.byKey(const Key('panel-maximise-kit')), findsNothing, reason: 'no maximise while moving');
      expect(h.workspace.chosen, PanelId.playlist);
      expect(said.last, 'Panels unlocked for moving. Chosen: Playlist: left column, place 1 of 3. Ctrl+Shift+arrows move it.');
      await _unlock(t);
      expect(h.workspace.arranging, isFalse);
      expect(said.last, 'Panels locked.');
      expect(find.byKey(const Key('arrange-strip')), findsNothing);
    });

    testWidgets('the Kit dragged to the left column under the playlist: a line where it lands, then it is there', (t) async {
      final said = _listen(t);
      final h = await pumpScreen(t, idleState(), size: const Size(1920, 1080));
      await _unlock(t);
      final playlist = t.getRect(find.byKey(const Key('panel-playlist')));
      final g = await t.startGesture(_grip(t, PanelId.kit));
      await g.moveBy(const Offset(-30, 0));
      await t.pump();
      await g.moveTo(Offset(playlist.center.dx, playlist.bottom + 3));
      await t.pump();
      expect(find.byKey(const Key('drop-indicator')), findsOneWidget);
      expect(find.byKey(const Key('panel-drag-feedback')), findsOneWidget);
      final line = t.getRect(find.byKey(const Key('drop-indicator')));
      expect((line.center.dy - playlist.bottom).abs(), lessThan(8), reason: 'between the playlist and the preview');
      await g.up();
      await t.pumpAndSettle();
      expect(find.byKey(const Key('drop-indicator')), findsNothing);
      expect([for (final s in h.workspace.layout.visibleIn(0)) s.id], [PanelId.playlist, PanelId.kit, PanelId.preview, PanelId.cues]);
      expect(h.workspace.chosen, PanelId.kit);
      expect(said.last, 'Moved. Inclusia: left column, place 2 of 4');
      // 0.47.0 (P13, item 20): the Show tab's dot: changed from its default
      expect(find.byKey(const Key('workspace-dot-show')), findsOneWidget);
      // Its body went with it: the Kit panel is in the left column now.
      expect(t.getRect(find.byKey(const Key('panel-kit'))).left, lessThan(playlist.right));
    });

    testWidgets('dropped on its own place: nothing changes and no line shows', (t) async {
      final h = await pumpScreen(t, idleState(), size: const Size(1920, 1080));
      await _unlock(t);
      final kit = t.getRect(find.byKey(const Key('panel-kit')));
      final g = await t.startGesture(_grip(t, PanelId.kit));
      await g.moveBy(const Offset(0, 30));
      await t.pump();
      await g.moveTo(Offset(kit.center.dx, kit.top + 40));
      await t.pump();
      expect(find.byKey(const Key('drop-indicator')), findsNothing);
      await g.up();
      await t.pumpAndSettle();
      expect(h.workspace.layout, Layouts.show);
    });

    testWidgets('an empty column shows a drop zone while unlocked, and takes a panel', (t) async {
      final h = await pumpScreen(t, idleState(), size: const Size(1920, 1080));
      h.workspace.apply(const SetPanelVisible(PanelId.playlist, false));
      h.workspace.apply(const SetPanelVisible(PanelId.preview, false));
      h.workspace.apply(const SetPanelVisible(PanelId.cues, false));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('drop-zone-0')), findsNothing, reason: 'locked: the empty column is not drawn');
      await _unlock(t);
      expect(find.byKey(const Key('drop-zone-0')), findsOneWidget);
      expect(find.text('Empty column: drop a panel here'), findsOneWidget);
      final zone = t.getRect(find.byKey(const Key('drop-zone-0')));
      final g = await t.startGesture(_grip(t, PanelId.timecode));
      await g.moveBy(const Offset(-30, 0));
      await t.pump();
      await g.moveTo(zone.center);
      await t.pump();
      await g.up();
      await t.pumpAndSettle();
      expect([for (final s in h.workspace.layout.visibleIn(0)) s.id], [PanelId.timecode]);
    });
  });

  group('the keys', () {
    for (final (lang, chosen, moved, edge) in [
      (
        LanguageChoice.en,
        'Chosen: Timecode: centre column, place 1 of 3. Ctrl+Shift+arrows move it.',
        'Moved. Timecode: right column, place 1 of 4',
        'Timecode is already at the top of its column.'
      ),
      (
        LanguageChoice.el,
        'Επιλέχθηκε: Timecode: μεσαία στήλη, θέση 1 από 3. Τα Ctrl+Shift+βέλη το μετακινούν.',
        'Μετακινήθηκε. Timecode: δεξιά στήλη, θέση 1 από 4',
        'Timecode: είναι ήδη στην κορυφή της στήλης του.'
      ),
    ]) {
      testWidgets('${lang.name}: a panel\'s key chooses it, Ctrl+Shift+arrows move it; every step said in words', (t) async {
        final said = _listen(t);
        final h = await pumpScreen(t, idleState(), language: lang, size: const Size(1920, 1080));
        await _unlock(t);
        // Ctrl+3 chooses the timecode (it does not hide it while the panels are unlocked).
        await _keys(t, [LogicalKeyboardKey.controlLeft], LogicalKeyboardKey.digit3);
        expect(h.workspace.chosen, PanelId.timecode);
        expect(h.workspace.layout.isVisible(PanelId.timecode), isTrue);
        expect(said.last, chosen);
        expect(find.text(chosen), findsOneWidget, reason: 'the strip shows it too');
        await _keys(t, _ctrlShift, LogicalKeyboardKey.arrowRight);
        expect(h.workspace.layout.placeOf(PanelId.timecode), (2, 0, 4));
        expect(said.last, moved);
        await _keys(t, _ctrlShift, LogicalKeyboardKey.arrowUp);
        expect(h.workspace.layout.placeOf(PanelId.timecode), (2, 0, 4));
        expect(said.last, edge);
        await _keys(t, _ctrlShift, LogicalKeyboardKey.arrowDown);
        expect(h.workspace.layout.placeOf(PanelId.timecode), (2, 1, 4));
        await _keys(t, _ctrlShift, LogicalKeyboardKey.arrowUp);
        await _keys(t, _ctrlShift, LogicalKeyboardKey.arrowLeft);
        expect(h.workspace.layout.placeOf(PanelId.timecode), (1, 0, 3));
        expect(h.workspace.layout, Layouts.show, reason: 'back where it was');
      });
    }

    testWidgets('a hidden panel\'s key shows it and chooses it; the header click chooses too', (t) async {
      final h = await pumpScreen(t, idleState(), size: const Size(1920, 1080));
      await _unlock(t);
      await _keys(t, [LogicalKeyboardKey.controlLeft], LogicalKeyboardKey.digit7);
      expect(h.workspace.layout.isVisible(PanelId.cues), isTrue);
      expect(h.workspace.chosen, PanelId.cues);
      await t.tapAt(_grip(t, PanelId.timecode));
      await t.pumpAndSettle();
      expect(h.workspace.chosen, PanelId.timecode);
    });

    testWidgets('the F1 sheet lists Ctrl+Shift+L and Ctrl+Shift+arrows', (t) async {
      await pumpScreen(t, idleState());
      await t.sendKeyEvent(LogicalKeyboardKey.f1);
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text('Ctrl+Shift+arrows'), 200, scrollable: find.byType(Scrollable).last);
      expect(find.text('Ctrl+Shift+L'), findsOneWidget);
      expect(find.text('Move the chosen panel: to the left or right column, up or down'), findsOneWidget);
    });
  });

  group('safety in a show', () {
    testWidgets('refused while a film is loaded: the key and the greyed menu entry', (t) async {
      final said = _listen(t);
      final h = await pumpScreen(t, playingState(), size: const Size(1920, 1080));
      await _unlock(t);
      expect(h.workspace.arranging, isFalse);
      expect(h.playback.message, 'The panels stay where they are while a film is loaded or a timed start is armed.');
      expect(said.last, h.playback.message);
      await t.tap(find.byKey(const Key('workspace-menu')));
      await t.pumpAndSettle();
      final entry = t.widget<PopupMenuItem<Object?>>(
          find.ancestor(of: find.text('Move panels (unlock)'), matching: find.byWidgetPredicate((w) => w is PopupMenuItem)).first);
      expect(entry.enabled, isFalse);
    });

    testWidgets('refused while a timed start is armed', (t) async {
      final st = idleState();
      final h = await pumpScreen(
          t,
          PlayerState(engine: st.engine, show: st.show, showPath: st.showPath, output: st.output, selected: 0, lead: st.lead, armedIndex: 0),
          size: const Size(1920, 1080));
      await _unlock(t);
      expect(h.workspace.arranging, isFalse);
    });

    testWidgets('a film loaded while the panels are unlocked locks them at once, mid-drag too', (t) async {
      final said = _listen(t);
      final h = await pumpScreen(t, idleState(), size: const Size(1920, 1080));
      await _unlock(t);
      final playlist = t.getRect(find.byKey(const Key('panel-playlist')));
      final g = await t.startGesture(_grip(t, PanelId.kit));
      await g.moveBy(const Offset(-30, 0));
      await t.pump();
      await g.moveTo(Offset(playlist.center.dx, playlist.bottom + 3));
      await t.pump();
      await h.push(t, playingState());
      await t.pump();
      expect(h.workspace.arranging, isFalse);
      expect(said.last, 'Panels locked: a film is loaded or a timed start is armed.');
      await g.up();
      await t.pumpAndSettle();
      expect(h.workspace.layout, Layouts.show, reason: 'the drop did nothing');
      expect(find.byKey(const Key('panel-grip-kit')), findsNothing);
    });
  });

  group('kept and reset', () {
    testWidgets('a move is saved in workspace.json; a restarted player shows it, locked', (t) async {
      final store = MemoryWorkspaceStore();
      final ws = WorkspaceController(skins: testSkins, initial: WorkspaceState.initial().copyWith(active: NamedLayout.show), store: store);
      final h = await pumpScreen(t, idleState(), workspace: ws, size: const Size(1920, 1080));
      await _unlock(t);
      await _keys(t, [LogicalKeyboardKey.controlLeft], LogicalKeyboardKey.digit4);
      await _keys(t, _ctrlShift, LogicalKeyboardKey.arrowLeft);
      await _keys(t, _ctrlShift, LogicalKeyboardKey.arrowLeft);
      expect(h.workspace.layout.placeOf(PanelId.kit), (0, 0, 4));
      await ws.flush();
      final saved = jsonDecode(store.text!) as Map<String, Object?>;
      final cols = ((saved['layouts']! as Map)['show'] as Map)['columns'] as List;
      expect((cols[0] as List).first, containsPair('id', 'kit'));
      final again = await WorkspaceController.load(skins: testSkins, store: store);
      expect(again.state.active, NamedLayout.show);
      expect(again.layout.placeOf(PanelId.kit), (0, 0, 4));
      expect(again.arranging, isFalse);
    });

    testWidgets('Workspace > Reset Show as built, and the strip\'s Reset, take the moves back', (t) async {
      final said = _listen(t);
      final h = await pumpScreen(t, idleState(), size: const Size(1920, 1080));
      h.workspace.apply(const MovePanel(PanelId.kit, 0, 0));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('workspace-menu')));
      await t.pumpAndSettle();
      await t.tap(find.text('Reset Show as built'));
      await t.pumpAndSettle();
      expect(h.workspace.layout, Layouts.show);
      expect(said.last, 'Show is back as built.');
      await _unlock(t);
      h.workspace.apply(const MovePanel(PanelId.subtitles, 0, 0));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('arrange-reset')));
      await t.pumpAndSettle();
      expect(h.workspace.layout, Layouts.show);
      expect(h.workspace.arranging, isTrue, reason: 'still unlocked');
      await t.tap(find.byKey(const Key('arrange-lock')));
      await t.pumpAndSettle();
      expect(h.workspace.arranging, isFalse);
    });

    testWidgets('el: the menu entry, the strip and the moved layout\'s name in Greek', (t) async {
      final h = await pumpScreen(t, idleState(), language: LanguageChoice.el, size: const Size(1920, 1080));
      await t.tap(find.byKey(const Key('workspace-menu')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Μετακίνηση πάνελ (ξεκλείδωμα)'));
      await t.pumpAndSettle();
      await t.tap(find.text('Μετακίνηση πάνελ (ξεκλείδωμα)'));
      await t.pumpAndSettle();
      expect(h.workspace.arranging, isTrue);
      expect(find.text('ΜΕΤΑΚΙΝΗΣΗ ΠΑΝΕΛ · ΠΡΟΒΟΛΗ'), findsOneWidget);
      h.workspace.apply(const MovePanel(PanelId.kit, 0, 0));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('workspace-dot-show')), findsOneWidget);
      expect(find.text('Επαναφορά: Προβολή όπως ήταν'), findsOneWidget);
    });
  });
}
