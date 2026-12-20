// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The day's exports (ADR-0027 point 2; 0.33.0, P11y): the run sheet (HTML to print or turn into a PDF,
/// and CSV for Excel: `;` and a byte-order mark, as Greek Excel reads it), the staff calendar (ICS,
/// Europe/Athens, with an alarm) and the usher sheet (large type: start, end, intermission, which app
/// channel carries which language). Made from the show as the player has it (pre-shows expanded). English
/// here; the app gives Greek ([SheetText] overridden).
library;

import 'dart:convert';

import '../show/show.dart';
import '../time/athens.dart';
import '../tracks/film_proposal.dart' show FilmTracksRecord;

/// One line of the run sheet.
class SheetRow {
  SheetRow({required this.item, required this.at, required this.lengthS, required this.fromTemplate});

  final ShowItem item;

  /// Seconds after the show day's midnight (past 24 h after midnight); null = not known (no time before it).
  final int? at;
  final int? lengthS;
  final bool fromTemplate;

  int? get endsAt => at == null || lengthS == null ? null : at! + lengthS!;
}

/// The words of the exports.
class SheetText {
  const SheetText();

  String get lang => 'en';
  String get runSheet => 'Run sheet';
  String get usherSheet => 'Usher sheet';
  List<String> get columns => const ['Time', 'Item', 'Kind', 'Length', 'Ends', 'Then', 'Notes'];
  String kind(ShowItem it, {required bool fromTemplate}) => it.isIntermission
      ? (fromTemplate ? 'pre-show' : 'intermission')
      : (fromTemplate ? 'pre-show film' : 'film');
  String then(ShowItem it) => it.isIntermission
      ? ((it.intermission?.end ?? IntermissionEnd.go) == IntermissionEnd.auto ? 'goes on by itself' : 'GO')
      : switch (it.endAction) {
          EndAction.next => 'next plays',
          EndAction.cueNext => 'next cued',
          EndAction.hold => 'holds the last frame',
          EndAction.black => 'black',
          EndAction.holding => 'holding picture',
        };
  String qa(String guest) => 'Q&A: $guest';
  String promised(String list) => 'promised: $list';
  String preShow(String template) => 'pre-show: $template';
  String prompt(String text) => 'prompt: $text';
  String announce(String id) => 'announcement: $id';
  String hall(String h) => 'hall $h';
  String get timedStart => 'timed start';
  String madeBy(String when) => 'Made by the EcoFrames Show Player on $when.';
  String get screening => 'Screening';
  String get starts => 'Starts';
  String get doors => 'Pre-show from';
  String get ends => 'Ends about';
  String get intermission => 'Intermission';
  String intermissionLine(String at, int min) => '$at, $min min';
  String get languages => 'Listen on the app';
  String get noVersions => 'the film\'s versions are not read yet';

  /// 0.56.5 (F25): a film on the usher sheet without a planned start.
  String get timeNotSet => 'time not set';
  String channel(String name, String language, {required bool phonesOnly}) => '$name: $language${phonesOnly ? ' (phones only)' : ''}';
  String languageName(String code) => const {
        'ell': 'Greek', 'eng': 'English', 'fra': 'French', 'deu': 'German', 'ita': 'Italian', 'spa': 'Spanish', //
        'por': 'Portuguese', 'rus': 'Russian', 'tur': 'Turkish', 'ara': 'Arabic', 'ukr': 'Ukrainian', 'zho': 'Chinese',
        'jpn': 'Japanese', 'nld': 'Dutch', 'sqi': 'Albanian', 'bul': 'Bulgarian', 'ron': 'Romanian', 'fas': 'Persian',
      }[code] ??
      code;
  String role(String r) => const {'ad': 'audio description', 'hoh': 'hard of hearing', 'kids': 'for children', 'easy': 'easy language'}[r] ?? r;
  String eventDescription({String? preShowAt, String? qa, String? versions}) => [
        if (preShowAt != null) 'Pre-show from $preShowAt',
        if (qa != null) 'Q&A: $qa',
        if (versions != null) 'Versions: $versions',
      ].join('\n');
}

String clockOf(int s) {
  final x = s % 86400;
  return '${(x ~/ 3600).toString().padLeft(2, '0')}:${(x ~/ 60 % 60).toString().padLeft(2, '0')}';
}

String _len(int s) => s % 60 == 0 ? '${s ~/ 60} min' : '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

