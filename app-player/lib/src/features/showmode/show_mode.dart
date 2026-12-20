// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Show mode for the operator window (P7, the design notes of the player "Show mode"): while it is on, the
/// close button, Alt+F4 and Ctrl+Q ask before quitting, and the window cannot be resized by accident
/// (no resize border, no maximise). It is on while a film is loaded (playing, paused or armed), and
/// always when the operator says so in Settings. Separately, the operator window can fill the
/// laptop's own display (F11). Not the kit's show mode (Ctrl+Shift+M, the hub's own).
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../app/scope.dart';
import '../../workspace/workspace.dart';
import '../playback/playback_controller.dart';

/// Why show mode is on.
enum ShowModeWhy {
  /// Always on (Settings).
  setting('setting'),

  /// A film is loaded.
  film('film');

  const ShowModeWhy(this.json);

  final String json;
}

/// What the operator window should be.
@immutable
class WindowMode {
  const WindowMode({required this.locked, required this.fullScreen});

  /// No resize border, no maximise (show mode).
  final bool locked;

  /// Borderless over the whole main display (the laptop's own screen).
  final bool fullScreen;

  @override
  bool operator ==(Object other) => other is WindowMode && other.locked == locked && other.fullScreen == fullScreen;

  @override
  int get hashCode => Object.hash(locked, fullScreen);

  @override
  String toString() => 'WindowMode(locked: $locked, fullScreen: $fullScreen)';
}

/// The operator window's frame (the Windows runner's channel `ecoframes/window`; a fake in tests).
abstract class WindowControl {
  /// Applies [m]; returns what the window reports (for the log), or null when it cannot.
  Future<Map<String, Object?>?> apply(WindowMode m);

  /// 0.45.2 (P12p): the operator window to the front (restored when minimized): a question opens while another
  /// window is over it (the projector's own window on the same screen, the rehearsal sandbox); true when Windows
  /// made it the foreground window.
  Future<bool> front();
}

/// 0.45.2 (P12p): the operator window to the front for a dialog that opens now (a question nobody would see under the
/// projector's window); nothing without a window (tests, other systems).
void operatorWindowToFront(BuildContext context) {
  final w = context.getInheritedWidgetOfExactType<AppScope>()?.showMode?.window;
  if (w != null) unawaited(w.front().then((_) {}, onError: (Object _) {}));
}

/// The Windows runner (windows/runner/flutter_window.cpp): the frame is changed on the window's own
/// thread. Other systems (and a runner without the channel) answer nothing; show mode then only asks
/// before quitting.
class ChannelWindowControl implements WindowControl {
  ChannelWindowControl([this.channel = const MethodChannel('ecoframes/window')]);

  final MethodChannel channel;

  @override
  Future<Map<String, Object?>?> apply(WindowMode m) async {
    try {
      final r = await channel.invokeMapMethod<String, Object?>('apply', {'locked': m.locked, 'fullScreen': m.fullScreen});
      return r;
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      return {'error': e.message ?? e.code};
    }
  }

  @override
  Future<bool> front() async {
    try {
      return await channel.invokeMethod<bool>('front') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}

/// Show mode's state: the setting (Settings, remembered in workspace.json) and the film loaded
/// together; tells the window when what it should be changes.
class ShowModeController extends ChangeNotifier {
  ShowModeController({required this.workspace, required this.playback, this.window, this.onChange}) {
    workspace.addListener(_update);
    playback.addListener(_update);
    _update();
  }

  final WorkspaceController workspace;
  final PlaybackController playback;
  final WindowControl? window;

  /// Show mode turned on or off (the show log).
  final void Function(bool on, ShowModeWhy? why)? onChange;

  bool _on = false;
  ShowModeWhy? _why;
  WindowMode? _applied;

  /// The last answer of the window (for the log and tests).
  Map<String, Object?>? lastWindowReport;

  bool get on => _on;
  ShowModeWhy? get why => _why;

  /// The operator window fills the laptop's own display (F11).
  bool get fullScreen => workspace.state.operatorFullScreen;

  WindowMode get mode => WindowMode(locked: _on, fullScreen: fullScreen);

  void _update() {
    final why = workspace.state.showMode ? ShowModeWhy.setting : (playback.state.locked ? ShowModeWhy.film : null);
    final on = why != null;
    final changed = on != _on || why != _why;
    final turned = on != _on;
    _on = on;
    _why = why;
    if (turned) onChange?.call(on, why);
    if (changed) notifyListeners();
    _applyWindow();
  }

  void _applyWindow() {
    final w = window;
    final m = mode;
    if (w == null || m == _applied) return;
    _applied = m;
    unawaited(w.apply(m).then((r) => lastWindowReport = r));
  }

  void setAlways(bool always) => workspace.setShowMode(always);

  void toggleFullScreen() => workspace.setOperatorFullScreen(!fullScreen);

  @override
  void dispose() {
    workspace.removeListener(_update);
    playback.removeListener(_update);
    super.dispose();
  }
}

/// F11: the operator window full screen, or back.
class FullScreenIntent extends Intent {
  const FullScreenIntent();
}

const fullScreenKeyLabel = 'F11';

Map<ShortcutActivator, Intent> showModeShortcuts() => const {
      SingleActivator(LogicalKeyboardKey.f11): FullScreenIntent(),
    };
