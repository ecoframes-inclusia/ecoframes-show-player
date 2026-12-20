// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, item 21; our choices of 2026-10-26 "as drawn"): what the one Inspector shows the same way in
/// the docked panel (edit_panel.dart) and in the window (item_editor.dart):
///
/// - the SUMMARY at the top: the film's thumbnail, title, length and file; one sentence of what this film will do
///   (This film: starts by itself at 22:00 - 16 languages (4 to headphones, all to phones) - Greek subtitles at the
///   bottom - then the next film gets ready) and a Ready chip; when something is wrong, its problems listed there, each
///   with a link to its section;
/// - few choices as BUTTONS with the playlist's words ([ChoiceWrap]: How does it start? What happens at the end?);
/// - SUBTITLES BY LANGUAGE ([SubShiftRow]: Bottom: Greek, Earlier / Later 0.1 s, Shift 1 s, the current shift).
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/day_strings.dart';
import '../../l10n/language_names.dart';
import '../../l10n/strings.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';
import '../playlist/item_readiness.dart';

/// How a film starts, as the Inspector's buttons say it.
enum StartChoice { byHand, byItself, goAtTime }

StartChoice startChoiceOf(Object? startAt, Object? startMode) => startAt == null || '$startAt'.trim().isEmpty
    ? StartChoice.byHand
    : (startMode == StartMode.auto.json ? StartChoice.byItself : StartChoice.goAtTime);

/// The language of subtitle track [r] of [d] (ISO 639-3), from the film's own track or the file's name (river.el.srt);
/// null = none chosen; '' = a track whose language is not known.
String? subtitleLanguageCode(ItemDraft d, SubRole r, ShowItem item) {
  final c = d.trackChoice(r);
  switch (c.source) {
    case SubSource.none:
      return null;
    case SubSource.film:
      return _code(c.film!.lang) ?? '';
    case SubSource.file:
      final subs = d.subtitles;
      final i = c.file!;
      return i < subs.length ? (_fromName(subs[i]) ?? '') : '';
    case SubSource.auto:
      final rec = FilmTracksRecord.of(item)?.subtitle;
      return _code('${rec?['language'] ?? ''}') ?? '';
  }
}

String? _code(String? lang) {
  final k = subLangKey(lang);
  if (k == null) return null;
  final base = k.split('-').first;
  return languageNames.containsKey(base) ? base : null;
}

String? _fromName(String path) {
  final name = fileName(path).toLowerCase();
  final parts = name.split(RegExp(r'[._\- ]+'));
  if (parts.length < 2) return null;
  for (var i = parts.length - 2; i >= 0; i--) {
    final p = parts[i];
    if (p.length < 2 || p.length > 3 || !RegExp(r'^[a-z]+$').hasMatch(p)) continue;
    final c = _code(p);
    if (c != null) return c;
  }
  return null;
}

/// A language code's name in the UI language (item 16); [DayText.anotherLanguage] for one not known.
String languageWords(AppStrings s, String code) =>
    code.isEmpty ? s.dy.anotherLanguage : (languageName(code, el: s.code == 'el') ?? code);

/// The summary's one sentence for [item] ([d]: the window's draft, else the item as saved).
String inspectorSentence(AppStrings s, ShowItem item, {ItemDraft? draft}) {
  final dy = s.dy;
  final d = draft ?? ItemDraft(item);
  final parts = <String>[];
  final at = '${d['start_at'] ?? ''}';
  final how = switch (startChoiceOf(d['start_at'], d['start_mode'])) {
    StartChoice.byHand => StartHow.byHand,
    StartChoice.byItself => StartHow.byItselfAt,
    StartChoice.goAtTime => StartHow.goAt,
  };
  final first = dy.startHow(how, at);
  parts.add(first.substring(0, 1).toLowerCase() + first.substring(1));
  final rec = FilmTracksRecord.of(item);
  if (rec == null || rec.broadcasts.isEmpty) {
    parts.add(dy.soundNotRead);
  } else {
    parts.add(dy.languages(rec.broadcasts.length, rec.broadcasts.where((b) => b['auracast'] != false).length));
  }
  String? lang(SubRole r) {
    final c = subtitleLanguageCode(d, r, item);
    return c == null ? null : languageWords(s, c);
  }

  parts.add(dy.subtitlesAt(lang(SubRole.bottom), lang(SubRole.top)));
  final end = EndAction.fromJson('${d['end_action']}') ?? EndAction.holding;
  parts.add(dy.after(switch (end) {
    EndAction.next => AfterIt.nextPlays,
    EndAction.cueNext => AfterIt.getsReady,
    EndAction.hold => AfterIt.lastFrame,
    EndAction.black => AfterIt.black,
    EndAction.holding => AfterIt.holding,
  }));
  return dy.sentence(parts);
}

