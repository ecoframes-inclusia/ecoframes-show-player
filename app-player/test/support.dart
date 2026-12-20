// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ecoframes_show_player/src/features/announce/announce_controller.dart';
import 'package:ecoframes_show_player/src/features/music/music_controller.dart';
import 'package:ecoframes_show_player/src/features/patterns/patterns_controller.dart';
import 'package:ecoframes_show_player/src/app/app.dart';
import 'package:ecoframes_show_player/src/features/help/help_layer.dart';
import 'package:ecoframes_show_player/src/features/checks/checks_controller.dart';
import 'package:ecoframes_show_player/src/features/editor/edit_commands.dart';
import 'package:ecoframes_show_player/src/features/kit/kit_controller.dart';
import 'package:ecoframes_show_player/src/features/monitor/monitor_controller.dart';
import 'package:ecoframes_show_player/src/features/playback/playback_controller.dart';
import 'package:ecoframes_show_player/src/features/playlist/thumb_controller.dart';
import 'package:ecoframes_show_player/src/features/projector/projector_controller.dart';
import 'package:ecoframes_show_player/src/features/remote/remote_controller.dart';
import 'package:ecoframes_show_player/src/features/schedule/schedule_controller.dart';
import 'package:ecoframes_show_player/src/features/showlog/log_controller.dart';
import 'package:ecoframes_show_player/src/features/lights/lights_controller.dart';
import 'package:ecoframes_show_player/src/features/captions/captions_controller.dart';
import 'package:ecoframes_show_player/src/features/dcp/dcp_controller.dart';
import 'package:ecoframes_show_player/src/features/playlist/film_checks.dart';
import 'package:ecoframes_show_player/src/features/sound/sound_controller.dart';
import 'package:ecoframes_show_player/src/features/settings/settings_host.dart';
import 'package:ecoframes_show_player/src/features/showmode/show_mode.dart';
import 'package:ecoframes_show_player/src/features/source/source_controller.dart';
import 'package:ecoframes_show_player/src/features/training/training_controller.dart';
import 'package:ecoframes_show_player/src/features/source/source_surface.dart';
import 'package:ecoframes_show_player/src/l10n/strings.dart';
import 'package:ecoframes_show_player/src/theme/skin.dart';
import 'package:ecoframes_show_player/src/theme/theme.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'kit_fixtures.dart';

/// Records what the screen asked for.
class FakeCommands implements PlayerCommands {
  final performed = <PlayerAction>[];
  final cued = <int>[];
  final selected = <int>[];
  var cleared = 0;
  PlayerState Function()? state;
  String? refuse;

  @override
  Future<void> perform(PlayerAction a) async {
    performed.add(a);
    if (refuse != null) throw EngineRefused(refuse!);
  }

  @override
  Future<void> cue(int index) async => cued.add(index);

  /// P11t: PLAY NOW's items and the screen's log lines.
  final playedNow = <int>[];
  final notes = <(String, Map<String, Object?>)>[];

  @override
  Future<void> playNow(int index) async {
    playedNow.add(index);
    if (refuse != null) throw EngineRefused(refuse!);
  }

  @override
  void note(String type, Map<String, Object?> data) => notes.add((type, data));

  @override
  void select(int index) => selected.add(index);

  @override
  bool needsConfirmation(PlayerAction a) {
    final s = state?.call();
    // P11c: ending an intermission before its time asks (as the engine).
    final inter = s?.intermission;
    if (s != null && inter != null) {
      if (a == PlayerAction.playPause) return !inter.due;
      if (const {PlayerAction.stopToBlack, PlayerAction.holding, PlayerAction.next, PlayerAction.cueSelected}.contains(a)) return true;
    }
    if (s == null || !s.filmPlaying) return false;
    return const {
      PlayerAction.playPause, // 0.49.0 (item 29): Pause asks again
      PlayerAction.stopToBlack,
      PlayerAction.holding,
      PlayerAction.next,
      PlayerAction.cueSelected,
      PlayerAction.openShow,
      PlayerAction.quit,
      PlayerAction.jumpOut10,
      PlayerAction.jumpOut20,
      PlayerAction.jumpOut30,
    }.contains(a);
  }

  @override
  void clearAlarms() => cleared++;

  /// P11b: the Resolve keys on the program, the scrubber, the projector window.
  final programKeys = <(ViewerAction, ProgramContext)>[];
  final programSeeks = <double>[];
  final projectorWindow = <bool>[];

  @override
  Future<void> program(ViewerAction a, ProgramContext c) async {
    programKeys.add((a, c));
    if (refuse != null) throw EngineRefused(refuse!);
  }

  @override
  Future<void> programSeek(double t, ProgramContext c) async => programSeeks.add(t);

  @override
  Future<void> setProjectorFullScreen(bool on) async => projectorWindow.add(on);

  /// 0.45.1 (P12o): the projector's window restored from the taskbar.
  int projectorRestores = 0;

  @override
  Future<void> restoreProjectorWindow() async => projectorRestores++;

  /// P11c: INTERMISSION NOW, a minute more or less, how it ends.
  final intermissionsNow = <(int, IntermissionEnd)>[];
  final intermissionMoves = <Duration>[];
  final intermissionEnds = <IntermissionEnd>[];

  @override
  Future<void> intermissionNow({required int lengthS, required IntermissionEnd end}) async {
    intermissionsNow.add((lengthS, end));
    if (refuse != null) throw EngineRefused(refuse!);
  }

  @override
  Future<void> moveIntermissionEnd(Duration delta) async => intermissionMoves.add(delta);

  @override
  Future<void> setIntermissionEnd(IntermissionEnd end) async => intermissionEnds.add(end);
}

