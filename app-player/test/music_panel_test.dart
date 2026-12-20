// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.19.0 (P11h, the design notes of the player "Version 0.19.0 (P11h)"), a request of 2026-10-04: the
/// Radio / Music panel (collapsed in Show, Rehearsal and Setup, hidden in Auracast & Wi-Fi;
/// Ctrl+Shift+R): the shipped list with its licences, the genre filter and the search (Esc gives the
/// keys back), play and stop in the hall or on the laptop, the level, Test, the refusals (never over a
/// film), the bottom bar's chip, the list file's problems, Narrator's labels, the F1 sheet, Greek and
/// the show log's words; goldens in English and Greek. Keys are pressed through the widget tester only;
/// nothing plays (the app's commands are faked).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ecoframes_show_player/src/features/music/music_controller.dart';
import 'package:ecoframes_show_player/src/l10n/strings.dart';
import 'package:ecoframes_show_player/src/l10n/strings_el.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

final _shipped = File('assets/music/music-list.json').readAsStringSync();

/// The shipped list with one stream added (a stream the operator licensed), for the panel's words.
String _withStream({bool brokenEntry = false}) {
  final j = jsonDecode(_shipped) as Map<String, Object?>;
  final entries = (j['entries']! as List).cast<Object?>();
  entries.add({
    'id': 'licensed-stream',
    'name': 'Licensed lounge stream',
    'genre': 'ambient',
    'kind': 'stream',
    'url': 'https://radio.example/lounge.mp3',
    'licence': 'Public performance licence no. 42 (the festival\'s contract)',
    'licence_url': 'https://radio.example/terms',
    'checked': '2026-10-04',
    'fallback': 'macleod-ambient',
  });
  if (brokenEntry) entries.add({'id': 'nolicence', 'name': 'No licence', 'genre': 'jazz', 'kind': 'stream', 'url': 'https://x.example/s'});
  return jsonEncode(j);
}

/// The app's commands with the real rules; the engine's state pushed through the harness.
class FakeMusic implements MusicCommands {
  FakeMusic({String? list, this.toCard = true, this.output = 'Headphones (Realtek)'}) : listText = list ?? _withStream();

  late Harness h;
  String listText;
  final bool toCard;
  final String? output;
  final calls = <String>[];
  final _laptop = StreamController<MusicView?>.broadcast(sync: true);
  MusicView? _laptopView;

  static MusicCue cueOf(MusicEntry e) =>
      MusicCue.of(e, e.kind == MusicKind.stream ? const [] : [r'C:\music\01 Night.mp3', r'C:\music\02 Dawn.mp3']);

  PlayerState _withMusic(MusicView? m) {
    final s = h.playback.state;
    return PlayerState(engine: s.engine, show: s.show, showPath: s.showPath, output: s.output, selected: s.selected, lead: s.lead, music: m);
  }

  @override
  Future<MusicListFile> loadMusicList() async => MusicListFile(MusicList.parse(listText), r'C:\Users\op\AppData\Local\EcoFramesShowPlayer\music\music-list.json');

  @override
  Msg? musicRefusal(MusicTarget t) => musicRefusalOf(h.playback.state, t);

  @override
  Future<MusicCheck> testMusic(MusicEntry e) async {
    calls.add('test ${e.id}');
    return e.kind == MusicKind.stream
        ? const MusicCheck(ok: true, msg: Msg('music.probe_ok', 'answers: audio/mpeg, 128 kbit/s', {'what': 'audio/mpeg, 128 kbit/s'}))
        : MusicCheck(ok: false, msg: Msg('music.folder_empty', 'The folder has no music files yet (mp3, flac, ogg, opus, m4a, wav): C:\\m\\${e.location}', {'path': 'C:\\m\\${e.location}'}));
  }

  @override
  Future<void> playMusic(MusicEntry e, MusicList list, MusicTarget t, int volume) async {
    calls.add('play ${t.json} ${e.id} $volume');
    final v = MusicView(target: t, cue: cueOf(e), track: cueOf(e).tracks.first, volume: volume);
    if (t == MusicTarget.hall) {
      h.states.add(_withMusic(v));
    } else {
      _laptopView = v;
      _laptop.add(v);
    }
  }