/// The summary at the Inspector's top.
class InspectorSummary extends StatelessWidget {
  const InspectorSummary(
      {super.key, required this.item, this.draft, required this.onGoTo, this.compact = false, this.bare = false, this.trailing = const []});

  final ShowItem item;

  /// The window's draft (what the sentence describes before Save).
  final ItemDraft? draft;
  final void Function(InspectorSection section) onGoTo;

  /// The docked panel: one line of facts, the sentence on two lines at most.
  final bool compact;

  /// 0.50.0 (P16, item 21 turned on): with [compact], only the line's row (no frame of its own): the docked panel puts
  /// it in its tab row, so the fields keep their rows (nothing scrolls in Setup at 1366 x 768 to 1920 x 1080).
  final bool bare;

  /// After the chip: the button that moves the Inspector (to a window / to the panel).
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final dy = s.dy;
    final k = Skin.of(context);
    final c = k.c;
    final st = scope.playback.state;
    final ready = itemReadiness(scope, item);
    final thumb = item.isIntermission || item.film.isEmpty ? null : scope.thumbs.of(st.show.resolve(item.film));
    final len = measuredLength(scope, item);
    final planned = plannedLength(item);
    final lengthS = item.outS != null ? planned : (len == null ? planned : (len - (item.inS ?? 0)).round());
    final facts = [
      if (lengthS != null) lengthWords(lengthS),
      item.film.isEmpty ? dy.noFile : fileName(item.film),
    ].join('  ·  ');
    final sentence = item.isIntermission ? s.intermissionRowLine(item.intermission!) : inspectorSentence(s, item, draft: draft);
    if (compact) {
      // The docked panel keeps its rows for the fields (nothing scrolls in Setup at 1366 x 768): one line, the
      // title, length, file and the problems in its tooltip; the chip goes to the first problem's section.
      final tip = [
        '${item.displayTitle}  ·  $facts',
        sentence,
        for (final p in ready.problems) dy.chipTip(p.what, p.todo),
      ].join('\n');
      final chip = ReadinessChip(ready: ready, textKey: const Key('inspector-ready'));
      final line = Row(children: [
          Expanded(
            child: Tooltip(
              message: tip,
              child: Text(sentence,
                  key: const Key('inspector-sentence'), maxLines: 1, overflow: TextOverflow.ellipsis, style: k.text(k.t.bodySmall, c.textPrimary)),
            ),
          ),
          SizedBox(width: k.s.s),
          if (ready.problems.isEmpty)
            chip
          else
            Semantics(
              button: true,
              label: '${ready.words}. ${dy.goTo(dy.section(ready.problems.first.section))}',
              child: InkWell(key: const Key('inspector-goto-0'), onTap: () => onGoTo(ready.problems.first.section), child: chip),
            ),
          ...trailing,
        ]);
      if (bare) return KeyedSubtree(key: const Key('inspector-summary'), child: line);
      return Container(
        key: const Key('inspector-summary'),
        padding: EdgeInsets.fromLTRB(k.s.m, k.s.xxs, k.s.m, k.s.xxs),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.border))),
        child: line,
      );
    }
    return Container(
      key: const Key('inspector-summary'),
      padding: EdgeInsets.fromLTRB(k.s.m, k.s.s, k.s.m, k.s.s),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.border))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: compact ? 64 : 96,
            height: compact ? 36 : 54,
            decoration: BoxDecoration(color: c.picture, border: Border.all(color: c.border), borderRadius: BorderRadius.circular(k.r.s)),
            clipBehavior: Clip.antiAlias,
            child: thumb == null
                ? Icon(item.isIntermission ? Icons.local_cafe_outlined : Icons.movie_outlined, size: 18, color: c.textDisabled)
                : Image.memory(thumb, fit: BoxFit.cover, gaplessPlayback: true, cacheWidth: 192, excludeFromSemantics: true),
          ),
          SizedBox(width: k.s.m),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(item.displayTitle,
                  key: const Key('inspector-title'),
                  maxLines: compact ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: k.text(compact ? k.t.body : k.t.title, c.textPrimary)),
              Text(facts, key: const Key('inspector-facts'), maxLines: 1, overflow: TextOverflow.ellipsis, style: k.text(k.t.caption, c.textSecondary)),
              SizedBox(height: k.s.xxs),
              Text(sentence,
                  key: const Key('inspector-sentence'),
                  maxLines: compact ? 2 : 3,
                  overflow: TextOverflow.ellipsis,
                  style: k.text(compact ? k.t.bodySmall : k.t.body, c.textPrimary)),
            ]),
          ),
          SizedBox(width: k.s.m),
          ReadinessChip(ready: ready, textKey: const Key('inspector-ready')),
          ...trailing,
        ]),
        if (ready.problems.isNotEmpty) ...[
          SizedBox(height: k.s.xs),
          for (final (i, p) in ready.problems.take(compact ? 2 : 4).indexed)
            Row(key: Key('inspector-problem-$i'), children: [
              Icon(toneSymbol(p.fix ? Tone.danger : Tone.warning), size: 14, color: p.fix ? c.danger : c.warning),
              SizedBox(width: k.s.xs),
              Expanded(
                child: Tooltip(
                  message: dy.chipTip(p.what, p.todo),
                  child: Text(p.what, maxLines: 1, overflow: TextOverflow.ellipsis, style: k.text(k.t.caption, c.textPrimary)),
                ),
              ),
              TextButton(
                key: Key('inspector-goto-$i'),
                style: TextButton.styleFrom(padding: EdgeInsets.symmetric(horizontal: k.s.s), minimumSize: const Size(0, 26)),
                onPressed: () => onGoTo(p.section),
                child: Text(dy.goTo(dy.section(p.section))),
              ),
            ]),
        ],
      ]),
    );
  }
}

