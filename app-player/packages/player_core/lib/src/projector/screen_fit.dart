// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.45.0 (P12n, our choice of 2026-10-18: "the venue applies its screen shape"; the design notes of the player
/// "Version 0.45.0 (P12n)"): the venue's `screen.ratio`, `screen.masking`, `screen.scope_mode` and
/// `projector.aspect` decide where the picture goes on the projector, through mpv's video options:
///
/// - **the screen's area**: the largest rectangle of the screen's shape (`screen.ratio`; a masking of its own
///   shape narrows it, `screen.masking`) on the projector's picture (`projector.aspect`, else the shape of the
///   laptop's projector output), as the laptop's picture lands on it (shown whole and unstretched, the
///   projectors' "normal" or "auto"): mpv's `video-margin-ratio-*` keep every picture inside it (the films, the
///   slides, the holding picture; the test patterns use the whole picture, as they set up the projector itself);
/// - **inside it each picture keeps its shape**: a film narrower than the screen is pillarboxed (constant
///   height), a wider one letterboxed (`scope_mode` "letterbox", the default) or cropped at the sides to the
///   screen's height (`scope_mode` "crop": mpv's `video-crop`, so nothing spills over the edges).
///
/// The venue file keeps its free text (old files open as before): known words are mapped (`flat` = 1.85, `scope` =
/// 2.39, `16:9`, `1.85:1`, `constant height` = crop, ...), an unknown one is not applied and named in a warning.
/// `projector.resolution` and `projector.colour_mode` stay notes (no standard control); `projector.input` goes to
/// the projector by PJLink ([venueInputCode]). Pure Dart.
library;

import '../msg.dart';
import '../venue/venue.dart';

/// How the masking frames the screen.
enum MaskingKind {
  /// No masking: the screen's own edges.
  none('none'),

  /// Fixed masking at the screen's shape (or at its own shape: [ScreenFit.maskRatio]).
  fixed('fixed'),

  /// Masking moved to each film's shape (top and bottom, or the sides): the player still keeps every picture
  /// inside the screen; the masking covers the bars.
  variable('variable');

  const MaskingKind(this.json);
  final String json;
}

/// How a picture wider than the screen's area is shown.
enum ScopeMode {
  /// The whole picture, black above and below (constant width).
  letterbox('letterbox'),

  /// The screen's height filled, the sides cut (constant height).
  crop('crop');

  const ScopeMode(this.json);
  final String json;
}

/// The screen shapes the venue editor offers (`screen.ratio`), as written.
const screenRatioChoices = ['1.85', '2.39', '1.78', '1.90', '1.66', '2.00', '1.33'];

/// The projector picture shapes the venue editor offers (`projector.aspect`).
const projectorAspectChoices = ['16:9', '16:10', '17:9', '4:3'];

/// [s] as a picture shape (width / height, 1.0..3.0): a number ("1.85", "1.85:1", "2,39"), a ratio ("16:9",
/// "4x3"), or a known word (flat 1.85, scope / cinemascope / anamorphic 2.39, hd / tv 1.78, dci / full container
/// 1.90, academy 1.375, wuxga 1.6); null when none is found.
double? shapeOf(String? s) {
  final t = (s ?? '').trim().toLowerCase().replaceAll(',', '.');
  if (t.isEmpty) return null;
  final ratio = RegExp(r'(\d{1,2})\s*[:x/]\s*(\d{1,2})(?![\d.])').firstMatch(t);
  if (ratio != null) {
    final a = int.parse(ratio[1]!), b = int.parse(ratio[2]!);
    // "1.85:1" is a number: only a:b of whole numbers with b > 1 (16:9, 4:3, 17:9) is a ratio
    if (b > 1 && !t.contains('.')) return _inRange(a / b);
  }
  final num = RegExp(r'(\d(?:\.\d+)?)(?:\s*:\s*1)?(?![\d])').firstMatch(t);
  if (num != null) {
    final v = double.tryParse(num[1]!);
    if (v != null && v >= 1) return _inRange(v);
  }
  for (final (re, v) in _shapeWords) {
    if (RegExp(re).hasMatch(t)) return v;
  }
  return null;
}

