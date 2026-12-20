// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.0 (G, our card "Each film its own size", 2026-11-22): a film's own subtitle look in the show file
/// (`sub_bottom.style` / `sub_top.style`: only the keys the operator changed) over the show's `subtitle_style`: parsed,
/// written back (an old file without it unchanged), the look the audience sees, the problems, and subsDiffer.
library;

import 'dart:convert';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  String file({Object? style, bool withStyle = false}) => jsonEncode({
        'format': 'ecoframes-show',
        'version': 1,
        'items': [
          {
            'id': 'a',
            'film': 'a.mkv',
            'subtitles': ['a.srt'],
            'sub_bottom': {'file': 0, 'delay_s': 0.0, 'on': true, if (withStyle) 'style': style},
          },
          {'id': 'b', 'film': 'b.mkv'},
        ],
      });

  test('an old file: no style, written back as it was', () {
    final s = ShowFile.parse(file(), baseDir: 'C:/f');
    expect(s.items[0].subBottom.style, isNull);
    expect(ShowFile.encodeItem(s.items[0])['sub_bottom'], {'file': 0, 'delay_s': 0.0, 'on': true});
    expect(s.lookOf(s.items[0], SubRole.bottom), SubStyle.bottomDefault);
    // "style": null is the show's look too
    expect(ShowFile.parse(file(withStyle: true), baseDir: 'C:/f').items[0].subBottom.style, isNull);
  });

  test("the film's own size and colour: parsed, written back, the look the audience sees", () {
    final s = ShowFile.parse(file(withStyle: true, style: {'size': 62, 'color': '#ffe38a'}), baseDir: 'C:/f');
    expect(s.items[0].subBottom.style, const SubLook(size: 62, color: '#FFE38A'));
    expect(ShowFile.encodeItem(s.items[0])['sub_bottom'], {
      'file': 0,
      'delay_s': 0.0,
      'on': true,
      'style': {'size': 62, 'color': '#FFE38A'},
    });
    // the round trip
    final again = ShowFile.parse(ShowFile.encode(s), baseDir: 'C:/f');
    expect(again.items[0].subBottom, s.items[0].subBottom);
    expect(s.lookOf(s.items[0], SubRole.bottom), SubStyle.bottomDefault.copyWith(size: 62, color: '#FFE38A'));
    expect(s.lookOf(s.items[1], SubRole.bottom), SubStyle.bottomDefault, reason: "another film: the show's look");
    expect(s.lookOf(s.items[0], SubRole.top), SubStyle.topDefault);
    // the show's look under it: the film's keys win, the rest follows the show
    final shown = Show(subtitleStyle: const SubtitleStyles(bottom: SubStyle(margin: 120, color: '#A9C4EE')), items: s.items);
    expect(shown.lookOf(s.items[0], SubRole.bottom), const SubStyle(margin: 120, size: 62, color: '#FFE38A'));
    expect(shown.lookOf(s.items[1], SubRole.bottom), const SubStyle(margin: 120, color: '#A9C4EE'));
  });

  test('the problems name the key', () {
    Matcher problem(String key) =>
        throwsA(isA<ShowFileException>().having((e) => e.problems.join(' | '), 'problems', contains(key)));
    expect(() => ShowFile.parse(file(withStyle: true, style: {'size': 200}), baseDir: 'C:/f'), problem('sub_bottom.style.size'));
    expect(() => ShowFile.parse(file(withStyle: true, style: {'margin': -1}), baseDir: 'C:/f'), problem('sub_bottom.style.margin'));
    expect(() => ShowFile.parse(file(withStyle: true, style: {'color': 'yellow'}), baseDir: 'C:/f'), problem('sub_bottom.style.color'));
    expect(() => ShowFile.parse(file(withStyle: true, style: 'big'), baseDir: 'C:/f'), problem('sub_bottom.style'));
  });

  test('SubLook.diff keeps only what differs from the show; back to the show: no style', () {
    const base = SubStyle.bottomDefault;
    expect(SubLook.diff(base, base), isNull);
    expect(SubLook.diff(base, subStyleSized(base, 2)), const SubLook(size: 62));
    expect(SubLook.diff(base, subStyleMoved(base, 1).copyWith(color: '#6CC08A')), const SubLook(margin: 80, color: '#6CC08A'));
    const t = SubTrack(file: 0, style: SubLook(size: 62));
    expect(t.withStyle(null).toJson(), isNot(contains('style')));
    expect(t.withStyle(const SubLook()).style, isNull);
    expect(t.copyWith(delayS: 0.3).style, const SubLook(size: 62), reason: 'an offset keeps the look');
    expect(const SubLook(size: 62.5).toJson(), {'size': 62.5});
  });

  test('subsDiffer: the own look of a track that shows', () {
    const a = ShowItem(id: 'a', film: 'f.mkv', subtitles: ['x.srt'], subBottom: SubTrack.none, subTop: SubTrack(file: 0));
    final s = Show(baseDir: 'C:/films', items: const [a]);
    expect(ShowEngine.subsDiffer(s, a, s, a.copyWith(subTop: a.subTop.withStyle(const SubLook(size: 50)))), isTrue);
    expect(ShowEngine.subsDiffer(s, a, s, a.copyWith(subBottom: a.subBottom.withStyle(const SubLook(size: 50)))), isFalse,
        reason: 'nothing at the bottom');
  });
}
