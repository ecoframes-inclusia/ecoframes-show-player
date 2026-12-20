// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The holding slide drawn without the graphics engine (P9, the design notes of the player "Festival hardening
/// (P8)" follow-up): the 4-hour soak of 0.9.0 showed the app's private memory step up at some of
/// the slide's renders through Flutter's engine (`picture.toImage` of a 1920 x 1080 picture and its
/// PNG) and stay. Here the slide is composed in Dart's own memory: the gradient, the lines and the
/// QR codes drawn pixel by pixel, the words from glyph pictures ([GlyphSource]: the app draws each
/// glyph once per app life with the app's own font, then keeps it), and the PNG encoded with
/// dart:io's zlib. The layout is paintSlide's (the app's slide_renderer.dart), on 1920 x 1080 and
/// scaled to the slide's size.
library;

import 'dart:io' show ZLibEncoder;
import 'dart:math' as math;
import 'dart:typed_data';

import 'holding_slide.dart';

/// One glyph as drawn by the app: its cell's alpha (the glyph where a line of text of its size
/// would put it, [pad] pixels around), and how far the pen moves after it.
class Glyph {
  const Glyph({required this.advance, required this.width, required this.height, required this.alpha, this.pad = 0});

  final double advance;
  final int width;
  final int height;

  /// [width] x [height], row by row, 0..255.
  final Uint8List alpha;

  /// The cell starts [pad] pixels left of and above the pen (at the line's top).
  final int pad;
}

/// The glyphs of the slide's font at a size (pixels), the line height being 1.15 x the size.
abstract interface class GlyphSource {
  /// The glyphs of [codePoints] at [size]; a code point the font cannot draw may be missing.
  Future<Map<int, Glyph>> glyphs(double size, Set<int> codePoints);
}

/// The characters most slides need (Latin, Greek, punctuation), asked for at once.
final Set<int> baseCharset = {
  for (var c = 0x20; c < 0x7F; c++) c,
  for (var c = 0xA0; c < 0x180; c++) c,
  for (var c = 0x370; c < 0x400; c++) c,
  0x1F00, 0x2013, 0x2014, 0x2018, 0x2019, 0x201C, 0x201D, 0x2026, 0x00B7, 0x20AC, 0x00AB, 0x00BB, //
};

/// An RGB picture in memory.
class SoftCanvas {
  SoftCanvas(this.width, this.height) : rgb = Uint8List(width * height * 3);

  final int width;
  final int height;
  final Uint8List rgb;

  /// A vertical gradient from [top] to [bottom] (0xRRGGBB); 0.44.0: [alpha] < 1 lays it over what is
  /// there (the scrim over a background picture).
  void verticalGradient(int top, int bottom, {double alpha = 1}) {
    final a = (alpha.clamp(0.0, 1.0) * 256).round();
    for (var y = 0; y < height; y++) {
      final t = height <= 1 ? 0.0 : y / (height - 1);
      final r = _mix(top >> 16, bottom >> 16, t), g = _mix(top >> 8, bottom >> 8, t), b = _mix(top, bottom, t);
      var i = y * width * 3;
      if (a >= 256) {
        for (var x = 0; x < width; x++) {
          rgb[i++] = r;
          rgb[i++] = g;
          rgb[i++] = b;
        }
        continue;
      }
      for (var x = 0; x < width; x++) {
        rgb[i] += ((r - rgb[i]) * a) >> 8;
        rgb[i + 1] += ((g - rgb[i + 1]) * a) >> 8;
        rgb[i + 2] += ((b - rgb[i + 2]) * a) >> 8;
        i += 3;
      }
    }
  }

  /// 0.44.0 (P12m): the slide's background as [s] has it: the gradient, or the background picture under
  /// the gradient as a scrim.
  void background(SlideStyle s) {
    verticalGradient(s.top, s.bottom);
    final pic = s.background;
    if (pic == null) return;
    cover(pic, 0, 0, width.toDouble(), height.toDouble());
    if (s.scrim > 0) verticalGradient(s.top, s.bottom, alpha: s.scrim);
  }

  /// 0.44.0 (P12m): [s]'s logo in its box ([LogoBox], scaled by [k] and moved by [ox], [oy]); the width it
  /// takes in layout units (0 = no logo).
  double logo(SlideStyle s, double k, double ox, double oy) {
    final l = s.logo;
    if (l == null) return 0;
    cover(l, ox + LogoBox.x * k, oy + LogoBox.y * k, LogoBox.width * k, LogoBox.height * k);
    final used = logoUsedWidth(l);
    return used == 0 ? 0 : used / l.width * LogoBox.width;
  }

