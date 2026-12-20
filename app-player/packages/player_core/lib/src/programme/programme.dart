// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Programme import (ADR-0027 point 2; 0.33.0, P11y; the design notes of the player "Version 0.33.0 (P11y)"): the
/// festival's programme as a CSV or XLSX template (one row per film per screening; a shorts block's films
/// share a screening id; `;` or `,`, UTF-8 with or without a byte-order mark, or Greek Windows-1253) or as
/// an ICS calendar (Europe/Athens), turned into one show file per venue and show day with timed starts,
/// the pre-show template named per screening and the programme's promises (the audio versions) kept on
/// each film for the pre-show checks.
library;

import 'dart:convert';
import 'dart:io';

import '../show/show.dart';
import '../show/show_editing.dart' show newItemId;
import '../show/show_file.dart';
import '../time/athens.dart';
import 'films_folder.dart';
import 'text_files.dart';

/// One row of the programme (one film of one screening).
class ProgrammeRow {
  ProgrammeRow({required this.line});

  /// The row's line in the file (1 = the header), or the event's number in an ICS.
  final int line;
  ShowDate? date;
  ClockTime? start;
  String venue = '';
  String hall = '';
  String screening = '';
  String film = '';
  String originalTitle = '';
  String director = '';
  int? runtimeMin;
  String file = '';
  List<String> languages = const [];
  String subtitles = '';
  List<String> audio = const [];
  String accessibility = '';
  String qaGuest = '';
  String preShow = '';
  String sponsor = '';
  String notes = '';

  /// The show day: a screening before 06:00 belongs to the evening before (as the timed starts).
  ShowDate? get showDay {
    final d = date, s = start;
    if (d == null || s == null) return d;
    if (s.hour >= showDayStartHour) return d;
    final x = DateTime.utc(d.year, d.month, d.day).subtract(const Duration(days: 1));
    return ShowDate(x.year, x.month, x.day);
  }

  Map<String, Object?> programmeJson() => {
        if (screening.isNotEmpty) 'screening': screening,
        if (originalTitle.isNotEmpty) 'original_title': originalTitle,
        if (director.isNotEmpty) 'director': director,
        'runtime_min': ?runtimeMin,
        if (languages.isNotEmpty) 'languages': languages,
        if (subtitles.isNotEmpty) 'subtitles': subtitles,
        if (audio.isNotEmpty) 'promised_audio': audio,
        if (accessibility.isNotEmpty) 'accessibility': accessibility,
        if (qaGuest.isNotEmpty) 'qa_guest': qaGuest,
        if (sponsor.isNotEmpty) 'sponsor': sponsor,
        if (hall.isNotEmpty) 'hall': hall,
        if (notes.isNotEmpty) 'notes': notes,
        'row': line,
      };
}

/// A programme as read: its rows, what could not be read (by line), the columns found.
class Programme {
  Programme({required this.rows, required this.problems, this.columns = const [], this.encoding = '', this.source = ''});

  final List<ProgrammeRow> rows;

  /// "line 4: the time "25:00" is not a time".
  final List<String> problems;

  /// The fields the header gave (date, start, venue, ...); unknown columns are named in [problems]? no: in [ignored].
  final List<String> columns;
  final String encoding;
  final String source;
  List<String> ignored = const [];
}

