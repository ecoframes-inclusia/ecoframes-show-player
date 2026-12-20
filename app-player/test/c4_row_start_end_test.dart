// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.56.8 (a request of 2026-11-19 "add the how does it start and what happened at the end of the film for
/// easy access"; his cards "On the playlist row" and "Tonight, 0.56.8 by 10:00"): each row's start words and end words
/// are buttons with a small menu right there (the start's time box when a time is needed), the same two entries in the
/// right-click menu, keyboard reachable (Tab, Enter, the arrows, Esc), EN and EL; every change one EditItem through the
/// editor (Ctrl+Z undoes it), under the editor's rules; the film on the projector keeps its start, its end may change.
library;

import 'package:ecoframes_show_player/src/features/playlist/item_actions.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

String _text(WidgetTester t, String key) {
  final w = t.widget<Text>(find.byKey(Key(key)));
  return w.data ?? w.textSpan!.toPlainText();
}

String _message(WidgetTester t) {
  final w = find.byKey(const Key('message'));
  return w.evaluate().isEmpty ? '' : (t.widget<Text>(w).data ?? '');
}

Future<void> _key(WidgetTester t, LogicalKeyboardKey k, {bool shift = false, bool control = false}) async {
  if (control) await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await t.sendKeyEvent(k);
  if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (control) await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await t.pumpAndSettle();
}

/// A click on the row's start words (they begin the row's line).
Future<void> _startWords(WidgetTester t, String id) async {
  final f = find.byKey(Key('row-line-$id'));
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tapAt(t.getTopLeft(f) + const Offset(8, 6));
  await t.pumpAndSettle();
}

/// A click on the row's end words (on the words themselves).
Future<void> _endWords(WidgetTester t, String id) async {
  final f = find.byKey(Key('row-after-$id'));
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tapOnText(find.textRange.ofSubstring(_text(t, 'row-after-$id'), descendentOf: f));
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, String key) async {
  await t.tap(find.byKey(Key(key)));
  await t.pumpAndSettle();
}

/// The key of the menu entry (or row button) that has the keyboard focus.
String? _focused() {
  String? out;
  final c = FocusManager.instance.primaryFocus?.context;
  if (c == null) return null;
  bool look(Element e) {
    final k = e.widget.key;
    if (k is ValueKey<String> && (k.value.startsWith('row-start-') || k.value.startsWith('row-end-'))) {
      out = k.value;
      return false;
    }
    return true;
  }

  if (look(c as Element)) c.visitAncestorElements(look);
  return out;
}

FocusNode _node(WidgetTester t, String key) => t.widget<Focus>(find.byKey(Key(key))).focusNode!;

