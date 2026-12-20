// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// 0.56.0 (our cards of 2026-11-14): spoken subtitles made by the laptop. Describa's reader files, the voice
// table, the providers (mocked: no network in tests), the fit and the cut of each line on the film's timeline, the
// cache, the monthly meter, the key never written anywhere, and the spoken version laid over a film's live mapping
// for this run only (a free phone place, or none).
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'tracks_support.dart';

const _reader = '''1
00:00:01,000 --> 00:00:03,000
Παναγιώτα Μπούλη: Η άνοια άλλαξε τη μητέρα μου

2
00:00:03,500 --> 00:00:04,000
Κωνσταντίνος Δούβρης: Ένα πολύ μεγάλο κείμενο που δεν χωράει ποτέ σε μισό δευτερόλεπτο, όσο γρήγορα κι αν διαβαστεί.

3
00:00:06,000 --> 00:00:08,000
100%, θα έλεγα.

4
00:00:09,000 --> 00:00:10,000
Άγνωστος: Καλησπέρα.
''';

const _voices = '''{"version": 1, "film_id": "Film_2026", "voices": {
  "Κωνσταντίνος Δούβρης": {"gender": "M", "voice": 1, "narrator": true},
  "Παναγιώτα Μπούλη": {"gender": "F", "voice": 2},
  "Κίμωνας": {"gender": "M", "voice": 1},
  "Λάθος": {"gender": "X", "voice": 1},
  "*": {"gender": "N"}}}''';

/// A voice that answers with a 220 Hz tone as long as the text at 14 characters a second (faster with the rate).
class _FakeVoice extends TtsProvider {
  _FakeVoice({this.cloudy = false, this.failAt});

  final bool cloudy;
  final int? failAt;
  final asked = <TtsAsk>[];

  @override
  String get id => cloudy ? 'google' : 'supertonic';
  @override
  bool get offline => !cloudy;
  @override
  String get cacheTag => 'fake-1';

  @override
  Future<PcmClip> speak(TtsAsk a) async {
    asked.add(a);
    if (failAt != null && asked.length == failAt) throw const TtsException('engine', 'broken');
    const rate = 44100;
    final n = (a.text.length / 14 / a.rate * rate).round();
    final x = Float64List(n);
    for (var i = 0; i < n; i++) {
      x[i] = 0.3 * math.sin(2 * math.pi * 220 * i / rate);
    }
    return PcmClip(x, rate: rate, bits: 16, channels: 1);
  }
}

