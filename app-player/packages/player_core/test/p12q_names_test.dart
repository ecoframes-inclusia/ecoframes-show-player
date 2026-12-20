// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.46.0 (P12q; a request of 2026-10-24): what the Show Player writes into Inclusia's profile
/// between films: the film's languages as ISO 639-3 (a container's ISO 639-2/B `gre` or BCP 47 `pt-BR`: ell, por), and
/// on the kit with one S31 (Option A) all four Auracast broadcasts onto its board, slots 0..3. api_sim's simulated hub
/// sends two slots per board and refuses slot 2 on apply (a stereo I2S build), so the hub is a fake KitControl here.
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

Map<String, Object?> _v(String slot, List<int> usb, String lang, String name, String info) => {
      'slot': slot,
      'usb': usb,
      'role': 'dub',
      'language': lang,
      'status': 'ok',
      'how': 'ok',
      'name': name,
      'program_info': info,
      'el': '',
    };

ShowItem _film(String id, List<Map<String, Object?>> bs) => ShowItem(id: id, film: '$id.mkv', title: id, extra: {
      'film_tracks': {'confirmed': true, 'read_by': 'ffprobe+tracks.json', 'master': true, 'broadcasts': bs},
    });

/// An MKV's tags as tracks.json may carry them: ISO 639-2/B and BCP 47.
final _tagged = [
  _v('INT', [1], 'eng', 'Cinema INT', 'Original version'),
  _v('EL', [2], 'gre', 'Cinema EL', 'Ελληνικά'),
  _v('AD', [3], 'pt-BR', 'Cinema PT-BR', 'Português (Brasil)'),
  _v('KIDS', [4], 'ger', 'Cinema DE', 'Deutsch'),
];

HubTransmitter _tx(String board, {bool up = true, int slots = 4}) =>
    HubTransmitter(board: board, state: up ? 'ready' : 'offline', linkUp: up, slots: [for (var i = 0; i < slots; i++) const HubSlot('on_air', 0, 0)]);

HubStatus _hub(List<HubTransmitter> t) => HubStatus.fromJson({
      'state': 'on_air',
      'transmitters': [
        for (final x in t)
          {
            'board': x.board,
            'state': x.state,
            'link_up': x.linkUp,
            'status': {'slots': [for (final _ in x.slots) {'state': 'on_air', 'sent': 0, 'late': 0}]},
          }
      ],
    }, null);

/// The hub: profile.ini as [text]; a save keeps the text; an apply is done (its question answered by the player's
/// rule: [answer] records what the player said).
class _Hub extends KitControl {
  _Hub(this.text) : super(KitClient(Uri.parse('http://127.0.0.1:9')), log: (_, _) {});

  String text;
  String? saved;
  final requests = <KitCommand>[];
  HubQuestion? question;
  bool? answer;

  @override
  Future<({String? text, KitOutcome? error})> readProfile(String name, {Future<String?> Function(Msg reason)? askPin}) async =>
      (text: text, error: null);

  @override
  Future<KitOutcome> run(KitRequest r,
      {String? filmLoaded, required Future<bool> Function(KitQuestion q) ask, Future<String?> Function(Msg reason)? askPin}) async {
    requests.add(r.command);
    if (r.command == KitCommand.profileSave) {
      saved = r.text;
      return const KitOutcome(KitOutcomeKind.done, 'saved');
    }
    final q = question;
    if (q != null) answer = await ask(q);
    return const KitOutcome(KitOutcomeKind.done, 'applied', body: {'apply': 7});
  }
}

