// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Phase P8 on the screen (the design notes of the player "Workspace and skins", "Remote control (OSC in)"):
/// imported skins checked with the built-in skins' rules (the safety colours by name), kept apart
/// and removable; the show file's layout and the operator's own choice; the OSC input's Settings,
/// its REMOTE chip and its log lines in both languages.
library;

import 'dart:convert';
import 'dart:io';

import 'package:ecoframes_show_player/src/features/remote/remote_controller.dart';
import 'package:ecoframes_show_player/src/l10n/strings.dart';
import 'package:ecoframes_show_player/src/l10n/strings_el.dart';
import 'package:ecoframes_show_player/src/theme/skin.dart';
import 'package:ecoframes_show_player/src/theme/skin_check.dart';
import 'package:ecoframes_show_player/src/theme/skin_import.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

/// The Studio skin's file as JSON, to change for the tests.
Map<String, Object?> _studio() => jsonDecode(File('assets/skins/studio.json').readAsStringSync()) as Map<String, Object?>;

String _skinText({String id = 'my_hall', String name = 'My hall', Map<String, String> colors = const {}}) {
  final j = _studio()
    ..['id'] = id
    ..['name'] = name
    ..['description'] = 'The hall\'s own colours';
  (j['colors']! as Map<String, Object?>).addAll(colors);
  return jsonEncode(j);
}

Future<void> ctrl(WidgetTester t, LogicalKeyboardKey k) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await t.sendKeyEvent(k);
  await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await t.pumpAndSettle();
}