  @override
  Future<void> stopMusic(MusicTarget t) async {
    calls.add('stop ${t.json}');
    if (t == MusicTarget.hall) {
      h.states.add(_withMusic(null));
    } else {
      _laptopView = null;
      _laptop.add(null);
    }
  }

  @override
  Future<void> setMusicVolume(MusicTarget t, int volume) async => calls.add('volume ${t.json} $volume');

  @override
  MusicView? get laptopMusic => _laptopView;

  @override
  Stream<MusicView?> get laptopMusicViews => _laptop.stream;

  @override
  Msg? get laptopNote => null;

  @override
  String? get laptopOutput => output;

  @override
  bool get soundToCard => toCard;

  @override
  Future<void> openMusicFolder(MusicEntry? e) async => calls.add('open folder ${e?.id}');

  @override
  Future<void> openMusicList() async => calls.add('open list');
}

Future<(Harness, FakeMusic, MusicController)> _pump(WidgetTester t,
    {NamedLayout layout = NamedLayout.setup,
    PlayerState? state,
    Size size = const Size(1920, 1080),
    LanguageChoice language = LanguageChoice.en,
    FakeMusic? music,
    bool open = true}) async {
  final f = music ?? FakeMusic();
  final c = MusicController(commands: f);
  addTearDown(c.dispose);
  final h = await pumpScreen(t, state ?? idleState(), layout: layout, size: size, language: language, music: c);
  f.h = h;
  if (open) {
    h.workspace.apply(const OpenPanel(PanelId.music));
    await t.pumpAndSettle();
  }
  return (h, f, c);
}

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

/// The cursor is in a text field (the app's own test: the keys are off then).
bool _typing() {
  final c = FocusManager.instance.primaryFocus?.context;
  return c != null && (c.widget is EditableText || c.findAncestorWidgetOfExactType<EditableText>() != null);
}

List<String> _shownEntries(WidgetTester t) => [
      for (final e in find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('music-entry-')).evaluate())
        (e.widget.key! as ValueKey<String>).value.substring('music-entry-'.length),
    ];

