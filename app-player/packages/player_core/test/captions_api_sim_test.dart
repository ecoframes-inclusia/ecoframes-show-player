// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// P12c (0.36.0, ADR-0026) against api_sim --captions (p4-ctl's simulated hub; control-api.md "Captions on
// phones"): a list uploaded in chunks and read back in status.captions, the same list again, the rule while a
// film plays (its lists stay, the next film's go into other sessions), a sync round between films, live cues,
// and the report's film position as the timeline. A hub of the test's own checks the resume from the offset
// the hub names. Skipped with an api_sim without --captions (contract/control-api-captions not merged: set
// AURACAST_API_SIM to that branch's tools/api_sim/api_sim.py).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/api_sim_process.dart';
import 'load_wait.dart';

Object _skip() {
  final s = apiSimSkip();
  if (s != false) return s;
  final help = Process.runSync(apiSimPython()!, [apiSimPath()!, '--help']);
  return '${help.stdout}'.contains('--captions') ? false : 'api_sim has no --captions yet (contract/control-api-captions not merged)';
}

/// A list of [n] cues of two lines (about 55 bytes a cue: 600 cues is about 33 KB, five chunks).
Uint8List _list(int film, String lang, {int n = 600, String word = 'Γεια'}) => CaptionList(
      lang: lang,
      kind: CaptionListKind.subtitles,
      film: film,
      cues: [for (var i = 0; i < n; i++) PhoneCue(startMs: i * 2000, endMs: i * 2000 + 1500, line1: '$word $i', line2: 'δεύτερη γραμμή $i')],
    ).encode();

CaptionUploadable _up(int film, String lang, Uint8List b, {String? label}) => CaptionUploadable(
    WantedCaption(film: film, lang: lang, kind: CaptionListKind.subtitles, hash: captionHashHex(captionListHash(b)), label: label ?? lang, key: '$film/$lang'), b);

Future<HubCaptions> _status(KitClient c) async => HubCaptions.fromJson((await c.status())['captions'])!;

Future<void> _report(KitClient c, Map<String, String> f) async {
  final a = await c.action('now_playing', f);
  expect(a.ok, isTrue, reason: '${a.error} ${a.message}');
}

