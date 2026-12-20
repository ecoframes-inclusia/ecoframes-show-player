// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Sound window of a venue (0.35.0, P12b; ADR-0027 point 6): the processor's address, the reference, the
/// ceiling, the rise per second, the inputs per scene, the technician's confirmation and "tested today", saved
/// into the venue file; the test against a Dolby CP750 simulator on loopback: the level read, a rise above the
/// reference asked first then ramped, the ceiling refusing; every word in Greek; goldens EN/EL. Loopback only.
library;

import 'dart:convert';
import 'dart:io';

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

/// Real time for the simulator's socket, the screen pumped between.
Future<void> _realTime(WidgetTester t, bool Function() done, {int rounds = 120}) async {
  for (var i = 0; i < rounds && !done(); i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    // (the ramp's own steps wait on the test's clock)
    await t.pump(const Duration(milliseconds: 50));
  }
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
  late Directory dir;
  late VenueLibrary lib;
  late FakeSettingsHost host;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('sound_window_test');
    lib = VenueLibrary('${dir.path}${Platform.pathSeparator}venues', secrets: VenueSecrets.memory());
    host = FakeSettingsHost()..library = lib;
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('every member of SoundText has its Greek', () {
    final en = _members(File('lib/src/l10n/sound_strings.dart').readAsStringSync(), 'SoundText');
    final el = _members(File('lib/src/l10n/sound_strings_el.dart').readAsStringSync(), 'SoundTextEl');
    expect(en.length, greaterThan(50));
    expect(en.difference(el), isEmpty, reason: 'members without Greek');
  });

  testWidgets('the processor\'s settings, the confirmation, tested today; saved into the venue', (t) async {
    lib.save(VenueFile.fromJson({'format': 'ecoframes-venue', 'version': 1, 'id': 'aegli', 'name': 'Cine Aegli', 'sound': {'via': 'dolby_cp850'}}));
    await pumpScreen(t, level: ws_level.UserLevel.technician, withShow(idleState(), demoShow), editor: FakeEditor(demoShow), settings: host, size: const Size(1600, 1000));
    await _openVenues(t);
    await _tap(t, 'settings-venue-sound-aegli');
    expect(find.text('Sound: Cine Aegli'), findsOneWidget);
    await _type(t, 'sound-host', '192.168.1.40');
    await _type(t, 'sound-reference', '7');
    await _type(t, 'sound-ceiling', '6');
    await _tap(t, 'editor-save');
    expect(find.textContaining('sound.ceiling: 6.0 is under the reference 7.0'), findsWidgets);
    await _type(t, 'sound-ceiling', '8.5');
    await _type(t, 'sound-input.film', 'dig_1');
    await _type(t, 'sound-input.intermission', 'non_sync');
    await _tap(t, 'sound-confirm');
    await _tap(t, 'sound-mark-tested');
    await _tap(t, 'editor-save');
    final v = lib.venue('aegli')!;
    final c = v.soundConfig;
    expect([c.model, c.host, c.reference, c.ceiling, c.inputs[LightsScene.film], c.inputs[LightsScene.intermission]],
        ['cp850', '192.168.1.40', 7, 8.5, 'dig_1', 'non_sync']);
    expect(c.confirmed, AthensTime(DateTime.now().toUtc()).date.toString());
    expect(v.measured['sound'], c.confirmed);
    expect(host.changedVenues, ['sound aegli']);
  });

  testWidgets('the test on a CP750 simulator: read; a rise above the reference asks, then ramps; the ceiling refuses', (t) async {
    final server = (await t.runAsync(() => ServerSocket.bind(InternetAddress.loopbackIPv4, 0)))!;
    addTearDown(server.close);
    var fader = 60;
    final got = <String>[];
    server.listen((c) {
      var buf = '';
      c.cast<List<int>>().transform(utf8.decoder).listen((x) {
        buf += x;
        while (buf.contains('\r\n')) {
          final l = buf.substring(0, buf.indexOf('\r\n'));
          buf = buf.substring(buf.indexOf('\r\n') + 2);
          got.add(l);
          if (l == 'cp750.sys.fader ?') c.write('cp750.sys.fader $fader\r\n');
          if (l.startsWith('cp750.sys.fader ') && !l.endsWith('?')) c.write('cp750.sys.fader ${fader = int.parse(l.split(' ').last)}\r\n');
        }
      });
    });
    lib.save(VenueFile.fromJson({
      'format': 'ecoframes-venue', 'version': 1, 'id': 'aegli', 'name': 'Cine Aegli', //
      'sound': {'via': 'dolby_cp750', 'host': '127.0.0.1', 'port': server.port, 'reference': 7.0, 'ceiling': 7.5, 'ramp_per_s': 1},
    }));
    await pumpScreen(t, level: ws_level.UserLevel.technician, withShow(idleState(), demoShow), editor: FakeEditor(demoShow), settings: host, size: const Size(1600, 1000));
    await _openVenues(t);
    await _tap(t, 'settings-venue-sound-aegli');
    await t.ensureVisible(find.byKey(const Key('sound-read')));
    await t.tap(find.byKey(const Key('sound-read')));
    await _realTime(t, () => find.text('Now: 6.0 (fader)').evaluate().isNotEmpty);
    expect(find.text('Now: 6.0 (fader)'), findsWidgets);
    // a rise above the reference: asked first
    await _type(t, 'sound-set', '7.4');
    await t.tap(find.byKey(const Key('sound-set-go')));
    await _realTime(t, () => find.byKey(const Key('ask-yes')).evaluate().isNotEmpty);
    expect(find.text('Raise the level to 7.4?'), findsOneWidget);
    expect(got.where((l) => l.startsWith('cp750.sys.fader ') && !l.endsWith('?')), isEmpty, reason: 'nothing sent before the yes');
    await t.tap(find.byKey(const Key('ask-yes')));
    await _realTime(t, () => fader == 74 && find.text('Now: 7.4 (fader)').evaluate().isNotEmpty, rounds: 200);
    final sets = [for (final l in got) if (l.startsWith('cp750.sys.fader ') && !l.endsWith('?')) int.parse(l.split(' ').last)];
    expect(sets.length, greaterThan(3), reason: 'a ramp, not a jump');
    expect(sets.last, 74);
    // the ceiling
    await _type(t, 'sound-set', '8');
    await t.tap(find.byKey(const Key('sound-set-go')));
    await _realTime(t, () => find.textContaining('above the ceiling').evaluate().isNotEmpty);
    expect(find.textContaining('8.0 is above the ceiling 7.5: refused'), findsWidgets);
    expect(fader, 74);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await _settle(t);
  });

  group('goldens', () {
    final desktop = TargetPlatformVariant.only(TargetPlatform.windows);
    for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
      testWidgets('$prefix the Sound window at 1440 x 900 (Dolby CP750)', (t) async {
        lib.save(VenueFile.fromJson({
          'format': 'ecoframes-venue', 'version': 1, 'id': 'aegli', 'name': 'Cine Aegli', //
          'sound': {'via': 'dolby_cp', 'host': '192.168.1.40', 'reference': 7.0, 'ceiling': 8.5, 'inputs': {'film': 'dig_1'}, 'confirmed': '2026-10-06'},
          'measured': {'sound': '2026-10-06'},
        }));
        // (the library shown with a fixed folder: the picture never names a temporary folder)
        host.library = ShownVenues([lib.venue('aegli')!]);
        await pumpScreen(t, level: ws_level.UserLevel.technician, withShow(idleState(), demoShow), editor: FakeEditor(demoShow), settings: host, language: lang, size: const Size(1440, 900));
        await _openVenues(t);
        await _tap(t, 'settings-venue-sound-aegli');
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${prefix}sound_window_1440.png'));
      }, tags: ['golden'], variant: desktop);
    }
  });
}