final demoShow = Show(
  title: 'EcoFrames 2026, day 1, main hall',
  projector: const ProjectorConfig(screen: 1),
  audio: const AudioConfig(channels: 4),
  kitUrl: Uri.parse('http://127.0.0.1:8810'),
  sync: const SyncConfig(presentationMs: 500, projectorLagMs: 60),
  holdingPicture: 'holding.png',
  items: [
    const ShowItem(id: 'opening', title: 'Opening', film: 'opening.mkv', endAction: EndAction.holding, startAt: ClockTime(21, 0)),
    const ShowItem(id: 'main', title: 'The River Remembers', film: 'main.mkv', endAction: EndAction.cueNext),
    const ShowItem(id: 's1', title: 'Short 1: Salt', film: 's1.mkv', endAction: EndAction.next),
    const ShowItem(id: 's2', title: 'Short 2: Olive Trees', film: 's2.mkv', endAction: EndAction.holding),
    const ShowItem(id: 'close', title: 'Closing words', film: 'close.mkv', endAction: EndAction.black),
  ],
);

const readyEngine = EngineStatus(EngineHealth.ready, message: 'mpv started', version: 'mpv v0.40.0', pid: 1234);

PlayerState idleState({Output output = Output.holding}) => PlayerState(
      engine: readyEngine,
      show: demoShow,
      showPath: r'D:\shows\day1.show.json',
      output: output,
      selected: 1,
      lead: computeLead(demoShow.sync),
    );

/// What mpv says about a DCP-like master: 1998x1080 flat, 24 fps, quad s16 in and out.
const demoMediaVideo = VideoInfo(
    width: 1998, height: 1080, aspect: 1.85, aspectName: '1.85:1', colormatrix: 'bt.709', colorlevels: 'limited',
    primaries: 'bt.709', gamma: 'bt.1886', pixelformat: 'yuv420p');

const demoMedia = MediaView(
  video: demoMediaVideo,
  fps: 24,
  hwdec: 'd3d11va',
  audioIn: AudioFormat(samplerate: 48000, channels: 'quad', channelCount: 4, format: 's16'),
  audioOut: AudioFormat(samplerate: 48000, channels: 'quad', channelCount: 4, format: 's16'),
  ao: 'wasapi',
  frameDrops: 0,
  decoderDrops: 0,
);

PlayerState playingState({bool blackout = false, bool paused = false, MediaView media = demoMedia}) => PlayerState(
      engine: readyEngine,
      show: demoShow,
      showPath: r'D:\shows\day1.show.json',
      output: Output.film,
      itemIndex: 1,
      selected: 1,
      lastPlayed: 1,
      paused: paused,
      position: 4364.73,
      duration: 5760,
      rate: FrameRate.fps24,
      blackout: blackout,
      lead: computeLead(demoShow.sync, hubPresentationMs: 500),
      appliedLead: computeLead(demoShow.sync, hubPresentationMs: 500),
      media: media,
    );

final kitOnline = KitView(
  configured: true,
  url: Uri.parse('http://127.0.0.1:8810'),
  online: true,
  updated: DateTime(2026, 10, 1, 21, 47, 2),
  state: 'on_air',
  onAir: true,
  card: 'Inclusia Hub 4ch',
  usbState: 'streaming',
  usbChannels: 4,
  underruns: 0,
  broadcasts: const [
    BroadcastView(index: 1, name: 'Cinema Original', lang: 'eng', air: 'on_air', enabled: true, routeCh: 0, routeCh2: -1),
    BroadcastView(index: 2, name: 'Cinema EL', lang: 'ell', air: 'on_air', enabled: true, routeCh: 1, routeCh2: -1),
    BroadcastView(index: 3, name: 'Audio description', lang: 'ell', air: 'on_air', enabled: true, routeCh: 2, routeCh2: -1),
    BroadcastView(index: 4, name: 'Kids', lang: 'ell', air: 'off', enabled: false, routeCh: 3, routeCh2: -1),
  ],
  directOn: true,
  phones: 37,
  presentationMs: 500,
  inputs: demoMeters,
  feed: KitFeed.events,
  // P9: the whole status for the kit panels (kit_fixtures.dart).
  hub: demoHub(),
);

/// The four USB inputs during a film: dialogue levels, the kids' channel silent.
const demoMeters = [
  MeterView(ch: 0, rmsDbfs: -21.4, peakDbfs: -9.8, holdDbfs: -7.2),
  MeterView(ch: 1, rmsDbfs: -20.9, peakDbfs: -9.1, holdDbfs: -6.5),
  MeterView(ch: 2, rmsDbfs: -26.0, peakDbfs: -14.3, holdDbfs: -12.0),
  MeterView(ch: 3, rmsDbfs: -120, peakDbfs: -120, holdDbfs: -120, silent: true),
];

/// The kit with the event stream refused (BUSY) and a clipping channel.
KitView kitBusyClipping() => KitView(
      configured: true,
      url: kitOnline.url,
      online: true,
      updated: kitOnline.updated,
      state: 'on_air',
      onAir: true,
      card: kitOnline.card,
      usbState: 'streaming',
      usbChannels: 4,
      underruns: 0,
      broadcasts: kitOnline.broadcasts,
      directOn: true,
      phones: 37,
      presentationMs: 500,
      inputs: const [
        MeterView(ch: 0, rmsDbfs: -4.2, peakDbfs: 0, holdDbfs: 0, clips: 3, clipping: true),
        MeterView(ch: 1, rmsDbfs: -20.9, peakDbfs: -9.1, holdDbfs: -6.5),
        MeterView(ch: 2, rmsDbfs: -26.0, peakDbfs: -14.3, holdDbfs: -12.0),
        MeterView(ch: 3, rmsDbfs: -120, peakDbfs: -120, holdDbfs: -120, silent: true),
      ],
      feed: KitFeed.polling,
      feedNote: 'Inclusia serves at most 2 event streams and both are in use (BUSY)',
      hub: demoHub(),
    );

