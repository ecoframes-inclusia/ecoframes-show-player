// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// P11q (ADR-0019 point 2, U16): a film's phone-only versions name the profile's phone-only streams
/// ([phone.N]) between films: switched on for a version, off when the film has none for them; in
/// Inclusia's show mode only the texts change (no stream switched; an unused one "not in this film"),
/// so the hub's rule names_only holds. The hub itself: kit_names_phone_api_sim_test.dart.
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

Map<String, Object?> _v(String slot, List<int> usb, String role, String lang, String name, String info, {int? phone}) => {
      'slot': slot,
      'usb': usb,
      'role': role,
      'language': lang,
      'status': 'ok',
      'how': 'ok',
      'name': name,
      'program_info': info,
      'el': '',
      if (phone != null) 'auracast': false,
      'phone': ?phone,
    };

/// Film M: eight mono versions, four on Auracast and two to the phones only.
final _m = [
  _v('INT', [1], 'original', 'eng', 'Cinema INT', 'Original version'),
  _v('EL', [2], 'dub', 'ell', 'Cinema EL', 'Ελληνικά - μεταγλώττιση'),
  _v('AD', [3], 'ad', 'ell', 'Cinema AD', 'Ακουστική περιγραφή'),
  _v('KIDS', [4], 'kids', 'ell', 'Cinema KIDS', 'Παιδική εκδοχή'),
  _v('CLEAR', [5], 'hoh', 'ell', 'Cinema CLEAR', 'Καθαροί διάλογοι', phone: 1),
  _v('FR', [6], 'dub', 'fra', 'Cinema FR', 'Version française', phone: 2),
];

/// Film N: the four Auracast versions only.
final _n = _m.take(4).toList();

ShowItem _film(String id, List<Map<String, Object?>> bs) => ShowItem(id: id, film: '$id.mkv', title: id, extra: {
      'film_tracks': {'confirmed': true, 'read_by': 'ffprobe+tracks.json', 'master': true, 'broadcasts': bs},
    });

ShowProfile _applied(ShowProfile live, List<NameChange> changes) {
  final p = live.copy();
  for (final c in changes) {
    if (c.phone) {
      final ph = p.phones[c.broadcast - 1]
        ..name = c.name
        ..programInfo = c.programInfo
        ..lang = c.lang;
      if (c.enable != null) ph.enabled = c.enable!;
    } else {
      p.broadcasts[c.broadcast - 1]
        ..name = c.name
        ..programInfo = c.programInfo
        ..lang = c.lang;
    }
  }
  return p;
}

