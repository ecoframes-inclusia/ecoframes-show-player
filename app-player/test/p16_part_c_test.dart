// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.50.0 (P16, our usability round part C, spec item 23 a-f): the words (every member in Greek), undo and redo
/// for every change to the show (the steps named, Ctrl+Y, the Edit menu, a removal's note with Undo), the keys sheet
/// and the text size, the Settings search, the first start, adding films and the menus in plain words.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ecoframes_show_player/src/app/scope.dart';
import 'package:ecoframes_show_player/src/features/editor/edit_commands.dart' show FilmTracksRead;
import 'package:ecoframes_show_player/src/features/playlist/added_films.dart';
import 'package:ecoframes_show_player/src/features/playlist/film_checks.dart';
import 'package:ecoframes_show_player/src/l10n/strings_el.dart' show stringsFor;
import 'package:ecoframes_show_player/src/features/safety/confirm.dart' show keyRows, keysSheetHtml;
import 'package:ecoframes_show_player/src/l10n/part_c_strings.dart' show FirstStep;
import 'package:ecoframes_show_player/src/l10n/strings.dart';
import 'package:ecoframes_show_player/src/ui/buttons.dart' show SkinButton;
import 'package:ecoframes_show_player/src/ui/chips.dart' show Tone;
import 'package:ecoframes_show_player/src/workspace/workspace.dart' show LanguageChoice, UserLevel;
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