/// The programme's fields and the column names each takes (English and Greek; case, accents and spaces
/// do not matter).
const programmeColumns = <String, List<String>>{
  'date': ['date', 'day', 'ημερομηνια', 'ημερα'],
  'start': ['start', 'time', 'start time', 'starts', 'ωρα', 'εναρξη', 'ωρα εναρξης'],
  'venue': ['venue', 'cinema', 'place', 'location', 'χωρος', 'κινηματογραφος', 'τοποθεσια'],
  'hall': ['hall', 'room', 'screen', 'αιθουσα'],
  'screening': ['screening', 'screening id', 'block', 'session', 'προβολη', 'κωδικος προβολης', 'μπλοκ'],
  'film': ['film', 'title', 'film title', 'ταινια', 'τιτλος'],
  'original_title': ['original title', 'original', 'πρωτοτυπος τιτλος'],
  'director': ['director', 'directors', 'σκηνοθετης', 'σκηνοθεσια'],
  'runtime': ['runtime', 'duration', 'length', 'minutes', 'min', 'διαρκεια', 'λεπτα'],
  'file': ['file', 'path', 'film file', 'αρχειο'],
  'languages': ['languages', 'language', 'γλωσσες', 'γλωσσα'],
  'subtitles': ['subtitles', 'subs', 'υποτιτλοι'],
  'audio': ['audio', 'audio versions', 'versions', 'sound', 'εκδοχες', 'ηχος', 'εκδοχες ηχου'],
  'accessibility': ['accessibility', 'access', 'προσβασιμοτητα'],
  'qa': ['q&a', 'qa', 'q & a', 'guest', 'q&a guest', 'συζητηση', 'καλεσμενος'],
  'pre_show': ['pre-show', 'preshow', 'pre show', 'pre_show', 'template', 'pre-show template', 'πριν την προβολη', 'προτυπο'],
  'sponsor': ['sponsor', 'χορηγος'],
  'notes': ['notes', 'note', 'remarks', 'σημειωσεις', 'παρατηρησεις'],
};

const _accents = {'ά': 'α', 'έ': 'ε', 'ή': 'η', 'ί': 'ι', 'ό': 'ο', 'ύ': 'υ', 'ώ': 'ω', 'ϊ': 'ι', 'ϋ': 'υ', 'ΐ': 'ι', 'ΰ': 'υ', 'ς': 'σ'};

/// [s] lower case, without Greek accents, single spaces.
String plainKey(String s) {
  final b = StringBuffer();
  for (final ch in s.toLowerCase().trim().split('')) {
    b.write(_accents[ch] ?? ch);
  }
  return b.toString().replaceAll(RegExp(r'[\s_]+'), ' ').replaceAll(RegExp(r'[:.]$'), '');
}

String? _fieldOf(String header) {
  final k = plainKey(header);
  for (final e in programmeColumns.entries) {
    if (e.value.any((v) => plainKey(v) == k) || e.key == k.replaceAll(' ', '_')) return e.key;
  }
  return null;
}

// ---- values ------------------------------------------------------------------------------------------

/// "2026-10-07", "07/10/2026", "7.10.2026", "7-10-26" (day first, as in Greece), or an Excel serial day.
ShowDate? parseProgrammeDate(String s) {
  final t = s.trim();
  if (t.isEmpty) return null;
  final iso = ShowDate.tryParse(t.length >= 10 ? t.substring(0, 10) : t);
  if (iso != null) return iso;
  final m = RegExp(r'^(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{2}|\d{4})$').firstMatch(t);
  if (m != null) {
    var y = int.parse(m[3]!);
    if (y < 100) y += 2000;
    final d = int.parse(m[1]!), mo = int.parse(m[2]!);
    if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
    return ShowDate.tryParse('$y-${mo.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}');
  }
  final serial = double.tryParse(t);
  if (serial != null && serial > 20000 && serial < 80000) {
    final d = DateTime.utc(1899, 12, 30).add(Duration(days: serial.floor()));
    return ShowDate(d.year, d.month, d.day);
  }
  return null;
}

/// "21:00", "21.00", "9:00 pm", "2100", or an Excel day fraction (0.875).
ClockTime? parseProgrammeTime(String s) {
  final t = s.trim().toLowerCase();
  if (t.isEmpty) return null;
  final frac = double.tryParse(t);
  if (frac != null && frac >= 0 && frac < 1 && t.contains('.')) {
    final secs = (frac * 86400).round();
    return ClockTime(secs ~/ 3600 % 24, secs ~/ 60 % 60, 0);
  }
  final m = RegExp(r'^(\d{1,2})[:.](\d{2})(?:[:.](\d{2}))?\s*(am|pm|πμ|μμ)?$').firstMatch(t) ??
      RegExp(r'^(\d{2})(\d{2})()\s*(am|pm)?$').firstMatch(t);
  if (m == null) return null;
  var h = int.parse(m[1]!);
  final mi = int.parse(m[2]!);
  final se = (m[3] == null || m[3]!.isEmpty) ? 0 : int.parse(m[3]!);
  final ap = m[4];
  if (ap == 'pm' || ap == 'μμ') h = h % 12 + 12;
  if (ap == 'am' || ap == 'πμ') h = h % 12;
  if (h > 23 || mi > 59 || se > 59) return null;
  return ClockTime(h, mi, se);
}

