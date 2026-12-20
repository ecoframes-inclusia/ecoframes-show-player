// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Settings window's model (0.20.0, P11i; the design notes of the player "Version 0.20.0 (P11i)"): its
/// groups, where each setting is kept (the laptop or the show file), and the working copy the
/// window edits until Save. The show file's settings are the editor's [SettingsDraft] (the same
/// rules and the same write as Show settings before 0.20.0); the laptop's are a copy of the
/// workspace's state ([LaptopDraft]).
library;

import 'dart:convert';

import 'package:player_core/player_core.dart';

import '../../workspace/laptop_settings.dart';
import '../../workspace/workspace.dart';

/// The groups, in the window's order (Resolve's Preferences: a list on the left, the group's
/// settings on the right).
/// 0.50.0 (P16, item 23a): in the drawn order: the everyday groups, then the Technician's (Halls, Picture and projector,
/// Sound, Inclusia, Files; [technicianGroups]).
enum SettingsGroup { general, guests, showDay, preShow, playback, keyboard, venues, projector, audio, kit, files }

/// 0.50.0 (P16, item 23a): the groups under the TECHNICIAN heading (left out at the Operator level).
const technicianGroups = {SettingsGroup.venues, SettingsGroup.projector, SettingsGroup.audio, SettingsGroup.kit, SettingsGroup.files};

/// Where a setting is kept: this laptop (`workspace.json` in the state folder) or the show file
/// (saved with the show, travels with it).
enum SettingHome { laptop, show }

/// The show file's settings by group (SettingsDraft's fields), in the window's order.
const showFieldsOf = <SettingsGroup, List<String>>{
  SettingsGroup.general: ['title'],
  // 0.32.0 (P11x, ADR-0027): the venue the show uses (the library itself is the laptop's, acted on at once).
  SettingsGroup.venues: ['venue'],
  SettingsGroup.projector: [
    'projector.screen', 'projector.fullscreen', 'sync.projector_lag_ms', 'holding_picture', 'holding_slide.on', //
    // 0.57.3 (Q2): the display's rate follows each film
    'display_rate',
    'projector.pjlink.host', 'projector.pjlink.port', 'projector.pjlink.password', 'projector.pjlink.power_on_at_arm',
    // 0.49.0 (P15, item 26a): the projector display's name next to its number
    'projector.screen_id',
    // 0.44.0 (P12m): the festival's look on the player's slides
    ...SettingsDraft.lookFields,
  ],
  // (0.49.0, item 33: the multichannel sound card and its routes)
  SettingsGroup.audio: ['audio.output', 'audio.laptop_output', 'audio.hall_output', 'audio.channels', 'audio.card'],
  SettingsGroup.kit: [
    'kit.url', 'sync.presentation_ms', 'auto_broadcast_names', 'idle_channels', 'names_restart_when_quiet', 'holding_idents', 'no_kit_profile_write', ...SettingsDraft.namesFields, laptopEncoderKey, //
    ...SettingsDraft.planFields,
    // 0.53.0 (P20): the hall's line out
    ...SettingsDraft.hallLineFields,
  ],
  // 0.21.0 (P11j): the automatic announcements: in an intermission and after the last film here,
  // before a timed start in Show day.
  SettingsGroup.playback: ['announcements.intermission', 'announcements.end'],
  SettingsGroup.showDay: ['schedule.date', 'schedule.arm_min', 'announcements.before_start'],
};

/// The laptop's settings by group ([LaptopDraft]'s fields).
const laptopFieldsOf = <SettingsGroup, List<String>>{
  SettingsGroup.general: [LaptopDraft.userLevel, LaptopDraft.language, LaptopDraft.textScale, LaptopDraft.skin, LaptopDraft.monitorAtStart, LaptopDraft.showMode, LaptopDraft.fullScreen],
  // 0.48.0 (P14, item 15): Languages for guests, the festival plan
  SettingsGroup.guests: [LaptopDraft.festivalPlan],
  SettingsGroup.audio: [LaptopDraft.laptopOutput, LaptopDraft.announceHall],
  SettingsGroup.playback: [
    LaptopDraft.endAction, LaptopDraft.fadeOut, LaptopDraft.overlap, LaptopDraft.fadeIn, //
    LaptopDraft.intermissionMinutes, LaptopDraft.intermissionEnd,
  ],
  SettingsGroup.showDay: [LaptopDraft.remoteMode, LaptopDraft.remotePort, LaptopDraft.remoteAllow, LaptopDraft.reportOrigin, LaptopDraft.reportName],
};

