// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Dual subtitles (the design notes of the player "Dual subtitles"): the primary track at the bottom (mpv
/// `sid`), the secondary at the top (`secondary-sid`), each with its own offset, visibility and look.
///
/// mpv 0.40 has no style options of its own for the secondary track (`--sub-font-size`,
/// `--sub-color`, ... apply to both). So each SRT file is turned into an ASS file with the track's
/// look ([SubStyle]) and loaded with `sub-ass-override=no` and `secondary-sub-ass-override=no`
/// (the secondary's default, `strip`, would throw the look away): our research, section 1.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';

import '../msg.dart';
import '../util/atomic_file.dart';
import 'embedded.dart';

/// Which subtitle track: the bottom one is mpv's primary (`sid`), the top one its secondary
/// (`secondary-sid`).
enum SubRole {
  bottom('sub_bottom', 'bottom'),
  top('sub_top', 'top');

  const SubRole(this.json, this.label);

  /// The item's key in the show file.
  final String json;

  /// For the operator.
  final String label;
}

/// One track's settings in a show item (`sub_bottom`, `sub_top`).
class SubTrack {
  const SubTrack({
    this.file,
    this.embedded,
    this.explicitNone = false,
    this.delayS = 0,
    this.on = true,
    this.style,
    this.extra = const {},
  });

  /// 0.57.0 (G, our card "Each film its own size"): this film's own look for the track (`"style"`: only the
  /// keys the operator changed, over the show's `subtitle_style`); null = the show's look.
  final SubLook? style;

  /// Index into the item's `subtitles`; null = no file.
  final int? file;

  /// A track inside the film instead of a file (P10, `"embedded": {...}`); null = none.
  final EmbeddedSub? embedded;

  /// `"embedded": "none"` (P10): no subtitles here, not even a forced or default track of the film
  /// that mpv would otherwise choose by itself.
  final bool explicitNone;

  /// mpv's `sub-delay` / `secondary-sub-delay` (s): positive = the subtitles come later.
  final double delayS;

  /// Shown (mpv's `sub-visibility` / `secondary-sub-visibility`); BLACKOUT hides it anyway.
  final bool on;
  final Map<String, Object?> extra;

  static const none = SubTrack();

  /// A file or a film track is chosen.
  bool get chosen => file != null || embedded != null;

  SubTrack copyWith({double? delayS, bool? on}) => SubTrack(
        file: file,
        embedded: embedded,
        explicitNone: explicitNone,
        delayS: delayS ?? this.delayS,
        on: on ?? this.on,
        style: style,
        extra: extra,
      );

  /// 0.57.0 (G): the same track with [look] as its own look (null or empty: the show's).
  SubTrack withStyle(SubLook? look) => SubTrack(
        file: file,
        embedded: embedded,
        explicitNone: explicitNone,
        delayS: delayS,
        on: on,
        style: look == null || look.isEmpty ? null : look,
        extra: extra,
      );

  /// The value in the show file (`embedded` and `style` only when set: older files stay as they were).
  Map<String, Object?> toJson() => {
        ...extra,
        'file': file,
        if (embedded != null) 'embedded': embedded!.toJson() else if (explicitNone) 'embedded': 'none',
        'delay_s': delayS,
        'on': on,
        if (style != null && !style!.isEmpty) 'style': style!.toJson(),
      };

  @override
  bool operator ==(Object other) =>
      other is SubTrack &&
      other.file == file &&
      other.embedded == embedded &&
      other.explicitNone == explicitNone &&
      other.delayS == delayS &&
      other.on == on &&
      other.style == style;

  @override
  int get hashCode => Object.hash(file, embedded, explicitNone, delayS, on, style);
}

/// 0.57.0 (G, our card "Each film its own size", 2026-11-22): one film's own look for a track, over the show's
/// `subtitle_style` ([SubtitleStyles]): only what the operator changed with the Subtitles panel's buttons for this film
/// (size, margin, colour); every other key and every other film keep the show's look.
class SubLook {
  const SubLook({this.size, this.margin, this.color, this.extra = const {}});

