// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.18.0 (P11g): the setup patterns as the projector shows them, drawn by the app's renderer (Dart's
/// memory, the app's own glyphs), at 1920 x 1080 in English, the grid at 1366 x 768 and in Greek:
/// goldens for us and the operator guide (docs/shots). Their geometry is checked pixel by pixel
/// in packages/player_core/test/testsignals_test.dart.
library;

import 'dart:ui' as ui;

import 'package:ecoframes_show_player/src/features/holding/glyph_source.dart';
import 'package:ecoframes_show_player/src/l10n/strings.dart';
import 'package:ecoframes_show_player/src/l10n/strings_el.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

Future<void> _golden(WidgetTester t, PatternId id, int w, int h, AppStrings s, String name) async {
  await loadFonts();
  const mode = ProjectorMode(1920, 1080, refreshHz: 60, display: 1);
  final m = ProjectorMode(w, h, refreshHz: mode.refreshHz, display: mode.display);
  final image = await t.runAsync(() async {
    final png = await PatternRenderer(FlutterGlyphSource()).png(makePattern(id, w, h, s.patternWords(id, m)));
    final codec = await ui.instantiateImageCodec(png);
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  });
  t.view.physicalSize = Size(w.toDouble(), h.toDouble());
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: RawImage(image: image, width: w.toDouble(), height: h.toDouble())));
  await expectLater(find.byType(RawImage), matchesGoldenFile('goldens/$name.png'));
  image!.dispose();
}

void main() {
  for (final id in PatternId.values.where((p) => !p.plain)) {
    testWidgets('pattern_${id.json}: 1920 x 1080', (t) => _golden(t, id, 1920, 1080, const AppStrings(), 'pattern_${id.json}'));
  }
  testWidgets('pattern_grid_1366: the grid at 1366 x 768', (t) => _golden(t, PatternId.grid, 1366, 768, const AppStrings(), 'pattern_grid_1366'));
  testWidgets('el_pattern_frame_239: the scope frame in Greek', (t) => _golden(t, PatternId.frame239, 1920, 1080, const AppStringsEl(), 'el_pattern_frame_239'));
}
