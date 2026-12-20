// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.15.0 (P11d), our layout review of 2026-10-03, finding 1: the transport (Play/Pause, Stop to
/// black, Holding picture, Next, Intermission now), the in and out points and BLACKOUT are never cut
/// or hidden, in every built-in layout, at 1366 x 768, 1440 x 900 and 1920 x 1080, in English and
/// Greek; every open panel gets at least its smallest body there (none scrolls its contents away),
/// and none is collapsed to fit while nothing else asks for room. The column arithmetic that
/// collapses the least needed panels of a short column is checked on its own below.
///
/// 0.17.0 (P11f, our "i want to avoid scrolling the edit panel"): in Setup no tab of the
/// Edit panel scrolls at those sizes in either language: the film on the projector (its lock), each
/// part of a split film (all parts, the overlap, JOIN PARTS) and an intermission, every tab.
library;

import 'package:ecoframes_show_player/src/features/editor/edit_panel.dart' show EditTabs;
import 'package:ecoframes_show_player/src/features/safety/transport_strip.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:ecoframes_show_player/src/workspace/workspace_keys.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'intermission_test.dart' show splitShow;
import 'kit_fixtures.dart';
import 'kit_panels_test.dart' show RecKit, RecReads;
import 'support.dart';

// 0.50.0 (P16, item 23f): 1536 x 864 = 1920 x 1080 at Windows' 125 %
const _sizes = [Size(1366, 768), Size(1440, 900), Size(1536, 864), Size(1920, 1080)];
const _layouts = [NamedLayout.show, NamedLayout.rehearsal, NamedLayout.setup, NamedLayout.auracast];

/// A film that started (so Intermission now shows too: the widest transport), with its in point.
PlayerState _started() {
  final p = withPoints();
  return PlayerState(
    engine: p.engine,
    show: p.show,
    showPath: p.showPath,
    output: Output.film,
    itemIndex: p.itemIndex,
    selected: p.selected,
    lastPlayed: p.lastPlayed,
    position: p.position,
    duration: p.duration,
    rate: p.rate,
    lead: p.lead,
    appliedLead: p.appliedLead,
    media: demoMedia,
    started: true,
  );
}

/// [st] with item [i] selected.
PlayerState _selecting(PlayerState st, Show show, int i) => PlayerState(
      engine: st.engine,
      show: show,
      showPath: st.showPath,
      output: st.output,
      itemIndex: st.itemIndex,
      selected: i,
      lastPlayed: st.lastPlayed,
      position: st.position,
      duration: st.duration,
      rate: st.rate,
      lead: st.lead,
      appliedLead: st.appliedLead,
      media: st.media,
      started: st.started,
    );

/// The Edit panel's body shows whole: nothing to scroll.
void _noScroll(WidgetTester t, String what) {
  final s = t.state<ScrollableState>(find.descendant(of: find.byKey(const Key('edit-scroll')), matching: find.byType(Scrollable)).first);
  expect(s.position.maxScrollExtent, lessThanOrEqualTo(0.5), reason: '$what: the Edit panel scrolls ${s.position.maxScrollExtent} px');
}

Rect _global(RenderBox b) => MatrixUtils.transformRect(b.getTransformTo(null), Offset.zero & b.size);

/// [f] is drawn whole: inside the window and inside every box above it that clips (a panel's frame
/// and body, a scroll view; an overflowing Row or Column is an exception the test sees).
void _whole(WidgetTester t, Finder f, Size window, String what) {
  expect(f, findsOneWidget, reason: what);
  final box = t.renderObject<RenderBox>(f);
  final r = _global(box);
  expect(r.width, greaterThan(0), reason: what);
  bool inside(Rect outer) =>
      r.left >= outer.left - 0.5 && r.top >= outer.top - 0.5 && r.right <= outer.right + 0.5 && r.bottom <= outer.bottom + 0.5;
  expect(inside(Offset.zero & window), isTrue, reason: '$what $r outside the window');
  for (RenderObject? o = box.parent; o != null; o = o.parent) {
    final clips = o is RenderClipRect || o is RenderClipRRect || o is RenderClipPath || o is RenderViewportBase;
    if (clips && o is RenderBox && o.hasSize) {
      expect(inside(_global(o)), isTrue, reason: '$what $r cut by ${o.runtimeType} ${_global(o)}');
    }
  }
}