void main() {
  group('the panel and its place', () {
    testWidgets('collapsed in the right column of Show, Rehearsal and Setup; hidden in Auracast & Wi-Fi; Ctrl+Shift+R opens it', (t) async {
      final (h, _, _) = await _pump(t, open: false, layout: NamedLayout.show);
      for (final l in [NamedLayout.show, NamedLayout.rehearsal, NamedLayout.setup]) {
        final slot = Layouts.of(l).slot(PanelId.music);
        expect((slot.visible, slot.collapsed, Layouts.of(l).where(PanelId.music).$1), (true, true, 2), reason: '$l');
      }
      expect(Layouts.of(NamedLayout.auracast).isVisible(PanelId.music), isFalse);
      expect(find.text('RADIO / MUSIC'), findsOneWidget, reason: 'its header in Show');
      expect(find.byKey(const Key('music-list')), findsNothing);
      // Ctrl+Shift+R (R for radio; Ctrl+R stays the report, R resume)
      await _key(t, LogicalKeyboardKey.keyR, mods: [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.shiftLeft]);
      expect(h.workspace.state.inSight(PanelId.music), isTrue);
      expect(find.byKey(const Key('music-list')), findsOneWidget);
      expect(h.commands.performed, isEmpty, reason: 'not the report, not resume');
    });

    testWidgets('a workspace file of 0.18.0 gets the panel where the layouts have it', (t) async {
      final old = WorkspaceState.initial().toJson()..['version'] = 6;
      final layouts = (old['layouts']! as Map<String, Object?>);
      for (final k in layouts.keys) {
        final cols = ((layouts[k]! as Map<String, Object?>)['columns']! as List).cast<List<Object?>>();
        for (final c in cols) {
          c.removeWhere((e) => (e! as Map)['id'] == 'music');
        }
      }
      final st = WorkspaceState.fromJson(old);
      for (final l in [NamedLayout.show, NamedLayout.rehearsal, NamedLayout.setup]) {
        expect(st.layouts[l]!.isVisible(PanelId.music), isTrue, reason: '$l');
        expect(st.layouts[l]!.slot(PanelId.music).collapsed, isTrue, reason: '$l');
      }
      expect(st.layouts[NamedLayout.mine]!.isVisible(PanelId.music), isFalse);
      expect(WorkspaceState.initial().toJson()['version'], 8, reason: '8 since 0.21.0 (the Announcements panel)');
    });
  });

  group('the list', () {
    testWidgets('the shipped entries with their licences and the stream; nothing plays; the note, the file and its buttons', (t) async {
      final (_, f, _) = await _pump(t);
      expect(_shownEntries(t), [
        'ishizaka-goldberg', 'ishizaka-wtc1', 'macleod-jazz', 'macleod-world', 'macleod-electronic-calm', 'macleod-ambient', 'licensed-stream', //
      ]);
      expect(find.text('Bach: Open Goldberg Variations (Kimiko Ishizaka, piano)'), findsOneWidget);
      expect(find.textContaining('Licence: Creative Commons Attribution 4.0 (CC BY 4.0)'), findsWidgets);
      expect(find.text('Classical, Piano · Folder · not tested'), findsNWidgets(2));
      expect(find.text('Ambient · Radio stream · not tested'), findsOneWidget);
      expect(find.byKey(const Key('music-nothing')), findsOneWidget);
      await t.ensureVisible(find.byKey(const Key('music-note')));
      expect(find.textContaining('No free internet radio stream was found'), findsOneWidget);
      expect(find.text(r'List: C:\Users\op\AppData\Local\EcoFramesShowPlayer\music\music-list.json'), findsOneWidget);
      await _tap(t, 'music-edit-list');
      await _tap(t, 'music-entry-macleod-jazz');
      await _tap(t, 'music-open-folder');
      expect(f.calls, ['open list', 'open folder macleod-jazz']);
    });

    testWidgets('by genre (All and the list\'s genres in order) and the search; Esc gives the keys back', (t) async {
      final (h, _, c) = await _pump(t);
      expect(find.byKey(const Key('music-genre-all')), findsOneWidget);
      final genres = [for (final g in c.list.genres) g];
      expect(genres, ['ambient', 'classical', 'piano', 'jazz', 'world', 'electronic_calm']);
      expect(find.text('Calm electronic'), findsOneWidget);
      await _tap(t, 'music-genre-ambient');
      expect(_shownEntries(t), ['macleod-ambient', 'licensed-stream']);
      await _tap(t, 'music-genre-piano');
      expect(_shownEntries(t), ['ishizaka-goldberg', 'ishizaka-wtc1']);
      await _tap(t, 'music-genre-all');
      await t.tap(find.byKey(const Key('music-search')));
      await t.enterText(find.byKey(const Key('music-search')), 'kevin jazz');
      await t.pumpAndSettle();
      expect(_shownEntries(t), ['macleod-jazz']);
      // While the cursor is in the field, B is a letter, not BLACKOUT; Esc gives the keys back.
      await _key(t, LogicalKeyboardKey.keyB);
      expect(h.commands.performed, isEmpty);
      await _key(t, LogicalKeyboardKey.escape);
      expect(_typing(), isFalse);
      await _key(t, LogicalKeyboardKey.keyB);
      await _key(t, LogicalKeyboardKey.keyB);
      expect(h.commands.performed, [PlayerAction.blackout]);
      await t.enterText(find.byKey(const Key('music-search')), 'nothing like this');
      await t.pumpAndSettle();
      expect(find.byKey(const Key('music-empty')), findsOneWidget);
    });

    testWidgets('a film loaded takes the cursor out of the search field', (t) async {
      final (h, _, _) = await _pump(t);
      await t.tap(find.byKey(const Key('music-search')));
      await t.pump();
      expect(_typing(), isTrue);
      h.states.add(playingState());
      await t.pumpAndSettle();
      expect(_typing(), isFalse);
    });

    testWidgets('the list file\'s problems: the entry without a licence is left out, and why', (t) async {
      await _pump(t, music: FakeMusic(list: _withStream(brokenEntry: true)));
      expect(_shownEntries(t), isNot(contains('nolicence')));
      await t.ensureVisible(find.byKey(const Key('music-problems')));
      expect(find.textContaining('1 entry left out: Entry 8 (nolicence) has no "licence"'), findsOneWidget);
    });

    testWidgets('Test: a stream answers, a folder not filled yet says so', (t) async {
      final (_, f, _) = await _pump(t);
      await _tap(t, 'music-test-licensed-stream');
      await _tap(t, 'music-test-macleod-jazz');
      expect(f.calls, ['test licensed-stream', 'test macleod-jazz']);
      expect(find.text('Ambient · Radio stream · answers: audio/mpeg, 128 kbit/s'), findsOneWidget);
      expect(find.textContaining(r'Jazz · Folder · The folder has no music files yet'), findsOneWidget);
    });
  });

  group('playing', () {
    testWidgets('in the hall: the line at the top, the header, the bottom bar; Stop', (t) async {
      final (_, f, _) = await _pump(t);
      await _tap(t, 'music-play-macleod-jazz');
      expect(f.calls, ['play hall macleod-jazz 60']);
      expect(find.text('IN THE HALL: Kevin MacLeod: jazz (incompetech.com) · 01 Night · 60 %'), findsOneWidget);
      expect(find.byKey(const Key('music-on')), findsOneWidget);
      expect(find.text('HALL'), findsOneWidget);
      expect(find.byKey(const Key('music-chip')), findsOneWidget);
      expect(find.text('MUSIC IN THE HALL: Kevin MacLeod: jazz (incompetech.com)'), findsOneWidget);
      expect(find.byKey(const Key('lock')), findsNothing);
      await _tap(t, 'music-stop-hall');
      expect(f.calls.last, 'stop hall');
      expect(find.byKey(const Key('music-chip')), findsNothing);
      expect(find.byKey(const Key('music-nothing')), findsOneWidget);
    });

    testWidgets('on the laptop: its output named, its line; the level applies when let go', (t) async {
      final (_, f, _) = await _pump(t);
      await _tap(t, 'toggle-MusicTarget.laptop');
      expect(find.text('Laptop: Headphones (Realtek)'), findsOneWidget);
      await t.drag(find.byKey(const Key('music-level')), const Offset(-60, 0));
      await t.pumpAndSettle();
      final vol = f.calls.lastWhere((c) => c.startsWith('volume laptop'));
      final level = int.parse(vol.split(' ').last);
      expect(level, lessThan(60));
      expect(find.text('$level %'), findsWidgets);
      await _tap(t, 'music-play-licensed-stream');
      expect(f.calls.last, 'play laptop licensed-stream $level');
      expect(find.textContaining('ON THE LAPTOP: Licensed lounge stream · $level %'), findsOneWidget);
      expect(find.byKey(const Key('music-chip')), findsNothing, reason: 'not in the hall');
      await _tap(t, 'music-stop-laptop');
      expect(f.calls.last, 'stop laptop');
    });

    testWidgets('never over a film: refused with the reason, the buttons greyed (the laptop too while it plays)', (t) async {
      final (_, f, _) = await _pump(t, state: playingState());
      expect(_enabled(t, 'music-play-macleod-jazz'), isFalse);
      expect(find.textContaining('OUTPUT LOCKED: a film is loaded'), findsOneWidget);
      await _tap(t, 'toggle-MusicTarget.laptop');
      expect(_enabled(t, 'music-play-macleod-jazz'), isFalse);
      expect(find.text('A film is playing: the music waits until it has ended (on the laptop too).'), findsOneWidget);
      expect(f.calls, isEmpty);
    });

    testWidgets('a silent run says the hall hears nothing; no laptop output says so', (t) async {
      await _pump(t, music: FakeMusic(toCard: false, output: null));
      expect(find.byKey(const Key('music-no-card')), findsOneWidget);
      await _tap(t, 'toggle-MusicTarget.laptop');
      expect(find.byKey(const Key('music-laptop-output')), findsOneWidget);
      expect(find.textContaining('No laptop output apart from Inclusia\'s card'), findsOneWidget);
    });

    testWidgets('a dropped stream and its fallback are said on the line', (t) async {
      final (h, f, c) = await _pump(t);
      final st = c.list.byId('licensed-stream')!;
      final fb = c.list.byId('macleod-ambient')!;
      h.states.add(f._withMusic(MusicView(
          target: MusicTarget.hall, cue: FakeMusic.cueOf(st), track: st.location, volume: 60, status: MusicStatus.reconnecting)));
      await t.pumpAndSettle();
      expect(find.textContaining('the stream dropped: asking again'), findsOneWidget);
      h.states.add(f._withMusic(MusicView(
          target: MusicTarget.hall, cue: FakeMusic.cueOf(fb), track: r'C:\music\01 Night.mp3', volume: 60, status: MusicStatus.fallback, from: FakeMusic.cueOf(st))));
      await t.pumpAndSettle();
      expect(find.textContaining('the stream Licensed lounge stream dropped: its fallback plays'), findsOneWidget);
    });
  });

  group('words and keys', () {
    testWidgets('Narrator: each entry reads its whole story (licence, credit, source); the buttons say where it plays', (t) async {
      final sem = t.ensureSemantics();
      await _pump(t);
      expect(find.bySemanticsLabel(RegExp(r'^Kevin MacLeod: jazz \(incompetech\.com\)\. Jazz\. Folder\. not tested\. Licence: Creative Commons: By Attribution 4\.0')),
          findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'Credit: Music: Kevin MacLeod \(incompetech\.com\)')), findsWidgets);
      expect(find.bySemanticsLabel('Play Kevin MacLeod: jazz (incompetech.com) in the hall'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'^Has Kevin MacLeod: jazz \(incompetech\.com\) music to play\?')), findsOneWidget);
      sem.dispose();
    });

    testWidgets('the F1 sheet has Ctrl+Shift+R', (t) async {
      await _pump(t, open: false);
      await _key(t, LogicalKeyboardKey.f1);
      expect(find.text('Ctrl+Shift+R'), findsOneWidget);
    });

    testWidgets('in Greek', (t) async {
      await _pump(t, language: LanguageChoice.el);
      expect(find.text('ΡΑΔΙΟΦΩΝΟ / ΜΟΥΣΙΚΗ'), findsOneWidget);
      expect(find.text('Όλα'), findsOneWidget);
      expect(find.text('Κλασική'), findsOneWidget);
      expect(find.text('Ήρεμη ηλεκτρονική'), findsOneWidget);
      expect(find.text('Αίθουσα'), findsOneWidget);
      expect(find.text('Φορητός'), findsOneWidget);
      expect(find.byKey(const Key('music-nothing')), findsOneWidget);
      expect(find.textContaining('Δεν παίζει τίποτα'), findsOneWidget);
    });

    test('the show log\'s words for the music, in both languages', () {
      const en = AppStrings(), el = AppStringsEl();
      final on = {'type': 'music', 'on': true, 'target': 'hall', 'name': 'Jazz'};
      expect(en.logLine(on).$1, 'Music: Jazz');
      expect(el.logLine(on).$1, 'Μουσική: Jazz');
      final off = {'type': 'music', 'on': false, 'target': 'laptop', 'name': 'Jazz', 'how': 'film'};
      expect(en.logLine(off).$1, 'Music (laptop) off (film)');
      expect(el.logLine(off).$1, 'Τέλος της μουσικής (φορητός) (film)');
      final rec = {'type': 'music', 'event': 'reconnect', 'target': 'hall', 'name': 'Radio', 'attempt': 2};
      expect(en.logLine(rec).$1, 'Music: Radio dropped, asked again (2)');
      expect(en.logLine(rec).$2.name, 'warning');
      expect(en.logLine({'type': 'music', 'event': 'fallback', 'from_name': 'Radio', 'name': 'Jazz'}).$1, 'Music: Radio did not come back, Jazz plays instead');
      expect(el.logLine({'type': 'music', 'event': 'reconnected', 'name': 'Radio'}).$1, 'Μουσική: η Radio επέστρεψε');
    });
  });

  group('goldens', () {
    testWidgets('music_panel: Setup at 1920 x 1080, jazz in the hall, the stream tested', (t) async {
      final (_, _, _) = await _pump(t);
      await _tap(t, 'music-test-licensed-stream');
      await _tap(t, 'music-play-macleod-jazz');
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/music_panel.png'));
    });

    testWidgets('el_music_panel: Show at 1920 x 1080, the classical genre, in Greek', (t) async {
      final (_, _, _) = await _pump(t, layout: NamedLayout.show, language: LanguageChoice.el);
      await _tap(t, 'music-genre-classical');
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/el_music_panel.png'));
    });

    testWidgets('music_panel_1366: Show at 1366 x 768, the panel opened', (t) async {
      final (_, _, _) = await _pump(t, layout: NamedLayout.show, size: const Size(1366, 768));
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/music_panel_1366.png'));
    });
  });
}
