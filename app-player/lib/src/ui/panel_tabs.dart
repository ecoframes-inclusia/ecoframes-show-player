// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The tabs of a panel that has two (0.15.0, P11d): Logs (Show, Kit) and Kit setup (Tools,
/// Profiles). The tab in use is the layout's (kept in workspace.json per layout); each tab's key is
/// in its tooltip (0.17.0); a click changes the tab (never takes the keyboard focus: the keys keep their meaning). Only
/// the tab in use is built, so a tab that reads the hub (the kit's log) reads it only while it shows.
library;

import 'package:flutter/material.dart';

import '../app/scope.dart';
import '../theme/skin.dart';
import '../workspace/layout.dart';
import '../workspace/workspace.dart';
import '../workspace/workspace_keys.dart';
import 'chips.dart' show CapsText;
import 'key_tooltip.dart';

class PanelTabsBody extends StatelessWidget {
  const PanelTabsBody({super.key, required this.panel, required this.labels, required this.bodies});

  final PanelId panel;

  /// Each tab's words, in [PanelId.tabs]' order.
  final List<String> labels;

  /// Each tab's body, in the same order.
  final List<Widget Function()> bodies;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final k = Skin.of(context);
    final c = k.c;
    return ListenableBuilder(
      listenable: scope.workspace,
      builder: (context, _) {
        final tabs = panel.tabs;
        final active = scope.workspace.layout.slot(panel).activeTab ?? tabs.first;
        Widget tab(int i) {
          final t = tabs[i];
          final on = t == active;
          final key = tabKeyLabel(panel, t);
          final tab = Semantics(
            button: true,
            selected: on,
            label: key == null ? labels[i] : scope.strings.keySemantics(labels[i], key),
            excludeSemantics: true,
            child: InkWell(
              key: Key('tab-${panel.json}-$t'),
              canRequestFocus: false,
              onTap: on ? null : () => scope.workspace.apply(SetPanelTab(panel, t)),
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: k.s.l, vertical: k.s.xs),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: on ? c.accentForeground : Colors.transparent, width: 2)),
                ),
                // 0.49.0 (item 31, fixes 6 and 9): the tab's capitals made here ('SHOW' and 'INCLUSIA' alike)
                child: CapsText(labels[i], style: k.text(k.t.label, on ? c.accentForeground : c.textSecondary, spacing: k.t.tracking)),
              ),
            ),
          );
          // 0.17.0: the key in the tooltip, not drawn on the tab.
          return key == null ? tab : KeyTooltip(message: scope.strings.keyTooltip(labels[i], key), child: tab);
        }

        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.border))),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [for (var i = 0; i < tabs.length; i++) tab(i)]),
            ),
          ),
          Expanded(child: KeyedSubtree(key: Key('tab-body-${panel.json}-$active'), child: bodies[tabs.indexOf(active)]())),
        ]);
      },
    );
  }
}