/// A few choices as toggle buttons that wrap in a narrow panel (the shared toggles' look: ButtonKind.toggle).
class ChoiceWrap<T> extends StatelessWidget {
  const ChoiceWrap({super.key, required this.choices, required this.selected, required this.onChanged, this.size = ButtonSize.dialog, this.focusable = true});

  final List<(T, String)> choices;
  final T selected;
  final void Function(T)? onChanged;
  final ButtonSize size;
  final bool focusable;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    return Wrap(spacing: k.s.xs, runSpacing: k.s.xs, children: [
      for (final (v, label) in choices)
        Semantics(
          inMutuallyExclusiveGroup: true,
          child: SkinButton(
            key: ValueKey('choice-$v'),
            label: label,
            kind: ButtonKind.toggle,
            selected: v == selected,
            size: size,
            focusable: focusable,
            onPressed: onChanged == null
                ? null
                : () {
                    if (v != selected) onChanged!(v);
                  },
          ),
        ),
    ]);
  }
}

/// 0.50.0 (P16, item 21 turned on): the same choices in a short panel (the docked Inspector in Setup at 1366 x 768 has
/// about 130 px): one button with the current choice and an arrow, the choices in its menu (the chosen one ticked).
class ChoiceMenu<T> extends StatelessWidget {
  const ChoiceMenu({super.key, required this.question, required this.choices, required this.selected, required this.onChanged});

