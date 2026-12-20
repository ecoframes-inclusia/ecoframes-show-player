// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The operator screen in two languages (P6, the design notes of the player "Languages"): every English string
/// has its Greek, every code of the core has its Greek text, Greek capitals carry no accents, dates
/// in Greek; the language switch in Settings, remembered, the default from Windows; the show log's
/// words and the report in the chosen language.
library;

import 'dart:convert';
import 'dart:io';

import 'package:ecoframes_show_player/src/l10n/el_checks.dart';
import 'package:ecoframes_show_player/src/l10n/el_hall.dart';
import 'package:ecoframes_show_player/src/l10n/el_laptop.dart';
import 'package:ecoframes_show_player/src/l10n/el_messages.dart';
import 'package:ecoframes_show_player/src/l10n/el_projector.dart';
import 'package:ecoframes_show_player/src/l10n/el_report.dart';
import 'package:ecoframes_show_player/src/l10n/el_source.dart';
import 'package:ecoframes_show_player/src/l10n/strings.dart';
import 'package:ecoframes_show_player/src/l10n/strings_el.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

/// The members a class declares at its top level (two spaces in), by name.
Set<String> _members(String source, String className) {
  final start = source.indexOf('class $className ');
  expect(start, greaterThanOrEqualTo(0), reason: 'class $className');
  final body = source.substring(start);
  final end = body.indexOf('\n}\n');
  final out = <String>{};
  final re = RegExp(r'^  (?! |static|final|const|//|@)[A-Za-z_<>?,() ]+?\s(?:get\s+)?([a-zA-Z]\w*)\s*(?:\(|=>|\{)', multiLine: true);
  for (final m in re.allMatches(body.substring(0, end))) {
    out.add(m[1]!);
  }
  return out;
}

/// Every message code written in the core's sources (`Msg('code', ...)`).
Set<String> _coreCodes() {
  final out = <String>{};
  final re = RegExp(r"(?<![A-Za-z_])Msg\(\s*'([a-z0-9_.]+)'");
  for (final f in Directory('packages/player_core/lib').listSync(recursive: true).whereType<File>()) {
    if (!f.path.endsWith('.dart')) continue;
    for (final m in re.allMatches(f.readAsStringSync())) {
      out.add(m[1]!);
    }
  }
  return out;
}