/// The show file's settings that cannot change while a film is loaded (mpv's outputs).
const outputFields = {
  'projector.screen', 'projector.fullscreen', 'audio.output', 'audio.laptop_output', 'audio.hall_output', 'audio.channels', //
  'audio.card',
};

/// What is wrong with a typed laptop value (the window says it in the operator's language).
enum LaptopProblem { port, address, fade, overlap, minutes }

/// The laptop's settings as the window edits them: the typed ones as their text (checked as typed,
/// applied at Save).
class LaptopDraft {
  LaptopDraft.of(WorkspaceState s)
      : _orig = _values(s),
        _cur = _values(s);

  // The fields' ids (the widgets' keys: `settings-<id>`).
  static const language = 'language';

  /// 0.47.0 (P13): the user level (Operator, Technician).
  static const userLevel = 'user_level';
  static const skin = 'skin';
  static const monitorAtStart = 'monitor_at_start';
  static const showMode = 'show_mode';
  static const fullScreen = 'operator_full_screen';
  static const laptopOutput = 'laptop_output';
  static const endAction = 'new.end_action';
  static const fadeOut = 'new.fade_out_s';
  static const overlap = 'new.overlap_s';
  static const fadeIn = 'new.fade_in_s';
  static const intermissionMinutes = 'new.intermission_min';
  static const intermissionEnd = 'new.intermission_end';
  static const remoteMode = 'remote.mode';
  static const remotePort = 'remote.port';
  static const remoteAllow = 'remote.allow';

  /// 0.21.0 (P11j): what the kit's speaker hears of an announcement.
  static const announceHall = 'announce_hall';

  /// 0.45.1 (P12o): what the day report's header names, and the typed name.
  static const reportOrigin = 'report.origin';
  static const reportName = 'report.name';

  /// 0.48.0 (P14, item 15): the festival plan (Languages for guests).
  static const festivalPlan = 'festival_plan';

  /// 0.50.0 (P16, item 23f): the text size of the whole app.
  static const textScale = 'text_scale';

  final Map<String, Object?> _orig;
  final Map<String, Object?> _cur;

  static String _num(double v) => v == v.roundToDouble() ? '${v.round()}' : '$v';
  static String _minutes(int s) => s % 60 == 0 ? '${s ~/ 60}' : (s / 60).toStringAsFixed(1);

  static Map<String, Object?> _values(WorkspaceState s) => {
        userLevel: s.userLevel,
        language: s.language,
        skin: s.skinId,
        monitorAtStart: s.monitorAtStart,
        showMode: s.showMode,
        fullScreen: s.operatorFullScreen,
        laptopOutput: s.laptopOutput,
        endAction: s.newItems.endAction,
        fadeOut: _num(s.newItems.fadeOutS),
        overlap: _num(s.newItems.overlapS),
        fadeIn: _num(s.newItems.fadeInS),
        intermissionMinutes: _minutes(s.newItems.intermissionLengthS),
        intermissionEnd: s.newItems.intermissionEnd,
        remoteMode: s.remoteMode,
        remotePort: s.remotePort?.toString() ?? '',
        remoteAllow: s.remoteAllow.join(' '),
        announceHall: s.announceHall,
        reportOrigin: s.reportHeader.origin,
        reportName: s.reportHeader.name ?? '',
        festivalPlan: s.festivalPlan,
        textScale: s.textScale,
      };

  /// Every value as the factory left it (WorkspaceState.initial).
  static final _defaults = _values(WorkspaceState.initial());

  Object? operator [](String field) => _cur[field];

  void set(String field, Object? value) {
    if (!_cur.containsKey(field)) throw ArgumentError('not a laptop setting: $field');
    _cur[field] = value;
  }

  /// [field] back to its default (Reset of its group).
  void reset(String field) => _cur[field] = _defaults[field];

  bool changed(String field) => _orig[field] != _cur[field];
  bool get dirty => _cur.keys.any(changed);

