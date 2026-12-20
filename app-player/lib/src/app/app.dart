// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:async';
import 'dart:ui' show AppExitResponse, AppExitType;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:player_core/player_core.dart';

import '../features/checks/prepare_laptop.dart';
import '../features/announce/announce_controller.dart';
import '../features/music/music_controller.dart';
import '../features/patterns/patterns_controller.dart';
import '../features/checks/checks_controller.dart';
import '../features/editor/edit_commands.dart';
import '../features/editor/edit_panel.dart' show EditTabIntent, editTabShortcuts, switchEditTab;
import '../features/help/help_layer.dart';
import '../features/kit/kit_controller.dart';
import '../features/kit/kit_ui.dart' show KitZone;
import '../features/monitor/monitor_controller.dart';
import '../features/playback/playback_controller.dart';
import '../features/playlist/thumb_controller.dart';
import '../features/projector/projector_controller.dart';
import '../features/remote/remote_controller.dart';
import '../features/schedule/schedule_controller.dart';
import '../features/lights/lights_controller.dart';
import '../features/captions/captions_controller.dart';
import '../features/dcp/dcp_controller.dart';
import '../features/playlist/film_checks.dart';
import '../features/sound/sound_controller.dart';
import '../features/settings/settings_host.dart';
import '../features/shortcuts/action_runner.dart';
import '../features/showmode/show_mode.dart';
import '../features/shortcuts/key_map.dart';
import '../features/shortcuts/viewer_keys.dart';
import '../features/source/source_controller.dart';
import '../features/showlog/log_controller.dart';
import '../features/training/training_controller.dart';
import '../l10n/strings.dart';
import '../l10n/strings_el.dart';
import '../theme/skin.dart';
import '../theme/theme.dart';
import '../workspace/workspace.dart';
import '../features/help/first_start.dart' show showFirstStart;
import '../workspace/arrange.dart' show announce;
import '../workspace/workspace_actions.dart';
import '../workspace/workspace_keys.dart';
import 'operator_screen.dart';
import 'panels.dart';
import 'scope.dart';
import '../features/safety/blackout_gate.dart';

class PlayerApp extends StatefulWidget {
  const PlayerApp({
    super.key,
    required this.playback,
    required this.kit,
    required this.schedule,
    required this.checks,
    this.monitor,
    this.editor,
    this.workspace,
    this.log,
    this.thumbs,
    this.projector,
    this.showMode,
    this.remote,
    this.source,
    this.patterns,
    this.music,
    this.announcements,
    this.settings,
    this.lights,
    this.sound,
    this.captions,
    this.dcp,
    this.filmChecks,
    this.training,
    this.strings,
    this.clock = DateTime.now,
    this.startTour = false,
    this.laptopCheck = false,
    this.guidePdf,
    this.help,
  });

  final PlaybackController playback;
  final KitController kit;
  final ScheduleController schedule;
  final ChecksController checks;

  /// The confidence monitor; null = off, never turned on.
  final MonitorController? monitor;

  /// The playlist editor (P3b); null = none.
  final EditCommands? editor;

  /// The skin and the layout (P5); null = Cinema and the Show layout, not saved.
  final WorkspaceController? workspace;

  /// The show log's lines (P5); null = none.
  final LogController? log;

  /// The poster thumbnails (P5); null = none.
  final ThumbController? thumbs;

  /// The projector over the network (P6); null = none.
  final ProjectorController? projector;

  /// Show mode for this window (P7); null = never on.
  final ShowModeController? showMode;

  /// OSC in (P8); null = none.
  final RemoteController? remote;

  /// The source viewer (P11b); null = none (it never opens).
  final SourceController? source;

  /// The Setup patterns panel (0.18.0); null = none (its buttons are refused).
  final PatternsController? patterns;

  /// The Radio / Music panel (0.19.0); null = none (its buttons are refused).
  final MusicController? music;

  /// The Announcements panel (0.21.0); null = none (its buttons are refused).
  final AnnouncementsController? announcements;

