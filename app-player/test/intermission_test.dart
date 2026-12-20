// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.14.0 (P11c, the design notes of the player "Version 0.14.0 (P11c)"): SPLIT HERE in the source viewer
/// (Ctrl+B: the strip with SMART CUT's choices, each shown in the picture; Enter: the dialog; Ctrl+S:
/// the split; Ctrl+Z: undone), never on the projector's film; the playlist with the parts and the
/// intermission; JOIN PARTS; the item editor's offer for every part; the intermission's editor;
/// the intermission card (a minute more, ending it early asks); INTERMISSION NOW (Ctrl+I asks
/// first). Goldens in English and Greek at 1920 x 1080: the split dialog, the list with the parts
/// and the running intermission, and the intermission slide as the projector shows it.
library;

import 'dart:ui' as ui;

import 'package:ecoframes_show_player/src/features/holding/glyph_source.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ecoframes_show_player/src/features/editor/inspector_switch.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

Future<void> _key(WidgetTester t, LogicalKeyboardKey k, {LogicalKeyboardKey? mod}) async {
  if (mod != null) await t.sendKeyDownEvent(mod);
  await t.sendKeyEvent(k);
  if (mod != null) await t.sendKeyUpEvent(mod);
  await t.pump();
}

// (0.56.8: a row's line is rich text when its words are a button)
String _text(WidgetTester t, String key) {
  final w = t.widget<Text>(find.byKey(Key(key)));
  return w.data ?? w.textSpan!.toPlainText();
}

/// SMART CUT's finds around a cut near [at] s.
CutAnalysis _cutsNear(double at) => CutAnalysis(candidates: [
      CutCandidate(kind: CutKind.sceneQuiet, cutS: at + 1.5, offsetS: 1.5, score: 34, levelDb: -48),
      CutCandidate(kind: CutKind.quiet, cutS: at - 3.0, offsetS: -3.0, levelDb: -52),
    ]);

final _cuts = _cutsNear(3000);

/// demoShow with "The River Remembers" split at 50:00 with an intermission (as SPLIT HERE makes it).
Show splitShow({String lang = 'en'}) {
  final ed = FakeEditor(demoShow);
  ed.apply(SplitItem('main', cutS: 3000, rate: FrameRate.fps24, lang: lang));
  return ed.show;
}

PlayerState _state(Show show, {int selected = 1, IntermissionView? intermission, Output output = Output.holding}) => PlayerState(
      engine: readyEngine,
      show: show,
      showPath: r'D:\shows\day1.show.json',
      output: output,
      selected: selected,
      lastPlayed: 2,
      lead: computeLead(show.sync),
      intermission: intermission,
    );

IntermissionView _running({bool due = false, bool prepared = false}) {
  final now = fixedClock();
  return IntermissionView(
    title: 'Intermission',
    startedUtc: now.subtract(const Duration(minutes: 2, seconds: 26)),
    endsUtc: due ? now : now.add(const Duration(minutes: 12, seconds: 34)),
    nowUtc: now,
    lengthS: 900,
    itemIndex: 2,
    itemId: 'main-intermission',
    nextIndex: 3,
    nextTitle: 'The River Remembers - Part 2/2',
    prepared: prepared,
  );
}

