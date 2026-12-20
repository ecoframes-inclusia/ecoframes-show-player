// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:flutter/material.dart';

import '../features/help/help_layer.dart' show HelpTarget;
import '../theme/skin.dart';
import 'layout.dart';
import 'panel_frame.dart';
import 'workspace.dart';
import 'workspace_keys.dart';

/// What a panel shows: its title, its header's extra (a status chip), its body; 0.15.0: its one-line
/// body while it has nothing to show ([PanelDraw.slim], the Preview).
class PanelContent {
  const PanelContent({required this.title, required this.body, this.trailing, this.slim, this.action});

  final String title;
  final Widget body;
  final Widget? trailing;

  /// 0.17.0: a control in the panel's header (the Preview's ON/OFF button).
  final Widget? action;
  final Widget? slim;
}

/// Draws the layout in use: the columns with their panels and the splitters between them; or the
/// maximised panel alone. 0.15.0: each column as [planColumn] plans it (the panels that follow
/// their contents hidden, collapsed or slim; a short column's least needed panels collapsed to fit). Changes go through [onChange] (workspace_actions.dart: it asks before
/// Now playing leaves the screen during a film); splitter moves go straight to the controller.
///
/// P11a: while the panels are unlocked (the controller's `arranging`), every column is a drop
/// target (an empty one shows a drop zone): a panel dragged by its header shows a line where it
/// would land, and a drop goes to [onMove] (workspace/arrange.dart checks again that the panels may
/// move); a click on a header goes to [onChoose].
class WorkspaceView extends StatefulWidget {
  const WorkspaceView(
      {super.key,
      required this.controller,
      required this.content,
      required this.onChange,
      required this.labels,
      required this.emptyText,
      this.onMove,
      this.onChoose,
      this.dropHereText = ''});

  final WorkspaceController controller;
  final PanelContent Function(BuildContext context, PanelId id) content;
  final void Function(WorkspaceChange change) onChange;
  final PanelLabels labels;

  /// Shown when every panel is hidden (the Workspace menu brings them back).
  final String emptyText;

  /// P11a: a panel dropped in [column] before the visible panel at [place] there.
  final void Function(PanelId id, int column, int place)? onMove;

  /// P11a: a header clicked while the panels can move.
  final void Function(PanelId id)? onChoose;

  /// P11a: an empty column's drop zone.
  final String dropHereText;

  @override
  State<WorkspaceView> createState() => _WorkspaceViewState();
}

/// Where a dragged panel would land (P11a): its column, the place for `withMoved`, the line's height.
typedef _Drop = ({int column, int place, double y});

class _WorkspaceViewState extends State<WorkspaceView> {
  /// The heights of the open panels as last drawn, per column (a splitter's move starts from them).
  final _heights = <int, Map<PanelId, double>>{};

  /// 0.15.0: each column's plan as last drawn (the panels shown, in order: a drop's place).
  final _plans = <int, List<PanelPlace>>{};
  List<double> _widths = [0, 0, 0];

  /// P11a: the bottom of every visible panel as last drawn, per column, and the column's height.
  final _bottoms = <int, List<double>>{};
  final _columnHeight = <int, double>{};
  final _columnKeys = [GlobalKey(), GlobalKey(), GlobalKey()];
  _Drop? _drop;