  /// The Settings window's folders, laptop outputs and PIN (0.20.0); null = none.
  final SettingsHost? settings;
  final LightsController? lights;
  final SoundController? sound;
  final CaptionsController? captions;
  final DcpController? dcp;
  final FilmChecks? filmChecks;

  /// 0.49.0 (P15, item 14b): a `--training` run's training; null = a festival run.
  final TrainingController? training;

  /// Fixed strings (some tests); null = the workspace's language (Settings; the default follows Windows).
  final AppStrings? strings;
  final DateTime Function() clock;

  /// 0.48.0 (P14, item 10d): the first start (main.dart: the workspace has not seen the tour): the tour begins.
  final bool startTour;

  /// 0.49.0 (P15, item 30): `--laptop-check`: Prepare this laptop opens at start; closing it ends the app.
  final bool laptopCheck;

  /// The operator guide's PDF for the Help menu (the package's, next to its app folder); null: none.
  final String? guidePdf;

  /// The help mode's controller (tests); null: the layer's own.
  final HelpController? help;

  @override
  State<PlayerApp> createState() => _PlayerAppState();
}

class _PlayerAppState extends State<PlayerApp> {
  final _navigator = GlobalKey<NavigatorState>();
  late final _monitorOff = MonitorController.off();
  late final _workspace = widget.workspace ?? WorkspaceController(skins: SkinLibrary.builtIn);
  late final _log = widget.log ?? LogController();
  late final _thumbs = widget.thumbs ?? ThumbController();
  late final _projector = widget.projector ?? ProjectorController.none();
  late final _source = widget.source ?? SourceController.none(widget.playback);
  late final _patterns = widget.patterns ?? PatternsController.none();
  late final _music = widget.music ?? MusicController.none();
  late final _announcements = widget.announcements ?? AnnouncementsController.none();

  /// The themes made so far, by skin (made once: a splitter's move must not rebuild the theme).
  final _themes = <Skin, ThemeData>{};
  late Skin _skin;
  late String _language;
  late double _textScale;

  /// The window's close button and Alt+F4 (Windows asks the app first): the same as Ctrl+Q, so it asks
  /// while a film plays or show mode is on (P7), and the app ends at once (without it the engine waits
  /// for the mpv pipe's reader).
  late final AppLifecycleListener _exit;

