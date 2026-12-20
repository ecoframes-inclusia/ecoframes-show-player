// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.40.0 (P12g, ADR-0028 points 6 and 7): the Inclusia panel's load line, the audio task's line (its cause when
/// behind), each stream's sound (shared, asleep, not sent); a hub that does not answer in time is "slow", not
/// "offline"; the laptop encoder's three ways in Settings' words; every new word in Greek.
library;

import 'package:ecoframes_show_player/src/l10n/strings.dart';
import 'package:ecoframes_show_player/src/l10n/strings_el.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'kit_fixtures.dart';
import 'support.dart';

Future<Harness> _panel(WidgetTester t, KitView kit, {LanguageChoice language = LanguageChoice.en}) async {
  final h = await pumpScreen(t, idleState(), kit: kit, layout: NamedLayout.setup, language: language, level: UserLevel.technician);
  h.workspace.apply(const ToggleMaximised(PanelId.broadcasts));
  await t.pumpAndSettle();
  // 0.47.0 (P13): the Broadcasts panel's lines and tiles are the Auracast panel's All details (Technician)
  await t.tap(find.byKey(const Key('auracast-details')));
  await t.pumpAndSettle();
  return h;
}

/// The night of 2026-10-07 on a hub with ADR-0028's additions: two versions, streams 3 and 4 share stream 1's
/// encode, the load line, the audio task behind real time ([behind]).
/// 0.53.2 ([dip]): a second seen on the kit of 2026-11-05 on a hub before the alarm field: 198 blocks, nothing behind, its old
/// BEHIND line.
Map<String, Object?> _status({bool behind = false, bool short = false, bool dip = false}) {
  final s = demoStatusJson();
  ((s['broadcasts']! as List)[3] as Map<String, Object?>)['enabled'] = true;
  final m = (s['multicast'] ??= <String, Object?>{'enabled': true, 'running': true}) as Map<String, Object?>;
  m['streams'] = [
    {'enabled': true, 'packets': 1, 'errors': 0, 'sound': 'active', 'shared_with': 0},
    {'enabled': true, 'packets': 1, 'errors': 0, 'sound': 'active', 'shared_with': 0},
    {'enabled': true, 'packets': 1, 'errors': 0, 'sound': 'shared', 'shared_with': 1},
    {'enabled': true, 'packets': 1, 'errors': 0, 'sound': short ? 'not_sent' : 'asleep', 'shared_with': 0},
  ];
  s['audio'] = {
    'stall': {
      'block_max_us': 116060, 'cause': 'taps', 'at_ms': 4123456, 'tap': 'stream', 'tap_us': 112900, //
      'now': {'block_us': 2300, 'cause': 'router', 'at_ms': 8100000},
      'blocks_per_s': behind ? 147 : dip ? 198 : 200, 'load_pct': 38, 'behind_s': behind ? 41 : 0, 'slow_blocks': 1207, 'late_blocks': 233,
      'held_max_us': 9000, 'lean': false, 'lean_s': 0,
      'text': behind || dip
          ? 'Audio: BEHIND real time (${behind ? 147 : 198} blocks a second): every output breaks up; cause taps: stream.'
          : 'Audio: on time, load 38 %; the slowest block took 116 ms (taps: stream).',
    },
  };
  s['load'] = {
    'cycle_pct': short ? 82 : 35, 'margin_pct': 70, 'streams_with_sound': 2, 'shared': 1, 'asleep': short ? 0 : 1, //
    'not_sent': short ? 1 : 0, 'lost': short ? 12 : 0, 'short': short, 'saving': true,
    'text': short
        ? 'Kit load 82 %: 2 streams with sound, 1 shared, 0 asleep; 1 not sent; 12 lost.'
        : 'Kit load 35 %: 2 streams with sound, 1 shared, 1 asleep; 0 lost.',
  };
  return s;
}

String _text(WidgetTester t, String key) => t.widget<Text>(find.byKey(Key(key))).data ?? '';

