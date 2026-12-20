// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The slides' look as fields (0.44.0, P12m; the design notes of the player "Version 0.44.0 (P12m)"): the logo and
/// the background picture (Choose, Clear), the background, text and lines colours (`#RRGGBB`, a swatch
/// beside each), the scrim over the picture, and Preview (the holding slide and the intermission slide as
/// the projector will show them). Settings > Picture and projector edits the show file's look with them, the venue
/// editor a hall's. Each field is a text controller (a path or the text typed); an empty field shows what
/// the venue gives in its place ([inherited]).
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/strings.dart';
import '../../theme/skin.dart';
import '../editor/edit_commands.dart';
import '../editor/editor_frame.dart' show FieldPair, PathField;
import '../safety/confirm.dart' show KeyedDialog;

class SlideLookFields extends StatelessWidget {
  const SlideLookFields({
    super.key,
    required this.keyPrefix,
    required this.controller,
    required this.onChanged,
    this.problemOf,
    this.inherited = const {},
    this.enabled = true,
    this.preview,
  });

  /// The widgets' keys: `<keyPrefix>-slide_look.<key>` (`settings-slide_look.logo`, `venue-slide_look.text`).
  final String keyPrefix;

  /// The field of a look key (`logo`, `background_picture`, `background`, `text`, `accent`, `scrim`).
  final TextEditingController Function(String key) controller;

  /// A field changed (typed, chosen or cleared).
  final void Function(String key) onChanged;

  /// The problem of a key (the file's rules, in the operator's language); null = none.
  final String? Function(String key)? problemOf;

  /// What the venue gives for a key the show leaves empty (the look's JSON: paths, `#RRGGBB`, the scrim).
  final Map<String, Object?> inherited;
  final bool enabled;

  /// Makes the holding slide and the intermission slide with the look as typed; null = no Preview.
  final Future<List<Uint8List>> Function(Map<String, Object?> look)? preview;

  /// The look as the fields have it (empty fields left out).
  Map<String, Object?> look() => {
        for (final k in SlideLook.keys)
          if (_fieldKeys.contains(k) && controller(k).text.trim().isNotEmpty)
            k: k == 'scrim' ? (int.tryParse(controller(k).text.trim()) ?? controller(k).text.trim()) : controller(k).text.trim(),
      };

  static const _fieldKeys = {'logo', 'background_picture', 'background', 'text', 'accent', 'scrim'};

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final se = s.se;
    final k = Skin.of(context);

