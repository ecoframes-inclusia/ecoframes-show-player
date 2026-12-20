// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Golden screenshots of 0.42.0 (P12i): SOURCE and PROGRAM aligned (the pictures at the same size and height, the
/// title, the timecode and the remaining time on the same lines, the transport buttons in the same row), in the
/// Cinema and High contrast looks, English and Greek, at the festival laptop's 1920 x 1080 and at 1440 x 900:
/// `p12i_viewers_<skin>_<lang>_<width>.png`. The Setup layout, Short 1 in the source viewer with its in and out
/// points, the main film on the projector, the confidence monitor on.
/// `flutter test --update-goldens test/p12i_viewers_golden_test.dart` renews them.
@Tags(['golden'])
library;

import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'p12i_viewers_test.dart' show dualScreen;

void main() {
  for (final skin in ['cinema', 'high_contrast']) {
    for (final (lang, name) in [(LanguageChoice.en, 'en'), (LanguageChoice.el, 'el')]) {
      for (final size in const [Size(1920, 1080), Size(1440, 900)]) {
        final file = 'p12i_viewers_${skin}_${name}_${size.width.toInt()}';
        testWidgets(file, (t) async {
          await dualScreen(t, skin: skin, lang: lang, size: size);
          await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$file.png'));
        });
      }
    }
  }
}
