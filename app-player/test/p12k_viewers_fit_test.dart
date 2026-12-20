// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// 0.42.2 (P12k, our report of 2026-10-15): since 0.42.0 some SOURCE buttons (SPLIT HERE, the blade) were
// gone on his screen. Every SOURCE and PROGRAM control is drawn whole, inside its panel and never scrolled away,
// at our laptop sizes (1920 x 1080 maximised at 100 %, 125 % and 150 %, and a window that is not
// maximised), in every built-in layout with a film in the source viewer, with SPLIT HERE's strip too, in both
// languages; SOURCE and PROGRAM stay on the same lines and PROGRAM's timecode stays above its buttons.
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kit_fixtures.dart';
import 'kit_panels_test.dart' show RecKit, RecReads;
import 'support.dart';

/// The window's client area in logical pixels and Windows' scale: maximised on our 1920 x 1080 screen
/// (the taskbar and the title bar off) at 100 %, 125 % and 150 %, and two windows that are not maximised.
const ownerWindows = [
  ('1920x1080 100%', Size(1920, 1010), 1.0),
  ('1920x1080 125%', Size(1536, 794), 1.25),
  ('1920x1080 150%', Size(1280, 650), 1.5),
  ('window 1440x900 125%', Size(1152, 690), 1.25),
  ('window 1280x800 100%', Size(1280, 770), 1.0),
];

const sourceControls = [
  'source-reverse', 'source-playStop', 'source-stop', 'source-forward', 'source-frameBack', 'source-frameForward',
  'source-setIn', 'source-setOut', 'source-clearBoth', 'source-undo', 'source-split', 'source-sound', 'source-close',
  'source-scrubber', 'source-timecode',
];

const programControls = [
  'program-reverse', 'program-playPause', 'program-stop', 'program-forward', 'program-frameBack', 'program-frameForward',
  'program-timecode',
];

const splitControls = ['cut-exact', 'split-next', 'split-cancel'];

Rect _global(RenderBox b) => MatrixUtils.transformRect(b.getTransformTo(null), Offset.zero & b.size);

/// [key] is drawn whole: inside the window, inside every box above it that clips (a panel, a scroll view's
/// viewport) and inside its panel's body, with nothing left to scroll to.
void expectWhole(WidgetTester t, String key, Size window, String what) {
  final f = find.byKey(Key(key));
  expect(f, findsOneWidget, reason: '$what: $key built');
  final box = t.renderObject<RenderBox>(f);
  final r = _global(box);
  expect(r.width, greaterThan(0), reason: '$what: $key has no width');
  bool inside(Rect o) => r.left >= o.left - 0.5 && r.top >= o.top - 0.5 && r.right <= o.right + 0.5 && r.bottom <= o.bottom + 0.5;
  expect(inside(Offset.zero & window), isTrue, reason: '$what: $key $r outside the window');
  for (RenderObject? o = box.parent; o != null; o = o.parent) {
    final clips = o is RenderClipRect || o is RenderClipRRect || o is RenderClipPath || o is RenderViewportBase;
    if (clips && o is RenderBox && o.hasSize) {
      expect(inside(_global(o)), isTrue, reason: '$what: $key $r cut by ${o.runtimeType} ${_global(o)}');
    }
    if (o is RenderViewportBase) {
      final p = o.offset;
      if (p is ScrollPosition && p.hasContentDimensions) {
        expect(p.maxScrollExtent, lessThanOrEqualTo(0.5), reason: '$what: $key in a viewer that scrolls ${p.maxScrollExtent} px');
      }
    }
  }
}

Future<Harness> _open(WidgetTester t, NamedLayout layout, Size size, double dpr, LanguageChoice lang, {required bool split}) async {
  final st = playingState();
  final ed = FakeEditor(demoShow);
  final h = await pumpScreen(t, st,
      kit: viewOf(busyStatusJson(), busyInfoJson()),
      kitCommands: RecKit(),
      kitReads: RecReads(),
      workspace: testWorkspace(layout: layout, language: lang),
      editor: ed,
      surface: FakeSurfaceHost(),
      size: size,
      devicePixelRatio: dpr);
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
  if (split) {
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyB);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('split-strip')), findsOneWidget);
  }
  return h;
}