void main() {
  group('the skin rules (lib/src/theme/skin_check.dart)', () {
    test('every built-in skin passes them, BLACKOUT a strong red in each', () {
      for (final k in testSkins.skins) {
        expect(checkSkin(k), isEmpty, reason: '${k.id}: ${checkSkin(k)}');
        expect(isStrongRed(k.c.blackout), isTrue, reason: k.id);
      }
    });

    test('the red of BLACKOUT: hue, saturation and lightness', () {
      expect(isStrongRed(const Color(0xFFB3261E)), isTrue);
      expect(isStrongRed(const Color(0xFFA30000)), isTrue);
      expect(isStrongRed(const Color(0xFF2A6FDB)), isFalse, reason: 'blue');
      expect(isStrongRed(const Color(0xFFE8A33D)), isFalse, reason: 'amber');
      expect(isStrongRed(const Color(0xFFFFB3B3)), isFalse, reason: 'pale pink');
      expect(isStrongRed(const Color(0xFF3A0000)), isFalse, reason: 'too dark to read as red');
      expect(isStrongRed(const Color(0xFF808080)), isFalse, reason: 'grey');
    });
  });

  group('importing a skin file (P8)', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('player-skins'));
    tearDown(() => dir.deleteSync(recursive: true));

    Set<String> ids() => testSkins.builtInIds;

    test('a skin that passes: copied into the folder as <id>.json, read again at start, removed again', () async {
      final src = File('${dir.path}${Platform.pathSeparator}from-usb-stick.json')..writeAsStringSync(_skinText());
      final u = UserSkins('${dir.path}${Platform.pathSeparator}skins');
      final (k, replaced) = await u.import(src.path, builtInIds: ids());
      expect([k.id, k.name, replaced], ['my_hall', 'My hall', false]);
      expect(File('${u.dir}${Platform.pathSeparator}my_hall.json').existsSync(), isTrue);
      final (_, again) = await u.import(src.path, builtInIds: ids());
      expect(again, isTrue, reason: 'the same id replaces the imported file');
      final problems = <String>[];
      expect((await u.load(builtInIds: ids(), problems: problems)).map((s) => s.id), ['my_hall']);
      expect(problems, isEmpty);
      await u.remove('my_hall');
      expect(await u.load(builtInIds: ids()), isEmpty);
    });

    test('refused with every reason: BLACKOUT not red and its words unreadable are safety colours', () {
      try {
        UserSkins.check(_skinText(colors: {'blackout': '#2A6FDB', 'onBlackout': '#5A8FEB', 'textSecondary': '#3A3A3A'}), builtInIds: ids());
        fail('accepted');
      } on SkinImportException catch (e) {
        final codes = e.problems.map((p) => p.code).toList();
        expect(codes, containsAll(['blackout_red', 'contrast']));
        expect(e.problems.firstWhere((p) => p.code == 'blackout_red').safety, isTrue);
        final words = e.problems.firstWhere((p) => p.args['what'] == 'onBlackout');
        expect(words.safety, isTrue);
        expect(words.en, startsWith('onBlackout on blackout: '));
        expect(e.problems.where((p) => p.args['what'] == 'textSecondary').every((p) => !p.safety), isTrue,
            reason: 'an ordinary text colour is a problem, not a safety one');
      }
    });

    test('never over a built-in skin; a bad id; a colour behind a text that lets the panel through', () {
      expect(() => UserSkins.check(_skinText(id: 'cinema'), builtInIds: ids()),
          throwsA(isA<SkinImportException>().having((e) => e.problems.map((p) => p.code), 'codes', contains('builtin'))));
      expect(() => UserSkins.check(_skinText(id: 'My Hall'), builtInIds: ids()),
          throwsA(isA<SkinImportException>().having((e) => e.problems.map((p) => p.code), 'codes', contains('id'))));
      expect(() => UserSkins.check(_skinText(colors: {'textPrimary': '#80FFFFFF'}), builtInIds: ids()),
          throwsA(isA<SkinImportException>().having((e) => e.problems.map((p) => p.code), 'codes', contains('opaque'))));
      expect(() => UserSkins.check('{"format": "show-player-skin"}', builtInIds: ids()),
          throwsA(isA<SkinImportException>().having((e) => e.problems.first.code, 'code', 'file')));
    });

    test('the workspace: imported and in use at once, kept apart from the built-in ones; removed: Cinema again', () async {
      final src = File('${dir.path}${Platform.pathSeparator}hall.json')..writeAsStringSync(_skinText());
      final store = MemoryWorkspaceStore();
      final ws = WorkspaceController(skins: testSkins, store: store, userSkins: UserSkins('${dir.path}${Platform.pathSeparator}skins'));
      await ws.importSkin(src.path);
      expect(ws.state.skinId, 'my_hall');
      expect(ws.skins.isUser('my_hall'), isTrue);
      expect(ws.skins.skins.map((s) => s.id), [...Skins.ids, 'my_hall']);
      await ws.flush();
      // At the next start the folder is read again.
      final again = await WorkspaceController.load(
          skins: testSkins, store: store, userSkins: UserSkins('${dir.path}${Platform.pathSeparator}skins'));
      expect(again.skin.id, 'my_hall');
      await again.removeSkin('my_hall');
      expect(again.state.skinId, Skins.defaultId);
      expect(again.skins.has('my_hall'), isFalse);
      await again.removeSkin('studio');
      expect(again.skins.has('studio'), isTrue, reason: 'a built-in skin cannot be removed');
    });

    test('the Greek words of every problem', () {
      const el = AppStringsEl();
      for (final p in [
        const SkinProblem('contrast', 'x', safety: true, args: {'what': 'onBlackout', 'on': 'blackout', 'ratio': 2.1, 'least': 4.5}),
        const SkinProblem('opaque', 'x', args: {'role': 'textPrimary'}),
        const SkinProblem('blackout_red', 'x', safety: true, args: {'color': '#2A6FDB'}),
        const SkinProblem('builtin', 'x', args: {'id': 'cinema'}),
        const SkinProblem('id', 'x', args: {'id': 'My Hall'}),
      ]) {
        final w = el.skinProblem(p);
        expect(RegExp('[α-ωά-ώ]').hasMatch(w), isTrue, reason: w);
        expect(w.startsWith('Χρώμα ασφαλείας: '), p.safety);
      }
      expect(el.skinProblem(const SkinProblem('contrast', 'x', args: {'what': 'a', 'on': 'b', 'ratio': 2.1, 'least': 4.5})),
          contains('2,1 : 1'));
    });
  });

  group('the Settings (Ctrl+,)', () {
    testWidgets('import: a file that fails is refused with its reasons; one that passes is chosen, in use at Save; it can be removed',
        (t) async {
      final dir = Directory.systemTemp.createTempSync('player-skins-ui');
      addTearDown(() => dir.deleteSync(recursive: true));
      final bad = File('${dir.path}${Platform.pathSeparator}bad.json')..writeAsStringSync(_skinText(colors: {'blackout': '#2A6FDB'}));
      final good = File('${dir.path}${Platform.pathSeparator}good.json')..writeAsStringSync(_skinText());
      final ws = WorkspaceController(skins: testSkins, userSkins: UserSkins('${dir.path}${Platform.pathSeparator}skins'));
      var pick = bad.path;
      ws.pickSkinFile = () async => pick;
      await pumpScreen(t, level: UserLevel.technician, idleState(), workspace: ws);
      await ctrl(t, LogicalKeyboardKey.comma);
      await t.ensureVisible(find.byKey(const Key('skin-import')));
      await t.pumpAndSettle();
      // The file is read for real: pumped until its answer is there (our gate, 2026-10-05).
      await t.runAsync(() => t.tap(find.byKey(const Key('skin-import'))));
      await pumpUntilFound(t, find.text('This skin file cannot be used'));
      await t.pumpAndSettle();
      expect(find.text('This skin file cannot be used'), findsOneWidget);
      expect(find.textContaining('Safety colour: blackout #2A6FDB must be a strong red'), findsOneWidget);
      expect(ws.state.skinId, Skins.defaultId);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      pick = good.path;
      await t.ensureVisible(find.byKey(const Key('skin-import')));
      await t.pumpAndSettle();
      await t.runAsync(() => t.tap(find.byKey(const Key('skin-import'))));
      await pumpUntilFound(t, find.text('Imported: My hall. Chosen: Save puts it in use.'));
      await t.pumpAndSettle();
      expect(find.text('Imported: My hall. Chosen: Save puts it in use.'), findsOneWidget);
      expect(ws.state.skinId, Skins.defaultId, reason: '0.20.0: the window uses it at Save');
      expect(find.textContaining('(imported)'), findsOneWidget);
      await t.tap(find.byKey(const Key('settings-save')));
      await t.pumpAndSettle();
      expect(ws.state.skinId, 'my_hall');
      await ctrl(t, LogicalKeyboardKey.comma);
      expect(find.textContaining('(imported)'), findsOneWidget);
      await t.ensureVisible(find.byKey(const Key('skin-remove-my_hall')));
      await t.pumpAndSettle();
      await t.runAsync(() => t.tap(find.byKey(const Key('skin-remove-my_hall'))));
      await pumpUntil(t, () => ws.state.skinId == Skins.defaultId, 'the imported skin removed');
      await t.pumpAndSettle();
      expect(ws.state.skinId, Skins.defaultId);
      expect(find.byKey(const Key('skin-my_hall')), findsNothing);
      expect(find.byKey(const Key('skin-remove-studio')), findsNothing, reason: 'built-in skins have no remove button');
    });

    testWidgets('OSC in: the mode, the port and the allowed addresses; a wrong address is named', (t) async {
      final store = MemoryWorkspaceStore();
      final ws = testWorkspace(level: UserLevel.technician, store: store);
      final remote = RemoteController();
      await pumpScreen(t, level: UserLevel.technician, idleState(), workspace: ws, remote: remote, size: const Size(1440, 1400));
      await ctrl(t, LogicalKeyboardKey.comma);
      // 0.20.0: in the Settings window's Show day group, kept at Save.
      await t.tap(find.byKey(const Key('settings-group-showDay')));
      await t.pumpAndSettle();
      expect(find.text('REMOTE CONTROL (OSC IN)'), findsOneWidget);
      expect(find.text('Off: no remote is heard.'), findsOneWidget);
      expect(find.text('As the show file says (now: off)'), findsOneWidget);
      await t.ensureVisible(find.byKey(const Key('remote-local')));
      await t.tap(find.byKey(const Key('remote-local')));
      await t.pumpAndSettle();
      expect(ws.state.remoteMode, RemoteMode.show, reason: 'kept at Save');
      await t.ensureVisible(find.byKey(const Key('remote-allow')));
      await t.enterText(find.byKey(const Key('remote-allow')), '192.168.1.20, 10.0.0.0/24 example.org');
      await t.enterText(find.byKey(const Key('remote-port')), '7710');
      await t.pumpAndSettle();
      expect(find.text('"example.org" is not an IPv4 address or network'), findsOneWidget);
      // 0.50.0 (P16, item 23a): Save is always pressable; with a wrong field nothing is saved and it says what to fix
      expect(t.widget<FilledButton>(find.byKey(const Key('settings-save'))).onPressed, isNotNull);
      await ctrl(t, LogicalKeyboardKey.keyS);
      expect(ws.state.remotePort, isNull, reason: 'nothing applied while one is wrong');
      await t.enterText(find.byKey(const Key('remote-allow')), '192.168.1.20, 10.0.0.0/24');
      await ctrl(t, LogicalKeyboardKey.keyS);
      expect(ws.state.remoteMode, RemoteMode.local);
      expect(ws.state.remotePort, 7710);
      expect(ws.state.remoteAllow, ['192.168.1.20', '10.0.0.0/24']);
      await ws.flush();
      final saved = WorkspaceState.fromJson(jsonDecode(store.text!));
      expect([saved.remoteMode, saved.remotePort, saved.remoteAllow], [RemoteMode.local, 7710, ['192.168.1.20', '10.0.0.0/24']]);
    });

    testWidgets('the REMOTE chip shows only while the input listens', (t) async {
      final remote = RemoteController(remote: OscRemote(host: _NoHost(), log: (_, _) {}));
      await pumpScreen(t, level: UserLevel.technician, idleState(), remote: remote);
      expect(find.byKey(const Key('remote-chip')), findsNothing);
      await t.runAsync(() async {
        await remote.remote!.configure(const OscInConfig(on: true, port: 0));
      });
      remote.changed();
      await t.pump();
      expect(find.byKey(const Key('remote-chip')), findsOneWidget);
      expect(find.text('REMOTE'), findsOneWidget);
      await t.runAsync(() => remote.remote!.dispose());
    });
  });

  group("the show file's layout (P8)", () {
    test('applies when the show opens; the operator\'s own choice during that show wins; another show\'s applies', () {
      final ws = testWorkspace(level: UserLevel.technician);
      ws.showOpened(r'D:\shows\day1.show.json', 'rehearsal');
      expect(ws.state.active, NamedLayout.rehearsal);
      ws.apply(const UseLayout(NamedLayout.setup));
      expect(ws.state.layoutChosenFor, r'D:\shows\day1.show.json');
      ws.showOpened(r'D:\shows\day1.show.json', 'rehearsal');
      expect(ws.state.active, NamedLayout.setup, reason: 'the operator changed it during this show');
      ws.showOpened(r'D:\shows\day2.show.json', 'show');
      expect(ws.state.active, NamedLayout.show);
      ws.showOpened(r'D:\shows\day3.show.json', null);
      expect(ws.state.active, NamedLayout.show, reason: 'no layout in the file: as it is');
    });

    test('the choice is remembered over a restart', () {
      final s = WorkspaceState.initial().copyWith(layoutChosenFor: r'D:\shows\day1.show.json', remoteMode: RemoteMode.lan, remoteAllow: ['10.0.0.5']);
      final back = WorkspaceState.fromJson(jsonDecode(jsonEncode(s.toJson())));
      expect(back.layoutChosenFor, r'D:\shows\day1.show.json');
      expect(back.remoteMode, RemoteMode.lan);
      expect(back.remoteAllow, ['10.0.0.5']);
    });
  });

  group('the show log in words', () {
    final lines = <Map<String, Object?>>[
      {'type': 'remote', 'from': '192.168.1.20:53000', 'command': 'blackout', 'on': true, 'result': 'done'},
      {'type': 'remote', 'from': '127.0.0.1:5000', 'command': 'pause', 'result': 'refused',
        'reason': const Msg('remote.needs_operator', 'A film is playing: pausing it asks the operator first.', {'action': 'playPause'}).toJson()},
      {'type': 'osc_in', 'on': true, 'address': '127.0.0.1', 'port': 7700},
      {'type': 'remote_refused_sender', 'from': '10.0.0.9:4000'},
    ];

    test('English', () {
      const s = AppStrings();
      expect(lines.map(s.logWords), [
        'Remote: BLACKOUT on (192.168.1.20:53000)',
        'Remote refused: pause (127.0.0.1:5000): A film is playing: pausing it asks the operator first.',
        'OSC in listening on 127.0.0.1:7700',
        'OSC from 10.0.0.9:4000 ignored: not an allowed address',
      ]);
    });

    test('Greek', () {
      const s = AppStringsEl();
      final w = lines.map(s.logWords).toList();
      expect(w[0], 'Τηλεχειρισμός: BLACKOUT ενεργό (192.168.1.20:53000)');
      expect(w[1], startsWith('Τηλεχειρισμός, απορρίφθηκε: παύση (127.0.0.1:5000): Παίζει ταινία: η παύση της'));
      expect(w[2], 'Η είσοδος OSC ακούει στο 127.0.0.1:7700');
      expect(w[3], 'OSC από 10.0.0.9:4000: αγνοήθηκε, η διεύθυνση δεν επιτρέπεται');
    });
  });
}

class _NoHost implements RemoteHost {
  @override
  PlayerState get remoteState => idleState();
  @override
  bool get dialogOpen => false;
  @override
  bool needsConfirmation(PlayerAction a) => false;
  @override
  Future<void> perform(PlayerAction a) async {}
  @override
  void select(int index) {}
}