/// "95", "95'", "95 min", "1:35", "1h35" (minutes).
int? parseRuntime(String s) {
  final t = s.trim().toLowerCase();
  if (t.isEmpty) return null;
  final hm = RegExp(r'^(\d+)\s*(?::|h|ω)\s*(\d{1,2})').firstMatch(t);
  if (hm != null) return int.parse(hm[1]!) * 60 + int.parse(hm[2]!);
  final m = RegExp(r'^(\d+)').firstMatch(t);
  return m == null ? null : int.parse(m[1]!);
}

List<String> splitList(String s) => [for (final x in s.split(RegExp(r'[,;/|+]'))) if (x.trim().isNotEmpty) x.trim()];

// ---- CSV and XLSX ------------------------------------------------------------------------------------

/// The records of CSV [text] with [sep] (quotes, doubled quotes, line breaks inside quotes).
List<List<String>> parseCsv(String text, String sep) {
  final out = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var q = false;
  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (q) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          q = false;
        }
      } else {
        cell.write(ch);
      }
    } else if (ch == '"') {
      q = true;
    } else if (ch == sep) {
      row.add(cell.toString());
      cell.clear();
    } else if (ch == '\n' || ch == '\r') {
      if (ch == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      row.add(cell.toString());
      cell.clear();
      out.add(row);
      row = <String>[];
    } else {
      cell.write(ch);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) {
    row.add(cell.toString());
    out.add(row);
  }
  return out;
}

/// `;` when the header line has more of them than of `,` (Greek Excel), else `,`; a tab for TSV.
String csvSeparator(String text) {
  final nl = text.indexOf(RegExp(r'[\r\n]'));
  final head = nl < 0 ? text : text.substring(0, nl);
  final counts = {';': ';'.allMatches(head).length, ',': ','.allMatches(head).length, '\t': '\t'.allMatches(head).length};
  return counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
}

Programme parseProgrammeCsv(List<int> bytes, {String source = ''}) {
  final d = decodeText(bytes);
  final text = d.text.startsWith('﻿') ? d.text.substring(1) : d.text;
  final p = programmeFromTable(parseCsv(text, csvSeparator(text)), source: source);
  return Programme(rows: p.rows, problems: p.problems, columns: p.columns, encoding: d.encoding, source: source)..ignored = p.ignored;
}

/// The first sheet of an XLSX workbook as a table of texts.
List<List<String>> readXlsx(List<int> bytes) {
  final files = readZip(bytes);
  String? text(String name) => files[name] == null ? null : utf8.decode(files[name]!, allowMalformed: true);
  final shared = <String>[];
  final ss = text('xl/sharedStrings.xml');
  if (ss != null) {
    for (final si in parseXml(ss).childrenNamed('si')) {
      shared.add([for (final t in si.all('t')) t.text].join());
    }
  }
  // The first sheet in the workbook's order.
  var sheetPath = 'xl/worksheets/sheet1.xml';
  final wb = text('xl/workbook.xml');
  final rels = text('xl/_rels/workbook.xml.rels');
  if (wb != null && rels != null) {
    final first = parseXml(wb).all('sheet').firstOrNull;
    final rid = first?.attr('id');
    final rel = parseXml(rels).all('Relationship').where((r) => r.attr('Id') == rid).firstOrNull;
    final target = rel?.attr('Target');
    if (target != null) sheetPath = target.startsWith('/') ? target.substring(1) : 'xl/$target';
  }
  final sheet = text(sheetPath);
  if (sheet == null) throw FormatException('no sheet in the workbook ($sheetPath)');
  final rows = <List<String>>[];
  for (final r in parseXml(sheet).all('row')) {
    final cells = <int, String>{};
    var next = 0;
    for (final c in r.childrenNamed('c')) {
      final ref = c.attr('r');
      var col = next;
      if (ref != null) {
        final letters = RegExp(r'^[A-Z]+').firstMatch(ref)?[0] ?? 'A';
        col = 0;
        for (final ch in letters.codeUnits) {
          col = col * 26 + (ch - 64);
        }
        col -= 1;
      }
      next = col + 1;
      final t = c.attr('t');
      final v = c.child('v')?.text ?? '';
      cells[col] = switch (t) {
        's' => (int.tryParse(v) ?? -1) >= 0 && int.parse(v) < shared.length ? shared[int.parse(v)] : '',
        'inlineStr' => c.child('is')?.allText ?? '',
        'b' => v == '1' ? 'TRUE' : 'FALSE',
        _ => v,
      };
    }
    final width = cells.isEmpty ? 0 : cells.keys.reduce((a, b) => a > b ? a : b) + 1;
    rows.add([for (var i = 0; i < width; i++) cells[i] ?? '']);
  }
  return rows;
}

