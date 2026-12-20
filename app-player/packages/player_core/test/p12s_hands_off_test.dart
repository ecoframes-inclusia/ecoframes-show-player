// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// P12s (0.46.2): the show switch "do not write Inclusia's profile" (`no_kit_profile_write`, off by default): with it on, a
/// film cued with a kit address does not save or apply a profile: the names gate and the apply are skipped, with one log
/// line per film and one calm line for the operator. Off, the namer asks for the kit's controls as before.
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

ShowItem _film() => const ShowItem(id: 'f', film: 'f.mkv', title: 'F', extra: {
      'film_tracks': {
        'confirmed': true,
        'read_by': 'ffprobe',
        'master': true,
        'conflicts': [],
        'broadcasts': [
          {'slot': 'INT', 'usb': [1, 2], 'role': 'original', 'language': 'eng', 'status': 'ok', 'how': 'ok', 'name': 'Cinema EN', 'program_info': 'English · original'},
          {'slot': 'PT', 'usb': [3, 4], 'role': 'dub', 'language': 'por', 'status': 'ok', 'how': 'ok', 'name': 'Cinema PT-BR', 'program_info': 'Português (Brasil) · dublagem'},
        ],
      },
    });

KitView _kit() {
  final bs = [
    for (final (i, (n, info, lang)) in [('Cinema INT', 'Original version', 'eng'), ('Cinema EL', 'Ελληνικά', 'ell')].indexed)
      {'index': i + 1, 'enabled': true, 'name': n, 'program_info': info, 'lang': lang, 'usb_channel': 2 * i, 'air': 'on_air'},
  ];
  return KitView(
    configured: true,
    url: Uri.parse('http://127.0.0.1:8810'),
    online: true,
    profiles: true,
    hub: HubStatus.fromJson({
      'uptime_ms': 1000,
      'state': 'on_air',
      'on_air': true,
      'usb': {
        'mounted': true,
        'state': 'streaming',
        'channels': 8,
        'inputs': [for (var c = 0; c < 8; c++) {'ch': c, 'rms_dbfs': -120.0, 'peak_dbfs': -120.0, 'hold_dbfs': -120.0}],
      },
      'broadcasts': bs,
      'profile': {'name': 'Cinema', 'broadcasts': bs},
    }, const {}),
  );
}

PlayerState _state(Show show) => PlayerState(
    engine: const EngineStatus(EngineHealth.ready),
    show: show,
    lead: const LeadInfo(leadMs: 0, tMs: 0, tFromHub: false, lagMs: 0),
    output: Output.film,
    itemIndex: 0,
    paused: true);

void main() {
  test('the switch is off by default and reads only a true', () {
    expect(kitProfileHandsOff(const Show()), isFalse);
    expect(kitProfileHandsOff(Show(extra: {noKitProfileWriteKey: false})), isFalse);
    expect(kitProfileHandsOff(Show(extra: {noKitProfileWriteKey: 'yes'})), isFalse);
    expect(kitProfileHandsOff(Show(extra: {noKitProfileWriteKey: true})), isTrue);
    expect(noKitProfileWriteKey, 'no_kit_profile_write');
  });

  test('on: no control is asked for, one log line and one calm line per film; the planned names say why', () {
    final show = Show(extra: {noKitProfileWriteKey: true}, items: [_film()]);
    var clock = DateTime.utc(2026, 10, 25, 20);
    var asked = 0;
    final said = <(Msg, bool)>[];
    final logs = <(String, Map<String, Object?>)>[];
    final namer = BroadcastNamer(
      control: () {
        asked++;
        return null;
      },
      report: (m, {required ok}) => said.add((m, ok)),
      log: (t, d) => logs.add((t, d)),
      now: () => clock,
    );
    for (var i = 0; i < 5; i++) {
      clock = clock.add(const Duration(seconds: 2));
      namer.onState(_state(show), _kit(), show: show);
    }
    expect(asked, 0);
    expect(logs.where((l) => l.$1 == 'kit_profile_hands_off'), hasLength(1));
    expect(logs.where((l) => l.$1.startsWith('film_names_apply')), isEmpty);
    expect(said, hasLength(1));
    expect(said.single.$1.code, 'names.hands_off');
    expect(said.single.$2, isTrue, reason: 'a calm line, not a warning');
    final p = namer.planned!;
    expect([for (final n in p.names) n.state], [PlannedState.notApplied, PlannedState.notApplied]);
    expect(p.names.first.why!.code, 'names.plan.hands_off');
    expect(namer.results['f']!.result.kind, NamesResultKind.notApplied);
    // a read or a confirm of the loaded film asks again: it is told again, still without a write
    expect(namer.retry('f'), isTrue);
    namer.onState(_state(show), _kit(), show: show);
    expect(said, hasLength(2));
    expect(asked, 0);
  });

  test('off (the default): the same film asks for the kit\'s controls', () {
    final show = Show(items: [_film()]);
    var clock = DateTime.utc(2026, 10, 25, 20);
    var asked = 0;
    final namer = BroadcastNamer(
      control: () {
        asked++;
        return null;
      },
      report: (m, {required ok}) {},
      log: (t, d) {},
      now: () => clock,
    );
    for (var i = 0; i < 5; i++) {
      clock = clock.add(const Duration(seconds: 2));
      namer.onState(_state(show), _kit(), show: show);
    }
    expect(asked, greaterThan(0));
  });

  test('without a kit address nothing is said either way', () {
    final show = Show(extra: {noKitProfileWriteKey: true}, items: [_film()]);
    final said = <Msg>[];
    final namer = BroadcastNamer(control: () => null, report: (m, {required ok}) => said.add(m), log: (t, d) {}, now: DateTime.now);
    namer.onState(_state(show), const KitView(configured: false), show: show);
    expect(said, isEmpty);
  });

  test('the show file keeps the key as written and the settings draft writes it only when set', () {
    final draft = SettingsDraft.fromRoot({});
    expect(draft['no_kit_profile_write'], isNull);
    expect(draft.changes, isEmpty);
    draft.set('no_kit_profile_write', true);
    expect(draft.changes, {'no_kit_profile_write': true});
    draft.set('no_kit_profile_write', null);
    expect(draft.changes, isEmpty);
  });
}