  WorkspaceController get _ws => widget.controller;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    return ListenableBuilder(
      listenable: _ws,
      builder: (context, _) {
        final st = _ws.state;
        final l = st.layout;
        final gap = k.s.xs;
        final max = st.maximised;
        if (max != null) {
          return Padding(
            padding: EdgeInsets.all(gap),
            child: _frame(context, l.slot(max), maximised: true),
          );
        }
        final arranging = _ws.arranging;
        if (!arranging) _drop = null;
        return Padding(
          padding: EdgeInsets.fromLTRB(gap, gap, gap, gap),
          child: LayoutBuilder(builder: (context, box) {
            // While the panels can move, every column shows (an empty one as a drop zone); otherwise a
            // column whose panels are all hidden by themselves (0.15.0: Cues without cues) gives its
            // width to the others.
            final shown = [
              for (var c = 0; c < 3; c++)
                arranging || l.visibleIn(c).any((p) => p.drawFor(st.needOf(p.id)) != PanelDraw.hidden),
            ];
            if (!shown.contains(true)) {
              return Center(child: Text(widget.emptyText, style: k.text(k.t.body, k.c.textSecondary)));
            }
            _widths = columnWidths(box.maxWidth, l, shown);
            final children = <Widget>[];
            final cols = [for (var c = 0; c < 3; c++) if (shown[c]) c];
            for (var i = 0; i < cols.length; i++) {
              final c = cols[i];
              if (i > 0) children.add(_ColumnSplitter(key: Key('col-splitter-$i'), onDrag: (dx) => _dragColumn(cols[i - 1], c, dx, box.maxWidth)));
              children.add(SizedBox(width: _widths[c], child: _column(context, c, box.maxHeight, arranging)));
            }
            return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
          }),
        );
      },
    );
  }

  Widget _frame(BuildContext context, PanelSlot s, {bool maximised = false, PanelDraw draw = PanelDraw.open}) {
    final p = widget.content(context, s.id);
    final arranging = _ws.arranging && !maximised;
    final header = !maximised && draw == PanelDraw.header;
    final slim = !maximised && draw == PanelDraw.slim && p.slim != null;
    // 0.48.0 (P14, item 10d): a click in the ? help mode explains the panel
    return HelpTarget(
      panel: s.id,
      tab: s.tab,
      child: PanelFrame(
      id: s.id,
      title: p.title,
      trailing: p.trailing,
      action: p.action,
      keyLabel: panelKeyLabel(s.id),
      collapsed: header,
      slim: slim,
      maximised: maximised,
      labels: widget.labels,
      // A header alone opens (kept open when the column is short); an open or slim body collapses.
      onCollapse: () => widget.onChange(header ? OpenPanel(s.id) : ToggleCollapsed(s.id)),
      onMaximise: () => widget.onChange(ToggleMaximised(s.id)),
      onHide: () => widget.onChange(SetPanelVisible(s.id, false)),
      arranging: arranging,
      chosen: arranging && _ws.chosen == s.id,
      onChoose: () => widget.onChoose?.call(s.id),
      onDragStarted: () => widget.onChoose?.call(s.id),
      onDragEnd: () {
        if (mounted && _drop != null) setState(() => _drop = null);
      },
      child: slim ? p.slim! : p.body,
    ),
    );
  }

  Widget _column(BuildContext context, int c, double height, bool arranging) {
    final st = _ws.state;
    // While the panels can move, every visible panel shows as the layout has it (also one that is
    // empty now), so each can be chosen and moved, and a drop's place is among the visible ones.
    final plan = planColumn(_ws.layout.visibleIn(c), height,
        need: arranging ? null : st.needOf, prefer: st.preferred, want: arranging ? null : _ws.bodyNeedOf);
    _plans[c] = plan;
    _columnHeight[c] = height;
    if (plan.isEmpty) {
      _bottoms[c] = const [];
      if (!arranging) return const SizedBox.shrink();
      return _target(c, _EmptyColumn(key: Key('drop-zone-$c'), text: widget.dropHereText, active: _drop?.column == c));
    }
    final heights = {for (final p in plan) if (p.draw == PanelDraw.open) p.id: p.height};
    _heights[c] = heights;
    final children = <Widget>[];
    final bottoms = <double>[];
    var y = 0.0;
    for (var i = 0; i < plan.length; i++) {
      final p = plan[i];
      if (i > 0) {
        // The splitter moves the nearest open panel above and below it.
        PanelSlot? above, below;
        for (var j = i - 1; j >= 0 && above == null; j--) {
          if (plan[j].draw == PanelDraw.open) above = plan[j].slot;
        }
        for (var j = i; j < plan.length && below == null; j++) {
          if (plan[j].draw == PanelDraw.open) below = plan[j].slot;
        }
        final a = above, b = below;
        children.add(_RowSplitter(
          key: Key('row-splitter-$c-$i'),
          onDrag: a == null || b == null ? null : (dy) => _dragRow(c, a, b, dy),
        ));
        y += LayoutSizes.splitter;
      }
      children.add(SizedBox(height: p.height, child: _frame(context, p.slot, draw: p.draw)));
      y += p.height;
      bottoms.add(y);
    }
    _bottoms[c] = bottoms;
    final column = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
    if (!arranging) return column;
    final d = _drop;
    return _target(
      c,
      Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(child: column),
        if (d != null && d.column == c)
          Positioned(
            key: const Key('drop-indicator'),
            top: (d.y - 2).clamp(0, height - 4),
            left: 0,
            right: 0,
            height: 4,
            child: const _DropLine(),
          ),
      ]),
    );
  }

  /// Column [c] as a drop target (P11a).
  Widget _target(int c, Widget child) {
    if (!_ws.arranging) return child;
    return DragTarget<PanelId>(
      onWillAcceptWithDetails: (_) => _ws.arranging,
      onMove: (d) => _hover(c, d.data, d.offset),
      onLeave: (_) {
        if (_drop?.column == c) setState(() => _drop = null);
      },
      onAcceptWithDetails: (d) {
        final drop = _drop;
        setState(() => _drop = null);
        if (drop != null && drop.column == c) widget.onMove?.call(d.data, c, drop.place);
      },
      builder: (context, _, _) => KeyedSubtree(key: _columnKeys[c], child: child),
    );
  }

  /// The pointer over column [c] at [global] while [id] is dragged: where it would land (nothing when
  /// that is its own place).
  void _hover(int c, PanelId id, Offset global) {
    final box = _columnKeys[c].currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final y = box.globalToLocal(global).dy;
    final bottoms = _bottoms[c] ?? const <double>[];
    final slots = [for (final p in _plans[c] ?? const <PanelPlace>[]) p.slot];
    final n = bottoms.length;
    // The gap the pointer is nearest: past the middle of a panel is below it.
    var g = 0;
    for (var i = 0; i < n; i++) {
      final top = i == 0 ? 0.0 : bottoms[i - 1] + LayoutSizes.splitter;
      if (y > (top + bottoms[i]) / 2) g = i + 1;
    }
    final own = slots.indexWhere((s) => s.id == id);
    _Drop? drop;
    if (own < 0 || (g != own && g != own + 1)) {
      final lineY = g == 0 ? 0.0 : (g >= n ? (_columnHeight[c] ?? bottoms.last) : bottoms[g - 1] + LayoutSizes.splitter / 2);
      drop = (column: c, place: own >= 0 && g > own ? g - 1 : g, y: n == 0 ? 0.0 : lineY);
    }
    if (drop != _drop) setState(() => _drop = drop);
  }

  void _dragRow(int c, PanelSlot a, PanelSlot b, double dy) {
    final h = {...?_heights[c]};
    final ha = h[a.id], hb = h[b.id];
    if (ha == null || hb == null) return;
    final (na, nb) = splitDrag(ha, hb, dy, minHeight(a), minHeight(b));
    h[a.id] = na;
    h[b.id] = nb;
    _heights[c] = h;
    _ws.apply(Resize(_ws.layout.withHeights(c, h)));
  }

  void _dragColumn(int leftCol, int rightCol, double dx, double total) {
    final l = _ws.layout;
    final w = _widths;
    final flexible = w[1] > 0 ? 1 : (w[2] > 0 ? 2 : 0);
    double clampSide(double v, double others) => v
        .clamp(LayoutSizes.minSide, LayoutSizes.maxSide)
        .clamp(LayoutSizes.minSide, (total - others).clamp(LayoutSizes.minSide, double.infinity));
    // Several moves can come before the next frame: the widths are kept up to date here.
    if (leftCol == 0 && flexible != 0) {
      final others = (w[2] > 0 ? w[2] : 0) + LayoutSizes.minCentre + 2 * LayoutSizes.splitter;
      final left = clampSide(w[0] + dx, others);
      _widths = [left, w[1] - (left - w[0]), w[2]];
      _ws.apply(Resize(l.withWidths(left: left)));
    } else if (rightCol == 2 && flexible != 2) {
      final others = (w[0] > 0 ? w[0] : 0) + LayoutSizes.minCentre + 2 * LayoutSizes.splitter;
      final right = clampSide(w[2] - dx, others);
      _widths = [w[0], w[1] - (right - w[2]), right];
      _ws.apply(Resize(l.withWidths(right: right)));
    }
  }
}

