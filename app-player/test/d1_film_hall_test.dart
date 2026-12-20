// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.56.4 (F21, our card of 2026-11-18; walkthrough finding F21): a confirmed film keeps its own hall language.
/// Silver Robins' Sound and languages opened with the SHOW's hall language (German, set for For the Hills and the
/// Restless) and "nothing on the speaker", while its confirmed record says Greek (its audio description on the hall's
/// pair); a Confirm there would have rewritten the film's hall choice. Now a confirmed film opens with its record's hall
/// language, a Confirm without a change writes the same record, and changing the hall language in a confirmed film's
/// dialog changes that film only (the show's, the default of the films never confirmed, stays). EN + EL words.
library;

import 'dart:convert';

import 'package:ecoframes_show_player/src/features/editor/edit_commands.dart';
import 'package:ecoframes_show_player/src/features/editor/film_tracks_dialog.dart';
import 'package:ecoframes_show_player/src/l10n/tracks_strings.dart';
import 'package:ecoframes_show_player/src/l10n/tracks_strings_el.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

const _fixtures = 'packages/player_core/test/fixtures/tracks';
final _rules = TrackRules.load('$_fixtures/rules.json');

/// A Greek film: the Greek original, the Greek audio description, an English dub.
const _tracks = [
  ('ell', 'Original version', {'original': 1, 'default': 1}),
  ('ell', 'Audio description', {'visual_impaired': 1}),
  ('eng', 'English dub', {'dub': 1}),
];

Future<FilmTracksRead> _greek(String hall) async {
  final probe = {
    'format': {'format_name': 'matroska,webm', 'duration': '60.000000'},
    'streams': [
      {'index': 0, 'codec_name': 'h264', 'codec_type': 'video', 'width': 1920, 'height': 1080, 'r_frame_rate': '25/1', 'tags': <String, Object?>{}},
      for (final (i, (lang, title, disp)) in _tracks.indexed)
        {
          'index': i + 1,
          'codec_name': 'flac',
          'codec_type': 'audio',
          'channels': 2,
          'channel_layout': 'stereo',
          'sample_rate': '48000',
          'tags': {'language': lang, 'title': title},
          'disposition': {'default': 0, 'original': 0, 'dub': 0, 'visual_impaired': 0, 'hearing_impaired': 0, ...disp},
        },
    ],
  };
  final res = await Recogniser(_rules).recognise('silver.mkv', ProbeInfo.fromFfprobe(probe), sidecars: false);
  return FilmTracksRead(buildProposal(r'D:\shows\main.mkv', res, _rules, channels: 16, layout: 'hall16', hall: hall), _rules);
}

