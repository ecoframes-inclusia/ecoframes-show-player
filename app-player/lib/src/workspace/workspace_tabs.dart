// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.47.0 (P13, our item 20 of 2026-10-26: "the workspaces are not easy to find in the menu"): the four
/// workspaces as tabs in the title bar, always in sight (Setup, Rehearsal, Show, Auracast & Wi-Fi: an icon, the
/// name, Alt+1..4 in the tooltip, the one in use highlighted, a dot when it was changed from its default), and the
/// Panels button: every panel grouped by its job, with a search box, a line saying what each is for, a tick for the
/// open ones, its key, and "Reset this workspace" with what changed. The Workspace menu keeps the rest (My layout,
/// Save as My layout, Reset, moving panels, the projector's window, the kit's web page, Settings).
library;

import 'package:flutter/material.dart';

import '../app/scope.dart';
import '../features/safety/confirm.dart';
import '../theme/skin.dart';
import '../ui/chips.dart' show CapsText;
import '../ui/dialog_footer.dart';
import '../ui/search_field.dart';
import 'arrange.dart';
import 'layout.dart';
import 'workspace.dart';
import 'workspace_actions.dart' show changeWorkspace;
import 'workspace_keys.dart';

/// The four workspaces, in the tabs' order (our).
const workspaceTabs = [NamedLayout.setup, NamedLayout.rehearsal, NamedLayout.show, NamedLayout.auracast];

IconData workspaceIcon(NamedLayout l) => switch (l) {
      NamedLayout.setup => Icons.build_rounded,
      NamedLayout.rehearsal => Icons.replay_rounded,
      NamedLayout.show => Icons.movie_rounded,
      NamedLayout.auracast => Icons.headphones_rounded,
      NamedLayout.mine => Icons.dashboard_customize_rounded,
    };

/// Workspace [l] differs from its default (the dot on its tab).
bool workspaceChanged(WorkspaceState st, NamedLayout l) => l != NamedLayout.mine && st.layouts[l] != Layouts.of(l);

/// The tabs. [compact]: a narrow title bar (1366 or 1440 px wide): the tabs not in use show their icon only (their
/// name in the tooltip), so none is ever cut.
class WorkspaceTabs extends StatelessWidget {
  const WorkspaceTabs({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final us = s.us;
    final k = Skin.of(context);
    final st = scope.workspace.state;
    return Semantics(
      container: true,
      label: us.workspacesLabel,
      explicitChildNodes: true,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final (i, l) in workspaceTabs.indexed)
          Builder(builder: (context) {
            final on = st.active == l;
            final changed = workspaceChanged(st, l);
            final name = s.layoutName(l);
            final color = on ? k.c.accentForeground : k.c.textSecondary;
            final tip = '${us.workspaceTip(name, layoutKeyLabel(l))}${changed ? '\n${us.workspaceChangedTip}' : ''}';
            return Tooltip(
              message: tip,
              child: Semantics(
                button: true,
                selected: on,
                label: us.workspaceTabSemantics(name, i + 1, workspaceTabs.length, changed: changed),
                excludeSemantics: true,
                child: ExcludeFocus(
                  child: InkWell(
                    key: Key('workspace-tab-${l.json}'),
                    borderRadius: BorderRadius.circular(k.r.s),
                    onTap: on ? null : () => changeWorkspace(context, UseLayout(l)),
                    child: Container(
                      padding: EdgeInsets.symmetric(horizontal: k.s.s, vertical: k.s.xs),
                      decoration: BoxDecoration(
                        color: on ? k.c.accentForeground.withValues(alpha: 0.12) : null,
                        border: Border(bottom: BorderSide(color: on ? k.c.accentForeground : Colors.transparent, width: 2)),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(workspaceIcon(l), size: 15, color: color),
                        if (on || !compact) ...[
                          SizedBox(width: k.s.xs),
                          Text(name, style: k.text(k.t.label, color)),
                        ],
                        if (changed)
                          Padding(
                            padding: const EdgeInsets.only(left: 3, bottom: 8),
                            child: Container(
                              key: Key('workspace-dot-${l.json}'),
                              width: 5,
                              height: 5,
                              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                            ),
                          ),
                      ]),
                    ),
                  ),
                ),
              ),
            );
          }),
      ]),
    );
  }
}

