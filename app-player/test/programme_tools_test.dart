// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Show file menu's programme and playlist tools (0.33.0, P11y; ADR-0027 point 2): a programme from
/// the Greek Excel sample previewed (the files it makes, the venue known or not, the rows not imported)
/// and written into a folder (an older file kept as .bak), the first opened when asked; a VLC playlist
/// added to the open show; the run sheet (HTML and CSV; the PDF when Edge is there), the usher sheet, the
/// staff calendar; the playlist export with what it cannot carry. Files in a temporary folder; busy-PC
/// safe.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'settings_window_test.dart' show FakeSettingsHost;
import 'support.dart';

final _samples = 'packages${Platform.pathSeparator}player_core${Platform.pathSeparator}test${Platform.pathSeparator}fixtures'
    '${Platform.pathSeparator}programme';

Future<void> _settle(WidgetTester t) => t.pumpAndSettle();

Future<void> _menu(WidgetTester t, String tool) async {
  await t.tap(find.byKey(const Key('show-menu')));
  await _settle(t);
  await t.tap(find.byKey(Key('show-menu-$tool')));
  await _settle(t);
}

void main() {
  late Directory dir;
  late FakeSettingsHost host;
  final sep = Platform.pathSeparator;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('programme_tools_test');
    host = FakeSettingsHost()..library = VenueLibrary('${dir.path}${sep}venues', secrets: VenueSecrets.memory());
    host.library!.save(VenueFile.blank(id: 'cine-aegli', name: 'Cine Aegli'));
  });
  tearDown(() => dir.deleteSync(recursive: true));

  testWidgets('the menu lists the tools in English and Greek', (t) async {
    await pumpScreen(t, withShow(idleState(), demoShow), editor: FakeEditor(demoShow), settings: host);
    await t.tap(find.byKey(const Key('show-menu')));
    await _settle(t);
    // 0.50.0 (P16, item 23d): Import a programme... and Print the run / usher sheet... in plain words
    for (final x in ['Import a programme... (CSV, Excel, calendar)', 'Add a playlist (M3U, XSPF, PLS, ASX)…', 'Print the run sheet... (PDF, CSV)',
      'Print the usher sheet... (PDF)', 'Export the staff calendar (ICS)…', 'Export as a playlist (M3U8, XSPF)…']) {
      expect(find.text(x), findsOneWidget);
    }
  });

  testWidgets('a programme: the preview, the files written into the folder (an older one kept), the first opened', (t) async {
    host
      ..importFile = File('$_samples${sep}programme-excel-utf8.csv').absolute.path
      ..folder = dir.path;
    File('${dir.path}${sep}2026-10-07-cine-aegli.show.json').writeAsStringSync('old');
    final h = await pumpScreen(t, withShow(idleState(), demoShow), editor: FakeEditor(demoShow), settings: host, size: const Size(1600, 1000));
    await _menu(t, 'importProgramme');
    expect(find.byKey(const Key('programme-preview')), findsOneWidget);
    expect(find.textContaining('6 rows read (utf-8 (BOM)): 2 show files'), findsOneWidget);
    expect(find.text('2026-10-07-cine-aegli.show.json: Cine Aegli, 3 screenings, 4 films'), findsOneWidget);
    expect(find.text('venue "cine-aegli" from this laptop\'s venues'), findsOneWidget);
    expect(find.textContaining('venue "therinos-anesis" is not on this laptop yet'), findsOneWidget);
    expect(find.byKey(const Key('programme-problem-2')), findsOneWidget);
    expect(find.textContaining('line 7: '), findsNWidgets(3));
    // into the folder chosen (the programme's own by default); only the first file
    await t.tap(find.byKey(const Key('programme-folder')));
    await _settle(t);
    expect(find.text('Written into ${dir.path} (a file already there is kept as .bak)'), findsOneWidget);
    await t.tap(find.byKey(const Key('programme-show-1')));
    await _settle(t);
    await t.tap(find.byKey(const Key('programme-write')));
    await _settle(t);
    final out = File('${dir.path}${sep}2026-10-07-cine-aegli.show.json');
    final root = jsonDecode(out.readAsStringSync()) as Map<String, Object?>;
    expect(root['venue'], 'cine-aegli');
    expect((root['items']! as List), hasLength(4));
    expect(dir.listSync().where((f) => f.path.contains('.bak-')), hasLength(1), reason: 'the older file kept');
    expect(File('${dir.path}${sep}2026-10-08-therinos-anesis.show.json').existsSync(), isFalse);
    expect(h.playback.message, '1 show file written in ${dir.path}.');
    await t.tap(find.byKey(const Key('ask-yes')));
    await _settle(t);
    expect(host.openedShows, [out.path]);
  });

  testWidgets('a VLC playlist added at the end of the open show (titles, in and out points)', (t) async {
    host.importFile = File('$_samples${sep}vlc.m3u8').absolute.path;
    final ed = FakeEditor(demoShow);
    final h = await pumpScreen(t, withShow(idleState(), demoShow), editor: ed, settings: host);
    await _menu(t, 'importPlaylist');
    expect(find.textContaining('3 films are added at the end'), findsOneWidget);
    expect(find.textContaining('• The River Remembers'), findsOneWidget);
    await t.tap(find.byKey(const Key('ask-yes')));
    await _settle(t);
    final add = ed.applied.single as AddItems;
    expect([for (final it in add.items) it['title']], ['The River Remembers', 'Αλάτι', 'stream']);
    expect([add.items[0]['in_s'], add.items[0]['out_s']], [12.5, 5700]);
    expect(h.playback.message, '3 items added from vlc.m3u8.');
  });

  testWidgets('the run sheet (HTML, CSV), the usher sheet, the staff calendar; no PDF without Edge, said', (t) async {
    final h = await pumpScreen(t, withShow(idleState(), demoShow), editor: FakeEditor(demoShow), settings: host);
    host.saveFile = '${dir.path}${sep}day1.html';
    await _menu(t, 'exportRunSheet');
    // 0.56.5 (F25): the Save dialog names every format it writes
    expect(host.savedLabel, 'Run sheet: HTML, PDF and CSV');
    expect(File('${dir.path}${sep}day1.html').readAsStringSync(), contains('<h1>Run sheet: EcoFrames 2026, day 1, main hall</h1>'));
    expect(File('${dir.path}${sep}day1.csv').readAsBytesSync().take(3), [0xEF, 0xBB, 0xBF], reason: 'Excel reads UTF-8 with a BOM');
    expect(h.playback.message, 'Written: ${dir.path}${sep}day1.html, ${dir.path}${sep}day1.csv (no PDF here)');
    host.saveFile = '${dir.path}${sep}ushers.html';
    await _menu(t, 'exportUsherSheet');
    expect(host.savedLabel, 'Usher sheet: HTML and PDF');
    expect(File('${dir.path}${sep}ushers.html').readAsStringSync(), contains('<div class="t">Opening</div>'));
    host.saveFile = '${dir.path}${sep}staff.ics';
    await _menu(t, 'exportStaffCalendar');
    final ics = File('${dir.path}${sep}staff.ics').readAsStringSync();
    expect(ics, contains('SUMMARY:Opening'));
    expect(ics, contains('DTSTART;TZID=Europe/Athens:'));
  });

  testWidgets('as a playlist: what M3U8 cannot carry listed; XSPF keeps all for the Show Player; written', (t) async {
    final h = await pumpScreen(t, withShow(idleState(), demoShow), editor: FakeEditor(demoShow), settings: host);
    host.saveFile = '${dir.path}${sep}day1.m3u8';
    await _menu(t, 'exportPlaylist');
    expect(find.byKey(const Key('playlist-lost-timed_starts')), findsOneWidget);
    expect(find.text('• timed starts: Opening'), findsOneWidget);
    await t.tap(find.text('XSPF (VLC; the Show Player reads it back whole)'));
    await _settle(t);
    expect(find.text('WHAT OTHER PLAYERS IGNORE'), findsOneWidget);
    await t.tap(find.text('M3U8 (VLC, most players)'));
    await _settle(t);
    await t.tap(find.byKey(const Key('playlist-export')));
    await _settle(t);
    final m = File('${dir.path}${sep}day1.m3u8').readAsStringSync();
    expect(m, startsWith('#EXTM3U\n#PLAYLIST:EcoFrames 2026, day 1, main hall\n'));
    expect(m, contains('#EXTINF:-1,The River Remembers\n'));
    expect(h.playback.message, 'Written: ${dir.path}${sep}day1.m3u8');
  });
}
