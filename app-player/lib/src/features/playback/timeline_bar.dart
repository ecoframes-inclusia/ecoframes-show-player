// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:player_core/player_core.dart';

import '../../theme/skin.dart';

/// What the timeline shows, in film seconds.
class TimelineMarks {
  const TimelineMarks({
    required this.duration,
    required this.position,
    this.inS,
    this.outS,
    this.cues = const [],
    this.nextStart,
    this.nextStartLabel,
    this.chapters = const [],
    this.credits,
  });

  /// The film's length; the bar's full width.
  final double duration;
  final double position;
  final double? inS;
  final double? outS;

  /// Film-time cues (start+S, end-S; start and end themselves).
  final List<double> cues;

  /// Where in this film the next timed start's planned time falls, when it does.
  final double? nextStart;
  final String? nextStartLabel;

  /// 0.39.0 (P12f): the film's chapter starts (its own metadata) and its credits point (marked by hand, else a
  /// chapter's title): small marks under the track.
  final List<double> chapters;
  final double? credits;

  static List<double> _chapters(ShowItem? it, double d) => [
        for (final c in FilmMetaRecord.of(it?.extra ?? const {})?.tags.chapters ?? const <FilmChapter>[])
          if (c.start > 0 && c.start < d) c.start,
      ];

  /// The marks of [st]'s loaded film; null without a film or its length. [next] (the scheduler's
  /// next start) is placed where the wall clock will reach its planned time if the film plays on.
  static TimelineMarks? of(PlayerState st, {TimedStart? next}) {
    final item = st.item;
    final d = st.duration;
    if (st.output != Output.film || item == null || d == null || d <= 0) return null;
    final start = item.inS ?? 0;
    final end = st.endPosition ?? d;
    final cues = <double>[
      for (final c in item.cues)
        if (c.at.anchor == CueAnchor.start) start + c.at.offsetS else if (c.at.anchor == CueAnchor.end) end - c.at.offsetS,
    ].where((t) => t >= 0 && t <= d).toList();
    double? nextAt;
    if (next != null && next.index != st.itemIndex && !next.remaining.isNegative) {
      final at = st.position + next.remaining.inMilliseconds / 1000;
      if (at <= end) nextAt = at;
    }
    return TimelineMarks(
      duration: d,
      position: st.position.clamp(0, d).toDouble(),
      inS: item.inS,
      outS: item.outS,
      cues: cues,
      nextStart: nextAt,
      nextStartLabel: next?.title,
      chapters: _chapters(item, d),
      credits: creditsOf(item)?.at,
    );
  }

  /// The source viewer's marks (P11b); null until the film's length is known. [item]: the item open in it (its
  /// chapters and credits, 0.39.0).
  static TimelineMarks? ofSource(SourceState s, {ShowItem? item}) {
    final d = s.duration;
    if (!s.open || d == null || d <= 0) return null;
    return TimelineMarks(
      duration: d,
      position: s.position.clamp(0, d).toDouble(),
      inS: s.inS,
      outS: s.outS,
      chapters: _chapters(item, d),
      credits: item == null ? null : creditsOf(item)?.at,
    );
  }
}

/// The film's timeline under now playing (P5): the whole film, the parts outside the in and out
/// points dimmed with a bracket at each, what has played filled in, the cues as ticks, the next
/// timed start as a warning mark when it would come during this film, the playhead.
///
/// P11b: a scrubber when [onSeek] is given (the source viewer always; the program only where its
/// safety rule allows): a click or a drag moves the position, the picture following (keyframes while
/// dragging, the exact frame when let go); the time and the timecode under the pointer; the mouse
/// wheel steps frames ([onFrames]; with Shift, seconds); with [onMarkDrop] the in and out brackets can
/// be dragged (the drop writes them). For a screen reader it is a slider: its value the position, its
/// increase and decrease one second.
class TimelineBar extends StatefulWidget {
  const TimelineBar({
    super.key,
    required this.marks,
    required this.semanticLabel,
    this.onSeek,
    this.onFrames,
    this.onSeconds,
    this.onMarkDrop,
    this.labelFor,
    this.semanticValue,
    this.barKey = const Key('timeline'),
  });

