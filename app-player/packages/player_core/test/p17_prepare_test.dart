// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.51.0 (P17): the captions kit test's bug (2026-10-29 and 2026-10-30): a film that starts (a replay after the end, a
/// jump back, PLAY NOW out of order, GO on item 2 right after item 1 was selected) must have ITS plan and ITS caption
/// lists on Inclusia first. The session plan keeps a film's lists while it may be replayed (removed only while another
/// film really plays), never touches another program's sessions, and the now-playing report says "between films" while
/// the player prepares Inclusia (the hub's FILM_PLAYING rule counts by that report). Against tools/api_sim --captions for
/// the hub's rule, and BroadcastNamer.prepareFor against api_sim --plan --mono16 (no quiet time, at once).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/api_sim_process.dart';

WantedCaption _w(int film, String lang, String hash, {String kind = 'subtitles'}) =>
    WantedCaption(film: film, lang: lang, kind: CaptionListKind.ofName(kind)!, hash: hash, label: lang, key: '$film/$lang/$kind');
HubCaptionSession _s(int n, int film, String lang, String hash, {String kind = 'subtitles'}) =>
    HubCaptionSession(session: n, film: film, lang: lang, hash: hash, kind: kind, label: lang);

Uint8List _list(int film, String lang, {int n = 40, CaptionListKind kind = CaptionListKind.subtitles}) => CaptionList(
      lang: lang,
      kind: kind,
      film: film,
      cues: [
        for (var i = 0; i < n; i++)
          PhoneCue(
              startMs: i * 2000,
              endMs: i * 2000 + 1500,
              line1: 'line $i',
              kind: kind == CaptionListKind.ad ? CueKind.description : CueKind.dialogue,
              speaker: i.isEven ? 'ANNA' : ''),
      ],
    ).encode();

CaptionUploadable _up(int film, String lang, Uint8List b, {CaptionListKind kind = CaptionListKind.subtitles}) => CaptionUploadable(
    WantedCaption(film: film, lang: lang, kind: kind, hash: captionHashHex(captionListHash(b)), label: lang, key: '$film/$lang/${kind.name}'), b);

Future<void> _report(KitClient c, Map<String, String> f) async {
  final a = await c.action('now_playing', f);
  expect(a.ok, isTrue, reason: '${a.error} ${a.message}');
}

const _multi = 7, _fireflies = 8;

const _fixtures = 'test/fixtures/p12h';
final _rules18 = TrackRules.load('$_fixtures/rules_1_8.json');

Future<ShowItem> _labFilm() async {
  final fix = jsonDecode(File('$_fixtures/lab_film_16ch.json').readAsStringSync()) as Map<String, Object?>;
  final res = await Recogniser(_rules18)
      .recognise('D:/films/lab_film_16ch.mkv', ProbeInfo.fromFfprobe(fix['ffprobe']! as Map<String, Object?>), sidecars: false);
  final p = buildProposal('D:/films/lab_film_16ch.mkv', res, _rules18, channels: 16);
  final ch = filmTracksChanges({'id': 'lab', 'film': 'D:/films/lab_film_16ch.mkv'}, FilmTracksChoice.sureParts(p, rules: _rules18));
  return ShowItem(id: 'lab', film: 'D:/films/lab_film_16ch.mkv', title: 'Lab', extra: {'film_tracks': ch['film_tracks']});
}