  static int _mix(int a, int b, double t) => ((a & 0xFF) + ((b & 0xFF) - (a & 0xFF)) * t).round();

  void fillRect(double x, double y, double w, double h, int color) {
    final x0 = math.max(0, x.round()), y0 = math.max(0, y.round());
    final x1 = math.min(width, (x + w).round()), y1 = math.min(height, (y + h).round());
    final r = (color >> 16) & 0xFF, g = (color >> 8) & 0xFF, b = color & 0xFF;
    for (var yy = y0; yy < y1; yy++) {
      var i = (yy * width + x0) * 3;
      for (var xx = x0; xx < x1; xx++) {
        rgb[i++] = r;
        rgb[i++] = g;
        rgb[i++] = b;
      }
    }
  }

  /// [g]'s cell at the pen ([x], [y]: the line's top), in [color] over what is there.
  void glyph(Glyph g, int x, int y, int color) {
    final r = (color >> 16) & 0xFF, gr = (color >> 8) & 0xFF, b = color & 0xFF;
    final ox = x - g.pad, oy = y - g.pad;
    for (var gy = 0; gy < g.height; gy++) {
      final py = oy + gy;
      if (py < 0 || py >= height) continue;
      for (var gx = 0; gx < g.width; gx++) {
        final a = g.alpha[gy * g.width + gx];
        if (a == 0) continue;
        final px = ox + gx;
        if (px < 0 || px >= width) continue;
        final i = (py * width + px) * 3;
        if (a == 255) {
          rgb[i] = r;
          rgb[i + 1] = gr;
          rgb[i + 2] = b;
        } else {
          rgb[i] = (rgb[i] + ((r - rgb[i]) * a) ~/ 255);
          rgb[i + 1] = (rgb[i + 1] + ((gr - rgb[i + 1]) * a) ~/ 255);
          rgb[i + 2] = (rgb[i + 2] + ((b - rgb[i + 2]) * a) ~/ 255);
        }
      }
    }
  }

  /// 0.39.0 (P12f): [c]'s RGBA picture scaled into the box at [x], [y] of [w] x [h] pixels (each pixel from the
  /// nearest source pixel), blended over what is there by its alpha.
  void cover(SlideCover c, double x, double y, double w, double h) {
    if (c.rgba.length < c.width * c.height * 4 || w < 1 || h < 1) return;
    final x0 = x.round(), y0 = y.round(), bw = w.round(), bh = h.round();
    for (var by = 0; by < bh; by++) {
      final py = y0 + by;
      if (py < 0 || py >= height) continue;
      final sy = math.min(c.height - 1, by * c.height ~/ bh);
      for (var bx = 0; bx < bw; bx++) {
        final px = x0 + bx;
        if (px < 0 || px >= width) continue;
        final sx = math.min(c.width - 1, bx * c.width ~/ bw);
        final s = (sy * c.width + sx) * 4;
        final a = c.rgba[s + 3];
        if (a == 0) continue;
        final i = (py * width + px) * 3;
        for (var k = 0; k < 3; k++) {
          rgb[i + k] = a == 255 ? c.rgba[s + k] : rgb[i + k] + ((c.rgba[s + k] - rgb[i + k]) * a) ~/ 255;
        }
      }
    }
  }

  /// The picture as a PNG (8-bit RGB, no filter, zlib at [level]; P11g's 4K patterns use a faster one).
  Uint8List png({int level = 6}) {
    final raw = Uint8List(height * (width * 3 + 1));
    for (var y = 0; y < height; y++) {
      final o = y * (width * 3 + 1);
      raw[o] = 0; // filter: none
      raw.setRange(o + 1, o + 1 + width * 3, rgb, y * width * 3);
    }
    final out = BytesBuilder(copy: false)..add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    final ihdr = ByteData(13)
      ..setUint32(0, width)
      ..setUint32(4, height)
      ..setUint8(8, 8) // bit depth
      ..setUint8(9, 2) // RGB
      ..setUint8(10, 0)
      ..setUint8(11, 0)
      ..setUint8(12, 0);
    _chunk(out, 'IHDR', ihdr.buffer.asUint8List());
    _chunk(out, 'IDAT', Uint8List.fromList(ZLibEncoder(level: level).convert(raw)));
    _chunk(out, 'IEND', Uint8List(0));
    return out.takeBytes();
  }

