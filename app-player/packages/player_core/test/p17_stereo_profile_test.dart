// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.51.0 (P17, ADR-0036 and contract/p4-ctl-captions-ad): a film plan's stereo version reaches the profile as its pair
/// (`mix_with` = L + 1, `stereo = 1`), each version's `role` and `[show] original_lang` too, the roles only for a hub whose
/// profile knows the keys; back to mono removes both. 0.51.1 (P17b): the pair goes to any hub (a hub at capacity 0 or
/// without the key plays its mix), and stereo keys found on a mono version always go.
library;

import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

final _mono16 = File('../../../tools/ui_sim/profiles/festival_mono16.ini');

FilmBroadcastName _v(String slot, int ch, String lang, {bool auracast = true, bool stereo = false, String? role, int? phone}) =>
    FilmBroadcastName(
        slot: slot, usbChannel: ch, name: 'Cinema $slot', programInfo: slot, lang: lang, auracast: auracast, stereo: stereo, role: role, phone: phone);

void main() {
  final skip = _mono16.existsSync() ? false : 'tools/ui_sim/profiles/festival_mono16.ini is not here';

  final film = FilmNames.ready('Fireflies', [
    _v('INT', 0, 'ell', role: 'original'),
    _v('EN', 1, 'eng', role: 'dub'),
    _v('AD', 2, 'ell', role: 'narration'),
    _v('CLEAR', 3, 'ell', role: 'clear'),
    // phone-only: French in stereo on USB 5+6 ([phone.1]), German mono on USB 7 ([phone.3])
    _v('FR', 4, 'fra', auracast: false, stereo: true, role: 'dub', phone: 1),
    _v('DE', 6, 'deu', auracast: false, role: 'dub', phone: 3),
  ]);

  test('a hub that knows the keys: the pair, the roles and the original language are written; again: nothing changes', () {
    final text = _mono16.readAsStringSync();
    final live = parseProfile(text).profile;
    const plan = PlanSettings(stereoKeys: true, roleKeys: true);
    final d = namesChanges(live, film, plan: plan);
    final fr = d.changes.where((c) => c.slot == 'FR').single;
    expect([fr.phone, fr.broadcast, fr.stereo, fr.role], [true, 1, true, 'dub']);
    expect(d.changes.where((c) => c.slot == 'AD').single.role, 'ad', reason: 'narration is AD on the hub');
    expect(d.changes.where((c) => c.slot == 'CLEAR').single.role, 'hoh');
    expect(d.plan!.originalLang, 'ell');
    final out = setProfileTexts(text, d.changes, plan: d.plan);
    final p = parseProfile(out);
    expect(p.ok, isTrue, reason: p.message);
    final ph = p.profile.phones[0];
    expect([ph.usbChannel, ph.mix, ph.mixWith, ph.stereo, ph.role], [4, true, 5, true, 'dub']);
    expect(p.profile.originalLang, 'ell');
    expect(p.profile.broadcasts[2].role, 'ad');
    // the phone stream on the right channel (USB 6, [phone.2]) is never switched on: it would carry the right side alone
    expect(d.changes.where((c) => c.phone && c.broadcast == 2 && c.enable == true), isEmpty);
    // the same film again on that profile: no stereo or role change left
    final again = namesChanges(p.profile, film, plan: plan);
    expect(again.changes.where((c) => c.stereo != null || c.role != null), isEmpty);
    expect(again.plan!.originalLang, isNull);
    // back to mono: mix_with and stereo go
    final mono = FilmNames.ready('Fireflies', [for (final s in film.slots) s.slot == 'FR' ? _v('FR', 4, 'fra', auracast: false, role: 'dub', phone: 1) : s]);
    final m = namesChanges(p.profile, mono, plan: plan);
    expect(m.changes.where((c) => c.slot == 'FR').single.stereo, isFalse);
    final back = parseProfile(setProfileTexts(out, m.changes, plan: m.plan)).profile.phones[0];
    expect([back.mix, back.stereo], [false, false]);
  }, skip: skip);

  test('an older hub, or one at capacity 0: never half a pair: the pair goes (it plays the mix); no roles', () {
    final text = _mono16.readAsStringSync();
    final live = parseProfile(text).profile;
    final d = namesChanges(live, film, plan: const PlanSettings());
    expect(d.changes.where((c) => c.role != null), isEmpty);
    expect(d.changes.where((c) => c.stereo != null).map((c) => (c.slot, c.stereo)), [('FR', true)]);
    expect(d.plan!.originalLang, isNull);
    final out = setProfileTexts(text, d.changes, plan: d.plan);
    final ph = parseProfile(out).profile.phones[0];
    expect([ph.usbChannel, ph.mix, ph.mixWith, ph.stereo], [4, true, 5, true]);
    expect(out.contains('role ='), isFalse);
    expect(out.contains('original_lang'), isFalse);
    // a status that does not report the keys shows the pair as its mix: the same film again changes nothing, and the
    // stream stays this version's
    final seen = parseProfile(out).profile;
    seen.phones[0].stereo = false;
    expect(namesChanges(seen, film, plan: const PlanSettings()).changes.where((c) => c.slot == 'FR' && c.stereo != null), isEmpty);
    expect(nameTargets(seen, film.slots).unplaced, isEmpty);
    // the status reports the keys: a plain mix on that route is no stereo pair yet
    expect(namesChanges(seen, film, plan: const PlanSettings(stereoKeys: true)).changes.where((c) => c.stereo != null), isEmpty,
        reason: 'a plain mix there is not this version (as before): it is unplaced, never overwritten');
  }, skip: skip);

  test('stereo keys found on a mono version always go: the next film, a stream it does not use, one that is off', () {
    final text = _mono16.readAsStringSync();
    final withPair = setProfileTexts(text, namesChanges(parseProfile(text).profile, film, plan: const PlanSettings()).changes);
    final live = parseProfile(withPair).profile;
    expect(live.phones[0].stereo, isTrue);
    // the same channel, now mono, and the right channel a version of its own
    final mono = FilmNames.ready('Next', [
      _v('FR', 4, 'fra', auracast: false, phone: 1),
      _v('DE', 5, 'deu', auracast: false, phone: 2),
    ]);
    final a = namesChanges(live, mono, plan: const PlanSettings());
    expect(a.changes.where((c) => c.slot == 'FR').single.stereo, isFalse);
    final after = parseProfile(setProfileTexts(withPair, a.changes)).profile;
    expect([after.phones[0].mix, after.phones[0].stereo, after.phones[1].enabled], [false, false, true]);
    // a film that does not use that stream at all: off, and its keys go with it
    final b = namesChanges(live, FilmNames.ready('Other', [_v('DE', 6, 'deu', auracast: false, phone: 3)]), plan: const PlanSettings());
    final off = b.changes.where((c) => c.phone && c.broadcast == 1).single;
    expect([off.enable, off.stereo], [false, false]);
    final gone = parseProfile(setProfileTexts(withPair, b.changes)).profile.phones[0];
    expect([gone.enabled, gone.mix, gone.stereo], [false, false, false]);
    // a stream already off that still has them
    live.phones[0].enabled = false;
    final c = namesChanges(live, FilmNames.ready('Other', [_v('DE', 6, 'deu', auracast: false, phone: 3)]), plan: const PlanSettings());
    final still = c.changes.where((x) => x.phone && x.broadcast == 1).single;
    expect([still.enable, still.stereo], [null, false]);
    final offText = serializeProfile(live);
    final cleared = parseProfile(setProfileTexts(offText, c.changes)).profile.phones[0];
    expect([cleared.enabled, cleared.mix, cleared.stereo], [false, false, false]);
    // Inclusia's show mode without the plan rule takes names only: nothing of stereo
    final locked = namesChanges(parseProfile(withPair).profile, mono, showMode: true, plan: const PlanSettings());
    expect(locked.changes.where((x) => x.stereo != null), isEmpty);
  }, skip: skip);

  test('HubStatus: usb_channel_r, each stream\'s channels, and the versions planned in stereo that go out in mono', () {
    Map<String, Object?> st(int ch, String sound) => {
          'state': 'show',
          'phone_streams': [
            {'index': 1, 'stream': 5, 'enabled': true, 'name': 'Cinema EL', 'air': 'on_air', 'usb_channel': 4, 'mix': true, 'mix_with': 5, 'stereo': true, 'usb_channel_r': 5},
            {'index': 2, 'stream': 6, 'enabled': true, 'name': 'Cinema FR', 'air': 'on_air', 'usb_channel': 6, 'stereo': false, 'usb_channel_r': -1},
          ],
          'multicast': {
            'streams': const [],
            'phone_streams': [
              {'enabled': true, 'source': 'encoder', 'sound': sound, 'channels': ch},
              {'enabled': true, 'source': 'encoder', 'sound': 'active', 'channels': 1},
            ],
          },
        };
    final h = HubStatus.fromJson(st(1, 'active'), const {});
    expect([h.phoneStreams![0].usbChannelR, h.phoneStreams![1].usbChannelR], [5, -1]);
    expect([h.multicast!.channelsOf(5), h.multicast!.channelsOf(6), h.multicast!.channelsOf(7)], [1, 1, null]);
    expect(h.stereoSentMono, ['Cinema EL']);
    expect(HubStatus.fromJson(st(2, 'active'), const {}).stereoSentMono, isEmpty, reason: 'it sends stereo');
    expect(HubStatus.fromJson(st(1, 'asleep'), const {}).stereoSentMono, isEmpty, reason: 'a stream that sends nothing now reads 1 too');
    final old = st(1, 'active');
    (((old['multicast'] as Map)['phone_streams'] as List)[0] as Map).remove('channels');
    expect(HubStatus.fromJson(old, const {}).stereoSentMono, isEmpty, reason: 'a hub without the field says nothing');
  });

  test('the words of a refusal end in one full stop, also when the hub\'s own words end in one', () {
    final m = namesMessage('Film', const NamesResult(NamesResultKind.notApplied, why: Msg('names.fail.show_rule', 'Names change only within 10 s.'), kept: ['Cinema EL']));
    expect(m.en, 'Broadcast names for Film not changed: Names change only within 10 s. They stay: Cinema EL.');
    final n = namesMessage('Film', const NamesResult(NamesResultKind.notApplied, why: Msg('text', 'no answer')));
    expect(n.en, 'Broadcast names for Film not changed: no answer.');
  });

  test('HubStatus: the stereo room from info.stereo; the profile keys from status.profile', () {
    final h = HubStatus.fromJson({
      'state': 'on_air',
      'profile': {
        'broadcasts': [
          {'usb_channel': 0, 'stereo': false, 'usb_channel_r': -1, 'role': 'original'},
        ],
        'original_lang': 'ell',
      },
    }, {
      'stereo': {'phone_streams': 4, 'broadcasts': 0, 'text': 'Stereo: up to 4 phone streams; Auracast in mono.'},
    });
    expect([h.stereoRoom.known, h.stereoRoom.phoneStreams, h.stereoRoom.broadcasts], [true, 4, 0]);
    expect([h.profileStereoKeys, h.profileRoleKeys], [true, true]);
    final old = HubStatus.fromJson({'state': 'on_air', 'profile': {'broadcasts': [{'usb_channel': 0}]}}, {});
    expect([old.stereoRoom.known, old.profileStereoKeys, old.profileRoleKeys], [false, false, false]);
    expect(planSettingsOf(const Show(items: []), h).stereoKeys, isTrue);
    expect(planSettingsOf(const Show(items: []), old).stereoKeys, isFalse);
  });
}
