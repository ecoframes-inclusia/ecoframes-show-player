// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.47.0 (P13, our Inclusia panel redesign): the Inclusia panel in the Show layout with a film playing: 16
/// versions at 1920 x 1080 (the festival laptop), 1440 x 900 and 1366 x 768 with no scroll bar; 8 and 4 versions;
/// English and Greek; the Operator and Technician levels; the trouble states (no link, firmware, CLIP, phones full,
/// the encoder card lost with waiting and stopped streams, a silent channel, the airtime OVER, Inclusia offline, a
/// recovered note). 0.52.0 (P18): one row per version: 13 versions with stereo pairs, the role tags, the caption
/// sessions, the line out. `flutter test --update-goldens test/inclusia_panel_golden_test.dart` renews them.
@Tags(['golden'])
library;

import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'inclusia_fixtures.dart';
import 'kit_panels_test.dart' show RecKit;
import 'support.dart';

void main() {
  Future<Harness> pump(WidgetTester t, KitView kit,
      {Size size = const Size(1920, 1080),
      LanguageChoice language = LanguageChoice.en,
      bool tech = false,
      DateTime Function()? kitClock,
      RecKit? rec}) async {
    final ws = testWorkspace(layout: NamedLayout.show, language: language, level: tech ? UserLevel.technician : UserLevel.operator);
    final h = await pumpScreen(t, playingState(),
        kit: kit, kitCommands: rec ?? RecKit(), size: size, workspace: ws, language: language, kitClock: kitClock);
    await t.pumpAndSettle();
    return h;
  }

  Finder inPanel(Finder f) => find.descendant(of: find.byKey(const Key('panel-kit')), matching: f);

  Future<void> shot(String name) => expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));

  for (final size in const [Size(1920, 1080), Size(1440, 900), Size(1366, 768)]) {
    testWidgets('16 versions at ${size.width.round()} x ${size.height.round()}: every row, no scroll bar', (t) async {
      await pump(t, inclusiaKit(), size: size);
      for (var c = 0; c < 16; c++) {
        expect(inPanel(find.byKey(Key('kit-row-$c'))), findsOneWidget);
      }
      // 0.49.0 (item 31, fix 9): the header's extras clip sideways (a horizontal scroll view); the body never scrolls
      expect(inPanel(find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down)), findsNothing,
          reason: 'the panel fits without scrolling');
      final rowH = t.getSize(find.byKey(const Key('kit-row-0'))).height;
      if (size.width == 1920) {
        expect(rowH, inInclusiveRange(32, 38), reason: 'two lines on the festival laptop: the meter across the panel');
      } else {
        expect(rowH, inInclusiveRange(20, 26));
      }
      await shot('p13_inclusia_16_${size.width.round()}');
    });
  }

  testWidgets('8 versions', (t) async {
    await pump(t, inclusiaKit(channels: 8));
    expect(inPanel(find.byKey(const Key('kit-row-7'))), findsOneWidget);
    expect(inPanel(find.byKey(const Key('kit-row-8'))), findsNothing);
    await shot('p13_inclusia_8_1920');
  });

  testWidgets('4 versions', (t) async {
    await pump(t, inclusiaKit(channels: 4));
    expect(inPanel(find.byKey(const Key('kit-row-3'))), findsOneWidget);
    await shot('p13_inclusia_4_1920');
  });

  testWidgets('Operator words: names, icons, the verdict; no USB codes, no Stop broadcasts, no T', (t) async {
    await pump(t, inclusiaKit());
    expect(inPanel(find.textContaining('USB 1')), findsNothing);
    expect(find.descendant(of: find.byKey(const Key('kit-row-0')), matching: find.text('English')), findsOneWidget);
    expect(find.byKey(const Key('kit-onair')), findsNothing);
    expect(find.byKey(const Key('kit-t')), findsNothing);
    expect(find.byKey(const Key('kit-show')), findsOneWidget);
    final verdict = t.widget<Semantics>(find.byKey(const Key('kit-verdict')));
    expect(verdict.properties.label, startsWith('All good: 16 languages playing'));
    expect(find.bySemanticsLabel(RegExp(r'^English, headphones on air, phones on air, 14 listening$')), findsOneWidget,
        reason: 'each row one readable sentence');
  });

  testWidgets('Technician: the codes (USB n, A1, airtime) and Stop broadcasts, T', (t) async {
    await pump(t, inclusiaKit(), tech: true);
    expect(inPanel(find.text('USB 1')), findsOneWidget);
    expect(inPanel(find.text('A1')), findsOneWidget);
    expect(find.byKey(const Key('kit-onair')), findsOneWidget);
    expect(find.byKey(const Key('kit-t')), findsOneWidget);
    expect(inPanel(find.textContaining('airtime 46 %')), findsOneWidget);
    await shot('p13_inclusia_16_tech_1920');
  });

  // ---- 0.52.0 (P18): one row per version, as the hub's new screen ------------------------------------------

  KitView stereoKit({Set<Fx> fx = const {}, Set<int> sentMono = const {}, bool online = true}) =>
      inclusiaKit(stereo: {0, 2}, unused: {15}, roles: true, fx: fx, sentMono: sentMono, online: online);

  Finder inRow(int ch, Finder f) => find.descendant(of: find.byKey(Key('kit-row-$ch')), matching: f);

  testWidgets('13 versions: a pair is one row, two bars and the word Stereo; a mono one bar; role tags', (t) async {
    await pump(t, stereoKit());
    expect(find.byKey(const Key('kit-row-1')), findsNothing, reason: 'USB 2 is the right side of the first version');
    expect(inRow(0, find.text('Stereo')), findsOneWidget);
    expect(inRow(0, find.byKey(const Key('meter-0'))), findsOneWidget);
    expect(inRow(0, find.byKey(const Key('meter-1'))), findsOneWidget, reason: 'the right side, in the same row');
    expect(inRow(4, find.text('Mono')), findsOneWidget);
    expect(inRow(4, find.byKey(const Key('meter-4'))), findsOneWidget);
    expect(inRow(0, find.text('original')), findsOneWidget);
    expect(inRow(4, find.text('AD')), findsOneWidget);
    expect(inPanel(find.textContaining('USB')), findsNothing, reason: 'no codes at the Operator level');
    expect(find.byKey(const Key('kit-not-used')), findsNothing);
    final bar = t.getSize(find.byKey(const Key('meter-0')));
    expect(bar.height, 5, reason: 'two thin bars take the place of one');
    expect(t.getSize(find.byKey(const Key('meter-4'))).height, 12);
    expect(t.getTopLeft(find.byKey(const Key('meter-1'))).dy, greaterThan(t.getTopLeft(find.byKey(const Key('meter-0'))).dy), reason: 'left on top');
    expect(find.bySemanticsLabel(RegExp(r'^English original, stereo, headphones on air, phones on air, 14 listening$')), findsOneWidget);
    await shot('p13_inclusia_13_stereo_1920');
  });

  for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
    testWidgets('${prefix}13 versions at the Technician level: USB n+n+1, the language code, the spare channel in one line', (t) async {
      await pump(t, stereoKit(), tech: true, language: lang);
      expect(inRow(0, find.text('USB 1+2')), findsOneWidget);
      expect(inRow(4, find.text('USB 5')), findsOneWidget);
      expect(inRow(0, find.byKey(const Key('kit-row-lang-0'))), findsOneWidget);
      expect(find.byKey(const Key('kit-not-used')), findsOneWidget);
      await shot('p13_${prefix}inclusia_13_stereo_tech_1920');
    });
  }

  testWidgets('13 versions at 1366 x 768: one line each, the name has room, the two bars stay, no scroll bar', (t) async {
    await pump(t, stereoKit(), size: const Size(1366, 768), tech: true);
    expect(inPanel(find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down)), findsNothing);
    expect(t.getSize(find.byKey(const Key('kit-row-0'))).height, inInclusiveRange(20, 26));
    expect(inRow(0, find.text('Stereo')), findsNothing, reason: 'no room for the column in the narrow panel');
    expect(inRow(0, find.byKey(const Key('meter-1'))), findsOneWidget);
    expect(t.getSize(inRow(0, find.text('English'))).width, greaterThanOrEqualTo(40), reason: 'the name is not crushed');
    final tip = t.widget<Tooltip>(find.ancestor(of: find.byKey(const Key('kit-row-0')), matching: find.byType(Tooltip)).first);
    expect(tip.message, contains('Stereo:'), reason: 'without the column the tooltip says the word');
    await shot('p13_inclusia_13_stereo_1366');
  });

  testWidgets('all mono at 1366 x 768: no column for the word', (t) async {
    await pump(t, inclusiaKit(), size: const Size(1366, 768));
    expect(inPanel(find.text('Mono')), findsNothing);
  });

  testWidgets('the controls wrap to three rows in Greek: the rows measure them and do not overflow', (t) async {
    await pump(t, stereoKit(), tech: true, language: LanguageChoice.el);
    expect(t.getSize(find.byKey(const Key('kit-row-0'))).height, inInclusiveRange(32, 38));
  });

  testWidgets('the same rows offline and online: the geometry does not move; the meters go', (t) async {
    final h = await pump(t, stereoKit());
    final y = t.getTopLeft(find.byKey(const Key('kit-row-14'))).dy;
    h.kitViews.add(stereoKit(online: false));
    await t.pump();
    expect(find.byKey(const Key('meter-0')), findsNothing);
    expect(inRow(0, find.text('Stereo')), findsOneWidget);
    expect(find.byKey(const Key('kit-offline')), findsOneWidget);
    expect(t.getSize(find.byKey(const Key('kit-row-14'))).height, t.getSize(find.byKey(const Key('kit-row-0'))).height);
    expect(t.getTopLeft(find.byKey(const Key('kit-row-14'))).dy, greaterThanOrEqualTo(y - 60), reason: 'the rows keep their height; the offline line and the wraps may move them as a block');
    await shot('p13_inclusia_13_stereo_offline_1920');
  });

  testWidgets('planned in stereo, sent in mono now: the word dims, the tooltip says why; no alarm', (t) async {
    await pump(t, stereoKit(sentMono: {2}));
    expect(inRow(2, find.text('Stereo')), findsOneWidget);
    final tip = t.widget<Tooltip>(find.ancestor(of: find.byKey(const Key('kit-row-word-2')), matching: find.byType(Tooltip)).first);
    expect(tip.message, contains('planned in stereo, sent in mono now'));
    expect(find.descendant(of: find.byKey(const Key('kit-alarms')), matching: find.text('No alarms')), findsOneWidget);
  });

  testWidgets('CLIP on the right side of a pair shows in its one row', (t) async {
    await pump(t, stereoKit(fx: {Fx.clip}));
    expect(find.byKey(const Key('kit-row-clip-0')), findsOneWidget);
  });

  testWidgets('a trouble on the 13 versions, two lines each', (t) async {
    await pump(t, inclusiaKit(boards: 2, stereo: {0, 2}, unused: {15}, roles: true, fx: {Fx.noLinkB, Fx.clip, Fx.cardLost}));
    expect(find.byKey(const Key('kit-verdict-todo')), findsOneWidget);
    await shot('p13_inclusia_13_trouble_1920');
  });

  testWidgets('a row opens Follow with the pair: USB 1+2, Stereo, both levels; Listen by its broadcast', (t) async {
    final rec = RecKit();
    await pump(t, stereoKit(), tech: true, rec: rec);
    await t.tap(find.byKey(const Key('kit-row-0')));
    await t.pumpAndSettle();
    expect(find.textContaining('USB 1+2, Stereo, L -18, R -21 dBFS'), findsOneWidget);
    await t.tap(find.byKey(const Key('kit-row-listen')));
    await t.pumpAndSettle();
    expect(rec.requests.single.args['broadcast'], 1, reason: "the hub's mix of the pair, not its left channel");
  });

  testWidgets('a phone-only pair listens by its left channel, and the button says so', (t) async {
    final rec = RecKit();
    await pump(t, inclusiaKit(stereo: {4}, roles: true), tech: true, rec: rec);
    await t.tap(find.byKey(const Key('kit-row-4')));
    await t.pumpAndSettle();
    final tip = t.widget<Tooltip>(find.ancestor(of: find.byKey(const Key('kit-row-listen')), matching: find.byType(Tooltip)).first);
    expect(tip.message, contains('left side (USB 5)'));
    await t.tap(find.byKey(const Key('kit-row-listen')));
    await t.pumpAndSettle();
    expect(rec.requests.single.args['channel'], 4);
  });

  testWidgets('the captions line: on air by kind and language; the line out: a chip on its row and in the Speaker line', (t) async {
    Map<String, Object?> s(int n, String kind, String lang) =>
        {'session': n, 'kind': kind, 'lang': lang, 'label': lang, 'film': 7, 'hash': '0', 'bytes': 1, 'cues': 1, 'pieces': 1, 'air': 'on_air', 'plays': true};
    await pump(
        t,
        inclusiaKit(stereo: {0, 2}, unused: {15}, roles: true, captions: [s(1, 'subtitles', 'ell'), s(2, 'sdh', 'ell'), s(3, 'subtitles', 'eng'), s(4, 'ad', 'ell')], lineOut: {
          'state': 'on', 'source': 'stream', 'stream': 2, 'name': 'Ελληνικά', 'usb_channel': 2, 'usb_channel_r': 3, 'level_db': -6, //
        }));
    expect(find.descendant(of: find.byKey(const Key('kit-line-captions')), matching: find.text('Subtitles: Greek, Greek SDH, English · AD text: Greek')), findsOneWidget);
    expect(find.byKey(const Key('kit-chip-line-2')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('kit-chip-line-2')), matching: find.text('-6')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('kit-line-speaker')), matching: find.textContaining('line out: Greek (stereo), -6 dB')), findsOneWidget);
    await shot('p13_inclusia_captions_line_out_1920');
  });

  testWidgets('no caption list on Inclusia: no captions line; no line out: no chip', (t) async {
    await pump(t, stereoKit());
    expect(find.byKey(const Key('kit-line-captions')), findsNothing);
    expect(find.byKey(const Key('kit-chip-line-2')), findsNothing);
  });

  final troubles = {Fx.noLinkB, Fx.firmwareA, Fx.clip, Fx.phonesFull, Fx.cardLost, Fx.airOver};
  for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
    for (final tech in [false, true]) {
      testWidgets('${prefix}the trouble states (${tech ? 'Technician' : 'Operator'})', (t) async {
        await pump(t, inclusiaKit(boards: 2, fx: troubles), language: lang, tech: tech);
        expect(find.byKey(const Key('kit-verdict-todo')), findsOneWidget);
        expect(inPanel(find.byKey(const Key('kit-row-clip-1'))), findsOneWidget);
        expect(inPanel(find.byKey(const Key('kit-chip-wifi-6'))), findsOneWidget);
        await shot('p13_${prefix}inclusia_trouble_${tech ? 'tech' : 'op'}_1920');
      });
    }
  }

  testWidgets('the encoder card lost: waiting and stopped in the rows, calmly; the alarms line counts it', (t) async {
    // (the fixture's time: the alarm's "since" stays 20:47 whenever the test runs)
    await pump(t, inclusiaKit(fx: {Fx.cardLost}), kitClock: () => DateTime(2026, 10, 26, 20, 47, 2));
    expect(find.descendant(of: find.byKey(const Key('kit-chip-wifi-2')), matching: find.text('waiting')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('kit-chip-wifi-5')), matching: find.text('stopped')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('kit-chip-wifi-1')), matching: find.text('14')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('kit-alarms')), matching: find.text('1 alarm')), findsOneWidget);
    await t.tap(find.byKey(const Key('kit-verdict')));
    await t.pumpAndSettle();
    final item = find.byKey(const Key('readiness-item-0'));
    expect(find.descendant(of: item, matching: find.textContaining('The encoder card is lost: German')), findsOneWidget);
    expect(find.descendant(of: item, matching: find.textContaining("What to do: Check the encoder card's cable and power.")), findsOneWidget);
    await shot('p13_inclusia_card_lost_1920');
  });

  testWidgets('calm: a new problem shows after 3 s; once it clears, "recovered at" stays', (t) async {
    final h = await pump(t, inclusiaKit());
    h.kitViews.add(inclusiaKit(fx: {Fx.clip}));
    await t.pump();
    expect(find.descendant(of: find.byKey(const Key('kit-alarms')), matching: find.text('No alarms')), findsOneWidget,
        reason: 'not before 3 s');
    expect(h.kit.calm.shown, isEmpty);
    // (the controller's clock is the wall clock: 3 s of it)
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 3100)));
    h.kitViews.add(inclusiaKit(fx: {Fx.clip}));
    await t.pump();
    expect(h.kit.inclusia.troubles.map((x) => x.kind), [TroubleKind.clip]);
    expect(h.kit.calm.shown, hasLength(1));
    expect(find.descendant(of: find.byKey(const Key('kit-alarms')), matching: find.text('1 alarm')), findsOneWidget);
    h.kitViews.add(inclusiaKit());
    await t.pump();
    expect(find.descendant(of: find.byKey(const Key('kit-alarms')), matching: find.textContaining('recovered at')), findsOneWidget);
  });

  testWidgets('a silent channel during a film: "silent N s" in its row after 10 s', (t) async {
    final h = await pump(t, inclusiaKit(fx: {Fx.silent}));
    h.kit.filmPlaying = true;
    h.kitViews.add(inclusiaKit(fx: {Fx.silent}));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10200)));
    h.kitViews.add(inclusiaKit(fx: {Fx.silent}));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 3100)));
    h.kitViews.add(inclusiaKit(fx: {Fx.silent}));
    await t.pump();
    expect(inPanel(find.byKey(const Key('kit-row-silent-5'))), findsOneWidget);
  }, timeout: const Timeout(Duration(minutes: 1)));

  testWidgets('offline: the last view greyed, the verdict says so', (t) async {
    await pump(t, inclusiaKit(online: false));
    expect(find.byKey(const Key('kit-offline')), findsOneWidget);
    await shot('p13_inclusia_offline_1920');
  });

  // 0.48.0 (P14, item 14a): the row click follows the language (follow_p14_test.dart has the rest)
  testWidgets('a row opens Follow a language: the codes at the Technician level, headphones never report', (t) async {
    await pump(t, inclusiaKit(), tech: true);
    await t.tap(find.byKey(const Key('kit-row-4')));
    await t.pumpAndSettle();
    expect(find.text('Follow German'), findsOneWidget, reason: 'the language in the UI language (item 16)');
    expect(find.textContaining('Deutsch'), findsWidgets, reason: 'what phones show, as a detail');
    expect(find.textContaining('stream 5'), findsOneWidget);
    expect(find.textContaining('encoded by the encoder card'), findsOneWidget);
    await shot('p13_inclusia_row_details_1920');
  });

  testWidgets('Stop broadcasts says who loses the sound in its one question; Cancel is the default', (t) async {
    final ws = testWorkspace(layout: NamedLayout.show, language: LanguageChoice.en, level: UserLevel.technician);
    final rec = RecKit(hubAsks: true);
    await pumpScreen(t, idleState(), kit: inclusiaKit(), kitCommands: rec, size: const Size(1920, 1080), workspace: ws);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('kit-onair')));
    await t.pumpAndSettle();
    expect(find.text('105 phones and all headphones lose the sound at once. The film goes on without them.'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('kit-q-yes')), matching: find.text('Stop broadcasts')), findsOneWidget);
    await t.tap(find.byKey(const Key('kit-q-no')));
    await t.pumpAndSettle();
    expect(rec.asked, hasLength(1), reason: 'one question, not two');
    expect(rec.requests, hasLength(1), reason: 'not sent again with confirm');
  });
}
