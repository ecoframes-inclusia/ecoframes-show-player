// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, items 26, 26a, 26b, 27): the projector found by itself in the Projector panel (the calm line with
/// Undo, the list with Identify, not found with the fix for this model), Test each function (Technician), Settings >
/// Projector (the screen by its name: choosing records number and name; the found line; the profiles with Import).
/// Goldens EN/EL: `flutter test --update-goldens test/p15_projector_find_test.dart`.
library;

import 'dart:io';

import 'package:ecoframes_show_player/src/features/projector/projector_controller.dart';
import 'package:ecoframes_show_player/src/features/settings/settings_model.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

class _Finding extends ChangeNotifier implements ProjectorFinding {
  @override
  ProjectorLocatorState state = const ProjectorLocatorState(auto: true);
  @override
  bool active = true;
  @override
  ProjectorProfile? profile;
  @override
  List<ProjectorProfile> profiles = const [];
  @override
  List<ProfileProblem> problems = const [];
  @override
  List<Msg> fixes = const [];
  @override
  ProjectorTestRun test = ProjectorTestRun.none;
  @override
  Msg? screenNote;
  List<DisplayInfo> ds = const [];
  ProfileFileResult? importResult;

  final used = <FoundProjector>[];
  final identified = <FoundProjector>[];
  var finds = 0, undos = 0, dismissed = 0, told = 0, tests = 0;

  void set(ProjectorLocatorState s) {
    state = s;
    notifyListeners();
  }

  @override
  Future<void> findNow() async => finds++;
  @override
  void use(FoundProjector p) => used.add(p);
  @override
  void undo() => undos++;
  @override
  void dismissTold() => told++;
  @override
  void dismiss() => dismissed++;
  @override
  Future<void> identify(FoundProjector p) async => identified.add(p);
  @override
  Future<ProfileFileResult?> importPack() async => importResult;
  @override
  Future<void> runTest({bool includePower = false, bool includeLens = false}) async => tests++;
  @override
  Future<List<DisplayInfo>> displays() async => ds;
  @override
  void dismissScreenNote() => screenNote = null;
}

const _epson = FoundProjector(host: '192.168.1.7', maker: 'EPSON', model: 'EPSON L530U', name: 'Hall 1', serial: 'X9PX290156L', inputName: 'HDMI1', via: ProjectorVia.search);
const _epson2 = FoundProjector(host: '192.168.1.9', maker: 'EPSON', model: 'EPSON L530U', name: 'Hall 2', serial: 'X9PX290999A', via: ProjectorVia.search);

ProjectorProfile _profile() => parseProfileFile('epson-eb-l530u.json', File('projectors/epson-eb-l530u.json').readAsStringSync()).profiles.single;

/// The Setup layout with the Projector panel maximised.
Future<Harness> _setup(WidgetTester t, _Finding f, {ProjectorView? view, LanguageChoice language = LanguageChoice.en, UserLevel level = UserLevel.technician}) async {
  final p = ProjectorController(view ?? projectorOn(), null, commands: FakeProjector(), finding: f);
  final h = await pumpScreen(t, level: level, idleState(), layout: NamedLayout.setup, projector: p, language: language, size: const Size(1920, 1080));
  h.workspace.apply(const ToggleMaximised(PanelId.projector));
  await t.pump();
  return h;
}

/// The members a class declares (two spaces in), by name.
Set<String> _members(String source, String className) {
  final start = source.indexOf('class $className ');
  final body = source.substring(start);
  final end = body.indexOf('\n}\n');
  final re = RegExp(r'^  (?! |static|final|const|//|@)[A-Za-z_<>?,() ]+?\s(?:get\s+)?([a-zA-Z]\w*)\s*(?:\(|=>|\{)', multiLine: true);
  return {for (final m in re.allMatches(body.substring(0, end))) m[1]!};
}