int _secs(ClockTime t) => (t.hour < showDayStartHour ? 86400 : 0) + t.hour * 3600 + t.minute * 60 + t.second;

/// An item's planned length (s): an intermission's, a film's in-out or its programme runtime; null = not known.
int? plannedLength(ShowItem it) {
  if (it.isIntermission) return it.intermission?.lengthS;
  if (it.outS != null) return (it.outS! - (it.inS ?? 0)).round();
  final p = it.extra['programme'];
  final rt = p is Map ? p['runtime_min'] : null;
  return rt is int ? rt * 60 - (it.inS ?? 0).round() : null;
}

/// A film's measured length (s, the whole file; the app's film reads); null = not read.
typedef MeasuredLength = double? Function(ShowItem item);

/// 0.56.5 (F25, our card of 2026-11-18): an item's length for the sheets: an intermission's and a film's in-out
/// as planned, else the film's length as read ([measured], from its in point), else the programme's runtime (the day
/// plan's rule, day_plan.dart).
int? sheetLength(ShowItem it, MeasuredLength? measured) {
  if (it.isIntermission || it.outS != null) return plannedLength(it);
  final m = measured?.call(it);
  if (m != null && m > 0) return (m - (it.inS ?? 0)).round();
  return plannedLength(it);
}

/// The show's items in order with their planned times: a timed start sets the time; a pre-show's first
/// entry starts its length before its feature; the rest follow each other when the length is known
/// ([sheetLength]: 0.56.5, the films' lengths as read when [measured] gives them).
List<SheetRow> plannedRows(Show show, {MeasuredLength? measured}) {
  final items = show.items;
  final out = <SheetRow>[];
  int? t;
  for (var i = 0; i < items.length; i++) {
    final it = items[i];
    final marker = it.extra['from_template'];
    final fromTemplate = marker is Map;
    if (it.startAt != null) t = _secs(it.startAt!);
    if (fromTemplate && (i == 0 || (items[i - 1].extra['from_template'] as Map?)?['for'] != marker['for'])) {
      // the pre-show's first entry: its feature's time minus the pre-show's length
      final f = items.where((x) => x.id == marker['for']).firstOrNull;
      if (f?.startAt != null) {
        var total = 0;
        for (var k = i; k < items.length && (items[k].extra['from_template'] as Map?)?['for'] == marker['for']; k++) {
          total += sheetLength(items[k], measured) ?? 0;
        }
        t = _secs(f!.startAt!) - total;
      }
    }
    var len = sheetLength(it, measured);
    final until = it.intermission?.until;
    if (until != null && t != null) len = _secs(until) - t;
    out.add(SheetRow(item: it, at: t, lengthS: len, fromTemplate: fromTemplate));
    t = t == null || len == null ? null : t + len;
  }
  return out;
}

List<String> _notes(ShowItem it, SheetText w) {
  final p = it.extra['programme'];
  final prog = p is Map ? p : const {};
  final ps = it.extra['pre_show'];
  return [
    if (it.startAt != null) w.timedStart,
    if (prog['hall'] != null) w.hall('${prog['hall']}'),
    if (ps is Map && ps['template'] != null) w.preShow('${ps['template']}'),
    if (prog['qa_guest'] != null) w.qa('${prog['qa_guest']}'),
    if (prog['promised_audio'] is List) w.promised((prog['promised_audio'] as List).join(', ')),
    if (it.intermission?.prompt != null) w.prompt(it.intermission!.prompt!),
    if (it.intermission?.announce != null) w.announce(it.intermission!.announce!),
  ];
}

List<String> _cells(SheetRow r, SheetText w) => [
      r.at == null ? '' : clockOf(r.at!),
      r.item.displayTitle,
      w.kind(r.item, fromTemplate: r.fromTemplate),
      r.lengthS == null ? '' : _len(r.lengthS!),
      r.endsAt == null ? '' : clockOf(r.endsAt!),
      w.then(r.item),
      _notes(r.item, w).join('; '),
    ];

/// The run sheet as CSV for Excel: `;` between cells, CRLF, a byte-order mark first.
String runSheetCsv(Show show, {SheetText text = const SheetText(), MeasuredLength? measured}) {
  String q(String s) => s.contains(RegExp(r'[";\r\n]')) ? '"${s.replaceAll('"', '""')}"' : s;
  final b = StringBuffer('﻿')..write('${text.columns.map(q).join(';')}\r\n');
  for (final r in plannedRows(show, measured: measured)) {
    b.write('${_cells(r, text).map(q).join(';')}\r\n');
  }
  return b.toString();
}

