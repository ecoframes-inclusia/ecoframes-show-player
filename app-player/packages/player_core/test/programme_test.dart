// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Programme import and export, playlist files (0.33.0, P11y, ADR-0027 point 2): the samples in
/// test/fixtures/programme (a Greek Excel CSV in UTF-8 with a byte-order mark and in Windows-1253, an
/// ICS calendar, VLC / Winamp / Windows Media playlists), an XLSX made here, one show file per venue
/// and show day, the promises against the read versions, the run sheet, the usher sheet and the staff
/// calendar, M3U8 and XSPF written and read back. Files only; busy-PC safe.
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

final _dir = 'test${Platform.pathSeparator}fixtures${Platform.pathSeparator}programme';
String _f(String name) => '$_dir${Platform.pathSeparator}$name';

List<int> _xlsx(List<List<String>> rows) {
  final strings = <String>[];
  int si(String s) {
    final i = strings.indexOf(s);
    if (i >= 0) return i;
    strings.add(s);
    return strings.length - 1;
  }

  String col(int i) => String.fromCharCode(65 + i);
  final sheet = StringBuffer('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>');
  for (var r = 0; r < rows.length; r++) {
    sheet.write('<row r="${r + 1}">');
    for (var c = 0; c < rows[r].length; c++) {
      final v = rows[r][c];
      if (v.isEmpty) continue;
      final ref = '${col(c)}${r + 1}';
      // numbers as numbers (the date as Excel's serial day, the time as a day fraction)
      if (RegExp(r'^\d+(\.\d+)?$').hasMatch(v)) {
        sheet.write('<c r="$ref"><v>$v</v></c>');
      } else {
        sheet.write('<c r="$ref" t="s"><v>${si(v)}</v></c>');
      }
    }
    sheet.write('</row>');
  }
  sheet.write('</sheetData></worksheet>');
  final sst = StringBuffer('<?xml version="1.0" encoding="UTF-8"?><sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">');
  for (final s in strings) {
    sst.write('<si><t>${xmlEscape(s)}</t></si>');
  }
  sst.write('</sst>');
  return writeZip({
    'xl/workbook.xml': utf8.encode('<workbook xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="Πρόγραμμα" sheetId="1" r:id="rId1"/></sheets></workbook>'),
    'xl/_rels/workbook.xml.rels': utf8.encode('<Relationships><Relationship Id="rId1" Type="worksheet" Target="worksheets/sheet7.xml"/></Relationships>'),
    'xl/worksheets/sheet7.xml': utf8.encode('$sheet'),
    'xl/sharedStrings.xml': utf8.encode('$sst'),
  });
}

