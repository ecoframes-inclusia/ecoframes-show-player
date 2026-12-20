// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:ecoframes_show_player/src/ui/buttons.dart' show SkinButton, SmallActionButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

void main() {
  testWidgets('the loaded film\'s two tracks: file, offset, on/off', (t) async {
    await pumpScreen(t, subtitledState());
    expect(find.byKey(const Key('subtitles')), findsOneWidget);
    expect(find.text('SUBTITLES'), findsOneWidget);
    expect(t.widget<Text>(find.byKey(const Key('sub-file-bottom'))).data, 'river.el.srt');
    expect(t.widget<Text>(find.byKey(const Key('sub-delay-bottom'))).data, '+0.20 s');
    // 0.49.0 (item 31, fix 8): the On/off toggle alone says the state (filled when on), no ON/OFF chip beside it
    expect(t.widget<SmallActionButton>(find.byKey(const Key('sub-on-bottom'))).selected, isTrue);
    expect(t.widget<Text>(find.byKey(const Key('sub-file-top'))).data, 'river.en.srt');
    expect(t.widget<Text>(find.byKey(const Key('sub-delay-top'))).data, '-0.10 s');
    expect(t.widget<SmallActionButton>(find.byKey(const Key('sub-on-top'))).selected, isFalse);
  });

  testWidgets('keys: [ ] S for the bottom track, Shift+[ Shift+] Shift+S for the top one; never asks', (t) async {
    final h = await pumpScreen(t, subtitledState());
    await t.sendKeyEvent(LogicalKeyboardKey.bracketLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.bracketRight);
    await t.sendKeyEvent(LogicalKeyboardKey.keyS);
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.bracketLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.bracketRight);
    await t.sendKeyEvent(LogicalKeyboardKey.keyS);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.pump();
    expect(h.commands.performed, [
      PlayerAction.subBottomEarlier,
      PlayerAction.subBottomLater,
      PlayerAction.subBottomToggle,
      PlayerAction.subTopEarlier,
      PlayerAction.subTopLater,
      PlayerAction.subTopToggle,
    ]);
    expect(find.byType(AlertDialog), findsNothing, reason: 'the film plays on: nothing to confirm');
  });

  testWidgets('the buttons do the same', (t) async {
    final h = await pumpScreen(t, subtitledState());
    await t.tap(find.textContaining('Later').first);
    await t.tap(find.textContaining('On/off').last);
    await t.pump();
    expect(h.commands.performed, [PlayerAction.subBottomLater, PlayerAction.subTopToggle]);
  });

  testWidgets('no subtitles, or no film: no subtitle row; one track only: the other says so', (t) async {
    await pumpScreen(t, playingState());
    expect(find.byKey(const Key('subtitles')), findsNothing);
    final h = await pumpScreen(t, idleState());
    expect(find.byKey(const Key('subtitles')), findsNothing);
    final one = subtitledState(top: SubTrack.none);
    await h.push(t, one);
    expect(t.widget<Text>(find.byKey(const Key('sub-file-top'))).data, 'no track');
    expect(find.byKey(const Key('sub-delay-top')), findsNothing);
  });

  // P10: the film's own tracks.
  PlayerState filmTracks({SubTrack bottom = SubTrack.none, SubTrack top = SubTrack.none, Map<SubRole, int> ids = const {}}) {
    final p = playingState();
    const tracks = [
      FilmSubTrack(id: 1, index: 0, lang: 'ell', title: 'Ελληνικά', codec: 'subrip'),
      FilmSubTrack(id: 2, index: 1, lang: 'eng', codec: 'hdmv_pgs_subtitle'),
      FilmSubTrack(id: 3, index: 2, lang: 'fra', codec: 'subrip', forced: true),
    ];
    return PlayerState(
      engine: p.engine,
      show: p.show.withItem(1, p.show.items[1].copyWith(subBottom: bottom, subTop: top)),
      output: Output.film,
      itemIndex: 1,
      selected: 1,
      paused: false,
      lead: p.lead,
      subsLoaded: ids.keys.toSet(),
      subIds: ids,
      filmSubs: tracks,
    );
  }

  testWidgets('film tracks: chosen ones by place, language and kind; one gone from the film says so', (t) async {
    final h = await pumpScreen(
        t,
        filmTracks(
          bottom: const SubTrack(embedded: EmbeddedSub(index: 0, lang: 'ell', title: 'Ελληνικά'), delayS: 0.1),
          top: const SubTrack(embedded: EmbeddedSub(index: 1, lang: 'eng')),
          ids: {SubRole.bottom: 1, SubRole.top: 2},
        ));
    expect(t.widget<Text>(find.byKey(const Key('sub-file-bottom'))).data, 'film #1 ell "Ελληνικά" (text)');
    expect(t.widget<Text>(find.byKey(const Key('sub-file-top'))).data, 'film #2 eng (picture)');
    expect(t.widget<Text>(find.byKey(const Key('sub-delay-bottom'))).data, '+0.10 s');
    await h.push(t, filmTracks(bottom: const SubTrack(embedded: EmbeddedSub(index: 7, lang: 'tur'))));
    expect(t.widget<Text>(find.byKey(const Key('sub-file-bottom'))).data, 'film track not found');
  });

  testWidgets("no choice: the track mpv chose by itself, with its buttons (S hides it)", (t) async {
    final h = await pumpScreen(t, filmTracks(ids: {SubRole.bottom: 3}));
    expect(t.widget<Text>(find.byKey(const Key('sub-file-bottom'))).data, "film's own #3 fra (text, forced)");
    expect(t.widget<Text>(find.byKey(const Key('sub-file-top'))).data, 'no track');
    await t.sendKeyEvent(LogicalKeyboardKey.keyS);
    await t.pump();
    expect(h.commands.performed, [PlayerAction.subBottomToggle]);
  });

  testWidgets('a refusal (no such track) is shown under the transport', (t) async {
    final h = await pumpScreen(t, subtitledState(top: SubTrack.none));
    h.commands.refuse = 'The River Remembers has no top subtitles.';
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.bracketRight);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.pump();
    expect(find.text('The River Remembers has no top subtitles.'), findsOneWidget);
  });

  // 0.57.0 (B): Higher, Lower and Colour next to Earlier / Later
  SkinButton look(WidgetTester t, String key, SubRole r) => t.widget<SkinButton>(find.byKey(Key('sub-$key-${r.name}')));

  testWidgets("0.57.0 G: Higher / Lower, Bigger / Smaller and Colour: one item edit of the film's own look each, said in the "
      'status line; the show\'s look stays', (t) async {
    final st = subtitledState(top: const SubTrack(file: 1));
    final ed = FakeEditor(st.show);
    await pumpScreen(t, st, editor: ed);
    final id = st.item!.id;
    // the item edit of [r]'s track: its own look (only the changed keys); the rest of the track as it was
    Map<String, Object?> own(SubRole r) {
      final e = ed.applied.last as EditItem;
      expect(e.id, id);
      expect(e.changes.keys, [r.json]);
      return ((e.changes[r.json]! as Map)['style']! as Map).cast<String, Object?>();
    }

    SubStyle seen(SubRole r) => ed.show.lookOf(ed.show.items.firstWhere((it) => it.id == id), r);
    for (final r in SubRole.values) {
      for (final b in ['higher', 'lower', 'colour']) {
        expect(look(t, b, r).onPressed, isNotNull, reason: '$b ${r.name}');
      }
    }
    expect(look(t, 'lower', SubRole.top).tooltip, contains('Top subtitles lower on the picture'));
    expect(look(t, 'colour', SubRole.top).tooltip, contains('yellow. Click for light blue'));
    await t.tap(find.byKey(const Key('sub-lower-top')));
    await t.pumpAndSettle();
    expect(own(SubRole.top), {'margin': 80});
    expect(seen(SubRole.top).margin, 80, reason: 'the top line 30 px further from the top edge, on this film');
    expect(ed.show.subtitleStyle, const SubtitleStyles(), reason: "the show's look (the other films') stays");
    expect(find.text('Top subtitles: lower (saved in the show file).'), findsOneWidget);
    await t.tap(find.byKey(const Key('sub-higher-bottom')));
    await t.pumpAndSettle();
    expect(own(SubRole.bottom), {'margin': 80});
    await t.tap(find.byKey(const Key('sub-colour-bottom')));
    await t.pumpAndSettle();
    // (each edit keeps the film's own keys set before: the margin of the click above stays)
    expect(own(SubRole.bottom), {'margin': 80, 'color': '#FFE38A'});
    expect(find.text('Bottom subtitles: yellow (saved in the show file).'), findsOneWidget);
    // 0.57.0 (B2): the letters' size, 4 px a step
    expect(look(t, 'bigger', SubRole.top).tooltip, contains('now 46 px of 1080'));
    await t.tap(find.byKey(const Key('sub-bigger-top')));
    await t.pumpAndSettle();
    expect(own(SubRole.top), {'margin': 80, 'size': 50});
    expect(seen(SubRole.top).size, 50);
    await t.tap(find.byKey(const Key('sub-smaller-bottom')));
    await t.pumpAndSettle();
    expect(own(SubRole.bottom), {'margin': 80, 'color': '#FFE38A', 'size': 50});
    expect(find.text('Bottom subtitles: smaller (saved in the show file).'), findsOneWidget);
    expect(ed.applied, hasLength(5));
    expect(ed.applied.whereType<EditSettings>(), isEmpty, reason: 'never the show-wide subtitle_style');
  });

  testWidgets("0.57.0 G: the panel shows the film's own look over the show's", (t) async {
    final p = subtitledState(top: const SubTrack(file: 1, style: SubLook(size: 70, color: '#A9C4EE')));
    await pumpScreen(t, p);
    expect(look(t, 'bigger', SubRole.top).tooltip, contains('now 70 px of 1080'));
    expect(look(t, 'colour', SubRole.top).tooltip, contains('light blue. Click for green'));
    expect(look(t, 'bigger', SubRole.bottom).tooltip, contains('now 54 px of 1080'), reason: "the bottom: the show's look");
  });

  testWidgets("0.57.0 a film's own track at the top: Higher and Lower move it; Colour off and says why", (t) async {
    final st = filmTracks(
      bottom: const SubTrack(embedded: EmbeddedSub(index: 0, lang: 'ell', title: 'Ελληνικά')),
      top: const SubTrack(embedded: EmbeddedSub(index: 2, lang: 'fra')),
      ids: {SubRole.bottom: 1, SubRole.top: 3},
    );
    await pumpScreen(t, st);
    expect(look(t, 'lower', SubRole.top).onPressed, isNotNull);
    expect(look(t, 'colour', SubRole.top).onPressed, isNull);
    expect(look(t, 'colour', SubRole.top).tooltip, contains("drawn in the bottom line's colour"));
    expect(look(t, 'bigger', SubRole.top).onPressed, isNull);
    expect(look(t, 'smaller', SubRole.top).tooltip, contains("drawn in the bottom line's size"));
    expect(look(t, 'bigger', SubRole.bottom).onPressed, isNotNull);
    expect(look(t, 'colour', SubRole.bottom).onPressed, isNotNull, reason: 'a text track at the bottom: the text options');
  });

  testWidgets('0.57.0 a picture-based track, or the track mpv chose by itself: the look cannot change, the tooltip says why',
      (t) async {
    final h = await pumpScreen(
        t, filmTracks(bottom: const SubTrack(embedded: EmbeddedSub(index: 1, lang: 'eng')), ids: {SubRole.bottom: 2}));
    for (final b in ['higher', 'lower', 'bigger', 'smaller', 'colour']) {
      expect(look(t, b, SubRole.bottom).onPressed, isNull);
      expect(look(t, b, SubRole.bottom).tooltip, contains('picture-based'));
    }
    await h.push(t, filmTracks(ids: {SubRole.bottom: 3}));
    expect(look(t, 'higher', SubRole.bottom).onPressed, isNull);
    expect(look(t, 'higher', SubRole.bottom).tooltip, contains('Inspector (E)'));
    expect(find.byKey(const Key('sub-higher-top')), findsNothing, reason: 'no top track: no buttons');
  });

  testWidgets('0.57.0 at the end of the range the button is off', (t) async {
    final p = subtitledState(top: const SubTrack(file: 1));
    final st = PlayerState(
      engine: p.engine,
      show: Show(
        baseDir: p.show.baseDir,
        items: p.show.items,
        subtitleStyle: const SubtitleStyles(bottom: SubStyle(margin: 0), top: SubStyle(size: 46, color: '#FFE38A', margin: 400)),
      ),
      showPath: p.showPath,
      output: p.output,
      itemIndex: 1,
      selected: 1,
      paused: false,
      lead: p.lead,
    );
    await pumpScreen(t, st);
    expect(look(t, 'lower', SubRole.bottom).onPressed, isNull);
    expect(look(t, 'higher', SubRole.bottom).onPressed, isNotNull);
    expect(look(t, 'lower', SubRole.top).onPressed, isNull);
    expect(look(t, 'lower', SubRole.top).tooltip, 'It cannot go further.');
  });
}