void main() {
  test('every word of ProjectorFindText has its Greek', () {
    final en = _members(File('lib/src/l10n/projector_find_strings.dart').readAsStringSync(), 'ProjectorFindText');
    final el = _members(File('lib/src/l10n/projector_find_strings_el.dart').readAsStringSync(), 'ProjectorFindTextEl');
    expect(en.length, greaterThan(40));
    expect(en.difference(el), isEmpty);
  });

  testWidgets('found by itself: the calm line with Undo', (t) async {
    final f = _Finding()
      ..state = const ProjectorLocatorState(
          auto: true,
          current: _epson,
          told: Msg('projector.found_using', 'Projector found: EPSON L530U at 192.168.1.7 (HDMI1), using it', {'label': 'EPSON L530U', 'address': '192.168.1.7', 'input': 'HDMI1'}));
    await _setup(t, f);
    expect(find.text('Projector found: EPSON L530U at 192.168.1.7 (HDMI1), using it'), findsOneWidget);
    await t.tap(find.byKey(const Key('projector-undo')));
    expect(f.undos, 1);
    await t.tap(find.byKey(const Key('projector-told-ok')));
    expect(f.told, 1);
  });

  testWidgets('searching, then not found with the fix for this model and Find now', (t) async {
    final f = _Finding()..state = const ProjectorLocatorState(auto: true, searching: true);
    await _setup(t, f, view: ProjectorView.notConfigured);
    expect(find.byKey(const Key('projector-searching')), findsOneWidget);
    f
      ..fixes = const [Msg('projector.fix_setting', 'Epson: Management > Operation > Standby Mode = Communication On', {'maker': 'Epson', 'menu': 'Management > Operation > Standby Mode', 'value': 'Communication On'})]
      ..set(const ProjectorLocatorState(auto: true, notFound: true));
    await t.pump();
    expect(find.byKey(const Key('projector-not-found')), findsOneWidget);
    expect(find.textContaining('Standby Mode = Communication On'), findsOneWidget);
    await t.tap(find.byKey(const Key('projector-find-now')));
    expect(f.finds, 1);
  });

  testWidgets('the display renumbered: the calm line', (t) async {
    final f = _Finding()..screenNote = const Msg('projector.screen_moved', 'The projector is now display 2', {'n': 2});
    await _setup(t, f);
    expect(find.text('The projector is now display 2'), findsOneWidget);
  });

  for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
    testWidgets('${prefix}two projectors: the list with Identify, never used by itself', (t) async {
      final f = _Finding()..state = const ProjectorLocatorState(auto: true, ask: [_epson, _epson2], byScreen: true);
      await _setup(t, f, language: lang);
      expect(find.byKey(const Key('projector-find-card')), findsOneWidget);
      await expectLater(find.byKey(const Key('projector-find-card')), matchesGoldenFile('goldens/p15_${prefix}projector_find_card.png'));
      expect(f.used, isEmpty);
      await t.tap(find.byKey(const Key('projector-identify-192.168.1.9')));
      expect(f.identified.single.serial, 'X9PX290999A');
      await t.tap(find.byKey(const Key('projector-use-192.168.1.7')));
      expect(f.used.single.serial, 'X9PX290156L');
      await t.tap(find.byKey(const Key('projector-not-now')));
      expect(f.dismissed, 1);
    });

    testWidgets('${prefix}not found: the fix for this model', (t) async {
      final f = _Finding()
        ..state = const ProjectorLocatorState(auto: true, notFound: true)
        ..fixes = const [
          Msg('projector.fix_setting', 'Epson: Network > Network Settings > Picture and projector Control > PJLink = On', {'maker': 'Epson', 'menu': 'Network > Network Settings > Picture and projector Control > PJLink', 'value': 'On'}),
          Msg('projector.fix_setting', 'Epson: Management > Operation > Standby Mode = Communication On', {'maker': 'Epson', 'menu': 'Management > Operation > Standby Mode', 'value': 'Communication On'}),
        ];
      await _setup(t, f, view: ProjectorView.notConfigured, language: lang);
      await expectLater(find.byKey(const Key('projector-not-found')), matchesGoldenFile('goldens/p15_${prefix}projector_not_found.png'));
    });

    testWidgets('${prefix}Test each function (Technician): the results and the report', (t) async {
      final f = _Finding()
        ..state = const ProjectorLocatorState(current: _epson)
        ..profile = _profile()
        ..test = ProjectorTestRun(profile: _profile(), host: '192.168.1.7', reportPath: r'C:\Users\op\AppData\Roaming\EcoFrames\logs\projector-test-epson-eb-l530u-20261028-190000.txt', results: const [
          FunctionResult(function: 'model', outcome: FunctionOutcome.ok, sent: '%1INF2 ?', answer: 'EPSON L530U', ms: 41),
          FunctionResult(function: 'power.state', outcome: FunctionOutcome.ok, sent: 'PWR?', answer: 'PWR=01', value: '01', word: 'on', ms: 63, confirmed: false),
          FunctionResult(function: 'temperature', outcome: FunctionOutcome.unsupported, problem: Msg('projector_test.unsupported', 'not on this model: no temperature query known', {'why': 'no temperature query known'})),
          FunctionResult(function: 'mute.av.on', outcome: FunctionOutcome.ok, sent: '%1AVMT 31', answer: 'OK', ms: 120),
          FunctionResult(function: 'power.off', outcome: FunctionOutcome.skipped, problem: Msg('projector_test.skip_power', 'turns the projector off (tick "power off and on" to include it)')),
        ]);
      await _setup(t, f, language: lang);
      await t.ensureVisible(find.byKey(const Key('projector-test')));
      await t.pump();
      await expectLater(find.byKey(const Key('projector-test')), matchesGoldenFile('goldens/p15_${prefix}projector_test.png'));
      await t.tap(find.byKey(const Key('projector-test-run')));
      expect(f.tests, 1);
    });
  }

  testWidgets('Test each function is the Technician\'s', (t) async {
    final f = _Finding()..profile = _profile();
    await _setup(t, f, level: UserLevel.operator);
    expect(find.byKey(const Key('projector-test')), findsNothing);
  });

  group('Settings > Picture and projector', () {
    Future<void> open(WidgetTester t, Show show, _Finding f, {LanguageChoice language = LanguageChoice.en}) async {
      final ed = FakeEditor(show);
      final p = ProjectorController(projectorOn(), null, finding: f);
      await pumpScreen(t, level: UserLevel.technician, withShow(idleState(), show), editor: ed, projector: p, language: language, size: const Size(1920, 1080));
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.comma);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      await t.tap(find.byKey(Key('settings-group-${SettingsGroup.projector.name}')));
      await t.pumpAndSettle();
    }

    const show = Show(title: 'Day 1', projector: ProjectorConfig(screen: 1, pjlink: PjlinkConfig(host: 'auto')));
    const epsonPj = ScreenIdentity(name: 'EPSON PJ', maker: 'SEC', product: '0A12');

    testWidgets('the screen by its name: choosing a display records its number and its name', (t) async {
      final f = _Finding()
        ..ds = const [
          DisplayInfo(index: 0, device: r'\\.\DISPLAY1', left: 0, top: 0, right: 1920, bottom: 1080, primary: true, identity: ScreenIdentity(maker: 'BOE', product: '0812')),
          DisplayInfo(index: 1, device: r'\\.\DISPLAY2', left: 1920, top: 0, right: 3840, bottom: 1080, primary: false, identity: ScreenIdentity(name: 'DELL U2419H', maker: 'DEL', product: 'A0C3')),
          DisplayInfo(index: 2, device: r'\\.\DISPLAY3', left: 3840, top: 0, right: 5760, bottom: 1080, primary: false, identity: epsonPj),
        ];
      final ed = FakeEditor(show);
      final p = ProjectorController(projectorOn(), null, finding: f);
      await pumpScreen(t, level: UserLevel.technician, withShow(idleState(), show), editor: ed, projector: p, size: const Size(1920, 1080));
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.comma);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      await t.tap(find.byKey(Key('settings-group-${SettingsGroup.projector.name}')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const Key('settings-projector-screen-choice')));
      await t.tap(find.byKey(const Key('settings-projector-screen-choice')));
      await t.pumpAndSettle();
      await t.tap(find.text('Display 2: EPSON PJ (SEC 0A12)').last);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('settings-projector-screen-id')), findsOneWidget);
      await t.tap(find.byKey(const Key('settings-save')));
      await t.pumpAndSettle();
      final c = (ed.applied.single as EditSettings).changes;
      expect((c['projector'] as Map)['screen'], 2);
      expect((c['projector'] as Map)['screen_id'], {'name': 'EPSON PJ', 'maker': 'SEC', 'product': '0A12'});
    });

    for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
      testWidgets('${prefix}the found line, Find now, the profiles with Import and a file left out', (t) async {
        final f = _Finding()
          ..state = const ProjectorLocatorState(auto: true, current: _epson)
          ..profile = _profile()
          ..profiles = [_profile()]
          ..problems = const [
            ProfileProblem('venue-pack.json', 12, Msg('projector_profile.engine_later', 'engine "jsonrpc" needs a newer Show Player (this one has pjlink, text, bytes)', {'engine': 'jsonrpc'})),
          ]
          ..importResult = ProfileFileResult([_profile()], const []);
        await open(t, show, f, language: lang);
        await t.ensureVisible(find.byKey(const Key('projector-found-line')));
        expect(find.byKey(const Key('projector-found-line')), findsOneWidget);
        await t.tap(find.byKey(const Key('settings-projector-find-now')));
        expect(f.finds, 1);
        await t.ensureVisible(find.byKey(const Key('settings-projector-import')));
        await t.tap(find.byKey(const Key('settings-projector-import')));
        await t.pumpAndSettle();
        expect(find.byKey(const Key('projector-import-result')), findsOneWidget);
        await expectLater(find.byKey(const Key('settings-projector-profiles')), matchesGoldenFile('goldens/p15_${prefix}projector_profiles.png'));
      });
    }
  });
}