/// A panel (and the tab it opens on) in the Panels list.
typedef _Entry = ({PanelId panel, String? tab});

/// The panels by job (our groups); the Technician's group only at the Technician level.
List<(String, List<_Entry>)> _groups(BuildContext context, bool tech) {
  final us = AppScope.of(context).strings.us;
  return [
    (us.groupShow, const [
      (panel: PanelId.playlist, tab: null),
      (panel: PanelId.nowPlaying, tab: null),
      (panel: PanelId.timecode, tab: null),
      (panel: PanelId.preview, tab: null),
      (panel: PanelId.subtitles, tab: null),
      (panel: PanelId.cues, tab: null),
      (panel: PanelId.edit, tab: null),
      (panel: PanelId.logs, tab: PanelTabs.showLog),
    ]),
    (us.groupGuests, const [
      (panel: PanelId.kit, tab: null),
      (panel: PanelId.broadcasts, tab: null),
      (panel: PanelId.music, tab: null),
      (panel: PanelId.announcements, tab: null),
    ]),
    (us.groupPreparing, const [
      (panel: PanelId.checks, tab: null),
      (panel: PanelId.projector, tab: null),
      (panel: PanelId.patterns, tab: null),
    ]),
    if (tech)
      (us.groupTechnician, const [
        (panel: PanelId.routing, tab: null),
        (panel: PanelId.transmitters, tab: null),
        (panel: PanelId.kitSetup, tab: PanelTabs.tools),
        (panel: PanelId.kitSetup, tab: PanelTabs.profiles),
        (panel: PanelId.logs, tab: PanelTabs.kitLog),
      ]),
  ];
}

/// The Panels button, next to the Workspace menu.
class PanelsButton extends StatelessWidget {
  const PanelsButton({super.key});

  @override
  Widget build(BuildContext context) {
    final us = AppScope.of(context).strings.us;
    final k = Skin.of(context);
    return Tooltip(
      message: us.panelsTip,
      child: ExcludeFocus(
        child: InkWell(
          key: const Key('panels-button'),
          borderRadius: BorderRadius.circular(k.r.m),
          onTap: () => showPanels(context),
          child: Container(
            padding: EdgeInsets.fromLTRB(k.s.m, k.s.s, k.s.m, k.s.s),
            decoration: BoxDecoration(border: Border.all(color: k.c.accentBorder), borderRadius: BorderRadius.circular(k.r.m)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.view_quilt_rounded, size: 16, color: k.c.accentForeground),
              SizedBox(width: k.s.xs),
              Text(us.panelsButton, style: k.text(k.t.bodySmall, k.c.accentForeground)),
            ]),
          ),
        ),
      ),
    );
  }
}

Future<void> showPanels(BuildContext context) async {
  final us = AppScope.of(context).strings.us;
  await showDialog<void>(
    context: context,
    builder: (ctx) => KeyedDialog(
      title: us.panelsButton,
      body: const SizedBox(width: 620, height: 600, child: PanelsList()),
      onYes: () => Navigator.of(ctx).pop(),
      onNo: () => Navigator.of(ctx).pop(),
      // 0.49.0 (item 31, fix 2): the shared footer; Close is a text button as in every window.
      footer: DialogFooter(
          padding: DialogFooter.inside,
          cancel: DialogFooter.cancelButton(ctx, us.close, () => Navigator.of(ctx).pop(), key: const Key('panels-close'))),
    ),
  );
}

/// The list: a search box, the groups, and Reset this workspace.
class PanelsList extends StatefulWidget {
  const PanelsList({super.key});

  @override
  State<PanelsList> createState() => _PanelsListState();
}

