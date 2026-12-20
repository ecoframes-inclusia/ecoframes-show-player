// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.45.0 (P12n): what the operator sees of the three changes. (1) The safety bar's tooltip says where each kind of
/// sound goes (the hall device: the films, the music on both sides or the front pair, the announcements, the sound
/// check; Inclusia's card: everything as before) and the venue's level; the sound check names the hall's speakers
/// and has no idents there. (2) The venue editor shows the level as applied (a warning colour above 0 dB, the
/// limiter said). (3) The venue editor lists the screen's values, says what the player does with them (or that a
/// word is not understood), draws the two films on the screen, and reads the projector input as PJLink's.
/// English and Greek.
library;

import 'dart:io';

import 'package:ecoframes_show_player/src/features/patterns/patterns_controller.dart';
import 'package:ecoframes_show_player/src/features/settings/venue_editor.dart' show FitPreview, VenueEditor;
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'patterns_test.dart' show FakeTests;
import 'settings_window_test.dart' show FakeSettingsHost;
import 'support.dart';

const _jack = AudioEndpoint(id: 'wasapi/{jack}', name: 'Speakers (Realtek(R) Audio)', active: true, isDefault: true, mixChannels: 2);
const _hdmi = AudioEndpoint(id: 'wasapi/{hdmi}', name: 'AVR (NVIDIA High Definition Audio)', active: true, mixChannels: 6);

Venue _aegli({num? gain}) => VenueFile.fromJson({
      'format': 'ecoframes-venue',
      'version': 1,
      'id': 'cine-aegli',
      'name': 'Cine Aegli',
      if (gain != null) 'audio': {'output_gain_db': gain},
    });

PlayerState _state(AudioConfig audio, {Venue? venue}) {
  final show = Show(
      title: demoShow.title,
      audio: audio,
      items: demoShow.items,
      baseDir: demoShow.baseDir,
      venue: venue == null ? null : ShowVenue(id: venue.id, venue: venue));
  final s = withShow(idleState(), show);
  return PlayerState(engine: s.engine, show: s.show, output: s.output, lead: s.lead);
}

String _tip(WidgetTester t) =>
    t.widget<Tooltip>(find.ancestor(of: find.byKey(const Key('outputs')), matching: find.byType(Tooltip)).first).message!;

Future<void> _tap(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.pumpAndSettle();
  await t.tap(find.byKey(Key(key)));
  await t.pumpAndSettle();
}

Future<void> _type(WidgetTester t, String key, String text) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.enterText(find.byKey(Key(key)), text);
  await t.pumpAndSettle();
}

String _helper(WidgetTester t, String key) => t.widget<TextField>(find.byKey(Key(key))).decoration!.helperText ?? '';

/// The sound check's commands on the hall output (its speakers by name).
class _HallTests extends FakeTests {
  _HallTests(this.layout);

  final String layout;

  @override
  List<ChannelName> channels() => hallChannelNames(layout);
}

