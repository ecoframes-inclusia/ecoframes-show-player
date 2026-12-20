// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The workspace's changes from the menu, the keys and the panels' headers, with its safety rule:
/// Now playing does not leave the screen while a film is loaded without the operator saying so
/// (the design notes of the player "Workspace and skins", "Safety"). The Workspace menu (0.20.0: the settings
/// are the Settings window's, features/settings/settings_window.dart).
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../app/scope.dart';
import '../features/safety/confirm.dart';
import '../features/settings/settings_window.dart';
import '../features/shortcuts/action_runner.dart';
import '../features/shortcuts/key_map.dart';
import '../features/shortcuts/viewer_keys.dart';
import '../theme/skin.dart';
import '../ui/chips.dart' show CapsText;
import 'arrange.dart';
import 'layout.dart';
import 'workspace.dart';
import 'workspace_keys.dart';

/// Applies [c], asking first when it would take Now playing off the screen while a film is loaded
/// (playing, paused or armed): hidden, collapsed, or covered by another maximised panel.
Future<void> changeWorkspace(BuildContext context, WorkspaceChange c) async {
  final scope = AppScope.of(context);
  final ws = scope.workspace;
  if (hidesNowPlaying(ws.state, c) && scope.playback.state.locked) {
    final s = scope.strings;
    final yes = await askYesNo(context,
        title: s.hideNowPlayingTitle, body: s.hideNowPlayingBody, yes: s.hideNowPlayingYes, no: s.keepNowPlaying);
    if (!yes) return;
  }
  final from = ws.state.active;
  ws.apply(c);
  // 0.56.3 (F09, our card of 2026-11-18): the Show layout gives the keys back to the program (the projector's film)
  if (c is UseLayout && c.id == NamedLayout.show) {
    scope.source.programKeys(const Msg('source.keys_show_layout',
        'The Show layout: the keys went back to the program (Q or a click on the source viewer gives them to it).'));
  }
  // 0.56.5 (F23, our card of 2026-11-18): each layout keeps its own confidence monitor (this session): leaving
  // one remembers whether the monitor was on there, choosing one puts it back as it was there. The Rehearsal layout
  // (Show with the monitor, 0.15.0) starts with it on; every other layout, Show included, starts with it off unless it
  // was turned on there (M). Before, the monitor stayed on from Rehearsal into Show.
  if (c is UseLayout && c.id != from) {
    final seen = _monitorByLayout[scope.monitor] ??= {};
    seen[from] = scope.monitor.view.on;
    if (monitorWantedIn(seen, c.id) != scope.monitor.view.on && context.mounted) await runAction(context, PlayerAction.monitor);
  }
}

/// 0.56.5 (F23): the confidence monitor's state per layout, per app (the monitor controller); the session's only.
final _monitorByLayout = Expando<Map<NamedLayout, bool>>('monitorByLayout');

/// Whether layout [l] wants the confidence monitor on: as it was left there ([seen]), else on in Rehearsal only.
bool monitorWantedIn(Map<NamedLayout, bool> seen, NamedLayout l) => seen[l] ?? l == NamedLayout.rehearsal;

/// [c] would take Now playing out of sight.
bool hidesNowPlaying(WorkspaceState st, WorkspaceChange c) =>
    st.inSight(PanelId.nowPlaying) && !st.apply(c).inSight(PanelId.nowPlaying);

/// A workspace key: a panel shown or hidden (P11a: chosen for the keys while the panels are
/// unlocked), a layout, or the settings.
Future<void> runWorkspaceIntent(BuildContext context, WorkspaceIntent i) async {
  final l = i.layout;
  if (l != null) return changeWorkspace(context, UseLayout(l));
  final p = i.panel;
  if (p == null) return openSettings(context);
  if (AppScope.of(context).workspace.arranging) return choosePanel(context, p);
  return changeWorkspace(context, i.reveal ? RevealPanel(p) : TogglePanel(p, tab: i.tab));
}

/// P11a: Ctrl+Shift+L unlocks or locks the panels; Ctrl+Shift+arrows move the chosen one.
void runArrangeIntent(BuildContext context, ArrangeIntent i) {
  final d = i.move;
  if (d == null) {
    toggleArrange(context);
  } else {
    moveChosen(context, d);
  }
}

enum _MenuKind { kitWebPage, layout, saveMine, reset, resetThis, arrange, restore, settings, projectorWindow }

class _Choice {
  const _Choice(this.kind, {this.layout});

  final _MenuKind kind;
  final NamedLayout? layout;
}

/// The Workspace menu in the header (0.47.0: the panels are in the Panels list, workspace_tabs.dart): the kit's web
/// page in the browser (0.11.1: the backup, K), the layouts, Save as My layout, Reset layout,
/// Restore (when a panel is maximised), Settings.
class WorkspaceMenu extends StatelessWidget {
  const WorkspaceMenu({super.key, this.compact = false});