const _css = 'body{font-family:"Segoe UI",Arial,sans-serif;margin:24px;color:#111}h1{font-size:22px;margin:0 0 4px}'
    '.meta{color:#555;font-size:12px;margin-bottom:12px}table{border-collapse:collapse;width:100%;font-size:12px}'
    'th,td{border:1px solid #bbb;padding:4px 6px;text-align:left;vertical-align:top}th{background:#eee}'
    'tr.pre td{color:#444;font-style:italic}tr.timed td{font-weight:600}@media print{body{margin:10mm}}';

/// The run sheet as a printable HTML page (the app turns it into a PDF).
String runSheetHtml(Show show, {SheetText text = const SheetText(), String venue = '', String made = '', MeasuredLength? measured}) {
  final e = const HtmlEscape().convert;
  final title = [if (show.title.isNotEmpty) show.title, if (venue.isNotEmpty) venue, if (show.schedule.date != null) '${show.schedule.date}'].join(' · ');
  final b = StringBuffer()
    ..writeln('<!DOCTYPE html><html lang="${text.lang}"><head><meta charset="utf-8"><title>${e(text.runSheet)}: ${e(title)}</title>'
        '<style>$_css</style></head><body>')
    ..writeln('<h1>${e(text.runSheet)}: ${e(title)}</h1>')
    ..writeln('<div class="meta">${e(text.madeBy(made))}</div>')
    ..writeln('<table><thead><tr>${text.columns.map((c) => '<th>${e(c)}</th>').join()}</tr></thead><tbody>');
  for (final r in plannedRows(show, measured: measured)) {
    final cls = r.fromTemplate ? ' class="pre"' : (r.item.startAt != null ? ' class="timed"' : '');
    b.writeln('<tr$cls>${_cells(r, text).map((c) => '<td>${e(c)}</td>').join()}</tr>');
  }
  b.writeln('</tbody></table></body></html>');
  return b.toString();
}

/// A screening: a film with a timed start (a feature), and what goes with it.
class Screening {
  Screening({required this.feature, required this.startS, this.preShowS, this.endS, this.intermission});

  final ShowItem feature;
  final int startS;

  /// When its pre-show begins; null = none.
  final int? preShowS;
  final int? endS;

  /// The intermission after it (its planned time and length).
  final ({int at, int lengthS})? intermission;
}

List<Screening> screenings(Show show) {
  final rows = plannedRows(show);
  final out = <Screening>[];
  for (var i = 0; i < rows.length; i++) {
    final r = rows[i];
    if (r.item.isIntermission || r.fromTemplate || r.item.startAt == null || r.at == null) continue;
    int? pre;
    for (var k = i - 1; k >= 0 && rows[k].fromTemplate && (rows[k].item.extra['from_template'] as Map)['for'] == r.item.id; k--) {
      pre = rows[k].at;
    }
    // the films that follow it without a timed start belong to it (a shorts block, a second part)
    var end = r.endsAt;
    ({int at, int lengthS})? inter;
    for (var k = i + 1; k < rows.length && rows[k].item.startAt == null && !rows[k].fromTemplate; k++) {
      if (rows[k].item.isIntermission && inter == null && rows[k].at != null) inter = (at: rows[k].at!, lengthS: rows[k].lengthS ?? 0);
      end = rows[k].endsAt ?? end;
    }
    out.add(Screening(feature: r.item, startS: r.at!, preShowS: pre, endS: end, intermission: inter));
  }
  return out;
}

/// Which app channel carries which language for [it]: its read versions (the broadcasts' names), else
/// the programme's promise; empty = not known.
List<String> channelLines(ShowItem it, SheetText w) {
  final rec = FilmTracksRecord.of(it);
  if (rec != null && rec.broadcasts.isNotEmpty) {
    return [
      for (final b in rec.broadcasts)
        if ('${b['name'] ?? ''}'.isNotEmpty && b['status'] != 'missing')
          w.channel(
            '${b['name']}',
            [
              if (b['language'] != null) w.languageName('${b['language']}'),
              if (b['role'] != null && b['role'] != 'main' && b['role'] != 'original') w.role('${b['role']}'),
            ].join(', '),
            // 0.56.5 (F25): a record marks a phone-only version with auracast false (its usb is a list there)
            phonesOnly: b['auracast'] == false || b['usb'] is int && (b['usb'] as int) > 4,
          ),
    ];
  }
  final p = it.extra['programme'];
  final promised = p is Map ? p['promised_audio'] : null;
  return promised is List ? [for (final x in promised) '$x'] : const [];
}

