// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The workspace's state (P5): the skin, the language (P6), the layout in use and every named layout
/// as the operator left it, the maximised panel. Saved automatically to `<state folder>/workspace.json` (a moment
/// after the last change, written atomically); read at start. The maximised panel is not saved: a
/// restarted player always shows its whole layout.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:player_core/player_core.dart' show FestivalPlan, HallVoice, RemoteMode, ReportHeader, ReportOrigin, writeFileAtomic;

import '../theme/skin.dart';
import '../theme/skin_import.dart';
import '../theme/theme.dart';
import 'laptop_settings.dart';
import 'layout.dart';

/// A change of the workspace, from the menu, a key or a panel's header.
sealed class WorkspaceChange {
  const WorkspaceChange();
}

/// Show [id] (opened), or hide it when it shows. With [tab] (0.15.0, a panel with tabs): show it on
/// that tab, and hide it only when it already shows that tab.
class TogglePanel extends WorkspaceChange {
  const TogglePanel(this.id, {this.tab});
  final PanelId id;
  final String? tab;
}

/// 0.15.0: [id] shown and open, never hidden (Ctrl+5, the old Meters key: the Kit panel and its
/// meters).
class RevealPanel extends WorkspaceChange {
  const RevealPanel(this.id);
  final PanelId id;
}

/// 0.15.0: [id] open with its body, whatever its contents, and kept open when its column is short
/// (the operator clicked the header of a panel collapsed by the layout, by itself or to fit).
class OpenPanel extends WorkspaceChange {
  const OpenPanel(this.id);
  final PanelId id;
}

/// 0.15.0: [id] (Logs, Kit setup) on [tab].
class SetPanelTab extends WorkspaceChange {
  const SetPanelTab(this.id, this.tab);
  final PanelId id;
  final String tab;
}

class SetPanelVisible extends WorkspaceChange {
  const SetPanelVisible(this.id, this.visible);
  final PanelId id;
  final bool visible;
}

/// Collapse [id] to its header, or open it.
class ToggleCollapsed extends WorkspaceChange {
  const ToggleCollapsed(this.id);
  final PanelId id;
}

/// Maximise [id] over the whole workspace, or restore when it is the maximised one.
class ToggleMaximised extends WorkspaceChange {
  const ToggleMaximised(this.id);
  final PanelId id;
}

class RestoreMaximised extends WorkspaceChange {
  const RestoreMaximised();
}

class UseLayout extends WorkspaceChange {
  const UseLayout(this.id);
  final NamedLayout id;
}

/// The layout in use back to its built-in arrangement (My layout: to Show's).
class ResetLayout extends WorkspaceChange {
  const ResetLayout();
}

/// The current arrangement kept as My layout, which comes into use.
class SaveAsMine extends WorkspaceChange {
  const SaveAsMine();
}

/// A splitter moved: the new arrangement of the layout in use.
class Resize extends WorkspaceChange {
  const Resize(this.layout);
  final WorkspaceLayout layout;
}

/// P11a: [id] moved to [column], before the visible panel at [place] there (layout.dart
/// `withMoved`), in the layout in use; kept by that layout like its sizes.
class MovePanel extends WorkspaceChange {
  const MovePanel(this.id, this.column, this.place);
  final PanelId id;
  final int column;
  final int place;
}

/// P11a: the layout in use back to its built-in arrangement (places, sizes, collapsed and hidden
/// panels); nothing for My layout, which is the operator's own.
class ResetThisLayout extends WorkspaceChange {
  const ResetThisLayout();
}

/// The operator's language choice (P6): Windows' own (the default), English or Greek.
enum LanguageChoice {
  system('system'),
  en('en'),
  el('el');

  const LanguageChoice(this.json);

  final String json;

  static LanguageChoice fromJson(Object? v) => values.where((l) => l.json == v).firstOrNull ?? system;
}

/// 0.47.0 (P13, our choice of 2026-10-26, spec items 11 and 13): the one user level of this laptop, in
/// Settings > You and this laptop (no PIN). Operator (the default on a new install): plain words and icons, runs and edits the
/// show; no kit profile, routing, sync time or firmware controls (not shown at all). Technician: the codes and
/// numbers, and everything. Every panel follows it at once; the title bar shows it; a change is logged.
enum UserLevel {
  operator('operator'),
  technician('technician');

  const UserLevel(this.json);

  final String json;

  bool get tech => this == technician;

  static UserLevel fromJson(Object? v) => values.where((l) => l.json == v).firstOrNull ?? operator;
}

/// `el` when Windows' language ([locale], e.g. `el_GR`, `el-GR`) is Greek, else `en`.
String languageOfLocale(String locale) => locale.toLowerCase().startsWith('el') ? 'el' : 'en';

