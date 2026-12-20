// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The workspace's layout (P5, the design notes of the player "Workspace and skins"): Resolve-style panels in
/// three columns, each panel shown or hidden, collapsed to its header or open, with a share of its
/// column's height; the side columns' widths; one panel maximised over all. Pure Dart: the widgets
/// (workspace_view.dart) draw it, the tests check its arithmetic.
///
/// Our own small code rather than a docking package: the screen needs fixed places during a show (no
/// floating areas), the safety rules (BLACKOUT and the transport outside it, banners for hidden
/// panels, a question before Now playing leaves the screen), no animations, keys for everything, and
/// stable golden tests; the arithmetic is a few hundred lines with its own tests. P11a (0.12.0): a
/// panel moves to another column or place ([WorkspaceLayout.withMoved]) only while the operator has
/// unlocked the panels and no film is loaded (workspace/arrange.dart).
///
/// P11d (0.15.0, the design notes of the player "Version 0.15.0 (P11d)"): 14 panels instead of 18 (Metadata
/// went into Now playing, Meters into the Kit panel, the two logs into Logs and Kit tools with
/// Profiles into Kit setup, each with two tabs); three panels follow what the film has by
/// themselves ([PanelSlot.auto]: Cues hidden, Subtitles collapsed, the Preview a slim bar while
/// there is nothing to show); a column whose open panels do not fit collapses the least needed ones
/// to their headers instead of squeezing them ([planColumn]).
library;

import 'dart:math' as math;

/// Every panel, in the Workspace menu's order. The keys ([digit], [kitDigit]) are fixed per panel
/// and kept from the versions before 0.15.0: Ctrl+1 .. Ctrl+4, Ctrl+6 .. Ctrl+9, Ctrl+0; Ctrl+5 (the
/// old Meters key) shows the Kit panel and its meters, Ctrl+8 Logs on its Show tab; Ctrl+P the
/// Projector; Ctrl+Shift+1 .. 3 the kit's detail panels, Ctrl+Shift+4 / 5 Kit setup on its Tools /
/// Profiles tab, Ctrl+Shift+6 Logs on its Kit tab (workspace_keys.dart).
enum PanelId {
  playlist('playlist'),
  nowPlaying('now_playing'),
  timecode('timecode'),
  kit('kit'),
  subtitles('subtitles'),
  cues('cues'),
  logs('logs'),
  checks('checks'),
  preview('preview'),

  /// 0.16.0 (P11e): the Inspector of the selected playlist item (a request of 2026-10-04):
  /// its settings always in sight and edited in place; Ctrl+Shift+E.
  edit('edit'),
  projector('projector'),

  /// 0.18.0 (P11g): the setup patterns on the projector and the sound check through the hub's card
  /// (a request of 2026-10-04); Ctrl+Shift+P. In Setup and Rehearsal, hidden in Show.
  patterns('patterns'),

  /// 0.19.0 (P11h): radio streams and local playlists whose licence allows playing them to an audience,
  /// before the programme and in the intermission (a request of 2026-10-04); Ctrl+Shift+R.
  /// Collapsed in Show, Rehearsal and Setup; hidden in Auracast & Wi-Fi.
  music('music'),

  /// 0.21.0 (P11j): the festival's recorded announcements (our voice lines of 2026-10-04): each
  /// broadcast in its own language, captions on the projector, the music ducked; Ctrl+Shift+V. Collapsed
  /// in Show, Rehearsal and Setup; hidden in Auracast & Wi-Fi.
  announcements('announcements'),
  // P9: the operator web app's tabs as panels (the design notes of the player "The kit inside the player").
  broadcasts('broadcasts'),
  routing('routing'),
  transmitters('transmitters'),
  kitSetup('kit_setup');

  const PanelId(this.json);

  final String json;

  static PanelId? fromJson(Object? v) => values.where((p) => p.json == v).firstOrNull;

  /// The digit of its key (Ctrl+digit), or null.
  int? get digit => switch (this) {
        PanelId.playlist => 1,
        PanelId.nowPlaying => 2,
        PanelId.timecode => 3,
        PanelId.kit => 4,
        PanelId.subtitles => 6,
        PanelId.cues => 7,
        PanelId.logs => 8,
        PanelId.checks => 9,
        PanelId.preview => 0,
        _ => null,
      };

  /// The digit of a kit panel's key (Ctrl+Shift+digit, P9), or null.
  int? get kitDigit => switch (this) {
        PanelId.broadcasts => 1,
        PanelId.routing => 2,
        PanelId.transmitters => 3,
        PanelId.kitSetup => 4,
        _ => null,
      };

  /// One of the kit's own panels (P9), under their heading in the Workspace menu.
  bool get isKitPanel => kitDigit != null;

  /// The panel's tabs (0.15.0), the first the default; empty for a panel without tabs.
  List<String> get tabs => switch (this) {
        PanelId.logs => const [PanelTabs.showLog, PanelTabs.kitLog],
        PanelId.kitSetup => const [PanelTabs.tools, PanelTabs.profiles],
        PanelId.patterns => const [PanelTabs.patterns, PanelTabs.sound],
        _ => const [],
      };

