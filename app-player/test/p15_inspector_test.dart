// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, item 21; our choices of 2026-10-26 "as drawn"): ONE Inspector (the docked panel and the window
/// show the same content; a button moves it), the summary (the sentence, the Ready chip, the problems with links), the
/// sections in plain words, few choices as buttons with the playlist's words, easy time typing (2200, 22.00, 22:00,
/// 22:00:30; Write the time like 22:00), subtitles by language with Earlier / Later (0.1 s, Shift 1 s), Save always
/// pressable (a dot while changed; a wrong field: Save goes to it), the keys in a keyboard icon's tooltip, the
/// Technician's extras, several films selected. Goldens: the Inspector docked and as a window, EN and EL, Operator and
/// Technician, a film with a problem, the time error.
library;

import 'package:ecoframes_show_player/src/features/checks/checks_controller.dart';
import 'package:ecoframes_show_player/src/features/editor/inspector_switch.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

/// The main feature with two subtitle files: Greek at the bottom (+0.2 s), English at the top (-0.1 s, off).
final _show = subtitledState().show.copyWith(baseDir: r'D:\shows');

PlayerState _idle() => withShow(idleState(), _show);

String _text(WidgetTester t, String key) => t.widget<Text>(find.byKey(Key(key))).data ?? '';

Future<void> _key(WidgetTester t, LogicalKeyboardKey k, {bool shift = false, bool control = false}) async {
  if (control) await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await t.sendKeyEvent(k);
  if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (control) await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await t.pumpAndSettle();
}

/// The main feature's subtitles are not UTF-8: a failed check of the item.
ChecksController _problem() => ChecksController(results: [for (final r in sampleChecks) if (r.id == 'subs:main' || r.id == 'film:main') r]);

Future<Harness> _window(WidgetTester t,
    {FakeEditor? editor,
    LanguageChoice language = LanguageChoice.en,
    UserLevel level = UserLevel.operator,
    ChecksController? checks,
    Size size = const Size(1920, 1080)}) async {
  final h = await pumpScreen(t, _idle(),
      editor: editor ?? FakeEditor(_show), language: language, level: level, checks: checks, size: size, kitClock: fixedClock);
  await _key(t, LogicalKeyboardKey.keyE);
  expect(find.byKey(const Key('edit-film-window')), findsOneWidget);
  return h;
}

Future<void> _group(WidgetTester t, String id) async {
  await t.tap(find.byKey(Key('edit-film-group-$id')));
  await t.pumpAndSettle();
}

