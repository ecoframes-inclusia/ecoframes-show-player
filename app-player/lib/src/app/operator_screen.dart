// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../features/captions/live_captions_window.dart';
import '../features/checks/checks_sheet.dart';
import '../features/editor/editor_actions.dart' show pickDcpFolder;
import '../features/help/help_layer.dart';
import '../features/remote/remote_view.dart';
import '../features/safety/safety_bar.dart';
import '../features/settings/settings_window.dart';
import '../features/shortcuts/action_runner.dart';
import '../features/shortcuts/key_map.dart';
import '../features/shortcuts/viewer_keys.dart';
import '../features/showmode/show_mode_view.dart';
import '../features/source/source_panel.dart';
import '../features/training/training_strip.dart';
import '../l10n/help_strings.dart' show HelpTopic;
import '../theme/skin.dart';
import '../ui/key_tooltip.dart';
import '../workspace/arrange.dart';
import '../workspace/panel_frame.dart';
import '../workspace/workspace_actions.dart';
import '../workspace/workspace_tabs.dart';
import '../features/programme/programme_tools.dart';
import '../workspace/workspace_keys.dart' show settingsKeyLabel;
import '../workspace/workspace_view.dart';
import 'attention.dart';
import 'panels.dart';
import 'scope.dart';

/// The operator screen (the design notes of the player "The operator screen", "Workspace and skins"): the
/// header (the Show and Workspace menus, the show's title, the checks, the engine), the attention
/// strip, the workspace of panels, and the safety bar at the bottom, which nothing hides. Every key
/// of the key map works anywhere on it.
class OperatorScreen extends StatelessWidget {
  const OperatorScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    // The keys are handled above the Navigator (app.dart); this focus keeps them coming here.
    return Focus(
      autofocus: true,
      child: Scaffold(
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 46,
              decoration: BoxDecoration(color: k.c.panelHeader, border: Border(bottom: BorderSide(color: k.c.border))),
              padding: EdgeInsets.symmetric(horizontal: k.s.l),
              child: ListenableBuilder(
                listenable: Listenable.merge([scope.playback, scope.workspace]),
                builder: (context, _) {
                  final st = scope.playback.state;
                  // 0.42.2 (P12k): a window under 1300 px (1440 x 900 at 125 %, Greek, the source viewer's chip) lets the
                  // engine's line shorten with the show's title rather than overflow; wider, as before.
                  return LayoutBuilder(builder: (context, box) => Row(
                    children: [
                      // 0.48.0 (P14, item 10d): each part of the bar says what it is in the ? help mode
                      const HelpTarget(topic: HelpTopic.showMenu, child: _ShowMenu()),
                      SizedBox(width: k.s.s),
                      // 0.50.0 (P16, item 23e): Undo and Redo with the step's name
                      EditMenu(compact: box.maxWidth < 1300),
                      SizedBox(width: k.s.s),
                      WorkspaceMenu(compact: box.maxWidth < 1300),
                      SizedBox(width: k.s.s),
                      // 0.47.0 (P13, our item 20): the Panels list, and the workspaces as tabs (they say which
                      // one is in use: the "Layout: Show" label went)
                      const HelpTarget(topic: HelpTopic.panelsButton, child: PanelsButton()),
                      SizedBox(width: k.s.l),
                      HelpTarget(topic: HelpTopic.workspaceTabs, child: WorkspaceTabs(compact: box.maxWidth < 1700)),
                      SizedBox(width: k.s.xl),
                      Expanded(
                        child: Tooltip(
                          message: s.us.showTitleTip,
                          child: Text(
                            st.showPath == null ? s.noShowTitle : (st.show.title.isEmpty ? st.showPath! : st.show.title),
                            style: k.text(k.t.title - 1, k.c.textPrimary),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      // 0.32.0 (P11x): the venue the show plays in (amber when this laptop does not have it).
                      if (st.showPath != null && st.show.venue != null) ...[
                        Tooltip(
                          message: s.us.venueTip,
                          child: Text(
                            s.ve.operatorVenue(st.show.venue!.name, found: st.show.venue!.found),
                            key: const Key('operator-venue'),
                            style: k.text(k.t.label, st.show.venue!.found ? k.c.textSecondary : k.c.warning),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        SizedBox(width: k.s.l),
                      ],
                      // 0.47.0 (P13, spec item 13): the user level; a click opens Settings > You and this laptop.
                      // 0.48.0 (P14): under 1300 px (1440 x 900 at 125 %, Greek) only its icon, so the title bar's ? fits too
                      HelpTarget(topic: HelpTopic.levelLabel, child: LevelLabel(compact: box.maxWidth < 1400)),
                      SizedBox(width: k.s.s),
                      const HelpTarget(topic: HelpTopic.readiness, child: ChecksSummary()),
                      // P11b: which viewer has the Resolve keys, while the source viewer is open.
                      const KeysChip(),
                      const ShowModeChip(),
                      const RemoteChip(),
                      SizedBox(width: k.s.xl),
                      // 0.47.0 (P13, item 22): mpv's line at the Technician level; the Operator sees only a problem
                      if (scope.workspace.state.userLevel.tech || st.engine.health != EngineHealth.ready)
                      Flexible(
                        // 0.50.0 (P16): the Edit menu and 1920 x 1080 at 125 % (1536 px): compact under 1700 px
                        flex: box.maxWidth < 1700 ? 1 : 0,
                        // 0.47.0 (P13): the Operator reads "Player ready" (mpv's words in the tooltip and at the Technician
                        // level); a problem shows its words at both levels
                        child: HelpTarget(topic: HelpTopic.engineLine, child: Tooltip(
                          message: '${s.us.engineTip}\n${s.engineLine(st.engine)}',
                          child: Text(
                            scope.workspace.state.userLevel.tech ? s.engineLine(st.engine) : '${s.us.engineProblem}: ${s.engineLine(st.engine)}',
                            key: const Key('engine-line'),
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: k.text(k.t.bodySmall, st.engine.health == EngineHealth.ready ? k.c.textSecondary : k.c.warning),
                          ),
                        )),
                      ),
                      // 0.20.0 (P11i): the Settings window (Ctrl+,).
                      SizedBox(width: k.s.m),
                      // 0.48.0 (P14, item 10d): the Help menu (help mode, keys, the tour, the guide)
                      HelpButton(onKeys: () => runAction(context, PlayerAction.help)),
                      const HelpTarget(topic: HelpTopic.settings, child: SettingsGear()),
                    ],
                  ));
                },
              ),
            ),
            // 0.49.0 (P15, item 14b): a training run's banner, always visible (nothing else hides it)
            const TrainingStrip(),
            const AttentionStrip(),
            // P11a: while the panels can move.
            const ArrangeStrip(),
            Expanded(
              child: WorkspaceView(
                controller: scope.workspace,
                content: panelContent,
                onChange: (c) => changeWorkspace(context, c),
                onMove: (id, column, place) => movePanel(context, id, column, place),
                onChoose: (id) => choosePanel(context, id),
                dropHereText: s.arrangeDropHere,
                emptyText: s.workspaceEmpty,
                labels: PanelLabels(
                  collapse: s.collapsePanel,
                  open: s.openPanel,
                  maximise: s.maximisePanel,
                  restore: s.restorePanel,
                  hide: s.hidePanel,
                  drag: s.dragPanel,
                ),

              ),
            ),
            const SafetyBar(),
          ],
        ),
      ),
    );
  }
}

/// The Show file menu's Live text to phones (0.36.0, P12c).
const _liveCaptions = 'live_captions';

/// The Show file menu's Add a DCP folder (0.37.0, P12d).
const _addDcp = 'add_dcp';

/// 0.50.0 (P16, item 23d): a show file of Open recent.
class _Recent {
  const _Recent(this.path);

