// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.28.0 (P11t; our requests of 2026-10-06, the design notes of the player "Version 0.28.0 (P11t)"):
/// the playlist's per-film buttons moved into each item's right-click menu (nine entries at most, the
/// same order for every film; five for an intermission (0.56.8: At the end...); Shift+F10 and the menu key open it too);
/// PLAY NOW (Shift+Enter; in show mode while a film plays a second press within 2 s, or the menu's
/// question; logged); Play next; Remove without a question, Ctrl+Z puts it back; Show in folder;
/// Check film; the Edit film window in the Settings window's look (groups, reset per group, Save /
/// Cancel); the words in both languages; goldens of the menu and of the window.
library;

import 'dart:convert';
import 'dart:io';

import 'package:ecoframes_show_player/src/features/editor/edit_commands.dart';
import 'package:ecoframes_show_player/src/features/editor/film_tracks_dialog.dart';
import 'package:ecoframes_show_player/src/features/playlist/item_actions.dart';
import 'package:ecoframes_show_player/src/l10n/playlist_strings.dart';
import 'package:ecoframes_show_player/src/l10n/playlist_strings_el.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ecoframes_show_player/src/features/editor/inspector_switch.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

final _show = demoShow.copyWith(baseDir: r'D:\shows');

PlayerState _idle({int selected = 1}) => PlayerState(
      engine: readyEngine,
      show: _show,
      showPath: r'D:\shows\day1.show.json',
      output: Output.holding,
      selected: selected,
      lead: computeLead(_show.sync),
    );

PlayerState _playing({int selected = 1}) => PlayerState(
      engine: readyEngine,
      show: _show,
      showPath: r'D:\shows\day1.show.json',
      output: Output.film,
      itemIndex: 1,
      selected: selected,
      lastPlayed: 1,
      paused: false,
      position: 600,
      duration: 5760,
      rate: FrameRate.fps24,
      lead: computeLead(_show.sync),
      appliedLead: computeLead(_show.sync),
    );

/// The members a class declares at its top level (as l10n_test.dart's scan).
Set<String> _members(String source, String className) {
  final start = source.indexOf('class $className ');
  final body = source.substring(start);
  final end = body.indexOf('\n}\n');
  final out = <String>{};
  final re = RegExp(r'^  (?! |static|final|const|//|@)[A-Za-z_<>?,() ]+?\s(?:get\s+)?([a-zA-Z]\w*)\s*(?:\(|=>|\{)', multiLine: true);
  for (final m in re.allMatches(body.substring(0, end))) {
    out.add(m[1]!);
  }
  return out;
}

const _fixtures = 'packages/player_core/test/fixtures/tracks';

