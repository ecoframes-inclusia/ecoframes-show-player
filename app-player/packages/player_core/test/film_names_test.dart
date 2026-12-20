// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// P11o (U16): the broadcast names follow each film between films (the design notes of the player "Version
/// 0.24.0 (P11o)"): what a film brings ([filmNamesOf]: confirmed or sure masters only, a slot
/// without its own version, why not), the program info from a track's own title, what changes on the
/// hub ([namesChanges]: only the changed broadcasts, the hall's own word), the profile's text with
/// only those keys changed ([setBroadcastTexts]), and when it may run ([decideNames]). The hub itself:
/// kit_names_api_sim_test.dart.
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'tracks_support.dart';

const _lead = LeadInfo(leadMs: 0, tMs: 0, tFromHub: false, lagMs: 0);

Map<String, Object?> _b(String slot, List<int> usb, String role, String? lang, String name, String info,
        {String status = 'ok', String? how = 'ok', String? title}) =>
    {
      'slot': slot,
      'usb': usb,
      'role': role,
      'language': lang,
      'stream': null,
      'status': status,
      'how': ?how,
      'track_title': ?title,
      'name': name,
      'program_info': info,
      'el': '',
    };

/// Film A: the four usual versions (original English, Greek dub, Greek AD, Greek kids).
final _aBroadcasts = [
  _b('INT', [1, 2], 'original', 'eng', 'Cinema INT', 'Original version'),
  _b('EL', [3, 4], 'dub', 'ell', 'Cinema EL', 'Ελληνικά'),
  _b('AD', [5, 6], 'ad', 'ell', 'Cinema AD', 'Ακουστική περιγραφή'),
  _b('KIDS', [7, 8], 'kids', 'ell', 'Cinema KIDS', 'Παιδική εκδοχή'),
];

/// Film B: French, a Greek dub, no AD (the original there), clear dialogue instead of kids.
final _bBroadcasts = [
  _b('INT', [1, 2], 'original', 'fra', 'Cinema INT', 'Version originale'),
  _b('EL', [3, 4], 'dub', 'ell', 'Cinema EL', 'Ελληνικά'),
  _b('AD', [5, 6], 'original', 'fra', 'Cinema AD', 'Πρωτότυπη εκδοχή (χωρίς δική της)', how: 'filled from INT'),
  _b('KIDS', [7, 8], 'hoh', 'ell', 'Cinema CLEAR', 'Καθαρός διάλογος (βαρήκοοι)'),
];

ShowItem _film(String id, List<Map<String, Object?>> bs,
        {bool confirmed = true, bool master = true, int? size, SplitInfo? split, List<String> conflicts = const []}) =>
    ShowItem(id: id, film: '$id.mkv', title: id, split: split, extra: {
      'film_tracks': {
        'confirmed': confirmed,
        'read_by': 'ffprobe+tracks.json',
        'master': master,
        'size': size,
        'broadcasts': bs,
        if (conflicts.isNotEmpty) 'conflicts': conflicts,
      },
    });

ShowProfile _after(ShowProfile live, List<NameChange> changes) {
  final p = live.copy();
  for (final c in changes) {
    final b = p.broadcasts[c.broadcast - 1]
      ..name = c.name
      ..programInfo = c.programInfo
      ..lang = c.lang;
    if (c.enable != null) b.enabled = c.enable!;
  }
  return p;
}

Map<String, Object?> _status(
        {String state = 'on_air', double usbHold = -120, Map<String, Object?>? apply, List<Object?>? broadcasts, List<bool>? links}) =>
    {
      if (links != null)
        'transmitters': [
          for (final (i, up) in links.indexed) {'board': 'AB'[i], 'state': up ? 'ready' : 'offline', 'link_up': up},
        ],
      'uptime_ms': 1000,
      'state': state,
      'on_air': state != 'setup',
      'usb': {
        'mounted': true,
        'state': 'streaming',
        'channels': 8,
        'inputs': [for (var c = 0; c < 8; c++) {'ch': c, 'rms_dbfs': -120.0, 'peak_dbfs': usbHold, 'hold_dbfs': usbHold}],
      },
      'broadcasts': broadcasts ?? const [],
      'apply': ?apply,
      'profile': {'name': 'Cinema', 'broadcasts': broadcasts ?? const []},
    };

