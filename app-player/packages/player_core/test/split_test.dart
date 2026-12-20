// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.14.0 (P11c): a film split in the playlist with an intermission between its parts. The split
/// (the cut's frame in the first part, the overlap on a frame, the fades, the titles in English and
/// Greek, the ids, the end actions, the cues at the same moment of the film), splitting a part again,
/// JOIN PARTS (one film again), the exact undo of each, the intermission item in the show file and
/// the file's version (2 only with an intermission, so older players still open the others).
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  late String path;
  final sep = Platform.pathSeparator;

  Map<String, Object?> root(List<Map<String, Object?>> items) => {
        'format': 'ecoframes-show',
        'version': 1,
        'title': 'Day 1',
        'cue_targets': {
          'desk': {'address': '127.0.0.1', 'port': 9000},
        },
        'items': items,
      };

  Map<String, Object?> salt({List<Object?>? cues}) => {
        'id': 'salt',
        'title': 'Salt',
        'film': 'salt.mkv',
        'subtitles': ['salt.el.srt'],
        'in_s': 30.0,
        'out_s': 5400.0,
        'end_action': 'holding',
        'start_at': '21:00',
        'aid': 2,
        'fps': 23.976,
        'sub_bottom': {'file': 0, 'delay_s': 0.3, 'on': true},
        'my_key': 'kept',
        'cues': ?cues,
      };

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('split_test');
    path = '${dir.path}${sep}show.json';
  });
  tearDown(() async => dir.delete(recursive: true));

  void write(Map<String, Object?> r) => File(path).writeAsStringSync(ShowFile.encodeRaw(r));
  Map<String, Object?> raw() => jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>;
  List<Map<String, Object?>> items() => [for (final i in raw()['items'] as List) i as Map<String, Object?>];

  test('a split: part 1 to the cut with a fade out, the intermission, part 2 from 5 s before the cut', () {
    write(root([salt(), {'id': 'short', 'film': 'short.mkv'}]));
    final r = ShowEditor.editFileSync(path, const SplitItem('salt', cutS: 3725.042, rate: FrameRate.fps23976));
    final it = items();
    expect([for (final i in it) i['id']], ['salt', 'salt-intermission', 'salt-part2', 'short']);
    final p1 = it[0], inter = it[1], p2 = it[2];
    // Part 1: the id, the film, the timed start and the in point stay; it ends at the cut.
    expect(p1['title'], 'Salt - Part 1/2');
    expect(p1['in_s'], 30.0);
    expect(p1['out_s'], 3725.042);
    expect(p1['start_at'], '21:00');
    expect(p1['fade_out_s'], 2.0);
    expect(p1['end_action'], 'next', reason: 'on to the intermission');
    expect(p1['split'], {'group': 'salt', 'part': 1, 'of': 2, 'title': 'Salt'});
    expect(p1['my_key'], 'kept');
    // The intermission between them.
    expect(inter, {
      'id': 'salt-intermission',
      'kind': 'intermission',
      'title': 'Intermission',
      'intermission': {'length_s': 900, 'end': 'go', 'music': null, 'music_volume': 70},
    });
    // Part 2: 5 s (120 frames at 23.976) before the cut, on a frame; the rest as the film had it.
    final cutFrame = Timecode.frameAt(3725.042 + 1e-6, FrameRate.fps23976);
    expect(p2['in_s'], frameStartMs(cutFrame - 120, FrameRate.fps23976));
    expect(3725.042 - (p2['in_s'] as num), inInclusiveRange(5.0, 5.0 + 1 / 23.976 + 0.001));
    expect(p2['out_s'], 5400.0);
    expect(p2['end_action'], 'holding');
    expect(p2.containsKey('start_at'), isFalse);
    expect(p2['fade_in_s'], 2.0);
    expect(p2['title'], 'Salt - Part 2/2');
    expect(p2['split'], {'group': 'salt', 'part': 2, 'of': 2, 'title': 'Salt', 'cut_s': 3725.042});
    // Shared: the subtitles, their offset, the audio track, the rate, the film.
    for (final k in ['film', 'subtitles', 'sub_bottom', 'aid', 'fps', 'my_key']) {
      expect(p2[k], p1[k], reason: k);
    }
    expect(raw()['version'], 2, reason: 'an intermission item: version 2');
    final after = r.after;
    expect(after.items[1].isIntermission, isTrue);
    expect(after.items[2].split?.cutS, 3725.042);
    expect(after.items[0].fadeOutS, 2);
    expect(after.items[2].fadeInS, 2);
  });

  test('Greek titles; without an intermission part 1 waits for Play; the operator\'s own titles', () {
    write(root([salt()]));
    ShowEditor.editFileSync(path, const SplitItem('salt', cutS: 3000, intermission: null, lang: 'el'));
    var it = items();
    expect([for (final i in it) i['title']], ['Salt - Μέρος 1/2', 'Salt - Μέρος 2/2']);
    expect(it[0]['end_action'], 'cue_next');
    expect(raw()['version'], 1, reason: 'no intermission: an older player still opens it');
    write(root([salt()]));
    ShowEditor.editFileSync(path, const SplitItem('salt', cutS: 3000, titleBefore: 'Salt (first half)', titleAfter: 'Salt (second half)'));
    it = items();
    expect(it[0]['title'], 'Salt (first half)');
    expect(it[2]['title'], 'Salt (second half)');
  });

  test('the cut must leave 10 s each side; never an intermission split', () {
    final item = ShowFile.parse(jsonEncode(root([salt()]))).items.single;
    expect(splitProblem(item, 35)?.code, 'split.too_early');
    expect(splitProblem(item, 5395)?.code, 'split.too_late');
    expect(splitProblem(item, 3000), isNull);
    final open = ShowFile.parse(jsonEncode(root([{'id': 'a', 'film': 'a.mkv'}]))).items.single;
    expect(splitProblem(open, 95, duration: 100)?.code, 'split.too_late');
    expect(splitProblem(open, 95), isNull, reason: 'the length unknown: only the start counts');
    expect(splitProblem(ShowItem.intermissionItem(id: 'x'), 50)?.code, 'split.intermission');
    write(root([salt()]));
    expect(() => ShowEditor.editFileSync(path, const SplitItem('salt', cutS: 35)), throwsA(isA<ShowFileException>()));
  });

  test('the overlap: on a frame, never before the film\'s in point; 25 fps and to the millisecond', () {
    expect(overlapInPoint(100, 5, rate: FrameRate.fps25), 95.0);
    expect(overlapInPoint(100, 5, rate: FrameRate.fps25, notBefore: 97), 97.0);
    expect(overlapInPoint(100.48, 0, rate: FrameRate.fps25), 100.48);
    expect(overlapInPoint(100.5, 0, rate: FrameRate.fps25), 100.48, reason: 'the frame the cut falls in');
    expect(overlapInPoint(100.0005, 5), 95.001);
  });

  test('cues stay at the same moment of the film: on the part that plays it', () {
    write(root([
      salt(cues: [
        {'at': 'start-300', 'prompt': 'Doors close'},
        {'at': 'start', 'osc': {'target': 'desk', 'path': '/lights/down'}},
        {'at': 'start+600', 'prompt': 'Check the sound'},
        {'at': 'start+4000', 'prompt': 'Late in the film'},
        {'at': 'end-60', 'prompt': 'One minute left'},
        {'at': 'end-3000', 'prompt': 'Before the cut, counted from the end'},
        {'at': 'end', 'osc': {'target': 'desk', 'path': '/lights/up'}},
      ])
    ]));
    ShowEditor.editFileSync(path, const SplitItem('salt', cutS: 3000, rate: FrameRate.fps25));
    final it = items();
    List<String> ats(Map<String, Object?> m) => [for (final c in (m['cues'] as List? ?? const [])) '${(c as Map)['at']}'];
    // in 30; part 2 starts at 2995. start+4000 = 4030 s -> part 2's start+1035; end-3000 = 2400 s -> part 1's end-600.
    expect(ats(it[0]), ['start-300', 'start', 'start+600', 'end-600']);
    expect(ats(it[2]), ['start+1035', 'end-60', 'end']);
    expect(ShowFile.parse(File(path).readAsStringSync()).items, hasLength(3), reason: 'every cue still checks');
  });

  test('a part split again: three parts, the group renumbered, generated titles follow', () {
    write(root([salt()]));
    ShowEditor.editFileSync(path, const SplitItem('salt', cutS: 2000, rate: FrameRate.fps25));
    ShowEditor.editFileSync(path, const SplitItem('salt-part2', cutS: 4000, rate: FrameRate.fps25));
    final it = items();
    expect([for (final i in it) i['id']], ['salt', 'salt-intermission', 'salt-part2', 'salt-intermission-2', 'salt-part3']);
    expect([for (final i in it) i['title']],
        ['Salt - Part 1/3', 'Intermission', 'Salt - Part 2/3', 'Intermission', 'Salt - Part 3/3']);
    expect((it[2]['split'] as Map)['cut_s'], 2000, reason: 'part 2 keeps where it began');
    expect(it[2]['out_s'], 4000);
    expect((it[4]['split'] as Map)['cut_s'], 4000);
    expect([for (final i in it) if (i['split'] != null) (i['split'] as Map)['of']], [3, 3, 3]);
  });

  test('JOIN PARTS: one film again (its title, its out point, its end action, version 1)', () {
    write(root([salt(), {'id': 'short', 'film': 'short.mkv'}]));
    ShowEditor.editFileSync(path, const SplitItem('salt', cutS: 3000, rate: FrameRate.fps25));
    ShowEditor.editFileSync(path, const JoinParts('salt'));
    final it = items();
    expect([for (final i in it) i['id']], ['salt', 'short']);
    final s = it[0];
    expect(s['title'], 'Salt');
    expect(s['out_s'], 5400.0);
    expect(s['end_action'], 'holding');
    expect(s.containsKey('split'), isFalse);
    expect(s.containsKey('fade_out_s'), isFalse);
    expect(raw()['version'], 1);
    // Three parts, the first two joined: two parts left.
    ShowEditor.editFileSync(path, const SplitItem('salt', cutS: 2000, rate: FrameRate.fps25));
    ShowEditor.editFileSync(path, const SplitItem('salt-part2', cutS: 4000, rate: FrameRate.fps25));
    ShowEditor.editFileSync(path, const JoinParts('salt'));
    final it2 = items();
    expect([for (final i in it2) i['id']], ['salt', 'salt-intermission-2', 'salt-part3', 'short']);
    expect([for (final i in it2) i['title']], ['Salt - Part 1/2', 'Intermission', 'Salt - Part 2/2', null]);
    expect(it2[0]['out_s'], 4000);
    expect(() => ShowEditor.editFileSync(path, const JoinParts('salt-part3')), throwsA(isA<ShowFileException>()),
        reason: 'the last part has none after it');
  });

  test('Ctrl+Z: the items exactly as they were, after a split and after a join', () {
    write(root([salt(cues: [{'at': 'end-60', 'prompt': 'One minute'}]), {'id': 'short', 'film': 'short.mkv'}]));
    final before = File(path).readAsStringSync();
    final r = ShowEditor.editFileSync(path, const SplitItem('salt', cutS: 3000, rate: FrameRate.fps25));
    ShowEditor.editFileSync(path, r.undo!);
    expect(File(path).readAsStringSync(), before);
    final s = ShowEditor.editFileSync(path, const SplitItem('salt', cutS: 3000, rate: FrameRate.fps25));
    final split = File(path).readAsStringSync();
    final j = ShowEditor.editFileSync(path, const JoinParts('salt'));
    ShowEditor.editFileSync(path, j.undo!);
    expect(File(path).readAsStringSync(), split);
    expect(s.kind, 'split');
    expect(j.undo!.what, 'join');
  });

  test('an intermission added by itself; the intermission item in the show file', () {
    write(root([{'id': 'a', 'film': 'a.mkv'}, {'id': 'b', 'film': 'b.mkv'}]));
    ShowEditor.editFileSync(
        path,
        const AddIntermission(
            at: 1,
            lang: 'el',
            plan: IntermissionPlan(config: IntermissionConfig(lengthS: 1200, end: IntermissionEnd.auto, music: 'lounge.mp3'))));
    final s = ShowFile.parse(File(path).readAsStringSync());
    final i = s.items[1];
    expect(i.isIntermission, isTrue);
    expect(i.title, 'Διάλειμμα');
    expect(i.intermission!.lengthS, 1200);
    expect(i.intermission!.end, IntermissionEnd.auto);
    expect(i.intermission!.music, 'lounge.mp3');
    expect(i.film, '');
    expect(raw()['version'], 2);
    expect(ShowFile.encode(s), contains('"version": 2'));
    expect(ShowFile.encode(s.copyWith(items: [s.items[0]])), contains('"version": 1'));
    // Round trip of the item.
    expect(ShowFile.encodeItem(i), (items()[1]));
  });

  test('the loader refuses a bad intermission or split, and a film key on an intermission', () {
    List<String> problems(Map<String, Object?> item) => ShowFile.itemProblems(item);
    expect(problems({'id': 'x', 'kind': 'break'}), contains(contains('kind: "break" is not one of film, intermission')));
    expect(problems({'id': 'x', 'kind': 'intermission', 'film': 'a.mkv'}), [contains('film: an intermission has no film')]);
    expect(problems({'id': 'x', 'kind': 'intermission', 'intermission': {'length_s': 10}}), [contains('length_s: 10 must be a whole number 60..7200')]);
    expect(problems({'id': 'x', 'kind': 'intermission', 'intermission': {'end': 'later'}}), [contains('end: "later" is not one of go, auto')]);
    expect(problems({'id': 'x', 'kind': 'intermission', 'intermission': {'music_volume': 0}}), [contains('music_volume')]);
    expect(problems({'id': 'x', 'kind': 'intermission'}), isEmpty, reason: 'every setting has its default');
    expect(problems({'id': 'x', 'film': 'a.mkv', 'fade_in_s': 12}), [contains('fade_in_s: 12 must be a number of seconds, 0..10')]);
    expect(problems({'id': 'x', 'film': 'a.mkv', 'split': {'group': 'x', 'part': 2, 'of': 2}}), [contains('cut_s: missing')]);
    expect(problems({'id': 'x', 'film': 'a.mkv', 'in_s': 50, 'split': {'group': 'x', 'part': 2, 'of': 2, 'cut_s': 40}}),
        [contains('must not be before in_s')]);
    expect(problems({'id': 'x', 'film': 'a.mkv', 'split': {'group': 'x', 'part': 3, 'of': 2}}), contains(contains('part: 3 must be 1..2')));
  });

  test('an older show file loads as before: version 1, no new keys written back', () {
    const text = '{"format":"ecoframes-show","version":1,"title":"t","items":[{"id":"a","film":"a.mkv"}]}';
    final s = ShowFile.parse(text);
    final out = ShowFile.encode(s);
    expect(out, contains('"version": 1'));
    for (final k in ['fade_in_s', 'fade_out_s', 'split', 'kind', 'intermission']) {
      expect(out, isNot(contains('"$k"')), reason: k);
    }
  });
}
