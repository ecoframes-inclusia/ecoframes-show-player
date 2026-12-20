// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The setup patterns (P11g, the design notes of the player "Version 0.18.0 (P11g)"): test patterns for the
/// projectionist, made by the app at the projector's real resolution (no files to ship) and shown
/// through the projector window as the holding picture is. This file is the geometry: every
/// pattern as a list of shapes in whole pixels of the output, so the tests can check each line at
/// 1920 x 1080, 2048 x 1080, 3840 x 2160 and 1366 x 768. pattern_raster.dart draws them.
library;

import 'dart:math' as math;

/// The patterns, in the panel's order. [json] is the log's and the file names' word.
enum PatternId {
  grid('grid'),
  circles('circles'),
  frame185('frame_185'),
  frame239('frame_239'),
  frame169('frame_169'),
  frame43('frame_43'),
  focus('focus'),
  bars('bars'),
  ramp('ramp'),
  levels('levels'),
  white('white'),
  black('black');

  const PatternId(this.json);

  final String json;

  static PatternId? fromJson(Object? v) => values.where((p) => p.json == v).firstOrNull;

  /// The frame's aspect ratio (width / height) for the four frame patterns, else null.
  double? get ratio => switch (this) {
        PatternId.frame185 => 1.85,
        PatternId.frame239 => 2.39,
        PatternId.frame169 => 16 / 9,
        PatternId.frame43 => 4 / 3,
        _ => null,
      };

  /// How the ratio is written on the pattern ("1.85:1", "16:9").
  String? get ratioLabel => switch (this) {
        PatternId.frame185 => '1.85:1',
        PatternId.frame239 => '2.39:1',
        PatternId.frame169 => '16:9',
        PatternId.frame43 => '4:3',
        _ => null,
      };

  /// A pure field: no words on it (full white and full black are for measuring).
  bool get plain => this == PatternId.white || this == PatternId.black;
}

/// The laptop's output to the projector: its mode in pixels, where it was read.
class ProjectorMode {
  const ProjectorMode(this.width, this.height, {this.refreshHz, this.display, this.source = ModeSource.mpv});

  /// Not known (mpv without a window, no display found): the patterns are made at 1920 x 1080.
  const ProjectorMode.unknown()
      : width = 1920,
        height = 1080,
        refreshHz = null,
        display = null,
        source = ModeSource.unknown;

  final int width;
  final int height;

  /// The display's refresh rate (Hz), when known.
  final double? refreshHz;

  /// The display's number (mpv's --screen), when known.
  final int? display;
  final ModeSource source;

  bool get known => source != ModeSource.unknown;

  /// "1920 x 1080 at 60 Hz" (the refresh rate rounded as Windows shows it: 59.94 -> 59.94, 60 -> 60).
  String get label {
    final hz = refreshHz;
    final rate = hz == null ? '' : ' at ${_hz(hz)} Hz';
    return '$width x $height$rate';
  }

  static String _hz(double hz) {
    final r = (hz * 100).round() / 100;
    return r == r.roundToDouble() ? r.toStringAsFixed(0) : '$r';
  }

  @override
  bool operator ==(Object other) =>
      other is ProjectorMode &&
      other.width == width &&
      other.height == height &&
      other.refreshHz == refreshHz &&
      other.display == display &&
      other.source == source;

  @override
  int get hashCode => Object.hash(width, height, refreshHz, display, source);

  @override
  String toString() => 'ProjectorMode($label, display $display, ${source.name})';
}

/// Where the projector's mode was read: mpv's own window (display-width / display-height), Windows'
/// display list (the show's projector display), or not known.
enum ModeSource { mpv, windows, unknown }

/// One shape of a pattern, in pixels of the output (0, 0 = the top left pixel).
sealed class PatternShape {
  const PatternShape();
}

/// A filled rectangle of whole pixels: columns [x] .. [x] + [w] - 1, rows [y] .. [y] + [h] - 1.
/// Straight lines are thin rectangles, so their pixels are exact.
class FillRect extends PatternShape {
  const FillRect(this.x, this.y, this.w, this.h, this.color, {this.role = ''});

  final int x, y, w, h;

  /// 0xRRGGBB.
  final int color;

  /// What it is, for the tests ("grid_v", "border", "frame", "safe_action" ...).
  final String role;

