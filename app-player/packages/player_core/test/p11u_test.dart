// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// P11u (0.29.0, our findings on 0.28.0 of 2026-10-06): (1) a film read with two or more sure
/// versions plays each on its own broadcast by itself (the sure parts, `play_by: auto`), so its names
/// follow between films (U16); a film with one version keeps one track; the operator's own way is
/// kept; (2) the cinema downmix of 5.1 and 7.1 versions (standard, dialogue boost; the LFE left out, a
/// limiter after it), in the live graph and the record. The levels in mpv's output:
/// integration/downmix_mpv_test.dart.
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'tracks_support.dart';

final _rules = TrackRules.load('test/fixtures/tracks/rules.json');

Map<String, Object?> _fix(String name) => jsonDecode(File('test/fixtures/tracks/$name').readAsStringSync()) as Map<String, Object?>;

Future<FilmRecognition> _rec(String film) => recogniseFixture(_rules, _fix('$film.json'));

/// A film of [streams] (tags, flags, channels), as ffprobe would give it.
Future<FilmRecognition> _film(List<(Map<String, String>, List<String>, int)> streams) => Recogniser(_rules).recognise(
    'n.mkv',
    ProbeInfo(formatName: 'matroska,webm', duration: '60', streams: [
      for (final (i, (tags, flags, ch)) in streams.indexed)
        ProbeStream(
            index: i, type: 'audio', codec: 'eac3', channels: ch, layout: ch == 6 ? '5.1(side)' : (ch == 8 ? '7.1' : 'stereo'), sampleRate: 48000, tags: tags, flags: flags),
    ]),
    sidecars: false);

/// The item of a show with [film_tracks] (the film's size 1).
ShowItem _item(Map<String, Object?> changes) => ShowItem(id: 'f', film: 'n.mkv', extra: {'film_tracks': changes['film_tracks']});

