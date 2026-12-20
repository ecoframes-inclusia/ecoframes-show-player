// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.18.0 (P11g, the design notes of the player "Version 0.18.0 (P11g)"), a request of 2026-10-04: the
/// Setup patterns panel (in Setup and Rehearsal, hidden in Show; Ctrl+Shift+P): its patterns and its
/// sound check, what the panel asks the app for, the safety rules (never while a film is loaded, an
/// intermission runs, in show mode or the Show layout: refused with the reason), the bottom bar's
/// words while a test is on the projector, Esc and Take down, BLACKOUT over a pattern, the channels
/// named by the kit, Narrator's labels, the F1 sheet, Greek; goldens in English and Greek. Keys are
/// pressed through the widget tester only.
library;

import 'package:ecoframes_show_player/src/features/patterns/patterns_controller.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

/// The app's commands with the real rules, the engine's state pushed through the harness.
class FakeTests implements TestCommands {
  @override
  Set<VoiceLang> get voiceLanguages => const {VoiceLang.el};

  FakeTests({this.mode = const ProjectorMode(1920, 1080, refreshHz: 60, display: 1), this.channelCount = 4, this.toCard = true});

  late Harness h;
  late WidgetTester t;
  final ProjectorMode mode;
  final int channelCount;
  final bool toCard;
  final calls = <String>[];
  List<HubBroadcast>? broadcasts;

  PlayerState _with(TestSignal? test) {
    final s = h.playback.state;
    return PlayerState(
        engine: s.engine,
        show: s.show,
        showPath: s.showPath,
        output: test == null ? Output.holding : Output.test,
        selected: s.selected,
        lead: s.lead,
        blackout: s.blackout,
        test: test);
  }

  @override
  Msg? testRefusal() => appTestRefusal(testRefusalOf(h.playback.state), h.workspace.state);

  @override
  Future<ProjectorMode> projectorMode() async => mode;

  @override
  Future<void> showPattern(PatternId id) async {
    calls.add('pattern ${id.json}');
    final cur = h.playback.state.test;
    h.states.add(_with(cur == null ? TestSignal(pattern: id, picture: 'p.png', mode: mode) : cur.withPattern(id, 'p.png', mode)));
  }

  @override
  Future<void> playSound(SoundChoice c) async {
    calls.add('sound ${c.id}');
    final ch = c.walk ? null : channels()[c.channel!];
    final cur = h.playback.state.test;
    h.states.add(_with(cur != null && cur.pattern != null
        ? cur.withSound(sound: c, audio: 'a.wav', channel: ch)
        : TestSignal(sound: c, audio: 'a.wav', osd: 'x', channel: ch)));
  }

  @override
  Future<void> stopSound() async {
    calls.add('stop sound');
    final cur = h.playback.state.test;
    h.states.add(_with(cur?.pattern == null ? null : cur!.withSound()));
  }

  @override
  Future<void> syncTest() async {
    calls.add('sync');
    h.states.add(_with(TestSignal(sync: true, audio: syncTestUrl(channelCount), osd: 'SYNC')));
  }

  @override
  Future<void> takeDown() async {
    calls.add('take down');
    h.states.add(_with(null));
  }

  @override
  List<ChannelName> channels() => channelNames(channelCount, broadcasts);

  @override
  bool get soundToCard => toCard;
}

Future<(Harness, FakeTests, PatternsController)> _pump(WidgetTester t,
    {NamedLayout layout = NamedLayout.setup,
    PlayerState? state,
    Size size = const Size(1920, 1080),
    LanguageChoice language = LanguageChoice.en,
    FakeTests? tests,
    bool open = true}) async {
  final f = tests ?? FakeTests();
  final c = PatternsController(commands: f);
  addTearDown(c.dispose);
  f.t = t;
  final h = await pumpScreen(t, state ?? idleState(), layout: layout, size: size, language: language, patterns: c);
  f.h = h;
  if (open) {
    h.workspace.apply(const OpenPanel(PanelId.patterns));
    await t.pumpAndSettle();
  }
  return (h, f, c);
}

