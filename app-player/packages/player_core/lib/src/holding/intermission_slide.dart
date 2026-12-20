// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The intermission slide (P11c, the design notes of the player "Version 0.14.0 (P11c)"): what the projector
/// shows while an intermission runs, in Greek and English, from the holding slide's machinery (the
/// same look, the same glyphs drawn once by the app, the PNG made in Dart's memory). It says
/// INTERMISSION and which film follows; the "Back at" time and the countdown are drawn over it by
/// mpv (engine/intermission.dart), so a minute more never makes a new picture. Its middle band stays
/// empty for them.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../msg.dart';
import '../util/atomic_file.dart';
import 'holding_slide.dart';
import 'soft_slide.dart';

/// What the intermission slide says.
class IntermissionSlideContent {
  const IntermissionSlideContent(
      {this.venueName = HoldingSlideContent.defaultVenueName, this.nextTitle, this.width = 1920, this.height = 1080, this.style = SlideStyle.standard});

  final String venueName;

  /// The film that follows (`Salt - Part 2/2`), or null.
  final String? nextTitle;
  final int width;
  final int height;

  /// 0.44.0 (P12m): the festival's look (the player's own by default).
  final SlideStyle style;

  static const wordEl = 'ΔΙΑΛΕΙΜΜΑ';
  static const wordEn = 'INTERMISSION';
  static const nextEl = 'Ακολουθεί';
  static const nextEn = 'Next';

  String get key => sha256
      .convert(utf8.encode(jsonEncode([venueName, nextTitle, width, height, 'intermission-1', if (!style.isStandard) style.key])))
      .toString();
}

/// The file names of intermission slides (a restarted app sees them in mpv as the intermission's).
const intermissionSlidePrefix = 'ecoframes-intermission-';

bool isIntermissionSlidePath(String path) {
  final name = path.split(RegExp(r'[\\/]')).last;
  return name.startsWith(intermissionSlidePrefix) && name.endsWith('.png');
}

/// Draws the intermission slide as [SoftSlideRenderer] draws the holding slide (1920 x 1080 units,
/// scaled), with [glyphs] from the app.
class SoftIntermissionRenderer {
  SoftIntermissionRenderer(this.glyphs);

  final GlyphSource glyphs;

  Future<Uint8List> render(IntermissionSlideContent c) async {
    final w = c.width, h = c.height;
    final k = math.min(w / 1920, h / 1080);
    final ox = (w - 1920 * k) / 2, oy = (h - 1080 * k) / 2;
    final st = c.style;
    final canvas = SoftCanvas(w, h)..background(st);
    double X(double v) => ox + v * k;
    double Y(double v) => oy + v * k;
    final venue = HoldingSlideContent.caps(c.venueName);
    const phones = '${HoldingSlideContent.phonesEl}   ·   ${HoldingSlideContent.phonesEn}';
    const nextLabel = '${IntermissionSlideContent.nextEl}  ·  ${IntermissionSlideContent.nextEn}';
    final texts = <double, Set<int>>{};
    void need(double size, String s) => texts.putIfAbsent(size, () => {...baseCharset}).addAll(s.runes);
    need(30, venue);
    need(120, IntermissionSlideContent.wordEl);
    need(56, IntermissionSlideContent.wordEn);
    need(32, nextLabel);
    if (c.nextTitle != null) need(56, c.nextTitle!);
    need(34, phones);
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

    void text(String s, double x, double y, double size, {int? color, double spacing = 0, bool center = true, double maxWidth = 1760}) {
      final f = font[size]!;
      final line = layoutLines(s, maxWidth * k, 1, (t) => widthOf(t, size, spacing)).first;
      var px = X(x);
      if (center) px -= widthOf(line, size, spacing) / 2;
      final py = Y(y).round();
      for (final r in line.runes) {
        final g = f[r] ?? f[0x3F];
        if (g == null) continue;
        canvas.glyph(g, px.round(), py, color ?? st.text);
        px += g.advance + spacing * k;
      }
    }

    // 0.44.0 (P12m): the festival's logo at the top left, the venue's name after it
    final lw = canvas.logo(st, k, ox, oy);
    if (lw > 0) {
      text(venue, 80 + lw + 24, 50, 30, color: st.dim, spacing: 4, center: false, maxWidth: math.max(200, 1760 - lw - 24));
    } else {
      text(venue, 80, 64, 30, color: st.dim, spacing: 4, center: false);
    }
    text(IntermissionSlideContent.wordEl, 960, 150, 120, spacing: 6);
    text(IntermissionSlideContent.wordEn, 960, 300, 56, color: st.dim, spacing: 8);
    canvas.fillRect(X(880), Y(392), 160 * k, 6 * k, st.line);
    // 420..760: the "Back at" line and the countdown (mpv's OSD).
    if (c.nextTitle != null) {
      text(nextLabel, 960, 790, 32, color: st.dim);
      text(c.nextTitle!, 960, 840, 56, color: st.highlight);
    }
    canvas.fillRect(X(80), Y(958), 1760 * k, 2 * k, st.line);
    text(phones, 960, 984, 34);
    return canvas.png();
  }
}

/// Makes the intermission slide for [IntermissionSlideContent]s: `ecoframes-intermission-<key>.png`
/// in [dir], made once per content (the same next film: the same file), the newest few kept.
class IntermissionSlideMaker {
  IntermissionSlideMaker({required this.dir, required this.renderer, this.log, this.onProblem, this.keep = 3});

  final String dir;
  final SoftIntermissionRenderer renderer;
  final void Function(String type, Map<String, Object?> data)? log;
  final void Function(Msg problem)? onProblem;
  final int keep;

  /// The slide's PNG for [c] (made now unless it is there already); null when it could not be made.
  Future<String?> make(IntermissionSlideContent c) async {
    final p = '$dir${Platform.pathSeparator}$intermissionSlidePrefix${c.key.substring(0, 16)}.png';
    try {
      if (File(p).existsSync()) return p;
      final png = await renderer.render(c);
      await Directory(dir).create(recursive: true);
      await writeBytesAtomic(p, png);
      log?.call('intermission_slide', {'next': c.nextTitle, 'path': p, 'bytes': png.length, if (!c.style.isStandard) 'look': c.style.toLog()});
      _prune(p);
      return p;
    } catch (e) {
      onProblem?.call(Msg('slide.intermission_failed', 'The intermission slide could not be made: $e', {'error': '$e'}));
      return null;
    }
  }

  void _prune(String current) {
    try {
      final files = Directory(dir)
          .listSync()
          .whereType<File>()
          .where((f) => isIntermissionSlidePath(f.path) && f.path != current)
          .toList()
        ..sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
      for (final f in files.skip(keep - 1)) {
        f.deleteSync();
      }
    } catch (_) {}
  }
}
