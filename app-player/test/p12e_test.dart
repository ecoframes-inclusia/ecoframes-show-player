// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.38.0 (P12e, our list of 2026-10-07): the Inspector (every Edit of a film renamed), the keys as in
/// DaVinci Resolve (no two actions on one key; Ctrl+F the cinema viewer and Esc out of it; Ctrl+Shift+Z redo; the
/// F1 sheet's table of what changed), PROGRAM's transport under the confidence picture with the program's rules
/// (Pause asks, J never, the row stays when the picture is off), and Check film by itself (the background reads one
/// at a time, paused while a film plays in show mode, a read asked twice is read once, the spinner with its percent
/// and the badge on the thumbnail).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ecoframes_show_player/src/app/scope.dart';
import 'package:ecoframes_show_player/src/features/editor/edit_commands.dart' show FilmTracksRead;
import 'package:ecoframes_show_player/src/features/playlist/film_checks.dart';
import 'package:ecoframes_show_player/src/features/safety/confirm.dart' show keyRows, resolveChanges;
import 'package:ecoframes_show_player/src/features/shortcuts/key_map.dart';
import 'package:ecoframes_show_player/src/features/shortcuts/viewer_keys.dart';
import 'package:ecoframes_show_player/src/l10n/strings.dart';
import 'package:ecoframes_show_player/src/l10n/strings_el.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace_keys.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

const _fixtures = 'packages/player_core/test/fixtures/tracks';
final _rules = TrackRules.load('$_fixtures/rules.json');

Future<FilmTracksRead> _master() async {
  final fix = jsonDecode(File('$_fixtures/master_f1_full_8ch.json').readAsStringSync()) as Map<String, Object?>;
  final res = await Recogniser(_rules).recognise(r'D:\shows\main.mkv', ProbeInfo.fromFfprobe(fix['ffprobe']! as Map<String, Object?>), sidecars: false);
  final m = MasterTracks.fromJson(fix['tracks_json']! as Map<String, Object?>, path: r'D:\shows\main.tracks.json');
  return FilmTracksRead(buildProposal(r'D:\shows\main.mkv', res, _rules, master: m, channels: 8, hall: 'ell'), _rules);
}

String _activator(ShortcutActivator a) => switch (a) {
      final SingleActivator s => 'key ${s.trigger.keyId} c${s.control} s${s.shift} a${s.alt} m${s.meta}',
      final CharacterActivator c => 'char ${c.character} c${c.control} a${c.alt} m${c.meta}',
      _ => '$a',
    };

Future<void> _key(WidgetTester t, LogicalKeyboardKey k, {List<LogicalKeyboardKey> mods = const []}) async {
  for (final m in mods) {
    await t.sendKeyDownEvent(m);
  }
  await t.sendKeyEvent(k);
  for (final m in mods.reversed) {
    await t.sendKeyUpEvent(m);
  }
  await t.pump();
}

