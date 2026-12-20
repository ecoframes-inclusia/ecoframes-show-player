// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Show file menu's programme and playlist tools (0.33.0, P11y; ADR-0027 point 2; the design notes of the player
/// "Version 0.33.0 (P11y)"): a programme (CSV, XLSX, ICS) imported as one show file per venue and day
/// after a preview (what each file will hold, the rows that could not be read); a playlist (M3U, M3U8,
/// XSPF, PLS, ASX) added to the open show; the run sheet (HTML, CSV, PDF), the usher sheet (HTML, PDF), the
/// staff calendar (ICS) and the show as a playlist (M3U8 or XSPF, with what it cannot carry listed first).
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/strings.dart';
import '../../theme/skin.dart';
import '../../ui/chips.dart' show CapsText;
import '../../ui/toggle_row.dart';
import '../playlist/item_readiness.dart' show measuredLength;
import '../safety/confirm.dart';

enum ShowFileTool { importProgramme, importPlaylist, exportRunSheet, exportUsherSheet, exportStaffCalendar, exportPlaylist }

/// Runs [t] from the Show file menu; what happened goes to the operator line (or a message).
Future<void> runShowFileTool(BuildContext context, ShowFileTool t) async {
  final scope = AppScope.of(context);
  final s = scope.strings;
  final host = scope.settings;
  if (host == null) {
    scope.playback.message = s.pg.notHere;
    return;
  }
  try {
    switch (t) {
      case ShowFileTool.importProgramme:
        await _importProgramme(context);
      case ShowFileTool.importPlaylist:
        await _importPlaylist(context);
      case ShowFileTool.exportRunSheet:
        await _exportSheet(context, usher: false);
      case ShowFileTool.exportUsherSheet:
        await _exportSheet(context, usher: true);
      case ShowFileTool.exportStaffCalendar:
        await _exportCalendar(context);
      case ShowFileTool.exportPlaylist:
        await _exportPlaylist(context);
    }
  } on EngineRefused catch (e) {
    scope.playback.message = s.msg(e.msg);
  } on ShowFileException catch (e) {
    if (context.mounted) await showMessage(context, s.showProblems(e.path ?? ''), [for (final p in e.problems) s.showProblem(p)]);
  } on FileSystemException catch (e) {
    scope.playback.message = s.pg.notWritten('${e.path ?? ''}: ${e.osError?.message ?? e.message}');
  }
}

SheetText _sheetText(AppStrings s) => s.pg.sheet;

String _safe(String name) => name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();

String _baseName(AppScope scope) {
  final st = scope.playback.state;
  final t = st.show.title.trim();
  if (t.isNotEmpty) return _safe(t);
  final p = st.showPath;
  if (p == null) return 'show';
  final n = p.split(RegExp(r'[\\/]')).last;
  return n.replaceAll(RegExp(r'(\.show)?\.json$', caseSensitive: false), '');
}

// ---- programme import -----------------------------------------------------------------------------------

