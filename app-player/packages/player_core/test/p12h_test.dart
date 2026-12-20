// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.41.0 (P12h): the plan Inclusia gets describes what mpv plays (a request of 2026-10-09, our Lab
/// test with lab_film_16ch.mkv not confirmed: a mono track 1 on FC = USB 3 while the names put version 1 on USB 1),
/// up to 16 versions per film (rules 1.8's other.max 14, the card's channels; four on Auracast as Inclusia has),
/// and the one-track mapping ([oneTrackGraph]). The films' ffprobe answers are fixtures/p12h (made from
/// C:\tools\labfilm\lab_film_16ch.mkv and a local folder a black picture and
/// 16 mono FLAC tracks in 16 languages, English first and default).
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'tracks_support.dart';

const _fixtures = 'test/fixtures/p12h';

/// media's rules 1.8 (media/lab-film, queued for merge): `other.max` 14.
final _rules18 = TrackRules.load('$_fixtures/rules_1_8.json');

Map<String, Object?> _fix(String name) => jsonDecode(File('$_fixtures/$name.json').readAsStringSync()) as Map<String, Object?>;

Future<FilmRecognition> _read(String name, TrackRules rules) async {
  final fix = _fix(name);
  return Recogniser(rules).recognise('D:/films/$name.mkv', ProbeInfo.fromFfprobe(fix['ffprobe']! as Map<String, Object?>), sidecars: false);
}

/// (0.54.0, P24: the 16-channel card's layout here is the 0.53 one, sixteen mono versions, as these films' records are
/// made for: `hall_line_out.pair` none; the hall's own pair is p24_hall_pair_test's)
Show _show(int channels, {List<ShowItem> items = const [], String? layout}) => Show(
      title: 'p12h',
      audio: AudioConfig(output: AudioOutput.none, channels: channels),
      items: items,
      extra: {
        usbLayoutKey: ?layout,
        if (channels == 16) 'hall_line_out': {'pair': 'none'},
      },
    );

/// The item as the player keeps it after reading the film by itself (Check film on add: [FilmTracksChoice.sureParts],
/// not confirmed), or with [choice].
ShowItem _item(String name, FilmTracksProposal p, TrackRules rules, {FilmTracksChoice? choice, int aid = 1}) {
  final c = choice ?? FilmTracksChoice.sureParts(p, rules: rules);
  final ch = filmTracksChanges({'id': name, 'film': 'D:/films/$name.mkv'}, c);
  return ShowItem(id: name, film: 'D:/films/$name.mkv', title: name, aid: aid, extra: {'film_tracks': ch['film_tracks']});
}

/// What mpv puts on the card for [item] in [show] (0-based USB channels with the film's sound), as the engine
/// decides: the live mapping's graph (each version's place; `anullsrc` places are silent), else the one-track
/// mapping, else the track as it is, placed by the card's speaker layout (mpv 0.40.0, measured: a mono track on FC,
/// a stereo one on FL and FR).
Set<int> _sounding(ShowItem item, Show show, {required int trackChannels}) {
  final layout = usbLayoutOf(show);
  final pair = layout == 'pairs';
  final live = liveAudioOf(item, cardChannels: show.audio.channels, layout: layout).live;
  if (live != null) {
    final out = <int>{};
    for (final part in live.graph.split(';')) {
      final m = RegExp(r'\[a(\d+)\]$').firstMatch(part);
      if (m == null || part.startsWith('anullsrc')) continue;
      final k = int.parse(m[1]!);
      out.addAll(pair ? [2 * k, 2 * k + 1] : [k]);
    }
    return out;
  }
  if (needsOneTrackGraph(trackChannels: trackChannels, cardChannels: show.audio.channels)) {
    final g = oneTrackGraph(aid: item.aid, trackChannels: trackChannels, cardChannels: show.audio.channels, layout: layout);
    expect(g, endsWith(pair ? '|c0=c0|c1=c1[ao]' : '|c0=c0[ao]'));
    return pair ? {0, 1} : {0};
  }
  return switch (trackChannels) { 1 => {2}, 2 => {0, 1}, _ => {for (var c = 0; c < trackChannels; c++) c} };
}

