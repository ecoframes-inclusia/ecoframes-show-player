// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.51.0 (P17, media's rules 1.11): our folder: FINAL\Title.master.mkv with FINAL\Title_2026.ell.ad.srt (Describa,
/// one cue = one description) is an AD script (subtitle kind `ad`) and goes to the phones as an `ad` list of description
/// cues; a subtitle that names no speaker takes them from our transcript (transcripts\Title.words.json and its
/// .speakers.json) in every cue. Against this branch's tools/media/tracks_rules.json (skipped before rules 1.11).
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

TrackRules? _rules111() {
  final f = File('../../../tools/media/tracks_rules.json');
  if (!f.existsSync()) return null;
  final r = TrackRules.load(f.path);
  return r.since111 ? r : null;
}

String _srt(List<(int, int, String)> cues) => [
      for (final (i, c) in cues.indexed)
        '${i + 1}\n${_t(c.$1)} --> ${_t(c.$2)}\n${c.$3}\n',
    ].join('\n');

String _t(int ms) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(ms ~/ 3600000)}:${two(ms ~/ 60000 % 60)}:${two(ms ~/ 1000 % 60)},${(ms % 1000).toString().padLeft(3, '0')}';
}

void main() {
  final rules = _rules111();
  final skip = rules == null ? 'tools/media/tracks_rules.json is not rules 1.11 here' : false;
  late Directory dir;
  late String film;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('p17owner');
    final sep = Platform.pathSeparator;
    Directory('${dir.path}${sep}FINAL').createSync();
    Directory('${dir.path}${sep}transcripts').createSync();
    film = '${dir.path}${sep}FINAL${sep}Fireflies.master.mkv';
    File(film).writeAsBytesSync([0]);
    File('${dir.path}${sep}FINAL${sep}Fireflies_2026.ell.ad.srt').writeAsStringSync(_srt([
      (1000, 3000, 'Μια γυναίκα περπατά προς τη θάλασσα.'),
      (8000, 10000, 'Ο φάρος ανάβει.'),
      (20000, 22000, 'Πουλιά πετούν πάνω από τα βράχια.'),
    ]));
    File('${dir.path}${sep}FINAL${sep}Fireflies_2026.ell.srt').writeAsStringSync(_srt([
      (4000, 6000, 'Πού πας;'),
      (12000, 14000, 'Στη θάλασσα, όπως κάθε πρωί.'),
      (16000, 18000, 'Περίμενέ με.'),
    ]));
    File('${dir.path}${sep}transcripts${sep}Fireflies.words.json').writeAsStringSync(jsonEncode({
      'words': [
        {'start': 4.1, 'end': 4.5, 'word': 'Πού', 'speaker': 0},
        {'start': 4.6, 'end': 5.0, 'word': 'πας', 'speaker': 0},
        {'start': 12.1, 'end': 12.6, 'word': 'Στη', 'speaker': 1},
        {'start': 12.7, 'end': 13.4, 'word': 'θάλασσα', 'speaker': 1},
        {'start': 16.1, 'end': 17.0, 'word': 'Περίμενέ', 'speaker': 0},
      ],
    }));
    File('${dir.path}${sep}transcripts${sep}Fireflies.speakers.json').writeAsStringSync(jsonEncode({
      'map': {'0': 'Άννα', '1': 'Νίκος'},
    }));
  });

  tearDown(() => dir.deleteSync(recursive: true));

  test('the AD script next to the FINAL master is found and read as kind ad; it goes as an ad list of descriptions', () async {
    final found = findSidecars(film, rules!);
    expect(found.map((p) => p.split(Platform.pathSeparator).last), containsAll(['Fireflies_2026.ell.ad.srt', 'Fireflies_2026.ell.srt']));
    final info = ProbeInfo.fromFfprobe({
      'format': {'format_name': 'matroska,webm', 'duration': '30'},
      'streams': [
        {'index': 0, 'codec_type': 'video', 'codec_name': 'h264'},
        {'index': 1, 'codec_type': 'audio', 'codec_name': 'flac', 'channels': 2, 'tags': {'language': 'ell'}},
      ],
    });
    final res = await Recogniser(rules).recognise(film, info);
    final ad = res.subtitles.where((t) => t.file.endsWith('.ad.srt')).single;
    expect([ad.role, ad.language], ['ad', 'ell'], reason: jsonEncode(ad.toJson()));
    final c = CaptionChoice(source: 'file', file: ad.file, lang: 'ell', kind: ad.role, label: captionLabel('ell', ad.role, rules));
    final p = await prepareCaption(c, film: 7, filmPath: film);
    expect(p.ready, isTrue, reason: p.error);
    expect(p.list!.kind, CaptionListKind.ad);
    expect(p.list!.cues.map((q) => q.kind).toSet(), {CueKind.description});
  }, skip: skip);

  test('speakers from the transcript in every cue of a subtitle that names none (never in the AD script)', () async {
    final sep = Platform.pathSeparator;
    final sub = '${dir.path}${sep}FINAL${sep}Fireflies_2026.ell.srt';
    final r = Recogniser(rules!);
    final by = r.ownerCueSpeakers(film, sub, File(sub).readAsStringSync());
    expect(by, {4000: 'Άννα', 12000: 'Νίκος', 16000: 'Άννα'});
    final ad = '${dir.path}${sep}FINAL${sep}Fireflies_2026.ell.ad.srt';
    expect(r.ownerCueSpeakers(film, ad, File(ad).readAsStringSync(), ad: true), isEmpty);
    final p = await prepareCaption(CaptionChoice(source: 'file', file: sub, lang: 'ell'), film: 7, filmPath: film,
        speakersOf: (file, text) => r.ownerCueSpeakers(film, file, text));
    expect([for (final q in p.list!.cues) q.speaker], ['Άννα', 'Νίκος', 'Άννα']);
  }, skip: skip);
}
