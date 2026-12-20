// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.45.1 (P12o, the Show Player video takes on 0.45.0, 2026-10-19): what the operator sees. (1) The house music is
/// worded by where the sound goes now (the intermission's editor, the Inspector; the SPLIT HERE dialog has the same
/// fields); (3) the example pre-show templates in Settings > Before each film (marked, the music to choose); (4) the day
/// report's header in Settings > Show day; (5) Spoken version... in a film's right-click menu (which subtitles, when
/// several); (6) the projector window minimized: a banner (Shift+F11 brings it back) and the confidence monitor's
/// picture said to be the film's own. English and Greek; goldens of the screen with a minimized projector window.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ecoframes_show_player/src/features/captions/captions_controller.dart';
import 'package:ecoframes_show_player/src/features/captions/spoken_dialog.dart';
import 'package:ecoframes_show_player/src/features/editor/edit_commands.dart' show FilmTracksRead;
import 'package:ecoframes_show_player/src/features/monitor/monitor_controller.dart';
import 'package:ecoframes_show_player/src/features/playlist/item_actions.dart';
import 'package:ecoframes_show_player/src/features/settings/settings_model.dart';
import 'package:ecoframes_show_player/src/l10n/strings_el.dart' show stringsFor;
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'settings_window_test.dart' show FakeSettingsHost;
import 'support.dart';

const _jack = AudioEndpoint(id: 'wasapi/{jack}', name: 'Speakers (Realtek(R) Audio)', active: true, isDefault: true, mixChannels: 2);
const _fixtures = 'packages/player_core/test/fixtures/tracks';

/// demoShow with an intermission after "The River Remembers", playing to [audio].
Show _show(AudioConfig audio) => demoShow.copyWith(audio: audio, baseDir: r'D:\shows', items: [
      ...demoShow.items.take(2),
      ShowItem.intermissionItem(id: 'pause', config: const IntermissionConfig(lengthS: 900)),
      ...demoShow.items.skip(2),
    ]);

PlayerState _state(Show show, {int selected = 2, Output output = Output.holding, bool minimized = false}) => PlayerState(
      engine: readyEngine,
      show: show,
      showPath: r'D:\shows\day1.show.json',
      output: output,
      itemIndex: output == Output.film ? 1 : null,
      selected: selected,
      lead: computeLead(show.sync),
      projectorMinimized: minimized,
    );

Future<void> _key(WidgetTester t, LogicalKeyboardKey k, {LogicalKeyboardKey? mod}) async {
  if (mod != null) await t.sendKeyDownEvent(mod);
  await t.sendKeyEvent(k);
  if (mod != null) await t.sendKeyUpEvent(mod);
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.pumpAndSettle();
  await t.tap(find.byKey(Key(key)));
  await t.pumpAndSettle();
}

Future<FilmTracksRead> _master() async {
  final rules = TrackRules.load('$_fixtures/rules.json');
  final fix = jsonDecode(File('$_fixtures/master_f1_full_8ch.json').readAsStringSync()) as Map<String, Object?>;
  final res = await Recogniser(rules).recognise(r'D:\shows\main.mkv', ProbeInfo.fromFfprobe(fix['ffprobe']! as Map<String, Object?>), sidecars: false);
  final m = MasterTracks.fromJson(fix['tracks_json']! as Map<String, Object?>, path: r'D:\shows\main.tracks.json');
  return FilmTracksRead(buildProposal(r'D:\shows\main.mkv', res, rules, master: m, channels: 8, hall: 'ell'), rules);
}