void main() {
  testWidgets('the Inclusia panel: the load line, the audio task on time, each stream\'s sound', (t) async {
    await _panel(t, viewOf(_status(), demoInfoJson()));
    expect(_text(t, 'bc-load'), 'Kit load 35 %: 2 streams with sound, 1 shared, 1 asleep; 0 lost.');
    expect(_text(t, 'bc-stall'), 'Audio: on time, load 38 %; the slowest block took 116 ms (taps: stream).');
    expect(_text(t, 'bc-sound-1'), 'sound: encoded');
    expect(_text(t, 'bc-sound-3'), "sound: shares stream 1's encode");
    expect(_text(t, 'bc-sound-4'), 'sound: asleep (digital silence)');
  });

  testWidgets('behind real time and short: the cause, a stream not sent; in Greek too', (t) async {
    await _panel(t, viewOf(_status(behind: true, short: true), demoInfoJson()));
    expect(_text(t, 'bc-stall'), 'Audio: BEHIND real time (147 blocks a second): every output breaks up; cause taps: stream.');
    expect(_text(t, 'bc-sound-4'), 'sound: NOT SENT (Inclusia is short of time)');
    expect(_text(t, 'bc-load'), contains('1 not sent'));
    final hub = viewOf(_status(behind: true, short: true), demoInfoJson()).hub!;
    final codes = [for (final a in laptopAlarms(hub, null)) a.code];
    expect(codes, containsAll(['kit.alarm.stall', 'kit.alarm.not_sent']));
    expect(codes, isNot(contains('laptop.alarm.overload')));
  });

  testWidgets('in Greek: the audio task behind, the load, a shared stream', (t) async {
    await _panel(t, viewOf(_status(behind: true, short: true), demoInfoJson()), language: LanguageChoice.el);
    expect(_text(t, 'bc-stall'), startsWith('Ήχος: ΚΑΘΥΣΤΕΡΕΙ σε σχέση με τον πραγματικό χρόνο (147 μπλοκ το δευτερόλεπτο)'));
    expect(_text(t, 'bc-stall'), endsWith('αιτία taps: stream.'));
    expect(_text(t, 'bc-load'), 'Φορτίο Inclusia 82 %: 2 ροές με ήχο, 1 κοινές, 0 σε ύπνο· 1 δεν στέλνονται· 12 χαμένα.');
    expect(_text(t, 'bc-sound-3'), 'ήχος: μοιράζεται την κωδικοποίηση της ροής 1');
  });

  testWidgets('0.53.2: a one-second dip with nothing behind is a calm note, no alarm', (t) async {
    await _panel(t, viewOf(_status(dip: true), demoInfoJson()));
    // (the last 10 s's slowest block was the router's, 2.3 ms; the hub's own line said BEHIND)
    expect(_text(t, 'bc-stall'), 'Audio: slow for a moment (198 blocks a second); the output buffers covered it; cause router.');
    final hub = viewOf(_status(dip: true), demoInfoJson()).hub!;
    expect([for (final a in laptopAlarms(hub, null)) a.code], isNot(contains('kit.alarm.stall')));
  });

  testWidgets('0.53.2: the dip\'s note in Greek', (t) async {
    await _panel(t, viewOf(_status(dip: true), demoInfoJson()), language: LanguageChoice.el);
    expect(_text(t, 'bc-stall'),
        'Ήχος: αργός για μια στιγμή (198 μπλοκ το δευτερόλεπτο)· τον κάλυψαν οι προσωρινές μνήμες των εξόδων· αιτία router.');
  });

  test('a hub that does not answer in time is slow, not offline; a lost one stays offline', () {    const en = AppStrings(), el = AppStringsEl();
    expect(en.attentionKitOffline('no answer within 1.5 s'), 'INCLUSIA DID NOT ANSWER: no answer within 1.5 s (its status may be busy)');
    expect(en.kitOfflineFor('no answer within 1.5 s'), 'INCLUSIA SLOW TO ANSWER');
    expect(en.attentionKitOffline('connection refused'), 'INCLUSIA OFFLINE: connection refused');
    expect(en.kitOfflineFor('connection refused'), 'INCLUSIA OFFLINE');
    expect(el.kitReason('no answer within 1.5 s'), 'καμία απάντηση μέσα σε 1,5 s (ίσως είναι απασχολημένο)');
    expect(el.kitOfflineFor('no answer within 1.5 s'), 'ΤΟ INCLUSIA ΑΡΓΕΙ ΝΑ ΑΠΑΝΤΗΣΕΙ');
    expect(const ReportText().kitOffline('no answer within 1.5 s'), 'INCLUSIA DID NOT ANSWER: no answer within 1.5 s (its status may be busy)');
  });

  test('the laptop encoder\'s three ways: the show file\'s values and their words', () {
    Show show(Object? v) => Show(extra: {'laptop_encoder': ?v});
    expect([for (final v in [null, false, true, 'never']) laptopEncoderModeOf(show(v))],
        [LaptopEncoderMode.auto, LaptopEncoderMode.auto, LaptopEncoderMode.always, LaptopEncoderMode.never]);
    expect(laptopEncoderOn(show(true)), isTrue);
    expect(laptopEncoderOn(show('never')), isFalse);
    const en = AppStrings(), el = AppStringsEl();
    for (final m in LaptopEncoderMode.values) {
      expect(el.se.laptopEncoderMode(m), isNot(en.se.laptopEncoderMode(m)));
    }
    expect(en.se.laptopEncoderMode(LaptopEncoderMode.auto), 'Automatic (when Inclusia is short)');
  });
}