Future<void> _importProgramme(BuildContext context) async {
  final scope = AppScope.of(context);
  final s = scope.strings;
  final host = scope.settings!;
  final path = await host.pickImportFile(playlist: false);
  if (path == null || !context.mounted) return;
  final Programme p;
  try {
    p = readProgrammeFile(path);
  } on FileSystemException catch (e) {
    scope.playback.message = s.pg.notRead(path, e.osError?.message ?? e.message);
    return;
  }
  final lib = host.venues;
  String? venueOf(String name) {
    if (lib == null) return null;
    final k = plainKey(name);
    for (final v in lib.venues) {
      if (plainKey(v.name) == k || v.id == VenueFile.idFrom(name)) return v.id;
    }
    return null;
  }

  final festival = festivalLanguageOf(scope.playback.state.show) ?? 'ell';
  // 0.56.5 (F26, our card of 2026-11-18): the films from a films folder (the festival's: the open show's, else
  // the last chosen, else the programme's folder) by the masters' title tag and film id, then by file name; a film of
  // the open show by its title. The title tags are read by ffprobe, never while a film plays.
  final show = scope.playback.state.show;
  final openShow = {
    for (final it in show.items)
      if (!it.isIntermission && it.film.isNotEmpty && File(show.resolve(it.film)).existsSync()) plainKey(it.displayTitle): show.resolve(it.film),
  };
  final ffprobe = findFfmpegTool('ffprobe');
  Future<({List<ProgrammeShow> shows, int films})> match(String dir) async {
    final playing = scope.playback.state.output == Output.film;
    final films = await scanFilmsFolder(dir, titleOf: ffprobe == null || playing ? null : (f) => ffprobeTitle(ffprobe, f));
    return (
      shows: programmeShows(p,
          venueOf: venueOf, filmsDir: File(path).absolute.parent.path, festivalLanguage: festival, folderFilms: films, openShow: openShow),
      films: films.length,
    );
  }

  final filmsDir = _lastFilmsFolder ??
      festivalFilmsFolder([for (final it in show.items) if (!it.isIntermission && it.film.isNotEmpty) show.resolve(it.film)]) ??
      File(path).absolute.parent.path;
  scope.playback.message = s.pc.readingFilms(filmsDir);
  final first = await match(filmsDir);
  // (the preview says where it looked; the line is not left behind when the import is cancelled)
  scope.playback.message = null;
  if (!context.mounted) return;
  final r = await showDialog<({List<ProgrammeShow> shows, String folder})>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ProgrammeImportDialog(
        programme: p, shows: first.shows, folder: File(path).absolute.parent.path, filmsFolder: filmsDir, films: first.films, rematch: match),
  );
  if (r == null || r.shows.isEmpty || !context.mounted) return;
  final written = <String>[];
  for (final x in r.shows) {
    final out = '${r.folder}${Platform.pathSeparator}${x.fileName}';
    final text = ShowFile.encodeRaw(x.root);
    ShowFile.parse(text); // checked as a show file before anything is written
    final f = File(out);
    if (f.existsSync()) {
      final stamp = DateTime.now().toIso8601String().replaceAll(RegExp(r'[:.]'), '-');
      f.renameSync('$out.bak-$stamp');
    }
    await host.writeTextFile(out, text);
    written.add(out);
  }
  if (!context.mounted) return;
  scope.playback.message = s.pg.programmeWritten(written.length, r.folder);
  final open = await askYesNo(context,
      title: s.pg.openWrittenTitle, body: s.pg.openWrittenBody(written.first.split(RegExp(r'[\\/]')).last), yes: s.pg.openIt, no: s.pg.notNow);
  if (open) await host.openShowFile(written.first);
}

/// The programme's preview: each show file it makes (date, venue, screenings, films) to tick, the
/// folder, the rows that could not be read; Write makes the ticked files.
/// 0.56.5 (F26): the films folder chosen last this session (the import's next default).
String? _lastFilmsFolder;

class ProgrammeImportDialog extends StatefulWidget {
  const ProgrammeImportDialog(
      {super.key, required this.programme, required this.shows, required this.folder, this.filmsFolder, this.films = 0, this.rematch});

  final Programme programme;
  final List<ProgrammeShow> shows;
  final String folder;

  /// 0.56.5 (F26): the films folder the films were looked for in, how many it holds, and the match again for another.
  final String? filmsFolder;
  final int films;
  final Future<({List<ProgrammeShow> shows, int films})> Function(String dir)? rematch;

  @override
  State<ProgrammeImportDialog> createState() => _ProgrammeImportDialogState();
}

class _ProgrammeImportDialogState extends State<ProgrammeImportDialog> {
  late final _on = {for (var i = 0; i < widget.shows.length; i++) i};
  late String _folder = widget.folder;
  late List<ProgrammeShow> _shows = widget.shows;
  late String? _filmsFolder = widget.filmsFolder;
  late int _films = widget.films;
  var _matching = false;

  Future<void> _choose() async {
    final f = await AppScope.of(context).settings?.pickFolder(initial: _folder);
    if (f != null && mounted) setState(() => _folder = f);
  }