void main() {
  group('the session plan (0.51.0)', () {
    // the multilang film (7) ended; its 3 lists are on the hub
    final stored = [_s(1, _multi, 'ell', 'a'), _s(2, _multi, 'ell', 'b', kind: 'sdh'), _s(3, _multi, 'eng', 'c')];

    test('another film armed or selected between films: its lists go into free sessions, the last film\'s stay', () {
      final ops = planCaptionSync(stored, [_w(_fireflies, 'ell', 'x'), _w(_fireflies, 'eng', 'y')],
          own: {_multi, _fireflies}, keep: {_multi}, removeUnwanted: false);
      expect(ops.map((o) => '$o'), ['upload 4 8/ell/subtitles', 'upload 5 8/eng/subtitles'], reason: 'no delete: film 7 may be replayed');
    });

    test('the 0.50.0 case: item 1 selected (its lists up), GO on item 2: item 2\'s lists come, nothing is removed between films', () {
      final ops = planCaptionSync(stored, [_w(_fireflies, 'ell', 'x')], own: {_multi, _fireflies}, removeUnwanted: false);
      expect(ops.map((o) => '$o'), ['upload 4 8/ell/subtitles']);
    });

    test('a replay of film 7 after film 8 was armed: its kept lists are already there, nothing to do', () {
      final now = [...stored, _s(4, _fireflies, 'ell', 'x')];
      expect(planCaptionSync(now, [_w(_multi, 'ell', 'a'), _w(_multi, 'ell', 'b', kind: 'sdh'), _w(_multi, 'eng', 'c')],
              own: {_multi, _fireflies}, keep: {_multi}, removeUnwanted: false),
          isEmpty);
    });

    test('film 8 really plays: film 7\'s lists go then (and only then)', () {
      final now = [...stored, _s(4, _fireflies, 'ell', 'x')];
      final ops = planCaptionSync(now, [_w(_fireflies, 'ell', 'x')], playingFilm: _fireflies, own: {_multi, _fireflies}, keep: {_fireflies});
      expect(ops.map((o) => '$o'), ['delete 1', 'delete 2', 'delete 3']);
    });

    test('another program\'s sessions are never replaced or removed; a free number is taken around them', () {
      final now = [_s(1, 999, 'ell', 'q'), _s(2, 0, 'ell', '0', kind: 'live'), _s(3, _multi, 'ell', 'old')];
      final ops = planCaptionSync(now, [_w(_multi, 'ell', 'new'), _w(_multi, 'eng', 'e')], own: {_multi});
      expect(ops.map((o) => '$o'), ['upload 3 7/ell/subtitles', 'upload 4 7/eng/subtitles']);
      final full = [for (var n = 1; n <= 8; n++) _s(n, 900 + n, 'ell', 'h$n')];
      expect(planCaptionSync(full, [_w(_multi, 'ell', 'a')], own: {_multi}), isEmpty, reason: 'every session is another program\'s');
    });

    test('a full hub between films: a film not wanted gives room first, the kept film last', () {
      final full = [
        for (var n = 1; n <= 4; n++) _s(n, _multi, 'l${'abcd'[n - 1]}x', 'k$n'),
        for (var n = 5; n <= 8; n++) _s(n, 5, 'l${'efgh'[n - 5]}x', 'o$n'),
      ];
      final ops = planCaptionSync(full, [_w(_fireflies, 'ell', 'x')], own: {_multi, _fireflies, 5}, keep: {_multi}, removeUnwanted: false);
      expect(ops.map((o) => '$o'), ['upload 5 8/ell/subtitles']);
    });

    test('an AD script goes only to a hub whose kinds have ad', () {
      expect(const HubCaptionsInfo(accepts: true).takes(CaptionListKind.ad), isFalse, reason: 'no kinds: an older hub');
      expect(HubCaptionsInfo.fromJson({'accepts': true, 'kinds': ['subtitles', 'sdh']})!.takes(CaptionListKind.ad), isFalse);
      expect(HubCaptionsInfo.fromJson({'accepts': true, 'kinds': ['subtitles', 'sdh', 'ad']})!.takes(CaptionListKind.ad), isTrue);
      expect(const HubCaptionsInfo(accepts: true).takes(CaptionListKind.sdh), isTrue);
    });

    test('an ad list: description cues pass the hub\'s checks; a description in a subtitles list does not', () {
      final ad = _list(_multi, 'ell', kind: CaptionListKind.ad);
      expect(checkCaptionList(ad).ok, isTrue);
      expect(CaptionList.decode(ad).cues.first.kind, CueKind.description);
      expect(
          () => CaptionList(lang: 'ell', kind: CaptionListKind.subtitles, film: 7, cues: const [
                PhoneCue(startMs: 0, endMs: 1000, line1: 'x', kind: CueKind.description),
              ]).encode(),
          throwsArgumentError);
    });

    test('an AD script choice makes an ad list with speakers kept', () async {
      final dir = Directory.systemTemp.createTempSync('p17ad');
      try {
        final f = File('${dir.path}/Film_2026.ell.ad.srt')
          ..writeAsStringSync('1\n00:00:01,000 --> 00:00:03,000\nA woman walks to the sea.\n\n2\n00:00:05,000 --> 00:00:07,000\nANNA: Wait!\n');
        final p = await prepareCaption(CaptionChoice(source: 'file', file: f.path, lang: 'ell', kind: 'ad', label: 'Ελληνικά AD'), film: 7, filmPath: 'x.mkv');
        expect(p.ready, isTrue, reason: p.error);
        expect(p.list!.kind, CaptionListKind.ad);
        expect([for (final q in p.list!.cues) q.kind], [CueKind.description, CueKind.description]);
        expect(p.list!.cues[1].speaker, 'ANNA');
      } finally {
        dir.deleteSync(recursive: true);
      }
    });
  });

  group('the hub\'s rule while the player prepares (api_sim --captions)', () {
    final skip = () {
      final s = apiSimSkip();
      if (s != false) return s;
      final help = Process.runSync(apiSimPython()!, [apiSimPath()!, '--help']);
      return '${help.stdout}'.contains('--captions') ? false : 'api_sim has no --captions';
    }();

    test('replay after the end: film 8 armed refuses film 8\'s lists; between films (the held report) they go; film 7\'s stay; '
        'another client\'s list survives', () async {
      final sim = await ApiSim.start(['--lan-open', '--captions']);
      final c = KitClient(sim.base, timeout: const Duration(seconds: 5));
      final logs = <(String, Map<String, Object?>)>[];
      try {
        final m1 = _list(_multi, 'ell'), m2 = _list(_multi, 'eng');
        var r = await syncCaptions(c, [_up(_multi, 'ell', m1), _up(_multi, 'eng', m2)], own: {_multi, _fireflies});
        expect(r.uploaded.values, [1, 2]);
        // another program (bench's check client) has its own list in session 3
        final other = _list(4242, 'fra');
        expect((await uploadCaptionList(c, other, session: 3, label: 'test')).ok, isTrue);
        // film 7 ended; the player arms film 8 (report armed, no countdown): its lists are refused by the hub's rule
        var report = NowPlayingReport(state: 'armed', itemId: 's', title: 'Fireflies', item: 2, items: 2, film: _fireflies);
        final np = NowPlayingReporter(client: c, current: () => report, online: () => true, log: (t, d) => logs.add((t, d)));
        np.start();
        await Future<void>.delayed(const Duration(milliseconds: 600));
        final s1 = _list(_fireflies, 'ell');
        r = await syncCaptions(c, [_up(_fireflies, 'ell', s1)], own: {_multi, _fireflies}, keep: {_multi}, removeUnwanted: false);
        expect(r.filmPlaying, isTrue, reason: 'armed under 10 s: FILM_PLAYING');
        // before the start the player holds the report between films: the lists go, nothing else is removed
        expect(await np.holdBetweenFilms(), isTrue);
        r = await syncCaptions(c, [_up(_fireflies, 'ell', s1)], own: {_multi, _fireflies}, keep: {_multi}, removeUnwanted: false);
        expect([r.uploaded.values.toList(), r.deleted, r.filmPlaying], [[4], <int>[], false], reason: jsonEncode(r.toJson()));
        expect([for (final s in r.others) s.session], [3]);
        np.releaseBetween();
        // we replay film 7 instead (PLAY NOW): held again, film 7's lists are still there
        report = const NowPlayingReport(state: 'armed', itemId: 's', title: 'Fireflies', item: 2, items: 2, film: _fireflies);
        expect(await np.holdBetweenFilms(), isTrue);
        r = await syncCaptions(c, [_up(_multi, 'ell', m1), _up(_multi, 'eng', m2)], own: {_multi, _fireflies}, keep: {_multi}, removeUnwanted: false);
        expect([r.uploaded, r.deleted], [<String, int>{}, <int>[]], reason: 'kept for the replay');
        expect(r.sessions, {'7/ell/subtitles': 1, '7/eng/subtitles': 2});
        np.releaseBetween();
        // film 7 really plays: film 8's list goes, never the other program's
        report = const NowPlayingReport(state: 'playing', itemId: 'm', title: 'Multi', item: 1, items: 2, film: _multi, positionMs: 1000);
        await Future<void>.delayed(const Duration(milliseconds: 700));
        r = await syncCaptions(c, [_up(_multi, 'ell', m1), _up(_multi, 'eng', m2)],
            playingFilm: _multi, own: {_multi, _fireflies}, keep: {_multi}, removeUnwanted: true);
        expect(r.deleted, [4]);
        final st = HubCaptions.fromJson((await c.status())['captions'])!;
        expect(st.sessions.map((s) => s.session), [1, 2, 3], reason: 'the other client\'s list survives');
        await np.stop();
        // the other client deletes the player's lists: the next round brings them back
        report = const NowPlayingReport(state: 'stopped');
        await _report(c, {'state': 'stopped'});
        expect((await deleteCaptionSession(c, 1)).ok, isTrue);
        r = await syncCaptions(c, [_up(_multi, 'ell', m1), _up(_multi, 'eng', m2)], own: {_multi, _fireflies}, keep: {_multi}, removeUnwanted: false);
        expect(r.uploaded, {'7/ell/subtitles': 1});
      } finally {
        c.close();
        await sim.stop();
      }
    }, skip: skip, timeout: const Timeout(Duration(seconds: 60)));
  });

  group('the plan before the start (api_sim --plan --mono16)', () {
    test('prepareFor applies the film plan at once (no quiet time, no selection wait); then hasPlanFor; the load does not apply it again',
        () async {
      final sim = await ApiSim.start(['--direct', '--no-pin', '--scenario', 'idle', '--plan', '--load', '--mono16']);
      final client = KitClient(sim.base);
      final logs = <(String, Map<String, Object?>)>[];
      final control = KitControl(client, log: (t, d) => logs.add((t, d)));
      try {
        final show = Show(audio: const AudioConfig(channels: 16), items: [await _labFilm()]);
        final namer = BroadcastNamer(
            control: () => control, report: (m, {required ok}) {}, log: (t, d) => logs.add((t, d)), planOf: (show, kit) => planSettingsOf(show, kit.hub));
        await sim.until(client, (h) => !pushRunning(h));
        Future<KitView> view() async =>
            KitView(configured: true, url: sim.base, online: true, profiles: true, hub: await sim.status(client), state: 'on_air', onAir: true);
        final item = show.items.single;
        expect(namer.hasPlanFor(item, await view(), show: show), isFalse);
        final r = await namer.prepareFor(item, await view(), show: show, deadline: DateTime.now().add(const Duration(seconds: 15)));
        expect(r?.kind, NamesResultKind.applied, reason: '${r?.why?.en} $logs');
        expect([for (final (t, d) in logs) if (t == 'film_names_apply') d['before_start']], [true]);
        await sim.until(client, (h) => h.plan!.streams == 8 && !pushRunning(h));
        expect(namer.hasPlanFor(item, await view(), show: show), isTrue);
        // the film then loads and plays: the namer counts it as done
        final st = PlayerState(
            engine: const EngineStatus(EngineHealth.ready),
            show: show,
            lead: const LeadInfo(leadMs: 0, tMs: 0, tFromHub: false, lagMs: 0),
            output: Output.film,
            itemIndex: 0,
            paused: true);
        namer.onState(st, await view(), show: show);
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(namer.busy, isFalse);
        expect([for (final (t, _) in logs) if (t == 'film_names_apply') t], hasLength(1));
      } finally {
        client.close();
        await control.dispose();
        await sim.stop();
      }
    }, skip: apiSimSkip(), timeout: const Timeout(Duration(seconds: 90)));
  });
}
