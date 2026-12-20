// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Settings window (0.20.0, P11i; the design notes of the player "Version 0.20.0 (P11i)"): the gear and the
/// keys that open it (Ctrl+, on General, Ctrl+E on the show's title, the menus), the group list by
/// keyboard and for a screen reader, every group's settings read and written where they belong (the
/// laptop's workspace.json or the show file), Reset per group, Cancel, the lock during a film, the
/// laptop defaults used where new items are made, older files, both languages; the goldens at
/// 1920 x 1080 and 1440 x 900 in English and Greek.
library;

import 'dart:convert';
import 'dart:io';

import 'package:ecoframes_show_player/src/features/checks/checks_controller.dart';
import 'package:ecoframes_show_player/src/features/remote/remote_controller.dart';
import 'package:ecoframes_show_player/src/features/settings/settings_host.dart';
import 'package:ecoframes_show_player/src/features/settings/settings_model.dart';
import 'package:ecoframes_show_player/src/features/spoken/spoken_controller.dart';
import 'package:ecoframes_show_player/src/l10n/settings_strings.dart';
import 'package:ecoframes_show_player/src/l10n/settings_strings_el.dart';
import 'package:ecoframes_show_player/src/theme/skin.dart';
import 'package:ecoframes_show_player/src/ui/toggle_row.dart';
import 'package:ecoframes_show_player/src/workspace/laptop_settings.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

final _show = demoShow.copyWith(baseDir: r'D:\shows');
PlayerState _idle() => withShow(idleState(), _show);
PlayerState _playing() => withShow(playingState(), _show);

/// The app's side of the window, recorded.
class FakeSettingsHost implements SettingsHost {
  List<String> outputs = ['Headphones (Realtek(R) Audio)', 'Speakers (Realtek(R) Audio)'];
  final opened = <String>[];
  final edited = <String>[];
  bool pin = true;
  var asked = 0;

  @override
  String get stateDir => r'C:\Users\op\AppData\Local\EcoFrames\ShowPlayer';
  @override
  String get logsDir => r'C:\Users\op\AppData\Local\EcoFrames\ShowPlayer\logs';
  @override
  String get musicListPath => r'C:\Users\op\AppData\Local\EcoFrames\ShowPlayer\music\music-list.json';
  @override
  Future<List<String>> laptopOutputs() async {
    asked++;
    return outputs;
  }

  @override
  Future<void> openFolder(String path) async => opened.add(path);
  @override
  Future<void> editFile(String path) async => edited.add(path);
  @override
  bool get pinGiven => pin;
  @override
  void forgetPin() => pin = false;

  // 0.32.0 (P11x): the venues (test/venue_settings_test.dart gives a library).
  VenueLibrary? library;
  Msg? blocked;
  final changedVenues = <String>[];
  String? importPath;
  String? exportPath;
  @override
  VenueLibrary? get venues => library;
  @override
  Msg? get venueBlocked => blocked;
  @override
  Future<void> venueChanged(String id, String how) async => changedVenues.add('$how $id');
  @override
  Future<String?> pickVenueFile() async => importPath;
  @override
  Future<String?> pickVenueExport(String suggestedName) async => exportPath;

  // 0.33.0 (P11y): the pre-show templates (test/preshow_settings_test.dart gives a library).
  PreShowLibrary? templates;
  final changedTemplates = <String>[];
  @override
  PreShowLibrary? get preShows => templates;
  @override
  Future<void> preShowsChanged(String id, String how) async => changedTemplates.add('$how $id');
  @override
  List<PreShowPlan> preShowPlans = const [];

  // 0.33.0 (P11y): the file tools (test/programme_tools_test.dart sets them).
  String? importFile;
  String? folder;
  String? saveFile;
  String? pdf;
  final written = <String, String>{};
  final openedShows = <String>[];
  @override
  Future<String?> pickImportFile({required bool playlist}) async => importFile;
  @override
  Future<String?> pickFolder({String? initial}) async => folder ?? initial;
  String? savedLabel;
  @override
  Future<String?> pickSaveFile(String suggestedName, List<String> extensions, {String? label}) async {
    savedLabel = label;
    return saveFile;
  }
  @override
  Future<void> writeTextFile(String path, String text) async {
    written[path] = text;
    File(path).writeAsStringSync(text);
  }

  @override
  Future<String?> pdfOf(String htmlPath) async => pdf;
  @override
  String? get pdfProblem => pdf == null ? 'no PDF here' : null;
  @override
  Future<void> openShowFile(String path) async => openedShows.add(path);

  @override
  SpokenController? get spoken => null;
}

Future<void> _key(WidgetTester t, LogicalKeyboardKey k, {bool control = false, bool shift = false}) async {
  if (control) await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await t.sendKeyEvent(k);
  if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (control) await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await t.pumpAndSettle();
}

Future<void> _open(WidgetTester t) => _key(t, LogicalKeyboardKey.comma, control: true);

Future<void> _group(WidgetTester t, SettingsGroup g) async {
  await t.tap(find.byKey(Key('settings-group-${g.name}')));
  await t.pumpAndSettle();
}

Future<void> _save(WidgetTester t) async {
  await t.tap(find.byKey(const Key('settings-save')));
  await t.pumpAndSettle();
}

String _title(WidgetTester t) => t.widget<Text>(find.byKey(const Key('settings-group-title'))).data!;

Future<void> _type(WidgetTester t, String key, String text) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.enterText(find.byKey(Key(key)), text);
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.pumpAndSettle();
  await t.tap(find.byKey(Key(key)));
  await t.pumpAndSettle();
}

/// The members a class declares at its top level (as l10n_test.dart reads them).
Set<String> _members(String source, String className) {
  final start = source.indexOf('class $className ');
  final body = source.substring(start);
  final end = body.indexOf('\n}\n');
  final re = RegExp(r'^  (?! |static|final|const|//|@)[A-Za-z_<>?,() ]+?\s(?:get\s+)?([a-zA-Z]\w*)\s*(?:\(|=>|\{)', multiLine: true);
  return {for (final m in re.allMatches(body.substring(0, end))) m[1]!};
}