  /// The letter height, 20..120 (null: the show's).
  final double? size;

  /// From the picture's bottom (bottom track) or top (top track), 0..400 (null: the show's).
  final double? margin;

  /// "#RRGGBB" (null: the show's).
  final String? color;
  final Map<String, Object?> extra;

  bool get isEmpty => size == null && margin == null && color == null && extra.isEmpty;

  /// The look the audience sees: [base] (the show's) with this film's own keys.
  SubStyle over(SubStyle base) => base.copyWith(size: size, margin: margin, color: color);

  /// The keys of [to] that differ from [base] (the show's look), as this film's own look; null when none do.
  static SubLook? diff(SubStyle base, SubStyle to, {Map<String, Object?> extra = const {}}) {
    final l = SubLook(
      size: to.size == base.size ? null : to.size,
      margin: to.margin == base.margin ? null : to.margin,
      color: to.color == base.color ? null : to.color,
      extra: extra,
    );
    return l.isEmpty ? null : l;
  }

  static Object _n(double v) => v == v.roundToDouble() ? v.round() : v;

  Map<String, Object?> toJson() =>
      {...extra, if (size != null) 'size': _n(size!), if (margin != null) 'margin': _n(margin!), if (color != null) 'color': color};

  @override
  bool operator ==(Object other) => other is SubLook && other.size == size && other.margin == margin && other.color == color;

  @override
  int get hashCode => Object.hash(size, margin, color);
}

/// One track's look, in pixels of a 1080-line picture (libass scales it to the film).
class SubStyle {
  const SubStyle({
    this.font = 'Arial',
    this.size = 54,
    this.color = '#FFFFFF',
    this.outline = 2.5,
    this.box = false,
    this.margin = 50,
    this.extra = const {},
  });

  /// The font family (Arial: on every Windows, with Greek and Cyrillic).
  final String font;

  /// The letter height, 20..120.
  final double size;

  /// "#RRGGBB".
  final String color;

  /// The black outline's width, 0..10 (with [box]: the box's padding).
  final double outline;

  /// A dark box behind the text instead of an outline.
  final bool box;

  /// From the picture's bottom (bottom track) or top (top track), 0..400.
  final double margin;
  final Map<String, Object?> extra;

  static const bottomDefault = SubStyle();
  static const topDefault = SubStyle(size: 46, color: '#FFE38A');

  SubStyle copyWith({String? color, double? margin, double? size}) => SubStyle(
        font: font,
        size: size ?? this.size,
        color: color ?? this.color,
        outline: outline,
        box: box,
        margin: margin ?? this.margin,
        extra: extra,
      );

  Map<String, Object?> toJson() =>
      {...extra, 'font': font, 'size': size, 'color': color, 'outline': outline, 'box': box, 'margin': margin};

  @override
  bool operator ==(Object other) =>
      other is SubStyle &&
      other.font == font &&
      other.size == size &&
      other.color == color &&
      other.outline == outline &&
      other.box == box &&
      other.margin == margin;

  @override
  int get hashCode => Object.hash(font, size, color, outline, box, margin);
}

/// The show's `subtitle_style`: one look per track.
class SubtitleStyles {
  const SubtitleStyles({this.bottom = SubStyle.bottomDefault, this.top = SubStyle.topDefault, this.extra = const {}});

  final SubStyle bottom;
  final SubStyle top;
  final Map<String, Object?> extra;

  SubStyle of(SubRole r) => r == SubRole.bottom ? bottom : top;

  /// 0.57.0 (G): [r]'s look for a film whose track is [track]: the show's, with the film's own keys ([SubTrack.style]).
  SubStyle forTrack(SubRole r, SubTrack track) => track.style?.over(of(r)) ?? of(r);

  bool get isDefault => bottom == SubStyle.bottomDefault && top == SubStyle.topDefault && extra.isEmpty;

  Map<String, Object?> toJson() => {...extra, 'bottom': bottom.toJson(), 'top': top.toJson()};
}

