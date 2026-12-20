// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.41.0 (P12h): Sound and subtitles for a 16-version film (our grey modal of 2026-10-08 and
/// 2026-10-09 with music_16ch_langs.mkv and lab_film_16ch.mkv on the 16-channel card).
library;

import 'dart:convert';
import 'dart:io';

import 'package:ecoframes_show_player/src/features/editor/edit_commands.dart';
import 'package:ecoframes_show_player/src/features/editor/film_tracks_dialog.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart' show UserLevel;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

const _fixtures = 'packages/player_core/test/fixtures/p12h';

Map<String, Object?> _fix(String name) => jsonDecode(File('$_fixtures/$name.json').readAsStringSync()) as Map<String, Object?>;

/// The repo's rules (media's tracks_rules.json, whatever its version), and media's 1.8 (other.max 14).
final _rules = TrackRules.load('../tools/media/tracks_rules.json');
final _rules18 = TrackRules.load('$_fixtures/rules_1_8.json');

Future<FilmTracksRead> _film16(String fixture, TrackRules rules) async {
  final fix = _fix(fixture);
  final res = await Recogniser(rules).recognise(r'D:\shows\main.mkv', ProbeInfo.fromFfprobe(fix['ffprobe']! as Map<String, Object?>), sidecars: false);
  return FilmTracksRead(buildProposal(r'D:\shows\main.mkv', res, rules, channels: 16), rules);
}

void main() {
  final show = demoShow.copyWith(baseDir: r'D:\shows', audio: AudioConfig(output: demoShow.audio.output, device: demoShow.audio.device, channels: 16));
  PlayerState idle() => withShow(idleState(), show);

  Future<FakeEditor> open(WidgetTester t, FilmTracksRead read) async {
    final ed = FakeEditor(show)..filmProposals['main.mkv'] = read;
    await pumpScreen(t, level: UserLevel.technician, idle(), editor: ed, size: const Size(1440, 900));
    final ctx = t.element(find.byType(Scaffold).first);
    // ignore: unawaited_futures
    showFilmTracks(ctx, 'main');
    await t.pumpAndSettle();
    return ed;
  }

  for (final film in ['music_16ch_langs', 'lab_film_16ch']) {
    for (final (label, rules) in [('the repo rules', _rules), ('rules 1.8', _rules18)]) {
      testWidgets('$film ($label): the dialog opens on the 16-channel card and builds without an exception', (t) async {
        await open(t, await _film16(film, rules));
        expect(t.takeException(), isNull);
        expect(find.byType(FilmTracksDialog), findsOneWidget);
        // four Auracast rows (Inclusia's broadcasts) and twelve phone-only rows; no "not possible" line
        expect(find.byKey(const Key('tracks-plan-error')), findsNothing);
        for (var i = 1; i <= 12; i++) {
          expect(find.byKey(Key('tracks-aur-P$i')), findsOneWidget);
        }
        expect(find.byKey(const Key('tracks-aur-P13')), findsNothing);
      });
    }
  }

  testWidgets('lab_film_16ch (rules 1.8): Confirm saves all sixteen versions, four on Auracast, twelve to the phones', (t) async {
    final ed = await open(t, await _film16('lab_film_16ch', _rules18));
    await t.ensureVisible(find.byKey(const Key('editor-save')));
    await t.tap(find.byKey(const Key('editor-save')));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    final e = ed.applied.single as EditItem;
    final rec = FilmTracksRecord.fromJson(e.changes['film_tracks'])!;
    expect((rec.confirmed, rec.play, rec.live?.usbLayout, rec.live?.versions), (true, SoundWay.live, 'mono16', 16));
    expect([for (final b in rec.broadcasts) b['auracast'] != false], [for (var i = 0; i < 16; i++) i < 4]);
    expect([for (final b in rec.broadcasts) (b['usb'] as List).single], [for (var i = 1; i <= 16; i++) i]);
    expect(find.byType(FilmTracksDialog), findsNothing);
  });
}