const _shapeWords = [
  (r'\bflat\b', 1.85),
  (r'scope|anamorphic', 2.39),
  (r'\bhd\b|hdtv|\btv\b|widescreen', 16 / 9),
  (r'\bdci\b|full container', 1.90),
  (r'academy', 1.375),
  (r'wuxga|wxga', 1.6),
];

double? _inRange(double v) => v >= 1.0 && v <= 3.0 ? v : null;

/// [v] as the editor and the lines write it: "1.85", "2.39", "1.78".
String shapeText(double v) => v.toStringAsFixed(2);

/// The masking's words: none / fixed / variable, or a shape (fixed masking at that shape).
({MaskingKind? kind, double? shape}) maskingOf(String? s) {
  final t = (s ?? '').trim().toLowerCase();
  if (t.isEmpty) return (kind: null, shape: null);
  if (RegExp(r'^(none|no|open|without|-)$|no masking|unmasked').hasMatch(t)) return (kind: MaskingKind.none, shape: null);
  if (RegExp(r'variable|adjust|mov|motori|manual|top|bottom|side').hasMatch(t)) return (kind: MaskingKind.variable, shape: null);
  final shape = shapeOf(t);
  if (shape != null) return (kind: MaskingKind.fixed, shape: shape);
  if (RegExp(r'fixed|static').hasMatch(t)) return (kind: MaskingKind.fixed, shape: null);
  return (kind: null, shape: null);
}

/// The scope mode's words: letterbox (constant width, keep, fit) or crop (constant height, fill, zoom).
ScopeMode? scopeModeOf(String? s) {
  final t = (s ?? '').trim().toLowerCase().replaceAll(RegExp(r'[_-]'), ' ');
  if (t.isEmpty) return null;
  if (RegExp(r'letter|constant width|\bcw\b|keep|fit|pillar').hasMatch(t)) return ScopeMode.letterbox;
  if (RegExp(r'crop|constant height|\bch\b|fill|zoom|cut').hasMatch(t)) return ScopeMode.crop;
  return null;
}

/// The projector picture's words: a shape, or empty / auto / native / normal (= the laptop's output).
({double? shape, bool known}) projectorAspectOf(String? s) {
  final t = (s ?? '').trim().toLowerCase();
  if (t.isEmpty || RegExp(r'^(auto|native|normal|same|default)$').hasMatch(t)) return (shape: null, known: true);
  final v = shapeOf(t);
  return (shape: v, known: v != null);
}

/// Where the pictures go on the projector's window: the margins (fractions of the window's width and height on
/// each side, as mpv's `video-margin-ratio-*`) and the area's shape.
class FitArea {
  const FitArea({this.left = 0, this.right = 0, this.top = 0, this.bottom = 0, required this.aspect});

  final double left, right, top, bottom;

  /// The area's shape (width / height).
  final double aspect;

  bool get full => left == 0 && right == 0 && top == 0 && bottom == 0;

  @override
  bool operator ==(Object other) =>
      other is FitArea && other.left == left && other.right == right && other.top == top && other.bottom == bottom && other.aspect == aspect;

  @override
  int get hashCode => Object.hash(left, right, top, bottom, aspect);

  @override
  String toString() => 'FitArea(l $left, r $right, t $top, b $bottom, ${aspect.toStringAsFixed(3)})';
}

/// The venue's screen as the player applies it (see the library comment).
class ScreenFit {
  const ScreenFit({
    this.ratio,
    this.masking,
    this.maskRatio,
    this.scopeMode = ScopeMode.letterbox,
    this.projectorAspect,
    this.problems = const [],
    this.raw = const {},
  });

  /// The venue's screen fit; none without a venue.
  factory ScreenFit.of(Venue? v) => v == null ? none : ScreenFit.fromTexts((k) => v.at(k));

