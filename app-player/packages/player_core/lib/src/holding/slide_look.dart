// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The festival's look on the slides the player makes itself (0.44.0, P12m; the design notes of the player
/// "Version 0.44.0 (P12m)"): a logo, colours and a background picture for the holding slide and the
/// intermission slide, set in the show file (`slide_look`) or in the venue file (`slide_look`; the
/// show's own keys win, key by key, [VenueOverlay]). Nothing set = the slides as before, pixel for
/// pixel. The text stays readable on any background: a text colour too close to the background is
/// replaced by white or black, and a background picture lies under a scrim of the background colour,
/// made stronger when the picture's brightest (or darkest) parts would still take the text's
/// contrast below 4.5:1 (WCAG AA).
///
/// The pictures are decoded by ffmpeg into raw RGBA ([SlidePictureLoader]), as the next film's cover
/// (P12f), so the slide is still drawn in Dart's own memory.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'holding_slide.dart' show SlideCover;
import 'soft_slide.dart' show SlideColors;

/// A picture for a slide as raw RGBA pixels (a logo, a background): the cover's type (P12f).
typedef SlidePicture = SlideCover;

/// The show file's (and the venue file's) `slide_look`: every key optional, absent = the player's own.
class SlideLook {
  const SlideLook({
    this.logo,
    this.backgroundPicture,
    this.background,
    this.backgroundBottom,
    this.text,
    this.secondaryText,
    this.accent,
    this.scrim,
    this.extra = const {},
  });

  /// A picture (PNG with its transparency, or JPG) at the top left, a path as the file writes it.
  final String? logo;

  /// A picture filling the slide (cropped to fit), under a scrim of the background colour.
  final String? backgroundPicture;

  /// The background colour (0xRRGGBB): the gradient's top; [backgroundBottom] its bottom (absent: the
  /// background colour darkened by half, a light one by 15 %).
  final int? background;
  final int? backgroundBottom;

  /// The text's colour and the smaller lines' (absent: made from the text colour).
  final int? text;
  final int? secondaryText;

  /// The rules under the title and above the phones line.
  final int? accent;

  /// How much of the background colour lies over a background picture, 0..90 % (absent: 60 %); made
  /// stronger when the text would not be readable.
  final int? scrim;
  final Map<String, Object?> extra;

  static const defaultScrim = 60;

  /// The keys in the file's order.
  static const keys = ['logo', 'background_picture', 'background', 'background_bottom', 'text', 'secondary_text', 'accent', 'scrim'];

  /// The keys holding a path (relative to the show file's, or the venue library's, folder).
  static const pathKeys = {'logo', 'background_picture'};

  /// The keys holding a colour.
  static const colourKeys = {'background', 'background_bottom', 'text', 'secondary_text', 'accent'};

  bool get isEmpty =>
      logo == null &&
      backgroundPicture == null &&
      background == null &&
      backgroundBottom == null &&
      text == null &&
      secondaryText == null &&
      accent == null &&
      scrim == null;

  /// Any colour set (the player's own colours otherwise).
  bool get hasColours => background != null || backgroundBottom != null || text != null || secondaryText != null || accent != null;

  Map<String, Object?> toJson() => {
        ...extra,
        if (logo != null) 'logo': logo,
        if (backgroundPicture != null) 'background_picture': backgroundPicture,
        if (background != null) 'background': colourText(background!),
        if (backgroundBottom != null) 'background_bottom': colourText(backgroundBottom!),
        if (text != null) 'text': colourText(text!),
        if (secondaryText != null) 'secondary_text': colourText(secondaryText!),
        if (accent != null) 'accent': colourText(accent!),
        if (scrim != null) 'scrim': scrim,
      };

  /// The same look with its paths as the operating system finds them.
  SlideLook resolved(String Function(String path) resolve) => SlideLook(
        logo: logo == null ? null : resolve(logo!),
        backgroundPicture: backgroundPicture == null ? null : resolve(backgroundPicture!),
        background: background,
        backgroundBottom: backgroundBottom,
        text: text,
        secondaryText: secondaryText,
        accent: accent,
        scrim: scrim,
        extra: extra,
      );

  /// `#RRGGBB` (capitals).
  static String colourText(int c) => '#${(c & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  /// `#RRGGBB` or `RRGGBB` (any case) as 0xRRGGBB; null when it is not one.
  static int? parseColour(Object? v) {
    if (v is! String) return null;
    final m = RegExp(r'^#?([0-9A-Fa-f]{6})$').firstMatch(v.trim());
    return m == null ? null : int.parse(m.group(1)!, radix: 16);
  }

