// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The lights on the screen (0.34.0, P12a; ADR-0027 point 5): LIGHTS UP next to BLACKOUT, never hidden,
/// latched (held: its own colour; a press asks to release it), its keys U and Shift+U; the Lights window of
/// a venue (the route's settings, the scenes with their fades, the technician's confirmations, a test of a
/// scene sent to a desk on loopback, "tested today", saved into the venue file with the token kept apart);
/// every word in Greek; goldens of the window in English and Greek. Loopback only.
library;

import 'dart:io';

import 'package:ecoframes_show_player/src/features/lights/lights_controller.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart' show LanguageChoice;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart' as ws_level show UserLevel;
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'settings_window_test.dart' show FakeSettingsHost;
import 'venue_settings_test.dart' show ShownVenues;
import 'support.dart';

Set<String> _members(String source, String className) {
  final start = source.indexOf('class $className ');
  final body = source.substring(start);
  final end = body.indexOf('\n}\n');
  final re = RegExp(r'^  (?! |static|final|const|//|@)[A-Za-z_<>?,() ]+?\s(?:get\s+)?([a-zA-Z]\w*)\s*(?:\(|=>|\{)', multiLine: true);
  return {for (final m in re.allMatches(body.substring(0, end))) m[1]!};
}

class _Out implements LightsOutput {
  final sent = <(LightsScene?, int, double)>[];
  @override
  bool get byHand => false;
  @override
  Future<Map<String, Object?>> apply(LightsScene? scene, int level, double fadeS) async {
    sent.add((scene, level, fadeS));
    return {'level': level};
  }

  @override
  Future<void> close() async {}
}

Future<void> _settle(WidgetTester t) => t.pumpAndSettle();

Future<void> _tap(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await _settle(t);
  await t.tap(find.byKey(Key(key)));
  await _settle(t);
}

Future<void> _type(WidgetTester t, String key, String text) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.enterText(find.byKey(Key(key)), text);
  await _settle(t);
}

Future<void> _openVenues(WidgetTester t) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await t.sendKeyEvent(LogicalKeyboardKey.comma);
  await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await _settle(t);
  await t.tap(find.byKey(const Key('settings-group-venues')));
  await _settle(t);
}

