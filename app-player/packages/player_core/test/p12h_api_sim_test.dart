// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.41.0 (P12h) against tools/api_sim --mono16 --plan --load (the 16-channel card: 4 broadcasts + 12 phone-only
/// streams) and --mono8 --plan --load: what Inclusia gets for our Lab film (lab_film_16ch.mkv, 16 sure mono
/// versions, read by the player and not confirmed) is what mpv plays: its sixteen versions live (four broadcasts,
/// twelve phone-only streams switched on), or, played as one track, broadcast 1 named after it and the others "Not
/// in this film" with every phone-only stream off.
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/api_sim_process.dart';

const _lead = LeadInfo(leadMs: 0, tMs: 0, tFromHub: false, lagMs: 0);
const _fixtures = 'test/fixtures/p12h';
final _rules18 = TrackRules.load('$_fixtures/rules_1_8.json');

Future<FilmTracksProposal> _proposal(int channels, {String? layout}) async {
  final fix = jsonDecode(File('$_fixtures/lab_film_16ch.json').readAsStringSync()) as Map<String, Object?>;
  final res = await Recogniser(_rules18)
      .recognise('D:/films/lab_film_16ch.mkv', ProbeInfo.fromFfprobe(fix['ffprobe']! as Map<String, Object?>), sidecars: false);
  return buildProposal('D:/films/lab_film_16ch.mkv', res, _rules18, channels: channels, layout: layout);
}

ShowItem _item(FilmTracksProposal p, {bool oneTrack = false}) {
  final c = oneTrack
      ? FilmTracksChoice(proposal: p, confirmed: true, aid: 1, play: SoundWay.track, playBy: 'operator')
      : FilmTracksChoice.sureParts(p, rules: _rules18);
  final ch = filmTracksChanges({'id': 'lab', 'film': 'D:/films/lab_film_16ch.mkv'}, c);
  return ShowItem(id: 'lab', film: 'D:/films/lab_film_16ch.mkv', title: 'Lab', extra: {'film_tracks': ch['film_tracks']});
}

/// 0.54.0 (P24): these cases are the 0.53 layout, sixteen mono versions (`--mono16`); the hall's own pair is
/// p24_hall_pair_test's.
const _mono16 = <String, Object?>{
  'hall_line_out': {'pair': 'none'}
};