  static void _chunk(BytesBuilder out, String type, Uint8List data) {
    final head = ByteData(8)..setUint32(0, data.length);
    for (var i = 0; i < 4; i++) {
      head.setUint8(4 + i, type.codeUnitAt(i));
    }
    out.add(head.buffer.asUint8List());
    out.add(data);
    final crc = _crc(head.buffer.asUint8List(4, 4), data);
    out.add((ByteData(4)..setUint32(0, crc)).buffer.asUint8List());
  }

  static final _table = List<int>.generate(256, (n) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
    return c;
  });

  static int _crc(Uint8List a, Uint8List b) {
    var c = 0xFFFFFFFF;
    for (final x in a) {
      c = _table[(c ^ x) & 0xFF] ^ (c >> 8);
    }
    for (final x in b) {
      c = _table[(c ^ x) & 0xFF] ^ (c >> 8);
    }
    return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }
}

/// The slide's colours (slide_renderer.dart's `_C`).
abstract final class SlideColors {
  static const top = 0x101A2E;
  static const bottom = 0x05070B;
  static const text = 0xF2F0EA;
  static const dim = 0xA9B4C8;
  static const accent = 0xDCE6F7;
  static const line = 0x2B5192;
}

/// Lays text out from glyph advances: words wrapped to [maxWidth], at most [maxLines], the last cut
/// with an ellipsis when it does not fit (as Flutter's TextPainter with `ellipsis: '…'`).
List<String> layoutLines(String s, double maxWidth, int maxLines, double Function(String) width) {
  final lines = <String>[];
  if (maxLines <= 1) {
    lines.add(s);
  } else {
    final words = s.split(' ');
    var cur = '';
    for (var i = 0; i < words.length; i++) {
      final cand = cur.isEmpty ? words[i] : '$cur ${words[i]}';
      if (cur.isEmpty || width(cand) <= maxWidth) {
        cur = cand;
        continue;
      }
      lines.add(cur);
      if (lines.length == maxLines - 1) {
        cur = words.sublist(i).join(' '); // the rest on the last line, cut below
        break;
      }
      cur = words[i];
    }
    if (cur.isNotEmpty) lines.add(cur);
  }
  // a line too wide (the last one, or a single long word) cut with an ellipsis
  for (var i = 0; i < lines.length; i++) {
    if (width(lines[i]) <= maxWidth) continue;
    final runes = lines[i].runes.toList();
    var n = runes.length;
    while (n > 0 && width('${String.fromCharCodes(runes.take(n)).trimRight()}…') > maxWidth) {
      n--;
    }
    lines[i] = '${String.fromCharCodes(runes.take(n)).trimRight()}…';
  }
  return lines;
}

/// Draws the holding slide in Dart's memory ([SoftCanvas]) with [glyphs], and encodes the PNG.
class SoftSlideRenderer implements SlideRenderer {
  SoftSlideRenderer(this.glyphs);

  final GlyphSource glyphs;

