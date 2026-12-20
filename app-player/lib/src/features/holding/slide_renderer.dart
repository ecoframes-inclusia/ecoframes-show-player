// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The holding slide's drawing (P4, the design notes of the player "The holding slide"): the core decides what
/// it says ([HoldingSlideContent]); this draws it on Flutter's canvas and makes the PNG mpv shows.
/// The same painter draws the preview in the tests (goldens).
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:player_core/player_core.dart';

/// The slide's own font: the projector's picture keeps one look whatever the operator's skin.
const slideFont = 'NotoSans';

/// Makes the slide's PNG with Flutter's canvas (the app's own font, Greek included).
class FlutterSlideRenderer implements SlideRenderer {
  const FlutterSlideRenderer();

  @override
  Future<Uint8List> render(HoldingSlideContent c) async {
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    paintSlide(canvas, Size(c.width.toDouble(), c.height.toDouble()), c);
    final picture = rec.endRecording();
    final image = await picture.toImage(c.width, c.height);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('no PNG from the picture');
      return data.buffer.asUint8List();
    } finally {
      image.dispose();
      picture.dispose();
    }
  }
}

/// The colours: the Cinema look's dark blue, high-contrast text, white QR codes.
abstract final class _C {
  static const top = Color(0xFF101A2E);
  static const bottom = Color(0xFF05070B);
  static const text = Color(0xFFF2F0EA);
  static const dim = Color(0xFFA9B4C8);
  static const accent = Color(0xFFDCE6F7);
  static const line = Color(0xFF2B5192);
}

/// Draws [c] in [size] (laid out on 1920 x 1080 and scaled).
void paintSlide(Canvas canvas, Size size, HoldingSlideContent c) {
  final rect = Offset.zero & size;
  canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, Offset(0, size.height), const [_C.top, _C.bottom]));
  final k = (size.width / 1920) < (size.height / 1080) ? size.width / 1920 : size.height / 1080;
  canvas.save();
  // centred when the aspect is not 16:9
  canvas.translate((size.width - 1920 * k) / 2, (size.height - 1080 * k) / 2);
  canvas.scale(k);

  double text(String s, double x, double y, double fontSize,
      {Color color = _C.text, double maxWidth = 1760, int maxLines = 1, double spacing = 0, TextAlign align = TextAlign.left}) {
    final tp = TextPainter(
      text: TextSpan(
          text: s, style: TextStyle(fontFamily: slideFont, fontSize: fontSize, color: color, letterSpacing: spacing, height: 1.15)),
      textDirection: TextDirection.ltr,
      textAlign: align,
      maxLines: maxLines,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth);
    tp.paint(canvas, Offset(align == TextAlign.center ? x - tp.width / 2 : x, y));
    final h = tp.height;
    tp.dispose();
    return h;
  }

  // The venue, the show's title.
  text(HoldingSlideContent.caps(c.venueName), 80, 64, 30, color: _C.dim, spacing: 4);
  var y = 112.0;
  y += text(c.title, 80, y, 72, maxLines: 2);
  canvas.drawRect(Rect.fromLTWH(80, y + 28, 160, 6), Paint()..color = _C.line);
  y += 70;

  // The next film and its time.
  final next = c.next;
  if (next != null) {
    text('${HoldingSlideContent.nextEl}  ·  ${HoldingSlideContent.nextEn}', 80, y, 32, color: _C.dim);
    y += 50;
    y += text(next.title, 80, y, 64, maxLines: 2);
    if (next.time != null) {
      y += 8;
      text('${HoldingSlideContent.atEl} ${next.time}  ·  ${HoldingSlideContent.atEn} ${next.time}', 80, y, 48, color: _C.accent);
    }
  }

  // The two QR codes with their lines: the Wi-Fi (no password), the listening app.
  const qrTop = 600.0, qrSize = 300.0;
  void panel(double x, QrMatrix qr, String el, String en) {
    paintQr(canvas, Offset(x, qrTop), qrSize, qr);
    final tx = x + qrSize + 36;
    var ty = qrTop + 40;
    ty += text(el, tx, ty, 32, maxWidth: 480, maxLines: 3);
    ty += 14;
    text(en, tx, ty, 28, color: _C.dim, maxWidth: 480, maxLines: 3);
  }

  panel(80, c.wifiQr, c.wifiEl, c.wifiEn);
  panel(1000, c.appQr, c.appEl, c.appEn);

  // The line about phones, both languages.
  canvas.drawRect(const Rect.fromLTWH(80, 958, 1760, 2), Paint()..color = _C.line);
  text('${HoldingSlideContent.phonesEl}   ·   ${HoldingSlideContent.phonesEn}', 960, 984, 34,
      align: TextAlign.center, maxWidth: 1760);
  canvas.restore();
}

/// A QR code in a white square of [side] pixels with its quiet zone (4 modules), every module a
/// whole number of pixels so the camera sees clean edges. Black on white whatever the skin (a camera reads it):
/// the slide's and, 0.48.0 (P14), the Follow a language dialog's codes.
void paintQr(Canvas canvas, Offset at, double side, QrMatrix qr) {
  final total = qr.size + 8;
  final m = (side / total).floorToDouble();
  final drawn = m * total;
  final origin = at + Offset((side - drawn) / 2, (side - drawn) / 2);
  canvas.drawRect(at & Size(side, side), Paint()..color = const Color(0xFFFFFFFF));
  final dark = Paint()
    ..color = const Color(0xFF000000)
    ..isAntiAlias = false;
  for (var r = 0; r < qr.size; r++) {
    for (var col = 0; col < qr.size; col++) {
      if (qr.isDark(r, col)) canvas.drawRect(Rect.fromLTWH(origin.dx + (col + 4) * m, origin.dy + (r + 4) * m, m, m), dark);
    }
  }
}

/// The slide as a widget (the tests' goldens; a preview later).
class SlidePreview extends StatelessWidget {
  const SlidePreview(this.content, {super.key});

  final HoldingSlideContent content;

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _SlidePainter(content));
}

class _SlidePainter extends CustomPainter {
  _SlidePainter(this.c);

  final HoldingSlideContent c;

  @override
  void paint(Canvas canvas, Size size) => paintSlide(canvas, size, c);

  @override
  bool shouldRepaint(_SlidePainter old) => old.c.key != c.key;
}
