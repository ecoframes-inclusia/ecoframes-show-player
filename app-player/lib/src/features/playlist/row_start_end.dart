// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.56.8 (a request of 2026-11-19: "add the how does it start and what happened at the end of the film for
/// easy access"; his cards "On the playlist row" and "Tonight, 0.56.8 by 10:00"): HOW IT STARTS and WHAT HAPPENS AT THE
/// END, straight from the playlist row.
///
/// - Each row's start words (By hand (GO), At 19:55 it waits for GO, Starts by itself at 22:00) and end words (then the
///   holding picture, then the next film ...) are buttons that look like the words (an underline on hover and focus).
///   A click, or Enter with the keyboard focus on them (Tab), opens a small menu right there:
///   - How it starts: By hand (GO) / At a time, waits for GO / By itself at a time, with the time box when a time is
///     needed (easy time typing, as the Inspector: 2200, 22.00, 22:00), and "Change the time (19:55)..." when it has
///     one. "After the previous film" is not a choice of its own (day_plan.dart startHowOf: the end of the item before
///     it decides it): the menu says so in one line, which opens that item's end menu.
///   - At the end: the holding picture / the next film / the next film gets ready / black / the last frame stays. An
///     intermission keeps its own end: it waits for GO, or the next film (by itself).
/// - The same two entries in the row's right-click menu (item_actions.dart): How it starts... / At the end...
/// - Every change goes through the editor as the Inspector's do (one EditItem: the show file saved, show_edit in the
///   show log, Ctrl+Z undoes it), under the same rules (the draft's problems, the engine's refusals, said in the status
///   line). The film on the projector: its end may change while it plays, its start may not (the menu says why).
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/strings.dart';
import '../../theme/skin.dart';
import '../../workspace/arrange.dart' show announce;
import '../editor/inspector_summary.dart' show StartChoice, startChoiceOf;

/// The end choices, in the order we chose them.
const rowEndChoices = [EndAction.holding, EndAction.next, EndAction.cueNext, EndAction.black, EndAction.hold];

/// What happens after a film with end action [a], in the day plan's words (day_strings.dart after()).
AfterIt afterFor(EndAction a) => switch (a) {
      EndAction.holding => AfterIt.holding,
      EndAction.next => AfterIt.nextPlays,
      EndAction.cueNext => AfterIt.getsReady,
      EndAction.black => AfterIt.black,
      EndAction.hold => AfterIt.lastFrame,
    };

/// An intermission's end in the day plan's words: it waits for GO, or the next film plays (by itself).
AfterIt afterForIntermission(IntermissionEnd e) => e == IntermissionEnd.auto ? AfterIt.nextPlays : AfterIt.waitsForGo;

/// The film of item [id] is on the projector now (loaded, not waiting for its timed start): its start stays as it is.
bool startLockedFor(PlayerState st, String id) {
  final i = st.itemIndex;
  return st.output == Output.film && !st.armed && i != null && i < st.show.items.length && st.show.items[i].id == id;
}

/// The row's start and end words can be changed from the row (the editor is on, a show file is open).
bool rowCanEdit(AppScope scope) => scope.editor != null && scope.playback.state.showPath != null;

RelativeRect _menuAt(BuildContext context, Offset global) {
  // (in the overlay's own space: the app's zoom scales the window's)
  final overlay = Navigator.of(context).overlay!.context.findRenderObject() as RenderBox;
  final l = overlay.globalToLocal(global);
  return RelativeRect.fromLTRB(l.dx, l.dy, overlay.size.width - l.dx, overlay.size.height - l.dy);
}

enum _Start { byHand, goAtTime, byItself, time, previous }