KitView _kit(
        {String state = 'on_air', double usbHold = -120, Map<String, Object?>? apply, bool online = true, bool profiles = true, List<bool>? links}) =>
    KitView(
      configured: true,
      url: Uri.parse('http://127.0.0.1:8810'),
      online: online,
      profiles: profiles,
      hub: HubStatus.fromJson(_status(state: state, usbHold: usbHold, apply: apply, links: links), const {}),
    );

void main() {
  final rules = repoRules();

  // 0.57.4 (U, 2026-11-24 22:3x: "when two spots are playing the one after the other ... i miss a few
  // milliseconds of audio at the beginning"): a run of Original-only items keeps the run's names
  group('U: a run of Original-only items', () {
    ShowItem spot(String id, {EndAction end = EndAction.next}) => ShowItem(id: id, film: '$id.mp4', title: id, endAction: end, extra: {
          'film_tracks': {
            'confirmed': true,
            'read_by': 'ffprobe',
            'broadcasts': [
              _b('INT', [1, 2], 'original', 'eng', 'EN - ORIG', 'Original version'),
              _b('EL', [3], 'original', 'eng', 'EN - ORIG', '', how: 'filled from INT'),
              _b('AD', [4], 'original', 'eng', 'EN - ORIG', '', how: 'filled from INT'),
            ],
          },
        });
    final film = _film('feature', _aBroadcasts);
    PlayerState ended(Show s, int i) => PlayerState(
        engine: const EngineStatus(EngineHealth.ready), show: s, lead: _lead, output: Output.film, itemIndex: i, ended: true, paused: true);

    test('the next spot after a spot that ended by itself: kept; after a film of versions, or not by itself: applied', () {
      final s = Show(items: [spot('trailer'), spot('air'), spot('sponsor1', end: EndAction.cueNext), spot('sponsor2'), film]);
      expect(originalOnly(s.items[0]), isTrue);
      expect(originalOnly(film), isFalse);
      expect(inOriginalOnlyRun(ended(s, 0), 1), isTrue, reason: 'trailer -> air');
      expect(inOriginalOnlyRun(ended(s, 2), 3), isFalse, reason: 'sponsor1 waits for GO: the next is not a run');
      expect(inOriginalOnlyRun(ended(s, 3), 4), isFalse, reason: 'the feature has its own versions: its names go');
      expect(inOriginalOnlyRun(ended(s, 0), 2), isFalse, reason: 'not the next item');
      final playing = PlayerState(engine: const EngineStatus(EngineHealth.ready), show: s, lead: _lead, output: Output.film, itemIndex: 0);
      expect(inOriginalOnlyRun(playing, 1), isFalse, reason: 'the item before has not ended');
    });

    // 0.57.7 (the rehearsal of 2026-11-25 14:01: kept_in_run logged, the names applied all the same)
    test('0.57.7: the namer marks the next spot of a run itself, keeps it once loaded, lets it go after the run', () {
      final logs = <(String, Map<String, Object?>)>[];
      final namer = BroadcastNamer(control: () => null, report: (m, {required ok}) {}, log: (t, d) => logs.add((t, d)));
      final s = Show(items: [spot('trailer'), spot('air'), film]);
      final kit = _kit();
      PlayerState loaded(int i) =>
          PlayerState(engine: const EngineStatus(EngineHealth.ready), show: s, lead: _lead, output: Output.film, itemIndex: i, paused: true);
      namer.onState(loaded(0), kit, show: s);
      expect(namer.keepsRunNames('air'), isFalse, reason: 'the trailer has not ended');
      namer.onState(ended(s, 0), kit, show: s);
      expect(namer.keepsRunNames('air'), isTrue, reason: 'trailer ended by itself: air keeps the run');
      namer.onState(loaded(1), kit, show: s);
      expect(namer.keepsRunNames('air'), isTrue, reason: 'loaded: still the run (its plan only)');
      namer.onState(ended(s, 1), kit, show: s);
      expect(namer.keepsRunNames(film.id), isFalse, reason: 'the feature has its own versions: its names go');
      namer.onState(loaded(2), kit, show: s);
      expect(namer.keepsRunNames('air'), isFalse, reason: 'the run is over');
      expect([for (final (t, d) in logs) if (t == 'film_names_run_kept') d['item']], ['air']);
      // the app's own path marks it too (services, before the start)
      namer.keepRunNames('air');
      expect(namer.keepsRunNames('air'), isTrue);
    });
  });

  group('what a film brings', () {
    test('a confirmed master: its four names, program info and languages by USB channel', () {
      final f = filmNamesOf(_film('A', _aBroadcasts));
      expect(f.ready, isTrue);
      expect([for (final s in f.slots) (s.slot, s.usbChannel, s.name, s.lang)],
          [('INT', 0, 'Cinema INT', 'eng'), ('EL', 2, 'Cinema EL', 'ell'), ('AD', 4, 'Cinema AD', 'ell'), ('KIDS', 6, 'Cinema KIDS', 'ell')]);
    });

    test('a slot without its own version keeps its name and says it carries the original', () {
      final f = filmNamesOf(_film('B', _bBroadcasts));
      final ad = f.slots.firstWhere((s) => s.slot == 'AD');
      expect((ad.name, ad.own, ad.lang), ('Cinema AD', false, 'fra'));
      expect(ad.programInfo, 'Πρωτότυπη εκδοχή (χωρίς δική της)');
      // an older record without its words gets the same idea in English
      final old = [..._bBroadcasts]..[2] = _b('AD', [5, 6], 'original', null, '', '', how: 'filled from INT');
      final o = filmNamesOf(_film('B', old)).slots.firstWhere((s) => s.slot == 'AD');
      expect((o.name, o.programInfo, o.lang), ('Cinema AD', 'Version originale (no own version)', 'fra'));
    });

    test('sure without a confirmation is enough; a guess, a conflict, no record, not a master, another size are not', () {
      expect(filmNamesOf(_film('A', _aBroadcasts, confirmed: false)).ready, isTrue);
      final guess = [..._aBroadcasts]..[3] = _b('KIDS', [7, 8], 'kids', 'ell', 'Cinema KIDS', '', status: 'proposal', how: null);
      expect(filmNamesOf(_film('A', guess, confirmed: false)).why!.code, 'names.why.unconfirmed');
      expect(filmNamesOf(_film('A', guess)).ready, isTrue, reason: 'the operator confirmed it');
      expect(filmNamesOf(_film('A', _aBroadcasts, confirmed: false, conflicts: ['two originals'])).why!.code, 'names.why.unconfirmed');
      expect(filmNamesOf(const ShowItem(id: 'x', film: 'x.mkv')).why!.code, 'names.why.not_read');
      // 0.38.0 (P12e): one track (not a master, not live) is named after that track on the first broadcast; 0.41.0
      // (P12h): it plays there only (the one-track mapping), so the others carry nothing ("Not in this film")
      final one = filmNamesOf(_film('A', _aBroadcasts, master: false));
      expect(one.ready, isTrue);
      final n = one.slots.first.name;
      expect([for (final s in one.slots) (s.name, s.own, s.silent)], [(n, true, false), ('', false, true), ('', false, true), ('', false, true)]);
      expect([for (final s in one.slots) s.usbChannel], [0, 2, 4, 6]);
      expect(filmNamesOf(_film('A', _aBroadcasts, size: 100), fileSize: 101).why!.code, 'names.why.changed');
      expect(filmNamesOf(_film('A', _aBroadcasts, size: 100), fileSize: 100).ready, isTrue);
      expect(filmNamesOf(ShowItem.intermissionItem(id: 'i')).why!.code, 'names.why.not_film');
    });
  });

  group("the program info from the track's own title (our request, 2026-10-05)", () {
    const dub = BroadcastName(name: 'Cinema EL', programInfo: 'Greek version', el: 'Μεταγλώττιση (Ελληνικά)');
    test('a title that says something is the program info; the name stays short', () {
      final n = programInfoFor(dub, 'Ελληνικά - μεταγλώττιση', rules, hall: 'ell')!;
      expect((n.name, n.programInfo), ('Cinema EL', 'Ελληνικά - μεταγλώττιση'));
      expect(programInfoFor(dub, 'Audio description', rules, hall: 'eng')!.programInfo, 'Audio description');
    });

    test('a generic title, a handler name or only a language: the Greek label in a Greek hall, else English', () {
      for (final t in [null, '', 'Track 2', 'Stereo', 'Surround 5.1', 'SoundHandler', 'Apple Sound Media Handler', 'Ελληνικά', 'English 2.0', 'gre', 'und']) {
        expect(programInfoFor(dub, t, rules, hall: 'ell')!.programInfo, 'Μεταγλώττιση (Ελληνικά)', reason: '$t');
        expect(programInfoFor(dub, t, rules, hall: 'eng')!.programInfo, 'Greek version', reason: '$t');
      }
      expect(rules.usableTitle('  Hard  of hearing - clear dialogue '), 'Hard of hearing - clear dialogue');
    });

    test('a long title is cut at 63 bytes without splitting a letter; a slot carrying the original says so', () {
      final long = 'Ελληνική μεταγλώττιση με τις φωνές του θεάτρου της πόλης';
      final n = programInfoFor(dub, long, rules, hall: 'ell')!;
      expect(utf8Bytes(n.programInfo), lessThanOrEqualTo(programInfoMaxBytes));
      expect(long.startsWith(n.programInfo), isTrue);
      const intName = BroadcastName(name: 'Cinema INT', programInfo: 'Original version', el: 'Πρωτότυπη εκδοχή');
      const ad = BroadcastName(name: 'Cinema AD', programInfo: 'Original version (no own version)', el: 'Πρωτότυπη εκδοχή');
      expect(programInfoFor(ad, 'Original', rules, hall: 'ell', filled: true, intName: intName)!.programInfo,
          'Πρωτότυπη εκδοχή (χωρίς δική της)');
      expect(programInfoFor(ad, 'Original', rules, hall: 'eng', filled: true, intName: intName)!.programInfo,
          'Original version (no own version)');
    });
  });

  group('what changes on the hub', () {
    test('between two films only the broadcasts whose texts differ', () {
      final live = defaultProfile('Cinema', 8);
      final a = namesChanges(live, filmNamesOf(_film('A', _aBroadcasts)));
      expect([for (final c in a.changes) c.broadcast], [1], reason: "the default profile's EL/AD/KIDS texts are A's");
      expect(a.changes.single.programInfo, 'Original version');
      final afterA = _after(live, a.changes);
      final b = namesChanges(afterA, filmNamesOf(_film('B', _bBroadcasts)));
      expect([for (final c in b.changes) c.broadcast], [1, 3, 4]);
      // 0.52.1 (P19, our card of 2026-11-03): B has no AD of its own: broadcast 3 is switched off, its texts kept
      final ad = b.changes[1];
      expect((ad.enable, ad.name, ad.programInfo, ad.lang), (false, 'Cinema AD', 'Ακουστική περιγραφή', 'ell'));
      expect(ad.en, 'Cinema AD switched off: not used in this film');
      final kids = b.changes.last;
      // 0.46.2: the S31 takes 40 bytes of program info; the record's 50 are cut at a word
      expect((kids.oldName, kids.name, kids.programInfo), ('Cinema KIDS', 'Cinema CLEAR', 'Καθαρός διάλογος…'));
      expect(kids.en, 'Cinema KIDS -> Cinema CLEAR (Καθαρός διάλογος…)');
      expect(b.changes.first.en, 'Cinema INT (Version originale, fra)');
      // and back to A: the same three again (AD switched on again); A twice: nothing
      final afterB = _after(afterA, b.changes);
      // (0.52.1: the player switched broadcast 3 off itself, so it may switch it on: the mark in the hub's file)
      final back = namesChanges(afterB, filmNamesOf(_film('A', _aBroadcasts)), filmOff: {3}).changes;
      expect([for (final c in back) (c.broadcast, c.enable)], [(1, null), (3, true), (4, null)]);
      // without the mark it is the hall's: it stays off
      final hall = namesChanges(afterB, filmNamesOf(_film('A', _aBroadcasts)));
      expect([for (final c in hall.changes) c.broadcast], [1, 4]);
      expect(hall.profileOff, ['AD']);
      expect(namesChanges(afterA, filmNamesOf(_film('A', _aBroadcasts))).changes, isEmpty);
    });

    test("the hall's own word stays in front (Aegean INT, ...); a long one is cut to fit 32 bytes", () {
      final live = defaultProfile('Aegean', 8);
      expect(hallPrefix(live), 'Aegean ');
      final b = namesChanges(live, filmNamesOf(_film('B', _bBroadcasts)));
      expect(b.changes.map((c) => c.name), containsAll(['Aegean INT', 'Aegean CLEAR']));
      expect(withHallPrefix('Cinema CLEAR', 'Θερινός Κινηματογράφος Αιγαίου '), hasLength(lessThanOrEqualTo(32)));
      expect(utf8Bytes(withHallPrefix('Cinema CLEAR', 'Θερινός Κινηματογράφος Αιγαίου ')), lessThanOrEqualTo(32));
      expect(withHallPrefix('Cinema CLEAR', null), 'Cinema CLEAR');
      // names without a shared word keep the rules' Cinema
      final mixed = defaultProfile('Cinema', 8)..broadcasts[0].name = 'Original';
      expect(hallPrefix(mixed), isNull);
    });

    test('a 4-channel hub: USB 1..4; a slot whose broadcast the hall switched off is listed apart', () {
      final live = defaultProfile('Cinema', 4)..broadcasts[3].enabled = false;
      final four = [
        for (final (i, b) in _bBroadcasts.indexed) {...b, 'usb': [i + 1]},
      ];
      final r = namesChanges(live, filmNamesOf(_film('B', four)));
      // 0.52.1 (P19): left off (never switched on by a film) and said as such, not as a slot no broadcast plays
      expect(r.profileOff, ['KIDS']);
      expect(r.unplaced, isEmpty);
      expect([for (final c in r.changes) c.broadcast], [1, 3]);
    });

    test('ADR-0019 (P11q): an output that is not an Auracast broadcast is no broadcast; the stereo pairs leave no phone-only stream for it', () {
      final bs = [..._bBroadcasts]..[3] = {..._bBroadcasts[3], 'auracast': false};
      final f = filmNamesOf(_film('B', bs));
      expect(f.slots.last.auracast, isFalse);
      final r = namesChanges(defaultProfile('Cinema', 8), f);
      expect(r.changes.map((c) => c.slot), isNot(contains('KIDS')));
      expect(r.changes.where((c) => c.phone), isEmpty);
      expect(r.unplaced, ['KIDS'], reason: 'USB 7 is broadcast 4\'s: no phone-only stream can carry it');
    });
  });

  group("the profile's text", () {
    const ini = '; the hall\'s own notes stay\n'
        '[show]\nname = Cinema\ninput_channels = 8\n\n'
        '[broadcast.1]\nname = Cinema INT\nlang = eng\nprogram_info = International\nusb_channel = 0\nmix_with = 1\n\n'
        '[broadcast.2]\n# a comment inside\nname = Cinema EL\nlang = ell\nusb_channel = 2\nmix_with = 3\nboard = A\nslot = 1\n\n'
        '[broadcast.3]\nname = Cinema AD\nlang = ell\nprogram_info = Ακουστική περιγραφή\nusb_channel = 4\nmix_with = 5\nboard = B\nslot = 0\n'
        'encrypted = true\nbroadcast_code = 1234abcd\n\n'
        '[broadcast.4]\nname = Cinema KIDS\nlang = ell\nusb_channel = 6\nmix_with = 7\nboard = B\nslot = 1\n';

    test('only name, program_info and lang of the changed broadcasts; comments and codes stay', () {
      final live = parseProfile(ini);
      expect(live.ok, isTrue, reason: live.message);
      final r = namesChanges(live.profile, filmNamesOf(_film('B', _bBroadcasts)));
      final out = setBroadcastTexts(ini, r.changes);
      final p = parseProfile(out).profile;
      expect([for (final b in p.broadcasts) b.name], ['Cinema INT', 'Cinema EL', 'Cinema AD', 'Cinema CLEAR']);
      // 0.52.1 (P19): B's empty AD place is switched off
      expect([for (final b in p.broadcasts) b.enabled], [true, true, false, true]);
      expect(p.broadcasts[1].programInfo, 'Ελληνικά', reason: 'a key the section lacked is added');
      expect(p.broadcasts[2].broadcastCode, '1234abcd');
      expect(out, contains("; the hall's own notes stay"));
      expect(out, contains('# a comment inside'));
      expect(out, contains('lang = fra'));
      final removed = ini.split('\n').toSet().difference(out.split('\n').toSet());
      expect(removed.every((l) => RegExp(r'^(name|lang|program_info) = ').hasMatch(l)), isTrue, reason: '$removed');
      expect(out, contains('slot = 0\nencrypted = true\nbroadcast_code = 1234abcd\n$filmOffMark\nenabled = false\n'));
      expect(filmOffIn(out), {3});
      // CRLF files stay CRLF
      expect(setBroadcastTexts(ini.replaceAll('\n', '\r\n'), r.changes), contains('Cinema CLEAR\r\n'));
    });

    test('names that would not be valid are refused (two the same)', () {
      final live = parseProfile(ini).profile;
      const c = NameChange(
          broadcast: 4, slot: 'KIDS', oldName: 'Cinema KIDS', oldProgramInfo: '', oldLang: 'ell', name: 'Cinema EL', programInfo: '', lang: 'ell');
      expect(live.broadcasts[1].name, 'Cinema EL');
      expect(() => setBroadcastTexts(ini, [c]), throwsFormatException);
    });
  });

  group('when it may run', () {
    final show = Show(items: [_film('A', _aBroadcasts), _film('B', _bBroadcasts, split: const SplitInfo(group: 'g', part: 2, of: 2))]);
    PlayerState st({int item = 0, bool paused = true, bool started = false, bool ended = false, Output output = Output.film, int? armed}) =>
        PlayerState(
          engine: const EngineStatus(EngineHealth.ready),
          show: show,
          lead: _lead,
          output: output,
          itemIndex: output == Output.film ? item : null,
          paused: paused,
          started: started,
          ended: ended,
          armedIndex: armed,
        );
    NamesGate gate(PlayerState s, KitView k, {bool auto = true, Duration? toStart}) => decideNames(s, k, auto: auto, toStart: toStart).gate;

    test('a film loaded or armed, nothing playing, the hub quiet: go', () {
      expect(gate(st(), _kit()), NamesGate.go);
      expect(gate(st(armed: 0), _kit(), toStart: const Duration(minutes: 15)), NamesGate.go);
      expect(gate(st(), _kit(state: 'setup')), NamesGate.go);
    });

    test('never while a film plays or has played, in its last frame, for the second part of a split film, too close to its start', () {
      expect(gate(st(paused: false, started: true), _kit()), NamesGate.never);
      expect(gate(st(started: true), _kit()), NamesGate.never, reason: 'paused in the middle');
      expect(gate(st(ended: true), _kit()), NamesGate.never);
      expect(gate(st(item: 1), _kit()), NamesGate.never);
      final close = decideNames(st(armed: 0), _kit(), auto: true, toStart: const Duration(seconds: 12));
      expect((close.gate, close.why!.code), (NamesGate.never, 'names.gate.too_close'));
    });

    test('waits for a push, sound on USB, an offline hub (show mode only on a hub that refused it); never without the library; nothing when off or no film', () {
      // 0.26.0: show mode takes names between films (U16, the hub's rules); a firmware before that refused
      expect(gate(st(), _kit(state: 'show')), NamesGate.go);
      expect(decideNames(st(), _kit(state: 'show'), auto: true, showModeLocked: true).why!.code, 'names.gate.show_mode');
      expect(gate(st(), _kit(state: 'show', usbHold: -30)), NamesGate.wait);
      expect(gate(st(), _kit(apply: {'id': 3, 'what': 'x', 'started_ms': 1, 'finished_ms': 0, 'boards': const [{'board': 'A', 'state': 'sending'}]})),
          NamesGate.wait);
      expect(gate(st(), _kit(apply: {'id': 3, 'what': 'x', 'started_ms': 1, 'finished_ms': 900, 'boards': const []})), NamesGate.go);
      final loud = decideNames(st(), _kit(usbHold: -30), auto: true);
      expect(loud.gate, NamesGate.wait);
      expect(loud.why!.args['channels'], [1, 2, 3, 4, 5, 6, 7, 8]);
      expect(gate(st(), _kit(usbHold: -70)), NamesGate.go, reason: 'below -60 dBFS is quiet');
      expect(gate(st(), _kit(online: false)), NamesGate.wait);
      expect(gate(st(), _kit(profiles: false)), NamesGate.never);
      expect(gate(st(), _kit(), auto: false), NamesGate.idle);
      expect(gate(st(output: Output.holding), _kit()), NamesGate.idle);
      expect(gate(st(), KitView.notConfigured), NamesGate.idle);
    });

    test("a push waiting only on boards without a link does not hold the names (our kit without S31s)", () {
      Map<String, Object?> push(List<String> states) => {
            'id': 1,
            'what': 'Profile "Cinema"',
            'started_ms': 1171,
            'finished_ms': 0,
            'boards': [for (final (i, s) in states.indexed) {'board': 'AB'[i], 'state': s}],
          };
      // our kit: both boards waiting, both offline, for ever
      var k = _kit(apply: push(['waiting', 'waiting']), links: [false, false]);
      expect(pushRunning(k.hub!), isFalse);
      expect(boardsOffline(k.hub!), isTrue);
      expect(gate(st(), k), NamesGate.go);
      // a board sending, or waiting with its link up (about to send): wait
      expect(gate(st(), _kit(apply: push(['sending', 'waiting']), links: [true, false])), NamesGate.wait);
      expect(gate(st(), _kit(apply: push(['done', 'waiting']), links: [true, true])), NamesGate.wait);
      // one board done, the other away: go, and the boards are not all offline
      k = _kit(apply: push(['done', 'waiting']), links: [true, false]);
      expect((gate(st(), k), boardsOffline(k.hub!)), (NamesGate.go, false));
      // an older hub without transmitters in its status: waiting means no link
      expect(gate(st(), _kit(apply: push(['waiting', 'waiting']))), NamesGate.go);
    });

    test('the show setting: absent or true = on', () {
      expect(autoBroadcastNames(const Show()), isTrue);
      expect(autoBroadcastNames(const Show(extra: {'auto_broadcast_names': false})), isFalse);
    });
  });

  test('the operator line in English', () {
    final b = namesChanges(_after(defaultProfile('Cinema', 8), namesChanges(defaultProfile('Cinema', 8), filmNamesOf(_film('A', _aBroadcasts))).changes),
        filmNamesOf(_film('B', _bBroadcasts)));
    final m = namesMessage('B', NamesResult(NamesResultKind.applied, changes: b.changes));
    expect(m.code, 'names.applied');
    expect(m.en, startsWith('Broadcast names for B: Cinema INT (Version originale, fra); '));
    // 0.52.1 (P19): the AD place is switched off (it stops, it does not restart)
    expect(m.en, contains('; Cinema AD switched off: not used in this film; '));
    expect(m.en, endsWith('Those 2 broadcasts restart for a few seconds.'));
    final off = namesMessage('B', NamesResult(NamesResultKind.applied, changes: b.changes, boardsOffline: true));
    expect(off.code, 'names.applied_offline');
    expect(off.en, contains("Inclusia's Auracast boards are offline: the names are for the phones now"));
    final n = namesMessage('B', const NamesResult(NamesResultKind.notApplied,
        why: Msg('names.gate.show_mode', 'Inclusia is in show mode (its settings are locked)'), kept: ['Cinema INT', 'Cinema EL']));
    expect(n.en, 'Broadcast names for B not changed: Inclusia is in show mode (its settings are locked). They stay: Cinema INT, Cinema EL.');
  });
}
