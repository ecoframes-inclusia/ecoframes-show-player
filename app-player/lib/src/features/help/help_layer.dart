// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The help everywhere of our item 10d (0.48.0, P14; the design notes of the player "Version 0.48.0 (P14)"):
///
/// - the **? help mode**: ? (or Shift+F1, for keyboards without a ? key) turns it on; the screen gets a frame and a
///   banner, and a click on any part of any panel, bar or dialog shows what it is (in the UI language) instead of
///   acting. Esc, ? or the banner's button leave it. The keys stay on: BLACKOUT works in help mode too.
/// - the **2-minute tour** of the main screen: nine short steps with the part they talk about lit; on the first start
///   (main.dart, once: the workspace's `tour_done`), and from the Help menu.
/// - the **Help menu** (the ? button in the title bar): help mode, every key (F1), the tour, the guide's PDF.
///
/// What a click explains comes from the [HelpTarget]s under it (the panel, then the part: the verdict, a row, the
/// BLACKOUT key...) and the deepest tooltip there (every chip and button has one), found by a hit test of the screen
/// below the help layer (nothing under the click acts).
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../app/scope.dart';
import '../../l10n/help_strings.dart';
import '../../theme/skin.dart';
import '../../workspace/layout.dart' show PanelId;
import 'first_start.dart' show showFirstStart;

/// A part of the screen the help mode explains: a [panel] (with the [tab] it shows) or a [topic] inside one.
class HelpTarget extends SingleChildRenderObjectWidget {
  const HelpTarget({super.key, this.topic, this.panel, this.tab, required Widget super.child});

  final HelpTopic? topic;
  final PanelId? panel;
  final String? tab;

  @override
  RenderHelpMark createRenderObject(BuildContext context) => RenderHelpMark(this);

  @override
  void updateRenderObject(BuildContext context, RenderHelpMark renderObject) => renderObject.target = this;
}

/// In every hit test under its bounds (translucent: it never takes a click from what it wraps).
class RenderHelpMark extends RenderProxyBoxWithHitTestBehavior {
  RenderHelpMark(this.target) : super(behavior: HitTestBehavior.translucent);

  HelpTarget target;
}

/// What a click in help mode found.
class HelpFound {
  const HelpFound({this.topic, this.panel, this.tab, this.tip});

  final HelpTopic? topic;
  final PanelId? panel;
  final String? tab;

  /// The deepest tooltip's words under the click (a chip, a button), when deeper than [topic].
  final String? tip;

  bool get nothing => topic == null && panel == null && tip == null;
}

/// The help mode, the card it shows and the tour's step.
class HelpController extends ChangeNotifier {
  bool _on = false;
  bool get on => _on;

  HelpFound? _found;
  Offset? _at;
  HelpFound? get found => _found;
  Offset? get at => _at;

  int? _step;

  /// The tour's step (0-based), null when no tour runs.
  int? get tourStep => _step;

  /// Called when the tour ends (done or skipped): the workspace remembers it.
  VoidCallback? onTourEnd;

  /// The operator guide's PDF (the Help menu); null: not next to the app.
  String? guidePdf;

  void toggle() => _on ? leave() : enter();

  void enter() {
    _step = null;
    _on = true;
    _found = null;
    notifyListeners();
  }

  void leave() {
    if (!_on && _found == null) return;
    _on = false;
    _found = null;
    notifyListeners();
  }

  void show(HelpFound f, Offset at) {
    _found = f;
    _at = at;
    notifyListeners();
  }

  void closeCard() {
    _found = null;
    notifyListeners();
  }

  void startTour() {
    _on = false;
    _found = null;
    _step = 0;
    notifyListeners();
  }

  void tourTo(int step, int count) {
    if (step < 0) return;
    if (step >= count) return endTour();
    _step = step;
    notifyListeners();
  }

  void endTour() {
    if (_step == null) return;
    _step = null;
    notifyListeners();
    onTourEnd?.call();
  }
}

class HelpScope extends InheritedNotifier<HelpController> {
  const HelpScope({super.key, required HelpController controller, required super.child}) : super(notifier: controller);

  static HelpController? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<HelpScope>()?.notifier;
}

class HelpToggleIntent extends Intent {
  const HelpToggleIntent();
}

class HelpLeaveIntent extends Intent {
  const HelpLeaveIntent();
}

/// The help keys (? and Shift+F1), as the F1 sheet lists them.
const helpModeKeyLabel = '? / Shift+F1';