class _PanelsListState extends State<PanelsList> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final us = s.us;
    final k = Skin.of(context);
    final ws = scope.workspace;
    return ListenableBuilder(
      listenable: ws,
      builder: (context, _) {
        final st = ws.state;
        final tech = st.userLevel.tech;
        final q = _search.text.trim().toLowerCase();
        String name(_Entry e) =>
            e.tab == null ? s.panelName(e.panel) : (e.tab == e.panel.tabs.first ? s.panelMenuName(e.panel) : s.tabMenuName(e.panel, e.tab!));
        bool open(_Entry e) => st.inSight(e.panel) && (e.tab == null || st.layout.slot(e.panel).activeTab == e.tab);
        final groups = [
          for (final (g, entries) in _groups(context, tech))
            (g, [for (final e in entries) if (q.isEmpty || '${name(e)} ${us.panelPurpose(e.panel, e.tab)}'.toLowerCase().contains(q)) e]),
        ].where((g) => g.$2.isNotEmpty).toList();
        final changes = st.active == NamedLayout.mine ? const <String>[] : _changes(context, st);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // 0.50.0 (P16): the shared search field
          SearchField(
            key: const Key('panels-search'),
            controller: _search,
            autofocus: true,
            hint: us.panelsSearch,
            clearTip: AppScope.of(context).strings.pc.clearSearch,
            onChanged: (_) => setState(() {}),
          ),
          SizedBox(height: k.s.s),
          // (a scroll view of a column, not a lazy list: every row is there for a screen reader and a search)
          Expanded(
            child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (groups.isEmpty) Text(us.panelsNone, style: k.text(k.t.bodySmall, k.c.textSecondary)),
              for (final (g, entries) in groups) ...[
                Padding(
                  padding: EdgeInsets.only(top: k.s.s, bottom: k.s.xxs),
                  child: CapsText(g, header: true),
                ),
                for (final e in entries)
                  Builder(builder: (context) {
                    final on = open(e);
                    final key = e.tab == null || e.tab == e.panel.tabs.firstOrNull ? panelKeyLabel(e.panel) : tabKeyLabel(e.panel, e.tab!);
                    final what = us.panelPurpose(e.panel, e.tab);
                    return Semantics(
                      button: true,
                      checked: on,
                      label: us.panelRowSemantics(name(e), what, on: on, key: key),
                      excludeSemantics: true,
                      child: InkWell(
                        key: Key('panels-row-${e.panel.json}${e.tab == null ? '' : '-${e.tab}'}'),
                        onTap: () => ws.arranging
                            ? choosePanel(context, e.panel)
                            : changeWorkspace(context, TogglePanel(e.panel, tab: e.tab)),
                        child: Padding(
                          padding: EdgeInsets.symmetric(vertical: k.s.xs),
                          child: Row(children: [
                            SizedBox(width: 24, child: on ? Icon(Icons.check_rounded, size: 18, color: k.c.accentForeground) : null),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(name(e), style: k.text(k.t.body, k.c.textPrimary)),
                                Text(what, style: k.text(k.t.caption, k.c.textSecondary)),
                              ]),
                            ),
                            if (key != null) Text(key, style: k.text(k.t.label, k.c.textSecondary)),
                          ]),
                        ),
                      ),
                    );
                  }),
              ],
            ])),
          ),
          if (st.active != NamedLayout.mine) ...[
            Divider(color: k.c.border),
            Text(changes.isEmpty ? us.workspaceAsBuilt(s.layoutName(st.active)) : us.workspaceChanges(changes),
                key: const Key('panels-changes'), style: k.text(k.t.bodySmall, k.c.textSecondary)),
            SizedBox(height: k.s.xs),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const Key('panels-reset'),
                onPressed: changes.isEmpty ? null : () => resetThisLayout(context),
                icon: const Icon(Icons.restart_alt_rounded, size: 18),
                label: Text(us.resetWorkspace(s.layoutName(st.active))),
              ),
            ),
          ],
        ]);
      },
    );
  }

  /// What differs from the workspace's default: moved, shown, hidden, opened, collapsed; the sizes in one word.
  List<String> _changes(BuildContext context, WorkspaceState st) {
    final s = AppScope.of(context).strings;
    final us = s.us;
    final now = st.layout, def = Layouts.of(st.active);
    if (now == def) return const [];
    final out = <String>[];
    for (final p in PanelId.values) {
      final a = now.slot(p), b = def.slot(p);
      if (now.where(p) != def.where(p) && !now.samePlaces(def)) out.add(us.panelMoved(s.panelName(p)));
      if (a.visible != b.visible) out.add(a.visible ? us.panelShown(s.panelName(p)) : us.panelHidden(s.panelName(p)));
      if (a.visible && b.visible && a.collapsed != b.collapsed) out.add(a.collapsed ? us.panelCollapsed(s.panelName(p)) : us.panelOpened(s.panelName(p)));
    }
    if (out.isEmpty) out.add(us.panelSizes);
    return out;
  }
}
