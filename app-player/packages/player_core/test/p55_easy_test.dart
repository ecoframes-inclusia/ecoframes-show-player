// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// 0.55.0 (rules 1.15, our cards of 2026-11-13): Describa's Silver Robins master, its Easy Greek version with
// audio description (role easy_ad), the easy subtitle kinds never sent to the phones, easy_ad written as 'easy' in the
// show profile, and the hall pair named by its version when the Greek AD plays in the hall.
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'tracks_support.dart';

const _film = r'G:\films\SilverRobinsTheCalmWaters_2026.master.mkv';

/// The master's streams as ffprobe gave them (2026-11-13), without the video's details.
Map<String, Object?> _probe() {
  Map<String, Object?> audio(int i, String title, List<String> flags) => {
        'index': i,
        'codec_type': 'audio',
        'codec_name': 'flac',
        'sample_fmt': 's32',
        'sample_rate': '48000',
        'channels': 2,
        'channel_layout': 'stereo',
        'tags': {'language': 'ell', 'title': title},
        'disposition': {for (final f in flags) f: 1},
      };
  Map<String, Object?> sub(int i, String lang, String title, List<String> flags) => {
        'index': i,
        'codec_type': 'subtitle',
        'codec_name': 'subrip',
        'tags': {'language': lang, 'title': title},
        'disposition': {for (final f in flags) f: 1},
      };
  return {
    'format': {'format_name': 'matroska,webm', 'duration': '1195.334000'},
    'streams': [
      {'index': 0, 'codec_type': 'video', 'codec_name': 'h264', 'disposition': {'default': 1}},
      audio(1, 'Original version (Greek)', ['default', 'original']),
      audio(2, 'Audio description (Greek)', ['visual_impaired']),
      audio(3, 'Clear dialogue (hard of hearing)', ['hearing_impaired']),
      audio(4, 'Ελληνικά – Εύκολη Γλώσσα (Easy Greek)', ['dub']),
      audio(5, 'Ελληνικά – Εύκολη Γλώσσα με ακουστική περιγραφή (Easy Greek, AD)', ['dub', 'visual_impaired']),
      sub(6, 'ell', 'Greek', ['default']),
      sub(7, 'ell', 'Greek SDH', ['hearing_impaired']),
      sub(8, 'eng', 'English', []),
      sub(9, 'ell', 'Audio Description (text)', ['descriptions']),
      sub(10, 'ell', 'Ελληνικά – Εύκολη Γλώσσα (Easy)', []),
      sub(11, 'ell', 'Ελληνικά – Εύκολη Γλώσσα, ακουστική περιγραφή (Easy AD text)', ['descriptions']),
    ],
  };
}

