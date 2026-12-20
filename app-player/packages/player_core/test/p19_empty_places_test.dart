// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// 0.52.1 (P19), our card of 2026-11-03 ("Switch empty channels off: Only the film's real versions go on air, so
// headsets list only real choices. It also saves radio time for the versions that are there."): an Auracast place a
// film has no real version for (filled from INT, missing, a stereo pair's empty place, a film that plays one track) is
// switched off between films outside show mode, its texts as the hub has them, and on again for a film that has one.
// In show mode the hub keeps every broadcast on air (ADR-0025 point 4): the names as before, and the operator hears it.
import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

Map<String, Object?> _b(String slot, List<int> usb, String role, String lang, String name, String info, {String how = 'ok', String status = 'ok'}) =>
    {'slot': slot, 'usb': usb, 'role': role, 'language': lang, 'stream': null, 'status': status, 'how': how, 'name': name, 'program_info': info, 'el': ''};

ShowItem _film(String id, List<Map<String, Object?>> bs, {bool master = true}) => ShowItem(id: id, film: '$id.mkv', title: id, extra: {
      'film_tracks': {'confirmed': true, 'read_by': 'ffprobe+tracks.json', 'master': master, 'broadcasts': bs},
    });

/// Our e4 look (2026-11-03): INT Arabic, EL Chinese, AD and KIDS without a version of their own.
final _e4 = _film('e4', [
  _b('INT', [1, 2], 'original', 'ara', 'Cinema AR', 'Arabic'),
  _b('EL', [3, 4], 'dub', 'zho', 'Cinema ZH', 'Chinese'),
  _b('AD', [5, 6], 'original', 'ara', 'Cinema AR 2', 'Arabic (no own version)', how: 'filled from INT', status: 'missing'),
  _b('KIDS', [7, 8], 'original', 'ara', 'Cinema AR 3', 'Arabic (no own version)', how: 'filled from INT'),
]);

final _fourBs = [
  _b('INT', [1, 2], 'original', 'eng', 'Cinema INT', 'Original version'),
  _b('EL', [3, 4], 'dub', 'ell', 'Cinema EL', 'Ελληνικά'),
  _b('AD', [5, 6], 'ad', 'ell', 'Cinema AD', 'Ακουστική περιγραφή'),
  _b('KIDS', [7, 8], 'kids', 'ell', 'Cinema KIDS', 'Παιδική εκδοχή'),
];
final _four = _film('four', _fourBs);

ShowProfile _after(ShowProfile live, List<NameChange> changes) {
  final p = live.copy();
  for (final c in changes) {
    final x = c.phone ? null : p.broadcasts[c.broadcast - 1];
    if (x == null) continue;
    x
      ..name = c.name
      ..programInfo = c.programInfo
      ..lang = c.lang;
    if (c.enable != null) x.enabled = c.enable!;
  }
  return p;
}

