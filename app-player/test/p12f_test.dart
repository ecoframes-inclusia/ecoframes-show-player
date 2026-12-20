// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.39.0 (P12f): film metadata in the app: Film information from the Inspector's title (each field with its
/// source, the picture, the sound notes, the chapters; the credits with a lights cue and an earlier end chosen by the
/// operator, never by themselves; the intermission places), Alt+C marking the credits on the projector's film,
/// SPLIT HERE's places from the film's chapters, the chapters and the credits on the timeline, the strings in Greek.
library;

import 'package:ecoframes_show_player/src/features/editor/film_info_dialog.dart';
import 'package:ecoframes_show_player/src/features/playback/timeline_bar.dart';
import 'package:ecoframes_show_player/src/features/shortcuts/viewer_keys.dart';
import 'package:ecoframes_show_player/src/l10n/strings.dart';
import 'package:ecoframes_show_player/src/l10n/strings_el.dart';
import 'package:ecoframes_show_player/src/ui/buttons.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

/// The main film's record: tags with a Greek title, a director, chapters ending in "End Credits", HDR10, an Atmos
/// track and its dialnorm.
Map<String, Object?> _meta() {
  const tags = FilmTags(
    title: 'The River Remembers',
    titles: {'gre': 'Το ποτάμι θυμάται'},
    director: 'M. P.',
    duration: 5760,
    chapters: [
      FilmChapter(0, 2800, 'Opening'),
      FilmChapter(2800, 5400, 'The Delta'),
      FilmChapter(5400, 5760, 'End Credits'),
    ],
    hdr: FilmHdr(kind: HdrKind.hdr10),
    audioNotes: [AudioNote(0, 'atmos', 'Dolby TrueHD + Dolby Atmos')],
  );
  return FilmMetaRecord.build(
    film: r'D:\shows\main.mkv',
    tags: tags,
    name: const FilmName(title: 'main', how: 'plain'),
    dialnorm: const {0: -27},
  ).toJson();
}

Show _show({Map<String, Object?> extra = const {}, String title = 'The River Remembers'}) {
  return demoShow.withItem(
      1, ShowItem(id: 'main', title: title, film: 'main.mkv', endAction: EndAction.cueNext, extra: {filmMetaKey: _meta(), ...extra}));
}

Future<void> _key(WidgetTester t, LogicalKeyboardKey k, {List<LogicalKeyboardKey> mods = const []}) async {
  for (final m in mods) {
    await t.sendKeyDownEvent(m);
  }
  await t.sendKeyEvent(k);
  for (final m in mods.reversed) {
    await t.sendKeyUpEvent(m);
  }
  await t.pump();
}

String _text(WidgetTester t, String key) {
  final w = t.widget(find.byKey(Key(key)));
  return switch (w) {
    final Text x => x.data ?? '',
    _ => (find.descendant(of: find.byKey(Key(key)), matching: find.byType(SelectableText)).evaluate().map((e) => (e.widget as SelectableText).data)).join(' '),
  };
}