void main() {
  for (final size in _sizes) {
    for (final layout in _layouts) {
      for (final lang in [LanguageChoice.en, LanguageChoice.el]) {
        final name = '${layout.json} ${size.width.toInt()}x${size.height.toInt()} ${lang.json}';
        testWidgets('$name: the transport, In/Out and BLACKOUT whole; every open panel at least its smallest body', (t) async {
          final st = _started();
          final h = await pumpScreen(t, level: UserLevel.technician, st,
              layout: layout,
              size: size,
              language: lang,
              editor: FakeEditor(st.show),
              kit: viewOf(busyStatusJson(), busyInfoJson()),
              kitCommands: RecKit(),
              kitReads: RecReads());
          await t.pumpAndSettle();
          final e = t.takeException();
          expect(e, isNull, reason: 'nothing overflows: ${e is FlutterError ? e.diagnostics.take(12).join(' | ') : e}');
          // BLACKOUT and the transport, in the bar outside the workspace.
          _whole(t, find.byKey(const Key('blackout')), size, '$name BLACKOUT');
          final actions = TransportStrip.actionsFor(h.playback.state);
          expect(actions, contains(PlayerAction.intermissionNow));
          for (final a in actions) {
            _whole(t, find.byKey(Key('transport-${a.name}')), size, '$name ${a.name}');
          }
          // The transport is never drawn much smaller than built (a narrow bar drops the icons first).
          final strip = t.renderObject<RenderBox>(find.byKey(const Key('transport')));
          final scale = _global(strip).width / strip.size.width;
          expect(scale, greaterThan(0.85), reason: '$name: the transport drawn at $scale');
          // Now playing is open in every built-in layout: its in and out points are whole.
          expect(h.workspace.state.inSight(PanelId.nowPlaying), isTrue);
          for (final k in ['in-point', 'out-point']) {
            _whole(t, find.byKey(Key(k)), size, '$name $k');
          }
          final buttons = t.widgetList<Widget>(find.descendant(of: find.byKey(const Key('in-out')), matching: find.byType(OutlinedButton)));
          expect(buttons.length, 5, reason: '$name: set in, set out, -30 s, -20 s, -10 s');
          for (final b in buttons) {
            _whole(t, find.byWidget(b), size, '$name an In/Out button');
          }
          // 0.16.0 (P11e): the Edit panel under the Preview in Setup (our words), open with at
          // least its smallest body; hidden in the other built-in layouts (Ctrl+Shift+E shows it).
          final edit = find.byKey(const Key('panel-edit'));
          if (layout == NamedLayout.setup) {
            expect(h.workspace.state.drawOf(PanelId.edit), PanelDraw.open, reason: name);
            final above = t.getRect(find.byKey(const Key('panel-preview')));
            final r = t.getRect(edit);
            expect(r.left, closeTo(above.left, 0.5), reason: "$name: the Edit panel in the Preview's column");
            expect(r.top, greaterThan(above.bottom - 0.5), reason: '$name: under the Preview');
            expect(r.top - above.bottom, lessThanOrEqualTo(LayoutSizes.splitter + 0.5), reason: '$name: right under it');
            expect(r.bottom, lessThan(t.getRect(find.byKey(const Key('panel-now_playing'))).top + 0.5), reason: '$name: above Now playing');
            expect(find.descendant(of: edit, matching: find.byKey(const Key('edit-scroll'))), findsOneWidget, reason: name);
            // 0.17.0: every tab of the film on the projector whole, its fields there.
            expect(find.byKey(const Key('edit-film-locked')), findsOneWidget, reason: name);
            for (final tab in EditTabs.film3) {
              h.workspace.editTab.value = tab;
              await t.pumpAndSettle();
              _noScroll(t, '$name $tab');
            }
            h.workspace.editTab.value = EditTabs.film;
            await t.pumpAndSettle();
          } else {
            expect(edit, findsNothing, reason: name);
          }
          // Every panel: open ones at least their smallest body, none collapsed to fit.
          final ws = h.workspace.state;
          for (final p in PanelId.values) {
            final f = find.byKey(Key('panel-${p.json}'));
            final draw = ws.drawOf(p);
            if (draw == PanelDraw.hidden) {
              expect(f, findsNothing, reason: '$name ${p.json}');
              continue;
            }
            final height = t.getSize(f).height;
            switch (draw) {
              case PanelDraw.open:
                expect(height, greaterThanOrEqualTo(LayoutSizes.header + p.minBody - 0.5), reason: '$name ${p.json}: $height');
              case PanelDraw.slim:
                expect(height, closeTo(LayoutSizes.header + PanelId.slimBody, 0.5), reason: '$name ${p.json}');
              default:
                expect(height, closeTo(LayoutSizes.header, 0.5), reason: '$name ${p.json}');
                // 0.17.0: a collapsed panel's key is in its title's tooltip, not drawn in the header.
                expect(find.byKey(Key('panel-key-${p.json}')), findsNothing, reason: '$name ${p.json}');
                if (panelKeyLabel(p) case final key?) {
                  expect(t.widget<Tooltip>(find.byKey(Key('panel-tip-${p.json}'))).message, endsWith('($key)'), reason: '$name ${p.json}');
                }
            }
          }
        });
      }
    }
  }

  // 0.17.0 (P11f): a split film's parts and its intermission, every tab, in Setup.
  for (final size in _sizes) {
    for (final lang in [LanguageChoice.en, LanguageChoice.el]) {
      final name = 'setup ${size.width.toInt()}x${size.height.toInt()} ${lang.json}';
      testWidgets('$name: no tab of the Edit panel scrolls (a split film\'s parts, its intermission)', (t) async {
        final show = splitShow(lang: lang == LanguageChoice.el ? 'el' : 'en');
        final st = _started();
        final h = await pumpScreen(t, level: UserLevel.technician, _selecting(st, show, 1),
            layout: NamedLayout.setup,
            size: size,
            language: lang,
            editor: FakeEditor(show),
            kit: viewOf(busyStatusJson(), busyInfoJson()),
            kitCommands: RecKit(),
            kitReads: RecReads());
        await t.pumpAndSettle();
        // Part 1 (JOIN PARTS), the intermission (its one tab), part 2 (the overlap).
        for (final i in [1, 2, 3]) {
          await h.push(t, _selecting(st, show, i));
          await t.pumpAndSettle();
          final tabs = show.items[i].isIntermission ? const [EditTabs.intermission] : EditTabs.film3;
          for (final tab in tabs) {
            if (!show.items[i].isIntermission) h.workspace.editTab.value = tab;
            await t.pumpAndSettle();
            expect(find.byKey(Key('edit-tab-body-$tab')), findsOneWidget, reason: '$name item $i $tab');
            _noScroll(t, '$name item $i $tab');
          }
          final e = t.takeException();
          expect(e, isNull, reason: 'nothing overflows: ${e is FlutterError ? e.diagnostics.take(12).join(' | ') : e}');
        }
        expect(find.byKey(const Key('edit-join')), findsNothing, reason: 'part 2 is the last part');
      });
    }
  }

  testWidgets('a panel maximised over the workspace: the transport and BLACKOUT stay whole', (t) async {
    final h = await pumpScreen(t, level: UserLevel.technician, _started(), layout: NamedLayout.setup, size: const Size(1366, 768));
    h.workspace.apply(const ToggleMaximised(PanelId.preview));
    await t.pumpAndSettle();
    _whole(t, find.byKey(const Key('blackout')), const Size(1366, 768), 'BLACKOUT');
    for (final a in TransportStrip.actionsFor(h.playback.state)) {
      _whole(t, find.byKey(Key('transport-${a.name}')), const Size(1366, 768), a.name);
    }
  });

  group('a short column collapses its least needed panels to fit, never Now playing', () {
    const col = [
      PanelSlot(PanelId.timecode, weight: 150),
      PanelSlot(PanelId.nowPlaying, weight: 440),
      PanelSlot(PanelId.subtitles, weight: 100),
      PanelSlot(PanelId.logs, weight: 200),
    ];
    double sum(List<PanelPlace> p) => p.fold(0.0, (a, b) => a + b.height) + (p.length - 1) * LayoutSizes.splitter;

    test('room for all: nothing collapsed, every one at least its smallest', () {
      final p = planColumn(col, 900);
      expect(p.where((x) => x.fitted), isEmpty);
      for (final x in p) {
        expect(x.height, greaterThanOrEqualTo(LayoutSizes.header + x.id.minBody - 1e-6));
      }
      expect(sum(p), closeTo(900, 1e-6));
    });

    double body(PanelId p) => p.minBody;
    test('short: Logs (the least needed) first, then Subtitles; Now playing keeps its body', () {
      final need = LayoutSizes.header * 4 + [for (final s in col) body(s.id)].fold(0.0, (a, b) => a + b) + 3 * LayoutSizes.splitter;
      final p = planColumn(col, need - 10);
      expect([for (final x in p) if (x.fitted) x.id], [PanelId.logs]);
      final q = planColumn(col, need - body(PanelId.logs) - 10);
      expect([for (final x in q) if (x.fitted) x.id], [PanelId.subtitles, PanelId.logs]);
      for (final x in q.where((x) => x.draw == PanelDraw.open)) {
        expect(x.height, greaterThanOrEqualTo(LayoutSizes.header + x.id.minBody - 1e-6), reason: x.id.json);
      }
      // Far too short: only Now playing stays open (squeezed rather than gone).
      final r = planColumn(col, 200);
      expect([for (final x in r) if (x.draw == PanelDraw.open) x.id], [PanelId.nowPlaying]);
    });

    test('the panel the operator opened stays open; another one gives way', () {
      final need = LayoutSizes.header * 4 + [for (final s in col) body(s.id)].fold(0.0, (a, b) => a + b) + 3 * LayoutSizes.splitter;
      final p = planColumn(col, need - 10, prefer: PanelId.logs);
      expect([for (final x in p) if (x.fitted) x.id], [PanelId.subtitles]);
    });

    test('the panels that follow their contents: Cues hidden, Subtitles collapsed, the Preview slim', () {
      const slots = [
        PanelSlot(PanelId.playlist),
        PanelSlot(PanelId.preview, auto: true),
        PanelSlot(PanelId.cues, auto: true),
        PanelSlot(PanelId.subtitles, auto: true),
      ];
      PanelNeed empty(PanelId id) => id == PanelId.preview ? PanelNeed.slim : PanelNeed.empty;
      final p = planColumn(slots, 700, need: empty);
      expect([for (final x in p) x.id], [PanelId.playlist, PanelId.preview, PanelId.subtitles]);
      expect(p[1].draw, PanelDraw.slim);
      expect(p[1].height, LayoutSizes.header + PanelId.slimBody);
      expect(p[2].draw, PanelDraw.header);
      expect(p[2].fitted, isFalse);
      final full = planColumn(slots, 700, need: (_) => PanelNeed.full);
      expect([for (final x in full) x.draw], everyElement(PanelDraw.open));
      // Shown by the operator (auto off): open whatever they hold.
      final shown = planColumn([for (final s in slots) s.copyWith(auto: false)], 700, need: empty);
      expect([for (final x in shown) x.draw], everyElement(PanelDraw.open));
    });
  });

  group('workspace.json of 0.15.0 (version 4)', () {
    test('the Edit panel comes into the built-in layouts as built; My layout gets it hidden', () {
      final initial = WorkspaceState.initial();
      final layouts = <String, Object?>{};
      for (final l in NamedLayout.values) {
        final j = initial.layouts[l]!.toJson();
        // A 0.15.0 file had no Edit panel.
        layouts[l.json] = {
          ...j,
          'columns': [
            for (final c in j['columns']! as List) [for (final e in c as List) if ((e as Map)['id'] != 'edit') e],
          ],
        };
      }
      final st = WorkspaceState.fromJson({...initial.toJson(), 'version': 4, 'layouts': layouts});
      for (final l in [NamedLayout.show, NamedLayout.rehearsal, NamedLayout.setup, NamedLayout.auracast]) {
        expect(st.layouts[l], Layouts.of(l), reason: l.json);
      }
      expect(st.layouts[NamedLayout.setup]!.where(PanelId.edit), (1, 1), reason: 'under the Preview');
      expect(st.layouts[NamedLayout.mine]!.isVisible(PanelId.edit), isFalse);
      expect(st.toJson()['version'], 8);
    });
  });

  group('workspace.json of 0.14.0 and older', () {
    test('the built-in layouts come as built; My layout in the new panels', () {
      final mine = {
        'left': 333,
        'right': 300,
        'columns': [
          [
            {'id': 'playlist', 'visible': true, 'collapsed': false, 'weight': 400},
            {'id': 'show_log', 'visible': false, 'collapsed': false, 'weight': 100},
            {'id': 'kit_log', 'visible': true, 'collapsed': true, 'weight': 220},
          ],
          [
            {'id': 'now_playing', 'visible': true, 'collapsed': false, 'weight': 400},
            {'id': 'metadata', 'visible': true, 'collapsed': false, 'weight': 70},
            {'id': 'profiles', 'visible': true, 'collapsed': false, 'weight': 300},
          ],
          [
            {'id': 'kit', 'visible': false, 'collapsed': false, 'weight': 330},
            {'id': 'meters', 'visible': true, 'collapsed': false, 'weight': 130},
            {'id': 'kit_tools', 'visible': false, 'collapsed': false, 'weight': 260},
          ],
        ],
      };
      final st = WorkspaceState.fromJson({
        'format': 'show-player-workspace',
        'version': 3,
        'skin': 'studio',
        'layout': 'mine',
        'layouts': {
          'show': {'left': 500, 'right': 500, 'columns': [[], [], []]},
          'mine': mine,
        },
      });
      expect(st.skinId, 'studio');
      expect(st.active, NamedLayout.mine);
      for (final l in [NamedLayout.show, NamedLayout.rehearsal, NamedLayout.setup, NamedLayout.auracast]) {
        expect(st.layouts[l], Layouts.of(l), reason: l.json);
      }
      final m = st.layouts[NamedLayout.mine]!;
      expect(m.left, 333);
      // The kit log (shown, collapsed) became Logs on its Kit tab, in its place.
      expect(m.where(PanelId.logs), (0, 1));
      expect(m.slot(PanelId.logs).visible && m.slot(PanelId.logs).collapsed, isTrue);
      expect(m.slot(PanelId.logs).activeTab, PanelTabs.kitLog);
      // Profiles (shown) became Kit setup on its Profiles tab, where Profiles was.
      expect(m.where(PanelId.kitSetup), (1, 1));
      expect(m.slot(PanelId.kitSetup).open, isTrue);
      expect(m.slot(PanelId.kitSetup).activeTab, PanelTabs.profiles);
      // The meters were shown: so is the Kit panel that has them now.
      expect(m.slot(PanelId.kit).open, isTrue);
      // Every new panel once; what the file did not have is hidden.
      expect([for (final c in m.columns) ...c].length, PanelId.values.length);
      expect(m.isVisible(PanelId.timecode), isFalse);
      // Saved as version 8 (0.16.0: the Edit panel; 0.18.0: Setup patterns; 0.19.0: Radio / Music; 0.21.0: Announcements), read back the same.
      expect(st.toJson()['version'], 8);
      expect(WorkspaceState.fromJson(st.toJson()).layouts[NamedLayout.mine], m);
    });
  });
}
