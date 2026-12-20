// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// 0.56.1 (our report of 2026-11-17: "subtitles are coming earlier"): the spoken subtitles' reading delay. The
// lag finder on synthetic dialogue (speech bursts at known offsets after the cues, no speech, a music bed with and
// without speech over it, too few lines, each 5-minute part), the film's dialogue track in its record, the 10 ms
// levels of a WAV as mpv writes it, the finder (Settings' fixed value, measured once and kept, a film loaded while it
// decodes, no player), the builder placing each line at its cue's start plus the delay (the windows the same length,
// the clips found again, the track exactly as long as the film, another delay another track) and the pre-show row.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

/// Cues of 1.2..3.5 s with gaps of 0.4..2.5 s over [seconds] (seeded: the same every run).
List<SpokenLine> _cues(double seconds, {int seed = 7}) {
  final r = math.Random(seed);
  final out = <SpokenLine>[];
  var t = 2.0;
  while (true) {
    final len = 1.2 + r.nextDouble() * 2.3;
    if (t + len > seconds - 2) break;
    out.add(SpokenLine(startS: t, endS: t + len, text: 'line ${out.length}'));
    t += len + 0.4 + r.nextDouble() * 2.1;
  }
  return out;
}

/// 10 ms levels: [floorDb] everywhere, speech at [speechDb] from each cue's start + [lag] (a little jitter) to a
/// little before its end + [lag], with short pauses inside (people breathe).
Float32List _dialogue(List<SpokenLine> cues, double seconds, double lag, {double speechDb = -20, double floorDb = -70, int seed = 3}) {
  final r = math.Random(seed);
  final n = (seconds / levelBlockS).round();
  final x = Float32List(n)..fillRange(0, n, floorDb);
  for (final c in cues) {
    final j = (r.nextDouble() - 0.5) * 0.08;
    final a = ((c.startS + lag + j) / levelBlockS).round(), b = ((c.endS + lag - 0.2) / levelBlockS).round();
    for (var i = math.max(0, a); i < math.min(n, b); i++) {
      if (r.nextDouble() < 0.12) continue; // a pause between words
      x[i] = speechDb + (r.nextDouble() - 0.5) * 6;
    }
  }
  return x;
}