  /// 0.56.5 (F26): another films folder: the films matched again (the same show files, the same ticks).
  Future<void> _chooseFilms() async {
    final again = widget.rematch;
    if (again == null) return;
    final f = await AppScope.of(context).settings?.pickFolder(initial: _filmsFolder);
    if (f == null || !mounted) return;
    setState(() => _matching = true);
    final r = await again(f);
    if (!mounted) return;
    _lastFilmsFolder = f;
    setState(() {
      _matching = false;
      _filmsFolder = f;
      _films = r.films;
      if (r.shows.length == _shows.length) _shows = r.shows;
    });
  }

  void _write() => Navigator.of(context).pop((shows: [for (var i = 0; i < _shows.length; i++) if (_on.contains(i)) _shows[i]], folder: _folder));

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final pg = s.pg;
    final k = Skin.of(context);
    final p = widget.programme;
    return KeyedDialog(
      title: pg.importTitle(p.source.split(RegExp(r'[\\/]')).last),
      body: SizedBox(
        width: 820,
        height: 520,
        child: ListView(key: const Key('programme-preview'), children: [
          Text(pg.importLead(p.rows.length, widget.shows.length, p.encoding), style: k.text(k.t.body, k.c.textPrimary)),
          if (p.ignored.isNotEmpty) Text(pg.ignoredColumns(p.ignored), style: k.text(k.t.bodySmall, k.c.textSecondary)),
          // 0.56.5 (F26): where the films are looked for, and another folder
          if (_filmsFolder != null) ...[
            SizedBox(height: k.s.s),
            Row(children: [
              Expanded(
                  child: Text(_matching ? s.pc.readingFilms(_filmsFolder!) : s.pc.filmsFolderLine(_filmsFolder!, _films),
                      key: const Key('programme-films-folder'), style: k.text(k.t.bodySmall, k.c.textSecondary))),
              OutlinedButton(
                  key: const Key('programme-films-choose'), onPressed: _matching || widget.rematch == null ? null : _chooseFilms, child: Text(s.pc.chooseFilmsFolder)),
            ]),
          ],
          SizedBox(height: k.s.m),
          for (var i = 0; i < _shows.length; i++)
            CheckboxListTile(
              key: Key('programme-show-$i'),
              value: _on.contains(i),
              contentPadding: EdgeInsets.zero,
              onChanged: (v) => setState(() => v == true ? _on.add(i) : _on.remove(i)),
              title: Text(pg.showLine(_shows[i].fileName, _shows[i].venue, _shows[i].screenings, _shows[i].rows.length)),
              subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  _shows[i].venueKnown ? pg.venueKnown(_shows[i].venueId) : pg.venueUnknown(_shows[i].venueId),
                  style: k.text(k.t.bodySmall, _shows[i].venueKnown ? k.c.textSecondary : k.c.warning),
                ),
                for (final r in [..._shows[i].rows]..sort((a, b) => a.line.compareTo(b.line)))
                  Text('${r.start == null ? '' : '${r.start}'.substring(0, 5)}  ${r.film}${r.preShow.isEmpty ? '' : '  · ${pg.preShowNamed(r.preShow)}'}'
                      '${r.audio.isEmpty ? '' : '  · ${r.audio.join(', ')}'}',
                      style: k.text(k.t.bodySmall, k.c.textSecondary)),
                // 0.56.5 (F26): each film found, where and how
                for (final f in _shows[i].found)
                  Text(s.pc.filmFound(f.title, f.path.split(RegExp(r'[\\/]')).last, f.by),
                      key: Key('programme-found-${f.line}'), style: k.text(k.t.bodySmall, k.c.accentForeground)),
                for (final n in _shows[i].notes) Text(n, style: k.text(k.t.bodySmall, k.c.warning)),
              ]),
            ),
          if (p.problems.isNotEmpty) ...[
            SizedBox(height: k.s.m),
            CapsText(pg.problemsHeading, header: true),
            for (var i = 0; i < p.problems.length; i++)
              Text(p.problems[i], key: Key('programme-problem-$i'), style: k.text(k.t.bodySmall, k.c.warning)),
          ],
          SizedBox(height: k.s.m),
          Row(children: [
            Expanded(child: Text(pg.folderLine(_folder), style: k.text(k.t.bodySmall, k.c.textSecondary))),
            OutlinedButton(key: const Key('programme-folder'), onPressed: _choose, child: Text(pg.chooseFolder)),
          ]),
        ]),
      ),
      onYes: _on.isEmpty ? () {} : _write,
      onNo: () => Navigator.of(context).pop(),
      actions: [
        keyedButton(context, s.cancel, 'Esc', TextButton(key: const Key('programme-cancel'), onPressed: () => Navigator.of(context).pop(), child: Text(s.cancel))),
        keyedButton(
            context,
            pg.writeFiles(_on.length),
            'Enter',
            FilledButton(key: const Key('programme-write'), onPressed: _on.isEmpty ? null : _write, child: Text(pg.writeFiles(_on.length)))),
      ],
    );
  }
}