void main() {
  // 0.50.0 (P16): the Inspector as drawn is on by default; the Edit film window tests here keep the 0.48.0 editor (the
  // fallback, ECOFRAMES_INSPECTOR_AS_DRAWN=0); p15_inspector_test.dart tests the Inspector
  setUp(() => inspectorAsDrawn = false);
  tearDown(() => inspectorAsDrawn = true);

  Future<Harness> pump(WidgetTester t, PlayerState s,
          {FakeEditor? editor, bool showMode = false, LanguageChoice language = LanguageChoice.system, Size size = const Size(1440, 900)}) =>
      pumpScreen(t, s, editor: editor ?? FakeEditor(_show), showMode: showMode, language: language, size: size);

  Future<void> key(WidgetTester t, LogicalKeyboardKey k, {bool shift = false, bool control = false}) async {
    if (control) await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(k);
    if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    if (control) await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
  }

  Future<void> rightClick(WidgetTester t, String title) async {
    // (0.49.0, item 18: the rows are taller: the playlist row's title, brought into sight first)
    final row = find.byWidgetPredicate((w) => w is Text && w.data == title && '${w.key}'.contains('row-title-'));
    final f = row.evaluate().isNotEmpty ? row.first : find.text(title).first;
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f, buttons: kSecondaryButton);
    await t.pumpAndSettle();
  }

  Future<void> choose(WidgetTester t, ItemChoice c) async {
    await t.tap(find.byKey(Key('item-menu-${c.name}')));
    await t.pumpAndSettle();
  }

  String message(WidgetTester t) {
    final w = find.byKey(const Key('message'));
    return w.evaluate().isEmpty ? '' : (t.widget<Text>(w).data ?? '');
  }

  setUp(() => playNowClock = DateTime.now);

  group('the words', () {
    test('every member of PlaylistText has its Greek; every group a name and a hint in both', () {
      final en = _members(File('lib/src/l10n/playlist_strings.dart').readAsStringSync(), 'PlaylistText');
      final el = _members(File('lib/src/l10n/playlist_strings_el.dart').readAsStringSync(), 'PlaylistTextEl');
      expect(en.length, greaterThan(40));
      expect(en.difference(el), isEmpty, reason: 'members without Greek');
      for (final g in EditGroup.values) {
        expect(const PlaylistTextEl().groupName(g), isNot(const PlaylistText().groupName(g)));
        expect(const PlaylistTextEl().groupHint(g), isNot(const PlaylistText().groupHint(g)));
      }
    });

    // 0.45.1 (P12o): Spoken version... after Sound and subtitles... (the video team looked for it there): ten
    test('the menu is short: at most eleven entries, the same order for every film; five for an intermission', () {
      const film = ShowItem(id: 'f', film: 'f.mkv', title: 'F');
      final films = [for (final c in itemChoices(film)) ?c];
      expect(films, [
        // 0.50.0 (P16, item 23d): Sound and languages is the Inspector's section, no entry of its own
        ItemChoice.playNow, ItemChoice.playNext, ItemChoice.cue, ItemChoice.openViewer, //
        // 0.56.8 (our cards of 2026-11-19 "On the playlist row"): How it starts... and At the end...
        ItemChoice.howStarts, ItemChoice.atEnd, //
        ItemChoice.edit, ItemChoice.spoken, ItemChoice.checkFilm, ItemChoice.showInFolder, ItemChoice.remove,
      ]);
      expect(films.length, lessThanOrEqualTo(11));
      final pause = ShowItem.intermissionItem(id: 'i', config: const IntermissionConfig(lengthS: 600));
      expect([for (final c in itemChoices(pause)) ?c],
          [ItemChoice.playNow, ItemChoice.playNext, ItemChoice.atEnd, ItemChoice.edit, ItemChoice.remove]);
    });

    test('Shift+Enter and Shift+F10 are free in the key map (no other action, Enter stays Cue)', () async {
      final labels = <String, int>{};
      for (final s in ['Shift+Enter', 'Shift+F10', 'Enter']) {
        labels[s] = 0;
      }
      // (the key map's labels are what the F1 sheet shows; one action each)
      final sheet = File('lib/src/features/shortcuts/key_map.dart').readAsStringSync();
      expect(RegExp(r"'Shift\+Enter'").allMatches(sheet).length, 1);
      expect(RegExp(r"'Shift\+F10'").allMatches(sheet).length, 1);
      expect(sheet, contains("KeyBinding(PlayerAction.cueSelected, 'Enter'"));
      // The source viewer's Resolve keys (viewer_keys.dart) have no Shift+Enter or F10 of their own.
      final viewer = File('lib/src/features/shortcuts/viewer_keys.dart').readAsStringSync();
      expect(viewer, isNot(contains('f10')));
      expect(RegExp(r'enter[^\n]*shift: true').hasMatch(viewer), isFalse);
      expect(labels.length, 3);
    });
  });

  group('the playlist', () {
    testWidgets('above it only Add and Intermission (the whole show\'s); no per-film buttons or icons on the rows', (t) async {
      await pump(t, _idle());
      expect(find.byKey(const Key('playlist-addFilms')), findsOneWidget);
      expect(find.byKey(const Key('playlist-addIntermission')), findsOneWidget);
      for (final a in ['editItem', 'removeItem', 'moveUp', 'moveDown', 'joinParts']) {
        expect(find.byKey(Key('playlist-$a')), findsNothing, reason: a);
      }
      expect(find.byKey(const Key('source-open-main')), findsNothing);
    });

    testWidgets('a right-click: the item selected, its menu with the keys; Esc closes it; Shift+F10 opens it for the selection',
        (t) async {
      final h = await pump(t, _idle(selected: 0));
      await rightClick(t, 'Short 1: Salt');
      expect(h.commands.selected.last, 2, reason: 'the item selected first');
      // (0.37.0: Convert DCP… only on a DCP's item)
      for (final c in ItemChoice.values) {
        expect(find.byKey(Key('item-menu-${c.name}')), c == ItemChoice.convertDcp || c == ItemChoice.soundSubs ? findsNothing : findsOneWidget, reason: c.name);
      }
      expect(find.text('Shift+Enter'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      await key(t, LogicalKeyboardKey.escape);
      expect(find.byKey(const Key('item-menu-playNow')), findsNothing);
      await key(t, LogicalKeyboardKey.f10, shift: true);
      expect(find.byKey(const Key('item-menu-remove')), findsOneWidget);
    });

    testWidgets('an intermission\'s menu: Start now, Play next, Edit, Remove', (t) async {
      final show = _show.copyWith(items: [
        ..._show.items.take(2),
        ShowItem.intermissionItem(id: 'pause', config: const IntermissionConfig(lengthS: 600)),
        ..._show.items.skip(2),
      ]);
      await pump(t, withShow(_idle(), show), editor: FakeEditor(show));
      await t.tap(find.byKey(const Key('poster-pause')), buttons: kSecondaryButton);
      await t.pumpAndSettle();
      expect(find.text('Start now'), findsOneWidget);
      expect(find.byKey(const Key('item-menu-cue')), findsNothing);
      expect(find.byKey(const Key('item-menu-soundSubs')), findsNothing);
      expect(find.byKey(const Key('item-menu-remove')), findsOneWidget);
    });
  });

  group('PLAY NOW', () {
    testWidgets('Shift+Enter with nothing playing: the selected item at once; the status line says so', (t) async {
      final h = await pump(t, _idle(selected: 3));
      await key(t, LogicalKeyboardKey.enter, shift: true);
      expect(h.commands.playedNow, [3]);
      expect(h.commands.cued, isEmpty, reason: 'not Cue');
      expect(message(t), 'Play now: Short 2: Olive Trees');
    });

    testWidgets('show mode, a film playing: the first Shift+Enter only asks (logged); the second within 2 s plays', (t) async {
      final h = await pump(t, _playing(selected: 3), showMode: true);
      expect(h.showMode!.on, isTrue);
      var now = DateTime(2026, 10, 6, 21, 0, 0);
      playNowClock = () => now;
      await key(t, LogicalKeyboardKey.enter, shift: true);
      expect(h.commands.playedNow, isEmpty);
      expect(message(t), startsWith('Press Shift+Enter again within 2 s to play Short 2: Olive Trees now'));
      expect(h.commands.notes.single.$1, 'play_now_asked');
      expect(h.commands.notes.single.$2, containsPair('playing', 'main'));
      now = now.add(const Duration(milliseconds: 1500));
      await key(t, LogicalKeyboardKey.numpadEnter, shift: true);
      expect(h.commands.playedNow, [3]);
      expect(message(t), contains('it interrupted The River Remembers'));
      expect(message(t), contains('broadcast names stay as they are'), reason: 'U16: names change only between films');
    });

    testWidgets('show mode: a second press after 2 s asks again; another item asks again', (t) async {
      final h = await pump(t, _playing(selected: 3), showMode: true);
      var now = DateTime(2026, 10, 6, 21, 0, 0);
      playNowClock = () => now;
      await key(t, LogicalKeyboardKey.enter, shift: true);
      now = now.add(const Duration(milliseconds: 2100));
      await key(t, LogicalKeyboardKey.enter, shift: true);
      expect(h.commands.playedNow, isEmpty, reason: 'too late: it asks again');
      await h.push(t, _playing(selected: 2));
      now = now.add(const Duration(milliseconds: 300));
      await key(t, LogicalKeyboardKey.enter, shift: true);
      expect(h.commands.playedNow, isEmpty, reason: 'another item: asks for that one');
      expect(h.commands.notes.length, 3);
    });

    testWidgets('show mode: the menu asks once instead (Enter: yes); Esc: nothing happens', (t) async {
      final h = await pump(t, _playing(selected: 1), showMode: true);
      await rightClick(t, 'Short 1: Salt');
      await choose(t, ItemChoice.playNow);
      expect(find.text('Play this film now?'), findsOneWidget);
      await key(t, LogicalKeyboardKey.escape);
      expect(h.commands.playedNow, isEmpty);
      await rightClick(t, 'Short 1: Salt');
      await choose(t, ItemChoice.playNow);
      await key(t, LogicalKeyboardKey.enter);
      expect(h.commands.playedNow, [2]);
    });

    testWidgets('the loaded film itself: no question, it plays on', (t) async {
      final h = await pump(t, _playing(selected: 1), showMode: true);
      await key(t, LogicalKeyboardKey.enter, shift: true);
      expect(h.commands.playedNow, [1]);
    });

    testWidgets('a refusal is shown under the transport', (t) async {
      final h = await pump(t, _idle(selected: 3));
      h.commands.refuse = 'Film not found: s2.mkv';
      await key(t, LogicalKeyboardKey.enter, shift: true);
      expect(message(t), 'Film not found: s2.mkv');
    });
  });

  group('the other entries', () {
    testWidgets('Play next: after the film that plays; already next; the loaded film stays; Ctrl+Z puts it back', (t) async {
      final ed = FakeEditor(_show);
      await pump(t, _playing(selected: 3), editor: ed);
      await rightClick(t, 'Short 2: Olive Trees');
      await choose(t, ItemChoice.playNext);
      final mv = ed.applied.single as MoveItem;
      expect((mv.id, mv.to), ('s2', 2));
      expect([for (final i in ed.show.items) i.id], ['opening', 'main', 's2', 's1', 'close']);
      expect(message(t), 'Short 2: Olive Trees plays next, after The River Remembers');
      await rightClick(t, 'Short 2: Olive Trees');
      await choose(t, ItemChoice.playNext);
      expect(message(t), 'Short 2: Olive Trees is already next');
      await key(t, LogicalKeyboardKey.keyZ, control: true);
      expect(ed.applied.last, isA<MoveItem>().having((m) => (m.id, m.to), 'moved back', ('s2', 3)));
      expect([for (final i in ed.show.items) i.id], [for (final i in _show.items) i.id]);
      await rightClick(t, 'The River Remembers');
      expect(t.widget<PopupMenuItem<ItemChoice>>(find.byKey(const Key('item-menu-playNext'))).enabled, isFalse);
    });

    testWidgets('Remove: no question; the status line says Ctrl+Z puts it back, and it does', (t) async {
      final ed = FakeEditor(_show);
      await pump(t, _idle(selected: 0), editor: ed);
      await rightClick(t, 'Short 1: Salt');
      await choose(t, ItemChoice.remove);
      expect(find.byType(AlertDialog), findsNothing);
      expect((ed.applied.single as RemoveItem).id, 's1');
      expect(message(t), 'Removed Short 1: Salt. Ctrl+Z puts it back.');
      await key(t, LogicalKeyboardKey.keyZ, control: true);
      expect([for (final i in ed.show.items) i.id], [for (final i in _show.items) i.id]);
      // The Delete key does the same.
      await key(t, LogicalKeyboardKey.delete);
      expect(ed.applied.whereType<RemoveItem>().length, 2);
    });

    testWidgets('Show in folder: the film\'s file in File Explorer; a missing file is named', (t) async {
      final dir = Directory.systemTemp.createTempSync('p11t_reveal');
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}${Platform.pathSeparator}s1.mkv').writeAsStringSync('x');
      final show = demoShow.copyWith(baseDir: dir.path);
      final ed = FakeEditor(show);
      await pump(t, withShow(_idle(), show), editor: ed);
      await rightClick(t, 'Short 1: Salt');
      await choose(t, ItemChoice.showInFolder);
      expect(ed.revealed.single, endsWith('s1.mkv'));
      await rightClick(t, 'Short 2: Olive Trees');
      await choose(t, ItemChoice.showInFolder);
      expect(ed.revealed, hasLength(1));
      expect(message(t), startsWith('The film file is not there: '));
    });

    testWidgets('Check film: the film read (even while another plays), then its report; unread: why', (t) async {
      final rules = TrackRules.load('$_fixtures/rules.json');
      final fix = jsonDecode(File('$_fixtures/master_f1_full_8ch.json').readAsStringSync()) as Map<String, Object?>;
      final res = await t.runAsync(() => Recogniser(rules)
          .recognise(r'D:\shows\main.mkv', ProbeInfo.fromFfprobe(fix['ffprobe']! as Map<String, Object?>), sidecars: false));
      final m = MasterTracks.fromJson(fix['tracks_json']! as Map<String, Object?>, path: r'D:\shows\main.tracks.json');
      final ed = FakeEditor(_show)..filmProposals['s1.mkv'] = FilmTracksRead(buildProposal(r'D:\shows\s1.mkv', res!, rules, master: m, channels: 8), rules);
      await pump(t, _playing(selected: 1), editor: ed);
      await rightClick(t, 'Short 1: Salt');
      await choose(t, ItemChoice.checkFilm);
      expect(ed.tracksRead.last, (r'D:\shows\s1.mkv', true));
      expect(find.byType(FilmCheckDialog), findsOneWidget);
      await key(t, LogicalKeyboardKey.escape);
      await rightClick(t, 'Short 2: Olive Trees');
      await choose(t, ItemChoice.checkFilm);
      expect(message(t), 'Check film: the film could not be read (not in the test)');
    });

    testWidgets('Cue, Open in the viewer, Edit and Sound and subtitles from the menu', (t) async {
      // (0.49.0, item 18: the taller rows keep their place beside the opened viewer at 1920 x 1080)
      final h = await pump(t, _idle(selected: 0), size: const Size(1920, 1080));
      await rightClick(t, 'Short 1: Salt');
      await choose(t, ItemChoice.cue);
      expect(h.commands.cued.last, 2);
      await rightClick(t, 'Short 1: Salt');
      await choose(t, ItemChoice.openViewer);
      expect(h.sourceEngine.calls.where((c) => c.startsWith('open ')).last, allOf(startsWith('open s1 '), endsWith('s1.mkv')));
      await rightClick(t, 'Short 1: Salt');
      await choose(t, ItemChoice.edit);
      expect(find.byKey(const Key('edit-film-window')), findsOneWidget);
      await key(t, LogicalKeyboardKey.escape);
      // 0.50.0 (P16, item 23d): Sound and languages from the Inspector's section (the fallback editor's button)
      await rightClick(t, 'Short 1: Salt');
      await choose(t, ItemChoice.edit);
      await t.tap(find.byKey(const Key('edit-film-group-sound')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('edit-film-tracks')));
      await t.pumpAndSettle();
      expect(find.byType(FilmTracksDialog), findsOneWidget);
    });
  });

  group('the Edit film window', () {
    Future<void> open(WidgetTester t) async {
      await key(t, LogicalKeyboardKey.keyE);
      expect(find.byKey(const Key('edit-film-window')), findsOneWidget);
    }

    String groupTitle(WidgetTester t) => t.widget<Text>(find.byKey(const Key('edit-film-group-title'))).data!;

    testWidgets("the Settings window's structure: groups on the left, Film first with the title's field in focus", (t) async {
      await pump(t, _idle(selected: 2));
      await open(t);
      for (final g in EditGroup.values) {
        expect(find.byKey(Key('edit-film-group-${g.name}')), findsOneWidget);
      }
      expect(groupTitle(t), 'Film');
      expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TextField>()?.key, const Key('edit-title'));
      for (final k in ['edit-film-reset', 'edit-film-cancel', 'edit-film-save', 'edit-film-groups']) {
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
      // Every field of the dialog before is in one group.
      final where = {
        EditGroup.film: ['edit-title', 'edit-film', 'edit-fps', 'edit-in', 'edit-out'],
        EditGroup.sound: ['edit-aid', 'edit-film-tracks'],
        EditGroup.subtitles: ['film-tracks-status', 'edit-sub_bottom-delay', 'edit-sub_top-delay'],
        EditGroup.playback: ['edit-start', 'edit-start-mode'],
        EditGroup.intermission: ['edit-fade-in', 'edit-fade-out', 'edit-add-intermission'],
      };
      for (final e in where.entries) {
        await t.tap(find.byKey(Key('edit-film-group-${e.key.name}')));
        await t.pumpAndSettle();
        for (final k in e.value) {
          expect(find.byKey(Key(k)), findsOneWidget, reason: '${e.key.name}: $k');
        }
      }
      expect(find.byType(DropdownButtonFormField<EndAction>), findsNothing, reason: 'on Playback only');
      await t.tap(find.byKey(const Key('edit-film-group-playback')));
      await t.pumpAndSettle();
      expect(find.byType(DropdownButtonFormField<EndAction>), findsOneWidget);
    });

    testWidgets('Up and Down in the group list; a change marks its group; Reset gives the group what a new film has; Ctrl+S saves',
        (t) async {
      final ed = FakeEditor(_show);
      await pump(t, _idle(selected: 2), editor: ed);
      await open(t);
      await t.enterText(find.byKey(const Key('edit-title')), 'Salt (short)');
      await t.pump();
      expect(find.descendant(of: find.byKey(const Key('edit-film-group-film')), matching: find.byType(Tooltip)), findsOneWidget,
          reason: 'the changed dot');
      await t.tap(find.byKey(const Key('edit-film-group-film')));
      await t.pumpAndSettle();
      await key(t, LogicalKeyboardKey.arrowDown);
      expect(groupTitle(t), 'Sound');
      await key(t, LogicalKeyboardKey.arrowDown);
      await key(t, LogicalKeyboardKey.arrowDown);
      expect(groupTitle(t), 'Playback');
      // s1 ends with "next"; a new film has the holding picture (Settings > Playing films's default).
      await t.tap(find.byKey(const Key('edit-film-reset')));
      await t.pumpAndSettle();
      await key(t, LogicalKeyboardKey.keyS, control: true);
      final e = ed.applied.single as EditItem;
      expect(e.id, 's1');
      expect(e.changes, {'title': 'Salt (short)', 'end_action': 'holding'});
      expect(find.byKey(const Key('edit-film-window')), findsNothing);
    });

    testWidgets('Esc cancels: nothing written', (t) async {
      final ed = FakeEditor(_show);
      await pump(t, _idle(selected: 2), editor: ed);
      await open(t);
      await t.enterText(find.byKey(const Key('edit-title')), 'x');
      await key(t, LogicalKeyboardKey.escape);
      expect(ed.applied, isEmpty);
      expect(find.byKey(const Key('edit-film-window')), findsNothing);
    });

    testWidgets('Intermission: an intermission after this film at once (Ctrl+Z); not while there are changes', (t) async {
      final ed = FakeEditor(_show);
      await pump(t, _idle(selected: 2), editor: ed);
      await open(t);
      await t.tap(find.byKey(const Key('edit-film-group-intermission')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('edit-not-a-part')), findsOneWidget);
      expect(find.byKey(const Key('edit-join-next')), findsNothing);
      await t.enterText(find.byKey(const Key('edit-fade-in')), '2');
      await t.pump();
      expect(t.widget<OutlinedButton>(find.byKey(const Key('edit-add-intermission'))).onPressed, isNull);
      await t.enterText(find.byKey(const Key('edit-fade-in')), '');
      await t.pump();
      await t.tap(find.byKey(const Key('edit-add-intermission')));
      await t.pumpAndSettle();
      expect(ed.applied.last.kind, 'add_intermission');
      expect(find.byKey(const Key('edit-film-window')), findsOneWidget, reason: 'the window stays');
    });
  });

  group('goldens', () {
    Future<void> shot(WidgetTester t, String name) async {
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
    }

    final desktop = TargetPlatformVariant.only(TargetPlatform.windows);

    testWidgets('the right-click menu of a film', (t) async {
      await pump(t, _playing(selected: 1));
      await rightClick(t, 'Short 1: Salt');
      await shot(t, 'playlist_menu');
    }, tags: ['golden'], variant: desktop);

    testWidgets('the right-click menu in Greek', (t) async {
      await pump(t, _playing(selected: 1), language: LanguageChoice.el);
      await rightClick(t, 'Short 1: Salt');
      await shot(t, 'el_playlist_menu');
    }, tags: ['golden'], variant: desktop);

    testWidgets('the Edit film window: Playback', (t) async {
      await pump(t, _idle(selected: 2));
      await key(t, LogicalKeyboardKey.keyE);
      await t.tap(find.byKey(const Key('edit-film-group-playback')));
      await shot(t, 'edit_film_playback');
    }, tags: ['golden'], variant: desktop);

    testWidgets('the Edit film window in Greek: Intermission', (t) async {
      await pump(t, _idle(selected: 2), language: LanguageChoice.el);
      await key(t, LogicalKeyboardKey.keyE);
      await t.tap(find.byKey(const Key('edit-film-group-intermission')));
      await shot(t, 'el_edit_film_intermission');
    }, tags: ['golden'], variant: desktop);

    testWidgets('show mode: the status line after the first Shift+Enter', (t) async {
      await pump(t, _playing(selected: 3), showMode: true);
      await key(t, LogicalKeyboardKey.enter, shift: true);
      await shot(t, 'play_now_again');
    }, tags: ['golden'], variant: desktop);
  });
}
