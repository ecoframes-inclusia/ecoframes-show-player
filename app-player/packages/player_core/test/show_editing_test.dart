// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The playlist editor's core (P3b): new items' ids and paths, the list operations on the file's
/// JSON, the checks before a write, the working copies of the item editor and the settings dialog.
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  test('0.49.0: clearing the projector address logs as JSON (the screening test: show_edit unwritable, _DeleteKey)', () {
    final e = EditSettings({
      'projector': {'pjlink': deleteKey},
      'title': deleteKey,
    });
    expect(() => jsonEncode(e.toLog()), returnsNormally);
    expect(e.toLog(), {
      'changes': {
        'projector': {'pjlink': null},
        'title': null,
      },
    });
  });

  group('ids', () {
    test('from the file name: lower case, Greek in Latin letters, other characters as -', () {
      expect(newItemId(r'D:\films\Opening_4ch.mkv', const []), 'opening_4ch');
      expect(newItemId('/films/The River (2026) final!.mov', const []), 'the-river-2026-final');
      expect(newItemId(r'D:\ταινίες\Ο Ποταμός Θυμάται.mkv', const []), 'o-potamos-thymatai');
      expect(newItemId(r'C:\x\.mkv', const []), 'mkv', reason: 'a name that is only an extension is the name');
      expect(newItemId(r'C:\x\®.wav', const []), 'film');
    });

    test('unique without case, at most 40 characters with the suffix', () {
      expect(newItemId('a/Opening.mkv', ['opening']), 'opening-2');
      expect(newItemId('a/opening.mkv', ['OPENING', 'opening-2']), 'opening-3');
      final long = '${'x' * 60}.mkv';
      expect(newItemId(long, const []), 'x' * 40);
      final second = newItemId(long, ['x' * 40]);
      expect(second, '${'x' * 38}-2');
      expect(RegExp(r'^[A-Za-z0-9_-]{1,40}$').hasMatch(second), isTrue);
    });
  });

  group('paths', () {
    test('relative to the show folder when inside it, else absolute; forward slashes always', () {
      expect(showRelativePath(r'D:\shows\day1\films\a.mkv', r'D:\shows\day1'), 'films/a.mkv');
      expect(showRelativePath(r'd:\SHOWS\day1\a.mkv', r'D:\shows\day1\'), 'a.mkv', reason: 'Windows paths without case');
      expect(showRelativePath(r'E:\masters\a.mkv', r'D:\shows\day1'), 'E:/masters/a.mkv');
      expect(showRelativePath(r'D:\shows\day10\a.mkv', r'D:\shows\day1'), 'D:/shows/day10/a.mkv',
          reason: 'a folder whose name only starts the same is outside');
      expect(showRelativePath(r'\\nas\films\a.mkv', r'D:\shows'), '//nas/films/a.mkv');
      expect(showRelativePath('films/a.mkv', r'D:\shows'), 'films/a.mkv', reason: 'relative stays');
      expect(showRelativePath(r'D:\a.mkv', null), 'D:/a.mkv');
    });

    test('resolveShowPath: relative ones under the folder', () {
      expect(resolveShowPath('films/a.mkv', r'D:\shows'), 'D:/shows/films/a.mkv');
      expect(resolveShowPath(r'E:\a.mkv', r'D:\shows'), 'E:/a.mkv');
    });

    test('extensions and names', () {
      expect(fileExtension(r'D:\a\Film.MKV'), 'mkv');
      expect(fileExtension(r'D:\a\noext'), '');
      expect(fileName(r'D:\a/b\c.srt'), 'c.srt');
      expect(filmExtensions, containsAll(['mkv', 'mp4', 'mov', 'flac', 'wav']));
    });
  });

  group('film times and fields', () {
    test('seconds, m:ss and h:mm:ss, to the millisecond', () {
      expect(FilmTime.tryParse('83.5'), 83.5);
      expect(FilmTime.tryParse('1:23.5'), 83.5);
      expect(FilmTime.tryParse('1:02:03.25'), 3723.25);
      expect(FilmTime.tryParse(' 0:00:04.4404 '), 4.44);
      expect(FilmTime.tryParse('1:75'), isNull);
      expect(FilmTime.tryParse('1:60:00'), isNull);
      expect(FilmTime.tryParse('abc'), isNull);
      expect(FilmTime.format(3723.25), '1:02:03.250');
      expect(FilmTime.format(4.44), '0:00:04.440');
    });

    test('empty = null; what is not a value goes to the loader as typed', () {
      expect(FilmTime.field(''), isNull);
      expect(FilmTime.field('1:00'), 60.0);
      expect(FilmTime.field('1:7x'), '1:7x');
      expect(numberField(' 24 '), 24);
      expect(numberField('23.976'), 23.976);
      expect(numberField(''), isNull);
      expect(numberField('fast'), 'fast');
      expect(textField('  '), isNull);
    });
  });

  group('list operations on the JSON', () {
    Map<String, Object?> root() => {
          'format': 'ecoframes-show',
          'version': 1,
          'future_key': {'kept': true},
          'items': [
            {'id': 'a', 'film': 'a.mkv', 'note': 'unknown key'},
            {'id': 'b', 'film': 'b.mkv'},
            {'id': 'c', 'film': 'c.mkv'},
          ],
        };
    List<Object?> ids(Map<String, Object?> r) => [for (final it in r['items'] as List) (it as Map)['id']];

    test('add: after a place or at the end, new items as documented, the root untouched', () {
      final r = root();
      final out = AddFilms([r'D:\show\films\New Film.mkv', r'E:\other\b.flac'], at: 1).applyTo(r, baseDir: r'D:\show');
      expect(ids(out), ['a', 'new-film', 'b-2', 'b', 'c']);
      expect((out['items'] as List)[1], {
        'id': 'new-film',
        'title': 'New Film',
        'film': 'films/New Film.mkv',
        'subtitles': <Object?>[],
        'in_s': null,
        'out_s': null,
        'end_action': 'holding',
        'start_at': null,
      });
      expect(((out['items'] as List)[2] as Map)['film'], 'E:/other/b.flac');
      expect(ids(r), ['a', 'b', 'c'], reason: 'applyTo returns a copy');
      expect(ids(const AddFilms(['/x/z.mkv']).applyTo(r)), ['a', 'b', 'c', 'z']);
      expect(ids(const AddFilms(['/x/z.mkv']).applyTo({'format': 'ecoframes-show', 'version': 1})), ['z'],
          reason: 'a show without items gets the list');
    });

    test('remove and move by id; unknown keys stay', () {
      final r = root();
      expect(ids(const RemoveItem('b').applyTo(r)), ['a', 'c']);
      expect(ids(const MoveItem('a', 2).applyTo(r)), ['b', 'c', 'a']);
      expect(ids(const MoveItem('c', 0).applyTo(r)), ['c', 'a', 'b']);
      expect(ids(const MoveItem('a', 99).applyTo(r)), ['b', 'c', 'a']);
      final moved = const MoveItem('a', 1).applyTo(r);
      expect((moved['items'] as List)[1], {'id': 'a', 'film': 'a.mkv', 'note': 'unknown key'});
      expect(moved['future_key'], {'kept': true});
      expect(() => const RemoveItem('zz').applyTo(r), throwsA(isA<ShowFileException>()));
    });

    test('item keys: set, removed, paths written for the folder', () {
      final out = EditItem('a', {
        'title': 'A',
        'note': deleteKey,
        'film': r'D:\show\films\a2.mkv',
        'subtitles': [r'D:\show\a.el.srt', 'kept/relative.srt', r'F:\x.srt'],
      }).applyTo(root(), baseDir: r'D:\show');
      expect((out['items'] as List).first,
          {'id': 'a', 'film': 'films/a2.mkv', 'title': 'A', 'subtitles': ['a.el.srt', 'kept/relative.srt', 'F:/x.srt']});
      expect(() => EditItem('a', {'id': 'x'}), throwsArgumentError);
    });

    test('settings: objects merged key by key, unknown keys kept', () {
      final r = {
        ...root(),
        'sync': {'presentation_ms': 0, 'projector_lag_ms': 40, 'later': 1},
      };
      final out = EditSettings({
        'title': 'Day 2',
        'sync': {'presentation_ms': 500},
        'kit': {'url': 'http://10.0.0.2:8810'},
        'holding_picture': r'D:\show\pics\h.png',
      }).applyTo(r, baseDir: r'D:\show');
      expect(out['sync'], {'presentation_ms': 500, 'projector_lag_ms': 40, 'later': 1});
      expect(out['kit'], {'url': 'http://10.0.0.2:8810'});
      expect(out['holding_picture'], 'pics/h.png');
      expect(out['future_key'], {'kept': true});
      expect(() => const EditSettings({'items': []}).applyTo(r), throwsArgumentError);
    });
  });

  group('the file', () {
    late Directory dir;
    late String path;
    final sep = Platform.pathSeparator;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('show_editing_test');
      path = '${dir.path}${sep}day1.show.json';
      // Hand-written: keys in their own order, an unknown key, a BOM (Notepad).
      File(path).writeAsStringSync('\uFEFF${jsonEncode({
        'format': 'ecoframes-show',
        'version': 1,
        'title': 'Day 1',
        'mine': [1, 2],
        'items': [
          {'film': 'a.mkv', 'id': 'a', 'x_note': 'keep me'},
          {'id': 'b', 'film': 'b.mkv', 'start_at': '21:00'},
        ],
      })}');
    });
    tearDown(() => dir.delete(recursive: true));

    test('an edit is checked, written atomically, and keeps every other key and its order', () {
      final r = ShowEditor.editFileSync(path, AddFilms(['${dir.path}${sep}films${sep}c.mkv'], at: 1));
      expect(r.before.items.map((i) => i.id), ['a', 'b']);
      expect(r.after.items.map((i) => i.id), ['a', 'c', 'b']);
      expect(r.addedIds, ['c']);
      expect(r.after.items[1].film, 'films/c.mkv');
      expect(r.after.baseDir, dir.absolute.path);
      final raw = jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>;
      expect(raw.keys.toList(), ['format', 'version', 'title', 'mine', 'items']);
      expect((raw['items'] as List).first, {'film': 'a.mkv', 'id': 'a', 'x_note': 'keep me'});
      expect(File('$path.tmp').existsSync(), isFalse);
    });

    test('an invalid change is never written; every problem names its field', () {
      final before = File(path).readAsStringSync();
      expect(
        () => ShowEditor.editFileSync(path, EditItem('b', {'start_at': '25:00', 'end_action': 'stop'})),
        throwsA(isA<ShowFileException>()
            .having((e) => e.problems, 'problems', [
              'items[1].end_action: "stop" is not one of next, cue_next, hold, black, holding',
              'items[1].start_at: "25:00" must be a time "HH:MM" or "HH:MM:SS" (24 h)',
            ])
            .having((e) => e.path, 'path', path)),
      );
      expect(File(path).readAsStringSync(), before);
    });

    test('a file broken on the disk is not edited', () {
      File(path).writeAsStringSync('{"format": "ecoframes-show", "version": 1, "items": [{"id": "a"}]}');
      expect(
        () => ShowEditor.editFileSync(path, const RemoveItem('a')),
        throwsA(isA<ShowFileException>().having((e) => e.problems.first, 'first', contains('nothing was changed'))),
      );
    });

    test('a new show: the settings, no items', () {
      final p = '${dir.path}${sep}new${sep}day2.show.json';
      Directory('${dir.path}${sep}new').createSync();
      final d = SettingsDraft.newShow()
        ..set('title', 'Day 2')
        ..set('holding_picture', '${dir.path}${sep}new${sep}h.png');
      expect(d['sync.presentation_ms'], 800, reason: '0.54.2: a new show without a T starts with the default T');
      final s = ShowEditor.createFileSync(p, d.values);
      expect(s.sync.presentationMs, 800);
      expect(s.title, 'Day 2');
      expect(s.items, isEmpty);
      expect(s.holdingPicture, 'h.png');
      expect(ShowFile.parse(File(p).readAsStringSync()).title, 'Day 2');
      expect(() => ShowEditor.createFileSync(p, {'sync': {'presentation_ms': 9000}}), throwsA(isA<ShowFileException>()));
    });

    test('Save as: paths rewritten for the new folder, unknown keys kept, settings changed', () {
      File(path).writeAsStringSync(jsonEncode({
        'format': 'ecoframes-show',
        'version': 1,
        'mine': true,
        'holding_picture': 'pics/h.png',
        'items': [
          {'id': 'a', 'film': 'films/a.mkv', 'subtitles': ['films/a.el.srt']},
          {'id': 'b', 'film': r'E:\masters\b.mkv'},
        ],
      }));
      final sub = Directory('${dir.path}${sep}copy')..createSync();
      final to = '${sub.path}${sep}copy.show.json';
      final s = ShowEditor.saveAsSync(path, to, {'title': 'Copy'});
      final base = dir.absolute.path.replaceAll(r'\', '/');
      expect(s.title, 'Copy');
      expect(s.holdingPicture, '$base/pics/h.png');
      expect(s.items[0].film, '$base/films/a.mkv');
      expect(s.items[0].subtitles, ['$base/films/a.el.srt']);
      expect(s.items[1].film, 'E:/masters/b.mkv');
      final raw = jsonDecode(File(to).readAsStringSync()) as Map<String, Object?>;
      expect(raw['mine'], isTrue);
      // A copy next to the original: the paths stay relative.
      final up = '${dir.path}${sep}up.show.json';
      expect(ShowEditor.saveAsSync(path, up, const {}).items[0].film, 'films/a.mkv');
    });
  });

  group('the item editor\'s working copy', () {
    const item = ShowItem(id: 'a', film: 'a.mkv', title: 'A', extra: {'mine': 1});

    test('only the keys that changed; problems by key; unknown keys untouched', () {
      final d = ItemDraft(item);
      expect(d.dirty, isFalse);
      d.set('title', 'A new title');
      d.set('start_at', '21:7');
      d.set('in_s', 'soon');
      expect(d.changes, {'title': 'A new title', 'start_at': '21:7', 'in_s': 'soon'});
      expect(d.problemFor('start_at'), 'start_at: "21:7" must be a time "HH:MM" or "HH:MM:SS" (24 h)');
      expect(d.problemFor('in_s'), startsWith('in_s: "soon" must be a number of seconds'));
      expect(d.problemFor('title'), isNull);
      d.set('start_at', '21:07');
      d.set('in_s', 10.0);
      d.set('out_s', 5.0);
      expect(d.problems, ['out_s: 5.0 must be after in_s 10.0']);
      d.set('out_s', null);
      expect(d.problems, isEmpty);
      expect(d['mine'], 1);
      expect(d.changes.containsKey('mine'), isFalse);
      d.set('fps', deleteKey);
      expect(d.changes, isNot(contains('fps')), reason: 'it was not there');
    });

    test('subtitles: the first file becomes the bottom track; removing one fixes the tracks', () {
      final d = ItemDraft(item);
      d.addSubtitles(['/s/a.el.srt']);
      expect(d.trackFile(SubRole.bottom), 0);
      expect(d.trackFile(SubRole.top), isNull);
      d.addSubtitles(['/s/a.en.srt', '/s/a.fr.srt']);
      d.setTrackFile(SubRole.top, 2);
      d.removeSubtitle(1);
      expect(d.subtitles, ['/s/a.el.srt', '/s/a.fr.srt']);
      expect(d.trackFile(SubRole.bottom), 0);
      expect(d.trackFile(SubRole.top), 1);
      d.removeSubtitle(0);
      expect(d.trackFile(SubRole.bottom), isNull, reason: 'its file went: no track, not the other file');
      expect(d.trackFile(SubRole.top), 0);
      expect(d.problems, isEmpty);
    });

    test('an offset nudged in the show is kept when the tracks change', () {
      const subbed = ShowItem(
          id: 'a', film: 'a.mkv', subtitles: ['a.el.srt', 'a.en.srt'], subBottom: SubTrack(file: 0, delayS: 0.3, on: false));
      final d = ItemDraft(subbed)..setTrackFile(SubRole.bottom, 1);
      expect(d.changes['sub_bottom'], {'file': 1, 'delay_s': 0.3, 'on': false});
      expect(d.changes.containsKey('sub_top'), isFalse);
    });
  });

  group('the settings working copy', () {
    test('from the file: the holding picture absolute; changes nested; problems by field', () {
      final root = jsonDecode(ShowFile.encode(Show(
        title: 'Day 1',
        holdingPicture: 'pics/h.png',
        kitUrl: Uri.parse('http://127.0.0.1:8810'),
      ))) as Map<String, Object?>;
      final d = SettingsDraft.fromRoot(root, baseDir: r'D:\show');
      expect(d['holding_picture'], 'D:/show/pics/h.png');
      expect(d['kit.url'], 'http://127.0.0.1:8810');
      expect(d.dirty, isFalse);
      d.set('sync.presentation_ms', 3000);
      d.set('schedule.date', '2026-10-3');
      d.set('audio.channels', 8);
      expect(d.changes, {
        'audio': {'channels': 8},
        'sync': {'presentation_ms': 3000},
        'schedule': {'date': '2026-10-3'},
      });
      expect(d.problemFor('sync.presentation_ms'), 'sync.presentation_ms: 3000 must be a whole number 0..2000');
      expect(d.problemFor('schedule.date'), startsWith('schedule.date: "2026-10-3" must be a date'));
      expect(d.problemFor('audio.channels'), isNull);
      // 0.20.0: the Settings window marks each changed field (and its group).
      expect([d.changed('audio.channels'), d.changed('sync.presentation_ms'), d.changed('title'), d.changed('kit.url')],
          [isTrue, isTrue, isFalse, isFalse]);
      d.set('audio.channels', 4);
      expect(d.changed('audio.channels'), isFalse, reason: 'back as it was');
      expect(() => d.set('items', []), throwsArgumentError);
    });

    test('a new show takes the hall\'s settings of the open one, not its title', () {
      final cur = Show(
        title: 'Day 1',
        projector: const ProjectorConfig(screen: 1),
        audio: const AudioConfig(output: AudioOutput.none, channels: 8, device: 'wasapi/{x}'),
        sync: const SyncConfig(presentationMs: 500, projectorLagMs: 60),
        kitUrl: Uri.parse('http://10.0.0.2:8810'),
      );
      final d = SettingsDraft.newShow(current: cur);
      expect(d['title'], '');
      expect(d['projector.screen'], 1);
      expect(d['audio.channels'], 8);
      expect(d['audio.output'], 'null');
      expect(d['sync.presentation_ms'], 500);
      expect(d['kit.url'], 'auto', reason: '0.49.0 (item 25): a new show finds Inclusia by itself');
      expect(d.dirty, isTrue, reason: 'everything is new');
      expect(d.problems, isEmpty);
    });
  });
}