/// A tap after scrolling [key] into sight (the panel's tabs scroll in a short column).
Future<void> _tap(WidgetTester t, String key) async {
  if (find.byKey(Key(key)).hitTestable().evaluate().isEmpty) {
    await t.ensureVisible(find.byKey(Key(key)));
    await t.pumpAndSettle();
  }
  await t.tap(find.byKey(Key(key)));
  await t.pumpAndSettle();
}

Future<void> _key(WidgetTester t, LogicalKeyboardKey k, {List<LogicalKeyboardKey> mods = const []}) async {
  for (final m in mods) {
    await t.sendKeyDownEvent(m);
  }
  await t.sendKeyEvent(k);
  for (final m in mods.reversed) {
    await t.sendKeyUpEvent(m);
  }
  await t.pumpAndSettle();
}

bool _enabled(WidgetTester t, String key) {
  final b = t.widget<ButtonStyleButton>(find.descendant(of: find.byKey(Key(key)), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton)).first);
  return b.onPressed != null;
}

void main() {
  group('the panel and its place', () {
    testWidgets('Setup and Rehearsal have it collapsed in the right column; Show and Auracast hide it', (t) async {
      final (h, _, _) = await _pump(t, open: false);
      for (final l in [NamedLayout.setup, NamedLayout.rehearsal]) {
        final slot = Layouts.of(l).slot(PanelId.patterns);
        expect((slot.visible, slot.collapsed, Layouts.of(l).where(PanelId.patterns).$1), (true, true, 2), reason: '$l');
      }
      for (final l in [NamedLayout.show, NamedLayout.auracast]) {
        expect(Layouts.of(l).isVisible(PanelId.patterns), isFalse, reason: '$l');
      }
      expect(find.text('SETUP PATTERNS'), findsOneWidget, reason: 'its header in Setup');
      expect(find.byKey(const Key('pattern-grid')), findsNothing);
      // Ctrl+Shift+P opens it (P for patterns; Ctrl+P stays the Projector panel)
      await _key(t, LogicalKeyboardKey.keyP, mods: [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.shiftLeft]);
      expect(h.workspace.state.inSight(PanelId.patterns), isTrue);
      expect(find.byKey(const Key('pattern-grid')), findsOneWidget);
    });

    testWidgets('the patterns tab: twelve patterns and the projector\'s output named', (t) async {
      await _pump(t);
      for (final p in PatternId.values) {
        expect(find.byKey(Key('pattern-${p.json}')), findsOneWidget, reason: '$p');
      }
      expect(find.text('Projector output: 1920 x 1080 at 60 Hz · display 1'), findsOneWidget);
      expect(find.text('Grid'), findsOneWidget);
      expect(find.text('Black and white levels'), findsOneWidget);
    });

    testWidgets('a workspace file of 0.17.0 gets the panel where the layouts have it', (t) async {
      final old = WorkspaceState.initial().toJson()..['version'] = 5;
      final layouts = (old['layouts']! as Map<String, Object?>);
      for (final k in layouts.keys) {
        final cols = ((layouts[k]! as Map<String, Object?>)['columns']! as List).cast<List<Object?>>();
        for (final c in cols) {
          c.removeWhere((e) => (e! as Map)['id'] == 'patterns');
        }
      }
      final st = WorkspaceState.fromJson(old);
      expect(st.layouts[NamedLayout.setup]!.slot(PanelId.patterns).collapsed, isTrue);
      expect(st.layouts[NamedLayout.setup]!.isVisible(PanelId.patterns), isTrue);
      expect(st.layouts[NamedLayout.mine]!.isVisible(PanelId.patterns), isFalse);
    });
  });

  group('patterns on the projector', () {
    testWidgets('a click puts it on; the bottom bar, the header and Now playing say so; a click again or Take down takes it down',
        (t) async {
      final (h, f, _) = await _pump(t);
      await _tap(t, 'pattern-grid');
      expect(f.calls, ['pattern grid']);
      expect(find.byKey(const Key('test-chip')), findsOneWidget);
      expect(find.text('PATTERN ON THE PROJECTOR: GRID'), findsWidgets);
      expect(find.byKey(const Key('patterns-on')), findsOneWidget);
      expect(find.text('TEST PATTERN'), findsWidgets);
      expect(_enabled(t, 'patterns-take-down'), isTrue);
      await _tap(t, 'pattern-grid');
      expect(f.calls.last, 'take down');
      expect(find.byKey(const Key('test-chip')), findsNothing);
      expect(find.byKey(const Key('lock')), findsOneWidget);
      await _tap(t, 'pattern-bars');
      await _tap(t, 'patterns-take-down');
      expect(f.calls, ['pattern grid', 'take down', 'pattern bars', 'take down']);
      expect(h.playback.state.test, isNull);
    });

    testWidgets('Esc sends the dismiss action (the app takes the test down first); BLACKOUT works over a pattern', (t) async {
      final (h, _, _) = await _pump(t);
      await _tap(t, 'pattern-focus');
      await _key(t, LogicalKeyboardKey.escape);
      expect(h.commands.performed, contains(PlayerAction.dismiss));
      await _key(t, LogicalKeyboardKey.keyB);
      await _key(t, LogicalKeyboardKey.keyB);
      expect(h.commands.performed, contains(PlayerAction.blackout));
    });

    testWidgets('Narrator hears the pattern, that it is on the projector and what it is for', (t) async {
      final sem = t.ensureSemantics();
      await _pump(t);
      await _tap(t, 'pattern-circles');
      expect(find.bySemanticsLabel(RegExp(r'^Circles and corners\. on the projector\. A circle of 90 %')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'^Grid\. Square cells')), findsOneWidget);
      sem.dispose();
    });
  });

  group('safety', () {
    testWidgets('a film loaded: every button greyed, the reason said; nothing reaches the app', (t) async {
      final film = PlayerState(
          engine: readyEngine, show: demoShow, output: Output.film, itemIndex: 1, paused: true, lead: computeLead(demoShow.sync));
      final (_, f, _) = await _pump(t, state: film);
      expect(_enabled(t, 'pattern-grid'), isFalse);
      expect(find.textContaining('OUTPUT LOCKED: a film is loaded (The River Remembers)'), findsOneWidget);
      await t.tap(find.byKey(const Key('pattern-grid')), warnIfMissed: false);
      await t.pumpAndSettle();
      expect(f.calls, isEmpty);
    });

    testWidgets('an intermission on the projector: refused with its reason', (t) async {
      final now = DateTime.utc(2026, 10, 4, 18);
      final inter = PlayerState(
          engine: readyEngine,
          show: demoShow,
          output: Output.holding,
          lead: computeLead(demoShow.sync),
          intermission: IntermissionView(
              title: 'Intermission', startedUtc: now, endsUtc: now.add(const Duration(minutes: 10)), nowUtc: now, lengthS: 600, end: IntermissionEnd.go));
      await _pump(t, state: inter);
      expect(_enabled(t, 'pattern-grid'), isFalse);
      expect(find.textContaining('The intermission is on the projector'), findsOneWidget);
    });

    testWidgets('the Show layout: the panel hidden; shown by its key, refused with the reason', (t) async {
      final (_, f, _) = await _pump(t, layout: NamedLayout.show, open: false);
      expect(find.text('SETUP PATTERNS'), findsNothing);
      await _key(t, LogicalKeyboardKey.keyP, mods: [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.shiftLeft]);
      expect(_enabled(t, 'pattern-grid'), isFalse);
      expect(find.textContaining('The Show layout is for the screening'), findsOneWidget);
      expect(f.calls, isEmpty);
    });

    testWidgets('show mode always on: refused', (t) async {
      final (h, _, _) = await _pump(t);
      h.workspace.setShowMode(true);
      await t.pumpAndSettle();
      expect(_enabled(t, 'pattern-grid'), isFalse);
      expect(find.textContaining('Show mode is always on'), findsOneWidget);
    });

    test('the rules: the engine\'s first, then show mode, then the Show layout', () {
      final ws = WorkspaceState.initial().copyWith(active: NamedLayout.setup);
      expect(appTestRefusal(null, ws), isNull);
      expect(appTestRefusal(null, ws.copyWith(active: NamedLayout.rehearsal)), isNull);
      expect(appTestRefusal(null, ws.copyWith(active: NamedLayout.auracast)), isNull);
      expect(appTestRefusal(null, ws.copyWith(active: NamedLayout.show))?.code, 'test.show_layout');
      expect(appTestRefusal(null, ws.copyWith(showMode: true))?.code, 'test.show_mode');
      expect(appTestRefusal(const Msg('engine.test_film', 'x'), ws.copyWith(showMode: true))?.code, 'engine.test_film');
      final armed = PlayerState(engine: readyEngine, show: demoShow, output: Output.film, itemIndex: 0, armedIndex: 0, lead: computeLead(demoShow.sync));
      expect(testRefusalOf(armed)?.code, 'engine.test_film');
      final held = PlayerState(engine: readyEngine, show: demoShow, output: Output.film, itemIndex: 0, ended: true, lead: computeLead(demoShow.sync));
      expect(testRefusalOf(held)?.code, 'engine.test_film', reason: 'a last frame held is a film on the projector');
      expect(testRefusalOf(idleState()), isNull);
      expect(testRefusalOf(idleState(output: Output.black)), isNull);
    });
  });

  group('the sound check', () {
    Future<void> soundTab(WidgetTester t) async {
      await t.tap(find.byKey(const Key('tab-patterns-sound')));
      await t.pumpAndSettle();
    }

    testWidgets('four channels named as the masters before the kit is heard; voice, noise, tone, the walk, the sync test', (t) async {
      final (h, f, _) = await _pump(t);
      await soundTab(t);
      expect(find.byKey(const Key('sound-usb-1')), findsOneWidget);
      expect(find.text('Cinema Original'), findsWidgets);
      expect(find.text('Original'), findsOneWidget);
      expect(find.text('Cinema AD'), findsWidgets);
      expect(find.text('Audio description'), findsOneWidget);
      expect(find.bySemanticsLabel('USB 3  Cinema AD (Audio description)'), findsOneWidget);
      expect(find.text('All channels in turn'), findsOneWidget);
      expect(find.byKey(const Key('sound-levels')), findsOneWidget);
      expect(find.textContaining('-20 dBFS RMS'), findsOneWidget);
      await _tap(t, 'sound-pink_noise/2');
      expect(f.calls, ['sound pink_noise/2']);
      expect(find.text('SOUND CHECK: PINK NOISE, USB 2 CINEMA EL'), findsWidgets);
      await _tap(t, 'sound-tone_1k/walk');
      await _tap(t, 'sound-stop');
      await _tap(t, 'sound-sync');
      expect(f.calls, ['sound pink_noise/2', 'sound tone_1k/walk', 'stop sound', 'sync']);
      expect(find.text('SYNC TEST ON THE PROJECTOR'), findsWidgets);
      expect(h.playback.state.test?.sync, isTrue);
      await _tap(t, 'sound-sync');
      expect(f.calls.last, 'take down');
    });

    testWidgets('a sound under a pattern: the pattern stays; Stop sound keeps it', (t) async {
      final (h, f, _) = await _pump(t);
      await _tap(t, 'pattern-grid');
      await soundTab(t);
      await _tap(t, 'sound-voice/1');
      expect(h.playback.state.test?.pattern, PatternId.grid);
      expect(find.text('PATTERN ON THE PROJECTOR: GRID + VOICE, USB 1 CINEMA ORIGINAL'), findsWidgets);
      await _tap(t, 'sound-stop');
      expect(h.playback.state.test?.pattern, PatternId.grid);
      expect(h.playback.state.test?.sound, isNull);
      expect(f.calls, ['pattern grid', 'sound voice/1', 'stop sound']);
    });

    testWidgets('an 8-channel card: eight channels, left and right of each broadcast, from the kit', (t) async {
      final f = FakeTests(channelCount: 8)
        ..broadcasts = [
          HubBroadcast.fromJson({'index': 1, 'enabled': true, 'name': 'Cinema Original', 'lang': 'eng', 'usb_channel': 0, 'mix': true, 'mix_with': 1}, 0),
          HubBroadcast.fromJson({'index': 2, 'enabled': true, 'name': 'Cinema EL', 'lang': 'ell', 'usb_channel': 2, 'mix': true, 'mix_with': 3}, 1),
        ];
      await _pump(t, tests: f);
      await soundTab(t);
      expect(find.text('Cinema Original, left'), findsOneWidget);
      expect(find.text('Cinema EL, right'), findsOneWidget);
      // (0.47.0: in the patterns panel; the Inclusia panel's rows name the languages too)
      expect(find.descendant(of: find.byKey(const Key('panel-patterns')), matching: find.text('English')), findsNWidgets(2));
      expect(find.text('Channel 8'), findsOneWidget);
      expect(find.byKey(const Key('sound-usb-8')), findsOneWidget);
    });

    testWidgets('a rehearsal run: the panel says nothing will be heard', (t) async {
      await _pump(t, tests: FakeTests(toCard: false));
      await soundTab(t);
      expect(find.byKey(const Key('sound-no-card')), findsOneWidget);
    });

    testWidgets('refused while a film is loaded, too', (t) async {
      final film = PlayerState(
          engine: readyEngine, show: demoShow, output: Output.film, itemIndex: 1, paused: true, lead: computeLead(demoShow.sync));
      final (_, f, _) = await _pump(t, state: film);
      await soundTab(t);
      expect(_enabled(t, 'sound-tone_1k/1'), isFalse);
      expect(_enabled(t, 'sound-sync'), isFalse);
      expect(f.calls, isEmpty);
    });
  });

  group('words and keys', () {
    testWidgets('the F1 sheet has Ctrl+Shift+P and what Esc does now', (t) async {
      await _pump(t, open: false);
      await _key(t, LogicalKeyboardKey.f1);
      expect(find.text('Ctrl+Shift+P'), findsOneWidget);
      expect(find.textContaining('take a setup pattern or sound check down'), findsOneWidget);
    });

    testWidgets('in Greek', (t) async {
      final (_, _, _) = await _pump(t, language: LanguageChoice.el);
      expect(find.text('ΜΟΤΙΒΑ ΡΥΘΜΙΣΗΣ'), findsOneWidget);
      expect(find.text('ΜΟΤΙΒΑ'), findsOneWidget);
      expect(find.text('ΕΛΕΓΧΟΣ ΗΧΟΥ'), findsOneWidget);
      expect(find.text('Πλέγμα'), findsOneWidget);
      expect(find.text('Έξοδος προς τον προβολέα: 1920 x 1080 στα 60 Hz · οθόνη 1'), findsOneWidget);
    });
  });

  group('goldens', () {
    testWidgets('patterns_panel: Setup at 1920 x 1080, the grid on the projector', (t) async {
      final (_, _, _) = await _pump(t);
      await _tap(t, 'pattern-grid');
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/patterns_panel.png'));
    });

    testWidgets('el_sound_check: Setup at 1920 x 1080, the sound check tab, noise on USB 2, in Greek', (t) async {
      final (_, _, _) = await _pump(t, language: LanguageChoice.el);
      await t.tap(find.byKey(const Key('tab-patterns-sound')));
      await t.pumpAndSettle();
      await _tap(t, 'sound-pink_noise/2');
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/el_sound_check.png'));
    });

    testWidgets('sound_check_1366: the sound check tab at 1366 x 768', (t) async {
      final (_, _, _) = await _pump(t, size: const Size(1366, 768));
      await t.tap(find.byKey(const Key('tab-patterns-sound')));
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/sound_check_1366.png'));
    });
  });
}