  @override
  Future<Uint8List> render(HoldingSlideContent c) async {
    final w = c.width, h = c.height;
    final k = math.min(w / 1920, h / 1080);
    final ox = (w - 1920 * k) / 2, oy = (h - 1080 * k) / 2;
    final st = c.style;
    final canvas = SoftCanvas(w, h)..background(st);
    double X(double v) => ox + v * k;
    double Y(double v) => oy + v * k;

    // Every text of the slide, with its size, so each size's glyphs are asked for once.
    final next = c.next;
    final texts = <double, Set<int>>{};
    void need(double size, String s) => texts.putIfAbsent(size, () => {...baseCharset}).addAll(s.runes);
    final venue = HoldingSlideContent.caps(c.venueName);
    need(30, venue);
    need(72, c.title);
    if (next != null) {
      need(32, '${HoldingSlideContent.nextEl}  ·  ${HoldingSlideContent.nextEn}');
      need(64, next.title);
      if (next.time != null) need(48, '${HoldingSlideContent.atEl} ${next.time}  ·  ${HoldingSlideContent.atEn} ${next.time}');
    }
    need(32, c.wifiEl + c.appEl);
    need(28, c.wifiEn + c.appEn);
    need(34, '${HoldingSlideContent.phonesEl}   ·   ${HoldingSlideContent.phonesEn}');
    final font = <double, Map<int, Glyph>>{};
    for (final e in texts.entries) {
      font[e.key] = await glyphs.glyphs(e.key * k, e.value);
    }

    double widthOf(String s, double size, double spacing) {
      final f = font[size]!;
      var x = 0.0;
      for (final r in s.runes) {
        x += (f[r]?.advance ?? f[0x3F]?.advance ?? 0) + spacing * k;
      }
      return x;
    }

    // As paintSlide's text(): returns the height used (in 1920 x 1080 units).
    double text(String s, double x, double y, double size,
        {int? color, double maxWidth = 1760, int maxLines = 1, double spacing = 0, bool center = false}) {
      final f = font[size]!;
      final lines = layoutLines(s, maxWidth * k, maxLines, (t) => widthOf(t, size, spacing));
      final lineH = size * 1.15;
      for (var i = 0; i < lines.length; i++) {
        var px = X(x);
        if (center) px -= widthOf(lines[i], size, spacing) / 2;
        final py = Y(y + i * lineH).round();
        for (final r in lines[i].runes) {
          final g = f[r] ?? f[0x3F];
          if (g == null) continue;
          canvas.glyph(g, px.round(), py, color ?? st.text);
          px += g.advance + spacing * k;
        }
      }
      return lines.length * lineH;
    }

    // 0.44.0 (P12m): the festival's logo at the top left, the venue's name after it
    final lw = canvas.logo(st, k, ox, oy);
    if (lw > 0) {
      text(venue, 80 + lw + 24, 50, 30, color: st.dim, spacing: 4, maxWidth: math.max(200, 1760 - lw - 24));
    } else {
      text(venue, 80, 64, 30, color: st.dim, spacing: 4);
    }
    // 0.39.0 (P12f): the next film's cover at the top right; the title and the next film's lines keep clear of it
    final cover = next?.cover;
    final wide = cover == null ? 1760.0 : 1420.0;
    if (cover != null) {
      canvas.cover(cover, X(1540), Y(112), SlideCover.boxWidth * k, SlideCover.boxHeight * k);
    }
    var y = 112.0;
    y += text(c.title, 80, y, 72, maxLines: 2, maxWidth: wide);
    canvas.fillRect(X(80), Y(y + 28), 160 * k, 6 * k, st.line);
    y += 70;
    if (next != null) {
      text('${HoldingSlideContent.nextEl}  ·  ${HoldingSlideContent.nextEn}', 80, y, 32, color: st.dim);
      y += 50;
      y += text(next.title, 80, y, 64, maxLines: 2, maxWidth: wide);
      if (next.time != null) {
        y += 8;
        text('${HoldingSlideContent.atEl} ${next.time}  ·  ${HoldingSlideContent.atEn} ${next.time}', 80, y, 48,
            color: st.highlight, maxWidth: wide);
      }
    }
    const qrTop = 600.0, qrSize = 300.0;
    void panel(double x, QrMatrix qr, String el, String en) {
      _qr(canvas, X(x), Y(qrTop), qrSize * k, qr);
      final tx = x + qrSize + 36;
      var ty = qrTop + 40;
      ty += text(el, tx, ty, 32, maxWidth: 480, maxLines: 3);
      ty += 14;
      text(en, tx, ty, 28, color: st.dim, maxWidth: 480, maxLines: 3);
    }

    panel(80, c.wifiQr, c.wifiEl, c.wifiEn);
    panel(1000, c.appQr, c.appEl, c.appEn);
    canvas.fillRect(X(80), Y(958), 1760 * k, 2 * k, st.line);
    text('${HoldingSlideContent.phonesEl}   ·   ${HoldingSlideContent.phonesEn}', 960, 984, 34, center: true);
    return canvas.png();
  }

  /// A QR code in a white square with its quiet zone (4 modules), every module whole pixels.
  static void _qr(SoftCanvas canvas, double x, double y, double side, QrMatrix qr) {
    final total = qr.size + 8;
    final m = (side / total).floorToDouble();
    final drawn = m * total;
    final ox = x + (side - drawn) / 2, oy = y + (side - drawn) / 2;
    canvas.fillRect(x, y, side, side, 0xFFFFFF);
    for (var r = 0; r < qr.size; r++) {
      for (var col = 0; col < qr.size; col++) {
        if (qr.isDark(r, col)) canvas.fillRect(ox.roundToDouble() + (col + 4) * m, oy.roundToDouble() + (r + 4) * m, m, m, 0x000000);
      }
    }
  }
}