void main() {
  test("what a film brings: its phone-only versions with the plan's [phone.N]", () {
    final f = filmNamesOf(_film('M', _m));
    expect(f.ready, isTrue);
    expect([for (final s in f.slots) (s.slot, s.usbChannel, s.auracast, s.phone)], [
      ('INT', 0, true, null),
      ('EL', 1, true, null),
      ('AD', 2, true, null),
      ('KIDS', 3, true, null),
      ('CLEAR', 4, false, 1),
      ('FR', 5, false, 2),
    ]);
  });

  test('a mono8 hub: the phone-only streams of the versions switched on and named; nothing restarts for them', () {
    final live = defaultMono8('Cinema');
    final r = namesChanges(live, filmNamesOf(_film('M', _m)));
    expect(r.unplaced, isEmpty);
    final phones = [for (final c in r.changes) if (c.phone) c];
    expect([for (final c in phones) (c.broadcast, c.enable, c.name, c.lang, c.programInfo)], [
      (1, true, 'Cinema CLEAR', 'ell', 'Καθαροί διάλογοι'),
      (2, true, 'Cinema FR', 'fra', 'Version française'),
    ]);
    expect(phones.first.en, 'Cinema CLEAR (Καθαροί διάλογοι, ell, phones only)');
    expect(phones.first.toJson(), containsPair('phone', 1));
    expect(phones.first.toJson().containsKey('broadcast'), isFalse);
    // the profile text: the hub's own default file gets two [phone.N] sections after [broadcast.4]
    final text = serializeProfile(live);
    final out = setProfileTexts(text, r.changes);
    final p = parseProfile(out);
    expect(p.ok, isTrue, reason: p.message);
    expect(p.profile.toJson(), _applied(live, r.changes).toJson());
    expect(out, contains('broadcast_id = 0\n\n[phone.1]\nenabled = true\nname = Cinema CLEAR\nlang = ell\nprogram_info = Καθαροί διάλογοι\n'
        'usb_channel = 4\n\n[phone.2]\nenabled = true\nname = Cinema FR\nlang = fra\nprogram_info = Version française\nusb_channel = 5\n\n[multicast]\n'));
    // the hub writes it the same way (its serializer adds the groups' lines)
    expect(serializeProfile(p.profile), contains('[phone.2]\nenabled = true\nname = Cinema FR\n'));
    expect(validateProfile(p.profile), '');
  });

  test('the next film has no phone-only versions: the streams are switched off, their names kept in the file', () {
    final live = defaultMono8('Cinema');
    final withM = _applied(live, namesChanges(live, filmNamesOf(_film('M', _m))).changes);
    final r = namesChanges(withM, filmNamesOf(_film('N', _n)));
    expect([for (final c in r.changes) (c.phone, c.broadcast, c.enable)], [(true, 1, false), (true, 2, false)]);
    expect(r.changes.first.en, 'Cinema CLEAR (phones only) switched off');
    final out = setProfileTexts(serializeProfile(withM), r.changes);
    final p = parseProfile(out).profile;
    expect([for (final ph in p.phones) ph.enabled], List.filled(maxPhoneStreamsAll, false));
    expect(p.phones[0].name, 'Cinema CLEAR');
    expect(p.phoneInUse(0), isTrue);
    // and back: switched on again, the same names
    final back = namesChanges(p, filmNamesOf(_film('M', _m)));
    expect([for (final c in back.changes) (c.broadcast, c.enable)], [(1, true), (2, true)]);
  });

  test("show mode: only the texts change (the hub's rule names_only); a stream that is off stays off, an unused one says so", () {
    final live = defaultMono8('Cinema');
    // stream 1 and 3 on from an earlier film, 2 off
    switchPhone(live, 0, true);
    live.phones[0]
      ..name = 'Cinema HI'
      ..lang = 'ell';
    switchPhone(live, 2, true);
    live.phones[2]
      ..name = 'Cinema COMM'
      ..lang = 'eng'
      ..programInfo = "Director's commentary";
    expect(validateProfile(live), '');
    final r = namesChanges(live, filmNamesOf(_film('M', _m)), showMode: true, hall: 'ell');
    expect(r.unplaced, ['FR'], reason: 'its stream (2) is off: show mode cannot switch it on');
    expect([for (final c in r.changes) if (c.phone) (c.broadcast, c.enable, c.name, c.programInfo)], [
      (1, null, 'Cinema CLEAR', 'Καθαροί διάλογοι'),
      (3, null, 'Cinema COMM', 'Δεν υπάρχει σε αυτή την ταινία'),
    ]);
    final next = parseProfile(setProfileTexts(serializeProfile(live), r.changes)).profile;
    expect(namesOnlyChanges(live, next), isEmpty);
    // said once: the same film again changes nothing
    expect(namesChanges(next, filmNamesOf(_film('M', _m)), showMode: true).changes, isEmpty);
    expect(notInThisFilm('eng'), 'Not in this film');
  });

  test('the version on a channel no phone-only stream has, or one a broadcast reads, is unplaced', () {
    final live = defaultMono8('Cinema')..phones[1].usbChannel = 7;
    final r = namesChanges(live, filmNamesOf(_film('M', _m)));
    expect(r.unplaced, ['FR'], reason: 'no phone-only stream on USB 6');
    final four = defaultProfile('Cinema', 4);
    expect(namesChanges(four, filmNamesOf(_film('M', _m))).unplaced, ['CLEAR', 'FR'], reason: 'USB 5..8 do not exist');
  });

  test('the operator line: phone-only streams alone restart nothing', () {
    final live = defaultMono8('Cinema');
    final all = namesChanges(live, filmNamesOf(_film('M', _m))).changes;
    final phones = [for (final c in all) if (c.phone) c];
    final m = namesMessage('M', NamesResult(NamesResultKind.applied, changes: phones));
    expect(m.code, 'names.applied_phones');
    expect(m.en, endsWith('Only phone-only streams change: nothing restarts.'));
    final withB = [
      const NameChange(
          broadcast: 4, slot: 'KIDS', oldName: 'Cinema KIDS', oldProgramInfo: '', oldLang: 'ell', name: 'Cinema CLEAR', programInfo: '', lang: 'ell'),
      ...phones,
    ];
    // show mode says it only when the boards refuse (BroadcastNamer, kit_names_api_sim_test.dart)
    expect(namesMessage('M', NamesResult(NamesResultKind.applied, changes: withB, showMode: true)).code, 'names.applied');
    expect(namesMessage('M', NamesResult(NamesResultKind.applied, changes: withB)).en, endsWith('That broadcast restarts for a few seconds.'));
  });
}
