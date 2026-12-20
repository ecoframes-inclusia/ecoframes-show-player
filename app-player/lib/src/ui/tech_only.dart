// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.47.0 (P13, spec item 11): what a Technician-only panel or settings group shows at the Operator level: what it
/// is for, and how to change the level (no PIN); its controls are not shown at all.
library;

import 'package:flutter/material.dart';

import '../app/scope.dart';
import '../features/settings/settings_window.dart' show openSettings;
import '../theme/skin.dart';

class TechOnlyNotice extends StatelessWidget {
  const TechOnlyNotice({super.key, this.settingsButton = true});

  /// The Open Settings button (not inside the Settings window itself).
  final bool settingsButton;

  @override
  Widget build(BuildContext context) {
    final us = AppScope.of(context).strings.us;
    final k = Skin.of(context);
    return Padding(
      key: const Key('tech-only'),
      padding: EdgeInsets.all(k.s.l),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Icon(Icons.engineering_rounded, size: 18, color: k.c.textSecondary),
          SizedBox(width: k.s.s),
          Flexible(child: Text(us.techOnly, style: k.text(k.t.body, k.c.textPrimary))),
        ]),
        SizedBox(height: k.s.xs),
        Text(us.techOnlyHint, style: k.text(k.t.bodySmall, k.c.textSecondary)),
        if (settingsButton) ...[
          SizedBox(height: k.s.s),
          OutlinedButton(key: const Key('tech-only-settings'), onPressed: () => openSettings(context), child: Text(us.openSettings)),
        ],
      ]),
    );
  }
}