void main() {
  test('every member of LightsText has its Greek', () {
    final en = _members(File('lib/src/l10n/lights_strings.dart').readAsStringSync(), 'LightsText');
    final el = _members(File('lib/src/l10n/lights_strings_el.dart').readAsStringSync(), 'LightsTextEl');
    expect(en.length, greaterThan(60));
    expect(en.difference(el), isEmpty, reason: 'members without Greek');
  });

  testWidgets('LIGHTS UP next to BLACKOUT, never hidden; U and Shift+U; held: its colour, a press asks to release', (t) async {
    final out = _Out();
    final lights = LightsController();
    await lights.setEngine(LightsEngine(config: LightsConfig.parse({'via': 'sacn', 'channels': [{'address': 1}]}, []), output: out));
    final h = await pumpScreen(t, level: ws_level.UserLevel.technician, withShow(idleState(), demoShow), lights: lights);
    expect(find.byKey(const Key('lights-up')), findsOneWidget);
    expect(find.text('LIGHTS UP'), findsOneWidget);
    expect(find.byTooltip('The house lights to full; cues wait until it is released (U)'), findsOneWidget);
    await t.tap(find.byKey(const Key('lights-up')));
    await _settle(t);
    expect(h.commands.performed.last, PlayerAction.lightsUp);
    await t.sendKeyEvent(LogicalKeyboardKey.keyU);
    await _settle(t);
    expect(h.commands.performed.last, PlayerAction.lightsUp);
    // what the app does with it: held
    await t.runAsync(() => lights.lightsUp());
    await _settle(t);
    // 0.50.0 (P16, item 31's leftover): the compact button (1440 and under) keeps the name whole; the held words are
    // its key line and a screen reader's
    expect(find.text('Shift+U: release'), findsOneWidget);
    expect(t.getSemantics(find.byKey(const Key('lights-up'))).label, contains('LIGHTS UP held'));
    await t.tap(find.byKey(const Key('lights-up')));
    await _settle(t);
    await t.tap(find.byKey(const Key('ask-yes')));
    await _settle(t);
    expect(h.commands.performed.last, PlayerAction.lightsRelease);
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyU);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await _settle(t);
    expect(h.commands.performed.last, PlayerAction.lightsRelease);
  });

  group('the Lights window', () {
    late Directory dir;
    late VenueLibrary lib;
    late FakeSettingsHost host;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('lights_window_test');
      lib = VenueLibrary('${dir.path}${Platform.pathSeparator}venues', secrets: VenueSecrets.memory());
      host = FakeSettingsHost()..library = lib;
    });
    tearDown(() => dir.deleteSync(recursive: true));

    testWidgets('sACN: the channels, a scene\'s level, the technician\'s confirmation, tested today; saved into the venue', (t) async {
      lib.save(VenueFile.fromJson({'format': 'ecoframes-venue', 'version': 1, 'id': 'aegli', 'name': 'Cine Aegli', 'lights': {'via': 'sacn'}}));
      await pumpScreen(t, level: ws_level.UserLevel.technician, withShow(idleState(), demoShow), editor: FakeEditor(demoShow), settings: host, size: const Size(1600, 1000));
      await _openVenues(t);
      await _tap(t, 'settings-venue-lights-aegli');
      expect(find.text('Lights: Cine Aegli'), findsOneWidget);
      await _type(t, 'lights-channels', '1\n5 16 square');
      await _type(t, 'lights-level-film', '5');
      await _type(t, 'lights-fade-film', '2');
      await _tap(t, 'editor-save');
      expect(find.textContaining('lights.scenes.film.fade_s: 2 must be a number 3..60'), findsWidgets, reason: 'never under the minimum');
      await _type(t, 'lights-fade-film', '6');
      await _tap(t, 'lights-house');
      await _tap(t, 'lights-mark-tested');
      await _tap(t, 'editor-save');
      final v = lib.venue('aegli')!;
      final c = v.lightsConfig;
      expect([c.channels.length, c.channels[1].bits, c.channels[1].curve, c.scene(LightsScene.film).level, c.scene(LightsScene.film).fadeS], [2, 16, DmxCurve.square, 5, 6]);
      expect(c.houseConfirmed, AthensTime(DateTime.now().toUtc()).date.toString());
      expect(v.measured['lights'], c.houseConfirmed);
      expect(host.changedVenues, ['lights aegli']);
    });

    testWidgets('an OSC desk: the cue numbers; a test scene reaches the desk; Home Assistant\'s token kept apart', (t) async {
      final rx = (await t.runAsync(() => RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0)))!;
      addTearDown(rx.close);
      final got = <Uint8List>[];
      rx.listen((e) {
        if (e == RawSocketEvent.read) got.add(rx.receive()!.data);
      });
      lib.save(VenueFile.fromJson({'format': 'ecoframes-venue', 'version': 1, 'id': 'desk', 'name': 'Desk hall', 'lights': {'via': 'osc_desk'}}));
      lib.save(VenueFile.fromJson({'format': 'ecoframes-venue', 'version': 1, 'id': 'ha', 'name': 'HA hall', 'lights': {'via': 'home_assistant'}}));
      await pumpScreen(t, level: ws_level.UserLevel.technician, withShow(idleState(), demoShow), editor: FakeEditor(demoShow), settings: host, size: const Size(1600, 1000));
      await _openVenues(t);
      await _tap(t, 'settings-venue-lights-desk');
      await _type(t, 'lights-osc.address', '127.0.0.1');
      await _type(t, 'lights-osc.port', '${rx.port}');
      await _type(t, 'lights-osc.film', '3');
      await t.ensureVisible(find.byKey(const Key('lights-test-film')));
      await _settle(t);
      await t.tap(find.byKey(const Key('lights-test-film')));
      // the real socket's work goes on outside the test's clock: let it run, then the screen
      for (var i = 0; i < 40 && got.isEmpty; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await t.pump();
      }
      await _settle(t);
      expect(got, hasLength(1));
      expect(OscMessage.decode(got.single).path, '/eos/cue/1/3/fire');
      await _tap(t, 'editor-save');
      expect(lib.venue('desk')!.lightsConfig.oscScenes[LightsScene.film]!.path, '/eos/cue/1/3/fire');
      await _tap(t, 'settings-venue-lights-ha');
      await _type(t, 'lights-ha.url', 'http://homeassistant.local:8123');
      await _type(t, 'lights-ha.entities', 'light.house\nlight.stage');
      await _type(t, 'lights-secret', 'LONG-LIVED');
      await _tap(t, 'editor-save');
      expect(lib.venue('ha')!.lightsConfig.haEntities, ['light.house', 'light.stage']);
      expect(lib.secret('ha', LightsConfig.tokenKey), 'LONG-LIVED');
      expect(File(lib.pathOf('ha')).readAsStringSync(), isNot(contains('LONG-LIVED')));
    });

    group('goldens', () {
      final desktop = TargetPlatformVariant.only(TargetPlatform.windows);
      for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
        testWidgets('$prefix the Lights window at 1440 x 900 (sACN)', (t) async {
          lib.save(VenueFile.fromJson({
            'format': 'ecoframes-venue', 'version': 1, 'id': 'aegli', 'name': 'Cine Aegli', //
            'lights': {'via': 'sacn', 'channels': [{'address': 1}, {'address': 5, 'bits': 16, 'curve': 'square'}], 'house_confirmed': '2026-10-06'},
            'measured': {'lights': '2026-10-06'},
          }));
          // (the library shown with a fixed folder: the picture never names a temporary folder)
          host.library = ShownVenues([lib.venue('aegli')!]);
          await pumpScreen(t, level: ws_level.UserLevel.technician, withShow(idleState(), demoShow), editor: FakeEditor(demoShow), settings: host, language: lang, size: const Size(1440, 900));
          await _openVenues(t);
          await _tap(t, 'settings-venue-lights-aegli');
          await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${prefix}lights_window_1440.png'));
        }, tags: ['golden'], variant: desktop);
      }
    });
  });
}