void main() {
  test('the film\'s language tags become ISO 639-3 (gre -> ell, pt-BR -> por, ger -> deu); the profile gets them', () {
    final f = filmNamesOf(_film('M', _tagged));
    expect(f.ready, isTrue);
    expect([for (final s in f.slots) s.lang], ['eng', 'ell', 'por', 'deu']);
    final live = defaultProfile('Cinema');
    final r = namesChanges(live, f);
    final out = setProfileTexts(serializeProfile(live), r.changes);
    final p = parseProfile(out);
    expect(p.ok, isTrue, reason: p.message);
    expect(p.langNormalised, 0, reason: 'written as the hub stores it');
    expect([for (final b in p.profile.broadcasts) b.lang], ['eng', 'ell', 'por', 'deu']);
    // a tag that is no language code leaves the hub's
    expect(filmNamesOf(_film('X', [_v('INT', [1], 'Greek', 'Cinema INT', 'Original')])).slots.single.lang, '');
  });

  test('oneBoardOf: one S31 with its link and four slots; two, none or a two-slot build: null', () {
    expect(oneBoardOf(_hub([_tx('A'), _tx('B', up: false)])), 'A');
    expect(oneBoardOf(_hub([_tx('A', up: false), _tx('B')])), 'B');
    expect(oneBoardOf(_hub([_tx('A')])), 'A');
    expect(oneBoardOf(_hub([_tx('A'), _tx('B')])), isNull, reason: 'two S31s');
    expect(oneBoardOf(_hub([_tx('A', up: false), _tx('B', up: false)])), isNull, reason: 'none');
    expect(oneBoardOf(_hub([_tx('A', slots: 2), _tx('B', up: false)])), isNull, reason: 'a two-slot build');
    expect(oneBoardOf(_hub([])), isNull);
  });

  test('setProfileTexts(ontoBoard: A): every broadcast with a section onto board A, slots 0..3; nothing else changes', () {
    final live = defaultProfile('Cinema');
    final text = serializeProfile(live);
    final out = setProfileTexts(text, const [], ontoBoard: 'A');
    final p = parseProfile(out);
    expect(p.ok, isTrue, reason: p.message);
    final want = live.copy();
    ontoOneBoard(want, 'A');
    expect(p.profile.toJson(), want.toJson());
    expect(out, docBlockOneBoard());
    // a file without [broadcast.4] keeps it off (no section made for it)
    final three = text.substring(0, text.indexOf('[broadcast.4]')) + text.substring(text.indexOf('[multicast]'));
    final p3 = parseProfile(setProfileTexts(three, const [], ontoBoard: 'A'));
    expect(p3.ok, isTrue, reason: p3.message);
    expect([for (final b in p3.profile.broadcasts) (b.enabled, b.board, b.slot)], [(true, 'A', 0), (true, 'A', 1), (true, 'A', 2), (false, 'B', 1)]);
  });

  test('the one-S31 kit between films: the names and the move in one profile, the moved broadcasts may restart', () async {
    final hub = _Hub(serializeProfile(defaultProfile('Cinema')));
    // (the moved broadcasts 3 and 4 restart; the hub's question names them)
    hub.question = HubQuestion(KitRequest.profile(KitCommand.profileApply, KitControl.profileName),
        confirmText: 'Apply?', impact: const ['bcast'], restarts: const [3, 4]);
    final r = await applyFilmNames(hub, filmNamesOf(_film('M', _tagged)), oneBoard: 'A');
    expect(r.kind, NamesResultKind.applied, reason: '${r.why?.en}');
    expect(r.onBoard, 'A');
    expect(hub.answer, isTrue, reason: 'broadcasts 3 and 4 restart for the move');
    final p = parseProfile(hub.saved!).profile;
    expect([for (final b in p.broadcasts) '${b.board}${b.slot}'], ['A0', 'A1', 'A2', 'A3']);
    expect([for (final b in p.broadcasts) b.lang], ['eng', 'ell', 'por', 'deu']);
    final m = namesMessage('M', r);
    expect(m.en, endsWith('The broadcasts moved onto transmitter module 1 (board A, slots 0..3: one S31).'));
    expect(m.args['on_board'], 'A');
  });

  test('the move alone (the names are there): its own message; already on one board, or in show mode: no move', () async {
    final names = filmNamesOf(_film('M', _tagged));
    final named = parseProfile(setProfileTexts(serializeProfile(defaultProfile('Cinema')), namesChanges(defaultProfile('Cinema'), names).changes))
        .profile;
    final hub = _Hub(serializeProfile(named));
    final r = await applyFilmNames(hub, names, oneBoard: 'A');
    expect(r.kind, NamesResultKind.applied);
    expect(r.changes, isEmpty);
    expect(namesMessage('M', r).code, 'names.on_board');
    expect(namesMessage('M', r).en, startsWith("Inclusia's broadcasts are now on transmitter module 1 alone (board A, slots 0..3"));
    // the hub now has them on board A: the same film again changes nothing
    final again = _Hub(hub.saved!);
    expect((await applyFilmNames(again, names, oneBoard: 'A')).kind, NamesResultKind.same);
    expect(again.saved, isNull);
    // in Inclusia's show mode the boards stay (the hub takes names only)
    final show = _Hub(serializeProfile(named));
    expect((await applyFilmNames(show, names, oneBoard: 'A', showMode: true)).kind, NamesResultKind.same);
    // two S31s (no oneBoard): the boards stay
    final two = _Hub(serializeProfile(named));
    expect((await applyFilmNames(two, names)).kind, NamesResultKind.same);
  });
}

/// The default profile after ontoOneBoard(A), as setProfileTexts writes it from the default's file.
String docBlockOneBoard() {
  final p = defaultProfile('Cinema');
  ontoOneBoard(p, 'A');
  return serializeProfile(p);
}