void main() {
  group('the Inspector', () {
    test('every user-visible Edit of a film says Inspector (English) and Επιθεωρητής (Greek)', () {
      const en = AppStrings(), el = AppStringsEl();
      expect([en.panelMenuName(PanelId.edit), en.pl.edit, en.pl.windowTitle, en.actionLabel(PlayerAction.editItem)],
          ['Inspector', 'Inspector...', 'Inspector', 'The selected item in the Inspector']);
      expect([el.panelMenuName(PanelId.edit), el.pl.edit, el.pl.windowTitle], ['Επιθεωρητής', 'Επιθεωρητής...', 'Επιθεωρητής']);
      for (final f in ['lib/src/l10n/strings.dart', 'lib/src/l10n/playlist_strings.dart']) {
        final src = File(f).readAsStringSync();
        expect(RegExp(r"'(Edit film|Edit panel|Edit\.\.\.)").hasMatch(src), isFalse, reason: f);
      }
    });
  });

  group('the keys', () {
    test('no two actions on one key (the key map, the Resolve keys, the workspace)', () {
      final seen = <String, String>{};
      void add(ShortcutActivator a, String what) {
        final k = _activator(a);
        final before = seen[k];
        expect(before == null || before == what, isTrue, reason: '$k: $before and $what');
        seen[k] = what;
      }

      for (final b in keyMap) {
        for (final a in b.activators) {
          add(a, 'player ${b.action.name}');
        }
      }
      for (final b in viewerKeyMap) {
        for (final a in b.activators) {
          add(a, 'viewer ${b.action.name}');
        }
      }
      for (final e in workspaceShortcuts().entries) {
        add(e.key, 'workspace ${e.value}');
      }
      expect(seen.length, greaterThan(90));
    });

    test('the changes to Resolve\'s keys on top of the F1 sheet; the safety keys as they were', () {
      const s = AppStrings();
      expect([for (final c in resolveChanges(s)) c.$1], ['Ctrl+Y / Ctrl+Shift+Z', 'Ctrl+F', 'Esc', 'Backspace']);
      expect(keyLabel(PlayerAction.blackout), 'B');
      expect(keyLabel(PlayerAction.stopToBlack), 'Ctrl+.');
      expect(keyLabel(PlayerAction.playNow), 'Shift+Enter');
    });

    testWidgets('Ctrl+F: the Preview over the whole screen (Resolve\'s cinema viewer); again, or Esc, back', (t) async {
      final h = await pumpScreen(t, idleState(), size: const Size(1920, 1080));
      final rows = keyRows(AppScope.of(t.element(find.byType(Scaffold).first)), const AppStrings());
      // 0.50.0 (P16, item 23f): the sheet is grouped; the changes to Resolve's keys are its last group
      expect([for (final r in rows) r.what], contains('CHANGED IN 0.38.0 (AS IN DAVINCI RESOLVE)'));
      await _key(t, LogicalKeyboardKey.keyF, mods: [LogicalKeyboardKey.controlLeft]);
      expect(h.workspace.state.maximised, PanelId.preview);
      await _key(t, LogicalKeyboardKey.escape);
      expect(h.workspace.state.maximised, isNull);
      await _key(t, LogicalKeyboardKey.keyF, mods: [LogicalKeyboardKey.controlLeft]);
      await _key(t, LogicalKeyboardKey.keyF, mods: [LogicalKeyboardKey.controlLeft]);
      expect(h.workspace.state.maximised, isNull);
    });

    testWidgets('Ctrl+Shift+Z makes again what Ctrl+Z took back (an edit); a new change ends it', (t) async {
      final ed = FakeEditor(demoShow);
      final h = await pumpScreen(t, idleState(), editor: ed);
      await ed.apply(const MoveItem('s1', 0));
      h.source.rememberMove('s1', 2, 'move');
      await _key(t, LogicalKeyboardKey.keyZ, mods: [LogicalKeyboardKey.controlLeft]);
      expect(ed.show.items.first.id, 'opening', reason: 'undone');
      expect(h.source.canRedo, isTrue);
      await _key(t, LogicalKeyboardKey.keyZ, mods: [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.shiftLeft]);
      expect(ed.show.items.first.id, 's1', reason: 'redone');
      expect(h.source.canUndo, isTrue);
      expect(h.source.canRedo, isFalse);
      await _key(t, LogicalKeyboardKey.keyZ, mods: [LogicalKeyboardKey.controlLeft]);
      await ed.apply(const MoveItem('s2', 0));
      h.source.rememberMove('s2', 3, 'move 2');
      expect(h.source.canRedo, isFalse, reason: 'a new change');
    });
  });

  group('PROGRAM\'s transport', () {
    testWidgets('under the picture: the timecode, a click on Pause pauses at once (0.56.3, F11; Space and K ask), J never; the '
        'row stays with the picture off', (t) async {
      final h = await pumpScreen(t, playingState(), size: const Size(1920, 1080), layout: NamedLayout.setup);
      expect(find.byKey(const Key('program-transport')), findsOneWidget);
      expect(find.byKey(const Key('program-timecode')), findsOneWidget);
      await t.tap(find.byKey(const Key('program-playPause')));
      await t.pumpAndSettle();
      expect(find.text('Pause the film?'), findsNothing, reason: 'a click pauses at once');
      expect(h.commands.performed, [PlayerAction.playPause]);
      await t.tap(find.byKey(const Key('program-reverse')));
      await t.pump();
      expect(t.widget<Text>(find.byKey(const Key('message'))).data, startsWith('The projector never plays backwards'));
      expect(AppScope.of(t.element(find.byType(Scaffold).first)).monitor.view.on, isFalse, reason: 'the picture is off by default');
      expect(find.byKey(const Key('program-transport')), findsOneWidget);
    });
  });

  group('Check film by itself', () {
    FilmChecks checks(Map<String, Completer<({FilmTracksRead read, CachedFilmRead? film})>> reads, List<String> asked,
        {bool showMode = false, Output output = Output.holding, void Function(double)? Function(String)? progressOf}) {
      late FilmChecks fc;
      fc = FilmChecks(FilmChecksHost(
        state: () => withShow(idleState(output: output), demoShow),
        showMode: () => showMode,
        read: (path, {subFiles = const [], progress, cancel}) {
          asked.add(path.split(RegExp(r'[\\/]')).last);
          progress?.call(0.42);
          return reads.putIfAbsent(path.split(RegExp(r'[\\/]')).last, Completer.new).future;
        },
      ));
      return fc;
    }

    test('one film at a time, in order; a read asked twice is read once; the badge from the report', () async {
      final reads = <String, Completer<({FilmTracksRead read, CachedFilmRead? film})>>{};
      final asked = <String>[];
      final fc = checks(reads, asked);
      fc.enqueue(demoShow.items.take(2), (p) => 'D:/shows/$p');
      await Future<void>.delayed(Duration.zero);
      expect(asked, ['opening.mkv']);
      expect(fc.stateOf('D:/shows/opening.mkv')!.fraction, 0.42);
      expect(fc.stateOf('D:/shows/main.mkv')!.phase, FilmCheckPhase.waiting);
      final again = fc.read('D:/shows/opening.mkv');
      reads['opening.mkv']!.complete((read: await _master(), film: null));
      await again;
      await Future<void>.delayed(Duration.zero);
      expect(asked, ['opening.mkv', 'main.mkv'], reason: 'the same read once, then the next film');
      final st = fc.stateOf('D:/shows/opening.mkv')!;
      expect(st.phase, FilmCheckPhase.done);
      expect(st.badge, isNotNull);
      reads['main.mkv']!.completeError(FilmReadException('cancelled'));
      await Future<void>.delayed(Duration.zero);
      expect(fc.stateOf('D:/shows/main.mkv')!.phase, FilmCheckPhase.failed);
    });

    test('paused while a film plays in show mode: nothing starts', () async {
      final asked = <String>[];
      // (0.56.5, F12: a film that plays; a paused one lets the checks run: c2_f12_checks_test)
      final fc = FilmChecks(FilmChecksHost(
        state: () => withShow(playingState(), demoShow),
        showMode: () => true,
        read: (path, {subFiles = const [], progress, cancel}) {
          asked.add(path);
          return Completer<({FilmTracksRead read, CachedFilmRead? film})>().future;
        },
      ));
      fc.enqueue(demoShow.items.take(1), (p) => 'D:/shows/$p');
      await Future<void>.delayed(Duration.zero);
      expect(asked, isEmpty);
      expect(fc.paused, isTrue);
      fc.dispose();
    });

    testWidgets('the thumbnail: a spinner with its percent while it is read', (t) async {
      final asked = <String>[];
      final fc = checks({}, asked);
      fc.enqueue(demoShow.items.take(1), demoShow.resolve);
      await pumpScreen(t, idleState(), filmChecks: fc);
      await t.pump();
      expect(find.byKey(const Key('poster-check-pct')), findsOneWidget);
      expect(t.widget<Text>(find.byKey(const Key('poster-check-pct'))).data, '42');
    });
  });
}