Programme parseProgrammeXlsx(List<int> bytes, {String source = ''}) {
  final List<List<String>> table;
  try {
    table = readXlsx(bytes);
  } on FormatException catch (e) {
    return Programme(rows: const [], problems: ['the workbook could not be read: ${e.message}'], source: source);
  }
  final p = programmeFromTable(table, source: source);
  return Programme(rows: p.rows, problems: p.problems, columns: p.columns, encoding: 'xlsx', source: source)..ignored = p.ignored;
}

/// The rows of a table whose first non-empty row is the header.
Programme programmeFromTable(List<List<String>> table, {String source = ''}) {
  final problems = <String>[];
  var h = table.indexWhere((r) => r.any((c) => c.trim().isNotEmpty));
  if (h < 0) return Programme(rows: const [], problems: ['the file has no rows'], source: source);
  final header = table[h];
  final fields = <int, String>{};
  final ignored = <String>[];
  for (var i = 0; i < header.length; i++) {
    final f = _fieldOf(header[i]);
    if (f != null && !fields.containsValue(f)) {
      fields[i] = f;
    } else if (header[i].trim().isNotEmpty) {
      ignored.add(header[i].trim());
    }
  }
  for (final need in ['date', 'start', 'venue', 'film']) {
    if (!fields.containsValue(need)) problems.add('no "$need" column (the header: ${header.where((x) => x.trim().isNotEmpty).join(', ')})');
  }
  final rows = <ProgrammeRow>[];
  for (var i = h + 1; i < table.length; i++) {
    final cells = table[i];
    if (cells.every((c) => c.trim().isEmpty)) continue;
    final v = <String, String>{for (final e in fields.entries) e.value: e.key < cells.length ? cells[e.key].trim() : ''};
    rows.add(_row(v, i + 1, problems));
  }
  return Programme(rows: rows, problems: problems, columns: fields.values.toList(), source: source)..ignored = ignored;
}

ProgrammeRow _row(Map<String, String> v, int line, List<String> problems) {
  final r = ProgrammeRow(line: line);
  String g(String k) => v[k] ?? '';
  r.date = parseProgrammeDate(g('date'));
  if (r.date == null) problems.add('line $line: the date "${g('date')}" is not a date (2026-10-07 or 07/10/2026)');
  r.start = parseProgrammeTime(g('start'));
  if (r.start == null) problems.add('line $line: the time "${g('start')}" is not a time (21:00)');
  r.venue = g('venue');
  if (r.venue.isEmpty) problems.add('line $line: no venue');
  r.film = g('film');
  if (r.film.isEmpty) problems.add('line $line: no film');
  r.hall = g('hall');
  r.screening = g('screening');
  r.originalTitle = g('original_title');
  r.director = g('director');
  r.runtimeMin = parseRuntime(g('runtime'));
  if (g('runtime').isNotEmpty && r.runtimeMin == null) problems.add('line $line: the runtime "${g('runtime')}" is not minutes');
  r.file = g('file');
  r.languages = splitList(g('languages'));
  r.subtitles = g('subtitles');
  r.audio = splitList(g('audio'));
  r.accessibility = g('accessibility');
  r.qaGuest = g('qa');
  r.preShow = g('pre_show');
  r.sponsor = g('sponsor');
  r.notes = g('notes');
  return r;
}

// ---- ICS ---------------------------------------------------------------------------------------------