  /// From the venue keys' values ([fields]) as [value] gives them (the venue editor's typed text).
  factory ScreenFit.fromTexts(Object? Function(String key) value) {
    String? text(String k) {
      final x = value(k);
      return x is String && x.trim().isNotEmpty ? x.trim() : null;
    }

    final raw = <String, String>{for (final k in fields) k: ?text(k)};
    final problems = <Msg>[];
    void unknown(String field, String value, String allowed) => problems.add(Msg('fit.unknown',
        '$field: "$value" is not understood: it is not applied (a note only). Use $allowed', {'field': field, 'value': value, 'allowed': allowed}));
    final r = raw['screen.ratio'];
    final ratio = shapeOf(r);
    if (r != null && ratio == null) unknown('screen.ratio', r, 'a shape such as 1.85, 2.39, 16:9, flat or scope');
    final m = raw['screen.masking'];
    final mask = maskingOf(m);
    if (m != null && mask.kind == null) unknown('screen.masking', m, 'none, fixed, variable or a shape such as 1.85');
    final sm = raw['screen.scope_mode'];
    final scope = scopeModeOf(sm);
    if (sm != null && scope == null) unknown('screen.scope_mode', sm, 'letterbox or crop');
    final pa = raw['projector.aspect'];
    final proj = projectorAspectOf(pa);
    if (pa != null && !proj.known) unknown('projector.aspect', pa, 'a shape such as 16:9, 16:10, 17:9, 4:3, or auto');
    return ScreenFit(
      ratio: ratio,
      masking: mask.kind,
      maskRatio: mask.shape,
      scopeMode: scope ?? ScopeMode.letterbox,
      projectorAspect: proj.shape,
      problems: problems,
      raw: raw,
    );
  }

  static const none = ScreenFit();

  /// The venue keys it reads.
  static const fields = ['screen.ratio', 'screen.masking', 'screen.scope_mode', 'projector.aspect'];

  /// The screen's shape; null = not set (the whole projector picture).
  final double? ratio;
  final MaskingKind? masking;

  /// Fixed masking at a shape of its own (narrower than the screen).
  final double? maskRatio;
  final ScopeMode scopeMode;

  /// The projector picture's shape; null = the laptop's output's.
  final double? projectorAspect;

  /// The words that are not applied (`fit.unknown`, each by its field).
  final List<Msg> problems;

  /// The venue's text of each field it sets.
  final Map<String, String> raw;

  /// Something changes the picture: a screen or masking shape, or crop.
  bool get applies => ratio != null || maskRatio != null || scopeMode == ScopeMode.crop;

  /// The venue sets any of the fields (a note or applied).
  bool get any => raw.isNotEmpty;

  /// The visible area on a window of shape [windowAspect] (the laptop's projector output; null = 16:9).
  FitArea area([double? windowAspect]) {
    final w = windowAspect ?? projectorAspect ?? 16 / 9;
    if (ratio == null && maskRatio == null) return FitArea(aspect: w);
    // In the projector picture's units: its height 1, its width p.
    final p = projectorAspect ?? w;
    (double, double) inside(double outerW, double outerH, double shape) =>
        shape >= outerW / outerH ? (outerW, outerW / shape) : (outerH * shape, outerH);
    var (vw, vh) = inside(p, 1, ratio ?? p);
    if (maskRatio != null) (vw, vh) = inside(vw, vh, maskRatio!);
    // the laptop's picture on the projector's: whole and unstretched, centred
    final (sw, sh) = inside(p, 1, w);
    final aw = vw < sw ? vw : sw, ah = vh < sh ? vh : sh;
    double side(double whole, double part) => _round((whole - part) / 2 / whole);
    final lr = side(sw, aw), tb = side(sh, ah);
    return FitArea(left: lr, right: lr, top: tb, bottom: tb, aspect: aw / ah);
  }

  /// mpv's `video-crop` for a picture of [width] x [height] pixels shown at [aspect] in [area]: the sides cut to the
  /// area's shape when crop is on and the picture is wider; '' = none.
  String cropFor({required int width, required int height, required double aspect, required FitArea area}) {
    if (scopeMode != ScopeMode.crop || width <= 0 || height <= 0 || aspect <= area.aspect * 1.005) return '';
    final cw = (width * area.aspect / aspect).round();
    if (cw >= width) return '';
    return '${cw}x$height+${(width - cw) ~/ 2}+0';
  }

  static double _round(double v) => v < 1e-4 ? 0 : (v * 10000).round() / 10000;

