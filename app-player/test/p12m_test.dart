// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.44.0 (P12m; the design notes of the player "Version 0.44.0 (P12m)"): an intermission's own picture (the
/// Inspector, the intermission's editor: Choose, The slide, a missing file said) and the festival's look on
/// the player's slides (Settings > Picture and projector: the logo, the background picture, the colours with their
/// swatches, a text colour too close to the background said, Preview, Save; the venue's look shown in the
/// empty fields; the venue editor). Goldens in English and Greek: the look's section, the Inspector with a
/// picture, and the two slides with a festival's look as the projector shows them.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:ecoframes_show_player/src/features/editor/edit_commands.dart';
import 'package:ecoframes_show_player/src/features/holding/glyph_source.dart';
import 'package:ecoframes_show_player/src/features/settings/settings_model.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'intermission_test.dart' show splitShow;
import 'settings_window_test.dart' show FakeSettingsHost;
import 'support.dart';

final _show = demoShow.copyWith(baseDir: r'D:\shows');

Future<void> _key(WidgetTester t, LogicalKeyboardKey k, {bool control = false}) async {
  if (control) await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await t.sendKeyEvent(k);
  if (control) await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await t.pumpAndSettle();
}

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

Future<void> _openProjector(WidgetTester t) async {
  await _key(t, LogicalKeyboardKey.comma, control: true);
  await t.tap(find.byKey(Key('settings-group-${SettingsGroup.projector.name}')));
  await t.pumpAndSettle();
}

PlayerState _selected(Show show, int i) =>
    PlayerState(engine: readyEngine, show: show, showPath: r'D:\shows\day1.show.json', output: Output.holding, selected: i, lead: computeLead(show.sync));

/// A festival's logo for the goldens: a green leaf-like badge with a light bar, transparent around it.
SlidePicture _logo(int w, int h) {
  final rgba = Uint8List(w * h * 4);
  final r = h * 0.45, cx = h * 0.5, cy = h * 0.5;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = (y * w + x) * 4;
      final inCircle = (x - cx) * (x - cx) + (y - cy) * (y - cy) <= r * r;
      final inBar = x > h * 1.1 && x < w * 0.95 && y > h * 0.3 && y < h * 0.7;
      if (!inCircle && !inBar) continue;
      final c = inCircle ? (x > cx ? 0x7BC043 : 0x3E8E41) : 0xE8F3E0;
      rgba.setAll(i, [(c >> 16) & 0xFF, (c >> 8) & 0xFF, c & 0xFF, 255]);
    }
  }
  return SlidePicture(width: w, height: h, rgba: rgba, key: 'logo-$w');
}

/// A background "photograph" for the goldens: sky to forest green, a bright sun at the top right.
SlidePicture _backdrop(int w, int h) {
  final rgba = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    final t = y / h;
    final base = mixColour(0x9CC9E8, 0x1F5130, t);
    for (var x = 0; x < w; x++) {
      final dx = x - w * 0.8, dy = y - h * 0.2;
      final sun = (1 - ((dx * dx + dy * dy) / (h * h * 0.04))).clamp(0.0, 1.0);
      final c = mixColour(base, 0xFFF6D8, sun);
      rgba.setAll((y * w + x) * 4, [(c >> 16) & 0xFF, (c >> 8) & 0xFF, c & 0xFF, 255]);
    }
  }
  return SlidePicture(width: w, height: h, rgba: rgba, key: 'backdrop-$w');
}