class WorkspaceState {
  WorkspaceState(
      {required this.skinId,
      required this.active,
      required Map<NamedLayout, WorkspaceLayout> layouts,
      this.maximised,
      this.language = LanguageChoice.system,
      this.showMode = false,
      this.operatorFullScreen = false,
      this.remoteMode = RemoteMode.show,
      this.remotePort,
      List<String> remoteAllow = const [],
      this.layoutChosenFor,
      Map<PanelId, PanelNeed> needs = const {},
      this.preferred,
      this.monitorAtStart = false,
      this.laptopOutput,
      this.newItems = const NewItemDefaults(),
      this.announceHall = HallVoice.defaultChoice,
      this.reportHeader = ReportHeader.computer,
      this.userLevel = UserLevel.operator,
      this.tourDone = false,
      this.festivalPlan = const FestivalPlan(),
      this.textScale = 1.0,
      List<String> recentShows = const []})
      : layouts = Map.unmodifiable(layouts),
        remoteAllow = List.unmodifiable(remoteAllow),
        recentShows = List.unmodifiable(recentShows),
        needs = Map.unmodifiable(needs);

  final String skinId;

  /// The operator's language choice (P6).
  final LanguageChoice language;

  /// Show mode always on (P7; else only while a film is loaded): features/showmode/show_mode.dart.
  final bool showMode;

  /// The operator window fills the laptop's own display (P7, F11).
  final bool operatorFullScreen;

  /// OSC in (P8): the Settings over the show file's `osc_in` (default: as the show file says), the
  /// port (null = the show file's, else 7700) and the addresses allowed on the network.
  final RemoteMode remoteMode;
  final int? remotePort;
  final List<String> remoteAllow;

  /// 0.20.0 (Settings > You and this laptop): the confidence monitor turns on by itself when the player starts
  /// (its mpv ready); false = off until M, as before.
  final bool monitorAtStart;

  /// 0.20.0 (Settings > Sound): the laptop output for the source viewer and the laptop's previews (the
  /// Radio / Music panel's laptop player), by its name; null = chosen by itself (headphones, then
  /// speakers). Never the hub's card: a name that is the hub's, or not there now, is not used.
  final String? laptopOutput;

  /// 0.20.0 (Settings > Playing films): how new items are made.
  final NewItemDefaults newItems;

  /// 0.21.0 (P11j; the Announcements panel, Settings > Sound): what the kit's speaker (the hall)
  /// hears of an announcement: Greek, English, or Greek then English (the default).
  final HallVoice announceHall;

  /// 0.45.1 (P12o; Settings > Show day > The day report): what the day report's header names: the laptop's
  /// computer name (the default, as before), the venue, a typed name (the festival's) or nothing.
  final ReportHeader reportHeader;

  /// 0.47.0 (P13): the user level (Settings > You and this laptop).
  final UserLevel userLevel;

  /// 0.48.0 (P14, item 10d): the first-start tour was seen (done or skipped); false: it starts once (main.dart).
  final bool tourDone;

  /// 0.48.0 (P14, item 15): the festival plan, Settings > Languages for guests (player_core festival_plan.dart).
  final FestivalPlan festivalPlan;

  /// 0.50.0 (P16, item 23f): the text size of the whole app on this laptop (1.0 = 100 %; Ctrl + / Ctrl -,
  /// Ctrl+Shift+0, Settings > You and this laptop), [textScales]' steps.
  final double textScale;

  /// 0.50.0 (P16, item 23d): the show files opened on this laptop, newest first (the Show file menu's Open recent).
  final List<String> recentShows;
  static const recentMax = 6;

  /// The text sizes offered (90 % to 150 %).
  static const textScales = [0.9, 1.0, 1.1, 1.2, 1.3, 1.4, 1.5];

  /// The show file (its path) during which the operator chose the layout himself (P8): that file's
  /// own `layout` no longer applies; another show file's does.
  final String? layoutChosenFor;
  final NamedLayout active;
  final Map<NamedLayout, WorkspaceLayout> layouts;
  final PanelId? maximised;

  /// 0.15.0: what the panels that follow their contents have to show now (the screen sets it from
  /// the film, the cues, the monitor and the source viewer); missing = [PanelNeed.full]. Not saved.
  final Map<PanelId, PanelNeed> needs;

  /// 0.15.0: the panel the operator opened last, kept open when its column is short (another one
  /// collapses to fit instead). Not saved.
  final PanelId? preferred;

  PanelNeed needOf(PanelId id) => needs[id] ?? PanelNeed.full;

  static WorkspaceState initial({String skinId = Skins.defaultId}) =>
      // The decision (2026-10-02, P8): the screen starts in the Setup layout.
      WorkspaceState(skinId: skinId, active: Layouts.defaultLayout, layouts: {for (final l in NamedLayout.values) l: Layouts.of(l)});

