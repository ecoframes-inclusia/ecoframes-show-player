// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// 0.52.1 (P19), media's rules 1.12 (2026-10-30: a FINAL Greek subtitle file passed check_film with 32 of 66
// lines in German): a subtitle whose cues are in another language than its own gets an X in the Check film report
// with the languages and the cue numbers, word for word as check_film.py (test_tracks.py
// test_foreign_cues_in_the_report); a clean Greek file with a name, short lines and a song line does not.
import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'tracks_support.dart';

String _srt(List<String> lines) => [
      for (final (i, l) in lines.indexed)
        '${i + 1}\n00:${(2 * i ~/ 60).toString().padLeft(2, '0')}:${(2 * i % 60).toString().padLeft(2, '0')},000 --> '
            '00:${(2 * i ~/ 60).toString().padLeft(2, '0')}:${(2 * i % 60).toString().padLeft(2, '0')},900\n$l\n',
    ].join('\n');

void main() {
  final rules = repoRules();
  // Greek and German lines from media's own parity case 'ell with half deu' (odd cues Greek, even cues German)
  final vec = (jsonDecode(File('${repoRoot()}/tools/media/lang_vectors.json').readAsStringSync()) as Map)['rules_1_12'] as Map;
  final half = parseCuesText(((vec['foreign_cues'] as List).cast<Map<String, dynamic>>().firstWhere((c) => c['name'] == 'ell with half deu'))['text'] as String);
  final el = [for (final (i, c) in half.indexed) if (i.isEven) c.$3.join(' ')];
  final de = [for (final (i, c) in half.indexed) if (i.isOdd) c.$3.join(' ')];

  Future<FilmRecognition> film() {
    final texts = {
      '0': _srt([for (var i = 0; i < 66; i++) i.isOdd ? de[i % de.length] : el[i % el.length]]),
      '1': _srt([
        for (var i = 0; i < 60; i++) i % 3 == 2 ? ['Javier Heraud.', 'OK.', '♪ What are you doing here? ♪'][i ~/ 3 % 3] : el[i % el.length],
      ]),
    };
    final info = ProbeInfo.fromFfprobe({
      'format': {'format_name': 'matroska,webm', 'duration': '140.0'},
      'streams': [
        {'index': 0, 'codec_type': 'audio', 'codec_name': 'flac', 'channels': 2, 'sample_rate': '48000', 'tags': {'language': 'deu', 'title': 'Original'}, 'disposition': {'default': 1, 'original': 1}},
        {'index': 1, 'codec_type': 'subtitle', 'codec_name': 'subrip', 'tags': {'language': 'ell'}},
        {'index': 2, 'codec_type': 'subtitle', 'codec_name': 'subrip', 'tags': {'language': 'ell'}, 'disposition': {'hearing_impaired': 1}},
      ],
    });
    return Recogniser(rules, readSubtitleText: (p, n) async => texts['$n']).recognise('Film_2026.mkv', info, sidecars: false);
  }

  test('the half German Greek file: flagged with every German cue, the clean one not', () async {
    final res = await film();
    final fc = res.subtitles[0].foreignCues!;
    expect((fc['flag'], fc['cues'], fc['percent']), (true, 66, 50));
    expect([for (final x in fc['other']! as List) (x as List)[0]], [for (var n = 2; n <= 66; n += 2) n]);
    expect({for (final x in fc['other']! as List) (x as List)[1]}, {'deu'});
    expect(res.subtitles[0].notes, contains(startsWith('33 of 66 cues are not in Greek (cues 2, 4, 6,')));
    expect(res.subtitles[0].toJson()['foreign_cues'], fc);
    expect(res.subtitles[1].foreignCues, {'language': 'ell', 'cues': 60, 'other': <Object?>[], 'percent': 0, 'flag': false});
    expect(res.audio.single.toJson()['rate_ok'], isTrue);
  });

  test('the report: an X with the language, the count and the first 30 cue numbers, in English and Greek', () async {
    final res = await film();
    final en = checkFilmReport(res, rules, lang: ReportLang.en).lines;
    final line = en.singleWhere((x) => x.contains('are not in'));
    expect(line, startsWith('      X 33 of 66 subtitles are not in Greek (ell) but in German (deu) 33: the audience would see them; subtitles 2, 4, 6,'));
    expect(line, endsWith(', 58, 60, ... (+3)'));
    final gr = checkFilmReport(res, rules, lang: ReportLang.el).lines;
    expect(gr.singleWhere((x) => x.contains('σε άλλη γλώσσα')),
        startsWith('      X 33 από 66 υπότιτλους σε άλλη γλώσσα από του αρχείου, Ελληνικά (ell): Γερμανικά (deu) 33· θα τους δει το κοινό· υπότιτλοι 2, 4,'));
  });

  test('rules before 1.12: nothing to say', () async {
    final old = TrackRules({
      ...rules.r,
      'text_languages': {...(rules.r['text_languages']! as Map<String, Object?>)}..remove('foreign_cues'),
    }, path: rules.path);
    expect(hasRules112(old), isFalse);
    expect(foreignCues(parseCuesText(_srt(de)), 'ell', old), isNull);
  });
}