  @override
  void initState() {
    super.initState();
    _skin = _workspace.skin;
    _language = _workspace.language;
    _textScale = _workspace.state.textScale;
    _workspace.addListener(_onWorkspace);
    // 0.50.0 (P16, item 23d): each show file opened goes first in the Show file menu's Open recent
    widget.playback.addListener(_onShowPath);
    _onShowPath();
    // 0.50.0 (P16, item 23b): a laptop's first start: the five steps (skippable), then the tour if asked
    if (widget.startTour) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _navigator.currentContext;
        if (ctx == null || !ctx.mounted) return;
        unawaited(showFirstStart(ctx, onTour: () => HelpScope.maybeOf(ctx)?.startTour()));
      });
    }
    // 0.15.0: the panels that follow their contents (Cues, Subtitles, the Preview) hear what there
    // is to show from the film, the cues, the monitor and the source viewer.
    _listenNeeds();
    _exit = AppLifecycleListener(onExitRequested: _onExitRequested);
    // OSC in (P8): a window open over the operator screen (a dialog, an editor, a menu) stops every
    // remote command but BLACKOUT, as it stops the keys.
    widget.remote?.isDialogOpen = () => _navigator.currentState?.canPop() ?? false;
    HardwareKeyboard.instance.addHandler(_onRawKey);
    _projectorKeys = widget.playback.projectorKeys?.listen(_onProjectorKey);
    if (widget.laptopCheck) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _navigator.currentContext;
        if (ctx != null) showPrepareLaptop(ctx, onClosed: () => ServicesBinding.instance.exitApplication(AppExitType.required));
      });
    }
  }

  StreamSubscription<ProjectorKey>? _projectorKeys;

  /// 0.45.2 (P12p): a key in the projector's own window on the operator's screen (the rehearsal sandbox): the
  /// operator window comes to the front; Ctrl+I asks INTERMISSION NOW as the key does here (not while a dialog is
  /// open: it is in front now and has the keys).
  void _onProjectorKey(ProjectorKey k) {
    final ctx = _navigator.currentContext;
    widget.showMode?.window?.front().then((_) {}, onError: (Object _) {});
    if (ctx == null || k != ProjectorKey.intermissionNow) return;
    if (_navigator.currentState?.canPop() ?? false) return;
    unawaited(runAction(ctx, PlayerAction.intermissionNow));
  }

  /// P11b: K held with J or L (a frame when tapped, slow while held), seen on the raw keys: the
  /// shortcuts do not tell a held key from a tap. Never takes a key.
  bool _onRawKey(KeyEvent e) {
    final src = _source;
    src.kHeld = HardwareKeyboard.instance.logicalKeysPressed.contains(LogicalKeyboardKey.keyK);
    final jl = e.logicalKey == LogicalKeyboardKey.keyJ || e.logicalKey == LogicalKeyboardKey.keyL;
    if (!jl || !src.sourceFocused) return false;
    if (e is KeyRepeatEvent && src.kHeld && _keysOn(false)) {
      src.keyRepeating = true;
      unawaited(e.logicalKey == LogicalKeyboardKey.keyL ? src.forward() : src.reverse());
    } else if (e is KeyUpEvent) {
      src.keyRepeating = false;
      unawaited(src.slowReleased());
    } else if (e is KeyDownEvent) {
      src.keyRepeating = false;
    }
    return false;
  }

  Future<AppExitResponse> _onExitRequested() async {
    final ctx = _navigator.currentContext;
    if (ctx == null) return AppExitResponse.exit;
    await runAction(ctx, PlayerAction.quit);
    // Quit ends the process itself; still here: the operator kept the app open.
    return AppExitResponse.cancel;
  }

  Listenable? _needsFrom;

  void _listenNeeds() {
    _needsFrom?.removeListener(_updateNeeds);
    _needsFrom = Listenable.merge([widget.playback, widget.monitor ?? _monitorOff, _source, _workspace])
      ..addListener(_updateNeeds);
    _updateNeeds();
  }

  @override
  void didUpdateWidget(PlayerApp old) {
    super.didUpdateWidget(old);
    if (old.playback != widget.playback || old.monitor != widget.monitor) _listenNeeds();
  }

  void _updateNeeds() {
    _workspace.setNeeds(panelNeeds(widget.playback, widget.monitor ?? _monitorOff, _source, _workspace));
  }

  String? _shownPath;
  void _onShowPath() {
    final p = widget.playback.state.showPath;
    if (p == null || p == _shownPath) return;
    _shownPath = p;
    _workspace.addRecentShow(p);
  }

  /// Only a new skin or language rebuilds the app; the layout's own changes redraw the workspace alone.
  void _onWorkspace() {
    // By the skin itself: an imported skin may come again with the same id and other colours (P8).
    if (!identical(_workspace.skin, _skin) || _workspace.language != _language || _workspace.state.textScale != _textScale) {
      setState(() {
        _skin = _workspace.skin;
        _language = _workspace.language;
        _textScale = _workspace.state.textScale;
      });
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onRawKey);
    unawaited(_projectorKeys?.cancel());
    _needsFrom?.removeListener(_updateNeeds);
    if (widget.source == null) _source.dispose();
    _exit.dispose();
    _workspace.removeListener(_onWorkspace);
    widget.playback.removeListener(_onShowPath);
    _monitorOff.dispose();
    if (widget.workspace == null) _workspace.dispose();
    if (widget.log == null) _log.dispose();
    if (widget.thumbs == null) _thumbs.dispose();
    if (widget.projector == null) _projector.dispose();
    if (widget.patterns == null) _patterns.dispose();
    if (widget.music == null) _music.dispose();
    if (widget.announcements == null) _announcements.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skin = _workspace.skin;
    final theme = _themes.putIfAbsent(skin, () => skinTheme(skin));
    final strings = widget.strings ?? stringsFor(_language);
    // 0.47.0 (P13, item 16): the Inclusia panel names the languages in the operator's language
    widget.kit.label = strings.us.versionLabel;
    return AppScope(
      playback: widget.playback,
      kit: widget.kit,
      schedule: widget.schedule,
      checks: widget.checks,
      monitor: widget.monitor ?? _monitorOff,
      workspace: _workspace,
      log: _log,
      thumbs: _thumbs,
      projector: _projector,
      source: _source,
      patterns: _patterns,
      music: _music,
      announcements: _announcements,
      editor: widget.editor,
      showMode: widget.showMode,
      remote: widget.remote,
      settings: widget.settings,
      lights: widget.lights,
      sound: widget.sound,
      captions: widget.captions,
      dcp: widget.dcp,
      filmChecks: widget.filmChecks,
      training: widget.training,
      strings: strings,
      clock: widget.clock,
      child: MaterialApp(
        title: strings.appTitle,
        // Flutter's own words (a text field's menu, tooltips) in the same language (P6).
        locale: strings.locale,
        supportedLocales: const [Locale('en'), Locale('el')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        debugShowCheckedModeBanner: false,
        theme: theme,
        themeAnimationDuration: Duration.zero,
        navigatorKey: _navigator,
        // The key map sits above the Navigator, so it reaches the dialogs too: a dialog stops every
        // key but BLACKOUT (safety/confirm.dart), which always gets here.
        builder: (context, child) => Shortcuts(
          shortcuts: {...shortcutMap(), ...viewerShortcuts(), ...workspaceShortcuts(), ...showModeShortcuts(), ...editTabShortcuts(), ...textSizeShortcuts},
          child: Actions(
            actions: {
              PlayerIntent: _PlayerKeyAction(_navigator, _source),
              ViewerIntent: _ViewerKeyAction(_navigator),
              WorkspaceIntent: _WorkspaceKeyAction(_navigator),
              ArrangeIntent: _ArrangeKeyAction(_navigator),
              FullScreenIntent: _FullScreenAction(widget.showMode),
              EditTabIntent: _EditTabAction(_navigator),
              TextSizeIntent: _TextSizeAction(_navigator, _workspace),
            },
            // 0.48.0 (P14): the ? help mode and the tour, over every window
            // 0.50.0 (P16, item 23f): the text size of the whole app (this laptop's choice)
            child: AppZoom(
              zoom: _textScale,
              child: HelpLayer(
                controller: widget.help,
                // 0.50.0 (P16, item 23b): the first start opens instead (its end offers the tour)
                startTour: false,
                onTourEnd: _workspace.setTourDone,
                guidePdf: widget.guidePdf,
                child: child!,
              ),
            ),
          ),
        ),
        home: const OperatorScreen(),
      ),
    );
  }
}

