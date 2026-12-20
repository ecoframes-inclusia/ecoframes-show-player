// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.2 (N, our promise to us of 2026-11-22): between films (nothing loaded or playing) the names go to
/// Inclusia even when its question says the apply restarts more than the changed broadcasts ("Applying restarts ORIG,
/// EL - DUB, EL - AD and HE - CLEAR: their listeners lose sound for a few seconds", impact live/audio/bcast/phone, as on
/// 11-22 at 11:53:16, 12:26:15, 13:21:52, 15:00:10 and 15:17:38, all answered no then). The answer is yes only with no
/// film loaded or playing, nothing else playing and no sound on Inclusia's USB, and the show's setting on; every answer
/// is logged with its reason. A fake hub (no api_sim): its question exactly as Inclusia asked it on 11-22.
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

const _lead = LeadInfo(leadMs: 0, tMs: 0, tFromHub: false, lagMs: 0);

Map<String, Object?> _b(String slot, List<int> usb, String role, String lang, String name, String info) =>
    {'slot': slot, 'usb': usb, 'role': role, 'language': lang, 'status': 'ok', 'how': 'ok', 'name': name, 'program_info': info, 'el': ''};

ShowItem _film(String id) => ShowItem(id: id, film: '$id.mkv', title: id, extra: {
      'film_tracks': {
        'confirmed': true,
        'read_by': 'ffprobe+tracks.json',
        'master': true,
        'broadcasts': [
          _b('INT', [1, 2], 'original', 'eng', 'EN - ORIG', 'Original version'),
          _b('EL', [3, 4], 'dub', 'ell', 'EL - DUB', 'Ελληνικά - μεταγλώττιση'),
          _b('AD', [5, 6], 'ad', 'ell', 'EL - AD', 'Ακουστική περιγραφή'),
          _b('KIDS', [7, 8], 'hoh', 'heb', 'HE - CLEAR', 'Καθαρός διάλογος'),
        ],
      },
    });

Show _show({bool? setting}) => Show(items: [_film('king-matt')], extra: {quietRestartKey: ?setting});

/// Inclusia: profile.ini with its first four broadcasts on; profile_apply asks the 11-22 question first, then applies.
class _Hub extends KitClient {
  _Hub() : super(Uri.parse('http://127.0.0.1:9'));

  final actions = <(String, Map<String, String>)>[];

  /// Runs when Inclusia asks (the player's state may change meanwhile).
  void Function()? onQuestion;

  @override
  Future<String> profileText(String name, {String? pin}) async {
    final p = blankProfile();
    for (var i = 0; i < 4; i++) {
      p.broadcasts[i]
        ..enabled = true
        ..name = 'Broadcast ${i + 1}'
        ..lang = 'ell';
    }
    return serializeProfile(p);
  }

  @override
  Future<KitAnswer> action(String name, Map<String, String> fields, {String? pin, bool retryBusy = true}) async {
    actions.add((name, fields));
    if (name == 'profile_apply' && fields['confirm'] != '1') {
      onQuestion?.call();
      return const KitAnswer(409, {
        'ok': false,
        'error': 'CONFIRM_REQUIRED',
        'message': 'Confirm first.',
        'confirm_text': 'Applying restarts ORIG, EL - DUB, EL - AD and HE - CLEAR: their listeners lose sound for a few seconds.',
        'impact': ['live', 'audio', 'bcast', 'phone'],
        'restarts': [1, 2, 3, 4],
      });
    }
    return KitAnswer(200, {'ok': true, if (name == 'profile_apply') 'apply': 7});
  }
}

KitView _kit({double usbHold = -120}) => KitView(
      configured: true,
      url: Uri.parse('http://127.0.0.1:9'),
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
          'inputs': [for (var c = 0; c < 8; c++) {'ch': c, 'rms_dbfs': -120.0, 'peak_dbfs': usbHold, 'hold_dbfs': usbHold}],
        },
        'broadcasts': const [],
        'profile': {'name': 'Cinema', 'broadcasts': const []},
      }, const {}),
    );

PlayerState _st(Show show, {Output output = Output.holding, bool paused = true, bool started = false}) => PlayerState(
      engine: const EngineStatus(EngineHealth.ready),
      show: show,
      lead: _lead,
      output: output,
      itemIndex: output == Output.film ? 0 : null,
      paused: paused,
      started: started,
    );