Uint8List _toneWav() {
  final x = Float64List(4800);
  for (var i = 0; i < x.length; i++) {
    x[i] = 0.2 * math.sin(2 * math.pi * 440 * i / 48000);
  }
  return wav16(toPcm16(x));
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('spoken_cloud'));
  tearDown(() {
    SpokenVersions.instance.clear();
    tmp.deleteSync(recursive: true);
  });

  group('reader files', () {
    test('Name: text per cue; a label only for a known name; the voices file read strictly', () {
      final v = VoicesFile.parse(_voices);
      expect(v.problems, ['Λάθος: gender must be F, M or N']);
      final lines = parseReaderSrt(_reader, names: v.speakers.keys.toSet());
      expect([for (final l in lines) l.speaker], ['Παναγιώτα Μπούλη', 'Κωνσταντίνος Δούβρης', '*', 'Άγνωστος']);
      expect(lines[0].text, 'Η άνοια άλλαξε τη μητέρα μου');
      expect(lines[2].text, '100%, θα έλεγα.');
      expect(lines[1].startS, 3.5);
      // without a voices file every label is a speaker
      expect(parseReaderSrt(_reader).last.speaker, 'Άγνωστος');
    });

    test("the master's film id and its reader pair", () {
      expect(filmIdOf(r'G:\x\FINAL\Silver_2026.master.mkv'), 'Silver_2026');
      expect(filmIdOf('/f/Film_2026.mkv'), 'Film_2026');
      final film = '${tmp.path}${Platform.pathSeparator}Film_2026.master.mkv';
      expect(readerFilesFor(film, 'ell'), isNull);
      File('${tmp.path}${Platform.pathSeparator}Film_2026.ell.reader.srt').writeAsStringSync(_reader);
      expect(readerFilesFor(film, 'ell')!.voices, isNull);
      File('${tmp.path}${Platform.pathSeparator}Film_2026.ell.voices.json').writeAsStringSync(_voices);
      final s = SpokenScript.find(film, 'ell')!;
      expect((s.reader, s.lines.length, s.voices.speakers.length), (true, 4, 4));
    });

    test('a reader file is never a caption list (the reader check: rules 1.15 read it as SDH and turned it on)', () async {
      expect(readerKindOf(r'G:\F\Silver_2026.ell.reader.srt'), 'reader');
      expect(readerKindOf('/F/Silver_2026.ell.easy.reader.srt'), 'easy_reader');
      expect(readerKindOf('/F/The.Reader.srt'), isNull);
      expect(readerKindOf('/F/Silver_2026.ell.srt'), isNull);
      final o = SubtitleOption(source: 'file', kind: 'sdh', status: 'sure', label: 'x', path: r'G:\F\Silver_2026.ell.reader.srt', language: 'ell');
      final c = CaptionChoice.of(o, null);
      expect((c.kind, c.on), ('reader', false));
      expect(captionKindWaits('easy_reader'), isTrue);
      final p = await prepareCaption(c.copyWith(on: true), film: 1, filmPath: '/F/Silver_2026.master.mkv');
      expect(p.error, 'kind');
      // a show file of 0.55 that kept it as SDH, on: read back as a reader, never sent
      final old = CaptionChoice.fromJson({'source': 'file', 'file': r'G:\F\Silver_2026.eng.reader.srt', 'lang': 'eng', 'kind': 'sdh', 'on': true})!;
      expect(old.kind, 'reader');
      expect((await prepareCaption(old, film: 1, filmPath: '/F/x.mkv')).error, 'kind');
    });

    test('a subtitle list in one voice, sound tags out', () {
      final l = parseSubtitleSrt('1\n00:00:01,000 --> 00:00:02,000\n[ΜΟΥΣΙΚΗ]\n\n2\n00:00:03,000 --> 00:00:04,000\n- Γεια σου.\n- Γεια!\n');
      expect([for (final x in l) (x.text, x.speaker)], [('Γεια σου. Γεια!', '*')]);
    });
  });

  group('voices', () {
    test("each speaker one voice; the narrator's voice nobody else's; unknown speakers in N", () {
      final v = VoicesFile.parse(_voices);
      final lines = [
        ...parseReaderSrt(_reader, names: v.speakers.keys.toSet()),
        const SpokenLine(startS: 20, endS: 21, text: 'x', speaker: 'Κίμωνας'),
      ];
      final a = assignVoices(lines, v, defaultVoiceTable('supertonic'), 'supertonic');
      expect(a.of('Κωνσταντίνος Δούβρης'), '5'); // M1, the narrator
      expect(a.of('Κίμωνας'), '6'); // M1 too in the file: moved off the narrator's voice to M2
      expect(a.of('Παναγιώτα Μπούλη'), '1'); // F2
      expect(a.of('Άγνωστος'), '9'); // N
      expect(a.of('*'), '9');
      final g = assignVoices(lines, v, defaultVoiceTable('google'), 'google');
      expect(g.of('Κωνσταντίνος Δούβρης'), 'el-GR-Chirp3-HD-Enceladus');
      expect(g.of('Παναγιώτα Μπούλη'), 'el-GR-Chirp3-HD-Aoede');
      expect(voiceWords('google', g.of('Άγνωστος')), 'Achernar');
      // the narrator's own voice in the table
      final t = {...defaultVoiceTable('google'), 'narrator': googleVoiceId('Schedar')};
      expect(assignVoices(lines, v, t, 'google').of('Κωνσταντίνος Δούβρης'), 'el-GR-Chirp3-HD-Schedar');
      // Azure has one man's voice: the clash is said, not hidden
      expect(assignVoices(lines, v, defaultVoiceTable('azure'), 'azure').notes, hasLength(1));
      expect(voiceChoices('google'), hasLength(30));
    });
  });

  group('fit and cut', () {
    test('the rate: 1.0 when it fits, faster up to 1.3x, in steps of 0.05', () {
      expect(fitRate(2, 3), 1.0);
      expect(fitRate(3.3, 3), 1.1);
      expect(fitRate(10, 3), 1.3);
    });

    test('a line longer than its window is cut at the next start less the gap, with a fade', () {
      final x = Float64List(48000)..fillRange(0, 48000, 0.5);
      final p = placeClip(x, 2.0, 0.5);
      expect(p.at, 96000);
      expect(p.cut, isTrue);
      expect(p.samples.length, ((0.5 - spokenGapS) * 48000).floor());
      expect(p.samples.last, 0);
      expect(p.samples[p.samples.length ~/ 2], 0.5);
      expect(placeClip(x, 0, 2).cut, isFalse);
    });

    test('44.1 kHz to 48 kHz keeps the length and the tone', () {
      final x = Float64List(44100);
      for (var i = 0; i < x.length; i++) {
        x[i] = math.sin(2 * math.pi * 1000 * i / 44100);
      }
      final y = resample(x, 44100, 48000);
      expect(y.length, 48000);
      final rms = math.sqrt(y.skip(1000).take(40000).fold(0.0, (s, v) => s + v * v) / 40000);
      expect(rms, closeTo(math.sqrt(0.5), 0.01));
    });
  });

  group('providers (mocked)', () {
    test('Google: the key in a header only, the voice and rate asked, the WAV read back', () async {
      late Uri url;
      late Map<String, String> headers;
      late Map<String, Object?> body;
      final g = GoogleTts(
          key: 'KEY-123-secret',
          http: (u, h, b) async {
            url = u;
            headers = h;
            body = jsonDecode(utf8.decode(b)) as Map<String, Object?>;
            return (status: 200, body: Uint8List.fromList(utf8.encode(jsonEncode({'audioContent': base64.encode(_toneWav())}))));
          });
      final c = await g.speak(TtsAsk(text: 'Καλησπέρα', voice: googleVoiceId('Callirrhoe'), rate: 1.15));
      expect(c.rate, 48000);
      expect(url.toString(), isNot(contains('KEY')));
      expect(headers['X-Goog-Api-Key'], 'KEY-123-secret');
      expect(body['voice'], {'languageCode': 'el-GR', 'name': 'el-GR-Chirp3-HD-Callirrhoe'});
      expect((body['audioConfig'] as Map)['speakingRate'], 1.15);
      final bad = GoogleTts(key: 'KEY-123-secret', http: (u, h, b) async => (status: 403, body: Uint8List.fromList(utf8.encode('{"error":"denied"}'))));
      await expectLater(bad.speak(const TtsAsk(text: 'x', voice: 'el-GR-Chirp3-HD-Kore')),
          throwsA(isA<TtsException>().having((e) => e.code, 'code', 'bad_key').having((e) => '$e', 'text', isNot(contains('KEY')))));
      await expectLater(GoogleTts(key: '').speak(const TtsAsk(text: 'x', voice: 'v')), throwsA(isA<TtsException>().having((e) => e.code, 'code', 'no_key')));
      // a voice that refuses a speaking rate: asked again without one
      final rates = <Object?>[];
      final paced = GoogleTts(
          key: 'k',
          http: (u, h, b) async {
            final cfg = (jsonDecode(utf8.decode(b)) as Map)['audioConfig'] as Map;
            rates.add(cfg['speakingRate']);
            return cfg.containsKey('speakingRate')
                ? (status: 400, body: Uint8List.fromList(utf8.encode('{"error":{"message":"speaking_rate is not supported for this voice"}}')))
                : (status: 200, body: Uint8List.fromList(utf8.encode(jsonEncode({'audioContent': base64.encode(_toneWav())}))));
          });
      expect((await paced.speak(const TtsAsk(text: 'x', voice: 'el-GR-Chirp3-HD-Kore', rate: 1.2))).samples, isNotEmpty);
      expect(rates, [1.2, null]);
    });

    test('Azure: SSML with the rate, throttled answers asked again', () async {
      var calls = 0;
      final waits = <Duration>[];
      String? ssml;
      final a = AzureTts(
          key: 'AZ-KEY',
          region: 'westeurope',
          wait: (d) async => waits.add(d),
          http: (u, h, b) async {
            calls++;
            ssml = utf8.decode(b);
            expect(u.host, 'westeurope.tts.speech.microsoft.com');
            expect(h['Ocp-Apim-Subscription-Key'], 'AZ-KEY');
            return calls == 1 ? (status: 429, body: Uint8List(0)) : (status: 200, body: _toneWav());
          });
      final c = await a.speak(const TtsAsk(text: 'Α & Β', voice: 'el-GR-AthinaNeural', rate: 1.2));
      expect(c.samples, isNotEmpty);
      expect(calls, 2);
      expect(waits, [const Duration(seconds: 10)]);
      expect(ssml, contains("<prosody rate='+20%'>Α &amp; Β</prosody>"));
    });

    test('Supertonic: one request line per clip, the clip read and deleted, a stop asks again', () async {
      final w = _Worker();
      final s = SupertonicTts(scratch: tmp.path, startWorker: () async => w, steps: 16);
      final c = await s.speak(const TtsAsk(text: 'Καλη\tσπέρα\n', voice: '5', rate: 1.1));
      expect(c.samples.length, 4800);
      expect(w.lines.single.split('\t').take(4), ['5', '1.10', '16', 'el']);
      expect(w.lines.single.split('\t').last, 'Καλη σπέρα ');
      expect(tmp.listSync().whereType<File>(), isEmpty);
      w.stopNext = true;
      await expectLater(s.speak(const TtsAsk(text: 'x', voice: '0')), throwsA(isA<TtsException>().having((e) => e.code, 'code', 'stopped')));
      expect(s.cacheTag, 'supertonic3-int8-s16');
    });
  });

  group('the track', () {
    final script = SpokenScript(
      lines: parseReaderSrt(_reader, names: VoicesFile.parse(_voices).speakers.keys.toSet()),
      file: 'x.reader.srt',
      lang: 'ell',
      voices: VoicesFile.parse(_voices),
    );
    VoiceAssignment voices() => assignVoices(script.lines, script.voices, defaultVoiceTable('supertonic'), 'supertonic');

    // (0.57.4 S: 0.56's level and pace pinned here, its tracks' keys unchanged; 0.57.4's own defaults in the test after it)
    SpokenBuilder b056(TtsProvider p) => SpokenBuilder(provider: p, cache: SpokenCache(tmp.path), targetLufs: -27, baseRate: 1.0, maxRate: 1.3);

    test('each line at its cue start, cut before the next, at -27 LUFS, as long as the film; found again at no cost', () async {
      final voice = _FakeVoice();
      final b = b056(voice);
      final t = await b.build('/f/Film_2026.master.mkv', script, voices(), filmS: 12);
      expect((t.lines, t.cut, t.reused), (4, 1, false));
      expect(t.spedUp, 1); // the long line asked at 1.3x
      expect(voice.asked[1].rate, 1.3);
      final wav = readPcmWav(File(t.path).readAsBytesSync())!;
      expect(wav.rate, 48000);
      // exactly the film (0.56.1: 0.56.0 added a second nothing needed)
      expect(wav.samples.length, (12 * 48000));
      // silence before the first cue, sound right after it
      expect(wav.samples.take(48000 - 10).every((v) => v == 0), isTrue);
      expect(wav.samples.skip(48000 + 2400).take(2400).any((v) => v.abs() > 0.01), isTrue);
      // the second line (3.5 s) stops before the third (6.0 s)
      expect(wav.samples.skip((6.0 * 48000).round() - 900).take(900).every((v) => v.abs() < 1e-3), isTrue);
      expect(integratedLufs(Float64List.fromList(wav.samples.sublist(48000, 4 * 48000))), closeTo(-27, 1.0));
      // a second preparation: the same file, nothing asked
      final again = _FakeVoice();
      final t2 = await b056(again).build('/f/Film_2026.master.mkv', script, voices(), filmS: 12);
      expect((t2.path, t2.reused), (t.path, true));
      expect(again.asked, isEmpty);
      // the track gone, the clips stay: made again without asking
      File(t.path).deleteSync();
      final t3 = await b056(again).build('/f/Film_2026.master.mkv', script, voices(), filmS: 12);
      expect((t3.reused, t3.sent), (false, 0));
      expect(again.asked, isEmpty);
    });

    // 0.57.4 (S, we on 2026-11-24 listening to EL - SUB: "louder and a little bit faster")
    test('S: the defaults: every line at 1.1x, a long one up to 1.4x, -16 LUFS, the peaks under -1 dBFS; another track', () async {
      final voice = _FakeVoice();
      final t = await SpokenBuilder(provider: voice, cache: SpokenCache(tmp.path)).build('/f/Film_2026.master.mkv', script, voices(), filmS: 12);
      expect(voice.asked.map((a) => a.rate), everyElement(inInclusiveRange(spokenBaseRate, spokenMaxRate)));
      expect(voice.asked.first.rate, spokenBaseRate);
      expect(voice.asked[1].rate, greaterThan(spokenBaseRate), reason: 'the long line');
      final wav = readPcmWav(File(t.path).readAsBytesSync())!;
      expect(integratedLufs(Float64List.fromList(wav.samples.sublist(48000, 4 * 48000))), closeTo(spokenTargetLufs, 1.5));
      expect(wav.samples.map((v) => v.abs()).reduce(math.max), lessThanOrEqualTo(spokenPeakMax));
      final old = b056(_FakeVoice());
      expect(t.path, isNot(old.trackPath('/f/Film_2026.master.mkv', script, voices(), 12)), reason: 'a new level and pace: a new track');
    });

    // 0.57.4 (S, we: stay inside Google's free allowance)
    test("S: a film in the cache at 0.56's pace gets its 1.1x track without asking: each line time-stretched", () async {
      final first = _FakeVoice();
      await b056(first).build('/f/Film_2026.master.mkv', script, voices(), filmS: 12);
      expect(first.asked, isNotEmpty);
      final never = _FakeVoice(failAt: 1);
      final t = await SpokenBuilder(provider: never, cache: SpokenCache(tmp.path)).build('/f/Film_2026.master.mkv', script, voices(), filmS: 12);
      expect(never.asked, isEmpty, reason: 'no new characters');
      expect(t.sent, 0);
      expect(t.notes.last, contains('sped up from the cache'));
      expect(File(t.path).existsSync(), isTrue);
      // the stretched clips are in the cache now: a third build finds them at their own rates
      final third = _FakeVoice(failAt: 1);
      await SpokenBuilder(provider: third, cache: SpokenCache(tmp.path)).build('/f/Film_2026.master.mkv', script, voices(), filmS: 12.5);
      expect(third.asked, isEmpty);
    });

    test('S: the time-stretch keeps the pitch: 1.1x is 1/1.1 as long and still 440 Hz', () {
      final x = Float64List.fromList([for (var i = 0; i < 48000; i++) 0.3 * math.sin(2 * math.pi * 440 * i / 48000)]);
      final y = timeStretch(x, 1.1, 48000);
      expect(y.length, closeTo(48000 / 1.1, 2));
      var crossings = 0;
      for (var i = 1000; i < y.length - 1000; i++) {
        if (y[i - 1] < 0 && y[i] >= 0) crossings++;
      }
      final hz = crossings / ((y.length - 2000) / 48000);
      expect(hz, closeTo(440, 8));
      expect(identical(timeStretch(x, 1.0, 48000), x), isTrue);
    });

    test('S: the rate fits from 1.1x; the gentle limiter leaves the voice and bends only the peaks', () {
      expect(fitRate(2, 3, base: 1.1, maxRate: 1.4), 1.1);
      expect(fitRate(3.6, 3, base: 1.1, maxRate: 1.4), 1.2);
      expect(fitRate(10, 3, base: 1.1, maxRate: 1.4), 1.4);
      expect(softLimit(0.3), 0.3);
      expect(softLimit(-0.5), -0.5);
      expect(softLimit(0.7), allOf(greaterThan(0.6), lessThan(0.7)));
      expect(softLimit(4.0), allOf(greaterThan(0.85), lessThan(spokenPeakMax)));
      expect(softLimit(-4.0), -softLimit(4.0));
      expect(softLimit(0.8), lessThan(softLimit(0.9)), reason: 'it keeps the order of the samples');
    });

    test('a failed line: no track at all', () async {
      final b = SpokenBuilder(provider: _FakeVoice(failAt: 2), cache: SpokenCache(tmp.path));
      await expectLater(b.build('/f/F.mkv', script, voices(), filmS: 12), throwsA(isA<SpokenBuildException>().having((e) => e.code, 'code', 'engine')));
      expect(Directory(SpokenCache(tmp.path).tracksDir).listSync().where((f) => f.path.endsWith('.wav')), isEmpty);
    });

    test('the meter: characters a month, a warning at 80 %, no request past the allowance', () async {
      var now = DateTime(2026, 11, 14);
      final m = UsageMeter('${tmp.path}${Platform.pathSeparator}usage.json', now: () => now);
      final cloud = _FakeVoice(cloudy: true);
      final t = await SpokenBuilder(provider: cloud, cache: SpokenCache(tmp.path), meter: m, allowance: 1000, wait: (_) async {})
          .build('/f/F.mkv', script, voices(), filmS: 12);
      expect(t.sent, script.characters);
      expect(m.sent('google'), script.characters);
      expect(UsageMeter(m.file, now: () => now).sent('google'), script.characters, reason: 'kept in usage.json');
      expect(m.warns('google', 150), isTrue);
      expect(m.warns('google', 1000), isFalse);
      now = DateTime(2026, 12, 1);
      expect(m.sent('google'), 0);
      now = DateTime(2026, 11, 30);
      final other = SpokenScript(lines: const [SpokenLine(startS: 1, endS: 2, text: 'Ένα καινούργιο κείμενο')], file: 'x', lang: 'ell');
      final limited = _FakeVoice(cloudy: true);
      await expectLater(
          SpokenBuilder(provider: limited, cache: SpokenCache(tmp.path), meter: m, allowance: script.characters + 5)
              .build('/f/G.mkv', other, assignVoices(other.lines, VoicesFile.empty, const {}, 'google'), filmS: 5),
          throwsA(isA<SpokenBuildException>().having((e) => e.code, 'code', 'limit')));
      expect(limited.asked, isEmpty);
    });

    test('a film starts: the laptop voice is stopped and the line asked again after it', () async {
      final w = _Worker()..stopNext = true;
      var waited = 0;
      final s = SupertonicTts(scratch: '${tmp.path}${Platform.pathSeparator}s', startWorker: () async => w);
      final one = SpokenScript(lines: const [SpokenLine(startS: 0, endS: 1, text: 'Γεια')], file: 'x', lang: 'ell');
      final t = await SpokenBuilder(provider: s, cache: SpokenCache(tmp.path), ready: () async => waited++)
          .build('/f/F.mkv', one, assignVoices(one.lines, VoicesFile.empty, const {}, 'supertonic'), filmS: 3);
      expect((t.lines, waited, w.lines.length), (1, 2, 2));
    });

    test('the key is never written: not in the cache, the track, its report or the meter', () async {
      const key = 'AIzaSy-THE-OWNERS-KEY-0000';
      final g = GoogleTts(
          key: key,
          http: (u, h, b) async => (status: 200, body: Uint8List.fromList(utf8.encode(jsonEncode({'audioContent': base64.encode(_toneWav())})))));
      final m = UsageMeter('${tmp.path}${Platform.pathSeparator}usage.json');
      final a = assignVoices(script.lines, script.voices, defaultVoiceTable('google'), 'google');
      await SpokenBuilder(provider: g, cache: SpokenCache(tmp.path), meter: m, wait: (_) async {}).build('/f/F.mkv', script, a, filmS: 12);
      for (final f in tmp.listSync(recursive: true).whereType<File>()) {
        expect(latin1.decode(f.readAsBytesSync()).contains(key), isFalse, reason: f.path);
      }
    });

    test("our key file: read at each request, sent in the header, written nowhere", () async {
      const key = 'AIzaSy-FAKE-KEY-FROM-A-FILE-9999';
      final keys = Directory.systemTemp.createTempSync('spoken_key');
      addTearDown(() => keys.deleteSync(recursive: true));
      final kf = File('${keys.path}${Platform.pathSeparator}google-tts-key.txt')..writeAsStringSync('$key\r\n');
      final seen = <String?>[];
      final g = GoogleTts(
          keyFile: kf.path,
          http: (u, h, b) async {
            seen.add(h['X-Goog-Api-Key']);
            expect(u.toString(), isNot(contains(key)));
            return (status: 200, body: Uint8List.fromList(utf8.encode(jsonEncode({'audioContent': base64.encode(_toneWav())}))));
          });
      final m = UsageMeter('${tmp.path}${Platform.pathSeparator}usage.json');
      final a = assignVoices(script.lines, script.voices, defaultVoiceTable('google'), 'google');
      await SpokenBuilder(provider: g, cache: SpokenCache(tmp.path), meter: m, wait: (_) async {}).build('/f/K.mkv', script, a, filmS: 12);
      expect(seen, everyElement(key));
      for (final f in tmp.listSync(recursive: true).whereType<File>()) {
        expect(latin1.decode(f.readAsBytesSync()).contains(key), isFalse, reason: f.path);
      }
      // the file gone: no key, nothing sent
      kf.deleteSync();
      await expectLater(g.speak(const TtsAsk(text: 'x', voice: 'el-GR-Chirp3-HD-Kore')),
          throwsA(isA<TtsException>().having((e) => e.code, 'code', 'no_key').having((e) => '$e', 'text', isNot(contains(key)))));
    });
  });

  group('the spoken version on a phone place', () {
    test('hall16: the first free phone place, EL - SUB on the phones, the graph reads the track; the show file unchanged', () async {
      final rules = repoRules();
      final film = '${tmp.path}${Platform.pathSeparator}Silver_2026.master.mkv';
      final item = await _silverItem(rules, film);
      final raw = item.extra['film_tracks'];
      final p = spokenPlaceOf(raw, audioTracks: 5);
      expect(p.why, isNull);
      expect((p.place!.slot, p.place!.usb, p.place!.aid), ('V6', 7, 6));
      final wav = File('${tmp.path}${Platform.pathSeparator}t.wav')..writeAsBytesSync(_toneWav());
      final track = SpokenTrack(path: wav.path, lang: 'ell', provider: 'supertonic', lines: 4, characters: 120, voices: const ['5']);
      final before = ShowFile.encodeRaw({'items': [ShowFile.encodeItem(item)]});
      SpokenVersions.instance.set(
          item.id,
          SpokenStatus.ready(SpokenVersion(
              film: item.film, size: 1, track: track, place: p.place!, name: 'EL - SUB', programInfo: spokenProgramInfoEl)));
      final names = filmNamesOf(item, fileSize: 1);
      expect(names.ready, isTrue, reason: '${names.why?.en}');
      final sub = names.slots.where((s) => s.name == 'EL - SUB').single;
      expect((sub.auracast, sub.usbChannel, sub.profileRole, sub.programInfo, sub.lang), (false, 6, 'spoken', spokenProgramInfoEl, 'ell'));
      final live = liveAudioOf(item, cardChannels: 16, fileSize: 1, layout: 'hall16').live!;
      expect(live.audioFiles, [wav.path]);
      // (0.57.4 S: the Original under the voice by default: the voice split for the ducking, the mix on its place)
      expect(live.graph, contains('[aid6]aformat=sample_fmts=fltp:channel_layouts=mono,aresample=48000,apad,asplit=2[spv][spk]'));
      expect(live.graph, contains('amix=inputs=2:duration=first:normalize=0,channelmap=map=0-FLC:channel_layout=FLC[a5]'));
      expect(live.graph, isNot(contains('anullsrc=r=48000:cl=mono,channelmap=map=0-FLC')));
      // the record as edited and saved: unchanged
      expect(FilmTracksRecord.of(item)!.broadcasts.any((b) => b['role'] == 'spoken'), isFalse);
      expect(ShowFile.encodeRaw({'items': [ShowFile.encodeItem(item)]}), before);
      // the track's file gone: the film plays as before
      wav.deleteSync();
      expect(liveAudioOf(item, cardChannels: 16, fileSize: 1, layout: 'hall16').live!.audioFiles, isEmpty);
      expect(filmNamesOf(item, fileSize: 1).slots.any((s) => s.name == 'EL - SUB'), isFalse);
      // another film size: not laid over either
      wav.writeAsBytesSync(_toneWav());
      expect(filmNamesOf(item, fileSize: 2).slots.any((s) => s.name == 'EL - SUB'), isFalse);
      SpokenVersions.instance.clear();
      expect(filmTracksOverlay, isNull);
    });

    test("0.56.1: the reading delay measured on the film's clear-dialogue track (mpv's track 3 here), or Settings' value", () async {
      final rules = repoRules();
      final film = '${tmp.path}${Platform.pathSeparator}Silver_2026.master.mkv';
      File(film).writeAsStringSync('x');
      // 30 lines, one every 3.5 s, each spoken 0.4 s after its cue starts
      String ts(double s) => '00:${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).floor().toString().padLeft(2, '0')},${((s % 1) * 1000).round().toString().padLeft(3, '0')}';
      final srt = StringBuffer();
      for (var i = 0; i < 30; i++) {
        srt.write('${i + 1}\n${ts(2 + i * 3.5)} --> ${ts(4 + i * 3.5)}\nΓραμμή $i.\n\n');
      }
      File('${tmp.path}${Platform.pathSeparator}Silver_2026.ell.reader.srt').writeAsStringSync(srt.toString());
      final levels = Float32List(11000)..fillRange(0, 11000, -80);
      for (var i = 0; i < 30; i++) {
        levels.fillRange(((2.4 + i * 3.5) * 100).round(), ((4.2 + i * 3.5) * 100).round(), -20);
      }
      final item = await _silverItem(rules, film);
      final asked = <int>[];
      final delays = ReadingDelayFinder(
          cache: SpokenCache(tmp.path),
          decode: (_, aid) async {
            asked.add(aid);
            return (levels: levels, stopped: false);
          });
      Future<SpokenStatus> prepare({double? fixed}) => prepareSpokenVersion(
            item: item,
            film: film,
            raw: item.extra['film_tracks'],
            size: 1,
            builder: SpokenBuilder(provider: _FakeVoice(), cache: SpokenCache(tmp.path)),
            lang: 'ell',
            table: defaultVoiceTable('supertonic'),
            info: (audioTracks: 5, durationS: 110),
            delays: delays,
            fixedDelayS: fixed,
          );
      final s = await prepare();
      expect(asked, [3], reason: "the clear dialogue (hoh), the film's third audio track");
      final d = s.version!.track.delay;
      expect((d.source, d.delayS), ('auto', 0.4));
      final j = jsonDecode(File('${s.version!.track.path}.json').readAsStringSync()) as Map;
      expect((j['delay_s'], j['delay_source'], j['duration_s']), (0.4, 'auto', 110.0));
      expect(j['match_score'], greaterThan(clearScore));
      final f = await prepare(fixed: 0.6);
      expect((f.version!.track.delay.source, f.version!.track.delay.delayS), ('fixed', 0.6));
      expect(f.version!.track.path, isNot(s.version!.track.path));
      expect(asked, [3], reason: 'a fixed delay decodes nothing');
    });

    test('no room: every phone place taken; a film that does not play its live mapping', () async {
      final rules = repoRules();
      final item = await _silverItem(rules, '${tmp.path}${Platform.pathSeparator}Silver_2026.master.mkv');
      final raw = (item.extra['film_tracks'] as Map).cast<String, Object?>();
      final full = {
        ...raw,
        'broadcasts': [
          ...raw['broadcasts'] as List,
          for (var u = 3; u <= 16; u++) {'slot': 'X$u', 'usb': [u], 'auracast': false},
        ],
      };
      expect(spokenPlaceOf(full, audioTracks: 5).why, 'full');
      expect(spokenPlaceOf({...raw, 'play': 'track'}, audioTracks: 5).why, 'not_live');
      expect(spokenPlaceOf(null, audioTracks: 5).why, 'not_live');
      // a mapping that already reads more tracks than the film's (its own audio files): left alone
      expect(spokenPlaceOf(raw, audioTracks: 3).why, 'audio_files');
    });

    test('0.57.8: a second language (EN - SUB) on the next phone place, its own labels and file; alone on the first place', () async {
      final rules = repoRules();
      final film = '${tmp.path}${Platform.pathSeparator}Silver_2026.master.mkv';
      final item = await _silverItem(rules, film);
      final raw = item.extra['film_tracks'];
      final p1 = spokenPlaceOf(raw, audioTracks: 5).place!;
      final p2 = spokenPlaceOf(raw, audioTracks: 5, skip: 1).place!;
      expect(p2.index, greaterThan(p1.index));
      expect(p2.aid, 7, reason: "mpv's track after the film's five and the first spoken file");
      final w1 = File('${tmp.path}${Platform.pathSeparator}t1.wav')..writeAsBytesSync(_toneWav());
      final w2 = File('${tmp.path}${Platform.pathSeparator}t2.wav')..writeAsBytesSync(_toneWav());
      SpokenVersions.instance.set(
          item.id,
          SpokenStatus.ready(SpokenVersion(
              film: item.film, size: 1, place: p1, name: 'EL - SUB', programInfo: spokenProgramInfoEl, filmAudioTracks: 5, //
              track: SpokenTrack(path: w1.path, lang: 'ell', provider: 'google', lines: 4, characters: 120, voices: const ['x']))));
      SpokenVersions.instance.setSecond(
          item.id,
          SpokenStatus.ready(SpokenVersion(
              film: item.film, size: 1, place: p2, name: 'EN - SUB', programInfo: 'Spoken subtitles', filmAudioTracks: 5, //
              track: SpokenTrack(path: w2.path, lang: 'eng', provider: 'google', lines: 3, characters: 90, voices: const ['y']))));
      final names = filmNamesOf(item, fileSize: 1);
      expect(names.ready, isTrue, reason: '${names.why?.en}');
      final el = names.slots.singleWhere((s) => s.name == 'EL - SUB');
      final en = names.slots.singleWhere((s) => s.name == 'EN - SUB');
      expect((en.auracast, en.profileRole, en.programInfo, en.lang), (false, 'spoken', 'Spoken subtitles', 'eng'));
      expect(en.usbChannel, isNot(el.usbChannel));
      final live = liveAudioOf(item, cardChannels: 16, fileSize: 1, layout: 'hall16').live!;
      expect(live.audioFiles, [w1.path, w2.path]);
      expect(live.graph, contains('[aid6]aformat=sample_fmts=fltp:channel_layouts=mono,aresample=48000,apad,asplit=2[spv][spk]'));
      expect(live.graph, contains('[aid7]aformat=sample_fmts=fltp:channel_layouts=mono,aresample=48000,apad,asplit=2[spv2][spk2]'));
      expect(live.graph, contains('[a0sp]asplit=3[a0][sporig][sporig2]'), reason: 'the Original under each voice');
      // the first language's track gone: the second alone, on the first free place
      w1.deleteSync();
      final alone = liveAudioOf(item, cardChannels: 16, fileSize: 1, layout: 'hall16').live!;
      expect(alone.audioFiles, [w2.path]);
      expect(alone.graph, contains('[aid6]aformat=sample_fmts=fltp:channel_layouts=mono,aresample=48000,apad,asplit=2[spv2][spk2]'));
      expect(filmNamesOf(item, fileSize: 1).slots.singleWhere((s) => s.name == 'EN - SUB').usbChannel, el.usbChannel);
      SpokenVersions.instance.clear();
      expect(filmTracksOverlay, isNull);
    });

    test("0.57.8: the second language reads Describa's reader file only, on the place after the first's", () async {
      final rules = repoRules();
      final film = '${tmp.path}${Platform.pathSeparator}Silver_2026.master.mkv';
      File(film).writeAsStringSync('x');
      final item = await _silverItem(rules, film);
      // an English subtitle list of the item: never read as the second language
      final subs = File('${tmp.path}${Platform.pathSeparator}Silver_2026.eng.srt')..writeAsStringSync('1\n00:00:01,000 --> 00:00:02,000\nHello.\n\n');
      Future<SpokenStatus> prepare({required bool afterFirst}) => prepareSpokenVersion(
            item: item,
            film: film,
            raw: item.extra['film_tracks'],
            size: 1,
            builder: SpokenBuilder(provider: _FakeVoice(), cache: SpokenCache(tmp.path)),
            lang: 'eng',
            table: defaultVoiceTable('supertonic'),
            info: (audioTracks: 5, durationS: 110),
            subtitleFiles: [subs.path],
            fixedDelayS: 0.4,
            second: true,
            afterFirst: afterFirst,
          );
      expect((await prepare(afterFirst: true)).why, 'no_text', reason: 'no reader file: nothing (the list would read every line)');
      File('${tmp.path}${Platform.pathSeparator}Silver_2026.eng.reader.srt')
          .writeAsStringSync('1\n00:00:05,000 --> 00:00:07,000\nOnly this line is spoken.\n\n');
      final s = await prepare(afterFirst: true);
      expect(s.ready, isTrue, reason: s.why);
      expect(s.version!.track.lang, 'eng');
      expect(s.version!.track.path, contains('Silver_2026.eng.'), reason: 'its own track, by film and language');
      expect(s.version!.place.index, spokenPlaceOf(item.extra['film_tracks'], audioTracks: 5, skip: 1).place!.index);
      expect((await prepare(afterFirst: false)).version!.place.index, spokenPlaceOf(item.extra['film_tracks'], audioTracks: 5).place!.index,
          reason: 'no first version: the first free place');
    });

    test("0.57.8: the voice table in the language read: Google's stars in its region, Azure's English voices; Greek as it is", () {
      final g = {...defaultVoiceTable('google'), 'F2': ''};
      expect(voiceTableFor(g, 'google', 'ell'), same(g));
      final en = voiceTableFor(g, 'google', 'eng');
      expect(en['F1'], 'en-GB-Chirp3-HD-Callirrhoe');
      expect(en['M1'], 'en-GB-Chirp3-HD-Enceladus');
      expect(en['F2'], 'en-GB-Chirp3-HD-Aoede', reason: "an empty slot: the provider's default, in English");
      expect(en['narrator'], '');
      final az = voiceTableFor(defaultVoiceTable('azure'), 'azure', 'eng');
      expect({...az.values.where((v) => v.isNotEmpty)}, {'en-GB-SoniaNeural', 'en-GB-RyanNeural'});
      expect(voiceTableFor(defaultVoiceTable('supertonic'), 'supertonic', 'eng')['F1'], '0');
    });
  });
}

