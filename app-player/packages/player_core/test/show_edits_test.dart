// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'load_wait.dart';

void main() {
  late Directory dir;
  late String path;
  final problems = <String>[];
  const show = Show(items: [
    ShowItem(id: 'a', film: 'a.mkv', subtitles: ['a.srt']),
    ShowItem(id: 'b', film: 'b.mkv'),
  ]);

  setUp(() async {
    problems.clear();
    dir = await Directory.systemTemp.createTemp('edits_test');
    path = '${dir.path}${Platform.pathSeparator}day.show.json';
    await File(path).writeAsString(ShowFile.encode(show));
  });
  tearDown(() async => dir.delete(recursive: true));

  ShowEvent edit(int item, String key, Object? value) =>
      ShowEvent(ShowEvent.edited, item: item, data: {'key': key, 'value': value});

  Future<Map<String, Object?>> item(String id) async {
    final root = jsonDecode(await File(path).readAsString()) as Map<String, Object?>;
    return (root['items'] as List).cast<Map<String, Object?>>().firstWhere((i) => i['id'] == id);
  }

  test('a burst of nudges is written once, after the delay; only the last value of each key', () async {
    final w = ShowEditWriter(path: () => path, onProblem: (m) => problems.add(m.en), delay: const Duration(milliseconds: 100));
    final before = File(path).lastModifiedSync();
    for (var k = 1; k <= 5; k++) {
      w.add(edit(0, 'sub_bottom', SubTrack(file: 0, delayS: k / 10).toJson()), show);
    }
    w.add(edit(1, 'out_s', 12.5), show);
    w.add(const ShowEvent(ShowEvent.started, item: 0), show); // not an edit
    expect(w.pending, isTrue);
    expect(File(path).lastModifiedSync(), before);
    await until(() => !w.pending, 'the write after the delay');
    expect(w.pending, isFalse);
    await w.flush(); // (waits for the writes under way)
    expect((await item('a'))['sub_bottom'], {'file': 0, 'delay_s': 0.5, 'on': true});
    expect((await item('b'))['out_s'], 12.5);
    expect(problems, isEmpty);
    w.dispose();
  });

  test('flush writes at once (another show opens, the app quits)', () async {
    final w = ShowEditWriter(path: () => path, onProblem: (m) => problems.add(m.en), delay: const Duration(hours: 1));
    w.add(edit(1, 'in_s', 3.0), show);
    await w.flush();
    expect((await item('b'))['in_s'], 3.0);
  });

  test('no show file, or one that cannot be written: the operator is told', () async {
    final none = ShowEditWriter(path: () => null, onProblem: (m) => problems.add(m.en));
    none.add(edit(0, 'in_s', 1.0), show);
    await none.flush();
    expect(problems.single, contains('not saved: no show file is open'));
    problems.clear();
    final bad = ShowEditWriter(path: () => path, onProblem: (m) => problems.add(m.en));
    bad.add(edit(0, 'out_s', -4), show); // breaks the file: refused, nothing written
    await bad.flush();
    expect(problems.single, contains('could not be written'));
    expect((await item('a')).containsKey('out_s'), isTrue);
    expect((await item('a'))['out_s'], isNull);
  });
}