  final TimelineMarks marks;
  final String semanticLabel;

  /// Seek to a film time; [fast] while dragging (a keyframe), false when let go or clicked.
  final void Function(double t, {required bool fast})? onSeek;

  /// The mouse wheel: frames forward (positive) or back.
  final void Function(int frames)? onFrames;

  /// Shift and the mouse wheel, and the screen reader's increase or decrease: seconds.
  final void Function(int seconds)? onSeconds;

  /// An in ([isIn]) or out bracket dropped at film time [t].
  final void Function(bool isIn, double t)? onMarkDrop;

  /// The label under the pointer for film time t (the timecode and the clock time).
  final String Function(double t)? labelFor;

  /// The screen reader's value (the position, in, out).
  final String? semanticValue;
  final Key barKey;

  bool get interactive => onSeek != null;

  @override
  State<TimelineBar> createState() => _TimelineBarState();
}

class _TimelineBarState extends State<TimelineBar> {
  /// The pointer's film time while it hovers (the label), or null.
  double? _hover;

  /// Where a drag put the playhead (shown at once, before mpv answers), or null.
  double? _drag;

  /// The bracket being dragged (true: in, false: out) and where it is now.
  bool? _markIn;
  double? _markAt;

  double _t(double dx, double w) => w <= 0 ? 0 : (dx / w).clamp(0.0, 1.0) * widget.marks.duration;

  /// The bracket within 6 px of [dx], when brackets can be dragged.
  bool? _bracketAt(double dx, double w) {
    if (widget.onMarkDrop == null || w <= 0) return null;
    final m = widget.marks;
    double x(double t) => (t / m.duration).clamp(0.0, 1.0) * w;
    if (m.inS != null && (dx - x(m.inS!)).abs() <= 6) return true;
    if (m.outS != null && (dx - x(m.outS!)).abs() <= 6) return false;
    return null;
  }

  void _seek(double t, {required bool fast}) => widget.onSeek?.call(t, fast: fast);