void main() {
  test('the empty places: an Auracast broadcast with no real version of its own', () {
    final f = filmNamesOf(_e4);
    expect([for (final s in f.slots) (s.slot, s.emptyPlace)], [('INT', false), ('EL', false), ('AD', true), ('KIDS', true)]);
    // a film that plays one track: every broadcast but the first carries nothing
    final one = filmNamesOf(_film('one', _fourBs, master: false));
    expect([for (final s in one.slots) s.emptyPlace], [false, true, true, true]);
  });

  test('outside show mode: switched off with their texts kept, never "AR 2"; on again for a film with four versions', () {
    final live = defaultProfile('Cinema', 8);
    final r = namesChanges(live, filmNamesOf(_e4));
    final off = [for (final c in r.changes) if (c.enable == false) c];
    expect([for (final c in off) (c.broadcast, c.slot, c.name, c.lang)], [(3, 'AD', live.broadcasts[2].name, live.broadcasts[2].lang), (4, 'KIDS', live.broadcasts[3].name, live.broadcasts[3].lang)]);
    expect(r.changes.map((c) => c.name), isNot(contains(anyOf('Cinema AR 2', 'Cinema AR 3'))));
    expect(r.onAir, isEmpty);
    final t = nameTargets(live, filmNamesOf(_e4).slots);
    expect([for (final x in t.targets) (x.index, x.off, x.keptOnAir)], [(1, false, false), (2, false, false), (3, true, false), (4, true, false)]);
    // the profile's text: enabled = false in their sections, each marked as the player's own, everything else as it was
    final ini = serializeProfile(live);
    final text = setProfileTexts(ini, r.changes);
    final out = parseProfile(text).profile;
    expect([for (final b in out.broadcasts) b.enabled], [true, true, false, false]);
    expect([for (final b in out.broadcasts) b.name].sublist(2), [live.broadcasts[2].name, live.broadcasts[3].name]);
    expect(filmOffIn(text), {3, 4});
    expect(RegExp(RegExp.escape(filmOffMark)).allMatches(text), hasLength(2));
    // e4 again: nothing to do (the places are off already)
    final afterE4 = _after(live, r.changes);
    expect(namesChanges(afterE4, filmNamesOf(_e4), filmOff: {3, 4}).changes, isEmpty);
    expect([for (final x in nameTargets(afterE4, filmNamesOf(_e4).slots, filmOff: {3, 4}).targets) x.off], [false, false, true, true]);
    // the next film has its own AD and KIDS: the broadcasts this player switched off go on again, and lose the mark
    final back = namesChanges(afterE4, filmNamesOf(_four), filmOff: filmOffIn(text));
    expect([for (final c in back.changes) if (c.enable != null) (c.broadcast, c.enable)], [(3, true), (4, true)]);
    expect(back.unplaced, isEmpty);
    expect(back.profileOff, isEmpty);
    expect(back.changes.firstWhere((c) => c.broadcast == 3).en, 'Cinema AD (Ακουστική περιγραφή, switched on)');
    final on = setProfileTexts(text, back.changes);
    expect(on, isNot(contains(filmOffMark)));
    expect(filmOffIn(on), isEmpty);
    expect([for (final b in parseProfile(on).profile.broadcasts) b.enabled], [true, true, true, true]);
  });

  test('a broadcast the hall switched off (no mark) is never switched on by a film: it stays off, and is said', () {
    final live = defaultProfile('Cinema', 8)..broadcasts[2].enabled = false;
    final r = namesChanges(live, filmNamesOf(_four));
    expect(r.changes.where((c) => c.broadcast == 3), isEmpty);
    expect(r.profileOff, ['AD']);
    expect(r.unplaced, isEmpty);
    final t = nameTargets(live, filmNamesOf(_four).slots).targets.firstWhere((x) => x.index == 3);
    expect((t.off, t.profileOff, t.change), (true, true, null));
    // the same in show mode; and a mark on a broadcast that is on again (switched on by hand) is not the player's
    expect(namesChanges(live, filmNamesOf(_four), showMode: true, showPlan: true).profileOff, ['AD']);
    final handOn = '[show]\nname = Cinema\ninput_channels = 8\n\n[broadcast.1]\nname = Cinema INT\nlang = eng\nusb_channel = 0\nmix_with = 1\n\n'
        '[broadcast.3]\nname = Cinema AD\nlang = ell\n$filmOffMark\nenabled = true\nusb_channel = 4\nmix_with = 5\n';
    expect(filmOffIn(handOn), isEmpty);
    expect(filmOffIn(handOn.replaceFirst('enabled = true', 'enabled = false')), {3});
    // the operator line names it
    final m = namesMessage('four', NamesResult(NamesResultKind.applied, changes: r.changes, profileOff: r.profileOff));
    expect(m.en, endsWith(" AD: its broadcast is switched off in Inclusia's profile, so this version does not go to Auracast headsets (Profiles, to switch it on)."));
    expect(m.args['profile_off'], ['AD']);
    // and the panel
    final p = PlannedName(index: 3, phone: false, slot: 'AD', live: 'Cinema AD', planned: 'Cinema AD', programInfo: '', state: PlannedState.applied, off: true, profileOff: true);
    expect(p.toJson()['profile_off'], isTrue);
  });

  test('in show mode: the hub keeps them on air (ADR-0025 point 4): the names as before and the words for the operator', () {
    final live = defaultProfile('Cinema', 8);
    final r = namesChanges(live, filmNamesOf(_e4), showMode: true, showPlan: true);
    expect(r.changes.where((c) => c.enable != null), isEmpty, reason: 'no broadcast is switched on or off in show mode');
    expect(r.onAir, ['AD', 'KIDS']);
    final m = namesMessage('e4', NamesResult(NamesResultKind.applied, changes: r.changes, showMode: true, onAir: r.onAir));
    expect(m.en, endsWith(' AD, KIDS: not used in this film; Inclusia keeps them on air in show mode.'));
    expect(m.args['on_air'], ['AD', 'KIDS']);
    expect(namesMessage('e4', const NamesResult(NamesResultKind.same, onAir: ['AD'])).en,
        'Broadcast names for e4: Inclusia already has them. AD: not used in this film; Inclusia keeps it on air in show mode.');
    expect(namesMessage('e4', const NamesResult(NamesResultKind.notApplied, why: Msg('text', 'x'), onAir: ['AD'])).en, isNot(contains('on air')));
    // a broadcast an earlier film switched off stays off in show mode: the film's version there is not played (back on
    // between films outside show mode)
    final offLive = _after(live, namesChanges(live, filmNamesOf(_e4)).changes);
    final s = namesChanges(offLive, filmNamesOf(_four), showMode: true, showPlan: true, filmOff: {3, 4});
    expect(s.unplaced, ['AD', 'KIDS']);
    expect(s.profileOff, isEmpty);
    expect(s.changes.where((c) => c.enable != null), isEmpty);
  });

  test('switched off alone: nothing restarts; the plan counts the broadcasts that stay on', () {
    final live = defaultProfile('Cinema', 8)..multicast.enabled = true;
    // the hub has e4's INT and EL already
    for (final (i, b) in filmNamesOf(_e4).slots.take(2).indexed) {
      live.broadcasts[i]
        ..name = b.name
        ..programInfo = fitProgramInfo(b.programInfo)
        ..lang = b.lang;
    }
    final r = namesChanges(live, filmNamesOf(_e4), plan: const PlanSettings());
    expect([for (final c in r.changes) (c.broadcast, c.enable)], [(3, false), (4, false)]);
    expect(r.plan!.streams, 2, reason: "two broadcasts' phone streams; the two that are off send none");
    final m = namesMessage('e4', NamesResult(NamesResultKind.applied, changes: r.changes));
    expect(m.code, 'names.applied_off');
    expect(m.en, startsWith('Broadcast names for e4: Cinema AD switched off: not used in this film; '));
    expect(m.en, endsWith('. Nothing restarts.'));
  });

  test('the names do not follow the films (the plan alone, test shows and the test bench): every broadcast stays on or off as it is', () {
    final live = defaultProfile('Cinema', 8);
    final r = namesChanges(live, filmNamesOf(_e4), planOnly: true);
    expect(r.changes.where((c) => !c.phone), isEmpty, reason: 'nothing on Auracast restarts');
    expect([for (final x in nameTargets(live, filmNamesOf(_e4).slots, keepOnOff: true).targets) x.off], [false, false, false, false]);
    // a broadcast this player switched off for an earlier film stays off too (on again once the names follow the films)
    final offLive = _after(live, namesChanges(live, filmNamesOf(_e4)).changes);
    final s = namesChanges(offLive, filmNamesOf(_four), planOnly: true, filmOff: {3, 4});
    expect(s.changes.where((c) => !c.phone), isEmpty);
    expect(s.profileOff, isEmpty);
  });
}