void main() {
  final skip = apiSimSkip();
  const t = Timeout(Duration(seconds: 120));

  late ApiSim sim;
  late KitClient client;
  late KitControl control;
  late BroadcastNamer namer;
  final logs = <(String, Map<String, Object?>)>[];
  var clock = DateTime.utc(2026, 10, 9, 6);
  late Show show;
  late PlayerState st;

  Future<void> start(List<String> args, Show s) async {
    sim = await ApiSim.start(['--direct', '--no-pin', '--scenario', 'idle', '--plan', '--load', ...args]);
    client = KitClient(sim.base);
    logs.clear();
    show = s;
    control = KitControl(client, log: (t, d) => logs.add((t, d)));
    namer = BroadcastNamer(
      control: () => control,
      report: (m, {required ok}) {},
      log: (t, d) => logs.add((t, d)),
      now: () => clock,
      stillQuiet: () => !st.filmPlaying && !st.started,
      planOf: (show, kit) => planSettingsOf(show, kit.hub),
    );
    await sim.until(client, (h) => !pushRunning(h));
    st = PlayerState(engine: const EngineStatus(EngineHealth.ready), show: show, lead: _lead, output: Output.film, itemIndex: 0, paused: true);
  }

  Future<void> stop() async {
    client.close();
    await control.dispose();
    await sim.stop();
  }

  Future<KitView> view() async =>
      KitView(configured: true, url: sim.base, online: true, profiles: true, hub: await sim.status(client), state: 'on_air', onAir: true);

  Future<void> feed([int n = 6]) async {
    for (var i = 0; i < n; i++) {
      namer.onState(st, await view(), show: show);
      clock = clock.add(const Duration(milliseconds: 900));
      for (var w = 0; w < 400 && namer.busy; w++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    }
  }

  List<Map<String, Object?>> logged(String type) => [for (final (k, d) in logs) if (k == type) d];

  test('--mono16: the Lab film read by the player (not confirmed) plays its 16 versions live; without the laptop encoder Inclusia sends 8', () async {
    final p = await _proposal(16);
    final item = _item(p);
    expect(liveAudioOf(item, cardChannels: 16, layout: 'mono16').live?.versions, 16);
    await start(['--mono16'], Show(audio: const AudioConfig(channels: 16), extra: _mono16, items: [item]));
    try {
      await feed();
      expect(logged('film_names_applied'), hasLength(1), reason: '$logs');
      // the hub encodes eight streams itself (ADR-0025): the four broadcasts and the first four phone-only versions;
      // the other eight versions wait for the laptop encoder (not sent, said in the Inclusia panel)
      final h = await sim.until(client, (h) => h.plan!.streams == 8);
      expect([for (final b in h.broadcasts) b.name], ['Cinema EN', 'Cinema EL', 'Cinema FR', 'Cinema DE']);
      expect([for (final ph in h.phoneStreams!) ph.enabled], [for (var i = 0; i < 12; i++) i < 4]);
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('--mono16 --laptop: with the laptop encoder all 16 versions go out', () async {
    final p = await _proposal(16);
    final item = _item(p);
    await start(['--mono16', '--laptop'], Show(audio: const AudioConfig(channels: 16), extra: {..._mono16, laptopEncoderKey: true}, items: [item]));
    try {
      await feed();
      expect(logged('film_names_applied'), hasLength(1), reason: '$logs');
      final h = await sim.until(client, (h) => h.plan!.streams == 16);
      expect([for (final b in h.broadcasts) b.name], ['Cinema EN', 'Cinema EL', 'Cinema FR', 'Cinema DE']);
      expect([for (final ph in h.phoneStreams!) ph.enabled], List.filled(12, true));
      // each phone-only stream on the USB channel of its version (5..16)
      final rec = FilmTracksRecord.of(item)!;
      final phoneLangs = [for (final b in rec.broadcasts) if (b['auracast'] == false) b['language']];
      expect([for (final ph in h.phoneStreams!) ph.lang], phoneLangs);
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('--mono16: played as one track: broadcast 1 named after it, 2..4 switched off (0.52.1), every phone-only stream off', () async {
    final p = await _proposal(16);
    final item = _item(p, oneTrack: true);
    await start(['--mono16'], Show(audio: const AudioConfig(channels: 16), extra: _mono16, items: [item]));
    try {
      final before = (await sim.status(client)).broadcasts;
      await feed();
      expect(logged('film_names_applied'), hasLength(1), reason: '$logs');
      final h = await sim.until(client, (h) => h.plan!.streams == 1);
      expect(h.broadcasts.first.name, 'Cinema EN');
      // 0.52.1 (P19, our card of 2026-11-03): the broadcasts that carry nothing are off, their texts kept
      for (var i = 1; i < 4; i++) {
        expect((h.broadcasts[i].enabled, h.broadcasts[i].name, h.broadcasts[i].programInfo, h.broadcasts[i].lang),
            (false, before[i].name, before[i].programInfo, before[i].lang));
      }
      expect([for (final ph in h.phoneStreams!) ph.enabled], List.filled(12, false));
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('--mono8: the same film on the 8-channel card plans eight versions, four of them phone-only', () async {
    final p = await _proposal(8, layout: 'mono8');
    expect((p.broadcasts.length, p.phones.length), (4, 4));
    final item = _item(p);
    await start(['--mono8'], Show(audio: const AudioConfig(channels: 8), extra: {usbLayoutKey: 'mono8'}, items: [item]));
    try {
      await feed();
      final h = await sim.until(client, (h) => h.plan!.streams == 8);
      expect([for (final ph in h.phoneStreams!) ph.enabled], [true, true, true, true]);
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);
}
