// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// P12f (0.39.0): film metadata from files made here with ffmpeg (never a commercial film): the tags in their cases
// and languages (TITLE, TITLE-gre, DATE_RELEASED, DIRECTOR, SYNOPSIS), the chapters, an attached cover, HDR10 (the
// stream's flags and the first frame's mastering display and light level), interlacing, an AC-3 track's dialnorm;
// a Kodi NFO and a poster beside the film; which source wins (operator > programme > NFO / DCP > tags > file name);
// the credits from a chapter's title; intermission places at 40-60 %. The read is the Check film one (cached).
import 'dart:io';
import 'dart:typed_data';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

final _rules = TrackRules.load('test/fixtures/film_meta/rules_1_7.json');
final _mpv = [r'C:\tools\mpv-0.40.0\mpv.exe', r'C:\tools\mpv\mpv.exe'].where((p) => File(p).existsSync()).firstOrNull;

void main() {
  final ffmpeg = findFfmpegTool('ffmpeg'), ffprobe = findFfmpegTool('ffprobe');
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('film_meta_test'));
  tearDown(() => dir.deleteSync(recursive: true));
  String at(String n) => '${dir.path}${Platform.pathSeparator}$n';
  Future<void> run(List<String> a) async {
    final r = await Process.run(ffmpeg!, ['-v', 'error', '-nostdin', '-y', ...a]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
  }

  test('tags, chapters, a cover, an AC-3 dialnorm; the record and its winners', () async {
    File(at('meta.txt')).writeAsStringSync(';FFMETADATA1\n'
        '[CHAPTER]\nTIMEBASE=1/1000\nSTART=0\nEND=4000\ntitle=Opening\n'
        '[CHAPTER]\nTIMEBASE=1/1000\nSTART=4000\nEND=8000\ntitle=The river\n'
        '[CHAPTER]\nTIMEBASE=1/1000\nSTART=8000\nEND=10000\ntitle=End Credits\n');
    await run(['-f', 'lavfi', '-i', 'color=c=blue:s=160x90:r=25:d=10', '-f', 'lavfi', '-i', 'color=c=red:s=64x64:d=1', '-frames:v:1', '1', //
        '-f', 'image2', '-update', '1', at('cover.png')]);
    await run([
      '-f', 'lavfi', '-i', 'color=c=blue:s=160x90:r=25:d=10', '-f', 'lavfi', '-i', 'sine=d=10', '-i', at('meta.txt'), //
      '-map', '0', '-map', '1', '-map_metadata', '2', '-map_chapters', '2', '-c:v', 'mpeg4', '-c:a', 'ac3', '-dialnorm', '-27',
      '-metadata', 'title=The River', '-metadata', 'title-gre=Το Ποτάμι', '-metadata', 'DATE_RELEASED=2025-05-01',
      '-metadata', 'DIRECTOR=Μαρία Π.', '-metadata', 'SYNOPSIS=A river.', '-metadata', 'COUNTRY=GR',
      '-attach', at('cover.png'), '-metadata:s:t', 'mimetype=image/png', at('The.River.2024.1080p.mkv'),
    ]);
    final film = at('The.River.2024.1080p.mkv');
    final r = await FilmTrackReader(rules: _rules, ffprobe: ffprobe, ffmpeg: ffmpeg).readFast(film, cache: FilmReadCache(at('reads')), sidecars: false);
    final tags = r.read!.tags;
    expect([tags.title, tags.titles['gre'], tags.year, tags.director, tags.synopsis, tags.country], ['The River', 'Το Ποτάμι', 2025, 'Μαρία Π.', 'A river.', 'GR']);
    expect([for (final c in tags.chapters) c.title], ['Opening', 'The river', 'End Credits']);
    expect(creditsFromChapters(tags.chapters, duration: 10), 8.0);
    expect(tags.hdr.kind, HdrKind.sdr);
    expect(tags.interlaced, isFalse);
    expect(await readDialnorm(ffmpeg!, film, 0, 'ac3'), -27);
    // the record: the Greek title for a Greek hall, the file name's year under the tags' own
    final rec = FilmMetaRecord.build(film: film, tags: tags, name: filmNameOf(film, _rules), dialnorm: {0: -27}, size: 1);
    expect([rec.info.title!.value, rec.info.title!.source, rec.info.year!.value, rec.info.year!.source], ['Το Ποτάμι', 'tags', 2025, 'tags']);
    final back = FilmMetaRecord.fromJson(rec.toJson())!;
    expect([back.info.title!.value, back.tags.chapters.length, back.dialnorm[0]], ['Το Ποτάμι', 3, -27]);
    // an item that kept the player's own title shows it; one the operator named keeps its own
    final auto = ShowItem(id: 'a', film: film, title: 'The.River.2024.1080p', extra: {filmMetaKey: rec.toJson()});
    expect(auto.displayTitle, 'Το Ποτάμι');
    final named = ShowItem(id: 'b', film: film, title: 'Ο ποταμός (premiere)', extra: {filmMetaKey: rec.toJson()});
    expect(named.displayTitle, 'Ο ποταμός (premiere)');
  }, skip: ffmpeg == null || ffprobe == null ? 'no ffmpeg' : false, timeout: const Timeout(Duration(minutes: 2)));

  test('no ffprobe: the pinned mpv\'s metadata, chapter-list and track-list in ffprobe\'s shape', () async {
    File(at('meta.txt')).writeAsStringSync(';FFMETADATA1\n'
        '[CHAPTER]\nTIMEBASE=1/1000\nSTART=0\nEND=2000\ntitle=Opening\n'
        '[CHAPTER]\nTIMEBASE=1/1000\nSTART=2000\nEND=4000\ntitle=Titoli di coda\n');
    await run([
      '-f', 'lavfi', '-i', 'color=c=blue:s=160x90:r=25:d=4', '-f', 'lavfi', '-i', 'sine=d=4', '-i', at('meta.txt'), //
      '-map', '0', '-map', '1', '-map_metadata', '2', '-map_chapters', '2', '-c:v', 'mpeg4', '-c:a', 'ac3',
      '-metadata', 'title=The River', '-metadata', 'title-gre=Το Ποτάμι', '-metadata', 'DIRECTOR=Μαρία Π.', at('m.mkv'),
    ]);
    final t = await mpvFilmTags(_mpv!, at('m.mkv'));
    expect([t.title, t.titles['gre'], t.director], ['The River', 'Το Ποτάμι', 'Μαρία Π.']);
    expect([for (final c in t.chapters) c.title], ['Opening', 'Titoli di coda']);
    expect(t.chapters.last.end, closeTo(4, 0.1));
    expect(creditsFromChapters(t.chapters, duration: 4), closeTo(2, 0.01));
    expect(t.hdr.kind, HdrKind.sdr);
  }, skip: ffmpeg == null || _mpv == null ? 'no ffmpeg or no pinned mpv' : false, timeout: const Timeout(Duration(minutes: 2)));

  test('mpv\'s shape: PQ video-params and their light levels; album art as the cover; profiles', () {
    final raw = ffprobeShapeFromMpv(
      metadata: {'TITLE': 'X'},
      chapterList: [
        {'title': 'a', 'time': 0},
        {'title': 'b', 'time': 10},
      ],
      trackList: [
        {'type': 'video', 'id': 1, 'ff-index': 0, 'codec': 'hevc'},
        {'type': 'audio', 'id': 1, 'ff-index': 1, 'codec': 'eac3', 'codec-profile': 'Dolby Digital Plus + Dolby Atmos'},
        {'type': 'video', 'id': 2, 'ff-index': 2, 'codec': 'mjpeg', 'albumart': true},
      ],
      videoParams: {'gamma': 'pq', 'primaries': 'bt.2020', 'max-cll': 1000, 'max-fall': 400},
      duration: 20,
    );
    final t = FilmTags.fromFfprobe(raw);
    expect([t.title, t.coverStream, t.hdr.kind, t.hdr.maxCll, t.hdr.maxFall], ['X', 2, HdrKind.hdr10, 1000, 400]);
    expect([t.chapters.first.end, t.chapters.last.end], [10, 20]);
    expect([for (final n in t.audioNotes) n.kind], ['atmos']);
  });

  test('the cover stream and the attached picture; interlaced MPEG-2', () async {
    await run(['-f', 'lavfi', '-i', 'color=c=red:s=64x64:d=1', '-frames:v', '1', at('c.jpg')]);
    await run([
      '-f', 'lavfi', '-i', 'color=c=blue:s=160x90:r=25:d=2', '-c:v', 'mpeg2video', '-flags', '+ildct+ilme', '-top', '1', //
      '-attach', at('c.jpg'), '-metadata:s:t', 'mimetype=image/jpeg', '-metadata:s:t', 'filename=cover.jpg', at('i.mkv'),
    ]);
    final raw = await ffprobeJson(ffprobe!, at('i.mkv'));
    final t = FilmTags.fromFfprobe(raw);
    expect(t.coverStream, 1);
    expect(t.interlaced, isTrue);
    expect(t.fieldOrder, isIn(['tt', 'tb']));
  }, skip: ffmpeg == null || ffprobe == null ? 'no ffmpeg' : false);

  test('the cover as the thumbnail: an attached JPEG in an MKV, a cover in an MP4, a poster beside the film', () async {
    await run(['-f', 'lavfi', '-i', 'color=c=red:s=300x450:d=1', '-frames:v', '1', at('c.jpg')]);
    await run(['-f', 'lavfi', '-i', 'color=c=blue:s=160x90:r=25:d=1', '-attach', at('c.jpg'), '-metadata:s:t', 'mimetype=image/jpeg', at('a.mkv')]);
    await run(['-f', 'lavfi', '-i', 'color=c=blue:s=160x90:r=25:d=1', '-i', at('c.jpg'), '-map', '0', '-map', '1', '-c:v:0', 'mpeg4', '-c:v:1', 'mjpeg',
        '-disposition:v:1', 'attached_pic', at('b.mp4')]);
    final maker = ThumbnailMaker(mpvPath: 'no-mpv', dir: at('thumbs'), width: 64);
    for (final f in ['a.mkv', 'b.mp4']) {
      final t = FilmTags.fromFfprobe(await ffprobeJson(ffprobe!, at(f)));
      expect(t.coverStream, isNotNull, reason: f);
      final out = await maker.cover(at(f), stream: t.coverStream, ffmpeg: ffmpeg);
      expect(out, isNotNull, reason: '$f ${maker.failed}');
      final probe = await ffprobeJson(ffprobe, out!);
      expect((probe['streams'] as List).first['width'], 64, reason: f);
      expect(await maker.cover(at(f), stream: t.coverStream, ffmpeg: ffmpeg), out, reason: 'kept');
    }
    final poster = await maker.cover(at('a.mkv'), poster: at('c.jpg'), ffmpeg: ffmpeg);
    expect(poster, isNot(await maker.cover(at('a.mkv'), stream: 1, ffmpeg: ffmpeg)));
    expect(await maker.cover(at('a.mkv'), ffmpeg: ffmpeg), isNull);
  }, skip: ffmpeg == null || ffprobe == null ? 'no ffmpeg' : false, timeout: const Timeout(Duration(minutes: 2)));

  test('the cover for the holding slide: 300 x 450 RGBA, a wide picture centred on a transparent box', () async {
    await run(['-f', 'lavfi', '-i', 'color=c=red:s=600x300:d=1', '-frames:v', '1', at('wide.jpg')]);
    await run(['-f', 'lavfi', '-i', 'color=c=blue:s=160x90:r=25:d=1', at('f.mkv')]);
    final maker = ThumbnailMaker(mpvPath: 'no-mpv', dir: at('thumbs'));
    final f = (await maker.coverRgba(at('f.mkv'), poster: at('wide.jpg'), ffmpeg: ffmpeg))!;
    final b = File(f.path).readAsBytesSync();
    expect([f.width, f.height, b.length], [300, 450, 300 * 450 * 4]);
    int alpha(int x, int y) => b[(y * 300 + x) * 4 + 3];
    expect(alpha(150, 10), 0, reason: 'above the picture: transparent');
    expect(alpha(150, 225), 255);
    expect(b[(225 * 300 + 150) * 4], greaterThan(200), reason: 'red');
    expect(await maker.coverRgba(at('f.mkv'), ffmpeg: ffmpeg), isNull, reason: 'no cover');
  }, skip: ffmpeg == null ? 'no ffmpeg' : false, timeout: const Timeout(Duration(minutes: 2)));

  test('HDR10: the stream\'s flags; the first frame\'s mastering display and light level', () async {
    final f = at('hdr.mkv');
    final r = await Process.run(ffmpeg!, [
      '-v', 'error', '-nostdin', '-y', '-f', 'lavfi', '-i', 'testsrc=s=128x72:r=24:d=1', '-pix_fmt', 'yuv420p10le', '-c:v', 'libx265', //
      '-x265-params', 'log-level=error:hdr10=1:repeat-headers=1:colorprim=bt2020:transfer=smpte2084:colormatrix=bt2020nc:'
          'master-display=G(13250,34500)B(7500,3000)R(34000,16000)WP(15635,16450)L(10000000,1):max-cll=1000,400', f,
    ]);
    if (r.exitCode != 0) return markTestSkipped('no libx265 here: ${r.stderr}');
    final raw = await ffprobeJson(ffprobe!, f);
    expect(FilmTags.hdrCandidate(raw), isTrue);
    final t = FilmTags.fromFfprobe(raw, frameSideData: await firstFrameSideData(ffprobe, f));
    expect([t.hdr.kind, t.hdr.transfer, t.hdr.maxCll, t.hdr.maxFall], [HdrKind.hdr10, 'smpte2084', 1000, 400]);
    expect(t.hdr.masteringPeak, 1000);
    expect(t.hdr.dvWithoutBase, isFalse);
    const dv5 = FilmHdr(kind: HdrKind.dolbyVision, dvProfile: 5, dvCompatibility: 0);
    expect(dv5.dvWithoutBase, isTrue);
  }, skip: ffmpeg == null || ffprobe == null ? 'no ffmpeg' : false, timeout: const Timeout(Duration(minutes: 2)));

  test('a Kodi NFO and a poster beside the film; which source wins', () {
    final film = at('Forest_2019.mkv');
    File(film).writeAsStringSync('x');
    File(at('Forest_2019.nfo')).writeAsStringSync('<?xml version="1.0"?><movie><title>Το Δάσος</title><originaltitle>The Forest</originaltitle>'
        '<year>2019</year><plot><![CDATA[Ένα δάσος & ένα ποτάμι.]]></plot><director>Ν. Ν.</director><genre>Documentary</genre></movie>');
    File(at('poster.jpg')).writeAsBytesSync([0xFF, 0xD8]);
    final nfo = readNfoBeside(film)!;
    expect([nfo.title, nfo.originalTitle, nfo.year, nfo.plot, nfo.director, nfo.genre], ['Το Δάσος', 'The Forest', 2019, 'Ένα δάσος & ένα ποτάμι.', 'Ν. Ν.', 'Documentary']);
    expect(posterBeside(film), at('poster.jpg'));
    const tags = FilmTags(title: 'The Forest (tags)', director: 'Tag Director', year: 2018);
    var i = resolveFilmInfo(nfo: nfo, tags: tags, name: 'Forest', nameYear: 2019);
    expect([i.title!.source, i.year!.source, i.director!.value], ['nfo', 'nfo', 'Ν. Ν.']);
    i = resolveFilmInfo(operatorTitle: 'Typed', nfo: nfo, programme: {'director': 'Programme Director', 'original_title': 'P'}, tags: tags, name: 'Forest');
    expect([i.title!.value, i.title!.source, i.director!.source, i.originalTitle!.value], ['Typed', 'operator', 'programme', 'P']);
    i = resolveFilmInfo(dcpTitle: 'The Forest', tags: const FilmTags(), name: 'TheForest');
    expect(i.title!.source, 'dcp');
    i = resolveFilmInfo(name: 'Forest', nameYear: 2019);
    expect([i.title!.source, i.year!.value], ['file name', 2019]);
  });

  test('credits words in many languages, after half the film; intermission places at 40-60 %', () {
    List<FilmChapter> ch(List<(double, String)> xs) => [for (final (s, t) in xs) FilmChapter(s, s + 60, t)];
    expect(creditsFromChapters(ch([(100, 'Credits'), (5000, 'Τίτλοι τέλους')]), duration: 5600), 5000, reason: 'not at the start');
    for (final w in ['Générique de fin', 'Abspann', 'Créditos', 'Titoli di coda', 'END CREDITS']) {
      expect(creditsFromChapters(ch([(5000, w)]), duration: 5600), 5000, reason: w);
    }
    expect(creditsFromChapters(ch([(5000, 'Epilogue')]), duration: 5600), isNull);
    expect(intermissionCandidates(ch([(1000, 'a'), (2400, 'b'), (2900, 'c'), (4000, 'd')]), 6000, reels: [3100]), [2900, 3100, 2400]);
  });

  test('an item\'s credits point (marked by hand first, else a chapter) and its intermission places (chapters, DCP reels)', () {
    const tags = FilmTags(duration: 6000, chapters: [
      FilmChapter(0, 2900, 'Opening'),
      FilmChapter(2900, 5000, 'Part Two'),
      FilmChapter(5000, 6000, 'End Credits'),
    ]);
    final rec = FilmMetaRecord.build(film: 'f.mkv', tags: tags, name: const FilmName(title: 'f', how: 'plain'));
    var it = ShowItem(id: 'a', film: 'f.mkv', extra: {filmMetaKey: rec.toJson()});
    var c = creditsOf(it)!;
    expect([c.at, c.source, c.chapter], [5000, 'chapter', 'End Credits']);
    it = ShowItem(id: 'a', film: 'f.mkv', extra: {filmMetaKey: rec.toJson(), creditsKey: 5100.5});
    c = creditsOf(it)!;
    expect([c.at, c.source], [5100.5, 'operator']);
    expect(creditsOf(const ShowItem(id: 'b', film: 'g.mkv')), isNull);
    final places = intermissionPlacesOf(it);
    expect([for (final p in places) (p.at, p.kind, p.label)], [(2900, 'chapter', 'Part Two')]);
    final dcp = DcpRecord(folder: 'D', fps: 24, seconds: 100, reels: 3, reelFrames: const [1000, 1200, 200]);
    final d = ShowItem(id: 'd', film: 'd.mkv', extra: {dcpKey: dcp.toJson()});
    expect([for (final p in intermissionPlacesOf(d)) (p.at, p.kind, p.label)], [(1000 / 24, 'reel', '2')]);
  });

  test('a Dolby frame\'s dialnorm: AC-3 and E-AC-3 (made by ffmpeg)', () async {
    for (final (codec, dn) in [('ac3', -24), ('eac3', -20)]) {
      final r = await Process.run(ffmpeg!, ['-v', 'error', '-nostdin', '-f', 'lavfi', '-i', 'sine=d=1', '-c:a', codec, '-dialnorm', '$dn', '-f', codec, 'pipe:1'], stdoutEncoding: null);
      expect(r.exitCode, 0, reason: '${r.stderr}');
      expect(dolbyDialnorm(Uint8List.fromList(r.stdout as List<int>)), dn, reason: codec);
    }
    expect(dolbyDialnorm(Uint8List.fromList([1, 2, 3])), isNull);
  }, skip: ffmpeg == null ? 'no ffmpeg' : false);
}