// ---- playlist import --------------------------------------------------------------------------------

Future<void> _importPlaylist(BuildContext context) async {
  final scope = AppScope.of(context);
  final s = scope.strings;
  final ed = scope.editor;
  if (ed == null || scope.playback.state.showPath == null) {
    scope.playback.message = s.noShowToEdit;
    return;
  }
  final path = await scope.settings!.pickImportFile(playlist: true);
  if (path == null || !context.mounted) return;
  final PlaylistRead r;
  try {
    r = readPlaylistFile(path);
  } on FileSystemException catch (e) {
    scope.playback.message = s.pg.notRead(path, e.osError?.message ?? e.message);
    return;
  }
  if (r.entries.isEmpty) {
    await showMessage(context, s.pg.playlistEmpty, [path, ...r.problems]);
    return;
  }
  final name = path.split(RegExp(r'[\\/]')).last;
  final ok = await askYesNo(context,
      title: s.pg.addPlaylistTitle(name),
      body: [
        s.pg.addPlaylistBody(r.entries.length),
        for (final e in r.entries.take(12)) '• ${e.title.isEmpty ? e.path.split(RegExp(r'[\\/]')).last : e.title}',
        if (r.entries.length > 12) '…',
        ...r.problems,
      ].join('\n'),
      yes: s.pg.addThem,
      no: s.cancel);
  if (!ok) return;
  final end = scope.workspace.state.newItems.endAction;
  final res = await ed.apply(AddItems([for (final e in r.entries) e.toItem(endAction: end)], source: name));
  scope.source.rememberEdit(res, s.pg.playlistWord);
  scope.playback.message = s.pg.playlistAdded(r.entries.length, name);
}

// ---- exports ------------------------------------------------------------------------------------------

String _venueName(Show show) => show.venue?.name ?? '';

String _made(AppScope scope) {
  final a = AthensTime(scope.clock().toUtc());
  return '${a.date} ${a.hm}';
}

Future<void> _exportSheet(BuildContext context, {required bool usher}) async {
  final scope = AppScope.of(context);
  final s = scope.strings;
  final host = scope.settings!;
  final show = scope.playback.state.show;
  if (scope.playback.state.showPath == null) {
    scope.playback.message = s.noShowToEdit;
    return;
  }
  // 0.56.5 (F25, our card of 2026-11-18): the dialog names every format it writes (it offered "HTML" alone)
  final path = await host.pickSaveFile('${_baseName(scope)} - ${usher ? s.pg.sheet.usherSheet : s.pg.sheet.runSheet}.html', const ['html', 'htm'],
      label: s.pc.sheetFormats(usher: usher));
  if (path == null) return;
  final w = _sheetText(s);
  // 0.56.5 (F25): the films' lengths as read (the film checks', the loaded film's), so the sheets have lengths and ends
  double? measured(ShowItem it) => measuredLength(scope, it);
  final html = usher
      ? usherSheetHtml(show, text: w, venue: _venueName(show), made: _made(scope), measured: measured)
      : runSheetHtml(show, text: w, venue: _venueName(show), made: _made(scope), measured: measured);
  await host.writeTextFile(path, html);
  final made = [path];
  if (!usher) {
    final csv = path.replaceAll(RegExp(r'\.html?$', caseSensitive: false), '.csv');
    await host.writeTextFile(csv, runSheetCsv(show, text: w, measured: measured));
    made.add(csv);
  }
  final pdf = await host.pdfOf(path);
  if (pdf != null) made.add(pdf);
  scope.playback.message = s.pg.exported(made, pdf == null ? host.pdfProblem : null);
}