void main() {
  // (the Inspector as drawn is behind its off switch)
  setUp(() => inspectorAsDrawn = true);
  tearDown(() => inspectorAsDrawn = false);

  group('the window', () {
    testWidgets('the summary: one sentence of what this film will do, the Ready chip; the sections in plain words', (t) async {
      await _window(t);
      expect(_text(t, 'inspector-sentence'),
          'This film: by hand (GO) - its sound not read yet - Greek subtitles at the bottom, English at the top - then the next film gets ready');
      expect(_text(t, 'inspector-ready'), 'Not checked yet');
      final names = [
        for (final g in ['whatPlays', 'sound', 'subtitles', 'startEnd', 'beforeFilm', 'intermission'])
          t.widget<Text>(find.descendant(of: find.byKey(Key('edit-film-group-$g')), matching: find.byType(Text))).data,
      ];
      expect(names, ['What plays', 'Sound and languages', 'Subtitles', 'Start and end', 'Before the film', 'Intermission']);
      expect(find.byKey(const Key('edit-film-keys')), findsOneWidget, reason: 'the keys in a keyboard icon');
      expect(find.byKey(const Key('footer-hint')), findsNothing);
      expect(find.byKey(const Key('edit-fps')), findsNothing, reason: "the frame rate is the Technician's");
    });

    testWidgets('a film with a problem: listed in the summary, its link goes to its section', (t) async {
      await _window(t, checks: _problem());
      expect(_text(t, 'inspector-ready'), 'subtitles: to fix');
      await t.tap(find.byKey(const Key('inspector-goto-0')));
      await t.pumpAndSettle();
      expect(_text(t, 'edit-film-group-title'), 'Subtitles');
    });

    testWidgets('How does it start? buttons; easy time typing; when it gets ready; Save writes 22:00 and by itself', (t) async {
      final ed = FakeEditor(_show);
      await _window(t, editor: ed);
      await _group(t, 'startEnd');
      expect(find.byKey(const Key('edit-start')), findsNothing, reason: 'by hand: no time');
      await t.tap(find.byKey(const ValueKey('choice-StartChoice.byItself')));
      await t.pumpAndSettle();
      for (final typed in ['22.00', '22:00:30', '2200']) {
        await t.enterText(find.byKey(const Key('edit-start')), typed);
        await t.pump();
        expect(find.byKey(const Key('edit-gets-ready')), findsOneWidget, reason: typed);
      }
      expect(_text(t, 'edit-gets-ready'), 'It gets ready at 21:45, paused, behind the holding picture.');
      expect(find.byKey(const Key('edit-film-dirty')), findsOneWidget, reason: 'changed, not saved');
      // What happens at the end? as buttons with the playlist's words
      await t.tap(find.byKey(const ValueKey('choice-EndAction.black')));
      await t.pumpAndSettle();
      await _key(t, LogicalKeyboardKey.keyS, control: true);
      final e = ed.applied.single as EditItem;
      expect(e.changes, {'start_at': '22:00', 'start_mode': 'auto', 'end_action': 'black'});
    });

    testWidgets('the time error: Write the time like 22:00; Save stays pressable and goes to it', (t) async {
      final ed = FakeEditor(_show);
      await _window(t, editor: ed);
      await _group(t, 'startEnd');
      await t.tap(find.byKey(const ValueKey('choice-StartChoice.byItself')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('edit-start')), '25');
      await t.pump();
      await _group(t, 'whatPlays');
      expect(t.widget<FilledButton>(find.byKey(const Key('edit-film-save'))).onPressed, isNotNull, reason: 'Save is always pressable');
      await t.tap(find.byKey(const Key('edit-film-save')));
      await t.pumpAndSettle();
      expect(ed.applied, isEmpty);
      expect(_text(t, 'edit-film-group-title'), 'Start and end', reason: 'Save went to the wrong field');
      expect(find.text('Write the time like 22:00'), findsOneWidget);
      expect(find.textContaining('start_at'), findsNothing, reason: "never the file's key");
    });

    testWidgets('subtitles by language: Earlier / Later 0.1 s, Shift 1 s, the current shift', (t) async {
      final ed = FakeEditor(_show);
      await _window(t, editor: ed);
      await _group(t, 'subtitles');
      expect(_text(t, 'sub-lang-sub_bottom'), 'Bottom: Greek');
      expect(_text(t, 'sub-lang-sub_top'), 'Top: English');
      expect(_text(t, 'sub-shift-value-sub_bottom'), 'shift +0.2 s');
      await t.tap(find.byKey(const Key('sub-later-sub_bottom')));
      await t.pump();
      expect(_text(t, 'sub-shift-value-sub_bottom'), 'shift +0.3 s');
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.tap(find.byKey(const Key('sub-earlier-sub_bottom')));
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.pump();
      expect(_text(t, 'sub-shift-value-sub_bottom'), 'shift -0.7 s');
      expect(find.byKey(const Key('edit-sub_bottom-delay')), findsNothing, reason: "typed offsets are the Technician's");
      await _key(t, LogicalKeyboardKey.keyS, control: true);
      expect(ed.show.items[1].subBottom.delayS, -0.7);
    });

    testWidgets('the Technician level: the id, the frame rate, the track number, the typed offsets', (t) async {
      await _window(t, level: UserLevel.technician);
      expect(find.byKey(const Key('edit-fps')), findsOneWidget);
      await _group(t, 'sound');
      expect(find.byKey(const Key('edit-aid')), findsOneWidget);
      await _group(t, 'subtitles');
      expect(find.byKey(const Key('edit-sub_bottom-delay')), findsOneWidget);
      await _group(t, 'startEnd');
      expect(find.byKey(const ValueKey('choice-StartChoice.goAtTime')), findsOneWidget);
      expect(find.byKey(const ValueKey('choice-EndAction.hold')), findsOneWidget);
    });

    testWidgets('one Inspector: the window moves to the docked panel', (t) async {
      final h = await _window(t);
      await t.tap(find.byKey(const Key('inspector-to-panel')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('edit-film-window')), findsNothing);
      expect(h.workspace.state.inSight(PanelId.edit), isTrue);
      expect(find.byKey(const Key('inspector-summary')), findsOneWidget, reason: 'the same summary, docked');
    });
  });

  group('the docked panel', () {
    Future<Harness> docked(WidgetTester t, {FakeEditor? editor, LanguageChoice language = LanguageChoice.en, UserLevel level = UserLevel.operator, ChecksController? checks}) =>
        pumpScreen(t, _idle(),
            editor: editor ?? FakeEditor(_show),
            layout: NamedLayout.setup,
            language: language,
            level: level,
            checks: checks,
            size: const Size(1920, 1080),
            kitClock: fixedClock);

    testWidgets('the same summary and words; the tabs named in plain words; the button moves it to a window', (t) async {
      await docked(t);
      expect(find.byKey(const Key('inspector-summary')), findsOneWidget);
      expect(_text(t, 'inspector-sentence'), startsWith('This film: by hand (GO)'));
      expect(find.text('What plays'), findsOneWidget);
      expect(find.text('Start and end'), findsOneWidget);
      await t.tap(find.byKey(const Key('inspector-to-window')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('edit-film-window')), findsOneWidget);
    });

    testWidgets('By itself at a time: the time field takes the keys; 2200 is 22:00; a mistake in words', (t) async {
      final ed = FakeEditor(_show);
      await docked(t, editor: ed);
      await t.tap(find.byKey(const Key('edit-tab-playback')));
      await t.pumpAndSettle();
      // 0.50.0 (P16): a short panel has the choices in a menu (ChoiceMenu)
      if (find.byKey(const ValueKey('choice-StartChoice.byItself')).evaluate().isEmpty) {
        await t.tap(find.descendant(of: find.byKey(const Key('edit-start-mode')), matching: find.byKey(const Key('choice-menu'))));
        await t.pumpAndSettle();
      }
      await t.tap(find.byKey(const ValueKey('choice-StartChoice.byItself')).last);
      await t.pumpAndSettle();
      expect(ed.applied, isEmpty, reason: 'the time first');
      await t.enterText(find.byKey(const Key('edit-field-start_at')), '25');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(find.byKey(const Key('edit-field-start_at'))).decoration!.errorText, 'Write the time like 22:00');
      await t.enterText(find.byKey(const Key('edit-field-start_at')), '2200');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect((ed.applied.last as EditItem).changes, {'start_at': '22:00', 'start_mode': 'auto'});
    });

    testWidgets('subtitles: Later 0.1 s is saved at once', (t) async {
      final ed = FakeEditor(_show);
      await docked(t, editor: ed);
      await t.tap(find.byKey(const Key('edit-tab-subtitles')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const Key('sub-later-sub_bottom')));
      await t.tap(find.byKey(const Key('sub-later-sub_bottom')));
      await t.pumpAndSettle();
      expect(ed.show.items[1].subBottom.delayS, 0.3);
    });
  });

  // ---- goldens ------------------------------------------------------------------------------------------------------

  for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
    for (final (level, suffix) in [(UserLevel.operator, ''), (UserLevel.technician, '_tech')]) {
      testWidgets('golden ${prefix}inspector_window$suffix (a film with a problem)', (t) async {
        await _window(t, language: lang, level: level, checks: _problem());
        await _group(t, 'startEnd');
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/p15_${prefix}inspector_window$suffix.png'));
      });

      testWidgets('golden ${prefix}inspector_docked$suffix (a film with a problem)', (t) async {
        await pumpScreen(t, _idle(),
            editor: FakeEditor(_show),
            layout: NamedLayout.setup,
            language: lang,
            level: level,
            checks: _problem(),
            size: const Size(1920, 1080),
            kitClock: fixedClock);
        await t.tap(find.byKey(const Key('edit-tab-playback')));
        await t.pumpAndSettle();
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/p15_${prefix}inspector_docked$suffix.png'));
      });
    }

    testWidgets('golden ${prefix}inspector_time_error', (t) async {
      await _window(t, language: lang);
      await _group(t, 'startEnd');
      await t.tap(find.byKey(const ValueKey('choice-StartChoice.byItself')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('edit-start')), '25');
      await t.pump();
      await t.tap(find.byKey(const Key('edit-film-save')));
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/p15_${prefix}inspector_time_error.png'));
    });
  }
}
