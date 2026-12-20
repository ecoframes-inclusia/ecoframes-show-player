// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// P11p (ADR-0019 point 4): a delivery file played without a master: the live plan from the
/// operator's versions (any version on any of the four broadcasts, the original again where a
/// broadcast has none), the gains that follow a version, the record in the show file, the names that
/// follow it (U16), and the engine that loads the graph and whose audio check accepts it.
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_mpv.dart';
import 'load_wait.dart';
import 'tracks_support.dart';

final _rules = TrackRules.load('test/fixtures/tracks/rules.json');

Map<String, Object?> _fix(String name) => jsonDecode(File('test/fixtures/tracks/$name.json').readAsStringSync()) as Map<String, Object?>;

Future<FilmRecognition> _rec(String name) => recogniseFixture(_rules, _fix(name));

/// The place of USB pair (or channel) [k] (0-based) in the graph and the aid that feeds it.
String _feed(String graph, String place) {
  final parts = graph.split(';');
  return parts.firstWhere((p) => p.contains('channel_layout=$place['), orElse: () => '');
}

void main() {
  group('the live plan: any version on any broadcast', () {
    test('three versions on the 8-channel card: the fourth broadcast carries the original again', () async {
      final res = await _rec('v1_three.mkv');
      final plan = livePlan(res, _rules, channels: 8, hall: 'ell', choice: [res.audio[0], res.audio[1], res.audio[2], null]);
      expect(plan.ok, isTrue);
      expect(plan.usbLayout, 'pairs');
      expect([for (final v in plan.versions) '${v.slot} ${v.usb} ${v.use?.how} ${v.sameAs}'], [
        'INT [1, 2] operator null',
        'EL [3, 4] operator null',
        'AD [5, 6] operator null',
        'KIDS [7, 8] filled from INT 1',
      ]);
      final g = plan.live!.lavfiComplex;
      expect(g, startsWith('[aid1]asplit=2'));
      expect(_feed(g, 'FC+LFE'), startsWith('[aid2]'));
      expect(_feed(g, 'BL+BR'), startsWith('[aid3]'));
      expect(_feed(g, 'BL+BR'), contains(compressor)); // the AD gets the gentle compressor
      expect(g, endsWith('amerge=inputs=4[ao]'));
      expect(plan.live!.gains, isFalse);
      expect(liveAudioFromPlan(plan)!.versions, 3);
      // the first broadcast must have a version
      final none = livePlan(res, _rules, channels: 8, hall: 'ell', choice: [null, res.audio[1], null, null]);
      expect(none.ok, isFalse);
      expect(none.live, isNull);
    });

    test('any version to any broadcast: French on 2, clear dialogue on 3, the AD on 4', () async {
      final res = await _rec('v2_nine.mkv');
      final a = res.audio;
      expect([for (final t in a) (t.role, t.language)].sublist(0, 7), [
        ('original', 'eng'), ('dub', 'ell'), ('ad', 'ell'), ('kids', 'ell'), ('hoh', 'ell'), ('easy', 'ell'), ('dub', 'fra'), //
      ]);
      final plan = livePlan(res, _rules, channels: 8, hall: 'ell', choice: [a[0], a[6], a[4], a[2]]);
      final g = plan.live!.lavfiComplex;
      expect(_feed(g, 'FL+FR'), startsWith('[aid1]'));
      expect(_feed(g, 'FC+LFE'), startsWith('[aid7]'));
      expect(_feed(g, 'BL+BR'), startsWith('[aid5]'));
      expect(_feed(g, 'SL+SR'), startsWith('[aid3]'));
      expect([for (final v in plan.versions) v.track!.language], ['eng', 'fra', 'ell', 'ell']);
      // the same track on two broadcasts is split, not read twice
      final twice = livePlan(res, _rules, channels: 8, hall: 'ell', choice: [a[0], a[0], a[2], null]);
      expect(twice.live!.lavfiComplex, startsWith('[aid1]asplit=3'));
    });

    test("a cinema track's VI-N on the AD broadcast is mixed over the original (ducking)", () async {
      final res = await _rec('v4_cinema_pcm.mkv');
      final a = res.audio;
      expect([for (final t in a) (t.role, t.channel)], [('original', null), ('hoh', 7), ('ad', 8)]);
      final plan = livePlan(res, _rules, channels: 8, hall: 'ell', choice: [a[0], a[1], a[2], null]);
      final ad = plan.versions[2];
      expect((ad.stemOver, ad.source!.pick, ad.bed!.pick), ('INT', 'pan=mono|c0=c7', mainPick));
      final g = plan.live!.lavfiComplex;
      expect(g, startsWith('[aid1]asplit=5')); // INT, HI, VI-N, its bed, KIDS: one stream
      expect(g, contains('sidechaincompress=threshold=0.0126:ratio=2:attack=50:release=800'));
      expect(_feed(g, 'FC+LFE'), contains('pan=mono|c0=c6,pan=stereo|c0=c0|c1=c0'));
    });

    test('the 4-channel card: mono versions in quad', () async {
      final res = await _rec('v1_three.mkv');
      final plan = livePlan(res, _rules, channels: 4, hall: 'ell', choice: [res.audio[0], res.audio[1], res.audio[2], null]);
      expect(plan.usbLayout, 'mono4');
      expect(plan.live!.audioChannels, 'quad');
      expect(plan.live!.lavfiComplex, contains('pan=mono|c0=0.5*c0+0.5*c1'));
      expect(plan.live!.lavfiComplex, endsWith('amerge=inputs=4[ao]'));
    });

    test('the measured loudness follows a version to another broadcast; gains off: none', () async {
      final fix = _fix('v1_three.mkv');
      final res = await recogniseFixture(_rules, fix);
      final a = res.audio;
      final log = (((fix['plans']! as Map)['mono8_fill']! as Map)['loudness_log']) as String;
      final measuredPlan = livePlan(res, _rules, channels: 8, hall: 'ell', choice: [a[0], a[1], a[2], null], gains: false);
      applyLoudnessLog(measuredPlan, _rules, log);
      final m = measuredByTrack(measuredPlan);
      expect(m.length, 3);
      final dubGain = measuredPlan.versions[1].gainDb!;
      expect((dubGain - 6.0).abs(), lessThanOrEqualTo(0.5)); // the dub is mixed 6 dB under the original
      // EL and AD swapped: the dub's gain goes with it to the AD broadcast
      final swapped = livePlan(res, _rules, channels: 8, hall: 'ell', choice: [a[0], a[2], a[1], null], measured: m);
      expect(swapped.versions[2].gainDb, dubGain);
      expect(swapped.versions[3].gainDb, 0.0); // the original again
      expect(swapped.live!.gains, isTrue);
      expect(_feed(swapped.live!.lavfiComplex, 'BL+BR'), contains('volume=${graphNumber(dubGain)}dB'));
      final off = livePlan(res, _rules, channels: 8, hall: 'ell', choice: [a[0], a[2], a[1], null], measured: m, gains: false);
      expect(off.live!.lavfiComplex, isNot(contains('volume=')));
      // the show file's form and back
      expect(measuredFromJson(jsonDecode(jsonEncode(measuredToJson(m, filmLufs: -24.9)))), m);
    });
  });

  group('the record (film_tracks) and what plays', () {
    late FilmRecognition res;
    late FilmTracksProposal p;
    late TrackPlan plan;
    setUp(() async {
      res = await _rec('v1_three.mkv');
      p = buildProposal('v1_three.mkv', res, _rules, channels: 8);
      plan = livePlan(res, _rules, channels: 8, hall: 'ell', choice: [res.audio[0], res.audio[1], res.audio[2], null]);
    });

    Map<String, Object?> record({bool confirmed = true, SoundWay play = SoundWay.live, int size = 1}) {
      final c = FilmTracksChoice(proposal: p, confirmed: confirmed, play: play, livePlan: plan, measured: {(0, 1, null): (lufs: -30.0, truePeak: -20.0)});
      return filmTracksChanges({'id': 'v', 'film': 'v1_three.mkv'}, c, size: size);
    }

    ShowItem item(Map<String, Object?> changes) => ShowItem(id: 'v', film: 'v1_three.mkv', title: 'Three', extra: {'film_tracks': changes['film_tracks']});

    test('Confirm writes the way, the graph, the gains, the loudness and each broadcast\'s track', () {
      final ch = record();
      final rec = FilmTracksRecord.fromJson(ch['film_tracks'])!;
      expect(rec.play, SoundWay.live);
      expect(rec.playsLive, isTrue);
      expect(rec.live!.graph, plan.live!.lavfiComplex);
      expect((rec.live!.usbLayout, rec.live!.audioChannels, rec.live!.versions), ('pairs', '7.1', 3));
      expect(rec.measured, {(0, 1, null): (lufs: -30.0, truePeak: -20.0)});
      expect([for (final b in rec.broadcasts) (b['slot'], b['stream'], b['how'], b['status'])], [
        ('INT', 0, 'operator', 'operator'),
        ('EL', 1, 'operator', 'operator'),
        ('AD', 2, 'operator', 'operator'),
        ('KIDS', 0, 'filled from INT', 'missing'),
      ]);
      expect(ch.containsKey('aid'), isFalse);
    });

    test('the engine plays it only when confirmed, for the same film on the same card', () {
      final it = item(record());
      expect(liveAudioOf(it, cardChannels: 8, fileSize: 1).live!.graph, plan.live!.lavfiComplex);
      expect(soundWayOf(it, cardChannels: 8, fileSize: 1), SoundWay.live);
      expect(liveAudioOf(it, cardChannels: 8, fileSize: 2).why!.code, 'live.why.changed');
      expect(liveAudioOf(it, cardChannels: 4, fileSize: 1).why!.code, 'live.why.card');
      expect(liveAudioOf(item(record(confirmed: false)), cardChannels: 8).why!.code, 'live.why.unconfirmed');
      final track = liveAudioOf(item(record(play: SoundWay.track)), cardChannels: 8);
      expect((track.live, track.why), (null, null));
      expect(soundWayOf(item(record(play: SoundWay.track)), cardChannels: 8), SoundWay.track);
    });

    test('the names follow the live plan between films (U16), the fourth "no own version"', () {
      final f = filmNamesOf(item(record()), fileSize: 1);
      expect(f.ready, isTrue);
      expect([for (final s in f.slots) (s.slot, s.usbChannel, s.own)], [('INT', 0, true), ('EL', 2, true), ('AD', 4, true), ('KIDS', 6, false)]);
      expect(f.slots.last.programInfo, endsWith('(no own version)'));
      // 0.38.0 (P12e): one track: its name on the first broadcast; 0.41.0 (P12h): the others carry nothing
      final one = filmNamesOf(item(record(play: SoundWay.track)), fileSize: 1);
      expect(one.ready, isTrue);
      expect([for (final s in one.slots) s.silent], [false, true, true, true]);
    });
  });

  group('the engine', () {
    late Directory dir;
    late FakeMpv mpv;
    late MpvIpc ipc;
    late ShowEngine engine;
    const graph = '[aid1]asplit=2[a][b];[a]aformat=sample_fmts=fltp:channel_layouts=mono[a0];[aid2]aformat=sample_fmts=fltp:channel_layouts=mono[a1]';

    Map<String, Object?> rec({int size = 1, String channels = 'quad'}) => {
          'confirmed': true,
          'read_by': 'ffprobe',
          'master': false,
          'size': size,
          'broadcasts': [
            {'slot': 'INT', 'usb': [1], 'stream': 0, 'status': 'operator', 'name': 'Cinema INT', 'language': 'eng'},
          ],
          'play': 'live',
          'live': {'lavfi_complex': graph, 'usb_layout': 'mono4', 'audio_channels': channels, 'versions': 2, 'gains': false},
        };

    Show show(Map<String, Object?> r) => Show(
          title: 'live',
          audio: const AudioConfig(output: AudioOutput.none, channels: 4),
          baseDir: dir.path,
          items: [
            ShowItem(id: 'a', film: 'film.mkv', title: 'Live', aid: 2, extra: {'film_tracks': r}),
            const ShowItem(id: 'b', film: 'film.mkv', title: 'One track', aid: 2),
          ],
        );

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('live_audio_test');
      await File('${dir.path}${Platform.pathSeparator}film.mkv').writeAsString('x');
      mpv = FakeMpv();
      ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
    });
    tearDown(() async {
      await engine.dispose();
      await ipc.close();
      await dir.delete(recursive: true);
    });

    Future<void> start(Show s) async {
      engine = ShowEngine(show: s, audioCheckTimeout: const Duration(milliseconds: 300));
      await engine.bind(ipc, reattached: false);
      await settle();
    }

    test('a live film loads with its graph and no aid; the audio check accepts the float graph; the state says live', () async {
      await start(show(rec()));
      await engine.cue(0);
      await until(() => engine.state.audioOk, 'the audio check');
      final load = mpv.lastCommand('loadfile')!;
      final opts = (load[4]! as Map).cast<String, Object?>();
      expect(opts['lavfi-complex'], graph);
      expect(opts.containsKey('aid'), isFalse);
      expect(engine.state.alarms, isEmpty);
      expect(engine.state.soundWay, SoundWay.live);
      expect(engine.state.live!.versions, 2);
      // the other item plays one track, as before
      await engine.cue(1);
      await until(() => engine.state.audioOk && engine.state.itemIndex == 1, 'the second film');
      final o2 = (mpv.lastCommand('loadfile')![4]! as Map).cast<String, Object?>();
      expect((o2['aid'], o2.containsKey('lavfi-complex')), ('2', false));
      expect(engine.state.soundWay, SoundWay.track);
      expect(mpv.props['lavfi-complex'], '', reason: 'a per-file option: gone with the film');
    });

    test('a film that changed plays one track on every broadcast and says why', () async {
      await start(show(rec(size: 99)));
      await engine.cue(0);
      await until(() => engine.state.itemIndex == 0 && engine.state.alarms.isNotEmpty, 'the alarm');
      expect(engine.state.alarms.first.code, 'live.why.changed');
      final opts = (mpv.lastCommand('loadfile')![4]! as Map).cast<String, Object?>();
      expect((opts['aid'], opts.containsKey('lavfi-complex')), ('2', false));
      expect(engine.state.soundWay, SoundWay.track);
    });

    test("the audio check: mpv without the film's graph, or converting the channels, is a problem", () async {
      await start(show(rec()));
      mpv.props['lavfi-complex'] = '';
      mpv.props['audio-out-params'] = {'samplerate': 48000, 'channels': 'quad', 'channel-count': 4, 'format': 's16'};
      mpv.props['audio-params'] = {'samplerate': 48000, 'channels': 'quad', 'channel-count': 4, 'format': 'float'};
      final lead = engine.state.lead;
      var p = await checkAudio(ipc, engine.show.audio, lead, live: graph);
      expect([for (final m in p) m.code], ['audio.live_missing']);
      mpv.props['lavfi-complex'] = graph;
      expect(await checkAudio(ipc, engine.show.audio, lead, live: graph), isEmpty);
      // without a live mapping, float in is a conversion as before
      p = await checkAudio(ipc, engine.show.audio, lead);
      expect([for (final m in p) m.code], ['audio.converts']);
      mpv.props['audio-params'] = {'samplerate': 48000, 'channels': 'stereo', 'channel-count': 2, 'format': 'float'};
      p = await checkAudio(ipc, engine.show.audio, lead, live: graph);
      expect([for (final m in p) m.code], ['audio.converts']);
    });
  });
}
