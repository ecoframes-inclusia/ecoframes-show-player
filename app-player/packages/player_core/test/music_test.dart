// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// P11h (0.19.0): the RADIO / MUSIC panel's core. The music list file (the shipped list, the licence
/// required, every rule), the genre filter and the search, the local playlists (folders, M3U), the
/// tracks' order and a dropped stream's recovery (quietly again, the fallback, silence), the fade
/// steps and the rules (never over a film), the stream test against a local HTTP stream this test
/// serves (no internet), the hall's music in the engine on the fake mpv, and the laptop player.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_mpv.dart';

final _sep = Platform.pathSeparator;

const _shipped = '../../assets/music/music-list.json';

String _entryJson({
  String id = 'a',
  String name = 'A',
  Object genre = 'jazz',
  String kind = 'folder',
  String? path = 'jazz',
  String? url,
  String? licence = 'CC BY 4.0',
  Map<String, Object?> extra = const {},
}) =>
    jsonEncode({
      'id': id,
      'name': name,
      'genre': genre,
      'kind': kind,
      'path': ?path,
      'url': ?url,
      'licence': ?licence,
      ...extra,
    });

MusicList _list(List<String> entries, {Object version = 1}) => MusicList.parse('{"version": $version, "entries": [${entries.join(',')}]}');

