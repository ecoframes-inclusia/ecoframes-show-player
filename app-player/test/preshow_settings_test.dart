// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Settings > Before each film and the film's pre-show (0.33.0, P11y; ADR-0027 point 3): the template library
/// (New with entries in order, the elastic one, the timing line, problems by field; Duplicate, Copy for this
/// venue, Delete), the open show's plans, the film's template chosen in Edit film > Playback; every word in
/// Greek; goldens of the group and the editor in English and Greek. A template library in a temporary
/// folder; sync file work only (busy-PC safe).
library;

import 'dart:convert';
import 'dart:io';

import 'package:ecoframes_show_player/src/workspace/workspace.dart' show LanguageChoice;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ecoframes_show_player/src/features/editor/inspector_switch.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart' show UserLevel;
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'settings_window_test.dart' show FakeSettingsHost;
import 'support.dart';

Set<String> _members(String source, String className) {
  final start = source.indexOf('class $className ');
  final body = source.substring(start);
  final end = body.indexOf('\n}\n');
  final re = RegExp(r'^  (?! |static|final|const|//|@)[A-Za-z_<>?,() ]+?\s(?:get\s+)?([a-zA-Z]\w*)\s*(?:\(|=>|\{)', multiLine: true);
  return {for (final m in re.allMatches(body.substring(0, end))) m[1]!};
}

PreShowTemplate _standard() => PreShowTemplate.fromJson({
      'format': 'ecoframes-preshow',
      'version': 1,
      'id': 'standard',
      'name': 'Standard 20 min',
      'length_min': 20,
      'entries': [
        {'kind': 'music', 'title': {'en': 'Walk-in', 'el': 'Υποδοχή'}, 'file': 'music/house.mp3', 'elastic': true},
        {'kind': 'slide', 'title': 'Sponsor: {sponsor}', 'picture': 'slides/sponsor.png', 'duration_s': 20},
        {'kind': 'film', 'title': 'Festival trailer', 'file': 'trailers/festival.mkv', 'duration_s': 90},
      ],
      'cues': [
        {'at': 'end-0:30', 'prompt': 'Lights to half'},
      ],
    });

Future<void> _settle(WidgetTester t) => t.pumpAndSettle();

Future<void> _tap(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await _settle(t);
  await t.tap(find.byKey(Key(key)));
  await _settle(t);
}

Future<void> _type(WidgetTester t, String key, String text) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.enterText(find.byKey(Key(key)), text);
  await _settle(t);
}

Future<void> _openGroup(WidgetTester t) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await t.sendKeyEvent(LogicalKeyboardKey.comma);
  await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await _settle(t);
  await t.tap(find.byKey(const Key('settings-group-preShow')));
  await _settle(t);
}

Future<void> _ctrlS(WidgetTester t) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await t.sendKeyEvent(LogicalKeyboardKey.keyS);
  await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await _settle(t);
}