/// 0.56.5 (F25, our card of 2026-11-18): the usher sheet's blocks: every film of the show (not a pre-show's
/// entry, not an intermission) with its planned start (null: no time is set before it), its end, its pre-show and the
/// intermission after it (before the next film). Before, only the films with a timed start had a block, so a show
/// without timed starts gave an empty sheet.
List<({ShowItem film, int? startS, int? preShowS, int? endS, ({int at, int lengthS})? intermission})> usherBlocks(Show show,
    {MeasuredLength? measured}) {
  final rows = plannedRows(show, measured: measured);
  return [
    for (var i = 0; i < rows.length; i++)
      if (!rows[i].item.isIntermission && !rows[i].fromTemplate)
        (
          film: rows[i].item,
          startS: rows[i].at,
          preShowS: [
            for (var k = i - 1; k >= 0 && rows[k].fromTemplate && (rows[k].item.extra['from_template'] as Map)['for'] == rows[i].item.id; k--) rows[k].at,
          ].lastOrNull,
          endS: rows[i].endsAt,
          intermission: [
            for (var k = i + 1; k < rows.length && (rows[k].item.isIntermission || rows[k].fromTemplate); k++)
              if (rows[k].item.isIntermission && !rows[k].fromTemplate && rows[k].at != null) (at: rows[k].at!, lengthS: rows[k].lengthS ?? 0),
          ].firstOrNull,
        ),
  ];
}

/// The usher sheet: one block per film in large type (0.56.5: every film, "time not set" without a planned start).
String usherSheetHtml(Show show, {SheetText text = const SheetText(), String venue = '', String made = '', MeasuredLength? measured}) {
  final e = const HtmlEscape().convert;
  final b = StringBuffer()
    ..writeln('<!DOCTYPE html><html lang="${text.lang}"><head><meta charset="utf-8"><title>${e(text.usherSheet)}</title><style>'
        'body{font-family:"Segoe UI",Arial,sans-serif;margin:20px;color:#000}h1{font-size:30px;margin:0 0 6px}'
        '.s{border:3px solid #000;border-radius:8px;padding:14px 18px;margin:0 0 18px;break-inside:avoid}'
        '.t{font-size:34px;font-weight:700;margin-bottom:8px}.r{font-size:26px;margin:4px 0}.k{color:#444;display:inline-block;min-width:8.5em}'
        'ul{font-size:26px;margin:6px 0 0 1.2em;padding:0}.meta{font-size:14px;color:#555;margin-bottom:14px}'
        '@media print{body{margin:8mm}}</style></head><body>')
    ..writeln('<h1>${e(text.usherSheet)}${venue.isEmpty ? '' : ': ${e(venue)}'}${show.schedule.date == null ? '' : ' · ${show.schedule.date}'}</h1>')
    ..writeln('<div class="meta">${e(text.madeBy(made))}</div>');
  for (final s in usherBlocks(show, measured: measured)) {
    String row(String k, String v) => '<div class="r"><span class="k">${e(k)}</span> ${e(v)}</div>';
    final ch = channelLines(s.film, text);
    b
      ..writeln('<div class="s"><div class="t">${e(s.film.displayTitle)}</div>')
      ..writeln(s.preShowS == null ? '' : row(text.doors, clockOf(s.preShowS!)))
      ..writeln(row(text.starts, s.startS == null ? text.timeNotSet : clockOf(s.startS!)))
      ..writeln(s.endS == null ? '' : row(text.ends, clockOf(s.endS!)))
      ..writeln(s.intermission == null ? '' : row(text.intermission, text.intermissionLine(clockOf(s.intermission!.at), s.intermission!.lengthS ~/ 60)))
      ..writeln(row(text.languages, ch.isEmpty ? text.noVersions : ''))
      ..writeln(ch.isEmpty ? '' : '<ul>${ch.map((c) => '<li>${e(c)}</li>').join()}</ul>')
      ..writeln('</div>');
  }
  b.writeln('</body></html>');
  return b.toString();
}