  WorkspaceLayout get layout => layouts[active]!;

  /// [id] shows its body on the screen (a slim one counts; a panel collapsed to fit a short column
  /// is not known here: the view decides that).
  bool inSight(PanelId id) => layout.inSight(id, maximised: maximised, need: needOf);

  /// How [id] shows in the layout in use, before a short column collapses it to fit.
  PanelDraw drawOf(PanelId id) => layout.slot(id).drawFor(needOf(id));

  WorkspaceState copyWith(
          {String? skinId,
          NamedLayout? active,
          Map<NamedLayout, WorkspaceLayout>? layouts,
          PanelId? maximised,
          bool clearMax = false,
          LanguageChoice? language,
          bool? showMode,
          bool? operatorFullScreen,
          RemoteMode? remoteMode,
          int? remotePort,
          bool clearRemotePort = false,
          List<String>? remoteAllow,
          String? layoutChosenFor,
          Map<PanelId, PanelNeed>? needs,
          PanelId? preferred,
          bool clearPreferred = false,
          bool? monitorAtStart,
          String? laptopOutput,
          bool clearLaptopOutput = false,
          NewItemDefaults? newItems,
          HallVoice? announceHall,
          ReportHeader? reportHeader,
          UserLevel? userLevel,
          bool? tourDone,
          FestivalPlan? festivalPlan,
          double? textScale,
          List<String>? recentShows}) =>
      WorkspaceState(
        skinId: skinId ?? this.skinId,
        active: active ?? this.active,
        layouts: layouts ?? this.layouts,
        maximised: clearMax ? null : (maximised ?? this.maximised),
        language: language ?? this.language,
        showMode: showMode ?? this.showMode,
        operatorFullScreen: operatorFullScreen ?? this.operatorFullScreen,
        remoteMode: remoteMode ?? this.remoteMode,
        remotePort: clearRemotePort ? null : (remotePort ?? this.remotePort),
        remoteAllow: remoteAllow ?? this.remoteAllow,
        layoutChosenFor: layoutChosenFor ?? this.layoutChosenFor,
        needs: needs ?? this.needs,
        preferred: clearPreferred ? null : (preferred ?? this.preferred),
        monitorAtStart: monitorAtStart ?? this.monitorAtStart,
        laptopOutput: clearLaptopOutput ? null : (laptopOutput ?? this.laptopOutput),
        newItems: newItems ?? this.newItems,
        announceHall: announceHall ?? this.announceHall,
        reportHeader: reportHeader ?? this.reportHeader,
        userLevel: userLevel ?? this.userLevel,
        tourDone: tourDone ?? this.tourDone,
        festivalPlan: festivalPlan ?? this.festivalPlan,
        textScale: textScale ?? this.textScale,
        recentShows: recentShows ?? this.recentShows,
      );

  WorkspaceState _withLayout(WorkspaceLayout l) => copyWith(layouts: {...layouts, active: l});

  /// The state after [c] (nothing is asked here: workspace_actions.dart asks first when Now playing
  /// would leave the screen during a film).
  WorkspaceState apply(WorkspaceChange c) => switch (c) {
        TogglePanel(:final id, :final tab) => _toggle(id, tab),
        RevealPanel(:final id) => inSight(id) && maximised == null
            ? this
            : _withLayout(layout.withOpened(id)).copyWith(clearMax: maximised != null, preferred: id),
        OpenPanel(:final id) => _withLayout(layout.withOpened(id)).copyWith(clearMax: maximised != null, preferred: id),
        SetPanelTab(:final id, :final tab) => _withLayout(layout.withTab(id, tab)),
        SetPanelVisible(:final id, :final visible) =>
          _withLayout(layout.withVisible(id, visible)).copyWith(clearMax: maximised != null && (!visible || maximised != id)),
        // A panel that shows only its header (collapsed, or empty) opens and is kept open when its
        // column is short; an open one collapses.
        ToggleCollapsed(:final id) => drawOf(id) == PanelDraw.header
            ? _withLayout(layout.withOpened(id)).copyWith(clearMax: maximised != null, preferred: id)
            : _withLayout(layout.withCollapsed(id, true))
                .copyWith(clearMax: maximised != null, clearPreferred: preferred == id),
        ToggleMaximised(:final id) => maximised == id
            ? copyWith(clearMax: true)
            : _withLayout(layout.withVisible(id, true)).copyWith(maximised: id),
        RestoreMaximised() => copyWith(clearMax: true),
        UseLayout(:final id) => copyWith(active: id, clearMax: true, clearPreferred: true),
        // Reset: back to the default, the Setup layout in its built-in arrangement (the
        // decision, 2026-10-02); the other layouts keep the operator's changes.
        ResetLayout() => copyWith(
            active: Layouts.defaultLayout,
            layouts: {...layouts, Layouts.defaultLayout: Layouts.of(Layouts.defaultLayout)},
            clearMax: true),
        SaveAsMine() => copyWith(layouts: {...layouts, NamedLayout.mine: layout}, active: NamedLayout.mine, clearMax: true),
        Resize(:final layout) => _withLayout(layout),
        MovePanel(:final id, :final column, :final place) => _withLayout(layout.withMoved(id, column, place)).copyWith(clearMax: true),
        ResetThisLayout() => active == NamedLayout.mine ? this : _withLayout(Layouts.of(active)).copyWith(clearMax: true),
      };

