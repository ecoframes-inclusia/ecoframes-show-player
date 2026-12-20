// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Kit setup panel (0.15.0, P11d): the kit's tools and its profiles as two tabs of one panel
/// (they were the Kit tools and Profiles panels). Ctrl+Shift+4 opens it on the Tools tab,
/// Ctrl+Shift+5 on the Profiles tab (their old keys). Its header shows both panels' states: the
/// routing test or the speaker while they run, the profile in use.
library;

import 'package:flutter/material.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/panel_tabs.dart';
import '../../workspace/layout.dart';
import 'kit_tools_panel.dart';
import 'profiles_panel.dart';

class KitSetupPanel extends StatelessWidget {
  const KitSetupPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    return PanelTabsBody(
      panel: PanelId.kitSetup,
      labels: [s.tabName(PanelId.kitSetup, PanelTabs.tools), s.tabName(PanelId.kitSetup, PanelTabs.profiles)],
      bodies: [() => const KitToolsPanel(), () => const ProfilesPanel()],
    );
  }
}

class KitSetupTrailing extends StatelessWidget {
  const KitSetupTrailing({super.key});

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      const KitToolsTrailing(),
      SizedBox(width: k.s.s),
      const ProfilesTrailing(),
    ]);
  }
}