  final String question;
  final List<(T, String)> choices;
  final T selected;
  final void Function(T)? onChanged;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final current = choices.where((c) => c.$1 == selected).firstOrNull?.$2 ?? '';
    // (its own width in a Wrap: a decorator fills the line otherwise)
    return IntrinsicWidth(child: InputDecorator(
      decoration: InputDecoration(isDense: true, labelText: question),
      child: Builder(
        builder: (context) => SkinButton(
          key: const Key('choice-menu'),
          label: current,
          icon: Icons.arrow_drop_down_rounded,
          size: ButtonSize.field,
          padding: k.s.s,
          tooltip: question,
          semanticLabel: '$question: $current',
          onPressed: onChanged == null
              ? null
              : () async {
                  final box = context.findRenderObject() as RenderBox;
                  // (in the overlay's own space: the app's zoom scales the window's)
                  final overlay = Navigator.of(context).overlay!.context.findRenderObject() as RenderBox;
                  final at = box.localToGlobal(Offset(0, box.size.height), ancestor: overlay);
                  final v = await showMenu<T>(
                    context: context,
                    position: RelativeRect.fromLTRB(at.dx, at.dy, overlay.size.width - at.dx - box.size.width, overlay.size.height - at.dy),
                    items: [
                      for (final (v, label) in choices)
                        CheckedPopupMenuItem<T>(key: ValueKey('choice-$v'), value: v, checked: v == selected, child: Text(label)),
                    ],
                  );
                  if (v != null && v != selected) onChanged!(v);
                },
        ),
      ),
    ));
  }
}

/// A heading over a few choices ("How does it start?").
class ChoiceQuestion extends StatelessWidget {
  const ChoiceQuestion({super.key, required this.question, required this.child, this.below = const []});

  final String question;
  final Widget child;
  final List<Widget> below;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(question, style: k.text(k.t.label, k.c.textSecondary)),
      SizedBox(height: k.s.xs),
      child,
      ...below,
    ]);
  }
}

/// Subtitle track [role] by its language with Earlier / Later (0.1 s a press, Shift 1 s) and the current shift.
class SubShiftRow extends StatelessWidget {
  const SubShiftRow({super.key, required this.role, required this.language, required this.shift, required this.onShift, this.size = ButtonSize.small});

  final SubRole role;

  /// Its language in the UI language; null = none.
  final String? language;

  /// The current shift (s): + later, - earlier.
  final double shift;
  final void Function(double delta)? onShift;
  final ButtonSize size;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final dy = s.dy;
    final k = Skin.of(context);
    double step() => HardwareKeyboard.instance.isShiftPressed ? 1.0 : 0.1;
    final v = (shift * 10).round() / 10;
    final shown = '${v > 0 ? '+' : ''}${s.dec(v, 1)}';
    final on = language != null && onShift != null;
    return Row(key: Key('sub-shift-${role.json}'), children: [
      Expanded(
        child: Text(dy.roleLine(role, language),
            key: Key('sub-lang-${role.json}'), overflow: TextOverflow.ellipsis, style: k.text(k.t.body, k.c.textPrimary)),
      ),
      if (language != null) ...[
        Text(dy.shiftShown(shown), key: Key('sub-shift-value-${role.json}'), style: k.text(k.t.label, v == 0 ? k.c.textSecondary : k.c.accentForeground)),
        SizedBox(width: k.s.s),
        SkinButton(
          key: Key('sub-earlier-${role.json}'),
          label: dy.earlier,
          icon: Icons.remove_rounded,
          size: size,
          tooltip: dy.earlierTip(role),
          onPressed: on ? () => onShift!(-step()) : null,
        ),
        SizedBox(width: k.s.xs),
        SkinButton(
          key: Key('sub-later-${role.json}'),
          label: dy.later,
          icon: Icons.add_rounded,
          size: size,
          tooltip: dy.laterTip(role),
          onPressed: on ? () => onShift!(step()) : null,
        ),
      ],
    ]);
  }
}