KitView kitOffline() => KitView(
      configured: true,
      url: kitOnline.url,
      online: false,
      error: 'no answer within 1.5 s',
      offlineSince: DateTime(2026, 10, 1, 21, 46, 40),
      updated: kitOnline.updated,
      state: kitOnline.state,
      onAir: true,
      card: kitOnline.card,
      usbState: kitOnline.usbState,
      broadcasts: kitOnline.broadcasts,
      directOn: true,
      phones: 37,
      hub: demoHub(),
    );

/// 21:47:03 in Athens (EEST) on Thu 1 Oct 2026: the screen shows Athens time whatever the PC's zone.
DateTime fixedClock() => DateTime.utc(2026, 10, 1, 18, 47, 3);

class Harness {
  Harness(this.commands, this.states, this.playback, this.kitViews, this.kit, this.scheduleViews, this.schedule, this.checks,
      {this.editor,
      required this.workspace,
      required this.log,
      required this.thumbs,
      required this.projector,
      this.showMode,
      required this.source,
      required this.sourceEngine});

  /// The source viewer and its fake engine (P11b).
  final SourceController source;
  final FakeSourceEngine sourceEngine;

  final FakeCommands commands;
  final StreamController<PlayerState> states;
  final PlaybackController playback;
  final StreamController<KitView> kitViews;
  final KitController kit;
  final StreamController<ScheduleView> scheduleViews;
  final ScheduleController schedule;
  final ChecksController checks;
  final FakeEditor? editor;
  final WorkspaceController workspace;
  final LogController log;
  final ThumbController thumbs;
  final ProjectorController projector;

  /// Show mode (P7), when the test asked for it.
  final ShowModeController? showMode;

  Future<void> push(WidgetTester t, PlayerState s) async {
    states.add(s);
    await t.pump();
  }
}

/// Real I/O in a widget test (P11m, our requests of 2026-10-05): a file read, a socket or a
/// process finishes in the real world, which a widget test only lets run inside `runAsync`; on a
/// loaded PC (merge.ps1's gate while other sessions build, an antivirus scan) that takes seconds,
/// once 4 minutes for a whole test. So a test does not wait a fixed time or pump a fixed number of
/// frames for it: it lets real time pass in small steps and pumps, until what it waits for is there,
/// with a generous upper bound; on a quiet PC it returns at once.
const ioTimeout = Duration(seconds: 60);

/// Lets real I/O run (20 ms of real time) and pumps a frame, until [cond] holds; fails naming
/// [what] after [timeout] of real time.
Future<void> pumpUntil(WidgetTester t, bool Function() cond, String what, {Duration timeout = ioTimeout}) async {
  final sw = Stopwatch()..start();
  while (!cond()) {
    if (sw.elapsed > timeout) fail('waited ${timeout.inSeconds} s for $what');
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump();
  }
}

/// [pumpUntil] [f] finds something.
Future<void> pumpUntilFound(WidgetTester t, Finder f, {Duration timeout = ioTimeout}) =>
    pumpUntil(t, () => f.evaluate().isNotEmpty, '$f', timeout: timeout);

