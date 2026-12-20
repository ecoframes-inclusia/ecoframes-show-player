// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.16.0 (P11e, the design notes of the player "Version 0.16.0 (P11e)"): the Edit panel (our "a new
/// panel like edit under preview"): the selected item's every setting, saved as it changes with the
/// item editor's rules (a wrong value says what is wrong and nothing is saved; Esc puts it back),
/// Ctrl+Z across the panel and the source viewer, the film on the projector, E and Ctrl+Shift+E,
/// SOURCE showing another film, the multi-selection with its end action, Auto-play all (the panel
/// and the Show file menu), a split film's part and an intermission; what Narrator hears. Goldens
/// of the multi-selection in English and Greek at 1920 x 1080.
library;

import 'package:ecoframes_show_player/src/features/editor/edit_commands.dart';
import 'package:ecoframes_show_player/src/features/editor/editor_frame.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ecoframes_show_player/src/features/editor/inspector_switch.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'intermission_test.dart' show splitShow;
import 'support.dart';

final _show = demoShow.copyWith(baseDir: r'D:\shows');

PlayerState _idle([Show? show]) => withShow(idleState(), show ?? _show);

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

String _fieldText(WidgetTester t, String key) => t.widget<TextField>(_field(key)).controller!.text;

/// Types [text] into the field and presses Enter (kept, and the keys back to the screen).
Future<void> _type(WidgetTester t, String key, String text) async {
  await t.enterText(_field(key), text);
  await t.testTextInput.receiveAction(TextInputAction.done);
  await t.pumpAndSettle();
}

/// 0.17.0: the Edit panel's tab [name] (film, playback, subtitles).
Future<void> _tab(WidgetTester t, String name) async {
  await t.tap(find.byKey(Key('edit-tab-$name')));
  await t.pumpAndSettle();
}

/// Taps [f] after scrolling it into the panel's sight.
Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

/// Shift+Down as the engine answers it: the focus one item down.
Future<void> _shiftDown(WidgetTester t, Harness h) async {
  await _key(t, LogicalKeyboardKey.arrowDown, mods: [LogicalKeyboardKey.shiftLeft]);
  final st = h.playback.state;
  await h.push(
    t,
    PlayerState(
      engine: st.engine,
      show: st.show,
      showPath: st.showPath,
      output: st.output,
      selected: h.commands.selected.last,
      lead: st.lead,
    ),
  );
}

/// The last edit as one item's changes.
Map<String, Object?> _changes(FakeEditor ed) => (ed.applied.last as EditItem).changes;

Future<Harness> _pump(
  WidgetTester t,
  PlayerState s,
  FakeEditor ed, {
  NamedLayout layout = NamedLayout.setup,
  LanguageChoice language = LanguageChoice.en,
  Size size = const Size(1920, 1080),
}) => pumpScreen(t, s, editor: ed, layout: layout, size: size, language: language);

