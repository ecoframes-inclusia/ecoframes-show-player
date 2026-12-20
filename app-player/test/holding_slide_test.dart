// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The holding slide on Flutter's canvas (P4): the PNG that mpv shows (its size, readable as a
/// picture), a golden of the slide in Greek and English with both QR codes, and the switch in the
/// show settings. The PNG is also written to the build folder for a by-hand check of the QR codes
/// with a phone or a decoder (the design notes of the player "The holding slide").
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:ecoframes_show_player/src/features/holding/glyph_source.dart';
import 'package:ecoframes_show_player/src/features/holding/slide_renderer.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart' show UserLevel;
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

HoldingSlideContent _content({int width = 1920, int height = 1080}) => HoldingSlideContent(
      title: 'EcoFrames 2026: Οικολογικό Φεστιβάλ Ταινιών, βράδυ 1',
      venueName: 'EcoFrames',
      wifiName: 'Cinema Wi-Fi',
      appUrl: 'http://ecoframes.gr',
      next: const SlideNext(id: 'main', title: 'Το ποτάμι θυμάται (The River Remembers)', time: '21:30'),
      width: width,
      height: height,
    );

void main() {
  testWidgets('the PNG: the projector\'s size, a real picture; written for the by-hand QR check', (t) async {
    await loadFonts();
    final png = await t.runAsync(() => const FlutterSlideRenderer().render(_content()));
    expect(png, isNotNull);
    expect(png!.sublist(0, 8), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A], reason: 'the PNG signature');
    final size = await t.runAsync(() async {
      final codec = await ui.instantiateImageCodec(png);
      final frame = await codec.getNextFrame();
      final s = (frame.image.width, frame.image.height);
      frame.image.dispose();
      codec.dispose();
      return s;
    });
    expect(size, (1920, 1080));
    final root = Platform.environment['AURACAST_BUILD_ROOT'];
    if (root != null) {
      final out = File('$root${Platform.pathSeparator}holding-slide-test.png');
      out.parent.createSync(recursive: true);
      out.writeAsBytesSync(png);
    }
    final small = await t.runAsync(() => const FlutterSlideRenderer().render(_content(width: 1280, height: 720)));
    expect(small!.length, lessThan(png.length));
  });

  testWidgets('golden: the slide, Greek and English, both QR codes', (t) async {
    await loadFonts();
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: SlidePreview(_content())));
    await expectLater(find.byType(SlidePreview), matchesGoldenFile('goldens/holding_slide.png'));
  }, tags: ['golden']);

  // P9: the slide the app makes now is drawn in Dart's memory from glyphs Flutter draws once.
  testWidgets('P9: the slide drawn without the engine: the same layout, the glyphs drawn once, a new script once more', (t) async {
    await loadFonts();
    final glyphs = FlutterGlyphSource();
    final r = SoftSlideRenderer(glyphs);
    final png = await t.runAsync(() => r.render(_content()));
    expect(png!.sublist(0, 8), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    final first = glyphs.batches;
    expect(first, 7, reason: 'one batch per text size of the slide');
    // Another next film: no glyph is drawn again.
    final other = HoldingSlideContent(
      title: _content().title,
      venueName: 'EcoFrames',
      wifiName: 'Cinema Wi-Fi',
      appUrl: 'http://ecoframes.gr',
      next: const SlideNext(id: 'b', title: 'Αλάτι (Salt), μικρού μήκους', time: '22:45'),
      width: 1920,
      height: 1080,
    );
    for (var i = 0; i < 5; i++) {
      await t.runAsync(() => r.render(other));
    }
    expect(glyphs.batches, first, reason: 'every slide after the first: no picture from the engine');
    // A title in another script (Cyrillic): one more small batch for its size.
    final cyr = HoldingSlideContent(
        title: _content().title, venueName: 'EcoFrames', wifiName: 'Cinema Wi-Fi', appUrl: 'http://ecoframes.gr',
        next: const SlideNext(id: 'c', title: 'Река помнит'), width: 1920, height: 1080);
    await t.runAsync(() => r.render(cyr));
    expect(glyphs.batches, first + 1);
    // The picture, for the golden and a by-hand check of the QR codes.
    final image = await t.runAsync(() async {
      final codec = await ui.instantiateImageCodec(png);
      final frame = await codec.getNextFrame();
      codec.dispose();
      return frame.image;
    });
    expect((image!.width, image.height), (1920, 1080));
    final root = Platform.environment['AURACAST_BUILD_ROOT'];
    if (root != null) File('$root${Platform.pathSeparator}holding-slide-soft-test.png').writeAsBytesSync(png);
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: RawImage(image: image)));
    await expectLater(find.byType(RawImage), matchesGoldenFile('goldens/holding_slide_soft.png'));
    image.dispose();
  }, tags: ['golden']);

  testWidgets('the show settings: the holding slide on (only that key is written)', (t) async {
    final ed = FakeEditor(demoShow.copyWith(baseDir: r'D:\shows'));
    await pumpScreen(t, level: UserLevel.technician, idleState(), editor: ed);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyE);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    // 0.20.0: the Settings window, its Projector group.
    await t.tap(find.byKey(const Key('settings-group-projector')));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const Key('settings-slide')));
    await t.tap(find.byKey(const Key('settings-slide')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('settings-save')));
    await t.pumpAndSettle();
    final e = ed.applied.single as EditSettings;
    expect(e.changes, {'holding_slide': {'on': true}});
    expect(ed.show.slideOn, isTrue);
  });
}