  /// 0.50.0 (P16): its icon alone (a title bar under 1300 px: 1440 x 900 at 125 %); the name in the tooltip.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final ws = scope.workspace;
    PopupMenuItem<_Choice> row(_Choice v, String label, {bool? checked, String? key, bool enabled = true}) => PopupMenuItem(
          value: v,
          enabled: enabled,
          height: 32,
          child: Row(children: [
            SizedBox(
              width: 26,
              child: checked == true ? Icon(Icons.check_rounded, size: 18, color: k.c.accentForeground) : null,
            ),
            Expanded(child: Text(label, style: k.text(k.t.body, enabled ? k.c.textPrimary : k.c.textDisabled))),
            if (key != null) ...[SizedBox(width: k.s.xxl), Text(key, style: k.text(k.t.label, k.c.textSecondary))],
          ]),
        );
    PopupMenuItem<_Choice> heading(String t) =>
        PopupMenuItem(enabled: false, height: 28, child: CapsText(t));
    return ExcludeFocus(
      child: PopupMenuButton<_Choice>(
        key: const Key('workspace-menu'),
        tooltip: s.workspaceMenuHint,
        position: PopupMenuPosition.under,
        popUpAnimationStyle: AnimationStyle.noAnimation,
        // P11k: wider than Flutter's 280 px, so the longer Inclusia names stay on one line and the
        // menu fits a 900 px high screen (a wrapped row grows taller).
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 360),
        onSelected: (v) {
          if (v.kind == _MenuKind.kitWebPage) {
            runAction(context, PlayerAction.openKit);
            return;
          }
          // P11b: the projector's window full screen or a window.
          if (v.kind == _MenuKind.projectorWindow) {
            toggleProjectorWindow(context);
            return;
          }
          // P11a: moving panels.
          if (v.kind == _MenuKind.arrange) {
            toggleArrange(context);
            return;
          }
          if (v.kind == _MenuKind.resetThis) {
            resetThisLayout(context);
            return;
          }
          final c = switch (v.kind) {
            _MenuKind.kitWebPage || _MenuKind.arrange || _MenuKind.resetThis || _MenuKind.projectorWindow => null,
            _MenuKind.layout => UseLayout(v.layout!),
            _MenuKind.saveMine => const SaveAsMine(),
            _MenuKind.reset => const ResetLayout(),
            _MenuKind.restore => const RestoreMaximised(),
            _MenuKind.settings => null,
          };
          if (c == null) {
            openSettings(context);
          } else {
            changeWorkspace(context, c);
          }
        },
        itemBuilder: (_) {
          final st = ws.state;
          return [
            // 0.47.0 (P13, item 20): the panels are in the Panels list (the button next to this menu)
            // 0.11.1: the kit's own web page, for an emergency (a newer kit feature the player does not
            // know yet); everything it did is in the panels above.
            row(const _Choice(_MenuKind.kitWebPage), s.actionLabel(PlayerAction.openKit),
                key: keyLabel(PlayerAction.openKit), enabled: scope.kit.view.configured),
            const PopupMenuDivider(),
            heading(s.layoutsHeading),
            for (final l in NamedLayout.values)
              row(_Choice(_MenuKind.layout, layout: l), s.layoutName(l), checked: st.active == l, key: layoutKeyLabel(l)),
            row(const _Choice(_MenuKind.saveMine), s.saveAsMine),
            // P11a: the layout in use as built (Setup's is the line below; My layout is the operator's own).
            if (st.active != NamedLayout.mine && st.active != Layouts.defaultLayout)
              row(const _Choice(_MenuKind.resetThis), s.resetThisLayout(s.layoutName(st.active))),
            row(const _Choice(_MenuKind.reset), s.resetLayout(s.layoutName(Layouts.defaultLayout))),
            // P11a: unlock the panels to move them (never while a film is loaded or a start is armed).
            row(const _Choice(_MenuKind.arrange), s.arrangeMenu,
                checked: ws.arranging, key: arrangeKeyLabel, enabled: ws.arranging || !panelsMustStay(scope.playback.state)),
            row(const _Choice(_MenuKind.restore), s.restorePanels, enabled: st.maximised != null),
            // P11b: the projector's window full screen or a window (one screen: the way out).
            row(const _Choice(_MenuKind.projectorWindow), s.projectorWindowMenu,
                checked: scope.playback.state.projectorFullScreen, key: viewerKeyLabel(ViewerAction.projectorWindow)),
            const PopupMenuDivider(),
            row(const _Choice(_MenuKind.settings), s.settingsMenu, key: settingsKeyLabel),
          ];
        },
        child: compact ? const HeaderMenuChip(text: '', icon: Icons.dashboard_customize_outlined) : HeaderMenuChip(text: s.workspaceMenu),
      ),
    );
  }
}

/// A header menu's button: its name and an arrow in a frame.
class HeaderMenuChip extends StatelessWidget {
  const HeaderMenuChip({super.key, required this.text, this.icon});

  final String text;

  /// 0.50.0 (P16): an icon before the words; with no words, the icon alone (a narrow title bar).
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    return Container(
      padding: EdgeInsets.fromLTRB(k.s.l, k.s.s, k.s.s, k.s.s),
      decoration: BoxDecoration(border: Border.all(color: k.c.accentBorder), borderRadius: BorderRadius.circular(k.r.m)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) Icon(icon, size: 16, color: k.c.accentForeground),
        if (icon != null && text.isNotEmpty) SizedBox(width: k.s.xs),
        if (text.isNotEmpty) Text(text, style: k.text(k.t.bodySmall, k.c.accentForeground)),
        SizedBox(width: k.s.xxs),
        Icon(Icons.arrow_drop_down_rounded, size: 18, color: k.c.accentForeground),
      ]),
    );
  }
}