/// The start menu of item [id] at [at] (global): the item is selected alone first.
Future<void> showRowStartMenu(BuildContext context, String id, Offset at) async {
  final scope = AppScope.of(context);
  final s = scope.strings;
  final dy = s.dy;
  final k = Skin.of(context);
  final st = scope.playback.state;
  final items = st.show.items;
  final i = items.indexWhere((it) => it.id == id);
  if (i < 0 || items[i].isIntermission) return;
  final item = items[i];
  scope.playback.selectOnly(i);
  final canEdit = rowCanEdit(scope);
  final locked = startLockedFor(st, id);
  final how = startHowOf(items, i);
  final prev = how == StartHow.afterPrevious ? items[i - 1] : null;
  final current = startChoiceOf(item.startAt?.toString(), item.startMode.json);
  final choice = await showMenu<_Start>(
    context: context,
    popUpAnimationStyle: AnimationStyle.noAnimation,
    position: _menuAt(context, at),
    semanticLabel: '${item.displayTitle}: ${dy.howStarts}',
    constraints: const BoxConstraints(minWidth: 320, maxWidth: 480),
    items: [
      if (locked)
        PopupMenuItem<_Start>(
          key: const Key('row-start-locked'),
          enabled: false,
          height: 36,
          child: Text(dy.startLocked, style: k.text(k.t.bodySmall, k.c.warning)),
        ),
      if (prev != null)
        PopupMenuItem<_Start>(
          key: const Key('row-start-previous'),
          value: _Start.previous,
          enabled: canEdit,
          height: 36,
          child: Text(dy.afterPreviousHint(prev.displayTitle), style: k.text(k.t.bodySmall, k.c.textSecondary)),
        ),
      for (final (v, c, label) in [
        (_Start.byHand, StartChoice.byHand, dy.byHand),
        (_Start.goAtTime, StartChoice.goAtTime, dy.goAtTime),
        (_Start.byItself, StartChoice.byItself, dy.byItself),
      ])
        CheckedPopupMenuItem<_Start>(
          key: Key('row-start-${c.name}'),
          value: v,
          // ("after the previous film" ticks none: the end of the item before it decides it)
          checked: prev == null && c == current,
          enabled: canEdit && !locked,
          child: Text(label),
        ),
      if (item.startAt != null && !locked) ...[
        const PopupMenuDivider(),
        PopupMenuItem<_Start>(
          key: const Key('row-start-time'),
          value: _Start.time,
          enabled: canEdit,
          height: 36,
          child: Text(dy.changeTime('${item.startAt}')),
        ),
      ],
    ],
  );
  if (choice == null || !context.mounted) return;
  // (the playlist may have changed while the menu was open: the item by its id)
  final now = scope.playback.state.show.items.where((it) => it.id == id).firstOrNull;
  if (now == null) return;
  String words(Show after) {
    final j = after.items.indexWhere((it) => it.id == id);
    return j < 0 ? '' : dy.startHow(startHowOf(after.items, j), after.items[j].startAt?.toString());
  }

  switch (choice) {
    case _Start.previous:
      await showRowEndMenu(context, prev!.id, at);
    case _Start.byHand:
      if (now.startAt == null) return;
      await _commit(context, now, dy.howStarts, 'start_at', (d) => d
        ..set('start_at', null)
        ..set('start_mode', deleteKey), words);
    case _Start.goAtTime || _Start.byItself:
      final mode = choice == _Start.byItself ? StartMode.auto.json : deleteKey;
      if (now.startAt == null) {
        // the time first (the time box): the choice needs one
        final t = await _askTime(context, now, choice == _Start.byItself ? StartChoice.byItself : StartChoice.goAtTime);
        if (t == null || !context.mounted) return;
        await _commit(context, now, dy.howStarts, 'start_at', (d) => d
          ..set('start_at', t.toString())
          ..set('start_mode', mode), words);
      } else {
        await _commit(context, now, dy.howStarts, 'start_mode', (d) => d.set('start_mode', mode), words);
      }
    case _Start.time:
      final t = await _askTime(context, now, startChoiceOf(now.startAt?.toString(), now.startMode.json));
      if (t == null || !context.mounted) return;
      await _commit(context, now, s.startTime, 'start_at', (d) => d.set('start_at', t.toString()), words);
  }
}

/// The end menu of item [id] at [at] (global): a film's five ends, an intermission's own two.
Future<void> showRowEndMenu(BuildContext context, String id, Offset at) async {
  final scope = AppScope.of(context);
  final dy = scope.strings.dy;
  final st = scope.playback.state;
  final items = st.show.items;
  final i = items.indexWhere((it) => it.id == id);
  if (i < 0) return;
  final item = items[i];
  scope.playback.selectOnly(i);
  final canEdit = rowCanEdit(scope);
  if (item.isIntermission) {
    final c = item.intermission ?? const IntermissionConfig();
    final v = await showMenu<IntermissionEnd>(
      context: context,
      popUpAnimationStyle: AnimationStyle.noAnimation,
      position: _menuAt(context, at),
      semanticLabel: '${item.displayTitle}: ${dy.whatAtEnd}',
      constraints: const BoxConstraints(minWidth: 320, maxWidth: 480),
      items: [
        for (final e in const [IntermissionEnd.go, IntermissionEnd.auto])
          CheckedPopupMenuItem<IntermissionEnd>(
            key: Key('row-end-intermission-${e.name}'),
            value: e,
            checked: e == c.end,
            enabled: canEdit,
            child: Text(dy.after(afterForIntermission(e))),
          ),
      ],
    );
    if (v == null || !context.mounted) return;
    final now = scope.playback.state.show.items.where((it) => it.id == id).firstOrNull;
    final was = now?.intermission ?? const IntermissionConfig();
    if (now == null || v == was.end) return;
    await _apply(context, now, scope.strings.intermissionEndLabel, {'intermission': was.copyWith(end: v).toJson()}, (_) => dy.interThen(v));
    return;
  }
  final v = await showMenu<EndAction>(
    context: context,
    popUpAnimationStyle: AnimationStyle.noAnimation,
    position: _menuAt(context, at),
    semanticLabel: '${item.displayTitle}: ${dy.whatAtEnd}',
    constraints: const BoxConstraints(minWidth: 320, maxWidth: 480),
    items: [
      for (final a in rowEndChoices)
        CheckedPopupMenuItem<EndAction>(
          key: Key('row-end-${a.json}'),
          value: a,
          checked: a == item.endAction,
          enabled: canEdit,
          child: Text(dy.after(afterFor(a))),
        ),
    ],
  );
  if (v == null || !context.mounted) return;
  final now = scope.playback.state.show.items.where((it) => it.id == id).firstOrNull;
  if (now == null || v == now.endAction) return;
  await _commit(context, now, dy.whatAtEnd, 'end_action', (d) => d.set('end_action', v.json), (_) => dy.after(afterFor(v)));
}

