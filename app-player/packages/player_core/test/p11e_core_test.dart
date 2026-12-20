// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.16.0 (P11e) pure parts: several items' keys in one write and its exact undo, the end action of a
/// multi-selection, Auto-play all (every film then the next but the last; a film before a timed
/// start and the intermissions keep their own), the overlap of a split film's part, the playlist's
/// multi-selection, and the engine's rule for the film on the projector under a multi-item edit.
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_mpv.dart';

const _items = [
  ShowItem(id: 'a', film: 'a.mkv', endAction: EndAction.holding, startAt: ClockTime(21, 0)),
  ShowItem(id: 'b', film: 'b.mkv', endAction: EndAction.cueNext),
  ShowItem(id: 'c', film: 'c.mkv', endAction: EndAction.next),
  ShowItem(id: 'd', film: 'd.mkv', endAction: EndAction.black),
  ShowItem(id: 'e', film: 'e.mkv', endAction: EndAction.hold),
];

Show _show([List<ShowItem> items = _items]) => Show(title: 't', items: items);

Map<String, Object?> _root(Show s) => jsonDecode(ShowFile.encode(s)) as Map<String, Object?>;

/// [edit] on [s] as the app writes it: the result with the raw items for the undo.
EditResult _apply(Show s, ShowEdit edit) {
  final root = _root(s);
  final next = edit.applyTo(root);
  final after = ShowFile.parse(ShowFile.encodeRaw(next));
  List<Map<String, Object?>> raw(Map<String, Object?> r) => [for (final i in r['items']! as List) i as Map<String, Object?>];
  return EditResult(ShowFile.parse(ShowFile.encodeRaw(root)), after, rawBefore: raw(root), rawAfter: raw(next), kind: edit.kind);
}