void main() {
  group('the strings', () {
    test('every member of AppStrings has its Greek', () {
      final en = _members(File('lib/src/l10n/strings.dart').readAsStringSync(), 'AppStrings');
      final el = _members(File('lib/src/l10n/strings_el.dart').readAsStringSync(), 'AppStringsEl');
      expect(en.length, greaterThan(300), reason: 'the scan finds the members');
      // The same in both languages: numbers and the projector's own names.
      const neutral = {'inOutTime', 'projectorModel'};
      expect(en.difference(el).difference(neutral), isEmpty, reason: 'members without Greek');
    });

    test("every code of the core's messages has its Greek text", () {
      final codes = _coreCodes();
      expect(codes.length, greaterThan(250), reason: 'the scan finds the codes');
      final missing = [
        for (final c in codes)
          if (!elCore.containsKey(c) && !elChecks.containsKey(c) && !elHall.containsKey(c) && !elProjector.containsKey(c) && !elSource.containsKey(c) && !elLaptop.containsKey(c)) c,
      ];
      expect(missing, isEmpty);
    });

    test('every Greek text of a code is made without its values (no throw), and in Greek', () {
      final all = {...elCore, ...elChecks, ...elHall, ...elProjector, ...elSource, ...elLaptop};
      for (final e in all.entries) {
        final text = e.value(Msg(e.key, 'English'));
        // (texts made only of other texts and values: empty without them)
        if (text.isEmpty || const {'text', 'check.text', 'prep.hz', 'prep.resolution.now', 'prep.resolution.target'}.contains(e.key)) continue;
        expect(RegExp('[α-ωΑ-Ωάέήίόύώ]').hasMatch(text) || text.startsWith('OSC') || text == 'English', isTrue,
            reason: '${e.key}: "$text"');
      }
    });

    test('Greek words in capitals carry no accents', () {
      final bad = RegExp('[ΆΈΉΊΌΎΏ](?=[Α-Ω])|(?<=[Α-Ω])[ΆΈΉΊΌΎΏ]');
      for (final f in Directory('lib/src/l10n').listSync().whereType<File>()) {
        final lines = f.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          expect(bad.hasMatch(lines[i]), isFalse, reason: '${f.path}:${i + 1}: ${lines[i].trim()}');
        }
      }
      const el = AppStringsEl();
      expect(el.caps('Τώρα παίζει'), 'ΤΩΡΑ ΠΑΙΖΕΙ');
      expect(el.panelTitle(PanelId.projector), 'ΠΡΟΒΟΛΕΑΣ');
      expect(el.cuesOf('Μάιος'), 'CUE: ΜΑΪΟΣ');
    });

    test('dates in Europe/Athens with Greek day and month names', () {
      const el = AppStringsEl();
      final evening = AthensTime(DateTime.utc(2026, 10, 1, 18)); // 21:00 EEST
      expect(el.date(evening), 'Πέμπτη 1 Οκτωβρίου 2026');
      expect(el.plannedTime(evening), '21:00:00 EEST, Πέμπτη 1 Οκτωβρίου 2026');
      expect(el.date(AthensTime(DateTime.utc(2027, 5, 3, 9))), 'Δευτέρα 3 Μαΐου 2027');
      expect(el.date(AthensTime(DateTime.utc(2026, 12, 31, 22, 30))), 'Παρασκευή 1 Ιανουαρίου 2027', reason: 'Athens is past midnight');
      expect(const AppStrings().date(evening), 'Thu 1 Oct 2026');
    });

    test('a core message: English as the core wrote it, Greek by its code, English for an unknown code', () {
      const m = Msg('engine.film_not_found', r'Film not found: D:\films\x.mkv', {'path': r'D:\films\x.mkv'});
      expect(const AppStrings().msg(m), r'Film not found: D:\films\x.mkv');
      expect(const AppStringsEl().msg(m), r'Η ταινία δεν βρέθηκε: D:\films\x.mkv');
      expect(const AppStringsEl().msg(const Msg('nobody.knows', 'In English')), 'In English');
      // a reason inside a reason, also after the show log's JSON
      const inner = Msg('sched.stalled', 'the Show Player did not run for 47 min (the laptop slept?)', {'mono': '47 min'});
      const outer = Msg('sched.missed', 'missed: ...', {'why': inner});
      final viaJson = Msg.fromJson(jsonDecode(jsonEncode(outer)))!;
      expect(const AppStringsEl().msg(viaJson), 'χάθηκε: το Show Player δεν έτρεξε για 47 min (ο φορητός σε αναστολή λειτουργίας;)');
    });

    test("the show file's problems in Greek (the key stays as the file has it)", () {
      const el = AppStringsEl();
      expect(el.showProblem('items[2].fps: 300 must be 1..240'), 'items[2].fps: το 300 πρέπει να είναι 1..240');
      expect(el.showProblem('projector.pjlink.port: 0 must be a whole number 1..65535'),
          'projector.pjlink.port: το 0 πρέπει να είναι ακέραιος 1..65535');
      expect(el.showProblem('items[0].start_at: "25:00" must be a time "HH:MM" or "HH:MM:SS" (24 h)'),
          'items[0].start_at: το "25:00" πρέπει να είναι ώρα "ΩΩ:ΛΛ" ή "ΩΩ:ΛΛ:ΔΔ" (24ωρη)');
      expect(el.showProblem('not JSON: Unexpected character at character 12'),
          'δεν είναι JSON: Unexpected character στον χαρακτήρα 12');
      expect(el.showProblem('something new: in English'), 'something new: in English');
      expect(const AppStrings().showProblem('items[2].fps: 300 must be 1..240'), 'items[2].fps: 300 must be 1..240');
      // every rule of the loader is known: a show file with one problem of each kind
      final problems = <String>[];
      try {
        ShowFile.parse(jsonEncode({
          'format': 'ecoframes-show',
          'version': 1,
          'projector': {'screen': 'x', 'fullscreen': 'y', 'pjlink': {'host': 'a b', 'port': 0, 'password': 'has space'}},
          'audio': {'output': 'speakers', 'channels': 6},
          'kit': {'url': 'ftp://x'},
          'schedule': {'date': '1.10.2026', 'time_zone': 'Mars'},
          'items': [
            {'id': 'bad id!', 'film': '', 'fps': 300, 'start_at': '25:00', 'end_action': 'explode', 'in_s': 10, 'out_s': 5},
          ],
        }));
      } on ShowFileException catch (e) {
        problems.addAll(e.problems);
      }
      expect(problems, isNotEmpty);
      for (final p in problems) {
        expect(el.showProblem(p), isNot(p), reason: 'not in Greek: $p');
      }
    });

    test("the kit client's reasons in Greek", () {
      expect(elKitReason('no answer within 1.5 s'), 'καμία απάντηση μέσα σε 1,5 s (ίσως είναι απασχολημένο)', reason: '0.40.0: a timeout may be a busy hub');
      expect(elKitReason('connecting'), 'σύνδεση ...');
      expect(elKitReason('Δεν ήταν δυνατή η σύνδεση'), 'Δεν ήταν δυνατή η σύνδεση', reason: "the OS's own words stay");
    });
  });

  group('the show log and the report', () {
    test("a log line's words in the chosen language, from its codes", () {
      final line = {
        'type': 'refused',
        'action': 'next',
        'reason': 'There is no next item.',
        'msg': const Msg('engine.no_next', 'There is no next item.').toJson(),
      };
      expect(const AppStrings().logWords(line), 'Refused: Next: There is no next item.');
      expect(const AppStringsEl().logWords(line), 'Δεν έγινε: Επόμενη: Δεν υπάρχει επόμενο στοιχείο.');
      expect(const AppStringsEl().logWords({'type': 'timed_armed', 'title': 'Opening'}), 'Σε ετοιμότητα για την έναρξη Opening');
      expect(const AppStringsEl().logWords({'type': 'projector_auto_on', 'title': 'Μάιος'}),
          'Ο προβολέας άναψε για την προγραμματισμένη έναρξη της Μάιος');
      expect(const AppStringsEl().logWords({'type': 'kit', 'configured': false}), 'Κανένα Inclusia σε αυτό το αρχείο προβολής');
      expect(const AppStrings().logWords({'type': 'kit', 'configured': false}), 'No Inclusia in this show file');
    });

    test('the show log writes the words next to the codes', () async {
      final dir = await Directory.systemTemp.createTemp('p6-log');
      addTearDown(() => dir.delete(recursive: true));
      final log = ShowLog(dir: dir.path, clocks: SystemClocks())
        ..open(const ShowDate(2026, 10, 1))
        ..describe = (l) => (lang: 'el', words: const AppStringsEl().logWords(l));
      log.write('alarm', {'text': 'Film not found: x', 'msg': const Msg('engine.film_not_found', 'Film not found: x', {'path': 'x'})});
      final lines = ShowLog.read(log.path!);
      expect(lines.single['type'], 'alarm');
      expect((lines.single['msg'] as Map)['code'], 'engine.film_not_found');
      expect(lines.single['lang'], 'el');
      expect(lines.single['words'], 'Συναγερμός: Η ταινία δεν βρέθηκε: x');
    });

    test('the report in Greek', () {
      final lines = <Map<String, Object?>>[
        {'local': '20:40:12', 'type': 'app_start', 'computer': 'FESTIVAL-1'},
        {'local': '20:40:13', 'type': 'show_open', 'title': 'Ημέρα 1', 'day': '2026-10-01', 'items': []},
        {'local': '21:00:00', 'type': 'started', 'id': 'o', 'title': 'Opening', 'mode': 'go', 'position': 0},
        {'local': '21:02:00', 'type': 'blackout', 'on': true, 'sound': true},
        {
          'local': '21:03:00',
          'type': 'alarm',
          'text': 'mpv could not play Opening: error',
          'msg': const Msg('engine.play_error', 'mpv could not play Opening: error', {'title': 'Opening', 'error': 'error'}).toJson(),
        },
        {'local': '21:06:41', 'type': 'ended', 'id': 'o', 'title': 'Opening', 'end_action': 'holding', 'position': 401},
      ];
      const t = ReportTextEl();
      final d = ShowReport.build(lines, logName: 'show-2026-10-01.jsonl', text: t);
      expect(d.incidents, contains('21:02:00  BLACKOUT (ο ήχος συνέχισε) κατά την «Opening»'));
      expect(d.incidents, contains('21:03:00  ΣΥΝΑΓΕΡΜΟΣ: Το mpv δεν μπόρεσε να παίξει την «Opening»: error'));
      final html = ShowReport.html(d, text: t);
      expect(html, contains('<html lang="el">'));
      expect(html, contains('Ημέρα προβολής 1 Οκτωβρίου 2026'));
      expect(html, contains('<th>Ταινία</th>'));
      expect(html, contains('το τέλος της (μετά εικόνα αναμονής)'));
      expect(ShowReport.csv(d, text: t), startsWith('Ταινία,Προγραμματισμένη,'));
    });
  });

  group('the language switch', () {
    testWidgets('the default follows Windows: Greek', (t) async {
      await pumpScreen(t, idleState(), workspace: testWorkspace(systemLocale: 'el-GR'));
      expect(find.text('Χώρος εργασίας'), findsOneWidget);
    });

    testWidgets('the default follows Windows: English', (t) async {
      await pumpScreen(t, idleState(), workspace: testWorkspace(systemLocale: 'en-US'));
      expect(find.text('Workspace'), findsOneWidget);
    });

    testWidgets('Settings: Greek at once, remembered; English again', (t) async {
      final store = MemoryWorkspaceStore();
      final ws = testWorkspace(store: store, systemLocale: 'en-US');
      await pumpScreen(t, idleState(), workspace: ws);
      expect(find.text('Workspace'), findsOneWidget);
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.comma);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      expect(find.text('Follow Windows (English)'), findsOneWidget);
      await t.tap(find.byKey(const Key('language-el')));
      await t.pumpAndSettle();
      // 0.20.0: the window in Greek at once, the screen behind it at Save
      expect(find.text('ΓΛΩΣΣΑ'), findsOneWidget);
      expect(find.text('Όπως τα Windows (English)'), findsOneWidget);
      expect(find.text('Workspace'), findsOneWidget);
      await t.tap(find.byKey(const Key('settings-save')));
      await t.pumpAndSettle();
      expect(find.text('Χώρος εργασίας'), findsOneWidget);
      expect(find.text('ΛΙΣΤΑ'), findsOneWidget);
      await ws.flush();
      expect(jsonDecode(store.text!)['language'], 'el');
      // a restart reads it back
      final again = await WorkspaceController.load(skins: testSkins, store: store, systemLocale: 'en-US');
      expect(again.language, 'el');
      ws.setLanguage(LanguageChoice.en);
      await t.pumpAndSettle();
      expect(find.text('Workspace'), findsOneWidget);
      await t.pump(const Duration(seconds: 1)); // the save
    });

    testWidgets('Flutter\'s own words follow (a text field\'s menu)', (t) async {
      await pumpScreen(t, idleState(), language: LanguageChoice.el);
      final ctx = t.element(find.byType(Scaffold).first);
      expect(MaterialLocalizations.of(ctx).copyButtonLabel, 'Αντιγραφή');
    });
  });
}