/// [style] as mpv's text options, for a text track inside the film at the bottom (P10): loaded per
/// file with `sub-ass-override=force`, so an ASS track's own styles give way too. mpv measures
/// sizes in pixels of a 720-line window, the show's looks in pixels of a 1080-line picture.
///
/// mpv 0.40 has no such options for the secondary (top) track: a text track inside the film at the
/// top is drawn with these same options (mpv's defaults when the bottom track is a file).
/// Picture-based tracks (PGS, VobSub, DVB) are drawn as authored: no text option reaches them.
Map<String, String> mpvTextLook(SubStyle style) {
  String n(double v) {
    final r = (v * 1000).round() / 1000;
    return r == r.roundToDouble() ? r.toStringAsFixed(0) : '$r';
  }

  const k = 720 / 1080;
  return {
    'sub-font': style.font,
    'sub-font-size': n(style.size * k),
    'sub-color': style.color,
    // The box (as ASS BorderStyle 3 in the files' look): drawn in the outline colour, 75 % opaque.
    'sub-border-style': style.box ? 'opaque-box' : 'outline-and-shadow',
    'sub-outline-size': n(style.outline * k),
    'sub-outline-color': style.box ? '#BF000000' : '#000000',
    'sub-shadow-offset': '0',
    'sub-margin-y': '${(style.margin * k).round().clamp(0, 600)}',
    'sub-margin-x': '${(80 * k).round()}',
    'sub-align-y': 'bottom',
  };
}

/// 0.57.0 (B): the top look's [SubStyle.margin] as mpv's `secondary-sub-pos` for a text track inside the
/// film at the top (loaded with `secondary-sub-ass-override=strip`): in % of the picture's height from its
/// top edge (0 = glued to it, mpv's default), so the track sits where a top file with this look would.
/// The default margin 50 gives 5; 184 gives 17 (our choice for an English top line on 11-20).
String mpvTopPos(SubStyle style) => '${(style.margin / 1080 * 100).round().clamp(0, 100)}';

/// 0.57.0 (B): how far Higher / Lower move a track (pixels of a 1080-line picture, about 3 %).
const subMarginStep = 30.0;

/// 0.57.0 (B): the colours the Subtitles panel's Colour button goes through, in this order.
const subColours = ['#FFFFFF', '#FFE38A', '#A9C4EE', '#6CC08A'];

/// The colour after [color] in [subColours] (the first one after a colour not in the list).
String nextSubColour(String color) {
  final i = subColours.indexOf(color.toUpperCase());
  return subColours[(i + 1) % subColours.length];
}

/// [style] moved [steps] times by [subMarginStep] away from its edge (negative: towards it), within
/// 0..400 as the show file allows.
SubStyle subStyleMoved(SubStyle style, int steps) =>
    style.copyWith(margin: (style.margin + steps * subMarginStep).clamp(0, 400).toDouble());

/// 0.57.0 (B2, our 14:1x addition): how much Bigger / Smaller change a track's letter height (pixels of a
/// 1080-line picture).
const subSizeStep = 4.0;

/// [style] [steps] times bigger by [subSizeStep] (negative: smaller), within 20..120 as the show file allows.
SubStyle subStyleSized(SubStyle style, int steps) =>
    style.copyWith(size: (style.size + steps * subSizeStep).clamp(20, 120).toDouble());

// ---- SRT ----------------------------------------------------------------------------------------

/// One subtitle of an SRT file.
class SrtCue {
  const SrtCue({required this.number, required this.start, required this.end, required this.lines});

  /// Its number in the file (1, 2, ...), or its place when the file has none.
  final int number;
  final Duration start;
  final Duration end;

  /// The text lines as written (tags kept).
  final List<String> lines;
}

final _timeRe = RegExp(
    r'^\s*(\d{1,2}):(\d{1,2}):(\d{1,2})[,.](\d{1,3})\s*-->\s*(\d{1,2}):(\d{1,2}):(\d{1,2})[,.](\d{1,3})');

