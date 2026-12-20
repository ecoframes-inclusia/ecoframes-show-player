// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// P12c (0.36.0, ADR-0026): the cue list against net_proto's vectors (bytes, hash, pieces, every check with its
// error and byte offset), SRT / WebVTT / ASS into cues (tags, speakers, sounds, music, two lines, the byte
// limits), the norms' warnings, the film's choices (forced and picture tracks off, labels), a choice made into
// a list, the session plan between films, the film clock and the report's film position. No hub here (that is
// captions_api_sim_test.dart).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

final _rules = TrackRules.load('test/fixtures/tracks/rules.json');

Uint8List _hex(String h) => Uint8List.fromList([for (var i = 0; i < h.length; i += 2) int.parse(h.substring(i, i + 2), radix: 16)]);
String _toHex(List<int> b) => [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();

SubtitleOption _opt(String source, {int? stream, String? path, String? lang, String kind = 'full', String? codec = 'subrip'}) => SubtitleOption(
    source: source, kind: kind, status: 'sure', label: 'x', stream: stream, path: path, language: lang, codec: codec);

void main() {
  group('the cue list (net_proto vectors)', () {
    final v = jsonDecode(File('test/fixtures/captions/vectors_captions.json').readAsStringSync()) as Map<String, Object?>;

    test('every list: the bytes, the length, the hash, the pieces; read back', () {
      for (final l in (v['lists']! as List).cast<Map<String, Object?>>()) {
        if (l['cues'] == null) {
          // (a made-up list given by its bytes alone: its hash and pieces)
          final b = _hex(l['hex']! as String);
          expect(captionHashHex(captionListHash(b)), l['hash'], reason: '${l['name']}');
          expect(captionPieces(b.length), int.parse('${l['pieces']}'));
          expect(CaptionList.decode(b).cues.length, int.parse('${l['count']}'));
          continue;
        }
        final list = CaptionList(
          lang: l['lang']! as String,
          kind: CaptionListKind.ofName(l['kind'])!,
          film: l['film']! as int,
          cues: [for (final c in (l['cues']! as List).cast<Map<String, Object?>>()) PhoneCue.fromJson(c)],
        );
        final b = list.encode();
        expect(_toHex(b), l['hex'], reason: '${l['name']}');
        expect(b.length, l['len']);
        expect(captionHashHex(captionListHash(b)), l['hash'], reason: '${l['name']}');
        expect(captionPieces(b.length), l['pieces']);
        final back = CaptionList.decode(b);
        expect(back.cues, list.cues);
        expect([back.lang, back.kind, back.film], [list.lang, list.kind, list.film]);
        final chk = checkCaptionList(b);
        expect([chk.firstMs, chk.lastMs], [l['first_ms'], l['last_ms']]);
      }
    });

    test('every check: ok, or the error and its byte offset', () {
      for (final c in (v['list_checks']! as List).cast<Map<String, Object?>>()) {
        final r = checkCaptionList(_hex(c['hex']! as String));
        expect(r.ok, c['ok'], reason: '${c['name']}');
        if (c['ok'] != true) expect('${r.error} ${r.offset}', '${c['error']} ${c['offset']}', reason: '${c['name']}');
      }
    });

    test('a list the hub refuses is not written; the largest; text rules; the film number; base64url', () {
      expect(() => const CaptionList(lang: 'ell', kind: CaptionListKind.subtitles, film: 0, cues: []).encode(), throwsArgumentError);
      expect(() => const CaptionList(lang: 'el', kind: CaptionListKind.subtitles, film: 1, cues: []).encode(), throwsArgumentError);
      expect(
          () => const CaptionList(lang: 'ell', kind: CaptionListKind.subtitles, film: 1, cues: [PhoneCue(startMs: 5, endMs: 5, line1: 'x')]).encode(),
          throwsArgumentError);
      // 200 KB at most: 900 cues of two 100-byte lines fit (190 800 bytes), 900 of two 200-byte lines do not
      final l100 = 'α' * 50, l200 = 'α' * 100;
      CaptionList big(String l) => CaptionList(lang: 'ell', kind: CaptionListKind.subtitles, film: 9, cues: [
            for (var i = 0; i < 900; i++) PhoneCue(startMs: i * 1000, endMs: i * 1000 + 900, line1: l, line2: l),
          ]);
      expect(big(l100).encode().length, lessThan(captionListMax));
      expect(() => big(l200).encode(), throwsArgumentError);
      expect(captionTextOk(utf8.encode('Πού πας;')), isTrue);
      expect(captionTextOk(utf8.encode('a\nb')), isFalse);
      expect(captionTextOk([0xC3]), isFalse);
      expect(captionClean('a\tb\u2028c  d '), 'a b c d');
      final n = captionFilmNumber(r'd:\films\salt.mkv');
      expect(n, isNot(0));
      expect(n, captionFilmNumber(r'd:\films\salt.mkv'), reason: 'the same film, the same number');
      expect(n, isNot(captionFilmNumber(r'd:\films\salt2.mkv')));
      expect(NowPlayingReport.filmKey('D:/Films/Salt.mkv'), r'd:\films\salt.mkv');
      expect(base64UrlNoPad([0xFB, 0xFF]), '-_8');
      expect(captionHashHex(-1), 'ffffffffffffffff');
      expect(captionHashHex(1), '0000000000000001');
    });
  });

  group('cues from text', () {
    test('SRT: tags and entities out, a speaker, a sound, music, three lines into two, an empty cue dropped, the order', () {
      const srt = '1\r\n00:00:05,000 --> 00:00:07,000\r\n<i>ΜΑΡΙΑ: Πού πας;</i>\r\n\r\n'
          '2\n00:00:01,000 --> 00:00:03,500\n[door slams]\n\n'
          '3\n00:00:08,000 --> 00:00:10,000\n♪ quiet music ♪\n\n'
          '4\n00:00:11,000 --> 00:00:14,000\none\ntwo\nthree &amp; four\n\n'
          '5\n00:00:15,000 --> 00:00:16,000\n<b></b>\n\n';
      final notes = CaptionNotes();
      final cues = captionCues(readCaptionText(srt, CaptionFormat.srt), notes: notes);
      expect(cues.map((c) => c.startMs), [1000, 5000, 8000, 11000]);
      expect(cues[0].kind, CueKind.sound);
      expect([cues[1].speaker, cues[1].line1, cues[1].kind], ['ΜΑΡΙΑ', 'Πού πας;', CueKind.dialogue]);
      expect(cues[2].kind, CueKind.music);
      expect([cues[3].line1, cues[3].line2], ['one', 'two three & four']);
      expect(notes.toJson(), {'dropped': 1, 'merged': 1, 'reordered': 1});
    });

    test('WebVTT: NOTE and STYLE out, an identifier, short times, a <v> speaker, a cue setting', () {
      const vtt = 'WEBVTT - the film\n\nNOTE a note\nover two lines\n\nSTYLE\n::cue { color: red }\n\n'
          'intro\n00:01.000 --> 00:03.200 line:80%\n<v John>Hello <c.loud>there</c>\n\n'
          '01:02:03.500 --> 01:02:05.000\n- Yes.\n- No.\n';
      final cues = captionCues(readCaptionText(vtt, captionFormatOf('x.vtt', vtt)!));
      expect(cues.length, 2);
      expect([cues[0].startMs, cues[0].endMs, cues[0].speaker, cues[0].line1], [1000, 3200, 'John', 'Hello there']);
      expect([cues[1].startMs, cues[1].line1, cues[1].line2], [3723500, '- Yes.', '- No.']);
    });

    test('ASS: the Format line, \\N, overrides, a comment and a drawing left out, the Name as speaker', () {
      const ass = '[Script Info]\nScriptType: v4.00+\n\n[Events]\n'
          'Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n'
          'Dialogue: 0,0:00:02.50,0:00:04.00,Default,Anna,0,0,0,,{\\i1}Ciao,{\\i0} amore\\Nsecond line\n'
          'Comment: 0,0:00:03.00,0:00:04.00,Default,,0,0,0,,not shown\n'
          'Dialogue: 0,0:00:01.00,0:00:02.00,Default,,0,0,0,,{\\p1}m 0 0 l 10 10{\\p0}\n'
          'Dialogue: 0,0:00:00.00,0:00:01.00,Default,,0,0,0,,first\\hword\n';
      expect(captionFormatOf('a.txt', ass), CaptionFormat.ass);
      final cues = captionCues(readCaptionText(ass, CaptionFormat.ass));
      expect(cues.map((c) => c.line1), ['first word', 'Ciao, amore']);
      expect([cues[1].speaker, cues[1].line2, cues[1].startMs], ['Anna', 'second line', 2500]);
    });

    test('a line over 200 bytes and a speaker over 32 are cut on a character; a cue of no length gets half a second', () {
      final raw = [RawCue(0, 0, ['Ω' * 150]), RawCue(1000, 2000, ['${'A' * 40}: hello'])];
      final notes = CaptionNotes();
      final cues = captionCues(raw, notes: notes);
      expect(utf8.encode(cues[0].line1).length, 200);
      expect(cues[0].endMs, 500);
      expect(cues[1].speaker, '', reason: 'longer than a name: the text as written');
      expect(notes.cut, 1);
      expect(notes.fixedTimes, 1);
    });

    test('the warnings: too fast, too short, too long, an overlap, a long line', () {
      final w = captionWarnings(const [
        PhoneCue(startMs: 0, endMs: 1000, line1: 'This line is far too long to be read in one second'),
        PhoneCue(startMs: 900, endMs: 1500, line1: 'Short'),
        PhoneCue(startMs: 2000, endMs: 12000, line1: 'Long'),
        PhoneCue(startMs: 20000, endMs: 24000, line1: 'Fine'),
      ]);
      expect(warningCounts(w), {'fast': 1, 'line': 1, 'short': 1, 'overlap': 1, 'long': 1});
      expect(w.firstWhere((x) => x.code == 'overlap').value, 100);
      expect(w.firstWhere((x) => x.code == 'fast').cue, 1);
    });
  });

  group('the film\'s choices', () {
    test('every text subtitle on (the proposed and the hall\'s first), forced, picture and unknown language off; labels', () {
      final opts = [
        _opt('embedded', stream: 0, lang: 'eng'),
        _opt('embedded', stream: 1, lang: 'gre', kind: 'sdh'),
        _opt('embedded', stream: 2, lang: 'fra', kind: 'forced'),
        _opt('embedded', stream: 3, lang: 'deu', codec: 'hdmv_pgs_subtitle'),
        _opt('file', path: r'D:\films\Salt.srt'),
      ];
      final cs = captionChoicesFor(opts, null, _rules, hall: 'ell', proposed: opts[0]);
      expect(cs.map((c) => c.id), ['embedded:0', 'embedded:1', 'embedded:2', 'embedded:3', 'file:salt.srt']);
      expect(cs.map((c) => c.on), [true, true, false, false, false]);
      expect(cs.map((c) => c.label), ['English', 'Ελληνικά SDH', 'Français (forced)', 'Deutsch', '?']);
      expect(cs[1].lang, 'ell', reason: 'the bibliographic code read as ISO 639-3');
      expect(cs[1].listKind, CaptionListKind.sdh);
      // the operator's record: kept; a track it does not know comes off
      final rec = CaptionsRecord.fromJson(jsonDecode(jsonEncode(CaptionsRecord(choices: [cs[0].copyWith(on: false, label: 'EN')]).toJson())));
      final again = captionChoicesFor(opts, rec, _rules);
      expect(again.first.label, 'EN');
      expect(again.map((c) => c.on), everyElement(isFalse));
    });

    test('a file made into its list; an embedded track through the reader; the reasons it cannot go', () async {
      final dir = Directory.systemTemp.createTempSync('captions_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final f = File('${dir.path}${Platform.pathSeparator}Salt.ell.srt')..writeAsStringSync('1\n00:00:01,000 --> 00:00:03,000\nΓεια\n');
      final c = CaptionChoice(source: 'file', file: f.path, lang: 'ell', label: 'Ελληνικά');
      final p = await prepareCaption(c, film: 42, filmPath: 'salt.mkv');
      expect(p.ready, isTrue);
      expect([p.list!.film, p.list!.lang, p.list!.cues.single.line1], [42, 'ell', 'Γεια']);
      expect(p.hash, captionListHash(p.bytes!));
      final e = await prepareCaption(const CaptionChoice(source: 'embedded', stream: 2, lang: 'eng'),
          film: 42, filmPath: 'salt.mkv', readEmbedded: (path, s) async => s == 2 ? '1\n00:00:00,500 --> 00:00:01,000\nHi\n' : null);
      expect(e.list!.cues.single.startMs, 500);
      expect((await prepareCaption(const CaptionChoice(source: 'embedded', stream: 1, lang: 'eng'), film: 1, filmPath: 'x', readEmbedded: (_, _) async => null)).error,
          'unreadable');
      expect((await prepareCaption(const CaptionChoice(source: 'file', file: 'x.srt'), film: 1, filmPath: 'x')).error, 'language');
      expect((await prepareCaption(const CaptionChoice(source: 'embedded', stream: 0, lang: 'eng', picture: true), film: 1, filmPath: 'x')).error, 'picture');
    });
  });

  group('the sessions between films', () {
    WantedCaption w(int film, String lang, String hash, {String kind = 'subtitles', String? label}) => WantedCaption(
        film: film, lang: lang, kind: CaptionListKind.ofName(kind)!, hash: hash, label: label ?? lang, key: '$film/$lang/$kind');
    HubCaptionSession s(int n, int film, String lang, String hash, {String kind = 'subtitles', String? label}) =>
        HubCaptionSession(session: n, film: film, lang: lang, hash: hash, kind: kind, label: label ?? lang);

    test('an empty hub: in order from session 1', () {
      expect(planCaptionSync([], [w(7, 'ell', 'a'), w(7, 'eng', 'b'), w(8, 'ell', 'c')]).map((o) => '$o'),
          ['upload 1 7/ell/subtitles', 'upload 2 7/eng/subtitles', 'upload 3 8/ell/subtitles']);
    });

    test('kept when the same; a newer list in its old session; a new label uploads again; lists of other films go', () {
      final ops = planCaptionSync(
        [s(1, 7, 'ell', 'a'), s(2, 7, 'eng', 'old'), s(3, 5, 'ell', 'z'), s(4, 7, 'fra', 'f', label: 'Français'), s(5, 0, 'ell', '0', kind: 'live')],
        [w(7, 'ell', 'a'), w(7, 'eng', 'b'), w(7, 'fra', 'f', label: 'FR')],
      );
      expect(ops.map((o) => '$o'), ['upload 2 7/eng/subtitles', 'upload 4 7/fra/subtitles', 'delete 3']);
    });

    test('while film 7 plays: its lists stay as they are; film 8\'s go into other sessions; nothing of 7 is removed', () {
      final ops = planCaptionSync(
        [s(1, 7, 'ell', 'a'), s(2, 7, 'eng', 'old'), s(3, 5, 'ell', 'z')],
        [w(7, 'ell', 'a'), w(7, 'eng', 'b'), w(8, 'ell', 'c'), w(8, 'eng', 'd')],
        playingFilm: 7,
      );
      expect(ops.map((o) => '$o'), ['upload 4 8/ell/subtitles', 'upload 5 8/eng/subtitles', 'delete 3']);
    });

    test('a full hub: the lists of films not wanted make room; never more than the sessions', () {
      final stored = [for (var n = 1; n <= 8; n++) s(n, 100 + n, 'ell', 'h$n')];
      final ops = planCaptionSync(stored, [w(7, 'ell', 'a'), w(7, 'eng', 'b')], playingFilm: 101);
      expect(ops.where((o) => !o.delete).map((o) => o.session), [2, 3]);
      expect(ops.where((o) => o.delete).map((o) => o.session), [4, 5, 6, 7, 8], reason: 'the playing film\'s list stays');
      expect(planCaptionSync([], [for (var i = 0; i < 10; i++) w(7, 'l${'abcdefghij'[i]}x', '$i')]).length, 8);
    });
  });

  group('the film position', () {
    test('audio-pts with the tap: the epoch and the USB position moved on by the clock (at most 50 ms)', () async {
      TapHeader h({bool open = true, int epoch = 77}) => TapHeader(
          valid: true, writerPid: 1, session: 1, writePos: 0, qpcFreq: 1000000, lastQpc: 5000000, open: open, epoch: epoch, startId: 1, position: 480000, startPos: 0);
      var header = h();
      var qpc = 5010000; // 10 ms after the tap's last write
      final clock = FilmClock(audioPts: () async => 125.4201, tapHeader: () => header, qpc: () => qpc);
      var s = (await clock.sample())!;
      expect([s.positionMs, s.epoch, s.usbPos], [125420, 77, 480480]);
      qpc = 6000000; // a second: only 50 ms
      s = (await clock.sample())!;
      expect(s.usbPos, 480000 + 2400);
      header = h(open: false);
      s = (await clock.sample())!;
      expect([s.epoch, s.placed], [0, false]);
      expect(await FilmClock(audioPts: () async => null).sample(), isNull);
    });
  });
}