class _Worker implements TtsWorker {
  final lines = <String>[];
  var stopNext = false;

  @override
  Future<String> request(String line) async {
    lines.add(line);
    if (stopNext) {
      stopNext = false;
      return 'err stopped';
    }
    final out = line.split('\t')[4];
    File(out).writeAsBytesSync(_toneWav());
    return 'ok 4800 48000 10';
  }

  @override
  void kill() {}
}

/// Silver Robins' item as 0.55's tests make it: hall16, the Greek AD in the hall, four on Auracast, the Original on
/// the phones only.
Future<ShowItem> _silverItem(TrackRules rules, String film) async {
  Map<String, Object?> audio(int i, String title, List<String> flags) => {
        'index': i, 'codec_type': 'audio', 'codec_name': 'flac', 'sample_fmt': 's32', 'sample_rate': '48000', 'channels': 2, //
        'channel_layout': 'stereo', 'tags': {'language': 'ell', 'title': title}, 'disposition': {for (final f in flags) f: 1},
      };
  final probe = {
    'format': {'format_name': 'matroska,webm', 'duration': '1195.334000'},
    'streams': [
      {'index': 0, 'codec_type': 'video', 'codec_name': 'h264', 'disposition': {'default': 1}},
      audio(1, 'Original version (Greek)', ['default', 'original']),
      audio(2, 'Audio description (Greek)', ['visual_impaired']),
      audio(3, 'Clear dialogue (hard of hearing)', ['hearing_impaired']),
      audio(4, 'Ελληνικά – Εύκολη Γλώσσα (Easy Greek)', ['dub']),
      audio(5, 'Ελληνικά – Εύκολη Γλώσσα με ακουστική περιγραφή (Easy Greek, AD)', ['dub', 'visual_impaired']),
    ],
  };
  final res = await Recogniser(rules).recognise(film, ProbeInfo.fromFfprobe(probe), sidecars: false);
  final p = buildProposal(film, res, rules, channels: 16, hall: 'ell', layout: 'hall16');
  RecognisedTrack by(String role) => res.audio.firstWhere((t) => t.role == role, orElse: () => res.audio.firstWhere((t) => t.role == 'easy'));
  final live = livePlan(res, rules, channels: 16, hall: 'ell', layout: 'hall16', choice: livePositions([
    (track: by('ad'), auracast: true),
    (track: res.audio[4], auracast: true),
    (track: res.audio[3], auracast: true),
    (track: by('hoh'), auracast: true),
    (track: by('original'), auracast: false),
  ], layout: 'hall16'));
  final c = FilmTracksChoice(
      proposal: p,
      confirmed: true,
      names: {for (final v in live.versions) if (v.broadcast != null) v.slot: v.broadcast!},
      play: SoundWay.live,
      playBy: 'operator',
      livePlan: live);
  final raw = <String, Object?>{'id': 'silver', 'film': film};
  raw.addAll(filmTracksChanges(raw, c, size: 1));
  return ShowItem(id: 'silver', film: film, extra: {'film_tracks': raw['film_tracks']});
}
