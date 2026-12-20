// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// 0.56.5 (F26, our card of 2026-11-18): Import a programme finds its films in a films folder: our
// masters (<film_id>\FINAL\<film_id>.master.mkv) by their title tag and film id, then the files by name; a film of the
// open show by its title. A temporary folder of empty files; the title tags from a table (no ffprobe).
import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  final sep = Platform.pathSeparator;
  String f(String rel) => '${dir.path}$sep${rel.replaceAll('/', sep)}';
  void touch(String rel) => (File(f(rel))..createSync(recursive: true)).writeAsStringSync('x');

  setUp(() {
    dir = Directory.systemTemp.createTempSync('films_folder_test');
    touch('SilverRobinsTheCalmWaters_2026/FINAL/SilverRobinsTheCalmWaters_2026.master.mkv');
    touch('SilverRobinsTheCalmWaters_2026/SilverRobinsTheCalmWaters_2026.mkv'); // a bare working copy: left out
    touch('SilverRobinsTheCalmWaters_2026/FINAL/SilverRobinsTheCalmWaters_2026.ell.srt');
    touch('HillsHarbours_2025/FINAL/HillsHarbours_2025.master_8ch.mkv');
    touch('Salt.mp4');
    touch('notes.txt');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  final titles = <String, String>{};
  Future<String?> titleOf(String p) async => titles[p.split(RegExp(r'[\\/]')).last];

  ProgrammeRow row(String film, {String file = '', String original = ''}) => ProgrammeRow(line: 2)
    ..film = film
    ..file = file
    ..originalTitle = original;

  test('the masters (their film ids, the title tags) and the other films; a bare copy of a master left out', () async {
    titles['HillsHarbours_2025.master_8ch.mkv'] = 'For the Hills and the Harbours';
    final films = await scanFilmsFolder(dir.path, titleOf: titleOf);
    expect([for (final x in films) '${x.filmId} ${x.title} ${x.baseName}'], [
      'HillsHarbours_2025 For the Hills and the Harbours HillsHarbours_2025',
      'SilverRobinsTheCalmWaters_2026 null SilverRobinsTheCalmWaters_2026',
      'null null Salt',
    ]);
    expect(await scanFilmsFolder(f('none')), isEmpty);
  });

  test('a row takes the open show\'s film, then a title tag, a film id, a file name; none: null', () async {
    titles['HillsHarbours_2025.master_8ch.mkv'] = 'For the Hills and the Harbours';
    final films = await scanFilmsFolder(dir.path, titleOf: titleOf);
    expect(findProgrammeFilm(row('For the Hills and the Harbours'), films)?.by, FilmFoundBy.titleTag);
    expect(findProgrammeFilm(row('Silver Robins: The Calm Waters'), films), (
      path: f('SilverRobinsTheCalmWaters_2026/FINAL/SilverRobinsTheCalmWaters_2026.master.mkv'),
      by: FilmFoundBy.filmId,
    ));
    expect(findProgrammeFilm(row('Αλάτι', file: 'films/Salt.mkv'), films)?.by, FilmFoundBy.fileName, reason: 'the file column\'s name');
    expect(findProgrammeFilm(row('Αλάτι', original: 'Salt'), films)?.by, FilmFoundBy.fileName, reason: 'the original title as a name');
    expect(findProgrammeFilm(row('Ελιές'), films), isNull);
    expect(findProgrammeFilm(row('Silver Robins: The Calm Waters'), films, openShow: {plainKey('Silver Robins: the calm waters'): r'G:\x.mkv'}),
        (path: r'G:\x.mkv', by: FilmFoundBy.openShow));
  });

  test('the keys: punctuation and a year cut, Greek kept', () {
    expect(filmKey('SilverRobinsTheCalmWaters_2026'), filmKey('Silver Robins: The Calm Waters'));
    expect(filmKey('Το ποτάμι θυμάται'), 'τοποταμιθυμαται');
    expect(filmKey('Blade Runner 2049'), 'bladerunner');
  });

  test('the festival folder of the open show\'s films: above <film_id>\\FINAL, the most common', () {
    expect(festivalFilmsFolder([f('A_2026/FINAL/A_2026.master.mkv'), f('B_2026/FINAL/B_2026.master.mkv'), r'C:\other\z.mkv']), dir.path);
    expect(festivalFilmsFolder([r'D:\shows\opening.mkv']), r'D:\shows'.replaceAll(r'\', sep));
    expect(festivalFilmsFolder(['opening.mkv']), isNull);
  });

  test('programmeShows: the found films in the items, said in found; a file that is there kept', () async {
    titles['HillsHarbours_2025.master_8ch.mkv'] = 'For the Hills and the Harbours';
    final films = await scanFilmsFolder(dir.path, titleOf: titleOf);
    final csv = 'Ημερομηνία;Ώρα;Χώρος;Ταινία;Αρχείο\r\n'
        '07/10/2026;19:00;Cine Aegli;Silver Robins: The Calm Waters;\r\n'
        '07/10/2026;21:00;Cine Aegli;For the Hills and the Harbours;\r\n'
        '07/10/2026;23:00;Cine Aegli;Αλάτι;${f('Salt.mp4')}\r\n'
        '08/10/2026;01:00;Cine Aegli;Ελιές;\r\n';
    final p = parseProgrammeCsv(utf8.encode(csv), source: 'p.csv');
    final day = programmeShows(p, folderFilms: films).single;
    final items = [for (final x in day.root['items']! as List) x as Map<String, Object?>];
    expect([for (final it in items) '${it['film']}'.split(RegExp(r'[\\/]')).last], [
      'SilverRobinsTheCalmWaters_2026.master.mkv', 'HillsHarbours_2025.master_8ch.mkv', 'Salt.mp4', 'Ελιές.mkv',
    ]);
    expect([for (final x in day.found) '${x.line} ${x.by.name}'], ['2 filmId', '3 titleTag'], reason: 'the given file is there: not "found"');
    expect(day.notes.single, contains('no file for "Ελιές"'));
  });
}