  /// Ctrl+digit and the menu: shown when out of sight (opened, on [tab]), else hidden; with a tab,
  /// a panel that shows another tab only changes tab.
  WorkspaceState _toggle(PanelId id, String? tab) {
    final shows = inSight(id);
    final tabbed = tab != null && id.tabs.contains(tab);
    if (shows && tabbed && layout.slot(id).activeTab != tab) {
      return _withLayout(layout.withTab(id, tab)).copyWith(clearMax: maximised != null && maximised != id);
    }
    if (shows) {
      return _withLayout(layout.withVisible(id, false)).copyWith(clearMax: maximised != null, clearPreferred: preferred == id);
    }
    final l = layout.withVisible(id, true);
    return _withLayout(tabbed ? l.withTab(id, tab) : l).copyWith(clearMax: maximised != null, preferred: id);
  }

  /// P11a: a panel of the layout in use is in another column or place than the built-in one has it
  /// (never for My layout, the operator's own arrangement).
  bool get panelsMoved => active != NamedLayout.mine && !layout.samePlaces(Layouts.of(active));

  Map<String, Object?> toJson() => {
        'format': 'show-player-workspace',
        // 2 since P9: the file knows the kit panels (layout.dart `isKitPanel`); 3 since P11b: the
        // Preview (both viewers) moved in Setup and Rehearsal; 4 since 0.15.0 (P11d): 14 panels
        // (Logs, Kit setup; no Metadata or Meters), tabs, panels that follow their contents; 5 since
        // 0.16.0 (P11e): the Edit panel; 6 since 0.18.0 (P11g): Setup patterns; 7 since 0.19.0 (P11h):
        // Radio / Music; 8 since 0.21.0 (P11j): Announcements.
        'version': 8,
        'skin': skinId,
        'language': language.json,
        'show_mode': showMode,
        'operator_full_screen': operatorFullScreen,
        'remote': {'mode': remoteMode.json, 'port': remotePort, 'allow': remoteAllow},
        // 0.20.0 (P11i, the Settings window): new keys of the same version (an older file has none:
        // the defaults; an older player keeps the rest of the file).
        'monitor_at_start': monitorAtStart,
        'laptop_output': laptopOutput,
        'new_items': newItems.toJson(),
        // 0.21.0 (P11j): a new key of version 8 (an older file has none: Greek then English).
        'announce_hall': announceHall.json,
        // 0.45.1 (P12o): a new key of version 8 (an older file has none: the computer's name, as before).
        'report_header': {'origin': reportHeader.origin.json, if (reportHeader.name != null) 'name': reportHeader.name},
        // 0.47.0 (P13): a new key of version 8 (an older file has none: Operator).
        'user_level': userLevel.json,
        // 0.48.0 (P14): a new key of version 8 (an older file has none: the tour shows once).
        'tour_done': tourDone,
        // 0.50.0 (P16): a new key of version 8 (an older file has none: 100 %)
        if (textScale != 1.0) 'text_scale': textScale,
        if (recentShows.isNotEmpty) 'recent_shows': recentShows,
        // 0.48.0 (P14): a new key of version 8 (an older file has none: no plan, the films' own proposals)
        if (!festivalPlan.isEmpty || festivalPlan.soundDefaults.isNotEmpty) 'festival_plan': festivalPlan.toJson(),
        if (layoutChosenFor != null) 'layout_chosen_for': layoutChosenFor,
        'layout': active.json,
        'layouts': {for (final e in layouts.entries) e.key.json: e.value.toJson()},
      };

  /// The settings file's state; anything missing or broken from the defaults (never throws).
  static ReportHeader _reportHeader(Object? v) {
    if (v is! Map) return ReportHeader.computer;
    final n = v['name'];
    return ReportHeader(ReportOrigin.fromJson(v['origin']), name: n is String && n.trim().isNotEmpty ? n : null);
  }