/// The keys are off while the operator types in a text field (the playlist editor's: the letters
/// are text there) and, in a dialog without key handling of its own (the editors, menus, the
/// settings), off for everything but BLACKOUT: Tab, Space, Enter and the arrows then work the
/// dialog. The dialogs of safety/confirm.dart stop the keys themselves and let BLACKOUT through.
///
/// P9: in a kit panel (KitZone) whose control has the keyboard focus (Tab took it there), Space,
/// Enter, Up, Down and Esc work that control (Esc leaves it); every other key keeps its meaning,
/// BLACKOUT included. A click never leaves the focus there (the buttons do not take it).
///
/// 0.45.2 (P12p): [inText] keys (Ctrl+I, INTERMISSION NOW: no text field uses it) work in a text field too, outside
/// dialogs: our "Intermission now does not work" with a field of the Inspector focused.
bool _keysOn(bool blackout, {bool controlKey = false, bool inText = false}) {
  final focused = FocusManager.instance.primaryFocus?.context;
  if (focused == null || !focused.mounted) return true;
  if (focused.widget is EditableText || focused.findAncestorWidgetOfExactType<EditableText>() != null) {
    if (!inText) return false;
    final route = ModalRoute.of(focused);
    return route == null || route.isFirst;
  }
  if (controlKey && (focused.widget is KitZone || focused.findAncestorWidgetOfExactType<KitZone>() != null)) return false;
  final route = ModalRoute.of(focused);
  if (route == null || route.isFirst) return true;
  return blackout;
}

