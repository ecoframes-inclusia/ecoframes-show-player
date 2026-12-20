// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.42.0 (P12i, a request of 2026-10-09): SOURCE and PROGRAM are built from the same rows, top to
/// bottom: the header (the viewer's chip, the film's title, its state), SPLIT HERE's strip (SOURCE only, while it
/// is prepared), the picture, the position bar, the text line (the timecode first, the film's remaining time last)
/// and the transport buttons (J, Play, K, L and the frame steps first, in the same order and style), then a note.
/// Side by side ([DualViewer]) each row is one row of both viewers, as high as the higher of the two, so the two
/// pictures have the same size and the same height and the texts and buttons start on the same lines whatever one
/// of the viewers holds; alone or in a tab ([ViewerColumn]) the same rows in one column.
library;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../../theme/skin.dart';

/// One viewer's rows.
class ViewerRows {
  const ViewerRows({
    required this.header,
    this.strip,
    required this.picture,
    required this.bar,
    required this.info,
    required this.buttons,
    this.note,
  });

  final Widget header;
  final Widget? strip;
  final Widget picture;
  final Widget bar;
  final Widget info;
  final Widget buttons;
  final Widget? note;
}

/// 0.42.2 (P12k, our report of 2026-10-15: SPLIT HERE and other SOURCE buttons gone): the picture the
/// viewers ask the workspace for under their rows ([ViewerNeed]); the Preview gets it when its column has the room.
const viewerTightPicture = 140.0;

/// The smallest picture: a panel shorter than the rows and this scrolls (the column had no more room).
const viewerMinPicture = 56.0;

/// Side by side, a very short panel (a 1366 x 768 screen's Setup layout) leaves out the position bars, as the program
/// alone does (source_panel's _ProgramBody); SPLIT HERE's marks keep them.
bool viewerShowsBar(double height, {required bool split}) => split || height >= 240;

/// 0.42.2 (P12k): what a viewer's rows measured: [slack] = the height it was given minus its rows (the picture
/// aside). The Preview passes it to the workspace with a picture ([viewerMinPicture], [viewerTightPicture])
/// (`WorkspaceController.reportBodyNeed`), which gives the panel that height when its column has the room, so every
/// button stays in sight instead of scrolling away (0.42.0 laid them out, then cut them off).
typedef ViewerNeed = void Function(double slack);

/// A column whose child [fill] (the pictures) takes the [height] the other children leave, at least [minFill]: the
/// other rows are measured first, so a short panel keeps the texts and the buttons in sight; when even [minFill] does
/// not fit, the column is higher than [height] (and its scroll view scrolls). [onNeed] hears the slack after each
/// layout that changed it.
class _FillColumn extends MultiChildRenderObjectWidget {
  const _FillColumn({required this.fill, required this.height, required this.minFill, this.onNeed, required super.children});

  final int fill;
  final double height;
  final double minFill;
  final ViewerNeed? onNeed;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderFillColumn(fill, height, minFill)..onNeed = onNeed;

  @override
  void updateRenderObject(BuildContext context, _RenderFillColumn renderObject) => renderObject
    ..fill = fill
    ..height = height
    ..minFill = minFill
    ..onNeed = onNeed;
}

class _FillParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderFillColumn extends RenderBox
    with ContainerRenderObjectMixin<RenderBox, _FillParentData>, RenderBoxContainerDefaultsMixin<RenderBox, _FillParentData> {
  _RenderFillColumn(this._fill, this._height, this._minFill);

  int _fill;
  set fill(int v) {
    if (v != _fill) markNeedsLayout();
    _fill = v;
  }

  double _height;
  set height(double v) {
    if (v != _height) markNeedsLayout();
    _height = v;
  }

  double _minFill;
  set minFill(double v) {
    if (v != _minFill) markNeedsLayout();
    _minFill = v;
  }

  ViewerNeed? onNeed;
  double? _told;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _FillParentData) child.parentData = _FillParentData();
  }

  @override
  void performLayout() {
    final w = constraints.maxWidth;
    var others = 0.0;
    var i = 0;
    for (var c = firstChild; c != null; c = childAfter(c), i++) {
      if (i == _fill) continue;
      c.layout(BoxConstraints.tightFor(width: w), parentUsesSize: true);
      others += c.size.height;
    }
    final fillHeight = (_height - others).clamp(_minFill, double.infinity).toDouble();
    var y = 0.0;
    i = 0;
    for (var c = firstChild; c != null; c = childAfter(c), i++) {
      if (i == _fill) c.layout(BoxConstraints.tightFor(width: w, height: fillHeight), parentUsesSize: true);
      (c.parentData! as _FillParentData).offset = Offset(0, y);
      y += c.size.height;
    }
    size = constraints.constrain(Size(w, y));
    final f = onNeed;
    final slack = _height - others;
    if (f != null && (_told == null || (_told! - slack).abs() >= 1)) {
      _told = slack;
      // (after the frame: the workspace redraws its columns)
      SchedulerBinding.instance.addPostFrameCallback((_) => f(slack));
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => defaultHitTestChildren(result, position: position);
}

/// Words in a viewer's picture (no film open, the confidence monitor off): as many lines as the picture holds, the
/// last one ending in "..." (a short panel's small picture never cuts a line through).
class PictureWords extends StatelessWidget {
  const PictureWords(this.text, {super.key, this.textKey, required this.style});

  final String text;
  final Key? textKey;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    return LayoutBuilder(builder: (context, box) {
      final pad = box.maxHeight < 100 ? k.s.xs : k.s.l;
      final line = (style.fontSize ?? 14) * (style.height ?? 1.4);
      final lines = box.maxHeight.isFinite ? ((box.maxHeight - 2 * pad) / line).floor().clamp(1, 20) : null;
      return Padding(
        padding: EdgeInsets.all(pad),
        child: Text(text, key: textKey, textAlign: TextAlign.center, maxLines: lines, overflow: TextOverflow.ellipsis, style: style),
      );
    });
  }
}