  int get right => x + w; // exclusive
  int get bottom => y + h; // exclusive

  @override
  String toString() => 'FillRect($role $x,$y ${w}x$h #${color.toRadixString(16).padLeft(6, '0')})';
}

/// A circle's outline, centred on ([cx], [cy]) (pixel centres are at .5), [r] to the line's middle.
class Ring extends PatternShape {
  const Ring(this.cx, this.cy, this.r, this.thickness, this.color, {this.role = ''});

  final double cx, cy, r, thickness;
  final int color;
  final String role;
}

/// A straight line from ([x0], [y0]) to ([x1], [y1]) of [thickness] pixels (diagonals).
class Line extends PatternShape {
  const Line(this.x0, this.y0, this.x1, this.y1, this.thickness, this.color, {this.role = ''});

  final double x0, y0, x1, y1, thickness;
  final int color;
  final String role;
}

/// A Siemens star of [spokes] black and white sectors (focus), radius [r], on ([cx], [cy]).
class Star extends PatternShape {
  const Star(this.cx, this.cy, this.r, {this.spokes = 72});

  final double cx, cy, r;
  final int spokes;
}

/// A patch of fine lines or a checkerboard (focus): [period] pixels on, [period] off.
class Stripes extends PatternShape {
  const Stripes(this.x, this.y, this.w, this.h, this.kind, this.period);

  final int x, y, w, h;
  final StripeKind kind;
  final int period;
}

enum StripeKind { horizontal, vertical, checker }

/// A horizontal grey ramp: column [x] + i has the level round(255 * i / ([w] - 1)), from black to
/// white.
class Ramp extends PatternShape {
  const Ramp(this.x, this.y, this.w, this.h);

  final int x, y, w, h;
}

/// Words on the pattern: centred on [cx] (or starting at it), their line's top at [top], [size]
/// pixels high, on a box of [background] (null: none).
class Label extends PatternShape {
  const Label(this.text, this.cx, this.top, this.size, this.color, {this.background, this.center = true, this.role = ''});

  final String text;
  final double cx, top, size;
  final int color;
  final int? background;
  final bool center;
  final String role;
}

/// What the pattern says about itself: its name and the output mode (P11g: "the laptop's output
/// resolution named on the pattern"), in the operator's language (the app gives them).
class PatternWords {
  const PatternWords(
      {required this.title,
      required this.mode,
      this.actionSafe = 'ACTION SAFE 93% (OUTER LINE)',
      this.titleSafe = 'TITLE SAFE 90% (INNER LINE)'});

  /// The pattern's name ("GRID").
  final String title;

  /// "1920 x 1080 at 60 Hz · display 2".
  final String mode;
  final String actionSafe;
  final String titleSafe;
}

/// A pattern to draw: the background and the shapes, in drawing order.
class TestPattern {
  const TestPattern(this.id, this.width, this.height, this.background, this.shapes);

  final PatternId id;
  final int width;
  final int height;
  final int background;
  final List<PatternShape> shapes;

  Iterable<FillRect> rects(String role) => shapes.whereType<FillRect>().where((r) => r.role == role);
}

// The levels used on the patterns (full-range RGB: the laptop sends 0-255).
const _white = 0xFFFFFF;
const _black = 0x000000;
int grey(int v) => (v << 16) | (v << 8) | v;

/// The colour bars (75 % and 100 %): white, yellow, cyan, green, magenta, red, blue, black.
List<int> barColors(int level) {
  final l = level;
  return [
    (l << 16) | (l << 8) | l,
    (l << 16) | (l << 8),
    (l << 8) | l,
    l << 8,
    (l << 16) | l,
    l << 16,
    l,
    0,
  ];
}

/// The near-black levels of the levels pattern (8-bit codes on a black field) and the near-white
/// ones (on a white field). 16 and 235 are video range's black and white: when the projector
/// expects video range, every patch below 16 disappears into the black (and above 235 into the
/// white).
const blackSteps = [1, 2, 3, 4, 6, 8, 10, 12, 16, 20];
const whiteSteps = [254, 253, 252, 251, 249, 247, 245, 240, 235, 230];

/// The grey steps of the ramp pattern: 0 %, 10 % ... 100 %.
List<int> get rampSteps => [for (var i = 0; i <= 10; i++) (255 * i / 10).round()];