class _PlayerKeyAction extends ContextAction<PlayerIntent> {
  _PlayerKeyAction(this.navigator, this.source);

  final GlobalKey<NavigatorState> navigator;

  /// P11b: with the keys on the source viewer, Space, I, O, Alt+I, Alt+O, Up, Down, Enter and 1 2 3
  /// act there ([sourceMeaning]).
  final SourceController source;

  @override
  bool isEnabled(PlayerIntent intent, [BuildContext? context]) =>
      _keysOn(intent.action == PlayerAction.blackout || intent.action == PlayerAction.blackoutSilent,
          controlKey: _controlKeys.contains(intent.action), inText: intent.action == PlayerAction.intermissionNow);

  /// The keys a focused control of a kit panel takes (P9).
  static const _controlKeys = {
    PlayerAction.playPause,
    PlayerAction.cueSelected,
    PlayerAction.selectUp,
    PlayerAction.selectDown,
    PlayerAction.dismiss,
  };

  @override
  Object? invoke(PlayerIntent intent, [BuildContext? context]) {
    final ctx = navigator.currentContext;
    if (ctx == null) return null;
    final onSource = source.sourceFocused ? sourceMeaning[intent.action] : null;
    if (isBlackoutAction(intent.action)) {
      // 0.49.0 (item 29): B and Shift+B act on a hold or a double press
      blackoutKeyDown(ctx, intent.action);
    } else if (onSource != null) {
      runViewerAction(ctx, onSource);
    } else {
      runAction(ctx, intent.action);
    }
    return null;
  }
}

/// Ctrl+Tab / Ctrl+Shift+Tab (0.17.0): the Edit panel's next or previous tab, while it is in sight;
/// off in dialogs and text fields (a field of the Edit panel switches by itself: edit_panel.dart).
class _EditTabAction extends ContextAction<EditTabIntent> {
  _EditTabAction(this.navigator);

  final GlobalKey<NavigatorState> navigator;

  @override
  bool isEnabled(EditTabIntent intent, [BuildContext? context]) => _keysOn(false);

  @override
  Object? invoke(EditTabIntent intent, [BuildContext? context]) {
    final ctx = navigator.currentContext;
    if (ctx != null) switchEditTab(ctx, intent.delta);
    return null;
  }
}

/// The Resolve keys (P11b): on the viewer that has them; off in text fields and dialogs as the others.
class _ViewerKeyAction extends ContextAction<ViewerIntent> {
  _ViewerKeyAction(this.navigator);

  final GlobalKey<NavigatorState> navigator;

  @override
  bool isEnabled(ViewerIntent intent, [BuildContext? context]) =>
      _keysOn(false, controlKey: viewerControlKeys.contains(intent.action));

  @override
  Object? invoke(ViewerIntent intent, [BuildContext? context]) {
    final ctx = navigator.currentContext;
    if (ctx != null) runViewerAction(ctx, intent.action);
    return null;
  }
}

/// Ctrl+1 .. Ctrl+0 (a panel shown or hidden) and Ctrl+, (the settings): on the main screen only.
class _WorkspaceKeyAction extends ContextAction<WorkspaceIntent> {
  _WorkspaceKeyAction(this.navigator);

  final GlobalKey<NavigatorState> navigator;

  @override
  bool isEnabled(WorkspaceIntent intent, [BuildContext? context]) => _keysOn(false);

  @override
  Object? invoke(WorkspaceIntent intent, [BuildContext? context]) {
    final ctx = navigator.currentContext;
    if (ctx != null) runWorkspaceIntent(ctx, intent);
    return null;
  }
}