/// A 16-bit WAV as mpv's ao=pcm writes it: WAVE_FORMAT_EXTENSIBLE (a 40-byte fmt), [dataSize] as written (0: a
/// decoder stopped before it wrote the sizes).
Uint8List _mpvWav(Int16List s, {int rate = 16000, int? dataSize}) {
  final b = BytesBuilder();
  void u32(int v) => b.add((ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List());
  void u16(int v) => b.add((ByteData(2)..setUint16(0, v, Endian.little)).buffer.asUint8List());
  b.add(ascii.encode('RIFF'));
  u32(dataSize == null ? 60 + s.length * 2 : 0);
  b.add(ascii.encode('WAVEfmt '));
  u32(40);
  u16(0xFFFE);
  u16(1);
  u32(rate);
  u32(rate * 2);
  u16(2);
  u16(16);
  u16(22);
  u16(16);
  u32(4);
  b.add(Uint8List(16)); // the sub-format GUID (PCM)
  b.add(ascii.encode('data'));
  u32(dataSize ?? s.length * 2);
  b.add(s.buffer.asUint8List());
  return b.takeBytes();
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('reading_delay'));
  tearDown(() {
    SpokenVersions.instance.clear();
    tmp.deleteSync(recursive: true);
  });

  group('the lag finder', () {
    const film = 900.0; // 15 minutes: three 5-minute parts
    final cues = _cues(film);

    test('speech bursts at known offsets after the cues: the offset found to 10 ms, clear, the same in each part', () {
      for (final lag in [0.0, 0.18, 0.35, 0.62, 0.95]) {
        final m = findReadingLag(cues, _dialogue(cues, film, lag));
        expect(m.clear, isTrue, reason: 'lag $lag');
        expect(m.lagS, closeTo(lag, 0.021), reason: 'lag $lag');
        expect(m.score, greaterThan(0.5));
        expect(m.peak, greaterThan(clearPeak));
        expect(m.parts.length, 3);
        for (final p in m.parts) {
          expect(p.lagS, closeTo(lag, 0.031), reason: 'lag $lag, part ${p.fromS}');
        }
      }
    });

    test('speech before the cues: measured, the delay 0.00; far after them: the delay 1.00 at most', () {
      final early = findReadingLag(cues, _dialogue(cues, film, -0.3));
      expect(early.clear, isTrue);
      expect(early.lagS, closeTo(-0.3, 0.021));
      expect(early.delayS, 0.0);
      final late = findReadingLag(cues, _dialogue(cues, film, 1.2));
      expect(late.lagS, closeTo(1.2, 0.021));
      expect(late.delayS, lagSearchMaxS);
    });

    test('cues that stay on screen after the speech: the onset, not the middle of the overlap (Silver: 0.43, not 0.30)', () {
      // speech 0.6 s shorter than its cue: every lag from 0.0 to 0.6 puts the whole speech inside the cue
      final n = (film / levelBlockS).round();
      final x = Float32List(n)..fillRange(0, n, -70);
      for (final c in cues) {
        for (var i = ((c.startS + 0.6) / levelBlockS).round(); i < math.min(n, ((c.endS) / levelBlockS).round()); i++) {
          x[i] = -20;
        }
      }
      final m = findReadingLag(cues, x);
      expect(m.clear, isTrue);
      expect(m.lagS, closeTo(0.6, 0.011));
    });

    test('no speech at all: not clear (the usual delay)', () {
      final m = findReadingLag(cues, Float32List((film / levelBlockS).round())..fillRange(0, (film / levelBlockS).round(), -90));
      expect((m.clear, m.why), (false, 'unclear'));
      expect(m.score.abs(), lessThan(clearScore));
    });

    test('a music bed alone: not clear; speech over a music bed: found above it', () {
      final n = (film / levelBlockS).round();
      final r = math.Random(11);
      final bed = Float32List.fromList([for (var i = 0; i < n; i++) -30 + (r.nextDouble() - 0.5) * 4]);
      final alone = findReadingLag(cues, bed);
      expect(alone.clear, isFalse);
      expect(alone.score, lessThan(clearScore));
      // the dialogue 12 dB over the bed
      final speech = _dialogue(cues, film, 0.4, speechDb: -18, floorDb: -200);
      final mixed = Float32List.fromList([for (var i = 0; i < n; i++) math.max(bed[i], speech[i])]);
      final m = findReadingLag(cues, mixed);
      expect(m.clear, isTrue);
      expect(m.lagS, closeTo(0.4, 0.021));
      expect(m.thresholdDb, greaterThan(-30));
    });

    test('too few lines: not measured', () {
      final few = cues.take(5).toList();
      final m = findReadingLag(few, _dialogue(few, film, 0.3));
      expect((m.clear, m.why), (false, 'few_lines'));
    });

    test("a drift shows in the parts' own lags", () {
      // the speech moves from +0.2 s to +0.6 s over the film (a subtitle file for another cut)
      final n = (film / levelBlockS).round();
      final x = Float32List(n)..fillRange(0, n, -70);
      for (final c in cues) {
        final lag = 0.2 + 0.4 * c.startS / film;
        for (var i = ((c.startS + lag) / levelBlockS).round(); i < math.min(n, ((c.endS + lag - 0.2) / levelBlockS).round()); i++) {
          x[i] = -20;
        }
      }
      final m = findReadingLag(cues, x);
      final lags = [for (final p in m.parts) p.lagS!];
      expect(lags.first, lessThan(lags.last - 0.2));
    });
  });

  test("the film's dialogue: its clear-dialogue version, else its original; a version from another file never", () {
    Map<String, Object?> b(String role, int stream, {int? input}) => {'role': role, 'stream': stream, 'input': ?input};
    expect(dialogueAidOf({'broadcasts': [b('ad', 1), b('original', 0), b('hoh', 2)]}), 3);
    expect(dialogueAidOf({'broadcasts': [b('ad', 1), b('original', 0)]}), 1);
    expect(dialogueAidOf({'broadcasts': [b('hoh', 0, input: 1), b('original', 4)]}), 5);
    // a version switched off the phones keeps its stream: still the film's dialogue
    expect(dialogueAidOf({'broadcasts': [b('ad', 1), {...b('hoh', 2), 'sent': false}]}), 3);
    expect(dialogueAidOf({'broadcasts': [b('ad', 1)]}), isNull);
    expect(dialogueAidOf(null), isNull);
  });

  group("the dialogue's levels", () {
    test('a WAV as mpv writes it: 10 ms blocks in dBFS; one whose sizes were never written read to its end', () async {
      final s = Int16List(16000 * 2);
      // second 1: a sine at 0.1 (-23 dBFS RMS)
      for (var i = 16000; i < 32000; i++) {
        s[i] = (0.1 * 32767 * math.sin(2 * math.pi * 440 * i / 16000)).round();
      }
      final f = File('${tmp.path}${Platform.pathSeparator}d.wav')..writeAsBytesSync(_mpvWav(s));
      final l = (await readWavLevels(f.path))!;
      expect(l.length, 200);
      expect(l[50], -180);
      expect(l[150], closeTo(20 * math.log(0.1 / math.sqrt2) / math.ln10, 0.2));
      f.writeAsBytesSync(_mpvWav(s, dataSize: 0));
      expect((await readWavLevels(f.path))!.length, 200);
      f.writeAsStringSync('not a wav');
      expect(await readWavLevels(f.path), isNull);
    });

    test("the pinned mpv decodes a film's track (skipped without it)", () async {
      const mpv = r'C:\tools\mpv-0.40.0\mpv.exe';
      if (!File(mpv).existsSync()) {
        markTestSkipped('no pinned mpv');
        return;
      }
      // a 3 s stereo 48 kHz file, a tone in its second second
      final x = Float64List(3 * 48000);
      for (var i = 48000; i < 96000; i++) {
        x[i] = 0.2 * math.sin(2 * math.pi * 300 * i / 48000);
      }
      final film = File('${tmp.path}${Platform.pathSeparator}film.wav')..writeAsBytesSync(wav16(toPcm16(x)));
      final r = await decodeDialogueLevels(mpv, film.path, 1, '${tmp.path}${Platform.pathSeparator}scratch');
      expect(r.stopped, isFalse);
      final l = r.levels!;
      expect(l.length, closeTo(300, 2));
      expect(l[50], lessThan(-90));
      expect(l[150], greaterThan(-20));
      expect(Directory('${tmp.path}${Platform.pathSeparator}scratch').listSync(), isEmpty, reason: 'the decoded file deleted');
      // stopped at once (a film loaded): nothing read, nothing left
      final s = await decodeDialogueLevels(mpv, film.path, 1, '${tmp.path}${Platform.pathSeparator}scratch', stop: () => true);
      expect((s.levels, s.stopped), (null, true));
      expect(Directory('${tmp.path}${Platform.pathSeparator}scratch').listSync(), isEmpty);
    });
  });

  group('the finder', () {
    const film = 600.0;
    final cues = _cues(film, seed: 5);

    test("Settings' fixed value: on the 0.05 s grid, nothing decoded", () async {
      var decoded = 0;
      final f = ReadingDelayFinder(cache: SpokenCache(tmp.path), decode: (_, _) async {
        decoded++;
        return (levels: null, stopped: false);
      });
      final d = await f.find(film: '/f/F.mkv', aid: 3, lines: cues, fixedS: 0.33);
      expect((d.delayS, d.source), (0.35, 'fixed'));
      expect((await f.find(film: '/f/F.mkv', aid: 3, lines: cues, fixedS: -2)).delayS, readingDelayMinS);
      expect(snapReadingDelay(1.4999), 1.5);
      expect(snapReadingDelay(-0.07), -0.05);
      expect(decoded, 0);
      expect(readingDelayChoices.first, -50);
      expect(readingDelayChoices.last, 150);
      expect(readingDelayChoices.length, 41);
    });

    test('measured once on the dialogue track, kept, found again without decoding', () async {
      final asked = <int>[];
      final film0 = File('${tmp.path}${Platform.pathSeparator}Film_2026.master.mkv')..writeAsStringSync('x');
      final f = ReadingDelayFinder(cache: SpokenCache(tmp.path), decode: (_, aid) async {
        asked.add(aid);
        return (levels: _dialogue(cues, film, 0.33), stopped: false);
      });
      final d = await f.find(film: film0.path, aid: 3, lines: cues);
      expect(d.source, 'auto');
      expect(d.delayS, closeTo(0.33, 0.021));
      expect(d.score, greaterThan(clearScore));
      expect(asked, [3]);
      final again = await f.find(film: film0.path, aid: 3, lines: cues);
      expect((again.source, again.delayS), (d.source, d.delayS));
      expect(again.score, closeTo(d.score!, 0.001));
      expect(asked, [3], reason: 'kept in the cache');
      // other cue times: measured again
      await f.find(film: film0.path, aid: 3, lines: cues.skip(1).toList());
      expect(asked, [3, 3]);
      expect(Directory('${tmp.path}${Platform.pathSeparator}delays').listSync().length, 2);
    });

    test('unclear speech, no dialogue track, no player, a decoder that fails: the usual 0.35 s and why', () async {
      final quiet = ReadingDelayFinder(
          cache: SpokenCache(tmp.path), decode: (_, _) async => (levels: Float32List((film / levelBlockS).round())..fillRange(0, 60000, -90), stopped: false));
      final u = await quiet.find(film: '/f/Q.mkv', aid: 1, lines: cues);
      expect((u.source, u.delayS, u.why), ('fallback', readingDelayFallbackS, 'unclear'));
      expect(u.score, isNotNull);
      expect((await quiet.find(film: '/f/Q.mkv', aid: null, lines: cues)).why, 'no_dialogue');
      expect((await quiet.find(film: '/f/R.mkv', aid: 1, lines: cues.take(5).toList())).why, 'few_lines');
      expect((await ReadingDelayFinder(cache: SpokenCache(tmp.path)).find(film: '/f/P.mkv', aid: 1, lines: cues)).why, 'no_player');
      final broken = ReadingDelayFinder(cache: SpokenCache(tmp.path), decode: (_, _) async => (levels: null, stopped: false));
      expect((await broken.find(film: '/f/B.mkv', aid: 1, lines: cues)).why, 'decode');
    });

    test('a film loaded while it decodes: stopped, then measured again after it; the pass ended: cancelled', () async {
      var calls = 0, waits = 0;
      final f = ReadingDelayFinder(
        cache: SpokenCache(tmp.path),
        ready: () async => waits++,
        decode: (_, _) async => ++calls == 1 ? (levels: null, stopped: true) : (levels: _dialogue(cues, film, 0.5), stopped: false),
      );
      final d = await f.find(film: '/f/L.mkv', aid: 2, lines: cues);
      expect((d.source, calls, waits), ('auto', 2, 2));
      expect(d.delayS, closeTo(0.5, 0.021));
      final ended = ReadingDelayFinder(cache: SpokenCache(tmp.path), cancelled: () => true, decode: (_, _) async => (levels: null, stopped: false));
      await expectLater(ended.find(film: '/f/M.mkv', aid: 2, lines: cues), throwsA(isA<SpokenBuildException>().having((e) => e.code, 'code', 'cancelled')));
    });

    test('in words: after, before, at; measured, Settings, the usual one', () {
      expect(readingDelayWords(const ReadingDelay(delayS: 0.35, source: 'auto', score: 0.4)), 'reads 0.35 s after the subtitles (measured on the film)');
      expect(readingDelayWords(const ReadingDelay.fixed(-0.2)), 'reads 0.20 s before the subtitles (Settings)');
      expect(readingDelayWords(const ReadingDelay.fixed(0)), "reads at the subtitles' times (Settings)");
      expect(readingDelayWords(const ReadingDelay.fallback('unclear')),
          "reads 0.35 s after the subtitles (the usual delay: the film's speech did not match the subtitles clearly)");
    });
  });

  group('the track with a delay', () {
    // a tone as long as the text at 14 characters a second
    final script = SpokenScript(
      lines: const [
        SpokenLine(startS: 1, endS: 3, text: 'Η άνοια άλλαξε τη μητέρα μου'),
        SpokenLine(startS: 3.5, endS: 5.5, text: 'Ένα κείμενο'),
        SpokenLine(startS: 6, endS: 8, text: 'Θα έλεγα.'),
        SpokenLine(startS: 10.5, endS: 11.5, text: 'Καλησπέρα.'),
      ],
      file: 'x.reader.srt',
      lang: 'ell',
    );
    VoiceAssignment voices() => assignVoices(script.lines, VoicesFile.empty, defaultVoiceTable('supertonic'), 'supertonic');

    int firstSound(List<double> x, int from) {
      for (var i = from; i < x.length; i++) {
        if (x[i].abs() > 1e-3) return i;
      }
      return -1;
    }

    test('each line at its cue start plus the delay, the windows the same, the clips found again, the film\'s length', () async {
      final voice = _Tone();
      final b = SpokenBuilder(provider: voice, cache: SpokenCache(tmp.path));
      final t0 = await b.build('/f/Film_2026.master.mkv', script, voices(), filmS: 12);
      final asked0 = voice.asked.length;
      final w0 = readPcmWav(File(t0.path).readAsBytesSync())!;
      expect(w0.samples.length, 12 * 48000, reason: 'exactly the film (0.56.0 added a second)');
      expect(firstSound(w0.samples, 0), closeTo(48000, 48));
      const d = ReadingDelay(delayS: 0.35, source: 'auto', score: 0.38, lagS: 0.35);
      final t1 = await b.build('/f/Film_2026.master.mkv', script, voices(), filmS: 12, delay: d);
      expect(t1.path, isNot(t0.path), reason: 'another delay, another track');
      final w1 = readPcmWav(File(t1.path).readAsBytesSync())!;
      expect(w1.samples.length, 12 * 48000);
      for (final l in script.lines.take(3)) {
        final at = ((l.startS + 0.35) * 48000).round();
        expect(w1.samples.skip(at - 2400).take(2390).every((v) => v.abs() < 1e-3), isTrue, reason: 'quiet before ${l.startS} + 0.35');
        expect(firstSound(w1.samples, at - 2400), closeTo(at, 48), reason: 'line at ${l.startS} + 0.35');
      }
      // the last line's window now ends at the film's end (12 - 10.85 = 1.15 s: its 0.7 s clip still fits); nothing
      // new asked (a last line that no longer fits would be the one asked again, faster)
      expect(voice.asked.length, asked0, reason: 'the same rates: every clip from the cache');
      expect(t1.lines, t0.lines);
      // the report
      final j = jsonDecode(File('${t1.path}.json').readAsStringSync()) as Map;
      expect((j['delay_s'], j['delay_source'], j['match_score'], j['duration_s']), (0.35, 'auto', 0.38, 12.0));
      // found again: the same track, its delay as asked now
      final again = await b.build('/f/Film_2026.master.mkv', script, voices(), filmS: 12, delay: const ReadingDelay.fallback('unclear'));
      expect((again.path, again.reused, again.delay.source), (t1.path, true, 'fallback'));
    });

    test('the delay in the key: none = the key 0.56.0 gave, each value its own track', () {
      final b = SpokenBuilder(provider: _Tone(), cache: SpokenCache(tmp.path));
      final none = b.trackPath('/f/F.mkv', script, voices(), 12);
      expect(b.trackPath('/f/F.mkv', script, voices(), 12, delayS: 0), none);
      final a = b.trackPath('/f/F.mkv', script, voices(), 12, delayS: 0.35), c = b.trackPath('/f/F.mkv', script, voices(), 12, delayS: 0.40);
      expect({none, a, c}.length, 3);
    });

    test('a negative delay: the first line from the film\'s start; the last cut at its end', () async {
      final b = SpokenBuilder(provider: _Tone(), cache: SpokenCache(tmp.path));
      final t = await b.build('/f/N.mkv', script, voices(), filmS: 12, delay: const ReadingDelay.fixed(-0.5));
      final w = readPcmWav(File(t.path).readAsBytesSync())!;
      expect(firstSound(w.samples, 0), closeTo(24000, 48));
      // a late delay and a short film: the last line's window ends at the film's end
      final late = await b.build('/f/N.mkv', script, voices(), filmS: 11.0, delay: const ReadingDelay.fixed(0.3));
      final wl = readPcmWav(File(late.path).readAsBytesSync())!;
      expect(wl.samples.length, 11 * 48000);
      expect(wl.samples.skip(11 * 48000 - 900).every((v) => v.abs() < 1e-3), isTrue);
    });
  });

  test("a reader file's cues measured on the record's clear-dialogue track, or Settings' value", () async {
    final film = '${tmp.path}${Platform.pathSeparator}Film_2026.master.mkv';
    File(film).writeAsStringSync('x');
    final cues = _cues(600, seed: 9);
    final srt = StringBuffer();
    String ts(double s) {
      final ms = (s * 1000).round();
      return '${(ms ~/ 3600000).toString().padLeft(2, '0')}:${(ms ~/ 60000 % 60).toString().padLeft(2, '0')}:'
          '${(ms ~/ 1000 % 60).toString().padLeft(2, '0')},${(ms % 1000).toString().padLeft(3, '0')}';
    }

    for (var i = 0; i < cues.length; i++) {
      srt.write('${i + 1}\n${ts(cues[i].startS)} --> ${ts(cues[i].endS)}\nΓραμμή $i.\n\n');
    }
    File('${tmp.path}${Platform.pathSeparator}Film_2026.ell.reader.srt').writeAsStringSync(srt.toString());
    final raw = {
      'confirmed': true,
      'broadcasts': [
        {'role': 'original', 'stream': 0},
        {'role': 'hoh', 'stream': 2},
      ],
    };
    final asked = <int>[];
    final finder = ReadingDelayFinder(cache: SpokenCache(tmp.path), decode: (_, aid) async {
      asked.add(aid);
      return (levels: _dialogue(cues, 600, 0.31), stopped: false);
    });
    final script = SpokenScript.find(film, 'ell')!;
    expect(script.lines.length, cues.length);
    final d = await finder.find(film: film, aid: dialogueAidOf(raw), lines: script.lines);
    expect(asked, [3]);
    expect(d.source, 'auto');
    expect(d.delayS, closeTo(0.31, 0.021));
    final f = await finder.find(film: film, aid: dialogueAidOf(raw), lines: script.lines, fixedS: 0.5);
    expect((f.source, f.delayS), ('fixed', 0.5));
    expect(asked, [3]);
  });

  test('the pre-show row says when the voice reads', () async {
    final show = ShowFile.parse(jsonEncode({
      'format': 'ecoframes-show',
      'version': 1,
      'title': 'Day 1',
      'items': [
        {'id': 'f1', 'film': 'Film_2026.master.mkv'},
      ],
    }));
    const place = SpokenPlace(index: 5, slot: 'V6', usb: 7, aid: 6);
    SpokenTrack track(ReadingDelay d) => SpokenTrack(path: 'x.wav', lang: 'ell', provider: 'google', lines: 360, characters: 9586, voices: const ['el-GR-Chirp3-HD-Kore'], delay: d);
    Future<String> row(ReadingDelay d) async {
      SpokenVersions.instance.set('f1', SpokenStatus.ready(SpokenVersion(film: 'Film_2026.master.mkv', track: track(d), place: place, name: 'EL - SUB', programInfo: 'x')));
      final r = await PreShowChecks(system: OtherSystemProbe('linux'), mpvVersion: (_) async => null).run(PreShowInput(show: show, now: DateTime.utc(2026, 11, 17, 12)));
      final s = r.where((x) => x.id == 'spoken:f1').single;
      expect(s.detailMsg.args['delay_source'], d.source);
      return s.detailMsg.en;
    }

    expect(await row(const ReadingDelay(delayS: 0.35, source: 'auto', score: 0.38)),
        'ready: EL - SUB on USB 7 (phones only), 360 lines, 9586 characters, voices Kore; reads 0.35 s after the subtitles (measured on the film)');
    expect(await row(const ReadingDelay.fixed(0.5)), endsWith('; reads 0.50 s after the subtitles (Settings)'));
    expect(await row(ReadingDelay.none), endsWith('voices Kore'), reason: 'a track made before 0.56.1');
  });
}

/// A voice that answers with a 220 Hz tone as long as the text at 14 characters a second (faster with the rate).
class _Tone extends TtsProvider {
  final asked = <TtsAsk>[];

  @override
  String get id => 'supertonic';
  @override
  bool get offline => true;
  @override
  String get cacheTag => 'tone-1';

  @override
  Future<PcmClip> speak(TtsAsk a) async {
    asked.add(a);
    const rate = 48000;
    final n = (a.text.length / 14 / a.rate * rate).round();
    final x = Float64List(n);
    for (var i = 0; i < n; i++) {
      x[i] = 0.3 * math.sin(2 * math.pi * 220 * i / rate);
    }
    return PcmClip(x, rate: rate, bits: 16, channels: 1);
  }
}