Set<String> _members(String source, String className) {
  final start = source.indexOf('class $className ');
  final body = source.substring(start);
  final end = body.indexOf('\n}\n');
  final re = RegExp(r'^  (?! |static|final|const|//|@)[A-Za-z_<>?,() ]+?\s(?:get\s+)?([a-zA-Z]\w*)\s*(?:\(|=>|\{)', multiLine: true);
  return {for (final m in re.allMatches(body.substring(0, end < 0 ? body.length : end))) m[1]!};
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

AppScope _scope(WidgetTester t) => AppScope.of(t.element(find.byType(Scaffold).first));

List<String> _ids(FakeEditor ed) => [for (final i in ed.show.items) i.id];

void main() {
  test('every word of part C has its Greek', () {
    final en = _members(File('lib/src/l10n/part_c_strings.dart').readAsStringSync(), 'PartCText');
    final el = _members(File('lib/src/l10n/part_c_strings_el.dart').readAsStringSync(), 'PartCTextEl');
    expect(en.length, greaterThan(20));
    expect(en.difference(el), isEmpty);
  });

  group('undo and redo (item 23e)', () {
    testWidgets('Alt+Down is a named step: the Edit menu names it, Ctrl+Z puts it back, Ctrl+Y makes it again', (t) async {
      final ed = FakeEditor(demoShow);
      await pumpScreen(t, idleState(), editor: ed, size: const Size(1920, 1080));
      final before = _ids(ed);
      final sel = idleState().selected;
      await _key(t, LogicalKeyboardKey.arrowDown, mods: [LogicalKeyboardKey.altLeft]);
      expect(_ids(ed)[sel + 1], before[sel], reason: 'moved one down');
      final title = demoShow.items[sel].displayTitle;
      expect(_scope(t).source.undoTitle, 'Moved $title');
      await t.tap(find.byKey(const Key('edit-menu')));
      await t.pumpAndSettle();
      expect(find.text('Undo: Moved $title'), findsOneWidget);
      expect(find.text('Nothing to redo'), findsOneWidget);
      expect(find.textContaining("this laptop's settings"), findsOneWidget);
      await t.tap(find.byKey(const Key('edit-menu-undo')));
      await t.pumpAndSettle();
      expect(_ids(ed), before, reason: 'undone from the menu');
      await _key(t, LogicalKeyboardKey.keyY, mods: [LogicalKeyboardKey.controlLeft]);
      expect(_ids(ed)[sel + 1], before[sel], reason: 'Ctrl+Y made it again');
      await _key(t, LogicalKeyboardKey.keyZ, mods: [LogicalKeyboardKey.controlLeft]);
      expect(_ids(ed), before, reason: 'Ctrl+Z');
    });

    testWidgets('a remove never asks: a note says Removed X with Undo, which puts it back in its place', (t) async {
      final ed = FakeEditor(demoShow);
      await pumpScreen(t, idleState(), editor: ed, size: const Size(1920, 1080));
      final before = _ids(ed);
      // (the item idleState selects)
      final sel = idleState().selected;
      await _key(t, LogicalKeyboardKey.delete);
      expect(_ids(ed), isNot(contains(before[sel])));
      expect(find.byType(AlertDialog), findsNothing, reason: 'no question');
      expect(find.text('Removed ${demoShow.items[sel].displayTitle}'), findsOneWidget);
      await t.tap(find.text('Undo (Ctrl+Z)'));
      await t.pumpAndSettle();
      expect(_ids(ed), before);
    });
  });

  group('the keys sheet and the text size (item 23f)', () {
    testWidgets('F1: one page, grouped (the show first, Undo with Ctrl+Y, the text size); the page to print', (t) async {
      await pumpScreen(t, idleState(), size: const Size(1920, 1080));
      await _key(t, LogicalKeyboardKey.f1);
      expect(find.byKey(const Key('keys-sheet')), findsOneWidget);
      for (final h in ['THE SHOW', 'PLAYLIST AND SHOW FILE', 'SUBTITLES', 'UNDO', 'WORKSPACES AND WINDOWS', 'PANELS']) {
        expect(find.descendant(of: find.byKey(const Key('keys-sheet')), matching: find.text(h)), findsOneWidget, reason: h);
      }
      final sheet = find.byKey(const Key('keys-sheet'));
      expect(find.descendant(of: sheet, matching: find.text('Ctrl+Y / Ctrl+Shift+Z')), findsWidgets);
      expect(find.descendant(of: sheet, matching: find.text('Ctrl + / Ctrl -')), findsOneWidget);
      final rows = keyRows(_scope(t), const AppStrings());
      expect(rows.first.what, 'The show');
      final html = keysSheetHtml(rows, title: 'Keys', lang: 'en', caps: printCaps);
      expect(html, contains('<h2>UNDO</h2>'));
      expect(html, contains('<td class="k">B</td>'));
    });

    testWidgets('Ctrl + and Ctrl -: the whole app bigger or smaller, kept for this laptop; Ctrl+Shift+0: 100 %; never less room than 1366 x 768', (t) async {
      final h = await pumpScreen(t, idleState(), size: const Size(1920, 1080));
      // (the whole app zoomed: its room is the window's divided by the size)
      double scale() => 1920 / MediaQuery.of(t.element(find.byType(Scaffold).first)).size.width;
      expect(scale(), 1.0);
      await _key(t, LogicalKeyboardKey.equal, mods: [LogicalKeyboardKey.controlLeft]);
      await _key(t, LogicalKeyboardKey.equal, mods: [LogicalKeyboardKey.controlLeft]);
      expect(h.workspace.state.textScale, 1.2);
      expect(scale(), closeTo(1.2, 0.001));
      expect(h.workspace.state.toJson()['text_scale'], 1.2, reason: 'kept in workspace.json');
      expect(t.widget<Text>(find.byKey(const Key('message'))).data, 'Text size 120 %');
      await _key(t, LogicalKeyboardKey.minus, mods: [LogicalKeyboardKey.controlLeft]);
      expect(h.workspace.state.textScale, 1.1);
      await _key(t, LogicalKeyboardKey.digit0, mods: [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.shiftLeft]);
      expect(h.workspace.state.textScale, 1.0);
      expect(h.workspace.state.toJson().containsKey('text_scale'), isFalse);
      for (var i = 0; i < 8; i++) {
        await _key(t, LogicalKeyboardKey.equal, mods: [LogicalKeyboardKey.controlLeft]);
      }
      expect(h.workspace.state.textScale, 1.5, reason: 'the largest step chosen');
      expect(scale(), closeTo(1920 / 1366, 0.01), reason: 'held at the room of 1366 x 768');
      expect(t.widget<Text>(find.byKey(const Key('message'))).data, 'Text size 141 %: the largest this screen has room for');
      expect(t.takeException(), isNull);
    });
  });

  group('the menus in plain words (item 23d)', () {
    testWidgets("a film's menu: Play after this one, Get it ready (paused), Look at it in Preview, one Edit..., Remove from the show", (t) async {
      final ed = FakeEditor(demoShow);
      await pumpScreen(t, idleState(), editor: ed, size: const Size(1920, 1080));
      await t.tap(find.text(demoShow.items[2].displayTitle).first, buttons: kSecondaryButton);
      await t.pumpAndSettle();
      for (final w in ['Play now', 'Play after this one', 'Get it ready (paused)', 'Look at it in Preview', 'Edit...', 'Spoken version...', 'Check it again', 'Show in folder', 'Remove from the show']) {
        expect(find.text(w), findsOneWidget, reason: w);
      }
      expect(find.byKey(const Key('item-menu-soundSubs')), findsNothing, reason: "the Inspector's section");
    });

    testWidgets('the Show file menu: New show, Open..., Open recent (this laptop), Save, Save a copy..., Import, Print, each with its key', (t) async {
      final h = await pumpScreen(t, idleState(), size: const Size(1920, 1080));
      h.workspace.addRecentShow(r'E:\fest\day2.show.json');
      h.workspace.addRecentShow(r'E:\fest\day3.show.json');
      await t.tap(find.byKey(const Key('show-menu')));
      await t.pumpAndSettle();
      for (final w in ['New show', 'Open...', 'Open recent', 'day3.show.json', 'day2.show.json', 'Save: every change is saved at once', 'Save a copy...',
          'Import a programme... (CSV, Excel, calendar)', 'Print the run sheet... (PDF, CSV)', "The show's settings..."]) {
        expect(find.text(w), findsOneWidget, reason: w);
      }
      for (final k in ['Ctrl+N', 'Ctrl+O', 'Ctrl+Shift+S', 'Ctrl+E']) {
        expect(find.text(k), findsOneWidget, reason: k);
      }
      expect(h.workspace.state.recentShows.first, r'E:\fest\day3.show.json', reason: 'newest first');
      expect(find.text('day1.show.json'), findsNothing, reason: 'the show open now is not in its own list');
      expect(h.workspace.state.toJson()['recent_shows'], hasLength(greaterThanOrEqualTo(2)));
    });
  });

  group('Settings (item 23a, 23g)', () {
    Future<void> open(WidgetTester t) async {
      await _key(t, LogicalKeyboardKey.comma, mods: [LogicalKeyboardKey.controlLeft]);
      expect(find.byKey(const Key('settings-window')), findsOneWidget);
    }

    testWidgets('Operator: the everyday groups in plain words; the Technician groups only at that level, under their heading', (t) async {
      await pumpScreen(t, idleState(), editor: FakeEditor(demoShow), size: const Size(1920, 1080));
      await open(t);
      for (final g in ['general', 'guests', 'showDay', 'preShow', 'playback', 'keyboard']) {
        expect(find.byKey(Key('settings-group-$g')), findsOneWidget, reason: g);
      }
      for (final g in ['venues', 'projector', 'audio', 'kit', 'files']) {
        expect(find.byKey(Key('settings-group-$g')), findsNothing, reason: g);
      }
      expect(find.byKey(const Key('settings-prepare-laptop')), findsOneWidget, reason: '23g: Prepare this laptop in You and this laptop');
      await t.tap(find.byKey(const Key('settings-level-technician')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('settings-heading-venues')), findsOneWidget);
      expect(find.text('TECHNICIAN'), findsOneWidget);
      expect(find.byKey(const Key('settings-group-audio')), findsOneWidget);
    });

    testWidgets('the search finds sections in every group (a click opens it); Only what I changed', (t) async {
      await pumpScreen(t, idleState(), level: UserLevel.technician, editor: FakeEditor(demoShow), size: const Size(1920, 1080));
      await open(t);
      await t.enterText(find.byKey(const Key('settings-search')), 'pjlink');
      await t.pumpAndSettle();
      expect(find.byKey(const Key('settings-group-general')), findsOneWidget, reason: 'the open group stays');
      expect(find.byKey(const Key('settings-group-projector')), findsOneWidget);
      expect(find.byKey(const Key('settings-group-guests')), findsNothing);
      final hit = find.descendant(of: find.byKey(const Key('settings-found')), matching: find.byType(SkinButton)).first;
      await t.tap(hit);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('settings-pane-projector')), findsOneWidget);
      await t.enterText(find.byKey(const Key('settings-search')), 'nothing like this');
      await t.pumpAndSettle();
      expect(find.text('No setting matches.'), findsOneWidget);
      await t.enterText(find.byKey(const Key('settings-search')), '');
      await t.tap(find.byKey(const Key('settings-only-changed')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('settings-group-general')), findsOneWidget, reason: 'the level is not as it comes');
      expect(find.byKey(const Key('settings-group-guests')), findsNothing);
    });
  });

  group('adding films (item 23c)', () {
    Future<FilmTracksRead> master() async {
      const fixtures = 'packages/player_core/test/fixtures/tracks';
      final rules = TrackRules.load('$fixtures/rules.json');
      final fix = jsonDecode(File('$fixtures/master_f1_full_8ch.json').readAsStringSync()) as Map<String, Object?>;
      final res = await Recogniser(rules).recognise(r'D:\shows\main.mkv', ProbeInfo.fromFfprobe(fix['ffprobe']! as Map<String, Object?>), sidecars: false);
      final m = MasterTracks.fromJson(fix['tracks_json']! as Map<String, Object?>, path: r'D:\shows\main.tracks.json');
      return FilmTracksRead(buildProposal(r'D:\shows\main.mkv', res, rules, master: m, channels: 8, hall: 'ell'), rules);
    }

    testWidgets('the films just added: what was found, the subtitles, a language unsure with Check it; one still reading; closed', (t) async {
      final reads = <String, Completer<({FilmTracksRead read, CachedFilmRead? film})>>{};
      final fc = FilmChecks(FilmChecksHost(
        state: idleState,
        read: (path, {subFiles = const [], progress, cancel}) {
          progress?.call(0.4);
          return reads.putIfAbsent(fileName(path), Completer.new).future;
        },
      ));
      addTearDown(fc.dispose);
      final read = (await t.runAsync(master))!;
      read.proposal!.recognition!.audio[0].languageChoices = ['spa', 'por'];
      final items = demoShow.items.take(2).toList();
      fc.markAdded([for (final i in items) i.id], const []);
      fc.enqueue(items, demoShow.resolve);
      expect(fc.justAdded, [for (final i in items) i.id]);
      expect(reads.keys, [fileName(items[0].film)], reason: 'the first added is read first');
      await t.runAsync(() async {
        reads[fileName(items[0].film)]!.complete((read: read, film: null));
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      await pumpScreen(t, idleState(), filmChecks: fc, size: const Size(1920, 1080));
      expect(find.byKey(const Key('added-films')), findsOneWidget);
      expect(find.byKey(Key('added-found-${items[0].id}')), findsOneWidget);
      expect(find.textContaining('may be Spanish or Portuguese: check it'), findsOneWidget);
      expect(find.byKey(Key('added-check-${items[0].id}')), findsWidgets);
      expect(find.text('checking the languages... 40 %'), findsOneWidget, reason: 'the second, still read');
      await t.tap(find.byKey(const Key('added-films-close')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('added-films')), findsNothing);
      await t.runAsync(() async {
        reads[fileName(items[1].film)]?.complete((read: read, film: null));
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
    });

    test("the words: each unsure track named in the UI language; Greek too", () async {
      final read = await master();
      read.proposal!.recognition!.audio[0].languageChoices = ['spa', 'por', 'ita'];
      final w = addedFilmWords(const AppStrings(), read);
      expect(w.unsure.first, 'Track 1 may be Spanish, Portuguese or Italian: check it');
      expect(w.found, endsWith('found'));
      final el = addedFilmWords(stringsFor('el'), read);
      expect(el.unsure.first, startsWith('Το κομμάτι 1 μπορεί να είναι'));
    });

    test('the found chip: green only when a language was found (0 found: neutral, no sound: warning)', () async {
      final read = await master();
      final audio = read.proposal!.recognition!.audio;
      final known = audio.any((t) => t.language != null);
      expect(addedFilmWords(const AppStrings(), read).foundTone, known ? Tone.success : Tone.neutral);
      for (final t in audio) {
        t.language = null;
      }
      final none = addedFilmWords(const AppStrings(), read);
      expect((none.found, none.foundTone), ('0 languages found', Tone.neutral));
      audio.clear();
      expect(addedFilmWords(const AppStrings(), read).foundTone, Tone.warning);
    });
  });

  group('the first start (item 23b)', () {
    testWidgets('Help > First start: five steps, each skippable; the language at once; Finish records it', (t) async {
      final h = await pumpScreen(t, idleState(), editor: FakeEditor(demoShow), size: const Size(1920, 1080));
      await t.tap(find.byKey(const Key('help-menu')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('help-menu-first-start')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('first-start')), findsOneWidget);
      for (final st in FirstStep.values) {
        expect(find.byKey(Key('first-step-${st.name}')), findsOneWidget);
      }
      await t.tap(find.byKey(const Key('first-level-technician')));
      await t.pumpAndSettle();
      expect(h.workspace.state.userLevel, UserLevel.technician, reason: 'kept on this laptop at once');
      await t.tap(find.byKey(const Key('first-next')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('first-pane-inclusia')), findsOneWidget);
      await t.tap(find.byKey(const Key('first-rehearse')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('first-pane-screen')), findsOneWidget);
      expect(find.text('skipped'), findsOneWidget, reason: 'Inclusia skipped');
      await t.tap(find.byKey(const Key('first-no')));
      await t.pumpAndSettle();
      expect(find.textContaining('Choose another screen above'), findsOneWidget);
      await t.tap(find.byKey(const Key('first-skip-step')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('first-pane-sound')), findsOneWidget);
      await t.tap(find.byKey(const Key('first-yes')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('first-pane-guests')), findsOneWidget);
      await t.tap(find.byKey(const Key('first-next')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('first-start')), findsNothing);
      expect(h.workspace.state.tourDone, isTrue, reason: 'not again by itself');
    });
  });

  // ---- goldens (EN and EL; Operator and Technician where they differ) -----------------------------------------------

  for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
    testWidgets('golden ${prefix}p16_keys_sheet (F1, grouped)', (t) async {
      await pumpScreen(t, idleState(), language: lang, size: const Size(1920, 1080));
      await _key(t, LogicalKeyboardKey.f1);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/p16_${prefix}keys_sheet.png'));
    });

    testWidgets('golden ${prefix}p16_edit_menu (Undo with the step named)', (t) async {
      final ed = FakeEditor(demoShow);
      await pumpScreen(t, idleState(), editor: ed, language: lang, size: const Size(1920, 1080));
      await _key(t, LogicalKeyboardKey.arrowDown, mods: [LogicalKeyboardKey.altLeft]);
      await t.tap(find.byKey(const Key('edit-menu')));
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/p16_${prefix}edit_menu.png'));
    });

    testWidgets('golden ${prefix}p16_show_menu (Open recent, Save, Print)', (t) async {
      final h = await pumpScreen(t, idleState(), language: lang, size: const Size(1920, 1080));
      h.workspace.addRecentShow(r'E:\fest\day2.show.json');
      await t.tap(find.byKey(const Key('show-menu')));
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/p16_${prefix}show_menu.png'));
    });

    testWidgets('golden ${prefix}p16_removed_note (Removed X - Undo)', (t) async {
      await pumpScreen(t, idleState(), editor: FakeEditor(demoShow), language: lang, size: const Size(1920, 1080));
      await _key(t, LogicalKeyboardKey.delete);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/p16_${prefix}removed_note.png'));
    });

    for (final (level, suffix) in [(UserLevel.operator, ''), (UserLevel.technician, '_tech')]) {
      testWidgets('golden ${prefix}p16_settings$suffix (plain groups, the search)', (t) async {
        await pumpScreen(t, idleState(), level: level, editor: FakeEditor(demoShow), language: lang, size: const Size(1920, 1080));
        await _key(t, LogicalKeyboardKey.comma, mods: [LogicalKeyboardKey.controlLeft]);
        await t.enterText(find.byKey(const Key('settings-search')), lang == LanguageChoice.el ? 'προβολ' : 'project');
        await t.pumpAndSettle();
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/p16_${prefix}settings$suffix.png'));
      });
    }

    testWidgets('golden ${prefix}p16_first_start (step 1 and step 4)', (t) async {
      await pumpScreen(t, idleState(), editor: FakeEditor(demoShow), language: lang, size: const Size(1920, 1080));
      await t.tap(find.byKey(const Key('help-menu')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('help-menu-first-start')));
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/p16_${prefix}first_start_1.png'));
      await t.tap(find.byKey(const Key('first-step-sound')));
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/p16_${prefix}first_start_4.png'));
    });

    testWidgets('golden ${prefix}p16_added_films (one film checked with an unsure language, one still read)', (t) async {
      final reads = <String, Completer<({FilmTracksRead read, CachedFilmRead? film})>>{};
      final fc = FilmChecks(FilmChecksHost(
        state: idleState,
        read: (path, {subFiles = const [], progress, cancel}) {
          progress?.call(0.4);
          return reads.putIfAbsent(fileName(path), Completer.new).future;
        },
      ));
      addTearDown(fc.dispose);
      const fixtures = 'packages/player_core/test/fixtures/tracks';
      final read = (await t.runAsync(() async {
        final rules = TrackRules.load('$fixtures/rules.json');
        final fix = jsonDecode(File('$fixtures/master_f1_full_8ch.json').readAsStringSync()) as Map<String, Object?>;
        final res = await Recogniser(rules).recognise(r'D:\shows\main.mkv', ProbeInfo.fromFfprobe(fix['ffprobe']! as Map<String, Object?>), sidecars: false);
        final m = MasterTracks.fromJson(fix['tracks_json']! as Map<String, Object?>, path: r'D:\shows\main.tracks.json');
        return FilmTracksRead(buildProposal(r'D:\shows\main.mkv', res, rules, master: m, channels: 8, hall: 'ell'), rules);
      }))!;
      read.proposal!.recognition!.audio[0].languageChoices = ['spa', 'por'];
      final items = demoShow.items.take(2).toList();
      fc.markAdded([for (final i in items) i.id], const []);
      fc.enqueue(items, demoShow.resolve);
      await t.runAsync(() async {
        reads[fileName(items[0].film)]!.complete((read: read, film: null));
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      await pumpScreen(t, idleState(), filmChecks: fc, language: lang, size: const Size(1920, 1080));
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/p16_${prefix}added_films.png'));
      await t.runAsync(() async {
        reads[fileName(items[1].film)]?.complete((read: read, film: null));
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
    });

    testWidgets('golden ${prefix}p16_text_size_130 (the whole app at 130 %)', (t) async {
      await pumpScreen(t, playingState(), language: lang, size: const Size(1920, 1080));
      for (var i = 0; i < 3; i++) {
        await _key(t, LogicalKeyboardKey.equal, mods: [LogicalKeyboardKey.controlLeft]);
      }
      expect(t.takeException(), isNull);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/p16_${prefix}text_size_130.png'));
    });
  }
}
