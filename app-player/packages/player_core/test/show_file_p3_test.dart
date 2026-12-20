// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The show file's P3 keys: the subtitle tracks per item, the subtitle looks, and patchItem (the
/// operator's edits written back without the run's own changes).
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

String file(Map<String, Object?> item, {Map<String, Object?> top = const {}}) => jsonEncode({
      'format': 'ecoframes-show',
      'version': 1,
      ...top,
      'items': [
        {'id': 'a', 'film': 'a.mkv', ...item},
      ],
    });

void main() {
  group('sub_bottom and sub_top', () {
    test('defaults: the first file at the bottom, nothing at the top; none without files', () {
      final it = ShowFile.parse(file({'subtitles': ['a.el.srt', 'a.en.srt']})).items.single;
      expect(it.subBottom, const SubTrack(file: 0));
      expect(it.subTop, SubTrack.none);
      expect(it.subFile(SubRole.bottom), 'a.el.srt');
      expect(it.subFile(SubRole.top), isNull);
      final none = ShowFile.parse(file({})).items.single;
      expect(none.subBottom, SubTrack.none);
    });

    test('both tracks with offsets and visibility; null = no track; unknown keys kept', () {
      final it = ShowFile.parse(file({
        'subtitles': ['a.el.srt', 'a.en.srt'],
        'sub_bottom': {'file': 1, 'delay_s': -0.4, 'on': false, 'note': 'x'},
        'sub_top': {'file': 0, 'delay_s': 1},
      })).items.single;
      expect(it.subBottom, const SubTrack(file: 1, delayS: -0.4, on: false));
      expect(it.subBottom.extra, {'note': 'x'});
      expect(it.subTop, const SubTrack(file: 0, delayS: 1));
      final off = ShowFile.parse(file({'subtitles': ['a.srt'], 'sub_bottom': null})).items.single;
      expect(off.subBottom, SubTrack.none);
    });

    test('every problem names its field', () {
      expect(
        () => ShowFile.parse(file({
          'subtitles': ['a.srt'],
          'sub_bottom': {'file': 1, 'delay_s': 'x', 'on': 'yes'},
          'sub_top': 3,
        })),
        throwsA(isA<ShowFileException>().having((e) => e.problems, 'problems', [
          'items[0].sub_bottom.file: 1 must be the number of a file in subtitles (0..0) or null',
          'items[0].sub_bottom.delay_s: "x" must be a number of seconds, -600..600',
          'items[0].sub_bottom.on: "yes" must be true or false',
          'items[0].sub_top: must be an object {"file", "embedded", "delay_s", "on"} or null',
        ])),
      );
    });

    test('written back as read', () {
      final s = ShowFile.parse(file({
        'subtitles': ['a.el.srt', 'a.en.srt'],
        'sub_bottom': {'file': 0, 'delay_s': 0.2, 'on': true},
        'sub_top': {'file': 1, 'delay_s': -0.1, 'on': false},
      }));
      final again = ShowFile.parse(ShowFile.encode(s)).items.single;
      expect(again.subBottom, const SubTrack(file: 0, delayS: 0.2));
      expect(again.subTop, const SubTrack(file: 1, delayS: -0.1, on: false));
      expect(ShowFile.encode(ShowFile.parse(file({}))), isNot(contains('sub_')));
    });
  });

  group('subtitle_style', () {
    test('defaults, a partial look, errors', () {
      expect(ShowFile.parse(file({})).subtitleStyle.isDefault, isTrue);
      final s = ShowFile.parse(file({}, top: {
        'subtitle_style': {
          'top': {'size': 40, 'color': '#a0b0c0', 'box': true},
        },
      }));
      expect(s.subtitleStyle.bottom, SubStyle.bottomDefault);
      expect(s.subtitleStyle.top, const SubStyle(size: 40, color: '#A0B0C0', box: true));
      expect(ShowFile.encode(s), contains('"subtitle_style"'));
      expect(ShowFile.encode(ShowFile.parse(file({}))), isNot(contains('subtitle_style')));
      expect(
        () => ShowFile.parse(file({}, top: {
          'subtitle_style': {
            'bottom': {'size': 5, 'color': 'red', 'font': ''},
          },
        })),
        throwsA(isA<ShowFileException>().having((e) => e.problems, 'problems', [
          'subtitle_style.bottom.color: "red" must be a colour "#RRGGBB"',
          'subtitle_style.bottom.font: must not be empty',
          'subtitle_style.bottom.size: 5 must be a number 20..120',
        ])),
      );
    });
  });

  group('patchItem', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('patch_test'));
    tearDown(() async => dir.delete(recursive: true));

    test('changes only the keys given; the run\'s own changes never reach the file', () async {
      final path = '${dir.path}${Platform.pathSeparator}day.show.json';
      // A BOM, as Notepad writes it; an unknown key; the hub's card not named (found by USB ID).
      await File(path).writeAsString('﻿${jsonEncode({
            'format': 'ecoframes-show',
            'version': 1,
            'audio': {'output': 'hub', 'device': null, 'channels': 4},
            'my_note': 'keep me',
            'items': [
              {'id': 'a', 'film': 'a.mkv', 'subtitles': ['a.srt'], 'in_s': 1},
              {'id': 'b', 'film': 'b.mkv'},
            ],
          })}');
      // The app plays it as a rehearsal: no sound, a window. None of that is written.
      final run = (await ShowFile.load(path)).forRehearsal();
      expect(run.audio.output, AudioOutput.none);
      await ShowFile.patchItem(path, 'a', {
        'sub_bottom': const SubTrack(file: 0, delayS: 0.3).toJson(),
        'out_s': 90.5,
      });
      final raw = jsonDecode(await File(path).readAsString()) as Map<String, Object?>;
      expect(raw['my_note'], 'keep me');
      expect(raw['audio'], {'output': 'hub', 'device': null, 'channels': 4});
      final items = raw['items'] as List;
      expect(items[0], {
        'id': 'a', 'film': 'a.mkv', 'subtitles': ['a.srt'], 'in_s': 1, //
        'sub_bottom': {'file': 0, 'delay_s': 0.3, 'on': true}, 'out_s': 90.5,
      });
      expect(items[1], {'id': 'b', 'film': 'b.mkv'});
      expect((await ShowFile.load(path)).items[0].subBottom.delayS, 0.3);
    });

    test('a change that breaks the file, or an item that is gone, is refused and nothing is written', () async {
      final path = '${dir.path}${Platform.pathSeparator}day.show.json';
      final text = file({'in_s': 5});
      await File(path).writeAsString(text);
      await expectLater(ShowFile.patchItem(path, 'a', {'out_s': 2}),
          throwsA(isA<ShowFileException>().having((e) => e.problems.single, 'problem', contains('must be after in_s'))));
      await expectLater(ShowFile.patchItem(path, 'zz', {'out_s': 9}), throwsA(isA<ShowFileException>()));
      expect(await File(path).readAsString(), text);
    });
  });
}
