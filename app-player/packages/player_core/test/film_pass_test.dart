// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// P12e (0.38.0): Check film faster. One ffmpeg read gives every text subtitle track and the bytes of the streams
// the container does not say (a Matroska file ffmpeg wrote has no statistics tags); the read is kept on disk and
// the next one recognises the film from it without ffprobe or ffmpeg; a Cancel stops a read; the text subtitle
// streams (not pictures); the slow drive's rule. With ffmpeg and ffprobe (C:\Program Files\ffmpeg or the PATH).
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

final _rules = TrackRules.load('test/fixtures/tracks/rules.json');

void main() {
  final ffmpeg = findFfmpegTool('ffmpeg'), ffprobe = findFfmpegTool('ffprobe');
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('film_pass_test'));
  tearDown(() => dir.deleteSync(recursive: true));
  String at(String n) => '${dir.path}${Platform.pathSeparator}$n';

  Future<String> film() async {
    File(at('a.srt')).writeAsStringSync('1\n00:00:00,500 --> 00:00:01,500\nHello there\n\n2\n00:00:02,000 --> 00:00:02,800\nGood night\n');
    File(at('b.srt')).writeAsStringSync('1\n00:00:00,500 --> 00:00:01,500\nΓεια σας\n\n2\n00:00:02,000 --> 00:00:02,800\nΚαληνύχτα\n');
    final r = await Process.run(ffmpeg!, [
      '-v', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc=size=64x36:rate=25:duration=3', '-f', 'lavfi', '-i', 'sine=duration=3', //
      '-i', at('a.srt'), '-i', at('b.srt'), '-map', '0', '-map', '1', '-map', '2', '-map', '3', '-c:v', 'mpeg4', '-c:a', 'aac', '-c:s', 'srt',
      '-metadata:s:a:0', 'language=eng', '-metadata:s:s:0', 'language=eng', '-metadata:s:s:1', 'language=ell', at('film.mkv'),
    ]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    return at('film.mkv');
  }

  test('one read: both subtitle tracks and every size; kept; the next read from the cache alone', () async {
    final f = await film();
    final cache = FilmReadCache(at('reads'));
    final reader = FilmTrackReader(rules: _rules, ffprobe: ffprobe, ffmpeg: ffmpeg);
    final seen = <double>[];
    final r1 = await reader.readFast(f, cache: cache, progress: seen.add, sidecars: false);
    expect(r1.fromCache, isFalse);
    expect([for (final s in r1.res.subtitles) s.language], ['eng', 'ell']);
    expect(r1.read!.texts.keys, [0, 1]);
    expect(r1.read!.texts[1], contains('Καληνύχτα'));
    final sizes = r1.read!.sizes!;
    expect(sizes.streams.every((x) => x.bytes != null), isTrue, reason: 'ffmpeg counted what the file does not say');
    expect(sizes.streams.where((x) => x.how == 'packets'), isNotEmpty);
    expect(fileSizesOf(r1.res), isNotNull, reason: 'the report has the sizes');
    expect(seen, isNotEmpty);
    // again: no ffprobe, no ffmpeg needed
    final offline = FilmTrackReader(rules: _rules);
    final r2 = await offline.readFast(f, cache: cache, sidecars: false);
    expect(r2.fromCache, isTrue);
    expect(r2.res.toJson()['subtitles'], r1.res.toJson()['subtitles']);
    // the film changed: read again
    File(f).writeAsBytesSync([...File(f).readAsBytesSync(), 0], flush: true);
    expect(cache.load(f, size: File(f).lengthSync(), modified: File(f).lastModifiedSync()), isNull);
  }, skip: ffmpeg == null || ffprobe == null ? 'no ffmpeg' : false, timeout: const Timeout(Duration(minutes: 2)));

  test('0.56.4 (F24): cacheOnly (the film on the projector): from the cache, else not at all (no ffprobe, no read pass)', () async {
    // never read: refused before any tool runs (a reader whose ffprobe would fail to start)
    File(at('never.mkv')).writeAsBytesSync(List.filled(64, 1));
    final broken = FilmTrackReader(rules: _rules, ffprobe: at('no-such-ffprobe.exe'), ffmpeg: at('no-such-ffmpeg.exe'));
    await expectLater(broken.readFast(at('never.mkv'), cache: FilmReadCache(at('reads')), sidecars: false, cacheOnly: true),
        throwsA(isA<FilmReadException>().having((e) => e.message, 'message', 'not_while_playing')));
    if (ffmpeg == null || ffprobe == null) return;
    // read once (between films): the next cacheOnly read is the cache's, with the same tracks
    final f = await film();
    final cache = FilmReadCache(at('reads'));
    final r1 = await FilmTrackReader(rules: _rules, ffprobe: ffprobe, ffmpeg: ffmpeg).readFast(f, cache: cache, sidecars: false);
    final r2 = await broken.readFast(f, cache: cache, sidecars: false, cacheOnly: true);
    expect(r2.fromCache, isTrue);
    expect(r2.res.toJson()['audio'], r1.res.toJson()['audio']);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('a Cancel stops the read', () async {
    final f = await film();
    final cancel = FilmPassCancel();
    await expectLater(
        FilmPass.run(ffmpeg!, f, subs: const [0, 1], durationS: 3, cancel: cancel, progress: (_) => cancel.cancel()),
        throwsA(isA<FilmReadException>().having((e) => e.message, 'message', 'cancelled')));
  }, skip: ffmpeg == null ? 'no ffmpeg' : false, timeout: const Timeout(Duration(minutes: 2)));

  test('the text subtitle streams (not pictures, not closed captions); the slow drive', () {
    final info = ProbeInfo.fromFfprobe({
      'format': {'format_name': 'matroska,webm', 'duration': '60'},
      'streams': [
        {'index': 0, 'codec_type': 'video', 'codec_name': 'h264'},
        {'index': 1, 'codec_type': 'subtitle', 'codec_name': 'subrip'},
        {'index': 2, 'codec_type': 'subtitle', 'codec_name': 'hdmv_pgs_subtitle'},
        {'index': 3, 'codec_type': 'subtitle', 'codec_name': 'ass'},
        {'index': 4, 'codec_type': 'subtitle', 'codec_name': 'eia_608'},
      ],
    });
    expect(textSubtitlePositions(info), [0, 2]);
    CachedFilmRead c({double? mb, bool removable = false}) => CachedFilmRead(size: 1, modifiedMs: 1, ffprobe: const {}, mbPerS: mb, removable: removable);
    expect([c().slowDrive, c(mb: 30).slowDrive, c(mb: 200).slowDrive, c(removable: true).slowDrive], [false, true, false, true]);
    final j = CachedFilmRead.fromJson(c(mb: 30).toJson())!;
    expect(j.mbPerS, 30);
  });
}
