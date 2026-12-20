// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The kit inside the player (P9, the design notes of the player "The kit inside the player"): the Broadcasts,
/// Routing, Transmitters and Kit tools panels with the hub as the referee: what each shows from the
/// hub's status, what each sends (the requests and their values), show mode greying what the hub
/// refuses, the player's own question before entering show mode (Cancel first), a request waiting for
/// a tap on the hub (and api_sim's simulated tap), the features of an older hub, offline, the keys
/// (Ctrl+Shift+digit, Tab into a panel, Space and Enter on its controls, Esc out, BLACKOUT always), the
/// layouts, and the Greek words (every member has its Greek).
library;

import 'dart:io';

import 'package:ecoframes_show_player/src/features/kit/broadcasts_panel.dart' show BroadcastsPanel;
import 'package:ecoframes_show_player/src/features/kit/kit_controller.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'kit_fixtures.dart';
import 'support.dart';

/// Records every request; [answer] answers the questions the hub would ask (none by default).
class RecKit implements KitCommands {
  RecKit({this.hubAsks = false, this.outcome});

  final bool hubAsks;
  final KitOutcome? outcome;
  final requests = <KitRequest>[];
  final asked = <KitQuestion>[];

  @override
  String? get filmLoaded => null;

  @override
  Future<KitOutcome> runKit(KitRequest r,
      {required Future<bool> Function(KitQuestion q) ask, Future<String?> Function(Msg reason)? askPin}) async {
    requests.add(r);
    if (hubAsks) {
      final q = HubQuestion(r, confirmText: 'Cinema Original will carry USB 1+2 (mono mix).');
      asked.add(q);
      if (!await ask(q)) return const KitOutcome(KitOutcomeKind.declined, "Not done: the operator said no to the hub's question.");
    }
    return outcome ?? const KitOutcome(KitOutcomeKind.done, 'done by the hub');
  }
}

/// Counts every read (the panels of step 1 make none of their own); the library's [files] and their
/// [texts], the hub's log [lines] (step 2).
class RecReads implements KitReads {
  RecReads({this.files = const {}, this.lines = const [], this.logText = 'I (1000) hub_ctl: started\n'});

  /// name -> INI text.
  final Map<String, String> files;
  final List<({int ms, String level, String tag, String msg})> lines;
  final String logText;
  final calls = <String>[];
  final saved = <String, String>{};

  @override
  Future<({List<({String name, int bytes})> files, String? liveSource})> profiles() async {
    calls.add('profiles');
    return (files: [for (final e in files.entries) (name: e.key, bytes: e.value.length)], liveSource: null);
  }

  @override
  Future<KitProfileText> profileText(String name, {Future<String?> Function(Msg reason)? askPin}) async {
    calls.add('profileText $name');
    return (text: files[name] ?? '', error: null);
  }

  @override
  Future<List<({int ms, String level, String tag, String msg})>> hubLogLines({int n = 300}) async {
    calls.add('log');
    return lines;
  }

  @override
  Future<String> hubLogText() async {
    calls.add('logText');
    return logText;
  }

  @override
  Future<String?> saveText(String name, String text) async {
    calls.add('save $name');
    saved[name] = text;
    return 'C:/Users/op/Downloads/$name';
  }

  @override
  Future<void> simHubConfirm(int id, {required bool confirm}) async => calls.add('tap $id $confirm');
}

Set<String> _members(String source, String className) {
  final start = source.indexOf('class $className ');
  final body = source.substring(start);
  final end = body.indexOf('\n}\n');
  final re = RegExp(r'^  (?! |static|final|const|//|@)[A-Za-z_<>?,() ]+?\s(?:get\s+)?([a-zA-Z]\w*)\s*(?:\(|=>|\{)', multiLine: true);
  return {for (final m in re.allMatches(body.substring(0, end))) m[1]!};
}

ButtonStyleButton _button(WidgetTester t, String key) =>
    t.widget<ButtonStyleButton>(find.descendant(of: find.byKey(Key(key)), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton)));

Future<void> _key(WidgetTester t, LogicalKeyboardKey k, {bool control = false, bool shift = false}) async {
  if (control) await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await t.sendKeyEvent(k);
  if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (control) await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await t.pumpAndSettle();
}

