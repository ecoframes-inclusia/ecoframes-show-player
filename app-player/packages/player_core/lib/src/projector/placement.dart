// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Where the projector's window opens (P11b, the design notes of the player "Version 0.13.0 (P11b)"): full
/// screen on the show's projector display only when that display is an extended second display;
/// otherwise a window on the main display, so it never covers the operator's only screen (our
/// test of 0.12.0 with one monitor, 2026-10-03: the full-screen projector window covered
/// everything and he found no way out).
library;

import '../checks/probes.dart';
import '../msg.dart';
import '../show/show.dart';

class ProjectorPlacement {
  const ProjectorPlacement({required this.fullScreen, required this.oneScreen, this.note});

  /// As the show file says, on its display.
  const ProjectorPlacement.fullScreen()
      : fullScreen = true,
        oneScreen = false,
        note = null;

  /// The window opens full screen (mpv `--fullscreen` on the show's display).
  final bool fullScreen;

  /// The window is on the operator's own display: it opens as a window, not on top, with Esc and
  /// F11 in it to switch.
  final bool oneScreen;

  /// Why it opens as a window (for the operator), or null.
  final Msg? note;

  @override
  bool operator ==(Object other) =>
      other is ProjectorPlacement && other.fullScreen == fullScreen && other.oneScreen == oneScreen && other.note == note;

  @override
  int get hashCode => Object.hash(fullScreen, oneScreen, note);

  @override
  String toString() => 'ProjectorPlacement(fullScreen: $fullScreen, oneScreen: $oneScreen)';
}

/// The placement for [p] with Windows' [displays] (null or empty: not known, so as the show says).
ProjectorPlacement placeProjector(ProjectorConfig p, List<DisplayInfo>? displays) {
  if (!p.fullscreen) {
    // The show (or --rehearsal) asks for a window.
    return const ProjectorPlacement(fullScreen: false, oneScreen: true);
  }
  if (displays == null || displays.isEmpty) return const ProjectorPlacement.fullScreen();
  ProjectorPlacement window(Msg why) => ProjectorPlacement(
      fullScreen: false,
      oneScreen: true,
      note: Msg('projector.window_note', '${why.en}: the projector window opened as a window on this screen. Shift+F11 makes it full screen; '
          'Esc or F11 in it make it a window again.', {...why.args, 'why': why.code}));
  if (displays.length == 1) {
    return window(const Msg('projector.why_one', 'Windows has one display (the projector is not connected, or the screens are duplicated)'));
  }
  final n = p.screen;
  if (n == null) {
    return window(const Msg('projector.why_no_screen', 'the show file does not say which display is the projector (projector.screen)'));
  }
  if (n < 0 || n >= displays.length) {
    return window(Msg('projector.why_out_of_range', 'the show file says display $n, Windows has ${displays.length}', {'n': n, 'count': displays.length}));
  }
  final d = displays[n];
  if (displays.any((x) => x != d && x.left == d.left && x.top == d.top && x.right == d.right && x.bottom == d.bottom)) {
    return window(Msg('projector.why_duplicate', 'display $n shows the same picture as another one (duplicated)', {'n': n}));
  }
  if (d.primary) {
    return window(Msg('projector.why_primary', 'display $n is the main display, where the operator window is', {'n': n}));
  }
  return const ProjectorPlacement.fullScreen();
}

/// 0.45.2 (P12p): a key pressed in the projector's own window when it is on the operator's display (one screen), sent
/// by mpv to the engine ([ShowEngine.projectorKeys]): Ctrl+I, or any other key.
enum ProjectorKey { intermissionNow, front }

/// The `script-message` of [ProjectorKey] (mpv's `client-message` event to the engine's connection).
const projectorKeyMessage = 'ecoframes-projector-key';