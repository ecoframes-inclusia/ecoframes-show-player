// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// SPLIT HERE's dialog (P11c, the design notes of the player "Version 0.14.0 (P11c)"): after the cut was chosen
/// in the source viewer (the frame on screen, or SMART CUT's choice), the two parts' titles, the
/// intermission between them (its length, how it ends, its house music), and the gentle stop and
/// restart (part 1's fade out, part 2's overlap and fade in). Ctrl+S splits; Ctrl+Z undoes it.
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../editor/editor_frame.dart';
import 'intermission_actions.dart' show newIntermission;
import 'intermission_fields.dart';

Future<void> showSplitDialog(BuildContext context) => showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const SplitDialog(),
    );


class SplitDialog extends StatefulWidget {
  const SplitDialog({super.key});

  @override
  State<SplitDialog> createState() => _SplitDialogState();
}

class _SplitDialogState extends State<SplitDialog> {
  ShowItem? _item;
  double? _cut;
  final _title1 = TextEditingController();
  final _title2 = TextEditingController();
  // The gentle stop and restart and the intermission start from Settings > Playing films (0.20.0; before:
  // 2 s, 5 s, 2 s, 15 min, GO, still the defaults).
  final _fadeOut = TextEditingController();
  final _overlap = TextEditingController();
  final _fadeIn = TextEditingController();
  late final IntermissionValues _values;
  bool _started = false;
  bool _intermission = true;
  bool _saving = false;
  List<String> _problems = const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      final d = AppScope.of(context).workspace.state.newItems;
      String n(double v) => v == v.roundToDouble() ? '${v.round()}' : '$v';
      _fadeOut.text = n(d.fadeOutS);
      _overlap.text = n(d.overlapS);
      _fadeIn.text = n(d.fadeInS);
      _values = IntermissionValues.of(newIntermission(AppScope.of(context)));
    }
    if (_item != null) return;
    final scope = AppScope.of(context);
    final src = scope.source;
    final id = src.split?.itemId;
    final item = id == null ? null : scope.playback.state.show.items.where((i) => i.id == id).firstOrNull;
    if (item == null) return;
    _item = item;
    _cut = src.splitCut;
    final lang = scope.strings.code;
    final base = item.split?.title ?? item.displayTitle;
    final k = item.split?.part ?? 1, n = (item.split?.of ?? 1) + 1;
    _title1.text = partTitle(base, k, n, lang: lang);
    _title2.text = partTitle(base, k + 1, n, lang: lang);
  }

  @override
  void dispose() {
    for (final c in [_title1, _title2, _fadeOut, _overlap, _fadeIn]) {
      c.dispose();
    }
    _values.dispose();
    super.dispose();
  }

  double? _secs(TextEditingController c, double max) {
    final v = double.tryParse(c.text.trim().replaceAll(',', '.'));
    return v == null || v < 0 || v > max ? null : v;
  }

  bool get _valid =>
      _secs(_fadeOut, 10) != null &&
      _secs(_overlap, 60) != null &&
      _secs(_fadeIn, 10) != null &&
      _title1.text.trim().isNotEmpty &&
      _title2.text.trim().isNotEmpty &&
      (!_intermission || _values.valid);

  void _cancel() => Navigator.of(context).pop();

  Future<void> _save() async {
    if (_saving || !_valid) return;
    final scope = AppScope.of(context);
    final s = scope.strings;
    final src = scope.source;
    final item = _item!, cut = _cut!;
    final rate = src.state.frameRate;
    setState(() {
      _saving = true;
      _problems = const [];
    });
    try {
      final r = await scope.editor!.apply(SplitItem(
        item.id,
        cutS: cut,
        overlapS: _secs(_overlap, 60)!,
        fadeOutS: _secs(_fadeOut, 10)!,
        fadeInS: _secs(_fadeIn, 10)!,
        rate: rate,
        titleBefore: _title1.text.trim(),
        titleAfter: _title2.text.trim(),
        intermission: _intermission ? IntermissionPlan(config: _values.config(baseDir: scope.playback.state.show.baseDir)) : null,
        lang: s.code,
      ));
      src.splitDone(r, item.displayTitle);
      scope.playback.message = s.splitDone(item.displayTitle, _intermission ? _values.lengthS : null);
      if (mounted) Navigator.of(context).pop();
    } on EngineRefused catch (e) {
      if (mounted) setState(() => _problems = [s.msg(e.msg)]);
    } on ShowFileException catch (e) {
      if (mounted) setState(() => _problems = [for (final p in e.problems) s.showProblem(p)]);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final item = _item;
    final cut = _cut;
    if (item == null || cut == null) {
      return EditorFrame(title: s.nothingSelected, onSave: _cancel, onCancel: _cancel, saveLabel: s.close, children: const []);
    }
    final rate = scope.source.state.frameRate;
    final choice = scope.source.split?.choice ?? -1;
    final cand = choice >= 0 ? scope.source.split?.analysis?.candidates[choice] : null;
    TextField secs(Key key, TextEditingController c, String label, String hint, double max) => TextField(
          key: key,
          controller: c,
          decoration: InputDecoration(
            labelText: label,
            helperText: hint,
            helperMaxLines: 2,
            errorText: _secs(c, max) == null ? s.secondsProblem(max) : null,
          ),
          onChanged: (_) => setState(() {}),
        );
    return EditorFrame(
      title: s.splitDialogTitle(item.displayTitle),
      subtitle: s.timecodeOf(cut, rate),
      onSave: _save,
      onCancel: _cancel,
      saveLabel: s.splitSave,
      canSave: _valid,
      saving: _saving,
      problems: _problems,
      width: 900,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(s.splitCutLine(cut, rate, cand), key: const Key('split-cut'), style: k.text(k.t.bodyLarge, k.c.textPrimary)),
        ),
        FieldPair(
          TextField(
            key: const Key('split-title1'),
            controller: _title1,
            autofocus: true,
            decoration: InputDecoration(labelText: s.splitPartTitle(1)),
            onChanged: (_) => setState(() {}),
          ),
          TextField(
            key: const Key('split-title2'),
            controller: _title2,
            decoration: InputDecoration(labelText: s.splitPartTitle(2)),
            onChanged: (_) => setState(() {}),
          ),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          CheckboxListTile(
            key: const Key('split-intermission'),
            contentPadding: EdgeInsets.zero,
            value: _intermission,
            title: Text(s.splitIntermission),
            subtitle: Text(_intermission ? s.splitIntermissionOn : s.splitIntermissionOff),
            onChanged: (v) => setState(() => _intermission = v ?? true),
          ),
          if (_intermission) IntermissionFields(values: _values, onChanged: () => setState(() {})),
        ]),
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(s.splitGentle, style: k.text(k.t.label, k.c.textSecondary)),
          SizedBox(height: k.s.xs),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: secs(const Key('split-fade-out'), _fadeOut, s.splitFadeOut, s.splitFadeOutHint, 10)),
            SizedBox(width: k.s.xl),
            Expanded(child: secs(const Key('split-overlap'), _overlap, s.splitOverlap, s.splitOverlapHint, 60)),
            SizedBox(width: k.s.xl),
            Expanded(child: secs(const Key('split-fade-in'), _fadeIn, s.splitFadeIn, s.splitFadeInHint, 10)),
          ]),
        ]),
        Text(s.splitUndoNote, style: k.text(k.t.bodySmall, k.c.textSecondary)),
      ],
    );
  }
}