void main() {
  final skip = _skip();

  test('a list in chunks; read back; the same again; the rule during a film; the next film; delete; live cues', () async {
    final sim = await ApiSim.start(['--lan-open', '--captions']);
    final c = KitClient(sim.base, timeout: const Duration(seconds: 5));
    try {
      final info = HubCaptionsInfo.fromJson((await c.info())['captions'])!;
      expect([info.accepts, info.sessions, info.chunkMax, info.listMax], [true, 8, 8192, 204800]);
      final a = _list(7, 'ell');
      expect(a.length, greaterThan(3 * 8192));
      var r = await uploadCaptionList(c, a, session: 1, label: 'Ελληνικά');
      expect(r.ok, isTrue, reason: '${r.code} ${r.message}');
      expect([r.cues, r.pieces, r.chunks], [600, captionPieces(a.length), (a.length + 8191) ~/ 8192]);
      var st = await _status(c);
      final s1 = st.session(1)!;
      expect([s1.kind, s1.lang, s1.label, s1.film, s1.hash, s1.bytes, s1.cues], ['subtitles', 'ell', 'Ελληνικά', 7, captionHashHex(captionListHash(a)), a.length, 600]);
      expect(st.uploadSession, isNull);
      r = await uploadCaptionList(c, a, session: 1, label: 'Ελληνικά');
      expect(r.ok, isTrue, reason: 'the same list again is taken');

      // film 7 plays: its list stays; film 8's goes into another session
      await _report(c, {'state': 'playing', 'item_id': 'a', 'title': 'A', 'item': '1', 'items': '2', 'position_ms': '5000', 'film': '7'});
      final a2 = _list(7, 'ell', word: 'Νέο');
      r = await uploadCaptionList(c, a2, session: 1, label: 'Ελληνικά');
      expect([r.ok, r.code, r.filmPlaying], [false, 'FILM_PLAYING', true]);
      expect((await deleteCaptionSession(c, 1)).error, 'FILM_PLAYING');
      final b = _list(8, 'eng', n: 10);
      r = await uploadCaptionList(c, b, session: 2, label: 'English');
      expect(r.ok, isTrue, reason: 'the next film\'s list during this film: ${r.code} ${r.message}');
      // a sync round with film 7 playing: its new list waits, film 8's is kept
      var rep = await syncCaptions(c, [_up(7, 'ell', a2, label: 'Ελληνικά'), _up(8, 'eng', b, label: 'English')], playingFilm: 7);
      expect([rep.uploaded, rep.deleted, rep.filmPlaying, rep.sessions], [<String, int>{}, <int>[], false, {'8/eng': 2}]);
      // between films: the newer list replaces the old one in its session
      await _report(c, {'state': 'stopped'});
      rep = await syncCaptions(c, [_up(7, 'ell', a2, label: 'Ελληνικά'), _up(8, 'eng', b, label: 'English')]);
      expect(rep.uploaded, {'7/ell': 1});
      st = await _status(c);
      expect(st.session(1)!.hash, captionHashHex(captionListHash(a2)));
      // film 7 no longer wanted: its session goes
      rep = await syncCaptions(c, [_up(8, 'eng', b, label: 'English')]);
      expect(rep.deleted, [1]);
      expect((await _status(c)).sessions.map((s) => s.session), [2]);

      // live cues: in a session with a list, and a session of its own
      var l = await sendLiveCaption(c, const LiveCaption(session: 2, line1: 'Welcome to EcoFrames', showMs: 5000));
      expect(l.ok, isTrue, reason: '${l.error} ${l.message}');
      final id = l.body['id'];
      l = await sendLiveCaption(c, const LiveCaption(session: 5, line1: 'Καλώς ήρθατε', lang: 'ell', label: 'Ελληνικά (ζωντανά)'));
      expect(l.ok, isTrue, reason: '${l.error} ${l.message}');
      expect(l.body['id'], isNot(id));
      final live = (await _status(c)).session(5)!;
      expect([live.kind, live.lang, live.label], ['live', 'ell', 'Ελληνικά (ζωντανά)']);
      expect((await sendLiveCaption(c, const LiveCaption(session: 5, clear: true))).ok, isTrue);
      // a sync round never removes a live session
      rep = await syncCaptions(c, [_up(8, 'eng', b, label: 'English')]);
      expect(rep.deleted, isEmpty);
    } finally {
      c.close();
      await sim.stop();
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 2)));

  test('the report\'s film position: the timeline placed by the tap, its reasons; without an epoch: approx', () async {
    final sim = await ApiSim.start(['--lan-open', '--captions']);
    final c = KitClient(sim.base, timeout: const Duration(seconds: 5));
    final show = ShowFile.parse(jsonEncode({
      'format': 'ecoframes-show',
      'version': 1,
      'title': 'Day 1',
      'items': [
        {'id': 'a', 'title': 'A', 'film': 'one.mkv'},
        {'id': 'b', 'title': 'B', 'film': 'two.mkv'},
      ],
    }));
    var paused = false;
    var position = 600.0;
    FilmClockSample? sample = FilmClockSample(positionMs: 600000, epoch: 4711, usbPos: 28800000, atUtc: DateTime.now().toUtc());
    PlayerState st() => PlayerState(
          engine: const EngineStatus(EngineHealth.ready, message: 'ready'),
          show: show,
          output: Output.film,
          itemIndex: 0,
          paused: paused,
          position: position,
          duration: 5400,
          lead: computeLead(show.sync),
        );
    final rep = NowPlayingReporter(
      client: c,
      current: () => NowPlayingReport.of(st(), nowUtc: DateTime.now().toUtc(), clock: sample),
      online: () => true,
      log: (_, _) {},
    );
    final film = captionFilmNumber(NowPlayingReport.filmKey(show.resolve('one.mkv')));
    try {
      rep.start();
      await untilAsync(() async => (await _status(c)).timeline?.film == film, 'the timeline of the film');
      var t = (await _status(c)).timeline!;
      expect([t.state, t.approx], ['playing', false]);
      expect(rep.reasons.first, 'film');
      paused = true;
      rep.poke();
      await untilAsync(() async => (await _status(c)).timeline?.state == 'paused', 'paused');
      expect(rep.reasons, contains('pause'));
      paused = false;
      rep.mark('play_now');
      await untilAsync(() async => rep.reasons.contains('play_now'), 'PLAY NOW');
      // a seek: the old reading is never sent with the new position
      position = 1200;
      sample = null;
      rep.poke();
      await untilAsync(() async => rep.reasons.contains('seek'), 'the seek');
      // (the reason is noted as the report leaves; the hub's timeline follows once it has taken it: a busy PC)
      await untilAsync(() async => (await _status(c)).timeline?.approx == true, 'the report without an epoch');
      t = (await _status(c)).timeline!;
      expect(t.approx, isTrue, reason: 'no epoch: placed by its arrival');
    } finally {
      await rep.stop();
      c.close();
      await sim.stop();
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 2)));

  test('a hub of the test\'s own: a lost answer resumes from the offset the hub names', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var expected = 0;
    final offsets = <int>[];
    var lost = false;
    server.listen((rq) async {
      final body = Uri.splitQueryString(await utf8.decodeStream(rq));
      final off = int.parse(body['offset']!);
      final size = int.parse(body['size']!);
      offsets.add(off);
      rq.response.headers.contentType = ContentType.json;
      if (!lost && off == 8192) {
        // the hub has that chunk already (its answer to an earlier send was lost): it waits for the next one
        lost = true;
        expected = 16384;
      }
      if (off != expected) {
        rq.response.statusCode = 400;
        rq.response.write(jsonEncode({'ok': false, 'error': 'BAD_ARG', 'field': 'offset', 'message': 'offset: $expected'}));
      } else {
        expected = off + base64Url.decode(base64Url.normalize(body['data']!)).length;
        rq.response.write(jsonEncode({'ok': true, 'complete': expected >= size, if (expected >= size) 'cues': 400, 'received': expected}));
      }
      await rq.response.close();
    });
    final c = KitClient(Uri.parse('http://127.0.0.1:${server.port}'));
    try {
      final r = await uploadCaptionList(c, _list(7, 'ell'), session: 1, label: 'x');
      expect(r.ok, isTrue, reason: '${r.code} ${r.message}');
      expect(r.resumed, 1);
      expect(offsets.take(4), [0, 8192, 16384, 24576]);
    } finally {
      c.close();
      await server.close(force: true);
    }
  });
}
