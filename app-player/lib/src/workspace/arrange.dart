// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Moving panels (P11a, version 0.12.0; the design notes of the player "Moving panels"): the operator unlocks
/// the panels (Workspace > Move panels, Ctrl+Shift+L), drags one by its header to another column or
/// place (a line shows where it lands), or chooses one with its own key and moves it with
/// Ctrl+Shift+arrows; every choice and move is said in words (the strip over the panels, a screen
/// reader's announcement). A move belongs to the layout in use and is kept with it in
/// `workspace.json`, like its sizes; "Reset (the layout) as built" takes it back.
///
/// Safety: the panels never move by accident during a show. They start locked at every start of the
/// player, cannot be unlocked while a film is loaded or a timed start is armed, and lock themselves
/// the moment one is ([ArrangeStrip] watches the playback).
library;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:player_core/player_core.dart';

import '../app/scope.dart';
import '../l10n/strings.dart';
import '../theme/skin.dart';
import '../ui/buttons.dart';
import 'layout.dart';
import 'workspace.dart';
import 'workspace_actions.dart';
import 'workspace_keys.dart';

/// The panels stay where they are: a film is loaded (the output lock) or a timed start is armed.
bool panelsMustStay(PlayerState s) => s.locked || s.armed;

/// [text] for a screen reader (Narrator), at once.
void announce(BuildContext context, String text) {
  final view = View.maybeOf(context);
  if (view != null) SemanticsService.sendAnnouncement(view, text, TextDirection.ltr);
}

/// "Kit: right column, place 1 of 3".
String placeLine(AppStrings s, WorkspaceLayout l, PanelId id) {
  final (c, p, n) = l.placeOf(id);
  return s.panelPlace(s.panelName(id), c, p, n);
}

/// Ctrl+Shift+L and the Workspace menu: unlocks the panels (refused while they must stay), or locks
/// them again.
void toggleArrange(BuildContext context) {
  final scope = AppScope.of(context);
  final ws = scope.workspace;
  final s = scope.strings;
  if (ws.arranging) {
    ws.setArranging(false, note: s.arrangeOff);
    announce(context, s.arrangeOff);
    return;
  }
  if (panelsMustStay(scope.playback.state)) {
    scope.playback.message = s.arrangeRefused;
    announce(context, s.arrangeRefused);
    return;
  }
  ws.setArranging(true);
  final c = ws.chosen;
  final note = c == null ? s.arrangeOn : '${s.arrangeOn} ${s.panelChosen(placeLine(s, ws.layout, c))}';
  ws.arrangeNote = note;
  announce(context, note);
}

/// While the panels are unlocked, a panel's key (or a click on its header) chooses it for the keys
/// (a hidden one is shown first).
void choosePanel(BuildContext context, PanelId id) {
  final scope = AppScope.of(context);
  final ws = scope.workspace;
  final s = scope.strings;
  if (!ws.layout.isVisible(id)) ws.apply(SetPanelVisible(id, true));
  final note = s.panelChosen(placeLine(s, ws.layout, id));
  ws.choose(id, note: note);
  announce(context, note);
}

/// Ctrl+Shift+arrows: the chosen panel one step that way, or why not.
void moveChosen(BuildContext context, MoveDirection d) {
  final scope = AppScope.of(context);
  final ws = scope.workspace;
  final s = scope.strings;
  if (!ws.arranging) {
    scope.playback.message = s.arrangeNeedsUnlock;
    announce(context, s.arrangeNeedsUnlock);
    return;
  }
  final id = ws.chosen;
  if (id == null) return;
  // (another layout came into use, where the chosen panel is hidden: shown and chosen first)
  if (!ws.layout.isVisible(id)) return choosePanel(context, id);
  final t = ws.layout.stepTarget(id, d);
  if (t == null) {
    final note = s.cannotMove(s.panelName(id), d);
    ws.arrangeNote = note;
    announce(context, note);
    return;
  }
  movePanel(context, id, t.$1, t.$2);
}