Duration _dur(String h, String m, String s, String ms) => Duration(
      hours: int.parse(h),
      minutes: int.parse(m),
      seconds: int.parse(s),
      milliseconds: int.parse(ms.padRight(3, '0')),
    );

/// Parses SRT text leniently (a BOM, CRLF, missing numbers, `.` for `,`, extra blank lines).
List<SrtCue> parseSrt(String text) {
  final t = text.startsWith('﻿') ? text.substring(1) : text;
  final lines = const LineSplitter().convert(t);
  final cues = <SrtCue>[];
  var i = 0;
  while (i < lines.length) {
    final m = _timeRe.firstMatch(lines[i]);
    if (m == null) {
      i++;
      continue;
    }
    final prev = i > 0 ? int.tryParse(lines[i - 1].trim()) : null;
    final body = <String>[];
    i++;
    while (i < lines.length && lines[i].trim().isNotEmpty) {
      // A cue without its blank line before the next one's number and time.
      if (i + 1 < lines.length && int.tryParse(lines[i].trim()) != null && _timeRe.hasMatch(lines[i + 1])) break;
      body.add(lines[i].trimRight());
      i++;
    }
    cues.add(SrtCue(
      number: prev ?? cues.length + 1,
      start: _dur(m[1]!, m[2]!, m[3]!, m[4]!),
      end: _dur(m[5]!, m[6]!, m[7]!, m[8]!),
      lines: body,
    ));
  }
  return cues;
}

final _tagRe = RegExp(r'<[^>]*>|\{\\[^}]*\}');

/// A line as the audience reads it: without HTML tags (`<i>`) and ASS overrides (`{\an8}`).
String plainLine(String line) => line.replaceAll(_tagRe, '').trim();

// ---- the Greek norms ------------------------------------------------------------------------------

/// A subtitle that breaks the norms (warnings only: the film still plays).
class NormIssue {
  const NormIssue(this.number, this.text);

  final int number;
  final String text;

  @override
  String toString() => '#$number $text';
}

/// The Greek subtitling norms the festival follows: at most [maxLines] lines of at most
/// [maxChars] characters (letters, spaces and punctuation; tags not counted).
List<NormIssue> checkNorms(List<SrtCue> cues, {int maxChars = 42, int maxLines = 2}) {
  final out = <NormIssue>[];
  for (final c in cues) {
    final lines = c.lines.map(plainLine).where((l) => l.isNotEmpty).toList();
    if (lines.length > maxLines) out.add(NormIssue(c.number, '${lines.length} lines'));
    for (final l in lines) {
      final n = l.runes.length;
      if (n > maxChars) out.add(NormIssue(c.number, 'a line of $n characters'));
    }
  }
  return out;
}

/// One sentence for the operator: how many subtitles break the norms, with the first few.
String? normsSummary(String name, List<SrtCue> cues, List<NormIssue> issues, {int maxChars = 42, int maxLines = 2}) {
  if (issues.isEmpty) return null;
  final cuesHit = issues.map((e) => e.number).toSet().length;
  final first = issues.take(3).join(', ');
  return '$name: $cuesHit of ${cues.length} subtitles break the norms ($maxChars characters a line, $maxLines lines): '
      '$first${issues.length > 3 ? ', ...' : ''}';
}

// ---- ASS ----------------------------------------------------------------------------------------

String _assTime(Duration d) {
  final cs = (d.inMicroseconds / 10000).round();
  final h = cs ~/ 360000, m = cs ~/ 6000 % 60, s = cs ~/ 100 % 60, c = cs % 100;
  String two(int v) => v.toString().padLeft(2, '0');
  return '$h:${two(m)}:${two(s)}.${two(c)}';
}

/// "#RRGGBB" as ASS's &HAABBGGRR.
String _assColor(String hex, {int alpha = 0}) {
  final h = hex.replaceFirst('#', '');
  final r = h.substring(0, 2), g = h.substring(2, 4), b = h.substring(4, 6);
  return '&H${alpha.toRadixString(16).padLeft(2, '0')}$b$g$r'.toUpperCase();
}