void main() {
  group("an intermission's own picture", () {
    testWidgets('the Inspector: Choose writes it relative to the show file, a missing one is said, The slide takes it away', (t) async {
      final show = splitShow().copyWith(baseDir: r'D:\shows');
      final ed = FakeEditor(show);
      await pumpScreen(t, level: UserLevel.technician, withShow(idleState(), show).copyWithSelectedP12m(2), editor: ed, layout: NamedLayout.setup, size: const Size(1920, 1080));
      expect(find.byKey(const Key('edit-picture')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('edit-picture')), matching: find.text('None: the intermission slide')), findsOneWidget);
      ed.picks = [r'D:\shows\art\interval.png'];
      await _tap(t, 'edit-picture-choose');
      expect(ed.picked.last, PickKind.picture);
      expect(ed.show.items[2].intermission!.picture, 'art/interval.png');
      expect(find.descendant(of: find.byKey(const Key('edit-picture')), matching: find.text('interval.png')), findsOneWidget);
      expect(find.text('not found: the intermission slide instead'), findsOneWidget, reason: 'D:\\shows\\art is not on this machine');
      expect(ed.show.items[2].intermission!.lengthS, 900, reason: 'the rest kept');
      await _tap(t, 'edit-picture-clear');
      expect(ed.show.items[2].intermission!.picture, isNull);
      expect(find.byKey(const Key('edit-picture-clear')), findsNothing);
    });

    testWidgets("the intermission's editor (E): the picture with the other fields; Save writes it; the playlist says so", (t) async {
      final dir = Directory.systemTemp.createTempSync('p12m');
      addTearDown(() => dir.deleteSync(recursive: true));
      final png = '${dir.path}${Platform.pathSeparator}interval.png';
      File(png).writeAsBytesSync((SoftCanvas(32, 18)..fillRect(0, 0, 32, 18, 0x204060)).png());
      final show = splitShow().copyWith(baseDir: dir.path);
      final ed = FakeEditor(show);
      final h = await pumpScreen(t, level: UserLevel.technician, _selected(show, 2), editor: ed, size: const Size(1920, 1080));
      h.playback.commands.select(2);
      await _key(t, LogicalKeyboardKey.keyE);
      expect(find.byKey(const Key('intermission-picture')), findsOneWidget);
      ed.picks = [png];
      await _tap(t, 'intermission-picture-choose');
      expect(find.byKey(const Key('intermission-picture-thumb')), findsOneWidget, reason: 'the file is there: a small picture of it');
      await _tap(t, 'editor-save');
      final e = ed.applied.last as EditItem;
      expect((e.changes['intermission']! as Map)['picture'], 'interval.png');
      expect(ed.show.items[2].intermission!.picture, 'interval.png');
      await h.push(t, _selected(ed.show, 2));
      expect(t.widget<Text>(find.byKey(const Key('row-line-main-intermission'))).textSpan?.toPlainText() ?? t.widget<Text>(find.byKey(const Key('row-line-main-intermission'))).data, '15 min, then GO, own picture');
    });
  });

  group("the slides' look", () {
    testWidgets('Settings > Picture and projector: the pictures, the colours with swatches, a colour too close said; Preview; Save', (t) async {
      final ed = FakeEditor(_show);
      await pumpScreen(t, level: UserLevel.technician, withShow(idleState(), _show), editor: ed, settings: FakeSettingsHost());
      await _openProjector(t);
      expect(find.text("THE SLIDES' LOOK"), findsOneWidget);
      ed.picks = [r'D:\shows\art\logo.png'];
      await _tap(t, 'settings-slide_look.logo-choose');
      expect(find.descendant(of: find.byKey(const Key('settings-slide_look.logo')), matching: find.text('logo.png')), findsOneWidget);
      ed.picks = [r'D:\festival\backdrop.jpg'];
      await _tap(t, 'settings-slide_look.background_picture-choose');
      await _type(t, 'settings-slide_look.background', '#F4F1E8');
      expect(find.byKey(const Key('settings-slide_look.background-swatch')), findsOneWidget);
      expect(find.byKey(const Key('settings-slide_look-replaced')), findsOneWidget, reason: "the player's light text on a light background");
      expect(find.text('The text colour #F2F0EA is hard to read on this background: the slides use #000000'), findsOneWidget);
      await _type(t, 'settings-slide_look.text', '#123B2A');
      expect(find.byKey(const Key('settings-slide_look-replaced')), findsNothing);
      await _type(t, 'settings-slide_look.accent', 'green');
      expect(find.textContaining('slide_look.accent: "green" must be a colour'), findsOneWidget, reason: 'named by its field');
      await _type(t, 'settings-slide_look.accent', '#7BC043');
      await _type(t, 'settings-slide_look.scrim', '40');
      await _tap(t, 'settings-slide_look-preview');
      expect(ed.previewsAsked.single, {
        'logo': 'D:/shows/art/logo.png',
        'background_picture': 'D:/festival/backdrop.jpg',
        'background': '#F4F1E8',
        'text': '#123B2A',
        'accent': '#7BC043',
        'scrim': 40,
      });
      expect(find.text('The slides with this look'), findsOneWidget);
      await t.tapAt(const Offset(5, 5));
      await t.pumpAndSettle();
      await _key(t, LogicalKeyboardKey.keyS, control: true);
      expect((ed.applied.single as EditSettings).changes, {
        'slide_look': {
          'logo': 'D:/shows/art/logo.png',
          'background_picture': 'D:/festival/backdrop.jpg',
          'background': '#F4F1E8',
          'text': '#123B2A',
          'accent': '#7BC043',
          'scrim': 40,
        },
      });
      final look = ed.show.slideLook!;
      expect([look.logo, look.backgroundPicture, look.accent], ['art/logo.png', 'D:/festival/backdrop.jpg', 0x7BC043],
          reason: 'the logo next to the show file relative to it');
      // cleared: the key goes
      await _openProjector(t);
      for (final k in ['logo', 'background_picture']) {
        await _tap(t, 'settings-slide_look.$k-clear');
      }
      for (final k in ['background', 'text', 'accent', 'scrim']) {
        await _type(t, 'settings-slide_look.$k', '');
      }
      await _key(t, LogicalKeyboardKey.keyS, control: true);
      expect(ed.show.slideLook, isNull);
    });

    testWidgets("the venue's look in the fields the show leaves empty; the venue editor saves a hall's look", (t) async {
      final dir = Directory.systemTemp.createTempSync('p12m-venues');
      final sep = Platform.pathSeparator;
      final lib = VenueLibrary('${dir.path}${sep}venues', secrets: VenueSecrets.memory());
      lib.save(VenueFile.fromJson({
        'format': 'ecoframes-venue',
        'version': 1,
        'id': 'cine-aegli',
        'name': 'Cine Aegli',
        'slide_look': {'logo': 'aegli-logo.png', 'background': '#0B3D2E'},
      }));
      // the show file as it is on the disk (the Settings read it without the venue's settings)
      final raw = jsonEncode(jsonDecode(ShowFile.encode(_show)) as Map<String, Object?>..['venue'] = 'cine-aegli');
      final ed = FakeEditor(ShowFile.parse(raw, baseDir: r'D:\shows'));
      ShowFile.venueSource = lib;
      addTearDown(() {
        ShowFile.venueSource = null;
        dir.deleteSync(recursive: true);
      });
      final host = FakeSettingsHost()..library = lib;
      final show = ShowFile.parse(raw, baseDir: r'D:\shows', venues: lib);
      expect(show.slideLook!.background, 0x0B3D2E, reason: "the venue's look reaches the show");
      await pumpScreen(t, level: UserLevel.technician, withShow(idleState(), show), editor: ed, settings: host);
      await _openProjector(t);
      expect(find.descendant(of: find.byKey(const Key('settings-slide_look.logo')), matching: find.text('From the venue: aegli-logo.png')),
          findsOneWidget);
      expect(t.widget<TextField>(find.byKey(const Key('settings-slide_look.background'))).decoration!.hintText, 'From the venue: #0B3D2E');
      expect(find.byKey(const Key('settings-slide_look.background-swatch')), findsOneWidget, reason: "the venue's colour");
      await _tap(t, 'settings-slide_look-preview');
      expect(ed.previewsAsked.single, {'venue': 'cine-aegli'}, reason: "nothing of the show's own: the venue's look under it");
      await t.tapAt(const Offset(5, 5));
      await t.pumpAndSettle();
      await _key(t, LogicalKeyboardKey.escape);

      // the venue editor
      await _key(t, LogicalKeyboardKey.comma, control: true);
      await t.tap(find.byKey(const Key('settings-group-venues')));
      await t.pumpAndSettle();
      await _tap(t, 'settings-venue-edit-cine-aegli');
      expect(find.text("THE SLIDES' LOOK"), findsOneWidget);
      expect(t.widget<TextField>(find.byKey(const Key('venue-slide_look.background'))).controller!.text, '#0B3D2E');
      await _type(t, 'venue-slide_look.text', '#FFFFFF');
      await _type(t, 'venue-slide_look.scrim', '120');
      await _key(t, LogicalKeyboardKey.keyS, control: true);
      expect(find.textContaining('slide_look.scrim: 120 must be a whole number 0..90'), findsOneWidget);
      await _type(t, 'venue-slide_look.scrim', '55');
      await _tap(t, 'venue-slide_look.logo-clear');
      await _key(t, LogicalKeyboardKey.keyS, control: true);
      expect(lib.venue('cine-aegli')!.json['slide_look'], {'background': '#0B3D2E', 'text': '#FFFFFF', 'scrim': 55});
    });
  });

  group('goldens', () {
    final desktop = TargetPlatformVariant.only(TargetPlatform.windows);
    for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
      testWidgets("$prefix Settings > Picture and projector, the slides' look at 1440 x 900", (t) async {
        final root = jsonDecode(ShowFile.encode(_show)) as Map<String, Object?>
          ..['slide_look'] = {'logo': 'art/ecoframes-logo.png', 'background': '#0B3D2E', 'text': '#FFFFFF', 'accent': '#7BC043'};
        final show = ShowFile.parse(jsonEncode(root), baseDir: r'D:\shows');
        await pumpScreen(t, level: UserLevel.technician, withShow(idleState(), show), editor: FakeEditor(show), language: lang, size: const Size(1440, 900),
            settings: FakeSettingsHost());
        await _openProjector(t);
        await t.ensureVisible(find.byKey(const Key('settings-slide_look-preview')));
        await t.pumpAndSettle();
        await t.ensureVisible(find.text(lang == LanguageChoice.en ? "THE SLIDES' LOOK" : 'Η ΕΜΦΑΝΙΣΗ ΤΩΝ ΔΙΑΦΑΝΕΙΩΝ'));
        await t.pumpAndSettle();
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${prefix}settings_look_1440.png'));
      }, tags: ['golden'], variant: desktop);

      testWidgets('$prefix the Inspector of an intermission with its own picture', (t) async {
        // (a picture that is there: no "not found" line)
        final dir = Directory.systemTemp.createTempSync('p12m-golden');
        addTearDown(() => dir.deleteSync(recursive: true));
        final png = '${dir.path}${Platform.pathSeparator}interval.png';
        File(png).writeAsBytesSync(const [0]);
        final show = splitShow(lang: lang == LanguageChoice.el ? 'el' : 'en').copyWith(baseDir: dir.path);
        final ed = FakeEditor(show)..picks = [png];
        await pumpScreen(t, level: UserLevel.technician, withShow(idleState(), show).copyWithSelectedP12m(2),
            editor: ed, layout: NamedLayout.setup, size: const Size(1920, 1080), language: lang);
        await _tap(t, 'edit-picture-choose');
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${prefix}edit_intermission_picture.png'));
      }, tags: ['golden'], variant: desktop);
    }

    // The two slides with a festival's look as the projector shows them (the countdown and "Back at" drawn
    // by mpv over the intermission slide, as intermission_slide.png).
    for (final which in ['holding', 'intermission']) {
      testWidgets('the $which slide with a logo, colours and a background picture', (t) async {
        await loadFonts();
        t.view.physicalSize = const Size(1920, 1080);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final (lw, lh) = slidePixelBox(LogoBox.width, LogoBox.height, 1920, 1080);
        final style = SlideStyle.of(
          const SlideLook(background: 0x0B3D2E, text: 0xFFFFFF, accent: 0x7BC043, scrim: 55),
          logo: _logo(lw, lh),
          background: _backdrop(1920, 1080),
        );
        final png = await t.runAsync(() async {
          final glyphs = FlutterGlyphSource();
          return which == 'holding'
              ? SoftSlideRenderer(glyphs).render(HoldingSlideContent(
                  title: 'EcoFrames 2026 · Θερινό Σινέ Αθηνά',
                  venueName: 'Cine Aegli',
                  wifiName: 'Cinema Wi-Fi',
                  appUrl: 'http://ecoframes.gr',
                  next: const SlideNext(id: 'a', title: 'Το ποτάμι θυμάται', time: '21:00'),
                  width: 1920,
                  height: 1080,
                  style: style,
                ))
              : SoftIntermissionRenderer(glyphs)
                  .render(IntermissionSlideContent(venueName: 'Cine Aegli', nextTitle: 'Το ποτάμι θυμάται - Μέρος 2/2', style: style));
        });
        final image = await t.runAsync(() async {
          final codec = await ui.instantiateImageCodec(png!);
          return (await codec.getNextFrame()).image;
        });
        await t.pumpWidget(Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(children: [
            Positioned.fill(child: RawImage(image: image)),
            if (which == 'intermission') ...[
              const Positioned(
                left: 0,
                right: 0,
                top: 1080 * 0.43 - 30,
                child: Text('Επιστρέφουμε στις 21:35  ·  Back at 21:35',
                    textAlign: TextAlign.center, style: TextStyle(fontFamily: 'NotoSans', fontSize: 49, color: Color(0xFFDCE6F7))),
              ),
              const Positioned(
                left: 0,
                right: 0,
                top: 1080 * 0.60 - 95,
                child: Text('12:34', textAlign: TextAlign.center, style: TextStyle(fontFamily: 'NotoSans', fontSize: 162, color: Color(0xFFF2F0EA))),
              ),
            ],
          ]),
        ));
        await expectLater(find.byType(Stack), matchesGoldenFile('goldens/slide_look_$which.png'));
        image!.dispose();
      }, tags: ['golden']);
    }
  });
}

extension on PlayerState {
  PlayerState copyWithSelectedP12m(int i) => PlayerState(engine: engine, show: show, showPath: showPath, output: output, selected: i, lead: lead);
}
