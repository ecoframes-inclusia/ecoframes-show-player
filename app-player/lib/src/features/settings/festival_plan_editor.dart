// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.48.0 (P14, our item 15): Settings > Languages for guests, the festival plan's editor: the headphone
/// languages in order (up, down, remove; a language and its kind to add), and the language the hall's speaker plays.
/// Phones get every language a film has; that needs no setting. Kept on this laptop (workspace.json).
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/language_names.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../editor/editor_frame.dart' show DropArrow;

/// The kinds a plan's line may name (the recogniser's roles); '' = the language's main version.
const planRoles = ['', 'original', 'ad', 'hoh', 'kids', 'easy'];

class FestivalPlanEditor extends StatefulWidget {
  const FestivalPlanEditor({super.key, required this.plan, required this.onChanged});

  final FestivalPlan plan;
  final ValueChanged<FestivalPlan> onChanged;

  @override
  State<FestivalPlanEditor> createState() => _FestivalPlanEditorState();
}

class _FestivalPlanEditorState extends State<FestivalPlanEditor> {
  String _lang = 'ell';
  String _role = '';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final us = s.us;
    final k = Skin.of(context);
    final el = s.code == 'el';
    final plan = widget.plan;
    final h = plan.headphones;
    // the languages by their name in the UI language (one per name: zho and cmn are both Chinese)
    final names = <String, String>{};
    for (final c in languageNames.keys) {
      final n = languageName(c, el: el)!;
      if (!names.containsValue(n)) names[c] = n;
    }
    final codes = names.keys.toList()..sort((a, b) => names[a]!.compareTo(names[b]!));
    void set(List<PlanLanguage> l) => widget.onChanged(plan.copyWith(headphones: l));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(us.planHeadphones, style: k.text(k.t.body, k.c.textPrimary).copyWith(fontWeight: FontWeight.w600)),
      SizedBox(height: k.s.xs),
      if (h.isEmpty) Text(us.planEmpty, key: const Key('plan-empty'), style: k.text(k.t.bodySmall, k.c.textSecondary)),
      for (final (i, e) in h.indexed)
        Padding(
          key: Key('plan-row-$i'),
          padding: EdgeInsets.only(bottom: k.s.xxs),
          child: Row(children: [
            SizedBox(width: 28, child: Text('${i + 1}.', style: k.text(k.t.body, k.c.textSecondary))),
            Expanded(child: Text(us.planLine(e), style: k.text(k.t.body, k.c.textPrimary))),
            if (i < 4) Text(us.planSlotNote(i), style: k.text(k.t.caption, k.c.textSecondary)),
            SizedBox(width: k.s.s),
            IconButton(
              key: Key('plan-up-$i'),
              tooltip: us.planUp,
              visualDensity: VisualDensity.compact,
              onPressed: i == 0 ? null : () => set([...h]..insert(i - 1, h[i])..removeAt(i + 1)),
              icon: const Icon(Icons.arrow_upward_rounded, size: 18),
            ),
            IconButton(
              key: Key('plan-down-$i'),
              tooltip: us.planDown,
              visualDensity: VisualDensity.compact,
              onPressed: i == h.length - 1 ? null : () => set([...h]..insert(i + 2, h[i])..removeAt(i)),
              icon: const Icon(Icons.arrow_downward_rounded, size: 18),
            ),
            IconButton(
              key: Key('plan-remove-$i'),
              tooltip: us.planRemove,
              visualDensity: VisualDensity.compact,
              onPressed: () => set([...h]..removeAt(i)),
              icon: const Icon(Icons.close_rounded, size: 18),
            ),
          ]),
        ),
      SizedBox(height: k.s.s),
      Row(children: [
        SizedBox(
          width: 220,
          child: DropdownButtonFormField<String>(
            key: const Key('plan-add-lang'),
            initialValue: _lang,
            isExpanded: true,
            icon: const DropArrow(),
            decoration: InputDecoration(isDense: true, labelText: us.planLanguage),
            items: [for (final c in codes) DropdownMenuItem(value: c, child: Text(names[c]!, overflow: TextOverflow.ellipsis))],
            onChanged: (v) => setState(() => _lang = v ?? _lang),
          ),
        ),
        SizedBox(width: k.s.m),
        SizedBox(
          width: 240,
          child: DropdownButtonFormField<String>(
            key: const Key('plan-add-role'),
            initialValue: _role,
            isExpanded: true,
            icon: const DropArrow(),
            decoration: InputDecoration(isDense: true, labelText: us.planKind),
            items: [for (final r in planRoles) DropdownMenuItem(value: r, child: Text(us.planRole(r), overflow: TextOverflow.ellipsis))],
            onChanged: (v) => setState(() => _role = v ?? ''),
          ),
        ),
        SizedBox(width: k.s.m),
        SkinButton(
          focusable: true,
          key: const Key('plan-add'),
          label: us.planAdd,
          icon: Icons.add_rounded,
          onPressed: h.contains(PlanLanguage(_lang, role: _role)) ? null : () => set([...h, PlanLanguage(_lang, role: _role)]),
        ),
      ]),
      SizedBox(height: k.s.l),
      Text(us.planSpeaker, style: k.text(k.t.body, k.c.textPrimary).copyWith(fontWeight: FontWeight.w600)),
      SizedBox(height: k.s.xs),
      SizedBox(
        width: 320,
        child: DropdownButtonFormField<String>(
          key: ValueKey('plan-speaker-${plan.speaker}'),
          initialValue: names.containsKey(plan.speaker) || plan.speaker.isEmpty ? plan.speaker : '',
          isExpanded: true,
          icon: const DropArrow(),
          decoration: const InputDecoration(isDense: true),
          items: [
            DropdownMenuItem(value: '', child: Text(us.planSpeakerHall)),
            for (final c in codes) DropdownMenuItem(value: c, child: Text(names[c]!, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => widget.onChanged(plan.copyWith(speaker: v ?? '')),
        ),
      ),
      SizedBox(height: k.s.m),
      Text(us.planPhonesNote, style: k.text(k.t.bodySmall, k.c.textSecondary)),
      Text(us.planFilmsNote, style: k.text(k.t.bodySmall, k.c.textSecondary)),
    ]);
  }
}