/// [change] on a working copy of [item]: checked with the loader's rules (the problem of [key] first), then written as
/// the Inspector writes it.
Future<bool> _commit(BuildContext context, ShowItem item, String label, String key, void Function(ItemDraft d) change,
    String Function(Show after) words) async {
  final scope = AppScope.of(context);
  final s = scope.strings;
  final pb = scope.playback;
  final d = ItemDraft(item, cueTargets: pb.state.show.cueTargets);
  change(d);
  final p = d.problemFor(key) ?? d.problems.firstOrNull;
  if (p != null) {
    pb.message = s.editNotSaved(label, _problemWords(s, p));
    announce(context, pb.message!);
    return false;
  }
  return _apply(context, item, label, d.changes, words);
}

/// [changes] of [item] into the show file (one EditItem: Ctrl+Z undoes it), the result in the status line.
Future<bool> _apply(BuildContext context, ShowItem item, String label, Map<String, Object?> changes, String Function(Show after) words) async {
  final scope = AppScope.of(context);
  final s = scope.strings;
  final pb = scope.playback;
  final ed = scope.editor;
  if (ed == null || pb.state.showPath == null) {
    pb.message = ed == null ? s.editingOff : s.noShowToEdit;
    announce(context, pb.message!);
    return false;
  }
  if (changes.isEmpty) return true;
  var ok = false;
  try {
    final r = await ed.apply(EditItem(item.id, changes));
    scope.source.rememberEdit(r, item.displayTitle);
    pb.message = s.dy.rowSet(item.displayTitle, words(r.after));
    ok = true;
  } on EngineRefused catch (e) {
    pb.message = s.msg(e.msg);
  } on ShowFileException catch (e) {
    pb.message = s.editNotSaved(label, [for (final p in e.problems) _problemWords(s, p)].join(' '));
  }
  if (context.mounted && pb.message != null) announce(context, pb.message!);
  return ok;
}

/// A start time's problem in words, never the file's key (as the Inspector's).
String _problemWords(AppStrings s, String p) => RegExp(r'(^|\.)start_at:').hasMatch(p) ? s.dy.timeError : s.showProblem(p);

/// The time box: the time for [item]'s timed start [c] (easy time typing); null = cancelled.
Future<ClockTime?> _askTime(BuildContext context, ShowItem item, StartChoice c) =>
    showDialog<ClockTime>(context: context, builder: (_) => _TimeBox(item: item, choice: c));

class _TimeBox extends StatefulWidget {
  const _TimeBox({required this.item, required this.choice});

  final ShowItem item;
  final StartChoice choice;

  @override
  State<_TimeBox> createState() => _TimeBoxState();
}