  final String path;
}

/// The show file's menu (P3b): open, new, save as, settings, each with its key; P11e: Auto-play all. The keys work
/// without it; the menu is for the mouse and lists them.
class _ShowMenu extends StatelessWidget {
  const _ShowMenu();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final k = Skin.of(context);
    return ExcludeFocus(
      child: PopupMenuButton<Object>(
        key: const Key('show-menu'),
        tooltip: s.showMenuHint,
        position: PopupMenuPosition.under,
        popUpAnimationStyle: AnimationStyle.noAnimation,
        onSelected: (a) => a == _liveCaptions
            ? unawaited(showLiveCaptions(context))
            : a == _addDcp
            ? unawaited(pickDcpFolder(context))
            : a is _Recent
            ? unawaited(AppScope.of(context).settings?.openShowFile(a.path))
            : (a is ShowFileTool ? runShowFileTool(context, a) : runAction(context, a as PlayerAction)),
        itemBuilder: (_) {
          // 0.50.0 (P16, item 23d): in plain words, as drawn: New show, Open..., Open recent, Save, Save a copy...,
          // Import a programme..., Print the run sheet (and the other exports), each with its key
          final scope = AppScope.of(context);
          final pc = s.pc;
          final recent = [for (final p in scope.workspace.state.recentShows) if (p != scope.playback.state.showPath) p];
          PopupMenuItem<Object> keyed(Key key, Object value, String label, String keys, {bool enabled = true}) => PopupMenuItem(
                key: key,
                value: value,
                enabled: enabled,
                child: Row(children: [
                  Expanded(child: Text(label)),
                  if (keys.isNotEmpty) ...[
                    SizedBox(width: k.s.xxl),
                    Text(keys, style: k.text(k.t.label, k.c.textSecondary)),
                  ],
                ]),
              );
          return [
            keyed(const Key('show-menu-newShow'), PlayerAction.newShow, pc.menuNewShow, keyLabel(PlayerAction.newShow)),
            keyed(const Key('show-menu-openShow'), PlayerAction.openShow, pc.menuOpen, keyLabel(PlayerAction.openShow)),
            PopupMenuItem<Object>(enabled: false, height: 28, child: Text(pc.menuRecent, style: k.text(k.t.label, k.c.textSecondary))),
            if (recent.isEmpty)
              PopupMenuItem<Object>(enabled: false, height: 32, child: Text(pc.menuRecentNone, style: k.text(k.t.bodySmall, k.c.textSecondary)))
            else
              for (final (i, p) in recent.indexed)
                PopupMenuItem<Object>(
                  key: Key('show-menu-recent-$i'),
                  value: _Recent(p),
                  height: 36,
                  enabled: scope.settings != null,
                  child: Tooltip(
                    message: p,
                    child: Padding(padding: EdgeInsets.only(left: k.s.l), child: Text(fileName(p), maxLines: 1, overflow: TextOverflow.ellipsis)),
                  ),
                ),
            // (every change is written to the show file at once: Save says so)
            PopupMenuItem<Object>(key: const Key('show-menu-saved'), enabled: false, child: Text(pc.menuSaved)),
            keyed(const Key('show-menu-saveShowAs'), PlayerAction.saveShowAs, pc.menuSaveCopy, keyLabel(PlayerAction.saveShowAs)),
            // 0.33.0 (P11y, ADR-0027 point 2): the programme and playlists in, the day's sheets out.
            const PopupMenuDivider(),
            for (final t in ShowFileTool.values) ...[
              if (t == ShowFileTool.exportRunSheet) const PopupMenuDivider(),
              PopupMenuItem(key: Key('show-menu-${t.name}'), value: t, child: Text(pc.menuTool(t) ?? s.pg.toolName(t))),
            ],
            const PopupMenuDivider(),
            keyed(const Key('show-menu-showSettings'), PlayerAction.showSettings, pc.menuShowSettings, keyLabel(PlayerAction.showSettings)),
            // P11e: every film then the next but the last (undo: Ctrl+Z); also in the Edit panel.
            PopupMenuItem(
              key: const Key('show-menu-auto-play'),
              value: PlayerAction.autoPlayAll,
              child: Text(s.actionLabel(PlayerAction.autoPlayAll)),
            ),
            // 0.57.0 (F, our 11-22 request): after a rehearsal with Next, the day starts again from the first item
            PopupMenuItem(
              key: const Key('show-menu-reset-rehearsal'),
              value: PlayerAction.resetRehearsal,
              enabled: !scope.playback.state.locked,
              child: Text(s.actionLabel(PlayerAction.resetRehearsal)),
            ),
          // 0.37.0 (P12d, ADR-0027 point 4): a DCP folder into the playlist.
          const PopupMenuDivider(),
          PopupMenuItem(key: const Key('show-menu-add-dcp'), value: _addDcp, child: Text(s.dcp.addFolder)),
          // 0.36.0 (P12c, ADR-0026): one caption at once on the phones.
          const PopupMenuDivider(),
          PopupMenuItem(key: const Key('show-menu-live-captions'), value: _liveCaptions, child: Text(s.cc.live)),
        ];
        },
        child: HeaderMenuChip(text: s.showMenu),
      ),
    );
  }
}

