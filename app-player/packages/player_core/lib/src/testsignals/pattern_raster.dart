// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The setup patterns drawn (P11g): the shapes of patterns.dart on a [SoftCanvas] in Dart's own
/// memory (no graphics engine: the P9 soak's lesson), the words from the app's glyphs, the PNG
/// written once per pattern, size and words into the state folder and kept there.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../holding/soft_slide.dart';
import '../msg.dart';
import '../util/atomic_file.dart';
import 'patterns.dart';

/// Every pattern file's name starts with this: a restarted app knows a pattern in mpv by it.
const testPatternPrefix = 'ecoframes-test-';

/// [path] is one of the setup patterns' files.
bool isTestPatternPath(String path) {
  final name = path.split(RegExp(r'[\\/]')).last;
  return name.startsWith(testPatternPrefix) && name.endsWith('.png');
}

/// Draws a [TestPattern] (the picture's pixels; [png] the file).
class PatternRenderer {
  PatternRenderer(this.glyphs);

  final GlyphSource glyphs;

  Future<SoftCanvas> draw(TestPattern p) async {
    final c = SoftCanvas(p.width, p.height);
    if (p.background != 0) c.fillRect(0, 0, p.width.toDouble(), p.height.toDouble(), p.background);
    // The glyphs of every size the words need, asked for at once per size.
    final need = <double, Set<int>>{};
    for (final s in p.shapes.whereType<Label>()) {
      need.putIfAbsent(s.size, () => {0x3F}).addAll(s.text.runes);
    }
    final font = <double, Map<int, Glyph>>{};
    for (final e in need.entries) {
      font[e.key] = await glyphs.glyphs(e.key, e.value);
    }
    for (final s in p.shapes) {
      switch (s) {
        case FillRect():
          c.fillRect(s.x.toDouble(), s.y.toDouble(), s.w.toDouble(), s.h.toDouble(), s.color);
        case Ring():
          ring(c, s.cx, s.cy, s.r, s.thickness, s.color);
        case Line():
          line(c, s.x0, s.y0, s.x1, s.y1, s.thickness, s.color);
        case Star():
          star(c, s.cx, s.cy, s.r, s.spokes);
        case Stripes():
          stripes(c, s);
        case Ramp():
          ramp(c, s);
        case Label():
          label(c, s, font[s.size]!);
      }
    }
    return c;
  }

  /// The pattern as a PNG (zlib level 3 above 2 megapixels: a 4K pattern in about a second).
  Future<Uint8List> png(TestPattern p) async => (await draw(p)).png(level: p.width * p.height > 2000000 ? 3 : 6);

  static void _blend(SoftCanvas c, int x, int y, int color, double a) {
    if (x < 0 || y < 0 || x >= c.width || y >= c.height || a <= 0) return;
    final i = (y * c.width + x) * 3;
    final r = (color >> 16) & 0xFF, g = (color >> 8) & 0xFF, b = color & 0xFF;
    if (a >= 1) {
      c.rgb[i] = r;
      c.rgb[i + 1] = g;
      c.rgb[i + 2] = b;
      return;
    }
    c.rgb[i] = (c.rgb[i] + (r - c.rgb[i]) * a).round();
    c.rgb[i + 1] = (c.rgb[i + 1] + (g - c.rgb[i + 1]) * a).round();
    c.rgb[i + 2] = (c.rgb[i + 2] + (b - c.rgb[i + 2]) * a).round();
  }

  /// A circle's outline: each pixel covered by how far its centre is from the circle (smooth edges).
  static void ring(SoftCanvas c, double cx, double cy, double r, double th, int color) {
    final ro = r + th / 2 + 1, ri = math.max(0.0, r - th / 2 - 1);
    final y0 = math.max(0, (cy - ro).floor()), y1 = math.min(c.height - 1, (cy + ro).ceil());
    for (var y = y0; y <= y1; y++) {
      final dy = y + 0.5 - cy;
      final outer = ro * ro - dy * dy;
      if (outer < 0) continue;
      final xo = math.sqrt(outer);
      final inner = ri * ri - dy * dy;
      final xi = inner > 0 ? math.sqrt(inner) : 0.0;
      // the two spans of the row (left and right of the inner hole), or one through the middle
      final spans = xi > 0 ? [(cx - xo, cx - xi), (cx + xi, cx + xo)] : [(cx - xo, cx + xo)];
      for (final (a, b) in spans) {
        for (var x = math.max(0, a.floor()); x <= math.min(c.width - 1, b.ceil()); x++) {
          final dx = x + 0.5 - cx;
          final d = (math.sqrt(dx * dx + dy * dy) - r).abs();
          _blend(c, x, y, color, (th / 2 + 0.5 - d).clamp(0.0, 1.0));
        }
      }
    }
  }