/// A drop or a key's move: done only while the panels are unlocked and may move; said in words.
void movePanel(BuildContext context, PanelId id, int column, int place) {
  final scope = AppScope.of(context);
  final ws = scope.workspace;
  final s = scope.strings;
  if (!ws.arranging || panelsMustStay(scope.playback.state)) return;
  final before = ws.layout;
  ws.apply(MovePanel(id, column, place));
  if (identical(before, ws.layout)) return;
  final note = s.panelMoved(placeLine(s, ws.layout, id));
  ws.choose(id, note: note);
  announce(context, note);
}

/// The layout in use back as built (the Workspace menu and the strip; not for My layout).
Future<void> resetThisLayout(BuildContext context) async {
  final scope = AppScope.of(context);
  final ws = scope.workspace;
  if (ws.state.active == NamedLayout.mine) return;
  final s = scope.strings;
  await changeWorkspace(context, const ResetThisLayout());
  if (!context.mounted || ws.layout != Layouts.of(ws.state.active)) return;
  final note = s.layoutReset(s.layoutName(ws.state.active));
  if (ws.arranging) ws.arrangeNote = note;
  announce(context, note);
}

/// The strip over the panels while they can move: what to do, the last choice or move, Reset and
/// Lock. It also locks the panels the moment a film is loaded or a timed start is armed.
class ArrangeStrip extends StatefulWidget {
  const ArrangeStrip({super.key});

  @override
  State<ArrangeStrip> createState() => _ArrangeStripState();
}

class _ArrangeStripState extends State<ArrangeStrip> {
  AppScope? _scope;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = AppScope.of(context);
    if (!identical(scope.playback, _scope?.playback)) {
      _scope?.playback.removeListener(_guard);
      scope.playback.addListener(_guard);
    }
    _scope = scope;
    _guard();
  }

  void _guard() {
    final scope = _scope;
    if (scope == null || !scope.workspace.arranging || !panelsMustStay(scope.playback.state)) return;
    final note = scope.strings.arrangeLockedByFilm;
    scope.workspace.setArranging(false, note: note);
    if (mounted) announce(context, note);
  }

  @override
  void dispose() {
    _scope?.playback.removeListener(_guard);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    return ListenableBuilder(
      listenable: scope.workspace,
      builder: (context, _) {
        final ws = scope.workspace;
        if (!ws.arranging) return const SizedBox.shrink();
        final active = ws.state.active;
        return Padding(
          key: const Key('arrange-strip'),
          padding: EdgeInsets.fromLTRB(k.s.s, k.s.s, k.s.s, 0),
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: k.s.l, vertical: k.s.s),
            decoration: BoxDecoration(
              color: k.c.panelRaised,
              border: Border.all(color: k.c.accentBorder, width: 2),
              borderRadius: BorderRadius.circular(k.r.m),
            ),
            child: Row(children: [
              Icon(Icons.open_with_rounded, color: k.c.accentForeground, size: 22),
              SizedBox(width: k.s.m),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Semantics(header: true, child: Text(s.arrangeTitle(s.layoutName(active)), style: k.text(k.t.label, k.c.accentForeground, spacing: k.t.tracking))),
                  Text(s.arrangeHint, style: k.text(k.t.bodySmall, k.c.textSecondary), maxLines: 2, overflow: TextOverflow.ellipsis),
                  if (ws.arrangeNote != null)
                    Semantics(
                      liveRegion: true,
                      child: Text(ws.arrangeNote!,
                          key: const Key('arrange-note'), style: k.text(k.t.body, k.c.textPrimary), maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                ]),
              ),
              SizedBox(width: k.s.l),
              if (active != NamedLayout.mine) ...[
                SkinButton(
                  key: const Key('arrange-reset'),
                  label: s.resetThisLayout(s.layoutName(active)),
                  icon: Icons.restart_alt_rounded,
                  onPressed: ws.state.panelsMoved || ws.layout != Layouts.of(active) ? () => resetThisLayout(context) : null,
                ),
                SizedBox(width: k.s.s),
              ],
              SkinButton(
                key: const Key('arrange-lock'),
                label: s.arrangeLock,
                icon: Icons.lock_rounded,
                kind: ButtonKind.primary,
                keyHint: arrangeKeyLabel,
                onPressed: () => toggleArrange(context),
              ),
            ]),
          ),
        );
      },
    );
  }
}