/// Which viewer has the Resolve keys (the accent border) and the click that gives them to it.
class ViewerFocusFrame {
  const ViewerFocusFrame({required this.frameKey, required this.focused, required this.onFocus});

  final Key frameKey;
  final bool focused;
  final VoidCallback onFocus;
}

/// One viewer: its rows in a column, in its focus border.
class ViewerColumn extends StatelessWidget {
  const ViewerColumn({super.key, required this.rows, required this.frame, this.onNeed});

  final ViewerRows rows;
  final ViewerFocusFrame frame;
  final ViewerNeed? onNeed;

  @override
  Widget build(BuildContext context) {
    final c = Skin.of(context).c;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTapDown: (_) => frame.onFocus(),
      child: Container(
        key: frame.frameKey,
        decoration: BoxDecoration(border: Border.all(color: frame.focused ? c.accentForeground : Colors.transparent, width: 2)),
        // (alone, nothing to keep in line with; 0.42.2: the picture takes what the rows leave, the rows' need goes to
        // the workspace, so a short panel grows rather than scroll its buttons away)
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            child: _FillColumn(
              fill: rows.strip != null ? 2 : 1,
              height: box.maxHeight,
              minFill: viewerMinPicture,
              onNeed: onNeed,
              children: [
                rows.header,
                ?rows.strip,
                rows.picture,
                // (a very short panel leaves out the bar, as side by side; SPLIT HERE's marks keep it)
                if (viewerShowsBar(box.maxHeight, split: rows.strip != null)) rows.bar,
                rows.info,
                rows.buttons,
                ?rows.note,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// SOURCE and PROGRAM side by side, row by row (see the library's note). A screen reader still reads one
/// viewer after the other (each cell's sort key: the viewer first, then its row).
class DualViewer extends StatelessWidget {
  const DualViewer(
      {super.key, required this.source, required this.program, required this.sourceFrame, required this.programFrame, this.onNeed});

  final ViewerRows source;
  final ViewerRows program;
  final ViewerFocusFrame sourceFrame;
  final ViewerFocusFrame programFrame;
  final ViewerNeed? onNeed;

  @override
  Widget build(BuildContext context) {
    final c = Skin.of(context).c;
    // The two borders take the same room as a lone viewer's, so the rows sit where they would in a tab.
    const edge = 2.0;
    var row = 0;
    Widget cell(int side, Widget? w) => Semantics(
          container: true,
          sortKey: OrdinalSortKey(side + row / 100),
          child: w ?? const SizedBox.shrink(),
        );
    Widget divider() => ColoredBox(color: c.border);
    Widget pair(Widget? a, Widget? b) {
      row++;
      return Table(
        columnWidths: const {0: FlexColumnWidth(), 1: FixedColumnWidth(1 + 2 * edge), 2: FlexColumnWidth()},
        children: [
          TableRow(children: [
            cell(0, a),
            TableCell(
              verticalAlignment: TableCellVerticalAlignment.fill,
              child: Padding(padding: const EdgeInsets.symmetric(horizontal: edge), child: divider()),
            ),
            cell(1, b),
          ]),
        ],
      );
    }

    Widget frame(ViewerFocusFrame f) => Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => f.onFocus(),
          child: IgnorePointer(
            child: Container(
              key: f.frameKey,
              decoration: BoxDecoration(border: Border.all(color: f.focused ? c.accentForeground : Colors.transparent, width: edge)),
            ),
          ),
        );

    return LayoutBuilder(builder: (context, box) {
      row = 0;
      final split = source.strip != null || program.strip != null;
      final header = pair(source.header, program.header);
      final strip = split ? pair(source.strip, program.strip) : null;
      row++;
      final pictureRow = row;
      final pictures = Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: Semantics(container: true, sortKey: OrdinalSortKey(pictureRow / 100), child: source.picture)),
        Padding(padding: const EdgeInsets.symmetric(horizontal: edge), child: SizedBox(width: 1, child: divider())),
        Expanded(child: Semantics(container: true, sortKey: OrdinalSortKey(1 + pictureRow / 100), child: program.picture)),
      ]);
      // The pictures take what the other rows leave (measured), at least [viewerMinPicture]; 0.42.2: the rows' need
      // goes to the workspace (onNeed), so the panel grows to keep every button in sight rather than scroll them away.
      final col = Padding(
        padding: const EdgeInsets.all(edge),
        child: _FillColumn(
          fill: split ? 2 : 1,
          height: box.maxHeight - 2 * edge,
          minFill: viewerMinPicture,
          onNeed: onNeed,
          children: [
            header,
            ?strip,
            pictures,
            if (viewerShowsBar(box.maxHeight, split: split)) pair(source.bar, program.bar),
            pair(source.info, program.info),
            pair(source.buttons, program.buttons),
            if (source.note != null || program.note != null) pair(source.note, program.note),
          ],
        ),
      );
      final framed = Stack(children: [
        col,
        Positioned.fill(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: frame(sourceFrame)),
            const SizedBox(width: 1),
            Expanded(child: frame(programFrame)),
          ]),
        ),
      ]);
      return SingleChildScrollView(child: framed);
    });
  }
}
