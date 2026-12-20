// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.53.2 (P23), our all-channel test of 2026-11-05 (a request): (1) the hub's stall line
/// (control-api.md "When the line is an alarm", `status.audio.stall.alarm`): one slow second the output buffers
/// covered is a calm note, the alarm only when the hub says BEHIND; a hub without the field: the alarm only with
/// seconds behind counted, never "every output breaks up" for `behind_s` 0; (2) an M&E version has no language: zxx,
/// never the place's old ell; (3) a narration stem mixed over the Original says what plays, not its track's title.
/// The hub itself: tools/api_sim --stall [--stall-alarm], state=dip / behind.
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/api_sim_process.dart';

/// `status.audio` as the hub writes it: a second seen on the kit of 2026-11-05 15:53:24 by default.
Map<String, Object?> _audio({int bps = 198, int behindS = 0, int late = 0, bool? alarm, String? text}) => {
      'stall': {
        'block_max_us': 7670, 'cause': 'router', 'at_ms': 3121000, 'tap': 'stream', 'tap_us': 400, //
        'now': {'block_us': 7670, 'cause': 'router', 'at_ms': 3121000},
        'blocks_per_s': bps, 'load_pct': 41, 'behind_s': behindS, 'slow_blocks': 2, 'late_blocks': late,
        'held_max_us': 400, 'lean': false, 'lean_s': 0,
        'text': text ?? 'Audio: BEHIND real time ($bps blocks a second): every output breaks up; cause router.',
        'alarm': ?alarm,
      },
    };

HubStall _stall(Map<String, Object?> audio) => HubStall.fromJson(audio)!;

Map<String, Object?> _v(String slot, List<int> usb, String role, String? lang, String name, String info,
        {String? title, String? stemOver, int? phone, Map<String, Object?>? naming}) =>
    {
      'slot': slot,
      'usb': usb,
      'role': role,
      'language': lang,
      'status': 'operator',
      'how': 'operator',
      'stem_over': ?stemOver,
      'track_title': ?title,
      if (phone != null) 'auracast': false,
      'phone': ?phone,
      'name': name,
      'program_info': info,
      'el': '',
      'naming': ?naming,
    };

/// Our Fireflies plan of 2026-11-05 (session-1105/sentinels-all.show.json): Original, AD, M&E, HI on the four
/// Auracast places, the AD narration mixed over the Original on phone stream 1 (USB 5+6).
final _fireflies = [
  _v('INT', [1], 'original', 'ell', 'Cinema EL', 'Original', title: 'Original',
      naming: {'role_code': '', 'program_info_from': 'title', 'festival_program_info': 'Ελληνικά · πρωτότυπο'}),
  _v('EL', [2], 'ad', 'ell', 'Cinema EL AD', 'Audio Description (film + narration)', title: 'Audio Description (film + narration)',
      naming: {'role_code': 'AD', 'program_info_from': 'title', 'festival_program_info': 'Ελληνικά · ακουστική περιγραφή'}),
  _v('AD', [3], 'me', null, 'Cinema ME', 'M&E (International Sound)', title: 'M&E (International Sound)',
      naming: {'role_code': 'ME', 'program_info_from': 'title', 'festival_program_info': 'Me'}),
  _v('KIDS', [4], 'hoh', 'ell', 'Cinema EL HI', 'Hearing Impaired (Clean Audio)', title: 'Hearing Impaired (Clean Audio)',
      naming: {'role_code': 'HI', 'program_info_from': 'title', 'festival_program_info': 'Ελληνικά · καθαρός διάλογος'}),
  _v('V5', [5, 6], 'narration', 'ell', 'Cinema EL AD 2', 'AD narration only (clean, no film)',
      title: 'AD narration only (clean, no film)', stemOver: 'INT', phone: 1,
      naming: {'role_code': 'AD', 'program_info_from': 'title', 'festival_program_info': 'Ελληνικά · ακουστική περιγραφή'}),
];

/// Played live, as our film was (the graph's text does not matter here).
ShowItem _film(String id, List<Map<String, Object?>> bs) => ShowItem(id: id, film: '$id.mkv', title: id, extra: {
      'film_tracks': {
        'confirmed': true,
        'read_by': 'ffprobe',
        'master': false,
        'broadcasts': bs,
        'play': 'live',
        'live': {'lavfi_complex': '[aid1]anull[ao]', 'usb_layout': 'mono16', 'audio_channels': 'FL+FR', 'versions': 5},
      },
    });

