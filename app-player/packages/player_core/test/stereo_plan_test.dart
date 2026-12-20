// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.51.0 (P17, ADR-0036 points 1, 2, 6 and 7): the Sound switch's plan: the per-kind starting values, Auto's result
/// and why, no room, the hub's stereo room, phone stereo first on odd places, an Auracast pair only when chosen (the
/// next place silent), the summary in plain words, and the live graph and record with [applySoundPlan].
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'tracks_support.dart';

final _rules = TrackRules.load('test/fixtures/tracks/rules.json');

Map<String, Object?> _fix(String name) => jsonDecode(File('test/fixtures/tracks/$name.json').readAsStringSync()) as Map<String, Object?>;

/// A version at position [n] (1..4 Auracast unless [auracast] says otherwise).
SoundVersion _v(int n, String role, {int? ch = 2, SoundSwitch? chosen, bool? auracast, String label = ''}) =>
    SoundVersion(n: n, slot: 'S$n', role: role, trackChannels: ch, auracast: auracast ?? n <= 4, chosen: chosen, label: label);

/// The four Auracast versions of a film (original, dub, AD, kids; stereo tracks).
List<SoundVersion> _aur() => [_v(1, 'original'), _v(2, 'dub'), _v(3, 'ad'), _v(4, 'kids')];

const _room8 = StereoRoom(phoneStreams: 8, known: true);

String _why(SoundPlan p, int n) => p.byN[n]!.reason.en;

