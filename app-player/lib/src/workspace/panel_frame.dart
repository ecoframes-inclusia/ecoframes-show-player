// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../theme/skin.dart';
import '../ui/chips.dart' show CapsText;
import 'layout.dart';

/// A panel: its header (collapse, the title, what the panel adds there, maximise, hide) and its
/// body. A double click on the header maximises it (or restores it). The header's buttons never take
/// the keyboard focus: the keys of the Workspace menu (Ctrl+1 .. Ctrl+0) do the same. 0.17.0 (P11f,
/// our clean look): the panel's key is in its title's tooltip ("Edit (Ctrl+Shift+E)"),
/// open or collapsed, no longer drawn next to the title of a collapsed panel; only while the panels
/// can move does the header show it (the key chooses the panel then, and the strip says so).
/// [action]: a control of the panel's own in its header, outside the title's double click, so a
/// click acts at once (0.17.0: the Preview's ON/OFF button of the confidence monitor).
///
/// P11a: while the panels are unlocked ([arranging]) the header shows a grip and its key, its title
/// area drags the panel (to a column of the workspace view) and a click chooses it for the keys; the
/// chosen panel is framed in the accent; maximise is off until the panels are locked again.
class PanelFrame extends StatelessWidget {
  const PanelFrame({
    super.key,
    required this.id,
    required this.title,
    required this.child,
    this.trailing,
    this.action,
    this.keyLabel,
    this.collapsed = false,
    this.slim = false,
    this.maximised = false,
    required this.onCollapse,
    required this.onMaximise,
    required this.onHide,
    required this.labels,
    this.arranging = false,
    this.chosen = false,
    this.onChoose,
    this.onDragStarted,
    this.onDragEnd,
  });

  final PanelId id;
  final String title;
  final Widget child;
  final Widget? trailing;

  /// 0.17.0: a control in the header, right of [trailing] (its own clicks, no double click wait).
  final Widget? action;

  /// The panel's key ("Ctrl+Shift+2"): in the title's tooltip, and shown in the header while the
  /// panels can move (the key chooses it then).
  final String? keyLabel;
  final bool collapsed;

  /// 0.15.0: its one-line body (a panel with nothing to show: the Preview), drawn as it is.
  final bool slim;
  final bool maximised;
  final VoidCallback onCollapse;
  final VoidCallback onMaximise;
  final VoidCallback onHide;

  /// The buttons' words (tooltips and screen readers).
  final PanelLabels labels;