/// 0.50.0 (P16, item 23f): the text size as a zoom of the whole app (the words, the buttons and the spaces together, as
/// Windows' own 125 %), so no fixed height can cut a word. It never leaves the app less room than 1366 x 768, the
/// smallest screen every layout is checked at (layout_fit_test.dart): a bigger choice is held at [maxZoom].
class AppZoom extends StatelessWidget {
  const AppZoom({super.key, required this.zoom, required this.child});

  final double zoom;
  final Widget child;

  /// The smallest room every layout is checked at.
  static const smallest = Size(1366, 768);

  /// The largest zoom for a window of [size] (logical pixels at 100 %): its room stays at least [smallest].
  static double maxZoom(Size size) {
    final w = size.width / smallest.width, h = size.height / smallest.height;
    return (w < h ? w : h).clamp(1.0, 3.0);
  }

  /// The window's room at 100 % (the view's own size, not the zoomed one).
  static Size windowSize(BuildContext context) {
    final v = View.of(context);
    return v.physicalSize / v.devicePixelRatio;
  }

  /// The zoom in use for [chosen] on a window of [size].
  static double effective(double chosen, Size size) => chosen <= 1.0 ? chosen : (chosen < maxZoom(size) ? chosen : maxZoom(size));

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final z = effective(zoom, mq.size);
    if ((z - 1.0).abs() < 0.001 || mq.size.isEmpty) return child;
    final room = mq.size / z;
    return MediaQuery(
      data: mq.copyWith(size: room, devicePixelRatio: mq.devicePixelRatio * z, padding: mq.padding / z, viewPadding: mq.viewPadding / z),
      child: FittedBox(
        fit: BoxFit.fill,
        alignment: Alignment.topLeft,
        child: SizedBox(width: room.width, height: room.height, child: child),
      ),
    );
  }
}

/// 0.50.0 (P16, item 23f): Ctrl + and Ctrl - (a text size step), Ctrl+Shift+0 (100 %); everywhere but in a dialog,
/// said in the status line and to a screen reader.
class _TextSizeAction extends ContextAction<TextSizeIntent> {
  _TextSizeAction(this.navigator, this.workspace);

  final GlobalKey<NavigatorState> navigator;
  final WorkspaceController workspace;

  @override
  bool isEnabled(TextSizeIntent intent, [BuildContext? context]) => _keysOn(false, controlKey: true, inText: true);

  @override
  Object? invoke(TextSizeIntent intent, [BuildContext? context]) {
    final v = workspace.stepTextScale(intent.step);
    final ctx = navigator.currentContext;
    if (ctx != null && ctx.mounted) {
      final scope = AppScope.of(ctx);
      final room = AppZoom.windowSize(ctx);
      final z = AppZoom.effective(v, room);
      // (held at the largest that keeps 1366 x 768: said so)
      scope.playback.message = z < v - 0.001 ? scope.strings.pc.textSizeHeld((z * 100).round()) : scope.strings.pc.textSizeNow((v * 100).round());
      announce(ctx, scope.playback.message!);
    }
    return null;
  }
}

/// Ctrl+Shift+L and Ctrl+Shift+arrows (P11a, moving panels): on the main screen only.
class _ArrangeKeyAction extends ContextAction<ArrangeIntent> {
  _ArrangeKeyAction(this.navigator);

  final GlobalKey<NavigatorState> navigator;

  @override
  bool isEnabled(ArrangeIntent intent, [BuildContext? context]) => _keysOn(false);

  @override
  Object? invoke(ArrangeIntent intent, [BuildContext? context]) {
    final ctx = navigator.currentContext;
    if (ctx != null) runArrangeIntent(ctx, intent);
    return null;
  }
}

/// F11 (P7): the operator window full screen on the laptop's own display, or back; on the main

/// screen only.
class _FullScreenAction extends ContextAction<FullScreenIntent> {
  _FullScreenAction(this.showMode);

  final ShowModeController? showMode;

  @override
  bool isEnabled(FullScreenIntent intent, [BuildContext? context]) => showMode != null && _keysOn(false);

  @override
  Object? invoke(FullScreenIntent intent, [BuildContext? context]) {
    showMode?.toggleFullScreen();
    return null;
  }
}