/// 0.50.0 (P16, item 23e): the Edit menu: Undo and Redo with the step's name and key (the keys work without it), and
/// what the history leaves out (this laptop's settings, the kit's actions).
class EditMenu extends StatelessWidget {
  const EditMenu({super.key, this.compact = false});

  /// Its icon alone (a title bar under 1300 px: 1440 x 900 at 125 %); the name in the tooltip.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final pc = s.pc;
    final k = Skin.of(context);
    final src = scope.source;
    PopupMenuItem<ViewerAction> row(Key key, ViewerAction a, String label, bool enabled) => PopupMenuItem(
          key: key,
          value: a,
          enabled: enabled,
          child: Row(children: [
            Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
            SizedBox(width: k.s.xxl),
            Text(viewerKeyLabel(a), style: k.text(k.t.label, k.c.textSecondary)),
          ]),
        );
    return ExcludeFocus(
      child: PopupMenuButton<ViewerAction>(
        key: const Key('edit-menu'),
        tooltip: pc.editMenuTip,
        position: PopupMenuPosition.under,
        popUpAnimationStyle: AnimationStyle.noAnimation,
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 460),
        onSelected: (a) => runViewerAction(context, a),
        itemBuilder: (_) => [
          row(const Key('edit-menu-undo'), ViewerAction.undo, src.undoTitle == null ? pc.nothingToUndo : pc.undoStep(src.undoTitle!), src.canUndo),
          row(const Key('edit-menu-redo'), ViewerAction.redo, src.redoTitle == null ? pc.nothingToRedo : pc.redoStep(src.redoTitle!), src.canRedo),
          const PopupMenuDivider(),
          PopupMenuItem<ViewerAction>(
            enabled: false,
            child: Text(pc.undoLeavesOut, style: k.text(k.t.bodySmall, k.c.textSecondary)),
          ),
        ],
        child: compact ? const HeaderMenuChip(text: '', icon: Icons.undo_rounded) : HeaderMenuChip(text: pc.editMenu),
      ),
    );
  }
}

