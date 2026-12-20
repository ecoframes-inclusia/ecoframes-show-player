// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Profiles and Kit log panels (P9 step 2): the library read when the panel opens (never while it
/// is collapsed), open, apply, delete (asked first, Cancel the default); the editor's form and INI
/// text with the hub's rules (the port), the hub's refusal opening the text at its line, a file for
/// the other card with Move and Both, Save, Save and apply, Download; a hub without the library; the
/// Kit log newest first with its warnings filter, never read by itself while a film is loaded, and
/// its download.
library;

import 'package:ecoframes_show_player/src/features/kit/kit_log_panel.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'kit_fixtures.dart';
import 'kit_panels_test.dart' show RecKit, RecReads;
import 'support.dart';

final cinemaIni = serializeProfile(defaultProfile('Cinema', 4));
final eightIni = serializeProfile(defaultProfile('Eight', 8));

const logLines = [
  (ms: 1000, level: 'I', tag: 'hub_ctl', msg: 'state setup -> on_air'),
  (ms: 61000, level: 'W', tag: 'hub_link', msg: 'S31 #2: link lost'),
  (ms: 3723000, level: 'E', tag: 'sdstore', msg: 'card write failed'),
];

Future<Harness> _open(WidgetTester t, PanelId p,
    {RecReads? reads, RecKit? kit, KitView? view, PlayerState? state, LanguageChoice language = LanguageChoice.en, String? tab}) async {
  final h = await pumpScreen(t, level: UserLevel.technician, state ?? idleState(),
      kit: view ?? viewOf(demoStatusJson(), demoInfoJson()),
      kitCommands: kit ?? RecKit(),
      kitReads: reads ?? RecReads(files: {'cinema.ini': cinemaIni, 'eight.ini': eightIni}, lines: logLines),
      layout: NamedLayout.setup,
      language: language);
  if (tab != null) h.workspace.apply(SetPanelTab(p, tab));
  h.workspace.apply(ToggleMaximised(p));
  await t.pumpAndSettle();
  return h;
}

ButtonStyleButton _btn(WidgetTester t, String key) =>
    t.widget<ButtonStyleButton>(find.descendant(of: find.byKey(Key(key)), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton), matchRoot: true));