  /// P11a: the panels can be moved; [chosen]: this one is the panel the keys move.
  final bool arranging;
  final bool chosen;
  final VoidCallback? onChoose;
  final VoidCallback? onDragStarted;
  final VoidCallback? onDragEnd;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final c = k.c;
    final framed = arranging && chosen;
    // The header inside the panel's frame: the frame and the header together are LayoutSizes.header
    // high (a collapsed panel); the chosen panel's 2 px frame takes 2 px more of it.
    final header = Container(
      height: LayoutSizes.header - (framed ? 4 : 2),
      padding: EdgeInsets.only(left: k.s.xxs, right: k.s.xs),
      decoration: BoxDecoration(
        color: c.panelHeader,
        border: Border(bottom: BorderSide(color: collapsed ? Colors.transparent : c.border)),
      ),
      child: Row(children: [
        if (!maximised)
          _HeaderButton(
            key: Key('panel-collapse-${id.json}'),
            icon: collapsed ? Icons.chevron_right_rounded : Icons.expand_more_rounded,
            label: collapsed ? labels.open(title) : labels.collapse(title),
            onPressed: onCollapse,
          )
        else
          SizedBox(width: k.s.m),
        // The title and the header's extra take the double click (maximise / restore); the buttons
        // stay outside it, so their clicks act at once. P11a: while the panels can move, they drag
        // the panel and a click chooses it.
        Expanded(child: _titleArea(k)),
        if (action != null) ...[SizedBox(width: k.s.xs), action!],
        SizedBox(width: k.s.xs),
        if (!arranging)
          _HeaderButton(
            key: Key('panel-maximise-${id.json}'),
            icon: maximised ? Icons.close_fullscreen_rounded : Icons.open_in_full_rounded,
            label: maximised ? labels.restore(title) : labels.maximise(title),
            onPressed: onMaximise,
            small: true,
          ),
        _HeaderButton(
          key: Key('panel-hide-${id.json}'),
          icon: Icons.close_rounded,
          label: labels.hide(title),
          onPressed: onHide,
        ),
      ]),
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: title,
      selected: arranging ? chosen : null,
      child: Container(
        key: Key('panel-${id.json}'),
        decoration: BoxDecoration(
          color: c.panel,
          border: Border.all(color: framed ? c.accentForeground : c.border, width: framed ? 2 : 1),
          borderRadius: BorderRadius.circular(k.r.s),
          boxShadow: k.e.panel > 0 ? [BoxShadow(color: c.shadow.withValues(alpha: 0.4), blurRadius: k.e.panel)] : null,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          header,
          // A column with more open panels than its height holds (P9: the kit panels) shares the
          // shortage in proportion; a body squeezed below its smallest height scrolls at that height
          // rather than overflowing.
          if (!collapsed)
            Expanded(
              child: ClipRect(
                child: LayoutBuilder(
                  builder: (context, box) => slim || box.maxHeight >= id.minBody
                      ? child
                      : SingleChildScrollView(child: SizedBox(height: id.minBody, child: child)),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  Widget _titleArea(Skin k) {
    final c = k.c;
    final area = GestureDetector(
      key: Key('panel-header-${id.json}'),
      behavior: HitTestBehavior.opaque,
      onDoubleTap: arranging ? null : onMaximise,
      onTap: arranging ? onChoose : null,
      // (0.17.0: a header with a control of its own in a narrow column: the title gives way with an
      // ellipsis rather than overflow; the trailing words scale down as before)
      child: LayoutBuilder(builder: (context, box) => Row(children: [
        if (arranging)
          Padding(
            padding: EdgeInsets.only(left: k.s.xxs),
            child: Icon(Icons.drag_indicator_rounded, key: Key('panel-grip-${id.json}'), size: 16, color: c.accentForeground),
          ),
        SizedBox(width: k.s.xxs),
        Semantics(
          header: true,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: math.max(0, box.maxWidth - (arranging ? 40 : 16))),
            // 0.49.0 (item 31, fix 6): the title made capitals by the widget (the strings are sentence case)
            child: keyLabel == null
                ? CapsText(title, maxLines: 1, overflow: TextOverflow.ellipsis)
                : Tooltip(
                    key: Key('panel-tip-${id.json}'),
                    message: '$title ($keyLabel)',
                    excludeFromSemantics: true,
                    child: CapsText(title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
          ),
        ),
        if (arranging && keyLabel != null) ...[
          SizedBox(width: k.s.m),
          // (a narrow header with a control of its own, 0.17.0: the key gives way with an ellipsis)
          Flexible(
            child: Text(keyLabel!,
                key: Key('panel-key-${id.json}'), maxLines: 1, overflow: TextOverflow.ellipsis, style: k.text(k.t.label, c.textSecondary)),
          ),
        ],
        SizedBox(width: k.s.m),
        Expanded(
          child: Align(
            alignment: Alignment.centerRight,
            // 0.49.0 (item 31, the design audit's fix 9): never shrunk to fit (no text below 11 px): a header too narrow
            // for its extras clips them at the left, at their own size.
            child: trailing == null
                ? null
                : SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    reverse: true,
                    physics: const NeverScrollableScrollPhysics(),
                    child: trailing,
                  ),
          ),
        ),
      ])),
    );
    if (!arranging) return area;
    return MouseRegion(
      cursor: SystemMouseCursors.grab,
      child: Semantics(
        hint: labels.drag(title),
        child: Draggable<PanelId>(
          data: id,
          dragAnchorStrategy: pointerDragAnchorStrategy,
          onDragStarted: onDragStarted,
          onDragEnd: (_) => onDragEnd?.call(),
          feedback: _DragFeedback(title: title, skin: k),
          childWhenDragging: Opacity(opacity: 0.45, child: area),
          child: area,
        ),
      ),
    );
  }
}

/// What follows the pointer while a panel is dragged (P11a): its header, framed in the accent.
class _DragFeedback extends StatelessWidget {
  const _DragFeedback({required this.title, required this.skin});

  final String title;
  final Skin skin;

  @override
  Widget build(BuildContext context) {
    final k = skin;
    return Transform.translate(
      offset: const Offset(-14, -14),
      child: Material(
        type: MaterialType.transparency,
        child: Container(
          key: const Key('panel-drag-feedback'),
          width: 260,
          height: LayoutSizes.header,
          padding: EdgeInsets.symmetric(horizontal: k.s.s),
          decoration: BoxDecoration(
            color: k.c.panelHeader.withValues(alpha: 0.92),
            border: Border.all(color: k.c.accentForeground, width: 2),
            borderRadius: BorderRadius.circular(k.r.s),
            boxShadow: [BoxShadow(color: k.c.shadow.withValues(alpha: 0.5), blurRadius: 8)],
          ),
          child: Row(children: [
            Icon(Icons.drag_indicator_rounded, size: 16, color: k.c.accentForeground),
            SizedBox(width: k.s.xs),
            Expanded(child: CapsText(title, overflow: TextOverflow.ellipsis)),
          ]),
        ),
      ),
    );
  }
}

/// The words of a panel header's buttons.
class PanelLabels {
  const PanelLabels(
      {required this.collapse, required this.open, required this.maximise, required this.restore, required this.hide, this.drag = _title});

  final String Function(String title) collapse;
  final String Function(String title) open;
  final String Function(String title) maximise;
  final String Function(String title) restore;
  final String Function(String title) hide;

  /// P11a: what a screen reader hears on a header while the panels can move.
  final String Function(String title) drag;

  static String _title(String title) => title;
}

class _HeaderButton extends StatelessWidget {
  const _HeaderButton({super.key, required this.icon, required this.label, required this.onPressed, this.small = false});

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    return ExcludeFocus(
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          child: InkResponse(
            onTap: onPressed,
            radius: 14,
            hoverColor: k.c.accentBorder.withValues(alpha: 0.2),
            child: SizedBox(
              width: 26,
              height: 26,
              child: Icon(icon, size: small ? 15 : 18, color: k.c.textSecondary),
            ),
          ),
        ),
      ),
    );
  }
}