void main() {
  // 0.50.0 (P16): the Edit film > Playback test keeps the 0.48.0 editor (the Inspector's fallback)
  setUp(() => inspectorAsDrawn = false);
  tearDown(() => inspectorAsDrawn = true);

  late Directory dir;
  late PreShowLibrary lib;
  late FakeSettingsHost host;
  final sep = Platform.pathSeparator;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('preshow_settings_test');
    lib = PreShowLibrary('${dir.path}${sep}templates')..save(_standard());
    host = FakeSettingsHost()..templates = lib;
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('every member of ProgrammeText and SheetText has its Greek', () {
    final en = _members(File('lib/src/l10n/programme_strings.dart').readAsStringSync(), 'ProgrammeText');
    final el = _members(File('lib/src/l10n/programme_strings_el.dart').readAsStringSync(), 'ProgrammeTextEl');
    expect(en.length, greaterThan(100), reason: 'the scan finds the members');
    expect(en.difference(el), isEmpty, reason: 'members without Greek');
    final sen = _members(File('packages/player_core/lib/src/programme/sheets.dart').readAsStringSync(), 'SheetText');
    final sel = _members(File('lib/src/l10n/programme_strings_el.dart').readAsStringSync(), 'SheetTextEl');
    expect(sen.length, greaterThan(20));
    expect(sen.difference(sel), isEmpty, reason: 'export words without Greek');
  });

  testWidgets('the library: a template\'s row; New with entries, the elastic one, problems by field, the timing', (t) async {
    await pumpScreen(t, level: UserLevel.technician, withShow(idleState(), demoShow), editor: FakeEditor(demoShow), settings: host, size: const Size(1600, 1000));
    await _openGroup(t);
    expect(find.byKey(const Key('settings-preshow-standard')), findsOneWidget);
    expect(find.textContaining('20 min, 3 entries, fixed 1:50, one elastic'), findsOneWidget);
    await _tap(t, 'settings-preshow-new');
    await _type(t, 'preshow-name', 'Short walk-in');
    expect(t.widget<TextField>(find.byKey(const Key('preshow-id'))).controller!.text, 'short-walk-in');
    await _type(t, 'preshow-length_min', '5');
    // the first entry is music, elastic; a slide added without its picture: named by its field
    await _type(t, 'preshow-entries[0].file', 'music/house.mp3');
    await _tap(t, 'preshow-add');
    await _type(t, 'preshow-entries[1].duration_s', '30');
    await _ctrlS(t);
    expect(find.text('entries[1].picture: a slide entry names its picture'), findsWidgets);
    await _type(t, 'preshow-entries[1].picture', 'slides/welcome.png');
    await _type(t, 'preshow-entries[1].title.en', 'Welcome to {venue}');
    await _type(t, 'preshow-entries[1].title.el', 'Καλώς ήρθατε στο {venue}');
    expect(t.widget<Text>(find.byKey(const Key('preshow-timing'))).data, 'Fixed entries 0:30 of 5:00; the elastic entry takes the other 4:30.');
    await _type(t, 'preshow-cues', 'end-0:20 Lights down');
    await _ctrlS(t);
    final saved = lib.template('short-walk-in')!;
    expect([saved.lengthMin, saved.entries.length, saved.entries[0].elastic, saved.entries[1].title.el], [5, 2, true, 'Καλώς ήρθατε στο {venue}']);
    expect(saved.cues.single, {'at': 'end-0:20', 'prompt': 'Lights down'});
    expect(File(lib.pathOf('short-walk-in')).existsSync(), isTrue);
    expect(host.changedTemplates, ['saved short-walk-in']);
  });

  testWidgets('Edit moves an entry; Duplicate; Copy for this venue (a venue copy wins there); Delete asks', (t) async {
    final venue = VenueFile.blank(id: 'cine-aegli', name: 'Cine Aegli');
    final show = ShowFile.parse(jsonEncode({...jsonDecode(ShowFile.encode(demoShow)) as Map<String, Object?>, 'venue': 'cine-aegli'}),
        venues: MemoryVenues([venue]));
    await pumpScreen(t, level: UserLevel.technician, withShow(idleState(), show), editor: FakeEditor(show), settings: host, size: const Size(1600, 1000));
    await _openGroup(t);
    await _tap(t, 'settings-preshow-edit-standard');
    await _tap(t, 'preshow-entries[2].up');
    await _tap(t, 'editor-save');
    expect([for (final e in lib.template('standard')!.entries) e.kind], [EntryKind.music, EntryKind.film, EntryKind.slide]);
    await _tap(t, 'settings-preshow-duplicate-standard');
    expect(lib.template('standard-20-min-copy')!.name, 'Standard 20 min (copy)');
    await _tap(t, 'settings-preshow-copy-standard');
    expect(lib.isOverride('standard', 'cine-aegli'), isTrue);
    expect(find.byKey(const Key('settings-preshow-venue-standard')), findsOneWidget);
    await _tap(t, 'settings-preshow-delete-standard-20-min-copy');
    await _tap(t, 'ask-yes');
    expect(lib.template('standard-20-min-copy'), isNull);
    expect(host.changedTemplates, ['saved standard', 'duplicated standard-20-min-copy', 'venue_copy standard', 'deleted standard-20-min-copy']);
  });

  testWidgets('the open show\'s plans: when each begins, the elastic entry, too long, missing', (t) async {
    host.preShowPlans = [
      PreShowPlan(featureId: 'main', templateId: 'standard', template: _standard(), lengthS: 1200, fixedS: 110, elasticS: 1090, startsAt: const ClockTime(20, 40)),
      const PreShowPlan(featureId: 'close', templateId: 'gone'),
    ];
    await pumpScreen(t, level: UserLevel.technician, withShow(idleState(), demoShow), editor: FakeEditor(demoShow), settings: host, size: const Size(1600, 1000));
    await _openGroup(t);
    expect(t.widget<Text>(find.byKey(const Key('settings-preshow-plan-main'))).data, 'The River Remembers: Standard 20 min, from 20:40, elastic 18:10');
    expect(t.widget<Text>(find.byKey(const Key('settings-preshow-plan-close'))).data, contains('"gone" is not on this laptop'));
  });

  testWidgets('Edit film > Playback: the film\'s pre-show template and its own length, written with the film', (t) async {
    final ed = FakeEditor(demoShow);
    await pumpScreen(t, level: UserLevel.technician, withShow(idleState(), demoShow), editor: ed, settings: host, size: const Size(1600, 1000));
    await t.sendKeyEvent(LogicalKeyboardKey.keyE);
    await _settle(t);
    await t.tap(find.byKey(const Key('edit-film-group-playback')));
    await _settle(t);
    await t.ensureVisible(find.byKey(const ValueKey('edit-pre-show-null')));
    await t.tap(find.byKey(const ValueKey('edit-pre-show-null')));
    await _settle(t);
    await t.tap(find.text('Standard 20 min (20 min)').last);
    await _settle(t);
    await _type(t, 'edit-pre-show-length', '25');
    await _ctrlS(t);
    expect((ed.applied.single as EditItem).changes, {'pre_show': {'template': 'standard', 'length_min': 25}});
  });

  group('goldens', () {
    final desktop = TargetPlatformVariant.only(TargetPlatform.windows);
    for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
      testWidgets('$prefix Pre-show at 1440 x 900 and the template editor', (t) async {
        host
          ..templates = _Shown([_standard()])
          ..preShowPlans = [
            PreShowPlan(featureId: 'main', templateId: 'standard', template: _standard(), lengthS: 1200, fixedS: 110, elasticS: 1090, startsAt: const ClockTime(20, 40)),
          ];
        await pumpScreen(t, level: UserLevel.technician, withShow(idleState(), demoShow), editor: FakeEditor(demoShow), language: lang, size: const Size(1440, 900), settings: host);
        await _openGroup(t);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${prefix}settings_preshow_1440.png'));
        await _tap(t, 'settings-preshow-edit-standard');
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${prefix}preshow_editor_1440.png'));
      }, tags: ['golden'], variant: desktop);
    }
  });
}

/// A library shown with a fixed folder (the goldens): its templates in memory.
class _Shown extends PreShowLibrary {
  _Shown(this._list) : super(r'C:\Users\op\AppData\Local\EcoFrames\ShowPlayer\templates');

  final List<PreShowTemplate> _list;

  @override
  List<PreShowTemplate> get templates => _list;
  @override
  PreShowTemplate? template(String id, {String? venue}) => _list.where((t) => t.id == id).firstOrNull;
}
