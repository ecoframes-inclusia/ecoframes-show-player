// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

const _full = '''
{
  "format": "ecoframes-show",
  "version": 1,
  "title": "Day 1",
  "projector": { "screen": 1, "fullscreen": true },
  "audio": { "output": "hub", "device": null, "channels": 8 },
  "kit": { "url": "http://127.0.0.1:8810" },
  "sync": { "presentation_ms": 500, "projector_lag_ms": 60 },
  "holding_picture": "pictures/holding.png",
  "blackout_keeps_sound": false,
  "future_key": { "kept": true },
  "items": [
    { "id": "a", "title": "Opening", "film": "films/a.mkv", "subtitles": ["films/a.el.srt"],
      "in_s": 1.5, "out_s": 60, "end_action": "cue_next", "start_at": "21:00", "note": "x" },
    { "id": "b", "film": "D:/films/b.mkv", "fps": 23.976, "aid": 2 }
  ]
}
''';

Map<String, Object?> _base() => jsonDecode(_full) as Map<String, Object?>;

List<String> _problems(Map<String, Object?> j) {
  try {
    ShowFile.parse(jsonEncode(j));
  } on ShowFileException catch (e) {
    return e.problems;
  }
  return const [];
}

void main() {
  test('reads every field of the documented example', () {
    final s = ShowFile.parse(_full, baseDir: '/shows');
    expect(s.title, 'Day 1');
    expect(s.projector.screen, 1);
    expect(s.audio.channels, 8);
    expect(s.audio.layout, '7.1');
    expect(s.kitUrl.toString(), 'http://127.0.0.1:8810');
    expect(s.sync.presentationMs, 500);
    expect(s.sync.projectorLagMs, 60);
    expect(s.blackoutKeepsSound, isFalse);
    expect(s.items, hasLength(2));
    final a = s.items[0];
    expect(a.endAction, EndAction.cueNext);
    expect(a.startAt, const ClockTime(21, 0));
    expect(a.inS, 1.5);
    expect(a.outS, 60);
    expect(a.subtitles, ['films/a.el.srt']);
    final b = s.items[1];
    expect(b.endAction, EndAction.holding, reason: 'the default');
    expect(b.displayTitle, 'b.mkv');
    expect(b.fps, 23.976);
    expect(b.aid, 2);
  });

  test('defaults for a minimal file', () {
    final s = ShowFile.parse('{"format":"ecoframes-show","version":1}');
    expect(s.items, isEmpty);
    expect(s.audio.output, AudioOutput.hub);
    expect(s.audio.channels, 4);
    expect(s.projector.fullscreen, isTrue);
    expect(s.kitUrl, isNull);
    expect(s.holdingPicture, isNull);
    expect(s.blackoutKeepsSound, isTrue);
  });

  test('relative paths resolve against the show file folder, absolute ones stay', () {
    final s = ShowFile.parse(_full, baseDir: r'C:\shows');
    final sep = Platform.pathSeparator;
    expect(s.resolve('films/a.mkv'), 'C:\\shows${sep}films/a.mkv');
    expect(s.resolve('D:/films/b.mkv'), 'D:/films/b.mkv');
    expect(s.resolve('/srv/x.mkv'), '/srv/x.mkv');
  });

  group('refuses', () {
    test('another format and a newer version', () {
      expect(() => ShowFile.parse('{"format":"x","version":1}'),
          throwsA(isA<ShowFileException>().having((e) => e.problems.single, 'problem', startsWith('format:'))));
      expect(() => ShowFile.parse('{"format":"ecoframes-show","version":3}'),
          throwsA(isA<ShowFileException>().having((e) => e.problems.single, 'problem', contains('newer Show Player'))));
      expect(() => ShowFile.parse('not json'),
          throwsA(isA<ShowFileException>().having((e) => e.problems.single, 'problem', startsWith('not JSON'))));
    });

    test('with a message naming each bad field, all at once', () {
      final j = _base();
      (j['audio'] as Map)['channels'] = 6;
      (j['sync'] as Map)['presentation_ms'] = 2500;
      (j['kit'] as Map)['url'] = 'ftp://hub';
      (j['projector'] as Map)['screen'] = -1;
      final items = j['items'] as List;
      (items[0] as Map)['end_action'] = 'stop';
      (items[0] as Map)['start_at'] = '25:00';
      (items[0] as Map)['out_s'] = 1;
      final p = _problems(j);
      expect(p, containsAll([
        'audio.channels: 6 must be 4 (quad), 8 (7.1) or 16 (the 24-bit card)',
        'sync.presentation_ms: 2500 must be a whole number 0..2000',
        'kit.url: "ftp://hub" must be auto or an http:// address such as http://127.0.0.1:8810',
        'projector.screen: -1 must be a whole number 0..32 or null',
        'items[0].end_action: "stop" is not one of next, cue_next, hold, black, holding',
        'items[0].start_at: "25:00" must be a time "HH:MM" or "HH:MM:SS" (24 h)',
        'items[0].out_s: 1.0 must be after in_s 1.5',
      ]));
    });

    test('an id used twice', () {
      final j = _base();
      ((j['items'] as List)[1] as Map)['id'] = 'a';
      expect(_problems(j), ['items[1].id: "a" is used twice']);
    });

    test('items without id or film, and bad values', () {
      final j = _base();
      j['items'] = [
        {'film': 'x.mkv'},
        {'id': 'bad id!', 'film': ''},
        {'id': 'c', 'film': 'c.mkv', 'in_s': -1, 'subtitles': 'a.srt', 'aid': 0, 'fps': 500},
        'nope',
      ];
      final p = _problems(j);
      expect(p, containsAll([
        'items[0].id: missing (letters, digits, _ and -, up to 40)',
        'items[1].id: "bad id!" must be 1-40 letters, digits, _ or -',
        'items[1].film: must not be empty',
        'items[2].in_s: -1 must be a number of seconds, 0 or more, or null',
        'items[2].subtitles: must be a list of files',
        'items[2].aid: 0 must be a whole number 1..99',
        'items[2].fps: 500.0 must be 1..240',
        'items[3]: must be an object',
      ]));
    });

    test('wrong types', () {
      final j = _base();
      j['title'] = 3;
      j['blackout_keeps_sound'] = 'yes';
      j['audio'] = {'output': 'speakers'};
      j['holding_picture'] = '';
      expect(_problems(j), containsAll([
        'title: 3 must be text',
        'blackout_keeps_sound: "yes" must be true or false',
        'audio.output: "speakers" is not one of auto, hub, hall, laptop, card, null',
        'holding_picture: must not be empty (use null for none)',
      ]));
    });
  });

  group('timed starts (P2)', () {
    test('schedule and start_mode are read; defaults without them', () {
      final j = _base()
        ..['schedule'] = {'date': '2026-10-03', 'time_zone': 'Europe/Athens', 'arm_min': 20, 'later': 1};
      ((j['items'] as List)[0] as Map)['start_mode'] = 'auto';
      final s = ShowFile.parse(jsonEncode(j));
      expect(s.schedule.date, const ShowDate(2026, 10, 3));
      expect(s.schedule.armMin, 20);
      expect(s.schedule.extra, {'later': 1});
      expect(s.items[0].startMode, StartMode.auto);
      expect(s.items[1].startMode, StartMode.go);
      final d = ShowFile.parse(_full);
      expect(d.schedule.date, isNull);
      expect(d.schedule.armMin, 15);
      final back = jsonDecode(ShowFile.encode(s)) as Map<String, Object?>;
      expect(back['schedule'], {'later': 1, 'date': '2026-10-03', 'time_zone': 'Europe/Athens', 'arm_min': 20});
      expect(((back['items'] as List)[0] as Map)['start_mode'], 'auto');
      expect(((back['items'] as List)[1] as Map).containsKey('start_mode'), isFalse, reason: 'go is the default');
    });

    test('bad values name their field', () {
      final j = _base()..['schedule'] = {'date': '2026-02-30', 'time_zone': 'Europe/Berlin', 'arm_min': 0};
      ((j['items'] as List)[0] as Map)['start_mode'] = 'now';
      final p = _problems(j);
      expect(p, contains(startsWith('schedule.date: "2026-02-30"')));
      expect(p, contains(startsWith('schedule.time_zone: "Europe/Berlin" is not known')));
      expect(p, contains(startsWith('schedule.arm_min: 0')));
      expect(p, contains('items[0].start_mode: "now" is not one of go, auto'));
      expect(_problems(_base()..['schedule'] = 'tonight'), ['schedule: must be an object']);
    });
  });

  test('size and sha256 of a film (P2): read, checked, written back in lower case', () {
    final j = _base();
    ((j['items'] as List)[0] as Map)
      ..['size'] = 1234
      ..['sha256'] = 'AB' * 32;
    final s = ShowFile.parse(jsonEncode(j));
    expect(s.items[0].size, 1234);
    expect(s.items[0].sha256, 'ab' * 32);
    final back = (jsonDecode(ShowFile.encode(s))['items'] as List)[0] as Map;
    expect(back['size'], 1234);
    expect(back['sha256'], 'ab' * 32);
    ((j['items'] as List)[0] as Map)
      ..['size'] = -1
      ..['sha256'] = 'xyz';
    expect(_problems(j), containsAll([startsWith('items[0].size: -1'), startsWith('items[0].sha256: must be 64')]));
  });

  group('saves', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('show_file_test'));
    tearDown(() async => dir.delete(recursive: true));

    test('what it read, unknown keys included, and reads it back the same', () async {
      final s = ShowFile.parse(_full);
      final path = '${dir.path}${Platform.pathSeparator}day1.show.json';
      await ShowFile.save(s, path);
      final text = await File(path).readAsString();
      final j = jsonDecode(text) as Map<String, Object?>;
      expect(j['future_key'], {'kept': true});
      expect(((j['items'] as List)[0] as Map)['note'], 'x');
      expect(((j['items'] as List)[1] as Map)['aid'], 2);
      final again = await ShowFile.load(path);
      expect(ShowFile.encode(again), ShowFile.encode(s));
      expect(again.baseDir, File(path).parent.absolute.path);
      expect(File('$path.tmp').existsSync(), isFalse, reason: 'the temporary file is renamed away');
    });

    test('atomically: the old file stays whole when the rename cannot happen', () async {
      final path = '${dir.path}${Platform.pathSeparator}day1.show.json';
      await ShowFile.save(ShowFile.parse(_full), path);
      final before = await File(path).readAsString();
      // A folder where the file should be: the write of the temporary file works, the rename fails.
      final blocked = '${dir.path}${Platform.pathSeparator}blocked';
      await Directory(blocked).create();
      await expectLater(ShowFile.save(ShowFile.parse(_full), blocked), throwsA(isA<FileSystemException>()));
      expect(File('$blocked.tmp').existsSync(), isFalse, reason: 'the temporary file is cleaned up');
      expect(await File(path).readAsString(), before);
    });

    test('0.42.1: a laptop output by its name: read, written back, kept by a rehearsal; an unknown output named', () {
      final j = _base()..['audio'] = {'output': 'laptop', 'laptop_output': 'Headphones (Realtek)', 'channels': 8};
      final s = ShowFile.parse(jsonEncode(j));
      expect((s.audio.output, s.audio.laptopOutput, s.audio.device), (AudioOutput.laptop, 'Headphones (Realtek)', null));
      final back = jsonDecode(ShowFile.encode(s)) as Map<String, Object?>;
      expect(back['audio'], containsPair('laptop_output', 'Headphones (Realtek)'));
      expect(back['audio'], containsPair('output', 'laptop'));
      final r = s.forRehearsal();
      expect((r.audio.output, r.audio.laptopOutput), (AudioOutput.laptop, 'Headphones (Realtek)'), reason: "a rehearsal's own output");
      expect(_problems(_base()..['audio'] = {'output': 'speakers'}), ['audio.output: "speakers" is not one of auto, hub, hall, laptop, card, null']);
      expect(_problems(_base()..['audio'] = {'output': 'laptop', 'laptop_output': 3}), hasLength(1));
    });

    test('a rehearsal keeps the schedule and everything else; only the window and the sound change', () {
      final j = _base()..['schedule'] = {'date': '2026-10-03', 'arm_min': 2};
      final s = ShowFile.parse(jsonEncode(j)).forRehearsal();
      expect(s.schedule.armMin, 2);
      expect(s.schedule.date, const ShowDate(2026, 10, 3));
      expect(s.projector.fullscreen, isFalse);
      expect(s.audio.output, AudioOutput.none);
      expect(s.audio.channels, 8);
      expect(s.extra, {'future_key': {'kept': true}});
      expect(s.items, hasLength(2));
    });

    test('a file saved with a byte-order mark (Notepad, PowerShell) loads', () async {
      final path = '${dir.path}${Platform.pathSeparator}bom.show.json';
      await File(path).writeAsBytes([0xEF, 0xBB, 0xBF, ...utf8.encode(_full)]);
      expect((await ShowFile.load(path)).title, 'Day 1');
    });

    test('a missing file is a problem with the reason', () async {
      await expectLater(ShowFile.load('${dir.path}/nope.show.json'),
          throwsA(isA<ShowFileException>().having((e) => e.problems.single, 'p', startsWith('cannot read the file'))));
    });
  });
}