class _TimeBoxState extends State<_TimeBox> {
  late final _text = TextEditingController(text: widget.item.startAt?.toString() ?? '');
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _ok() {
    final t = parseEasyTime(_text.text);
    if (t == null) {
      setState(() => _error = AppScope.of(context).strings.dy.timeError);
      return;
    }
    Navigator.of(context).pop(t);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final dy = s.dy;
    final k = Skin.of(context);
    return AlertDialog(
      key: const Key('row-time-box'),
      backgroundColor: k.c.panelRaised,
      title: Text('${widget.item.displayTitle}: ${widget.choice == StartChoice.byItself ? dy.byItself : dy.goAtTime}',
          style: k.text(k.t.title, k.c.textPrimary)),
      content: SizedBox(
        width: 320,
        child: TextField(
          key: const Key('row-time-field'),
          controller: _text,
          autofocus: true,
          decoration: InputDecoration(labelText: dy.atTime, hintText: dy.timeHint, helperText: dy.timeHint, errorText: _error),
          onSubmitted: (_) => _ok(),
        ),
      ),
      actions: [
        TextButton(key: const Key('row-time-cancel'), onPressed: () => Navigator.of(context).pop(), child: Text(s.cancel)),
        FilledButton(key: const Key('row-time-save'), onPressed: _ok, child: Text(s.save)),
      ],
    );
  }
}

/// A tap that is the row words' at once (the row's own double click does not hold it back).
class _NowTap extends TapGestureRecognizer {
  @override
  void handlePrimaryPointer(PointerEvent event) {
    if (event is PointerUpEvent && state == GestureRecognizerState.possible) resolve(GestureDisposition.accepted);
    super.handlePrimaryPointer(event);
  }
}

/// A row's words with a part that is a button ([words]: the start words in the row's line, or the end words): the
/// same text and layout as before (one Text, the button a span of it), an underline on hover and focus; a click, or
/// Enter with the focus on it (Tab), calls [onOpen] with where its menu goes. Space, the arrows and every other key
/// keep the key map's meaning; Esc hands the keys back. [onOpen] null: plain words, as before.
class RowWords extends StatefulWidget {
  const RowWords(
      {super.key,
      this.before = '',
      required this.words,
      this.after = '',
      required this.style,
      required this.question,
      required this.onOpen,
      this.maxLines,
      this.overflow = TextOverflow.clip,
      this.textKey,
      this.buttonKey});

  final String before;
  final String words;
  final String after;
  final TextStyle style;

  /// What the button changes (How does it start? / What happens at the end?), for screen readers.
  final String question;
  final void Function(Offset at)? onOpen;
  final int? maxLines;
  final TextOverflow overflow;

  /// The Text's key (the row's own: `row-line-ID`, `row-after-ID`) and the button's (its focus).
  final Key? textKey;
  final Key? buttonKey;

  @override
  State<RowWords> createState() => _RowWordsState();
}

class _RowWordsState extends State<RowWords> {
  late final _tap = _NowTap()..onTapUp = (d) => _open(d.globalPosition);
  final _focus = FocusNode(debugLabel: 'row words');
  bool _hover = false;
  bool _focused = false;

  @override
  void dispose() {
    _tap.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _open([Offset? at]) {
    final open = widget.onOpen;
    if (open == null) return;
    final box = context.findRenderObject() as RenderBox?;
    open(at ?? (box != null && box.hasSize ? box.localToGlobal(Offset(0, box.size.height)) : Offset.zero));
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.onOpen != null;
    // (no editor or no show file: the plain words of before, one Text)
    if (!on) {
      return Text('${widget.before}${widget.words}${widget.after}',
          key: widget.textKey, maxLines: widget.maxLines, overflow: widget.overflow, style: widget.style);
    }
    final lit = _hover || _focused;
    final text = Text.rich(
      TextSpan(children: [
        if (widget.before.isNotEmpty) TextSpan(text: widget.before),
        TextSpan(
          text: widget.words,
          style: lit ? TextStyle(decoration: TextDecoration.underline, decorationColor: widget.style.color) : null,
          recognizer: _tap,
          mouseCursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
        ),
        if (widget.after.isNotEmpty) TextSpan(text: widget.after),
      ]),
      key: widget.textKey,
      maxLines: widget.maxLines,
      overflow: widget.overflow,
      style: widget.style,
    );
    final k = Skin.of(context);
    final dy = AppScope.of(context).strings.dy;
    return Focus(
      key: widget.buttonKey,
      focusNode: _focus,
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (node, e) {
        if (e is! KeyDownEvent) return KeyEventResult.ignored;
        if (e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter) {
          _open();
          return KeyEventResult.handled;
        }
        if (e.logicalKey == LogicalKeyboardKey.escape) {
          node.unfocus();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Semantics(
        button: true,
        label: '${widget.question} ${widget.words}',
        value: '${widget.before}${widget.after}'.replaceAll('·', '').trim(),
        hint: dy.changeIt,
        onTap: _open,
        child: ExcludeSemantics(
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: _focused
                ? BoxDecoration(border: Border.all(color: k.c.focusRing, width: 1.5), borderRadius: BorderRadius.circular(k.r.s))
                : const BoxDecoration(),
            child: text,
          ),
        ),
      ),
    );
  }
}