void main() {
  // 0.50.0 (P16): the Inspector as drawn is on by default; these tests keep the 0.48.0 editor (its fallback)
  setUp(() => inspectorAsDrawn = false);
  tearDown(() => inspectorAsDrawn = true);

  testWidgets('Ctrl+B: the strip with SMART CUT, a choice shown in the picture, Enter, the dialog, the split; Ctrl+Z undoes it',
      (t) async {
    final ed = FakeEditor(demoShow)..cuts = _cuts;
    final h = await pumpScreen(t, idleState(), size: const Size(1920, 1080), layout: NamedLayout.setup, editor: ed);
    h.source.findCuts = ed.findCuts;
    await _key(t, LogicalKeyboardKey.keyT);
    h.sourceEngine.at(3000.2);
    await t.pump();
    await _key(t, LogicalKeyboardKey.keyB, mod: LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('split-strip')), findsOneWidget);
    // The frame on screen at 3000.2 s (24 fps: frame 72004) is the last of part 1: the cut is where 72005 starts.
    expect(ed.cutsAsked.single.$2, closeTo(72005 / 24, 0.001));
    expect(_text(t, 'smart-cut-status'), contains('SMART CUT found 2 better places'));
    expect(find.text('Scene change, quiet +1.5 s, -48 dB'), findsOneWidget);
    await t.tap(find.byKey(const Key('cut-0')));
    await t.pump();
    // The picture shows the last frame before the chosen cut.
    expect(h.sourceEngine.seeks.last.$1, closeTo(3001.5 - 1 / 24, 0.001));
    await _key(t, LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('split-cut')), findsOneWidget);
    expect(t.widget<TextField>(find.byKey(const Key('split-title1'))).controller!.text, 'The River Remembers - Part 1/2');
    await t.tap(find.byKey(const Key('editor-save')));
    await t.pumpAndSettle();
    final split = ed.applied.whereType<SplitItem>().single;
    expect(split.cutS, 3001.5);
    expect(split.overlapS, 5);
    expect(split.fadeOutS, 2);
    expect(split.intermission!.config.lengthS, 900);
    expect([for (final i in ed.show.items) i.id], ['opening', 'main', 'main-intermission', 'main-part2', 's1', 's2', 'close']);
    expect(find.text('The River Remembers - Part 1/2'), findsWidgets);
    expect(find.byKey(const Key('part-main-part2')), findsOneWidget);
    expect(find.byKey(const Key('split-strip')), findsNothing);
    expect(_text(t, 'message'), contains('two parts with an intermission of 15 min'));
    // Ctrl+Z: one film again, exactly.
    await _key(t, LogicalKeyboardKey.keyZ, mod: LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    expect(ed.applied.last, isA<RestoreItems>());
    expect([for (final i in ed.show.items) i.id], [for (final i in demoShow.items) i.id]);
    expect(ed.show.items[1].outS, isNull);
  });

  testWidgets('Esc cancels the split; never on the projector\'s film while it plays; Ctrl+B with no film in the source viewer', (t) async {
    final ed = FakeEditor(demoShow);
    final playing = PlayerState(
      engine: readyEngine,
      show: demoShow,
      showPath: r'D:\shows\day1.show.json',
      output: Output.film,
      itemIndex: 1,
      selected: 1,
      paused: false,
      started: true,
      position: 1200,
      duration: 5760,
      rate: FrameRate.fps24,
      lead: computeLead(demoShow.sync),
    );
    final h = await pumpScreen(t, playing, size: const Size(1920, 1080), layout: NamedLayout.setup, editor: ed);
    await _key(t, LogicalKeyboardKey.keyB, mod: LogicalKeyboardKey.controlLeft);
    expect(_text(t, 'message'), contains('SPLIT HERE works in the source viewer'));
    await _key(t, LogicalKeyboardKey.keyT); // the selection: the film that plays
    h.sourceEngine.at(2000);
    await _key(t, LogicalKeyboardKey.keyB, mod: LogicalKeyboardKey.controlLeft);
    expect(find.byKey(const Key('split-strip')), findsNothing);
    expect(_text(t, 'source-message'), contains('it cannot be split now'));
    // Another film: the strip; Esc cancels it.
    h.playback.commands.select(2);
    await h.source.openItem(2);
    h.sourceEngine.at(600);
    await t.pump();
    await _key(t, LogicalKeyboardKey.keyB, mod: LogicalKeyboardKey.controlLeft);
    expect(find.byKey(const Key('split-strip')), findsOneWidget);
    await _key(t, LogicalKeyboardKey.escape);
    expect(find.byKey(const Key('split-strip')), findsNothing);
    expect(ed.applied, isEmpty);
  });

  testWidgets('the playlist: the parts linked, the intermission\'s row; Join parts makes one film again; E on the intermission',
      (t) async {
    final ed = FakeEditor(splitShow());
    final h = await pumpScreen(t, _state(ed.show), size: const Size(1920, 1080), editor: ed);
    expect(_text(t, 'part-main'), '1/2');
    expect(_text(t, 'row-line-main-intermission'), '15 min, then GO');
    expect(find.byKey(const Key('poster-main-intermission')), findsOneWidget);
    // (0.28.0: no Join button above the playlist; Ctrl+J, or Edit film > Intermission > Join)
    await _key(t, LogicalKeyboardKey.keyJ, mod: LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    expect(ed.applied.last, isA<JoinParts>());
    expect([for (final i in ed.show.items) i.id], [for (final i in demoShow.items) i.id]);
    expect(_text(t, 'message'), contains('one film again'));
    await _key(t, LogicalKeyboardKey.keyZ, mod: LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    expect(ed.show.items[2].isIntermission, isTrue, reason: 'Ctrl+Z: split again');
    // The intermission's own editor.
    h.playback.commands.select(2);
    await h.push(t, _state(ed.show, selected: 2));
    await _key(t, LogicalKeyboardKey.keyE);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('intermission-minutes')), findsOneWidget);
    await t.enterText(find.byKey(const Key('intermission-minutes')), '20');
    await t.tap(find.text('Starts by itself'));
    await t.pump();
    await t.tap(find.byKey(const Key('editor-save')));
    await t.pumpAndSettle();
    final e = ed.applied.last as EditItem;
    expect(e.id, 'main-intermission');
    expect(e.changes['intermission'], {'length_s': 1200, 'end': 'auto', 'music': null, 'music_volume': 70});
    expect(ed.show.items[2].intermission!.end, IntermissionEnd.auto);
  });

  testWidgets('Ctrl+Shift+I adds an intermission after the selection; the editor offers a sound change for every part', (t) async {
    final ed = FakeEditor(splitShow());
    final h = await pumpScreen(t, _state(ed.show, selected: 1), size: const Size(1920, 1080), editor: ed);
    await _key(t, LogicalKeyboardKey.keyE);
    await t.pumpAndSettle();
    // 0.28.0 (P11t): the parts in Edit film > Intermission (with Join), the track in Sound.
    await t.tap(find.byKey(const Key('edit-film-group-intermission')));
    await t.pumpAndSettle();
    expect(_text(t, 'edit-part-info'), contains('Part 1 of 2 of "The River Remembers"'));
    expect(find.byKey(const Key('edit-join-next')), findsOneWidget);
    await t.tap(find.byKey(const Key('edit-film-group-sound')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('edit-aid')), '2');
    await t.tap(find.byKey(const Key('edit-film-save')));
    await t.pumpAndSettle();
    expect(find.text('Every part'), findsOneWidget);
    // 0.17.0: the key in the button's tooltip, not on it.
    expect(find.byTooltip('Every part (Enter)'), findsOneWidget);
    await t.tap(find.byKey(const Key('ask-yes')));
    await t.pumpAndSettle();
    final edits = ed.applied.whereType<EditItem>().toList();
    expect([for (final e in edits) (e.id, e.changes['aid'])], [('main', 2), ('main-part2', 2)]);
    expect(_text(t, 'message'), 'Saved in the show file, for all 2 parts.');
    h.playback.commands.select(5);
    await h.push(t, _state(ed.show, selected: 5));
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyI);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    expect(ed.applied.last, isA<AddIntermission>());
    expect(ed.show.items[6].isIntermission, isTrue);
  });

  testWidgets('the intermission card: back at, time left, a minute more (Ctrl+Up), ending it early asks', (t) async {
    final show = splitShow();
    final h = await pumpScreen(t, _state(show, selected: 2, intermission: _running()), size: const Size(1920, 1080));
    expect(_text(t, 'intermission-back-at'), 'Back at 21:59');
    expect(_text(t, 'intermission-left'), '12:34');
    expect(_text(t, 'projector-state'), 'INTERMISSION');
    expect(_text(t, 'intermission-next'), 'Next: The River Remembers - Part 2/2');
    await _key(t, LogicalKeyboardKey.arrowUp, mod: LogicalKeyboardKey.controlLeft);
    expect(h.commands.intermissionMoves, [const Duration(minutes: 1)]);
    await t.tap(find.byKey(const Key('intermission-plus5')));
    expect(h.commands.intermissionMoves.last, const Duration(minutes: 5));
    await _key(t, LogicalKeyboardKey.space);
    await t.pumpAndSettle();
    expect(find.text('End the intermission now?'), findsOneWidget);
    await t.tap(find.byKey(const Key('ask-no')));
    await t.pumpAndSettle();
    expect(h.commands.performed, isNot(contains(PlayerAction.playPause)));
    await h.push(t, _state(show, selected: 2, intermission: _running(due: true, prepared: true), output: Output.film));
    expect(_text(t, 'intermission-due'), 'Its time has come: GO (Space) starts The River Remembers - Part 2/2.');
    await _key(t, LogicalKeyboardKey.space);
    await t.pumpAndSettle();
    expect(h.commands.performed.last, PlayerAction.playPause, reason: 'its time came: GO at once');
  });

  testWidgets('INTERMISSION NOW: Ctrl+I asks how long; Enter says yes', (t) async {
    final st = PlayerState(
      engine: readyEngine,
      show: demoShow,
      showPath: r'D:\shows\day1.show.json',
      output: Output.film,
      itemIndex: 1,
      selected: 1,
      paused: false,
      started: true,
      position: 1200,
      duration: 5760,
      rate: FrameRate.fps24,
      lead: computeLead(demoShow.sync),
    );
    final h = await pumpScreen(t, st, size: const Size(1920, 1080));
    expect(find.text('Intermission now'), findsOneWidget);
    await _key(t, LogicalKeyboardKey.keyI, mod: LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    expect(find.text('Intermission now?'), findsOneWidget);
    await t.enterText(find.byKey(const Key('intermission-minutes')), '10');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(h.commands.intermissionsNow, [(600, IntermissionEnd.go)]);
  });

  group('goldens', () {
    for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
      testWidgets('${prefix}the split dialog over the source viewer with SMART CUT\'s choice', (t) async {
        final ed = FakeEditor(demoShow)..cuts = _cutsNear(1000);
        final h = await pumpScreen(t, playingState(),
            size: const Size(1920, 1080), editor: ed, workspace: testWorkspace(layout: NamedLayout.setup, language: lang));
        h.source.findCuts = ed.findCuts;
        h.playback.commands.select(2);
        await h.source.openItem(2);
        h.sourceEngine.at(1000.2);
        await t.pump();
        await _key(t, LogicalKeyboardKey.keyB, mod: LogicalKeyboardKey.controlLeft);
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('cut-0')));
        await t.pumpAndSettle();
        expect(h.source.split!.choice, 0);
        expect(find.textContaining('00:16:41:11'), findsWidgets, reason: 'the strip shows the chosen cut');
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${prefix}split_strip.png'));
        await _key(t, LogicalKeyboardKey.enter);
        await t.pumpAndSettle();
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${prefix}split_dialog.png'));
      }, tags: ['golden']);

      testWidgets('${prefix}the playlist with the parts and the intermission running', (t) async {
        final show = splitShow(lang: lang == LanguageChoice.el ? 'el' : 'en');
        await pumpScreen(t, _state(show, selected: 2, intermission: _running(prepared: true), output: Output.holding),
            size: const Size(1920, 1080), editor: FakeEditor(show), workspace: testWorkspace(layout: NamedLayout.show, language: lang));
        await t.pumpAndSettle();
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${prefix}intermission_running.png'));
      }, tags: ['golden']);
    }

    testWidgets('the intermission slide as the projector shows it (Greek and English at once), with mpv\'s countdown', (t) async {
      await loadFonts();
      t.view.physicalSize = const Size(1920, 1080);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final r = SoftIntermissionRenderer(FlutterGlyphSource());
      final png = await t.runAsync(() => r.render(const IntermissionSlideContent(nextTitle: 'Το ποτάμι θυμάται - Μέρος 2/2')));
      final image = await t.runAsync(() async {
        final codec = await ui.instantiateImageCodec(png!);
        return (await codec.getNextFrame()).image;
      });
      final v = _running();
      await t.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(children: [
          Positioned.fill(child: RawImage(image: image)),
          // mpv's OSD (engine/intermission.dart countdownOverlay): the "Back at" line at 43 % of the
          // height, the countdown at 60 %, centred; drawn here with the app's font.
          Positioned(
            left: 0,
            right: 0,
            top: 1080 * 0.43 - 30,
            child: Text('Επιστρέφουμε στις ${v.backAt}  ·  Back at ${v.backAt}',
                textAlign: TextAlign.center, style: const TextStyle(fontFamily: 'NotoSans', fontSize: 49, color: Color(0xFFDCE6F7))),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 1080 * 0.60 - 95,
            child: Text(v.remainingText,
                textAlign: TextAlign.center, style: const TextStyle(fontFamily: 'NotoSans', fontSize: 162, color: Color(0xFFF2F0EA))),
          ),
        ]),
      ));
      await expectLater(find.byType(Stack), matchesGoldenFile('goldens/intermission_slide.png'));
      image!.dispose();
    }, tags: ['golden']);
  });
}
