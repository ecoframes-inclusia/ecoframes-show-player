// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.56.5 (F26, our card of 2026-11-18): Import a programme's preview says where the films were looked for (the
/// films folder, how many it holds), each film found and how (its title tag, its film id, its file name, the open
/// show's), and Films folder... matches them again in another folder (the same show files and ticks). EN + EL.
library;

import 'dart:convert';

import 'package:ecoframes_show_player/src/features/programme/programme_tools.dart';
import 'package:ecoframes_show_player/src/l10n/part_c_strings.dart';
import 'package:ecoframes_show_player/src/l10n/part_c_strings_el.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'settings_window_test.dart' show FakeSettingsHost;
import 'support.dart';

void main() {
  final p = parseProgrammeCsv(
      utf8.encode('Ημερομηνία;Ώρα;Χώρος;Ταινία\r\n'
          '07/10/2026;19:00;Cine Aegli;Silver Robins: The Calm Waters\r\n'
          '07/10/2026;21:00;Cine Aegli;For the Hills and the Harbours\r\n'),
      source: 'p.csv');
  const silver = FolderFilm(
      path: r'G:\fest\SilverRobinsTheCalmWaters_2026\FINAL\SilverRobinsTheCalmWaters_2026.master.mkv', filmId: 'SilverRobinsTheCalmWaters_2026');
  const rough = FolderFilm(path: r'H:\other\HH_2025\FINAL\HH_2025.master.mkv', filmId: 'HH_2025', title: 'For the Hills and the Harbours');

  testWidgets('the films folder, each film found and how; Films folder... matches again', (t) async {
    final host = FakeSettingsHost()..folder = r'H:\other';
    await pumpScreen(t, withShow(idleState(), demoShow), editor: FakeEditor(demoShow), settings: host, size: const Size(1600, 1000));
    final asked = <String>[];
    final ctx = t.element(find.byType(Scaffold).first);
    showDialog<void>(
      context: ctx,
      builder: (_) => ProgrammeImportDialog(
        programme: p,
        shows: programmeShows(p, folderFilms: const [silver]),
        folder: r'C:\shows',
        filmsFolder: r'G:\fest',
        films: 1,
        rematch: (d) async {
          asked.add(d);
          return (shows: programmeShows(p, folderFilms: const [silver, rough]), films: 2);
        },
      ),
    );
    await t.pumpAndSettle();
    expect(find.text(r'Films folder: G:\fest (1 film in it)'), findsOneWidget);
    expect(find.text('Silver Robins: The Calm Waters: SilverRobinsTheCalmWaters_2026.master.mkv (by its film id)'), findsOneWidget);
    expect(find.byKey(const Key('programme-found-3')), findsNothing, reason: 'not in this folder');
    expect(find.textContaining('no file for "For the Hills and the Harbours"'), findsOneWidget);
    await t.tap(find.byKey(const Key('programme-films-choose')));
    await t.pumpAndSettle();
    expect(asked, [r'H:\other']);
    expect(find.text(r'Films folder: H:\other (2 films in it)'), findsOneWidget);
    expect(find.text('For the Hills and the Harbours: HH_2025.master.mkv (by its title tag)'), findsOneWidget);
    expect(find.textContaining('no file for'), findsNothing);
  });

  test('the words in Greek', () {
    const el = PartCTextEl(), en = PartCText();
    expect(el.filmsFolderLine(r'G:\fest', 3), r'Φάκελος ταινιών: G:\fest (3 ταινίες)');
    expect(el.filmFound('Αλάτι', 'Salt.mp4', FilmFoundBy.fileName), 'Αλάτι: Salt.mp4 (από το όνομα αρχείου)');
    expect(en.filmFound('Opening', 'o.mkv', FilmFoundBy.openShow), 'Opening: o.mkv (as in the open show)');
    for (final by in FilmFoundBy.values) {
      expect(el.foundBy(by), isNot(en.foundBy(by)));
    }
  });
}