/// An ICS calendar's events as programme rows: DTSTART (TZID=Europe/Athens, a UTC time with Z, or a
/// floating time read as Athens), SUMMARY = the film, LOCATION = the venue (", hall" or " - hall" after
/// it), UID = the screening, and `Field: value` lines of DESCRIPTION for the other columns.
Programme parseProgrammeIcs(List<int> bytes, {String source = ''}) {
  final text = decodeText(bytes).text.replaceAll('\r\n', '\n').replaceAll('\n ', '').replaceAll('\n\t', '');
  final problems = <String>[];
  final rows = <ProgrammeRow>[];
  var n = 0;
  Map<String, (String, Map<String, String>)>? ev;
  for (final line in text.split('\n')) {
    if (line.trim() == 'BEGIN:VEVENT') {
      ev = {};
      continue;
    }
    if (line.trim() == 'END:VEVENT') {
      if (ev != null) rows.add(_icsRow(ev, ++n, problems));
      ev = null;
      continue;
    }
    if (ev == null) continue;
    final c = line.indexOf(':');
    if (c <= 0) continue;
    final head = line.substring(0, c).split(';');
    final params = <String, String>{
      for (final x in head.skip(1))
        if (x.contains('=')) x.substring(0, x.indexOf('=')).toUpperCase(): x.substring(x.indexOf('=') + 1).replaceAll('"', ''),
    };
    ev[head.first.toUpperCase()] = (line.substring(c + 1), params);
  }
  if (rows.isEmpty && problems.isEmpty) problems.add('no event (VEVENT) in the calendar');
  return Programme(rows: rows, problems: problems, columns: const ['date', 'start', 'venue', 'film', 'screening'], encoding: 'ics', source: source);
}