  @override
  bool operator ==(Object other) =>
      other is ScreenFit &&
      other.ratio == ratio &&
      other.masking == masking &&
      other.maskRatio == maskRatio &&
      other.scopeMode == scopeMode &&
      other.projectorAspect == projectorAspect;

  @override
  int get hashCode => Object.hash(ratio, masking, maskRatio, scopeMode, projectorAspect);
}

/// The PJLink input (two digits, `INST ?`'s codes) for the venue's `projector.input`: the two digits themselves
/// ("32"), or a name: HDMI / DIGITAL / DVI / DisplayPort n = 3n, RGB / VGA / Computer / PC n = 1n, VIDEO /
/// Composite / S-Video n = 2n, STORAGE / USB n = 4n, NETWORK / LAN / HDBaseT n = 5n (n = 1 when absent). Most
/// projectors number their inputs so; some (Epson) count HDMI from 32: write the two digits the Projector panel
/// lists then. Null = not understood (a note only).
String? venueInputCode(String? s) {
  final t = (s ?? '').trim().toLowerCase();
  if (t.isEmpty) return null;
  if (RegExp(r'^[1-5][1-9]$').hasMatch(t)) return t;
  final m = RegExp(r'^([a-z][a-z -]*?)\s*-?\s*([1-9])?$').firstMatch(t);
  if (m == null) return null;
  final word = m[1]!.trim();
  final n = m[2] ?? '1';
  final type = switch (word) {
    'hdmi' || 'digital' || 'dvi' || 'dvi-d' || 'displayport' || 'dp' || 'sdi' => 3,
    'rgb' || 'vga' || 'computer' || 'pc' || 'd-sub' || 'component' => 1,
    'video' || 'composite' || 's-video' || 'svideo' => 2,
    'storage' || 'usb' || 'usb display' || 'media player' => 4,
    'network' || 'lan' || 'hdbaset' || 'hd base t' || 'ethernet' => 5,
    _ => null,
  };
  return type == null ? null : '$type$n';
}

/// What the venue's screen does with the pictures, in words ([area] on the laptop's projector output): the pre-show
/// check, the venue editor.
Msg screenFitMsg(ScreenFit fit, FitArea area) {
  String pc(double f) => '${(f * 100).toStringAsFixed(f * 100 < 10 ? 1 : 0)} %';
  final args = <String, Object?>{
    'ratio': fit.ratio == null ? null : shapeText(fit.ratio!),
    'masking': fit.masking?.json,
    'mask': fit.maskRatio == null ? null : shapeText(fit.maskRatio!),
    'scope': fit.scopeMode.json,
    'projector': fit.projectorAspect == null ? null : projectorAspectChoiceText(fit.projectorAspect!),
    'lr': area.left == 0 ? null : pc(area.left),
    'tb': area.top == 0 ? null : pc(area.top),
    'aspect': shapeText(area.aspect),
  };
  if (!fit.applies) {
    return Msg('fit.none', 'the whole projector picture is used (no screen shape set)${fit.masking != null ? '; masking ${fit.masking!.json}' : ''}',
        args);
  }
  final where = [
    if (args['tb'] != null) '${args['tb']} at the top and bottom',
    if (args['lr'] != null) '${args['lr']} at each side',
  ];
  return Msg(
      'fit.applied',
      'the screen ${args['ratio'] ?? args['mask']}${fit.maskRatio != null && fit.ratio != null ? ' masked to ${args['mask']}' : ''}'
          '${fit.masking != null && fit.maskRatio == null ? ' (masking ${fit.masking!.json})' : ''}'
          '${fit.projectorAspect != null ? ' on the ${args['projector']} projector picture' : ''}: '
          'every picture inside it (${where.isEmpty ? 'the whole picture' : 'black ${where.join(', ')}'}); narrower films pillarboxed, '
          '${fit.scopeMode == ScopeMode.crop ? 'wider ones cropped at the sides' : 'wider ones letterboxed'}',
      args);
}

/// "16:10" for a projector shape the editor lists, else its number.
String projectorAspectChoiceText(double v) {
  for (final c in projectorAspectChoices) {
    if ((shapeOf(c)! - v).abs() < 0.005) return c;
  }
  return shapeText(v);
}