void main() {
  group('planColumn: the Preview\'s measured need', () {
    const setup = [
      PanelSlot(PanelId.preview, weight: 640, auto: true),
      PanelSlot(PanelId.edit, weight: 340),
      PanelSlot(PanelId.nowPlaying, weight: 260),
    ];
    const h = LayoutSizes.header, gap = LayoutSizes.splitter;
    PanelPlace of(List<PanelPlace> p, PanelId id) => p.firstWhere((x) => x.id == id);
    BodyNeed? need(PanelId id) => id == PanelId.preview ? (must: 300, want: 400) : null;

    test('room for all: the Preview gets its want, nothing folds', () {
      final p = planColumn(setup, 900, want: need);
      expect(p.where((x) => x.fitted), isEmpty);
      expect(of(p, PanelId.preview).height, greaterThanOrEqualTo(h + 400 - 1e-6));
      expect(p.fold(0.0, (a, b) => a + b.height) + 2 * gap, closeTo(900, 1e-6));
    });

    test('short: the Inspector (less needed) folds for the Preview\'s must; Now playing keeps its body', () {
      final p = planColumn(setup, 700, want: need);
      expect([for (final x in p) if (x.fitted) x.id], [PanelId.edit]);
      expect(of(p, PanelId.preview).height, greaterThanOrEqualTo(h + 300 - 1e-6));
      expect(of(p, PanelId.nowPlaying).height, greaterThanOrEqualTo(h + PanelId.nowPlaying.minBody - 1e-6));
      // without a need, nothing folds at that height (0.42.1's plan)
      expect(planColumn(setup, 700).where((x) => x.fitted), isEmpty);
    });

    test('the panel the operator opened stays open: the Preview gets what is left, at least its smallest body', () {
      final p = planColumn(setup, 700, want: need, prefer: PanelId.edit);
      expect(p.where((x) => x.fitted), isEmpty);
      expect(of(p, PanelId.preview).height, greaterThanOrEqualTo(h + PanelId.preview.minBody - 1e-6));
      expect(of(p, PanelId.edit).height, closeTo(h + PanelId.edit.minBody, 1e-6));
    });

    test('a more needed panel (the playlist) never folds: it keeps its smallest body, the Preview the rest', () {
      const show = [PanelSlot(PanelId.playlist, weight: 480), PanelSlot(PanelId.preview, weight: 220, auto: true)];
      final p = planColumn(show, 520, want: (id) => id == PanelId.preview ? (must: 500, want: 584) : null);
      expect(p.where((x) => x.fitted), isEmpty);
      expect(of(p, PanelId.playlist).height, closeTo(h + PanelId.playlist.minBody, 1e-6));
      expect(of(p, PanelId.preview).height, closeTo(520 - gap - h - PanelId.playlist.minBody, 1e-6));
    });
  });

  for (final (name, size, dpr) in ownerWindows) {
    for (final layout in [NamedLayout.setup, NamedLayout.show, NamedLayout.rehearsal]) {
      for (final lang in [LanguageChoice.en, LanguageChoice.el]) {
        for (final split in [false, true]) {
          final what = '$name ${layout.json} ${lang.json}${split ? ' SPLIT HERE' : ''}';
          testWidgets('$what: every SOURCE and PROGRAM control whole', (t) async {
            await _open(t, layout, size, dpr, lang, split: split);
            final e = t.takeException();
            expect(e, isNull, reason: '$what: nothing overflows: ${e is FlutterError ? e.diagnostics.take(8).join(' | ') : e}');
            final tabs = find.byKey(const Key('viewer-tab-program')).evaluate().isNotEmpty;
            // A very short viewer (under 240 px: Setup at 150 %) leaves out the position bar, as the program
            // alone does (P12i); every button stays.
            final viewer = t.getRect(find.byKey(const Key('source-panel'))).height;
            final bar = find.byKey(const Key('source-scrubber')).evaluate().isNotEmpty;
            if (!bar) expect(viewer, lessThan(240 + 4 + 1), reason: '$what: the bar left out of a $viewer px viewer');
            for (final k in [...sourceControls, if (split) ...splitControls]) {
              if (k == 'source-scrubber' && !bar) continue;
              expectWhole(t, k, size, what);
            }
            if (tabs) {
              await t.tap(find.byKey(const Key('viewer-tab-program')));
              await t.pumpAndSettle();
            }
            for (final k in programControls) {
              expectWhole(t, k, size, what);
            }
            Rect r(String k) => t.getRect(find.byKey(Key(k)));
            expect(r('program-timecode').bottom, lessThanOrEqualTo(r('program-reverse').top + 0.5), reason: '$what: PROGRAM\'s timecode above its buttons');
            if (!tabs) {
              expect(r('program-picture').top, r('source-picture').top, reason: '$what: the pictures on one line');
              expect(r('program-picture').height, r('source-picture').height, reason: '$what: the same height');
              expect(r('program-timecode').top, r('source-timecode').top, reason: '$what: the timecodes on one line');
              expect(r('program-reverse').top, r('source-reverse').top, reason: '$what: the transports on one line');
            }
          });
        }
      }
    }
  }
}