void main() {
  final rules = repoRules();
  final has115 = ((rules.r['audio_roles'] as List?) ?? const []).contains('easy_ad');
  final skip = has115 ? null : "the repo's tracks_rules.json is older than 1.15 (media/easy-rules not merged yet)";

  Future<FilmRecognition> read() => Recogniser(rules).recognise(_film, ProbeInfo.fromFfprobe(_probe()), sidecars: false);

  test('rules 1.15: the five versions and the six subtitles of Silver Robins', () async {
    final res = await read();
    expect([for (final t in res.audio) t.role], ['original', 'ad', 'hoh', 'easy', 'easy_ad']);
    expect(res.audio[4].status, isNot('conflict'), reason: '${res.audio[4].conflicts}');
    expect([for (final t in res.subtitles) t.kind], ['full', 'sdh', 'full', 'ad', 'easy', 'easy_ad']);
  }, skip: skip);

  test('the hall pair plays the Greek AD; easy_ad named EL - EASY - AD and written as easy in the profile', () async {
    final res = await read();
    final p = buildProposal(_film, res, rules, channels: 16, hall: 'ell', layout: 'hall16');
    RecognisedTrack by(String role) => res.audio.firstWhere((t) => t.role == role);
    final live = livePlan(res, rules, channels: 16, hall: 'ell', layout: 'hall16', choice: livePositions([
      (track: by('ad'), auracast: true),
      (track: by('easy_ad'), auracast: true),
      (track: by('easy'), auracast: true),
      (track: by('hoh'), auracast: true),
      (track: by('original'), auracast: false),
    ], layout: 'hall16'));
    expect(live.live, isNotNull);
    final c = FilmTracksChoice(
        proposal: p,
        confirmed: true,
        names: {for (final v in live.versions) if (v.broadcast != null) v.slot: v.broadcast!},
        play: SoundWay.live,
        playBy: 'operator',
        livePlan: live);
    final raw = <String, Object?>{'id': 'silver', 'film': _film};
    raw.addAll(filmTracksChanges(raw, c, size: 1));
    final item = ShowItem(id: 'silver', film: _film, extra: {'film_tracks': raw['film_tracks']});
    final names = filmNamesOf(item, fileSize: 1);
    expect(names.ready, isTrue, reason: '${names.why?.en}');
    expect([for (final s in names.slots) (s.slot, s.name, s.profileRole)], [
      ('INT', 'EL - AD', 'ad'),
      ('EL', 'EL - EASY - AD', 'easy'),
      ('AD', 'EL - EASY', 'easy'),
      ('KIDS', 'EL - CLEAR', 'hoh'),
      ('V5', 'EL - ORIG', 'original'),
    ]);
    expect(names.hallPair, isTrue);
    expect(hallPairOther(names), 'EL - AD');
    expect(hallPairWords(names), 'Hall: USB 1+2, EL - AD in stereo');
  }, skip: skip);

  test('the easy caption kinds: off by default, never prepared, their own labels', () async {
    expect(captionKindWaits('easy'), isTrue);
    expect(captionKindWaits('easy_ad'), isTrue);
    expect(captionKindWaits('ad'), isFalse);
    expect(captionLabel('ell', 'easy', rules), endsWith(' (Easy)'));
    expect(captionLabel('ell', 'easy_ad', rules), endsWith(' (Easy, AD)'));
    final o = SubtitleOption(source: 'file', kind: 'easy', status: 'sure', label: 'x', path: r'G:\films\Film_2026.ell.easy.srt', language: 'ell');
    final ch = CaptionChoice.of(o, rules);
    expect(ch.on, isFalse);
    final p = await prepareCaption(ch.copyWith(on: true), film: 1, filmPath: _film);
    expect((p.error, p.ready), ('kind', false), reason: 'never read, never sent');
    // the show file keeps the kind (an easy row read back as full would be sent as subtitles)
    expect(CaptionChoice.fromJson(ch.copyWith(on: true, kind: 'easy_ad').toJson())!.kind, 'easy_ad');
    expect(CaptionChoice.fromJson(ch.toJson())!.kind, 'easy');
  });

  // media 528ced82 (rules 1.15 follow-up, the real master's 'ad or sdh?' conflicts): what the file name says wins over
  // the SDH guess from the text: an AD text's 'Τίτλος: ...' lines, the dub's 'NAME: line' format
  test("an AD text and the dub's lines are not SDH by their labels", () async {
    final dir = Directory.systemTemp.createTempSync('p55_easy');
    addTearDown(() => dir.deleteSync(recursive: true));
    final sep = Platform.pathSeparator;
    final film = '${dir.path}${sep}Film_2026.mkv';
    File(film).writeAsStringSync('');
    String t(int s) => '00:${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')},000';
    String srt(String Function(int) line) => [for (var i = 0; i < 60; i++) '${i + 1}\n${t(i * 5)} --> ${t(i * 5 + 3)}\n${line(i)}\n'].join('\n');
    const words = ['Η πόλη ξυπνά νωρίς το πρωί', 'Ο δρόμος είναι άδειος και ήσυχος', 'Μια γυναίκα κοιτάζει από το παράθυρο'];
    File('${dir.path}${sep}Film_2026.ell.ad.srt').writeAsStringSync(srt((i) => i % 3 == 0 ? 'Τίτλος: Οι άγνωστοι ήρωες ${i ~/ 3}' : words[i % 3]));
    File('${dir.path}${sep}Film_2026.ell.dub.srt').writeAsStringSync(srt((i) => '${i.isEven ? 'ΜΑΡΙΑ' : 'ΝΙΚΟΣ'}: ${words[i % 3]}'));
    final probe = {
      'format': {'format_name': 'matroska,webm', 'duration': '400.0'},
      'streams': [
        {'index': 0, 'codec_type': 'audio', 'codec_name': 'flac', 'sample_rate': '48000', 'channels': 2, 'tags': {'language': 'ell'}, 'disposition': {'default': 1, 'original': 1}},
      ],
    };
    final res = await Recogniser(rules).recognise(film, ProbeInfo.fromFfprobe(probe));
    RecognisedTrack sub(String end) => res.subtitles.firstWhere((s) => s.file.endsWith(end));
    final ad = sub('.ell.ad.srt'), dub = sub('.ell.dub.srt');
    expect(ad.kind, 'ad', reason: '${ad.candidates} ${ad.notes}');
    expect(ad.conflicts, isEmpty);
    expect(ad.notes.any((n) => n.contains('not taken as SDH')), isTrue);
    expect(dub.kind, isNot('sdh'), reason: '${dub.candidates} ${dub.notes}');
    expect(dub.conflicts, isEmpty);
  });

  test('a film whose hall version is the Original keeps the old words', () {
    const film = FilmNames.ready('f', [], hallPair: true);
    expect(hallPairOther(film), isNull);
    expect(hallPairWords(film), 'Hall: USB 1+2, the Original in stereo');
  });
}
