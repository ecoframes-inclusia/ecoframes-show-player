// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.50.0 (P16, item 23e): the undo of an edit also puts back the playlist's order (a move) and the show's own
/// settings (EditSettings), on a real show file.
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  late String path;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('undo_order_');
    path = '${dir.path}${Platform.pathSeparator}show.json';
    File(path).writeAsStringSync(jsonEncode({
      'format': 'ecoframes-show',
      'version': 1,
      'title': 'Day 1',
      'items': [
        {'id': 'a', 'film': 'a.mkv'},
        {'id': 'b', 'film': 'b.mkv'},
        {'id': 'c', 'film': 'c.mkv'},
      ],
    }));
  });
  tearDown(() => dir.deleteSync(recursive: true));

  List<String> ids() => [for (final i in ShowFile.parse(File(path).readAsStringSync(), baseDir: dir.path).items) i.id];

  test('a move: the undo puts the order back, its own undo moves it again', () {
    final r = ShowEditor.editFileSync(path, const MoveItem('a', 2));
    expect(ids(), ['b', 'c', 'a']);
    final u = r.undo!;
    expect(u.order, ['a', 'b', 'c']);
    expect(u.top, isNull);
    final back = ShowEditor.editFileSync(path, u);
    expect(ids(), ['a', 'b', 'c']);
    ShowEditor.editFileSync(path, back.undo!);
    expect(ids(), ['b', 'c', 'a'], reason: 'redo');
  });

  test("the show's settings: the undo puts the title back; the items stay", () {
    final r = ShowEditor.editFileSync(path, const EditSettings({'title': 'Day 2'}));
    expect(ShowFile.parse(File(path).readAsStringSync(), baseDir: dir.path).title, 'Day 2');
    final u = r.undo!;
    expect(u.top, isNotNull);
    expect(u.order, isNull);
    ShowEditor.editFileSync(path, u);
    final show = ShowFile.parse(File(path).readAsStringSync(), baseDir: dir.path);
    expect(show.title, 'Day 1');
    expect(ids(), ['a', 'b', 'c']);
  });

  test("the settings' undo holds only what the edit changed; a key it added goes again", () {
    final r = ShowEditor.editFileSync(path, const EditSettings({'title': 'Day 2', 'sync': {'projector_lag_ms': 70}}));
    final top = r.undo!.top!;
    expect(top.keys.toSet(), {'title', 'sync'});
    expect(top['title'], 'Day 1');
    expect(identical(top['sync'], deleteKey), isTrue, reason: 'the file had no sync before');
    ShowEditor.editFileSync(path, r.undo!);
    final root = jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>;
    expect(root.containsKey('sync'), isFalse);
    expect(root['title'], 'Day 1');
  });
  test('an edit of one item only: no order and no settings in its undo', () {
    final r = ShowEditor.editFileSync(path, EditItem('b', {'title': 'Bee'}));
    expect(r.undo!.order, isNull);
    expect(r.undo!.top, isNull);
    expect(r.undo!.restore.keys, ['b']);
  });
}
