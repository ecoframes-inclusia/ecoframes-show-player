// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The playlist editor on the screen (P3b): the add flow (Open dialog, drop), remove with its
/// question, moving, the item editor (problems by field as the operator types, only the changes
/// saved), the locked case, New show / Save as / Show settings, the keys and the F1 sheet. Goldens of
/// the editor dialogs and the playlist with its buttons (1440 x 900).
library;

import 'package:ecoframes_show_player/src/features/editor/edit_commands.dart';
import 'package:ecoframes_show_player/src/features/editor/editor_actions.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ecoframes_show_player/src/features/editor/inspector_switch.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

final _show = demoShow.copyWith(baseDir: r'D:\shows');

PlayerState _idle() => withShow(idleState(), _show);
PlayerState _playing() => withShow(playingState(), _show);

void main() {
  // 0.50.0 (P16): the Inspector as drawn is on by default; these tests keep the 0.48.0 editor, its fallback
  // (ECOFRAMES_INSPECTOR_AS_DRAWN=0); p15_inspector_test.dart tests the Inspector
  setUp(() => inspectorAsDrawn = false);
  tearDown(() => inspectorAsDrawn = true);

  Future<Harness> pump(WidgetTester t, PlayerState s,
          {FakeEditor? editor, LanguageChoice language = LanguageChoice.system, UserLevel level = UserLevel.operator}) =>
      pumpScreen(t, s, editor: editor ?? FakeEditor(_show), language: language, level: level);

  Future<void> key(WidgetTester t, LogicalKeyboardKey k, {bool alt = false, bool control = false, bool shift = false}) async {
    if (alt) await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    if (control) await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(k);
    if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    if (control) await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    if (alt) await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await t.pumpAndSettle();
  }

  group('adding films', () {
    testWidgets('Insert: the films picked in the Open dialog go after the selected item; the first is selected',
        (t) async {
      final ed = FakeEditor(_show)..picks = [r'D:\shows\films\New Film.mkv', r'E:\masters\b.flac'];
      final h = await pump(t, _idle(), editor: ed);
      expect(h.playback.state.selected, 1);
      await key(t, LogicalKeyboardKey.insert);
      expect(ed.picked, [PickKind.films]);
      final add = ed.applied.single as AddFilms;
      expect(add.files, ed.picks);
      expect(add.at, 2, reason: 'after the selected item');
      expect(h.commands.selected.last, 2);
      expect(ed.show.items.map((i) => i.id), ['opening', 'main', 'new-film', 'b', 's1', 's2', 'close']);
      expect(ed.show.items[2].film, 'films/New Film.mkv');
      expect(ed.show.items[3].film, 'E:/masters/b.flac');
      expect(ed.show.items[2].title, 'New Film');
      expect(ed.show.items[2].endAction, EndAction.holding);
      expect(find.text('Added 2 films'), findsOneWidget);
      expect(find.text('New Film'), findsOneWidget, reason: 'the playlist shows it');
    });

    testWidgets('the Add button and + do the same; nothing picked: nothing changes', (t) async {
      final ed = FakeEditor(_show);
      await pump(t, _idle(), editor: ed);
      await t.tap(find.byKey(const Key('playlist-addFilms')));
      await t.pumpAndSettle();
      expect(ed.picked, [PickKind.films]);
      expect(ed.applied, isEmpty);
      await key(t, LogicalKeyboardKey.numpadAdd);
      expect(ed.picked, hasLength(2));
    });

    testWidgets('dropped files: the films after the row they land on; other files named, not added', (t) async {
      final ed = FakeEditor(_show);
      await pump(t, _idle(), editor: ed);
      final ctx = t.element(find.text('PLAYLIST'));
      await addDroppedFiles(ctx, [r'D:\shows\x.mkv', r'D:\shows\notes.txt'], at: 4);
      await t.pumpAndSettle();
      final add = ed.applied.single as AddFilms;
      expect(add.files.single, endsWith('x.mkv'));
      expect(add.at, 4);
      expect(find.textContaining('Not added (not a film or sound file, or a folder): notes.txt'), findsOneWidget);
    });

    testWidgets('no show file open: the editor says so', (t) async {
      final s = idleState();
      final none = PlayerState(engine: s.engine, show: const Show(), lead: s.lead);
      final ed = FakeEditor(const Show());
      await pump(t, none, editor: ed);
      await key(t, LogicalKeyboardKey.insert);
      expect(ed.picked, isEmpty);
      expect(find.text('Open a show file (Ctrl+O) or make a new one (Ctrl+N) first.'), findsOneWidget);
    });
  });

  group('remove and move', () {
    // 0.28.0 (P11t): no question any more; Ctrl+Z puts it back.
    testWidgets('Delete removes at once; Ctrl+Z puts it back where it was', (t) async {
      final ed = FakeEditor(_show);
      await pump(t, _idle(), editor: ed);
      await key(t, LogicalKeyboardKey.delete);
      expect(find.byType(AlertDialog), findsNothing);
      expect((ed.applied.single as RemoveItem).id, 'main');
      expect(find.text('The River Remembers'), findsNothing);
      expect(find.text('Removed The River Remembers. Ctrl+Z puts it back.'), findsOneWidget);
      await key(t, LogicalKeyboardKey.keyZ, control: true);
      expect([for (final i in ed.show.items) i.id], [for (final i in _show.items) i.id]);
    });

    testWidgets('Alt+Up and Alt+Down move the selected item; the selection goes with it', (t) async {
      final ed = FakeEditor(_show);
      final h = await pump(t, _idle(), editor: ed);
      await key(t, LogicalKeyboardKey.arrowUp, alt: true);
      final m = ed.applied.single as MoveItem;
      expect((m.id, m.to), ('main', 0));
      expect(ed.show.items.first.id, 'main');
      expect(h.playback.state.selected, 0, reason: 'the engine keeps the selection on the item');
      expect(h.commands.selected, isEmpty, reason: 'Up/Down without Alt did not run');
      await key(t, LogicalKeyboardKey.arrowUp, alt: true);
      expect(ed.applied, hasLength(1), reason: 'the first item cannot move up');
    });

    testWidgets('locked: the film on the projector is not removed (the engine says why); it has no handle', (t) async {
      final ed = FakeEditor(_show)
        ..rule = (e) => e is RemoveItem && e.id == 'main'
            ? 'The River Remembers is on the projector: it cannot be removed. Stop it first (Ctrl+.).'
            : null;
      await pump(t, _playing(), editor: ed);
      await key(t, LogicalKeyboardKey.delete);
      expect(find.text('The River Remembers is on the projector: it cannot be removed. Stop it first (Ctrl+.).'),
          findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Drag to move The River Remembers')), findsNothing);
      expect(find.bySemanticsLabel(RegExp('Drag to move Short 1: Salt')), findsOneWidget);
    });
  });

  group('the item editor', () {
    testWidgets('E opens it; problems by field as the operator types; Ctrl+S saves only the changes', (t) async {
      final ed = FakeEditor(_show);
      final h = await pump(t, _idle(), editor: ed);
      await key(t, LogicalKeyboardKey.keyE);
      expect(find.text('Inspector: The River Remembers'), findsOneWidget);
      expect(find.textContaining('id main'), findsOneWidget);
      // 0.28.0 (P11t): the timed start is in the Playback group, the marks in Film.
      await t.tap(find.byKey(const Key('edit-film-group-playback')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('edit-start')), '25:00');
      await t.pump();
      // 0.49.0 (item 31, fix 10): the operator never sees the file's key under the field
      expect(find.text('Write the time as 21:07 (24 hours)'), findsOneWidget);
      expect(t.widget<FilledButton>(find.byKey(const Key('edit-film-save'))).onPressed, isNull);
      await t.enterText(find.byKey(const Key('edit-start')), '22:00');
      await t.tap(find.text('Starts by itself'));
      await t.tap(find.byKey(const Key('edit-film-group-film')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('edit-in')), '0:05');
      await t.enterText(find.byKey(const Key('edit-out')), '1:00');
      await t.pump();
      expect(find.textContaining('start_at:'), findsNothing);
      // B in a text field is text, never BLACKOUT.
      await t.tap(find.byKey(const Key('edit-title')));
      await key(t, LogicalKeyboardKey.keyB);
      expect(h.commands.performed, isNot(contains(PlayerAction.blackout)));
      await key(t, LogicalKeyboardKey.keyS, control: true);
      final e = ed.applied.single as EditItem;
      expect(e.id, 'main');
      expect(e.changes, {'start_at': '22:00', 'start_mode': 'auto', 'in_s': 5.0, 'out_s': 60.0});
      expect(find.text('Inspector: The River Remembers'), findsNothing);
      expect(find.text('Saved in the show file.'), findsOneWidget);
    });

    testWidgets('subtitles, tracks, end action, the film picked again; Esc closes without saving', (t) async {
      final ed = FakeEditor(_show)..picks = [r'D:\shows\subs\river.el.srt', r'D:\shows\subs\river.en.srt'];
      await pump(t, _idle(), editor: ed);
      await key(t, LogicalKeyboardKey.f2);
      // 0.28.0 (P11t): the Subtitles group.
      await t.tap(find.byKey(const Key('edit-film-group-subtitles')));
      await t.pumpAndSettle();
      await t.tap(find.text('Add subtitles...'));
      await t.pumpAndSettle();
      expect(find.text(r'D:\shows\subs\river.el.srt'), findsOneWidget);
      await t.ensureVisible(find.byKey(const ValueKey('edit-sub_top-2-0-none')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('edit-sub_top-2-0-none')));
      await t.pumpAndSettle();
      await t.tap(find.text('File 2: river.en.srt').last);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('edit-film-group-playback')));
      await t.pumpAndSettle();
      await t.tap(find.byType(DropdownButtonFormField<EndAction>));
      await t.pumpAndSettle();
      await t.tap(find.text('the next item starts').last);
      await t.pumpAndSettle();
      ed.picks = [r'D:\shows\films\main_v2.mkv'];
      await t.tap(find.byKey(const Key('edit-film-group-film')));
      await t.pumpAndSettle();
      await t.tap(find.text('Choose...'));
      await t.pumpAndSettle();
      expect(find.text(r'D:\shows\films\main_v2.mkv'), findsOneWidget);
      await t.tap(find.byKey(const Key('edit-film-save')));
      await t.pumpAndSettle();
      final e = ed.applied.single as EditItem;
      expect(e.changes['subtitles'], [r'D:\shows\subs\river.el.srt', r'D:\shows\subs\river.en.srt']);
      expect(e.changes['sub_bottom'], {'file': 0, 'delay_s': 0.0, 'on': true});
      expect(e.changes['sub_top'], {'file': 1, 'delay_s': 0.0, 'on': true});
      expect(e.changes['end_action'], 'next');
      expect(e.changes['film'], r'D:\shows\films\main_v2.mkv');
      expect(ed.show.items[1].film, 'films/main_v2.mkv', reason: 'written relative to the show folder');
      expect(ed.show.items[1].subtitles, ['subs/river.el.srt', 'subs/river.en.srt']);
      await key(t, LogicalKeyboardKey.keyE);
      await t.enterText(find.byKey(const Key('edit-title')), 'Changed');
      await key(t, LogicalKeyboardKey.escape);
      expect(find.text('Inspector: The River Remembers'), findsNothing);
      expect(ed.applied, hasLength(1));
    });

    testWidgets('locked: the film on the projector keeps its film; its other keys can change', (t) async {
      final ed = FakeEditor(_show);
      await pump(t, _playing(), editor: ed);
      await key(t, LogicalKeyboardKey.keyE);
      expect(find.text('OUTPUT LOCKED: on the projector, the film cannot change until it stops'), findsOneWidget);
      // (0.28.0: Choose alone; Sound and subtitles is in the Sound group)
      final choose = find.descendant(of: find.byKey(const Key('edit-film')), matching: find.byType(OutlinedButton)).last;
      expect(t.widget<OutlinedButton>(choose).onPressed, isNull);
      await t.enterText(find.byKey(const Key('edit-title')), 'The River Remembers (director\'s cut)');
      await key(t, LogicalKeyboardKey.keyS, control: true);
      expect((ed.applied.single as EditItem).changes, {'title': 'The River Remembers (director\'s cut)'});
    });

    testWidgets('a refusal or a problem of the whole file is shown in the editor; it stays open', (t) async {
      final ed = FakeEditor(_show)..rule = (e) => 'OUTPUT LOCKED: test refusal';
      await pump(t, _idle(), editor: ed);
      await key(t, LogicalKeyboardKey.keyE);
      await t.enterText(find.byKey(const Key('edit-title')), 'x');
      await key(t, LogicalKeyboardKey.keyS, control: true);
      expect(find.text('OUTPUT LOCKED: test refusal'), findsOneWidget);
      expect(find.text('Inspector: The River Remembers'), findsOneWidget);
    });

    testWidgets('BLACKOUT from the editor: its button, and B outside the text fields', (t) async {
      final h = await pump(t, _idle());
      await key(t, LogicalKeyboardKey.keyE);
      // (the bottom bar's BLACKOUT says the same word since 0.17.0: the dialog's own button)
      // 0.49.0 (item 29): pressed twice (or held 0.5 s)
      await t.tap(find.descendant(of: find.byType(Dialog), matching: find.text('BLACKOUT')));
      await t.tap(find.descendant(of: find.byType(Dialog), matching: find.text('BLACKOUT')));
      await t.pumpAndSettle();
      expect(h.commands.performed, [PlayerAction.blackout]);
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pump();
      await key(t, LogicalKeyboardKey.keyB);
      await key(t, LogicalKeyboardKey.keyB);
      expect(h.commands.performed, [PlayerAction.blackout, PlayerAction.blackout]);
      await key(t, LogicalKeyboardKey.space);
      expect(h.commands.performed, hasLength(2), reason: 'Space does not play from inside a dialog');
    });
  });

  group('show files', () {
    testWidgets('Ctrl+N: the settings with problems by field, then the Save dialog; the new show', (t) async {
      final ed = FakeEditor(_show)..location = r'D:\shows\day2.show.json';
      await pump(t, _idle(), editor: ed);
      await key(t, LogicalKeyboardKey.keyN, control: true);
      expect(find.text('New show'), findsOneWidget);
      await t.enterText(find.byKey(const Key('settings-title')), 'Day 2');
      await t.enterText(find.byKey(const Key('settings-sync.presentation_ms')), '3000');
      await t.pump();
      expect(find.text('sync.presentation_ms: 3000 must be a whole number 0..2000'), findsOneWidget);
      await t.enterText(find.byKey(const Key('settings-sync.presentation_ms')), '500');
      await t.pump();
      await key(t, LogicalKeyboardKey.keyS, control: true);
      expect(ed.suggested, 'Day 2.show.json');
      final (path, values) = ed.created.single;
      expect(path, r'D:\shows\day2.show.json');
      expect(values['title'], 'Day 2');
      expect((values['sync'] as Map)['presentation_ms'], 500);
      expect((values['kit'] as Map)['url'], 'auto', reason: '0.49.0 (item 25): a new show finds Inclusia by itself');
      expect(find.text('New show'), findsNothing);
    });

    testWidgets('Ctrl+N and Ctrl+Shift+S are refused while a film is loaded', (t) async {
      final ed = FakeEditor(_show);
      await pump(t, _playing(), editor: ed);
      await key(t, LogicalKeyboardKey.keyN, control: true);
      expect(find.text('Stop the film first: a new show cannot be opened while a film is loaded.'), findsOneWidget);
      await key(t, LogicalKeyboardKey.keyS, control: true, shift: true);
      expect(find.textContaining('the show cannot be saved as another file'), findsOneWidget);
      expect(find.text('New show'), findsNothing);
    });

    testWidgets('Ctrl+E: only what changed is written; Save as keeps the changes for the copy', (t) async {
      final ed = FakeEditor(_show)..location = r'D:\shows\copy.show.json';
      // (0.47.0, P13 item 11: the Kit group's settings are the Technician's)
      await pump(t, _idle(), editor: ed, level: UserLevel.technician);
      await key(t, LogicalKeyboardKey.keyE, control: true);
      // 0.20.0: the Settings window, the show's title in the keys; the kit's address in the Kit group.
      expect(find.byKey(const Key('settings-window')), findsOneWidget);
      expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TextField>()?.key, const Key('settings-title'));
      await t.tap(find.byKey(const Key('settings-group-kit')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('settings-kit.url')), 'http://10.0.0.5:8810');
      await key(t, LogicalKeyboardKey.keyS, control: true);
      final e = ed.applied.single as EditSettings;
      expect(e.changes, {'kit': {'url': 'http://10.0.0.5:8810'}});
      await key(t, LogicalKeyboardKey.keyS, control: true, shift: true);
      expect(find.text('Save the show as'), findsOneWidget);
      await t.enterText(find.byKey(const Key('settings-title')), 'Copy');
      await key(t, LogicalKeyboardKey.keyS, control: true);
      final (path, changes) = ed.savedAs.single;
      expect(path, r'D:\shows\copy.show.json');
      expect(changes, {'title': 'Copy'});
    });

    testWidgets('the Show file menu lists the four with their keys', (t) async {
      await pump(t, _idle());
      await t.tap(find.byKey(const Key('show-menu')));
      await t.pumpAndSettle();
      for (final k in ['Ctrl+O', 'Ctrl+N', 'Ctrl+Shift+S', 'Ctrl+E']) {
        expect(find.text(k), findsOneWidget);
      }
      await t.tap(find.text('The show\'s settings...'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('settings-window')), findsOneWidget);
    });
  });

  testWidgets('the F1 sheet lists the editor\'s keys', (t) async {
    await pump(t, _idle());
    await key(t, LogicalKeyboardKey.f1);
    for (final k in ['Insert / +', 'E / F2', 'Delete', 'Alt+Up', 'Alt+Down', 'Ctrl+N', 'Ctrl+Shift+S', 'Ctrl+E']) {
      expect(find.text(k), findsOneWidget, reason: k);
    }
  });

  testWidgets('without the editor its keys say so and change nothing', (t) async {
    final h = await pumpScreen(t, idleState());
    await key(t, LogicalKeyboardKey.keyE);
    expect(find.text('The playlist editor is not available here.'), findsOneWidget);
    expect(h.commands.performed, isEmpty);
    expect(find.byKey(const Key('playlist-addFilms')), findsNothing);
  });

  group('goldens', () {
    Future<void> shot(WidgetTester t, String name) async {
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
    }

    // The desktop's text fields (no touch handles), as on the show laptop.
    final desktop = TargetPlatformVariant.only(TargetPlatform.windows);

    testWidgets('the playlist with its editor buttons and handles', (t) async {
      await pump(t, _playing());
      await shot(t, 'editor_playlist');
    }, tags: ['golden'], variant: desktop);

    testWidgets('the item editor with a problem', (t) async {
      await pump(t, _idle());
      await key(t, LogicalKeyboardKey.keyE);
      // 0.28.0 (P11t): a change in Film (its dot), the problem in Playback (its mark), Playback shown.
      await t.enterText(find.byKey(const Key('edit-in')), '0:05');
      await t.tap(find.byKey(const Key('edit-film-group-playback')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('edit-start')), '21:7');
      await t.pump();
      await shot(t, 'editor_item');
    }, tags: ['golden'], variant: desktop);

    testWidgets('the item editor of the film on the projector', (t) async {
      await pump(t, _playing());
      await key(t, LogicalKeyboardKey.keyE);
      await shot(t, 'editor_locked');
    }, tags: ['golden'], variant: desktop);

    // 0.20.0: Ctrl+E opens the Settings window; its Projector group has most of the old dialog.
    testWidgets('the show settings', (t) async {
      // 0.50.0 (P16, item 23a): the Projector group is the Technician's
      await pump(t, _idle(), level: UserLevel.technician);
      await key(t, LogicalKeyboardKey.keyE, control: true);
      await t.tap(find.byKey(const Key('settings-group-projector')));
      await shot(t, 'editor_settings');
    }, tags: ['golden'], variant: desktop);

    // P6: in Greek, the projector's network control in the show settings, a problem by its field.
    testWidgets('in Greek: the item editor with a problem', (t) async {
      await pump(t, _idle(), language: LanguageChoice.el);
      await key(t, LogicalKeyboardKey.keyE);
      // 0.28.0 (P11t): a change in Film (its dot), the problem in Playback (its mark), Playback shown.
      await t.enterText(find.byKey(const Key('edit-in')), '0:05');
      await t.tap(find.byKey(const Key('edit-film-group-playback')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('edit-start')), '21:7');
      await t.pump();
      await shot(t, 'el_editor_item');
    }, tags: ['golden'], variant: desktop);

    testWidgets('in Greek: the show settings with the projector', (t) async {
      await pump(t, _idle(), language: LanguageChoice.el, level: UserLevel.technician);
      await key(t, LogicalKeyboardKey.keyE, control: true);
      await t.tap(find.byKey(const Key('settings-group-projector')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('settings-projector.pjlink.host')), '192.168.1.60');
      await t.enterText(find.byKey(const Key('settings-projector.pjlink.port')), '0');
      await t.pump();
      await shot(t, 'el_editor_settings');
    }, tags: ['golden'], variant: desktop);
  });
}
