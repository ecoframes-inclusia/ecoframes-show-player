// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart' show inFieldButtons;
import '../../ui/dialog_footer.dart';

/// The frame of the item editor and the settings dialog (P3b): the title, the fields (scrolling),
/// the problems not tied to a field, and BLACKOUT, Cancel and Save. Esc cancels and Ctrl+S saves
/// from anywhere in it; in a text field every other key is text, elsewhere B is BLACKOUT (app.dart).
class EditorFrame extends StatelessWidget {
  const EditorFrame({
    super.key,
    required this.title,
    this.subtitle,
    required this.children,
    required this.onSave,
    required this.onCancel,
    required this.saveLabel,
    this.canSave = true,
    this.saving = false,
    this.problems = const [],
    this.width = 860,
    this.saveKey = 'Ctrl+S',
  });

  final String title;
  final String? subtitle;
  final List<Widget> children;
  final VoidCallback onSave;
  final VoidCallback onCancel;
  final String saveLabel;
  final bool canSave;
  final bool saving;

  /// Shown above the buttons: refusals and problems no field shows.
  final List<String> problems;
  final double width;

  /// The save button's key, in its tooltip (0.17.0: no key is written on a button): Ctrl+S, or Enter
  /// for the short questions (apply T, send the PIN, an intermission now).
  final String saveKey;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final k = Skin.of(context);
    final c = k.c;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): onCancel,
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () {
          if (canSave && !saving) onSave();
        },
      },
      child: Dialog(
        backgroundColor: c.panelRaised,
        insetPadding: EdgeInsets.all(k.s.xxl),
        child: SizedBox(
          width: width,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(k.s.xxl, k.s.xl + k.s.xs, k.s.xxl, 0),
                child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(title, overflow: TextOverflow.ellipsis, style: k.text(k.t.heading, c.textPrimary)),
                    ),
                  ),
                  if (subtitle != null) Text(subtitle!, style: k.text(k.t.label, c.textSecondary)),
                ]),
              ),
              SizedBox(height: k.s.xl),
              Flexible(
                child: SingleChildScrollView(
                  padding: EdgeInsets.symmetric(horizontal: k.s.xxl),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    // 0.49.0 (item 31, fix 10): 12 px between rows, as every window
                    for (final c in children) Padding(padding: EdgeInsets.only(bottom: k.s.l), child: c),
                  ]),
                ),
              ),
              if (problems.isNotEmpty)
                Semantics(
                  liveRegion: true,
                  child: Container(
                    key: const Key('editor-problems'),
                    margin: EdgeInsets.fromLTRB(k.s.xxl, 0, k.s.xxl, k.s.l),
                    padding: EdgeInsets.all(k.s.m + k.s.xxs),
                    decoration: BoxDecoration(border: Border.all(color: c.danger), borderRadius: BorderRadius.circular(k.r.m)),
                    child: Text(problems.join('\n'), style: k.text(k.t.bodySmall, c.danger)),
                  ),
                ),
              // 0.49.0 (item 31, fix 2): the shared footer (a divider above it, 40 px buttons).
              DialogFooter(
                hint: s.editorKeysHint,
                cancel: DialogFooter.cancelButton(context, s.cancel, onCancel),
                primary: DialogFooter.primaryButton(context, saveLabel, canSave && !saving ? onSave : null,
                    key: const Key('editor-save'), keyName: saveKey),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Two fields side by side.
class FieldPair extends StatelessWidget {
  const FieldPair(this.left, this.right, {super.key});

  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: left),
        SizedBox(width: Skin.of(context).s.xl),
        Expanded(child: right),
      ]);
}

/// The arrow of the editors' drop-down fields, drawn (the same in the golden tests, where the
/// Material icon font is not loaded).
class DropArrow extends StatelessWidget {
  const DropArrow({super.key});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 24,
        height: 24,
        child: Center(
            child: SizedBox(width: 12, height: 7, child: CustomPaint(painter: _ArrowPainter(Skin.of(context).c.accentForeground)))),
      );
}

class _ArrowPainter extends CustomPainter {
  const _ArrowPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close();
    canvas.drawPath(p, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_ArrowPainter oldDelegate) => oldDelegate.color != color;
}

/// A path shown in a field's frame with its buttons (the film, the holding picture). [warn]: the
/// helper is a lock note (amber).
class PathField extends StatelessWidget {
  const PathField(
      {super.key, required this.label, required this.path, required this.buttons, this.error, this.helper, this.warn = false, this.empty = ''});

  final String label;
  final String? path;
  final List<Widget> buttons;
  final String? error;
  final String? helper;
  final bool warn;
  final String empty;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    return InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          errorText: error,
          helperText: helper,
          helperMaxLines: 2,
          helperStyle: warn ? k.text(k.t.label, k.c.warning) : null,
        ),
        child: Row(children: [
          Expanded(
            child: Text(path == null || path!.isEmpty ? empty : path!,
                overflow: TextOverflow.ellipsis,
                style: k.text(k.t.body, path == null || path!.isEmpty ? k.c.textSecondary : k.c.textPrimary)),
          ),
          // 0.49.0 (item 31, fix 5): every button inside the frame is 26 px (the field keeps its height)
          for (final b in buttons) Padding(padding: EdgeInsets.only(left: k.s.m), child: inFieldButtons(context, b)),
        ]),
    );
  }
}
