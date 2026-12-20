// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.17.0 (P11f, the design notes of the player "Version 0.17.0 (P11f)"), our requests of 2026-10-04
/// after trying 0.16.0: the Edit panel's tabs as in Resolve's Inspector (Film, Playback, Subtitles;
/// Intermission for an intermission), switched by a click, Ctrl+Tab / Ctrl+Shift+Tab and the arrows
/// on the tab row, kept for the session; the E dialog with the same groups as headed sections; no
/// key drawn on a button, the key in a tooltip after a hover or at the keyboard focus (Narrator
/// hears it); BLACKOUT as high as Play and in its style, still red; the confidence monitor's OFF
/// indicator a button (ON turns it off again). Goldens of the tabs in English and Greek. The keys are
/// pressed through the widget tester (never on the desktop: we work on this PC).
library;

import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:ecoframes_show_player/src/features/monitor/monitor_controller.dart';
import 'package:ecoframes_show_player/src/features/shortcuts/key_map.dart';
import 'package:ecoframes_show_player/src/features/safety/transport_strip.dart';
import 'package:ecoframes_show_player/src/theme/skin.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ecoframes_show_player/src/features/editor/inspector_switch.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'intermission_test.dart' show splitShow;
import 'support.dart';

final _show = demoShow.copyWith(baseDir: r'D:\shows');

PlayerState _idle([Show? show, int? selected]) {
  final s = withShow(idleState(), show ?? _show);
  return selected == null ? s : PlayerState(engine: s.engine, show: s.show, showPath: s.showPath, output: s.output, selected: selected, lead: s.lead);
}

/// What screen readers were told.
List<String> _listen(WidgetTester t) {
  final said = <String>[];
  t.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<dynamic>(SystemChannels.accessibility, (m) async {
    if (m is Map && m['type'] == 'announce') said.add('${(m['data'] as Map)['message']}');
    return null;
  });
  addTearDown(() => t.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<dynamic>(SystemChannels.accessibility, null));
  return said;
}

Future<void> _key(WidgetTester t, LogicalKeyboardKey k, {List<LogicalKeyboardKey> mods = const []}) async {
  for (final m in mods) {
    await t.sendKeyDownEvent(m);
  }
  await t.sendKeyEvent(k);
  for (final m in mods.reversed) {
    await t.sendKeyUpEvent(m);
  }
  await t.pumpAndSettle();
}

Finder _field(String key) => find.byKey(Key('edit-field-$key'));

/// The Edit panel's body shows tab [tab].
Finder _body(String tab) => find.byKey(Key('edit-tab-body-$tab'));

/// A mouse over [f] for [wait].
Future<TestGesture> _hover(WidgetTester t, Finder f, Duration wait) async {
  final g = await t.createGesture(kind: PointerDeviceKind.mouse);
  await g.addPointer(location: Offset.zero);
  addTearDown(g.removePointer);
  await t.pump();
  await g.moveTo(t.getCenter(f));
  await t.pump(wait);
  return g;
}