  void _end() {
    final b = _markIn, at = _markAt, d = _drag;
    setState(() {
      _markIn = null;
      _markAt = null;
      _drag = null;
    });
    if (b != null && at != null) {
      widget.onMarkDrop?.call(b, at);
    } else if (d != null) {
      _seek(d, fast: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final interactive = widget.interactive;
    final paint = CustomPaint(
      key: widget.barKey,
      painter: _TimelinePainter(
        widget.marks,
        k,
        hover: interactive ? _hover : null,
        hoverLabel: interactive && _hover != null ? widget.labelFor?.call(_hover!) : null,
        drag: _drag,
        markIn: _markIn,
        markAt: _markAt,
        grips: widget.onMarkDrop != null,
      ),
      size: Size.infinite,
    );
    if (!interactive) {
      return Semantics(label: widget.semanticLabel, child: SizedBox(height: 26, child: paint));
    }
    // A slider for screen readers: its value the position (with the in and out points when given),
    // one second up or down.
    final m = widget.marks;
    final lf = widget.labelFor;
    final step = widget.onSeconds != null && lf != null;
    String? at(double t) => lf?.call(t.clamp(0, m.duration).toDouble());
    return Semantics(
      label: widget.semanticLabel,
      slider: true,
      value: widget.semanticValue ?? at(m.position),
      increasedValue: step ? at(m.position + 1) : null,
      decreasedValue: step ? at(m.position - 1) : null,
      onIncrease: step ? () => widget.onSeconds!(1) : null,
      onDecrease: step ? () => widget.onSeconds!(-1) : null,
      child: SizedBox(
        height: 44,
        child: LayoutBuilder(builder: (context, c) {
          final w = c.maxWidth;
          final overBracket = _hover != null && _bracketAt(_hover! / widget.marks.duration * w, w) != null;
          return Listener(
            onPointerSignal: (e) {
              if (e is! PointerScrollEvent) return;
              final d = e.scrollDelta.dy != 0 ? e.scrollDelta.dy : e.scrollDelta.dx;
              if (d == 0) return;
              final n = d > 0 ? 1 : -1;
              // Windows turns Shift and the wheel into a sideways scroll.
              if (HardwareKeyboard.instance.isShiftPressed || e.scrollDelta.dy == 0) {
                widget.onSeconds?.call(n);
              } else {
                widget.onFrames?.call(n);
              }
            },
            child: MouseRegion(
              cursor: overBracket || _markIn != null ? SystemMouseCursors.resizeColumn : SystemMouseCursors.click,
              onHover: (e) => setState(() => _hover = _t(e.localPosition.dx, w)),
              onExit: (_) => setState(() => _hover = null),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                // Where the button went down (a bracket under it is the one dragged), not after the slop.
                dragStartBehavior: DragStartBehavior.down,
                onTapUp: (e) => _seek(_t(e.localPosition.dx, w), fast: false),
                onHorizontalDragStart: (e) {
                  final b = _bracketAt(e.localPosition.dx, w);
                  final t = _t(e.localPosition.dx, w);
                  setState(() {
                    _hover = t;
                    if (b != null) {
                      _markIn = b;
                      _markAt = t;
                    } else {
                      _drag = t;
                    }
                  });
                  if (b == null) _seek(t, fast: true);
                },
                onHorizontalDragUpdate: (e) {
                  final t = _t(e.localPosition.dx, w);
                  setState(() {
                    _hover = t;
                    if (_markIn != null) {
                      _markAt = t;
                    } else {
                      _drag = t;
                    }
                  });
                  if (_markIn == null) _seek(t, fast: true);
                },
                onHorizontalDragEnd: (_) => _end(),
                onHorizontalDragCancel: () => setState(() {
                  _markIn = null;
                  _markAt = null;
                  _drag = null;
                }),
                child: paint,
              ),
            ),
          );
        }),
      ),
    );
  }
}

class _TimelinePainter extends CustomPainter {
  _TimelinePainter(this.m, this.k, {this.hover, this.hoverLabel, this.drag, this.markIn, this.markAt, this.grips = false});

  final TimelineMarks m;
  final Skin k;

  /// P11b, the scrubber: the pointer's time and its label, the dragged playhead, a dragged bracket,
  /// grips on the brackets.
  final double? hover;
  final String? hoverLabel;
  final double? drag;
  final bool? markIn;
  final double? markAt;
  final bool grips;