final _fontRe = RegExp(r'</?font[^>]*>', caseSensitive: false);

/// 0.57.5: the ASS override blocks an SRT file may carry (`{\an8}`, `{\i1\pos(960,80)}`).
final _overrideRe = RegExp(r'\{(\\[^}]*)\}');

/// 0.57.5: the overrides that place a line (alignment `\anN` / `\aN`, `\pos`, `\move`, `\org`): the player's own
/// top or bottom placement must win (a request of 11-24: a position tag in Paid in Blood's English file moved
/// its lines away from the top track's place). `\alpha` and `\1a` are colours, kept.
final _placeRe = RegExp(r'\\an?\d+|\\(?:pos|move|org)\s*\([^)]*\)', caseSensitive: false);

/// 0.57.5: [line] without its placing overrides; every other override (`{\i1}`, `{\b1}`, ...) and the text kept, and a
/// block left empty dropped. 0.57.6: the top track's lines only (11-25: the bottom track keeps them).
String withoutPlacement(String line) => line.replaceAllMapped(_overrideRe, (m) {
      final rest = m[1]!.replaceAll(_placeRe, '');
      return rest.isEmpty ? '' : '{$rest}';
    });

/// SRT text as ASS: `<i>`, `<b>`, `<u>` become overrides, `<font>` is dropped (the track's look
/// decides), lines are joined with `\N`. 0.57.5: a line's own placement (`{\an8}`, `\pos`) is dropped: the track's
/// alignment decides ([withoutPlacement]); 0.57.6: on the top track only ([keepPlace] false), the bottom track keeps it.
String _assText(List<String> lines, {bool keepPlace = false}) {
  var t = (keepPlace ? lines : lines.map(withoutPlacement)).join(r'\N').replaceAll(_fontRe, '');
  for (final tag in ['i', 'b', 'u']) {
    t = t
        .replaceAll(RegExp('<$tag>', caseSensitive: false), '{\\${tag}1}')
        .replaceAll(RegExp('</$tag>', caseSensitive: false), '{\\${tag}0}');
  }
  return t.replaceAll(RegExp(r'<[^>]*>'), '');
}

final _alignRe = RegExp(r'\\an(\d)|\\a(\d+)'), _absRe = RegExp(r'\\(?:pos|move)\s*\(', caseSensitive: false);

/// 0.57.6: [lines] (a cue as written) put themselves at the top of the picture: their first alignment override (the one
/// libass uses) is a top one (`\an7`..`\an9`, the old `\a5`..`\a7`) and they have no `\pos` / `\move` (those place
/// them exactly, as written).
bool placesAtTop(List<String> lines) {
  final blocks = [for (final l in lines) for (final m in _overrideRe.allMatches(l)) m[1]!].join();
  if (_absRe.hasMatch(blocks)) return false;
  final m = _alignRe.firstMatch(blocks);
  if (m == null) return false;
  return m[1] != null ? const {'7', '8', '9'}.contains(m[1]) : const {'5', '6', '7'}.contains(m[2]);
}

/// 0.57.6 (11-25 12:4x): where the top track's lines are, so a bottom-track line its file puts at the
/// top (American Doctor's `{\an8}` over the burned-in news tickers) goes just below them instead of over them.
class TopTrackArea {
  const TopTrackArea(this.look, {this.cues});

  /// The top track's look (its size, outline and margin from the top edge).
  final SubStyle look;

  /// The top file's cues; null: a track inside the film or a file not read as SRT (two lines assumed, all the time).
  final List<SrtCue>? cues;

  /// How far the two tracks' offsets may differ (`sub-delay`, `secondary-sub-delay`; they change while a film plays,
  /// the files do not): a top line this close in time counts as showing.
  static const slack = Duration(seconds: 3);

  /// The line height libass gives a [SubStyle.size] (Arial: ascent + descent = the size; a little more for safety).
  static const lineHeight = 1.15;

