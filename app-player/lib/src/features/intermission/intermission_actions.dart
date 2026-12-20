// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The intermission's actions from a key or a button (P11c, the design notes of the player "Version 0.14.0
/// (P11c)"): JOIN PARTS (Ctrl+J), an intermission added after the selected item (Ctrl+Shift+I),
/// INTERMISSION NOW on the film that plays (Ctrl+I, asks first), a minute more or less (Ctrl+Up,
/// Ctrl+Down). SPLIT HERE is the source viewer's (Ctrl+B: viewer_keys.dart).
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../editor/editor_frame.dart';
import '../playback/playback_controller.dart';
import '../safety/confirm.dart';
import '../showmode/show_mode.dart' show operatorWindowToFront;
import 'intermission_fields.dart';

/// The actions this file runs.
const intermissionActions = {
  PlayerAction.joinParts,
  PlayerAction.addIntermission,
  PlayerAction.intermissionNow,
  PlayerAction.intermissionLater,
  PlayerAction.intermissionEarlier,
};

Future<void> runIntermissionAction(BuildContext context, PlayerAction a) async {
  final scope = AppScope.of(context);
  final s = scope.strings;
  final pb = scope.playback;
  final st = pb.state;
  pb.message = null;
  try {
    switch (a) {
      case PlayerAction.joinParts || PlayerAction.addIntermission:
        final ed = scope.editor;
        if (ed == null) {
          pb.message = s.editingOff;
          return;
        }
        if (st.showPath == null) throw EngineRefused(s.noShowToEdit);
        final items = st.show.items;
        final sel = st.selected >= 0 && st.selected < items.length ? items[st.selected] : null;
        if (a == PlayerAction.joinParts) {
          final it = sel ?? (throw EngineRefused(s.nothingSelected));
          final sp = it.split ?? (throw EngineRefused(s.joinNotPart));
          if (!items.any((x) => x.split?.group == sp.group && x.split?.part == sp.part + 1)) throw EngineRefused(s.joinLastPart);
          final r = await ed.apply(JoinParts(it.id));
          scope.source.rememberEdit(r, sp.title);
          pb.message = s.joined(sp.title, sp.of - 1);
        } else {
          // 0.20.0: its length and end from Settings > Playing films.
          final r = await ed.apply(AddIntermission(
              at: items.isEmpty ? 0 : st.selected + 1,
              plan: IntermissionPlan(config: newIntermission(scope)),
              lang: s.code));
          scope.source.rememberEdit(r, s.intermissionWord);
          pb.message = s.intermissionAdded;
        }
      case PlayerAction.intermissionNow:
        // 0.45.2 (P12p): the operator window comes to the front first (Ctrl+I in the projector's window on the same
        // screen; a refusal below is then seen too)
        operatorWindowToFront(context);
        if (st.intermission != null) throw EngineRefused(s.intermissionAlready);
        if (!intermissionNowPossible(st)) throw EngineRefused(s.intermissionNowNoFilm);
        final r = await showDialog<(int, IntermissionEnd)>(
          context: context,
          barrierDismissible: false,
          builder: (_) => const IntermissionNowDialog(),
        );
        if (r == null) return;
        await pb.commands.intermissionNow(lengthS: r.$1, end: r.$2);
      case PlayerAction.intermissionLater || PlayerAction.intermissionEarlier:
        if (st.intermission == null) throw EngineRefused(s.noIntermission);
        await pb.commands.moveIntermissionEnd(Duration(minutes: a == PlayerAction.intermissionLater ? 1 : -1));
      default:
        return;
    }
  } on EngineRefused catch (e) {
    pb.message = s.msg(e.msg);
  } on ShowFileException catch (e) {
    if (context.mounted) await showMessage(context, s.showProblems(e.path ?? ''), [for (final p in e.problems) s.showProblem(p)]);
  }
}

/// A new intermission's length and end (0.20.0: Settings > Playing films); 0.32.0 (P11x, ADR-0027): the
/// venue's house rule (`house.intermission_min`) over the laptop's length.
IntermissionConfig newIntermission(AppScope scope) {
  final base = scope.workspace.state.newItems.intermission;
  final min = scope.playback.state.show.venue?.venue?.intermissionMin;
  return min == null ? base : IntermissionConfig(lengthS: min * 60, end: base.end);
}

/// INTERMISSION NOW can stop the film on the projector: one that started, is not at its end, not armed, with no
/// intermission running (the transport's button and Ctrl+I).
bool intermissionNowPossible(PlayerState st) =>
    st.output == Output.film && st.itemIndex != null && st.started && !st.ended && !st.armed && st.intermission == null;

/// INTERMISSION NOW's question: how long (Enter in the field says yes), how it ends. 0.45.2 (P12p): it comes to the
/// front when it opens, and closes by itself when the film it asks about cannot be stopped any more (a part's last
/// seconds: the film ended and its own intermission began, or it was stopped), saying why under the transport.
class IntermissionNowDialog extends StatefulWidget {
  const IntermissionNowDialog({super.key});

  @override
  State<IntermissionNowDialog> createState() => _IntermissionNowDialogState();
}

class _IntermissionNowDialogState extends State<IntermissionNowDialog> {
  // 0.20.0: its length and end from Settings > Playing films.
  late final _values = IntermissionValues.of(newIntermission(AppScope.of(context)));
  PlaybackController? _pb;
  String? _itemId;
  bool _closing = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pb = AppScope.of(context).playback;
    if (pb != _pb) {
      _pb?.removeListener(_onPlayback);
      _pb = pb..addListener(_onPlayback);
      _itemId ??= pb.state.item?.id;
    }
  }

  void _onPlayback() {
    final pb = _pb;
    if (pb == null || _closing || !mounted) return;
    final st = pb.state;
    if (intermissionNowPossible(st) && st.item?.id == _itemId) return;
    _closing = true;
    final s = AppScope.of(context).strings;
    pb.message = st.intermission != null ? s.intermissionNowBegan : s.intermissionNowGone;
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _pb?.removeListener(_onPlayback);
    _values.dispose();
    super.dispose();
  }

  void _yes() {
    if (!_values.valid) return;
    Navigator.of(context).pop((_values.lengthS!, _values.end));
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final st = scope.playback.state;
    return FrontOnOpen(
        child: EditorFrame(
      title: s.intermissionNowTitle,
      subtitle: st.item?.displayTitle,
      onSave: _yes,
      onCancel: () => Navigator.of(context).pop(),
      saveLabel: s.intermissionNowYes,
      saveKey: 'Enter',
      canSave: _values.valid,
      width: 760,
      children: [
        Text(s.intermissionNowBody),
        // Enter in the minutes field says yes (Ctrl+S too; Esc no).
        IntermissionFields(values: _values, music: false, autofocus: true, onSubmitted: _yes, onChanged: () => setState(() {})),
      ],
    ));
  }
}
