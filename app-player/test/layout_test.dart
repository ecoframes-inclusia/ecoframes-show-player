// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The workspace's layout (P5): the arithmetic of the columns and splitters, the built-in layouts,
/// the changes, and the settings file (the layout surviving a restart).
library;

import 'dart:convert';
import 'dart:io';

import 'package:ecoframes_show_player/src/theme/skin.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:ecoframes_show_player/src/workspace/workspace_actions.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

double _sum(List<double> v) => v.fold(0, (a, b) => a + b);

void main() {
  group('arithmetic', () {
    test('distribute: by weight, never below a minimum while they fit; the total kept', () {
      final h = distribute(600, [1, 1, 1], [100, 100, 100]);
      expect(h, [200, 200, 200]);
      final g = distribute(600, [10, 1, 1], [100, 150, 100]);
      expect(_sum(g), closeTo(600, 1e-9));
      expect(g[1], 150);
      expect(g[2], greaterThanOrEqualTo(100));
      // Too small for the minimums: every share in proportion to its minimum.
      expect(distribute(150, [5, 1], [100, 200]), [50, 100]);
      expect(distribute(10, const [], const []), isEmpty);
    });

    test('a splitter moves two panels, their sum kept, neither below its minimum', () {
      expect(splitDrag(200, 300, 50, 100, 100), (250, 250));
      expect(splitDrag(200, 300, -500, 100, 100), (100, 400));
      expect(splitDrag(200, 300, 500, 100, 100), (400, 100));
      expect(splitDrag(80, 80, 10, 100, 100), (80, 80));
    });

    test('columns: the sides keep their widths, the centre the rest; a narrow window shrinks the sides first', () {
      final l = Layouts.show;
      final w = columnWidths(1432, l, [true, true, true]);
      expect(w[0], 320);
      expect(w[2], 340);
      expect(_sum(w) + 2 * LayoutSizes.splitter, closeTo(1432, 1e-9));
      final narrow = columnWidths(1000, l, [true, true, true]);
      expect(narrow[1], LayoutSizes.minCentre);
      expect(narrow[0], greaterThanOrEqualTo(LayoutSizes.minSide));
      expect(_sum(narrow) + 2 * LayoutSizes.splitter, closeTo(1000, 1e-9));
      // Without the centre the right column takes the rest; a lone column all of it.
      final noCentre = columnWidths(1000, l, [true, false, true]);
      expect(noCentre, [320, 0, 1000 - 320 - LayoutSizes.splitter]);
      expect(columnWidths(800, l, [false, true, false]), [0, 800, 0]);
      expect(columnWidths(800, l, [false, false, false]), [0, 0, 0]);
    });
  });

  group('the built-in layouts', () {
    for (final id in NamedLayout.values) {
      test('${id.json}: every panel exactly once, Now playing and BLACKOUT-free (the bar is not a panel)', () {
        final l = Layouts.of(id);
        final ids = [for (final c in l.columns) for (final s in c) s.id];
        expect(ids.toSet(), PanelId.values.toSet());
        expect(ids.length, PanelId.values.length);
        expect(l.inSight(PanelId.nowPlaying), isTrue);
        // Auracast & Wi-Fi is for the sound and the phones: no playlist (0.15.0).
        expect(l.inSight(PanelId.playlist), id != NamedLayout.auracast);
        expect(l.inSight(PanelId.kit), isTrue);
        // Cues by themselves in every built-in layout (0.15.0).
        expect(l.slot(PanelId.cues).visible && l.slot(PanelId.cues).auto, isTrue);
      });
    }

    test('the keys: kept from 0.14.0 for the panels that stayed; Ctrl+5 is the Kit panel\'s meters now', () {
      expect(PanelId.playlist.digit, 1);
      expect(PanelId.kit.digit, 4);
      expect(PanelId.subtitles.digit, 6);
      expect(PanelId.logs.digit, 8);
      expect(PanelId.checks.digit, 9);
      expect(PanelId.preview.digit, 0);
      expect([for (final p in PanelId.values) p.digit].where((d) => d == 5), isEmpty);
      expect(PanelId.kitSetup.kitDigit, 4);
      expect(PanelId.projector.digit, isNull);
    });
  });

  group('changes', () {
    // (on the Show layout; the first start is Setup since the decision of 2026-10-02)
    final s0 = WorkspaceState.initial().copyWith(active: NamedLayout.show);

    test('the first start is the Setup layout; Reset takes the screen back to Setup as built in', () {
      final first = WorkspaceState.initial();
      expect(first.active, NamedLayout.setup);
      expect(first.layout, Layouts.setup);
      expect(first.layouts[NamedLayout.mine], Layouts.setup, reason: 'My layout starts as the default');
      final changed =
          s0.apply(const TogglePanel(PanelId.timecode)).apply(const UseLayout(NamedLayout.setup)).apply(const TogglePanel(PanelId.checks));
      final reset = changed.apply(const UseLayout(NamedLayout.show)).apply(const ResetLayout());
      expect(reset.active, NamedLayout.setup);
      expect(reset.layout, Layouts.setup, reason: 'Setup as built in');
      expect(reset.layouts[NamedLayout.show]!.isVisible(PanelId.timecode), isFalse, reason: 'Show keeps its change');
      expect(WorkspaceState.fromJson('nonsense').active, NamedLayout.setup);
    });

    test('show, hide, collapse; a panel shown from the menu opens', () {
      final hidden = s0.apply(const TogglePanel(PanelId.timecode));
      expect(hidden.layout.isVisible(PanelId.timecode), isFalse);
      final back = hidden.apply(const TogglePanel(PanelId.timecode));
      expect(back.inSight(PanelId.timecode), isTrue);
      final collapsed = s0.apply(const ToggleCollapsed(PanelId.kit));
      expect(collapsed.layout.isCollapsed(PanelId.kit), isTrue);
      expect(collapsed.inSight(PanelId.kit), isFalse);
      // Toggling a collapsed panel brings it into sight rather than hiding it.
      expect(collapsed.apply(const TogglePanel(PanelId.kit)).inSight(PanelId.kit), isTrue);
    });

    test('maximise and restore; hiding or collapsing restores first', () {
      final m = s0.apply(const ToggleMaximised(PanelId.kit));
      expect(m.maximised, PanelId.kit);
      expect(m.inSight(PanelId.nowPlaying), isFalse);
      expect(m.apply(const ToggleMaximised(PanelId.kit)).maximised, isNull);
      expect(m.apply(const RestoreMaximised()).maximised, isNull);
      expect(m.apply(const ToggleCollapsed(PanelId.playlist)).maximised, isNull);
      // A hidden panel maximised is shown.
      final h = s0.apply(const TogglePanel(PanelId.cues)).apply(const ToggleMaximised(PanelId.cues));
      expect(h.maximised, PanelId.cues);
      expect(h.layout.isVisible(PanelId.cues), isTrue);
    });

    test('each named layout keeps its own changes; Reset takes the one in use back; Save as My layout', () {
      final a = s0.apply(const TogglePanel(PanelId.timecode)).apply(const UseLayout(NamedLayout.rehearsal));
      expect(a.layout, Layouts.rehearsal);
      final b = a.apply(const UseLayout(NamedLayout.show));
      expect(b.layout.isVisible(PanelId.timecode), isFalse, reason: 'Show kept its change');
      final mine = b.apply(const SaveAsMine());
      expect(mine.active, NamedLayout.mine);
      expect(mine.layout.isVisible(PanelId.timecode), isFalse);
      final reset = mine.apply(const UseLayout(NamedLayout.show)).apply(const ResetLayout());
      expect(reset.active, NamedLayout.setup);
      expect(reset.layout, Layouts.setup);
      expect(reset.layouts[NamedLayout.mine]!.isVisible(PanelId.timecode), isFalse, reason: 'My layout untouched');
    });

    test('what takes Now playing out of sight', () {
      expect(hidesNowPlaying(s0, const TogglePanel(PanelId.nowPlaying)), isTrue);
      expect(hidesNowPlaying(s0, const ToggleCollapsed(PanelId.nowPlaying)), isTrue);
      expect(hidesNowPlaying(s0, const ToggleMaximised(PanelId.kit)), isTrue);
      expect(hidesNowPlaying(s0, const ToggleMaximised(PanelId.nowPlaying)), isFalse);
      expect(hidesNowPlaying(s0, const TogglePanel(PanelId.kit)), isFalse);
      expect(hidesNowPlaying(s0, const UseLayout(NamedLayout.setup)), isFalse);
      final mineWithout = s0
          .apply(const TogglePanel(PanelId.nowPlaying))
          .apply(const SaveAsMine())
          .apply(const UseLayout(NamedLayout.show))
          .apply(const ResetLayout());
      expect(hidesNowPlaying(mineWithout, const UseLayout(NamedLayout.mine)), isTrue);
    });
  });

  group('the settings file', () {
    test('JSON round trip; the maximised panel is not kept', () {
      final s = WorkspaceState.initial(skinId: 'studio')
          .apply(const UseLayout(NamedLayout.rehearsal))
          .apply(const ToggleCollapsed(PanelId.logs))
          .apply(Resize(Layouts.rehearsal.withWidths(left: 333).withCollapsed(PanelId.logs, true).withTab(PanelId.logs, PanelTabs.kitLog)))
          .apply(const ToggleMaximised(PanelId.kit));
      final back = WorkspaceState.fromJson(jsonDecode(jsonEncode(s.toJson())));
      expect(back.skinId, 'studio');
      expect(back.active, NamedLayout.rehearsal);
      expect(back.layout, s.layout);
      expect(back.layout.left, 333);
      expect(back.maximised, isNull);
    });

    test('a damaged file is repaired: unknown panels dropped, doubles once, missing ones hidden, widths in range', () {
      final j = WorkspaceState.initial().toJson();
      final show = (j['layouts']! as Map<String, Object?>)['show']! as Map<String, Object?>;
      final cols = show['columns']! as List<Object?>;
      (cols[0]! as List<Object?>)
        ..add({'id': 'lights', 'visible': true})
        ..add({'id': 'playlist', 'visible': false});
      (cols[2]! as List<Object?>).removeWhere((e) => (e! as Map<String, Object?>)['id'] == 'kit');
      show['left'] = 5000;
      final s = WorkspaceState.fromJson(jsonDecode(jsonEncode(j))).copyWith(active: NamedLayout.show);
      final ids = [for (final c in s.layout.columns) for (final p in c) p.id];
      expect(ids.toSet(), PanelId.values.toSet());
      expect(ids.length, PanelId.values.length);
      expect(s.layout.isVisible(PanelId.playlist), isTrue, reason: 'the first entry counts');
      expect(s.layout.isVisible(PanelId.kit), isFalse, reason: 'missing: back in its place, hidden');
      expect(s.layout.where(PanelId.kit).$1, 2);
      expect(s.layout.left, LayoutSizes.maxSide);
      expect(WorkspaceState.fromJson('nonsense').layout, Layouts.setup);
      expect(WorkspaceState.fromJson({'format': 'show-player-workspace', 'layouts': 7}).layout, Layouts.setup);
    });

    test('the layout survives a restart (a real file), the skin too; an unknown skin falls back to Cinema', () async {
      final dir = await Directory.systemTemp.createTemp('ws-');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}${Platform.pathSeparator}workspace.json';
      final a = await WorkspaceController.load(skins: testSkins, store: FileWorkspaceStore(path));
      expect(a.state.skinId, Skins.defaultId);
      a
        ..setSkin('daylight')
        ..apply(const UseLayout(NamedLayout.setup))
        ..apply(const TogglePanel(PanelId.checks))
        ..apply(Resize(a.layout.withWidths(right: 456)));
      await a.flush();
      a.dispose();
      final b = await WorkspaceController.load(skins: testSkins, store: FileWorkspaceStore(path));
      expect(b.state.skinId, 'daylight');
      expect(b.skin.id, 'daylight');
      expect(b.state.active, NamedLayout.setup);
      expect(b.layout.isVisible(PanelId.checks), isFalse);
      expect(b.layout.right, 456);
      b.dispose();
      final j = jsonDecode(await File(path).readAsString()) as Map<String, Object?>;
      j['skin'] = 'neon';
      await File(path).writeAsString(jsonEncode(j));
      final c = await WorkspaceController.load(skins: testSkins, store: FileWorkspaceStore(path));
      expect(c.state.skinId, Skins.defaultId);
      c.dispose();
      await File(path).writeAsString('{broken');
      final d = await WorkspaceController.load(skins: testSkins, store: FileWorkspaceStore(path));
      expect(d.state.layout, Layouts.setup);
      d.dispose();
    });

    test('changes are saved by themselves a moment after the last one', () async {
      final store = MemoryWorkspaceStore();
      final ws = WorkspaceController(skins: testSkins, store: store, saveDelay: const Duration(milliseconds: 20));
      ws.apply(const TogglePanel(PanelId.timecode));
      ws.apply(const TogglePanel(PanelId.checks));
      expect(store.writes, 0);
      await waitUntil(() => store.writes > 0, 'the save');
      expect(store.writes, 1, reason: 'both changes in one save');
      final saved = WorkspaceState.fromJson(jsonDecode(store.text!));
      expect(saved.layout.isVisible(PanelId.timecode), isTrue, reason: 'Setup hides it; shown');
      expect(saved.layout.isVisible(PanelId.checks), isFalse);
      ws.dispose();
    });
  });
}