/// ? and Shift+F1 toggle the help mode; never in a text field (? is a letter there).
class _ToggleAction extends ContextAction<HelpToggleIntent> {
  _ToggleAction(this.c);

  final HelpController c;

  @override
  bool isEnabled(HelpToggleIntent intent, [BuildContext? context]) {
    final f = FocusManager.instance.primaryFocus?.context;
    if (f == null || !f.mounted) return true;
    return f.widget is! EditableText && f.findAncestorWidgetOfExactType<EditableText>() == null;
  }

  @override
  Object? invoke(HelpToggleIntent intent, [BuildContext? context]) {
    c.toggle();
    return null;
  }
}

/// Above the Navigator (app.dart), so it covers the dialogs and windows too.
class HelpLayer extends StatefulWidget {
  const HelpLayer({super.key, required this.child, this.controller, this.startTour = false, this.onTourEnd, this.guidePdf});

  final Widget child;

  /// Null: its own.
  final HelpController? controller;

  /// The first start (main.dart): the tour begins after the first frame.
  final bool startTour;
  final VoidCallback? onTourEnd;

  /// The operator guide's PDF (the Help menu), when the package has it.
  final String? guidePdf;

  @override
  State<HelpLayer> createState() => _HelpLayerState();
}

class _HelpLayerState extends State<HelpLayer> {
  final _content = GlobalKey();
  late final HelpController _c = widget.controller ?? HelpController();

  @override
  void initState() {
    super.initState();
    _c.onTourEnd = widget.onTourEnd;
    _c.guidePdf = widget.guidePdf;
    if (widget.startTour) WidgetsBinding.instance.addPostFrameCallback((_) => _c.startTour());
  }

  @override
  void dispose() {
    if (widget.controller == null) _c.dispose();
    super.dispose();
  }