  /// The loader's rules ([at]: `slide_look`, the venue's the same); each problem names its field.
  static SlideLook? parse(Object? v, List<String> p, {String at = 'slide_look'}) {
    if (v == null) return null;
    if (v is! Map<String, Object?>) {
      p.add('$at: must be an object {"logo", "background_picture", "background", "text", "accent", "scrim", ...} or null');
      return null;
    }
    final before = p.length;
    String? path(String key) {
      final x = v[key];
      if (x == null) return null;
      if (x is! String || x.trim().isEmpty) {
        p.add('$at.$key: ${jsonEncode(x)} must be a picture\'s path (PNG or JPG) or null');
        return null;
      }
      return x;
    }

    int? colour(String key) {
      final x = v[key];
      if (x == null) return null;
      final c = parseColour(x);
      if (c == null) p.add('$at.$key: ${jsonEncode(x)} must be a colour "#RRGGBB" (for example "#0B3D2E") or null');
      return c;
    }

    final logo = path('logo'), pic = path('background_picture');
    final bg = colour('background'), bgb = colour('background_bottom'), tx = colour('text');
    final tx2 = colour('secondary_text'), ac = colour('accent');
    final s = v['scrim'];
    int? scrim;
    if (s != null) {
      if (s is! int || s < 0 || s > 90) {
        p.add('$at.scrim: ${jsonEncode(s)} must be a whole number 0..90 (per cent of the background colour over the picture)');
      } else {
        scrim = s;
      }
    }
    if (p.length != before) return null;
    final look = SlideLook(
      logo: logo,
      backgroundPicture: pic,
      background: bg,
      backgroundBottom: bgb,
      text: tx,
      secondaryText: tx2,
      accent: ac,
      scrim: scrim,
      extra: {for (final e in v.entries) if (!keys.contains(e.key)) e.key: e.value},
    );
    return look.isEmpty && look.extra.isEmpty ? null : look;
  }