void main() {
  group('the music list file', () {
    test('the shipped list: valid, six local entries, no stream (none qualified), each with its licence, link, date and credit', () {
      final l = MusicList.parse(File(_shipped).readAsStringSync());
      expect(l.problems, isEmpty, reason: '${l.problems}');
      expect(l.entries, hasLength(6));
      expect(l.entries.where((e) => e.kind == MusicKind.stream), isEmpty, reason: 'no free stream allows public performance (docs)');
      expect(l.note, contains('No free internet radio stream'));
      for (final e in l.entries) {
        expect(e.licence, contains('CC BY 4.0'), reason: e.id);
        expect(e.licenceUrl, 'https://creativecommons.org/licenses/by/4.0/', reason: e.id);
        expect(e.sourceUrl, startsWith('https://'), reason: e.id);
        expect(e.checked, '2026-10-04', reason: e.id);
        expect(e.credit, isNotEmpty, reason: '${e.id}: CC BY asks for credit');
        expect(e.note, isNotEmpty, reason: e.id);
        expect(e.genres.every(MusicGenres.known.contains), isTrue, reason: e.id);
      }
      expect(l.genres, [MusicGenres.ambient, MusicGenres.classical, MusicGenres.piano, MusicGenres.jazz, MusicGenres.world, MusicGenres.electronicCalm]);
    });

    test('written and read again: the same entries', () {
      final l = MusicList.parse(File(_shipped).readAsStringSync());
      final again = MusicList.parse(l.encode());
      expect(again.problems, isEmpty);
      expect(again.entries.map((e) => e.toJson()), l.entries.map((e) => e.toJson()));
      expect(again.note, l.note);
    });

    test('every entry must have a licence: one without is left out with the reason', () {
      final l = _list([_entryJson(id: 'ok'), _entryJson(id: 'nolicence', licence: null), _entryJson(id: 'blank', licence: '  ')]);
      expect(l.entries.map((e) => e.id), ['ok']);
      expect(l.problems.where((p) => p.error).map((p) => p.msg.code), ['music.entry_licence', 'music.entry_licence']);
      expect(l.problems.first.msg.en, contains('may be played to an audience'));
      expect(l.problems.first.index, 1);
      expect(l.problems.first.id, 'nolicence');
      expect(l.hasErrors, isTrue);
      // "license" (US spelling) counts.
      expect(MusicList.parse('{"version":1,"entries":[${_entryJson(licence: null, extra: {'license': 'CC0'})}]}').entries.single.licence, 'CC0');
    });

    test('the other rules: id, duplicate, name, genre, kind, url, path, m3u, links, date', () {
      final l = _list([
        _entryJson(id: 'Bad Id'),
        _entryJson(id: 'dup'),
        _entryJson(id: 'dup'),
        _entryJson(id: 'noname', name: ''),
        _entryJson(id: 'genre', genre: 'Jazz Fusion!'),
        _entryJson(id: 'nogenre', genre: <String>[]),
        _entryJson(id: 'kind', kind: 'radio'),
        _entryJson(id: 'nourl', kind: 'stream', path: null),
        _entryJson(id: 'ftp', kind: 'stream', path: null, url: 'ftp://x/y'),
        _entryJson(id: 'nopath', path: null),
        _entryJson(id: 'm3u', kind: 'm3u', path: 'list.txt'),
        _entryJson(id: 'links', extra: {'licence_url': 'not a link', 'checked': '4/10/2026'}),
        _entryJson(id: 'stream', kind: 'stream', path: null, url: 'https://radio.example/stream.mp3'),
        _entryJson(id: 'list', kind: 'm3u', path: 'music/list.M3U8', genre: ['ambient', 'nature']),
      ]);
      expect(l.entries.map((e) => e.id), ['dup', 'links', 'stream', 'list']);
      final codes = l.problems.where((p) => p.error).map((p) => p.msg.code).toList();
      expect(codes, [
        'music.entry_id', 'music.entry_dup', 'music.entry_name', 'music.entry_genre', 'music.entry_genre', 'music.entry_kind', //
        'music.entry_url', 'music.entry_url', 'music.entry_path', 'music.entry_m3u',
      ]);
      final warnings = l.problems.where((p) => !p.error).map((p) => p.msg.code).toList();
      expect(warnings, ['music.entry_link', 'music.entry_checked', 'music.entry_stream_terms']);
      expect(l.byId('links')!.checked, isNull, reason: 'a date that is not a date is dropped');
      expect(l.byId('list')!.genres, ['ambient', 'nature']);
      expect(l.byId('stream')!.location, 'https://radio.example/stream.mp3');
    });

    test('the file itself: not JSON, not an object, another version, no entries', () {
      expect(MusicList.parse('{').problems.single.msg.code, 'music.list_json');
      expect(MusicList.parse('[]').problems.single.msg.code, 'music.list_shape');
      expect(MusicList.parse('{"version":2,"entries":[]}').problems.single.msg.code, 'music.list_version');
      expect(MusicList.parse('{"version":1}').problems.single.msg.code, 'music.list_entries');
      expect(MusicList.parse('{"version":1,"entries":[]}').problems, isEmpty);
    });

    test('a fallback must be a local entry of the list: else a warning and none', () {
      final l = _list([
        _entryJson(id: 'local'),
        _entryJson(id: 's1', kind: 'stream', path: null, url: 'http://a/b', extra: {'fallback': 'local', 'licence_url': 'https://x/y'}),
        _entryJson(id: 's2', kind: 'stream', path: null, url: 'http://a/c', extra: {'fallback': 's1', 'licence_url': 'https://x/y'}),
        _entryJson(id: 's3', kind: 'stream', path: null, url: 'http://a/d', extra: {'fallback': 'nobody', 'licence_url': 'https://x/y'}),
      ]);
      expect(l.entries, hasLength(4));
      expect(l.byId('s1')!.fallback, 'local');
      expect(l.byId('s2')!.fallback, isNull);
      expect(l.byId('s3')!.fallback, isNull);
      expect(l.problems.map((p) => (p.msg.code, p.error, p.id)), [('music.entry_fallback', false, 's2'), ('music.entry_fallback', false, 's3')]);
    });
  });

  group('the filter and the search', () {
    final l = _list([
      _entryJson(id: 'bach', name: 'Bach: Goldberg', genre: ['classical', 'piano']),
      _entryJson(id: 'jazz', name: 'Kevin MacLeod: jazz', genre: 'jazz', extra: {'credit': 'Kevin MacLeod (incompetech.com)'}),
      _entryJson(id: 'ambient', name: 'Ambient night', genre: 'ambient'),
      _entryJson(id: 'gr', name: 'Ελληνική μουσική', genre: 'world'),
      _entryJson(id: 'own', name: 'Our own', genre: 'chiptune'),
    ]);

    test('by genre (an entry of two genres in both), in the filter\'s order (unknown genres last)', () {
      expect(l.genres, ['ambient', 'classical', 'piano', 'world', 'jazz', 'chiptune'].toList()..sort(MusicGenres.compare));
      expect(l.genres, ['ambient', 'classical', 'piano', 'jazz', 'world', 'chiptune']);
      expect(l.filter(genre: 'piano').map((e) => e.id), ['bach']);
      expect(l.filter(genre: 'classical').map((e) => e.id), ['bach']);
      expect(l.filter().map((e) => e.id), ['bach', 'jazz', 'ambient', 'gr', 'own']);
      expect(l.filter(genre: 'nature'), isEmpty);
    });

    test('the search: every word, any case, in the name, genre, credit or licence; Greek without accents', () {
      expect(l.filter(query: 'macleod').map((e) => e.id), ['jazz']);
      expect(l.filter(query: 'INCOMPETECH').map((e) => e.id), ['jazz']);
      expect(l.filter(query: 'kevin jazz').map((e) => e.id), ['jazz']);
      expect(l.filter(query: 'kevin piano'), isEmpty);
      expect(l.filter(query: 'μουσικη').map((e) => e.id), ['gr']);
      expect(l.filter(query: 'ΕΛΛΗΝΙΚΗ').map((e) => e.id), ['gr']);
      expect(l.filter(query: 'cc by').length, 5);
      expect(l.filter(genre: 'jazz', query: 'bach'), isEmpty);
      expect(l.filter(query: '   '), hasLength(5));
    });
  });

  group('local playlists', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('music_tracks'));
    tearDown(() async => dir.delete(recursive: true));

    MusicEntry entry(MusicKind kind, String path) =>
        MusicEntry(id: 'x', name: 'X', genres: const ['jazz'], kind: kind, location: path, licence: 'CC0');

    test('a folder: its music files in name order (subfolders too), other files left out', () async {
      final d = Directory('${dir.path}${_sep}jazz')..createSync();
      for (final n in ['b.mp3', 'A.flac', 'notes.txt', 'cover.jpg', 'c.OGG']) {
        File('${d.path}$_sep$n').writeAsStringSync('x');
      }
      Directory('${d.path}${_sep}z-more').createSync();
      File('${d.path}${_sep}z-more${_sep}d.opus').writeAsStringSync('x');
      final t = await musicTracks(entry(MusicKind.folder, 'jazz'), dir.path);
      expect(t.playable, isTrue);
      expect(t.files.map(trackTitle), ['A', 'b', 'c', 'd']);
      expect(t.files.first, '${dir.path}${_sep}jazz${_sep}A.flac');
      final c = await checkMusicEntry(entry(MusicKind.folder, 'jazz'), dir.path);
      expect(c.ok, isTrue);
      expect(c.msg.en, '4 tracks');
    });

    test('a folder not there yet, or empty: nothing to play, and why', () async {
      final t = await musicTracks(entry(MusicKind.folder, 'none'), dir.path);
      expect(t.playable, isFalse);
      expect(t.problem!.code, 'music.folder_missing');
      Directory('${dir.path}${_sep}empty').createSync();
      final e = await musicTracks(entry(MusicKind.folder, 'empty'), dir.path);
      expect(e.problem!.code, 'music.folder_empty');
      final c = await checkMusicEntry(entry(MusicKind.folder, 'empty'), dir.path);
      expect(c.ok, isFalse);
      expect(c.tracks, 0);
    });

    test('an M3U: comments left out, relative paths against its folder, absolute ones, URLs kept, missing files named', () async {
      Directory('${dir.path}${_sep}lists').createSync();
      Directory('${dir.path}${_sep}files').createSync();
      File('${dir.path}${_sep}files${_sep}one.mp3').writeAsStringSync('x');
      final abs = '${dir.path}${_sep}files${_sep}two.flac';
      File(abs).writeAsStringSync('x');
      File('${dir.path}${_sep}lists${_sep}house.m3u8').writeAsStringSync(
          '\uFEFF#EXTM3U\n#EXTINF:123,One\n..${_sep}files${_sep}one.mp3\r\n\n$abs\nhttps://radio.example/x.mp3\n..${_sep}files${_sep}gone.mp3\n');
      final t = await musicTracks(entry(MusicKind.playlist, 'lists${_sep}house.m3u8'), dir.path);
      expect(t.files, hasLength(3));
      expect(File(t.files[0]).existsSync(), isTrue);
      expect(t.files[1], abs);
      expect(t.files[2], 'https://radio.example/x.mp3');
      expect(t.missing.single, endsWith('gone.mp3'));
      final c = await checkMusicEntry(entry(MusicKind.playlist, 'lists${_sep}house.m3u8'), dir.path);
      expect(c.msg.code, 'music.tracks_missing');
    });

    test('an M3U in the Windows code page (not UTF-8) is read as Latin-1', () async {
      File('${dir.path}$_sep${'caf\u00e9'}.mp3').writeAsStringSync('x');
      File('${dir.path}${_sep}latin.m3u').writeAsBytesSync([...latin1.encode('caf\u00e9.mp3'), 10]);
      final t = await musicTracks(entry(MusicKind.playlist, 'latin.m3u'), dir.path);
      expect(t.files.single, endsWith('caf\u00e9.mp3'));
    });

    test('an M3U not there, or with none of its files: why', () async {
      expect((await musicTracks(entry(MusicKind.playlist, 'no.m3u'), dir.path)).problem!.code, 'music.m3u_missing');
      File('${dir.path}${_sep}gone.m3u').writeAsStringSync('a.mp3\nb.mp3\n');
      final t = await musicTracks(entry(MusicKind.playlist, 'gone.m3u'), dir.path);
      expect(t.problem!.code, 'music.m3u_empty');
      expect(t.missing, hasLength(2));
    });

    test('the paths: absolute as written, relative against the list\'s folder; a track\'s words', () {
      expect(resolveMusicPath(r'C:\Music\x', r'D:\list'), r'C:\Music\x');
      expect(resolveMusicPath('/music/x', '/list'), '/music/x');
      expect(resolveMusicPath('jazz', 'base$_sep'), 'base${_sep}jazz');
      expect(trackTitle('${_sep}a${_sep}b${_sep}Song One.flac'), 'Song One');
      expect(trackTitle('https://radio.example/live'), 'https://radio.example/live');
    });
  });

  group('the session: tracks in order, a dropped stream recovered', () {
    MusicCue local(List<String> tracks) =>
        MusicCue(entryId: 'l', name: 'Local', genre: 'jazz', kind: MusicKind.folder, tracks: tracks, licence: 'CC0');
    MusicCue stream({MusicCue? fallback}) => MusicCue(
        entryId: 's', name: 'Stream', genre: 'ambient', kind: MusicKind.stream, tracks: const ['http://radio/s'], licence: 'CC0', fallback: fallback);
    final t0 = DateTime.utc(2026, 10, 4, 20);

    test('a local playlist: one track after the other, then again from the first', () {
      final s = MusicSession(local(['a', 'b', 'c']));
      expect(s.track, 'a');
      expect([s.next(), s.next(), s.next(), s.next()], ['b', 'c', 'a', 'b']);
    });

    test('a local file that cannot be played is skipped; when every one failed in a row: silence', () {
      final s = MusicSession(local(['a', 'b', 'c']));
      final st = s.failed(t0);
      expect(st, isA<MusicPlayTrack>().having((p) => p.track, 'track', 'b').having((p) => p.reconnect, 'reconnect', isFalse));
      expect(s.failed(t0), isA<MusicPlayTrack>().having((p) => p.track, 'track', 'c'));
      expect(s.failed(t0), isA<MusicGiveUp>().having((g) => g.reason.code, 'code', 'music.no_track'));
      final s2 = MusicSession(local(['a', 'b']));
      s2.failed(t0);
      s2.next(); // b played to its end: the failures start again
      expect(s2.failed(t0), isA<MusicPlayTrack>());
    });

    test('a stream: asked again after 2, 5 and 10 s (quietly), then its fallback, then silence', () {
      final fb = local(['x', 'y']);
      final s = MusicSession(stream(fallback: fb));
      final steps = [for (var i = 0; i < 3; i++) s.failed(t0)];
      expect(steps.map((p) => (p as MusicPlayTrack).delay.inSeconds), [2, 5, 10]);
      expect(steps.map((p) => (p as MusicPlayTrack).attempt), [1, 2, 3]);
      expect(steps.every((p) => (p as MusicPlayTrack).reconnect && p.track == 'http://radio/s'), isTrue);
      final f = s.failed(t0);
      expect(f, isA<MusicFallBack>().having((x) => x.cue.entryId, 'cue', 'l').having((x) => x.from.entryId, 'from', 's'));
      expect(s.onFallback, isTrue);
      expect(s.from!.entryId, 's');
      expect(s.track, 'x');
      expect(s.failed(t0), isA<MusicPlayTrack>().having((p) => p.track, 'next file', 'y'));
      expect(s.failed(t0), isA<MusicGiveUp>());
    });

    test('a stream without a fallback: silence after the third try', () {
      final s = MusicSession(stream());
      for (var i = 0; i < 3; i++) {
        s.failed(t0);
      }
      expect(s.failed(t0), isA<MusicGiveUp>().having((g) => g.reason.code, 'code', 'music.gave_up'));
    });

    test('a stream that played 30 s before it dropped starts its tries from the first again', () {
      final s = MusicSession(stream());
      s.failed(t0);
      s.failed(t0);
      s.playing(t0);
      final st = s.failed(t0.add(const Duration(seconds: 31)));
      expect((st as MusicPlayTrack).attempt, 1);
      s.playing(t0);
      expect((s.failed(t0.add(const Duration(seconds: 5))) as MusicPlayTrack).attempt, 2, reason: 'a short play is no recovery');
    });

    test('the cue from an entry: a stream keeps its fallback, a folder its files; JSON both ways', () {
      const st = MusicEntry(
          id: 's', name: 'S', genres: ['ambient'], kind: MusicKind.stream, location: 'http://r/s', licence: 'L', credit: 'C', fallback: 'l');
      final fb = local(['a']);
      final c = MusicCue.of(st, const [], fallback: fb);
      expect(c.tracks, ['http://r/s']);
      expect(c.fallback, same(fb));
      expect(c.logData, {'entry': 's', 'name': 'S', 'genre': 'ambient', 'kind': 'stream', 'credit': 'C'});
      final back = MusicCue.fromJson(jsonDecode(jsonEncode(c.toJson())))!;
      expect(back.toJson(), c.toJson());
      expect(MusicCue.fromJson({'entry': 'x'}), isNull);
      expect(local(['a', 'b']).logData['tracks'], 2);
    });

    test('the fade out: ten steps down to 0', () {
      expect(musicFadeSteps(60), [54, 48, 42, 36, 30, 24, 18, 12, 6, 0]);
      expect(musicFadeSteps(0).every((v) => v == 0), isTrue);
      expect(musicFadeSteps(100, steps: 4), [75, 50, 25, 0]);
    });
  });

  group('the rules: never while a film plays on the projector', () {
    const show = Show(items: [ShowItem(id: 'a', film: 'a.mkv', title: 'A')]);
    final lead = computeLead(const SyncConfig());
    PlayerState st({Output output = Output.black, bool paused = true, int? armed, bool ended = false, IntermissionView? inter}) => PlayerState(
        engine: const EngineStatus(EngineHealth.ready),
        show: show,
        output: output,
        itemIndex: output == Output.film ? 0 : null,
        paused: paused,
        ended: ended,
        armedIndex: armed,
        lead: lead,
        intermission: inter);

    test('the hall: free before the programme and in the intermission; never with a film loaded or a test', () {
      expect(musicRefusalOf(st(), MusicTarget.hall), isNull);
      expect(musicRefusalOf(st(output: Output.holding), MusicTarget.hall), isNull);
      final inter = IntermissionView(
          title: 'I', startedUtc: DateTime.utc(2026), endsUtc: DateTime.utc(2026, 1, 1, 0, 15), nowUtc: DateTime.utc(2026), lengthS: 900, end: IntermissionEnd.go);
      expect(musicRefusalOf(st(output: Output.holding, inter: inter), MusicTarget.hall), isNull);
      for (final s in [st(output: Output.film), st(output: Output.film, paused: false), st(output: Output.film, armed: 0), st(output: Output.film, ended: true)]) {
        final no = musicRefusalOf(s, MusicTarget.hall);
        expect(no?.code, 'music.film');
        expect(no!.en, contains('OUTPUT LOCKED'));
        expect(no.args['title'], 'A');
      }
      expect(musicRefusalOf(st(output: Output.test), MusicTarget.hall)?.code, 'music.test');
    });

    test('the laptop: not while a film plays or waits armed; a cued or ended film is fine', () {
      expect(musicRefusalOf(st(output: Output.film, paused: false), MusicTarget.laptop)?.code, 'music.film_playing');
      expect(musicRefusalOf(st(output: Output.film, armed: 0), MusicTarget.laptop)?.code, 'music.armed');
      expect(musicRefusalOf(st(output: Output.film), MusicTarget.laptop), isNull);
      expect(musicRefusalOf(st(output: Output.test), MusicTarget.laptop), isNull);
    });

    test('the laptop music fades out by itself when a film starts or a timed start arms', () {
      expect(laptopMusicMustFade(st(), st(output: Output.film, paused: false)), isTrue);
      expect(laptopMusicMustFade(st(output: Output.film), st(output: Output.film, paused: false)), isTrue);
      expect(laptopMusicMustFade(st(), st(output: Output.film, armed: 0)), isTrue);
      expect(laptopMusicMustFade(st(), st(output: Output.film)), isFalse, reason: 'cued, not playing');
      expect(laptopMusicMustFade(st(output: Output.film, paused: false), st(output: Output.film, paused: false)), isFalse);
    });
  });

  group('the stream test against a local HTTP stream (no internet)', () {
    late HttpServer server;
    late String base;
    final hits = <String>[];

    setUp(() async {
      hits.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      base = 'http://127.0.0.1:${server.port}';
      server.listen((req) async {
        hits.add(req.uri.path);
        final r = req.response;
        switch (req.uri.path) {
          case '/live.mp3':
            r.headers.contentType = ContentType('audio', 'mpeg');
            r.headers.set('icy-name', 'Test FM');
            r.headers.set('icy-br', '128');
            r.bufferOutput = false;
            // A live stream: it never ends; 2 KB every 50 ms.
            try {
              for (var i = 0; i < 200; i++) {
                r.add(List.filled(2048, i & 0xff));
                await r.flush();
                await Future<void>.delayed(const Duration(milliseconds: 50));
              }
            } catch (_) {}
            await r.close().catchError((Object _) {});
          case '/short.ogg':
            r.headers.contentType = ContentType('application', 'ogg');
            r.add(List.filled(100, 1));
            await r.close();
          case '/page':
            r.headers.contentType = ContentType.html;
            r.write('<html>radio</html>');
            await r.close();
          case '/list.pls':
            r.headers.contentType = ContentType('audio', 'x-scpls');
            r.write('[playlist]\nNumberOfEntries=1\nFile1=$base/live.mp3\nTitle1=Test\n');
            await r.close();
          case '/list.m3u':
            r.headers.contentType = ContentType('audio', 'x-mpegurl');
            r.write('#EXTM3U\n#EXTINF:-1,Test\n$base/live.mp3\n');
            await r.close();
          case '/hls.m3u8':
            r.headers.contentType = ContentType('application', 'vnd.apple.mpegurl');
            r.write('#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:6\n#EXTINF:6,\nseg1.ts\n');
            await r.close();
          case '/empty.pls':
            r.headers.contentType = ContentType('audio', 'x-scpls');
            r.write('[playlist]\nNumberOfEntries=0\n');
            await r.close();
          case '/moved':
            await r.redirect(Uri.parse('$base/live.mp3'));
          case '/silent':
            // Answers with headers, then nothing (a stalled stream).
            r.headers.contentType = ContentType('audio', 'mpeg');
            r.bufferOutput = false;
            await r.flush();
            await Future<void>.delayed(const Duration(seconds: 3));
            await r.close().catchError((Object _) {});
          default:
            r.statusCode = 404;
            await r.close();
        }
      });
    });
    tearDown(() async => server.close(force: true));

    test('a live stream answers: its type, bit rate and name', () async {
      final c = await probeStream('$base/live.mp3', timeout: const Duration(seconds: 5));
      expect(c.ok, isTrue, reason: c.msg.en);
      expect(c.contentType, 'audio/mpeg');
      expect(c.name, 'Test FM');
      expect(c.bitrateKbps, 128);
      expect(c.msg.en, 'answers: audio/mpeg, 128 kbit/s, "Test FM"');
    });

    test('a .pls and an .m3u link are followed to their stream; a redirect too; HLS answers', () async {
      final pls = await probeStream('$base/list.pls');
      expect(pls.ok, isTrue, reason: pls.msg.en);
      expect(pls.url, '$base/live.mp3');
      expect(hits, ['/list.pls', '/live.mp3']);
      expect((await probeStream('$base/list.m3u')).ok, isTrue);
      final moved = await probeStream('$base/moved');
      expect(moved.ok, isTrue);
      expect(moved.url, endsWith('/live.mp3'));
      final hls = await probeStream('$base/hls.m3u8');
      expect(hls.ok, isTrue);
      expect(hls.msg.code, 'music.probe_hls');
    });

    test('what does not answer as a stream: 404, a web page, too few bytes, an empty playlist, a stall, nobody listening, not http', () async {
      expect((await probeStream('$base/nothing')).msg.code, 'music.probe_status');
      expect((await probeStream('$base/nothing')).msg.en, contains('404'));
      expect((await probeStream('$base/page')).msg.code, 'music.probe_type');
      expect((await probeStream('$base/short.ogg', timeout: const Duration(seconds: 2))).msg.code, 'music.probe_slow');
      expect((await probeStream('$base/empty.pls')).msg.code, 'music.probe_list_empty');
      final stall = await probeStream('$base/silent', timeout: const Duration(milliseconds: 800));
      expect(stall.ok, isFalse);
      expect(stall.msg.code, anyOf('music.probe_slow', 'music.probe_timeout'));
      final free = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = free.port;
      await free.close();
      final refused = await probeStream('http://127.0.0.1:$port/x', timeout: const Duration(seconds: 2));
      expect(refused.ok, isFalse);
      expect(refused.msg.code, anyOf('music.probe_error', 'music.probe_timeout'));
      expect((await probeStream('file:///c:/x.mp3')).msg.code, 'music.probe_url');
    });

    test('an entry\'s Test: a stream over HTTP, a folder on the disk', () async {
      final e = MusicEntry(id: 's', name: 'S', genres: const ['jazz'], kind: MusicKind.stream, location: '$base/live.mp3', licence: 'L');
      expect((await checkMusicEntry(e, '.')).ok, isTrue);
      expect(firstStreamIn('[playlist]\nFile1=http://a/b\n'), 'http://a/b');
      expect(firstStreamIn('#EXTM3U\nhttps://c/d\n'), 'https://c/d');
      expect(firstStreamIn('nothing here'), isNull);
    });
  });

  group('the music in the hall: the engine on the fake mpv', () {
    late Directory dir;
    late FakeMpv mpv;
    late MpvIpc ipc;
    late ShowEngine engine;
    late DateTime now;
    final events = <ShowEvent>[];
    String f(String n) => '${dir.path}$_sep$n';

    MusicCue local([List<String>? tracks]) => MusicCue(
        entryId: 'jazz', name: 'Jazz', genre: 'jazz', kind: MusicKind.folder, tracks: tracks ?? [f('a.mp3'), f('b.mp3')], licence: 'CC BY 4.0', credit: 'K. M.');
    MusicCue stream({MusicCue? fallback}) => MusicCue(
        entryId: 'radio', name: 'Radio', genre: 'ambient', kind: MusicKind.stream, tracks: const ['http://radio.example/live'], licence: 'L', fallback: fallback);
    List<ShowEvent> music() => events.where((e) => e.type == ShowEvent.music).toList();

    Show show({String? holding = 'holding.png'}) => Show(
          title: 'test',
          audio: const AudioConfig(output: AudioOutput.none, channels: 4),
          holdingPicture: holding,
          baseDir: dir.path,
          items: [
            const ShowItem(id: 'film', film: 'film.mkv', title: 'Film', startAt: null),
            ShowItem.intermissionItem(id: 'inter', config: const IntermissionConfig(lengthS: 60)),
            const ShowItem(id: 'two', film: 'film.mkv', title: 'Two'),
          ],
        );

    Future<void> start(Show s) async {
      engine = ShowEngine(show: s, audioCheckTimeout: const Duration(milliseconds: 200), clock: () => now)
        ..musicFadeOut = const Duration(milliseconds: 40)
        ..musicRetryDelays = const [Duration(milliseconds: 20), Duration(milliseconds: 30), Duration(milliseconds: 40)]
        ..intermissionSlide = ((next) async => f('ecoframes-intermission-test.png'));
      engine.events.listen(events.add);
      await engine.bind(ipc, reattached: false);
      await settle();
    }

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('music_engine');
      for (final n in ['film.mkv', 'holding.png', 'a.mp3', 'b.mp3', 'ecoframes-intermission-test.png']) {
        await File(f(n)).writeAsString('x');
      }
      now = DateTime.utc(2026, 10, 4, 20);
      events.clear();
      mpv = FakeMpv();
      mpv.audioOnly.addAll([f('a.mp3'), f('b.mp3'), 'http://radio.example/live']);
      mpv.durations[f('a.mp3')] = 5;
      mpv.durations[f('b.mp3')] = 5;
      mpv.durations['http://radio.example/live'] = 3600;
      ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
    });
    tearDown(() async {
      await engine.dispose();
      await ipc.close();
      await dir.delete(recursive: true);
    });

    test('from the holding picture: on every channel of the card at its level, the holding picture as its picture; the log', () async {
      await start(show());
      expect(engine.state.output, Output.holding);
      await engine.playMusic(local(), volume: 55);
      await settle();
      final load = mpv.lastCommand('loadfile')!;
      expect(load[1], f('a.mp3'));
      final opts = (load[4] as Map).cast<String, Object?>();
      expect(opts['volume'], '55');
      expect(opts['af'], musicFilter(4));
      expect(opts['cover-art-files'], f('holding.png'));
      expect(opts['audio-display'], 'external-first');
      expect(opts.containsKey('stream-lavf-o'), isFalse);
      expect(mpv.props['pause'], false, reason: 'the music plays');
      final st = engine.state;
      expect(st.output, Output.holding);
      expect(st.music!.cue.entryId, 'jazz');
      expect(st.music!.target, MusicTarget.hall);
      expect(st.music!.volume, 55);
      expect(st.music!.trackName, 'a');
      final on = music().single.data;
      expect(on, containsPair('on', true));
      expect(on, containsPair('target', 'hall'));
      expect(on, containsPair('entry', 'jazz'));
      expect(on, containsPair('credit', 'K. M.'));
      expect(on, containsPair('volume', 55));
      expect(await ipc.tryGet('user-data/ecoframes/music'), contains('"entry":"jazz"'));
    });

    test('from black: black stays (no picture); a stream gets ffmpeg\'s own reconnection', () async {
      await start(show(holding: null));
      await engine.playMusic(stream());
      await settle();
      final opts = (mpv.lastCommand('loadfile')![4] as Map).cast<String, Object?>();
      expect(opts.containsKey('cover-art-files'), isFalse);
      expect(opts['stream-lavf-o'], contains('reconnect=1'));
      expect(engine.state.output, Output.black);
      expect(engine.state.music, isNotNull);
      expect(music().single.data['licence'], 'L', reason: 'a stream\'s licence goes into the log');
    });

    test('refused with a film loaded (cued, playing, armed) or a test on the projector; mpv not running', () async {
      await start(show());
      await engine.cue(0);
      await settle();
      expect(() => engine.playMusic(local()), throwsA(isA<EngineRefused>().having((e) => e.msg.code, 'code', 'music.film')));
      await engine.play();
      await settle();
      expect(engine.musicRefusal()?.code, 'music.film');
      await engine.stopToBlack();
      await settle();
      expect(engine.musicRefusal(), isNull);
      await engine.showTest(TestSignal(pattern: PatternId.grid, picture: f('holding.png')));
      await settle();
      expect(engine.musicRefusal()?.code, 'music.test');
      final idle = ShowEngine(show: show());
      expect(idle.musicRefusal()?.code, 'engine.not_running');
      await idle.dispose();
    });

    test('a film cued, a timed start armed or a test: the music fades out first (to 0), then it loads; the log says why', () async {
      await start(show());
      for (final (what, how) in [('cue', 'film'), ('arm', 'armed'), ('test', 'test')]) {
        await engine.stopToBlack();
        await engine.showHolding();
        await settle();
        await engine.playMusic(local(), volume: 60);
        await settle();
        final before = mpv.commands.length;
        switch (what) {
          case 'cue':
            await engine.cue(0);
          case 'arm':
            await engine.arm(0);
          case 'test':
            await engine.showTest(TestSignal(pattern: PatternId.grid, picture: f('holding.png')));
        }
        await settle();
        final after = mpv.commands.sublist(before);
        final volumes = [for (final c in after) if (c[0] == 'set_property' && c[1] == 'volume') c[2]];
        expect(volumes, musicFadeSteps(60), reason: what);
        final firstLoad = after.indexWhere((c) => c[0] == 'loadfile');
        final lastVolume = after.lastIndexWhere((c) => c[0] == 'set_property' && c[1] == 'volume');
        expect(firstLoad, greaterThan(lastVolume), reason: '$what loads after the fade');
        expect(engine.state.music, isNull);
        final off = music().last.data;
        expect(off['on'], false);
        expect(off['how'], how);
      }
    });

    test('a film that is not found is refused and the music plays on (no fade for nothing)', () async {
      await start(show());
      await engine.playMusic(local(), volume: 60);
      await settle();
      File(f('film.mkv')).deleteSync();
      await expectLater(engine.cue(0), throwsA(isA<EngineRefused>()));
      await settle();
      expect(engine.state.music, isNotNull);
      expect(mpv.props['volume'], 60);
      expect(mpv.lastCommand('loadfile')![1], f('a.mp3'));
    });

    test('a track that ends: the next one, then the first again', () async {
      await start(show());
      await engine.playMusic(local());
      await settle();
      mpv.advance(6);
      await settle();
      expect(mpv.lastCommand('loadfile')![1], f('b.mp3'));
      expect(engine.state.music!.trackName, 'b');
      mpv.advance(6);
      await settle();
      expect(mpv.lastCommand('loadfile')![1], f('a.mp3'));
      expect(music().where((e) => e.data['on'] == false), isEmpty, reason: 'the next track is not a new play');
    });

    test('a stream that drops: asked again quietly (the holding picture stays), heard again; no alarm', () async {
      await start(show());
      await engine.playMusic(stream());
      await settle();
      mpv.advance(1);
      await settle();
      expect(engine.state.music!.status, MusicStatus.playing);
      // The stream ends (the server closed it): mpv holds its end (keep-open).
      mpv.durations['http://radio.example/live'] = 3600;
      mpv.advance(4000);
      await settle();
      expect(engine.state.music!.status, MusicStatus.reconnecting);
      expect(mpv.lastCommand('loadfile')![1], f('holding.png'), reason: 'the picture stays during the wait');
      final rec = music().last.data;
      expect(rec['event'], 'reconnect');
      expect(rec['attempt'], 1);
      expect(rec['why'], 'ended');
      await waitFor(() => mpv.lastCommand('loadfile')![1] == 'http://radio.example/live');
      await settle();
      mpv.advance(1);
      await settle();
      expect(engine.state.music!.status, MusicStatus.playing);
      expect(music().last.data['event'], 'reconnected');
      expect(engine.state.alarms, isEmpty);
    });

    test('a stream that does not come back: three tries, then the local fallback (logged); its files fail too: silence, an alarm, the holding picture', () async {
      await start(show());
      mpv.failing.add('http://radio.example/live');
      await engine.playMusic(stream(fallback: local()));
      await waitFor(() => engine.state.music?.status == MusicStatus.fallback);
      await settle();
      final recs = music().where((e) => e.data['event'] == 'reconnect').toList();
      expect(recs.map((e) => e.data['attempt']), [1, 2, 3]);
      final fb = music().singleWhere((e) => e.data['event'] == 'fallback').data;
      expect(fb['entry'], 'jazz');
      expect(fb['from'], 'radio');
      expect(mpv.lastCommand('loadfile')![1], f('a.mp3'));
      expect(engine.state.music!.from!.entryId, 'radio');
      expect(engine.state.alarms, isEmpty, reason: 'quietly');
      mpv.failing.addAll([f('a.mp3'), f('b.mp3')]);
      mpv.advance(6);
      await waitFor(() => engine.state.music == null);
      await settle(10);
      expect(engine.state.alarms.single.code, 'music.no_track');
      expect(music().last.data['how'], 'gave_up');
      expect(engine.state.output, Output.holding);
      expect(mpv.lastCommand('loadfile')![1], f('holding.png'));
    });

    test('Stop: fades, then the holding picture again (or black when there was none)', () async {
      await start(show());
      await engine.playMusic(local(), volume: 40);
      await settle();
      await engine.stopMusic();
      await settle();
      expect(engine.state.music, isNull);
      expect(engine.state.output, Output.holding);
      expect(mpv.lastCommand('loadfile')![1], f('holding.png'));
      expect(music().last.data['how'], 'operator');
      await engine.stopToBlack();
      await engine.playMusic(local());
      await settle();
      await engine.stopMusic(fade: false);
      await settle();
      expect(engine.state.output, Output.black);
      expect(mpv.props['idle-active'], true);
    });

    test('H during the music: the music goes on with the holding picture as its picture; Stop to black stops it', () async {
      await start(show());
      await engine.stopToBlack();
      await engine.playMusic(local());
      await settle();
      mpv.advance(2);
      await settle();
      await engine.showHolding();
      await settle();
      final opts = (mpv.lastCommand('loadfile')![4] as Map).cast<String, Object?>();
      expect(mpv.lastCommand('loadfile')![1], f('a.mp3'));
      expect(opts['cover-art-files'], f('holding.png'));
      expect(double.parse('${opts['start']}'), closeTo(2, 0.01), reason: 'from where it was');
      expect(engine.state.output, Output.holding);
      expect(engine.state.music, isNotNull);
      await engine.stopToBlack();
      await settle();
      expect(engine.state.music, isNull);
      expect(music().last.data['how'], 'stopped');
    });

    test('BLACKOUT with the sound stopped pauses the music; lifted, it goes on; the level changes live', () async {
      await start(show());
      await engine.playMusic(local());
      await settle();
      await engine.setBlackout(true, keepSound: false);
      await settle();
      expect(mpv.props['pause'], true);
      await engine.setBlackout(false);
      await settle();
      expect(mpv.props['pause'], false);
      await engine.setMusicVolume(25);
      await settle();
      expect(mpv.props['volume'], 25);
      expect(engine.state.music!.volume, 25);
    });

    test('in the intermission: the slide is its picture; 15 s before the end it fades and the film is armed behind the slide', () async {
      await start(show());
      await engine.cue(1);
      await settle();
      expect(engine.state.intermission, isNotNull);
      expect(engine.musicRefusal(), isNull);
      await engine.playMusic(local(), volume: 50);
      await settle();
      final opts = (mpv.lastCommand('loadfile')![4] as Map).cast<String, Object?>();
      expect(opts['cover-art-files'], f('ecoframes-intermission-test.png'));
      expect(engine.state.intermission, isNotNull, reason: 'the intermission goes on');
      final before = mpv.commands.length;
      now = now.add(const Duration(seconds: 46));
      await engine.tick();
      await waitFor(() => engine.state.armed);
      final after = mpv.commands.sublist(before);
      expect([for (final c in after) if (c[0] == 'set_property' && c[1] == 'volume') c[2]].take(10), musicFadeSteps(50));
      expect(music().last.data['how'], 'intermission');
      expect(engine.state.music, isNull);
    });

    test('Stop in the intermission: the slide again (its own music, if any); never ends the intermission', () async {
      await start(show());
      await engine.cue(1);
      await settle();
      await engine.playMusic(local());
      await settle();
      await engine.stopMusic(fade: false);
      await settle();
      expect(engine.state.intermission, isNotNull);
      expect(mpv.lastCommand('loadfile')![1], f('ecoframes-intermission-test.png'));
      expect(engine.state.output, Output.holding);
    });

    test('a restarted app finds the music in mpv (its track, its picture), not a foreign file', () async {
      await start(show());
      await engine.playMusic(local(), volume: 45);
      await settle();
      mpv.advance(6); // the second track
      await settle();
      await engine.dispose();
      final ipc2 = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
      engine = ShowEngine(show: show());
      await engine.bind(ipc2, reattached: true);
      await settle();
      expect(engine.state.alarms, isEmpty);
      expect(engine.state.music!.cue.entryId, 'jazz');
      expect(engine.state.music!.trackName, 'b');
      expect(engine.state.music!.volume, 45);
      expect(engine.state.output, Output.holding);
      await ipc2.close();
    });
  });

  group('the laptop player (its own mpv, never the hub\'s card)', () {
    const pipe = r'\\.\pipe\ecoframes-show-player-music-test';
    final endpoints = <String, FakeMpv>{};
    final launches = <List<String>>[];
    final lines = <Map<String, Object?>>[];
    late MusicPreview p;

    Future<MpvTransport> connect(String endpoint, {Duration timeout = Duration.zero}) async {
      final sw = Stopwatch()..start();
      while (true) {
        final m = endpoints[endpoint];
        if (m != null && !m.dead) return m.connect();
        if (sw.elapsed >= timeout) throw MpvConnectException(endpoint, 'no such pipe');
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    Future<int> launch(String exe, List<String> args) async {
      launches.add(args);
      endpoints[pipe] = FakeMpv(pid: 77)
        ..audioOnly.addAll(['a.mp3', 'b.mp3', 'http://r/s'])
        ..durations['a.mp3'] = 5
        ..durations['b.mp3'] = 5;
      return 77;
    }

    setUp(() {
      endpoints.clear();
      launches.clear();
      lines.clear();
      p = MusicPreview(
        mpvPath: 'mpv.exe',
        launch: () => const MusicPreviewLaunch(ipcPath: pipe, audioDevice: 'wasapi/{headphones}'),
        connector: connect,
        launcher: launch,
        connectTimeout: const Duration(seconds: 1),
        fadeOut: const Duration(milliseconds: 40),
        retryDelays: const [Duration(milliseconds: 10), Duration(milliseconds: 10), Duration(milliseconds: 10)],
      )..log = (t, d) => lines.add({'type': t, ...d});
    });
    tearDown(() async => p.dispose());

    MusicCue local() => const MusicCue(entryId: 'l', name: 'L', genre: 'jazz', kind: MusicKind.folder, tracks: ['a.mp3', 'b.mp3'], licence: 'CC0');

    test('its mpv: no picture, shared sound on the laptop output given, below normal, its own pipe', () async {
      await p.play(local(), volume: 30);
      final a = launches.single;
      expect(a, containsAll(['--vo=null', '--vid=no', '--audio-exclusive=no', '--ao=wasapi', '--audio-device=wasapi/{headphones}', '--idle=yes']));
      expect(a, contains('--input-ipc-server=$pipe'));
      expect(a.any((x) => x.contains('fullscreen') || x.contains('screen=')), isFalse);
      expect(buildMusicPreviewArgs(const MusicPreviewLaunch(ipcPath: 'x')), contains('--ao=null'), reason: 'no laptop output: no sound');
      expect(defaultMusicIpcPath(), isNot(defaultIpcPath()));
      expect(defaultMusicIpcPath(), isNot(defaultSourceIpcPath()));
    });

    test('plays a track, the next one after it, the level live; Stop fades and quiets it; the log says laptop', () async {
      await p.play(local(), volume: 30);
      await settle();
      final m = endpoints[pipe]!;
      expect(m.lastCommand('loadfile')![1], 'a.mp3');
      expect(((m.lastCommand('loadfile')![4]) as Map)['volume'], '30');
      expect(p.view!.target, MusicTarget.laptop);
      m.advance(6);
      await settle();
      expect(m.lastCommand('loadfile')![1], 'b.mp3');
      await p.setVolume(70);
      await settle();
      expect(m.props['volume'], 70);
      await p.stop();
      await settle();
      expect(p.view, isNull);
      expect(m.props['idle-active'], true);
      expect(lines.first, containsPair('target', 'laptop'));
      expect(lines.first, containsPair('on', true));
      expect(lines.last, containsPair('how', 'operator'));
      final vols = [for (final c in m.commands) if (c[0] == 'set_property' && c[1] == 'volume') c[2]];
      expect(vols.skip(1).take(10), musicFadeSteps(70));
    });

    test('a stream that fails: tried again, then silence with the reason', () async {
      await p.play(const MusicCue(entryId: 's', name: 'S', genre: 'ambient', kind: MusicKind.stream, tracks: ['http://r/s'], licence: 'L'));
      await settle();
      endpoints[pipe]!.failing.add('http://r/s');
      endpoints[pipe]!.advance(20); // its end: dropped
      await waitFor(() => p.view == null);
      expect(lines.where((l) => l['event'] == 'reconnect').length, 3);
      expect(lines.last['how'], 'gave_up');
      expect(p.note!.code, 'music.gave_up');
    });
  });
}