  /// What is under [global]: the help marks and the deepest tooltip of the screen below the layer.
  HelpFound _locate(Offset global) {
    final box = _content.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return const HelpFound();
    final result = BoxHitTestResult();
    box.hitTest(result, position: box.globalToLocal(global));
    final path = [for (final e in result.path) e.target];
    final index = <Object, int>{for (final (i, t) in path.indexed) t: i};
    HelpTarget? part, panel;
    var partAt = path.length;
    for (final (i, t) in path.indexed) {
      if (t is! RenderHelpMark) continue;
      if (part == null && t.target.topic != null) {
        part = t.target;
        partAt = i;
      }
      if (panel == null && t.target.panel != null) panel = t.target;
    }
    // The deepest tooltip under the click (the elements know their tooltips; the render objects are on the path).
    String? tip;
    var tipAt = path.length;
    void visit(Element e) {
      final w = e.widget;
      if (w is Tooltip) {
        final ro = e.renderObject;
        final i = ro == null ? null : index[ro];
        final words = w.message ?? w.richMessage?.toPlainText();
        if (i != null && i < tipAt && words != null && words.trim().isNotEmpty) {
          tipAt = i;
          tip = words;
        }
      }
      e.visitChildren(visit);
    }

    final root = _content.currentContext;
    if (root is Element) root.visitChildren(visit);
    return HelpFound(
      topic: part?.topic,
      panel: panel?.panel,
      tab: panel?.tab,
      tip: tip != null && tipAt <= partAt ? tip : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    return HelpScope(
      controller: _c,
      child: ListenableBuilder(
        listenable: _c,
        builder: (context, _) => Shortcuts(
          shortcuts: {
            const CharacterActivator('?'): const HelpToggleIntent(),
            const SingleActivator(LogicalKeyboardKey.f1, shift: true): const HelpToggleIntent(),
            if (_c.on) const SingleActivator(LogicalKeyboardKey.escape): const HelpLeaveIntent(),
            if (_c.tourStep != null) const SingleActivator(LogicalKeyboardKey.escape): const HelpLeaveIntent(),
          },
          child: Actions(
            actions: {
              HelpToggleIntent: _ToggleAction(_c),
              HelpLeaveIntent: CallbackAction<HelpLeaveIntent>(onInvoke: (_) {
                if (_c.tourStep != null) {
                  _c.endTour();
                } else {
                  _c.leave();
                }
                return null;
              }),
            },
            child: Stack(children: [
              KeyedSubtree(key: _content, child: widget.child),
              if (_c.on) ...[
                // Nothing under the click acts: the click explains.
                Positioned.fill(
                  child: MouseRegion(
                    cursor: SystemMouseCursors.help,
                    child: GestureDetector(
                      key: const Key('help-catcher'),
                      behavior: HitTestBehavior.opaque,
                      // (the card in the layer's own space: d.localPosition; the hit test from the window: d.globalPosition)
                      onTapUp: (d) => _c.show(_locate(d.globalPosition), d.localPosition),
                    ),
                  ),
                ),
                const Positioned.fill(child: IgnorePointer(child: _HelpFrame())),
                const Positioned(top: 52, left: 0, right: 0, child: Center(child: _HelpBanner())),
              ],
              if (_c.found != null && _c.at != null) _HelpCard(found: _c.found!, at: _c.at!),
              if (_c.tourStep != null) _Tour(step: _c.tourStep!, contentKey: _content),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The screen's frame while help mode is on.
class _HelpFrame extends StatelessWidget {
  const _HelpFrame();

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    return DecoratedBox(decoration: BoxDecoration(border: Border.all(color: k.c.accent, width: 3)));
  }
}

class _HelpBanner extends StatelessWidget {
  const _HelpBanner();

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final hp = AppScope.of(context).strings.hp;
    final c = HelpScope.maybeOf(context);
    return Material(
      key: const Key('help-banner'),
      color: k.c.accent,
      borderRadius: BorderRadius.circular(k.r.m),
      elevation: 4,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: k.s.l, vertical: k.s.xs),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.help_outline_rounded, size: 18, color: k.c.accentText),
          SizedBox(width: k.s.s),
          Text(hp.modeBanner, style: k.text(k.t.body, k.c.accentText)),
          SizedBox(width: k.s.l),
          Text(hp.modeLeaveKeys, style: k.text(k.t.label, k.c.accentText.withValues(alpha: 0.8))),
          SizedBox(width: k.s.s),
          TextButton(
            key: const Key('help-leave'),
            onPressed: c?.leave,
            style: TextButton.styleFrom(foregroundColor: k.c.accentText, visualDensity: VisualDensity.compact),
            child: Text(hp.modeLeave),
          ),
        ]),
      ),
    );
  }
}

/// What a click found, by the click (kept on the screen).
class _HelpCard extends StatelessWidget {
  const _HelpCard({required this.found, required this.at});

  final HelpFound found;
  final Offset at;

  static const width = 420.0;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final hp = s.hp;
    final k = Skin.of(context);
    final size = MediaQuery.sizeOf(context);
    final f = found;
    final (title, text) = f.topic != null
        ? (hp.topicTitle(f.topic!), hp.topicText(f.topic!))
        : f.tip != null
            ? (hp.thisPart, f.tip!)
            : f.panel != null
                ? (s.panelMenuName(f.panel!), hp.panelText(f.panel!, f.tab))
                : (hp.thisPart, hp.modeNothing);
    final extraTip = f.topic != null && f.tip != null && f.tip != text ? f.tip : null;
    final panelLine = f.panel != null && (f.topic != null || f.tip != null) ? f.panel : null;
    final left = (at.dx + 16).clamp(8.0, (size.width - width - 8).clamp(8.0, double.infinity));
    final top = (at.dy + 16).clamp(8.0, (size.height - 300).clamp(8.0, double.infinity));
    return Positioned(
      left: left,
      top: top,
      width: width,
      child: Semantics(
        liveRegion: true,
        container: true,
        child: Material(
          key: const Key('help-card'),
          color: k.c.panelRaised,
          elevation: 8,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(k.r.m), side: BorderSide(color: k.c.accent)),
          child: Padding(
            padding: EdgeInsets.all(k.s.l),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(Icons.help_outline_rounded, size: 18, color: k.c.accentForeground),
                SizedBox(width: k.s.s),
                Expanded(child: Text(title, key: const Key('help-card-title'), style: k.text(k.t.bodyLarge, k.c.textPrimary).copyWith(fontWeight: FontWeight.w600))),
              ]),
              SizedBox(height: k.s.s),
              Text(text, key: const Key('help-card-text'), style: k.text(k.t.body, k.c.textPrimary, height: 1.35)),
              if (extraTip != null) ...[
                SizedBox(height: k.s.s),
                Text('${hp.thisPart}: $extraTip', key: const Key('help-card-tip'), style: k.text(k.t.bodySmall, k.c.textSecondary, height: 1.3)),
              ],
              if (panelLine != null) ...[
                SizedBox(height: k.s.m),
                Text(hp.inPanel(s.panelMenuName(panelLine)), style: k.text(k.t.label, k.c.accentForeground)),
                SizedBox(height: k.s.xxs),
                Text(hp.panelText(panelLine, f.tab), key: const Key('help-card-panel'), style: k.text(k.t.bodySmall, k.c.textSecondary, height: 1.3)),
              ],
              SizedBox(height: k.s.m),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: const Key('help-card-close'),
                  onPressed: HelpScope.maybeOf(context)?.closeCard,
                  child: Text(hp.close),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The tour's steps: what each lights (a part, a panel, or nothing: the card in the middle).
const tourTargets = <(HelpTopic?, PanelId?)>[
  (null, null),
  (HelpTopic.blackout, null),
  (HelpTopic.transport, null),
  (null, PanelId.playlist),
  (null, PanelId.nowPlaying),
  (HelpTopic.verdict, null),
  (HelpTopic.channelRow, null),
  (HelpTopic.workspaceTabs, null),
  (HelpTopic.help, null),
];

/// The tour's step over the screen: the part it talks about lit, the rest dimmed, the card by it.
class _Tour extends StatelessWidget {
  const _Tour({required this.step, required this.contentKey});

  final int step;
  final GlobalKey contentKey;

  /// The bounds of the first [HelpTarget] for [topic] / [panel] in sight, in global coordinates.
  Rect? _rectOf(HelpTopic? topic, PanelId? panel) {
    if (topic == null && panel == null) return null;
    Rect? found;
    void visit(Element e) {
      if (found != null) return;
      final w = e.widget;
      if (w is HelpTarget && ((topic != null && w.topic == topic) || (topic == null && w.panel == panel))) {
        final ro = e.renderObject;
        if (ro is RenderBox && ro.attached && ro.hasSize && ro.size.width > 0) {
          // 0.50.0 (P16): in the layer's own space (the app's zoom, AppZoom, scales the window's)
          found = ro.localToGlobal(Offset.zero, ancestor: contentKey.currentContext?.findRenderObject() as RenderBox?) & ro.size;
          return;
        }
      }
      e.visitChildren(visit);
    }

    final root = contentKey.currentContext;
    if (root is Element) root.visitChildren(visit);
    return found;
  }

  @override
  Widget build(BuildContext context) {
    final hp = AppScope.of(context).strings.hp;
    final k = Skin.of(context);
    final c = HelpScope.maybeOf(context)!;
    final steps = hp.tourSteps;
    final n = steps.length;
    final (title, text) = steps[step];
    final (topic, panel) = tourTargets[step];
    final size = MediaQuery.sizeOf(context);
    final lit = _rectOf(topic, panel)?.inflate(4);
    const w = 440.0;
    // The card beside the lit part: under it when there is room, else above it; in the middle without one.
    double left, top;
    if (lit == null) {
      left = (size.width - w) / 2;
      top = size.height / 2 - 120;
    } else {
      left = (lit.center.dx - w / 2).clamp(12.0, size.width - w - 12);
      top = lit.bottom + 12 + 230 < size.height ? lit.bottom + 12 : (lit.top - 12 - 230).clamp(12.0, size.height - 240);
      if (lit.height > size.height * 0.55) {
        // a tall panel: beside it
        top = (lit.top + 40).clamp(12.0, size.height - 240);
        left = lit.right + 12 + w < size.width ? lit.right + 12 : (lit.left - 12 - w).clamp(12.0, size.width - w - 12);
      }
    }
    return Positioned.fill(
      child: Stack(children: [
        // the dim with the lit part cut out; a click outside the card does nothing
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {},
            child: CustomPaint(painter: _DimPainter(lit, k.c.shadow.withValues(alpha: 0.55), k.c.accent)),
          ),
        ),
        Positioned(
          left: left,
          top: top,
          width: w,
          child: Semantics(
            liveRegion: true,
            container: true,
            child: Material(
              key: const Key('tour-card'),
              color: k.c.panelRaised,
              elevation: 10,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(k.r.m), side: BorderSide(color: k.c.accent)),
              child: Padding(
                padding: EdgeInsets.all(k.s.l),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(title, key: const Key('tour-title'), style: k.text(k.t.title - 2, k.c.textPrimary))),
                    Text(hp.tourStep(step + 1, n), style: k.text(k.t.label, k.c.textSecondary)),
                  ]),
                  SizedBox(height: k.s.s),
                  Text(text, key: const Key('tour-text'), style: k.text(k.t.body, k.c.textPrimary, height: 1.4)),
                  if (step == n - 1) ...[
                    SizedBox(height: k.s.s),
                    Text(hp.tourAgain, style: k.text(k.t.bodySmall, k.c.textSecondary)),
                  ],
                  SizedBox(height: k.s.l),
                  Row(children: [
                    if (step < n - 1)
                      TextButton(key: const Key('tour-skip'), onPressed: c.endTour, child: Text(hp.tourSkip)),
                    const Spacer(),
                    if (step > 0)
                      OutlinedButton(key: const Key('tour-back'), onPressed: () => c.tourTo(step - 1, n), child: Text(hp.tourBack)),
                    SizedBox(width: k.s.s),
                    FilledButton(
                      key: const Key('tour-next'),
                      autofocus: true,
                      onPressed: () => c.tourTo(step + 1, n),
                      child: Text(step == n - 1 ? hp.tourDone : hp.tourNext),
                    ),
                  ]),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

class _DimPainter extends CustomPainter {
  _DimPainter(this.hole, this.dim, this.edge);

  final Rect? hole;
  final Color dim;
  final Color edge;

  @override
  void paint(Canvas canvas, Size size) {
    final all = Path()..addRect(Offset.zero & size);
    final h = hole;
    if (h == null) {
      canvas.drawPath(all, Paint()..color = dim);
      return;
    }
    final r = RRect.fromRectAndRadius(h, const Radius.circular(6));
    canvas.drawPath(Path.combine(PathOperation.difference, all, Path()..addRRect(r)), Paint()..color = dim);
    canvas.drawRRect(r, Paint()
      ..color = edge
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3);
  }

  @override
  bool shouldRepaint(_DimPainter old) => old.hole != hole || old.dim != dim || old.edge != edge;
}

/// The Help menu's choices.
enum HelpChoice { mode, keys, tour, firstStart, guide }

/// The ? button of the title bar: the Help menu (item 10d: the tour from the Help menu too).
class HelpButton extends StatelessWidget {
  const HelpButton({super.key, required this.onKeys});

  final VoidCallback onKeys;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final hp = s.hp;
    final k = Skin.of(context);
    final c = HelpScope.maybeOf(context);
    return HelpTarget(
      topic: HelpTopic.help,
      child: ExcludeFocus(
        child: PopupMenuButton<HelpChoice>(
          key: const Key('help-menu'),
          tooltip: hp.menuTip,
          position: PopupMenuPosition.under,
          popUpAnimationStyle: AnimationStyle.noAnimation,
          icon: Icon(Icons.help_outline_rounded, size: 22, color: k.c.textSecondary),
          onSelected: (h) {
            switch (h) {
              case HelpChoice.mode:
                c?.enter();
              case HelpChoice.keys:
                onKeys();
              case HelpChoice.tour:
                c?.startTour();
              // 0.50.0 (P16, item 23b): the first start again
              case HelpChoice.firstStart:
                unawaited(showFirstStart(context, onTour: () => c?.startTour()));
              case HelpChoice.guide:
                final pdf = c?.guidePdf;
                if (pdf != null && File(pdf).existsSync()) {
                  Process.start('explorer.exe', [pdf]).then((_) {}, onError: (Object _) {});
                } else {
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(hp.guideMissing)));
                }
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem(key: const Key('help-menu-mode'), value: HelpChoice.mode, child: _MenuRow(hp.menuHelpMode, '?')),
            PopupMenuItem(key: const Key('help-menu-keys'), value: HelpChoice.keys, child: _MenuRow(hp.menuKeys, 'F1')),
            PopupMenuItem(key: const Key('help-menu-tour'), value: HelpChoice.tour, child: _MenuRow(hp.menuTour, '')),
            PopupMenuItem(key: const Key('help-menu-first-start'), value: HelpChoice.firstStart, child: _MenuRow(s.pc.menuFirstStart, '')),
            PopupMenuItem(key: const Key('help-menu-guide'), value: HelpChoice.guide, child: _MenuRow(hp.menuGuide, '')),
          ],
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow(this.text, this.keyText);

  final String text;
  final String keyText;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    return Row(children: [
      Expanded(child: Text(text)),
      SizedBox(width: k.s.xxl),
      Text(keyText, style: k.text(k.t.label, k.c.textSecondary)),
    ]);
  }
}
