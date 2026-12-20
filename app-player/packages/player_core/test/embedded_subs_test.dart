// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The film's own subtitle tracks (P10): read from mpv's track list, chosen in the show file by a
/// stable key (place, language, title; mpv's id a hint), found again in a film muxed again; the show
/// file's new keys (additions only) and the item editor's choices.
library;

import 'dart:convert';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

/// mpv 0.40's track list of a film with three subtitle tracks (as read from a real MKV, P10).
const _list = [
  {'id': 1, 'type': 'video', 'external': false},
  {'id': 1, 'type': 'audio', 'external': false, 'lang': 'fra'},
  {'id': 1, 'type': 'sub', 'external': false, 'lang': 'ell', 'title': 'Ελληνικά', 'codec': 'subrip', 'default': false, 'forced': false},
  {'id': 2, 'type': 'sub', 'external': false, 'lang': 'eng', 'codec': 'hdmv_pgs_subtitle', 'default': true, 'forced': false},
  {'id': 3, 'type': 'sub', 'external': false, 'lang': 'und', 'title': '', 'codec': 'ass', 'forced': true},
  {'id': 4, 'type': 'sub', 'external': true, 'external-filename': 'x.srt', 'codec': 'subrip'},
];

void main() {
  group('the film\'s tracks', () {
    test('read from the track list: the film\'s own sub tracks in order, external files left out', () {
      final t = FilmSubTrack.fromTrackList(_list);
      expect(t.map((x) => x.id), [1, 2, 3]);
      expect(t.map((x) => x.index), [0, 1, 2]);
      expect(t[0].lang, 'ell');
      expect(t[0].title, 'Ελληνικά');
      expect(t[0].kind, SubKind.text);
      expect(t[1].kind, SubKind.picture);
      expect(t[1].isDefault, isTrue);
      expect(t[2].lang, isNull, reason: 'und is no language');
      expect(t[2].title, isNull, reason: 'an empty title is none');
      expect(t[2].forced, isTrue);
      expect(t[0].label, '#1 ell "Ελληνικά" (SubRip)');
      expect(t[1].label, '#2 eng (PGS, picture, default)');
      expect(t[2].label, '#3 (ASS, forced)');
      expect(FilmSubTrack.fromTrackList(null), isEmpty);
      expect(FilmSubTrack.fromTrackList('x'), isEmpty);
    });

    test('picture-based codecs', () {
      for (final c in ['hdmv_pgs_subtitle', 'dvd_subtitle', 'dvb_subtitle', 'xsub']) {
        expect(subKindOf(c), SubKind.picture, reason: c);
      }
      for (final c in ['subrip', 'ass', 'mov_text', 'webvtt', null]) {
        expect(subKindOf(c), SubKind.text, reason: '$c');
      }
      expect(subCodecName('dvd_subtitle'), 'VobSub');
      expect(subCodecName('dvb_subtitle'), 'DVB');
      expect(subCodecName('mov_text'), 'MP4 text');
    });
  });

  group('finding a chosen track again', () {
    final tracks = FilmSubTrack.fromTrackList(_list);
    final greek = EmbeddedSub.of(tracks[0]);

    test('at its place with its language and title: the same', () {
      final m = greek.findIn(tracks);
      expect(m.how, EmbeddedFound.same);
      expect(m.track!.id, 1);
      expect(m.codecChanged, isFalse);
    });

    test('muxed again with a track before it: moved, and found', () {
      final remuxed = FilmSubTrack.fromTrackList([
        {'id': 1, 'type': 'sub', 'lang': 'deu', 'codec': 'subrip'},
        {'id': 2, 'type': 'sub', 'lang': 'ell', 'title': 'Ελληνικά', 'codec': 'subrip'},
      ]);
      final m = greek.findIn(remuxed);
      expect(m.how, EmbeddedFound.moved);
      expect(m.track!.index, 1);
      expect(m.track!.id, 2);
    });

    test('another track at its place and none like it: missing', () {
      final m = greek.findIn(FilmSubTrack.fromTrackList([
        {'id': 1, 'type': 'sub', 'lang': 'ell', 'title': 'Greek SDH', 'codec': 'subrip'},
      ]));
      expect(m.how, EmbeddedFound.missing);
      expect(m.found, isFalse);
      expect(greek.findIn(const []).how, EmbeddedFound.missing);
    });

    test('several like it elsewhere: mpv\'s id breaks the tie, else ambiguous', () {
      const want = EmbeddedSub(index: 0, lang: 'eng', id: 3);
      final two = FilmSubTrack.fromTrackList([
        {'id': 1, 'type': 'sub', 'lang': 'fra'},
        {'id': 2, 'type': 'sub', 'lang': 'eng'},
        {'id': 3, 'type': 'sub', 'lang': 'eng'},
      ]);
      final m = want.findIn(two);
      expect(m.how, EmbeddedFound.moved);
      expect(m.track!.id, 3);
      const noHint = EmbeddedSub(index: 0, lang: 'eng');
      expect(noHint.findIn(two).how, EmbeddedFound.ambiguous);
      expect(noHint.findIn(two).track, isNull);
    });

    test('the same place and key but another codec: found, with the codec noted', () {
      const want = EmbeddedSub(index: 0, lang: 'ell', title: 'Ελληνικά', codec: 'hdmv_pgs_subtitle');
      final m = want.findIn(tracks);
      expect(m.how, EmbeddedFound.same);
      expect(m.codecChanged, isTrue);
    });
  });

  group('the show file', () {
    Show load(List<Map<String, Object?>> items) =>
        ShowFile.parse(jsonEncode({'format': Show.format, 'version': Show.version, 'title': 't', 'items': items}));

    List<String> problems(Map<String, Object?> item) => ShowFile.itemProblems({'id': 'a', 'film': 'f.mkv', ...item});

    const ell = {'index': 0, 'lang': 'ell', 'title': 'Ελληνικά', 'codec': 'subrip', 'id': 1};
    const eng = {'index': 1, 'lang': 'eng', 'title': null, 'codec': 'hdmv_pgs_subtitle', 'id': 2};

    test('one film track plus one file, two film tracks, two files: all allowed', () {
      final s = load([
        {'id': 'a', 'film': 'f.mkv', 'subtitles': ['x.srt'], 'sub_bottom': {'embedded': ell}, 'sub_top': {'file': 0}},
        {'id': 'b', 'film': 'f.mkv', 'sub_bottom': {'embedded': ell, 'delay_s': 0.5}, 'sub_top': {'embedded': eng, 'on': false}},
        {'id': 'c', 'film': 'f.mkv', 'subtitles': ['x.srt', 'y.srt'], 'sub_top': {'file': 1}},
      ]);
      final a = s.items[0], b = s.items[1], c = s.items[2];
      expect(a.subEmbedded(SubRole.bottom), const EmbeddedSub(index: 0, lang: 'ell', title: 'Ελληνικά', codec: 'subrip', id: 1));
      expect(a.subFile(SubRole.bottom), isNull);
      expect(a.subFile(SubRole.top), 'x.srt');
      expect(a.hasSub(SubRole.bottom), isTrue);
      expect(b.subEmbedded(SubRole.top)!.kind, SubKind.picture);
      expect(b.subBottom.delayS, 0.5);
      expect(b.subTop.on, isFalse);
      expect(c.subFile(SubRole.bottom), 'x.srt');
      expect([a, b, c].every((i) => i.choosesSubs), isTrue);
    });

    test('written back as read; a track without a film track has no new key (older files unchanged)', () {
      final s = load([
        {'id': 'a', 'film': 'f.mkv', 'sub_bottom': {'embedded': ell}, 'sub_top': {'embedded': 'none'}},
        {'id': 'c', 'film': 'f.mkv', 'subtitles': ['x.srt']},
      ]);
      final a = ShowFile.encodeItem(s.items[0]);
      expect(a['sub_bottom'], {'file': null, 'embedded': ell, 'delay_s': 0.0, 'on': true});
      expect(a['sub_top'], {'file': null, 'embedded': 'none', 'delay_s': 0.0, 'on': true});
      final c = ShowFile.encodeItem(s.items[1]);
      expect(c['sub_bottom'], {'file': 0, 'delay_s': 0.0, 'on': true});
      expect(jsonEncode(c).contains('embedded'), isFalse);
    });

    test('unknown keys in a film track are kept', () {
      final s = load([
        {'id': 'a', 'film': 'f.mkv', 'sub_bottom': {'embedded': {...ell, 'note': 'from the DCP'}}},
      ]);
      expect((ShowFile.encodeItem(s.items[0])['sub_bottom'] as Map)['embedded'], {'note': 'from the DCP', ...ell});
    });

    test('no choice: mpv\'s own (forced or default); "none": the player chooses none', () {
      final s = load([
        {'id': 'a', 'film': 'f.mkv'},
        {'id': 'b', 'film': 'f.mkv', 'sub_bottom': {'file': null, 'delay_s': 0.2}},
        {'id': 'c', 'film': 'f.mkv', 'sub_bottom': {'embedded': 'none'}},
      ]);
      expect(s.items[0].choosesSubs, isFalse);
      expect(s.items[1].choosesSubs, isFalse, reason: 'an offset alone chooses nothing (files removed in the editor)');
      expect(s.items[2].choosesSubs, isTrue);
      expect(s.items[2].subBottom.explicitNone, isTrue);
      expect(s.items[2].hasSub(SubRole.bottom), isFalse);
    });

    test('every problem names its field', () {
      expect(problems({'subtitles': ['x.srt'], 'sub_bottom': {'file': 0, 'embedded': ell}}),
          ['sub_bottom: a file or a track of the film, not both']);
      expect(problems({'subtitles': ['x.srt'], 'sub_bottom': {'file': 0, 'embedded': 'none'}}),
          ['sub_bottom.embedded: "none" (no subtitles) with a file: choose one of them']);
      expect(problems({'sub_bottom': {'embedded': 3}}),
          ['sub_bottom.embedded: 3 must be a track of the film {"index", "lang", "title", ...}, "none" or null']);
      expect(problems({'sub_bottom': {'embedded': {'lang': 'ell'}}}),
          ['sub_bottom.embedded.index: null must be the place of the track among the film\'s subtitle tracks, 0..99']);
      expect(problems({'sub_top': {'embedded': {'index': 0, 'lang': 5, 'id': 0}}}), [
        'sub_top.embedded.lang: 5 must be text or null',
        'sub_top.embedded.id: 0 must be a whole number 1..9999 or null',
      ]);
      expect(problems({'sub_bottom': {'embedded': ell}, 'sub_top': {'embedded': {...ell, 'lang': 'x'}}}),
          ['sub_top.embedded: the same film track as sub_bottom (#1); mpv shows a track once']);
    });
  });

  group('the item editor\'s choices', () {
    ItemDraft draft(ShowItem it) => ItemDraft(it);
    const ell = EmbeddedSub(index: 0, lang: 'ell', title: 'Ελληνικά', codec: 'subrip', id: 1);
    const eng = EmbeddedSub(index: 1, lang: 'eng', codec: 'subrip', id: 2);

    test('an item without subtitles: the film\'s own choice at the bottom, none at the top', () {
      final d = draft(const ShowItem(id: 'a', film: 'f.mkv'));
      expect(d.trackChoice(SubRole.bottom), const SubChoice.auto());
      expect(d.trackChoice(SubRole.top), const SubChoice.none());
      expect(d.changes, isEmpty);
    });

    test('a film track at the bottom, then none, then the film\'s own choice again', () {
      final d = draft(const ShowItem(id: 'a', film: 'f.mkv'));
      d.setTrackChoice(SubRole.bottom, const SubChoice.film(ell));
      expect(d.trackChoice(SubRole.bottom), const SubChoice.film(ell));
      expect(d.changes, {
        'sub_bottom': {'file': null, 'embedded': ell.toJson(), 'delay_s': 0.0, 'on': true},
      });
      expect(d.problems, isEmpty);
      d.setTrackChoice(SubRole.bottom, const SubChoice.none());
      expect(d.trackChoice(SubRole.bottom), const SubChoice.none());
      expect((d['sub_bottom'] as Map)['embedded'], 'none');
      expect(d.choosesSubs, isTrue);
      d.setTrackChoice(SubRole.bottom, const SubChoice.auto());
      expect(d.trackChoice(SubRole.bottom), const SubChoice.auto());
      expect(d.choosesSubs, isFalse);
    });

    test('a film track at the top makes the item choose: the bottom shows none (not mpv\'s choice)', () {
      final d = draft(const ShowItem(id: 'a', film: 'f.mkv'));
      d.setTrackChoice(SubRole.top, const SubChoice.film(eng));
      expect(d.trackChoice(SubRole.bottom), const SubChoice.none());
      expect(d.problems, isEmpty);
      // Choosing the same film track for both is refused by the loader's rules.
      d.setTrackChoice(SubRole.bottom, const SubChoice.film(eng));
      expect(d.problemFor('sub_top'), contains('the same film track'));
    });

    test('a film track plus a file; files added later do not replace a chosen film track', () {
      final d = draft(const ShowItem(id: 'a', film: 'f.mkv'));
      d.setTrackChoice(SubRole.bottom, const SubChoice.film(ell));
      d.addSubtitles(['C:/s/en.srt']);
      expect(d.trackChoice(SubRole.bottom), const SubChoice.film(ell));
      expect(d.trackChoice(SubRole.top), const SubChoice.none());
      d.setTrackChoice(SubRole.top, const SubChoice.file(0));
      expect(d.trackChoice(SubRole.top), const SubChoice.file(0));
      expect(d.problems, isEmpty);
      // A file chosen for the bottom replaces the film track.
      d.setTrackChoice(SubRole.bottom, const SubChoice.file(0));
      expect((d['sub_bottom'] as Map).containsKey('embedded'), isFalse);
    });

    test('an unchanged item with a film track has no changes (key order as the file writes it)', () {
      const it = ShowItem(id: 'a', film: 'f.mkv', subBottom: SubTrack(embedded: ell, delayS: 0.4));
      final d = draft(it);
      d.setTrackChoice(SubRole.bottom, const SubChoice.film(ell));
      expect(d.changes, isEmpty);
      expect((d['sub_bottom'] as Map).keys, ['file', 'embedded', 'delay_s', 'on']);
    });
  });

  test('the bottom look as mpv\'s text options (720-line pixels)', () {
    expect(mpvTextLook(SubStyle.bottomDefault), {
      'sub-font': 'Arial',
      'sub-font-size': '36',
      'sub-color': '#FFFFFF',
      'sub-border-style': 'outline-and-shadow',
      'sub-outline-size': '1.667',
      'sub-outline-color': '#000000',
      'sub-shadow-offset': '0',
      'sub-margin-y': '33',
      'sub-margin-x': '53',
      'sub-align-y': 'bottom',
    });
    final box = mpvTextLook(const SubStyle(size: 60, box: true, outline: 6, margin: 120, color: '#FFE38A'));
    expect(box['sub-border-style'], 'opaque-box');
    expect(box['sub-outline-color'], '#BF000000');
    expect(box['sub-font-size'], '40');
    expect(box['sub-outline-size'], '4');
    expect(box['sub-margin-y'], '80');
    expect(box['sub-color'], '#FFE38A');
  });
}