Future<void> _post(Uri base, String path, String form) async {
  final http = HttpClient();
  try {
    final req = await http.postUrl(base.resolve(path));
    req.headers.set('X-Hub-Client', 'test/1');
    req.headers.contentType = ContentType('application', 'x-www-form-urlencoded');
    final body = utf8.encode(form);
    req.contentLength = body.length;
    req.add(body);
    final r = await req.close();
    final text = await r.transform(utf8.decoder).join();
    expect(r.statusCode, 200, reason: text);
  } finally {
    http.close();
  }
}

List<String> _codes(HubStall s) => [for (final a in laptopAlarms(HubStatus.fromJson({'audio': _json(s)}, null), null)) a.code];

Map<String, Object?> _json(HubStall s) => {
      'stall': {
        'blocks_per_s': s.blocksPerS, 'behind_s': s.behindS, 'late_blocks': s.lateBlocks, 'cause': s.cause, //
        'tap': s.tap, 'text': s.text, 'alarm': ?s.alarm,
        'now': {'block_us': s.nowBlockUs, 'cause': s.nowCause},
      },
    };

void main() {
  group('(1) the stall line: a note for a dip the buffers covered, the alarm only when the hub is behind', () {
    test('a hub with status.audio.stall.alarm: alarm false at 198 is the note in the hub\'s words, no alarm', () {
      final s = _stall(_audio(alarm: false, text: 'Audio: slow for a moment (198 blocks a second); the output buffers covered it; cause router.'));
      expect((s.slow, s.behind, s.dip, s.alarm, s.lateBlocks), (true, false, true, false, 0));
      final line = stallLine(s);
      expect(line.code, 'kit.audio.dip');
      expect(line.en, 'Audio: slow for a moment (198 blocks a second); the output buffers covered it; cause router.');
      expect(line.args['cause_words'], 'router');
      expect(_codes(s), isNot(contains('kit.alarm.stall')));
    });

    test('alarm true: the BEHIND line and the alarm, whatever the counters say', () {
      final s = _stall(_audio(bps: 147, alarm: true));
      expect((s.behind, s.dip), (true, false));
      expect(stallLine(s).code, 'kit.alarm.stall');
      expect(stallLine(s).en, contains('every output breaks up'));
      expect(_codes(s), contains('kit.alarm.stall'));
    });

    test('an older hub (no alarm field) with behind_s 0: the note in our words, never "every output breaks up"', () {
      // the same second: the hub of eee3e6db wrote its BEHIND line
      final s = _stall(_audio());
      expect(s.alarm, isNull);
      expect((s.behind, s.dip), (false, true));
      final line = stallLine(s);
      expect(line.code, 'kit.audio.dip');
      expect(line.en, 'Audio: slow for a moment (198 blocks a second); the output buffers covered it; cause router.');
      expect(line.en, isNot(contains('breaks up')));
      expect(_codes(s), isEmpty);
    });

    test('an older hub with seconds behind counted: the alarm as before', () {
      final s = _stall(_audio(bps: 147, behindS: 41, late: 233));
      expect((s.behind, s.dip, s.lateBlocks), (true, false, 233));
      expect(stallLine(s).en, 'Audio: BEHIND real time (147 blocks a second): every output breaks up; cause router.');
      expect(_codes(s), ['kit.alarm.stall']);
    });

    test('0 blocks (nothing measured yet) and 199 or more: neither', () {
      for (final bps in [0, 199, 200]) {
        final s = _stall(_audio(bps: bps, behindS: 5, text: bps == 0 ? 'Audio: not measured yet.' : 'Audio: on time, load 41 %; the slowest block took 7.7 ms (router).'));
        expect((s.slow, s.behind, s.dip), (false, false, false), reason: '$bps');
        expect(stallLine(s).code, 'kit.audio', reason: '$bps');
        expect(_codes(s), isEmpty, reason: '$bps');
      }
    });
  });

  group('the film\'s versions on the hub (our Fireflies plan)', () {
    test('(2) the M&E version has no language: zxx, not the place\'s ell', () {
      final f = filmNamesOf(_film('Fireflies', _fireflies));
      expect(f.ready, isTrue, reason: '${f.why?.en}');
      final me = f.slots.firstWhere((s) => s.slot == 'AD');
      expect(me.lang, 'zxx');
      expect(langTo6393(me.lang), (LangResult.kept, 'zxx'), reason: 'the profile keeps it as written');
      // the hall's profile had ell on that place: the change writes zxx
      final live = defaultProfile('Cinema', 16);
      final r = namesChanges(live, f);
      final c = r.changes.firstWhere((c) => c.slot == 'AD');
      expect((c.oldLang, c.lang), ('ell', 'zxx'));
      final p = parseProfile(setBroadcastTexts(serializeProfile(live), r.changes));
      expect(p.ok, isTrue, reason: p.message);
      expect(p.profile.broadcasts[2].lang, 'zxx');
      // a version with a language keeps it
      expect([for (final s in f.slots) s.lang], ['ell', 'ell', 'zxx', 'ell', 'ell']);
    });

    test('(3) the narration mixed over the Original says what plays; typed words stay', () {
      final f = filmNamesOf(_film('Fireflies', _fireflies));
      final v5 = f.slots.firstWhere((s) => s.slot == 'V5');
      expect(v5.programInfo, 'Ελληνικά · ακουστική περιγραφή');
      expect(v5.infoFrom, 'festival');
      // the full AD keeps its own title (it is what plays)
      expect(f.slots.firstWhere((s) => s.slot == 'EL').programInfo, 'Audio Description (film + narration)');
      // the operator's own words are kept
      final typed = [..._fireflies]..[4] = {..._fireflies[4], 'program_info': 'Περιγραφή για τυφλούς'};
      expect(filmNamesOf(_film('Fireflies', typed)).slots.last.programInfo, 'Περιγραφή για τυφλούς');
      // a narration stem not mixed over anything (it plays alone) keeps its title
      final alone = [..._fireflies]..[4] = ({..._fireflies[4]}..remove('stem_over'));
      expect(filmNamesOf(_film('Fireflies', alone)).slots.last.programInfo, 'AD narration only (clean, no film)');
      // no words in the record: the role in English
      final bare = [..._fireflies]..[4] = {..._fireflies[4], 'naming': {'program_info_from': 'title'}};
      expect(filmNamesOf(_film('Fireflies', bare)).slots.last.programInfo, 'Audio description');
    });
  });

  group('against tools/api_sim --stall', () {
    final skip = apiSimSkip();
    const t = Timeout(Duration(seconds: 90));

    for (final withAlarm in [true, false]) {
      test('state=dip is the note, state=behind the alarm (${withAlarm ? 'with' : 'without'} --stall-alarm)', () async {
        final sim = await ApiSim.start(['--mono8', '--no-pin', '--scenario', 'idle', '--stall', if (withAlarm) '--stall-alarm']);
        final client = KitClient(sim.base);
        try {
          var h = await sim.until(client, (h) => h.stall != null);
          expect(stallLine(h.stall!).code, 'kit.audio');
          await _post(sim.base, '/api/v1/sim/stall', 'state=dip');
          h = await sim.until(client, (h) => h.stall?.slow == true);
          expect(h.stall!.alarm, withAlarm ? isFalse : isNull);
          expect(h.stall!.dip, isTrue);
          expect(stallLine(h.stall!).code, 'kit.audio.dip');
          expect(stallLine(h.stall!).en, 'Audio: slow for a moment (198 blocks a second); the output buffers covered it; cause router.');
          expect([for (final a in laptopAlarms(h, null)) a.code], isNot(contains('kit.alarm.stall')));
          // then on time again
          h = await sim.until(client, (h) => h.stall?.slow == false, timeout: const Duration(seconds: 10));
          expect(stallLine(h.stall!).code, 'kit.audio');
          await _post(sim.base, '/api/v1/sim/stall', 'state=behind');
          // (an older hub: once it has counted a second behind)
          h = await sim.until(client, (h) => h.stall?.behind == true);
          expect(stallLine(h.stall!).en, contains('BEHIND real time (147 blocks a second): every output breaks up'));
          expect([for (final a in laptopAlarms(h, null)) a.code], contains('kit.alarm.stall'));
        } finally {
          client.close();
          await sim.stop();
        }
      }, skip: skip, timeout: t);
    }
  });
}
