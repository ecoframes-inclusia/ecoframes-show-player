// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The intermission while it runs (P11c, the design notes of the player "Version 0.14.0 (P11c)"): a planned one
/// (an intermission item of the playlist, after the first part of a split film) or an unplanned one
/// (INTERMISSION NOW on the film that plays). The projector shows the intermission slide (and plays
/// the house music on the kit when the show chose one); mpv draws the time on it ([countdownOverlay]),
/// so a minute more never reloads the slide or restarts the music. Pure Dart.
library;

import '../holding/slide_look.dart';
import '../holding/soft_slide.dart' show SlideColors;
import '../show/show.dart';
import '../time/athens.dart';

/// What the operator screen, the kit's report and the show log know about the intermission now.
class IntermissionView {
  const IntermissionView({
    required this.title,
    required this.startedUtc,
    required this.endsUtc,
    required this.nowUtc,
    required this.lengthS,
    this.end = IntermissionEnd.go,
    this.itemIndex,
    this.itemId,
    this.music,
    this.unplanned = false,
    this.nextIndex,
    this.nextTitle,
    this.resumeAt,
    this.prepared = false,
  });

  final String title;
  final DateTime startedUtc;

  /// The planned end: the slide's "Back at".
  final DateTime endsUtc;

  /// When this view was made (the remaining time counts from it).
  final DateTime nowUtc;

  /// The planned length when it started (s).
  final int lengthS;
  final IntermissionEnd end;

  /// The intermission item (planned); null for INTERMISSION NOW.
  final int? itemIndex;
  final String? itemId;

  /// The house music (the file as resolved), or null for silence.
  final String? music;
  final bool unplanned;

  /// The film that follows: the next part (planned), or the interrupted film (unplanned); null =
  /// nothing follows (the holding picture at the end).
  final int? nextIndex;
  final String? nextTitle;

  /// Unplanned: where the film starts again (its stop minus the restart's overlap).
  final double? resumeAt;

  /// The next film is armed behind the slide (the last [prepareBefore] of the intermission).
  final bool prepared;

  /// How long before the end the next film is loaded behind the slide (as a timed start's arm).
  static const prepareBefore = Duration(seconds: 15);

  Duration get remaining => endsUtc.difference(nowUtc);
  Duration get elapsed => nowUtc.difference(startedUtc);

  /// Its time has come: GO starts the film (or it starts by itself, [IntermissionEnd.auto]).
  bool get due => remaining <= Duration.zero;

  /// The planned end, Athens time `21:47`.
  String get backAt => AthensTime(endsUtc).hms.substring(0, 5);

  /// The remaining time as the slide shows it: `14:59`, `1:02:03`; `0:00` when due.
  String get remainingText => countdownText(remaining);
}

/// `14:59` (minutes:seconds, rounded up so it shows 0:00 only at the end), `1:02:03` from an hour.
String countdownText(Duration d) {
  if (d.isNegative || d == Duration.zero) return '0:00';
  final s = (d.inMilliseconds + 999) ~/ 1000;
  String two(int v) => v.toString().padLeft(2, '0');
  return s >= 3600 ? '${s ~/ 3600}:${two(s ~/ 60 % 60)}:${two(s % 60)}' : '${s ~/ 60}:${two(s % 60)}';
}

/// The video's place in mpv's window (`osd-dimensions`), for the countdown's position.
class OsdBox {
  const OsdBox({this.w = 1920, this.h = 1080, this.ml = 0, this.mt = 0, this.mr = 0, this.mb = 0});

  factory OsdBox.of(Object? v) {
    if (v is! Map) return const OsdBox();
    int i(String k, int d) => v[k] is num ? (v[k] as num).round() : d;
    final w = i('w', 0), h = i('h', 0);
    if (w <= 0 || h <= 0) return const OsdBox();
    return OsdBox(w: w, h: h, ml: i('ml', 0), mt: i('mt', 0), mr: i('mr', 0), mb: i('mb', 0));
  }

