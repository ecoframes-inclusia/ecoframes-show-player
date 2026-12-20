// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// P11w (ADR-0025): the film audio plan goes with the names between films: the phone-only streams on
/// for this film's versions and off for the rest (also in show mode on a hub with the plan rule),
/// `[multicast] hub_encode_max` (without the laptop encoder enough for every stream, at most 8) and
/// `quality`, `[show] ui_lang` (the festival's language), each only where the hub's profile has the
/// key; the 16-channel card's layout (mono16: 4 Auracast + 12 phone-only versions).
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

Map<String, Object?> _v(String slot, int usb, String role, String lang, {int? phone}) => {
      'slot': slot,
      'usb': [usb],
      'role': role,
      'language': lang,
      'status': 'ok',
      'how': 'ok',
      'name': 'Cinema $slot',
      'program_info': '$slot version',
      'el': '',
      if (phone != null) 'auracast': false,
      'phone': ?phone,
    };

/// A film with the four Auracast versions and [phones] phone-only ones (USB 5.., [phone.1..]).
ShowItem _film(String id, int phones) => ShowItem(id: id, film: '$id.mkv', title: id, extra: {
      'film_tracks': {
        'confirmed': true,
        'read_by': 'ffprobe+tracks.json',
        'master': true,
        'broadcasts': [
          _v('INT', 1, 'original', 'eng'),
          _v('EL', 2, 'dub', 'ell'),
          _v('AD', 3, 'ad', 'ell'),
          _v('KIDS', 4, 'kids', 'ell'),
          for (var i = 1; i <= phones; i++) _v('V${4 + i}', 4 + i, 'dub', 'fra', phone: i),
        ],
      },
    });

ShowProfile _mono16({bool multicast = true}) {
  final p = defaultMono16('Cinema');
  p.multicast.enabled = multicast;
  return p;
}

const _keys = PlanSettings(keys: true, uiLangKey: true);

