// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, our item 33): any multichannel sound card, the screens. Settings > Sound's card section (the
/// device list with outputs and formats, the choice, the routing in one line, Keep for the venue), the Routing view
/// (Operator rows with a test tone per output, the Technician patch grid), the presentation card's one line. Fake device
/// lists (2, 8 and 16 outputs, Inclusia's card); nothing opens a device. Goldens EN/EL:
/// `flutter test --update-goldens test/card_routing_test.dart`.
library;

import 'dart:io';

import 'package:ecoframes_show_player/src/features/kit/inclusia_card.dart';
import 'package:ecoframes_show_player/src/features/sound/card_routing.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

/// The members a class declares at its top level (as l10n_test reads them).
Set<String> _members(String source, String className) {
  final start = source.indexOf('class $className ');
  final body = source.substring(start);
  final end = body.indexOf('\n}\n');
  final re = RegExp(r'^  (?! |static|final|const|//|@)[A-Za-z_<>?,() ]+?\s(?:get\s+)?([a-zA-Z]\w*)\s*(?:\(|=>|\{)', multiLine: true);
  return {for (final m in re.allMatches(body.substring(0, end))) m[1]!};
}

WaveFormat _f(int n, {int? mask, int bits = 24}) => WaveFormat(channels: n, rate: 48000, bits: bits == 24 ? 32 : bits, validBits: bits, mask: mask);

const _motu = 'wasapi/{11111111-2222-3333-4444-555555555555}';
final _cards = [
  SoundCard(id: 'wasapi/{aaaa}', name: 'Speakers (Realtek High Definition Audio)', channels: 2, formats: [_f(2, bits: 16)], isDefault: true, inMpv: true),
  SoundCard(id: _motu, name: 'Line (MOTU UltraLite-mk5)', channels: 8, formats: [_f(8, mask: 0x63F), _f(8, mask: 0x63F, bits: 16)], inMpv: true),
  SoundCard(id: 'wasapi/{bbbb}', name: 'Speakers (Focusrite 16)', channels: 16, formats: [_f(16, mask: 0xFFFF)], inMpv: false),
  SoundCard(id: 'wasapi/{cccc}', name: 'Speakers (Inclusia Hub 16ch)', channels: 16, formats: [_f(16, mask: 0xFFFF)], inclusia: true, inMpv: true),
];

class _FakeHost implements SoundCardHost {
  final tones = <int>[];
  int stops = 0;
  Msg? refuse;

  @override
  Future<List<SoundCard>> soundCards() async => _cards;

  @override
  Future<Msg?> playCardTone(int output) async {
    if (refuse != null) return refuse;
    tones.add(output);
    return null;
  }

  @override
  Future<void> stopCardTone() async => stops++;
}

const _card8 = CardOutputConfig(id: _motu, name: 'Line (MOTU UltraLite-mk5)', channels: 8, mask: 0x63F, routes: [1, 1, 3, 4, null, null, null, null]);
const _card16 = CardOutputConfig(id: 'wasapi/{bbbb}', name: 'Speakers (Focusrite 16)', channels: 16, mask: 0xFFFF);