void main() {
  group('Profiles', () {
    testWidgets('read only when the operator opens its tab: Kit setup collapsed in Setup, no request', (t) async {
      final reads = RecReads(files: {'cinema.ini': cinemaIni});
      final h = await pumpScreen(t, level: UserLevel.technician, idleState(), kitCommands: RecKit(), kitReads: reads, layout: NamedLayout.setup);
      expect(h.workspace.layout.isCollapsed(PanelId.kitSetup), isTrue);
      h.workspace.apply(const SetPanelTab(PanelId.kitSetup, PanelTabs.profiles));
      await t.pumpAndSettle();
      expect(reads.calls, isEmpty, reason: 'collapsed: nothing read');
      h.workspace.apply(const ToggleCollapsed(PanelId.kitSetup));
      await t.pumpAndSettle();
      expect(reads.calls, ['profiles']);
    });

    testWidgets('the files, the live one marked; Apply; Delete asks first (Cancel the default)', (t) async {
      final kit = RecKit();
      await _open(t, PanelId.kitSetup, tab: PanelTabs.profiles, kit: kit);
      expect(find.byKey(const Key('profile-cinema.ini')), findsOneWidget);
      expect(find.text('LIVE'), findsOneWidget, reason: 'cinema.ini is the profile_source');
      expect(find.text('Live now: "Cinema" (from cinema.ini) · presentation time 500 ms'), findsOneWidget);
      await t.tap(find.byKey(const Key('profile-apply-eight.ini')));
      await t.pumpAndSettle();
      expect(kit.requests.last.fields, {'name': 'eight.ini'});
      expect(kit.requests.last.command, KitCommand.profileApply);
      await t.tap(find.byKey(const Key('profile-delete-eight.ini')));
      await t.pumpAndSettle();
      expect(find.text('Delete eight.ini?'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(kit.requests, hasLength(1), reason: 'Enter pressed Cancel');
      await t.tap(find.byKey(const Key('profile-delete-eight.ini')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('kit-ask-yes')));
      await t.pumpAndSettle();
      expect(kit.requests.last.command, KitCommand.profileDelete);
    });

    testWidgets('open: the form with the hub\'s rules as the operator types; the INI text; Save sends the canonical file',
        (t) async {
      final kit = RecKit();
      final reads = RecReads(files: {'cinema.ini': cinemaIni});
      await _open(t, PanelId.kitSetup, tab: PanelTabs.profiles, kit: kit, reads: reads);
      await t.tap(find.byKey(const Key('profile-open-cinema.ini')));
      await t.pumpAndSettle();
      expect(reads.calls, contains('profileText cinema.ini'));
      expect(find.text('Valid.'), findsOneWidget);
      // a broadcast name too short: the hub's own message, at once
      await t.enterText(find.byKey(const ValueKey('pe-b0-name-0')), 'AB');
      await t.pump();
      expect(find.textContaining('Not valid: '), findsOneWidget);
      expect(_btn(t, 'pe-save').onPressed, isNull);
      await t.enterText(find.byKey(const ValueKey('pe-b0-name-0')), 'Cinema ENG');
      await t.pump();
      expect(find.text('Valid, not saved yet.'), findsOneWidget);
      // the INI text shows what will be saved
      await t.tap(find.text('INI text').first);
      await t.pumpAndSettle();
      final text = t.widget<TextField>(find.byKey(const Key('pe-text'))).controller!.text;
      expect(text, contains('name = Cinema ENG'));
      await t.tap(find.byKey(const Key('pe-save')));
      await t.pumpAndSettle();
      expect(find.text('Overwrite cinema.ini?'), findsOneWidget);
      await t.tap(find.byKey(const Key('kit-ask-yes')));
      await t.pumpAndSettle();
      final r = kit.requests.single;
      expect(r.command, KitCommand.profileSave);
      expect(r.fields['name'], 'cinema.ini');
      // 0.46.3 (P12t): T is added to a profile without it (the show's, else 500), and the editor shows it
      expect(r.fields['text'], ensurePresentationMs(text, demoShow.sync.presentationMs).text);
    });

    testWidgets('the hub refuses the file: the INI text opens with its line and words', (t) async {
      final kit = RecKit(
          outcome: const KitOutcome(KitOutcomeKind.refused, 'Line 7: broadcast.1.name: 4..32 bytes',
              code: 'INVALID', body: {'ok': false, 'error': 'INVALID', 'message': 'broadcast.1.name: 4..32 bytes', 'line': 7}));
      await _open(t, PanelId.kitSetup, tab: PanelTabs.profiles, kit: kit);
      await t.tap(find.byKey(const Key('profiles-new')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('pe-save')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('pe-text')), findsOneWidget);
      expect(find.text('Not valid: line 7: broadcast.1.name: 4..32 bytes'), findsOneWidget);
    });

    testWidgets('a file for the other card: the card check, no Save and apply, Move it to this hub\'s card', (t) async {
      await _open(t, PanelId.kitSetup, tab: PanelTabs.profiles);
      await t.tap(find.byKey(const Key('profile-open-eight.ini')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('pe-card')), findsOneWidget);
      expect(find.textContaining('this Inclusia refuses it when it is applied'), findsOneWidget);
      expect(_btn(t, 'pe-save-apply').onPressed, isNull);
      expect(find.byKey(const Key('pe-both')), findsOneWidget);
      await t.tap(find.byKey(const Key('pe-move')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('pe-card')), findsNothing);
      expect(find.textContaining('Now for the 4-channel card'), findsOneWidget);
      expect(_btn(t, 'pe-save-apply').onPressed, isNotNull);
    });

    testWidgets('P11q: Mono 8 layout, a phone-only stream switched on and named; the INI text has [phone.1]', (t) async {
      await _open(t, PanelId.kitSetup, tab: PanelTabs.profiles);
      await t.tap(find.byKey(const Key('profile-open-eight.ini')));
      await t.pumpAndSettle();
      Finder field(String prefix) => find.byWidgetPredicate((w) => w is TextFormField && '${w.key}'.contains("'pe-$prefix-"));
      await t.ensureVisible(find.byKey(const Key('pe-mono8')));
      await t.tap(find.byKey(const Key('pe-mono8')));
      await t.pumpAndSettle();
      expect(find.text('Mono 8 layout: the broadcasts on USB 1..4, the phone-only streams on USB 5..8. Check and save.'), findsOneWidget);
      expect(find.byKey(const Key('pe-mono8-already')), findsOneWidget);
      await t.ensureVisible(find.byKey(const Key('pe-p0-enabled')));
      await t.tap(find.byKey(const Key('pe-p0-enabled')));
      await t.pumpAndSettle();
      expect(find.textContaining('Not valid: phone.1.name'), findsOneWidget);
      await t.enterText(field('p0-name'), 'Eight CLEAR');
      await t.enterText(field('p0-lang'), 'ell');
      await t.pump();
      expect(find.text('Valid, not saved yet.'), findsOneWidget);
      await t.tap(find.text('INI text').first);
      await t.pumpAndSettle();
      final text = t.widget<TextField>(find.byKey(const Key('pe-text'))).controller!.text;
      expect(text, contains('[phone.1]\nenabled = true\nname = Eight CLEAR\nlang = ell\nprogram_info =\nusb_channel = 4\n'));
      final back = parseProfile(text).profile;
      expect(isMono8Layout(back), isTrue);
      expect(back.broadcasts.every((b) => !b.mix), isTrue);
    });

    testWidgets('P11w: the 16-channel card: Mono 16 layout, phone stream 12, the plan keys and the touchscreen language', (t) async {
      final status = demoStatusJson();
      status['usb'] = {...(status['usb']! as Map), 'channels': 16, 'card': 'Inclusia Hub 16ch'};
      final info = demoInfoJson()
        ..['usb_channels'] = 16
        ..['usb_card'] = 'Inclusia Hub 16ch';
      await _open(t, PanelId.kitSetup, tab: PanelTabs.profiles, view: viewOf(status, info));
      await t.tap(find.byKey(const Key('profile-open-eight.ini')));
      await t.pumpAndSettle();
      Finder field(String prefix) => find.byWidgetPredicate((w) => w is TextFormField && '${w.key}'.contains("'pe-$prefix-"));
      expect(find.byKey(const Key('pe-card')), findsOneWidget); // a file for the 8-channel card
      expect(find.byKey(const Key('pe-mono8')), findsNothing);
      await t.ensureVisible(find.byKey(const Key('pe-mono16')));
      await t.tap(find.byKey(const Key('pe-mono16')));
      await t.pumpAndSettle();
      expect(find.text('Mono 16 layout: the broadcasts on USB 1..4, the phone-only streams on USB 5..16. Check and save.'), findsOneWidget);
      expect(find.byKey(const Key('pe-mono16-already')), findsOneWidget);
      expect(find.byKey(const Key('pe-card')), findsNothing);
      await t.ensureVisible(find.byKey(const Key('pe-p11-enabled')));
      await t.tap(find.byKey(const Key('pe-p11-enabled')));
      await t.pumpAndSettle();
      await t.enterText(field('p11-name'), 'Eight PT-BR');
      await t.enterText(field('p11-lang'), 'por');
      await t.ensureVisible(field('ui-lang'));
      await t.enterText(field('ui-lang'), 'ell');
      await t.pump();
      expect(find.text('Valid, not saved yet.'), findsOneWidget);
      await t.ensureVisible(find.byWidgetPredicate((w) => '${w.key}'.contains("'pe-hub-encode-max-")));
      await t.tap(find.byWidgetPredicate((w) => w is DropdownButtonFormField<int> && '${w.key}'.contains("'pe-hub-encode-max-")));
      await t.pumpAndSettle();
      await t.tap(find.text('6').last);
      await t.pumpAndSettle();
      await t.tap(find.text('INI text').first);
      await t.pumpAndSettle();
      final text = t.widget<TextField>(find.byKey(const Key('pe-text'))).controller!.text;
      expect(text, contains('input_channels = 16\nui_lang = ell\n'));
      expect(text, contains('[phone.12]\nenabled = true\nname = Eight PT-BR\nlang = por\nprogram_info =\nusb_channel = 15\n'));
      expect(text, contains('double_send = true\nhub_encode_max = 6\n'));
      final back = parseProfile(text).profile;
      expect(isMono16Layout(back), isTrue);
      expect([back.uiLang, back.hubEncodeMax, back.qualityKbps], ['ell', 6, qualityAuto]);
    });

    // 0.54.0 (P24, ADR-0036 point 6): the hall's own stereo pair, shared or with the fallback copy
    testWidgets("P24: the 16-channel card: Hall pair, shared, and Hall pair with a copy (every phone stream's route written)", (t) async {
      final status = demoStatusJson();
      status['usb'] = {...(status['usb']! as Map), 'channels': 16, 'card': 'Inclusia Hub 16ch'};
      final info = demoInfoJson()
        ..['usb_channels'] = 16
        ..['usb_card'] = 'Inclusia Hub 16ch';
      await _open(t, PanelId.kitSetup, tab: PanelTabs.profiles, view: viewOf(status, info));
      await t.tap(find.byKey(const Key('profile-open-eight.ini')));
      await t.pumpAndSettle();
      String ini() => t.widget<TextField>(find.byKey(const Key('pe-text'))).controller!.text;
      for (final (id, layout, done) in [
        ('hall16', 'hall16', 'Hall pair, shared: the line out and broadcast 1 on USB 1+2, broadcasts 2..4 on USB 3..5, the phone-only streams on USB 6..16. Check and save.'),
        ('hall16c', 'hall16c', 'Hall pair with a copy: the line out on USB 1+2, broadcasts 1..4 on USB 3..6, the phone-only streams on USB 7..16. Check and save.'),
      ]) {
        if (find.text('Form').evaluate().isNotEmpty) {
          await t.tap(find.text('Form').first);
          await t.pumpAndSettle();
        }
        await t.ensureVisible(find.byKey(Key('pe-$id')));
        await t.tap(find.byKey(Key('pe-$id')));
        await t.pumpAndSettle();
        expect(find.text(done), findsOneWidget);
        expect(find.byKey(Key('pe-$id-already')), findsOneWidget);
        expect(find.text('Valid, not saved yet.'), findsOneWidget);
        await t.tap(find.text('INI text').first);
        await t.pumpAndSettle();
        final back = parseProfile(ini()).profile;
        expect(sixteenLayoutOf(back), layout);
        expect([back.lineOut.source, back.lineOut.usbChannel, back.lineOut.usbChannelR], [lineSrcUsb, 0, 1]);
        for (var i = 1; i <= 12; i++) {
          expect(ini(), contains('[phone.$i]'));
        }
      }
    });

    testWidgets('Save and apply sends both; Download goes through the Save dialog', (t) async {
      final kit = RecKit();
      final reads = RecReads(files: {'cinema.ini': cinemaIni});
      await _open(t, PanelId.kitSetup, tab: PanelTabs.profiles, kit: kit, reads: reads);
      await t.tap(find.byKey(const Key('profiles-new')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('pe-file')), 'hall2.ini');
      await t.pump();
      await t.tap(find.byKey(const Key('pe-download')));
      await t.pumpAndSettle();
      expect(reads.saved['hall2.ini'], ensurePresentationMs(serializeProfile(defaultProfile('Cinema', 4)), demoShow.sync.presentationMs).text);
      await t.tap(find.byKey(const Key('pe-save-apply')));
      await t.pumpAndSettle();
      expect([for (final r in kit.requests) r.command], [KitCommand.profileSave, KitCommand.profileApply]);
      expect(kit.requests.last.fields, {'name': 'hall2.ini'});
    });

    testWidgets('Esc on unsaved changes asks; show mode: no saving', (t) async {
      await _open(t, PanelId.kitSetup, tab: PanelTabs.profiles, view: viewOf(demoStatusJson(state: 'show'), demoInfoJson()));
      expect(find.byKey(const Key('profiles-locked')), findsOneWidget);
      expect(_btn(t, 'profile-apply-cinema.ini').onPressed, isNull);
      await t.tap(find.byKey(const Key('profiles-new')));
      await t.pumpAndSettle();
      expect(_btn(t, 'pe-save').onPressed, isNull, reason: 'show mode: the hub would refuse it');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text('Close without saving?'), findsOneWidget);
      await t.tap(find.byKey(const Key('kit-ask-yes')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('pe-file')), findsNothing);
    });

    testWidgets('a hub without the library: edit a copy of the live profile, Download only', (t) async {
      final info = demoInfoJson();
      (info['features']! as Map)['profiles'] = false;
      final reads = RecReads();
      await _open(t, PanelId.kitSetup, tab: PanelTabs.profiles, view: viewOf(demoStatusJson(), info), reads: reads);
      expect(find.byKey(const Key('profiles-no-library')), findsOneWidget);
      expect(reads.calls, isNot(contains('profiles')), reason: 'no list from a hub without the library');
      await t.tap(find.byKey(const Key('profiles-copy-live')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('pe-save')), findsNothing);
      expect(find.byKey(const Key('pe-download')), findsOneWidget);
      expect(t.widget<TextField>(find.byKey(const Key('pe-file'))).controller!.text, 'profile.ini');
    });
  });

  group('Kit log', () {
    testWidgets('newest first; the warnings filter; Download log', (t) async {
      final reads = RecReads(lines: logLines);
      await _open(t, PanelId.logs, tab: PanelTabs.kitLog, reads: reads);
      final texts = [
        for (final w in t.widgetList<Text>(find.descendant(of: find.byKey(const Key('log-list')), matching: find.byType(Text))))
          w.textSpan!.toPlainText(),
      ];
      expect(texts.first, startsWith('01:02:03  E  sdstore'));
      expect(texts.last, startsWith('00:00:01  I  hub_ctl'));
      await t.tap(find.byKey(const Key('log-warn')));
      await t.pumpAndSettle();
      expect(find.textContaining('state setup -> on_air'), findsNothing);
      expect(find.textContaining('link lost'), findsOneWidget);
      await t.tap(find.byKey(const Key('log-download')));
      await t.pumpAndSettle();
      expect(reads.calls, contains('logText'));
      expect(reads.saved.keys.single, 'inclusia-log-up-010203.txt');
    });

    testWidgets('while a film is loaded nothing is read by itself; Refresh reads', (t) async {
      final reads = RecReads(lines: logLines);
      await _open(t, PanelId.logs, tab: PanelTabs.kitLog, reads: reads, state: playingState());
      expect(reads.calls.where((c) => c == 'log'), hasLength(1), reason: 'the operator opened the panel');
      expect(find.byKey(const Key('log-mode')), findsOneWidget);
      expect(find.textContaining('nothing extra goes to Inclusia during a film'), findsOneWidget);
      await t.pump(const Duration(seconds: 10));
      expect(reads.calls.where((c) => c == 'log'), hasLength(1), reason: 'no timed reads during a film');
      await t.tap(find.byKey(const Key('log-refresh')));
      await t.pumpAndSettle();
      expect(reads.calls.where((c) => c == 'log'), hasLength(2));
    });

    testWidgets('no film: read every 3 s while the panel is open', (t) async {
      final reads = RecReads(lines: logLines);
      final h = await _open(t, PanelId.logs, tab: PanelTabs.kitLog, reads: reads);
      await t.pump(const Duration(seconds: 7));
      expect(reads.calls.where((c) => c == 'log').length, 3, reason: 'at open, 3 s, 6 s');
      h.workspace.apply(const ToggleMaximised(PanelId.logs)); // back to Setup (open now: maximising opened it)
      h.workspace.apply(const SetPanelTab(PanelId.logs, PanelTabs.showLog));
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 7));
      expect(reads.calls.where((c) => c == 'log').length, 3, reason: 'the Show tab: the kit log reads nothing');
      h.workspace.apply(const SetPanelTab(PanelId.logs, PanelTabs.kitLog));
      h.workspace.apply(const ToggleCollapsed(PanelId.logs));
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 7));
      expect(reads.calls.where((c) => c == 'log').length, 3, reason: 'a collapsed panel reads nothing');
      expect(KitLogPanel.id, 'kit_log');
    });

    testWidgets('a connection without the log says so', (t) async {
      final info = demoInfoJson();
      (info['features']! as Map)['log'] = false;
      final reads = RecReads();
      await _open(t, PanelId.logs, tab: PanelTabs.kitLog, view: viewOf(demoStatusJson(), info), reads: reads);
      expect(find.byKey(const Key('log-none')), findsOneWidget);
      await t.pump(const Duration(seconds: 4));
      expect(reads.calls, isEmpty);
    });
  });
}