  /// The default of [field] (for the tests and the Reset).
  static Object? defaultOf(String field) => _defaults[field];

  // ---- typed values ------------------------------------------------------------------------------

  static double? _secs(Object? text, double max) {
    final v = double.tryParse('$text'.trim().replaceAll(',', '.'));
    return v == null || v < 0 || v > max ? null : v;
  }

  double? get fadeOutS => _secs(_cur[fadeOut], NewItemDefaults.maxFadeS);
  double? get overlapS => _secs(_cur[overlap], NewItemDefaults.maxOverlapS);
  double? get fadeInS => _secs(_cur[fadeIn], NewItemDefaults.maxFadeS);

  /// The intermission's length in seconds, or null when the text is not 1..120 minutes.
  int? get intermissionLengthS {
    final m = double.tryParse('${_cur[intermissionMinutes]}'.trim().replaceAll(',', '.'));
    if (m == null) return null;
    final s = (m * 60).round();
    return s < IntermissionConfig.minLengthS || s > IntermissionConfig.maxLengthS ? null : s;
  }

  /// The port typed (null = the show file's); [portBad] when the text is not one.
  int? get port => int.tryParse('${_cur[remotePort]}'.trim());
  bool get portBad {
    final t = '${_cur[remotePort]}'.trim();
    final p = int.tryParse(t);
    return t.isNotEmpty && (p == null || p < 1024 || p > 65535);
  }

  List<String> get allow => [for (final a in '${_cur[remoteAllow]}'.split(RegExp(r'[\s,;]+'))) if (a.trim().isNotEmpty) a.trim()];
  List<String> get badAddresses => allow.where((a) => AllowRule.tryParse(a) == null).toList();

  /// What is wrong with [field] now; null = fine.
  LaptopProblem? problemOf(String field) => switch (field) {
        remotePort when portBad => LaptopProblem.port,
        remoteAllow when badAddresses.isNotEmpty => LaptopProblem.address,
        fadeOut when fadeOutS == null => LaptopProblem.fade,
        fadeIn when fadeInS == null => LaptopProblem.fade,
        overlap when overlapS == null => LaptopProblem.overlap,
        intermissionMinutes when intermissionLengthS == null => LaptopProblem.minutes,
        _ => null,
      };

  bool get hasProblems => _cur.keys.any((f) => problemOf(f) != null);

  NewItemDefaults get newItems => NewItemDefaults(
        endAction: _cur[endAction]! as EndAction,
        fadeOutS: fadeOutS ?? 2,
        overlapS: overlapS ?? 5,
        fadeInS: fadeInS ?? 2,
        intermissionLengthS: intermissionLengthS ?? IntermissionConfig.defaultLengthS,
        intermissionEnd: _cur[intermissionEnd]! as IntermissionEnd,
      );

  /// [s] with these values (show mode's controller follows the workspace: the window moves too).
  WorkspaceState applyTo(WorkspaceState s) => s.copyWith(
        userLevel: _cur[userLevel]! as UserLevel,
        language: _cur[language]! as LanguageChoice,
        showMode: _cur[showMode]! as bool,
        operatorFullScreen: _cur[fullScreen]! as bool,
        skinId: _cur[skin]! as String,
        monitorAtStart: _cur[monitorAtStart]! as bool,
        laptopOutput: _cur[laptopOutput] as String?,
        clearLaptopOutput: _cur[laptopOutput] == null,
        newItems: newItems,
        remoteMode: _cur[remoteMode]! as RemoteMode,
        remotePort: port,
        clearRemotePort: port == null,
        remoteAllow: allow,
        announceHall: _cur[announceHall]! as HallVoice,
        reportHeader: reportHeader,
        festivalPlan: _cur[festivalPlan]! as FestivalPlan,
        textScale: _cur[textScale]! as double,
      );

  /// 0.45.1 (P12o): the day report's header as chosen (the name kept even when another choice is made).
  ReportHeader get reportHeader {
    final n = '${_cur[reportName]}'.trim();
    return ReportHeader(_cur[reportOrigin]! as ReportOrigin, name: n.isEmpty ? null : n);
  }
}

/// The window's working copy: the laptop's settings and the open show file's ([show] null = no show
/// file open, or no editor: its settings are shown from [showValues] and cannot change).
class SettingsWindowDraft {
  SettingsWindowDraft({required this.laptop, this.show, this.showProblem});