  @override
  void paint(Canvas canvas, Size size) {
    final c = k.c;
    final w = size.width;
    double x(double t) => (t / m.duration).clamp(0.0, 1.0) * w;
    // The scrubber (44 px) keeps room above the track for the label under the pointer.
    final top = size.height > 30 ? 25.0 : 7.0;
    final bottom = size.height - 5;
    final track = Rect.fromLTRB(0, top, w, bottom);
    final r = Radius.circular(k.r.s);
    canvas.drawRRect(RRect.fromRectAndRadius(track, r), Paint()..color = c.meterTrack);
    final inS = markIn == true ? markAt : m.inS, outS = markIn == false ? markAt : m.outS;
    final inX = x(inS ?? 0), outX = x(outS ?? m.duration);
    // Outside the in and out points: dimmed (the background through the track).
    final dim = Paint()..color = c.background.withValues(alpha: 0.75);
    if (inX > 0) canvas.drawRect(Rect.fromLTRB(0, top, inX, bottom), dim);
    if (outX < w) canvas.drawRect(Rect.fromLTRB(outX, top, w, bottom), dim);
    // Played (from the in point).
    final pos = x(drag ?? m.position);
    if (pos > inX) canvas.drawRect(Rect.fromLTRB(inX, top + 2, pos, bottom - 2), Paint()..color = c.accentBorder);
    // In and out brackets.
    final bracket = Paint()
      ..color = c.accentForeground
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    void mark(double at, bool isIn) {
      final dx = isIn ? 5.0 : -5.0;
      canvas.drawPath(
          Path()
            ..moveTo(at + dx, top - 3)
            ..lineTo(at, top - 3)
            ..lineTo(at, bottom + 3)
            ..lineTo(at + dx, bottom + 3),
          bracket);
    }

    if (inS != null) mark(inX, true);
    if (outS != null) mark(outX, false);
    // Grips: the brackets can be dragged (the source viewer).
    if (grips) {
      final g = Paint()..color = c.accentForeground;
      for (final (at, isIn) in [if (inS != null) (inX, true), if (outS != null) (outX, false)]) {
        canvas.drawPath(
            Path()
              ..moveTo(at, top - 10)
              ..lineTo(at + (isIn ? 8 : -8), top - 10)
              ..lineTo(at, top - 2)
              ..close(),
            g);
      }
    }
    // Cues: small ticks above the track.
    final tick = Paint()..color = c.textSecondary;
    for (final t in m.cues) {
      canvas.drawRect(Rect.fromLTWH(x(t) - 1, top - 7, 2, 6), tick);
    }
    // 0.39.0 (P12f): the chapters as thin marks under the track; the credits as a taller one in the accent.
    final chapter = Paint()..color = c.textSecondary.withValues(alpha: 0.7);
    for (final t in m.chapters) {
      canvas.drawRect(Rect.fromLTWH(x(t) - 0.5, bottom + 1, 1, 4), chapter);
    }
    final credits = m.credits;
    if (credits != null && credits < m.duration) {
      canvas.drawRect(Rect.fromLTWH(x(credits) - 1, bottom - 4, 2, 9), Paint()..color = c.accentForeground);
    }
    // The next timed start: a warning diamond over the track.
    final n = m.nextStart;
    if (n != null) {
      final nx = x(n);
      final p = Paint()..color = c.warning;
      canvas.drawPath(
          Path()
            ..moveTo(nx, top - 7)
            ..lineTo(nx + 6, top)
            ..lineTo(nx, top + 6)
            ..lineTo(nx - 6, top)
            ..close(),
          p);
      canvas.drawRect(Rect.fromLTWH(nx - 1, top, 2, bottom - top), p);
    }
    // The playhead.
    canvas.drawRect(Rect.fromLTWH((pos - 1.5).clamp(0, w - 3), top - 4, 3, bottom - top + 8), Paint()..color = c.timecode);
    // The pointer: a thin line and its time above the track.
    final h = hover;
    if (h != null) {
      final hx = x(h);
      canvas.drawRect(Rect.fromLTWH(hx - 0.5, top - 2, 1, bottom - top + 4), Paint()..color = c.textSecondary);
      final label = hoverLabel;
      if (label != null) {
        final tp = TextPainter(
          text: TextSpan(text: label, style: k.text(k.t.label, c.textPrimary).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
          textDirection: TextDirection.ltr,
        )..layout();
        final lx = (hx - tp.width / 2).clamp(0.0, (w - tp.width).clamp(0.0, w)).toDouble();
        canvas.drawRect(Rect.fromLTWH(lx - 3, 0, tp.width + 6, tp.height + 2), Paint()..color = c.panelHeader);
        tp.paint(canvas, Offset(lx, 1));
      }
    }
  }

  @override
  bool shouldRepaint(_TimelinePainter old) =>
      old.k != k ||
      old.hover != hover ||
      old.hoverLabel != hoverLabel ||
      old.drag != drag ||
      old.markIn != markIn ||
      old.markAt != markAt ||
      old.grips != grips ||
      old.m.position != m.position ||
      old.m.duration != m.duration ||
      old.m.inS != m.inS ||
      old.m.outS != m.outS ||
      old.m.cues.length != m.cues.length ||
      old.m.chapters.length != m.chapters.length ||
      old.m.credits != m.credits;
}
