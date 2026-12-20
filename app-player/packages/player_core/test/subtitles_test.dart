// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  group('SRT', () {
    test('numbers, times, lines; a BOM, CRLF, "." for ",", a missing blank line', () {
      const srt = '﻿1\r\n00:00:01,000 --> 00:00:02,500\r\nΚαλησπέρα\r\n<i>σε όλους</i>\r\n\r\n'
          '2\n00:00:03.2 --> 00:00:04.000\nB\n3\n00:01:00,000 --> 01:00:00,010\nC\n\n\n';
      final c = parseSrt(srt);
      expect(c, hasLength(3));
      expect(c[0].number, 1);
      expect(c[0].start, const Duration(seconds: 1));
      expect(c[0].end, const Duration(seconds: 2, milliseconds: 500));
      expect(c[0].lines, ['Καλησπέρα', '<i>σε όλους</i>']);
      expect(c[1].start, const Duration(seconds: 3, milliseconds: 200));
      expect(c[1].lines, ['B'], reason: 'the next cue starts without a blank line');
      expect(c[2].number, 3);
      expect(c[2].end, const Duration(hours: 1, milliseconds: 10));
    });

    test('the research test files (A00.. at 1 s each)', () {
      String t(int s) => '00:00:${s.toString().padLeft(2, '0')},000';
      final c = parseSrt(List.generate(10, (i) => '${i + 1}\n${t(i)} --> ${t(i + 1)}\nA0$i\n').join('\n'));
      expect(c, hasLength(10));
      expect(c[6].lines, ['A06']);
    });
  });

  group('the Greek norms: 42 characters a line, 2 lines', () {
    SrtCue cue(int n, List<String> lines) => SrtCue(number: n, start: Duration.zero, end: Duration.zero, lines: lines);

    test('42 characters pass, 43 do not; Greek letters count one each; tags do not count', () {
      final ok42 = 'α' * 42;
      final c = [
        cue(1, [ok42, 'b']),
        cue(2, ['α' * 43]),
        cue(3, ['<i>${'β' * 42}</i>', '{\\an8}x']),
        cue(4, ['a', 'b', 'c']),
      ];
      final issues = checkNorms(c);
      expect(issues.map((e) => e.toString()), ['#2 a line of 43 characters', '#4 3 lines']);
      final s = normsSummary('film.el.srt', c, issues)!;
      expect(s, contains('2 of 4 subtitles break the norms (42 characters a line, 2 lines)'));
      expect(s, contains('#2 a line of 43 characters'));
      expect(normsSummary('x', c, const []), isNull);
    });
  });

  group('ASS', () {
    final cues = [
      const SrtCue(number: 1, start: Duration(milliseconds: 1004), end: Duration(milliseconds: 2506), lines: ['<i>Γεια</i>', 'σου']),
      const SrtCue(number: 2, start: Duration(hours: 1, minutes: 2, seconds: 3), end: Duration(hours: 1, minutes: 2, seconds: 4), lines: ['<font color="#ff0000">x</font> <b>y</b>']),
    ];

    test('the bottom track at the bottom centre, the top track at the top centre, each in its look', () {
      final b = toAss(cues, SubStyle.bottomDefault, SubRole.bottom, source: 'film.el.srt');
      expect(b, contains('PlayResY: 1080'));
      expect(b, contains('Style: bottom,Arial,54,&H00FFFFFF,&H000000FF,&H00000000,&H80000000,0,0,0,0,100,100,0,0,1,2.5,0,2,80,80,50,1'));
      expect(b, contains(r'Dialogue: 0,0:00:01.00,0:00:02.51,bottom,,0,0,0,,{\i1}Γεια{\i0}\Nσου'));
      expect(b, contains(r'Dialogue: 0,1:02:03.00,1:02:04.00,bottom,,0,0,0,,x {\b1}y{\b0}'), reason: '<font> is dropped');
      final t = toAss(cues, const SubStyle(size: 40, color: '#FFE38A', box: true, outline: 4, margin: 30), SubRole.top);
      expect(t, contains('Style: top,Arial,40,&H008AE3FF,&H000000FF,&H40000000,&H80000000,0,0,0,0,100,100,0,0,3,4,0,8,80,80,30,1'));
      expect(t, contains('0:00:01.00,0:00:02.51,top,'));
    });

    test("0.57.5/0.57.6: a line's own placement ({\\an8}, {\\an2}, \\pos, \\move) is dropped on the top track, kept on the "
        'bottom track; italics, colours and the text kept', () {
      expect(withoutPlacement(r'{\an8}Up here'), 'Up here');
      expect(withoutPlacement(r'{\an2}<i>Down</i>'), '<i>Down</i>');
      expect(withoutPlacement(r'{\i1\an7\pos(960,80)}x{\i0}'), r'{\i1}x{\i0}');
      expect(withoutPlacement(r'{\move(1,2,3,4)\org(5,6)\a6}y'), 'y');
      expect(withoutPlacement(r'{\alpha&H80&\1a&H00&}z'), r'{\alpha&H80&\1a&H00&}z', reason: 'colours, not places');
      expect(withoutPlacement('no tags {not an override}'), 'no tags {not an override}');
      final placed = [
        const SrtCue(number: 1, start: Duration.zero, end: Duration(seconds: 1), lines: [r'{\an8}<i>Γεια</i>', r'{\an8}σου']),
        const SrtCue(number: 2, start: Duration(seconds: 1), end: Duration(seconds: 2), lines: [r'{\an2\pos(960,1000)}Hello']),
      ];
      String events(String a) => a.split('\n').where((l) => l.startsWith('Dialogue:')).join('\n');
      final t = toAss(placed, SubStyle.topDefault, SubRole.top);
      expect(events(t), isNot(contains(r'\an')));
      expect(events(t), isNot(contains(r'\pos')));
      expect(events(t), contains(',top,,0,0,0,,{\\i1}Γεια{\\i0}\\Nσου'));
      expect(events(t), contains(',top,,0,0,0,,Hello'));
      expect(t, contains(',2.5,0,8,80,80,'), reason: "the top track's own alignment decides");
      final b = toAss(placed, SubStyle.bottomDefault, SubRole.bottom);
      expect(events(b), contains(r',bottom,,0,0,0,,{\an8}{\i1}Γεια{\i0}\N{\an8}σου'), reason: 'the 11-25 card: kept at the bottom track');
      expect(events(b), contains(r',bottom,,0,0,0,,{\an2\pos(960,1000)}Hello'));
      expect(b, contains(',2.5,0,2,80,80,'), reason: 'lines without a place of their own: at the bottom');
      // the spoken subtitles read the same words as before
      expect(spokenText(placed[0].lines), 'Γεια σου');
      expect(spokenText(placed[1].lines), 'Hello');
    });

    test('0.57.6: which lines put themselves at the top', () {
      expect(placesAtTop([r'{\an8}x']), isTrue);
      expect(placesAtTop([r'{\i1\an7}x']), isTrue);
      expect(placesAtTop(['a', r'{\an9}b']), isTrue);
      expect(placesAtTop([r'{\a6}x']), isTrue, reason: 'the old SSA numbers: 5..7 at the top');
      expect(placesAtTop([r'{\a2}x']), isFalse);
      expect(placesAtTop([r'{\an2}x']), isFalse);
      expect(placesAtTop([r'{\an3}x']), isFalse);
      expect(placesAtTop([r'{\an6}x']), isFalse, reason: 'the middle: clear of the top track');
      expect(placesAtTop([r'{\an2}{\an8}x']), isFalse, reason: 'the first alignment counts, as in libass');
      expect(placesAtTop([r'{\an8\pos(960,80)}x']), isFalse, reason: 'an exact place: drawn as written');
      expect(placesAtTop([r'{\alpha&H80&}x', 'plain']), isFalse);
      expect(placesAtTop(['plain']), isFalse);
    });

    test('0.57.6: a bottom line at the top goes just below the top line that shows with it, and only then', () {
      SrtCue c(int n, int from, int to, List<String> l) =>
          SrtCue(number: n, start: Duration(seconds: from), end: Duration(seconds: to), lines: l);
      const look = SubStyle(size: 46, outline: 2.5, margin: 50, color: '#FFE38A');
      final top = TopTrackArea(look, cues: [
        c(1, 10, 12, ['One line']),
        c(2, 30, 33, ['Two', 'lines']),
        c(3, 50, 52, ['A' * 120]), // wraps: 120 * 46 * 0.55 / 1760 = 1.7 -> 2 lines
      ]);
      // edge = 50 + lines * 46 * 1.15 + 5; the bottom line 54 * 0.25 = 13.5 below it
      final bottom = [
        c(1, 11, 13, [r'{\an8}Πάνω']), // with cue 1: 50 + 52.9 + 5 + 13.5 = 121.4
        c(2, 31, 32, [r'{\an8}Πάνω']), // with cue 2: 50 + 105.8 + 5 + 13.5 = 174.3
        c(3, 50, 51, [r'{\an8}Πάνω']), // with cue 3 (wrapped)
        c(4, 20, 22, [r'{\an8}Πάνω']), // no top line from 7 to 25 s: where the file says
        c(5, 14, 15, [r'{\an8}Πάνω']), // 2 s after cue 1: within the offsets' slack (3 s)
        c(6, 31, 32, ['Κάτω']), // at the bottom: no change
        c(7, 31, 32, [r'{\an8\pos(960,60)}Θέση']), // an exact place: as written
      ];
      final a = toAss(bottom, SubStyle.bottomDefault, SubRole.bottom, top: top);
      expect(a, contains(r'0:00:11.00,0:00:13.00,bottom,,0,0,121,,{\an8}Πάνω'));
      expect(a, contains(r'0:00:31.00,0:00:32.00,bottom,,0,0,174,,{\an8}Πάνω'));
      expect(a, contains(r'0:00:50.00,0:00:51.00,bottom,,0,0,174,,{\an8}Πάνω'));
      expect(a, contains(r'0:00:20.00,0:00:22.00,bottom,,0,0,0,,{\an8}Πάνω'));
      expect(a, contains(r'0:00:14.00,0:00:15.00,bottom,,0,0,121,,{\an8}Πάνω'));
      expect(a, contains(r'0:00:31.00,0:00:32.00,bottom,,0,0,0,,Κάτω'));
      expect(a, contains(r'0:00:31.00,0:00:32.00,bottom,,0,0,0,,{\an8\pos(960,60)}Θέση'));
      // a track inside the film at the top: two lines, all the time
      final film = toAss([bottom[3]], SubStyle.bottomDefault, SubRole.bottom, top: const TopTrackArea(look));
      expect(film, contains(r',bottom,,0,0,174,,{\an8}Πάνω'));
      // the top track itself: never moved, its own placement dropped
      expect(toAss(bottom, look, SubRole.top, top: top), isNot(contains(r'\an8')));
      // a high top line (our 184 for English on 11-20) pushes it further down
      final high = toAss([bottom[0]], SubStyle.bottomDefault, SubRole.bottom,
          top: TopTrackArea(look.copyWith(margin: 184), cues: top.cues));
      expect(high, contains(r',bottom,,0,0,255,,{\an8}Πάνω'));
    });
  });

  group('SubtitlePreparer', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('subs_test'));
    tearDown(() async => dir.delete(recursive: true));

    test('SRT becomes an ASS file per track and look, made once; other formats pass as they are', () async {
      final src = File('${dir.path}${Platform.pathSeparator}film.el.srt');
      await src.writeAsString('1\n00:00:00,000 --> 00:00:01,000\nΑ00\n');
      final prep = SubtitlePreparer(cacheDir: '${dir.path}${Platform.pathSeparator}cache');
      final b = await prep.prepare(src.path, SubRole.bottom, SubStyle.bottomDefault);
      final t = await prep.prepare(src.path, SubRole.top, SubStyle.topDefault);
      expect(b.converted, isTrue);
      expect(b.problem, isNull);
      expect(b.path, endsWith('.ass'));
      expect(b.path, contains('film.el.bottom.'));
      expect(t.path, isNot(b.path));
      expect(await File(b.path).readAsString(), contains('Α00'));
      final made = File(b.path).lastModifiedSync();
      expect((await prep.prepare(src.path, SubRole.bottom, SubStyle.bottomDefault)).path, b.path);
      expect(File(b.path).lastModifiedSync(), made, reason: 'not made again');
      final other = await prep.prepare(src.path, SubRole.bottom, const SubStyle(size: 60));
      expect(other.path, isNot(b.path), reason: 'another look, another file');
      await src.writeAsString('1\n00:00:00,000 --> 00:00:01,000\nchanged\n');
      expect((await prep.prepare(src.path, SubRole.bottom, SubStyle.bottomDefault)).path, isNot(b.path));
      final ass = '${dir.path}${Platform.pathSeparator}film.ass';
      expect((await prep.prepare(ass, SubRole.top, SubStyle.topDefault)).path, ass);
    });

    test('0.57.6: {\\an8} on the bottom file stays at the top, below the top line; {\\an2} on the top file is dropped',
        () async {
      final sep = Platform.pathSeparator;
      final bottom = File('${dir.path}${sep}film.el.srt');
      await bottom.writeAsString('1\n00:00:00,000 --> 00:00:01,000\n{\\an8}<i>Κάτω</i>\n');
      final top = File('${dir.path}${sep}film.en.srt');
      await top.writeAsString('1\n00:00:00,000 --> 00:00:01,000\n{\\an2}Up\n');
      final prep = SubtitlePreparer(cacheDir: '${dir.path}${sep}cache');
      final area = await readTopArea(top.path, SubStyle.topDefault);
      final bp = await prep.prepare(bottom.path, SubRole.bottom, SubStyle.bottomDefault, top: area);
      final b = await File(bp.path).readAsString();
      final t = await File((await prep.prepare(top.path, SubRole.top, SubStyle.topDefault, top: area)).path).readAsString();
      // 50 + 46 * 1.15 + 5 + 54 * 0.25 = 121.4
      expect(b, contains(r',bottom,,0,0,121,,{\an8}{\i1}Κάτω{\i0}'));
      expect(t, isNot(contains(r'\an2')));
      expect(t, contains(',top,,0,0,0,,Up'));
      // without a top track: where the file says, a file of its own
      final alone = await prep.prepare(bottom.path, SubRole.bottom, SubStyle.bottomDefault);
      expect(alone.path, isNot(bp.path));
      expect(await File(alone.path).readAsString(), contains(r',bottom,,0,0,0,,{\an8}{\i1}Κάτω{\i0}'));
      // another top file: the bottom file made again
      await top.writeAsString('1\n00:00:00,000 --> 00:00:01,000\nUp\nand two\n');
      final bp2 = await prep.prepare(bottom.path, SubRole.bottom, SubStyle.bottomDefault,
          top: await readTopArea(top.path, SubStyle.topDefault));
      expect(bp2.path, isNot(bp.path));
      expect(await File(bp2.path).readAsString(), contains(r',bottom,,0,0,174,,'));
      // a bottom file with no line at the top: the same file whatever the top track (nothing new while a film plays)
      final plain = File('${dir.path}${sep}plain.el.srt');
      await plain.writeAsString('1\n00:00:00,000 --> 00:00:01,000\nΚάτω\n');
      final p1 = await prep.prepare(plain.path, SubRole.bottom, SubStyle.bottomDefault, top: area);
      final p2 = await prep.prepare(plain.path, SubRole.bottom, SubStyle.bottomDefault,
          top: await readTopArea(top.path, SubStyle.topDefault.copyWith(margin: 184)));
      final p3 = await prep.prepare(plain.path, SubRole.bottom, SubStyle.bottomDefault);
      expect({p1.path, p2.path, p3.path}, hasLength(1));
      // a top file that is not SRT, or a track inside the film: two lines assumed
      expect((await readTopArea('${dir.path}${sep}x.ass', SubStyle.topDefault)).cues, isNull);
      expect((await readTopArea(null, SubStyle.topDefault)).cues, isNull);
      expect((await readTopArea('${dir.path}${sep}nope.srt', SubStyle.topDefault)).cues, isNull);
    });

    test('not UTF-8 or missing: the original goes to mpv as it is, with the reason', () async {
      final src = File('${dir.path}${Platform.pathSeparator}w1253.srt');
      await src.writeAsBytes([...utf8.encode('1\n00:00:00,000 --> 00:00:01,000\n'), 0xC1, 0xE8, 0xE7, 0xED, 0xDC, 10]);
      final prep = SubtitlePreparer(cacheDir: dir.path);
      final p = await prep.prepare(src.path, SubRole.bottom, SubStyle.bottomDefault);
      expect(p.path, src.path);
      expect(p.converted, isFalse);
      expect(p.problem, contains('not UTF-8'));
      final missing = await prep.prepare('${dir.path}${Platform.pathSeparator}nope.srt', SubRole.top, SubStyle.topDefault);
      expect(missing.problem, contains('cannot be read'));
    });
  });
}