/// Action safe 93 % and title safe 90 % of a frame (EBU R 95: 3.5 % and 5 % in from each edge).
const actionSafe = 0.93;
const titleSafe = 0.90;

/// The line thickness: 1 pixel up to 1080 lines, 2 at 2160 (a 1-pixel line on a 4K projector is
/// hard to see from the booth), never 0.
int lineUnit(int height) => math.max(1, (height / 1080).round());

/// The frame of [ratio] inside a [w] x [h] output: the largest rectangle of that ratio, centred
/// (letterboxed or pillarboxed); whole pixels.
({int x, int y, int w, int h}) frameRect(int w, int h, double ratio) {
  if (w / h > ratio + 1e-9) {
    final fw = (h * ratio).round().clamp(1, w);
    return (x: (w - fw) ~/ 2, y: 0, w: fw, h: h);
  }
  final fh = (w / ratio).round().clamp(1, h);
  return (x: 0, y: (h - fh) ~/ 2, w: w, h: fh);
}

/// [r] shrunk to [share] of its width and height, centred (a safe area).
({int x, int y, int w, int h}) insetRect(({int x, int y, int w, int h}) r, double share) {
  final w = (r.w * share).round(), h = (r.h * share).round();
  return (x: r.x + (r.w - w) ~/ 2, y: r.y + (r.h - h) ~/ 2, w: w, h: h);
}

/// The outline of [r], [t] pixels thick, inside it.
List<FillRect> outline(({int x, int y, int w, int h}) r, int t, int color, String role) => [
      FillRect(r.x, r.y, r.w, t, color, role: role),
      FillRect(r.x, r.y + r.h - t, r.w, t, color, role: role),
      FillRect(r.x, r.y + t, t, r.h - 2 * t, color, role: role),
      FillRect(r.x + r.w - t, r.y + t, t, r.h - 2 * t, color, role: role),
    ];

/// The centre of the output: the pixel column and row the centre lines go through (for an even
/// size the first of the two middle pixels' right one: 960 of 1920).
int centreOf(int size) => size ~/ 2;

/// The grid's spacing: an eighth of the height (135 px at 1080 lines), so the centre lines and
/// the lines around them are a square crosshatch whatever the width.
int gridSpacing(int height) => math.max(4, (height / 8).round());

/// Where the lines of a crosshatch go along a side of [size] pixels: the centre and every [step]
/// from it to both sides, the edges excluded (the border draws them).
List<int> gridPositions(int size, int step, int t) {
  final c = centreOf(size);
  final out = <int>[c];
  for (var k = 1;; k++) {
    final a = c - k * step, b = c + k * step;
    var any = false;
    if (a - t ~/ 2 > t) {
      out.insert(0, a);
      any = true;
    }
    if (b - t ~/ 2 + t < size - t) {
      out.add(b);
      any = true;
    }
    if (!any) break;
  }
  return out;
}

/// The size of the words on a pattern: a 36th of the height (30 px at 1080 lines), at least 14.
double wordSize(int height) => math.max(14, height / 36);