void main() {
  group('the safety bar says where each sound goes', () {
    testWidgets("the hall output: every sound to the device, the music on both sides, the venue's level", (t) async {
      final hall = chooseSoundOutput(const AudioConfig(output: AudioOutput.auto), const [_jack]);
      await pumpScreen(t, level: UserLevel.technician, _state(hall, venue: _aegli(gain: -6)), size: const Size(1920, 1080));
      final tip = _tip(t);
      expect(tip, contains('Every sound goes to Speakers (Realtek(R) Audio): the films; the house, pre-show and slide music (both sides)'));
      expect(tip, contains("The venue's level: -6 dB."));
    });

    testWidgets('a 5.1 hall output: the music on the front pair, the announcements on the centre; above 0 dB the limiter', (t) async {
      final hall = chooseSoundOutput(const AudioConfig(output: AudioOutput.hall), const [_hdmi]);
      await pumpScreen(t, level: UserLevel.technician, _state(hall, venue: _aegli(gain: 3)), size: const Size(1920, 1080));
      final tip = _tip(t);
      expect(tip, contains('(front left and right)'));
      expect(tip, contains('the announcements (the centre)'));
      expect(tip, contains('+3 dB (a limiter keeps the peaks at -1 dBFS)'));
    });

    testWidgets("Inclusia's card: everything to it; the venue's level said not applied", (t) async {
      await pumpScreen(t, level: UserLevel.technician, _state(const AudioConfig(output: AudioOutput.hub, channels: 4), venue: _aegli(gain: -6)), size: const Size(1920, 1080));
      expect(_tip(t), contains("Every sound goes to Inclusia's card"));
      expect(_tip(t), contains('not applied'));
    });

    testWidgets('in Greek', (t) async {
      final hall = chooseSoundOutput(const AudioConfig(output: AudioOutput.auto), const [_jack]);
      await pumpScreen(t, level: UserLevel.technician, _state(hall, venue: _aegli(gain: -6)), size: const Size(1920, 1080), language: LanguageChoice.el);
      expect(_tip(t), contains('Κάθε ήχος πηγαίνει στο Speakers (Realtek(R) Audio)'));
      expect(_tip(t), contains('Η στάθμη του χώρου: -6 dB'));
    });
  });

  group("the sound check on the hall output", () {
    testWidgets("the hall's speakers by name, the note, no idents", (t) async {
      final f = _HallTests('5.1');
      final c = PatternsController(commands: f);
      addTearDown(c.dispose);
      f.t = t;
      final h = await pumpScreen(t, level: UserLevel.technician, idleState(), layout: NamedLayout.setup, size: const Size(1920, 1080), patterns: c);
      f.h = h;
      h.workspace.apply(const OpenPanel(PanelId.patterns));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('tab-patterns-sound')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('sound-hall-note')), findsOneWidget);
      expect(find.text('Hall speaker'), findsOneWidget);
      expect(find.text('Hall centre'), findsOneWidget);
      expect(find.text('Hall surround, left'), findsOneWidget);
      expect(find.bySemanticsLabel('3  Hall centre'), findsOneWidget);
      final idents = t.widget<ButtonStyleButton>(
          find.descendant(of: find.byKey(const Key('sound-idents')), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton)).first);
      expect(idents.onPressed, isNull, reason: "the idents are Inclusia's broadcasts");
    });
  });

  group('the venue editor: the level and the screen applied', () {
    late Directory dir;
    late VenueLibrary lib;
    late FakeSettingsHost host;
    final sep = Platform.pathSeparator;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('p12n_venue');
      lib = VenueLibrary('${dir.path}${sep}venues', secrets: VenueSecrets('${dir.path}${sep}venues${sep}secrets.dat', cipher: const PlainCipher()));
      lib.save(_aegli());
      ShowFile.venueSource = lib;
      host = FakeSettingsHost()..library = lib;
    });
    tearDown(() {
      ShowFile.venueSource = null;
      dir.deleteSync(recursive: true);
    });

    Future<void> openEditor(WidgetTester t, {LanguageChoice language = LanguageChoice.en}) async {
      await pumpScreen(t, level: UserLevel.technician, withShow(idleState(), demoShow), editor: FakeEditor(demoShow), settings: host, language: language);
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.comma);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('settings-group-venues')));
      await t.pumpAndSettle();
      await _tap(t, 'settings-venue-edit-cine-aegli');
    }

    testWidgets('the level as applied: below 0, above 0 with the limiter in the warning colour; saved', (t) async {
      await openEditor(t);
      expect(_helper(t, 'venue-audio.output_gain_db'), contains('Applied to the hall output'));
      await _type(t, 'venue-audio.output_gain_db', '-6');
      expect(_helper(t, 'venue-audio.output_gain_db'), startsWith("The hall output plays at -6 dB (the venue's level)."));
      await _type(t, 'venue-audio.output_gain_db', '4');
      expect(_helper(t, 'venue-audio.output_gain_db'), contains('a limiter keeps its peaks at -1 dBFS'));
      expect(t.widget<TextField>(find.byKey(const Key('venue-audio.output_gain_db'))).decoration!.helperStyle?.color, isNotNull);
      await _tap(t, 'editor-save');
      expect(lib.venue('cine-aegli')!.at('audio.output_gain_db'), 4);
    });

    testWidgets("the screen: the listed values, what the player does, the two films drawn; an unknown word said; the input", (t) async {
      await openEditor(t);
      expect(find.byType(FitPreview), findsNWidgets(2));
      expect(t.widget<Text>(find.byKey(const Key('venue-fit-line'))).data, startsWith('the whole projector picture is used'));
      await _tap(t, 'venue-screen.ratio-values');
      await t.tap(find.byKey(const Key('venue-screen.ratio-value-2.39')));
      await t.pumpAndSettle();
      expect(t.widget<TextField>(find.byKey(const Key('venue-screen.ratio'))).controller!.text, '2.39');
      await _tap(t, 'venue-screen.scope_mode-values');
      await t.tap(find.byKey(const Key('venue-screen.scope_mode-value-crop')));
      await t.pumpAndSettle();
      final line = t.widget<Text>(find.byKey(const Key('venue-fit-line'))).data!;
      expect(line, startsWith('the screen 2.39: every picture inside it (black 13 % at the top and bottom)'));
      expect(line, contains('wider ones cropped at the sides'));
      expect(t.widget<FitPreview>(find.byKey(const Key('venue-fit-scope'))).fit.ratio, 2.39);
      await _type(t, 'venue-screen.masking', 'curtains');
      expect(t.widget<Text>(find.byKey(const Key('venue-fit-line'))).data, contains('screen.masking: "curtains" is not understood'));
      await _type(t, 'venue-screen.masking', '');
      await _type(t, 'venue-projector.input', 'HDMI1');
      expect(_helper(t, 'venue-projector.input'), 'PJLink input 31 (DIGITAL 1)');
      await _type(t, 'venue-projector.input', 'Blu-ray');
      expect(_helper(t, 'venue-projector.input'), '"Blu-ray" is not a PJLink input: a note only');
      await _type(t, 'venue-projector.input', '32');
      expect(_helper(t, 'venue-projector.resolution'), 'A note: set it on the projector by hand');
      await _tap(t, 'editor-save');
      final v = lib.venue('cine-aegli')!;
      expect((v.at('screen.ratio'), v.at('screen.scope_mode'), v.at('projector.input')), ('2.39', 'crop', '32'));
    });

    // The venue editor's screen and sound, as the operator sees them (goldens, English and Greek).
    final desktop = TargetPlatformVariant.only(TargetPlatform.windows);
    for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
      testWidgets('$prefix the venue editor: a scope screen cropped, a 16:10 projector, HDMI 1, +3 dB', (t) async {
        lib.save(_aegli().copyWith({
          'screen.ratio': '2.39',
          'screen.masking': 'variable',
          'screen.scope_mode': 'crop',
          'projector.aspect': '16:10',
          'projector.input': 'HDMI1',
          'audio.output_gain_db': 3,
        }));
        await openEditor(t, language: lang);
        // (the two pictures at the bottom of the window, the screen's fields above them)
        await Scrollable.ensureVisible(t.element(find.byKey(const Key('venue-fit-scope'))), alignment: 1.0);
        // (the scrollbar fades on a timer: the same picture however busy the run is)
        await t.pump(const Duration(seconds: 3));
        await t.pumpAndSettle();
        await expectLater(find.byType(VenueEditor), matchesGoldenFile('goldens/${prefix}venue_fit_1440.png'));
        await t.ensureVisible(find.byKey(const Key('venue-audio.output_gain_db')));
        await t.pump(const Duration(seconds: 3));
        await t.pumpAndSettle();
        await expectLater(find.byType(VenueEditor), matchesGoldenFile('goldens/${prefix}venue_level_1440.png'));
      }, tags: ['golden'], variant: desktop);
    }

    testWidgets('in Greek', (t) async {
      await openEditor(t, language: LanguageChoice.el);
      await _type(t, 'venue-screen.ratio', '1.85');
      expect(t.widget<Text>(find.byKey(const Key('venue-fit-line'))).data, startsWith('η οθόνη 1.85: κάθε εικόνα μέσα της'));
      await _type(t, 'venue-audio.output_gain_db', '4');
      expect(_helper(t, 'venue-audio.output_gain_db'), contains('περιοριστής'));
    });
  });
}