  /// The usable width (1920 - the 80 px margins) and an average letter's width (of the size) to count wrapped lines.
  static const _width = 1760.0, _letter = 0.55;

  /// The lines a top cue's [lines] take on the picture, wrapped lines counted.
  double _linesOf(List<String> lines) {
    var n = 0;
    for (final l in lines) {
      final text = withoutPlacement(l).replaceAll(_overrideRe, '').replaceAll(RegExp(r'<[^>]*>'), '').trim();
      n += math.max(1, (text.length * look.size * _letter / _width).ceil());
    }
    return math.max(1, n).toDouble();
  }

  /// The top track's lower edge (pixels of a 1080-line picture from the top) while a bottom line shows from [start] to
  /// [end]; null when no top line shows then.
  double? lowerEdge(Duration start, Duration end) {
    double? lines;
    final c = cues;
    if (c == null) {
      lines = 2;
    } else {
      for (final t in c) {
        if (t.lines.isEmpty || t.end + slack <= start || t.start >= end + slack) continue;
        lines = math.max(lines ?? 0, _linesOf(t.lines));
      }
    }
    if (lines == null) return null;
    return look.margin + lines * look.size * lineHeight + 2 * look.outline;
  }

}

/// 0.57.6: the bottom track's [c] in [style]: its MarginV (0: the look's), below the [top] line that shows with it when
/// its file puts it at the top ([placesAtTop]).
int bottomMarginV(SrtCue c, SubStyle style, TopTrackArea? top) {
  if (top == null || !placesAtTop(c.lines)) return 0;
  final edge = top.lowerEdge(c.start, c.end);
  // a quarter of a line between the two
  return edge == null ? 0 : math.max(style.margin, edge + style.size * 0.25).round();
}

/// 0.57.6: the top track's area: its file [source] read when it is SRT (anything else, or none: a track inside the
/// film, two lines assumed), in the top [look].
Future<TopTrackArea> readTopArea(String? source, SubStyle look) async {
  if (source == null || !source.toLowerCase().endsWith('.srt')) return TopTrackArea(look);
  try {
    return TopTrackArea(look, cues: parseSrt(utf8.decode(await File(source).readAsBytes())));
  } on Object {
    return TopTrackArea(look);
  }
}

