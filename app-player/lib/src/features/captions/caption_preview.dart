// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The cues of one caption list as the phones get them (0.36.0, P12c; ADR-0026): the time, the speaker, the two
/// lines, sound and music marked, what the cleaning changed and every warning of the norms (too fast, too short or
/// long, an overlap, a long line), only the cues with a warning on request.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/chips.dart';

Future<void> showCaptionPreview(BuildContext context, ShowItem item, CaptionChoice choice) => showDialog<void>(
      context: context,
      builder: (_) => CaptionPreviewDialog(item: item, choice: choice),
    );

String captionTime(int ms) {
  final h = ms ~/ 3600000, m = ms ~/ 60000 % 60, s = ms ~/ 1000 % 60, f = ms % 1000;
  String two(int v) => v.toString().padLeft(2, '0');
  return '$h:${two(m)}:${two(s)}.${f.toString().padLeft(3, '0')}';
}

class CaptionPreviewDialog extends StatefulWidget {
  const CaptionPreviewDialog({super.key, required this.item, required this.choice, this.prepared});

  final ShowItem item;
  final CaptionChoice choice;

  /// Given (tests); else made now.
  final PreparedCaption? prepared;

  @override
  State<CaptionPreviewDialog> createState() => _CaptionPreviewDialogState();
}

class _CaptionPreviewDialogState extends State<CaptionPreviewDialog> {
  PreparedCaption? _p;
  bool _only = false;

  @override
  void initState() {
    super.initState();
    _p = widget.prepared;
    if (_p == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final cc = AppScope.of(context).captions;
        if (cc == null) return;
        final p = await cc.prepareOne(widget.item, widget.choice);
        if (mounted) setState(() => _p = p);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final t = scope.strings.cc;
    final k = Skin.of(context);
    final c = k.c;
    final p = _p;
    final small = k.text(k.t.bodySmall, c.textSecondary);
    final byCue = <int, List<CaptionWarning>>{};
    for (final w in p?.warnings ?? const <CaptionWarning>[]) {
      (byCue[w.cue] ??= []).add(w);
    }
    final cues = p?.list?.cues ?? const <PhoneCue>[];
    final shown = [for (final (i, q) in cues.indexed) if (!_only || byCue.containsKey(i + 1)) (i + 1, q)];
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).pop()},
      child: Dialog(
        backgroundColor: c.panelRaised,
        insetPadding: EdgeInsets.all(k.s.xxl),
        child: SizedBox(
          width: 900,
          child: Padding(
            padding: EdgeInsets.all(k.s.xl),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Semantics(
                header: true,
                child: Text(t.previewTitle(widget.choice.label.isEmpty ? (widget.choice.lang ?? '?') : widget.choice.label),
                    overflow: TextOverflow.ellipsis, style: k.text(k.t.heading, c.textPrimary)),
              ),
              SizedBox(height: k.s.s),
              if (p == null)
                Text(t.reading, key: const Key('caption-preview-reading'), style: small)
              else if (p.list == null)
                StatusChip(t.problem(p.error ?? '?'), tone: Tone.danger, textKey: const Key('caption-preview-problem'))
              else ...[
                Wrap(spacing: k.s.s, runSpacing: k.s.xs, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(t.listLine(cues.length, p.bytes?.length ?? 0, p.list!.lang, widget.choice.kind), key: const Key('caption-preview-line'), style: small),
                  if (p.error != null) StatusChip(t.problem(p.error!), tone: Tone.danger),
                  StatusChip(p.warnings.isEmpty ? t.noWarnings : t.warnings(p.warnings.length),
                      tone: p.warnings.isEmpty ? Tone.success : Tone.warning, textKey: const Key('caption-preview-warnings')),
                ]),
                if (p.notes?.any == true) Text(t.notes(p.notes!.toJson()), style: small),
                Row(children: [
                  Checkbox(key: const Key('caption-preview-only'), value: _only, onChanged: (v) => setState(() => _only = v ?? false)),
                  Text(t.onlyWarnings, style: k.text(k.t.body, c.textPrimary)),
                ]),
                Flexible(
                  child: Container(
                    decoration: BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(k.r.m), border: Border.all(color: c.border)),
                    child: ListView.builder(
                      key: const Key('caption-preview-list'),
                      shrinkWrap: true,
                      itemCount: shown.length,
                      itemBuilder: (_, j) {
                        final (n, q) = shown[j];
                        final ws = byCue[n] ?? const <CaptionWarning>[];
                        final kind = t.cueKind(q.kind);
                        return Padding(
                          padding: EdgeInsets.symmetric(horizontal: k.s.m, vertical: k.s.xs),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            SizedBox(width: 44, child: Text('$n', style: small)),
                            SizedBox(width: 200, child: Text('${captionTime(q.startMs)} → ${captionTime(q.endMs)}', style: small.copyWith(fontFamily: 'Consolas'))),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                if (q.speaker.isNotEmpty || kind.isNotEmpty) Text([q.speaker, if (kind.isNotEmpty) '($kind)'].where((x) => x.isNotEmpty).join(' '), style: small),
                                Text(q.text, style: k.text(k.t.body, c.textPrimary)),
                                for (final w in ws) Text('${t.warningName(w.code)}: ${t.warningValue(w)}', style: k.text(k.t.bodySmall, c.warning)),
                              ]),
                            ),
                          ]),
                        );
                      },
                    ),
                  ),
                ),
              ],
              SizedBox(height: k.s.m),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(key: const Key('caption-preview-close'), onPressed: () => Navigator.of(context).pop(), child: Text(t.close)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