void main() {
  group('the words', () {
    test('every member of SettingsText has its Greek, and every group a name and a hint in both', () {
      final en = _members(File('lib/src/l10n/settings_strings.dart').readAsStringSync(), 'SettingsText');
      final el = _members(File('lib/src/l10n/settings_strings_el.dart').readAsStringSync(), 'SettingsTextEl');
      expect(en.length, greaterThan(60));
      expect(en.difference(el), isEmpty, reason: 'members without Greek');
      for (final g in SettingsGroup.values) {
        // P11k: the Inclusia group is named by the brand, in Latin letters in Greek too (U15).
        if (g == SettingsGroup.kit) {
          expect([const SettingsTextEl().groupName(g), const SettingsText().groupName(g)], ['Inclusia', 'Inclusia']);
          continue;
        }
        expect(const SettingsTextEl().groupName(g), isNot(const SettingsText().groupName(g)));
        expect(const SettingsTextEl().groupHint(g), isNot(const SettingsText().groupHint(g)));
      }
    });

    test('every show file setting of the old dialog is in a group, and every group with settings can be reset', () {
      final placed = [for (final l in showFieldsOf.values) ...l];
      expect(placed.toSet(), SettingsDraft.fields.toSet(), reason: 'nothing of Show settings (Ctrl+E) is lost');
      expect(placed.length, placed.toSet().length, reason: 'each in one group');
      for (final g in SettingsGroup.values) {
        // (0.33.0: the pre-show templates are a library, acted on at once: nothing to reset)
        expect(SettingsWindowDraft.canReset(g), g != SettingsGroup.files && g != SettingsGroup.keyboard && g != SettingsGroup.preShow);
      }
    });
  });

  group('opening it', () {
    testWidgets('the gear in the top bar: its tooltip with the key, a click opens General; Esc closes', (t) async {
      await pumpScreen(t, level: UserLevel.technician, _idle(), editor: FakeEditor(_show));
      expect(find.byKey(const Key('settings-gear')), findsOneWidget);
      expect(find.byTooltip('Settings: the laptop and the show file (Ctrl+,)'), findsOneWidget);
      await t.tap(find.byKey(const Key('settings-gear')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('settings-window')), findsOneWidget);
      expect(_title(t), 'You and this laptop');
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'settings-groups', reason: 'the group list has the keys');
      await _key(t, LogicalKeyboardKey.escape);
      expect(find.byKey(const Key('settings-window')), findsNothing);
    });

    testWidgets('Ctrl+, opens General; Ctrl+E General with the show\'s title in the keys; the menus the same', (t) async {
      await pumpScreen(t, level: UserLevel.technician, _idle(), editor: FakeEditor(_show));
      await _open(t);
      expect(_title(t), 'You and this laptop');
      await _key(t, LogicalKeyboardKey.escape);
      await _key(t, LogicalKeyboardKey.keyE, control: true);
      expect(_title(t), 'You and this laptop');
      expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TextField>()?.key, const Key('settings-title'));
      await _key(t, LogicalKeyboardKey.escape);
      // The Workspace menu's Settings, the Show file menu's Show settings.
      await t.tap(find.byKey(const Key('workspace-menu')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Settings').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Settings').last);
      await t.pumpAndSettle();
      expect(_title(t), 'You and this laptop');
      await _key(t, LogicalKeyboardKey.escape);
      await t.tap(find.byKey(const Key('show-menu')));
      await t.pumpAndSettle();
      await t.tap(find.text("The show's settings..."));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('settings-window')), findsOneWidget);
    });

    testWidgets('without a show file open: the show file\'s settings shown, not editable, and why', (t) async {
      final s = PlayerState(engine: readyEngine, show: const Show(), lead: computeLead(const SyncConfig()));
      await pumpScreen(t, level: UserLevel.technician, s, editor: FakeEditor(const Show()));
      await _key(t, LogicalKeyboardKey.keyE, control: true);
      expect(find.textContaining('No show file is open'), findsOneWidget);
      expect(t.widget<TextField>(find.byKey(const Key('settings-title'))).enabled, isFalse);
      await _group(t, SettingsGroup.projector);
      expect(t.widget<TextField>(find.byKey(const Key('settings-projector.screen'))).enabled, isFalse);
    });

    testWidgets('a show file that cannot be read: its problems named, the laptop\'s settings still work', (t) async {
      final ed = _BrokenEditor(_show);
      final h = await pumpScreen(t, level: UserLevel.technician, _idle(), editor: ed);
      await _open(t);
      expect(find.textContaining("The show file's settings could not be read: items: broken"), findsOneWidget);
      await _tap(t, 'settings-monitor-on');
      await _save(t);
      expect(h.workspace.state.monitorAtStart, isTrue);
      expect(ed.applied, isEmpty);
    });
  });

  group('the group list', () {
    testWidgets('Up and Down choose a group, Home and End; Tab goes into the group', (t) async {
      await pumpScreen(t, level: UserLevel.technician, _idle(), editor: FakeEditor(_show));
      await _open(t);
      await _key(t, LogicalKeyboardKey.arrowDown);
      expect(_title(t), 'Languages for guests', reason: '0.48.0 (P14): the festival plan second');
      await _key(t, LogicalKeyboardKey.arrowDown);
      // 0.50.0 (P16, item 23a): the drawn order, the Technician's groups last
      expect(_title(t), "The day's programme");
      await _key(t, LogicalKeyboardKey.arrowDown);
      expect(_title(t), 'Before each film');
      await _key(t, LogicalKeyboardKey.arrowDown);
      expect(_title(t), 'Playing films');
      await _key(t, LogicalKeyboardKey.arrowUp);
      expect(_title(t), 'Before each film');
      await _key(t, LogicalKeyboardKey.end);
      expect(_title(t), 'Files');
      await _key(t, LogicalKeyboardKey.arrowDown);
      expect(_title(t), 'Files', reason: 'the last stays');
      await _key(t, LogicalKeyboardKey.home);
      expect(_title(t), 'You and this laptop');
      await _key(t, LogicalKeyboardKey.tab);
      expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TextField>()?.key, const Key('settings-title'),
          reason: "Tab: the group's first setting");
      // B is a letter in a text field, BLACKOUT outside (the dialog's rule).
      await _key(t, LogicalKeyboardKey.keyB);
      expect(find.byKey(const Key('settings-window')), findsOneWidget);
    });

    testWidgets('for a screen reader: the list, each group with its place, chosen, changed, to fix', (t) async {
      final sem = t.ensureSemantics();
      await pumpScreen(t, level: UserLevel.technician, _idle(), editor: FakeEditor(_show));
      await _open(t);
      expect(find.bySemanticsLabel(RegExp('^Settings groups')), findsOneWidget);
      expect(t.getSemantics(find.byKey(const Key('settings-group-general'))),
          isSemantics(label: 'You and this laptop, group 1 of 11', isSelected: true, isButton: true));
      expect(t.getSemantics(find.byKey(const Key('settings-group-audio'))), isSemantics(label: 'Sound, group 9 of 11', isSelected: false));
      await _tap(t, 'settings-monitor-on');
      await _group(t, SettingsGroup.playback);
      await _type(t, 'settings-new.fade_out_s', '99');
      expect(t.getSemantics(find.byKey(const Key('settings-group-general'))).label, 'You and this laptop, group 1 of 11, changed');
      expect(t.getSemantics(find.byKey(const Key('settings-group-playback'))).label, 'Playing films, group 5 of 11, changed, something to fix');
      // Where a setting is kept, read with it.
      expect(find.bySemanticsLabel(RegExp('^Laptop: Kept on this laptop')), findsWidgets);
      sem.dispose();
    });
  });

  group('General', () {
    testWidgets('the title (show file), the language, the skin, the monitor (laptop): each at Save where it belongs', (t) async {
      final store = MemoryWorkspaceStore();
      final ws = testWorkspace(level: UserLevel.technician, store: store, systemLocale: 'en-US');
      final ed = FakeEditor(_show);
      final h = await pumpScreen(t, level: UserLevel.technician, _idle(), editor: ed, workspace: ws);
      await _open(t);
      await _type(t, 'settings-title', 'Day 2');
      await _tap(t, 'language-el');
      // The window speaks Greek at once; the screen behind it at Save.
      expect(_title(t), 'Εσείς και αυτός ο φορητός');
      expect(find.text('Workspace'), findsOneWidget);
      await _tap(t, 'skin-studio');
      await _tap(t, 'settings-monitor-on');
      expect(ed.applied, isEmpty);
      expect(ws.state.skinId, Skins.defaultId);
      await _save(t);
      expect((ed.applied.single as EditSettings).changes, {'title': 'Day 2'}, reason: 'only the show file\'s, only what changed');
      expect([ws.state.language, ws.state.skinId, ws.state.monitorAtStart], [LanguageChoice.el, 'studio', isTrue]);
      expect(find.text('Χώρος εργασίας'), findsOneWidget);
      expect(h.playback.message, 'Οι ρυθμίσεις αποθηκεύτηκαν.');
      await ws.flush();
      final j = jsonDecode(store.text!) as Map<String, Object?>;
      expect([j['language'], j['skin'], j['monitor_at_start']], ['el', 'studio', true]);
      expect(j.containsKey('title'), isFalse, reason: 'the title is the show file\'s');
    });

    testWidgets('Reset General: the laptop\'s back to the defaults, the show\'s title stays; Cancel keeps everything', (t) async {
      final ws = testWorkspace(level: UserLevel.technician);
      ws.setSettings((s) => s.copyWith(language: LanguageChoice.en, skinId: 'daylight', monitorAtStart: true));
      final ed = FakeEditor(_show);
      await pumpScreen(t, level: UserLevel.technician, _idle(), editor: ed, workspace: ws);
      await _open(t);
      await _type(t, 'settings-title', 'Changed');
      await t.tap(find.byKey(const Key('settings-reset')));
      await t.pumpAndSettle();
      expect(find.text('Changed'), findsOneWidget, reason: 'the title is never reset');
      // Cancel: nothing kept.
      await t.tap(find.byKey(const Key('settings-cancel')));
      await t.pumpAndSettle();
      expect(ed.applied, isEmpty);
      expect([ws.state.language, ws.state.skinId, ws.state.monitorAtStart], [LanguageChoice.en, 'daylight', isTrue]);
      // Reset, then Save.
      await _open(t);
      await t.tap(find.byKey(const Key('settings-reset')));
      await t.pumpAndSettle();
      await _save(t);
      expect([ws.state.language, ws.state.skinId, ws.state.monitorAtStart], [LanguageChoice.system, Skins.defaultId, isFalse]);
      expect(ed.applied, isEmpty, reason: 'nothing of the show file changed');
    });
  });

  group('Projector', () {
    testWidgets('the display, full screen, the lag, the holding slide, PJLink: written to the show file; the Epson notes', (t) async {
      final ed = FakeEditor(_show);
      await pumpScreen(t, level: UserLevel.technician, _idle(), editor: ed);
      await _open(t);
      await _group(t, SettingsGroup.projector);
      expect(find.textContaining('Standby Mode = Communication On'), findsOneWidget);
      await _type(t, 'settings-projector.screen', '2');
      await _tap(t, 'settings-fullscreen');
      await _type(t, 'settings-sync.projector_lag_ms', '80');
      await _tap(t, 'settings-slide');
      await _type(t, 'settings-projector.pjlink.host', '192.168.1.60');
      await _key(t, LogicalKeyboardKey.keyS, control: true);
      expect((ed.applied.single as EditSettings).changes, {
        'projector': {'screen': 2, 'fullscreen': false, 'pjlink': {'host': '192.168.1.60'}},
        'sync': {'projector_lag_ms': 80},
        'holding_slide': {'on': true},
      });
      expect(ed.show.projector.pjlink?.host, '192.168.1.60');
    });

    // 0.57.3 (Q2): the display's rate follows each film unless the file says off
    testWidgets("the projector display's rate per film: on by default, off saved as \"off\"", (t) async {
      final ed = FakeEditor(_show);
      await pumpScreen(t, level: UserLevel.technician, _idle(), editor: ed);
      await _open(t);
      await _group(t, SettingsGroup.projector);
      expect(find.text("Match the projector display's rate to each film"), findsOneWidget);
      final sw = find.descendant(of: find.byKey(const Key('settings-display_rate')), matching: find.byType(SwitchListTile));
      expect(t.widget<SwitchListTile>(sw).value, isTrue, reason: 'absent = per film');
      await t.ensureVisible(sw);
      await t.tap(sw);
      await t.pumpAndSettle();
      await _key(t, LogicalKeyboardKey.keyS, control: true);
      expect((ed.applied.single as EditSettings).changes, {'display_rate': 'off'});
    });

    testWidgets('a problem by its field: the group marked, Save waits', (t) async {
      final ed = FakeEditor(_show);
      await pumpScreen(t, level: UserLevel.technician, _idle(), editor: ed);
      await _open(t);
      await _group(t, SettingsGroup.projector);
      await _type(t, 'settings-projector.pjlink.host', '192.168.1.60');
      await _type(t, 'settings-projector.pjlink.port', '0');
      expect(find.textContaining('projector.pjlink.port'), findsOneWidget);
      // 0.50.0 (P16, item 23a; item 21's rule): Save is always pressable; with a wrong field it says what to fix
      await t.tap(find.byKey(const Key('settings-save')));
      await t.pumpAndSettle();
      expect(ed.applied, isEmpty);
      expect(find.text('Save waits: Picture and projector: fix the marked fields'), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('settings-group-projector')), matching: find.byIcon(Icons.error_outline_rounded)),
          findsOneWidget);
      await _key(t, LogicalKeyboardKey.keyS, control: true);
      expect(ed.applied, isEmpty);
    });

    testWidgets('while a film is loaded: the display and full screen locked (and Reset leaves them), PJLink free', (t) async {
      final ed = FakeEditor(_show);
      await pumpScreen(t, level: UserLevel.technician, _playing(), editor: ed);
      await _open(t);
      await _group(t, SettingsGroup.projector);
      expect(find.text('OUTPUT LOCKED: the projector and the sound cannot change while a film is loaded.'), findsOneWidget);
      expect(t.widget<TextField>(find.byKey(const Key('settings-projector.screen'))).enabled, isFalse);
      expect(t.widget<CheckboxListTile>(find.byKey(const Key('settings-fullscreen'))).onChanged, isNull);
      await _type(t, 'settings-projector.pjlink.host', '192.168.1.60');
      await t.tap(find.byKey(const Key('settings-reset')));
      await t.pumpAndSettle();
      await _type(t, 'settings-sync.projector_lag_ms', '70');
      await _save(t);
      final c = (ed.applied.single as EditSettings).changes;
      expect(c, {'sync': {'projector_lag_ms': 70}, 'holding_picture': null}, reason: 'Reset: the picture none, the screen kept');
    });
  });

  testWidgets('a film loaded while the window is open locks the outputs at once; unloaded, they are free again', (t) async {
    final h = await pumpScreen(t, level: UserLevel.technician, _idle(), editor: FakeEditor(_show));
    await _open(t);
    await _group(t, SettingsGroup.projector);
    expect(t.widget<TextField>(find.byKey(const Key('settings-projector.screen'))).enabled, isTrue);
    await h.push(t, _playing());
    expect(t.widget<TextField>(find.byKey(const Key('settings-projector.screen'))).enabled, isFalse);
    // The film's position moving changes nothing in the window.
    await h.push(t, withShow(playingState(), _show));
    expect(find.text('OUTPUT LOCKED: the projector and the sound cannot change while a film is loaded.'), findsOneWidget);
    await h.push(t, _idle());
    expect(t.widget<TextField>(find.byKey(const Key('settings-projector.screen'))).enabled, isTrue);
  });

  group('Audio', () {
    testWidgets('P11r: a 16-channel show (the 24-bit card) shows 16 chosen; 4- and 8-channel shows have no 16', (t) async {
      final show16 = demoShow.copyWith(baseDir: r'D:\shows', audio: const AudioConfig(channels: 16));
      await pumpScreen(t, level: UserLevel.technician, withShow(idleState(), show16), editor: FakeEditor(show16), workspace: testWorkspace(level: UserLevel.technician), settings: FakeSettingsHost());
      await _open(t);
      await _group(t, SettingsGroup.audio);
      await t.ensureVisible(find.text('16 (24 bit)'));
      await t.pumpAndSettle();
      final b = t.widget<ToggleRow<int>>(find.byKey(const Key('settings-channels')));
      expect(b.selected, {16});
      expect(b.segments.map((s) => s.value), [4, 8, 16]);
    });

    testWidgets('the hub\'s card (show file); the laptop output from the list, never the hub (laptop); Reset', (t) async {
      final host = FakeSettingsHost();
      final ws = testWorkspace(level: UserLevel.technician);
      final ed = FakeEditor(_show);
      await pumpScreen(t, level: UserLevel.technician, _idle(), editor: ed, workspace: ws, settings: host);
      await _open(t);
      await _group(t, SettingsGroup.audio);
      expect(find.textContaining('found by its name and USB ID'), findsOneWidget);
      expect(find.textContaining('-20 dBFS RMS'), findsOneWidget, reason: 'the sound check\'s level, read only');
      expect(host.asked, 1);
      expect(find.text('Speakers (Realtek(R) Audio)'), findsOneWidget);
      await _tap(t, 'settings-laptop-Speakers (Realtek(R) Audio)');
      // (0.21.0: the group is longer, the card's channels may have scrolled out of sight)
      await t.ensureVisible(find.text('8 (7.1)'));
      await t.pumpAndSettle();
      await t.tap(find.text('8 (7.1)'));
      await t.pumpAndSettle();
      await _save(t);
      expect(ws.state.laptopOutput, 'Speakers (Realtek(R) Audio)');
      expect((ed.applied.single as EditSettings).changes, {'audio': {'channels': 8}});
      // A chosen output that is not there now: said so, used again when it is.
      host.outputs = ['Headphones (Realtek(R) Audio)'];
      await _open(t);
      await _group(t, SettingsGroup.audio);
      expect(find.text('Speakers (Realtek(R) Audio) (not there now: chosen by itself until it is)'), findsOneWidget);
      await t.tap(find.byKey(const Key('settings-reset')));
      await t.pumpAndSettle();
      await _save(t);
      expect(ws.state.laptopOutput, isNull);
    });

    testWidgets("0.42.1: the show's sound on a laptop output for rehearsals, marked NOT Inclusia; back to the card", (t) async {
      final host = FakeSettingsHost();
      final ed = FakeEditor(_show);
      await pumpScreen(t, level: UserLevel.technician, _idle(), editor: ed, workspace: testWorkspace(level: UserLevel.technician), settings: host);
      await _open(t);
      await _group(t, SettingsGroup.audio);
      await t.tap(find.byKey(const Key('settings-output')));
      await t.pumpAndSettle();
      expect(find.text('Laptop: headphones, else speakers - rehearsals, NOT Inclusia'), findsWidgets);
      await t.tap(find.text('Laptop: Headphones (Realtek(R) Audio) - rehearsals, NOT Inclusia').last);
      await t.pumpAndSettle();
      await _save(t);
      expect((ed.applied.single as EditSettings).changes, {
        'audio': {'output': 'laptop', 'laptop_output': 'Headphones (Realtek(R) Audio)'}
      });
    });

    testWidgets('no laptop output besides the hub\'s card: said; while a film is loaded the card is locked', (t) async {
      final host = FakeSettingsHost()..outputs = [];
      await pumpScreen(t, level: UserLevel.technician, _playing(), editor: FakeEditor(_show), settings: host);
      await _open(t);
      await _group(t, SettingsGroup.audio);
      expect(find.byKey(const Key('settings-laptop-none')), findsOneWidget);
      expect(t.widget<ToggleRow<int>>(find.byKey(const Key('settings-channels'))).onSelectionChanged, isNull);
    });

    testWidgets("0.43.0: Automatic first in the Sound list; with it the Hall output list (Windows' default, each output); saved", (t) async {
      final host = FakeSettingsHost();
      final ed = FakeEditor(_show);
      await pumpScreen(t, level: UserLevel.technician, _idle(), editor: ed, workspace: testWorkspace(level: UserLevel.technician), settings: host);
      await _open(t);
      await _group(t, SettingsGroup.audio);
      expect(find.byKey(const Key('settings-hall-output')), findsNothing, reason: "Inclusia's card only: no hall output");
      await t.tap(find.byKey(const Key('settings-output')));
      await t.pumpAndSettle();
      await t.tap(find.text("Automatic: Inclusia's card when connected, else the hall output").last);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('settings-hall-output')), findsOneWidget);
      expect(find.byKey(const Key('settings-hall-hint')), findsOneWidget);
      await t.tap(find.byKey(const Key('settings-hall-output')));
      await t.pumpAndSettle();
      expect(find.text("Windows' default output"), findsWidgets);
      await t.tap(find.text('Speakers (Realtek(R) Audio)').last);
      await t.pumpAndSettle();
      await _save(t);
      expect((ed.applied.single as EditSettings).changes, {
        'audio': {'output': 'auto', 'hall_output': 'Speakers (Realtek(R) Audio)'}
      });
    });

    testWidgets('0.43.0: the hall output only, and a chosen hall output that is not connected now', (t) async {
      final host = FakeSettingsHost();
      final hall = _show.copyWith(audio: const AudioConfig(output: AudioOutput.hall, extra: {'hall_output': 'AVR (HDMI)'}));
      await pumpScreen(t, level: UserLevel.technician, withShow(idleState(), hall), editor: FakeEditor(hall), workspace: testWorkspace(level: UserLevel.technician), settings: host);
      await _open(t);
      await _group(t, SettingsGroup.audio);
      expect(find.text('The hall output only (no Inclusia: no phones, no Auracast)'), findsOneWidget);
      expect(find.text('AVR (HDMI) (not connected now)'), findsOneWidget);
    });

    test('the preferred laptop output wins when it is there, never when it is the hub\'s card', () {
      const hp = AudioEndpoint(id: 'a', name: 'Headphones', active: true);
      const sp = AudioEndpoint(id: 'b', name: 'Speakers', active: true);
      const hub = AudioEndpoint(id: 'c', name: 'Auracast Hub', active: true);
      expect(sourceSoundDevice([sp, hp], preferred: 'Speakers')?.name, 'Speakers');
      expect(sourceSoundDevice([sp, hp], preferred: 'Gone')?.name, 'Headphones', reason: 'as before');
      expect(sourceSoundDevice([sp, hub], preferred: 'Auracast Hub')?.name, 'Speakers');
      expect(laptopOutputChoices([sp, hp, hub]).map((e) => e.name), ['Speakers', 'Headphones']);
      // P11k: the card's new name (p4-usb/card-name) is never a laptop output either.
      const inclusia = AudioEndpoint(id: 'd', name: 'Speakers (Inclusia Hub 8ch)', active: true);
      expect(sourceSoundDevice([sp, inclusia], preferred: 'Speakers (Inclusia Hub 8ch)')?.name, 'Speakers');
      expect(laptopOutputChoices([inclusia, hp]).map((e) => e.name), ['Headphones']);
    });
  });

  group('Kit', () {
    testWidgets('the address and T (show file); the PIN forgotten at once; the lights later', (t) async {
      final host = FakeSettingsHost();
      final ed = FakeEditor(_show);
      await pumpScreen(t, level: UserLevel.technician, _idle(), editor: ed, settings: host);
      await _open(t);
      await _group(t, SettingsGroup.kit);
      expect(find.textContaining('ADR-0018'), findsOneWidget);
      expect(find.textContaining('Given this run'), findsOneWidget);
      await _tap(t, 'settings-forget-pin');
      expect(host.pin, isFalse, reason: 'at once, not at Save');
      expect(find.textContaining('Forgotten: the next change'), findsOneWidget);
      expect(t.widget<OutlinedButton>(find.byKey(const Key('settings-forget-pin'))).onPressed, isNull);
      await _type(t, 'settings-kit.url', 'http://10.0.0.5:8810');
      await _type(t, 'settings-sync.presentation_ms', '650');
      // 0.24.0 (P11o): the names between films, on unless the file says no
      final names = find.descendant(of: find.byKey(const Key('settings-auto_broadcast_names')), matching: find.byType(SwitchListTile));
      expect(t.widget<SwitchListTile>(names).value, isTrue);
      await t.tap(names);
      await t.pumpAndSettle();
      // 0.27.0 (P11s, ADR-0022): the Broadcast Names' venue and the festival's language
      expect(find.text('BROADCAST NAMES'), findsOneWidget);
      await _type(t, 'settings-names.venue', 'Σινεμά Αιγαίου');
      await t.tap(find.byKey(const Key('settings-names.festival_language-null')));
      await t.pumpAndSettle();
      await t.tap(find.text('English').last);
      await t.pumpAndSettle();
      await _save(t);
      expect((ed.applied.single as EditSettings).changes, {
        'kit': {'url': 'http://10.0.0.5:8810'},
        'sync': {'presentation_ms': 650},
        'auto_broadcast_names': false,
        'names': {'venue': 'Σινεμά Αιγαίου', 'festival_language': 'eng'},
      });
    });

    // 0.57.1 (I, our 11-22 request): the idle channels' idents, on unless the file says off; off is written as
    // "off", on again as "ident"
    testWidgets('the idle channels play their ident: on by default, off saved as "off", the hint said', (t) async {
      final ed = FakeEditor(_show);
      await pumpScreen(t, level: UserLevel.technician, _idle(), editor: ed, settings: FakeSettingsHost());
      await _open(t);
      await _group(t, SettingsGroup.kit);
      expect(find.text('Idle channels play their ident'), findsOneWidget);
      expect(find.textContaining('Every channel the film does not use'), findsOneWidget);
      expect(find.textContaining('as EL - DUB'), findsOneWidget, reason: '0.57.4 (R): never another day\'s names');
      final sw = find.descendant(of: find.byKey(const Key('settings-idle_channels')), matching: find.byType(SwitchListTile));
      expect(t.widget<SwitchListTile>(sw).value, isTrue, reason: 'absent = on');
      await t.ensureVisible(sw);
      await t.tap(sw);
      await t.pumpAndSettle();
      expect(t.widget<SwitchListTile>(sw).value, isFalse);
      await _save(t);
      expect((ed.applied.single as EditSettings).changes, {'idle_channels': 'off'});
    });

    // 0.57.4 (T): test sound on the holding picture, on unless the file says false
    testWidgets('the test sound on the holding picture: on by default, off saved as false', (t) async {
      final ed = FakeEditor(_show);
      await pumpScreen(t, level: UserLevel.technician, _idle(), editor: ed, settings: FakeSettingsHost());
      await _open(t);
      await _group(t, SettingsGroup.kit);
      expect(find.text('Test sound on the holding picture'), findsOneWidget);
      final sw = find.descendant(of: find.byKey(const Key('settings-holding_idents')), matching: find.byType(SwitchListTile));
      expect(t.widget<SwitchListTile>(sw).value, isTrue, reason: 'absent = on');
      await t.ensureVisible(sw);
      await t.tap(sw);
      await t.pumpAndSettle();
      await _save(t);
      expect((ed.applied.single as EditSettings).changes, {'holding_idents': false});
    });

    // 0.57.2 (N): the names may restart every broadcast between films (nothing loaded, the USB silent); on unless the
    // file says false
    testWidgets('the names may restart every broadcast between films: on by default, off saved as false', (t) async {
      final ed = FakeEditor(_show);
      await pumpScreen(t, level: UserLevel.technician, _idle(), editor: ed, settings: FakeSettingsHost());
      await _open(t);
      await _group(t, SettingsGroup.kit);
      expect(find.text('Names may restart every broadcast between films'), findsOneWidget);
      expect(find.textContaining('no sound on Inclusia\'s USB'), findsOneWidget);
      final sw = find.descendant(of: find.byKey(const Key('settings-names_restart_when_quiet')), matching: find.byType(SwitchListTile));
      expect(t.widget<SwitchListTile>(sw).value, isTrue, reason: 'absent = on');
      await t.ensureVisible(sw);
      await t.tap(sw);
      await t.pumpAndSettle();
      expect(t.widget<SwitchListTile>(sw).value, isFalse);
      await _save(t);
      expect((ed.applied.single as EditSettings).changes, {'names_restart_when_quiet': false});
    });

    // 0.54.0 (P24, ADR-0036 point 6): the hall's own stereo pair on the 16-channel card: the shared pair by default, the
    // copy as the fallback, said as the ADR says it
    testWidgets("the hall's line out on the 16-channel card: shared by default, the copy as the fallback", (t) async {
      final ed = FakeEditor(_show);
      await pumpScreen(t, level: UserLevel.technician, _idle(), editor: ed, settings: FakeSettingsHost());
      await _open(t);
      await _group(t, SettingsGroup.kit);
      final pair = find.byKey(const Key('settings-hall_line_out.pair-null'));
      await t.ensureVisible(pair);
      await t.pumpAndSettle();
      expect(find.text('Default: Its own stereo pair, USB 1+2, shared with Auracast 1 (15 versions)'), findsOneWidget);
      expect(find.textContaining('The bench tests the shared pair before a show uses it; until then the copy is the fallback.'), findsOneWidget);
      await t.tap(pair);
      await t.pumpAndSettle();
      await t.tap(find.text('Fallback: its own stereo pair, USB 1+2, and a mono copy for Auracast 1 on USB 3 (14 versions)').last);
      await t.pumpAndSettle();
      await _save(t);
      expect((ed.applied.single as EditSettings).changes, {
        'hall_line_out': {'pair': 'copy'},
      });
    });
  });

  group('Playback', () {
    testWidgets('new films\' end, the split\'s fades and overlap, a new intermission (laptop); used where items are made', (t) async {
      final store = MemoryWorkspaceStore();
      final ws = testWorkspace(level: UserLevel.technician, store: store);
      final ed = FakeEditor(_show)..picks = [r'D:\shows\films\New Film.mkv'];
      await pumpScreen(t, level: UserLevel.technician, _idle(), editor: ed, workspace: ws);
      await _open(t);
      await _group(t, SettingsGroup.playback);
      await t.tap(find.byKey(const Key('settings-new.end_action')));
      await t.pumpAndSettle();
      await t.tap(find.text('the next item starts').last);
      await t.pumpAndSettle();
      await _type(t, 'settings-new.fade_out_s', '3');
      await _type(t, 'settings-new.overlap_s', '7.5');
      await _type(t, 'settings-new.fade_in_s', '1');
      await _type(t, 'settings-new.intermission_min', '20');
      await _tap(t, 'settings-new.intermission_end');
      await t.tap(find.text('Starts by itself'));
      await t.pumpAndSettle();
      await _save(t);
      expect(ed.applied, isEmpty, reason: 'nothing of the show file');
      expect(
          ws.state.newItems,
          const NewItemDefaults(
              endAction: EndAction.next, fadeOutS: 3, overlapS: 7.5, fadeInS: 1, intermissionLengthS: 1200, intermissionEnd: IntermissionEnd.auto));
      await ws.flush();
      expect(NewItemDefaults.fromJson((jsonDecode(store.text!) as Map)['new_items']), ws.state.newItems);
      // Used: a film added (Insert) ends with `next`; an intermission added has 20 min and starts by itself.
      await _key(t, LogicalKeyboardKey.insert);
      final add = ed.applied.whereType<AddFilms>().single;
      expect(add.endAction, EndAction.next);
      expect(ed.show.items.firstWhere((i) => i.title == 'New Film').endAction, EndAction.next);
      await _key(t, LogicalKeyboardKey.keyI, control: true, shift: true);
      final inter = ed.show.items.firstWhere((i) => i.isIntermission).intermission!;
      expect([inter.lengthS, inter.end], [1200, IntermissionEnd.auto]);
    });

    testWidgets('a wrong number named, Save waits; Reset gives the defaults back', (t) async {
      final ws = testWorkspace(level: UserLevel.technician);
      ws.setSettings((s) => s.copyWith(newItems: const NewItemDefaults(fadeOutS: 4)));
      await pumpScreen(t, level: UserLevel.technician, _idle(), editor: FakeEditor(_show), workspace: ws);
      await _open(t);
      await _group(t, SettingsGroup.playback);
      await _type(t, 'settings-new.overlap_s', '61');
      expect(find.text('a number of seconds, 0..60'), findsOneWidget);
      await _type(t, 'settings-new.intermission_min', 'x');
      expect(find.text('a number of minutes, 1..120'), findsOneWidget);
      // 0.50.0 (P16): Save always pressable: nothing saved, the group named
      await t.tap(find.byKey(const Key('settings-save')));
      await t.pumpAndSettle();
      expect(find.text('Save waits: Playing films: fix the marked fields'), findsOneWidget);
      await t.tap(find.byKey(const Key('settings-reset')));
      await t.pumpAndSettle();
      expect(find.text('a number of seconds, 0..60'), findsNothing);
      await _save(t);
      expect(ws.state.newItems, const NewItemDefaults());
    });

    testWidgets('Auto-play all from the group: the open show changed at once (not at Save)', (t) async {
      final ed = FakeEditor(_show);
      await pumpScreen(t, level: UserLevel.technician, _idle(), editor: ed);
      await _open(t);
      await _group(t, SettingsGroup.playback);
      await _tap(t, 'settings-auto-play');
      expect(ed.applied.single, isA<EditItems>());
      expect(ed.show.items[1].endAction, EndAction.next);
      await t.tap(find.byKey(const Key('settings-cancel')));
      await t.pumpAndSettle();
      expect(ed.applied, hasLength(1), reason: 'Cancel does not undo it (Ctrl+Z does)');
    });
  });

  group('Show day', () {
    final balanced = CheckResult.of(
      id: 'power_plan',
      section: CheckSection.laptop,
      title: const Msg('check.power_plan.title', 'Power plan: High performance'),
      status: CheckStatus.warn,
      detail: const Msg('check.power_plan.other', 'Balanced is active: ...', {'plan': 'Balanced', 'guid': PowerPlanIds.balanced}),
      fixAction: powerPlanAction(PowerPlanIds.highPerformance),
    );

    testWidgets('the time zone, the timed starts (show file), the checks and the power plan, OSC in (laptop)', (t) async {
      final fixed = <String?>[];
      var runs = 0;
      final checks = ChecksController(
        results: [balanced],
        runner: (_) async {
          runs++;
          return [balanced];
        },
        fixer: (r) async {
          fixed.add(r.fixAction);
          return null;
        },
      );
      final ws = testWorkspace(level: UserLevel.technician);
      final ed = FakeEditor(_show);
      await pumpScreen(t, level: UserLevel.technician, _idle(), editor: ed, workspace: ws, checks: checks, remote: RemoteController(), size: const Size(1920, 1080));
      await _open(t);
      await _group(t, SettingsGroup.showDay);
      expect(find.textContaining("Europe/Athens: the festival's time"), findsOneWidget);
      expect(t.widget<Text>(find.byKey(const Key('settings-checks-summary'))).data, 'Checks: 1 to look at');
      await _tap(t, 'settings-fix-power_plan');
      expect(fixed, [powerPlanAction(PowerPlanIds.highPerformance)]);
      expect(runs, 1, reason: 'a fix runs the checks again');
      await _tap(t, 'settings-run-checks');
      expect(runs, 2);
      await _type(t, 'settings-schedule.date', '2026-10-05');
      await _type(t, 'settings-schedule.arm_min', '20');
      await _tap(t, 'remote-lan');
      await _type(t, 'remote-allow', '192.168.1.0/24');
      await _type(t, 'remote-port', '7710');
      await _save(t);
      expect((ed.applied.single as EditSettings).changes, {'schedule': {'date': '2026-10-05', 'arm_min': 20}});
      expect([ws.state.remoteMode, ws.state.remotePort, ws.state.remoteAllow], [RemoteMode.lan, 7710, ['192.168.1.0/24']]);
    });
  });

  group('Folders and files', () {
    testWidgets('the state folder, the logs, the show file and the station list: shown, opened, edited', (t) async {
      final host = FakeSettingsHost();
      await pumpScreen(t, level: UserLevel.technician, _idle(), editor: FakeEditor(_show), settings: host);
      await _open(t);
      await _group(t, SettingsGroup.files);
      expect(find.text(host.stateDir), findsOneWidget);
      expect(find.text(host.logsDir), findsOneWidget);
      expect(find.text(r'D:\shows\day1.show.json'), findsOneWidget);
      await _tap(t, 'settings-open-state');
      await _tap(t, 'settings-open-logs');
      await _tap(t, 'settings-open-show');
      await _tap(t, 'settings-edit-music');
      await _tap(t, 'settings-open-music');
      expect(host.opened, [host.stateDir, host.logsDir, r'D:\shows', r'C:\Users\op\AppData\Local\EcoFrames\ShowPlayer\music']);
      expect(host.edited, [host.musicListPath]);
      expect(t.widget<OutlinedButton>(find.byKey(const Key('settings-reset'))).onPressed, isNull, reason: 'read only');
    });

    testWidgets('without the app\'s side (tests, --smoke): said, no buttons', (t) async {
      await pumpScreen(t, level: UserLevel.technician, _idle(), editor: FakeEditor(_show));
      await _open(t);
      await _group(t, SettingsGroup.files);
      expect(find.text('Not available here.'), findsWidgets);
      expect(t.widget<OutlinedButton>(find.byKey(const Key('settings-open-state'))).onPressed, isNull);
    });
  });

  group('Keyboard', () {
    testWidgets('the F1 sheet\'s keys, read only, with a search', (t) async {
      await pumpScreen(t, level: UserLevel.technician, _idle(), editor: FakeEditor(_show));
      await _open(t);
      await _group(t, SettingsGroup.keyboard);
      expect(find.text('Ctrl+E'), findsOneWidget);
      expect(find.text('Ctrl+,'), findsOneWidget);
      await _type(t, 'settings-key-search', 'blackout');
      expect(find.text('B'), findsOneWidget);
      expect(find.text('Shift+B'), findsOneWidget);
      expect(find.text('Ctrl+E'), findsNothing);
      expect(find.textContaining(RegExp(r'^\d+ of \d+ keys$')), findsOneWidget);
      await _type(t, 'settings-key-search', 'ctrl+e');
      expect(find.text('Ctrl+E'), findsOneWidget);
      await _type(t, 'settings-key-search', 'nothing like it');
      expect(find.text('No key matches.'), findsOneWidget);
      expect(t.widget<OutlinedButton>(find.byKey(const Key('settings-reset'))).onPressed, isNull);
    });

    testWidgets('in Greek, a search without accents finds Greek words', (t) async {
      await pumpScreen(t, level: UserLevel.technician, _idle(), editor: FakeEditor(_show), language: LanguageChoice.el);
      await _open(t);
      await _group(t, SettingsGroup.keyboard);
      await _type(t, 'settings-key-search', 'ρυθμισεις');
      expect(find.text('Ctrl+,'), findsOneWidget);
    });
  });

  group('older files', () {
    test('a workspace file of 0.19.0 (no new keys): the defaults; broken values: the defaults; written and read again', () {
      final old = WorkspaceState.fromJson({
        'format': 'show-player-workspace',
        'version': 7,
        'skin': 'studio',
        'language': 'el',
        'show_mode': true,
        'layout': 'show',
      });
      expect([old.skinId, old.language, old.showMode], ['studio', LanguageChoice.el, isTrue], reason: 'kept as before');
      expect([old.monitorAtStart, old.laptopOutput, old.newItems], [isFalse, isNull, const NewItemDefaults()]);
      final broken = WorkspaceState.fromJson({
        'format': 'show-player-workspace',
        'version': 7,
        'monitor_at_start': 'yes',
        'laptop_output': '',
        'new_items': {'end_action': 'stop', 'fade_out_s': 50, 'overlap_s': -1, 'intermission_length_s': 10, 'intermission_end': 'x'},
      });
      expect([broken.monitorAtStart, broken.laptopOutput, broken.newItems], [isFalse, isNull, const NewItemDefaults()]);
      final mine = old.copyWith(
          monitorAtStart: true,
          laptopOutput: 'Speakers',
          newItems: const NewItemDefaults(endAction: EndAction.black, intermissionLengthS: 600, intermissionEnd: IntermissionEnd.auto));
      final again = WorkspaceState.fromJson(jsonDecode(jsonEncode(mine.toJson())));
      expect([again.monitorAtStart, again.laptopOutput, again.newItems], [isTrue, 'Speakers', mine.newItems]);
      expect(mine.toJson()['version'], 8, reason: 'the layouts did not change in 0.20.0 (7); 0.21.0 added the Announcements panel (8)');
    });

    testWidgets('an older show file (version 1, no PJLink, no slide) opens in the window with its own values', (t) async {
      final v1 = ShowFile.parse(jsonEncode({
        'format': 'ecoframes-show',
        'version': 1,
        'title': 'Day 1 (0.3.0)',
        'projector': {'screen': 1, 'fullscreen': true},
        'audio': {'output': 'hub', 'channels': 4},
        'kit': {'url': 'http://127.0.0.1:8810'},
        'sync': {'presentation_ms': 500, 'projector_lag_ms': 60},
        'schedule': {'arm_min': 15},
        'items': [
          {'id': 'a', 'title': 'A', 'film': 'a.mkv', 'end_action': 'holding'},
        ],
      }), baseDir: r'D:\shows');
      final ed = FakeEditor(v1);
      await pumpScreen(t, level: UserLevel.technician, withShow(idleState(), v1), editor: ed);
      await _open(t);
      expect(t.widget<TextField>(find.byKey(const Key('settings-title'))).controller!.text, 'Day 1 (0.3.0)');
      await _group(t, SettingsGroup.kit);
      expect(t.widget<TextField>(find.byKey(const Key('settings-sync.presentation_ms'))).controller!.text, '500');
      await _save(t);
      expect(ed.applied, isEmpty, reason: 'nothing changed: nothing written, the file stays version 1');
    });

    test('AddFilms keeps holding by default (older callers), the end action given otherwise', () {
      final root = jsonDecode(ShowFile.encode(_show)) as Map<String, Object?>;
      final a = const AddFilms([r'D:\shows\x.mkv']).applyTo(root, baseDir: r'D:\shows');
      expect(((a['items']! as List).last as Map)['end_action'], 'holding');
      final b = const AddFilms([r'D:\shows\x.mkv'], endAction: EndAction.cueNext).applyTo(root, baseDir: r'D:\shows');
      expect(((b['items']! as List).last as Map)['end_action'], 'cue_next');
    });
  });

  group('goldens', () {
    Future<void> shot(WidgetTester t, String name) async {
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
    }

    final desktop = TargetPlatformVariant.only(TargetPlatform.windows);
    const full = Size(1920, 1080), laptop = Size(1440, 900);

    for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
      testWidgets('$prefix General at 1920 x 1080', (t) async {
        await pumpScreen(t, level: UserLevel.technician, _idle(), editor: FakeEditor(_show), language: lang, size: full, settings: FakeSettingsHost());
        await _open(t);
        await shot(t, '${prefix}settings_1920');
      }, tags: ['golden'], variant: desktop);

      testWidgets('$prefix Projector at 1440 x 900 during a film (the lock)', (t) async {
        await pumpScreen(t, level: UserLevel.technician, _playing(), editor: FakeEditor(_show), language: lang, size: laptop, settings: FakeSettingsHost());
        await _open(t);
        await _group(t, SettingsGroup.projector);
        await shot(t, '${prefix}settings_projector_1440');
      }, tags: ['golden'], variant: desktop);
    }

    // 0.24.0 (P11o): Inclusia's group with "Broadcast names follow each film", in both languages
    for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
      testWidgets('$prefix Inclusia at 1440 x 900 (the names between films)', (t) async {
        await pumpScreen(t, level: UserLevel.technician, _idle(), editor: FakeEditor(_show), language: lang, size: laptop, settings: FakeSettingsHost());
        await _open(t);
        await _group(t, SettingsGroup.kit);
        await shot(t, '${prefix}settings_kit_1440');
      }, tags: ['golden'], variant: desktop);
    }

    testWidgets('Audio at 1440 x 900 (the laptop outputs)', (t) async {
      await pumpScreen(t, level: UserLevel.technician, _idle(), editor: FakeEditor(_show), size: laptop, settings: FakeSettingsHost());
      await _open(t);
      await _group(t, SettingsGroup.audio);
      await shot(t, 'settings_audio_1440');
    }, tags: ['golden'], variant: desktop);

    // 0.43.0 (P12l): Automatic without Inclusia: the Hall output list and where the sound goes now, in both languages
    for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
      testWidgets('$prefix Audio at 1440 x 900, automatic without Inclusia (the hall output)', (t) async {
        final auto = _show.copyWith(audio: const AudioConfig(output: AudioOutput.auto));
        final chosen = auto.copyWith(
            audio: chooseSoundOutput(auto.audio, const [
          AudioEndpoint(id: 'wasapi/{jack}', name: 'Speakers (Realtek(R) Audio)', active: true, isDefault: true, mixChannels: 2),
        ]));
        await pumpScreen(t, level: UserLevel.technician, withShow(idleState(), chosen),
            editor: FakeEditor(auto), language: lang, size: laptop, settings: FakeSettingsHost());
        await _open(t);
        await _group(t, SettingsGroup.audio);
        await shot(t, '${prefix}settings_audio_hall_1440');
      }, tags: ['golden'], variant: desktop);
    }

    testWidgets('Playback at 1920 x 1080 with a problem', (t) async {
      await pumpScreen(t, level: UserLevel.technician, _idle(), editor: FakeEditor(_show), size: full, settings: FakeSettingsHost());
      await _open(t);
      await _group(t, SettingsGroup.playback);
      await _type(t, 'settings-new.overlap_s', '61');
      await shot(t, 'settings_playback_1920');
    }, tags: ['golden'], variant: desktop);

    testWidgets('Keyboard at 1440 x 900 in Greek with a search', (t) async {
      await pumpScreen(t, level: UserLevel.technician, _idle(), editor: FakeEditor(_show), size: laptop, language: LanguageChoice.el);
      await _open(t);
      await _group(t, SettingsGroup.keyboard);
      await _type(t, 'settings-key-search', 'πανελ');
      await shot(t, 'el_settings_keyboard_1440');
    }, tags: ['golden'], variant: desktop);
  });
}

/// An editor whose show file cannot be read for its settings.
class _BrokenEditor extends FakeEditor {
  _BrokenEditor(super.show);

  @override
  Future<SettingsDraft> settingsDraft() async => throw ShowFileException(['items: broken']);
}