/// The pattern [id] at [w] x [h] with [words].
TestPattern makePattern(PatternId id, int w, int h, PatternWords words) {
  if (w < 64 || h < 64) throw ArgumentError('pattern size ${w}x$h is too small');
  final t = lineUnit(h);
  final size = wordSize(h);
  final cx = centreOf(w), cy = centreOf(h);
  final shapes = <PatternShape>[];
  // The pattern's name and the mode, in a box (two lines).
  void label(double centreX, double top, {int color = _white, int? background = _black}) {
    shapes
      ..add(Label(words.title, centreX, top, size, color, background: background, role: 'title'))
      ..add(Label(words.mode, centreX, top + size * 1.25, size * 0.8, color, background: background, role: 'mode'));
  }

  // A vertical and a horizontal line through pixel column x / row y, t thick.
  FillRect vline(int x, String role, {int color = _white, int th = 0, int y0 = 0, int? y1}) {
    final k = th == 0 ? t : th;
    return FillRect(x - k ~/ 2, y0, k, (y1 ?? h) - y0, color, role: role);
  }

  FillRect hline(int y, String role, {int color = _white, int th = 0, int x0 = 0, int? x1}) {
    final k = th == 0 ? t : th;
    return FillRect(x0, y - k ~/ 2, (x1 ?? w) - x0, k, color, role: role);
  }

  final full = (x: 0, y: 0, w: w, h: h);
  switch (id) {
    case PatternId.grid:
      final s = gridSpacing(h);
      for (final x in gridPositions(w, s, t)) {
        if (x != cx) shapes.add(vline(x, 'grid_v'));
      }
      for (final y in gridPositions(h, s, t)) {
        if (y != cy) shapes.add(hline(y, 'grid_h'));
      }
      // The centre cross, three lines thick, and the border on the edge pixels.
      shapes
        ..add(vline(cx, 'centre_v', th: 3 * t))
        ..add(hline(cy, 'centre_h', th: 3 * t))
        ..addAll(outline(full, t, _white, 'border'));
      label(cx.toDouble(), cy + s / 2 - size);
    case PatternId.circles:
      // The diagonals first (corner to corner: they cross at the centre on a square-pixel output;
      // keystone bends them), then the circles: one of 90 % of the height in the middle (round, not
      // oval, when the aspect is right) and one in each corner touching both edges.
      shapes
        ..add(Line(0, 0, w.toDouble(), h.toDouble(), t.toDouble(), grey(128), role: 'diagonal'))
        ..add(Line(w.toDouble(), 0, 0, h.toDouble(), t.toDouble(), grey(128), role: 'diagonal'))
        ..add(Ring(cx.toDouble(), cy.toDouble(), h * 0.45, 2.0 * t, _white, role: 'centre_circle'));
      final r = (h / 9).roundToDouble();
      for (final (x, y) in [(r, r), (w - r, r), (r, h - r), (w - r, h - r)]) {
        shapes.add(Ring(x, y, r - t, 2.0 * t, _white, role: 'corner_circle'));
      }
      // The overscan marks: short lines 2.5 % and 5 % in from the middle of each edge.
      final len = (h / 20).round();
      for (final share in const [0.025, 0.05]) {
        final dx = (w * share).round(), dy = (h * share).round();
        shapes
          ..add(vline(dx, 'overscan', y0: cy - len ~/ 2, y1: cy - len ~/ 2 + len))
          ..add(vline(w - 1 - dx, 'overscan', y0: cy - len ~/ 2, y1: cy - len ~/ 2 + len))
          ..add(hline(dy, 'overscan', x0: cx - len ~/ 2, x1: cx - len ~/ 2 + len))
          ..add(hline(h - 1 - dy, 'overscan', x0: cx - len ~/ 2, x1: cx - len ~/ 2 + len));
      }
      final arm = (h / 20).round();
      shapes
        ..add(vline(cx, 'centre_v', y0: cy - arm, y1: cy + arm + 1))
        ..add(hline(cy, 'centre_h', x0: cx - arm, x1: cx + arm + 1))
        ..addAll(outline(full, t, _white, 'border'));
      label(cx.toDouble(), cy + h * 0.12);
    case PatternId.frame185 || PatternId.frame239 || PatternId.frame169 || PatternId.frame43:
      final f = frameRect(w, h, id.ratio!);
      final act = insetRect(f, actionSafe), tit = insetRect(f, titleSafe);
      final arm = (h / 20).round();
      shapes
        ..add(FillRect(f.x, f.y, f.w, f.h, grey(32), role: 'frame_area'))
        ..addAll(outline(act, t, grey(160), 'safe_action'))
        ..addAll(outline(tit, t, grey(110), 'safe_title'))
        ..addAll(outline(f, 2 * t, _white, 'frame'))
        ..add(vline(cx, 'centre_v', y0: cy - arm, y1: cy + arm + 1))
        ..add(hline(cy, 'centre_h', x0: cx - arm, x1: cx + arm + 1))
        ..add(Label(id.ratioLabel!, tit.x + size * 0.8, tit.y + size * 0.8, size * 1.6, _white, center: false, role: 'ratio'))
        // Both safe areas named inside the inner line, bottom left (between the two lines there is no room).
        ..add(Label(words.actionSafe, tit.x + size * 0.8, tit.y + tit.h - size * 2.0, size * 0.6, grey(160), center: false, role: 'safe_action_label'))
        ..add(Label(words.titleSafe, tit.x + size * 0.8, tit.y + tit.h - size * 1.2, size * 0.6, grey(110), center: false, role: 'safe_title_label'))
        ..add(Label('${f.w} x ${f.h}', cx.toDouble(), cy + arm + size * 0.5, size * 0.8, _white, role: 'frame_size'));
      label(cx.toDouble(), cy + arm + size * 2, background: grey(32));
    case PatternId.focus:
      // Siemens stars in the middle and the four corners (focus is rarely even across a screen),
      // fine lines of one and two pixels and a one-pixel checkerboard around the middle one.
      final rc = h / 6, rs = h / 12;
      shapes.add(Star(w / 2, h / 2, rc));
      final m = rs + h / 30;
      for (final (x, y) in [(m, m), (w - m, m), (m, h - m), (w - m, h - m)]) {
        shapes.add(Star(x, y, rs));
      }
      final p = (h / 10).round(), gap = (rc + h / 30).round();
      shapes
        ..add(Stripes(cx - gap - p, cy - p - p ~/ 4, p, p, StripeKind.vertical, t))
        ..add(Stripes(cx + gap, cy - p - p ~/ 4, p, p, StripeKind.horizontal, t))
        ..add(Stripes(cx - gap - p, cy + p ~/ 4, p, p, StripeKind.checker, t))
        ..add(Stripes(cx + gap, cy + p ~/ 4, p, p, StripeKind.vertical, 2 * t))
        ..addAll(outline(full, t, _white, 'border'));
      label(cx.toDouble(), h / 2 + rc + size * 0.6);
    case PatternId.bars:
      final top = (h * 2 / 3).round();
      final c75 = barColors(191), c100 = barColors(255);
      for (var i = 0; i < 8; i++) {
        final x0 = (i * w / 8).round(), x1 = ((i + 1) * w / 8).round();
        shapes
          ..add(FillRect(x0, 0, x1 - x0, top, c75[i], role: 'bar75'))
          ..add(FillRect(x0, top, x1 - x0, h - top, c100[i], role: 'bar100'));
      }
      label(cx.toDouble(), top - size * 1.4);
    case PatternId.ramp:
      final half = h ~/ 2;
      shapes.add(Ramp(0, 0, w, half));
      final steps = rampSteps;
      for (var i = 0; i < steps.length; i++) {
        final x0 = (i * w / steps.length).round(), x1 = ((i + 1) * w / steps.length).round();
        shapes
          ..add(FillRect(x0, half, x1 - x0, h - half, grey(steps[i]), role: 'step'))
          ..add(Label('${i * 10}%', (x0 + x1) / 2, h - size * 2.2, size * 0.8, steps[i] < 128 ? grey(200) : grey(40), role: 'step_label'));
      }
      label(cx.toDouble(), half + size * 0.8);
    case PatternId.levels:
      // PLUGE style, for a full-range output: near-black patches on black (the projector's
      // brightness: 2 and up just visible, 1 hardly), near-white patches on white (its contrast:
      // 254 just visible against 255).
      final half = h ~/ 2;
      shapes
        ..add(FillRect(0, 0, w, half, _black, role: 'black_field'))
        ..add(FillRect(0, half, w, h - half, _white, role: 'white_field'));
      final n = blackSteps.length;
      final pw = (w / (n + 1)).round(), ph = (half * 0.5).round();
      for (var i = 0; i < n; i++) {
        final x = ((i + 0.5) * w / n - pw / 2).round().clamp(0, w - pw);
        shapes
          ..add(FillRect(x, (half - ph) ~/ 2, pw, ph, grey(blackSteps[i]), role: 'black_step'))
          ..add(Label('${blackSteps[i]}', x + pw / 2, (half + ph) / 2 + size * 0.3, size * 0.7, grey(128), role: 'black_step_label'))
          ..add(FillRect(x, half + (half - ph) ~/ 2, pw, ph, grey(whiteSteps[i]), role: 'white_step'))
          ..add(Label('${whiteSteps[i]}', x + pw / 2, half + (half + ph) / 2 + size * 0.3, size * 0.7, grey(128), role: 'white_step_label'));
      }
      label(cx.toDouble(), half - size * 2.7, color: grey(128), background: null);
    case PatternId.white:
      return TestPattern(id, w, h, _white, const []);
    case PatternId.black:
      return TestPattern(id, w, h, _black, const []);
  }
  return TestPattern(id, w, h, _black, List.unmodifiable(shapes));
}
