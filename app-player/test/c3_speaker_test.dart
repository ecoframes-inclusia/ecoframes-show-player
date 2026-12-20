// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.56.6 (our report of 2026-11-19: "Sound and languages - speaker buttons selection: some buttons not opening
/// to enable"; the card "Real fix tonight"): the Speaker switch is a version's, not a language's. Speaker on a row with
/// a version of its own puts that version on position 1 (hall16: the hall pair USB 1+2 that broadcast 1 shares; mono16:
/// INT), as the Technician's first-row track does; the version there takes the row's place (nothing lost); the switch,
/// the summary, the patch grid and the hall's words name what the hall really plays; a row without a version of its own
/// keeps the switch off with a tooltip that says why. Our own record of Hills (test/assets/d17_rough_record.json).
library;

import 'dart:convert';
import 'dart:io';

import 'package:ecoframes_show_player/src/features/editor/edit_commands.dart';
import 'package:ecoframes_show_player/src/features/editor/film_tracks_dialog.dart';
import 'package:ecoframes_show_player/src/features/editor/sound_switch_cell.dart';
import 'package:ecoframes_show_player/src/l10n/part_c_strings.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

final _rules = TrackRules.load('../tools/media/tracks_rules.json');

/// Hills's four tracks in the film's own order (the record's streams 0..3).
const _tracks = [
  ('deu', 'Original version', {'original': 1, 'default': 1}),
  ('ell', 'Greek dub', {'dub': 1}),
  ('ell', 'Audio description', {'visual_impaired': 1}),
  ('deu', 'Clear dialogue', {'hearing_impaired': 1}),
];

Future<FilmTracksRead> _rough(String layout) async {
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
  final res = await Recogniser(_rules).recognise('rough.mkv', ProbeInfo.fromFfprobe(probe), sidecars: false);
  return FilmTracksRead(buildProposal(r'D:\shows\main.mkv', res, _rules, channels: 16, layout: layout, hall: 'deu'), _rules);
}

Show _show({required String pair, Map<String, Object?>? record}) => demoShow.copyWith(
    baseDir: r'D:\shows',
    audio: AudioConfig(output: demoShow.audio.output, device: demoShow.audio.device, channels: 16),
    items: [
      for (final it in demoShow.items)
        it.id == 'main' && record != null
            ? ShowItem(id: 'main', title: it.title, film: it.film, endAction: it.endAction, extra: {'film_tracks': record})
            : it,
    ],
    extra: {
      ...demoShow.extra,
      'hall_line_out': {'pair': pair},
      'hall_language': 'deu',
      'names': {'venue': 'EcoFrames', 'festival_language': 'ell'},
    });

