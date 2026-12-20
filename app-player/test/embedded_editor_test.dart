// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The item editor's subtitle section with the film's own tracks (P10): the tracks read and listed
/// with their language and kind, chosen next to the files (by mouse and by keyboard), the notes on
/// the look, the button while a film is on the projector, the screen reader's labels; goldens in
/// English and Greek (1440 x 900).
library;

import 'package:ecoframes_show_player/src/features/editor/edit_commands.dart';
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

/// main.mkv's tracks: Greek text, English PGS, French forced text.
const _tracks = [
  FilmSubTrack(id: 1, index: 0, lang: 'ell', title: 'Ελληνικά', codec: 'subrip'),
  FilmSubTrack(id: 2, index: 1, lang: 'eng', codec: 'hdmv_pgs_subtitle', isDefault: true),
  FilmSubTrack(id: 3, index: 2, lang: 'fra', codec: 'ass', forced: true),
];

void main() {
  // 0.50.0 (P16): the Inspector as drawn is on by default; these tests keep the 0.48.0 editor (its fallback)
  setUp(() => inspectorAsDrawn = false);
  tearDown(() => inspectorAsDrawn = true);

  FakeEditor editor() => FakeEditor(_show)..filmSubs['main.mkv'] = const FilmTracks(_tracks);

  Future<void> key(WidgetTester t, LogicalKeyboardKey k) async {
    await t.sendKeyEvent(k);
    await t.pumpAndSettle();
  }

  Future<void> open(WidgetTester t, FakeEditor ed, {PlayerState? state, LanguageChoice language = LanguageChoice.system}) async {
    await pumpScreen(t, state ?? _idle(), editor: ed, language: language);
    await key(t, LogicalKeyboardKey.keyE);
    // 0.28.0 (P11t): the subtitles are the Edit film window's Subtitles group.
    await t.tap(find.byKey(const Key('edit-film-group-subtitles')));
    await t.pumpAndSettle();
  }

  Future<void> choose(WidgetTester t, SubRole r, String item) async {
    final field = find.byWidgetPredicate((w) => w is DropdownButtonFormField<SubChoice> && '${w.key}'.contains('edit-${r.json}-'));
    // 0.17.0: the Subtitles section is the dialog's last (the Edit panel's tab order).
    await t.ensureVisible(field);
    await t.pumpAndSettle();
    await t.tap(field);
    await t.pumpAndSettle();
    await t.tap(find.text(item).last);
    await t.pumpAndSettle();
  }

  testWidgets('the film\'s tracks listed with their language and kind; the film\'s own choice by default', (t) async {
    final ed = editor();
    await open(t, ed);
    expect(ed.tracksAsked, [(r'D:\shows\main.mkv', false)]);
    expect(find.text('3 subtitle tracks in the film'), findsOneWidget);
    expect(find.text('Greek (ell), "Ελληνικά", text: SubRip'), findsOneWidget);
    expect(find.text('English (eng), picture: PGS, default'), findsOneWidget);
    expect(find.text('French (fra), text: ASS, forced'), findsOneWidget);
    expect(find.text("the film's own choice (a forced or default track)"), findsOneWidget);
    expect(find.textContaining('Nothing chosen: mpv shows a track the film flags default'), findsOneWidget);
  });

  testWidgets('a film text track at the bottom, the picture-based one at the top: notes, then saved by its key', (t) async {
    final ed = editor();
    await open(t, ed);
    await choose(t, SubRole.bottom, 'Film track #1: Greek (ell), "Ελληνικά", text: SubRip');
    expect(find.textContaining("A film text track at the bottom gets the show's bottom look"), findsOneWidget);
    await choose(t, SubRole.top, 'Film track #2: English (eng), picture: PGS, default');
    expect(find.textContaining('A picture-based track (PGS, VobSub, DVB) is shown as authored'), findsOneWidget);
    await t.tap(find.byKey(const Key('edit-film-save')));
    await t.pumpAndSettle();
    final e = ed.applied.single as EditItem;
    expect(e.changes['sub_bottom'], {
      'file': null,
      'embedded': {'index': 0, 'lang': 'ell', 'title': 'Ελληνικά', 'codec': 'subrip', 'id': 1},
      'delay_s': 0.0,
      'on': true,
    });
    expect((e.changes['sub_top'] as Map)['embedded'], {'index': 1, 'lang': 'eng', 'title': null, 'codec': 'hdmv_pgs_subtitle', 'id': 2});
    expect(ed.show.items[1].subEmbedded(SubRole.top)!.kind, SubKind.picture);
  });

  testWidgets('a film text track at the top: mpv\'s look, said in the editor; none at the bottom turns the forced one off',
      (t) async {
    final ed = editor();
    await open(t, ed);
    await choose(t, SubRole.top, 'Film track #3: French (fra), text: ASS, forced');
    expect(find.textContaining("The top track keeps mpv's look at the top: mpv 0.40 has no style options"), findsOneWidget);
    // The item now chooses: the bottom shows none, not the film's own choice.
    expect(find.text("the film's own choice (a forced or default track)"), findsNothing);
    await t.tap(find.byKey(const Key('edit-film-save')));
    await t.pumpAndSettle();
    expect(ed.show.items[1].choosesSubs, isTrue);
  });

  testWidgets('by keyboard: the menu opens on the field, arrows and Enter choose', (t) async {
    final ed = editor();
    await open(t, ed);
    final field = find.byWidgetPredicate((w) => w is DropdownButtonFormField<SubChoice> && '${w.key}'.contains('edit-sub_bottom-'));
    // Tab from the title (focused when the editor opens) to the field, then open it with Enter.
    bool inField() {
      final c = FocusManager.instance.primaryFocus?.context;
      if (c == null) return false;
      var found = false;
      c.visitAncestorElements((e) => !(found = e.widget == t.widget(field)));
      return found;
    }

    for (var i = 0; i < 20 && !inField(); i++) {
      await key(t, LogicalKeyboardKey.tab);
    }
    expect(inField(), isTrue, reason: 'Tab reaches the bottom track');
    await key(t, LogicalKeyboardKey.enter);
    expect(find.text('Film track #1: Greek (ell), "Ελληνικά", text: SubRip'), findsWidgets, reason: 'the menu is open');
    await key(t, LogicalKeyboardKey.arrowDown); // none
    await key(t, LogicalKeyboardKey.arrowDown); // film track #1
    await key(t, LogicalKeyboardKey.enter);
    expect(find.textContaining("A film text track at the bottom gets the show's bottom look"), findsOneWidget);
  });

  testWidgets('screen reader: the fields by their labels, each film track as one sentence', (t) async {
    final sem = t.ensureSemantics();
    await open(t, editor());
    expect(find.bySemanticsLabel(RegExp('Bottom track')), findsWidgets);
    expect(find.bySemanticsLabel(RegExp('Top track')), findsWidgets);
    expect(find.bySemanticsLabel(RegExp(r'^1\s+Greek \(ell\), "Ελληνικά", text: SubRip$')), findsOneWidget);
    sem.dispose();
  });

  testWidgets('a track chosen earlier that the film no longer has: said, and kept until changed', (t) async {
    final show = _show.withItem(
        1, _show.items[1].copyWith(subBottom: const SubTrack(embedded: EmbeddedSub(index: 4, lang: 'tur', codec: 'subrip'))));
    final ed = FakeEditor(show)..filmSubs['main.mkv'] = const FilmTracks(_tracks);
    await open(t, ed, state: withShow(idleState(), show));
    expect(find.text('Film track #5: Turkish (tur), text: SubRip (not found in the film)'), findsOneWidget);
    expect(find.text('This track is not in the film any more: choose again.'), findsOneWidget);
  });

  testWidgets('while a film is on the projector: not read by itself; the button reads it', (t) async {
    // (The app answers "not read" for a film other than the one playing; the fake answers as told.)
    final ed = FakeEditor(_show)..filmSubs['main.mkv'] = const FilmTracks.notRead();
    await open(t, ed, state: _playing());
    expect(find.textContaining('Not read by themselves while a film is on the projector'), findsOneWidget);
    ed.filmSubs['main.mkv'] = const FilmTracks([FilmSubTrack(id: 1, index: 0, lang: 'eng', codec: 'mov_text')]);
    await t.ensureVisible(find.byKey(const Key('film-tracks-read')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('film-tracks-read')));
    await t.pumpAndSettle();
    expect(ed.tracksAsked.last.$2, isTrue, reason: 'asked by the operator');
    expect(find.text('English (eng), text: MP4 text'), findsOneWidget);
  });

  group('goldens', () {
    Future<void> shot(WidgetTester t, String name) async {
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
    }

    final desktop = TargetPlatformVariant.only(TargetPlatform.windows);
    final chosen = _show.withItem(
        1,
        _show.items[1].copyWith(
          subBottom: SubTrack(embedded: EmbeddedSub.of(_tracks[0])),
          subTop: SubTrack(embedded: EmbeddedSub.of(_tracks[1])),
        ));

    testWidgets('the subtitle section with the film\'s tracks', (t) async {
      final ed = FakeEditor(chosen)..filmSubs['main.mkv'] = const FilmTracks(_tracks);
      await open(t, ed, state: withShow(idleState(), chosen));
      await shot(t, 'editor_film_tracks');
    }, tags: ['golden'], variant: desktop);

    testWidgets('in Greek: the subtitle section with the film\'s tracks', (t) async {
      final ed = FakeEditor(chosen)..filmSubs['main.mkv'] = const FilmTracks(_tracks);
      await open(t, ed, state: withShow(idleState(), chosen), language: LanguageChoice.el);
      expect(find.text('Κομμάτια υποτίτλων μέσα στην ταινία'), findsOneWidget);
      expect(find.text('Ελληνικά (ell), «Ελληνικά», κείμενο: SubRip'), findsOneWidget);
      await shot(t, 'el_editor_film_tracks');
    }, tags: ['golden'], variant: desktop);
  });
}