void main() {
  group('how it starts, from the row', () {
    testWidgets('By hand -> At a time, waits for GO (the time box) -> By itself -> the time changed -> By hand; Ctrl+Z; the show file',
        (t) async {
      final ed = FakeEditor(demoShow);
      await pumpScreen(t, idleState(), editor: ed, size: const Size(1920, 1080));
      expect(_text(t, 'row-line-main'), startsWith('By hand (GO)'));
      await _startWords(t, 'main');
      // the three choices, the current one ticked
      for (final c in ['byHand', 'goAtTime', 'byItself']) {
        expect(find.byKey(Key('row-start-$c')), findsOneWidget, reason: c);
      }
      expect(t.widget<CheckedPopupMenuItem<Object?>>(find.byKey(const Key('row-start-byHand'))).checked, isTrue);
      expect(find.byKey(const Key('row-start-time')), findsNothing, reason: 'no time yet');
      await _tap(t, 'row-start-goAtTime');
      // the time box: the choice needs a time; a wrong one is said, the box stays
      expect(find.byKey(const Key('row-time-box')), findsOneWidget);
      await t.enterText(find.byKey(const Key('row-time-field')), '19.5x');
      await _tap(t, 'row-time-save');
      expect(find.text('Write the time like 22:00'), findsOneWidget);
      expect(ed.applied, isEmpty);
      await t.enterText(find.byKey(const Key('row-time-field')), '1955');
      await _tap(t, 'row-time-save');
      expect(find.byKey(const Key('row-time-box')), findsNothing);
      final e1 = ed.applied.single as EditItem;
      expect(e1.id, 'main');
      expect(e1.changes['start_at'], '19:55');
      expect(e1.changes['start_mode'], isNot('auto'));
      expect(ed.show.items[1].startAt, const ClockTime(19, 55), reason: 'the show file');
      expect(ed.show.items[1].startMode, StartMode.go);
      expect(_text(t, 'row-line-main'), startsWith('At 19:55 it waits for GO'));
      expect(_message(t), 'The River Remembers: At 19:55 it waits for GO. Ctrl+Z undoes it.');
      // By itself: the time kept, no box
      await _startWords(t, 'main');
      expect(t.widget<CheckedPopupMenuItem<Object?>>(find.byKey(const Key('row-start-goAtTime'))).checked, isTrue);
      await _tap(t, 'row-start-byItself');
      expect(find.byKey(const Key('row-time-box')), findsNothing);
      expect((ed.applied.last as EditItem).changes, {'start_mode': 'auto'});
      expect(_text(t, 'row-line-main'), startsWith('Starts by itself at 19:55'));
      // the time changed (the box with the time in it); Cancel changes nothing
      await _startWords(t, 'main');
      await _tap(t, 'row-start-time');
      expect(t.widget<TextField>(find.byKey(const Key('row-time-field'))).controller!.text, '19:55');
      await _tap(t, 'row-time-cancel');
      expect(ed.applied, hasLength(2));
      await _startWords(t, 'main');
      await _tap(t, 'row-start-time');
      await t.enterText(find.byKey(const Key('row-time-field')), '22.10');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect((ed.applied.last as EditItem).changes, {'start_at': '22:10'});
      expect(_text(t, 'row-line-main'), startsWith('Starts by itself at 22:10'));
      // By hand: the time goes
      await _startWords(t, 'main');
      await _tap(t, 'row-start-byHand');
      expect((ed.applied.last as EditItem).changes.containsKey('start_at'), isTrue);
      expect(ed.show.items[1].startAt, isNull);
      expect(_text(t, 'row-line-main'), startsWith('By hand (GO)'));
      // Ctrl+Z: the timed start back
      await _key(t, LogicalKeyboardKey.keyZ, control: true);
      expect(ed.show.items[1].startAt, const ClockTime(22, 10));
      expect(ed.show.items[1].startMode, StartMode.auto);
      expect(_text(t, 'row-line-main'), startsWith('Starts by itself at 22:10'));
    });

    testWidgets('after the previous film: shown as it is, the hint opens the previous film\'s end menu', (t) async {
      final ed = FakeEditor(demoShow);
      await pumpScreen(t, idleState(), editor: ed, size: const Size(1920, 1080));
      expect(_text(t, 'row-line-s2'), startsWith('After the previous film'));
      await _startWords(t, 's2');
      expect(find.text('It starts when Short 1: Salt ends: change the end of Short 1: Salt...'), findsOneWidget);
      for (final c in ['byHand', 'goAtTime', 'byItself']) {
        expect(t.widget<CheckedPopupMenuItem<Object?>>(find.byKey(Key('row-start-$c'))).checked, isFalse, reason: '$c: none ticked');
      }
      await _tap(t, 'row-start-previous');
      expect(t.widget<CheckedPopupMenuItem<Object?>>(find.byKey(const Key('row-end-next'))).checked, isTrue, reason: "Short 1's end menu");
      await _tap(t, 'row-end-holding');
      final e = ed.applied.single as EditItem;
      expect(e.id, 's1');
      expect(e.changes, {'end_action': 'holding'});
      expect(_text(t, 'row-line-s2'), startsWith('By hand (GO)'));
    });

    testWidgets('the film on the projector: its start stays (the menu says why), its end may change', (t) async {
      final ed = FakeEditor(demoShow);
      await pumpScreen(t, playingState(), editor: ed, size: const Size(1920, 1080));
      await _startWords(t, 'main');
      expect(find.text('OUTPUT LOCKED: on the projector, its start cannot change until it stops (its end can)'), findsOneWidget);
      for (final c in ['byHand', 'goAtTime', 'byItself']) {
        expect(t.widget<CheckedPopupMenuItem<Object?>>(find.byKey(Key('row-start-$c'))).enabled, isFalse, reason: c);
      }
      await _key(t, LogicalKeyboardKey.escape);
      expect(find.byKey(const Key('row-start-byHand')), findsNothing, reason: 'Esc closes the menu');
      expect(ed.applied, isEmpty);
      await _endWords(t, 'main');
      await _tap(t, 'row-end-black');
      expect((ed.applied.single as EditItem).changes, {'end_action': 'black'});
      expect(_text(t, 'row-after-main'), 'then black');
    });

    testWidgets("the editor's refusal is said in the status line, nothing changes", (t) async {
      final ed = FakeEditor(demoShow)..rule = (e) => 'Not now: a test refusal.';
      await pumpScreen(t, idleState(), editor: ed, size: const Size(1920, 1080));
      await _endWords(t, 'main');
      await _tap(t, 'row-end-holding');
      expect(_message(t), 'Not now: a test refusal.');
      expect(ed.show.items[1].endAction, EndAction.cueNext);
      expect(_text(t, 'row-after-main'), 'then the next film gets ready');
    });

    testWidgets('no show file open: the words are plain words', (t) async {
      await pumpScreen(t, idleState(), size: const Size(1920, 1080));
      expect(find.byKey(const Key('row-start-button-main')), findsNothing);
      expect(find.byKey(const Key('row-end-button-main')), findsNothing);
      expect(t.widget<Text>(find.byKey(const Key('row-line-main'))).data, startsWith('By hand (GO)'));
    });
  });

  group('at the end, from the row', () {
    testWidgets('the five ends, each in the day plan\'s words; the row says the new end', (t) async {
      final ed = FakeEditor(demoShow);
      await pumpScreen(t, idleState(), editor: ed, size: const Size(1920, 1080));
      const words = {
        'holding': 'then the holding picture',
        'next': 'then the next film',
        'cue_next': 'then the next film gets ready',
        'black': 'then black',
        'hold': 'then the last frame stays',
      };
      expect(_text(t, 'row-after-main'), 'then the next film gets ready');
      for (final a in ['holding', 'next', 'black', 'hold', 'cue_next']) {
        await _endWords(t, 'main');
        for (final w in words.entries) {
          expect(t.widget<CheckedPopupMenuItem<Object?>>(find.byKey(Key('row-end-${w.key}'))).child, isA<Text>().having((x) => x.data, 'words', w.value));
        }
        await _tap(t, 'row-end-$a');
        expect((ed.applied.last as EditItem).changes, {'end_action': a});
        expect(_text(t, 'row-after-main'), words[a]);
        expect(_message(t), 'The River Remembers: ${words[a]}. Ctrl+Z undoes it.');
      }
      expect(ed.applied, hasLength(5));
      // the same end again: nothing written
      await _endWords(t, 'main');
      await _tap(t, 'row-end-cue_next');
      expect(ed.applied, hasLength(5));
    });

    testWidgets("an intermission's row: its own end (GO or by itself), from its words", (t) async {
      final show = demoShow.copyWith(items: [
        ...demoShow.items.take(2),
        ShowItem.intermissionItem(id: 'pause', config: const IntermissionConfig(lengthS: 600)),
        ...demoShow.items.skip(2),
      ]);
      final ed = FakeEditor(show);
      await pumpScreen(t, withShow(idleState(), show), editor: ed, size: const Size(1920, 1080));
      expect(_text(t, 'row-line-pause'), '10 min, then GO');
      await t.tapOnText(find.textRange.ofSubstring('then GO', descendentOf: find.byKey(const Key('row-line-pause'))));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('row-end-holding')), findsNothing, reason: "a film's ends are not an intermission's");
      expect(t.widget<CheckedPopupMenuItem<Object?>>(find.byKey(const Key('row-end-intermission-go'))).checked, isTrue);
      expect(t.widget<CheckedPopupMenuItem<Object?>>(find.byKey(const Key('row-end-intermission-auto'))).child,
          isA<Text>().having((x) => x.data, 'words', 'then the next film'));
      await _tap(t, 'row-end-intermission-auto');
      final e = ed.applied.single as EditItem;
      expect(e.id, 'pause');
      expect((e.changes['intermission']! as Map)['end'], 'auto');
      expect((e.changes['intermission']! as Map)['length_s'], 600, reason: 'the rest of the intermission kept');
      expect(_text(t, 'row-line-pause'), '10 min, then by itself');
    });
  });

  group('the right-click menu and the keyboard', () {
    testWidgets('How it starts... and At the end... in the right-click menu; an intermission has At the end... alone', (t) async {
      final show = demoShow.copyWith(items: [
        ...demoShow.items.take(2),
        ShowItem.intermissionItem(id: 'pause', config: const IntermissionConfig(lengthS: 600)),
        ...demoShow.items.skip(2),
      ]);
      final ed = FakeEditor(show);
      await pumpScreen(t, withShow(idleState(), show), editor: ed, size: const Size(1920, 1080));
      await t.tap(find.byKey(const Key('row-title-s1')), buttons: kSecondaryButton);
      await t.pumpAndSettle();
      expect(find.text('How it starts...'), findsOneWidget);
      expect(find.text('At the end...'), findsOneWidget);
      await _tap(t, 'item-menu-${ItemChoice.atEnd.name}');
      await _tap(t, 'row-end-black');
      expect((ed.applied.single as EditItem).changes, {'end_action': 'black'});
      await t.tap(find.byKey(const Key('row-title-s1')), buttons: kSecondaryButton);
      await t.pumpAndSettle();
      await _tap(t, 'item-menu-${ItemChoice.howStarts.name}');
      await _tap(t, 'row-start-byItself');
      await t.enterText(find.byKey(const Key('row-time-field')), '2300');
      await _tap(t, 'row-time-save');
      expect((ed.applied.last as EditItem).changes, {'start_at': '23:00', 'start_mode': 'auto'});
      await t.tap(find.byKey(const Key('poster-pause')), buttons: kSecondaryButton);
      await t.pumpAndSettle();
      expect(find.byKey(Key('item-menu-${ItemChoice.atEnd.name}')), findsOneWidget);
      expect(find.byKey(Key('item-menu-${ItemChoice.howStarts.name}')), findsNothing);
    });

    testWidgets('keyboard: Tab from the start words to the end words, Enter opens, the arrows choose, Enter takes it, Esc closes; '
        'Space keeps its meaning', (t) async {
      final ed = FakeEditor(demoShow);
      await pumpScreen(t, idleState(), editor: ed, size: const Size(1920, 1080));
      _node(t, 'row-start-button-main').requestFocus();
      await t.pumpAndSettle();
      expect(_focused(), 'row-start-button-main');
      await _key(t, LogicalKeyboardKey.tab);
      expect(_focused(), 'row-end-button-main', reason: 'Tab: the end words of the same row next');
      await _key(t, LogicalKeyboardKey.tab, shift: true);
      expect(_focused(), 'row-start-button-main');
      // Space never opens the menu (it stays GO)
      await _key(t, LogicalKeyboardKey.space);
      expect(find.byKey(const Key('row-start-byHand')), findsNothing);
      _node(t, 'row-start-button-main').requestFocus();
      await t.pumpAndSettle();
      await _key(t, LogicalKeyboardKey.enter);
      expect(find.byKey(const Key('row-start-byHand')), findsOneWidget, reason: 'Enter opens the menu');
      for (var i = 0; i < 6 && _focused() != 'row-start-goAtTime'; i++) {
        await _key(t, LogicalKeyboardKey.arrowDown);
      }
      expect(_focused(), 'row-start-goAtTime');
      await _key(t, LogicalKeyboardKey.enter);
      expect(find.byKey(const Key('row-time-box')), findsOneWidget);
      await t.enterText(find.byKey(const Key('row-time-field')), '2015');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect((ed.applied.single as EditItem).changes['start_at'], '20:15');
      // the end words: Enter opens, Esc closes, nothing changes
      _node(t, 'row-end-button-main').requestFocus();
      await t.pumpAndSettle();
      await _key(t, LogicalKeyboardKey.enter);
      expect(find.byKey(const Key('row-end-holding')), findsOneWidget);
      await _key(t, LogicalKeyboardKey.escape);
      expect(find.byKey(const Key('row-end-holding')), findsNothing);
      expect(ed.applied, hasLength(1));
      // screen readers: a button with its question
      expect(t.getSemantics(find.byKey(const Key('row-end-button-main'))),
          matchesSemantics(isButton: true, hasTapAction: true, label: 'What happens at the end? then the next film gets ready',
              hint: 'click or Enter: change it', isFocusable: true, isFocused: true, hasFocusAction: true));
    });

    testWidgets('Greek: the row\'s words, the menus and the right-click entries', (t) async {
      final ed = FakeEditor(demoShow);
      await pumpScreen(t, idleState(), editor: ed, language: LanguageChoice.el, size: const Size(1920, 1080));
      expect(_text(t, 'row-line-main'), startsWith('Με το χέρι (GO)'));
      await _startWords(t, 'main');
      expect(find.text('Σε μια ώρα, περιμένει το GO'), findsOneWidget);
      expect(find.text('Μόνη της σε μια ώρα'), findsOneWidget);
      await _tap(t, 'row-start-byItself');
      await t.enterText(find.byKey(const Key('row-time-field')), '2200');
      await _tap(t, 'row-time-save');
      expect(_text(t, 'row-line-main'), startsWith('Ξεκινά μόνη της στις 22:00'));
      expect(_message(t), 'The River Remembers: Ξεκινά μόνη της στις 22:00. Το Ctrl+Z το αναιρεί.');
      await _endWords(t, 'main');
      expect(t.widget<CheckedPopupMenuItem<Object?>>(find.byKey(const Key('row-end-holding'))).child,
          isA<Text>().having((x) => x.data, 'words', 'μετά η εικόνα αναμονής'));
      expect(t.widget<CheckedPopupMenuItem<Object?>>(find.byKey(const Key('row-end-hold'))).child,
          isA<Text>().having((x) => x.data, 'words', 'μετά μένει το τελευταίο καρέ'));
      await _key(t, LogicalKeyboardKey.escape);
      await t.tap(find.byKey(const Key('row-title-s1')), buttons: kSecondaryButton);
      await t.pumpAndSettle();
      expect(find.text('Πώς ξεκινά...'), findsOneWidget);
      expect(find.text('Στο τέλος...'), findsOneWidget);
    });
  });
}