/// Where a dragged panel would land (P11a): a line in the accent across the column.
class _DropLine extends StatelessWidget {
  const _DropLine();

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: k.c.accentForeground,
        borderRadius: BorderRadius.circular(2),
        boxShadow: [BoxShadow(color: k.c.accentForeground.withValues(alpha: 0.5), blurRadius: 6)],
      ),
    );
  }
}

/// A column without visible panels while the panels can move (P11a): a place to drop one.
class _EmptyColumn extends StatelessWidget {
  const _EmptyColumn({super.key, required this.text, required this.active});

  final String text;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    return Container(
      decoration: BoxDecoration(
        color: active ? k.c.selection : k.c.panel.withValues(alpha: 0.4),
        border: Border.all(color: active ? k.c.accentForeground : k.c.accentBorder, width: active ? 2 : 1),
        borderRadius: BorderRadius.circular(k.r.s),
      ),
      alignment: Alignment.center,
      padding: EdgeInsets.all(k.s.l),
      child: Text(text, textAlign: TextAlign.center, style: k.text(k.t.body, k.c.textSecondary)),
    );
  }
}

class _RowSplitter extends StatelessWidget {
  const _RowSplitter({super.key, this.onDrag});

  final void Function(double dy)? onDrag;

  @override
  Widget build(BuildContext context) {
    final drag = onDrag;
    return MouseRegion(
      cursor: drag == null ? MouseCursor.defer : SystemMouseCursors.resizeRow,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragUpdate: drag == null ? null : (d) => drag(d.delta.dy),
        child: const SizedBox(height: LayoutSizes.splitter),
      ),
    );
  }
}

class _ColumnSplitter extends StatelessWidget {
  const _ColumnSplitter({super.key, required this.onDrag});

  final void Function(double dx) onDrag;

  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: (d) => onDrag(d.delta.dx),
          child: const SizedBox(width: LayoutSizes.splitter),
        ),
      );
}