  @override
  bool operator ==(Object other) => other is SlideLook && jsonEncode(other.toJson()) == jsonEncode(toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

// ---- colours and contrast (WCAG 2) -------------------------------------------------------------------

double _channel(int c) {
  final s = (c & 0xFF) / 255;
  return s <= 0.03928 ? s / 12.92 : math.pow((s + 0.055) / 1.055, 2.4).toDouble();
}

/// The relative luminance of 0xRRGGBB, 0 (black) .. 1 (white).
double rgbLuminance(int rgb) => 0.2126 * _channel(rgb >> 16) + 0.7152 * _channel(rgb >> 8) + 0.0722 * _channel(rgb);

/// The contrast ratio of two colours, 1..21 (4.5 = WCAG AA for text).
double rgbContrast(int a, int b) {
  final la = rgbLuminance(a), lb = rgbLuminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// [a] towards [b] by [t] (0 = a, 1 = b), channel by channel.
int mixColour(int a, int b, double t) {
  int ch(int s) => (((a >> s) & 0xFF) + (((b >> s) & 0xFF) - ((a >> s) & 0xFF)) * t).round().clamp(0, 255);
  return (ch(16) << 16) | (ch(8) << 8) | ch(0);
}

/// How the slide is drawn: its colours, its pictures and the scrim, the player's own when nothing is set
/// ([SlideStyle.standard]: the slides of 0.43.0, pixel for pixel).
class SlideStyle {
  const SlideStyle({
    required this.top,
    required this.bottom,
    required this.text,
    required this.dim,
    required this.highlight,
    required this.line,
    this.logo,
    this.background,
    this.scrim = 0,
    this.textReplaced = false,
  });

  static const standard = SlideStyle(
    top: SlideColors.top,
    bottom: SlideColors.bottom,
    text: SlideColors.text,
    dim: SlideColors.dim,
    highlight: SlideColors.accent,
    line: SlideColors.line,
  );

  /// The contrast the text keeps (WCAG AA) and the smaller lines' (large text).
  static const minContrast = 4.5, minContrastSecondary = 3.0;

  /// The gradient (top to bottom); with a [background] picture the scrim's colours.
  final int top;
  final int bottom;
  final int text;
  final int dim;

  /// The next film's time, the film after an intermission.
  final int highlight;
  final int line;
  final SlidePicture? logo;
  final SlidePicture? background;

  /// The share of the gradient over the [background] picture, 0..1.
  final double scrim;

  /// The look's text colour was too close to the background: white or black instead.
  final bool textReplaced;

  bool get isStandard => identical(this, standard) || key == standard.key;

  /// What decides the picture (with the slide's own content).
  String get key => jsonEncode([top, bottom, text, dim, highlight, line, logo?.key, background?.key, (scrim * 100).round()]);

  Map<String, Object?> toLog() => {
        'background': SlideLook.colourText(top),
        'text': SlideLook.colourText(text),
        if (textReplaced) 'text_replaced': true,
        if (logo != null) 'logo': true,
        if (background != null) 'picture': true,
        if (background != null) 'scrim': (scrim * 100).round(),
      };

  /// The style of [look] with its pictures (loaded: [logo] and [background]; null = none or not found).
  factory SlideStyle.of(SlideLook? look, {SlidePicture? logo, SlidePicture? background}) {
    final colours = look != null && look.hasColours ? _coloursOf(look) : standard;
    if (logo == null && background == null) return colours;
    return SlideStyle(
      top: colours.top,
      bottom: colours.bottom,
      text: colours.text,
      dim: colours.dim,
      highlight: colours.highlight,
      line: colours.line,
      logo: logo,
      background: background,
      scrim: background == null ? 0 : scrimFor(background, colours, (look?.scrim ?? SlideLook.defaultScrim) / 100),
      textReplaced: colours.textReplaced,
    );
  }

  /// The colours of [look] (the player's own where it sets none), the text made readable.
  static SlideStyle _coloursOf(SlideLook look) {
    final top = look.background ?? SlideColors.top;
    // (a light background is darkened less: its gradient stays light, so dark words read on all of it)
    var bottom = look.backgroundBottom ??
        (look.background == null
            ? SlideColors.bottom
            : mixColour(look.background!, 0x000000, rgbLuminance(look.background!) > 0.18 ? 0.15 : 0.5));
    double worst(int c) => math.min(rgbContrast(c, top), rgbContrast(c, bottom));
    // The look's text colour; else white or black (one of them keeps 4.58:1 on any one colour); else the
    // gradient made gentler, step by step, until it is one colour.
    var text = look.text ?? SlideColors.text;
    var replaced = false;
    for (var step = 0; worst(text) < minContrast; step++) {
      final best = worst(0xFFFFFF) >= worst(0x000000) ? 0xFFFFFF : 0x000000;
      if (worst(best) >= minContrast) {
        text = best;
        replaced = true;
        break;
      }
      bottom = step >= 2 ? top : mixColour(bottom, top, 0.5);
    }
    final bgs = [top, bottom];
    double worstOn(int c, List<int> on) => on.map((b) => rgbContrast(c, b)).reduce(math.min);
    final mid = mixColour(top, bottom, 0.5);
    var dim = look.secondaryText ?? (look.text == null && !replaced && look.background == null ? SlideColors.dim : mixColour(text, mid, 0.3));
    if (worstOn(dim, bgs) < minContrastSecondary) dim = text;
    var highlight = text == SlideColors.text ? SlideColors.accent : text;
    if (worstOn(highlight, bgs) < minContrast) highlight = text;
    return SlideStyle(
      top: top,
      bottom: bottom,
      text: text,
      dim: dim,
      highlight: highlight,
      line: look.accent ?? SlideColors.line,
      textReplaced: replaced,
    );
  }

  /// The scrim over [picture]: [want] or more, so that the text keeps [minContrast] on the picture's
  /// brightest 5 % (light text) or darkest 5 % (dark text) under the gradient's either end.
  static double scrimFor(SlidePicture picture, SlideStyle s, double want) {
    final px = picture.width * picture.height;
    if (px == 0 || picture.rgba.length < px * 4) return want;
    // Every 4th pixel of every 4th row is enough to know the picture's extremes.
    final samples = <(double, int)>[];
    for (var y = 0; y < picture.height; y += 4) {
      for (var x = 0; x < picture.width; x += 4) {
        final i = (y * picture.width + x) * 4;
        final c = (picture.rgba[i] << 16) | (picture.rgba[i + 1] << 8) | picture.rgba[i + 2];
        samples.add((rgbLuminance(c), c));
      }
    }
    samples.sort((a, b) => a.$1.compareTo(b.$1));
    final lightText = rgbLuminance(s.text) > rgbLuminance(mixColour(s.top, s.bottom, 0.5));
    final at = lightText ? (samples.length * 0.95).floor().clamp(0, samples.length - 1) : (samples.length * 0.05).floor();
    final worstPixel = samples[at].$2;
    var a = want.clamp(0.0, 1.0);
    bool ok(double a) => [s.top, s.bottom].every((g) => rgbContrast(s.text, mixColour(worstPixel, g, a)) >= minContrast);
    while (a < 1.0 && !ok(a)) {
      a = math.min(1.0, a + 0.05);
    }
    return a;
  }
}

// ---- the pictures --------------------------------------------------------------------------------

/// Decodes a look's pictures with ffmpeg into raw RGBA (kept in [dir], made once per picture, size and
/// file date): the background filling the slide (cropped), the logo fitted into its box at the left.
class SlidePictureLoader {
  SlidePictureLoader({required this.dir, required this.ffmpeg, this.timeout = const Duration(seconds: 20)});

  final String dir;

  /// ffmpeg's path (null: no pictures).
  final String? Function() ffmpeg;
  final Duration timeout;

  /// What failed last per path (for the alarm and the log).
  final failed = <String, String>{};

  /// The picture at [path] as [w] x [h] RGBA: [fill] = cropped to fill (a background), else fitted
  /// into the box, at its left and centred in height, transparent around it (a logo). Null when the
  /// file is not there or cannot be read ([failed] says why).
  Future<SlidePicture?> load(String path, int w, int h, {required bool fill}) async {
    final f = File(path);
    if (!f.existsSync()) {
      failed[path] = 'not found';
      return null;
    }
    final ff = ffmpeg();
    if (ff == null) {
      failed[path] = 'no ffmpeg on this laptop';
      return null;
    }
    final st = f.statSync();
    final key = sha256.convert(utf8.encode(jsonEncode([path, st.size, st.modified.millisecondsSinceEpoch, w, h, fill]))).toString();
    final out = '$dir${Platform.pathSeparator}look-${key.substring(0, 16)}.rgba';
    try {
      if (!File(out).existsSync() || File(out).lengthSync() != w * h * 4) {
        await Directory(dir).create(recursive: true);
        final vf = fill
            ? 'scale=$w:$h:force_original_aspect_ratio=increase,crop=$w:$h,format=rgba'
            : 'scale=$w:$h:force_original_aspect_ratio=decrease,format=rgba,pad=$w:$h:0:(oh-ih)/2:color=black@0';
        final tmp = '$out.tmp';
        final p = await Process.start(ff, ['-v', 'error', '-nostdin', '-y', '-i', path, '-vf', vf, '-frames:v', '1', '-f', 'rawvideo', '-pix_fmt', 'rgba', tmp]);
        final err = StringBuffer();
        final errDone = p.stderr.transform(utf8.decoder).listen(err.write).asFuture<void>();
        unawaited(p.stdout.drain<void>());
        final code = await p.exitCode.timeout(timeout, onTimeout: () {
          p.kill();
          return -1;
        });
        await errDone.timeout(const Duration(seconds: 2), onTimeout: () {});
        if (code != 0 || !File(tmp).existsSync() || File(tmp).lengthSync() != w * h * 4) {
          try {
            File(tmp).deleteSync();
          } catch (_) {}
          failed[path] = code == -1 ? 'ffmpeg took too long' : 'ffmpeg could not read it${err.isEmpty ? '' : ': ${err.toString().trim().split('\n').last}'}';
          return null;
        }
        File(tmp).renameSync(out);
      }
      failed.remove(path);
      return SlidePicture(width: w, height: h, rgba: await File(out).readAsBytes(), key: key);
    } on Object catch (e) {
      failed[path] = '$e';
      return null;
    }
  }
}

/// The logo's box on the slide's 1920 x 1080 layout (top left).
abstract final class LogoBox {
  static const x = 80.0, y = 24.0, width = 520.0, height = 84.0;
}

/// The width a fitted [logo] really takes (its rightmost column with something drawn), in its pixels.
int logoUsedWidth(SlidePicture logo) {
  for (var x = logo.width - 1; x >= 0; x--) {
    for (var y = 0; y < logo.height; y++) {
      if (logo.rgba[(y * logo.width + x) * 4 + 3] != 0) return x + 1;
    }
  }
  return 0;
}

/// The slide's pixel size for a picture's box of [w] x [h] layout units on a [width] x [height] slide.
(int, int) slidePixelBox(double w, double h, int width, int height) {
  final k = math.min(width / 1920, height / 1080);
  return (math.max(1, (w * k).round()), math.max(1, (h * k).round()));
}

/// The bytes of a picture for a test or a preview: [w] x [h] of one colour 0xRRGGBB, [alpha] 0..255.
Uint8List solidRgba(int w, int h, int rgb, {int alpha = 255}) {
  final out = Uint8List(w * h * 4);
  for (var i = 0; i < w * h; i++) {
    out[i * 4] = (rgb >> 16) & 0xFF;
    out[i * 4 + 1] = (rgb >> 8) & 0xFF;
    out[i * 4 + 2] = rgb & 0xFF;
    out[i * 4 + 3] = alpha;
  }
  return out;
}