void main() {
  for (final el in [false, true]) {
    testWidgets('${el ? 'Greek' : 'English'}: a Greek film confirmed with a Greek hall; the show set to German for another film; '
        'reopened: Greek, and Confirm writes the same record', (t) async {
      final show = demoShow.copyWith(
          baseDir: r'D:\shows',
          audio: AudioConfig(output: demoShow.audio.output, device: demoShow.audio.device, channels: 16),
          extra: {...demoShow.extra, 'hall_line_out': {'pair': 'shared'}, 'hall_language': 'ell'});
      final ed = FakeEditor(show)..filmProposals['main.mkv'] = await _greek('ell');
      await pumpScreen(t, withShow(idleState(), show),
          editor: ed, language: el ? LanguageChoice.el : LanguageChoice.en, size: const Size(1920, 1400));
      final tk = el ? const TracksTextEl() : const TracksText();

      Future<void> open() async {
        // ignore: unawaited_futures
        showFilmTracks(t.element(find.byType(Scaffold).first), 'main');
        await t.pumpAndSettle();
      }

      Future<Map<String, Object?>> save() async {
        final f = find.byKey(const Key('editor-save'));
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
        return (ed.applied.whereType<EditItem>().last).changes['film_tracks']! as Map<String, Object?>;
      }

      await open();
      expect(find.byKey(const ValueKey('tracks-hall-ell')), findsOneWidget);
      expect(t.widget<Text>(find.byKey(const Key('tracks-hall-whose'))).data, endsWith(tk.hallShow), reason: 'not confirmed yet: the show\'s');
      final first = await save();
      expect(first['hall_language'], 'ell');

      // another film needs German in the hall: the show's hall language becomes German (as our 15:35 saves)
      await ed.apply(const EditSettings({'hall_language': 'deu'}));
      await t.pumpAndSettle();
      // the app plans with the hall it is asked for: the show's (German) by default, the film's own (Greek) when asked
      ed.filmProposals['main.mkv'] = await _greek('deu');
      ed.filmProposals['main.mkv|ell'] = await _greek('ell');

      await open();
      expect(ed.hallsAsked.last, 'ell', reason: 'the confirmed film is read and planned with its own hall language');
      expect(find.byKey(const ValueKey('tracks-hall-ell')), findsOneWidget, reason: "the film's own (was the show's German)");
      expect(find.byKey(const ValueKey('tracks-hall-deu')), findsNothing);
      expect(t.widget<Text>(find.byKey(const Key('tracks-hall-whose'))).data, endsWith(tk.hallOwn(tk.language('deu', _rules))));
      final applied = ed.applied.length;
      final second = await save();
      expect(find.byKey(const Key('editor-problems')), findsNothing);
      expect(ed.applied.length, applied + 1);
      expect(second['hall_language'], 'ell', reason: "the film's hall kept");
      expect(jsonEncode(second['broadcasts']), jsonEncode(first['broadcasts']), reason: 'the record unchanged (the hall row included)');
      expect(jsonEncode(second['live']), jsonEncode(first['live']));
      expect(hallLanguageOf(ed.show), 'deu', reason: "the show's hall language stays the other film's");
    });
  }

  testWidgets("a confirmed film's hall language changed in its dialog: that film only; the show's stays", (t) async {
    final show = demoShow.copyWith(
        baseDir: r'D:\shows',
        audio: AudioConfig(output: demoShow.audio.output, device: demoShow.audio.device, channels: 16),
        extra: {...demoShow.extra, 'hall_line_out': {'pair': 'shared'}, 'hall_language': 'ell'});
    final ed = FakeEditor(show)
      ..filmProposals['main.mkv'] = await _greek('ell')
      ..filmProposals['main.mkv|eng'] = await _greek('eng');
    await pumpScreen(t, withShow(idleState(), show), editor: ed, language: LanguageChoice.en, size: const Size(1920, 1400));
    Future<void> open() async {
      // ignore: unawaited_futures
      showFilmTracks(t.element(find.byType(Scaffold).first), 'main');
      await t.pumpAndSettle();
    }

    Future<void> save() async {
      final f = find.byKey(const Key('editor-save'));
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    await open();
    await save();
    await open();
    // the hall's language: English (this film only)
    await t.tap(find.byKey(const ValueKey('tracks-hall-ell')));
    await t.pumpAndSettle();
    await t.tap(find.text('English (eng)').last);
    await t.pumpAndSettle();
    expect(ed.applied.whereType<EditSettings>(), isEmpty, reason: "the show's hall language is not touched");
    expect(find.byKey(const ValueKey('tracks-hall-eng')), findsOneWidget);
    expect(ed.hallsAsked.last, 'eng', reason: 'planned again with the film\'s new hall language');
    final before = ed.applied.length;
    await save();
    expect(find.byKey(const Key('editor-problems')), findsNothing, reason: 'the names planned again: none shared');
    expect(ed.applied.length, before + 1, reason: 'Confirm saved');
    final rec = (ed.applied.whereType<EditItem>().last).changes['film_tracks']! as Map<String, Object?>;
    expect(rec['hall_language'], 'eng');
    expect(hallLanguageOf(ed.show), 'ell');
  });
}