  /// The smallest height of its body (below the header), in logical pixels. A body below it would
  /// scroll; the workspace collapses other panels first ([planColumn]).
  double get minBody => switch (this) {
        PanelId.playlist => 140,
        // The film's line, its timeline, and the pinned technical line and in and out points (0.17.0:
        // 192, from 240: without the keys on its buttons the in and out points take a row less; the
        // Edit panel's tabs needed the room in Setup at 1366 x 768).
        PanelId.nowPlaying => 192,
        PanelId.timecode => 96,
        // The kit's state and, pinned at its bottom, the USB input meters (0.15.0).
        PanelId.kit => 250,
        PanelId.subtitles => 84,
        PanelId.cues => 84,
        // The tabs, and the kit log's buttons in two rows above its first lines.
        PanelId.logs => 170,
        PanelId.checks => 110,
        // (0.17.0: 180, from 200; the source viewer's buttons lost their keys and take less room)
        PanelId.preview => 180,
        // 0.17.0 (P11f): the tab row and any tab's two rows of fields, none scrolling (0.16.0: 90, the
        // first row only, the rest scrolled).
        PanelId.edit => 164,
        PanelId.projector => 150,
        // 0.18.0: the projector's mode and what it shows, the tabs, every pattern button and four
        // channels of the sound check (8 channels and the notes scroll). Opened in a short column the
        // panels below it in fitPriority collapse (Checks; the Kit at 1366 x 768).
        PanelId.patterns => 360,
        // 0.19.0: what plays and its buttons, the genres, the search and three entries of the list.
        PanelId.music => 300,
        // 0.21.0: what plays (or why nothing can) with Stop, the kit's speaker, and the first group's lines.
        PanelId.announcements => 300,
        PanelId.broadcasts => 150,
        PanelId.routing => 160,
        PanelId.transmitters => 140,
        PanelId.kitSetup => 180,
      };

  /// The body while there is nothing to show ([PanelNeed.slim]): the Preview's one line (0.15.0).
  static const slimBody = 36.0;

  /// Which open panel a column too short for all of them collapses first: the lowest. Now playing is
  /// never collapsed to fit.
  int get fitPriority => switch (this) {
        PanelId.nowPlaying => 100,
        PanelId.playlist => 90,
        PanelId.kit => 85,
        PanelId.broadcasts => 80,
        PanelId.cues => 75,
        PanelId.timecode => 70,
        PanelId.subtitles => 65,
        PanelId.preview => 60,
        PanelId.edit => 58,
        PanelId.transmitters => 55,
        PanelId.checks => 50,
        PanelId.routing => 45,
        PanelId.announcements => 44,
        PanelId.music => 42,
        PanelId.patterns => 40,
        PanelId.projector => 35,
        PanelId.logs => 30,
        PanelId.kitSetup => 25,
      };

  /// With [PanelSlot.auto] and nothing to show: hidden (Cues) or collapsed to its header (the
  /// others: Subtitles).
  bool get hidesWhenEmpty => this == PanelId.cues;
}

/// The tabs of the panels that have them (0.15.0).
abstract final class PanelTabs {
  /// Logs: the show log, the kit's log.
  static const showLog = 'show';
  static const kitLog = 'kit';

  /// Kit setup: the kit's tools, its profiles.
  static const tools = 'tools';
  static const profiles = 'profiles';

  /// 0.18.0: Setup patterns: the patterns, the sound check.
  static const patterns = 'patterns';
  static const sound = 'sound';
}

/// What a panel has to show now (0.15.0), for the panels that follow it ([PanelSlot.auto]): its
/// whole body, a slim line (the Preview with the monitor off and no film in the source viewer), or
/// nothing (Cues without cues or a prompt, Subtitles without subtitles).
enum PanelNeed { full, slim, empty }

/// The named layouts: four built in and the operator's own.
enum NamedLayout {
  show('show'),
  rehearsal('rehearsal'),
  setup('setup'),

  /// For the person who runs the sound broadcasts and the phones during a show, not the film (2026-10-02;
  /// 0.11.1).
  auracast('auracast_wifi'),
  mine('mine');

  const NamedLayout(this.json);

  final String json;

  static NamedLayout? fromJson(Object? v) => values.where((p) => p.json == v).firstOrNull;
}

/// Where the keys move a panel (P11a): to the column on the left or right, up or down in its column.
enum MoveDirection { left, right, up, down }

/// One panel's place in a column.
class PanelSlot {
  const PanelSlot(this.id, {this.visible = true, this.collapsed = false, this.weight = 1, this.auto = false, this.tab});

  final PanelId id;
  final bool visible;

  /// Only its header shows.
  final bool collapsed;

  /// Its share of the column's free height, against the other open panels'.
  final double weight;

  /// 0.15.0: the panel follows what there is to show ([PanelNeed]): hidden or collapsed while
  /// empty, slim while slim. Off once the operator opens or shows it himself (until Reset).
  final bool auto;

  /// The tab shown (a panel with [PanelId.tabs]); null = the first.
  final String? tab;

  PanelSlot copyWith({bool? visible, bool? collapsed, double? weight, bool? auto, String? tab}) => PanelSlot(id,
      visible: visible ?? this.visible,
      collapsed: collapsed ?? this.collapsed,
      weight: weight ?? this.weight,
      auto: auto ?? this.auto,
      tab: tab ?? this.tab);