    Widget pathField(String key, String label, String hint) {
      final c = controller(key);
      final from = inherited[key];
      Future<void> choose() async {
        final files = await scope.editor?.pickFiles(PickKind.picture) ?? const <String>[];
        if (files.isEmpty) return;
        c.text = files.first.replaceAll(r'\', '/');
        onChanged(key);
      }

      return PathField(
        key: Key('$keyPrefix-slide_look.$key'),
        label: label,
        path: c.text.trim().isEmpty ? null : fileName(c.text.trim()),
        empty: from is String ? se.lookFromVenue(fileName(from)) : se.lookNone,
        helper: hint,
        error: problemOf?.call(key),
        buttons: [
          OutlinedButton(
              key: Key('$keyPrefix-slide_look.$key-choose'),
              onPressed: enabled && scope.editor != null ? choose : null,
              child: Text(s.choose)),
          TextButton(
            key: Key('$keyPrefix-slide_look.$key-clear'),
            onPressed: enabled && c.text.trim().isNotEmpty
                ? () {
                    c.clear();
                    onChanged(key);
                  }
                : null,
            child: Text(s.clear),
          ),
        ],
      );
    }

    Widget textField(String key, String label, String hint, {bool colour = true}) {
      final c = controller(key);
      final from = inherited[key];
      final swatch = colour ? SlideLook.parseColour(c.text.trim().isEmpty ? from : c.text) : null;
      return TextField(
        key: Key('$keyPrefix-slide_look.$key'),
        controller: c,
        enabled: enabled,
        decoration: InputDecoration(
          labelText: label,
          helperText: hint,
          helperMaxLines: 2,
          hintText: from == null ? null : se.lookFromVenue('$from'),
          errorText: problemOf?.call(key),
          errorMaxLines: 3,
          suffixIcon: swatch == null
              ? null
              : Padding(
                  padding: EdgeInsets.all(k.s.s),
                  child: ExcludeSemantics(
                    child: Container(
                      key: Key('$keyPrefix-slide_look.$key-swatch'),
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        // the operator's own colour (data, not the skin's)
                        color: Color.fromARGB(255, (swatch >> 16) & 0xFF, (swatch >> 8) & 0xFF, swatch & 0xFF),
                        border: Border.all(color: k.c.border),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ),
        ),
        onChanged: (_) => onChanged(key),
      );
    }

    // The text colour as the slides will use it (a colour too close to the background is replaced).
    final merged = <String, Object?>{...inherited, ...look()};
    final parsed = SlideLook.parse(merged, []);
    final style = parsed == null ? null : SlideStyle.of(parsed);
    final replaced = style != null && style.textReplaced;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      pathField('logo', se.lookLogo, se.lookLogoHint),
      SizedBox(height: k.s.m),
      pathField('background_picture', se.lookPicture, se.lookPictureHint),
      SizedBox(height: k.s.m),
      FieldPair(textField('background', se.lookBackground, se.lookColourHint), textField('text', se.lookText, se.lookColourHint)),
      SizedBox(height: k.s.m),
      FieldPair(textField('accent', se.lookAccent, se.lookAccentHint), textField('scrim', se.lookScrim, se.lookScrimHint, colour: false)),
      if (replaced) ...[
        SizedBox(height: k.s.s),
        Text(
          se.lookTextReplaced(SlideLook.colourText(parsed!.text ?? SlideStyle.standard.text), SlideLook.colourText(style.text)),
          key: Key('$keyPrefix-slide_look-replaced'),
          style: k.text(k.t.bodySmall, k.c.warning),
        ),
      ],
      if (preview != null) ...[
        SizedBox(height: k.s.m),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            key: Key('$keyPrefix-slide_look-preview'),
            onPressed: () => showSlidePreview(context, () => preview!(look())),
            icon: const Icon(Icons.slideshow_outlined, size: 18),
            label: Text(se.lookPreview),
          ),
        ),
      ],
    ]);
  }
}

/// The Preview: the two slides [make] makes, side by side (one under the other in a narrow window).
Future<void> showSlidePreview(BuildContext context, Future<List<Uint8List>> Function() make) {
  final s = AppScope.of(context).strings;
  return showDialog<void>(context: context, builder: (ctx) => _SlidePreview(make: make, strings: s));
}

class _SlidePreview extends StatefulWidget {
  const _SlidePreview({required this.make, required this.strings});

  final Future<List<Uint8List>> Function() make;
  final AppStrings strings;

  @override
  State<_SlidePreview> createState() => _SlidePreviewState();
}

class _SlidePreviewState extends State<_SlidePreview> {
  late final Future<List<Uint8List>> _pngs = widget.make();

  @override
  Widget build(BuildContext context) {
    final se = widget.strings.se;
    final k = Skin.of(context);
    void close() => Navigator.of(context).pop();
    return KeyedDialog(
      key: const Key('slide-look-preview'),
      title: se.lookPreviewTitle,
      onYes: close,
      onNo: close,
      actions: [FilledButton(onPressed: close, child: Text(widget.strings.close))],
      body: SizedBox(
        width: 900,
        child: FutureBuilder<List<Uint8List>>(
          future: _pngs,
          builder: (context, snap) {
            if (snap.hasError) return Text(se.lookPreviewFailed('${snap.error}'), style: k.text(k.t.body, k.c.warning));
            if (!snap.hasData) return const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()));
            final pngs = snap.data!;
            return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(spacing: k.s.m, runSpacing: k.s.m, children: [
                for (final (i, png) in pngs.indexed)
                  Semantics(
                    image: true,
                    label: i == 0 ? se.lookPreviewHolding : se.lookPreviewIntermission,
                    child: SizedBox(width: 440, child: Image.memory(png, fit: BoxFit.contain, gaplessPlayback: true)),
                  ),
              ]),
              SizedBox(height: k.s.m),
              Text(se.lookPreviewNote, style: k.text(k.t.bodySmall, k.c.textSecondary)),
            ]);
          },
        ),
      ),
    );
  }
}
