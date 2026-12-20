// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.42.0 (P12i, a request of 2026-10-09) against tools/api_sim --mono16 --plan --load: a confirmed film's
/// plan (its names, its 16 versions, the phone-only streams) reaches Inclusia as soon as the film is cued (0.56.5, D18,
/// F31: no longer when it is only selected; 0.42.0 sent it after
/// [namesSelectedFor]) or cued while nothing plays, not only as the next film between films; never under a playing
/// film; a slow status ("no answer within 1.5 s") with a recent answer, or a missed answer, no longer holds it back
/// until the film starts (our 16-language test: "Inclusia does not answer", then "the film has started").
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/api_sim_process.dart';

const _lead = LeadInfo(leadMs: 0, tMs: 0, tFromHub: false, lagMs: 0);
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

/// The opening: a film the player has not read (its plan cannot go: the next film that waits quietly).
const _opening = ShowItem(id: 'opening', film: 'D:/films/opening.mkv', title: 'Opening');

void main() {
  group('selectedFilmOf', () {
    final show = Show(items: const [_opening, ShowItem(id: 'i', film: '', title: 'Intermission', kind: ItemKind.intermission), _opening]);
    PlayerState at(int selected, {Output output = Output.holding, bool paused = true}) => PlayerState(
        engine: const EngineStatus(EngineHealth.ready),
        show: show,
        lead: _lead,
        output: output,
        selected: selected,
        itemIndex: output == Output.film ? 0 : null,
        paused: paused);

    test('the selected film while nothing is loaded, when its plan can go; never an intermission, a loaded or a playing film', () {
      expect(selectedFilmOf(at(2), ready: (_) => true)?.id, 'opening');
      expect(selectedFilmOf(at(2), ready: (_) => false), isNull, reason: 'its plan cannot go: the next film\'s, as before');
      expect(selectedFilmOf(at(1), ready: (_) => true), isNull, reason: 'an intermission');
      final after = PlayerState(
          engine: const EngineStatus(EngineHealth.ready), show: show, lead: _lead, output: Output.holding, selected: 2, lastPlayed: 2);
      expect(selectedFilmOf(after, ready: (_) => true), isNull, reason: 'the film played last (the selection stays on it)');
      expect(selectedFilmOf(at(2, output: Output.film), ready: (_) => true), isNull, reason: 'a loaded film is the one');
      expect(selectedFilmOf(at(2, output: Output.film, paused: false), ready: (_) => true), isNull);
    });

    test('a slow status with a recent answer answers for the names; an old one or another error does not', () {
      final now = DateTime.utc(2026, 10, 9, 18);
      final hub = HubStatus.fromJson(const {'state': 'on_air'}, null);
      KitView v(String? error, Duration age) =>
          KitView(configured: true, online: false, error: error, hub: hub, updated: now.subtract(age));
      expect(kitAnswersForNames(v('no answer within 1.5 s', const Duration(seconds: 2)), now), isTrue);
      expect(kitAnswersForNames(v('no answer within 1.5 s', const Duration(seconds: 10)), now), isFalse);
      expect(kitAnswersForNames(v('connection refused', const Duration(seconds: 1)), now), isFalse);
      expect(kitAnswersForNames(v('no answer within 1.5 s', const Duration(seconds: 2)), null), isFalse);
    });
  });

  final skip = apiSimSkip();
  const t = Timeout(Duration(seconds: 120));

  late ApiSim sim;
  late KitClient client;
  late KitControl control;
  late BroadcastNamer namer;
  final logs = <(String, Map<String, Object?>)>[];
  var clock = DateTime.utc(2026, 10, 9, 18);
  late Show show;
  late PlayerState st;

  Future<void> start() async {
    sim = await ApiSim.start(['--direct', '--no-pin', '--scenario', 'idle', '--plan', '--load', '--mono16']);
    client = KitClient(sim.base);
    logs.clear();
    show = Show(audio: const AudioConfig(channels: 16), items: [_opening, await _labFilm()]);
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
    // the holding picture between films, nothing played yet: Next would play the opening; the operator selects the Lab film
    st = PlayerState(engine: const EngineStatus(EngineHealth.ready), show: show, lead: _lead, output: Output.holding, selected: 1);
  }

  Future<void> stop() async {
    client.close();
    await control.dispose();
    await sim.stop();
  }

  Future<KitView> view({bool online = true, String? error, Duration age = Duration.zero}) async => KitView(
      configured: true,
      url: sim.base,
      online: online,
      error: error,
      updated: clock.subtract(age),
      profiles: true,
      hub: await sim.status(client),
      state: 'on_air',
      onAir: true);

  Future<void> tick([Future<KitView> Function()? v]) async {
    namer.onState(st, await (v ?? view)(), show: show);
    clock = clock.add(const Duration(milliseconds: 900));
    for (var w = 0; w < 400 && namer.busy; w++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
  }

  List<Map<String, Object?>> logged(String type) => [for (final (k, d) in logs) if (k == type) d];

  test('0.56.5 (D18, F31): selected while the holding picture shows: nothing goes, the broadcasts stay; cued: its plan goes before GO '
      '(16 versions: 8 streams, the four names)', () async {
    await start();
    try {
      final before = (await sim.status(client)).broadcasts.map((b) => b.name).toList();
      // 0.42.0 sent the selected film's plan after 3 s: 9 ticks (8 s) of a plain selection send nothing now
      for (var i = 0; i < 9; i++) {
        await tick();
      }
      expect(logged('film_names_apply'), isEmpty, reason: 'a selection never sends names (F31): $logs');
      expect(namer.target, 'opening', reason: 'the next film to play (it waits: not read), not the selected one');
      expect((await sim.status(client)).broadcasts.map((b) => b.name).toList(), before, reason: 'no broadcast restarted');
      // the operator cues the Lab film (Enter: loaded, paused at its start): its plan goes before it starts
      st = PlayerState(engine: const EngineStatus(EngineHealth.ready), show: show, lead: _lead, output: Output.film, itemIndex: 1, paused: true, selected: 1);
      for (var i = 0; i < 4 && logged('film_names_applied').isEmpty; i++) {
        await tick();
      }
      expect(namer.target, 'lab');
      expect(logged('film_names_applied'), hasLength(1), reason: '$logs');
      final h = await sim.until(client, (h) => h.plan!.streams == 8);
      expect([for (final b in h.broadcasts) b.name], ['Cinema EN', 'Cinema EL', 'Cinema FR', 'Cinema DE']);
      expect([for (final b in h.broadcasts) b.name], isNot(before));
      expect([for (final ph in h.phoneStreams!) ph.enabled], [for (var i = 0; i < 12; i++) i < 4]);
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('selected while another film plays: nothing goes (never under a playing film)', () async {
    await start();
    try {
      st = PlayerState(
          engine: const EngineStatus(EngineHealth.ready), show: show, lead: _lead, output: Output.film, itemIndex: 0, selected: 1, started: true);
      for (var i = 0; i < 8; i++) {
        await tick();
      }
      expect(logged('film_names_apply'), isEmpty, reason: '$logs');
      expect(namer.target, 'opening');
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('cued with a kit that answers late or misses answers: the plan goes before the film starts', () async {
    await start();
    try {
      // the Lab film cued (loaded, paused at its start)
      st = PlayerState(engine: const EngineStatus(EngineHealth.ready), show: show, lead: _lead, output: Output.film, itemIndex: 1, paused: true);
      // every other status missed: 0.41.0 started its quiet second again at each one and never applied
      for (var i = 0; i < 2; i++) {
        await tick();
        await tick(() => view(online: false, error: 'connection reset'));
      }
      expect(logged('film_names_applied'), hasLength(1), reason: '$logs');
      await sim.until(client, (h) => h.plan!.streams == 8);
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('cued while every status comes late but recent ("no answer within 1.5 s"): the plan goes; an old status waits', () async {
    await start();
    try {
      st = PlayerState(engine: const EngineStatus(EngineHealth.ready), show: show, lead: _lead, output: Output.film, itemIndex: 1, paused: true);
      for (var i = 0; i < 4; i++) {
        await tick(() => view(online: false, error: 'no answer within 1.5 s', age: const Duration(seconds: 20)));
      }
      expect(logged('film_names_apply'), isEmpty, reason: 'a status 20 s old: Inclusia does not answer');
      expect(logged('film_names_wait').single['why'], 'Inclusia does not answer');
      for (var i = 0; i < 3; i++) {
        await tick(() => view(online: false, error: 'no answer within 1.5 s', age: const Duration(seconds: 2)));
      }
      expect(logged('film_names_applied'), hasLength(1), reason: '$logs');
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);
}