void main() {
  // 0.50.0 (P16): the Inspector as drawn is on by default; these tests keep the 0.48.0 editor (its fallback)
  setUp(() => inspectorAsDrawn = false);
  tearDown(() => inspectorAsDrawn = true);

  group("the Edit panel's tabs", () {
    testWidgets('Film, Playback, Subtitles: each its own fields; an intermission its one tab', (t) async {
      final ed = FakeEditor(_show);
      final h = await pumpScreen(t, _idle(), editor: ed, layout: NamedLayout.setup, size: const Size(1920, 1080));
      expect(find.byKey(const Key('edit-tabs')), findsOneWidget);
      for (final tab in ['film', 'playback', 'subtitles']) {
        expect(find.byKey(Key('edit-tab-$tab')), findsOneWidget, reason: tab);
      }
      // Film (the first, the default): what plays and which part of it.
      expect(_body('film'), findsOneWidget);
      for (final f in ['title', 'in_s', 'out_s', 'aid', 'fps']) {
        expect(_field(f), findsOneWidget, reason: f);
      }
      expect(find.byKey(const Key('edit-film-choose')), findsOneWidget);
      for (final f in ['start_at', 'fade_in_s', 'sub_bottom.delay_s']) {
        expect(_field(f), findsNothing, reason: f);
      }
      // Playback: how it plays in the show.
      await t.tap(find.byKey(const Key('edit-tab-playback')));
      await t.pumpAndSettle();
      expect(_body('playback'), findsOneWidget);
      for (final f in ['start_at', 'fade_in_s', 'fade_out_s']) {
        expect(_field(f), findsOneWidget, reason: f);
      }
      expect(find.byWidgetPredicate((w) => w.key is ValueKey && '${(w.key! as ValueKey).value}'.startsWith('edit-end-action-')), findsOneWidget);
      expect(find.byKey(const Key('edit-start-mode')), findsOneWidget);
      expect(find.byKey(const Key('edit-auto-play')), findsOneWidget);
      expect(_field('title'), findsNothing);
      // Subtitles: the files, the tracks and their offsets.
      await t.tap(find.byKey(const Key('edit-tab-subtitles')));
      await t.pumpAndSettle();
      expect(_body('subtitles'), findsOneWidget);
      expect(find.byKey(const Key('edit-sub-add')), findsOneWidget);
      expect(_field('sub_bottom.delay_s'), findsOneWidget);
      expect(_field('sub_top.delay_s'), findsOneWidget);
      expect(_field('in_s'), findsNothing);
      expect(h.workspace.editTab.value, 'subtitles');

      // An intermission: its one tab; the film's choice comes back with the next film.
      final show = splitShow().copyWith(baseDir: r'D:\shows');
      await h.push(t, _idle(show, 2));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('edit-tab-intermission')), findsOneWidget);
      expect(find.byKey(const Key('edit-tab-film')), findsNothing);
      expect(_body('intermission'), findsOneWidget);
      expect(_field('minutes'), findsOneWidget);
      await h.push(t, _idle(show, 1));
      await t.pumpAndSettle();
      expect(_body('subtitles'), findsOneWidget, reason: 'kept for the session');
      // A part of a split film: "all parts" in the tab row, on every tab.
      expect(find.byKey(const Key('edit-all-parts')), findsOneWidget);
      await t.tap(find.byKey(const Key('edit-tab-film')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('edit-all-parts')), findsOneWidget);
    });

    testWidgets('Ctrl+Tab and Ctrl+Shift+Tab (also from a field), the arrows on the tab row; Narrator reads the tabs', (t) async {
      final said = _listen(t);
      final semantics = t.ensureSemantics();
      final ed = FakeEditor(_show);
      final h = await pumpScreen(t, _idle(), editor: ed, layout: NamedLayout.setup, size: const Size(1920, 1080));
      expect(find.bySemanticsLabel('Film tab, 1 of 3'), findsOneWidget);
      expect(find.bySemanticsLabel('Playback tab, 2 of 3'), findsOneWidget);
      expect(find.bySemanticsLabel('Subtitles tab, 3 of 3'), findsOneWidget);
      expect(t.getSemantics(find.bySemanticsLabel('Film tab, 1 of 3')).getSemanticsData().flagsCollection.isSelected, Tristate.isTrue);

      await _key(t, LogicalKeyboardKey.tab, mods: [LogicalKeyboardKey.controlLeft]);
      expect(_body('playback'), findsOneWidget);
      expect(said.last, 'Playback tab');
      await _key(t, LogicalKeyboardKey.tab, mods: [LogicalKeyboardKey.controlLeft]);
      expect(_body('subtitles'), findsOneWidget);
      await _key(t, LogicalKeyboardKey.tab, mods: [LogicalKeyboardKey.controlLeft]);
      expect(_body('film'), findsOneWidget, reason: 'round');
      await _key(t, LogicalKeyboardKey.tab, mods: [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.shiftLeft]);
      expect(_body('subtitles'), findsOneWidget);
      expect(said.last, 'Subtitles tab');

      // From inside a field: what was typed is kept, the next tab shows.
      await _key(t, LogicalKeyboardKey.tab, mods: [LogicalKeyboardKey.controlLeft]);
      expect(_body('film'), findsOneWidget);
      await t.enterText(_field('title'), 'The River');
      await t.pump();
      await _key(t, LogicalKeyboardKey.tab, mods: [LogicalKeyboardKey.controlLeft]);
      expect(_body('playback'), findsOneWidget);
      expect(ed.show.items[1].title, 'The River', reason: 'kept when the field left');

      // The tab row as one stop of Tab: Left and Right choose, Space does nothing else (never GO).
      Focus.of(t.element(find.byKey(const Key('edit-tabs')))).requestFocus();
      await t.pumpAndSettle();
      await _key(t, LogicalKeyboardKey.arrowRight);
      expect(_body('subtitles'), findsOneWidget);
      await _key(t, LogicalKeyboardKey.arrowLeft);
      await _key(t, LogicalKeyboardKey.arrowLeft);
      expect(_body('film'), findsOneWidget);
      await _key(t, LogicalKeyboardKey.end);
      expect(_body('subtitles'), findsOneWidget);
      await _key(t, LogicalKeyboardKey.space);
      expect(h.commands.performed, isNot(contains(PlayerAction.playPause)));
      expect(said.last, 'Subtitles tab');
      // Esc gives the keys back to the screen: Space is GO again.
      await _key(t, LogicalKeyboardKey.escape);
      await _key(t, LogicalKeyboardKey.space);
      expect(h.commands.performed, contains(PlayerAction.playPause));
      semantics.dispose();
    });

    testWidgets('the tab is kept for the session: another item, another layout and back; Ctrl+Tab does nothing while the panel is hidden',
        (t) async {
      final ed = FakeEditor(_show);
      final h = await pumpScreen(t, _idle(), editor: ed, layout: NamedLayout.setup, size: const Size(1440, 900));
      await t.tap(find.byKey(const Key('edit-tab-subtitles')));
      await t.pumpAndSettle();
      await h.push(t, _idle(null, 2));
      await t.pumpAndSettle();
      expect(_body('subtitles'), findsOneWidget);
      h.workspace.apply(const UseLayout(NamedLayout.show));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('panel-edit')), findsNothing);
      await _key(t, LogicalKeyboardKey.tab, mods: [LogicalKeyboardKey.controlLeft]);
      expect(h.workspace.editTab.value, 'subtitles', reason: 'the panel is not in sight');
      h.workspace.apply(const UseLayout(NamedLayout.setup));
      await t.pumpAndSettle();
      expect(_body('subtitles'), findsOneWidget);
    });
  });

  // 0.28.0 (P11t): the E dialog became the Edit film window, in the Settings window's look: the groups
  // listed on the left (Film, Sound, Subtitles, Playback, Intermission), one shown at a time.
  group('the E window: its groups, as the Settings window\'s', () {
    for (final (lang, names) in [
      (LanguageChoice.en, ['Film', 'Sound', 'Subtitles', 'Playback', 'Intermission']),
      (LanguageChoice.el, ['Ταινία', 'Ήχος', 'Υπότιτλοι', 'Αναπαραγωγή', 'Διάλειμμα']),
    ]) {
      testWidgets('${lang.json}: the five groups in order, each field in its group; the offsets saved', (t) async {
        final ed = FakeEditor(_show);
        final h = await pumpScreen(t, _idle(), editor: ed, layout: NamedLayout.show, size: const Size(1920, 1080), language: lang);
        await _key(t, LogicalKeyboardKey.keyE);
        expect(find.byType(Dialog), findsOneWidget);
        expect(find.byType(TabBar), findsNothing, reason: 'no tabs in the dialog');
        double top(Finder f) => t.getRect(f).top;
        final rows = [for (final g in ['film', 'sound', 'subtitles', 'playback', 'intermission']) find.byKey(Key('edit-film-group-$g'))];
        for (var i = 0; i < rows.length; i++) {
          expect(find.descendant(of: rows[i], matching: find.text(names[i])), findsOneWidget, reason: names[i]);
          if (i > 0) expect(top(rows[i - 1]), lessThan(top(rows[i])));
        }
        expect(find.byKey(const Key('edit-title')), findsOneWidget);
        expect(find.byKey(const Key('edit-sub_bottom-delay')), findsNothing, reason: 'one group at a time');
        await t.tap(rows[2]);
        await t.pumpAndSettle();
        // The offsets, as the panel has them: a wrong one stops the save, a right one is saved.
        await t.enterText(find.byKey(const Key('edit-sub_bottom-delay')), 'soon');
        await t.pump();
        expect(t.widget<FilledButton>(find.byKey(const Key('edit-film-save'))).onPressed, isNull);
        await t.enterText(find.byKey(const Key('edit-sub_bottom-delay')), '0,5');
        await t.pump();
        await _key(t, LogicalKeyboardKey.keyS, mods: [LogicalKeyboardKey.controlLeft]);
        expect(ed.show.items[1].subBottom.delayS, 0.5);
        expect(h.playback.message, isNotNull);
      });
    }

    testWidgets("an intermission's dialog: its one section", (t) async {
      final show = splitShow().copyWith(baseDir: r'D:\shows');
      await pumpScreen(t, _idle(show, 2), editor: FakeEditor(show), layout: NamedLayout.show, size: const Size(1920, 1080));
      await _key(t, LogicalKeyboardKey.keyE);
      expect(find.descendant(of: find.byType(Dialog), matching: find.text('INTERMISSION')), findsOneWidget);
    });
  });

  group('keys in tooltips, not on the buttons (0.48.0: the show buttons\' keys under their names)', () {
    testWidgets('the transport and BLACKOUT: the key under the name, never glued to it; the tabs and a collapsed panel draw no key; '
        'a hover shows it; Narrator hears it', (t) async {
      final semantics = t.ensureSemantics();
      final h = await pumpScreen(t, playingState(), layout: NamedLayout.rehearsal, size: const Size(1920, 1080));
      final bar = find.byKey(const Key('safety-bar'));
      for (final a in TransportStrip.actionsFor(h.playback.state)) {
        final b = find.byKey(Key('transport-${a.name}'));
        // 0.48.0 (P14, our item 22): the key on its own line under the name; never ending the name as
        // the old "Pause  Space" did
        final key = keyLabel(a);
        expect(find.descendant(of: b, matching: find.byWidgetPredicate((w) => w is Text && '${w.data}'.endsWith(' $key'))),
            findsNothing, reason: a.name);
        expect(find.descendant(of: b, matching: find.byKey(const Key('key-under'))), findsOneWidget, reason: a.name);
      }
      expect(find.descendant(of: bar, matching: find.text('B')), findsNothing);
      expect(find.descendant(of: bar, matching: find.byWidgetPredicate((w) => w is Text && '${w.data}'.endsWith(' Space'))), findsNothing);
      expect(find.descendant(of: find.byKey(const Key('panel-logs')), matching: find.textContaining('Ctrl+')), findsNothing);
      // The tooltip after a short hover (the theme's 600 ms), as in Resolve.
      final pause = find.byKey(const Key('transport-playPause'));
      final g = await _hover(t, pause, const Duration(milliseconds: 300));
      expect(find.text('Pause (Space)'), findsNothing, reason: 'not at once');
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 200));
      expect(find.text('Pause (Space)'), findsOneWidget);
      await g.moveTo(t.getCenter(find.byKey(const Key('blackout'))));
      await t.pump(const Duration(milliseconds: 700));
      await t.pump(const Duration(milliseconds: 200));
      expect(find.text('BLACKOUT (B)'), findsOneWidget);
      await g.moveTo(Offset.zero);
      await t.pumpAndSettle();
      // Narrator: the name with its key.
      expect(find.bySemanticsLabel('Pause, key Space'), findsOneWidget);
      expect(find.bySemanticsLabel('BLACKOUT, key B'), findsOneWidget);
      // The F1 sheet stays the full reference.
      await _key(t, LogicalKeyboardKey.f1);
      expect(find.text('Space'), findsWidgets);
      expect(find.text('B'), findsWidgets);
      semantics.dispose();
    });

    testWidgets('the keyboard focus shows the same tooltip (a dialog\'s Save, a panel\'s button)', (t) async {
      final show = splitShow().copyWith(baseDir: r'D:\shows');
      await pumpScreen(t, _idle(show, 1), editor: FakeEditor(show), layout: NamedLayout.setup, size: const Size(1920, 1080));
      // JOIN PARTS (Ctrl+J) on the Playback tab: a focusable button of the panel.
      await t.tap(find.byKey(const Key('edit-tab-playback')));
      await t.pumpAndSettle();
      Focus.of(t.element(find.descendant(of: find.byKey(const Key('edit-join')), matching: find.byType(Text)))).requestFocus();
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      expect(find.text('Join parts (Ctrl+J)'), findsOneWidget);
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pumpAndSettle();
      expect(find.text('Join parts (Ctrl+J)'), findsNothing);
      // The E dialog's Save (Ctrl+S): no key on it, the key at the focus.
      await _key(t, LogicalKeyboardKey.keyE, mods: [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.shiftLeft]);
      await _key(t, LogicalKeyboardKey.keyE);
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
      Focus.of(t.element(find.descendant(of: find.byKey(const Key('edit-film-save')), matching: find.text('Save')))).requestFocus();
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      expect(find.text('Save (Ctrl+S)'), findsOneWidget);
    });
  });

  group('BLACKOUT next to Play', () {
    for (final size in const [Size(1920, 1080), Size(1366, 768)]) {
      testWidgets('${size.width.toInt()}: the same height and button style as Play, still red; on: black with its red frame', (t) async {
        final h = await pumpScreen(t, playingState(), size: size);
        final b = find.byKey(const Key('blackout'));
        final play = find.byKey(const Key('transport-playPause'));
        // Both drawn at the same scale here (the transport may be scaled in a narrow bar).
        final rb = t.getRect(b);
        final rp = t.getRect(play);
        expect(rb.height, closeTo(rp.height, 0.5));
        expect(rb.center.dy, closeTo(rp.center.dy, 1));
        expect(rb.right, lessThan(rp.left), reason: 'still the first thing in the bar');
        expect(t.getSize(b).height, 56);
        final k = Skin.of(t.element(b));
        final style = t.widget<FilledButton>(b).style!;
        expect(style.backgroundColor!.resolve({}), k.c.blackout);
        expect(style.foregroundColor!.resolve({}), k.c.onBlackout);
        final playStyle = t.widget<FilledButton>(find.descendant(of: play, matching: find.byType(FilledButton))).style!;
        expect(style.shape!.resolve({}), playStyle.shape!.resolve({}), reason: 'the same corners as Play');
        // 0.49.0 (item 29): two taps (or a hold) act
        await t.tap(b);
        await t.pump(const Duration(milliseconds: 100));
        await t.tap(b);
        await t.pump();
        expect(h.commands.performed, [PlayerAction.blackout]);
        await h.push(t, playingState(blackout: true));
        await t.pump();
        expect(t.getSize(b).height, 56);
        expect(find.descendant(of: b, matching: find.text('BLACKOUT ON')), findsOneWidget);
        final on = t.widget<FilledButton>(b).style!;
        expect(on.backgroundColor!.resolve({}), k.c.timecodeBackground);
        expect(on.side!.resolve({})!.color, k.c.blackout);
        expect(on.side!.resolve({})!.width, 5);
      });
    }
  });

  group("the confidence monitor's ON/OFF button", () {
    testWidgets('OFF: a click turns it on (as M); ON: a click turns it off; turned off by itself: OFF with the reason in the tooltip', (t) async {
      final semantics = t.ensureSemantics();
      final views = StreamController<MonitorView>.broadcast(sync: true);
      addTearDown(views.close);
      final mc = MonitorController(MonitorView.off, views.stream);
      final h = await pumpScreen(t, playingState(), monitor: mc, layout: NamedLayout.setup, size: const Size(1920, 1080));
      final button = find.byKey(const Key('monitor-toggle'));
      Text state() => t.widget<Text>(find.byKey(const Key('monitor-state')));
      expect(state().data, 'OFF');
      expect(find.bySemanticsLabel(RegExp(r'^Confidence monitor off\. Button: turns it on, key M$')), findsOneWidget);
      await t.tap(button);
      await t.pump();
      expect(h.commands.performed, [PlayerAction.monitor]);
      views.add(const MonitorView(on: true));
      await t.pump();
      expect(state().data, 'ON');
      expect(find.bySemanticsLabel('Confidence monitor on. Button: turns it off, key M'), findsOneWidget);
      await t.tap(button);
      await t.pump();
      expect(h.commands.performed, [PlayerAction.monitor, PlayerAction.monitor]);
      // It turned itself off (dropped frames): OFF, in amber, why in the tooltip.
      views.add(const MonitorView(offMsg: Msg('monitor.drops', 'the projector dropped 2 frames', {'n': 2})));
      await t.pump();
      expect(state().data, 'OFF !', reason: '0.47.0 (P13): a symbol with the colour');
      expect(state().style!.color, Skin.of(t.element(button)).c.warning);
      final tip = t.widget<Tooltip>(find.ancestor(of: button, matching: find.byType(Tooltip)).first);
      expect(tip.message, startsWith('Confidence monitor off: '));
      expect(tip.message, endsWith('A click (or M) turns it on again'));
      // M does the same as the click.
      await _key(t, LogicalKeyboardKey.keyM);
      expect(h.commands.performed.last, PlayerAction.monitor);
      semantics.dispose();
    });
  });

  group('goldens', () {
    for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
      for (final (size, tab) in const [(Size(1920, 1080), 'playback'), (Size(1440, 900), 'subtitles')]) {
        testWidgets('${prefix}edit_tabs ${size.width.toInt()}: the $tab tab in Setup', (t) async {
          final show = splitShow(lang: lang == LanguageChoice.el ? 'el' : 'en').copyWith(baseDir: r'D:\shows');
          final h = await pumpScreen(t, _idle(show, 3), editor: FakeEditor(show), layout: NamedLayout.setup, size: size, language: lang);
          h.workspace.editTab.value = tab;
          await t.pumpAndSettle();
          await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${prefix}edit_tabs_${size.width.toInt()}.png'));
        });
      }
    }
  });
}
