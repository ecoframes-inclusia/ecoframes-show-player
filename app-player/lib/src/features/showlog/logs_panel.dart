// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Logs panel (0.15.0, P11d): the show log and the kit's log as two tabs of one panel (they were
/// the Show log and Kit log panels). Ctrl+8 opens it on the Show tab, Ctrl+Shift+6 on the Kit tab
/// (their old keys); the kit's log reads the hub only while its tab shows.
library;

import 'package:flutter/material.dart';

import '../../app/scope.dart';
import '../../ui/panel_tabs.dart';
import '../../workspace/layout.dart';
import '../kit/kit_log_panel.dart';
import 'show_log_panel.dart';

class LogsPanel extends StatelessWidget {
  const LogsPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    return ListenableBuilder(
      listenable: scope.workspace,
      builder: (context, _) {
        // 0.47.0 (P13, spec item 11): Inclusia's log is the Technician level's; the Operator sees the show log alone.
        if (!scope.workspace.state.userLevel.tech) return const ShowLogPanel();
        return PanelTabsBody(
          panel: PanelId.logs,
          labels: [s.tabName(PanelId.logs, PanelTabs.showLog), s.tabName(PanelId.logs, PanelTabs.kitLog)],
          bodies: [() => const ShowLogPanel(), () => const KitLogPanel()],
        );
      },
    );
  }
}

/// The Logs panel's header: the kit log's (a hub without a log says so).
class LogsTrailing extends StatelessWidget {
  const LogsTrailing({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: AppScope.of(context).workspace,
        builder: (context, _) => AppScope.of(context).workspace.state.userLevel.tech ? const KitLogTrailing() : const SizedBox.shrink(),
      );
}
