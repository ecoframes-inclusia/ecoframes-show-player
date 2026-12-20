// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.54.1 (P25, our fix (4) for we): after the between-films names apply, the namer follows the broadcasts'
/// restart. A board in `waiting` without a link (an S31 offline) is not waited for (control-api.md "apply"): the push
/// is done as far as the hub can do it once no board is `sending`, although `finished_ms` stays 0 for good. 0.54.0
/// waited for finished_ms and logged `film_names_restart_slow` after 60 s with every broadcast on air with its new name
/// (bench 2026-11-11 21:49, S31 #2 offline). A board really stuck in `sending` still logs slow.
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

Map<String, Object?> _v(String slot, List<int> usb, String lang, String role) => {
      'slot': slot,
      'usb': usb,
      'role': role,
      'language': lang,
      'status': 'ok',
      'how': 'ok',
      'name': 'Cinema $slot',
      'program_info': '$slot info',
      'el': '',
    };

final _item = ShowItem(id: 'P', film: 'P.mkv', title: 'Pairs', extra: {
  'film_tracks': {
    'confirmed': true,
    'read_by': 'ffprobe+tracks.json',
    'master': true,
    'broadcasts': [
      _v('INT', [1, 2], 'eng', 'original'),
      _v('EL', [3, 4], 'ell', 'dub'),
      _v('AD', [5, 6], 'ell', 'ad'),
      _v('KIDS', [7, 8], 'ell', 'kids'),
    ],
  },
});

/// A hub that saves and applies (apply 7).
class _Hub extends KitControl {
  _Hub(this.text) : super(KitClient(Uri.parse('http://127.0.0.1:9')), log: (_, _) {});

  final String text;

  @override
  Future<({String? text, KitOutcome? error})> readProfile(String name, {Future<String?> Function(Msg reason)? askPin}) async =>
      (text: text, error: null);

  @override
  Future<KitOutcome> run(KitRequest r,
      {String? filmLoaded, required Future<bool> Function(KitQuestion q) ask, Future<String?> Function(Msg reason)? askPin}) async {
    if (r.command == KitCommand.profileSave) return const KitOutcome(KitOutcomeKind.done, 'saved');
    return const KitOutcome(KitOutcomeKind.done, 'applied', body: {'apply': 7});
  }
}

/// The hub's status: [p]'s broadcasts in [air], board A with its link (board B absent: offline, no status), apply 7 with
/// [boards] (null: no apply in the status) finished at [finishedMs].
HubStatus _status(ShowProfile p, {String air = 'on_air', List<(String, String)>? boards, int finishedMs = 0}) {
  final pj = p.toJson()..remove('other');
  return HubStatus.fromJson({
    'state': 'on_air',
    'on_air': true,
    'uptime_ms': 600000,
    'profile': pj,
    'broadcasts': [
      for (var i = 0; i < 4; i++) {'index': i + 1, 'enabled': true, 'air': air, 'name': p.broadcasts[i].name},
    ],
    'transmitters': [
      {'board': 'A', 'state': 'ready', 'link_up': true},
    ],
    if (boards != null)
      'apply': {
        'id': 7,
        'what': 'profile',
        'started_ms': 590000,
        'finished_ms': finishedMs,
        'boards': [for (final (b, s) in boards) {'board': b, 'state': s}],
      },
  }, const {});
}

KitView _kit(HubStatus h) => KitView(configured: true, url: Uri.parse('http://127.0.0.1:9'), online: true, profiles: true, hub: h, state: 'on_air', onAir: true);

void main() {
  late DateTime clock;
  late List<(String, Map<String, Object?>)> logged;
  late BroadcastNamer namer;
  final live = defaultProfile('Cinema', 8);
  const show = Show(items: []);
  final st = PlayerState(engine: const EngineStatus(EngineHealth.ready), show: show, lead: const LeadInfo(leadMs: 0, tMs: 0, tFromHub: false, lagMs: 0));
  Iterable<String> types() => logged.map((l) => l.$1);

  setUp(() async {
    clock = DateTime.utc(2026, 11, 11, 19, 48, 57);
    logged = [];
    namer = BroadcastNamer(
        control: () => _Hub(serializeProfile(live)),
        report: (m, {required ok}) {},
        log: (t, d) => logged.add((t, d)),
        now: () => clock,
        planOf: (s, k) => planSettingsOf(s, k.hub));
    final r = await namer.prepareFor(_item, _kit(_status(live)), show: show, deadline: clock.add(const Duration(seconds: 5)));
    expect(r!.kind, NamesResultKind.applied, reason: '${r.why?.en}');
    expect(types(), contains('film_names_applied'));
  });

  test('board A done, board B waiting (offline): restarted once the broadcasts are on air, B named; never slow', () {
    // the restart: the changed broadcasts leave the air while A takes the push
    namer.onState(st, _kit(_status(live, air: 'starting', boards: [('A', 'sending'), ('B', 'waiting')])), show: show);
    clock = clock.add(const Duration(seconds: 6));
    namer.onState(st, _kit(_status(live, boards: [('A', 'done'), ('B', 'waiting')])), show: show);
    final r = logged.where((l) => l.$1 == 'film_names_restarted').single.$2;
    expect(r['ms'], 6000);
    expect(r['boards_waiting'], ['B']);
    clock = clock.add(const Duration(seconds: 60));
    namer.onState(st, _kit(_status(live, boards: [('A', 'done'), ('B', 'waiting')])), show: show);
    expect(types(), isNot(contains('film_names_restart_slow')));
  });

  test('a board stuck in sending over 60 s: still slow', () {
    namer.onState(st, _kit(_status(live, boards: [('A', 'sending'), ('B', 'waiting')])), show: show);
    clock = clock.add(const Duration(seconds: 30));
    namer.onState(st, _kit(_status(live, boards: [('A', 'sending'), ('B', 'waiting')])), show: show);
    expect(types(), isNot(contains('film_names_restarted')));
    clock = clock.add(const Duration(seconds: 31));
    namer.onState(st, _kit(_status(live, boards: [('A', 'sending'), ('B', 'waiting')])), show: show);
    expect(types(), contains('film_names_restart_slow'));
    expect(types(), isNot(contains('film_names_restarted')));
  });

  test('every board done (finished): restarted, no boards_waiting', () {
    namer.onState(st, _kit(_status(live, boards: [('A', 'done'), ('B', 'done')], finishedMs: 599000)), show: show);
    final r = logged.where((l) => l.$1 == 'film_names_restarted').single.$2;
    expect(r.containsKey('boards_waiting'), isFalse);
  });
}