void main() {
  test('without the laptop encoder: at most 8 phone streams, K raised so none is quiet, 64 kbit/s', () {
    final live = _mono16();
    final r = namesChanges(live, filmNamesOf(_film('A', 9)), plan: _keys);
    final on = [for (final c in r.changes) if (c.phone && c.enable == true) c.broadcast];
    expect(on, [1, 2, 3, 4], reason: '4 broadcasts + 4 phone-only = 8 streams');
    expect(r.plan!.notSent, ['V9', 'V10', 'V11', 'V12', 'V13']);
    expect(r.unplaced, containsAll(['V9', 'V13']));
    expect(r.plan!.streams, 8);
    expect(r.plan!.hubEncodeMax, 8, reason: 'the build default 4 would leave 4 streams quiet');
    expect(r.plan!.k, 8);
    expect(r.plan!.kbps, 64);
    expect(r.plan!.laptopEncoded, 0);
    expect(r.plan!.qualityKbps, isNull, reason: 'auto already');
    expect(r.plan!.en, startsWith('Film audio plan: 8 phone streams, 8 by Inclusia at 64 kbit/s (Inclusia encodes up to 8); not sent'));
  });

  test('a film of 2 phone-only versions: 6 streams fit the hub at 96 kbit/s once K is 6', () {
    final r = namesChanges(_mono16(), filmNamesOf(_film('B', 2)), plan: const PlanSettings(keys: true, kInForce: 4));
    expect(r.plan!.streams, 6);
    expect(r.plan!.hubEncodeMax, 6);
    expect(r.plan!.kbps, 96);
    // a hub whose K is already 8 keeps it
    final live = _mono16()..hubEncodeMax = 8;
    final r2 = namesChanges(live, filmNamesOf(_film('B', 2)), plan: _keys);
    expect(r2.plan!.hubEncodeMax, isNull);
    expect(r2.plan!.hubEncoded, 6);
  });

  test('with the laptop encoder: all twelve phone-only versions, the hub its K, the laptop the rest at 128', () {
    final r = namesChanges(_mono16(), filmNamesOf(_film('C', 12)), plan: const PlanSettings(keys: true, laptopEncoder: true, kInForce: 4));
    expect([for (final c in r.changes) if (c.phone && c.enable == true) c.broadcast], [for (var i = 1; i <= 12; i++) i]);
    expect(r.unplaced, isEmpty);
    expect(r.plan!.streams, 16);
    expect(r.plan!.hubEncodeMax, isNull, reason: "Inclusia's own K stays");
    expect((r.plan!.hubEncoded, r.plan!.laptopEncoded, r.plan!.kbps), (4, 12, 128));
    // the show's K
    final r2 = namesChanges(_mono16(), filmNamesOf(_film('C', 12)), plan: const PlanSettings(keys: true, laptopEncoder: true, hubEncodeMax: 8));
    expect(r2.plan!.hubEncodeMax, 8);
    expect((r2.plan!.hubEncoded, r2.plan!.laptopEncoded, r2.plan!.kbps), (8, 8, 64));
  });

  test('the next film has fewer versions: the streams it does not use are switched off', () {
    final live = _mono16();
    final first = namesChanges(live, filmNamesOf(_film('A', 4)), plan: _keys);
    final after = parseProfile(setProfileTexts(serializeProfile(live), first.changes, plan: first.plan)).profile;
    expect(after.hubEncodeMax, 8);
    final r = namesChanges(after, filmNamesOf(_film('D', 1)), plan: _keys);
    expect([for (final c in r.changes) if (c.phone) (c.broadcast, c.enable)], [(2, false), (3, false), (4, false)]);
    expect(r.plan!.streams, 5);
    expect(r.plan!.hubEncodeMax, isNull, reason: 'K 8 stays: it is enough');
    expect(r.plan!.kbps, 96);
  });

  test('the profile text: K, quality and ui_lang written where the hub writes them, removed at their defaults', () {
    final live = _mono16();
    final r = namesChanges(live, filmNamesOf(_film('E', 3)),
        plan: const PlanSettings(keys: true, uiLangKey: true, qualityKbps: 96, uiLang: 'ell'));
    expect((r.plan!.hubEncodeMax, r.plan!.qualityKbps, r.plan!.uiLang), (7, 96, 'ell'));
    final text = serializeProfile(live);
    final out = setProfileTexts(text, r.changes, plan: r.plan);
    final p = parseProfile(out);
    expect(p.ok, isTrue, reason: p.message);
    expect((p.profile.hubEncodeMax, p.profile.qualityKbps, p.profile.uiLang), (7, 96, 'ell'));
    expect(out, contains('hub_encode_max = 7\nquality = 96\n'));
    expect(validateProfile(p.profile), '');
    // the hub's serializer writes the same keys
    expect(serializeProfile(p.profile), contains('hub_encode_max = 7\nquality = 96'));
    expect(serializeProfile(p.profile), contains('ui_lang = ell'));
    // back to auto and the built-in language: the lines go
    final back = PlanChange(streams: 7, k: 7, kbps: 64, laptop: false, qualityKbps: 0, uiLang: '');
    final out2 = setProfileTexts(out, const [], plan: back);
    expect(out2, isNot(contains('quality =')));
    expect(out2, isNot(contains('ui_lang')));
    expect(parseProfile(out2).profile.qualityKbps, 0);
  });

  test("an older hub (no plan keys in its status): no K, quality or ui_lang; the streams still switch", () {
    final r = namesChanges(_mono16(), filmNamesOf(_film('F', 6)), plan: const PlanSettings(qualityKbps: 64, uiLang: 'ell'));
    expect(r.plan!.changes, isFalse);
    expect([for (final c in r.changes) if (c.phone && c.enable == true) c.broadcast], [1, 2, 3, 4]);
  });

  test("show mode: without the hub's plan rule only texts change; with it the streams switch and the keys go", () {
    final live = _mono16();
    final old = namesChanges(live, filmNamesOf(_film('G', 2)), showMode: true, plan: _keys);
    expect(old.changes.where((c) => c.enable != null), isEmpty);
    expect(old.unplaced, ['V5', 'V6']);
    expect(old.plan!.hubEncodeMax, isNull, reason: 'names_only refuses K');
    final plan = namesChanges(live, filmNamesOf(_film('G', 2)), showMode: true, showPlan: true, plan: _keys);
    expect([for (final c in plan.changes) if (c.phone) (c.broadcast, c.enable)], [(1, true), (2, true)]);
    expect(plan.plan!.hubEncodeMax, 6);
    // ui_lang counts with the names: also without the plan rule
    final ui = namesChanges(live, filmNamesOf(_film('G', 2)), showMode: true, plan: const PlanSettings(keys: true, uiLangKey: true, uiLang: 'por'));
    expect(ui.plan!.uiLang, 'por');
  });

  test('multicast off: no phone streams, no K or quality; ui_lang still', () {
    final r = namesChanges(_mono16(multicast: false), filmNamesOf(_film('H', 2)), plan: const PlanSettings(keys: true, uiLangKey: true, uiLang: 'ell'));
    expect(r.plan!.streams, 0);
    expect((r.plan!.hubEncodeMax, r.plan!.qualityKbps, r.plan!.uiLang), (null, null, 'ell'));
  });

  test("the operator line: the plan after the names, or the plan's keys alone", () {
    final pc = PlanChange(streams: 9, k: 8, kbps: 64, laptop: true, hubEncodeMax: 8, oldHubEncodeMax: 0);
    final r = NamesResult(NamesResultKind.applied,
        changes: const [
          NameChange(broadcast: 1, slot: 'V5', oldName: '', oldProgramInfo: '', oldLang: '', name: 'Cinema FR', programInfo: 'FR', lang: 'fra', phone: true, enable: true),
        ],
        plan: pc);
    final m = namesMessage('Film', r);
    expect(m.code, 'names.applied_phones');
    expect(m.en, endsWith('nothing restarts. Film audio plan: 9 phone streams, 8 by Inclusia at 64 kbit/s, 1 by the laptop (Inclusia encodes up to 8).'));
    expect((m.args['plan'] as Map)['hub_encode_max'], {'from': 0, 'to': 8});
    final alone = namesMessage('Film', NamesResult(NamesResultKind.applied, plan: PlanChange(streams: 4, k: 4, kbps: 128, laptop: false, uiLang: 'ell')));
    expect(alone.code, 'names.applied_plan');
    expect(alone.en, 'Film: Film audio plan: 4 phone streams, 4 by Inclusia at 128 kbit/s; touchscreen language ell. Nothing restarts.');
  });

  test("the show's settings: laptop encoder, quality, K, the festival's language; the keys the hub's profile has", () {
    final show = Show(title: 'S', items: const [], extra: {
      'laptop_encoder': true,
      'phone_quality': 96,
      'hub_encode_max': 6,
      'names': {'festival_language': 'por'},
    });
    final s = planSettingsOf(show, null);
    expect((s.laptopEncoder, s.qualityKbps, s.hubEncodeMax, s.uiLang, s.keys, s.uiLangKey), (true, 96, 6, 'por', false, false));
    final plain = planSettingsOf(Show(title: 'S', items: const []), null);
    expect((plain.laptopEncoder, plain.qualityKbps, plain.hubEncodeMax, plain.uiLang), (false, 0, null, null));
    expect(phoneQualityOf(Show(title: 'S', items: const [], extra: {'phone_quality': 100})), 0, reason: 'not one of 64, 96, 128');
    expect(hubEncodeMaxOf(Show(title: 'S', items: const [], extra: {'hub_encode_max': 9})), isNull);
  });

  test('mono16: the show on the 16-channel card plays sixteen mono versions, twelve to the phones only', () {
    final show = Show(title: 'S', items: const [], audio: const AudioConfig(channels: 16), extra: const {
      'hall_line_out': {'pair': 'none'}
    });
    expect(usbLayoutOf(show), 'mono16');
    // 0.54.0 (P24): without the setting, the hall's own pair, shared with Auracast 1 (ADR-0036 point 6)
    expect(usbLayoutOf(Show(title: 'S', items: const [], audio: const AudioConfig(channels: 16))), 'hall16');
    expect(layoutPlaces('mono16'), (auracast: 4, phones: 12));
    expect(hasPhonePlaces('mono16'), isTrue);
    expect(hasPhonePlaces('pairs'), isFalse);
    expect(cardLayout(16), 'FL+FR+FC+LFE+BL+BR+FLC+FRC+BC+SL+SR+TC+TFL+TFC+TFR+TBL');
    expect(cardLayout(8), '7.1');
    expect(layoutWords('mono16'), 'sixteen mono versions (4 Auracast + 12 phones only)');
  });
}