  /// A straight line [th] pixels thick with smooth edges.
  static void line(SoftCanvas c, double x0, double y0, double x1, double y1, double th, int color) {
    final dx = x1 - x0, dy = y1 - y0;
    final len = math.sqrt(dx * dx + dy * dy);
    if (len == 0) return;
    final steep = dy.abs() >= dx.abs();
    final reach = th / 2 + 1;
    double cover(int x, int y) {
      final px = x + 0.5 - x0, py = y + 0.5 - y0;
      final t = ((px * dx + py * dy) / (len * len)).clamp(0.0, 1.0);
      final ex = px - t * dx, ey = py - t * dy;
      return (th / 2 + 0.5 - math.sqrt(ex * ex + ey * ey)).clamp(0.0, 1.0);
    }

    if (steep) {
      final span = reach * len / dy.abs();
      for (var y = math.max(0, math.min(y0, y1).floor()); y <= math.min(c.height - 1, math.max(y0, y1).ceil()); y++) {
        final xm = x0 + (y + 0.5 - y0) * dx / dy;
        for (var x = math.max(0, (xm - span).floor()); x <= math.min(c.width - 1, (xm + span).ceil()); x++) {
          _blend(c, x, y, color, cover(x, y));
        }
      }
    } else {
      final span = reach * len / dx.abs();
      for (var x = math.max(0, math.min(x0, x1).floor()); x <= math.min(c.width - 1, math.max(x0, x1).ceil()); x++) {
        final ym = y0 + (x + 0.5 - x0) * dy / dx;
        for (var y = math.max(0, (ym - span).floor()); y <= math.min(c.height - 1, (ym + span).ceil()); y++) {
          _blend(c, x, y, color, cover(x, y));
        }
      }
    }
  }

  /// A Siemens star: white and black sectors by angle, a white rim.
  static void star(SoftCanvas c, double cx, double cy, double r, int spokes) {
    final y0 = math.max(0, (cy - r).floor()), y1 = math.min(c.height - 1, (cy + r).ceil());
    for (var y = y0; y <= y1; y++) {
      final dy = y + 0.5 - cy;
      for (var x = math.max(0, (cx - r).floor()); x <= math.min(c.width - 1, (cx + r).ceil()); x++) {
        final dx = x + 0.5 - cx;
        if (dx * dx + dy * dy > r * r) continue;
        final a = math.atan2(dy, dx) + math.pi;
        final sector = (a / (2 * math.pi) * spokes).floor();
        _blend(c, x, y, sector.isEven ? 0xFFFFFF : 0x000000, 1);
      }
    }
    ring(c, cx, cy, r, math.max(1.0, r / 90), 0xFFFFFF);
  }

  static void stripes(SoftCanvas c, Stripes s) {
    for (var y = math.max(0, s.y); y < math.min(c.height, s.y + s.h); y++) {
      for (var x = math.max(0, s.x); x < math.min(c.width, s.x + s.w); x++) {
        final ix = (x - s.x) ~/ s.period, iy = (y - s.y) ~/ s.period;
        final on = switch (s.kind) {
          StripeKind.vertical => ix.isEven,
          StripeKind.horizontal => iy.isEven,
          StripeKind.checker => (ix + iy).isEven,
        };
        _blend(c, x, y, on ? 0xFFFFFF : 0x000000, 1);
      }
    }
  }

  static void ramp(SoftCanvas c, Ramp s) {
    for (var x = math.max(0, s.x); x < math.min(c.width, s.x + s.w); x++) {
      final v = s.w <= 1 ? 0 : (255 * (x - s.x) / (s.w - 1)).round();
      c.fillRect(x.toDouble(), s.y.toDouble(), 1, s.h.toDouble(), grey(v));
    }
  }

  static double widthOf(String text, Map<int, Glyph> f) {
    var w = 0.0;
    for (final r in text.runes) {
      w += (f[r] ?? f[0x3F])?.advance ?? 0;
    }
    return w;
  }

  static void label(SoftCanvas c, Label s, Map<int, Glyph> f) {
    final w = widthOf(s.text, f);
    var x = s.center ? s.cx - w / 2 : s.cx;
    final bg = s.background;
    if (bg != null) {
      final pad = s.size * 0.35;
      c.fillRect(x - pad, s.top - pad * 0.6, w + 2 * pad, s.size * 1.15 + pad * 1.2, bg);
    }
    for (final r in s.text.runes) {
      final g = f[r] ?? f[0x3F];
      if (g == null) continue;
      c.glyph(g, x.round(), s.top.round(), s.color);
      x += g.advance;
    }
  }
}

/// Makes the patterns' PNGs into [dir] (the state folder's `patterns`): one file per pattern, size
/// and words, made once and kept (the newest [keep]).
class PatternMaker {
  PatternMaker({required this.dir, required this.renderer, this.keep = 40});

  final String dir;
  final PatternRenderer renderer;
  final int keep;

  /// The file of [id] at [mode] with [words]: made now unless it is there already. Throws
  /// [PatternException] when it cannot be made.
  Future<String> make(PatternId id, ProjectorMode mode, PatternWords words) async {
    final key = sha256
        .convert(utf8.encode(jsonEncode([1, id.json, mode.width, mode.height, words.title, words.mode, words.actionSafe, words.titleSafe])))
        .toString()
        .substring(0, 12);
    final p = '$dir${Platform.pathSeparator}$testPatternPrefix${id.json}-${mode.width}x${mode.height}-$key.png';
    try {
      if (File(p).existsSync()) {
        // used again: the newest, so the pruning keeps it
        File(p).setLastModifiedSync(DateTime.now());
        return p;
      }
      final png = await renderer.png(makePattern(id, mode.width, mode.height, words));
      await Directory(dir).create(recursive: true);
      await writeBytesAtomic(p, png);
      _prune(p);
      return p;
    } catch (e) {
      throw PatternException(Msg('test.pattern_failed', 'The pattern could not be made: $e', {'error': '$e'}));
    }
  }

  void _prune(String current) {
    try {
      final files = Directory(dir).listSync().whereType<File>().where((f) => isTestPatternPath(f.path) && f.path != current).toList()
        ..sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
      for (final f in files.skip(keep - 1)) {
        f.deleteSync();
      }
    } catch (_) {}
  }
}

class PatternException implements Exception {
  PatternException(this.msg);

  final Msg msg;

  @override
  String toString() => msg.en;
}