  static WorkspaceState fromJson(Object? j) {
    final d = initial();
    if (j is! Map<String, Object?> || j['format'] != 'show-player-workspace') return d;
    final ls = j['layouts'];
    final remote = j['remote'] is Map<String, Object?> ? j['remote']! as Map<String, Object?> : const <String, Object?>{};
    final port = remote['port'];
    final allow = remote['allow'];
    return WorkspaceState(
      skinId: j['skin'] is String ? j['skin'] as String : Skins.defaultId,
      language: LanguageChoice.fromJson(j['language']),
      showMode: j['show_mode'] == true,
      operatorFullScreen: j['operator_full_screen'] == true,
      remoteMode: RemoteMode.byJson(remote['mode']),
      remotePort: port is int && port >= 1024 && port <= 65535 ? port : null,
      remoteAllow: allow is List ? [for (final a in allow) if (a is String) a] : const [],
      layoutChosenFor: j['layout_chosen_for'] is String ? j['layout_chosen_for']! as String : null,
      monitorAtStart: j['monitor_at_start'] == true,
      laptopOutput: j['laptop_output'] is String && (j['laptop_output']! as String).isNotEmpty ? j['laptop_output']! as String : null,
      newItems: NewItemDefaults.fromJson(j['new_items']),
      announceHall: HallVoice.fromJson(j['announce_hall']),
      reportHeader: _reportHeader(j['report_header']),
      userLevel: UserLevel.fromJson(j['user_level']),
      tourDone: j['tour_done'] == true,
      festivalPlan: FestivalPlan.fromJson(j['festival_plan']),
      textScale: _textScaleOf(j['text_scale']),
      recentShows: [for (final p in (j['recent_shows'] is List ? j['recent_shows'] as List : const [])) if (p is String && p.isNotEmpty) p].take(WorkspaceState.recentMax).toList(),
      active: NamedLayout.fromJson(j['layout']) ?? Layouts.defaultLayout,
      layouts: {
        // A file of 0.14.0 or older (version 1-3, 18 panels): the four built-in layouts come as built
        // in 0.15.0 (they were redesigned for the new panels: the old sizes and places would bring
        // back the squeezed Now playing), My layout is carried over into the new panels.
        for (final l in NamedLayout.values)
          l: _version(j['version']) < 4
              ? (l == NamedLayout.mine
                  ? WorkspaceLayout.fromJson(_upgradeMine(ls is Map<String, Object?> ? ls[l.json] : null), Layouts.of(l))
                  : Layouts.of(l))
              // A file of 0.15.0 (version 4): the Edit panel comes into the built-in layouts as built
              // (under the Preview in Setup, hidden in the others); My layout gets it hidden. 0.18.0
              // (version 6): the Setup patterns panel the same way (collapsed in Setup and Rehearsal).
              // 0.19.0 (version 7): the Radio / Music panel the same way (collapsed in Show, Rehearsal
              // and Setup). 0.21.0 (version 8): the Announcements panel the same way.
              : WorkspaceLayout.fromJson(ls is Map<String, Object?> ? ls[l.json] : null, Layouts.of(l),
                  newPanels: l == NamedLayout.mine
                      ? const {}
                      : {
                          if (_version(j['version']) < 5) PanelId.edit,
                          if (_version(j['version']) < 6) PanelId.patterns,
                          if (_version(j['version']) < 7) PanelId.music,
                          if (_version(j['version']) < 8) PanelId.announcements,
                        }),
      },
    );
  }
}

int _version(Object? v) => v is int ? v : 1;

/// My layout of a file of 0.14.0 or older in the panels of 0.15.0: Metadata dropped (a line of Now
/// playing now), Meters dropped (in the Kit panel; the Kit panel shown when the meters were), the
/// show log and the kit log one Logs panel, Kit tools and Profiles one Kit setup panel, each where
/// the first shown of the two was, shown when either was, on the tab of the one that showed (the
/// first when both did), collapsed only when every shown one was. The rest as it was.
Object? _upgradeMine(Object? layout) {
  if (layout is! Map<String, Object?>) return layout;
  final cols = layout['columns'];
  if (cols is! List || cols.length != 3) return layout;
  Map<String, Object?>? entry(String id) {
    for (final c in cols) {
      if (c is! List) continue;
      for (final e in c) {
        if (e is Map<String, Object?> && e['id'] == id) return e;
      }
    }
    return null;
  }

  bool shown(Map<String, Object?>? e) => e != null && e['visible'] != false;
  Map<String, Object?> merged(String id, String a, String b, String tabA, String tabB) {
    final ea = entry(a), eb = entry(b);
    final vis = [if (shown(ea)) ea!, if (shown(eb)) eb!];
    final w = [for (final e in [ea, eb]) if (e?['weight'] is num) (e!['weight']! as num).toDouble()];
    return {
      'id': id,
      'visible': vis.isNotEmpty,
      'collapsed': vis.isNotEmpty && vis.every((e) => e['collapsed'] == true),
      'weight': w.isEmpty ? 1 : w.reduce(math.max),
      'tab': shown(ea) || !shown(eb) ? tabA : tabB,
    };
  }

  // Where a merged panel goes: the place of the first shown of its two (else the first found).
  String at(String a, String b) => shown(entry(a)) ? a : (shown(entry(b)) ? b : (entry(a) != null ? a : b));
  final replace = {
    at('show_log', 'kit_log'): merged('logs', 'show_log', 'kit_log', PanelTabs.showLog, PanelTabs.kitLog),
    at('kit_tools', 'profiles'): merged('kit_setup', 'kit_tools', 'profiles', PanelTabs.tools, PanelTabs.profiles),
  };
  const gone = {'metadata', 'meters', 'show_log', 'kit_log', 'kit_tools', 'profiles'};
  final metersShown = shown(entry('meters'));
  return {
    ...layout,
    'columns': [
      for (final c in cols)
        if (c is! List)
          c
        else
          [
            for (final e in c)
              if (e is Map<String, Object?>)
                if (replace.containsKey(e['id']))
                  replace[e['id']]!
                else if (gone.contains(e['id']))
                  ...const <Map<String, Object?>>[]
                else if (e['id'] == 'kit' && metersShown && e['visible'] == false)
                  {...e, 'visible': true}
                else
                  e,
          ],
    ],
  };
}

