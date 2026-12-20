// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The holding slide's glyphs (P9; player_core's soft_slide.dart): each glyph of the slide's font at
/// a size is drawn once with Flutter's text engine (the app's own Noto Sans, Greek included), in
/// batches, and kept for the app's life; every slide after that is drawn in Dart's memory, without
/// the graphics engine (the P8 soak's memory steps came from a picture of the whole slide made each
/// time). A new size or new characters (a title in another script) cost one more small batch.
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:player_core/player_core.dart';

import 'slide_renderer.dart' show slideFont;

class FlutterGlyphSource implements GlyphSource {
  FlutterGlyphSource({this.atlasWidth = 2048});

  final int atlasWidth;

  final _cache = <double, Map<int, Glyph>>{};

  /// Batches drawn (for the tests and the log): stays small over a festival day.
  var batches = 0;

  @override
  Future<Map<int, Glyph>> glyphs(double size, Set<int> codePoints) async {
    final have = _cache.putIfAbsent(size, () => <int, Glyph>{});
    final missing = [for (final c in codePoints) if (!have.containsKey(c)) c];
    if (missing.isNotEmpty) have.addAll(await _draw(size, missing));
    return have;
  }

  Future<Map<int, Glyph>> _draw(double size, List<int> cps) async {
    batches++;
    // Room around each glyph for what it draws outside its advance (an overhang, a descender): a
    // third of the size, so a cell never holds part of its neighbour.
    final pad = (size / 3).ceil() + 2;
    final style = TextStyle(fontFamily: slideFont, fontSize: size, color: const Color(0xFFFFFFFF), height: 1.15);
    final painters = [
      for (final c in cps) TextPainter(text: TextSpan(text: String.fromCharCode(c), style: style), textDirection: TextDirection.ltr)..layout(),
    ];
    // Cells in rows across the atlas.
    final cells = <(int x, int y, int w, int h)>[];
    var x = 0, y = 0, rowH = 0;
    for (final tp in painters) {
      final w = tp.width.ceil() + 2 * pad, h = tp.height.ceil() + 2 * pad;
      if (x + w > atlasWidth) {
        x = 0;
        y += rowH;
        rowH = 0;
      }
      cells.add((x, y, w, h));
      x += w;
      if (h > rowH) rowH = h;
    }
    final atlasH = y + rowH;
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    for (var i = 0; i < painters.length; i++) {
      final (cx, cy, _, _) = cells[i];
      painters[i].paint(canvas, Offset((cx + pad).toDouble(), (cy + pad).toDouble()));
    }
    final picture = rec.endRecording();
    final image = await picture.toImage(atlasWidth, atlasH < 1 ? 1 : atlasH);
    final out = <int, Glyph>{};
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) return out;
      final rgba = data.buffer.asUint8List();
      for (var i = 0; i < cps.length; i++) {
        final (cx, cy, w, h) = cells[i];
        final alpha = Uint8List(w * h);
        for (var gy = 0; gy < h; gy++) {
          final row = ((cy + gy) * atlasWidth + cx) * 4;
          for (var gx = 0; gx < w; gx++) {
            alpha[gy * w + gx] = rgba[row + gx * 4 + 3];
          }
        }
        out[cps[i]] = Glyph(advance: painters[i].width, width: w, height: h, alpha: alpha, pad: pad);
      }
    } finally {
      image.dispose();
      picture.dispose();
      for (final tp in painters) {
        tp.dispose();
      }
    }
    return out;
  }
}