Future<Harness> _panel(WidgetTester t, PanelId p,
    {KitView? kit,
    KitCommands? cmds,
    KitReads? reads,
    LanguageChoice language = LanguageChoice.en,
    PlayerState? state,
    String? tab}) async {
  final h = await pumpScreen(t, level: UserLevel.technician, state ?? idleState(),
      kit: kit ?? viewOf(busyStatusJson(), busyInfoJson()),
      kitCommands: cmds ?? RecKit(),
      kitReads: reads ?? RecReads(),
      layout: NamedLayout.setup,
      language: language);
  if (tab != null) h.workspace.apply(SetPanelTab(p, tab));
  h.workspace.apply(ToggleMaximised(p));
  await t.pumpAndSettle();
  // 0.47.0 (P13): the Broadcasts panel's tiles are the Auracast panel's All details (Technician)
  if (p == PanelId.broadcasts) {
    await t.tap(find.byKey(const Key('auracast-details')));
    await t.pumpAndSettle();
  }
  return h;
}

void main() {
  test('every member of KitText has its Greek', () {
    final en = _members(File('lib/src/l10n/kit_strings.dart').readAsStringSync(), 'KitText');
    final el = _members(File('lib/src/l10n/kit_strings_el.dart').readAsStringSync(), 'KitTextEl');
    expect(en.length, greaterThan(100), reason: 'the scan finds the members');
    expect(en.difference(el), isEmpty, reason: 'members without Greek');
  });

  group('Broadcasts', () {
    testWidgets('a tile per broadcast: air, language, board and side, what it plays (amber when changed), phones; '
        'the total against the cap and the full warning', (t) async {
      await _panel(t, PanelId.broadcasts);
      for (final n in ['Cinema Original', 'Cinema EL', 'Audio description', 'Kids']) {
        expect(find.descendant(of: find.byType(BroadcastsPanel), matching: find.text(n)), findsOneWidget);
      }
      expect(find.byKey(const Key('bc-air-4')), findsOneWidget);
      expect(find.textContaining('NO LINK'), findsOneWidget);
      final route = t.widget<Text>(find.byKey(const Key('bc-route-2'))).textSpan!.toPlainText();
      expect(route, 'ELL  |  board A R  |  24_2_1  |  USB 3+4 (mono mix)  ·  profile: USB 2');
      expect(find.text('14 phones listening'), findsOneWidget);
      expect(find.text('Ελληνικά'), findsOneWidget, reason: 'Program_Info as the profile has it');
      expect(t.widget<Text>(find.byKey(const Key('bc-phones-total'))).textSpan!.toPlainText(),
          'Phones listening: 30 of 30: full; more phones play the shared stream.  Refused so far: 4.');
      expect(find.byKey(const Key('bc-phones-full')), findsOneWidget);
      expect(find.byKey(const Key('bc-1-clip')), findsOneWidget);
      expect(find.byKey(const Key('bc-1-route')), findsOneWidget);
      expect(find.byKey(const Key('bc-3-route')), findsOneWidget);
    });

    testWidgets('P11q: the phone-only streams in use below the broadcasts: air, why one waits, channel, phones, level', (t) async {
      final s = demoStatusJson();
      Map<String, Object?> ph(int i, {bool on = true, String name = '', String lang = 'ell', String info = '', String air = 'on_air', int copies = 0}) => {
            'index': i, 'stream': 4 + i, 'enabled': on, 'name': name, 'lang': lang, 'program_info': info, //
            'usb_channel': 3 + i, 'mix': false, 'mix_with': 0, 'group': '239.255.10.${4 + i}:${5010 + 2 * i}', 'air': air, 'copies': copies,
          };
      s['phone_streams'] = [
        ph(1, name: 'Cinema CLEAR', info: 'Καθαροί διάλογοι', copies: 3),
        ph(2, name: 'Cinema FR', lang: 'fra', info: 'Version française', air: 'waiting'),
        ph(3, on: false, name: 'Cinema COMM', lang: 'eng', air: 'off'),
        ph(4, on: false, name: '', lang: '', air: 'off'),
      ];
      (s['direct']! as Map)['per_phone_stream'] = [12, 0, 0, 0];
      (s['usb']! as Map)['channels'] = 8;
      await _panel(t, PanelId.broadcasts, kit: viewOf(s, demoInfoJson()));
      expect(find.text('Phones only (not on Auracast)'), findsOneWidget);
      expect(find.byKey(const Key('bc-phone-1')), findsOneWidget);
      expect(find.byKey(const Key('bc-phone-3')), findsOneWidget, reason: 'off but named: in use');
      expect(find.byKey(const Key('bc-phone-4')), findsNothing);
      expect(t.widget<Text>(find.byKey(const Key('bc-phone-line-1'))).data, 'ELL  |  USB 5  |  stream 5');
      expect(t.widget<Text>(find.byKey(const Key('bc-phone-phones-1'))).data, '12 phones listening');
      expect(find.text('Καθαροί διάλογοι'), findsOneWidget);
      expect(find.text('WAITING'), findsOneWidget);
      expect(t.widget<Text>(find.byKey(const Key('bc-phone-hint-2'))).data, startsWith('Not sent'));
      // an older hub (no phone_streams): no heading
      await _panel(t, PanelId.broadcasts, kit: viewOf(demoStatusJson(), demoInfoJson()));
      expect(find.text('Phones only (not on Auracast)'), findsNothing);
    });

    Map<String, Object?> planB() {
      final s = demoStatusJson();
      Map<String, Object?> ph(int i) => {
            'index': i, 'stream': 4 + i, 'enabled': i <= 2, 'name': 'Cinema P$i', 'lang': 'ell', 'program_info': '', //
            'usb_channel': 3 + i, 'mix': false, 'mix_with': 0, 'group': '239.255.10.${4 + i}:${5010 + 2 * i}', 'air': 'on_air', 'copies': 0,
          };
      s['phone_streams'] = [ph(1), ph(2), ph(3), ph(4)];
      (s['usb']! as Map)['channels'] = 8;
      final m = (s['multicast'] ??= <String, Object?>{'enabled': true, 'running': true}) as Map<String, Object?>;
      m['streams'] = [for (var i = 0; i < 4; i++) {'enabled': true, 'packets': 1, 'errors': 0, 'source': 'hub', 'health': 'ok'}];
      m['phone_streams'] = [
        {'enabled': true, 'packets': 1, 'errors': 0, 'source': 'laptop', 'health': 'ok'},
        {'enabled': true, 'packets': 0, 'errors': 0, 'source': 'none', 'health': 'missing'},
        {'enabled': false, 'packets': 0, 'errors': 0, 'source': 'off', 'health': 'ok'},
        {'enabled': false, 'packets': 0, 'errors': 0, 'source': 'off', 'health': 'ok'},
      ];
      m['laptop'] = {'on': true, 'present': true, 'placed': true, 'hub_encode_max': 4, 'capacity': 8, 'hub_overload': false, 'handoffs': 0, 'quiet_streams': [6]};
      s['plan'] = {'streams': 6, 'planned': 6, 'hub_encoded': 4, 'laptop_encoded': 1, 'quiet': 1, 'bitrate_kbps': 128, 'reason': 'cpu', 'laptop': 'ok', //
        'text': '6 phone streams - 128 kbit/s (by stream count); 4 by the hub, 1 by the laptop, 1 quiet.'};
      return s;
    }

    testWidgets('P11v: plan B: the plan line, the laptop encoder, where each phone stream comes from, QUIET', (t) async {
      final s = planB();
      final h = await _panel(t, PanelId.broadcasts, kit: viewOf(s, demoInfoJson()));
      expect(t.widget<Text>(find.byKey(const Key('bc-plan'))).data, startsWith('Inclusia: 6 phone streams - 128 kbit/s'));
      expect(t.widget<Text>(find.byKey(const Key('bc-source-1'))).data, 'phones: from the hub');
      expect(t.widget<Text>(find.byKey(const Key('bc-source-p1'))).data, 'phones: from the laptop');
      expect(t.widget<Text>(find.byKey(const Key('bc-source-p2'))).data, 'phones: QUIET, no frames from the laptop (missing frames)');
      expect(find.byKey(const Key('bc-source-p3')), findsNothing, reason: 'not enabled');
      expect(find.byKey(const Key('bc-quiet')), findsOneWidget);
      expect(find.byKey(const Key('bc-encoder')), findsNothing);
      h.kit.setEncoder(EncoderReport.fromJson({
        'version': '0.30.0', 'on': true, 'state': 'sending', 'why': 'sending s5', 'hub': {'present': true, 'code': 'ok'}, 'tap': {'open': true}, //
        'streams': [{'stream': 5, 'sending': true, 'source': 'laptop', 'health': 'ok', 'sent': 1500}],
      }));
      await t.pumpAndSettle();
      expect(t.widget<Text>(find.byKey(const Key('bc-encoder'))).data, 'Laptop encoder: sending stream 5');
      // A hub without plan B and no encoder: no source lines at all.
      await _panel(t, PanelId.broadcasts, kit: viewOf(demoStatusJson(), demoInfoJson()));
      expect(find.byKey(const Key('bc-source-1')), findsNothing);
      expect(find.byKey(const Key('bc-plan')), findsNothing);
    });

    testWidgets('P11v: plan B in Greek', (t) async {
      await _panel(t, PanelId.broadcasts, kit: viewOf(planB(), demoInfoJson()), language: LanguageChoice.el);
      expect(t.widget<Text>(find.byKey(const Key('bc-source-p2'))).data, startsWith('κινητά: ΣΙΓΗ'));
      expect(t.widget<Text>(find.byKey(const Key('bc-source-p1'))).data, 'κινητά: από τον φορητό');
      expect(find.text('ΣΙΓΗ'), findsOneWidget);
    });

    testWidgets("P11s: the loaded film's planned name next to each broadcast's live name, with its state", (t) async {
      final h = await _panel(t, PanelId.broadcasts);
      expect(find.byKey(const Key('bc-planned-heading')), findsNothing);
      h.kit.setPlanned(demoNamesPlan);
      await t.pumpAndSettle();
      expect(find.text('Names of the loaded film, Rio, 2026'), findsOneWidget);
      String line(int n) => t.widget<Text>(find.byKey(Key('bc-planned-$n'))).data!;
      expect(line(1), 'Film: Cinema EN · applied');
      expect(line(2), 'Film: Cinema PT-BR · waiting (Inclusia hears sound on USB 3)');
      expect(line(3), 'Film: Cinema PT-BR AD · not confirmed (its sound versions are not confirmed (Sound and languages))');
      expect(line(4), 'Film: Cinema EN 2 · not applied (the film has started)');
      // a film that brings no names says why; none loaded: nothing
      h.kit.setPlanned(const NamesPlan('Rio', [], why: Msg('names.why.not_read', 'its sound versions were not read')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('bc-planned-none')), findsOneWidget);
      h.kit.setPlanned(null);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('bc-planned-heading')), findsNothing);
    });

    testWidgets('P11s: the planned names in Greek', (t) async {
      final h = await _panel(t, PanelId.broadcasts, language: LanguageChoice.el);
      h.kit.setPlanned(demoNamesPlan);
      await t.pumpAndSettle();
      expect(t.widget<Text>(find.byKey(const Key('bc-planned-2'))).data, 'Ταινία: Cinema PT-BR · σε αναμονή (το Inclusia ακούει ήχο στο USB 3)');
    });

    testWidgets('ROUTE? opens the Routing panel', (t) async {
      final h = await _panel(t, PanelId.broadcasts);
      await t.tap(find.byKey(const Key('bc-1-route')));
      await t.pumpAndSettle();
      expect(h.workspace.state.maximised, isNull);
      expect(h.workspace.state.inSight(PanelId.routing), isTrue);
    });

    testWidgets('direct copies off: nothing about phones', (t) async {
      final s = demoStatusJson();
      (s['direct']! as Map)['on'] = false;
      await _panel(t, PanelId.broadcasts, kit: viewOf(s, demoInfoJson()));
      expect(find.textContaining('phones'), findsNothing);
      expect(find.textContaining('Phones'), findsNothing);
    });
  });

  group('Routing', () {
    testWidgets('a source button sends the route with its values; the selected one is pressed; Back to the profile', (t) async {
      final kit = RecKit();
      await _panel(t, PanelId.routing, cmds: kit);
      expect(find.text('Cinema Original and Cinema EL play the two halves of the stereo pair USB 1+2. Suggested: USB 1+2 (mono mix).'),
          findsOneWidget, reason: 'the hub\'s sentence');
      await t.tap(find.byKey(const Key('route-1-0-1')));
      await t.pumpAndSettle();
      final r = kit.requests.single;
      expect(r.command, KitCommand.route);
      expect(r.fields, {'broadcast': '1', 'ch': '0', 'ch2': '1'});
      expect(r.target, 'Cinema Original');
      expect(find.byKey(const Key('routing-notice')), findsOneWidget, reason: 'the result where it was asked');
      expect(_button(t, 'routing-reset').onPressed, isNotNull, reason: 'Cinema EL plays a live route');
      await t.tap(find.byKey(const Key('routing-reset')));
      await t.pumpAndSettle();
      expect(kit.requests.last.fields, {'broadcast': 'all'});
    });

    testWidgets('Use the suggestion; Dismiss; any other pair', (t) async {
      final kit = RecKit();
      await _panel(t, PanelId.routing, cmds: kit);
      await t.tap(find.byKey(const Key('finding-use-1')));
      await t.pumpAndSettle();
      expect(kit.requests.last.command, KitCommand.suggestionApply);
      expect(kit.requests.last.fields, {'broadcast': '1'});
      await t.ensureVisible(find.byKey(const Key('finding-dismiss-3')));
      await t.tap(find.byKey(const Key('finding-dismiss-3')));
      await t.pumpAndSettle();
      expect(kit.requests.last.command, KitCommand.suggestionDismiss);
      expect(find.byKey(const Key('finding-use-3')), findsNothing, reason: 'no suggestion: Choose a source');
      // Other mix: USB 2 + USB 4 for Kids
      await t.ensureVisible(find.byKey(const Key('mix-a-4')));
      await t.tap(find.byKey(const Key('mix-a-4')));
      await t.pumpAndSettle();
      await t.tap(find.text('USB 2').last);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('mix-b-4')));
      await t.pumpAndSettle();
      await t.tap(find.text('USB 4').last);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('mix-set-4')));
      await t.pumpAndSettle();
      expect(kit.requests.last.fields, {'broadcast': '4', 'ch': '1', 'ch2': '3'});
    });

    testWidgets('the hub\'s on-air question: its words, Cancel is the default (Enter), nothing changes', (t) async {
      final kit = RecKit(hubAsks: true);
      await _panel(t, PanelId.routing, cmds: kit);
      await t.tap(find.byKey(const Key('route-1-0-1')));
      await t.pumpAndSettle();
      expect(find.text('Inclusia asks'), findsOneWidget);
      expect(find.text('Cinema Original will carry USB 1+2 (mono mix).'), findsOneWidget);
      expect(find.text('Change on air'), findsOneWidget, reason: 'op-app\'s button');
      await _key(t, LogicalKeyboardKey.enter);
      expect(find.text('Inclusia asks'), findsNothing);
      expect(find.textContaining('the operator said no'), findsOneWidget);
    });

    testWidgets('show mode: the pickers greyed with the notice; Dismiss stays', (t) async {
      await _panel(t, PanelId.routing, kit: viewOf(busyStatusJson(show: true), busyInfoJson()));
      expect(find.byKey(const Key('routing-locked')), findsOneWidget);
      expect(_button(t, 'route-1-0-1').onPressed, isNull);
      expect(_button(t, 'finding-use-1').onPressed, isNull);
      expect(_button(t, 'routing-reset').onPressed, isNull);
      expect(_button(t, 'finding-dismiss-1').onPressed, isNotNull, reason: 'the hub allows a dismissal in every state');
    });

    testWidgets('every USB channel: its level, CLIP, the broadcasts that play it', (t) async {
      await _panel(t, PanelId.routing);
      await t.ensureVisible(find.byKey(const Key('input-3')));
      expect(find.byKey(const Key('input-0-clip')), findsOneWidget);
      expect(find.text('Cinema EL, Audio description'), findsOneWidget, reason: 'USB 3');
      expect(find.text(printCaps('From the laptop (Inclusia Hub 4ch)')), findsOneWidget, reason: '0.49.0 (item 31): a section label');
    });
  });

  group('Transmitters', () {
    testWidgets('per S31: link, firmware and a mismatch, BT address, input, drift, CPU, slots; no HELLO; phones counters',
        (t) async {
      await _panel(t, PanelId.transmitters);
      expect(find.text('Transmitter module 1 (board A) - ready'), findsOneWidget);
      expect(find.byKey(const Key('tx-mismatch-A')), findsOneWidget);
      expect(find.text('7C:DF:A1:E3:31:0A'), findsOneWidget);
      expect(find.text('locked, ring 20.0 ms, drift +12.300 ppm'), findsOneWidget);
      expect(find.text('Transmitter module 2 (board B) - offline'), findsOneWidget);
      expect(find.text("waiting for the transmitter module's HELLO"), findsOneWidget);
      expect(find.text('WARN: link lost (no HELLO for 3 s)'), findsOneWidget);
      await t.ensureVisible(find.byKey(const Key('tx-phones-total')));
      expect(find.text('4, of them 4 because Inclusia was full'), findsNothing);
      expect(find.text('6, of them 4 because Inclusia was full'), findsOneWidget);
      expect(find.byKey(const Key('mcast-line')), findsOneWidget);
    });
  });

  group('Kit tools', () {
    testWidgets('routing test, speaker volume, local listening: each sends the hub its request', (t) async {
      final kit = RecKit();
      await _panel(t, PanelId.kitSetup, cmds: kit);
      await t.tap(find.byKey(const Key('tools-rtest')));
      await t.pumpAndSettle();
      expect(kit.requests.last.command, KitCommand.routingTestOff, reason: 'it runs: the button ends it');
      expect(find.byKey(const Key('tools-volume')), findsOneWidget);
      await t.tap(find.byKey(const Key('tools-vol-up')));
      await t.pumpAndSettle();
      expect(kit.requests.last.fields, {'volume': '60'});
      await t.tap(find.byKey(const Key('tools-monitor')));
      await t.pumpAndSettle();
      expect(find.text('Cinema EL (as sent: USB 3+4 (mono mix))'), findsWidgets);
      await t.tap(find.text('USB 1 - Cinema Original').last);
      await t.pumpAndSettle();
      expect(kit.requests.last.fields, {'channel': '0'});
      expect(find.text('4 ch on USB-A port 1 · sound card "Inclusia Hub 4ch"'), findsOneWidget);
      expect(find.text('"Cinema" (presentation time 500 ms, from cinema.ini)'), findsOneWidget);
      expect(find.text('announced to the phones as 468 ms'), findsOneWidget);
    });

    testWidgets('entering show mode asks first, Cancel the default: Enter sends nothing; the button sends it', (t) async {
      final kit = RecKit();
      await _panel(t, PanelId.kitSetup, cmds: kit);
      await t.tap(find.byKey(const Key('tools-show-on')));
      await t.pumpAndSettle();
      expect(find.text('Enter show mode?'), findsOneWidget);
      await _key(t, LogicalKeyboardKey.enter);
      expect(kit.requests, isEmpty);
      await t.tap(find.byKey(const Key('tools-show-on')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('kit-ask-yes')));
      await t.pumpAndSettle();
      expect(kit.requests.single.command, KitCommand.showModeOn);
    });

    testWidgets('show mode: locked but STOP-side controls; leave waits for the hub; api_sim\'s tap', (t) async {
      final kit = RecKit();
      final reads = RecReads();
      await _panel(t, PanelId.kitSetup,
          cmds: kit, reads: reads, kit: viewOf(busyStatusJson(show: true)..['simulated'] = true, busyInfoJson(simulated: true)));
      expect(find.byKey(const Key('tools-locked')), findsOneWidget);
      expect(_button(t, 'tools-show-on').onPressed, isNull);
      expect(_button(t, 'tools-reload').onPressed, isNull);
      expect(_button(t, 'tools-vol-up').onPressed, isNotNull, reason: 'the speaker\'s volume works in show mode');
      expect(_button(t, 'tools-show-off').onPressed, isNull, reason: 'a request already waits for the tap');
      expect(find.byKey(const Key('tools-pending')), findsOneWidget);
      expect(find.textContaining('Leave show mode'), findsWidgets);
      await t.tap(find.byKey(const Key('sim-tap-confirm')));
      await t.pumpAndSettle();
      expect(reads.calls, ['tap 7 true'], reason: "api_sim's touchscreen tap (simulation only)");
      expect(kit.requests, isEmpty);
    });

    testWidgets('the kit settings, read-only, with a refused control.ini value', (t) async {
      await _panel(t, PanelId.kitSetup);
      await t.ensureVisible(find.byKey(const Key('kit-settings')));
      expect(find.text(printCaps('Inclusia settings (read-only)')), findsOneWidget, reason: '0.49.0 (item 31): a section label');
      expect(find.text('control.ini line 18: the web page was refused; the default is used.'), findsOneWidget);
      expect(find.text('Σινέ Θησείο Wi-Fi'), findsOneWidget);
      expect(find.text('open, no PIN'), findsOneWidget);
      expect(find.text('30'), findsWidgets);
    });

    testWidgets('a hub without a speaker; a hub that cannot play a broadcast to it', (t) async {
      final info = busyInfoJson();
      (info['features']! as Map)['monitor_out'] = false;
      await _panel(t, PanelId.kitSetup, kit: viewOf(busyStatusJson(), info));
      expect(find.text('This Inclusia has no local monitor output.'), findsOneWidget);
      expect(find.byKey(const Key('tools-volume')), findsNothing);
    });

    testWidgets('Reload with no profile.ini on the card: the hub\'s words and how to get one there', (t) async {
      final kit = RecKit(outcome: const KitOutcome(KitOutcomeKind.refused, 'No profile profile.ini on the card.', code: 'NOT_FOUND'));
      await _panel(t, PanelId.kitSetup, cmds: kit, kit: viewOf(demoStatusJson(), demoInfoJson()));
      await t.tap(find.byKey(const Key('tools-reload')));
      await t.pumpAndSettle();
      expect(find.textContaining('No profile profile.ini on the card. Apply a profile in Inclusia setup, Profiles tab'), findsOneWidget);
    });
  });

  group('the panels and the hub', () {
    testWidgets('no request of their own: the four panels read only the kit panel\'s status', (t) async {
      final reads = RecReads();
      final h = await pumpScreen(t, level: UserLevel.technician, playingState(),
          kit: viewOf(busyStatusJson(), busyInfoJson()), kitCommands: RecKit(), kitReads: reads, layout: NamedLayout.setup);
      for (final p in [PanelId.broadcasts, PanelId.routing, PanelId.transmitters, PanelId.kitSetup]) {
        h.workspace.apply(ToggleMaximised(p));
        await t.pumpAndSettle();
      }
      for (var i = 0; i < 5; i++) {
        h.kitViews.add(viewOf(busyStatusJson(), busyInfoJson()));
        await t.pump(const Duration(milliseconds: 200));
      }
      expect(reads.calls, isEmpty);
    });

    testWidgets('offline: KIT OFFLINE with the last status greyed; nothing can be sent', (t) async {
      await _panel(t, PanelId.routing, kit: viewOf(busyStatusJson(), busyInfoJson(), online: false));
      expect(find.byKey(const Key('routing-offline')), findsOneWidget);
      expect(find.textContaining('what you see is the last status'), findsOneWidget);
      expect(_button(t, 'route-1-0-1').onPressed, isNull);
      expect(find.byKey(const Key('input-0')), findsNothing, reason: 'no meters: old levels would look live');
    });

    testWidgets('the microSD card that cannot be written: a red line on the panels', (t) async {
      final s = busyStatusJson();
      (s['microsd']! as Map)['read_only'] = true;
      await _panel(t, PanelId.kitSetup, kit: viewOf(s, busyInfoJson()));
      expect(find.byKey(const Key('kit_tools-sd')), findsOneWidget);
    });
  });

  group('keys and focus', () {
    testWidgets('Ctrl+Shift+1..4 show and hide the kit panels, Ctrl+Shift+5 and 6 open their old panels\' tabs; '
        'the F1 sheet lists them', (t) async {
      final h = await pumpScreen(t, level: UserLevel.technician, idleState(), kitCommands: RecKit(), layout: NamedLayout.show);
      expect(h.workspace.layout.isVisible(PanelId.routing), isFalse);
      await _key(t, LogicalKeyboardKey.digit2, control: true, shift: true);
      expect(h.workspace.layout.isVisible(PanelId.routing), isTrue);
      await _key(t, LogicalKeyboardKey.digit1, control: true, shift: true);
      expect(h.workspace.layout.isVisible(PanelId.broadcasts), isTrue);
      await _key(t, LogicalKeyboardKey.digit2, control: true, shift: true);
      expect(h.workspace.layout.isVisible(PanelId.routing), isFalse);
      await _key(t, LogicalKeyboardKey.digit6, control: true, shift: true);
      expect(h.workspace.state.inSight(PanelId.logs), isTrue, reason: 'Ctrl+Shift+6: Logs (the Kit log before)');
      expect(h.workspace.layout.slot(PanelId.logs).activeTab, PanelTabs.kitLog);
      await _key(t, LogicalKeyboardKey.digit8, control: true);
      expect(h.workspace.state.inSight(PanelId.logs), isTrue, reason: 'Ctrl+8 on Logs on another tab: its Show tab');
      expect(h.workspace.layout.slot(PanelId.logs).activeTab, PanelTabs.showLog);
      await _key(t, LogicalKeyboardKey.digit8, control: true);
      expect(h.workspace.layout.isVisible(PanelId.logs), isFalse, reason: 'Ctrl+8 again: hidden');
      await _key(t, LogicalKeyboardKey.digit5, control: true, shift: true);
      expect(h.workspace.state.inSight(PanelId.kitSetup), isTrue, reason: 'Ctrl+Shift+5: Kit setup (Profiles before)');
      expect(h.workspace.layout.slot(PanelId.kitSetup).activeTab, PanelTabs.profiles);
      await _key(t, LogicalKeyboardKey.digit4, control: true, shift: true);
      expect(h.workspace.layout.slot(PanelId.kitSetup).activeTab, PanelTabs.tools, reason: 'Ctrl+Shift+4: its Tools tab');
      await _key(t, LogicalKeyboardKey.f1);
      expect(find.descendant(of: find.byType(Table), matching: find.text('Ctrl+Shift+4')), findsOneWidget);
      expect(find.text('Show or hide the panel Inclusia setup: tools'), findsOneWidget);
      expect(find.text('Logs on its Inclusia tab (was the Kit log panel)'), findsOneWidget);
      expect(find.text('The Inclusia panel with its USB meters (was the Meters panel)'), findsOneWidget);
    });

    testWidgets('Tab into a panel, Space presses the control, Esc gives the keys back; BLACKOUT always', (t) async {
      final kit = RecKit();
      final h = await _panel(t, PanelId.kitSetup, cmds: kit, kit: viewOf(demoStatusJson(), demoInfoJson()), state: idleState());
      await _key(t, LogicalKeyboardKey.tab); // the first control: the routing test
      await _key(t, LogicalKeyboardKey.space);
      expect(kit.requests.single.command, KitCommand.routingTestOn, reason: 'Space pressed the focused button');
      expect(h.commands.performed, isNot(contains(PlayerAction.playPause)));
      await _key(t, LogicalKeyboardKey.keyB);
      await _key(t, LogicalKeyboardKey.keyB);
      expect(h.commands.performed, contains(PlayerAction.blackout), reason: 'B is BLACKOUT wherever the focus is');
      await _key(t, LogicalKeyboardKey.escape);
      await _key(t, LogicalKeyboardKey.space);
      expect(h.commands.performed, contains(PlayerAction.playPause), reason: 'after Esc, Space is play/pause again');
      expect(kit.requests, hasLength(1));
    });

    testWidgets('a click does not keep the focus: Space stays play/pause', (t) async {
      final kit = RecKit();
      final h = await _panel(t, PanelId.kitSetup, cmds: kit, kit: viewOf(demoStatusJson(), demoInfoJson()), state: idleState());
      await t.tap(find.byKey(const Key('tools-vol-up')));
      await t.pumpAndSettle();
      await _key(t, LogicalKeyboardKey.space);
      expect(kit.requests, hasLength(1));
      expect(h.commands.performed, contains(PlayerAction.playPause));
    });
  });

  group('layouts', () {
    test('0.15.0: the kit\'s detail panels live in Auracast & Wi-Fi; Setup has Kit setup collapsed; Show the Kit panel alone', () {
      final setup = Layouts.setup;
      expect(setup.slot(PanelId.preview).open, isTrue);
      expect(setup.where(PanelId.preview), (1, 0));
      expect(setup.slot(PanelId.kitSetup).visible && setup.slot(PanelId.kitSetup).collapsed, isTrue);
      expect(setup.slot(PanelId.projector).visible && setup.slot(PanelId.projector).collapsed, isTrue);
      for (final p in [PanelId.broadcasts, PanelId.routing, PanelId.transmitters]) {
        expect(setup.isVisible(p), isFalse, reason: '$p in Setup');
        // 0.47.0 (P13): the boards are in the compact Auracast panel; the Transmitters' details panel is hidden
        expect(Layouts.auracast.slot(p).open, p != PanelId.transmitters, reason: '$p in Auracast & Wi-Fi');
      }
      for (final p in PanelId.values.where((p) => p.isKitPanel)) {
        expect(Layouts.show.isVisible(p), isFalse, reason: '$p in Show');
        expect(Layouts.rehearsal.isVisible(p), isFalse, reason: '$p in Rehearsal');
      }
      expect(Layouts.show.slot(PanelId.kit).open, isTrue);
    });

    test('a 0.9 workspace.json: the built-in layouts come as built, My layout keeps its own', () {
      Map<String, Object?> old(WorkspaceLayout l) {
        final j = l.toJson();
        j['columns'] = [
          for (final c in j['columns']! as List)
            [for (final s in c as List) if (!(PanelId.fromJson((s as Map)['id'])?.isKitPanel ?? false)) s],
        ];
        return j;
      }

      final st = WorkspaceState.fromJson({
        'format': 'show-player-workspace',
        'version': 1,
        'layout': 'setup',
        'layouts': {for (final l in NamedLayout.values) l.json: old(Layouts.of(l))},
      });
      expect(st.layouts[NamedLayout.setup], Layouts.setup, reason: 'the same as a fresh Setup');
      expect(st.layouts[NamedLayout.show], Layouts.show);
      final mine = st.layouts[NamedLayout.mine]!;
      for (final p in PanelId.values.where((p) => p.isKitPanel)) {
        expect(mine.isVisible(p), isFalse, reason: 'My layout: $p hidden');
      }
    });

    testWidgets('BLACKOUT stays below every layout with the kit panels, maximised too', (t) async {
      final h = await pumpScreen(t, level: UserLevel.technician, playingState(), kitCommands: RecKit(), layout: NamedLayout.setup);
      expect(find.byKey(const Key('blackout')), findsOneWidget);
      h.workspace.apply(const ToggleMaximised(PanelId.routing));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('blackout')), findsOneWidget);
    });
  });

  group('Greek', () {
    testWidgets('the panels in Greek: the chips in capitals without accents, a finding phrased from its fields', (t) async {
      await _panel(t, PanelId.routing, language: LanguageChoice.el);
      expect(find.text('ΔΡΟΜΟΛΟΓΗΣΗ'), findsOneWidget, reason: 'the title');
      expect(
          find.text('Cinema Original και Cinema EL παίζουν τα δύο μισά του ίδιου στερεοφωνικού ζεύγους USB 1+2. '
              'Προτείνεται: USB 1+2 (μονοφωνική μίξη).'),
          findsOneWidget);
      expect(find.text('Χρήση: USB 1+2 (μονοφωνική μίξη)'), findsOneWidget);
      expect(find.textContaining('ΣΤΟΝ ΑΕΡΑ'), findsWidgets);
    });
  });
}