void main() {
  group('programme import', () {
    test('a Greek Excel CSV (UTF-8 with a byte-order mark, `;`): rows, columns by their Greek names, bad rows named', () {
      final p = readProgrammeFile(_f('programme-excel-utf8.csv'));
      expect(p.encoding, 'utf-8 (BOM)');
      expect(p.columns, containsAll(['date', 'start', 'venue', 'hall', 'screening', 'film', 'audio', 'qa', 'pre_show']));
      expect(p.rows, hasLength(6));
      final r = p.rows.first;
      expect([r.date.toString(), '${r.start}', r.venue, r.hall, r.screening, r.film, r.runtimeMin], [
        '2026-10-07', '21:00', 'Cine Aegli', 'Κεντρική', 'S1', 'Το ποτάμι θυμάται', 95,
      ]);
      expect(r.audio, ['EL', 'EN', 'AD']);
      expect(r.languages, ['ελληνικά', 'αγγλικά']);
      expect([r.qaGuest, r.preShow, r.sponsor], ['Μ. Παππά', 'standard', 'Εταιρεία Δοκιμής']);
      expect(p.rows[4].runtimeMin, 90, reason: '1:30');
      expect(p.problems, [
        'line 7: the date "32/10/2026" is not a date (2026-10-07 or 07/10/2026)',
        'line 7: the time "25:00" is not a time (21:00)',
        'line 7: the runtime "πολύ" is not minutes',
      ]);
    });

    test('the older Greek Excel CSV (Windows-1253) reads the same', () {
      final p = readProgrammeFile(_f('programme-excel-1253.csv'));
      expect(p.encoding, 'windows-1253');
      expect(p.rows.map((r) => r.film), ['Το ποτάμι θυμάται', 'Αλάτι']);
      expect(p.problems, isEmpty);
    });

    test('commas, quotes and line breaks in a cell; English headers; an XLSX workbook (serial dates, day fractions)', () {
      final csv = 'Date,Start,Venue,Film,Notes\n2026-10-07,9:15 pm,"Gazi, Athens","A ""quoted"" film","two\nlines"\n';
      final p = parseProgrammeCsv(utf8.encode(csv));
      expect(p.rows.single.start.toString(), '21:15');
      expect(p.rows.single.venue, 'Gazi, Athens');
      expect(p.rows.single.film, 'A "quoted" film');
      expect(p.rows.single.notes, 'two\nlines');
      // 46302 = 2026-10-07 in Excel's serial days; 0.875 = 21:00
      final x = parseProgrammeXlsx(_xlsx([
        ['Ημερομηνία', 'Ώρα', 'Χώρος', 'Ταινία', 'Εκδοχές ήχου'],
        ['46302', '0.875', 'Cine Aegli', 'Το ποτάμι', 'EL; AD'],
        ['', '', '', '', ''],
        ['8/10/2026', '20.30', 'Cine Aegli', 'Η θάλασσα', ''],
      ]));
      expect(x.problems, isEmpty);
      expect([for (final r in x.rows) '${r.date} ${r.start} ${r.film}'], ['2026-10-07 21:00 Το ποτάμι', '2026-10-08 20:30 Η θάλασσα']);
      expect(parseProgrammeXlsx(utf8.encode('not a zip')).problems.single, startsWith('the workbook could not be read'));
    });

    test('an ICS calendar: Athens time, a UTC time, folded lines, the description\'s fields', () {
      final p = readProgrammeFile(_f('programme.ics'));
      expect(p.problems, isEmpty);
      final a = p.rows[0], b = p.rows[1];
      expect(['${a.date}', '${a.start}', a.venue, a.hall, a.screening, a.runtimeMin], ['2026-10-07', '21:00', 'Cine Aegli', 'Κεντρική', 'S1@example.org', 95]);
      expect([a.director, a.qaGuest, a.preShow, a.file], ['Μ. Παππά', 'Μ. Παππά', 'standard', 'films/river.mkv']);
      expect(a.audio, ['EL', 'EN', 'AD']);
      expect(['${b.start}', b.hall], ['19:30', 'Κεντρική'], reason: '16:30 UTC is 19:30 in Athens (summer time)');
    });

    test('one show file per venue and show day: timed starts, a shorts block, after midnight, the pre-show, the promises', () {
      final p = readProgrammeFile(_f('programme-excel-utf8.csv'));
      final shows = programmeShows(p, venueOf: (n) => n == 'Cine Aegli' ? 'cine-aegli' : null, filmsDir: r'D:\festival');
      expect([for (final s in shows) s.fileName], ['2026-10-07-cine-aegli.show.json', '2026-10-08-therinos-anesis.show.json']);
      expect([for (final s in shows) s.venueKnown], [true, false]);
      final day = shows.first;
      expect(day.screenings, 3);
      final items = [for (final x in day.root['items']! as List) x as Map<String, Object?>];
      expect([for (final it in items) '${it['title']} ${it['start_at']} ${it['end_action']}'], [
        'Αλάτι 19:00 next', 'Ελιές null holding', 'Το ποτάμι θυμάται 21:00 holding', 'Μεταμεσονύχτια 00:30 holding',
      ]);
      expect(items[2]['pre_show'], {'template': 'standard'});
      expect((items[2]['programme']! as Map)['promised_audio'], ['EL', 'EN', 'AD']);
      expect(items[2]['film'], r'D:\festival' '${Platform.pathSeparator}films/river.mkv');
      expect(day.notes.single, contains('no file for "Μεταμεσονύχτια"'));
      // A valid show file, with its venue and date.
      final show = ShowFile.parse(jsonEncode(day.root));
      expect(show.schedule.date.toString(), '2026-10-07');
      expect(show.venue!.id, 'cine-aegli');
      expect(show.items, hasLength(4));
    });

    test('the promises against the read versions: "the programme promises AD, the file has none"', () {
      final pr = parsePromises(['EL', 'en', 'AD', 'EL AD', 'Ελληνικά', 'Klingon']);
      expect([for (final x in pr) '${x.lang}/${x.role}'], ['ell/null', 'eng/null', 'null/ad', 'ell/ad', 'ell/null', 'null/null']);
      final r = checkPromises(pr, [
        {'language': 'ell', 'role': 'main'},
        {'language': 'eng', 'role': 'main'},
      ]);
      expect([for (final x in r.missing) x.token], ['AD', 'EL AD']);
      expect([for (final x in r.unknown) x.token], ['Klingon']);
    });
  });

  group('the day\'s exports', () {
    Show show() {
      final p = readProgrammeFile(_f('programme-excel-utf8.csv'));
      final day = programmeShows(p, venueOf: (_) => 'cine-aegli').first;
      final root = day.root;
      final items = [for (final x in root['items']! as List) x as Map<String, Object?>];
      // a read film: its broadcasts' names
      items[2]['film_tracks'] = {
        'confirmed': true,
        'read_by': 'test',
        'broadcasts': [
          {'slot': 1, 'usb': 1, 'name': 'Cinema EL', 'language': 'ell', 'role': 'main', 'status': 'sure'},
          {'slot': 2, 'usb': 2, 'name': 'Cinema EN', 'language': 'eng', 'role': 'main', 'status': 'sure'},
          {'slot': 5, 'usb': 5, 'name': 'Cinema EL AD', 'language': 'ell', 'role': 'ad', 'status': 'sure'},
        ],
      };
      items.insert(3, {'id': 'break', 'kind': 'intermission', 'title': 'Intermission', 'intermission': {'length_s': 600, 'end': 'go'}});
      return ShowFile.parse(jsonEncode({...root, 'items': items}));
    }

    test('the run sheet: the planned times follow the timed starts and the known lengths; CSV for Greek Excel', () {
      final rows = plannedRows(show());
      expect([for (final r in rows) '${r.at == null ? '-' : clockOf(r.at!)} ${r.item.displayTitle} ${r.endsAt == null ? '-' : clockOf(r.endsAt!)}'], [
        '19:00 Αλάτι 19:12', '19:12 Ελιές 19:27', '21:00 Το ποτάμι θυμάται 22:35', '22:35 Intermission 22:45', '00:30 Μεταμεσονύχτια 01:50',
      ]);
      final csv = runSheetCsv(show());
      expect(csv, startsWith('\uFEFFTime;Item;Kind;Length;Ends;Then;Notes\r\n'));
      expect(csv, contains('21:00;Το ποτάμι θυμάται;film;95 min;22:35;holding picture;"timed start; hall Κεντρική; pre-show: standard; Q&A: Μ. Παππά; promised: EL, EN, AD"\r\n'));
      final html = runSheetHtml(show(), venue: 'Cine Aegli', made: '2026-10-07 10:00');
      expect(html, contains('<h1>Run sheet: Cine Aegli 2026-10-07 · Cine Aegli · 2026-10-07</h1>'));
    });

    test('the usher sheet: start, end, the intermission, which app channel carries which language', () {
      final html = usherSheetHtml(show(), venue: 'Cine Aegli');
      expect(html, contains('<div class="t">Το ποτάμι θυμάται</div>'));
      expect(html, contains('<span class="k">Intermission</span> 22:35, 10 min'));
      expect(html, contains('<li>Cinema EL: Greek</li><li>Cinema EN: English</li><li>Cinema EL AD: Greek, audio description (phones only)</li>'));
      expect(html, contains('<li>EL</li>'), reason: 'a film not read: the programme\'s promise');
    });

    test('0.56.5 (F25): the lengths as read; the usher sheet has every film, "time not set" without a time', () {
      // a show without timed starts and without programme runtimes: before, the usher sheet was empty and the run
      // sheet had no lengths
      final s = ShowFile.parse(jsonEncode({
        'format': 'ecoframes-show',
        'version': 1,
        'title': 'Day 1',
        'items': [
          {'id': 'a', 'film': 'a.mkv', 'title': 'Silver Robins'},
          {'id': 'b', 'film': 'b.mkv', 'title': 'For the Hills and the Harbours', 'in_s': 30},
          {
            'id': 'c', 'film': 'c.mkv', 'title': 'Short', 'out_s': 600, //
            'film_tracks': {
              'confirmed': true, 'read_by': 'test', //
              'broadcasts': [
                {'slot': 'INT', 'usb': [1], 'name': 'EN - ORIG', 'language': 'eng', 'role': 'original', 'status': 'ok'},
                {'slot': 'AD', 'usb': [3], 'name': 'EN - ORIG', 'language': 'eng', 'role': 'original', 'status': 'missing', 'how': 'filled from INT'},
                {'slot': 'P1', 'usb': [5], 'name': 'EL - AD', 'language': 'ell', 'role': 'ad', 'status': 'ok', 'auracast': false, 'phone': 1},
              ],
            },
          },
        ],
      }));
      double? read(ShowItem it) => const {'a': 5400.4, 'b': 3630.0}[it.id];
      expect([for (final r in plannedRows(s)) r.lengthS], [null, null, 600], reason: 'nothing known without the reads');
      expect([for (final r in plannedRows(s, measured: read)) r.lengthS], [5400, 3600, 600], reason: 'b from its in point; c its out point');
      final csv = runSheetCsv(s, measured: read);
      expect(csv, contains(';Silver Robins;film;90 min;;'), reason: 'a length; no end without a start time');
      final timed = ShowFile.parse(jsonEncode({
        'format': 'ecoframes-show',
        'version': 1,
        'title': 'Day 1',
        'items': [
          {'id': 'a', 'film': 'a.mkv', 'title': 'Silver Robins', 'start_at': '19:00'},
          {'id': 'b', 'film': 'b.mkv', 'title': 'For the Hills and the Harbours', 'in_s': 30},
        ],
      }));
      expect(runSheetCsv(timed, measured: read), contains('19:00;Silver Robins;film;90 min;20:30;'));
      expect(runSheetCsv(timed, measured: read), contains('20:30;For the Hills and the Harbours;film;60 min;21:30;'));
      // the usher sheet: every film, the time as planned or "time not set"
      final html = usherSheetHtml(s, measured: read);
      expect('<div class="s">'.allMatches(html).length, 3);
      expect(html, contains('<span class="k">Starts</span> time not set'));
      expect(html, contains('<li>EN - ORIG: English</li><li>EL - AD: Greek, audio description (phones only)</li>'),
          reason: "the Original's copy on an empty place is left out; a phone-only version said so");
      expect([for (final b in usherBlocks(timed, measured: read)) '${b.film.id} ${b.startS == null ? '-' : clockOf(b.startS!)}'], ['a 19:00', 'b 20:30']);
    });

    test('the staff calendar: one event per screening, Europe/Athens, an alarm; after midnight on the next date', () {
      final ics = staffIcs(show(), day: ShowDate(2026, 10, 7), venue: 'Cine Aegli', uidBase: 'day1', now: DateTime.utc(2026, 10, 7, 8));
      expect(ics, startsWith('BEGIN:VCALENDAR\r\nVERSION:2.0\r\n'));
      expect(ics, contains('TZID:Europe/Athens'));
      expect('BEGIN:VEVENT'.allMatches(ics).length, 3);
      expect(ics, contains('DTSTART;TZID=Europe/Athens:20261007T210000\r\nDTEND;TZID=Europe/Athens:20261007T224500\r\n'));
      expect(ics, contains('DTSTART;TZID=Europe/Athens:20261008T003000'));
      expect(ics, contains('TRIGGER:-PT30M'));
      expect(ics.split('\r\n').every((l) => utf8.encode(l).length <= 75), isTrue, reason: 'folded at 75 octets');
      // and read back as a programme
      final back = parseProgrammeIcs(utf8.encode(ics));
      expect([for (final r in back.rows) '${r.start} ${r.film}'], ['19:00 Αλάτι', '21:00 Το ποτάμι θυμάται', '00:30 Μεταμεσονύχτια']);
    });
  });

  group('playlist files', () {
    final base = Directory(_dir).absolute.path;
    final sep = Platform.pathSeparator;

    test('M3U8 as VLC writes it: titles, start and stop, a file URI, a URL; Winamp\'s M3U in Windows-1253', () {
      final r = readPlaylistFile(_f('vlc.m3u8'));
      expect(r.problems, isEmpty);
      expect([for (final e in r.entries) e.title], ['The River Remembers', 'Αλάτι', '']);
      expect(r.entries[0].path, '$base${sep}films${sep}river.mkv');
      expect([r.entries[0].inS, r.entries[0].outS, r.entries[0].durationS], [12.5, 5700, 95]);
      expect(r.entries[1].path, Platform.isWindows ? r'D:\festival\films\salt short.mkv' : '/D:/festival/films/salt short.mkv');
      expect(r.entries[2].path, 'http://example.org/stream.m3u8');
      final it = r.entries[0].toItem();
      expect([it['title'], it['in_s'], it['out_s'], it['end_action']], ['The River Remembers', 12.5, 5700, 'next']);
      final w = readPlaylistFile(_f('winamp.m3u'));
      expect(w.entries.single.title, 'Αλάτι');
    });

    test('XSPF as VLC writes it, PLS, ASX', () {
      final x = readPlaylistFile(_f('vlc.xspf'));
      expect([for (final e in x.entries) e.title], ['The River Remembers', 'Ελιές & λάδι']);
      expect([x.entries[0].inS, x.entries[0].outS, x.entries[0].durationS], [12.5, 5700, 5700]);
      expect(x.entries[1].path, '$base${sep}films${sep}olive trees.mkv');
      final p = readPlaylistFile(_f('winamp.pls'));
      expect([for (final e in p.entries) e.title], ['The River Remembers', '']);
      expect(p.entries[1].path, r'D:\festival\films\salt.mkv');
      final a = readPlaylistFile(_f('wmp.asx'));
      expect([for (final e in a.entries) '${e.title} ${e.inS} ${e.outS}'], ['The River Remembers 12.5 5700.0', 'Salt null null']);
      expect(parsePlaylist('just text', 'xspf', base).problems.single, startsWith('not a xspf playlist'));
    });

    Show show() => ShowFile.parse(jsonEncode({
          'format': 'ecoframes-show',
          'version': 2,
          'title': 'Day 1',
          'items': [
            {'id': 'a', 'title': 'River', 'film': r'D:\festival\films\river.mkv', 'in_s': 12.5, 'out_s': 5700, 'start_at': '21:00', 'end_action': 'next', 'cues': [{'at': 'end-30', 'prompt': 'Lights up'}]},
            {'id': 'i', 'kind': 'intermission', 'title': 'Break', 'intermission': {'length_s': 600, 'end': 'auto'}},
            {'id': 'b', 'title': 'Salt', 'film': r'D:\festival\films\salt.mkv', 'end_action': 'holding'},
          ],
        }));

    test('M3U8 written: the films with VLC\'s start and stop; what it cannot carry listed', () {
      final m = writeM3u8(show(), playlistDir: r'D:\festival');
      expect(m.split('\n'), [
        '#EXTM3U', '#PLAYLIST:Day 1', '#EXTINF:5688,River', '#EXTVLCOPT:start-time=12.5', '#EXTVLCOPT:stop-time=5700',
        if (Platform.isWindows) 'films/river.mkv' else r'D:\festival\films\river.mkv',
        '#EXTINF:-1,Salt', if (Platform.isWindows) 'films/salt.mkv' else r'D:\festival\films\salt.mkv', '',
      ]);
      final lost = lostIn(show(), 'm3u8');
      expect(lost.keys.toSet(), {'timed_starts', 'cues', 'intermissions', 'end_actions'});
      expect(lost['intermissions'], ['Break']);
    });

    test('XSPF written and read back: every item as it was (our extension); other players see the films', () {
      final x = writeXspf(show());
      expect(x, contains('<location>file:///D:/festival/films/river.mkv</location>'));
      expect(x, contains('<vlc:option>start-time=12.5</vlc:option>'));
      final back = parsePlaylist(x, 'xspf', r'D:\elsewhere');
      expect(back.entries, hasLength(3));
      final items = [for (final e in back.entries) e.toItem()];
      expect(items[0]['start_at'], '21:00');
      expect(items[0]['cues'], [{'at': 'end-30', 'prompt': 'Lights up'}]);
      expect(items[1]['kind'], 'intermission');
      expect((items[1]['intermission']! as Map)['length_s'], 600);
      // added to a show: new ids where they are taken
      final root = jsonDecode(ShowFile.encode(show())) as Map<String, Object?>;
      final next = AddItems(items, source: 'day1.xspf').applyTo(root);
      expect([for (final it in next['items']! as List) (it as Map)['id']], ['a', 'i', 'b', 'river', 'intermission', 'salt']);
    });
  });
}