void main() {
  testWidgets('Film information: each field and its source, the picture, the sound, the credits offered (never applied)', (t) async {
    final ed = FakeEditor(_show());
    await pumpScreen(t, withShow(idleState(), ed.show), editor: ed, layout: NamedLayout.setup, size: const Size(1920, 1080));
    expect(find.byKey(const Key('edit-film-info')), findsOneWidget);
    // ignore: unawaited_futures
    showFilmInfo(t.element(find.byType(Scaffold).first), 'main');
    await t.pumpAndSettle();
    expect(_text(t, 'film-info-title'), contains('The River Remembers'));
    expect(find.text('what was typed here'), findsOneWidget);
    expect(find.text("the file's tags"), findsWidgets);
    expect(_text(t, 'film-info-picture'), 'HDR10: tone-mapped to SDR for the projector');
    expect(_text(t, 'film-info-sound'), allOf(contains('Dolby Atmos'), contains('dialnorm -27 dB')));
    expect(_text(t, 'film-info-credits'), 'start at 01:30:00.000 (the chapter "End Credits")');
    expect(find.text('02:46:40.000  "The Delta"'), findsNothing, reason: 'the times are the film\'s');
    expect(find.text('00:46:40.000  "The Delta"'), findsOneWidget, reason: 'an intermission place at 49 %');
    expect(ed.applied, isEmpty, reason: 'nothing by itself');
    await t.tap(find.byKey(const Key('film-info-credits-cue')));
    await t.pumpAndSettle();
    final cue = ed.applied.whereType<EditItem>().last.changes['cues']! as List;
    expect(cue.last, {'at': 'start+5400.0', 'lights': 'credits', 'label': 'Credits'});
    expect(ed.show.items[1].cues.single.lights, 'credits');
    expect(t.widget<SkinButton>(find.byKey(const Key('film-info-credits-cue'))).onPressed, isNull, reason: 'one is there');
    await t.tap(find.byKey(const Key('film-info-credits-end')));
    await t.pumpAndSettle();
    expect(ed.show.items[1].outS, 5400);
    expect(_text(t, 'film-info-done'), 'The out point is at the credits (01:30:00.000).');
  });

  testWidgets('not read yet: says so; the title the player wrote gives way to the film\'s own', (t) async {
    final ed = FakeEditor(demoShow);
    await pumpScreen(t, idleState(), editor: ed, layout: NamedLayout.setup, size: const Size(1920, 1080));
    // ignore: unawaited_futures
    showFilmInfo(t.element(find.byType(Scaffold).first), 'main');
    await t.pumpAndSettle();
    expect(find.byKey(const Key('film-info-not-read')), findsOneWidget);
    final auto = _show(title: 'main').items[1];
    expect(auto.displayTitle, 'Το ποτάμι θυμάται', reason: 'a Greek hall: the Greek title of the tags');
    expect(titleAndSource(auto), ('Το ποτάμι θυμάται', 'tags'));
    expect(titleAndSource(_show(extra: {'programme': {'row': 3}}).items[1]), ('The River Remembers', 'programme'));
  });

  testWidgets('Alt+C on the projector\'s film: the credits there, kept with the item; then the timeline marks them', (t) async {
    final ed = FakeEditor(_show());
    final st = withShow(playingState(), ed.show);
    await pumpScreen(t, st, editor: ed, size: const Size(1920, 1080));
    expect(viewerKeyMap.where((k) => k.action == ViewerAction.markCredits).single.label, 'Alt+C');
    await _key(t, LogicalKeyboardKey.keyC, mods: [LogicalKeyboardKey.altLeft]);
    await t.pumpAndSettle();
    final e = ed.applied.whereType<EditItem>().single;
    expect([e.id, e.changes[creditsKey]], ['main', 4364.73]);
    final item = ed.show.items[1];
    expect(creditsOf(item)!.source, 'operator');
    final m = TimelineMarks.of(withShow(st, ed.show))!;
    expect([m.credits, m.chapters], [4364.73, [2800, 5400]]);
  });

  testWidgets('SPLIT HERE: the film\'s places beside SMART CUT\'s; a place moves the frame on screen there', (t) async {
    final ed = FakeEditor(_show());
    final h = await pumpScreen(t, withShow(idleState(), ed.show), size: const Size(1920, 1080), layout: NamedLayout.setup, editor: ed);
    await _key(t, LogicalKeyboardKey.keyT);
    h.sourceEngine.at(3000.2);
    await t.pump();
    await _key(t, LogicalKeyboardKey.keyB, mods: [LogicalKeyboardKey.controlLeft]);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('split-strip')), findsOneWidget);
    final place = find.byKey(const Key('cut-place-2800.0'));
    expect(place, findsOneWidget);
    await t.tap(place);
    await t.pump();
    expect(h.sourceEngine.seeks.last.$1, closeTo(2800 - 1 / 24, 0.001));
  });

  test('every new string is in Greek', () {
    const en = AppStrings(), el = AppStringsEl();
    final pairs = <(String, String)>[
      (en.creditsNoFilm, el.creditsNoFilm),
      (en.filmInfoButton, el.filmInfoButton),
      (en.metaSource('nfo'), el.metaSource('nfo')),
      (en.infoNotRead, el.infoNotRead),
      (en.infoHdr('HDR10', projectorHdr: false), el.infoHdr('HDR10', projectorHdr: false)),
      (en.audioNote('atmos', 1, 'x'), el.audioNote('atmos', 1, 'x')),
      (en.dialnormHint(1, -27), el.dialnormHint(1, -27)),
      (en.creditsCue, el.creditsCue),
      (en.creditsEnd, el.creditsEnd),
      (en.placesNote(0), el.placesNote(0)),
      (en.viewerActionLabel(ViewerAction.markCredits), el.viewerActionLabel(ViewerAction.markCredits)),
    ];
    for (final (a, b) in pairs) {
      expect(b, isNot(a));
    }
  });
}
