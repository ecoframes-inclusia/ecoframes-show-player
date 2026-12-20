// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.53.1 (P21, contract/p4-ctl-line-out: control-api.md "The hall's own pair"): the hall row is read back. The hub's
/// `status.profile.line_out` (at the very end of `profile`; absent on an older hub) and `status.line_out`'s fields and
/// line; after the between-films apply the namer confirms that the hub took the hall row, or says in one calm operator
/// line, with the hub's own words, that it did not.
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

/// A master for the 8-channel card's four pairs: INT on USB 1+2 (the hall's).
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

const _hallLine = {'source': 'usb', 'stream': 1, 'usb_channel': 0, 'usb_channel_r': 1, 'mono': false, 'level_db': -6};

class _Hub extends KitControl {
  _Hub(this.text) : super(KitClient(Uri.parse('http://127.0.0.1:9')), log: (_, _) {});

  String text;
  String? saved;

  @override
  Future<({String? text, KitOutcome? error})> readProfile(String name, {Future<String?> Function(Msg reason)? askPin}) async =>
      (text: text, error: null);

  @override
  Future<KitOutcome> run(KitRequest r,
      {String? filmLoaded, required Future<bool> Function(KitQuestion q) ask, Future<String?> Function(Msg reason)? askPin}) async {
    if (r.command == KitCommand.profileSave) {
      saved = r.text;
      return const KitOutcome(KitOutcomeKind.done, 'saved');
    }
    final ok = await ask(HubQuestion(r,
        confirmText: "Applying changes what the hall's speakers play (the line out); the broadcasts and phones are not touched.",
        impact: const ['audio']));
    return ok ? const KitOutcome(KitOutcomeKind.done, 'applied', body: {'apply': 7}) : const KitOutcome(KitOutcomeKind.declined, 'no');
  }
}

/// The hub's status with [profileLine] as `status.profile.line_out` (null: not written) and [line] as `status.line_out`.
HubStatus _status(ShowProfile p, {Map<String, Object?>? profileLine, Map<String, Object?>? line}) {
  final pj = p.toJson()
    ..remove('other')
    ..remove('line_out');
  if (profileLine != null) pj['line_out'] = profileLine;
  return HubStatus.fromJson({
    'state': 'on_air',
    'on_air': true,
    'profile': pj,
    'line_out': line ?? {'state': 'on', 'source': 'stream', 'stream': 1, 'name': 'Cinema INT', 'usb_channel': 0, 'usb_channel_r': -1, 'mono': true, 'level_db': -6, 'text': 'Line out: Cinema INT (mono), -6 dB.'},
  }, const {
    'line_out': {'present': true, 'kind': 'line_stereo', 'outputs': 2, 'chip': 'PCM5122', 'level': true, 'text': 'Line out, stereo (PCM5122).'},
  });
}

KitView _kit(HubStatus h) => KitView(configured: true, url: Uri.parse('http://127.0.0.1:9'), online: true, profiles: true, hub: h, state: 'on_air', onAir: true);

