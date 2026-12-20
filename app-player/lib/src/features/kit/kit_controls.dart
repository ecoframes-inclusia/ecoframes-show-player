// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';

/// The kit's controls in the kit panel (P4): the broadcasts on or off, show mode, T, the phone
/// copies' setting (read only: control.ini), a request waiting for a tap on the hub, and the last
/// result. Every change goes through the hub's control API (kit_actions.dart).
///
/// 0.47.0 (P13, spec items 11 and 14c): Stop broadcasts and Change T only at the Technician level (not shown at the
/// Operator level: their keys say so); Stop broadcasts says who loses the sound and asks first (kit_actions.dart).
/// [compact]: one row under the Inclusia panel's channel rows, the waiting request or the last result beside it.
class KitControls extends StatelessWidget {
  const KitControls({super.key, this.compact = false, this.tech});

  final bool compact;

  /// The Technician level; null: the workspace's.
  final bool? tech;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final c = k.c;
    final kit = scope.kit;
    return ListenableBuilder(
      listenable: Listenable.merge([kit, scope.workspace]),
      builder: (context, _) {
        final v = kit.view;
        final on = kit.commands != null && v.online && !kit.busy;
        final show = v.state == 'show';
        final technician = tech ?? scope.workspace.state.userLevel.tech;
        final buttons = [
          if (technician)
            SmallActionButton(PlayerAction.kitOnAir, v.onAir ? s.kitStop : s.kitStart,
                key: const Key('kit-onair'), enabled: on && !(show && !v.onAir), destructive: v.onAir),
          SmallActionButton(PlayerAction.kitShowMode, show ? s.kitShowOff : s.kitShowOn,
              key: const Key('kit-show'), enabled: on && v.pending == null, selected: show),
          if (technician) SmallActionButton(PlayerAction.kitPresentation, s.kitT, key: const Key('kit-t'), enabled: on && !show),
        ];
        final notice = kit.notice != null && kit.noticeFrom == null ? kit.notice : null;
        if (compact) {
          final (text, warn) = v.pending != null
              ? (s.kitPending(v.pending!), true)
              : notice != null
                  ? (s.msg(notice), !kit.noticeOk)
                  : (show ? s.kitShowLocked : '', false);
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Wrap(spacing: k.s.s, runSpacing: k.s.xs, children: buttons),
            if (text.isNotEmpty)
              Padding(
                padding: EdgeInsets.only(top: k.s.xxs),
                child: Semantics(
                  liveRegion: true,
                  child: Tooltip(
                    message: text,
                    child: Text(text,
                        key: Key(v.pending != null ? 'kit-pending' : (notice != null ? 'kit-notice' : 'kit-show-locked')),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: k.text(k.t.caption, warn ? c.warning : c.textSecondary)),
                  ),
                ),
              ),
          ]);
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SectionLabel(s.kitControl),
          Wrap(spacing: k.s.m, runSpacing: k.s.s, children: buttons),
          if (show)
            Padding(
              padding: EdgeInsets.only(top: k.s.xs),
              child: Text(s.kitShowLocked, style: k.text(k.t.label, c.textSecondary)),
            ),
          if (v.pending != null)
            Padding(
              padding: EdgeInsets.only(top: k.s.xs),
              child: Text(s.kitPending(v.pending!), key: const Key('kit-pending'), style: k.text(k.t.bodySmall, c.warning)),
            ),
          if (notice != null)
            Padding(
              padding: EdgeInsets.only(top: k.s.xs),
              child: Semantics(
                liveRegion: true,
                child: Text(s.msg(notice), key: const Key('kit-notice'), style: k.text(k.t.bodySmall, kit.noticeOk ? c.textPrimary : c.warning)),
              ),
            ),
          if (v.directSettingOn != null)
            Padding(
              padding: EdgeInsets.only(top: k.s.xs),
              child: Text(s.directSetting(v), style: k.text(k.t.label, c.textSecondary)),
            ),
        ]);
      },
    );
  }
}