void main() {
  test('the starting values per kind: clear dialogue / hard of hearing and spoken subtitles Mono, the others Auto', () {
    for (final r in ['hoh', 'clear', 'spoken', 'tts']) {
      expect(defaultSound(r), SoundSwitch.mono, reason: r);
    }
    for (final r in ['original', 'dub', 'ad', 'kids', 'easy', 'commentary', 'narration', 'unknown', null]) {
      expect(defaultSound(r), SoundSwitch.auto, reason: '$r');
    }
    expect([for (final s in SoundSwitch.values) s.json], ['auto', 'mono', 'stereo']);
    expect(SoundSwitch.of('stereo'), SoundSwitch.stereo);
    expect(SoundSwitch.of('both'), isNull);
    expect(_v(6, 'hoh').changed, isFalse);
    expect(_v(6, 'hoh', chosen: SoundSwitch.mono).changed, isFalse, reason: 'its own starting value');
    expect(_v(6, 'hoh', chosen: SoundSwitch.stereo).changed, isTrue);
  });

  test("the hub's room from info.stereo: absent = none (every version mono)", () {
    expect(StereoRoom.fromInfo({'api': 1}).known, isFalse);
    expect(StereoRoom.fromInfo(null).any, isFalse);
    final r = StereoRoom.fromInfo({
      'stereo': {'phone_streams': 4, 'broadcasts': 1, 'text': 'Stereo: 4 phone streams'}
    });
    expect((r.known, r.any, r.phoneStreams, r.broadcasts, r.text), (true, true, 4, 1, 'Stereo: 4 phone streams'));
  });

  test('Auto: stereo for a stereo phone version with room; mono with its reason otherwise', () {
    final p = planSound([
      ..._aur(),
      _v(5, 'dub'),
      _v(6, 'hoh'),
      _v(7, 'commentary', ch: 1),
      _v(8, 'dub', ch: null),
    ], layout: 'mono16', places: 16, room: _room8);
    expect(_why(p, 1), 'Auto: mono (on Auracast; stereo works on phone-only versions)');
    expect(p.byN[1]!.reason.code, 'sound.auracast_mono');
    expect(_why(p, 5), 'Auto: stereo');
    expect(p.byN[5]!.reason.code, 'sound.stereo');
    expect(_why(p, 6), 'Mono', reason: "the kind's starting value, not chosen");
    expect(_why(p, 7), 'Auto: mono (its track is mono)');
    expect(_why(p, 8), 'Auto: mono (its track is not read yet)');
    expect([for (final d in p.decisions) d.stereo], [false, false, false, false, true, false, false, false]);
    expect(p.byN[5]!.usb, [5, 6]);
    expect([p.byN[6]!.at, p.byN[7]!.at, p.byN[8]!.at], [7, 8, 9]);
    expect((p.stereoCount, p.usbUsed), (1, 9));
    expect(p.silent, isEmpty);
    expect(p.summary.code, 'sound.summary');
    expect(p.summary.en, '1 in stereo, USB channels 9 of 16; the encoder: room for 7 more stereo phone streams');
    expect(p.summary.args, {'stereo': 1, 'usb': 9, 'places': 16, 'room': 7, 'limit': 'encoder'});
  });

  test('the operator: Mono (chosen) and Stereo (chosen), with the consequences in plain words', () {
    final p = planSound([
      ..._aur(),
      _v(5, 'dub', chosen: SoundSwitch.mono),
      _v(6, 'hoh', chosen: SoundSwitch.stereo),
      _v(7, 'ad', chosen: SoundSwitch.stereo, auracast: false),
      _v(8, 'commentary', ch: 1, chosen: SoundSwitch.stereo),
    ], layout: 'mono16', places: 16, room: _room8);
    expect(_why(p, 5), 'Mono (chosen)');
    expect(_why(p, 6), 'Stereo (chosen)');
    expect(p.byN[6]!.notes.map((m) => m.code), ['sound.note.hoh']);
    expect(p.byN[6]!.notes.single.en, 'HOH in stereo: many hearing aids take only mono standard quality');
    expect(p.byN[7]!.notes.single.en, 'AD in stereo: for headphones; single hearing aids hear one side');
    // Stereo chosen on a mono track: it goes, and says both sides carry the same
    expect(p.byN[8]!.stereo, isTrue);
    expect(p.byN[8]!.notes.map((m) => m.code), ['sound.note.mono_track']);
    expect(p.stereoCount, 3);
  });

  test('no room: the phone places are full (USB n of N)', () {
    final p = planSound([..._aur(), _v(5, 'hoh'), _v(6, 'dub'), _v(7, 'dub')], layout: 'mono8', places: 8, room: _room8);
    expect(p.byN[6]!.stereo, isTrue, reason: 'one more place was free');
    expect(_why(p, 7), 'Auto: mono (no room: USB 8 of 8)');
    expect(p.byN[7]!.reason.code, 'sound.no_room');
    expect(p.byN[7]!.reason.args, containsPair('used', 8));
    // phones first in stereo: the stereo one on the first odd phone place, the mono ones after it
    expect([p.byN[6]!.usb, p.byN[5]!.usb, p.byN[7]!.usb], [
      [5, 6],
      [7],
      [8],
    ]);
    expect(p.usbUsed, 8);
  });

  test("the encoder's room: at most the hub's stereo phone streams", () {
    final p = planSound([..._aur(), _v(5, 'dub'), _v(6, 'dub')], layout: 'mono16', places: 16, room: const StereoRoom(phoneStreams: 1, known: true));
    expect(p.byN[5]!.stereo, isTrue);
    expect(_why(p, 6), 'Auto: mono (Inclusia sends at most 1 stereo phone streams)');
    expect(p.byN[6]!.reason.code, 'sound.no_encoder');
    expect(p.summary.en, '1 in stereo, USB channels 7 of 16; the encoder: no room for more stereo phone streams');
  });

  test("a hub that sends every version in mono: every row in mono with the hub's words; nothing moves", () {
    final room = StereoRoom.fromInfo({
      'stereo': {'phone_streams': 0, 'broadcasts': 0, 'text': 'This firmware sends every version in mono.'}
    });
    final p = planSound([..._aur(), _v(5, 'dub'), _v(6, 'dub', chosen: SoundSwitch.stereo)], layout: 'mono16', places: 16, room: room);
    expect(_why(p, 5), 'Auto: mono (This firmware sends every version in mono.)');
    expect(_why(p, 6), 'Mono: This firmware sends every version in mono.');
    expect(p.byN[6]!.reason.code, 'sound.hub_mono');
    expect(p.allMono, isTrue);
    expect([for (final d in p.decisions) d.at], [1, 2, 3, 4, 5, 6]);
    expect(p.summary.code, 'sound.summary_mono');
    expect(p.summary.en, 'Every version in mono: This firmware sends every version in mono. (USB channels 6 of 16)');
    // no hub at all
    final none = planSound([..._aur(), _v(5, 'dub')], layout: 'mono16', places: 16);
    expect(_why(none, 5), 'Auto: mono (this Inclusia sends every version in mono)');
    expect(none.summary.en, 'Every version in mono: this Inclusia sends every version in mono (USB channels 5 of 16)');
  });

  test('a layout without places of its own (pairs): every version mono where it is', () {
    final p = planSound([_v(1, 'original', chosen: SoundSwitch.stereo), _v(2, 'dub'), _v(3, 'ad'), _v(4, 'kids')],
        layout: 'pairs', places: 4, room: _room8);
    expect(_why(p, 1), 'Mono: this sound card layout has no stereo places');
    expect(_why(p, 2), 'Auto: mono (this sound card layout has no stereo places)');
    expect(p.allMono, isTrue);
  });

  test('0.51.1: what limits more stereo: the USB channels when they run out first, else the encoder', () {
    List<SoundVersion> phones(int n) => [
          ..._aur(),
          for (var i = 0; i < n; i++) _v(5 + i, 'dub', chosen: SoundSwitch.stereo),
        ];
    final full = planSound(phones(6), layout: 'mono16', places: 16, room: _room8);
    expect(full.summary.en, '6 in stereo, USB channels 16 of 16: all in use, so no more stereo fits');
    expect(full.summary.args, {'stereo': 6, 'usb': 16, 'places': 16, 'room': 0, 'limit': 'usb'});
    final nearly = planSound(phones(5), layout: 'mono16', places: 16, room: _room8);
    expect(nearly.summary.en, '5 in stereo, USB channels 14 of 16: room for 2 more stereo phone streams');
    expect(nearly.summary.args, {'stereo': 5, 'usb': 14, 'places': 16, 'room': 2, 'limit': 'usb'});
    final one = planSound([..._aur(), _v(5, 'dub'), _v(6, 'dub'), _v(7, 'hoh')], layout: 'mono8', places: 8, room: _room8);
    expect(one.summary.en, '1 in stereo, USB channels 8 of 8: all in use, so no more stereo fits');
  });

  test('0.51.1: an Auracast row while the hub sends no broadcast in stereo: mono there, in plain words, whichever the switch', () {
    final p = planSound([
      _v(1, 'original', chosen: SoundSwitch.stereo),
      _v(2, 'dub'),
      _v(3, 'ad', chosen: SoundSwitch.mono),
      _v(4, 'kids'),
      _v(5, 'dub', chosen: SoundSwitch.stereo),
    ], layout: 'mono16', places: 16, room: _room8);
    expect(p.byN[1]!.stereo, isFalse);
    expect(p.byN[1]!.reason.code, 'sound.auracast_mono');
    expect(p.byN[1]!.reason.args, {'auto': false});
    expect(
        _why(p, 1),
        'Mono on Auracast: stereo works on phone-only versions; this version is on Auracast, so it stays mono there '
        '(untick Auracast to send it in stereo to phones)');
    expect(p.byN[2]!.reason.args, {'auto': true});
    expect(_why(p, 3), 'Mono (chosen)');
    expect(p.byN[5]!.stereo, isTrue, reason: 'never blocking: the phone-only one goes on');
    expect([p.byN[1]!.at, p.byN[2]!.at, p.byN[3]!.at, p.byN[4]!.at, p.byN[5]!.at], [1, 2, 3, 4, 5]);
    expect(p.silent, isEmpty);
    // a hub that sends nothing in stereo says its own words first
    final none = planSound([_v(1, 'original', chosen: SoundSwitch.stereo)], layout: 'mono16', places: 16, room: const StereoRoom(known: true, text: 'This firmware sends every version in mono.'));
    expect(none.byN[1]!.reason.code, 'sound.hub_mono');
  });

  test('Auracast (a later hub, broadcasts above 0): a pair only when the operator chooses Stereo; the next place stays silent; two slots said', () {
    const room = StereoRoom(phoneStreams: 4, broadcasts: 1, known: true);
    final p = planSound([
      _v(1, 'ad', chosen: SoundSwitch.stereo, label: 'Greek audio description'),
      _v(2, 'original'),
      _v(3, 'dub'),
    ], layout: 'mono16', places: 16, room: room);
    expect(p.byN[1]!.stereo, isTrue);
    expect(_why(p, 1), 'Stereo (chosen)');
    expect(p.byN[1]!.usb, [1, 2]);
    expect(p.silent, [2], reason: "the pair's right channel: that broadcast carries nothing in this film");
    expect([p.byN[2]!.at, p.byN[3]!.at], [3, 4]);
    expect(p.byN[1]!.notes.map((m) => m.code), ['sound.note.ad', 'sound.note.auracast']);
    expect(p.byN[1]!.notes.last.en,
        'Greek audio description in stereo takes two Auracast slots (left and right); the next broadcast is not used in this film');
    expect(_why(p, 2), 'Auto: mono (Auracast in stereo only when you choose Stereo: it takes two slots)');
    // four Auracast versions: no two slots left for a pair
    final full = planSound([_v(1, 'ad', chosen: SoundSwitch.stereo), _v(2, 'original'), _v(3, 'dub'), _v(4, 'kids')],
        layout: 'mono16', places: 16, room: room);
    expect(full.byN[1]!.stereo, isFalse);
    expect(_why(full, 1), 'Mono: no two Auracast slots left');
    expect(full.silent, isEmpty);
  });

  group('the live graph and the record', () {
    late FilmRecognition res;
    late List<RecognisedTrack> a;
    late TrackPlan plan;
    setUp(() async {
      res = await recogniseFixture(_rules, _fix('v2_nine.mkv'));
      a = res.audio;
      plan = livePlan(res, _rules,
          channels: 8,
          hall: 'ell',
          layout: 'mono8',
          choice: livePositions([
            for (var i = 0; i < 4; i++) (track: a[i], auracast: true),
            for (var i = 4; i < 7; i++) (track: a[i], auracast: false),
          ], layout: 'mono8'));
    });

    List<SoundVersion> versions({Map<int, SoundSwitch> chosen = const {}}) => [
          for (final v in plan.versions)
            SoundVersion(
                n: v.n, slot: v.slot, role: v.track?.role, trackChannels: v.track?.channels, auracast: v.auracast, chosen: chosen[v.n], label: v.slot),
        ];

    test('applySoundPlan: a stereo phone version kept as a pair (channelsplit), the others on their new places', () {
      final before = plan.live!.lavfiComplex;
      expect(before, isNot(contains('channelsplit')));
      final sound = planSound(versions(), layout: 'mono8', places: 8, room: _room8);
      // V5 = the clear dialogue (Mono by its kind), V6 = easy (Auto: stereo, the last free place), V7 = French (no room)
      expect([for (final d in sound.decisions) d.stereo], [false, false, false, false, false, true, false]);
      applySoundPlan(plan, _rules, sound);
      expect(plan.sound, same(sound));
      final g = plan.live!.lavfiComplex;
      expect(g, contains('channelsplit=channel_layout=stereo[sl4][sr4]'), reason: 'the pair on USB 5+6');
      expect(g, endsWith('amerge=inputs=8[ao]'));
      // the operator sets both stereo-capable phone versions to Mono: no pair, every version where it was
      final mono = planSound(versions(chosen: {6: SoundSwitch.mono, 7: SoundSwitch.mono}), layout: 'mono8', places: 8, room: _room8);
      expect(mono.allMono, isTrue);
      applySoundPlan(plan, _rules, mono);
      expect(plan.live!.lavfiComplex, isNot(contains('channelsplit')));
      applySoundPlan(plan, _rules, null);
      expect(plan.live!.lavfiComplex, before);
    });

    test("the record: the pair's USB channels, stereo, the operator's choice; the stereo version first", () {
      final sound = planSound(versions(chosen: {5: SoundSwitch.mono}), layout: 'mono8', places: 8, room: _room8);
      applySoundPlan(plan, _rules, sound);
      final p = buildProposal('v2_nine.mkv', res, _rules, channels: 8, layout: 'mono8');
      final c = FilmTracksChoice(proposal: p, confirmed: true, play: SoundWay.live, livePlan: plan, sound: const {'V5': SoundSwitch.mono});
      final rec = FilmTracksRecord.fromJson(filmTracksChanges({'id': 'v', 'film': 'v2_nine.mkv'}, c, size: 1)['film_tracks'])!;
      final phones = [for (final b in rec.broadcasts) if (b['auracast'] == false) b];
      expect([for (final b in phones) '${(b['slot'], b['usb'], b['stereo'], b['sound'], b['phone'])}'], [
        '${('V6', [5, 6], true, null, 1)}',
        '${('V5', [7], null, 'mono', 3)}',
        '${('V7', [8], null, null, 4)}',
      ]);
    });
  });
}