  /// Shown with its body (visible and not collapsed), whatever its contents.
  bool get open => visible && !collapsed;

  /// The tab in use: [tab] when it is one of the panel's, else the first; null without tabs.
  String? get activeTab => id.tabs.isEmpty ? null : (id.tabs.contains(tab) ? tab : id.tabs.first);

  /// How it shows now, with [need] (before a short column collapses it to fit).
  PanelDraw drawFor(PanelNeed need) {
    if (!visible) return PanelDraw.hidden;
    final empty = auto && need == PanelNeed.empty;
    if (empty && id.hidesWhenEmpty) return PanelDraw.hidden;
    if (collapsed || empty) return PanelDraw.header;
    if (auto && need == PanelNeed.slim) return PanelDraw.slim;
    return PanelDraw.open;
  }

  Map<String, Object?> toJson() => {
        'id': id.json,
        'visible': visible,
        'collapsed': collapsed,
        'weight': _round(weight),
        if (auto) 'auto': true,
        if (tab != null) 'tab': tab,
      };

  @override
  bool operator ==(Object other) =>
      other is PanelSlot &&
      other.id == id &&
      other.visible == visible &&
      other.collapsed == collapsed &&
      other.weight == weight &&
      other.auto == auto &&
      other.tab == tab;

  @override
  int get hashCode => Object.hash(id, visible, collapsed, weight, auto, tab);
}

/// How a panel is drawn (0.15.0).
enum PanelDraw {
  hidden,

  /// Its header only: collapsed by the operator or the layout, empty, or collapsed to fit.
  header,

  /// Its header and a one-line body ([PanelId.slimBody]).
  slim,
  open,
}

double _round(double v) => (v * 1000).roundToDouble() / 1000;

/// The sizes the layout keeps to.
abstract final class LayoutSizes {
  /// A panel's header.
  static const header = 30.0;

  /// The splitters between panels and between columns (the line and the space to grab it).
  static const splitter = 6.0;
  static const minSide = 220.0;
  static const maxSide = 720.0;
  static const minCentre = 420.0;
}

/// A whole layout: three columns (left, centre, right) of panels; the side columns' widths. The
/// centre takes the rest of the width (when it is empty, the right column, else the left).
class WorkspaceLayout {
  WorkspaceLayout({required this.left, required this.right, required List<List<PanelSlot>> columns})
      : columns = List.unmodifiable([for (final c in columns) List<PanelSlot>.unmodifiable(c)]) {
    assert(this.columns.length == 3);
  }

  final double left;
  final double right;
  final List<List<PanelSlot>> columns;

  /// Where [id] is: its column and its place in it.
  (int, int) where(PanelId id) {
    for (var c = 0; c < columns.length; c++) {
      final r = columns[c].indexWhere((s) => s.id == id);
      if (r >= 0) return (c, r);
    }
    throw StateError('no panel $id');
  }

  PanelSlot slot(PanelId id) {
    final (c, r) = where(id);
    return columns[c][r];
  }

  bool isVisible(PanelId id) => slot(id).visible;
  bool isCollapsed(PanelId id) => slot(id).collapsed;

  /// [id] shows its body on the screen (a slim body counts), with [maximised] maximised (null: none)
  /// and [need] what each panel has to show (null: everything).
  bool inSight(PanelId id, {PanelId? maximised, PanelNeed Function(PanelId)? need}) {
    if (maximised != null) return maximised == id;
    final d = slot(id).drawFor(need?.call(id) ?? PanelNeed.full);
    return d == PanelDraw.open || d == PanelDraw.slim;
  }

  /// The visible panels of column [c] (as the layout says; [planColumn] leaves out the empty ones).
  List<PanelSlot> visibleIn(int c) => columns[c].where((s) => s.visible).toList();

  /// [id] changed by [f].
  WorkspaceLayout withSlot(PanelId id, PanelSlot Function(PanelSlot) f) {
    final (c, r) = where(id);
    return _withColumn(c, [for (var i = 0; i < columns[c].length; i++) i == r ? f(columns[c][i]) : columns[c][i]]);
  }

  WorkspaceLayout _withColumn(int c, List<PanelSlot> col) =>
      WorkspaceLayout(left: left, right: right, columns: [for (var i = 0; i < 3; i++) i == c ? col : columns[i]]);

  /// Shown again (also opened: a panel shown from the menu shows its body; one that followed its
  /// contents shows whatever they are, 0.15.0).
  WorkspaceLayout withVisible(PanelId id, bool visible) => withSlot(
      id, (s) => s.copyWith(visible: visible, collapsed: visible ? false : s.collapsed, auto: visible ? false : s.auto));

  WorkspaceLayout withCollapsed(PanelId id, bool collapsed) => withSlot(id, (s) => s.copyWith(collapsed: collapsed));

  /// 0.15.0: [id] open with its body, whatever its contents (the operator opened it).
  WorkspaceLayout withOpened(PanelId id) => withSlot(id, (s) => s.copyWith(visible: true, collapsed: false, auto: false));

  /// 0.15.0: [id] on [tab].
  WorkspaceLayout withTab(PanelId id, String tab) => withSlot(id, (s) => s.copyWith(tab: tab));