/// Where the workspace is kept.
abstract class WorkspaceStore {
  Future<String?> read();
  Future<void> write(String text);
}

class FileWorkspaceStore implements WorkspaceStore {
  FileWorkspaceStore(this.path);

  final String path;

  @override
  Future<String?> read() async {
    try {
      return await File(path).readAsString();
    } on FileSystemException {
      return null;
    }
  }

  @override
  Future<void> write(String text) async {
    await File(path).parent.create(recursive: true);
    await writeFileAtomic(path, text);
  }
}

/// In memory (the widget tests; the --smoke start).
class MemoryWorkspaceStore implements WorkspaceStore {
  MemoryWorkspaceStore([this.text]);

  String? text;
  var writes = 0;

  @override
  Future<String?> read() async => text;

  @override
  Future<void> write(String t) async {
    text = t;
    writes++;
  }
}

class WorkspaceController extends ChangeNotifier {
  WorkspaceController(
      {required this.skins,
      WorkspaceState? initial,
      this.store,
      this.userSkins,
      this.saveDelay = const Duration(milliseconds: 400),
      String? systemLocale})
      : _state = initial ?? WorkspaceState.initial(),
        systemLanguage = languageOfLocale(systemLocale ?? 'en');

  /// The built-in skins and the imported ones (P8).
  SkinLibrary skins;

  /// Where imported skins are kept (P8); null = none can be imported (tests, --smoke).
  final UserSkins? userSkins;

  /// The system's Open dialog for a skin file (P8; set by the app, a fake in the tests).
  Future<String?> Function()? pickSkinFile;

  /// Windows' language (`el` or `en`): the language while the choice follows Windows. From the
  /// `systemLocale` given (AppServices: Windows' display language as Flutter reads it, e.g. `el-GR`);
  /// none = English (the tests).
  final String systemLanguage;
  final WorkspaceStore? store;
  final Duration saveDelay;
  WorkspaceState _state;
  Timer? _save;

  /// The last problem saving (shown nowhere loud: the workspace is a convenience, not the show).
  String? saveProblem;

  /// The settings from [store]; the defaults when there are none or they cannot be read.
  /// The skins imported into [userSkins] (P8) join the built-in ones; a file that no longer passes
  /// the rules is left out with the reason.
  static Future<WorkspaceController> load(
      {required SkinLibrary skins, WorkspaceStore? store, String? systemLocale, UserSkins? userSkins}) async {
    WorkspaceState s;
    try {
      final text = await store?.read();
      s = text == null ? WorkspaceState.initial() : WorkspaceState.fromJson(jsonDecode(text));
    } catch (_) {
      s = WorkspaceState.initial();
    }
    if (userSkins != null) {
      final problems = [...skins.problems];
      final user = await userSkins.load(builtInIds: skins.builtInIds, problems: problems);
      skins = SkinLibrary(skins.appSkins, problems: problems, user: user);
    }
    if (!skins.has(s.skinId)) s = s.copyWith(skinId: Skins.defaultId);
    return WorkspaceController(skins: skins, initial: s, store: store, userSkins: userSkins, systemLocale: systemLocale);
  }

  WorkspaceState get state => _state;
  WorkspaceLayout get layout => _state.layout;
  Skin get skin => skins.byId(_state.skinId);

  /// The language in use: `en` or `el` (P6).
  String get language => switch (_state.language) {
        LanguageChoice.system => systemLanguage,
        LanguageChoice.en => 'en',
        LanguageChoice.el => 'el',
      };