String _icsText(String s) => s.replaceAll(r'\n', '\n').replaceAll(r'\N', '\n').replaceAll(r'\,', ',').replaceAll(r'\;', ';').replaceAll(r'\\', r'\');

ProgrammeRow _icsRow(Map<String, (String, Map<String, String>)> ev, int n, List<String> problems) {
  final r = ProgrammeRow(line: n);
  final dt = ev['DTSTART'];
  if (dt != null) {
    final m = RegExp(r'^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})(Z)?)?').firstMatch(dt.$1.trim());
    if (m != null) {
      final y = int.parse(m[1]!), mo = int.parse(m[2]!), d = int.parse(m[3]!);
      if (m[4] == null) {
        r.date = ShowDate(y, mo, d);
      } else if (m[7] == 'Z') {
        final local = AthensTime(DateTime.utc(y, mo, d, int.parse(m[4]!), int.parse(m[5]!), int.parse(m[6]!)));
        r.date = local.date;
        r.start = ClockTime(local.hour, local.minute, local.second);
      } else {
        final tz = dt.$2['TZID'];
        if (tz != null && tz != 'Europe/Athens') problems.add('event $n: the time zone $tz is read as Europe/Athens');
        r.date = ShowDate(y, mo, d);
        r.start = ClockTime(int.parse(m[4]!), int.parse(m[5]!), int.parse(m[6]!));
      }
    }
  }
  if (r.date == null) problems.add('event $n: no start date (DTSTART)');
  if (r.start == null) problems.add('event $n: no start time (DTSTART with a time)');
  r.film = _icsText(ev['SUMMARY']?.$1 ?? '').trim();
  if (r.film.isEmpty) problems.add('event $n: no film (SUMMARY)');
  final loc = _icsText(ev['LOCATION']?.$1 ?? '').trim();
  final split = RegExp(r'\s*(?:,| - | – )\s*').firstMatch(loc);
  r.venue = split == null ? loc : loc.substring(0, split.start);
  if (split != null) r.hall = loc.substring(split.end);
  if (r.venue.isEmpty) problems.add('event $n: no venue (LOCATION)');
  r.screening = (ev['UID']?.$1 ?? '').trim();
  final end = ev['DTEND']?.$1;
  if (end != null && r.start != null) {
    final m = RegExp(r'T(\d{2})(\d{2})').firstMatch(end);
    if (m != null) {
      var mins = int.parse(m[1]!) * 60 + int.parse(m[2]!) - (r.start!.hour * 60 + r.start!.minute);
      if (mins < 0) mins += 1440;
      if (mins > 0) r.runtimeMin = mins;
    }
  }
  final desc = _icsText(ev['DESCRIPTION']?.$1 ?? '');
  for (final l in desc.split('\n')) {
    final c = l.indexOf(':');
    if (c <= 0) continue;
    final f = _fieldOf(l.substring(0, c));
    final v = l.substring(c + 1).trim();
    switch (f) {
      case 'original_title':
        r.originalTitle = v;
      case 'director':
        r.director = v;
      case 'runtime':
        r.runtimeMin = parseRuntime(v) ?? r.runtimeMin;
      case 'file':
        r.file = v;
      case 'languages':
        r.languages = splitList(v);
      case 'subtitles':
        r.subtitles = v;
      case 'audio':
        r.audio = splitList(v);
      case 'accessibility':
        r.accessibility = v;
      case 'qa':
        r.qaGuest = v;
      case 'pre_show':
        r.preShow = v;
      case 'sponsor':
        r.sponsor = v;
      case 'hall':
        r.hall = v;
      case 'screening':
        r.screening = v;
      case 'notes':
        r.notes = v;
    }
  }
  return r;
}

/// The programme file at [path] by its extension: .csv/.txt/.tsv, .xlsx, .ics.
Programme readProgrammeFile(String path) {
  final bytes = File(path).readAsBytesSync();
  final ext = path.toLowerCase().split('.').last;
  return switch (ext) {
    'xlsx' => parseProgrammeXlsx(bytes, source: path),
    'ics' || 'ical' => parseProgrammeIcs(bytes, source: path),
    _ => parseProgrammeCsv(bytes, source: path),
  };
}

// ---- the promises (the programme's audio versions) -------------------------------------------------

/// A promised version: a language (ISO 639-2/T, e.g. `ell`) and/or a role (`ad`, `hoh`, `kids`, `easy`).
typedef Promise = ({String token, String? lang, String? role});

const _langs = {
  'el': 'ell', 'gr': 'ell', 'gre': 'ell', 'ell': 'ell', 'greek': 'ell', 'ελληνικα': 'ell', 'ελ': 'ell', //
  'en': 'eng', 'eng': 'eng', 'english': 'eng', 'αγγλικα': 'eng', 'αγγ': 'eng', 'int': 'eng',
  'fr': 'fra', 'fre': 'fra', 'fra': 'fra', 'french': 'fra', 'γαλλικα': 'fra',
  'de': 'deu', 'ger': 'deu', 'deu': 'deu', 'german': 'deu', 'γερμανικα': 'deu',
  'it': 'ita', 'ita': 'ita', 'italian': 'ita', 'ιταλικα': 'ita',
  'es': 'spa', 'spa': 'spa', 'spanish': 'spa', 'ισπανικα': 'spa',
  'pt': 'por', 'por': 'por', 'portuguese': 'por', 'πορτογαλικα': 'por',
  'ru': 'rus', 'rus': 'rus', 'russian': 'rus', 'ρωσικα': 'rus',
  'tr': 'tur', 'tur': 'tur', 'turkish': 'tur', 'τουρκικα': 'tur',
  'ar': 'ara', 'ara': 'ara', 'arabic': 'ara', 'αραβικα': 'ara',
  'uk': 'ukr', 'ukr': 'ukr', 'ukrainian': 'ukr', 'ουκρανικα': 'ukr',
  'zh': 'zho', 'chi': 'zho', 'zho': 'zho', 'chinese': 'zho', 'κινεζικα': 'zho',
  'ja': 'jpn', 'jpn': 'jpn', 'japanese': 'jpn', 'ιαπωνικα': 'jpn',
  'nl': 'nld', 'dut': 'nld', 'nld': 'nld', 'dutch': 'nld',
  'sq': 'sqi', 'alb': 'sqi', 'sqi': 'sqi', 'albanian': 'sqi', 'αλβανικα': 'sqi',
  'bg': 'bul', 'bul': 'bul', 'bulgarian': 'bul', 'βουλγαρικα': 'bul',
  'ro': 'ron', 'rum': 'ron', 'ron': 'ron', 'romanian': 'ron', 'ρουμανικα': 'ron',
  'fa': 'fas', 'per': 'fas', 'fas': 'fas', 'persian': 'fas', 'περσικα': 'fas',
  'gsg': 'gsg', 'sign': 'gsg', 'νοηματικη': 'gsg',
};

const _roles = {
  'ad': 'ad', 'audio description': 'ad', 'vi': 'ad', 'vi-n': 'ad', 'ακουστικη περιγραφη': 'ad', 'ακ': 'ad', 'ap': 'ad', //
  'hi': 'hoh', 'hoh': 'hoh', 'sdh': 'hoh', 'hearing impaired': 'hoh', 'βαρηκοοι': 'hoh',
  'kids': 'kids', 'children': 'kids', 'παιδικα': 'kids', 'παιδια': 'kids',
  'easy': 'easy', 'easy to read': 'easy', 'easy language': 'easy', 'απλα': 'easy', 'ευκολα': 'easy',
};

/// [tokens] (EL, EN, AD, "EL AD", Ελληνικά, ...) as promises.
List<Promise> parsePromises(List<String> tokens) {
  final out = <Promise>[];
  for (final t in tokens) {
    final k = plainKey(t);
    if (_roles.containsKey(k)) {
      out.add((token: t, lang: null, role: _roles[k]));
      continue;
    }
    if (_langs.containsKey(k)) {
      out.add((token: t, lang: _langs[k], role: null));
      continue;
    }
    // "EL AD", "EN-HI": a language and a role
    final parts = k.split(RegExp(r'[\s\-]+'));
    String? lang, role;
    for (final p in parts) {
      lang ??= _langs[p];
      role ??= _roles[p];
    }
    out.add((token: t, lang: lang, role: role));
  }
  return out;
}

/// The promises [promised] that the film's read versions [versions] (each: `language`, `role`) do not
/// keep. A promise this player cannot read (no language, no role) is kept apart in [unknown].
({List<Promise> missing, List<Promise> unknown}) checkPromises(List<Promise> promised, List<Map<String, Object?>> versions) {
  final missing = <Promise>[];
  final unknown = <Promise>[];
  for (final p in promised) {
    if (p.lang == null && p.role == null) {
      unknown.add(p);
      continue;
    }
    final ok = versions.any((v) {
      final l = '${v['language'] ?? ''}';
      final r = '${v['role'] ?? ''}';
      return (p.lang == null || l == p.lang) && (p.role == null || r == p.role);
    });
    if (!ok) missing.add(p);
  }
  return (missing: missing, unknown: unknown);
}

// ---- one show file per venue and day ------------------------------------------------------------

/// One show file the import makes: a venue's show day.
class ProgrammeShow {
  ProgrammeShow({required this.day, required this.venue, required this.venueId, required this.rows, required this.root, required this.fileName});

  final ShowDate day;
  final String venue;

  /// The venue library's id this venue matched; else an id made from the name (the pre-show check then
  /// asks for the venue's file).
  final String venueId;
  final List<ProgrammeRow> rows;
  final Map<String, Object?> root;
  final String fileName;

  int get screenings => {for (final r in rows) r.screening.isEmpty ? 'line${r.line}' : r.screening}.length;
  bool venueKnown = false;
  List<String> notes = const [];

  /// 0.56.5 (F26): the films found for its rows (the open show's, or the films folder's) and how.
  List<({int line, String title, String path, FilmFoundBy by})> found = const [];
}

/// The programme's venue-days as show files (rows with problems left out). [venueOf] finds a venue of the
/// library by the programme's name (null = none); [filmsDir] = the folder relative film paths are under
/// (the programme file's); films without a file get `<title>.mkv` next to the show file.
/// 0.56.5 (F26): a row whose file is not there takes the film [findProgrammeFilm] finds: [openShow] (the open show's
/// films by title) and [folderFilms] (a films folder's, [scanFilmsFolder]); [ProgrammeShow.found] says which and how.
List<ProgrammeShow> programmeShows(Programme p,
    {String? Function(String name)? venueOf,
    String? filmsDir,
    String festivalLanguage = 'ell',
    List<FolderFilm> folderFilms = const [],
    Map<String, String> openShow = const {}}) {
  final groups = <(String, String), List<ProgrammeRow>>{};
  for (final r in p.rows) {
    final day = r.showDay;
    if (day == null || r.start == null || r.venue.isEmpty || r.film.isEmpty) continue;
    groups.putIfAbsent(('$day', r.venue), () => []).add(r);
  }
  final out = <ProgrammeShow>[];
  final keys = groups.keys.toList()..sort((a, b) => a.$1 == b.$1 ? a.$2.compareTo(b.$2) : a.$1.compareTo(b.$1));
  for (final k in keys) {
    final rows = groups[k]!;
    final day = ShowDate.tryParse(k.$1)!;
    final known = venueOf?.call(k.$2);
    final venueId = known ?? _slug(k.$2);
    // Screenings in time order (a shorts block's films keep the file's order).
    int mins(ProgrammeRow r) {
      final s = r.start!;
      final m = s.hour * 60 + s.minute;
      return s.hour < showDayStartHour ? m + 1440 : m;
    }

    final order = <String, List<ProgrammeRow>>{};
    final sorted = [...rows]..sort((a, b) => mins(a) != mins(b) ? mins(a).compareTo(mins(b)) : a.line.compareTo(b.line));
    for (final r in sorted) {
      order.putIfAbsent(r.screening.isEmpty ? 'line${r.line}' : r.screening, () => []).add(r);
    }
    final notes = <String>[];
    final found = <({int line, String title, String path, FilmFoundBy by})>[];
    final taken = <String>{};
    final items = <Map<String, Object?>>[];
    for (final s in order.values) {
      for (var i = 0; i < s.length; i++) {
        final r = s[i];
        var film = r.file;
        final given = film.isEmpty ? null : (filmsDir != null && !_isAbsolute(film) ? '$filmsDir${Platform.pathSeparator}$film' : film);
        final hit = given != null && File(given).existsSync() ? null : findProgrammeFilm(r, folderFilms, openShow: openShow);
        if (hit != null) {
          film = hit.path;
          found.add((line: r.line, title: r.film, path: hit.path, by: hit.by));
        } else if (film.isEmpty) {
          film = '${r.film.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}.mkv';
          notes.add('line ${r.line}: no file for "${r.film}": $film expected next to the show file');
        } else if (filmsDir != null && !_isAbsolute(film)) {
          film = '$filmsDir${Platform.pathSeparator}$film';
        }
        final id = newItemId(film, taken);
        taken.add(id);
        items.add({
          'id': id,
          'title': r.film,
          'film': film,
          'subtitles': <Object?>[],
          'in_s': null,
          'out_s': null,
          'end_action': i == s.length - 1 ? 'holding' : 'next',
          'start_at': i == 0 ? '${r.start}' : null,
          'programme': r.programmeJson(),
          if (i == 0 && r.preShow.isNotEmpty) 'pre_show': {'template': r.preShow},
        });
      }
    }
    final base = jsonDecode(ShowFile.encode(Show(title: '${k.$2} ${_dateLabel(day)}', schedule: ScheduleConfig(date: day)))) as Map<String, Object?>;
    final root = <String, Object?>{
      ...base,
      'venue': venueId,
      if (festivalLanguage != 'ell') 'names': {'festival_language': festivalLanguage},
      'items': items,
    };
    out.add(ProgrammeShow(
      day: day,
      venue: k.$2,
      venueId: venueId,
      rows: rows,
      root: root,
      fileName: '$day-$venueId.show.json',
    )
      ..venueKnown = known != null
      ..notes = notes
      ..found = found);
  }
  return out;
}

String _dateLabel(ShowDate d) => '$d';

bool _isAbsolute(String p) => p.startsWith('/') || p.startsWith(r'\') || RegExp(r'^[A-Za-z]:[\\/]').hasMatch(p);

String _slug(String name) {
  const greek = {
    'α': 'a', 'β': 'v', 'γ': 'g', 'δ': 'd', 'ε': 'e', 'ζ': 'z', 'η': 'i', 'θ': 'th', 'ι': 'i', 'κ': 'k', 'λ': 'l', //
    'μ': 'm', 'ν': 'n', 'ξ': 'x', 'ο': 'o', 'π': 'p', 'ρ': 'r', 'σ': 's', 'τ': 't', 'υ': 'y', 'φ': 'f', 'χ': 'ch', 'ψ': 'ps',
    'ω': 'o',
  };
  final b = StringBuffer();
  for (final ch in plainKey(name).split('')) {
    b.write(greek[ch] ?? ch);
  }
  var s = b.toString().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
  if (s.length > 40) s = s.substring(0, 40).replaceAll(RegExp(r'-+$'), '');
  return s.isEmpty ? 'venue' : s;
}