void main() {
  late _Hub hub;
  late KitControl control;
  late BroadcastNamer namer;
  late List<(String, Map<String, Object?>)> logs;
  late DateTime clock;
  late PlayerState st;

  setUp(() {
    hub = _Hub();
    logs = [];
    clock = DateTime.utc(2026, 11, 22, 9, 53);
    control = KitControl(hub, log: (t, d) => logs.add((t, d)));
    namer = BroadcastNamer(
      control: () => control,
      report: (m, {required ok}) {},
      log: (t, d) => logs.add((t, d)),
      now: () => clock,
      stillQuiet: () => !st.filmPlaying && !st.started,
    );
  });

  List<Map<String, Object?>> logged(String type) => [for (final (k, d) in logs) if (k == type) d];

  /// The namer sees [n] snapshots, 0.6 s apart on its clock, and waits for each apply it starts.
  Future<void> feed(Show show, KitView kit, [int n = 6]) async {
    for (var i = 0; i < n; i++) {
      namer.onState(st, kit, show: show);
      clock = clock.add(const Duration(milliseconds: 600));
      for (var w = 0; w < 400 && namer.busy; w++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }
  }

  bool confirmed() => hub.actions.any((a) => a.$1 == 'profile_apply' && a.$2['confirm'] == '1');

  test('quiet (nothing loaded, the USB silent): yes, the names applied, the answer and its reason logged', () async {
    final show = _show();
    st = _st(show);
    expect(nextFilmOf(st)?.id, 'king-matt', reason: 'the quiet path: the next film, nothing loaded');
    await feed(show, _kit());
    expect(confirmed(), isTrue);
    final a = logged('film_names_restart_answer').single;
    expect(a, containsPair('answer', 'yes'));
    expect(a, containsPair('why', 'quiet'));
    expect(a['restarts'], [1, 2, 3, 4]);
    expect(a['impact'], ['live', 'audio', 'bcast', 'phone']);
    expect(logged('kit_asked').single, containsPair('answer', 'yes'));
    expect(logged('film_names_applied'), hasLength(1));
    expect(logged('film_names_not_applied'), isEmpty);
  });

  test('the film starts while Inclusia asks: no, names.fail.more as before', () async {
    final show = _show();
    st = _st(show);
    hub.onQuestion = () {
      st = _st(show, output: Output.film, paused: false, started: true);
      namer.onState(st, _kit(), show: show);
    };
    await feed(show, _kit(), 3);
    expect(confirmed(), isFalse);
    expect(logged('film_names_restart_answer').single, allOf(containsPair('answer', 'no'), containsPair('why', 'film_loaded')));
    expect(logged('kit_asked').single, containsPair('answer', 'no'));
    expect((logged('film_names_not_applied').single['msg']! as Map)['code'], 'names.fail.more');
  });

  test('a film loaded (cued, not started) asks: no (the quiet yes is only with nothing loaded)', () async {
    final show = _show();
    st = _st(show, output: Output.film);
    await feed(show, _kit());
    expect(confirmed(), isFalse);
    expect(logged('film_names_restart_answer').single, allOf(containsPair('answer', 'no'), containsPair('why', 'film_loaded')));
  });

  test('sound on the USB when Inclusia asks: no, with the channels', () async {
    final show = _show();
    st = _st(show);
    hub.onQuestion = () => namer.onState(st, _kit(usbHold: -20), show: show);
    await feed(show, _kit(), 3);
    expect(confirmed(), isFalse);
    expect(logged('film_names_restart_answer').single,
        allOf(containsPair('answer', 'no'), containsPair('why', 'usb_sound'), containsPair('usb_channels', [1, 2, 3, 4, 5, 6, 7, 8])));
    expect((logged('film_names_not_applied').single['msg']! as Map)['code'], 'names.fail.more');
  });

  test("the operator's setting off: no, as before 0.57.2; absent = on", () async {
    final show = _show(setting: false);
    st = _st(show);
    await feed(show, _kit(), 3);
    expect(confirmed(), isFalse);
    expect(logged('film_names_restart_answer').single, allOf(containsPair('answer', 'no'), containsPair('why', 'setting_off')));
    expect(namesRestartWhenQuiet(_show()), isTrue);
    expect(namesRestartWhenQuiet(_show(setting: true)), isTrue);
  });
}