/// An ASS file with [cues] in [style]: the bottom track at the bottom centre, the top track at the
/// top centre. [source] goes into a comment. 0.57.6: the bottom track keeps a line's own placement (`{\an8}`, `\pos`);
/// a line it puts at the top ([placesAtTop]) while a line of [top] shows goes just below that line.
String toAss(List<SrtCue> cues, SubStyle style, SubRole role, {String source = '', TopTrackArea? top}) {
  final b = StringBuffer()
    ..writeln('[Script Info]')
    ..writeln('; Made by the EcoFrames Show Player from ${source.replaceAll('\n', ' ')} (the ${role.label} track)')
    ..writeln('ScriptType: v4.00+')
    ..writeln('PlayResX: 1920')
    ..writeln('PlayResY: 1080')
    ..writeln('WrapStyle: 0')
    ..writeln('ScaledBorderAndShadow: yes')
    ..writeln('YCbCr Matrix: None')
    ..writeln()
    ..writeln('[V4+ Styles]')
    ..writeln('Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, '
        'Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, '
        'MarginL, MarginR, MarginV, Encoding');
  String n(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';
  final align = role == SubRole.bottom ? 2 : 8;
  final borderStyle = style.box ? 3 : 1;
  // The box (BorderStyle 3) is drawn in the outline colour: dark and a little transparent.
  final outlineColour = style.box ? _assColor('#000000', alpha: 0x40) : _assColor('#000000');
  b
    ..writeln('Style: ${role.label},${style.font.replaceAll(',', ' ')},${n(style.size)},${_assColor(style.color)},'
        '&H000000FF,$outlineColour,&H80000000,0,0,0,0,100,100,0,0,$borderStyle,${n(style.outline)},0,$align,'
        '80,80,${n(style.margin)},1')
    ..writeln()
    ..writeln('[Events]')
    ..writeln('Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text');
  final bottom = role == SubRole.bottom;
  for (final c in cues) {
    if (c.lines.isEmpty) continue;
    final marginV = bottom ? bottomMarginV(c, style, top) : 0;
    b.writeln('Dialogue: 0,${_assTime(c.start)},${_assTime(c.end)},${role.label},,0,0,$marginV,,'
        '${_assText(c.lines, keepPlace: bottom)}');
  }
  return b.toString();
}

// ---- preparing the files for mpv ----------------------------------------------------------------

/// A subtitle file ready for mpv.
class PreparedSub {
  const PreparedSub(this.path, {this.problemMsg, this.converted = false});

  /// What mpv loads: the generated ASS file, or the original when it is not SRT or could not be read.
  final String path;

  /// Why the original is loaded as it is (for the operator), if it is an SRT file.
  String? get problem => problemMsg?.en;
  final Msg? problemMsg;
  final bool converted;
}

/// Turns SRT files into ASS files with a track's look, in [cacheDir] (the app's state folder,
/// `subs`). A file is made again only when its source, its look or the code's version changed.
class SubtitlePreparer {
  SubtitlePreparer({required this.cacheDir});

  final String cacheDir;

  /// Changes when [toAss] writes something else, so old files are not reused.
  /// 2 (0.57.5): a line's own placement dropped ([withoutPlacement]). 3 (0.57.6): on the top track only; the bottom
  /// track's lines at the top go below the top track's ([TopTrackArea]).
  static const _version = 3;

  /// [top]: where the top track's lines are (the bottom track only; 0.57.6).
  Future<PreparedSub> prepare(String source, SubRole role, SubStyle style, {TopTrackArea? top}) async {
    if (role == SubRole.top) top = null;
    if (!source.toLowerCase().endsWith('.srt')) return PreparedSub(source);
    final f = File(source);
    final List<int> bytes;
    try {
      bytes = await f.readAsBytes();
    } on FileSystemException catch (e) {
      final err = e.osError?.message ?? e.message;
      return PreparedSub(source,
          problemMsg: Msg('subs.unreadable', '${_name(source)}: cannot be read ($err)', {'file': _name(source), 'error': err}));
    }
    final String text;
    try {
      text = utf8.decode(bytes);
    } on FormatException {
      return PreparedSub(source,
          problemMsg: Msg(
              'subs.not_utf8',
              '${_name(source)}: not UTF-8, loaded as it is without the ${role.label} look '
                  '(Greek letters may show wrong; C: the pre-show checks)',
              {'file': _name(source), 'role': role.json}));
    }
    // 0.57.6: the top track counts only where it moves a line (another top file or look leaves a bottom file without
    // lines at the top as it is: no new file while a film plays)
    final cues = parseSrt(text);
    final moved = [
      if (top != null)
        for (final c in cues)
          if (bottomMarginV(c, style, top) case final m when m != 0) '${c.number}:$m'
    ];
    final key = _hash('$_version|${f.absolute.path}|${bytes.length}|${_hash(text)}|${role.json}|${style.toJson()}'
        '${moved.isEmpty ? '' : '|${_hash(moved.join(','))}'}');
    final sep = Platform.pathSeparator;
    final out = '$cacheDir$sep${_stem(source)}.${role.label}.$key.ass';
    if (!File(out).existsSync()) {
      await Directory(cacheDir).create(recursive: true);
      await writeFileAtomic(out, toAss(cues, style, role, source: source, top: top));
    }
    return PreparedSub(out, converted: true);
  }

  static String _name(String p) => p.split(RegExp(r'[\\/]')).last;

  static String _stem(String p) {
    final n = _name(p);
    final dot = n.lastIndexOf('.');
    final s = dot > 0 ? n.substring(0, dot) : n;
    return s.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
  }

  /// 16 hex digits of SHA-256: a name for the generated file.
  static String _hash(String s) => sha256.convert(utf8.encode(s)).toString().substring(0, 16);
}
