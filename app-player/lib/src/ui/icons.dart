// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The icons of the operator actions (Material Icons, bundled with Flutter: the same on every
/// system, and loaded in the golden tests).
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

/// The icon of [a] on its button; null: the label alone.
IconData? actionIcon(PlayerAction a) => switch (a) {
      PlayerAction.playPause => Icons.play_arrow_rounded,
      PlayerAction.stopToBlack => Icons.stop_rounded,
      PlayerAction.holding => Icons.image_outlined,
      PlayerAction.next => Icons.skip_next_rounded,
      PlayerAction.blackout || PlayerAction.blackoutSilent => Icons.visibility_off_outlined,
      PlayerAction.ackPrompt => Icons.check_rounded,
      PlayerAction.openKit => Icons.open_in_new_rounded,
      PlayerAction.addFilms => Icons.add_rounded,
      PlayerAction.editItem => Icons.edit_outlined,
      PlayerAction.removeItem => Icons.delete_outline_rounded,
      PlayerAction.moveUp => Icons.arrow_upward_rounded,
      PlayerAction.moveDown => Icons.arrow_downward_rounded,
      PlayerAction.subBottomEarlier || PlayerAction.subTopEarlier => Icons.fast_rewind_rounded,
      PlayerAction.subBottomLater || PlayerAction.subTopLater => Icons.fast_forward_rounded,
      PlayerAction.setIn => Icons.first_page_rounded,
      PlayerAction.setOut => Icons.last_page_rounded,
      PlayerAction.kitOnAir => Icons.sensors_rounded,
      PlayerAction.kitShowMode => Icons.lock_outline_rounded,
      PlayerAction.kitPresentation => Icons.timer_outlined,
      PlayerAction.checks => Icons.checklist_rounded,
      // P11c
      PlayerAction.intermissionNow || PlayerAction.addIntermission => Icons.local_cafe_outlined,
      PlayerAction.joinParts => Icons.link_rounded,
      PlayerAction.intermissionLater => Icons.add_rounded,
      PlayerAction.intermissionEarlier => Icons.remove_rounded,
      // P11e
      PlayerAction.autoPlayAll => Icons.playlist_play_rounded,
      PlayerAction.resetRehearsal => Icons.restart_alt_rounded,
      _ => null,
    };

/// Play or pause, by the state.
IconData playPauseIcon(bool playing) => playing ? Icons.pause_rounded : Icons.play_arrow_rounded;