/// [pumpUntil] outside a widget test (a plain `test` with real timers or files): polls [cond].
Future<void> waitUntil(bool Function() cond, String what, {Duration timeout = ioTimeout}) async {
  final sw = Stopwatch()..start();
  while (!cond()) {
    if (sw.elapsed > timeout) fail('waited ${timeout.inSeconds} s for $what');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

var _fontsLoaded = false;

/// The app's fonts (Noto Sans and Flutter's Material Icons, from the font manifest), so text and
/// icons in the goldens are real.
Future<void> loadFonts() async {
  if (_fontsLoaded) return;
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List<Object?>;
  for (final f in manifest.cast<Map<String, Object?>>()) {
    final loader = FontLoader(f['family']! as String);
    for (final a in (f['fonts']! as List<Object?>).cast<Map<String, Object?>>()) {
      loader.addFont(rootBundle.load(a['asset']! as String));
    }
    await loader.load();
  }
  _fontsLoaded = true;
}

/// The built-in skins, read from assets/skins as the app reads them.
final testSkins = SkinLibrary.fromTexts([for (final id in Skins.ids) File('assets/skins/$id.json').readAsStringSync()]);

/// A workspace in [skin] and [layout] (not saved unless [store] is given).
WorkspaceController testWorkspace(
        {String skin = Skins.defaultId,
        NamedLayout layout = NamedLayout.show,
        WorkspaceStore? store,
        LanguageChoice language = LanguageChoice.system,
        String? systemLocale,
        UserLevel level = UserLevel.operator}) =>
    WorkspaceController(
        skins: testSkins,
        // 0.47.0 (P13): the Operator level, as a new install (the kit tests of the Technician's panels pass theirs)
        initial: WorkspaceState.initial(skinId: skin).copyWith(active: layout, language: language, userLevel: level),
        store: store,
        systemLocale: systemLocale);

/// The operator screen at [size] (1440 x 900) with [state], [kit] and [schedule].
Future<Harness> pumpScreen(WidgetTester t, PlayerState state,
    {KitView? kit,
    ScheduleView schedule = ScheduleView.empty,
    Size size = const Size(1440, 900),
    ChecksController? checks,
    MonitorController? monitor,
    FakeEditor? editor,
    KitCommands? kitCommands,
    KitReads? kitReads,
    KitFinding? kitFinding,
    Future<void> Function()? kitReadInfo,
    String skin = Skins.defaultId,
    NamedLayout layout = NamedLayout.show,
    WorkspaceController? workspace,
    ThumbController? thumbs,
    LogController? log,
    ProjectorController? projector,
    LanguageChoice language = LanguageChoice.system,
    bool showMode = false,
    WindowControl? window,
    RemoteController? remote,
    FakeSourceEngine? sourceEngine,
    FakeSurfaceHost? surface,
    PatternsController? patterns,
    MusicController? music,
    AnnouncementsController? announcements,
    SettingsHost? settings,
    LightsController? lights,
    SoundController? sound,
    CaptionsController? captions,
    DcpController? dcp,
    FilmChecks? filmChecks,
    Stream<ProjectorKey>? projectorKeys,
    double devicePixelRatio = 1,
    UserLevel level = UserLevel.operator,
    HelpController? help,
    DateTime Function()? kitClock,
    TrainingController? training}) async {
  await loadFonts();
  // [size] in logical pixels; [devicePixelRatio] = Windows' display scale (1.25 = 125 %).
  t.view.physicalSize = size * devicePixelRatio;
  t.view.devicePixelRatio = devicePixelRatio;
  addTearDown(t.view.reset);
  final cmds = FakeCommands();
  final states = StreamController<PlayerState>.broadcast(sync: true);
  final pb = PlaybackController(cmds, state, states.stream)..projectorKeys = projectorKeys;
  cmds.state = () => pb.state;
  final kitViews = StreamController<KitView>.broadcast(sync: true);
  // ([kitClock]: a golden that shows when a problem began does not follow the time of day)
  final kc = KitController(kit ?? kitOnline, kitViews.stream, commands: kitCommands, reads: kitReads, clock: kitClock, finding: kitFinding, readInfo: kitReadInfo);
  final scheduleViews = StreamController<ScheduleView>.broadcast(sync: true);
  final sc = ScheduleController(schedule, scheduleViews.stream);
  final cc = checks ?? ChecksController();
  // The editor's edits reach the screen as the engine's would: a new state with the edited show.
  editor?.onApplied = (after) => states.add(withShow(pb.state, after));
  final ws = workspace ?? testWorkspace(skin: skin, layout: layout, language: language, level: level);
  final pj = projector ?? ProjectorController.none();
  final th = thumbs ?? ThumbController();
  final lg = log ?? LogController();
  // Show mode (P7): on a fake window, or none.
  final sm = showMode ? ShowModeController(workspace: ws, playback: pb, window: window) : null;
  if (sm != null) addTearDown(sm.dispose);
  // P11b: the source viewer on a fake engine (its Preview panel shown when a film opens, as the app does).
  final se = sourceEngine ?? FakeSourceEngine();
  final src = SourceController(
    engine: se,
    playback: pb,
    editor: editor,
    surface: surface,
    schedule: sc,
    onWantPanel: () {
      if (!ws.state.layout.isVisible(PanelId.preview)) ws.apply(const SetPanelVisible(PanelId.preview, true));
      if (ws.state.layout.isCollapsed(PanelId.preview)) ws.apply(const ToggleCollapsed(PanelId.preview));
    },
  );
  addTearDown(src.dispose);
  await t.pumpWidget(PlayerApp(
      playback: pb,
      kit: kc,
      schedule: sc,
      checks: cc,
      monitor: monitor,
      editor: editor,
      workspace: ws,
      log: lg,
      thumbs: th,
      projector: pj,
      showMode: sm,
      remote: remote,
      source: src,
      patterns: patterns,
      music: music,
      announcements: announcements,
      settings: settings,
      lights: lights,
      sound: sound,
      captions: captions,
      dcp: dcp,
      filmChecks: filmChecks,
      training: training,
      clock: fixedClock,
      help: help));
  await t.pump();
  return Harness(cmds, states, pb, kitViews, kc, scheduleViews, sc, cc,
      editor: editor, workspace: ws, log: lg, thumbs: th, projector: pj, showMode: sm, source: src, sourceEngine: se);
}

// ---- the source viewer (P11b) ---------------------------------------------------------------------

/// The source viewer's engine without mpv: what the screen asked for, and a state the test sets.
class FakeSourceEngine implements SourceViewerEngine {
  FakeSourceEngine({this.duration = 5760, this.rate = FrameRate.fps24, this.soundName = 'Headphones (Realtek(R) Audio)'});

  /// 0.49.0 (P15, item 15): the audio tracks Listen asked for.
  final listened = <int>[];

  @override
  Future<void> listenTo(int aid) async {
    listened.add(aid);
    calls.add('listen $aid');
    emit(_state.copyWith(soundOn: true));
  }

  final double duration;
  final FrameRate rate;
  final String? soundName;
  final calls = <String>[];
  final speeds = <double>[];
  final seeks = <(double, bool)>[];
  final steps = <int>[];
  final _states = StreamController<SourceState>.broadcast(sync: true);
  SourceState _state = const SourceState();

  @override
  SourceState get state => _state;
  @override
  Stream<SourceState> get states => _states.stream;

  void emit(SourceState s) {
    _state = s;
    _states.add(s);
  }

  /// The film at [t] (as mpv would report after a seek).
  void at(double t) => emit(_state.copyWith(position: t));

  @override
  Future<void> open(String path, {required String itemId, required String title, double? inS, double? outS}) async {
    calls.add('open $itemId $path');
    emit(SourceState(
        health: SourceHealth.ready,
        itemId: itemId,
        title: title,
        path: path,
        duration: duration,
        position: inS ?? 0,
        rate: rate,
        inS: inS,
        outS: outS,
        soundName: soundName,
        light: _state.light));
  }

  @override
  void setMarks(double? inS, double? outS) => emit(_state.copyWith(inS: inS, outS: outS, setMarks: true));

  @override
  void setLight(bool light) {
    if (light != _state.light) emit(_state.copyWith(light: light));
  }

  @override
  Future<void> setSpeed(double speed) async {
    speeds.add(speed);
    emit(_state.copyWith(speed: speed));
  }

  @override
  Future<void> step(int frames) async {
    steps.add(frames);
    emit(_state.copyWith(speed: 0, position: _state.position + frames / rate.fps));
  }

  @override
  Future<void> seekBy(double seconds) async => seekTo(_state.position + seconds);

  @override
  Future<void> seekTo(double seconds, {bool fast = false}) async {
    seeks.add((seconds, fast));
    emit(_state.copyWith(speed: 0, position: seconds));
  }

  @override
  Future<void> setSound(bool on) async {
    calls.add('sound $on');
    emit(_state.copyWith(soundOn: on));
  }

  @override
  Future<void> close() async {
    calls.add('close');
    emit(_state.copyWith(closed: true));
  }

  @override
  Future<void> shutdown() async => calls.add('shutdown');
}

/// The native picture's window: where the screen put it.
class FakeSurfaceHost implements SourceSurfaceHost {
  final places = <SurfacePlace>[];

  @override
  Future<int?> create() async => 4242;

  @override
  Future<void> place(SurfacePlace p) async => places.add(p);

  SurfacePlace get last => places.isEmpty ? SurfacePlace.hidden : places.last;
}

// ---- the playlist editor (P3b) --------------------------------------------------------------------

/// The editor's commands on an in-memory show file: edits are checked with the loader's rules as
/// the app's (nothing else: [rule] stands for the engine's lock).
class FakeEditor implements EditCommands {
  FakeEditor(this.show);

  /// The show file as it is now.
  Show show;
  final applied = <ShowEdit>[];
  final picked = <PickKind>[];
  List<String> picks = const [];
  String? location;
  String? suggested;
  final created = <(String, Map<String, Object?>)>[];
  final savedAs = <(String, Map<String, Object?>)>[];

  /// P11t: the files shown in File Explorer.
  final revealed = <String>[];

  @override
  Future<void> revealFile(String path) async => revealed.add(path);

  /// 0.37.0 (P12d): the folder the test's Open dialog gives (null: cancelled).
  String? folderPicked;

  @override
  Future<String?> pickFolder({String? initial}) async => folderPicked;

  /// The engine's lock: a refusal for an edit, or null.
  String? Function(ShowEdit)? rule;
  void Function(Show after)? onApplied;

  /// 0.57.0 (C): how often Apply now ran, and the refusal it gives (null: none).
  int soundAppliedNow = 0;
  String? applyNowRefusal;

  /// 0.57.0 (E): how often Reload ran.
  int reloads = 0;

  @override
  Future<void> reloadShow() async => reloads++;

  /// 0.57.0 (F): how often Reset after rehearsal ran.
  int rehearsalResets = 0;

  @override
  Future<void> resetAfterRehearsal() async => rehearsalResets++;

  @override
  Future<void> applySoundNow() async {
    if (applyNowRefusal != null) throw EngineRefused(applyNowRefusal!);
    soundAppliedNow++;
  }

  @override
  Future<List<String>> pickFiles(PickKind kind, {bool multiple = false}) async {
    picked.add(kind);
    return multiple ? picks : picks.take(1).toList();
  }

  @override
  Future<String?> pickShowLocation(String suggestedName) async {
    suggested = suggestedName;
    return location;
  }

  @override
  Future<EditResult> apply(ShowEdit edit) async {
    applied.add(edit);
    final refusal = rule?.call(edit);
    if (refusal != null) throw EngineRefused(refusal);
    final root = jsonDecode(ShowFile.encode(show)) as Map<String, Object?>;
    final next = edit.applyTo(root, baseDir: show.baseDir);
    ShowEditor.fileVersionFor(next);
    final after = ShowFile.parse(ShowFile.encodeRaw(next), baseDir: show.baseDir);
    List<Map<String, Object?>> raw(Map<String, Object?> r) => [for (final i in r['items']! as List) i as Map<String, Object?>];
    final r = EditResult(show, after,
        rawBefore: raw(root), rawAfter: raw(next), kind: edit.kind, topBefore: EditResult.topOf(root), topAfter: EditResult.topOf(next));
    show = after;
    onApplied?.call(after);
    return r;
  }

  @override
  Future<SettingsDraft> settingsDraft() async =>
      SettingsDraft.fromRoot(jsonDecode(ShowFile.encode(show)) as Map<String, Object?>, baseDir: show.baseDir);

  @override
  Future<void> createShow(String path, Map<String, Object?> settings) async => created.add((path, settings));

  @override
  Future<void> saveShowAs(String path, Map<String, Object?> settings) async => savedAs.add((path, settings));

  /// The films' own subtitle tracks by the film's file name (P10); others have none.
  final filmSubs = <String, FilmTracks>{};
  final tracksAsked = <(String, bool)>[];

  @override
  Future<FilmTracks> filmTracks(String path, {bool read = false}) async {
    tracksAsked.add((path, read));
    return filmSubs[path.split(RegExp(r'[\\/]')).last] ?? const FilmTracks([]);
  }

  /// P11l: the films' proposals by file name (others: not read, an error), and what was asked. 0.56.4 (F21): a proposal
  /// for a hall language of its own under `<file name>|<hall>` (asked with [readFilmTracks]'s `hall`), else the file's.
  final filmProposals = <String, FilmTracksRead>{};
  final tracksRead = <(String, bool)>[];
  final hallsAsked = <String?>[];

  @override
  Future<FilmTracksRead> readFilmTracks(String path, {bool read = false, List<String> subFiles = const [], String? hall}) async {
    tracksRead.add((path, read));
    hallsAsked.add(hall);
    final name = path.split(RegExp(r'[\\/]')).last;
    return (hall == null ? null : filmProposals['$name|$hall']) ?? filmProposals[name] ?? const FilmTracksRead.error('not in the test');
  }

  /// P11p: the loudness log the test's ffmpeg "gives" (null: no ffmpeg), and the plans measured.
  String? loudnessLog;
  final loudnessAsked = <TrackPlan>[];

  @override
  Future<String?> measureLoudness(TrackPlan plan, TrackRules rules) async {
    loudnessAsked.add(plan);
    return loudnessLog;
  }
  /// 0.44.0: the looks a Preview asked for.
  final previewsAsked = <Map<String, Object?>>[];

  @override
  Future<List<Uint8List>> previewSlides(Map<String, Object?> look, {String? venueId}) async {
    previewsAsked.add({...look, 'venue': ?venueId});
    return const [];
  }


  /// P11c, SMART CUT: what the test's mpv "found", and what was asked.
  CutAnalysis cuts = const CutAnalysis();
  final cutsAsked = <(String, double)>[];
  Completer<void>? cutsGate;

  @override
  Future<CutAnalysis> findCuts(String film, double cutS, {required FrameRate rate, int aid = 1, double? duration}) async {
    cutsAsked.add((film, cutS));
    await cutsGate?.future;
    return cuts;
  }
}

/// [s] with [show] (the engine after an edit; the selection kept in range).
PlayerState withShow(PlayerState s, Show show, {bool? soundChanged}) => PlayerState(
      soundChanged: soundChanged ?? s.soundChanged,
      engine: s.engine,
      show: show,
      showPath: s.showPath,
      output: s.output,
      itemIndex: s.itemIndex == null ? null : _sameId(s, show, s.itemIndex!),
      selected: show.items.isEmpty ? 0 : (_sameId(s, show, s.selected) ?? s.selected.clamp(0, show.items.length - 1)),
      lastPlayed: s.lastPlayed,
      paused: s.paused,
      ended: s.ended,
      position: s.position,
      duration: s.duration,
      rate: s.rate,
      blackout: s.blackout,
      blackoutSilent: s.blackoutSilent,
      lead: s.lead,
      appliedLead: s.appliedLead,
      armedIndex: s.armedIndex == null ? null : _sameId(s, show, s.armedIndex!),
      armedOnHolding: s.armedOnHolding,
      started: s.started,
      audioOk: s.audioOk,
      media: s.media,
    );

int? _sameId(PlayerState s, Show show, int i) {
  if (i < 0 || i >= s.show.items.length) return null;
  final j = show.items.indexWhere((it) => it.id == s.show.items[i].id);
  return j < 0 ? null : j;
}

// ---- timed starts ---------------------------------------------------------------------------------

/// demoShow with a timed start on the main feature too (22:00, by itself).
final timedShow = demoShow.copyWith(items: [
  demoShow.items[0],
  const ShowItem(
      id: 'main', title: 'The River Remembers', film: 'main.mkv', endAction: EndAction.cueNext,
      startAt: ClockTime(22, 0), startMode: StartMode.auto),
  ...demoShow.items.skip(2),
]);

final _now = fixedClock();

/// [note]: a String (no code) or a [Msg].
TimedStart timed(int index, StartStatus status, {Object? note, DateTime? actual}) {
  final item = timedShow.items[index];
  final planned = showTimeToUtc(const ShowDate(2026, 10, 1), item.startAt!).utc;
  return TimedStart(
    index: index,
    id: item.id,
    title: item.displayTitle,
    planned: planned,
    mode: item.startMode,
    status: status,
    remaining: planned.difference(_now),
    note: note is Msg ? note.en : note as String?,
    noteMsg: note is Msg ? note : null,
    actual: actual,
  );
}

final clockOk = ClockStatus(
  offset: ClockOffset(offset: const Duration(milliseconds: 120), roundTrip: const Duration(milliseconds: 40), server: 'gr.pool.ntp.org', measuredAt: _now),
  checkedAt: _now,
);

/// The schedule: Opening (21:00) in [opening], the main feature (22:00, auto) in [main].
ScheduleView scheduleView({
  StartStatus opening = StartStatus.started,
  StartStatus main = StartStatus.waiting,
  List<ScheduleAlert> alerts = const [],
  Object? openingNote,
  Object? mainNote,
  int armMin = 15,
  ClockStatus? clock,
}) =>
    ScheduleView(
      starts: [
        timed(0, opening, note: openingNote ?? (opening == StartStatus.started ? const Msg('sched.on_time', 'started on time') : null)),
        timed(1, main, note: mainNote),
      ],
      alerts: alerts,
      day: const ShowDate(2026, 10, 1),
      dayFromFile: true,
      armMin: armMin,
      clock: clock ?? clockOk,
      now: _now,
    );

PlayerState armedState() => PlayerState(
      engine: readyEngine,
      show: timedShow,
      showPath: r'D:\shows\day1.show.json',
      output: Output.film,
      itemIndex: 1,
      selected: 1,
      lastPlayed: 1,
      paused: true,
      position: 0,
      duration: 5760,
      rate: FrameRate.fps24,
      lead: computeLead(demoShow.sync, hubPresentationMs: 500),
      appliedLead: computeLead(demoShow.sync, hubPresentationMs: 500),
      armedIndex: 1,
      armedOnHolding: true,
      audioOk: true,
      media: const MediaView(fps: 24, audioIn: AudioFormat(samplerate: 48000, channels: 'quad', channelCount: 4, format: 's16'),
          audioOut: AudioFormat(samplerate: 48000, channels: 'quad', channelCount: 4, format: 's16'), ao: 'wasapi', frameDrops: 0),
    );

PlayerState timedIdleState() => PlayerState(
      engine: readyEngine,
      show: timedShow,
      showPath: r'D:\shows\day1.show.json',
      output: Output.holding,
      selected: 1,
      lastPlayed: 0,
      lead: computeLead(demoShow.sync),
    );

// ---- pre-show checks ------------------------------------------------------------------------------

/// The checks of a show day, with their codes (so the sheet shows them in either language).
final sampleChecks = [
  CheckResult.of(id: 'sleep', section: CheckSection.laptop, title: const Msg('check.sleep.title', 'Sleep and hibernate: never'),
      status: CheckStatus.pass, detail: const Msg('check.sleep.never', 'never, on mains and on battery')),
  CheckResult.of(
      id: 'display_off',
      section: CheckSection.laptop,
      title: const Msg('check.display_off.title', 'Screens never turn off'),
      status: CheckStatus.fail,
      detail: const Msg('check.display_off.mains', 'the screens, the projector too, turn off after 10 min without a key press', {'s': 600}),
      fix: const Msg('check.display_off.fix',
          'Settings > System > Power & sleep > Screen: "When plugged in, turn off after" Never (and "On battery power" Never).')),
  CheckResult.of(
      id: 'notifications',
      section: CheckSection.laptop,
      title: const Msg('check.notifications.title', 'No notification pop-ups'),
      status: CheckStatus.warn,
      detail: const Msg('check.notifications.on',
          'notifications are on (Windows does not tell programs whether Focus assist is on: check it by hand)'),
      fix: const Msg('check.notifications.fix',
          'Turn on Focus assist: Settings > System > Focus assist > Alarms only (or Win+A, Focus assist).')),
  CheckResult.of(
      id: 'active_hours',
      section: CheckSection.laptop,
      title: const Msg('check.active_hours.title', 'Windows Update: no restart during the show'),
      status: CheckStatus.pass,
      detail: const Msg('check.active_hours.covered', 'the active hours 12:00-02:00 cover the show (20:15-01:00)',
          {'hours': '12:00-02:00', 'from': '20:15', 'to': '01:00'})),
  CheckResult.of(
      id: 'clock',
      section: CheckSection.laptop,
      title: const Msg('check.clock.title', 'The laptop clock is right (within 1 s)'),
      status: CheckStatus.pass,
      detail: const Msg('check.clock.ok', '+0.12 s against gr.pool.ntp.org', {
        'summary': Msg('clock.ok', '+0.12 s against gr.pool.ntp.org', {'s': '0.12', 'signed': '+0.12', 'server': 'gr.pool.ntp.org'}),
      })),
  CheckResult.of(
      id: 'projector',
      section: CheckSection.projector,
      title: const Msg('check.projector.title', 'The projector: present, extended, not the main display'),
      status: CheckStatus.pass,
      detail: const Msg('check.projector.ok', 'display 1: 1920x1080 at 60 Hz, extended', {'n': 1, 'mode': '1920x1080 at 60 Hz', 'w': 1920, 'h': 1080, 'hz': 60})),
  CheckResult.of(
      id: 'refresh',
      section: CheckSection.projector,
      title: const Msg('check.refresh.title', "The projector's refresh rate suits the films"),
      status: CheckStatus.warn,
      detail: const Msg('check.refresh.judder', 'display 1 runs at 60 Hz: The River Remembers (24 fps) would judder (frames shown unevenly)',
          {'n': 1, 'hz': 60, 'films': ['The River Remembers'], 'fps': ['24']}),
      fix: const Msg('check.refresh.fix', "Set display 1 to a multiple of the film's rate (24 fps: 24 Hz; 25 fps: 50 Hz).", {'n': 1})),
  CheckResult.of(
      id: 'hub_card',
      section: CheckSection.sound,
      title: const Msg('check.hub_card.title', "The hub's sound card is connected"),
      status: CheckStatus.pass,
      detail: const Msg('check.hub_card.found',
          'Speakers (Inclusia Hub 4ch H2) = the Inclusia Hub 4ch H2, found by its USB ID 303A:8205; the player plays to it',
          {'name': 'Speakers (Inclusia Hub 4ch H2)', 'card': 'Inclusia Hub 4ch H2', 'how_kind': 'usb_id', 'usb': '303A:8205'})),
  CheckResult.of(
      id: 'kit',
      section: CheckSection.sound,
      title: const Msg('check.kit.title', 'The kit is on air'),
      status: CheckStatus.pass,
      detail: const Msg('check.kit.ok', 'ON AIR: Cinema Original, Cinema EL, Audio description',
          {'names': ['Cinema Original', 'Cinema EL', 'Audio description']})),
  CheckResult.of(
      id: 'film:main',
      section: CheckSection.films,
      title: const Msg('check.film.title', 'The River Remembers: the file', {'title': 'The River Remembers'}),
      status: CheckStatus.pass,
      detail: const Msg('check.film.ok', 'present, 21.40 GB, the checksum as in the show file', {'bytes': 22977895628})),
  CheckResult.of(
      id: 'audio:main',
      section: CheckSection.films,
      title: const Msg('check.audio.title', 'The River Remembers: the sound (48 kHz, quad)', {'title': 'The River Remembers', 'layout': 'quad'}),
      status: CheckStatus.pass,
      detail: const Msg('check.audio.ok', '48000 Hz, quad, 4 ch (flac)', {'rate': 48000, 'layout': 'quad', 'channels': 4, 'codec': 'flac'})),
  CheckResult.of(
      id: 'subs:main',
      section: CheckSection.films,
      title: const Msg('check.subs.title', 'The River Remembers: subtitles in UTF-8', {'title': 'The River Remembers'}),
      status: CheckStatus.fail,
      detail: const Msg('check.subs.problems',
          'river.el.srt: not UTF-8 (probably Windows-1253 or ISO-8859-7: Greek letters would show wrong)',
          {'missing': <String>[], 'not_utf8': ['river.el.srt']}),
      fix: const Msg('check.subs.fix',
          'Save the file as UTF-8 (Notepad: File > Save as > Encoding: UTF-8) or convert it when the film comes in.')),
];

// ---- dual subtitles (P3) --------------------------------------------------------------------------

/// The main feature playing with two subtitle tracks: Greek at the bottom (+0.2 s), English at the
/// top (-0.1 s, off).
/// [started]: the film played already (0.15.0: Intermission now shows in the transport).
PlayerState subtitledState({SubTrack top = const SubTrack(file: 1, delayS: -0.1, on: false), bool started = false}) {
  final p = playingState();
  final item = p.show.items[1];
  final subbed = ShowItem(
    id: item.id,
    title: item.title,
    film: item.film,
    endAction: item.endAction,
    subtitles: const [r'subs\river.el.srt', r'subs\river.en.srt'],
    subBottom: const SubTrack(file: 0, delayS: 0.2),
    subTop: top,
  );
  return PlayerState(
    engine: p.engine,
    show: p.show.withItem(1, subbed),
    showPath: p.showPath,
    output: p.output,
    itemIndex: 1,
    selected: 1,
    lastPlayed: 1,
    paused: false,
    position: p.position,
    duration: p.duration,
    rate: p.rate,
    lead: p.lead,
    appliedLead: p.appliedLead,
    media: p.media,
    subsLoaded: {SubRole.bottom, if (top.file != null) SubRole.top},
    started: started,
  );
}

// ---- in and out points (P3) ----------------------------------------------------------------------

/// The main feature with an in point at 5 s and an out point at 1:35:00.
PlayerState withPoints({double? outActive = 5700, bool paused = false}) {
  final p = playingState(paused: paused);
  final item = p.show.items[1].copyWith(inS: 5.0, outS: 5700.0);
  return PlayerState(
    engine: p.engine,
    show: p.show.withItem(1, item),
    showPath: p.showPath,
    output: p.output,
    itemIndex: 1,
    selected: 1,
    lastPlayed: 1,
    paused: paused,
    position: p.position,
    duration: p.duration,
    rate: p.rate,
    lead: p.lead,
    appliedLead: p.appliedLead,
    media: p.media,
    outActive: outActive,
  );
}

// ---- the confidence monitor (P3) ------------------------------------------------------------------

/// A picture of the test pattern, decoded ahead (images decode outside the test's fake time).
Future<MonitorFrame> monitorFrame(WidgetTester t) async {
  final bytes = File('test/assets/monitor_frame.jpg').readAsBytesSync();
  await t.runAsync(() async {
    final ctx = t.element(find.byType(Scaffold).first);
    await precacheImage(MemoryImage(bytes), ctx);
  });
  return MonitorFrame(bytes: bytes, at: fixedClock(), ms: 58);
}

// ---- the projector (P6, PJLink) --------------------------------------------------------------------

/// A projector on, on DIGITAL 1, with a lamp and no errors, after a few commands.
ProjectorView projectorOn({ProjectorPower power = ProjectorPower.on, AvMute mute = const AvMute(video: false, audio: false)}) =>
    ProjectorView(
      configured: true,
      host: '192.168.1.60',
      online: true,
      power: power,
      avMute: mute,
      input: const PjlinkInput('31'),
      inputs: const [PjlinkInput('11'), PjlinkInput('31'), PjlinkInput('32')],
      lamps: const [PjlinkLamp(hours: 1234, on: true)],
      errors: PjlinkErrors.none,
      name: 'Hall 1',
      maker: 'EPSON',
      model: 'EB-L1505U',
      projectorClass: '1',
      exchanges: [
        ProjectorExchange(at: DateTime.utc(2026, 10, 1, 18, 40, 2), command: '%1POWR 1', answer: 'OK', ms: 42),
        ProjectorExchange(
            at: DateTime.utc(2026, 10, 1, 18, 40, 9),
            command: '%1AVMT 30',
            answer: 'ERR3',
            ms: 38,
            problem: const Msg('projector.err3', 'The projector cannot do %1AVMT 30 now (ERR3: busy, e.g. warming up or cooling down)',
                {'command': '%1AVMT 30'})),
        ProjectorExchange(at: DateTime.utc(2026, 10, 1, 18, 41, 30), command: '%1AVMT 30', answer: 'OK', ms: 35),
      ],
    );

/// Records the projector commands the panel sends.
class FakeProjector implements ProjectorCommands {
  final sent = <(ProjectorCommandKind, String?, bool)>[];
  var film = false;

  @override
  bool get projectorFilmLoaded => film;

  @override
  Future<ProjectorExchange?> projectorCommand(ProjectorCommandKind k, {String? input, bool confirmed = false}) async {
    sent.add((k, input, confirmed));
    return ProjectorExchange(at: DateTime.utc(2026, 10, 1, 18), command: k.name, answer: 'OK');
  }
}

/// A missed start's note with its codes.
const missedNote = Msg('sched.missed', 'missed: the Show Player did not run for 47 min (the laptop slept?)', {
  'why': Msg('sched.stalled', 'the Show Player did not run for 47 min (the laptop slept?)', {'mono': '47 min'}),
});

/// 0.49.0 (item 29): BLACKOUT acts on a double press or a 0.5 s hold of B: B twice (with [shift]: Shift+B).
Future<void> pressB(WidgetTester t, {bool shift = false}) async {
  if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await t.sendKeyEvent(LogicalKeyboardKey.keyB);
  await t.sendKeyEvent(LogicalKeyboardKey.keyB);
  if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await t.pump();
}