void main() {
  final hall = chooseSoundOutput(const AudioConfig(output: AudioOutput.auto, channels: 4), const [_jack]);

  group('(1) the house music by where the sound goes', () {
    Future<void> editor(WidgetTester t, AudioConfig audio, {LanguageChoice language = LanguageChoice.en}) async {
      final show = _show(audio);
      await pumpScreen(t, _state(show), editor: FakeEditor(show), size: const Size(1920, 1080), language: language);
      await _key(t, LogicalKeyboardKey.keyE);
      expect(find.byKey(const Key('intermission-music')), findsOneWidget);
    }

    String words(WidgetTester t) =>
        [for (final w in t.widgetList<Text>(find.descendant(of: find.byKey(const Key('intermission-music')), matching: find.byType(Text)))) w.data ?? '']
            .join(' | ');

    testWidgets('the hall output: "in the hall", the device named; Inclusia: on every broadcast; none: not heard', (t) async {
      await editor(t, hall);
      expect(words(t), contains('House music in the hall'));
      expect(words(t), contains('Played on the hall output (Speakers (Realtek(R) Audio))'));
      expect(words(t), isNot(contains('Inclusia')));
    });

    testWidgets("Inclusia's card: as before", (t) async {
      await editor(t, const AudioConfig(output: AudioOutput.hub, channels: 4));
      expect(words(t), contains('House music on Inclusia'));
      expect(words(t), contains('Played on every broadcast'));
    });

    testWidgets('no sound (a rehearsal), the laptop output', (t) async {
      await editor(t, const AudioConfig(output: AudioOutput.none));
      expect(words(t), contains('House music (no sound: rehearsal)'));
      expect(words(t), contains('Not heard'));
    });

    testWidgets('in Greek', (t) async {
      await editor(t, hall, language: LanguageChoice.el);
      expect(words(t), contains('Μουσική στην αίθουσα'));
      expect(words(t), contains('Παίζει στην έξοδο της αίθουσας (Speakers (Realtek(R) Audio))'));
    });

    testWidgets('the Inspector: its label, what happens in its tooltip', (t) async {
      final show = _show(hall);
      await pumpScreen(t, _state(show), editor: FakeEditor(show), size: const Size(1920, 1080), layout: NamedLayout.setup);
      final f = find.byKey(const Key('edit-music'));
      expect(f, findsOneWidget);
      expect(t.widget<InputDecorator>(f).decoration.labelText, 'House music in the hall');
      final tip = t.widget<Tooltip>(find.ancestor(of: f, matching: find.byType(Tooltip)).first).message!;
      expect(tip, startsWith('Played on the hall output (Speakers (Realtek(R) Audio))'));
      final s = stringsFor('en');
      expect(s.intermissionMusicOn(AudioOutput.laptop), "House music on the laptop's output");
      expect(stringsFor('el').intermissionMusicOn(AudioOutput.hub), 'Μουσική στο Inclusia');
      for (final o in AudioOutput.values) {
        expect(stringsFor('el').intermissionMusicHintOn(o), isNot(s.intermissionMusicHintOn(o)), reason: '$o in Greek');
      }
    });
  });

  group('(3) the example pre-show templates in Settings', () {
    testWidgets('marked EXAMPLE, the music to choose said; Greek too', (t) async {
      final dir = Directory.systemTemp.createTempSync('p12o_templates');
      addTearDown(() => dir.deleteSync(recursive: true));
      final lib = PreShowLibrary('${dir.path}${Platform.pathSeparator}templates')..writeExamplesOnce();
      final host = FakeSettingsHost()..templates = lib;
      await pumpScreen(t, _state(_show(hall)), editor: FakeEditor(_show(hall)), settings: host, size: const Size(1920, 1080));
      await _key(t, LogicalKeyboardKey.comma, mod: LogicalKeyboardKey.controlLeft);
      await _tap(t, 'settings-group-${SettingsGroup.preShow.name}');
      for (final id in ['example-welcome', 'example-short']) {
        expect(find.byKey(Key('settings-preshow-example-$id')), findsOneWidget);
        expect(find.byKey(Key('settings-preshow-no-music-$id')), findsOneWidget);
      }
      expect(find.byKey(const Key('settings-preshow-empty')), findsNothing);
      expect(find.textContaining("An example the player made: its pictures are the player's holding slide"), findsNWidgets(2));
      expect(find.text('Example / Παράδειγμα: welcome, house music, announcement'), findsOneWidget);
    });
  });

  group('(4) the day report\'s header (Settings > Show day)', () {
    testWidgets('the computer by default; a typed name saved on this laptop; nothing', (t) async {
      final ws = testWorkspace();
      await pumpScreen(t, _state(_show(hall)), editor: FakeEditor(_show(hall)), workspace: ws, size: const Size(1920, 1080));
      expect(ws.state.reportHeader, ReportHeader.computer);
      await _key(t, LogicalKeyboardKey.comma, mod: LogicalKeyboardKey.controlLeft);
      await _tap(t, 'settings-group-${SettingsGroup.showDay.name}');
      expect(find.text("The laptop's computer name (as before)"), findsOneWidget);
      expect(find.byKey(const Key('settings-report-name-text')), findsNothing, reason: 'the name field only for a typed name');
      await _tap(t, 'settings-report-name');
      await t.enterText(find.byKey(const Key('settings-report-name-text')), 'EcoFrames 2026');
      await t.pumpAndSettle();
      await _tap(t, 'settings-save');
      expect(ws.state.reportHeader, const ReportHeader(ReportOrigin.name, name: 'EcoFrames 2026'));
      final saved = WorkspaceState.fromJson(jsonDecode(jsonEncode(ws.state.toJson())));
      expect(saved.reportHeader, const ReportHeader(ReportOrigin.name, name: 'EcoFrames 2026'), reason: 'kept in workspace.json');
      expect(WorkspaceState.fromJson({'format': 'show-player-workspace'}).reportHeader, ReportHeader.computer, reason: 'an older file');
      // (Save closes the window: open it again)
      if (find.byKey(const Key('settings-report-none')).evaluate().isEmpty) {
        await _key(t, LogicalKeyboardKey.comma, mod: LogicalKeyboardKey.controlLeft);
        await _tap(t, 'settings-group-${SettingsGroup.showDay.name}');
      }
      expect(t.widget<TextField>(find.byKey(const Key('settings-report-name-text'))).controller!.text, 'EcoFrames 2026');
      await _tap(t, 'settings-report-none');
      await _tap(t, 'settings-save');
      expect(ws.state.reportHeader.origin, ReportOrigin.none);
      expect(ws.state.reportHeader.name, 'EcoFrames 2026', reason: 'the typed name kept for later');
    });

    testWidgets('in Greek', (t) async {
      await pumpScreen(t, _state(_show(hall)), editor: FakeEditor(_show(hall)), size: const Size(1920, 1080), language: LanguageChoice.el);
      await _key(t, LogicalKeyboardKey.comma, mod: LogicalKeyboardKey.controlLeft);
      await _tap(t, 'settings-group-${SettingsGroup.showDay.name}');
      expect(find.text('Η ΑΝΑΦΟΡΑ ΤΗΣ ΗΜΕΡΑΣ'), findsOneWidget);
      expect(find.text('Ένα όνομα που γράφετε (του φεστιβάλ)'), findsOneWidget);
    });
  });

  group('(5) Spoken version... in the right-click menu', () {
    testWidgets('several subtitles: which one; then the Spoken version window for it', (t) async {
      final show = demoShow.copyWith(baseDir: r'D:\shows');
      final tracks = await _master();
      final ed = FakeEditor(show)..filmProposals['main.mkv'] = tracks;
      // (no media tools: the Spoken version window looks for no voices on this PC)
      final cc = CaptionsController(CaptionsHost(
        state: () => withShow(idleState(), show),
        client: () => null,
        online: () => false,
        hub: () => null,
        readFilm: (p, {read = false, subFiles = const []}) async => tracks,
        log: (_, _) {},
        mediaTools: () async => null,
      ));
      await pumpScreen(t, withShow(idleState(), show), editor: ed, size: const Size(1440, 900), captions: cc);
      await t.tap(find.text('The River Remembers').first, buttons: kSecondaryButton);
      await t.pumpAndSettle();
      expect(find.byKey(Key('item-menu-${ItemChoice.spoken.name}')), findsOneWidget);
      expect(find.text('Spoken version...'), findsOneWidget);
      await t.tap(find.byKey(Key('item-menu-${ItemChoice.spoken.name}')));
      await t.pumpAndSettle();
      expect(ed.tracksRead.last.$1, r'D:\shows\main.mkv');
      expect(find.byKey(const Key('spoken-pick')), findsOneWidget);
      expect(find.text('Spoken version of The River Remembers: which subtitles?'), findsOneWidget);
      final first = t.widget<Text>(find.descendant(of: find.byKey(const Key('spoken-pick-0')), matching: find.byType(Text))).data!;
      expect(find.byKey(const Key('spoken-pick-1')), findsOneWidget, reason: 'more than one to speak');
      await t.tap(find.byKey(const Key('spoken-pick-0')));
      await t.pumpAndSettle();
      expect(find.byType(SpokenDialog), findsOneWidget);
      expect(find.text('Spoken version: $first'), findsOneWidget);
      await t.tap(find.byKey(const Key('spoken-close')));
      await t.pumpAndSettle();
      expect(find.byType(SpokenDialog), findsNothing);
    });

    testWidgets('a film that cannot be read: said, no window; Greek words', (t) async {
      final show = demoShow.copyWith(baseDir: r'D:\shows');
      await pumpScreen(t, withShow(idleState(), show), editor: FakeEditor(show), size: const Size(1440, 900), language: LanguageChoice.el);
      await t.tap(find.text('Short 1: Salt').first, buttons: kSecondaryButton);
      await t.pumpAndSettle();
      expect(find.text('Εκφωνημένη εκδοχή...'), findsOneWidget);
      await t.tap(find.byKey(Key('item-menu-${ItemChoice.spoken.name}')));
      await t.pumpAndSettle();
      expect(find.byType(SpokenDialog), findsNothing);
      expect(find.byKey(const Key('spoken-pick')), findsNothing);
      expect(t.widget<Text>(find.byKey(const Key('message'))).data, contains('not in the test'));
    });
  });

  group('(6) the projector window minimized', () {
    testWidgets('a film loaded: the danger banner; Shift+F11 brings the window back (no question)', (t) async {
      final show = _show(hall);
      final h = await pumpScreen(t, _state(show, output: Output.film, selected: 1, minimized: true), editor: FakeEditor(show), size: const Size(1920, 1080));
      final b = find.byKey(const Key('attention-projector-minimized'));
      expect(b, findsOneWidget);
      expect(find.textContaining('The projector window is minimized while a film is loaded'), findsOneWidget);
      await _key(t, LogicalKeyboardKey.f11, mod: LogicalKeyboardKey.shiftLeft);
      expect(h.commands.projectorRestores, 1);
      expect(h.commands.projectorWindow, isEmpty, reason: 'restored, not switched to a window');
      expect(find.text('Make the projector window a window?'), findsNothing);
      await h.push(t, _state(show, output: Output.film, selected: 1));
      await t.pumpAndSettle();
      expect(b, findsNothing);
    });

    testWidgets("the monitor: the film's own picture with the words over it", (t) async {
      final views = StreamController<MonitorView>.broadcast(sync: true);
      final mc = MonitorController(const MonitorView(on: true), views.stream);
      final show = _show(hall);
      await pumpScreen(t, _state(show, output: Output.film, selected: 1, minimized: true), monitor: mc, layout: NamedLayout.setup, size: const Size(1920, 1080));
      final f = await monitorFrame(t);
      views.add(MonitorView(
          on: true,
          frame: MonitorFrame(
              bytes: f.bytes,
              at: f.at,
              ms: 80,
              noteMsg: const Msg('monitor.minimized', "the projector window is minimized: the film's own picture (the audience may see the desktop)"))));
      await t.pump();
      expect(find.byKey(const Key('monitor-minimized')), findsOneWidget);
      expect(find.text("the projector window is minimized: the film's own picture (the audience may see the desktop)"), findsOneWidget);
      views.add(MonitorView(on: true, frame: f));
      await t.pump();
      expect(find.byKey(const Key('monitor-minimized')), findsNothing);
    });

    final desktop = TargetPlatformVariant.only(TargetPlatform.windows);
    for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
      testWidgets('$prefix the screen with the projector window minimized during a film', (t) async {
        final views = StreamController<MonitorView>.broadcast(sync: true);
        final mc = MonitorController(const MonitorView(on: true), views.stream);
        final show = _show(hall);
        await pumpScreen(t, _state(show, output: Output.film, selected: 1, minimized: true),
            monitor: mc, layout: NamedLayout.setup, size: const Size(1920, 1080), language: lang);
        final f = await monitorFrame(t);
        views.add(MonitorView(
            on: true,
            frame: MonitorFrame(
                bytes: f.bytes,
                at: f.at,
                ms: 80,
                noteMsg: const Msg('monitor.minimized', "the projector window is minimized: the film's own picture (the audience may see the desktop)"))));
        await t.pump();
        await t.pumpAndSettle();
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${prefix}projector_minimized_1920.png'));
      }, tags: ['golden'], variant: desktop);
    }
  });
}