void main() {
  group('the downmix filters', () {
    test('standard and dialogue boost for 5.1 and 7.1, by channel index; nothing for other counts', () {
      expect(downmixPan(6, 'standard'), 'pan=stereo|c0=c0+0.7071*c2+0.7071*c4|c1=c1+0.7071*c2+0.7071*c5');
      expect(downmixPan(6, 'dialogue'), 'pan=stereo|c0=0.7071*c0+c2+0.5*c4|c1=0.7071*c1+c2+0.5*c5');
      expect(downmixPan(8, 'standard'), 'pan=stereo|c0=c0+0.7071*c2+0.7071*c4+0.7071*c6|c1=c1+0.7071*c2+0.7071*c5+0.7071*c7');
      expect(downmixPan(8, 'dialogue'), 'pan=stereo|c0=0.7071*c0+c2+0.5*c4+0.5*c6|c1=0.7071*c1+c2+0.5*c5+0.5*c7');
      for (final n in [1, 2, 4, 5, 7, null]) {
        expect(downmixPan(n, 'standard'), isNull, reason: '$n channels');
      }
      expect(downmixPan(6, 'standard'), isNot(contains('c3')), reason: 'the LFE left out');
      expect(downmixLimiter, startsWith('alimiter=limit=0.8913:'));
    });

    test("makePlan downmixes 5.1 as tracks.py's make_plan does (media/wavpack-16); so does the live plan", () async {
      final res = await _rec('c1_commercial.mkv');
      final bare = makePlan(res, _rules, channels: 8, fillMissing: true);
      expect([for (final v in bare.versions) v.downmix], everyElement('standard'));
      expect(bare.live!.lavfiComplex, contains('aformat=sample_fmts=fltp,${downmixPan(6, 'standard')},$downmixLimiter'));
      // the operator's choice by position (tracks.py --downmix EL=dialogue)
      final el = makePlan(res, _rules, channels: 8, fillMissing: true, downmix: {1: 'dialogue', 0: 'loud'});
      expect([for (final v in el.versions) v.downmix], ['standard', 'dialogue', 'standard', 'standard']);
      final pos = [for (final v in bare.versions.take(4)) v.filled ? null : v.track];
      final live = livePlan(res, _rules, channels: 8, hall: 'ell', choice: pos);
      final g = live.live!.lavfiComplex;
      expect(g, contains('aformat=sample_fmts=fltp,${downmixPan(6, 'standard')},$downmixLimiter'));
      expect(g, isNot(contains('channel_layouts=stereo')), reason: "no implicit downmix left (ffmpeg's, without a limiter)");
      expect(live.versions.first.toJson()['downmix'], 'standard');
      expect(bare.versions.first.toJson()['downmix'], 'standard', reason: "tracks.py's JSON has it too");
    });

    test('stereo versions have none; a voice stem over a 5.1 original: the original downmixed under it', () async {
      final res = await _rec('v1_three.mkv');
      final plan = livePlan(res, _rules, channels: 8, hall: 'ell', choice: [res.audio[0], res.audio[1], null, null]);
      expect(plan.versions.every((v) => v.downmix == null), isTrue);
      expect(plan.live!.lavfiComplex, isNot(contains('alimiter=limit=0.8913')));
      // a cinema track (5.1 + HI on 7 + VI-N on 8): its 5.1 is the original (a pick of 6 channels), the VI-N mixed over it
      final cin = await _rec('v4_cinema_pcm.mkv');
      final orig = cin.audio.firstWhere((t) => t.role == 'original');
      final vin = cin.audio.firstWhere((t) => t.stem);
      expect(orig.pick, mainPick);
      final sp = livePlan(cin, _rules, channels: 8, hall: 'ell', choice: [orig, null, vin, null]);
      expect(sp.versions.first.downmix, 'standard');
      expect(sp.live!.lavfiComplex, contains('$mainPick,aformat=sample_fmts=fltp,${downmixPan(6, 'standard')},$downmixLimiter'));
      final ad = sp.versions[2];
      expect(ad.bed, isNotNull);
      expect(ad.downmix, 'standard');
      expect(sp.live!.lavfiComplex, contains('aformat=sample_fmts=fltp,${downmixPan(6, 'standard')},$downmixLimiter,aresample=48000[sm'));
    });

    test('the default: the dialogue boost for a hard-of-hearing version, standard for the others; a choice by track wins', () async {
      final res = await _film([
        ({'language': 'eng', 'title': 'English 5.1'}, ['default', 'original'], 6),
        ({'language': 'eng', 'title': 'English 5.1 for the hard of hearing'}, ['hearing_impaired'], 6),
      ]);
      expect(res.audio[1].role, 'hoh');
      expect((defaultDownmix(res.audio[0]), defaultDownmix(res.audio[1]), defaultDownmix(null)), ('standard', 'dialogue', 'standard'));
      var plan = livePlan(res, _rules, channels: 8, hall: 'ell', choice: [res.audio[0], res.audio[1], null, null]);
      expect([for (final v in plan.versions) v.downmix], ['standard', 'dialogue', 'standard', 'standard']);
      plan = livePlan(res, _rules, channels: 8, hall: 'ell', choice: [res.audio[0], res.audio[1], null, null], downmix: {
        res.audio[0].key: 'dialogue',
        res.audio[1].key: 'standard',
      });
      expect([for (final v in plan.versions) v.downmix], ['dialogue', 'standard', 'dialogue', 'dialogue'], reason: 'the original again follows its track');
      expect(plan.live!.lavfiComplex, contains(downmixPan(6, 'dialogue')));
    });
  });

  group('two or more sure versions play live by themselves (we: names that follow the film)', () {
    test("a film like our (c1: PT-BR 5.1 dub, English 5.1 original): added, it plays live, its names ready", () async {
      final res = await _rec('c1_commercial.mkv');
      final p = buildProposal('D:/films/c1.mkv', res, _rules, channels: 8);
      expect(p.isMaster, isFalse);
      final plan = sureLivePlan(p, _rules);
      expect(plan, isNotNull, reason: '${p.broadcasts.map((b) => '${b.slot} ${b.status}').toList()} ${p.conflicts}');
      final choice = FilmTracksChoice.sureParts(p, rules: _rules);
      expect((choice.play, choice.playBy, choice.confirmed), (SoundWay.live, 'auto', false));
      final ch = filmTracksChanges({'id': 'f', 'film': 'n.mkv'}, choice, size: 1);
      final rec = FilmTracksRecord.fromJson(ch['film_tracks'])!;
      expect((rec.confirmed, rec.play, rec.playBy, rec.liveAuto, rec.playChosen, rec.playsLive), (false, SoundWay.live, 'auto', true, false, true));
      expect((ch['film_tracks']! as Map)['play_by'], 'auto');
      // its versions are sure ('ok'), not the operator's; each 5.1 version with its downmix
      final own = [for (final b in rec.broadcasts) if (b['status'] != 'missing') b];
      expect(own.length, 2);
      expect(own.every((b) => b['status'] == 'ok' && b['downmix'] == 'standard'), isTrue, reason: '$own');
      expect(rec.downmixByTrack.values.toSet(), {'standard'});
      // the engine plays it, and its names go to the hub between films (U16)
      final it = _item(ch);
      final la = liveAudioOf(it, cardChannels: 8, fileSize: 1);
      expect((la.why, la.live?.graph), (null, plan!.live!.lavfiComplex));
      expect(soundWayOf(it, cardChannels: 8, fileSize: 1), SoundWay.live);
      final names = filmNamesOf(it, fileSize: 1);
      expect(names.ready, isTrue, reason: '${names.why?.en}');
      expect(names.slots.length, 4);
      expect({for (final s in names.slots) s.name}.length, 4, reason: 'unique names: ${names.slots.map((s) => s.name).toList()}');
      expect(names.slots.where((s) => s.own).map((s) => s.lang).toSet(), {'eng', 'por'});
    });

    test('t1 (six tagged versions): the sure ones on the four broadcasts', () async {
      final res = await _rec('t1_full_tags.mkv');
      final p = buildProposal('D:/films/t1.mkv', res, _rules, channels: 8);
      final plan = sureLivePlan(p, _rules);
      expect(plan, isNotNull);
      final decided = [for (final b in p.broadcasts) if (b.decided) b.stream];
      expect([for (final v in plan!.versions) if (!v.filled) v.track!.stream], decided);
      expect(liveAudioFromPlan(plan)!.versions, decided.toSet().length);
      final rec = FilmTracksRecord.fromJson(filmTracksChanges({'id': 't'}, FilmTracksChoice.sureParts(p, rules: _rules), size: 1)['film_tracks'])!;
      expect(rec.liveAuto, isTrue);
    });

    test('one version of its own, a conflict, a master, or no rules: one track as before', () async {
      final one = await _film([({'language': 'eng', 'title': 'English'}, ['default', 'original'], 6)]);
      var p = buildProposal('n.mkv', one, _rules, channels: 8);
      expect(sureLivePlan(p, _rules), isNull, reason: 'a single version keeps playing one track');
      var c = FilmTracksChoice.sureParts(p, rules: _rules);
      expect((c.play, c.playBy), (null, null));
      final ch = filmTracksChanges({'id': 'f', 'film': 'n.mkv'}, c, size: 1);
      expect(FilmTracksRecord.fromJson(ch['film_tracks'])!.playsLive, isFalse);
      // 0.38.0 (P12e): the single English version names the first broadcast; 0.41.0 (P12h): it plays there only
      final named = filmNamesOf(_item(ch), fileSize: 1);
      expect(named.ready, isTrue);
      expect(named.slots.first.lang, 'eng');
      expect(named.slots.first.name, contains('EN'));
      expect((named.slots[1].name, named.slots[1].silent), ('', true));

      final conflicting = await _rec('t6_conflicting.mkv');
      p = buildProposal('t6.mkv', conflicting, _rules, channels: 8);
      expect(p.conflicts, isNotEmpty);
      expect(sureLivePlan(p, _rules), isNull, reason: 'never with a conflict');

      final res = await _rec('c1_commercial.mkv');
      p = buildProposal('c1.mkv', res, _rules, channels: 8);
      c = FilmTracksChoice.sureParts(p);
      expect(c.play, isNull, reason: 'no rules: nothing planned');
    });

    test("a probable version is never placed: its broadcast carries the original again; the operator's downmix and gains kept", () async {
      final res = await _rec('c1_commercial.mkv');
      final p = buildProposal('c1.mkv', res, _rules, channels: 8);
      // the record before: the dub with the dialogue boost, measured, gains off
      final prev = FilmTracksRecord.fromJson({
        'confirmed': true,
        'read_by': 'ffprobe',
        'broadcasts': [
          for (final b in p.broadcasts)
            if (b.stream != null) {'slot': b.slot, 'stream': b.stream, 'status': 'operator', 'downmix': b.role == 'dub' ? 'dialogue' : 'standard'},
        ],
        'play': 'track',
        'gains': false,
      })!;
      expect(prev.playChosen, isFalse, reason: 'an older record: the way never picked by hand');
      final c = FilmTracksChoice.sureParts(p, rules: _rules, prev: prev);
      expect(c.gains, isFalse);
      final dub = c.livePlan!.versions.firstWhere((v) => v.track?.role == 'dub');
      expect(dub.downmix, 'dialogue');
      for (final v in c.livePlan!.versions) {
        if (v.filled) continue;
        final b = p.broadcasts.firstWhere((b) => b.stream == v.track!.stream && b.channel == v.track!.channel);
        expect(b.decided, isTrue, reason: '${v.slot}: only sure versions placed');
      }
    });

    test("our record of 0.28.0 (confirmed, one track, never picked) moves to live when the show opens; his subtitle stays", () async {
      final res = await _rec('c1_commercial.mkv');
      final p = buildProposal('c1.mkv', res, _rules, channels: 8);
      // as his log of 2026-10-06 12:48 has it (show_edit of item 0)
      final his = {
        'confirmed': true,
        'read_by': 'ffprobe',
        'rules': '1.4 (2026-10-06)',
        'master': false,
        'size': 1,
        'film_language': 'eng',
        'hall_language': 'ell',
        'broadcasts': [
          {'slot': 'INT', 'usb': [1], 'role': 'original', 'language': 'eng', 'stream': 1, 'status': 'operator', 'how': 'ok', 'name': 'English'},
          {'slot': 'PT', 'usb': [2], 'role': 'dub', 'language': 'por', 'stream': 0, 'status': 'ok', 'how': 'ok', 'name': 'Cinema PT-BR'},
          {'slot': 'AD', 'usb': [3], 'status': 'missing', 'name': 'Cinema AD'},
          {'slot': 'KIDS', 'usb': [4], 'status': 'missing', 'name': 'Cinema KIDS'},
        ],
        'subtitle': {'choice': 'full', 'language': 'ell', 'source': 'file', 'track': '0.srt', 'how': 'proposal'},
        'play': 'track',
      };
      final item = {'id': '0', 'film': 'c1.mkv', 'subtitles': ['0.srt'], 'sub_bottom': {'file': 0, 'delay_s': 0.0, 'on': true}, 'film_tracks': his};
      final before = ShowItem(id: '0', film: 'c1.mkv', extra: {'film_tracks': his});
      // his finding (the names stayed Cinema INT ...): 0.38.0 names the first broadcast after the track that plays
      // (aid 1: the PT-BR dub); 0.41.0 (P12h): it plays there only, the others carry nothing
      final b = filmNamesOf(before, fileSize: 1);
      expect(b.ready, isTrue);
      expect([for (final s in b.slots) s.name], ['Cinema PT-BR', '', '', '']);
      expect([for (final s in b.slots) s.silent], [false, true, true, true]);
      expect(b.slots.first.lang, 'por');
      final c = sureLiveUpgrade(p, FilmTracksRecord.fromJson(his)!, _rules);
      expect(c, isNotNull);
      final ch = filmTracksChanges(item, c!, size: 1);
      expect(ch.keys.toSet(), {'film_tracks'}, reason: 'the subtitle and the aid untouched');
      final rec = FilmTracksRecord.fromJson(ch['film_tracks'])!;
      expect((rec.confirmed, rec.play, rec.playBy, rec.playsLive), (true, SoundWay.live, 'auto', true));
      expect(rec.subtitle, his['subtitle']);
      final after = ShowItem(id: '0', film: 'c1.mkv', extra: {'film_tracks': ch['film_tracks']});
      expect(liveAudioOf(after, cardChannels: 8, fileSize: 1).live, isNotNull);
      final names = filmNamesOf(after, fileSize: 1);
      expect(names.ready, isTrue, reason: 'now they follow the film');
      expect(names.slots.where((s) => s.own).map((s) => s.lang).toSet(), {'eng', 'por'});
      // picked by hand, already live, or a master: left alone
      expect(sureLiveUpgrade(p, FilmTracksRecord.fromJson({...his, 'play_by': 'operator'})!, _rules), isNull);
      expect(sureLiveUpgrade(p, rec, _rules), isNull);
      expect(sureLiveUpgrade(p, FilmTracksRecord.fromJson({...his, 'master': true})!, _rules), isNull);
    });

    test('the operator picked one track: playChosen, kept (play_by operator written only by a pick)', () {
      final rec = FilmTracksRecord.fromJson({'confirmed': true, 'read_by': 'ffprobe', 'play': 'track', 'play_by': 'operator'})!;
      expect((rec.playChosen, rec.liveAuto), (true, false));
      expect(rec.toJson()['play_by'], 'operator');
      final old = FilmTracksRecord.fromJson({'confirmed': true, 'read_by': 'ffprobe', 'play': 'track'})!;
      expect((old.playChosen, old.toJson().containsKey('play_by')), (false, false));
    });

    test('an unconfirmed record not made by the player plays one track (as before), with its reason', () async {
      final res = await _rec('c1_commercial.mkv');
      final p = buildProposal('c1.mkv', res, _rules, channels: 8);
      final plan = sureLivePlan(p, _rules)!;
      final ch = filmTracksChanges({'id': 'f'}, FilmTracksChoice(proposal: p, confirmed: false, play: SoundWay.live, livePlan: plan), size: 1);
      final it = _item(ch);
      expect(liveAudioOf(it, cardChannels: 8, fileSize: 1).why!.code, 'live.why.unconfirmed');
      expect(filmNamesOf(it, fileSize: 1).ready, isFalse);
    });
  });
}