/// 0.47.0 (P13, spec items 11 and 13): the user level as a small label in the title bar; its tooltip says what it is,
/// a click opens Settings on General (where it changes).
class LevelLabel extends StatelessWidget {
  const LevelLabel({super.key, this.compact = false});

  /// 0.48.0 (P14): the icon alone (a narrow window); the word stays in the tooltip and for a screen reader.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final us = scope.strings.us;
    final k = Skin.of(context);
    final l = scope.workspace.state.userLevel;
    return Tooltip(
      message: us.levelTip(l),
      child: ExcludeFocus(
        child: InkWell(
          key: const Key('level-label'),
          borderRadius: BorderRadius.circular(k.r.s),
          onTap: () => openSettings(context),
          child: Semantics(
            button: true,
            label: us.levelTip(l),
            excludeSemantics: true,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: k.s.s, vertical: k.s.xxs),
              decoration: BoxDecoration(
                border: Border.all(color: l.tech ? k.c.accentForeground : k.c.borderStrong),
                borderRadius: BorderRadius.circular(k.r.s),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(l.tech ? Icons.engineering_rounded : Icons.person_rounded, size: 14, color: l.tech ? k.c.accentForeground : k.c.textSecondary),
                if (!compact) ...[
                  SizedBox(width: k.s.xs),
                  Text(us.level(l), style: k.text(k.t.label, l.tech ? k.c.accentForeground : k.c.textSecondary)),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// The gear at the right of the top bar (0.20.0, P11i, a request of 2026-10-04): the
/// Settings window on General; its key (Ctrl+,) in the tooltip. Never takes the keyboard focus (the
/// key map's keys stay on the screen); Ctrl+, does the same from anywhere.
class SettingsGear extends StatelessWidget {
  const SettingsGear({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final k = Skin.of(context);
    return KeyTooltip(
      message: s.keyTooltip(s.se.gearTip, settingsKeyLabel),
      readKey: true,
      child: ExcludeFocus(
        child: IconButton(
          key: const Key('settings-gear'),
          onPressed: () => openSettings(context),
          visualDensity: VisualDensity.compact,
          icon: Icon(Icons.settings_rounded, size: 22, color: k.c.textSecondary),
        ),
      ),
    );
  }
}