/// The plan's promise: every broadcast and phone stream the names give the film's sound to has it on its USB
/// channel, and every broadcast said to carry nothing ("Not in this film") has none.
void _expectPlanIsPlayback(ShowItem item, Show show, {int trackChannels = 1}) {
  final f = filmNamesOf(item, show: show);
  final names = f.ready ? f.slots : f.planned;
  expect(names, isNotEmpty, reason: '${f.why?.en}');
  final sounding = _sounding(item, show, trackChannels: trackChannels);
  for (final s in names) {
    if (s.silent) {
      expect(sounding, isNot(contains(s.usbChannel)), reason: '${s.slot} on USB ${s.usbChannel + 1} is said to carry nothing; mpv plays $sounding');
    } else {
      expect(sounding, contains(s.usbChannel), reason: '${s.slot} "${s.name}" on USB ${s.usbChannel + 1}: mpv plays the film on $sounding');
    }
  }
}

void main() {
  final repo = repoRules();

  group('16 versions (rules 1.8, the card)', () {
    test("rules 1.8's priority list: the original, the hall's language and 14 others; 16 on the 16-channel card", () async {
      final vp = _rules18.versionPriority;
      final other = (vp['order']! as List).cast<Map<String, Object?>>().firstWhere((e) => e['id'] == 'other');
      expect((_rules18.version, other['max']), ('1.8 (2026-10-08)', 14));
      for (final name in ['music_16ch_langs', 'lab_film_16ch']) {
        final res = await _read(name, _rules18);
        // the music film's tracks are only probable: tracks.py places them on the phone-only streams once accepted
        // (the operator's Confirm, or -AcceptProposals); the Lab film's are sure
        final pl = makePlan(res, _rules18, channels: 16, auracastMost: hubBroadcastsMost, acceptProposals: true);
        expect(pl.usbLayout, 'mono16');
        expect(pl.versions.where((v) => v.use != null).length, 16, reason: name);
        if (name == 'lab_film_16ch') expect(makePlan(res, _rules18, channels: 16, auracastMost: hubBroadcastsMost).versions.where((v) => v.use != null).length, 16);
        expect([for (final v in pl.versions) v.auracast], [for (var i = 0; i < 16; i++) i < 4], reason: name);
        expect([for (final v in pl.versions) v.usbChannel], [for (var i = 1; i <= 16; i++) i]);
        // tracks.py's own plan (no cap) keeps the rules' eight Auracast places of mono16 (parity)
        expect(makePlan(res, _rules18, channels: 16).versions.where((v) => v.auracast).length, 8);
      }
    });

    test("the repo's rules: as many as its priority list allows, never more than the card", () async {
      final res = await _read('music_16ch_langs', repo);
      final other = (repo.versionPriority['order']! as List).cast<Map<String, Object?>>().firstWhere((e) => e['id'] == 'other');
      final want = 2 + (other['max']! as num).toInt();
      int placed(TrackRules r, int ch, [String? layout]) =>
          makePlan(res, r, channels: ch, layout: layout, auracastMost: hubBroadcastsMost, acceptProposals: true).versions.where((v) => v.use != null).length;
      expect(placed(repo, 16), want > 16 ? 16 : want);
      // the 8-channel card's mono8 carries eight; the pairs four
      expect((placed(_rules18, 8, 'mono8'), placed(_rules18, 8)), (8, 4));
    });

    test('the proposal on the 16-channel card: four broadcasts, twelve phone-only streams, the live plan of all 16', () async {
      final res = await _read('lab_film_16ch', _rules18);
      final p = buildProposal('D:/films/lab_film_16ch.mkv', res, _rules18, channels: 16);
      expect((p.usbLayout, p.broadcasts.length, p.phones.length), ('mono16', 4, 12));
      expect([for (final b in p.phones) b.usb.single], [for (var i = 5; i <= 16; i++) i]);
      final live = sureLivePlan(p, _rules18);
      expect(live, isNotNull);
      final la = liveAudioFromPlan(live!)!;
      expect((la.usbLayout, la.versions, la.audioChannels), ('mono16', 16, cardLayout(16)));
      expect(livePositions([for (var i = 0; i < p.broadcasts.length; i++) (track: null, auracast: true)], layout: 'mono16'), hasLength(4));
      expect(() => livePositions([for (var i = 0; i < 5; i++) (track: null, auracast: true)], layout: 'mono16'), throwsArgumentError);
    });

    test('a mono16 master of tracks.py (versions 1..8 on Auracast): versions 5..16 go to the phones', () async {
      final res = await _read('lab_film_16ch', _rules18);
      final pl = makePlan(res, _rules18, channels: 16); // tracks.py's plan: eight on Auracast
      final tj = {
        'schema': 'inclusia.film-tracks/1', 'channels': 16, 'usb_layout': 'mono16', 'ok': true, //
        'slots': [for (final v in pl.versions.take(4)) _slotJson(v)],
        'versions': [for (final v in pl.versions) _slotJson(v)],
      };
      final m = MasterTracks.fromJson(tj, path: 'D:/films/lab.tracks.json');
      final p = buildProposal('D:/films/lab_film_16ch.mkv', res, _rules18, master: m, channels: 16);
      expect(p.broadcasts.length, 4);
      expect([for (final b in p.phones) (b.n, b.auracast, b.phone)], [for (var n = 5; n <= 16; n++) (n, false, n - 4)]);
    });
  });

  group('the plan is what mpv plays (one source of truth)', () {
    for (final name in ['lab_film_16ch', 'music_16ch_langs']) {
      for (final (label, rules) in [('the repo rules', repo), ('rules 1.8', _rules18)]) {
        test('$name read by itself, not confirmed, on the 16-channel kit ($label)', () async {
          final res = await _read(name, rules);
          final show = _show(16);
          final p = buildProposal('D:/films/$name.mkv', res, rules, channels: 16);
          final item = _item(name, p, rules);
          expect(FilmTracksRecord.of(item)!.confirmed, isFalse);
          // the Lab film's sure versions play live (P11u); the music film's are only probable: one track until
          // the operator confirms; either way the names are the same plan
          expect(liveAudioOf(item, cardChannels: 16, layout: 'mono16').live != null, name == 'lab_film_16ch');
          _expectPlanIsPlayback(item, show);
        });
      }

      test('$name played as one track (the operator chose it): the track on broadcast 1, the others "Not in this film"', () async {
        final res = await _read(name, _rules18);
        final p = buildProposal('D:/films/$name.mkv', res, _rules18, channels: 16);
        final item = _item(name, p, _rules18, choice: FilmTracksChoice(proposal: p, confirmed: true, aid: 1, play: SoundWay.track, playBy: 'operator'));
        expect(liveAudioOf(item, cardChannels: 16, layout: 'mono16').live, isNull);
        final f = filmNamesOf(item, show: _show(16));
        expect(f.ready, isTrue, reason: '${f.why?.en}');
        expect([for (final s in f.slots) (s.usbChannel, s.silent)], [(0, false), (1, true), (2, true), (3, true)]);
        expect(f.slots.first.name, name == 'lab_film_16ch' ? 'Cinema EN' : isNotEmpty);
        _expectPlanIsPlayback(item, _show(16));
      });
    }

    test("a live record made for another card plays one track: its names follow (not the record's live plan)", () async {
      final res = await _read('lab_film_16ch', _rules18);
      final p = buildProposal('D:/films/lab_film_16ch.mkv', res, _rules18, channels: 16);
      final item = _item('lab_film_16ch', p, _rules18);
      // the same record in an 8-channel show: the engine plays one track ('live.why.card')
      final show8 = _show(8, layout: 'mono8');
      expect(liveAudioOf(item, cardChannels: 8, layout: 'mono8').why?.code, 'live.why.card');
      final f = filmNamesOf(item, show: show8);
      final names = f.ready ? f.slots : f.planned;
      expect(names.where((s) => !s.silent).map((s) => s.usbChannel), [0]);
      _expectPlanIsPlayback(item, show8);
    });

    test('the 8-channel card in pairs: a mono or stereo track on USB 1+2, a 7.1 track as it is', () async {
      final res = await _read('lab_film_16ch', _rules18);
      final p = buildProposal('D:/films/lab_film_16ch.mkv', res, _rules18, channels: 8);
      final item = _item('lab', p, _rules18, choice: FilmTracksChoice(proposal: p, confirmed: true, aid: 1, play: SoundWay.track, playBy: 'operator'));
      _expectPlanIsPlayback(item, _show(8));
      expect(needsOneTrackGraph(trackChannels: 8, cardChannels: 8), isFalse);
      expect(needsOneTrackGraph(trackChannels: null, cardChannels: 16), isFalse);
      expect(needsOneTrackGraph(trackChannels: 2, cardChannels: 4), isTrue);
    });

    test('the silent broadcasts: switched off between films (0.52.1); in show mode "Not in this film", their names and languages kept', () async {
      final res = await _read('lab_film_16ch', _rules18);
      final p = buildProposal('D:/films/lab_film_16ch.mkv', res, _rules18, channels: 16);
      final item = _item('lab', p, _rules18, choice: FilmTracksChoice(proposal: p, confirmed: true, aid: 1, play: SoundWay.track, playBy: 'operator'));
      final live = defaultMono16('Cinema');
      final x = namesChanges(live, filmNamesOf(item, show: _show(16)), hall: 'eng');
      final byB = {for (final c in x.changes) if (!c.phone) c.broadcast: c};
      expect(byB[1]!.name, 'Cinema EN');
      // 0.52.1 (P19, our card of 2026-11-03 "Switch empty channels off")
      for (final b in [2, 3, 4]) {
        expect((byB[b]!.enable, byB[b]!.name, byB[b]!.programInfo, byB[b]!.lang),
            (false, live.broadcasts[b - 1].name, live.broadcasts[b - 1].programInfo, live.broadcasts[b - 1].lang));
      }
      // show mode keeps every broadcast on air (ADR-0025 point 4): the words of 0.41.0, and the operator hears it
      final s = namesChanges(live, filmNamesOf(item, show: _show(16)), hall: 'eng', showMode: true, showPlan: true);
      final sb = {for (final c in s.changes) if (!c.phone) c.broadcast: c};
      for (final b in [2, 3, 4]) {
        expect((sb[b]!.enable, sb[b]!.name, sb[b]!.programInfo, sb[b]!.lang), (null, live.broadcasts[b - 1].name, 'Not in this film', live.broadcasts[b - 1].lang));
      }
      expect(s.onAir, hasLength(3));
    });
  });

  group('the one-track mapping', () {
    test('mono, stereo and 5.1 on the 16-, 8- and 4-channel cards', () {
      final l16 = cardLayout(16);
      expect(oneTrackGraph(aid: 1, trackChannels: 1, cardChannels: 16, layout: 'mono16'),
          '[aid1]aformat=sample_fmts=fltp:channel_layouts=mono,aresample=48000,pan=$l16|c0=c0[ao]');
      expect(oneTrackGraph(aid: 3, trackChannels: 2, cardChannels: 8, layout: 'mono8'),
          '[aid3]aformat=sample_fmts=fltp:channel_layouts=stereo,pan=mono|c0=0.5*c0+0.5*c1,aresample=48000,pan=7.1|c0=c0[ao]');
      expect(oneTrackGraph(aid: 1, trackChannels: 1, cardChannels: 8, layout: 'pairs'),
          '[aid1]aformat=sample_fmts=fltp:channel_layouts=mono,pan=stereo|c0=c0|c1=c0,aresample=48000,pan=7.1|c0=c0|c1=c1[ao]');
      expect(oneTrackGraph(aid: 1, trackChannels: 6, cardChannels: 4, layout: 'mono4'),
          '[aid1]aformat=sample_fmts=fltp,${downmixPan(6, 'standard')},$downmixLimiter,pan=mono|c0=0.5*c0+0.5*c1,aresample=48000,pan=quad|c0=c0[ao]');
    });

    test("the selected track's channels from mpv's track list", () {
      final list = [
        {'id': 1, 'type': 'video'},
        {'id': 1, 'type': 'audio', 'demux-channel-count': 1},
        {'id': 2, 'type': 'audio', 'audio-channels': 6},
      ];
      expect((selectedAudioChannels(list, 1), selectedAudioChannels(list, 2), selectedAudioChannels(list, 3)), (1, 6, null));
      expect(selectedAudioChannels(null, 1), isNull);
    });
  });
}

Map<String, Object?> _slotJson(PlanSlot v) => {
      'slot': v.slot,
      'usb': v.usb,
      'n': v.n,
      'auracast': v.auracast,
      'phone': v.phone,
      'usb_channel': v.usbChannel,
      'status': v.status,
      'use': v.use == null ? null : {'input': v.use!.input, 'stream': v.use!.stream, 'how': v.use!.how},
      'track': v.track == null ? null : {'role': v.track!.role, 'language': v.track!.language, 'stream': v.track!.stream},
    };