void main() {
  test('every word has its Greek', () {
    final en = _members(File('lib/src/l10n/card_strings.dart').readAsStringSync(), 'CardText');
    final el = _members(File('lib/src/l10n/card_strings_el.dart').readAsStringSync(), 'CardTextEl');
    expect(en.length, greaterThan(40));
    // (the summary is made of the other words)
    expect(en.difference(el).difference({'routesSummary'}), isEmpty);
  });

  Future<Future<CardOutputConfig?>> open(WidgetTester t, CardOutputConfig card,
      {LanguageChoice lang = LanguageChoice.en, UserLevel level = UserLevel.operator, int usb = 4, _FakeHost? host, Size size = const Size(1920, 1080)}) async {
    await pumpScreen(t, idleState(), size: size, language: lang, level: level);
    final r = showCardRouting(t.element(find.byType(Scaffold).first), card: card, usbChannels: usb, host: host);
    await t.pumpAndSettle();
    return r;
  }

  for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
    testWidgets('${prefix}Operator: one row per output, what it plays, a test tone (8 outputs)', (t) async {
      await open(t, _card8, lang: lang, host: _FakeHost());
      expect(find.byKey(const Key('card-row-8')), findsOneWidget);
      expect(find.byKey(const Key('card-patch-row-1')), findsNothing, reason: 'the grid is the Technician\'s');
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/p15_${prefix}card_routing_operator.png'));
    });

    testWidgets('${prefix}Technician: the patch grid (16 outputs, 16 versions)', (t) async {
      await open(t, _card16, lang: lang, level: UserLevel.technician, usb: 16, host: _FakeHost());
      expect(find.byKey(const Key('card-patch-16-16')), findsOneWidget);
      expect(find.byKey(const Key('card-routing-detail')), findsOneWidget);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/p15_${prefix}card_routing_patch.png'));
    });
  }

  testWidgets('Operator: a route changed and saved; Cancel changes nothing', (t) async {
    final r = await open(t, _card8);
    expect(find.text('5 of 8 outputs play a version'), findsNothing);
    expect(find.text('4 of 8 outputs play a version'), findsOneWidget);
    await t.tap(find.byKey(const Key('card-route-5')));
    await t.pumpAndSettle();
    await t.tap(find.text('Version 2').last);
    await t.pumpAndSettle();
    expect(find.text('5 of 8 outputs play a version'), findsOneWidget);
    await t.tap(find.byKey(const Key('editor-save')));
    await t.pumpAndSettle();
    expect((await r)!.routes, [1, 1, 3, 4, 2, null, null, null]);
  });

  testWidgets('Default routing: the original on 1-2, then each version', (t) async {
    final r = await open(t, _card8.withRoute(1, 4, usbChannels: 4));
    await t.tap(find.byKey(const Key('card-routing-defaults')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('editor-save')));
    await t.pumpAndSettle();
    expect((await r)!.routes, [1, 1, 2, 3, 4, null, null, null]);
  });

  testWidgets('the test tone names the output while it plays; Stop; a refusal is said', (t) async {
    final host = _FakeHost();
    final r = await open(t, _card8, host: host);
    await t.tap(find.byKey(const Key('card-tone-3')));
    await t.pumpAndSettle();
    expect(host.tones, [3]);
    expect(find.text('Output 3 (FC) plays its tone now: 3 beeps, then a 1 kHz tone.'), findsOneWidget);
    await t.tap(find.byKey(const Key('card-tone-3')));
    await t.pumpAndSettle();
    expect(host.stops, 1);
    expect(find.byKey(const Key('card-tone-playing')), findsNothing);
    host.refuse = const Msg('engine.test_film', 'OUTPUT LOCKED: a film is loaded (x).', {'title': 'x'});
    await t.tap(find.byKey(const Key('card-tone-4')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('card-tone-problem')), findsOneWidget);
    await t.tap(find.byKey(const Key('card-tone-5')));
    host.refuse = null;
    await t.tap(find.byKey(const Key('card-tone-6')));
    await t.pumpAndSettle();
    // Cancel stops the tone that plays
    await t.tap(find.widgetWithText(TextButton, 'Cancel'));
    await t.pumpAndSettle();
    expect(await r, isNull);
    expect(host.stops, 2);
  });

  testWidgets('Technician: a click on a cell sets the output, again clears it (one version per output)', (t) async {
    final r = await open(t, _card8, level: UserLevel.technician);
    await t.tap(find.byKey(const Key('card-patch-2-3')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('card-patch-4-4')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('editor-save')));
    await t.pumpAndSettle();
    expect((await r)!.routes, [1, 1, 2, null, null, null, null, null]);
  });

  Future<List<Map<String, Object?>?>> settings(WidgetTester t, Object? value,
      {LanguageChoice lang = LanguageChoice.en, Future<void> Function(Map<String, Object?>)? keep}) async {
    final changes = <Map<String, Object?>?>[];
    await pumpScreen(t, level: UserLevel.technician, idleState(), size: const Size(1440, 900), language: lang);
    showDialog<void>(
      context: t.element(find.byType(Scaffold).first),
      builder: (_) => Dialog(
        child: SizedBox(
          width: 900,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: StatefulBuilder(
              builder: (context, set) => SoundCardSettings(
                value: value,
                usbChannels: 4,
                editable: true,
                cards: _cards,
                host: _FakeHost(),
                venueName: keep == null ? null : 'Aegean',
                onKeepForVenue: keep,
                onChanged: (v) => set(() {
                  changes.add(v);
                  value = v;
                }),
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    return changes;
  }

  for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
    testWidgets('${prefix}Settings > Sound: the card, its routing, every device with its outputs and formats', (t) async {
      await settings(t, _card8.toJson(), lang: lang, keep: (_) async {});
      expect(find.byKey(const Key('settings-device-3')), findsOneWidget);
      expect(find.byKey(const Key('settings-card-venue')), findsOneWidget);
      if (lang == LanguageChoice.en) {
        expect(find.text('Out 1-2: the original - Out 3: version 3 - Out 4: version 4'), findsOneWidget);
        expect(find.text("Speakers (Inclusia Hub 16ch): 16 outputs, 48 kHz 24-bit - Inclusia's card"), findsOneWidget);
        expect(find.text("Speakers (Focusrite 16): 16 outputs, 48 kHz 24-bit - not in mpv's list"), findsOneWidget);
      }
      await expectLater(find.byType(Dialog), matchesGoldenFile('goldens/p15_${prefix}card_settings.png'));
    });
  }

  testWidgets('choosing a card writes it with its routes; Inclusia is never offered; an unplugged card is named', (t) async {
    final changes = await settings(t, null);
    await t.tap(find.byKey(const Key('settings-card')));
    await t.pumpAndSettle();
    expect(find.textContaining('Inclusia Hub 16ch - '), findsNothing, reason: 'never a card output');
    await t.tap(find.textContaining('Focusrite 16) - 16 outputs').last);
    await t.pumpAndSettle();
    final c = CardOutputConfig.fromJson(changes.single)!;
    expect((c.name, c.channels, c.mask), ('Speakers (Focusrite 16)', 16, 0xFFFF));
    expect(c.routes!.take(5), [1, 1, 2, 3, 4]);
    expect(find.byKey(const Key('settings-card-routes')), findsOneWidget);

    await settings(t, const CardOutputConfig(name: 'Old USB card', channels: 4).toJson());
    expect(find.text('Old USB card (not connected)'), findsOneWidget);
  });

  testWidgets('Keep for the venue: the card goes to the venue, said once', (t) async {
    Map<String, Object?>? kept;
    await settings(t, _card8.toJson(), keep: (c) async => kept = c);
    await t.tap(find.byKey(const Key('settings-card-venue')));
    await t.pumpAndSettle();
    expect(kept?['routes'], [1, 1, 3, 4, null, null, null, null]);
    expect(find.text('Kept for the venue Aegean.'), findsOneWidget);
  });

  testWidgets('the presentation card says in one line what plays without Inclusia (a sound card)', (t) async {
    await pumpScreen(t, level: UserLevel.technician, idleState(), kit: KitView.notConfigured, size: const Size(1920, 1080));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('inclusia-card-not-here')), findsOneWidget);
    expect(find.textContaining('a multichannel sound card'), findsWidgets);
    expect(const InclusiaCardData(title: '', line: '', benefits: [], learn: '', connect: '', oneLine: '').notHere, '');
  });
}