void main() {
  late WidgetTester tt;
  List<String> ids() => [
        for (final e in find.byWidgetPredicate((w) => w is SizedBox && '${w.key}'.contains("'sound-row-")).evaluate())
          (e.widget.key! as ValueKey<String>).value.substring('sound-row-'.length),
      ];
  String name(String id) => tt.widget<Text>(find.byKey(Key('sound-name-$id'))).data!;
  String row(String n) => ids().firstWhere((id) => name(id) == n);
  Switch sw(String what, String id) => tt.widget<Switch>(find.byKey(Key('sound-$what-$id')));
  List<String> speakers() => [for (final id in ids()) if (sw('speaker', id).value) name(id)];
  Future<void> tap(String key) async {
    final f = find.byKey(Key(key));
    await tt.ensureVisible(f);
    await tt.pumpAndSettle();
    await tt.tap(f);
    await tt.pumpAndSettle();
  }

  Future<void> open() async {
    // ignore: unawaited_futures
    showFilmTracks(tt.element(find.byType(Scaffold).first), 'main');
    await tt.pumpAndSettle();
  }

  for (final loaded in [false, true]) {
    testWidgets("hall16, our record of Hills${loaded ? ', the film loaded' : ''}: Speaker on the Greek dub, the Greek AD, the "
        'German clear dialogue: each goes to the first row, the hall plays it, the Original keeps a place; Confirm, reopen, Confirm', (t) async {
      tt = t;
      final rec = jsonDecode(File('test/assets/d17_rough_record.json').readAsStringSync()) as Map<String, Object?>;
      final show = _show(pair: 'shared', record: rec);
      final ed = FakeEditor(show)..filmProposals['main.mkv'] = await _rough('hall16');
      await pumpScreen(t, withShow(loaded ? playingState() : idleState(), show), editor: ed, language: LanguageChoice.en, size: const Size(1920, 1400));
      await open();
      final first = ids().first;
      expect(speakers(), ['German original'], reason: 'the hall plays position 1: the Original');
      // a copy of the Original on an empty place: off, greyed, and it says why
      final copy = row('not used (off)');
      expect(sw('speaker', copy).onChanged, isNull);
      expect(
          t.widget<Tooltip>(find.ancestor(of: find.byKey(Key('sound-speaker-$copy')), matching: find.byType(Tooltip)).first).message,
          const PartCText().speakerNoVersionTip);
      for (final target in ['Greek', 'Greek audio description', 'German clear dialogue']) {
        final id = row(target);
        expect(sw('speaker', id).onChanged, isNotNull, reason: '$target: the switch opens (0.56.5: only the first of each language)');
        await tap('sound-speaker-$id');
        expect(name(first), target, reason: 'its version on the first row (position 1, the hall pair)');
        expect(speakers(), [target], reason: 'the switch shows what the hall plays');
        expect(t.widget<Text>(find.byKey(const Key('sound-summary'))).data, endsWith('$target on the speaker'));
        final orig = row('German original');
        expect(sw('phones', orig).value, isTrue, reason: '$target: the Original keeps a place (phones)');
      }
      await tap('editor-save');
      expect(find.textContaining('Two versions have the same name'), findsNothing);
      expect(ed.applied, hasLength(1), reason: 'Confirm went through');
      final saved = (ed.applied.single as EditItem).changes['film_tracks']! as Map<String, Object?>;
      final r1 = FilmTracksRecord.fromJson(saved)!;
      final intB = r1.broadcasts.firstWhere((b) => b['slot'] == 'INT');
      expect((intB['role'], intB['language']), ('hoh', 'deu'), reason: 'position 1 carries the German clear dialogue');
      expect([for (final b in r1.broadcasts) if (b['role'] == 'original' && b['how'] != 'filled from INT') b], isNotEmpty, reason: 'the Original kept');
      // the hall's line out and words follow position 1
      final film = filmNamesOf(ShowItem(id: 'main', film: 'main.mkv', title: 'Hills', extra: {'film_tracks': saved}), show: show);
      expect(film.hallPair, isTrue);
      expect(hallVersionOf(film)?.name, intB['name']);
      expect(hallPairWords(film), 'Hall: USB 1+2, ${intB['name']} in stereo');
      final lo = hallLineOutFor(film, const HallLineSettings())!;
      expect((lo.usbChannel, lo.usbChannelR), (0, 1));
      // reopen the saved record: the speaker on the first row; Confirm again: the same record
      await open();
      expect(name(first), 'German clear dialogue');
      expect(speakers(), ['German clear dialogue']);
      await tap('editor-save');
      expect(ed.applied, hasLength(2));
      final r2 = FilmTracksRecord.fromJson((ed.applied.last as EditItem).changes['film_tracks'])!;
      String sig(FilmTracksRecord r) => [for (final b in r.broadcasts) '${b['slot']} ${b['stream']} ${b['role']} ${b['name']} ${b['auracast']}'].join('; ');
      expect(sig(r2), sig(r1));
    });
  }

  testWidgets('mono16, a film never confirmed: Speaker on the Greek dub puts it on INT (position 1); the Original keeps a place', (t) async {
    tt = t;
    final show = _show(pair: 'none');
    final ed = FakeEditor(show)..filmProposals['main.mkv'] = await _rough('mono16');
    await pumpScreen(t, withShow(idleState(), show), editor: ed, language: LanguageChoice.en, size: const Size(1920, 1400));
    await open();
    final first = ids().first;
    expect(speakers(), ['German original']);
    SoundSwitch sound(String id) => t.widget<SoundSwitchCell>(find.byWidgetPredicate((w) => w is SoundSwitchCell && w.id == id)).value;
    // the Original in stereo (our choice for Hills): its Sound choice goes with it
    final stereo = find.descendant(of: find.byKey(Key('sound-switch-$first')), matching: find.byKey(const ValueKey('toggle-SoundSwitch.stereo')));
    await t.ensureVisible(stereo);
    await t.tap(stereo);
    await t.pumpAndSettle();
    expect(sound(first), SoundSwitch.stereo);
    final dubRow = row('Greek');
    final dubSound = sound(dubRow);
    await tap('sound-speaker-$dubRow');
    expect(name(first), 'Greek');
    expect(speakers(), ['Greek']);
    expect(name(dubRow), 'German original', reason: "the Original took the dub's row");
    expect(sw('phones', dubRow).value, isTrue);
    expect(sound(dubRow), SoundSwitch.stereo, reason: 'the Original keeps its Sound choice where it goes');
    expect(sound(first), dubSound, reason: "the dub keeps its own (its kind's) Sound");
    await tap('editor-save');
    expect(ed.applied, hasLength(1));
    final rec = FilmTracksRecord.fromJson((ed.applied.single as EditItem).changes['film_tracks'])!;
    final intB = rec.broadcasts.firstWhere((b) => b['slot'] == 'INT');
    expect((intB['role'], intB['language']), ('dub', 'ell'));
  });
}