void main() {
  // 0.50.0 (P16): the Inspector as drawn is on by default; these tests keep the 0.48.0 editor, its fallback
  // (ECOFRAMES_INSPECTOR_AS_DRAWN=0); p15_inspector_test.dart tests the Inspector
  setUp(() => inspectorAsDrawn = false);
  tearDown(() => inspectorAsDrawn = true);

  group('one item', () {
    testWidgets('each typed field is saved with Enter, checked with the loader\'s rules; a wrong value is not; Esc puts it back', (
      t,
    ) async {
      final said = _listen(t);
      final ed = FakeEditor(_show);
      await _pump(t, _idle(), ed);
      expect(find.text('Inspector: The River Remembers'), findsOneWidget);
      expect(_fieldText(t, 'title'), 'The River Remembers');

      await _type(t, 'title', 'The River');
      expect(_changes(ed), {'title': 'The River'});
      expect(said, contains('Title: saved'));

      // A start time that is not one: the loader's words under the field, nothing written.
      await _tab(t, 'playback');
      final n = ed.applied.length;
      await _type(t, 'start_at', '25:00');
      expect(ed.applied, hasLength(n));
      final err = t.widget<TextField>(_field('start_at')).decoration!.errorText;
      expect(err, 'Write the time as 21:07 (24 hours)', reason: '0.49.0 (item 31, fix 10): never the file\'s key');
      expect(said.last, startsWith('Start time: not saved.'));
      await _type(t, 'start_at', '21:30');
      expect(_changes(ed), {'start_at': '21:30'});
      expect(t.widget<TextField>(_field('start_at')).decoration!.errorText, isNull);

      await _tab(t, 'film');
      await _type(t, 'in_s', '1:00');
      expect(_changes(ed), {'in_s': 60.0});
      expect(_fieldText(t, 'in_s'), '0:01:00.000', reason: 'shown as the file has it');
      // An out point before the in point: refused by the loader's rule.
      final m = ed.applied.length;
      await _type(t, 'out_s', '30');
      expect(ed.applied, hasLength(m));
      expect(t.widget<TextField>(_field('out_s')).decoration!.errorText, isNotNull);
      // Esc: the saved value back, the error gone, nothing written.
      await t.enterText(_field('out_s'), '9:99');
      await _key(t, LogicalKeyboardKey.escape);
      expect(_fieldText(t, 'out_s'), '');
      expect(t.widget<TextField>(_field('out_s')).decoration!.errorText, isNull);
      expect(ed.applied, hasLength(m));
      expect(FocusManager.instance.primaryFocus?.context?.widget is EditableText, isFalse, reason: 'the keys back to the screen');

      await _type(t, 'fps', '25');
      expect(_changes(ed), {'fps': 25});
      await _type(t, 'aid', '2');
      expect(_changes(ed), {'aid': 2});
      await _tab(t, 'playback');
      await _type(t, 'fade_in_s', '2');
      expect(_changes(ed), {'fade_in_s': 2});
      await _tab(t, 'subtitles');
      await _type(t, 'sub_bottom.delay_s', '0,3');
      expect(ed.show.items[1].subBottom.delayS, 0.3);
      await _type(t, 'sub_top.delay_s', 'soon');
      expect(t.widget<TextField>(_field('sub_top.delay_s')).decoration!.errorText, 'A number of seconds (for example -0.3).');
      expect(ed.show.items[1].title, 'The River');
      expect(ed.show.items[1].startAt, const ClockTime(21, 30));
    });

    testWidgets('the choices are saved at once: end action, start mode, film, subtitle files, a track', (t) async {
      final ed = FakeEditor(_show);
      await _pump(t, _idle(), ed);
      await _tab(t, 'playback');
      await t.tap(find.byKey(const ValueKey('edit-end-action-main-cue_next')));
      await t.pumpAndSettle();
      await t.tap(find.text('the next item starts').last);
      await t.pumpAndSettle();
      expect(_changes(ed), {'end_action': 'next'});

      await t.tap(find.descendant(of: find.byKey(const Key('edit-start-mode')), matching: find.text('Starts by itself')));
      await t.pumpAndSettle();
      expect(_changes(ed), {'start_mode': 'auto'});

      ed.picks = [r'D:\shows\films\river v2.mkv'];
      await _tab(t, 'film');
      await t.tap(find.byKey(const Key('edit-film-choose')));
      await t.pumpAndSettle();
      expect(ed.picked.last, PickKind.films);
      expect(ed.show.items[1].film, 'films/river v2.mkv');

      ed.picks = [r'D:\shows\subs\river.el.srt', r'D:\shows\subs\river.en.srt'];
      await _tab(t, 'subtitles');
      await _tap(t, find.byKey(const Key('edit-sub-add')));
      expect(ed.show.items[1].subtitles, ['subs/river.el.srt', 'subs/river.en.srt']);
      expect(ed.show.items[1].subBottom.file, 0, reason: 'the first file at the bottom, as the dialog does');
      // The top track: file 2.
      await _tap(t, find.byWidgetPredicate((w) => w.key is ValueKey && '${(w.key! as ValueKey).value}'.startsWith('edit-sub_top-')));
      await t.tap(find.text('File 2: river.en.srt').last);
      await t.pumpAndSettle();
      expect(ed.show.items[1].subTop.file, 1);
      await _tap(t, find.byKey(const Key('edit-sub-remove-0')));
      expect(ed.show.items[1].subtitles, ['subs/river.en.srt']);
      expect(ed.show.items[1].subTop.file, 0, reason: 'the later file keeps its track');
    });

    testWidgets('the film on the projector: its film cannot change; the rest can; a refusal is said under the field', (t) async {
      final ed = FakeEditor(_show)..rule = (e) => e is EditItem && e.changes.containsKey('title') ? 'Refused by the lock.' : null;
      await _pump(t, withShow(playingState(), _show), ed);
      expect(
        t
            .widget<OutlinedButton>(find.descendant(of: find.byKey(const Key('edit-film-choose')), matching: find.byType(OutlinedButton)))
            .onPressed,
        isNull,
      );
      // 0.17.0: a lock in amber in the film's field, its words in the tooltip and for Narrator.
      expect(t.widget<Tooltip>(find.byKey(const Key('edit-film-locked'))).message,
          'OUTPUT LOCKED: on the projector, the film cannot change until it stops');
      expect(find.bySemanticsLabel('OUTPUT LOCKED: on the projector, the film cannot change until it stops'), findsOneWidget);
      await _tab(t, 'playback');
      await t.tap(find.byKey(const ValueKey('edit-end-action-main-cue_next')));
      await t.pumpAndSettle();
      await t.tap(find.text('stop to black').last);
      await t.pumpAndSettle();
      expect(_changes(ed), {'end_action': 'black'});
      await _tab(t, 'film');
      await _type(t, 'title', 'Other');
      expect(t.widget<TextField>(_field('title')).decoration!.errorText, 'Refused by the lock.');
      expect(ed.show.items[1].title, 'The River Remembers');
    });
  });

  group('undo, keys, SOURCE', () {
    testWidgets('Ctrl+Z undoes the panel\'s changes and the source viewer\'s, newest first; the Undo button too', (t) async {
      final ed = FakeEditor(_show);
      final h = await _pump(t, _idle(), ed);
      await _type(t, 'title', 'River');
      // The source viewer on the same film: From SOURCE sets the in point at its frame.
      await h.source.openItem(1);
      h.sourceEngine.at(60);
      h.source.setFocus(ViewerFocus.program);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('edit-from-source-in')));
      await t.pumpAndSettle();
      expect(ed.show.items[1].inS, 60);
      await _key(t, LogicalKeyboardKey.keyZ, mods: [LogicalKeyboardKey.controlLeft]);
      expect(ed.show.items[1].inS, isNull);
      expect(ed.show.items[1].title, 'River');
      await t.tap(find.byKey(const Key('edit-undo')));
      await t.pumpAndSettle();
      expect(ed.show.items[1].title, 'The River Remembers');
      expect(_fieldText(t, 'title'), 'The River Remembers');
    });

    testWidgets('E: the dialog while the panel is hidden, the panel\'s first field while it shows; Ctrl+Shift+E shows it', (t) async {
      final ed = FakeEditor(_show);
      final h = await _pump(t, _idle(), ed, layout: NamedLayout.show);
      expect(find.byKey(const Key('panel-edit')), findsNothing);
      await _key(t, LogicalKeyboardKey.keyE);
      expect(find.text('Inspector: The River Remembers'), findsOneWidget, reason: 'the dialog');
      await _key(t, LogicalKeyboardKey.escape);
      await _key(t, LogicalKeyboardKey.keyE, mods: [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.shiftLeft]);
      expect(h.workspace.state.inSight(PanelId.edit), isTrue);
      await _key(t, LogicalKeyboardKey.keyE);
      // 0.38.0: the panel's heading and the dialog's title are both "Inspector: ...": no dialog frame
      expect(find.byType(EditorFrame), findsNothing, reason: 'no dialog');
      final focused = FocusManager.instance.primaryFocus?.context;
      expect(focused?.findAncestorWidgetOfExactType<TextField>()?.key, const Key('edit-field-title'));
      // Enter: kept, and the keys back to the screen (Space is Play again).
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      await _key(t, LogicalKeyboardKey.space);
      expect(h.commands.performed, contains(PlayerAction.playPause));
    });

    testWidgets('it follows the selection; SOURCE showing another film is named, with a button to edit that one', (t) async {
      final ed = FakeEditor(_show);
      final h = await _pump(t, _idle(), ed);
      await h.source.openItem(2);
      await t.pumpAndSettle();
      // 0.17.0: said in the heading's place in the tab row (the whole sentence in the tooltip).
      expect(find.text('SOURCE shows "Short 1: Salt"'), findsOneWidget);
      expect(find.byTooltip('SOURCE shows "Short 1: Salt": the Inspector follows the playlist\'s selection.'), findsOneWidget);
      expect(find.byTooltip('The SOURCE film in the Inspector'), findsOneWidget);
      await t.tap(find.byKey(const Key('edit-source-film')));
      await t.pumpAndSettle();
      expect(h.commands.selected.last, 2);
      await h.push(t, _idle().copyWithSelected(2));
      await t.pumpAndSettle();
      expect(find.text('Inspector: Short 1: Salt'), findsOneWidget);
      expect(find.byKey(const Key('edit-source-differs')), findsNothing);
      expect(
        t
            .widget<OutlinedButton>(
              find.descendant(of: find.byKey(const Key('edit-from-source-in')), matching: find.byType(OutlinedButton)),
            )
            .onPressed,
        isNotNull,
        reason: 'From SOURCE works on the film SOURCE shows',
      );
    });
  });

  group('several items', () {
    testWidgets('Shift+Down, Ctrl+A, Shift and Ctrl clicks; their end action in one write and one Ctrl+Z; Esc and Up: one again', (
      t,
    ) async {
      final said = _listen(t);
      final ed = FakeEditor(_show);
      final h = await _pump(t, _idle(), ed);
      await _key(t, LogicalKeyboardKey.arrowDown, mods: [LogicalKeyboardKey.shiftLeft]);
      expect(h.playback.selectedIds, ['main', 's1']);
      expect(find.text('2 items selected'), findsWidgets);
      expect(said, contains('2 items selected'));
      await t.tap(find.byWidgetPredicate((w) => w.key is ValueKey && '${(w.key! as ValueKey).value}'.startsWith('edit-multi-end-')));
      await t.pumpAndSettle();
      await t.tap(find.text('stop to black').last);
      await t.pumpAndSettle();
      final e = ed.applied.last as EditItems;
      expect(e.changes, {
        'main': {'end_action': 'black'},
        's1': {'end_action': 'black'},
      });
      expect(find.text('At the end: stop to black, for 2 films. Ctrl+Z undoes it.'), findsOneWidget);
      await _key(t, LogicalKeyboardKey.keyZ, mods: [LogicalKeyboardKey.controlLeft]);
      expect([for (final it in ed.show.items) it.endAction], [for (final it in _show.items) it.endAction]);

      await _key(t, LogicalKeyboardKey.keyA, mods: [LogicalKeyboardKey.controlLeft]);
      expect(h.playback.selectedIds, hasLength(5));
      // The first Esc leaves the drop-down that has the keys (as in a kit panel), the second ends
      // the multi-selection.
      await _key(t, LogicalKeyboardKey.escape);
      await _key(t, LogicalKeyboardKey.escape);
      expect(h.playback.multiSelected, isFalse);

      // Ctrl let go before the double-click wait is over: still a Ctrl+click.
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.tap(find.text('Short 2: Olive Trees'));
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pump(kDoubleTapTimeout * 2);
      expect(h.playback.selectedIds, ['main', 's2']);
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.tap(find.text('Closing words'));
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.pump(kDoubleTapTimeout * 2);
      expect(h.playback.selectedIds, ['s2', 'close'], reason: 'from the anchor (the last Ctrl+click)');
      await _key(t, LogicalKeyboardKey.arrowUp);
      expect(h.playback.multiSelected, isFalse);
    });

    testWidgets('an intermission among them keeps its own end', (t) async {
      final show = splitShow();
      final ed = FakeEditor(show);
      final h = await _pump(t, _idle(show), ed);
      await _shiftDown(t, h);
      await _shiftDown(t, h);
      expect(h.playback.selectedIds, ['main', 'main-intermission', 'main-part2']);
      expect(find.text('The intermission among them keeps its own end (GO or by itself).'), findsOneWidget);
      await t.tap(find.byWidgetPredicate((w) => w.key is ValueKey && '${(w.key! as ValueKey).value}'.startsWith('edit-multi-end-')));
      await t.pumpAndSettle();
      await t.tap(find.text('the holding picture').last);
      await t.pumpAndSettle();
      expect((ed.applied.last as EditItems).changes.keys, ['main', 'main-part2']);
    });

    testWidgets('Auto-play all: the panel\'s button and the Show file menu; Ctrl+Z undoes it', (t) async {
      final said = _listen(t);
      final ed = FakeEditor(_show);
      await _pump(t, _idle(), ed);
      await _tab(t, 'playback');
      await t.tap(find.byKey(const Key('edit-auto-play')));
      await t.pumpAndSettle();
      expect((ed.applied.last as EditItems).changes.keys, ['opening', 'main', 's2']);
      expect([for (final it in ed.show.items) it.endAction.json], ['next', 'next', 'next', 'next', 'black']);
      expect(said.last, startsWith('Auto-play all: 3 films now go on to the next item. The last item keeps its own end.'));
      await _key(t, LogicalKeyboardKey.keyZ, mods: [LogicalKeyboardKey.controlLeft]);
      expect([for (final it in ed.show.items) it.endAction], [for (final it in _show.items) it.endAction]);
      await t.tap(find.byKey(const Key('show-menu')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('show-menu-auto-play')));
      await t.pumpAndSettle();
      expect(ed.show.items.first.endAction, EndAction.next);
      await t.tap(find.byKey(const Key('edit-auto-play')));
      await t.pumpAndSettle();
      expect(find.text('Auto-play all: every film already goes on to the next (the last item keeps its own).'), findsOneWidget);
    });
  });

  group('parts and intermissions', () {
    testWidgets('a part: its overlap; the sound for every part in one write; JOIN PARTS', (t) async {
      final show = splitShow();
      final ed = FakeEditor(show);
      final h = await _pump(t, withShow(idleState(), show).copyWithSelected(3), ed);
      expect(find.text('Inspector: The River Remembers - Part 2/2'), findsOneWidget);
      await _tab(t, 'playback');
      expect(_fieldText(t, 'overlap'), '5');
      await _type(t, 'overlap', '3');
      expect(ed.show.items[3].inS, 2997);
      expect(_fieldText(t, 'overlap'), '3');
      await _tab(t, 'film');
      await _type(t, 'aid', '2');
      final e = ed.applied.last as EditItems;
      expect(e.changes, {
        'main-part2': {'aid': 2},
        'main': {'aid': 2},
      });
      // This part alone.
      await _tap(t, find.byKey(const Key('edit-all-parts')));
      await _type(t, 'fps', '25');
      expect((ed.applied.last as EditItem).changes, {'fps': 25});
      await _tab(t, 'playback');
      await _type(t, 'overlap', '99');
      expect(t.widget<TextField>(_field('overlap')).decoration!.errorText, 'The overlap is 0 to 60 s.');
      // Part 1: JOIN PARTS.
      await h.push(t, withShow(idleState(), ed.show).copyWithSelected(1));
      await t.pumpAndSettle();
      expect(_field('overlap'), findsNothing, reason: 'part 1 has no overlap');
      await _tap(t, find.byKey(const Key('edit-join')));
      expect(ed.applied.last, isA<JoinParts>());
    });

    testWidgets('an intermission: its title, length (checked), GO or by itself, house music', (t) async {
      final show = splitShow().copyWith(baseDir: r'D:\shows');
      final ed = FakeEditor(show);
      await _pump(t, withShow(idleState(), show).copyWithSelected(2), ed);
      expect(_fieldText(t, 'minutes'), '15');
      await _type(t, 'minutes', '0');
      expect(t.widget<TextField>(_field('minutes')).decoration!.errorText, 'a number of minutes, 1..120');
      await _type(t, 'minutes', '20');
      expect(ed.show.items[2].intermission!.lengthS, 1200);
      await _tap(t, find.descendant(of: find.byKey(const Key('edit-intermission-end')), matching: find.text('Starts by itself')));
      expect(ed.show.items[2].intermission!.end, IntermissionEnd.auto);
      ed.picks = [r'D:\shows\music\foyer.mp3'];
      await _tap(t, find.byKey(const Key('edit-music-choose')));
      expect(ed.show.items[2].intermission!.music, 'music/foyer.mp3');
      await _type(t, 'music_volume', '40');
      expect(ed.show.items[2].intermission!.musicVolume, 40);
      await _tap(t, find.byKey(const Key('edit-music-clear')));
      expect(ed.show.items[2].intermission!.music, isNull);
    });
  });

  group('goldens', () {
    for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
      testWidgets('${prefix}edit_multi: three items selected in Setup', (t) async {
        final show = splitShow(lang: lang == LanguageChoice.el ? 'el' : 'en');
        final ed = FakeEditor(show);
        final h = await _pump(t, _idle(show), ed, language: lang);
        await _shiftDown(t, h);
        await _shiftDown(t, h);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${prefix}edit_multi.png'));
      });
    }
  });
}

extension on PlayerState {
  /// The same state with item [i] selected.
  PlayerState copyWithSelected(int i) =>
      PlayerState(engine: engine, show: show, showPath: showPath, output: output, selected: i, lead: lead);
}