  final int w, h, ml, mt, mr, mb;
}

/// The colours of the countdown: the slide's text and its highlight (0xRRGGBB); 0.44.0 (P12m): the
/// festival's look's ([SlideStyle]), the player's own otherwise.
typedef CountdownColours = ({int text, int highlight});

/// The countdown mpv draws over the slide (`osd-overlay`, ASS): the "Back at" line, Greek first,
/// and the big remaining time; when the time has come, "Starting soon". Placed in the slide's
/// empty band (between its title and the next film), whatever the window's shape. 0.44.0: in the
/// look's [colours], outlined in black (light words) or white (dark words).
String countdownOverlay(IntermissionView v, OsdBox box, {CountdownColours? colours}) {
  final vw = box.w - box.ml - box.mr, vh = box.h - box.mt - box.mb;
  final x = box.ml + vw / 2;
  int px(double f) => (vh * f).round();
  // ASS colours are &HBBGGRR&: the slide's highlight (#DCE6F7) and its text (#F2F0EA).
  String ass(int rgb) => '&H${(((rgb & 0xFF) << 16) | (rgb & 0xFF00) | ((rgb >> 16) & 0xFF)).toRadixString(16).padLeft(6, '0').toUpperCase()}&';
  final c = colours ?? (text: SlideColors.text, highlight: SlideColors.accent);
  final accent = '\\1c${ass(c.highlight)}';
  final text = '\\1c${ass(c.text)}';
  final outline = rgbLuminance(c.text) > 0.4 ? '&H000000&' : '&HFFFFFF&';
  final pos1 = '\\pos(${x.round()},${box.mt + px(0.43)})';
  final pos2 = '\\pos(${x.round()},${box.mt + px(0.60)})';
  String line(String pos, int size, String colour, String words) =>
      '{\\an5$pos\\fnArial\\fs$size\\bord${(size / 30).ceil()}\\shad0\\3c$outline$colour}$words';
  if (v.due) {
    return line(pos2, px(0.075), accent, 'Ξεκινάμε σε λίγο  ·  Starting soon');
  }
  return '${line(pos1, px(0.045), accent, 'Επιστρέφουμε στις ${v.backAt}  ·  Back at ${v.backAt}')}\n'
      '${line(pos2, px(0.15), text, v.remainingText)}';
}

/// The overlay id the engine uses for the countdown (mpv keeps one namespace per connection).
const countdownOverlayId = 7;

/// The house music as mpv plays it on the hub's card: every channel carries it (4 channels: one mono
/// mix per broadcast; 8 channels: the stereo pair on each of the four pairs), 48 kHz, s16, so the
/// forced output does not remix it to the front pair only (measured with mpv's PCM output: the same
/// level on every channel).
String musicFilter(int channels) {
  final pan = channels == 8
      ? 'pan=7.1|c0=c0|c1=c1|c2=c0|c3=c1|c4=c0|c5=c1|c6=c0|c7=c1'
      : 'pan=quad|c0=0.5*c0+0.5*c1|c1=0.5*c0+0.5*c1|c2=0.5*c0+0.5*c1|c3=0.5*c0+0.5*c1';
  return 'lavfi=[aresample=48000,aformat=sample_fmts=s16:channel_layouts=stereo,$pan]';
}

/// P11g: the test's words over black on the projector (a sound check alone, the sync test): one
/// line at the bottom of the picture, grey, a 30th of its height.
String testOverlay(String words, OsdBox box) {
  final vw = box.w - box.ml - box.mr, vh = box.h - box.mt - box.mb;
  final x = (box.ml + vw / 2).round(), y = (box.mt + vh * 0.92).round();
  final size = (vh / 30).round().clamp(12, 200);
  final text = words.replaceAll('\\', '/').replaceAll('{', '(').replaceAll('}', ')').replaceAll('\n', r'\N');
  return '{\\an2\\pos($x,$y)\\fs$size\\bord0\\shad0\\1c&HB4B4B4&}$text';
}
