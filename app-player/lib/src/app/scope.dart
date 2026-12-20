// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:flutter/widgets.dart';

import '../features/announce/announce_controller.dart';
import '../features/music/music_controller.dart';
import '../features/patterns/patterns_controller.dart';
import '../features/checks/checks_controller.dart';
import '../features/editor/edit_commands.dart';
import '../features/kit/kit_controller.dart';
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
import '../features/showmode/show_mode.dart';
import '../features/source/source_controller.dart';
import '../features/showlog/log_controller.dart';
import '../features/training/training_controller.dart';
import '../l10n/strings.dart';
import '../workspace/workspace.dart';

/// What every widget of the operator screen may use: the controllers, the strings and the clock
/// (shown as Athens time).
/// Widgets listen to one controller each (ListenableBuilder), so only they rebuild.
class AppScope extends InheritedWidget {
  const AppScope({
    super.key,
    required this.playback,
    required this.kit,
    required this.schedule,
    required this.checks,
    required this.monitor,
    required this.workspace,
    required this.log,
    required this.thumbs,
    required this.projector,
    required this.source,
    required this.patterns,
    required this.music,
    required this.announcements,
    this.editor,
    this.showMode,
    this.remote,
    this.settings,
    this.lights,
    this.sound,
    this.captions,
    this.dcp,
    this.filmChecks,
    this.training,
    this.strings = const AppStrings(),
    this.clock = DateTime.now,
    required super.child,
  });

  final PlaybackController playback;
  final KitController kit;
  final ScheduleController schedule;
  final ChecksController checks;

  /// The confidence monitor (P3).
  final MonitorController monitor;

  /// The skin and the panels' layout (P5).
  final WorkspaceController workspace;

  /// The show log's latest lines (the Show log panel, P5).
  final LogController log;

  /// The playlist's poster thumbnails (P5).
  final ThumbController thumbs;

  /// The projector over the network (P6, PJLink).
  final ProjectorController projector;

  /// The source viewer and which viewer has the Resolve keys (P11b).
  final SourceController source;

  /// The Setup patterns panel (0.18.0, P11g).
  final PatternsController patterns;

  /// The Radio / Music panel (0.19.0, P11h).
  final MusicController music;

  /// The Announcements panel (0.21.0, P11j).
  final AnnouncementsController announcements;

  /// The playlist editor's commands (P3b); null = no editing (the editor's keys say so).
  final EditCommands? editor;

  /// Show mode for the operator window (P7); null = never on (most widget tests).
  final ShowModeController? showMode;

  /// OSC in (P8); null = none (most widget tests).
  final RemoteController? remote;

  /// The Settings window's folders, laptop outputs and PIN (0.20.0); null = none (most widget tests).
  final SettingsHost? settings;

  /// 0.34.0 (P12a): the hall's lights (LIGHTS UP); null = none here (the button asks for the hand).
  final LightsController? lights;

  /// 0.35.0 (P12b): the hall's sound processor; null = none here.
  final SoundController? sound;

  /// 0.36.0 (P12c): captions on phones; null in tests that do not need them.
  final CaptionsController? captions;

  /// 0.37.0 (P12d): DCPs (reading, converting); null in tests that do not need them.
  final DcpController? dcp;

  /// 0.38.0 (P12e): Check film by itself (the playlist's spinners and badges).
  final FilmChecks? filmChecks;

  /// 0.49.0 (P15, item 14b): a `--training` run's training (the TRAINING banner); null = a festival run.
  final TrainingController? training;
  final AppStrings strings;

  /// The wall clock (fixed in the golden tests).
  final DateTime Function() clock;

  static AppScope of(BuildContext context) {
    final s = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(s != null, 'no AppScope above this widget');
    return s!;
  }

  @override
  bool updateShouldNotify(AppScope oldWidget) =>
      playback != oldWidget.playback ||
      kit != oldWidget.kit ||
      schedule != oldWidget.schedule ||
      checks != oldWidget.checks ||
      monitor != oldWidget.monitor ||
      workspace != oldWidget.workspace ||
      log != oldWidget.log ||
      thumbs != oldWidget.thumbs ||
      projector != oldWidget.projector ||
      source != oldWidget.source ||
      patterns != oldWidget.patterns ||
      music != oldWidget.music ||
      announcements != oldWidget.announcements ||
      editor != oldWidget.editor ||
      showMode != oldWidget.showMode ||
      remote != oldWidget.remote ||
      settings != oldWidget.settings ||
      training != oldWidget.training ||
      strings != oldWidget.strings;
}