void main() {
  test('status.profile.line_out and status.line_out: parsed; absent on an older hub; profileFromStatus keeps [line_out]', () {
    final live = defaultProfile('Cinema', 8);
    final h = _status(live, profileLine: _hallLine, line: {
      'state': 'on', 'source': 'usb', 'stream': 0, 'name': '', 'usb_channel': 0, 'usb_channel_r': 1, 'mono': false, 'level_db': -6, 'muted': false, //
      'text': 'Line out: USB 1+2 in stereo, -6 dB.',
    });
    final lo = h.profile.lineOut!;
    expect([lo.source, lo.stream, lo.usbChannel, lo.usbChannelR, lo.mono, lo.levelDb], ['usb', 1, 0, 1, false, -6]);
    expect([h.lineOut!.source, h.lineOut!.ch, h.lineOut!.chR, h.lineOut!.mono, h.lineOut!.levelDb, h.lineOut!.usb], ['usb', 0, 1, false, -6, isTrue]);
    expect(h.lineOut!.text, 'Line out: USB 1+2 in stereo, -6 dB.');
    expect(h.lineOut!.words, 'Line out: USB 1+2 in stereo, -6 dB.');
    expect(profileFromStatus(h.profileJson).lineOut.toJson(), _hallLine, reason: "a profile built from the status keeps [line_out] (op-app's FYI)");
    // an older hub, or api_sim without --hall: no field
    final old = _status(live);
    expect(old.profile.lineOut, isNull);
    expect(profileFromStatus(old.profileJson).lineOut.isDefault, isTrue);
    expect(LineOut.fromStatus('x'), isNull);
    // level_db null = the build's level; a source a later hub adds reads as it is
    expect(LineOut.fromStatus({'source': 'usb', 'usb_channel': 2, 'level_db': null})!.levelDb, isNull);
    expect(LineOut.fromStatus({'source': 'aux'})!.source, 'aux');
  });

  test("HubLineOut.words: the hub's line, else the same words from its fields", () {
    HubLineOut l(Map<String, Object?> m) => HubLineOut.fromJson(m)!;
    expect(l({'state': 'on', 'source': 'usb', 'usb_channel': 0, 'usb_channel_r': 1, 'mono': true, 'level_db': -6}).words, 'Line out: USB 1+2 (mono), -6 dB.');
    expect(l({'state': 'on', 'source': 'usb', 'usb_channel': 2, 'usb_channel_r': -1, 'mono': true}).words, 'Line out: USB 3 (mono).');
    expect(l({'state': 'on', 'source': 'stream', 'stream': 2, 'name': 'Cinema EL', 'mono': false, 'muted': true}).words, 'Line out: Cinema EL in stereo, muted.');
    expect(l({'state': 'off'}).words, 'Line out: off.');
    expect(l({'state': 'error'}).words, 'Line out: the board does not answer.');
    expect(l({'state': 'on', 'text': 'Line out: USB 3+4 in stereo.'}).words, 'Line out: USB 3+4 in stereo.');
  });

  test('playsSame: what the source uses; the stream number with another source and mono without a right channel do not count', () {
    final a = LineOut(source: lineSrcUsb, usbChannel: 0, usbChannelR: 1, levelDb: -6);
    expect(a.playsSame(LineOut(source: lineSrcUsb, usbChannel: 0, usbChannelR: 1, levelDb: -6, stream: 3)), isTrue);
    expect(a.playsSame(LineOut(source: lineSrcUsb, usbChannel: 0, usbChannelR: 1)), isFalse, reason: 'another level');
    expect(a.playsSame(LineOut(source: lineSrcUsb, usbChannel: 0, usbChannelR: 1, levelDb: -6, mono: true)), isFalse);
    expect(LineOut(source: lineSrcUsb, usbChannel: 2).playsSame(LineOut(source: lineSrcUsb, usbChannel: 2, mono: true)), isTrue);
    expect(LineOut().playsSame(LineOut(stream: 0)), isTrue);
    expect(LineOut(stream: 2).playsSame(LineOut()), isFalse);
    expect(LineOut(source: lineSrcOff, stream: 4).playsSame(LineOut(source: lineSrcOff)), isTrue);
  });

  group('after the between-films apply', () {
    late DateTime clock;
    late List<Msg> said;
    late List<String> logged;
    late _Hub hub;
    late BroadcastNamer namer;
    final live = defaultProfile('Cinema', 8);
    const show = Show(items: [], extra: {'hall_line_out': {'level_db': -6}});
    final st = PlayerState(engine: const EngineStatus(EngineHealth.ready), show: show, lead: const LeadInfo(leadMs: 0, tMs: 0, tFromHub: false, lagMs: 0));

    setUp(() async {
      clock = DateTime.utc(2026, 11, 4, 19);
      said = [];
      logged = [];
      // the names are there already: only the hall row goes
      final film = filmNamesOf(_item);
      hub = _Hub(setProfileTexts(serializeProfile(live), namesChanges(live, film).changes));
      namer = BroadcastNamer(
          control: () => hub,
          report: (m, {required ok}) => said.add(m),
          log: (t, d) => logged.add(t),
          now: () => clock,
          planOf: (s, k) => planSettingsOf(s, k.hub));
      final r = await namer.prepareFor(_item, _kit(_status(live)), show: show, deadline: clock.add(const Duration(seconds: 5)));
      expect(r!.kind, NamesResultKind.applied, reason: '${r.why?.en}');
      expect(r.plan!.lineOut!.toJson(), _hallLine);
    });

    test('the hub took it: logged, nothing said', () {
      namer.onState(st, _kit(_status(live, profileLine: _hallLine)), show: show);
      expect(logged, contains('hall_line_taken'));
      expect(said, isEmpty);
      clock = clock.add(const Duration(seconds: 30));
      namer.onState(st, _kit(_status(live, profileLine: {..._hallLine, 'usb_channel': 4})), show: show);
      expect(said, isEmpty, reason: 'read back once per apply; a later change is the pre-show check\'s');
    });

    test("it differs: a snapshot from before the apply waits; after 5 s one calm line with the hub's own words", () {
      final before = _kit(_status(live, profileLine: LineOut().toJson()));
      namer.onState(st, before, show: show);
      clock = clock.add(const Duration(seconds: 4));
      namer.onState(st, before, show: show);
      expect(said, isEmpty);
      clock = clock.add(const Duration(seconds: 2));
      namer.onState(st, before, show: show);
      expect(logged, contains('hall_line_not_taken'));
      final m = said.single;
      expect(m.code, 'names.hall_line_not_taken');
      expect(m.en, "The hall's speakers for Pairs: Inclusia did not take the film's hall row (Line out: USB 1+2 in stereo, -6 dB). "
          'Inclusia says: Line out: Cinema INT (mono), -6 dB.');
      expect(m.args['wrote'], _hallLine);
      expect((m.args['line']! as Map)['text'], 'Line out: Cinema INT (mono), -6 dB.');
      clock = clock.add(const Duration(seconds: 10));
      namer.onState(st, before, show: show);
      expect(said, hasLength(1), reason: 'said once');
    });

    test('a hub that does not write status.profile.line_out: logged only', () {
      final old = _kit(_status(live));
      namer.onState(st, old, show: show);
      clock = clock.add(const Duration(seconds: 6));
      namer.onState(st, old, show: show);
      expect(logged, contains('hall_line_not_read_back'));
      expect(said, isEmpty);
    });

    test('offline meanwhile: waits for the hub', () {
      clock = clock.add(const Duration(seconds: 20));
      namer.onState(st, const KitView(configured: true, online: false), show: show);
      expect(said, isEmpty);
      namer.onState(st, _kit(_status(live, profileLine: _hallLine)), show: show);
      expect(logged, contains('hall_line_taken'), reason: 'the first snapshot after: it has it');
    });
  });
}
