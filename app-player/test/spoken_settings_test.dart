// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// 0.56.0: spoken subtitles' settings on this laptop: the keys kept in spoken.json only (never in what the log gets),
// the defaults (off, no provider), the voice table over the provider's defaults, the laptop voice found or not; the
// Settings dialog's key fields masked. 0.56.1: the reading delay (Auto or a fixed value, its row in English and Greek
// with its screen-reader node, its words in the films' list and the pre-show row).
import 'dart:convert';
import 'dart:io';

import 'package:ecoframes_show_player/src/features/spoken/spoken_controller.dart';
import 'package:ecoframes_show_player/src/features/spoken/spoken_dialog.dart';
import 'package:ecoframes_show_player/src/l10n/el_checks.dart';
import 'package:ecoframes_show_player/src/l10n/spoken_strings.dart';
import 'package:ecoframes_show_player/src/l10n/spoken_strings_el.dart';
import 'package:ecoframes_show_player/src/theme/theme.dart';
import 'package:ecoframes_show_player/src/theme/skin.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('spoken_settings'));
  tearDown(() {
    SpokenVersions.instance.clear();
    tmp.deleteSync(recursive: true);
  });

  test('off and no provider by default; the keys in spoken.json, never in the log', () {
    final path = '${tmp.path}${Platform.pathSeparator}spoken.json';
    final d = SpokenSettings.load(path);
    expect((d.on, d.provider, d.lang, d.steps, d.threads), (false, '', 'ell', 16, 4));
    d
      ..on = true
      ..provider = 'google'
      ..googleKey = 'AIza-SECRET-1'
      ..azureKey = 'AZ-SECRET-2'
      ..azureRegion = 'westeurope'
      ..allowance['google'] = 900000
      ..tables['google'] = {'F1': googleVoiceId('Kore')};
    d.save(path);
    final back = SpokenSettings.load(path);
    expect((back.on, back.provider, back.googleKey, back.allowanceOf('google'), back.allowanceOf('azure')), (true, 'google', 'AIza-SECRET-1', 900000, 500000));
    expect(back.tableOf('google')['F1'], 'el-GR-Chirp3-HD-Kore');
    expect(back.tableOf('google')['M1'], 'el-GR-Chirp3-HD-Enceladus');
    final log = jsonEncode(back.toLog());
    expect(log, isNot(contains('SECRET')));
    expect(back.toLog()['key'], true);
  });

  // 0.57.4 (S, we on 2026-11-24: "louder and a little bit faster, and mix the original at the back")
  test('S: the level, the speed and the original under: louder, 1.1x, medium by default; kept; a value not offered: the default',
      () {
    final path = '${tmp.path}${Platform.pathSeparator}spoken.json';
    final d = SpokenSettings.load(path);
    expect((d.level, d.speed, d.underOn, d.underLevel, d.underDb), (-16.0, 1.1, true, 'medium', -10.0));
    d
      ..level = -20
      ..speed = 1.0
      ..underOn = false
      ..underLevel = 'low';
    d.save(path);
    final back = SpokenSettings.load(path);
    expect((back.level, back.speed, back.underOn, back.underLevel, back.underDb), (-20.0, 1.0, false, 'low', null));
    expect(back.toLog(), allOf(containsPair('level', -20.0), containsPair('speed', 1.0), containsPair('under_on', false)));
    File(path).writeAsStringSync(jsonEncode({'level': -5, 'speed': 3, 'under_on': 'yes', 'under_level': 'loud'}));
    final odd = SpokenSettings.load(path);
    expect((odd.level, odd.speed, odd.underOn, odd.underLevel), (-16.0, 1.1, true, 'medium'));
    expect(spokenLevels.first, -24.0);
    expect(spokenLevels.last, -12.0);
    // the controller's choice reaches the spoken versions' overlay (a loaded film keeps what it had)
    expect(spokenUnderDb['off'], isNull);
    expect(spokenUnderDb['low'], -16.0);
  });

  test("our key file: its path kept, never the key", () {
    const key = 'AIzaSy-FAKE-FILE-KEY';
    final kf = File('${tmp.path}${Platform.pathSeparator}keys${Platform.pathSeparator}google-tts-key.txt')
      ..parent.createSync()
      ..writeAsStringSync(key);
    final path = '${tmp.path}${Platform.pathSeparator}spoken.json';
    SpokenSettings(on: true, provider: 'google', googleKeyFile: kf.path).save(path);
    final text = File(path).readAsStringSync();
    expect(text, contains('google-tts-key.txt'));
    expect(text, isNot(contains(key)));
    final back = SpokenSettings.load(path);
    expect(back.hasKey('google'), isTrue);
    expect(jsonEncode(back.toLog()), isNot(contains(key)));
    kf.deleteSync();
    expect(back.hasKey('google'), isFalse);
  });

  test("the desktop's google-tts-key.txt: its path taken when no key is set, never the key", () {
    final desk = Directory('${tmp.path}${Platform.pathSeparator}Desktop')..createSync();
    final d = SpokenSettings();
    expect(d.takeDesktopKeyFile(desktops: [desk.path]), isFalse);
    File('${desk.path}${Platform.pathSeparator}google-tts-key.txt').writeAsStringSync('AIzaSy-FAKE-DESKFILE-KEY');
    expect(d.takeDesktopKeyFile(desktops: [desk.path]), isTrue);
    expect(d.googleKeyFile, endsWith('google-tts-key.txt'));
    expect(d.hasKey('google'), isTrue);
    expect(jsonEncode(d.toJson()), isNot(contains('FAKE-DESKFILE-KEY')));
    // a key or a key file already set: left alone
    final typed = SpokenSettings(googleKey: 'typed');
    expect(typed.takeDesktopKeyFile(desktops: [desk.path]), isFalse);
    expect(typed.googleKeyFile, '');
  });

  test('a broken or foreign file reads as the defaults', () {
    final path = '${tmp.path}${Platform.pathSeparator}spoken.json';
    File(path).writeAsStringSync('{"provider": "elevenlabs", "steps": 99, "on": "yes"}');
    final d = SpokenSettings.load(path);
    expect((d.on, d.provider, d.steps), (false, '', 16));
    File(path).writeAsStringSync('not json');
    expect(SpokenSettings.load(path).provider, '');
  });

  test('the laptop voice: AURACAST_TTS_DIR or data\\tts next to the app, else none', () {
    final dir = '${tmp.path}${Platform.pathSeparator}app';
    expect(findLaptopVoice(exeDir: dir)?.exe, anyOf(isNull, r'C:\tools\tts_worker\inclusia_tts.exe'));
    final tts = Directory('$dir${Platform.pathSeparator}data${Platform.pathSeparator}tts${Platform.pathSeparator}supertonic3-int8')..createSync(recursive: true);
    File('${tts.parent.path}${Platform.pathSeparator}inclusia_tts.exe').writeAsStringSync('');
    File('${tts.path}${Platform.pathSeparator}tts.json').writeAsStringSync('{}');
    expect(findLaptopVoice(exeDir: dir)!.model, tts.path);
  });

  testWidgets('the dialog: the key field masked, the provider list starts with none', (t) async {
    final c = SpokenController(SpokenHost(
      stateDir: tmp.path,
      state: () => PlayerState(engine: const EngineStatus(EngineHealth.ready), show: const Show(), lead: computeLead(const Show().sync)),
      log: (_, _) {},
    ));
    c.settings
      ..provider = 'google'
      ..googleKey = 'AIza-SECRET-1';
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SpokenSettingsDialog(controller: c, s: const SpokenText(), filmLoaded: false))));
    final key = t.widget<TextField>(find.byKey(const Key('spoken-google-key')));
    expect(key.obscureText, isTrue);
    // the masked field holds the key (find.text sees its controller); no plain text shows it
    expect(find.text('AIza-SECRET-1', findRichText: true).evaluate().where((e) => e.widget is Text || e.widget is RichText), isEmpty);
    expect(find.byKey(const Key('spoken-meter')), findsOneWidget);
    expect(find.byKey(const Key('spoken-voice-narrator')), findsOneWidget);
    c.dispose();
  });

  // 0.57.8 (our card "Player change: two languages", 2026-11-26)
  test('0.57.8: the second language: none by default; kept in spoken.json and the log; the same as the first is none', () {
    final path = '${tmp.path}${Platform.pathSeparator}spoken.json';
    final d = SpokenSettings.load(path);
    expect((d.lang2, d.second), ('', null));
    d.lang2 = 'eng';
    d.save(path);
    final back = SpokenSettings.load(path);
    expect((back.lang, back.lang2, back.second), ('ell', 'eng', 'eng'));
    expect(back.toLog()['lang2'], 'eng');
    back.lang2 = 'ell';
    expect(back.second, isNull, reason: 'the first language already');
    File(path).writeAsStringSync(jsonEncode({'lang2': 'english'}));
    expect(SpokenSettings.load(path).lang2, '');
  });

  testWidgets('0.57.8: the dialog: Second language, None first, the first language not offered; English saved', (t) async {
    final c = SpokenController(SpokenHost(
      stateDir: tmp.path,
      state: () => PlayerState(engine: const EngineStatus(EngineHealth.ready), show: const Show(), lead: computeLead(const Show().sync)),
      log: (_, _) {},
    ));
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SpokenSettingsDialog(controller: c, s: const SpokenText(), filmLoaded: false))));
    final dd = t.widget<DropdownButton<String>>(find.byKey(const Key('spoken-lang2')));
    expect(dd.value, '');
    expect(dd.items!.first.value, '');
    expect(dd.items!.map((i) => i.value), isNot(contains('ell')));
    dd.onChanged!('eng');
    await t.pump();
    expect(find.text(const SpokenText().language2Help), findsOneWidget);
    expect(SpokenVersions.instance.secondLang, isNull, reason: 'not saved yet');
    c.apply(c.settings..lang2 = 'eng');
    expect(SpokenVersions.instance.secondLang, 'eng');
    SpokenVersions.instance.secondLang = null;
    c.dispose();
  });

  test('0.56.1: the reading delay: Auto by default, a fixed value on the 0.05 s grid, in spoken.json and the log', () {
    final path = '${tmp.path}${Platform.pathSeparator}spoken.json';
    final d = SpokenSettings.load(path);
    expect(d.delayS, isNull, reason: 'Auto');
    d.save(path);
    expect(jsonDecode(File(path).readAsStringSync())['delay'], 'auto');
    d.delayS = 0.4;
    d.save(path);
    expect(SpokenSettings.load(path).delayS, 0.4);
    expect(SpokenSettings.load(path).toLog()['delay'], 0.4);
    // a value off the grid or out of range: the nearest one Settings offers
    File(path).writeAsStringSync('{"delay": 0.33}');
    expect(SpokenSettings.load(path).delayS, 0.35);
    File(path).writeAsStringSync('{"delay": 9}');
    expect(SpokenSettings.load(path).delayS, 1.5);
    File(path).writeAsStringSync('{"delay": "soon"}');
    expect(SpokenSettings.load(path).delayS, isNull);
    // a file of 0.56.0 (no delay): Auto
    File(path).writeAsStringSync('{"on": true, "provider": "google"}');
    expect(SpokenSettings.load(path).delayS, isNull);
  });

  testWidgets("0.56.1: the dialog's Reading delay row: Auto first, a fixed value saved; one screen-reader node with its name", (t) async {
    final handle = t.ensureSemantics();
    final c = SpokenController(SpokenHost(
      stateDir: tmp.path,
      state: () => PlayerState(engine: const EngineStatus(EngineHealth.ready), show: const Show(), lead: computeLead(const Show().sync)),
      log: (_, _) {},
    ));
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SpokenSettingsDialog(controller: c, s: const SpokenText(), filmLoaded: false))));
    final dd = find.byKey(const Key('spoken-delay'));
    expect(dd, findsOneWidget);
    final w = t.widget<DropdownButton<int>>(dd);
    expect(w.items!.length, 1 + 41, reason: 'Auto, then -0.50..+1.50 s in steps of 0.05');
    expect(find.text('Reading delay'), findsOneWidget);
    expect(find.text('Auto: measured on each film (the default)'), findsOneWidget);
    final node = t.getSemantics(dd);
    expect(node.label, contains('Reading delay'));
    expect(node.label, contains('Auto: measured on each film'));
    expect(node.hint, contains('Auto measures it'));
    // a fixed value chosen and saved
    w.onChanged!(40);
    await t.pump();
    expect(t.getSemantics(dd).label, contains('0.40 seconds after the subtitles'));
    await t.tap(find.byKey(const Key('spoken-save')));
    await t.pump();
    expect(c.settings.delayS, 0.4);
    expect(jsonDecode(File('${tmp.path}${Platform.pathSeparator}spoken.json').readAsStringSync())['delay'], 0.4);
    // Auto again
    t.widget<DropdownButton<int>>(dd).onChanged!(-1000);
    await t.pump();
    await t.tap(find.byKey(const Key('spoken-save')));
    await t.pump();
    expect(c.settings.delayS, isNull);
    c.dispose();
    handle.dispose();
  });

  // 0.57.4 (S, our card: "on/off switches"): the original sound under the voice (a switch and its level), the
  // voice's level and speed, and the note that a change waits for the next film; EN and EL, with their screenshots
  for (final (lang, SpokenText s, shot) in [('en', const SpokenText(), 'spoken_dialog_sound'), ('el', const SpokenTextEl(), 'el_spoken_dialog_sound')]) {
    testWidgets('S ($lang): the original under the voice on by default, its level greyed when off and saved; the next-film note',
        (t) async {
      t.view.physicalSize = const Size(900, 1500);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final c = SpokenController(SpokenHost(
        stateDir: tmp.path,
        state: () => PlayerState(engine: const EngineStatus(EngineHealth.ready), show: const Show(), lead: computeLead(const Show().sync)),
        log: (_, _) {},
      ));
      // (the app's fonts and skin: the screenshots read as the operator sees them)
      await loadFonts();
      await t.pumpWidget(MaterialApp(
          theme: skinTheme(testSkins.byId(Skins.defaultId)), home: Scaffold(body: SpokenSettingsDialog(controller: c, s: s, filmLoaded: false))));
      await t.pumpAndSettle();
      expect(t.widget<SwitchListTile>(find.byKey(const Key('spoken-under-on'))).value, isTrue);
      expect(t.widget<DropdownButton<String>>(find.byKey(const Key('spoken-under-level'))).value, 'medium');
      expect(t.widget<DropdownButton<double>>(find.byKey(const Key('spoken-level'))).value, -16.0);
      expect(t.widget<DropdownButton<double>>(find.byKey(const Key('spoken-level'))).items, hasLength(7), reason: '-24..-12 LUFS');
      expect(t.widget<DropdownButton<double>>(find.byKey(const Key('spoken-speed'))).value, 1.1);
      expect(find.text(s.nextFilm), findsOneWidget);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$shot.png'));
      // off: its level greyed, kept as it was; saved
      await t.ensureVisible(find.byKey(const Key('spoken-under-on')));
      await t.tap(find.byKey(const Key('spoken-under-on')));
      await t.pump();
      expect(t.widget<DropdownButton<String>>(find.byKey(const Key('spoken-under-level'))).onChanged, isNull);
      await t.tap(find.byKey(const Key('spoken-save')));
      await t.pump();
      expect((c.settings.underOn, c.settings.underDb), (false, null));
      expect(jsonDecode(File('${tmp.path}${Platform.pathSeparator}spoken.json').readAsStringSync())['under_on'], false);
      expect(SpokenVersions.instance.underDb, isNull, reason: 'the next film laid over has the voice alone');
      c.dispose();
      SpokenVersions.instance.underDb = spokenUnderDb[spokenUnderDefault];
    });
  }

  testWidgets('0.56.1: the Reading delay row in Greek', (t) async {
    final c = SpokenController(SpokenHost(
      stateDir: tmp.path,
      state: () => PlayerState(engine: const EngineStatus(EngineHealth.ready), show: const Show(), lead: computeLead(const Show().sync)),
      log: (_, _) {},
    ));
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SpokenSettingsDialog(controller: c, s: const SpokenTextEl(), filmLoaded: false))));
    expect(find.text('Καθυστέρηση ανάγνωσης'), findsOneWidget);
    expect(find.text('Αυτόματη: μετριέται σε κάθε ταινία (προεπιλογή)'), findsOneWidget);
    c.dispose();
  });

  test('0.56.1: the delay in words, English and Greek: the list, a screen reader, the films, the pre-show row', () {
    const en = SpokenText(), el = SpokenTextEl();
    expect((en.delayValue(35), en.delayValue(-20), en.delayValue(0)), ('+0.35 s', '-0.20 s', '0.00 s'));
    expect((el.delayValue(35), el.delayValue(-20)), ('+0,35 δευτ.', '-0,20 δευτ.'));
    expect(en.delaySpoken(35), '0.35 seconds after the subtitles');
    expect(el.delaySpoken(35), '0,35 δευτερόλεπτα μετά τους υπότιτλους');
    expect(el.delaySpoken(-20), '0,20 δευτερόλεπτα πριν από τους υπότιτλους');
    for (final x in [el.delay, el.delayAuto, el.delayHint]) {
      expect([en.delay, en.delayAuto, en.delayHint], isNot(contains(x)));
    }
    const place = SpokenPlace(index: 5, slot: 'V6', usb: 7, aid: 6);
    SpokenStatus ready(ReadingDelay d) => SpokenStatus.ready(SpokenVersion(
        film: 'F.mkv',
        track: SpokenTrack(path: 'x.wav', lang: 'ell', provider: 'google', lines: 360, characters: 9586, voices: const [], delay: d),
        place: place,
        name: 'EL - SUB',
        programInfo: 'x'));
    const auto = ReadingDelay(delayS: 0.42, source: 'auto', score: 0.418);
    expect(en.statusLine(ready(auto)), 'ready: EL - SUB on USB 7, 360 lines, 9586 characters; reads 0.42 s after the subtitles (measured on the film)');
    expect(el.statusLine(ready(auto)), 'έτοιμο: EL - SUB στο USB 7, 360 γραμμές, 9586 χαρακτήρες· διαβάζει 0,42 δευτ. μετά τους υπότιτλους (μετρημένο στην ταινία)');
    expect(el.statusLine(ready(const ReadingDelay.fallback('unclear'))),
        endsWith('διαβάζει 0,35 δευτ. μετά τους υπότιτλους (η συνήθης καθυστέρηση: η ομιλία της ταινίας δεν ταίριαξε καθαρά με τους υπότιτλους)'));
    expect(el.statusLine(ready(const ReadingDelay.fixed(-0.2))), endsWith('διαβάζει 0,20 δευτ. πριν από τους υπότιτλους (Ρυθμίσεις)'));
    expect(en.statusLine(ready(ReadingDelay.none)), 'ready: EL - SUB on USB 7, 360 lines, 9586 characters', reason: 'a track of 0.56.0');
    // the pre-show row in Greek, from its message's values
    final row = elChecks['check.spoken.ready']!(const Msg('check.spoken.ready', 'x', {
      'name': 'EL - SUB', 'usb': 7, 'lines': 360, 'chars': 9586, 'voices': 'Kore', //
      'delay': '0.42', 'delay_source': 'auto', 'delay_why': '',
    }));
    expect(row, endsWith('φωνές Kore· διαβάζει 0,42 δευτ. μετά τους υπότιτλους (μετρημένο στην ταινία)'));
    expect(elChecks['check.spoken.ready']!(const Msg('check.spoken.ready', 'x', {'name': 'EL - SUB', 'voices': 'Kore'})), endsWith('φωνές Kore'));
  });

  test('every Greek word is its own', () {
    const en = SpokenText(), el = SpokenTextEl();
    expect(el.title, isNot(en.title));
    expect(el.providerName('supertonic'), isNot(en.providerName('supertonic')));
    expect(spokenWhyEl('full'), isNot(spokenWhyWords('full')));
  });
}