const _vtimezone = 'BEGIN:VTIMEZONE\r\nTZID:Europe/Athens\r\nBEGIN:DAYLIGHT\r\nTZOFFSETFROM:+0200\r\nTZOFFSETTO:+0300\r\nTZNAME:EEST\r\n'
    'DTSTART:19700329T030000\r\nRRULE:FREQ=YEARLY;BYMONTH=3;BYDAY=-1SU\r\nEND:DAYLIGHT\r\nBEGIN:STANDARD\r\nTZOFFSETFROM:+0300\r\n'
    'TZOFFSETTO:+0200\r\nTZNAME:EET\r\nDTSTART:19701025T040000\r\nRRULE:FREQ=YEARLY;BYMONTH=10;BYDAY=-1SU\r\nEND:STANDARD\r\n'
    'END:VTIMEZONE\r\n';

String _icsEscape(String s) => s.replaceAll(r'\', r'\\').replaceAll(';', r'\;').replaceAll(',', r'\,').replaceAll('\n', r'\n');

/// A content line folded at 75 octets (RFC 5545).
String _fold(String line) {
  final bytes = utf8.encode(line);
  if (bytes.length <= 75) return '$line\r\n';
  final b = StringBuffer();
  var count = 0;
  for (final r in line.runes) {
    final n = utf8.encode(String.fromCharCode(r)).length;
    if (count + n > 74) {
      b.write('\r\n ');
      count = 1;
    }
    b.writeCharCode(r);
    count += n;
  }
  b.write('\r\n');
  return b.toString();
}

String _icsLocal(ShowDate day, int s) {
  final d = s >= 86400 ? day.next : day;
  final x = s % 86400;
  String two(int v) => v.toString().padLeft(2, '0');
  return '${d.year}${two(d.month)}${two(d.day)}T${two(x ~/ 3600)}${two(x ~/ 60 % 60)}${two(x % 60)}';
}

/// The staff calendar: one event per screening (from its pre-show's start to its end), Europe/Athens,
/// an alarm [alarmMin] minutes before. [day] = the show day (the show's date). [uidBase]: the show file's name.
String staffIcs(Show show, {required ShowDate day, SheetText text = const SheetText(), String venue = '', String uidBase = 'show', int alarmMin = 30, DateTime? now}) {
  final stamp = (now ?? DateTime.now()).toUtc();
  String two(int v) => v.toString().padLeft(2, '0');
  final dtstamp = '${stamp.year}${two(stamp.month)}${two(stamp.day)}T${two(stamp.hour)}${two(stamp.minute)}${two(stamp.second)}Z';
  final b = StringBuffer()
    ..write('BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//EcoFrames//Show Player//EN\r\nCALSCALE:GREGORIAN\r\nMETHOD:PUBLISH\r\n')
    ..write(_vtimezone);
  for (final s in screenings(show)) {
    final start = s.preShowS ?? s.startS;
    final end = s.endS ?? s.startS + 2 * 3600;
    final p = s.feature.extra['programme'];
    final prog = p is Map ? p : const {};
    final ch = channelLines(s.feature, text);
    final desc = text.eventDescription(
        preShowAt: s.preShowS == null ? null : clockOf(s.preShowS!),
        qa: prog['qa_guest'] as String?,
        versions: ch.isEmpty ? null : ch.join('; '));
    b
      ..write('BEGIN:VEVENT\r\n')
      ..write(_fold('UID:$uidBase-${s.feature.id}@ecoframes-show-player'))
      ..write('DTSTAMP:$dtstamp\r\n')
      ..write('DTSTART;TZID=Europe/Athens:${_icsLocal(day, start)}\r\n')
      ..write('DTEND;TZID=Europe/Athens:${_icsLocal(day, end)}\r\n')
      ..write(_fold('SUMMARY:${_icsEscape(s.feature.displayTitle)}'))
      ..write(venue.isEmpty && prog['hall'] == null ? '' : _fold('LOCATION:${_icsEscape([if (venue.isNotEmpty) venue, if (prog['hall'] != null) '${prog['hall']}'].join(', '))}'))
      ..write(desc.isEmpty ? '' : _fold('DESCRIPTION:${_icsEscape(desc)}'))
      ..write('BEGIN:VALARM\r\nACTION:DISPLAY\r\n')
      ..write(_fold('DESCRIPTION:${_icsEscape(s.feature.displayTitle)}'))
      ..write('TRIGGER:-PT${alarmMin}M\r\nEND:VALARM\r\n')
      ..write('END:VEVENT\r\n');
  }
  b.write('END:VCALENDAR\r\n');
  return b.toString();
}