  /// 0.16.0 (P11e): a panel asks for the keyboard (E with the Edit panel in sight: its first field).
  /// The panel listens and takes the focus; [focusRequest] counts the asks.
  PanelId? get focusPanel => _focusPanel;
  PanelId? _focusPanel;
  int get focusRequest => _focusRequest;
  int _focusRequest = 0;

  /// 0.17.0 (P11f): the Edit panel's tab in use, for this session only (not in workspace.json: each
  /// start opens it on its first tab); kept when the panel is hidden, collapsed or another layout is
  /// chosen.
  final editTab = ValueNotifier<String>('film');

  void requestFocus(PanelId id) {
    _focusPanel = id;
    _focusRequest++;
    notifyListeners();
  }

  /// 0.15.0: what the panels that follow their contents have to show (the screen's watcher,
  /// app.dart); redraws only when it changed; never saved.
  void setNeeds(Map<PanelId, PanelNeed> needs) {
    final old = _state.needs;
    if (old.length == needs.length && needs.entries.every((e) => old[e.key] == e.value)) return;
    _state = _state.copyWith(needs: needs);
    notifyListeners();
  }

  /// 0.42.2 (P12k, our report of 2026-10-15): the body height a panel's contents measured they need now
  /// (the Preview: both viewers' rows and a picture), at their width; the column gives it when it has the room
  /// ([planColumn]'s `want`). Null: nothing beyond the panel's smallest body. Never saved.
  BodyNeed? bodyNeedOf(PanelId id) => _bodyNeeds[id];
  final _bodyNeeds = <PanelId, BodyNeed>{};

  void reportBodyNeed(PanelId id, BodyNeed? need) {
    final old = _bodyNeeds[id];
    if (need == null ? old == null : (old != null && (old.must - need.must).abs() < 1 && (old.want - need.want).abs() < 1)) return;
    if (need == null) {
      _bodyNeeds.remove(id);
    } else {
      _bodyNeeds[id] = need;
    }
    notifyListeners();
  }

  void setLanguage(LanguageChoice l) {
    if (l == _state.language) return;
    _set(_state.copyWith(language: l));
  }

  /// Show mode always on, or only while a film is loaded (P7).
  /// 0.47.0 (P13): the user level (Settings > You and this laptop, applied at once).
  void setUserLevel(UserLevel l) {
    if (l == _state.userLevel) return;
    _set(_state.copyWith(userLevel: l));
  }

  /// 0.50.0 (P16, item 23f): the text size, one step bigger (+1) or smaller (-1) of [WorkspaceState.textScales], or 0:
  /// 100 %. Returns the size now.
  double stepTextScale(int step) {
    const all = WorkspaceState.textScales;
    final i = all.indexOf(_state.textScale);
    final next = step == 0 ? 1.0 : all[((i < 0 ? all.indexOf(1.0) : i) + step).clamp(0, all.length - 1)];
    if (next != _state.textScale) _set(_state.copyWith(textScale: next));
    return next;
  }

  /// 0.50.0 (P16, item 23d): [path] opened: first in the recent shows (once, at most [WorkspaceState.recentMax]).
  void addRecentShow(String path) {
    final key = path.toLowerCase();
    final list = [path, for (final p in _state.recentShows) if (p.toLowerCase() != key) p].take(WorkspaceState.recentMax).toList();
    if (list.join('\n') == _state.recentShows.join('\n')) return;
    _set(_state.copyWith(recentShows: list));
  }

  /// 0.48.0 (P14): the first-start tour seen.
  void setTourDone() {
    if (_state.tourDone) return;
    _set(_state.copyWith(tourDone: true));
  }

  void setShowMode(bool always) {
    if (always == _state.showMode) return;
    _set(_state.copyWith(showMode: always));
  }

  /// The operator window full screen on the laptop's own display, or not (P7).
  void setOperatorFullScreen(bool on) {
    if (on == _state.operatorFullScreen) return;
    _set(_state.copyWith(operatorFullScreen: on));
  }

  /// A change by the operator. Choosing a layout (or keeping his own as My layout) makes it the
  /// choice for the show open now: that show file's `layout` no longer applies (P8).
  void apply(WorkspaceChange c) {
    final s = _state.apply(c);
    final chose = (c is UseLayout || c is SaveAsMine) && _showPath != null;
    _set(chose ? s.copyWith(layoutChosenFor: _showPath) : s);
  }

  String? _showPath;

  // ---- moving panels (P11a, workspace/arrange.dart) ----------------------------------------------

  /// The panels can be moved (dragged by their headers, or by the keys): the operator unlocked them.
  /// Not saved: every start of the player begins locked. The screen locks them again when a film is
  /// loaded or a timed start is armed.
  bool get arranging => _arranging;
  bool _arranging = false;