  /// P11a: [id] moved to column [column], before the panel at [place] among that column's visible
  /// panels ([id] itself not counted); a [place] at or past the last puts it after the last visible
  /// one. It keeps its size (its weight), collapsed state and visibility. This layout itself when
  /// nothing changes.
  WorkspaceLayout withMoved(PanelId id, int column, int place) {
    final (c, r) = where(id);
    final cols = [for (final col in columns) [...col]];
    final s = cols[c].removeAt(r);
    final dest = cols[column];
    final vis = [for (var i = 0; i < dest.length; i++) if (dest[i].visible) i];
    final p = place.clamp(0, vis.length);
    dest.insert(p < vis.length ? vis[p] : (vis.isEmpty ? 0 : vis.last + 1), s);
    final out = WorkspaceLayout(left: left, right: right, columns: cols);
    return out == this ? this : out;
  }

  /// [id]'s column, its place among that column's visible panels and how many are visible there
  /// (P11a: what a screen reader hears after a move).
  (int, int, int) placeOf(PanelId id) {
    final (c, _) = where(id);
    final vis = visibleIn(c);
    return (c, vis.indexWhere((s) => s.id == id), vis.length);
  }

  /// Where one key press moves [id] (P11a): up or down past the visible panel next to it, or to the
  /// column on the left or right at the same place (or last there); the column and the place for
  /// [withMoved]. Null when it cannot go that way (already at the top, the bottom, in the left or
  /// the right column) or is hidden.
  (int, int)? stepTarget(PanelId id, MoveDirection d) {
    if (!isVisible(id)) return null;
    final (c, p, n) = placeOf(id);
    return switch (d) {
      MoveDirection.up => p == 0 ? null : (c, p - 1),
      MoveDirection.down => p >= n - 1 ? null : (c, p + 1),
      MoveDirection.left => c == 0 ? null : (c - 1, p),
      MoveDirection.right => c == 2 ? null : (c + 1, p),
    };
  }

  /// The same panels in the same columns and order as [other] (sizes, collapsed and hidden states
  /// aside): false once a panel was moved (P11a).
  bool samePlaces(WorkspaceLayout other) {
    for (var c = 0; c < 3; c++) {
      if (columns[c].length != other.columns[c].length) return false;
      for (var r = 0; r < columns[c].length; r++) {
        if (columns[c][r].id != other.columns[c][r].id) return false;
      }
    }
    return true;
  }

  WorkspaceLayout withWidths({double? left, double? right}) =>
      WorkspaceLayout(left: left ?? this.left, right: right ?? this.right, columns: columns);

  /// Column [c]'s open panels with these heights (in pixels: they become the weights; the others
  /// keep theirs).
  WorkspaceLayout withHeights(int c, Map<PanelId, double> heights) => _withColumn(c, [
        for (final s in columns[c]) heights.containsKey(s.id) ? s.copyWith(weight: math.max(1, heights[s.id]!)) : s,
      ]);

  Map<String, Object?> toJson() => {
        'left': _round(left),
        'right': _round(right),
        'columns': [
          for (final c in columns) [for (final s in c) s.toJson()],
        ],
      };

  /// A layout from the settings file, made whole against [defaults]: unknown panels dropped, a panel
  /// twice kept once, a missing panel put where [defaults] has it, sizes kept in range. A missing
  /// panel is hidden, but one of [newPanels] (panels the file's version did not know yet, P9) comes
  /// as [defaults] has it, after its neighbour there. A broken entry gives [defaults].
  static WorkspaceLayout fromJson(Object? j, WorkspaceLayout defaults, {Set<PanelId> newPanels = const {}}) {
    if (j is! Map<String, Object?>) return defaults;
    final cols = j['columns'];
    if (cols is! List || cols.length != 3) return defaults;
    final seen = <PanelId>{};
    final out = <List<PanelSlot>>[];
    for (final c in cols) {
      final col = <PanelSlot>[];
      if (c is List) {
        for (final e in c) {
          if (e is! Map<String, Object?>) continue;
          final id = PanelId.fromJson(e['id']);
          if (id == null || !seen.add(id)) continue;
          final w = e['weight'];
          final tab = e['tab'];
          col.add(PanelSlot(id,
              visible: e['visible'] != false,
              collapsed: e['collapsed'] == true,
              weight: w is num && w.isFinite && w > 0 ? w.toDouble() : 1,
              auto: e['auto'] == true,
              tab: tab is String && id.tabs.contains(tab) ? tab : null));
        }
      }
      out.add(col);
    }
    for (final id in PanelId.values) {
      if (seen.contains(id)) continue;
      final (c, r) = defaults.where(id);
      final d = defaults.slot(id);
      final missingAsDefault = newPanels.contains(id);
      final slot = missingAsDefault ? d : PanelSlot(id, visible: false, weight: d.weight, tab: d.tab);
      // After the panel that comes before it in the defaults' column, when the file has that one there.
      final before = r > 0 ? defaults.columns[c][r - 1].id : null;
      final at = before == null ? -1 : out[c].indexWhere((s) => s.id == before);
      if (missingAsDefault && at >= 0) {
        out[c].insert(at + 1, slot);
      } else if (missingAsDefault && r == 0) {
        out[c].insert(0, slot);
      } else {
        out[c].add(slot);
      }
    }
    double width(Object? v, double d) =>
        v is num && v.isFinite ? v.toDouble().clamp(LayoutSizes.minSide, LayoutSizes.maxSide) : d;
    return WorkspaceLayout(left: width(j['left'], defaults.left), right: width(j['right'], defaults.right), columns: out);
  }

