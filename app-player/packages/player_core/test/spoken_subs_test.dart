// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// P12c (0.36.0, ADR-0026 point 3): the player's side of media's spoken_subs.py: the voices listed (the
// language's own first, cloud voices only with a key), the 60 s samples and the render through a stand-in of
// the script (test/fixtures/captions/fake_spoken_subs.py), a failed run, and the spoken track added to a copy
// of a film by ffmpeg (stream copy, every track kept). With AURACAST_MEDIA_TOOLS set to media's tools/media
// (media/spoken-subs), the real script renders a short film with its test tone.
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/api_sim_process.dart' show apiSimPython;

const _fake = 'test/fixtures/captions/fake_spoken_subs.py';

void main() {
  final py = apiSimPython();
  final ffmpeg = findFfmpegTool('ffmpeg');
  final ffprobe = findFfmpegTool('ffprobe');
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('spoken_subs_test'));
  tearDown(() => dir.deleteSync(recursive: true));
  String at(String n) => '${dir.path}${Platform.pathSeparator}$n';

  test('the voices: the language\'s own first; cloud voices with a key; the test tone', () {
    const text = 'tone        a test voice (always there)\n'
        'onecore     Microsoft David (en-US); Microsoft Stefanos (el-GR)\n'
        'chatterbox  not installed (tools/media/tts_chatterbox.py)\n'
        'azure       a key is set\n'
        'google      no key\n';
    final v = parseVoices(text, lang: 'ell');
    expect(v.map((x) => x.spec), ['tone', 'onecore/Microsoft Stefanos', 'onecore/Microsoft David', 'azure/el-GR-NestorasNeural', 'azure/el-GR-AthinaNeural']);
    expect(v.where((x) => !x.offline).length, 2);
    expect(parseVoices(text, lang: 'eng').map((x) => x.spec).skip(1).first, 'onecore/Microsoft David');
    expect(spokenNames(r'D:\films\Salt.mkv', 'ell'), (mka: r'D:\films\Salt.spoken.ell.mka', mkv: r'D:\films\Salt.spoken.mkv'));
  });

  test('samples and the render through the script; a failed run', () async {
    final lines = <String>[];
    final s = SpokenSubs(MediaTools(python: py!, script: _fake), onLine: lines.add);
    expect((await s.voices(lang: 'ell')).map((v) => v.spec), contains('onecore/Microsoft Stefanos'));
    final samples = await s.sample('film.mkv', const SpokenSource.film(1), ['onecore/Microsoft Stefanos', 'tone'], outDir: dir.path);
    expect(samples.length, 2);
    expect(File(samples.first.out).existsSync(), isTrue);
    final out = at('film.spoken.ell.mka');
    final r = await s.render('film.mkv', const SpokenSource.file('film.ell.srt'), 'onecore/Microsoft Stefanos', out: out, lang: 'ell');
    expect([r.out, r.cues, r.read, r.spedUp, r.didNotFit, r.offline], [out, 12, 10, 3, 1, true]);
    expect(lines, contains('spoken: 10 of 12 lines'));
    final bad = SpokenSubs(MediaTools(python: py, script: at('missing.py')));
    await expectLater(bad.render('f', const SpokenSource.film(0), 'tone', out: at('x.mka')), throwsA(isA<SpokenSubsException>()));
  }, skip: py == null ? 'no Python' : false);

  test('the spoken track added to a copy of the film: every track kept, its language and title', () async {
    final film = at('film.mkv'), spoken = at('film.spoken.ell.mka'), out = at('film.spoken.mkv');
    Future<void> run(List<String> a) async {
      final r = await Process.run(ffmpeg!, ['-v', 'error', '-nostdin', '-y', ...a]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
    }

    await run(['-f', 'lavfi', '-i', 'testsrc=size=64x36:rate=25:duration=2', '-f', 'lavfi', '-i', 'sine=frequency=440:duration=2', '-c:v', 'mpeg4', '-c:a', 'flac', '-metadata:s:a:0', 'language=eng', film]);
    await run(['-f', 'lavfi', '-i', 'sine=frequency=880:duration=2', '-c:a', 'flac', '-metadata:s:a:0', 'language=ell', '-metadata:s:a:0', 'title=Εκφωνημένοι υπότιτλοι', spoken]);
    expect(await addSpokenTrack(ffmpeg!, film, spoken, out), isNull);
    final p = await Process.run(ffprobe!, ['-v', 'error', '-show_entries', 'stream=codec_type:stream_tags=language,title', '-of', 'csv=p=0', out], stdoutEncoding: systemEncoding);
    final rows = '${p.stdout}'.trim().split(RegExp(r'\r?\n'));
    expect(rows.length, 3);
    expect(rows.last, contains('ell'));
    expect(await addSpokenTrack(ffmpeg, at('none.mkv'), spoken, at('y.mkv')), isNotNull);
  }, skip: ffmpeg == null || ffprobe == null ? 'no ffmpeg' : false);

  test('media\'s spoken_subs.py itself (AURACAST_MEDIA_TOOLS): a short film read with the test tone', () async {
    final tools = (await MediaTools.find())!;
    final film = at('Short.mkv'), subs = at('Short.ell.srt');
    final r = await Process.run(ffmpeg!, ['-v', 'error', '-nostdin', '-y', '-f', 'lavfi', '-i', 'sine=frequency=300:duration=8', '-c:a', 'flac', '-metadata:s:a:0', 'language=ell', film]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    File(subs).writeAsStringSync('1\n00:00:01,000 --> 00:00:03,000\nΚαλησπέρα σας.\n\n2\n00:00:04,000 --> 00:00:06,000\n[μουσική]\n\n');
    final s = SpokenSubs(tools);
    final v = await s.render(film, SpokenSource.file(subs), 'tone', out: spokenNames(film, 'ell').mka, lang: 'ell');
    expect([v.cues, v.read], [2, 1], reason: 'the sound description is not read');
    expect(File(v.out).existsSync(), isTrue);
  },
      skip: Platform.environment['AURACAST_MEDIA_TOOLS'] == null || findSpokenSubs() == null || ffmpeg == null
          ? 'set AURACAST_MEDIA_TOOLS to media\'s tools/media with spoken_subs.py (media/spoken-subs)'
          : false,
      timeout: const Timeout(Duration(minutes: 3)));
}