  final LaptopDraft laptop;
  final SettingsDraft? show;

  /// The show file could not be read for its settings (its problems, in English as the loader's).
  final List<String>? showProblem;

  /// A show file's settings as a new show has them (Reset; the values shown without a show).
  static final SettingsDraft _showDefaults =
      SettingsDraft.fromRoot(jsonDecode(ShowFile.encode(const Show())) as Map<String, Object?>);

  static Object? showDefault(String field) => _showDefaults[field];

  /// A show field's value now (the default when no show file is open).
  Object? showValue(String field) => (show ?? _showDefaults)[field];

  bool showChanged(String field) => show?.changed(field) ?? false;

  /// [g] has a setting that differs from what is saved.
  bool groupChanged(SettingsGroup g) =>
      (laptopFieldsOf[g] ?? const []).any(laptop.changed) || (showFieldsOf[g] ?? const []).any(showChanged);

  /// [g] has a setting with a problem (Save waits for it).
  bool groupHasProblem(SettingsGroup g) =>
      (laptopFieldsOf[g] ?? const []).any((f) => laptop.problemOf(f) != null) ||
      (show != null && (showFieldsOf[g] ?? const []).any((f) => show!.problemFor(f) != null));

  bool get hasProblems => laptop.hasProblems || (show != null && show!.problems.isNotEmpty);
  bool get dirty => laptop.dirty || (show?.dirty ?? false);

  /// [g]'s settings back to their defaults, those that may change now ([outputsLocked]: a film is
  /// loaded; the show's title is never reset).
  void resetGroup(SettingsGroup g, {bool outputsLocked = false}) {
    for (final f in laptopFieldsOf[g] ?? const <String>[]) {
      laptop.reset(f);
    }
    final d = show;
    if (d == null) return;
    for (final f in showFieldsOf[g] ?? const <String>[]) {
      if (f == 'title' || (outputsLocked && outputFields.contains(f))) continue;
      // 0.21.0: an automatic announcement is turned off (a switch the file does not have stays absent).
      if (SettingsDraft.announceFields.contains(f)) {
        d.set(f, d[f] == null ? null : false);
        continue;
      }
      // 0.27.0: the names' venue and festival language back to the rules' (the keys removed).
      if (SettingsDraft.namesFields.contains(f)) {
        d.set(f, null);
        continue;
      }
      // 0.24.0: the names between films back on (a file without the key stays without it).
      if (f == 'auto_broadcast_names') {
        d.set(f, d[f] == null ? null : true);
        continue;
      }
      // 0.57.4 (T): the test sound on the holding picture back on (a file without the key stays without it).
      if (f == 'holding_idents') {
        d.set(f, d[f] == null ? null : true);
        continue;
      }
      // 0.57.2 (N): the restarts between films back on (a file without the key stays without it).
      if (f == 'names_restart_when_quiet') {
        d.set(f, d[f] == null ? null : true);
        continue;
      }
      // 0.57.1 (I): the idents on idle places back on (a file without the key stays without it).
      if (f == 'idle_channels') {
        d.set(f, d[f] == null ? null : 'ident');
        continue;
      }
      // 0.46.2: writing Inclusia's profile back on (the switch off; a file without the key stays without it).
      if (f == 'no_kit_profile_write') {
        d.set(f, d[f] == null ? null : false);
        continue;
      }
      // 0.30.0: the laptop encoder back to its default; 0.40.0 (P12g): automatic (the key removed)
      if (f == laptopEncoderKey) {
        d.set(f, null);
        continue;
      }
      // 0.31.0: auto quality, Inclusia's own K (the keys removed).
      if (SettingsDraft.planFields.contains(f)) {
        d.set(f, null);
        continue;
      }
      // PJLink's port and power-on follow its host (none by default).
      if (f.startsWith('projector.pjlink.') && f != 'projector.pjlink.host') {
        d.set(f, null);
        continue;
      }
      d.set(f, showDefault(f));
    }
  }

  /// [g] has something Reset can change.
  static bool canReset(SettingsGroup g) => laptopFieldsOf.containsKey(g) || showFieldsOf.containsKey(g);
}