void main() {
  group('EditItems', () {
    test('several items in one write; the undo puts every one back exactly', () {
      final r = _apply(
        _show(),
        EditItems({
          'b': {'end_action': 'next', 'title': 'B'},
          'd': {'end_action': 'next', 'fade_out_s': 2},
        }),
      );
      final b = r.after.items[1], d = r.after.items[3];
      expect([b.endAction, b.title, d.endAction, d.fadeOutS], [EndAction.next, 'B', EndAction.next, 2]);
      expect(r.after.items[0].endAction, EndAction.holding, reason: 'the others untouched');
      expect(r.kind, 'items');
      final undo = r.undo!;
      expect(undo.restore.keys, unorderedEquals(['b', 'd']));
      final back = _apply(r.after, undo);
      expect(ShowFile.encode(back.after), ShowFile.encode(_show()));
    });

    test('a removed key, the id refused, the log keeps the values', () {
      final r = _apply(
        _show(),
        EditItems({
          'a': {'start_at': deleteKey},
        }),
      );
      expect(r.after.items[0].startAt, isNull);
      expect(
        () => EditItems({
          'a': {'id': 'x'},
        }),
        throwsArgumentError,
      );
      expect(
        EditItems({
          'a': {'start_at': deleteKey},
        }).toLog(),
        {
          'items': {
            'a': {'start_at': null},
          },
        },
      );
    });

    test('an unknown id: the file problem, nothing written', () {
      expect(
        () => EditItems({
          'zz': {'title': 'x'},
        }).applyTo(_root(_show())),
        throwsA(isA<ShowFileException>()),
      );
    });
  });

  group('the end action of a multi-selection', () {
    test('the films that differ change; the ones that have it and the intermissions are named', () {
      final items = [..._items.take(3), ShowItem.intermissionItem(id: 'i'), ..._items.skip(3)];
      final p = endActionPlan(_show(items), ['a', 'b', 'c', 'i'], EndAction.next);
      expect(p.changed, ['a', 'b']);
      expect(p.same, ['c']);
      expect(p.intermissions, ['i']);
      expect(p.action, EndAction.next);
      final r = _apply(_show(items), p.edit!);
      expect([for (final it in r.after.items) it.endAction.json], ['next', 'next', 'next', 'holding', 'black', 'hold']);
      expect(endActionPlan(_show(), ['c'], EndAction.next).edit, isNull, reason: 'nothing to change');
    });
  });

  group('Auto-play all', () {
    test('every film then the next but the last, which keeps its own', () {
      final p = autoPlayPlan(_show());
      expect(p.changed, ['a', 'b', 'd']);
      expect(p.same, ['c']);
      expect(p.lastId, 'e');
      expect(p.keptTimed, isEmpty);
      final r = _apply(_show(), p.edit!);
      expect([for (final it in r.after.items) it.endAction], [...List.filled(4, EndAction.next), EndAction.hold]);
      expect(autoPlayPlan(r.after).edit, isNull, reason: 'a second time: nothing to change');
    });

    test('a film before an item with a start time and the intermissions keep their own', () {
      final items = [
        const ShowItem(id: 'a', film: 'a.mkv'),
        const ShowItem(id: 'b', film: 'b.mkv', endAction: EndAction.black),
        const ShowItem(id: 'c', film: 'c.mkv', startAt: ClockTime(22, 30)),
        ShowItem.intermissionItem(id: 'i'),
        const ShowItem(id: 'd', film: 'd.mkv'),
      ];
      final p = autoPlayPlan(_show(items));
      expect(p.changed, ['a', 'c']);
      expect(p.keptTimed, ['b']);
      expect(p.intermissions, ['i']);
      expect(p.lastId, 'd');
      expect(autoPlayPlan(const Show()).edit, isNull, reason: 'an empty list');
      expect(
        autoPlayPlan(_show(const [ShowItem(id: 'x', film: 'x.mkv')])).changed,
        isEmpty,
        reason: 'one item: the last',
      );
    });
  });

  group('the overlap of a part', () {
    test('the cut minus the in point, parts after the first only; typed values checked', () {
      const p2 = ShowItem(
        id: 'p2',
        film: 'f.mkv',
        inS: 595,
        split: SplitInfo(group: 'f', part: 2, of: 2, cutS: 600),
      );
      const p1 = ShowItem(
        id: 'f',
        film: 'f.mkv',
        outS: 600,
        split: SplitInfo(group: 'f', part: 1, of: 2),
      );
      expect(partOverlap(p2), 5);
      expect(partOverlap(p1), isNull);
      expect(partOverlap(const ShowItem(id: 'x', film: 'x.mkv')), isNull);
      expect(overlapProblem('2,5'), isNull);
      expect(overlapProblem('x')?.code, 'edit.overlap_number');
      expect(overlapProblem('61')?.code, 'edit.overlap_range');
      expect(overlapProblem('-1')?.code, 'edit.overlap_range');
      expect(overlapInPoint(600, 2.5), 597.5);
    });
  });

  group('the multi-selection', () {
    final items = _items;
    test('Shift: a range from the anchor, grown and shrunk; the order of the list', () {
      var s = PlaylistSelection.single.range(items, 1, 3);
      expect(s.multi, isTrue);
      expect(s.orderedIds(items, 3), ['b', 'c', 'd']);
      expect(s.anchor, 'b');
      s = s.range(items, 3, 0);
      expect(s.orderedIds(items, 0), ['a', 'b']);
      s = s.range(items, 0, 1);
      expect(s.multi, isFalse, reason: 'back to the anchor alone');
      expect(s.indexes(items, 1), [1]);
    });

    test('Ctrl: one added or taken out; the focus moves to a selected one', () {
      var s = PlaylistSelection.single.toggle(items, 0, 3);
      expect(s.orderedIds(items, 3), ['a', 'd']);
      s = s.toggle(items, 3, 4);
      expect(s.orderedIds(items, 4), ['a', 'd', 'e']);
      s = s.toggle(items, 4, 3);
      expect(s.orderedIds(items, 4), ['a', 'e']);
      expect(s.focusAfter(items, 3), 4, reason: 'the nearest selected');
      s = s.toggle(items, 4, 4);
      expect(s.multi, isFalse);
    });

    test('Ctrl+A every item; a focus outside it, or removed items, end it', () {
      final s = PlaylistSelection.single.all(items, 2);
      expect(s.orderedIds(items, 2), ['a', 'b', 'c', 'd', 'e']);
      expect(s.pruned(items, 2), s);
      expect(PlaylistSelection.single.range(items, 0, 1).pruned(items, 3).multi, isFalse, reason: 'Up/Down left it');
      final fewer = [items[0], items[1]];
      expect(s.pruned(fewer, 0).orderedIds(fewer, 0), ['a', 'b']);
      expect(s.pruned([items[0]], 0).multi, isFalse);
      expect(PlaylistSelection.single.all([items[0]], 0).multi, isFalse);
    });
  });

  group('the engine: the film on the projector under a multi-item edit', () {
    late Directory dir;
    late FakeMpv mpv;
    late MpvIpc ipc;
    late ShowEngine engine;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('p11e_core_test');
      for (final n in ['a.mkv', 'b.mkv', 'c.mkv']) {
        await File('${dir.path}${Platform.pathSeparator}$n').writeAsString('x');
      }
      mpv = FakeMpv();
      ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
      engine = ShowEngine(
        show: Show(
          audio: const AudioConfig(output: AudioOutput.none),
          baseDir: dir.path,
          items: const [
            ShowItem(id: 'a', film: 'a.mkv'),
            ShowItem(id: 'b', film: 'b.mkv'),
            ShowItem(id: 'c', film: 'c.mkv'),
          ],
        ),
        audioCheckTimeout: const Duration(milliseconds: 300),
      );
      await engine.bind(ipc, reattached: false);
      await settle();
    });
    tearDown(() async {
      await engine.dispose();
      await ipc.close();
      await dir.delete(recursive: true);
    });

    test('its film cannot change; its end action and the others can', () async {
      await engine.cue(1);
      await settle(20);
      expect(
        () => engine.checkEdit(
          EditItems({
            'a': {'end_action': 'next'},
            'b': {'film': 'c.mkv'},
          }),
        ),
        throwsA(isA<EngineRefused>().having((e) => e.msg.code, 'code', 'engine.edit_film_loaded')),
      );
      engine.checkEdit(
        EditItems({
          'a': {'film': 'c.mkv'},
          'b': {'end_action': 'next'},
        }),
      );
    });
  });
}
