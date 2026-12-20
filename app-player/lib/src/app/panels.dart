// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Every panel's title, header extra and body (P5): the workspace draws them where the layout says.
library;

import 'package:flutter/material.dart';

import '../features/checks/checks_sheet.dart';
import '../features/cues/cues_panel.dart';
import '../features/editor/edit_panel.dart';
import '../features/editor/inspector_panel.dart';
import '../features/editor/inspector_switch.dart';
import '../features/kit/auracast_panel.dart';
import '../features/kit/broadcasts_panel.dart';
import '../features/kit/inclusia_panel.dart';
import '../features/kit/kit_panel.dart';
import '../features/kit/kit_setup_panel.dart';
import '../features/kit/routing_panel.dart';
import '../features/kit/transmitters_panel.dart';
import '../features/monitor/monitor_preview.dart';
import '../features/announce/announce_panel.dart';
import '../features/music/music_panel.dart';
import '../features/playback/now_playing.dart';
import '../features/patterns/patterns_panel.dart';
import '../features/playlist/playlist_panel.dart';
import '../features/projector/projector_panel.dart';
import '../features/showlog/logs_panel.dart';
import '../features/source/source_panel.dart';
import '../features/subtitles/subtitle_controls.dart';
import '../features/monitor/monitor_controller.dart';
import '../features/playback/playback_controller.dart';
import '../features/source/source_controller.dart';
import '../ui/tech_only.dart';
import '../workspace/layout.dart';
import '../workspace/workspace.dart';
import '../workspace/workspace_view.dart';
import 'scope.dart';

/// 0.47.0 (P13, spec item 11): the panels of the Technician level: at the Operator level they say so (and how to
/// change the level) and show none of their controls; the Workspace menu lists them only to a Technician.
const technicianPanels = {PanelId.routing, PanelId.kitSetup, PanelId.transmitters};

PanelContent panelContent(BuildContext context, PanelId id) {
  final scope = AppScope.of(context);
  final s = scope.strings;
  final title = s.panelTitle(id);
  if (technicianPanels.contains(id) && !scope.workspace.state.userLevel.tech) {
    return PanelContent(title: title, body: const TechOnlyNotice());
  }
  return switch (id) {
    PanelId.playlist => PanelContent(title: title, body: const PlaylistPanel(), trailing: const PlaylistTrailing()),
    PanelId.nowPlaying => PanelContent(title: title, body: const NowPlayingPanel(), trailing: const NowPlayingTrailing()),
    PanelId.timecode => PanelContent(title: title, body: const TimecodePanel()),
    // 0.15.0: with the USB meters (the Meters panel before).
    // 0.47.0 (P13): our redesign (layout A rows, the verdict, calm alarms).
    PanelId.kit => PanelContent(title: title, body: const InclusiaPanel(), trailing: const KitTrailing()),
    PanelId.subtitles => PanelContent(title: title, body: const SubtitlesPanel()),
    PanelId.cues => PanelContent(title: title, body: const CuesPanel(), trailing: const CuesTrailing()),
    // 0.15.0: the show log and the kit's log as tabs.
    PanelId.logs => PanelContent(title: title, body: const LogsPanel(), trailing: const LogsTrailing()),
    PanelId.checks => PanelContent(title: title, body: const ChecksPanel(), trailing: const ChecksSummary()),
    // P11b: both viewers, Resolve's dual viewer: SOURCE (a film of the list) and PROGRAM (the
    // confidence monitor); 0.15.0: a slim line while neither has anything to show.
    PanelId.preview =>
      PanelContent(
              title: title,
              body: const ViewersPanel(),
              trailing: const PreviewTrailing(),
              slim: const PreviewSlim(),
              // 0.17.0: the confidence monitor's ON/OFF button (a click = M).
              action: const MonitorToggle()),
    // 0.16.0 (P11e): the selected item's settings in place (Resolve's Inspector).
    // 0.49.0 (P15, item 21): the one Inspector "as drawn", behind its off switch
    PanelId.edit => PanelContent(title: title, body: inspectorAsDrawn ? const InspectorPanel() : const EditPanel(), trailing: const EditTrailing()),
    PanelId.projector => PanelContent(title: title, body: const ProjectorPanel(), trailing: const ProjectorTrailing()),
    // 0.18.0 (P11g): test patterns on the projector and the sound check through the hub's card.
    PanelId.patterns => PanelContent(title: title, body: const PatternsPanel(), trailing: const PatternsTrailing()),
    // 0.19.0 (P11h): radio streams and local playlists before the programme and in the intermission.
    PanelId.music => PanelContent(title: title, body: const MusicPanel(), trailing: const MusicTrailing()),
    PanelId.announcements => PanelContent(title: title, body: const AnnouncementsPanel(), trailing: const AnnouncementsTrailing()),
    // P9: the operator web app's tabs as panels.
    // 0.47.0 (P13, spec item 9): Broadcasts and Transmitters in one compact Auracast panel (the old panel: its All details).
    PanelId.broadcasts => PanelContent(title: title, body: const AuracastPanel(), trailing: const BroadcastsTrailing()),
    PanelId.routing => PanelContent(title: title, body: const RoutingPanel(), trailing: const RoutingTrailing()),
    PanelId.transmitters => PanelContent(title: title, body: const TransmittersPanel(), trailing: const TransmittersTrailing()),
    // 0.15.0: Kit tools and Profiles as tabs.
    PanelId.kitSetup => PanelContent(title: title, body: const KitSetupPanel(), trailing: const KitSetupTrailing()),
  };
}

/// What the panels that follow their contents have to show now (0.15.0, layout.dart [PanelNeed]):
/// Cues while the loaded (else the selected) item has cues or a prompt waits; Subtitles while the
/// loaded film has a subtitle file or track; the Preview while the confidence monitor is on or the
/// source viewer shows (else its slim line).
Map<PanelId, PanelNeed> panelNeeds(
    PlaybackController playback, MonitorController monitor, SourceController source, WorkspaceController workspace) {
  final st = playback.state;
  final i = st.itemIndex ?? (st.selected >= 0 && st.selected < st.show.items.length ? st.selected : null);
  final cues = playback.prompts.isNotEmpty || (i != null && st.show.items[i].cues.isNotEmpty);
  return {
    PanelId.cues: cues ? PanelNeed.full : PanelNeed.empty,
    PanelId.subtitles: filmHasSubtitles(st) ? PanelNeed.full : PanelNeed.empty,
    PanelId.preview: monitor.view.on || sourceShownIn(source, workspace) ? PanelNeed.full : PanelNeed.slim,
  };
}