  @override
  bool operator ==(Object other) {
    if (other is! WorkspaceLayout || other.left != left || other.right != right) return false;
    for (var c = 0; c < 3; c++) {
      if (other.columns[c].length != columns[c].length) return false;
      for (var r = 0; r < columns[c].length; r++) {
        if (other.columns[c][r] != columns[c][r]) return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(left, right, Object.hashAll([for (final c in columns) Object.hashAll(c)]));
}

/// The built-in layouts (the design notes of the player "Version 0.15.0 (P11d)": who uses which, when). Every
/// one keeps Now playing open; the transport is never in a panel (the bottom bar, next to BLACKOUT);
/// at 1366 x 768 every open panel gets at least its smallest body (test/layout_fit_test.dart).
abstract final class Layouts {
  /// The layout at the first start and after Reset layout: Setup (the decision, 2026-10-02).
  static const defaultLayout = NamedLayout.setup;

  /// The built-in arrangement of [id]; My layout starts as the default's.
  static WorkspaceLayout of(NamedLayout id) => switch (id) {
        NamedLayout.show => show,
        NamedLayout.rehearsal => rehearsal,
        NamedLayout.auracast => auracast,
        NamedLayout.setup || NamedLayout.mine => setup,
      };

  /// The screening (the projectionist): the playlist on the left with the Preview under it (a slim
  /// Program line until the monitor or the source viewer is opened); the timecode and Now playing
  /// in the centre with the subtitles (collapsed while the film has none); the Kit panel with its
  /// meters on the right. Cues show by themselves when the film has cues or a prompt waits. Nothing
  /// else: the kit's detail panels, Checks, the Projector, Logs and Kit setup are hidden (the top
  /// bar's checks chip and the bottom bar's projector and audio words stay; the banners speak for
  /// hidden panels).
  static final show = WorkspaceLayout(left: 320, right: 340, columns: [
    [
      const PanelSlot(PanelId.playlist, weight: 480),
      const PanelSlot(PanelId.preview, weight: 220, auto: true),
      const PanelSlot(PanelId.cues, weight: 160, auto: true),
      const PanelSlot(PanelId.logs, visible: false, weight: 200),
      const PanelSlot(PanelId.kitSetup, visible: false, weight: 260),
    ],
    [
      const PanelSlot(PanelId.timecode, weight: 220),
      const PanelSlot(PanelId.nowPlaying, weight: 400),
      const PanelSlot(PanelId.subtitles, weight: 100, auto: true),
      const PanelSlot(PanelId.edit, visible: false, weight: 300),
      const PanelSlot(PanelId.broadcasts, visible: false, weight: 300),
      const PanelSlot(PanelId.routing, visible: false, weight: 300),
    ],
    [
      const PanelSlot(PanelId.kit, weight: 600),
      // 0.19.0: the music before the programme and in the intermission, collapsed until wanted.
      const PanelSlot(PanelId.music, collapsed: true, weight: 500),
      // 0.21.0: the announcements, collapsed until wanted (before the show, the intermission, the end).
      const PanelSlot(PanelId.announcements, collapsed: true, weight: 500),
      const PanelSlot(PanelId.checks, visible: false, weight: 250),
      const PanelSlot(PanelId.projector, visible: false, weight: 190),
      const PanelSlot(PanelId.patterns, visible: false, weight: 600),
      const PanelSlot(PanelId.transmitters, visible: false, weight: 260),
    ],
  ]);

  /// Rehearsing the show: as Show, plus the confidence monitor (choosing this layout turns it on:
  /// workspace_actions.dart), the show log under the kit, the cues by themselves.
  static final rehearsal = WorkspaceLayout(left: 320, right: 360, columns: [
    [
      const PanelSlot(PanelId.playlist, weight: 420),
      const PanelSlot(PanelId.preview, weight: 260, auto: true),
      const PanelSlot(PanelId.cues, weight: 160, auto: true),
      const PanelSlot(PanelId.kitSetup, visible: false, weight: 260),
    ],
    [
      const PanelSlot(PanelId.timecode, weight: 150),
      const PanelSlot(PanelId.nowPlaying, weight: 440),
      const PanelSlot(PanelId.subtitles, weight: 100, auto: true),
      const PanelSlot(PanelId.edit, visible: false, weight: 300),
      const PanelSlot(PanelId.broadcasts, visible: false, weight: 300),
      const PanelSlot(PanelId.routing, visible: false, weight: 300),
    ],
    [
      const PanelSlot(PanelId.kit, weight: 420),
      const PanelSlot(PanelId.logs, weight: 260),
      // 0.18.0: the setup patterns and the sound check, collapsed until wanted.
      const PanelSlot(PanelId.patterns, collapsed: true, weight: 600),
      // 0.19.0: the music, collapsed until wanted.
      const PanelSlot(PanelId.music, collapsed: true, weight: 500),
      // 0.21.0: the announcements, collapsed until wanted.
      const PanelSlot(PanelId.announcements, collapsed: true, weight: 500),
      const PanelSlot(PanelId.checks, visible: false, weight: 250),
      const PanelSlot(PanelId.projector, visible: false, weight: 190),
      const PanelSlot(PanelId.transmitters, visible: false, weight: 260),
    ],
  ]);

  /// Building and checking the show before the doors open (the default layout): the playlist tall on
  /// the left (the logs collapsed under it); the Preview large at the top of the centre (SOURCE and
  /// PROGRAM side by side from 1366 px: trimming, SPLIT HERE), the Edit panel under it (0.16.0, a
  /// request of 2026-10-04: the selected item's settings in place) and Now playing compact
  /// under that; the
  /// checks and the kit on the right, the Projector and Kit setup collapsed under them. The kit's
  /// detail panels (Broadcasts, Routing, Transmitters) live in Auracast & Wi-Fi.
  static final setup = WorkspaceLayout(left: 320, right: 320, columns: [
    [
      const PanelSlot(PanelId.playlist, weight: 600),
      const PanelSlot(PanelId.cues, weight: 160, auto: true),
      const PanelSlot(PanelId.logs, collapsed: true, weight: 220),
    ],
    [
      const PanelSlot(PanelId.preview, weight: 640, auto: true),
      const PanelSlot(PanelId.edit, weight: 340),
      const PanelSlot(PanelId.nowPlaying, weight: 260),
      const PanelSlot(PanelId.timecode, visible: false, weight: 120),
      const PanelSlot(PanelId.subtitles, visible: false, weight: 100, auto: true),
      const PanelSlot(PanelId.broadcasts, visible: false, weight: 300),
      const PanelSlot(PanelId.routing, visible: false, weight: 300),
    ],
    [
      const PanelSlot(PanelId.checks, weight: 300),
      const PanelSlot(PanelId.kit, weight: 420),
      const PanelSlot(PanelId.projector, collapsed: true, weight: 220),
      // 0.18.0: the setup patterns and the sound check, next to the Projector (collapsed until wanted).
      const PanelSlot(PanelId.patterns, collapsed: true, weight: 600),
      // 0.19.0: the music, collapsed until wanted (tried before the doors open).
      const PanelSlot(PanelId.music, collapsed: true, weight: 500),
      // 0.21.0: the announcements, collapsed until wanted (tried before the doors open).
      const PanelSlot(PanelId.announcements, collapsed: true, weight: 500),
      const PanelSlot(PanelId.kitSetup, collapsed: true, weight: 300),
      const PanelSlot(PanelId.transmitters, visible: false, weight: 260),
    ],
  ]);

  /// Auracast & Wi-Fi (0.11.1, a request of 2026-10-02; 0.15.0): for the person who runs
  /// the sound broadcasts and the phones during a show, not the film. The Kit panel (ON AIR, the
  /// phones, the audience Wi-Fi, T, the USB meters) and Kit setup on the left; Now playing compact
  /// at the top of the centre (what plays, how far) and Broadcasts large under it; Transmitters,
  /// Routing and Logs on its Kit tab on the right. No playlist, checks, projector or preview.
  static final auracast = WorkspaceLayout(left: 380, right: 420, columns: [
    [
      const PanelSlot(PanelId.kit, weight: 640),
      const PanelSlot(PanelId.kitSetup, weight: 240),
      const PanelSlot(PanelId.cues, weight: 160, auto: true),
      const PanelSlot(PanelId.playlist, visible: false, weight: 380),
    ],
    [
      const PanelSlot(PanelId.nowPlaying, weight: 230),
      const PanelSlot(PanelId.broadcasts, weight: 600),
      const PanelSlot(PanelId.timecode, visible: false, weight: 120),
      const PanelSlot(PanelId.subtitles, visible: false, weight: 100, auto: true),
      const PanelSlot(PanelId.preview, visible: false, weight: 220, auto: true),
      const PanelSlot(PanelId.edit, visible: false, weight: 300),
    ],
    [
      // 0.47.0 (P13): the boards are in the Auracast panel now; their details stay one menu click away (Technician)
      const PanelSlot(PanelId.transmitters, visible: false, weight: 360),
      const PanelSlot(PanelId.routing, weight: 300),
      const PanelSlot(PanelId.logs, weight: 240, tab: PanelTabs.kitLog),
      const PanelSlot(PanelId.checks, visible: false, weight: 250),
      const PanelSlot(PanelId.projector, visible: false, weight: 190),
      const PanelSlot(PanelId.patterns, visible: false, weight: 600),
      const PanelSlot(PanelId.music, visible: false, weight: 500),
      const PanelSlot(PanelId.announcements, visible: false, weight: 500),
    ],
  ]);
}

// ---- the arithmetic --------------------------------------------------------------------------------

/// [total] shared by [weights], none below its [mins] while they fit; when they do not, every
/// share shrinks in proportion to its minimum.
List<double> distribute(double total, List<double> weights, List<double> mins) {
  assert(weights.length == mins.length);
  final n = weights.length;
  if (n == 0) return const [];
  final minSum = mins.fold(0.0, (a, b) => a + b);
  if (total <= minSum) {
    return [for (final m in mins) minSum == 0 ? total / n : total * m / minSum];
  }
  final fixed = List<bool>.filled(n, false);
  final out = List<double>.filled(n, 0);
  while (true) {
    var free = total;
    var w = 0.0;
    for (var i = 0; i < n; i++) {
      if (fixed[i]) {
        free -= mins[i];
      } else {
        w += weights[i];
      }
    }
    var changed = false;
    for (var i = 0; i < n; i++) {
      if (fixed[i]) {
        out[i] = mins[i];
        continue;
      }
      out[i] = w <= 0 ? free / fixed.where((f) => !f).length : free * weights[i] / w;
    }
    for (var i = 0; i < n; i++) {
      if (!fixed[i] && out[i] < mins[i]) {
        fixed[i] = true;
        changed = true;
      }
    }
    if (!changed) return out;
  }
}

/// A splitter between two panels moved by [dy]: their new heights (their sum kept, neither below its
/// minimum).
(double, double) splitDrag(double a, double b, double dy, double minA, double minB) {
  final sum = a + b;
  if (sum <= minA + minB) return (a, b);
  final na = (a + dy).clamp(minA, sum - minB);
  return (na, sum - na);
}

/// The columns' widths in [total]: the side columns' own widths, the flexible one the rest; when
/// the window is too narrow, the side columns give way first, down to their minimum. [shown]: which
/// of the three have a visible panel.
List<double> columnWidths(double total, WorkspaceLayout l, List<bool> shown) {
  final count = shown.where((s) => s).length;
  if (count == 0) return const [0, 0, 0];
  final gaps = (count - 1) * LayoutSizes.splitter;
  final avail = math.max(0.0, total - gaps);
  final flex = shown[1] ? 1 : (shown[2] ? 2 : 0);
  final want = [shown[0] && flex != 0 ? l.left : 0.0, 0.0, shown[2] && flex != 2 ? l.right : 0.0];
  final sides = want[0] + want[2];
  final minFlex = flex == 1 ? LayoutSizes.minCentre : LayoutSizes.minSide;
  if (avail - sides >= minFlex) {
    final out = [...want];
    out[flex] = avail - sides;
    return out;
  }
  // Too narrow: the sides shrink in proportion, not below their minimum, then everything does.
  final sideMins = [for (final i in [0, 2]) want[i] > 0 ? LayoutSizes.minSide : 0.0];
  final room = avail - minFlex;
  final out = [...want];
  if (room >= sideMins[0] + sideMins[1]) {
    final extra = sides - sideMins[0] - sideMins[1];
    final give = sides - room;
    for (final (k, i) in [(0, 0), (1, 2)]) {
      if (want[i] == 0) continue;
      final share = extra <= 0 ? 0.0 : (want[i] - sideMins[k]) / extra;
      out[i] = want[i] - give * share;
    }
    out[flex] = minFlex;
  } else {
    // Not even the minimums fit: every shown column in proportion to its minimum.
    final mins = [want[0] > 0 ? LayoutSizes.minSide : 0.0, 0.0, want[2] > 0 ? LayoutSizes.minSide : 0.0];
    mins[flex] = minFlex;
    final sum = mins[0] + mins[1] + mins[2];
    for (var i = 0; i < 3; i++) {
      out[i] = avail * mins[i] / sum;
    }
  }
  return out;
}

/// 0.42.2 (P12k): what a panel's contents measured they need ([planColumn]'s `want`), body heights: `must` keeps
/// every control in sight, `want` adds a comfortable picture.
typedef BodyNeed = ({double must, double want});

/// The smallest height of [s] in a column: its header, plus its body's minimum when open.
double minHeight(PanelSlot s) => LayoutSizes.header + (s.collapsed ? 0 : s.id.minBody);

/// One panel of a column as drawn (0.15.0): how, and its height (the header included).
class PanelPlace {
  const PanelPlace(this.slot, this.draw, this.height, {this.fitted = false});

  final PanelSlot slot;
  final PanelDraw draw;
  final double height;

  /// Collapsed to its header because the column is too short for it (not by the operator).
  final bool fitted;

  PanelId get id => slot.id;

  @override
  String toString() => '${id.json}: ${draw.name}${fitted ? ' (fitted)' : ''} ${height.toStringAsFixed(1)}';
}

/// Column [slots] drawn in [height] (0.15.0): the panels that show ([PanelSlot.drawFor] with
/// [need]), each panel's height. When the open panels' smallest bodies do not fit, the least needed
/// ones ([PanelId.fitPriority]; never Now playing, never [prefer], the panel the operator just
/// opened) collapse to their headers, one by one, until they do; the open ones share the rest by
/// their weights, none below its minimum (squeezed only when even one panel does not fit).
///
/// 0.42.2 (P12k): [want], what a panel's contents measured they need now (the Preview's viewers: `must`, their rows
/// with the smallest picture; `want`, with a comfortable one), as body heights. Open panels less needed than a
/// panel whose `must` does not fit ([PanelId.fitPriority]; never Now playing or [prefer]) collapse first, as for the
/// smallest bodies. The open panels then share the column with the `want`s as their minimums when they all fit;
/// else the others keep their smallest bodies and the wanting ones get the rest (at least their `must` when it fits).
List<PanelPlace> planColumn(List<PanelSlot> slots, double height,
    {PanelNeed Function(PanelId)? need, PanelId? prefer, BodyNeed? Function(PanelId)? want}) {
  final shown = <(PanelSlot, PanelDraw)>[
    for (final s in slots)
      if (s.drawFor(need?.call(s.id) ?? PanelNeed.full) case final d when d != PanelDraw.hidden) (s, d),
  ];
  if (shown.isEmpty) return const [];
  final draws = [for (final (_, d) in shown) d];
  final fitted = List<bool>.filled(shown.length, false);
  double fixedHeight() {
    var h = (shown.length - 1) * LayoutSizes.splitter;
    for (var i = 0; i < shown.length; i++) {
      h += switch (draws[i]) {
        PanelDraw.open => LayoutSizes.header + shown[i].$1.id.minBody,
        PanelDraw.slim => LayoutSizes.header + PanelId.slimBody,
        _ => LayoutSizes.header,
      };
    }
    return h;
  }

  while (fixedHeight() > height) {
    int? pick;
    for (var i = 0; i < shown.length; i++) {
      final id = shown[i].$1.id;
      if (draws[i] != PanelDraw.open || id == PanelId.nowPlaying || id == prefer) continue;
      if (pick == null || id.fitPriority < shown[pick].$1.id.fitPriority) pick = i;
    }
    if (pick == null) break;
    draws[pick] = PanelDraw.header;
    fitted[pick] = true;
  }
  // 0.42.2 (P12k): a panel whose rows need more than its smallest body (the Preview's viewers) is as needed as its
  // [PanelId.fitPriority] says: the open panels below it collapse, the least needed first, until its `must` fits.
  double minOf(int i) => shown[i].$1.id.minBody;
  double mustOf(int i) => math.max(minOf(i), want?.call(shown[i].$1.id)?.must ?? 0);
  double wantOf(int i) => math.max(mustOf(i), want?.call(shown[i].$1.id)?.want ?? 0);
  bool wanting(int i) => draws[i] == PanelDraw.open && wantOf(i) > minOf(i);
  double mustHeight() {
    var h = fixedHeight();
    for (var i = 0; i < shown.length; i++) {
      if (draws[i] == PanelDraw.open) h += mustOf(i) - minOf(i);
    }
    return h;
  }

  while (want != null && mustHeight() > height) {
    final top = [for (var i = 0; i < shown.length; i++) if (wanting(i)) shown[i].$1.id.fitPriority].fold(-1, math.max);
    int? pick;
    for (var i = 0; i < shown.length; i++) {
      final id = shown[i].$1.id;
      if (draws[i] != PanelDraw.open || wanting(i) || id == PanelId.nowPlaying || id == prefer || id.fitPriority >= top) continue;
      if (pick == null || id.fitPriority < shown[pick].$1.id.fitPriority) pick = i;
    }
    if (pick == null) break;
    draws[pick] = PanelDraw.header;
    fitted[pick] = true;
  }
  final open = [for (var i = 0; i < shown.length; i++) if (draws[i] == PanelDraw.open) i];
  var fixed = (shown.length - 1) * LayoutSizes.splitter;
  for (var i = 0; i < shown.length; i++) {
    if (draws[i] == PanelDraw.header) fixed += LayoutSizes.header;
    if (draws[i] == PanelDraw.slim) fixed += LayoutSizes.header + PanelId.slimBody;
  }
  final avail = math.max(0.0, height - fixed);
  const h = LayoutSizes.header;
  final weights = [for (final i in open) shown[i].$1.weight];
  final mins = [for (final i in open) h + minOf(i)];
  final musts = [for (final i in open) h + mustOf(i)];
  final wants = [for (final i in open) h + wantOf(i)];
  double sum(List<double> xs) => xs.fold(0.0, (a, b) => a + b);
  // [base] for every panel, the rest to the wanting ones by what they lack up to [top] (it does not all fit).
  List<double> share(List<double> base, List<double> top) {
    final rest = avail - sum(base), lack = sum(top) - sum(base);
    return [for (var j = 0; j < open.length; j++) base[j] + (lack <= 0 ? 0 : rest * (top[j] - base[j]) / lack)];
  }

  final List<double> hs;
  if (sum(wants) <= avail) {
    hs = distribute(avail, weights, wants);
  } else if (sum(musts) <= avail) {
    hs = share(musts, wants);
  } else if (sum(mins) < avail) {
    hs = share(mins, musts);
  } else {
    hs = distribute(avail, weights, mins);
  }
  final heights = {for (var j = 0; j < open.length; j++) open[j]: hs[j]};
  return [
    for (var i = 0; i < shown.length; i++)
      PanelPlace(
        shown[i].$1,
        draws[i],
        switch (draws[i]) {
          PanelDraw.open => heights[i]!,
          PanelDraw.slim => LayoutSizes.header + PanelId.slimBody,
          _ => LayoutSizes.header,
        },
        fitted: fitted[i],
      ),
  ];
}