Future<void> _exportCalendar(BuildContext context) async {
  final scope = AppScope.of(context);
  final s = scope.strings;
  final host = scope.settings!;
  final st = scope.playback.state;
  if (st.showPath == null) {
    scope.playback.message = s.noShowToEdit;
    return;
  }
  final path = await host.pickSaveFile('${_baseName(scope)}.ics', const ['ics']);
  if (path == null) return;
  final day = st.show.schedule.date ?? AthensTime(scope.clock().toUtc()).showDay;
  final uid = (st.showPath ?? 'show').split(RegExp(r'[\\/]')).last;
  await host.writeTextFile(path, staffIcs(st.show, day: day, text: _sheetText(s), venue: _venueName(st.show), uidBase: uid));
  scope.playback.message = s.pg.exported([path], null);
}

Future<void> _exportPlaylist(BuildContext context) async {
  final scope = AppScope.of(context);
  final s = scope.strings;
  final host = scope.settings!;
  final st = scope.playback.state;
  if (st.showPath == null) {
    scope.playback.message = s.noShowToEdit;
    return;
  }
  final format = await showDialog<String>(context: context, builder: (_) => PlaylistExportDialog(show: st.show));
  if (format == null) return;
  final path = await host.pickSaveFile('${_baseName(scope)}.$format', [format]);
  if (path == null) return;
  final dir = File(path).absolute.parent.path;
  await host.writeTextFile(path, format == 'xspf' ? writeXspf(st.show, playlistDir: dir) : writeM3u8(st.show, playlistDir: dir));
  scope.playback.message = s.pg.exported([path], null);
}

/// The playlist export's choice of format, with what each cannot carry of this show.
class PlaylistExportDialog extends StatefulWidget {
  const PlaylistExportDialog({super.key, required this.show});

  final Show show;

  @override
  State<PlaylistExportDialog> createState() => _PlaylistExportDialogState();
}

class _PlaylistExportDialogState extends State<PlaylistExportDialog> {
  String _format = 'm3u8';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final pg = s.pg;
    final k = Skin.of(context);
    final lost = lostIn(widget.show, _format);
    return KeyedDialog(
      title: pg.exportPlaylistTitle,
      body: SizedBox(
        width: 680,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Align(
            alignment: Alignment.centerLeft,
            child: ToggleRow<String>(
              key: const Key('playlist-format'),
              segments: [
                ToggleSegment(value: 'm3u8', label: pg.formatM3u),
                ToggleSegment(value: 'xspf', label: pg.formatXspf),
              ],
              selected: {_format},
              onSelectionChanged: (x) => setState(() => _format = x.first),
            ),
          ),
          SizedBox(height: k.s.m),
          Text(_format == 'xspf' ? pg.xspfKeeps : pg.m3uKeeps, style: k.text(k.t.body, k.c.textPrimary)),
          SizedBox(height: k.s.s),
          if (lost.isEmpty)
            Text(pg.nothingLost, key: const Key('playlist-lost-none'), style: k.text(k.t.bodySmall, k.c.textSecondary))
          else ...[
            CapsText(_format == 'xspf' ? pg.lostElsewhere : pg.lostHeading, header: true),
            for (final e in lost.entries)
              Text('• ${pg.lostKind(e.key)}: ${e.value.take(4).join(', ')}${e.value.length > 4 ? ' …' : ''}',
                  key: Key('playlist-lost-${e.key}'), style: k.text(k.t.bodySmall, _format == 'xspf' ? k.c.textSecondary : k.c.warning)),
          ],
        ]),
      ),
      onYes: () => Navigator.of(context).pop(_format),
      onNo: () => Navigator.of(context).pop(),
      actions: [
        keyedButton(context, s.cancel, 'Esc', TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(s.cancel))),
        keyedButton(context, pg.exportIt, 'Enter',
            FilledButton(key: const Key('playlist-export'), onPressed: () => Navigator.of(context).pop(_format), child: Text(pg.exportIt))),
      ],
    );
  }
}
