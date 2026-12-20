// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.56.5 (F05, our card of 2026-11-18): the playlist's "film: N to check" can be marked checked. The film's own
/// check (read by itself when it was added) kept its chip after we read the report and confirmed Sound and
/// languages (Hills "16 to check", Silver "39 to check"). Now the report has a "Checked" button (and a Sound and languages
/// Confirm counts as checked): every item of the film keeps `film_check_ok` (the English notes' hash, the film's size,
/// when) and the chip is a quiet "film: checked (N notes)" until the film or its notes change; a point to fix never
/// clears so. EN + EL.
library;

import 'package:ecoframes_show_player/src/features/editor/edit_commands.dart';
import 'package:ecoframes_show_player/src/features/editor/film_tracks_dialog.dart';
import 'package:ecoframes_show_player/src/features/playlist/film_checks.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart' show LanguageChoice;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

const _fixtures = 'packages/player_core/test/fixtures/tracks';
final _rules = TrackRules.load('$_fixtures/rules.json');

/// A film whose check has points to check and none to fix.
Future<FilmRecognition> _film() async {
  final probe = {
    'format': {'format_name': 'matroska,webm', 'duration': '60.000000'},
    'streams': [
      {'index': 0, 'codec_name': 'h264', 'codec_type': 'video', 'width': 1920, 'height': 1080, 'r_frame_rate': '25/1', 'tags': <String, Object?>{}},
      {
        'index': 1,
        'codec_name': 'flac',
        'codec_type': 'audio',
        'channels': 2,
        'channel_layout': 'stereo',
        'sample_rate': '48000',
        'tags': {'language': 'deu', 'title': 'Original version'},
        'disposition': {'default': 1, 'original': 1},
      },
      {
        'index': 2,
        'codec_name': 'flac',
        'codec_type': 'audio',
        'channels': 2,
        'channel_layout': 'stereo',
        'sample_rate': '48000',
        'tags': {'language': 'ell', 'title': 'Greek dub'},
        'disposition': {'dub': 1},
      },
    ],
  };
  return Recogniser(_rules).recognise(r'D:\shows\main.mkv', ProbeInfo.fromFfprobe(probe), sidecars: false);
}

void main() {
  test('the notes\' hash: the same notes the same hash; other notes another; "Checked" holds for that hash and size', () async {
    final res = await _film();
    final a = checkFilmReport(res, _rules, lang: ReportLang.en, hall: 'ell');
    final b = checkFilmReport(res, _rules, lang: ReportLang.en, hall: 'ell');
    expect(a.errors, 0, reason: 'a film with points to check only (the test needs it): ${a.text}');
    expect(a.warnings, greaterThan(0));
    expect(a.notesHash, b.notesHash);
    expect(a.notesHash, hasLength(16));
    expect(fnv64Hex('x'), isNot(fnv64Hex('y')));
    final item = ShowItem(id: 'main', film: 'main.mkv', extra: {filmCheckOkKey: filmCheckOkValue(hash: a.notesHash, size: 100, at: DateTime.utc(2026, 11, 18))});
    expect(filmCheckOkOf(item, hash: a.notesHash, size: 100), isTrue);
    expect(filmCheckOkOf(item, hash: a.notesHash, size: 101), isFalse, reason: 'the film changed');
    expect(filmCheckOkOf(item, hash: 'other', size: 100), isFalse, reason: 'the notes changed');
    expect(filmCheckOkOf(item, hash: a.notesHash), isTrue, reason: 'the size not known: the hash decides');
  });

  for (final el in [false, true]) {
    testWidgets('${el ? 'Greek' : 'English'}: "film: N to check"; the report\'s Checked: "film: checked (N notes)"', (t) async {
      final res = await _film();
      final read = FilmTracksRead(buildProposal(r'D:\shows\main.mkv', res, _rules, channels: 16, layout: 'hall16', hall: 'ell'), _rules);
      final show = demoShow.copyWith(baseDir: r'D:\shows');
      final ed = FakeEditor(show);
      late final Harness h;
      final fc = FilmChecks(FilmChecksHost(
        state: () => h.playback.state,
        read: (path, {subFiles = const [], progress, cancel}) async => (read: read, film: null),
      ));
      addTearDown(fc.dispose);
      h = await pumpScreen(t, withShow(idleState(), show),
          editor: ed, filmChecks: fc, size: const Size(1920, 1080), language: el ? LanguageChoice.el : LanguageChoice.en);
      await t.runAsync(() => fc.read(show.resolve('main.mkv')));
      await t.pumpAndSettle();
      final st = fc.stateOf(show.resolve('main.mkv'))!;
      expect(st.badge, FilmCheckBadge.warnings);
      final n = st.warnings;
      String chip() => t.widget<Text>(find.byKey(const Key('row-ready-main'))).data!;
      expect(chip(), el ? 'ταινία: $n για έλεγχο' : 'film: $n to check');

      // the report: Checked
      // ignore: unawaited_futures
      showFilmCheck(t.element(find.byType(Scaffold).first), res, _rules);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('check-checked')));
      await t.pumpAndSettle();
      final edit = ed.applied.whereType<EditItem>().single;
      expect(edit.id, 'main');
      final ok = edit.changes[filmCheckOkKey]! as Map<String, Object?>;
      expect(ok['hash'], st.notesHash, reason: 'the same notes as the playlist\'s check');
      expect(chip(), el ? 'ταινία: ελέγχθηκε ($n σημειώσεις)' : 'film: checked ($n notes)');
    });
  }
}