  /// The panel the keys move while [arranging] (its frame in the accent).
  PanelId? get chosen => _chosen;
  PanelId? _chosen;

  /// What the last choice or move did, in words (the arranging strip shows it; a screen reader
  /// hears it).
  String? get arrangeNote => _arrangeNote;
  String? _arrangeNote;

  /// Unlocks (the maximised panel restored, the first visible panel chosen unless one is) or locks
  /// the panels.
  void setArranging(bool on, {String? note}) {
    if (on == _arranging && note == _arrangeNote) return;
    _arranging = on;
    _arrangeNote = note;
    if (on) {
      if (_state.maximised != null) _state = _state.copyWith(clearMax: true);
      final c = _chosen;
      if (c == null || !layout.isVisible(c)) _chosen = _firstVisible();
    }
    notifyListeners();
  }

  /// [id] is the panel the keys move.
  void choose(PanelId id, {String? note}) {
    _chosen = id;
    _arrangeNote = note;
    notifyListeners();
  }

  set arrangeNote(String? n) {
    _arrangeNote = n;
    notifyListeners();
  }

  PanelId? _firstVisible() {
    for (var c = 0; c < 3; c++) {
      final v = layout.visibleIn(c);
      if (v.isNotEmpty) return v.first.id;
    }
    return null;
  }

  /// A show file was opened (P8, the design notes of the player "Workspace and skins"): its own [layout]
  /// (`show`, `rehearsal`, `setup`, `auracast_wifi`, `mine`) comes into use, unless the operator already chose one
  /// during this show (the same file).
  void showOpened(String? path, String? layout) {
    _showPath = path;
    final id = NamedLayout.fromJson(layout);
    if (id == null || path == null || _state.layoutChosenFor == path || id == _state.active) return;
    _set(_state.apply(UseLayout(id)));
  }

  void setSkin(String id) {
    if (!skins.has(id) || id == _state.skinId) return;
    _set(_state.copyWith(skinId: id));
  }

  /// Imports the skin file at [path] (P8): checked with the built-in skins' rules, kept in the user's
  /// settings folder, then in use. Throws [SkinImportException] with every reason.
  /// 0.20.0: [use] false (the Settings window) adds it to the list only; the window's Save chooses it.
  Future<(Skin, bool)> importSkin(String path, {bool use = true}) async {
    final u = userSkins;
    if (u == null) throw SkinImportException(const []);
    final (k, replaced) = await u.import(path, builtInIds: skins.builtInIds);
    skins = skins.withUser(k);
    if (use) _state = _state.copyWith(skinId: k.id);
    notifyListeners();
    _scheduleSave();
    return (k, replaced);
  }

  /// Removes the imported skin [id] (never a built-in one); Cinema when it was in use.
  Future<void> removeSkin(String id) async {
    if (!skins.isUser(id)) return;
    await userSkins?.remove(id);
    skins = skins.withoutUser(id);
    if (_state.skinId == id) _state = _state.copyWith(skinId: Skins.defaultId);
    notifyListeners();
    _scheduleSave();
  }

  /// 0.20.0: the Settings window's Save: the laptop's settings in one change (one save). [change]
  /// gets the state and gives it back with the new values.
  void setSettings(WorkspaceState Function(WorkspaceState s) change) {
    final next = change(_state);
    if (!skins.has(next.skinId)) return _set(next.copyWith(skinId: Skins.defaultId));
    _set(next);
  }

  /// OSC in (P8): the Settings' mode, port (null = the show file's) and the network's allowed addresses.
  void setRemote({RemoteMode? mode, int? port, bool clearPort = false, List<String>? allow}) {
    _set(_state.copyWith(remoteMode: mode, remotePort: port, clearRemotePort: clearPort, remoteAllow: allow));
  }

  void _set(WorkspaceState s) {
    _state = s;
    notifyListeners();
    _scheduleSave();
  }

  void _scheduleSave() {
    if (store == null) return;
    _save?.cancel();
    _save = Timer(saveDelay, () => unawaited(flush()));
  }

  /// Writes the state now (also at quit).
  Future<void> flush() async {
    _save?.cancel();
    _save = null;
    final st = store;
    if (st == null) return;
    try {
      await st.write(const JsonEncoder.withIndent('  ').convert(_state.toJson()));
      saveProblem = null;
    } catch (e) {
      saveProblem = '$e';
    }
  }

  @override
  void dispose() {
    _save?.cancel();
    editTab.dispose();
    super.dispose();
  }
}

/// 0.50.0 (P16): a stored text size: one of [WorkspaceState.textScales] (the nearest), else 100 %.
double _textScaleOf(Object? v) {
  if (v is! num) return 1.0;
  final d = v.toDouble();
  return WorkspaceState.textScales.reduce((a, b) => (a - d).abs() <= (b - d).abs() ? a : b);
}
