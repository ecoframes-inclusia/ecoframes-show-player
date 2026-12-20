// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The composition root: the show file, the engine, mpv's supervisor, the kit poller, and the
/// operator's commands on them.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show PlatformDispatcher;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:flutter/services.dart' show rootBundle;
import 'package:player_core/player_core.dart';

import '../features/announce/announce_controller.dart';
import '../features/captions/captions_controller.dart';
import '../features/spoken/spoken_controller.dart';
import '../features/dcp/dcp_controller.dart';
import '../features/checks/checks_controller.dart';
import '../features/editor/edit_commands.dart';
import '../features/holding/glyph_source.dart';
import '../features/kit/kit_controller.dart';
import '../features/lights/lights_controller.dart';
import '../features/sound/card_routing.dart' show SoundCardHost;
import '../features/sound/sound_controller.dart';
import '../features/monitor/monitor_controller.dart';
import '../features/music/music_controller.dart';
import '../features/patterns/patterns_controller.dart';
import '../features/playback/playback_controller.dart';
import '../features/playlist/film_checks.dart';
import '../features/playlist/thumb_controller.dart';
import '../features/projector/projector_controller.dart';
import '../features/projector/projector_finding_service.dart';
import '../features/remote/remote_controller.dart';
import '../features/schedule/schedule_controller.dart';
import '../features/settings/settings_host.dart';
import '../features/showlog/log_controller.dart';
import '../features/showmode/show_mode.dart';
import '../features/source/source_controller.dart';
import '../features/source/source_surface.dart';
import '../features/training/training_controller.dart';
import '../l10n/strings.dart';
import '../l10n/strings_el.dart';
import '../l10n/training_strings.dart';
import '../theme/skin_import.dart';
import '../theme/theme.dart';
import '../workspace/layout.dart';
import '../workspace/workspace.dart';
import 'options.dart';

class AppServices
    implements
        PlayerCommands,
        EditCommands,
        KitCommands,
        KitReads,
        ProjectorCommands,
        RemoteHost,
        TestCommands,
        MusicCommands,
        AnnounceCommands,
        SettingsHost,
        SoundCardHost {
  AppServices._(this.options, this.stateDir, this.engine, this.workspace, this.mpv, this.venueLibrary)
      : preShowLibrary = PreShowLibrary('$stateDir${_sep}templates') {
    playback = PlaybackController(this, engine.state, engine.states)..projectorKeys = engine.projectorKeys;
    kit = KitController(KitView.notConfigured, _kitViews.stream,
        commands: this, reads: this, notices: _kitNotices.stream, finding: options.smoke ? null : _finding, readInfo: () async => _poller?.refreshInfo());
    scheduler = ShowScheduler(host: engine, clocks: clocks);
    log = ShowLog(dir: '$stateDir${_sep}logs', clocks: clocks, onProblem: engine.reportAlarm)
      // Each line also in the operator's language, next to its codes (P6).
      ..describe = (line) => (lang: strings.code, words: strings.logWords(line));
    // 0.45.1 (P12o): a library that never had them gets the example pre-show templates once (a fresh install)
    if (!options.smoke) {
      final examples = preShowLibrary.writeExamplesOnce();
      if (examples.isNotEmpty) log.write('pre_show_examples', {'written': examples, 'dir': preShowLibrary.dir});
    }
    projector = ProjectorController(ProjectorView.notConfigured, _projectorViews.stream, commands: this, finding: _projFinding);
    playback.rehearsalRun = options.rehearsal;
    // P11b: the source viewer, its own mpv (never on the projector, never the hub's card).
    sourceEngine = SourceEngine(mpvPath: mpv.path, launch: _sourceLaunch);
    source = SourceController(
      engine: sourceEngine,
      playback: playback,
      editor: this,
      surface: options.smoke ? null : ChannelSourceSurfaceHost(),
      onWantPanel: _showSourcePanel,
      log: (type, data) => recorder.note(type, data),
    );
    thumbs = ThumbController(
        maker: options.smoke ? null : ThumbnailMaker(mpvPath: mpv.path, dir: '$stateDir${_sep}thumbs'));
    recorder = ShowRecorder(log);
    _openDay(engine.show, engine.state.showPath);
    // Show mode for the operator window (P7): the frame through the runner's channel (not in --smoke).
    showMode = ShowModeController(
      workspace: workspace,
      playback: playback,
      window: options.smoke ? null : ChannelWindowControl(),
      onChange: (on, why) => recorder.note('show_mode', {'on': on, if (why != null) 'why': why.json}),
    );
    schedule = ScheduleController(scheduler.view, scheduler.views);
    source.schedule = schedule;
    checks = ChecksController(runner: _runChecks, fixer: _fixCheck, laptopPrep: _laptopPrep(), prepContext: _prepContext);
    edits = ShowEditWriter(path: () => engine.state.showPath, onProblem: engine.reportAlarm, disk: showDisk);
    monitor = ConfidenceMonitor(connect: _connectMonitor, dir: '$stateDir${_sep}monitor');
    monitorController = MonitorController(monitor.view, monitor.views);
    prompts = PromptBoard(log: log.write);
    cues = CueRunner(
      adapters: [_osc, prompts, _LightsCues(this)],
      log: log.write,
      onProblem: engine.reportAlarm,
      plannedStart: (id) => scheduler.view.starts.where((t) => t.id == id).firstOrNull?.planned,
    )..setShow(engine.show);
    // P11c: the intermission's slide (the holding slide's look and glyphs), made when one begins.
    intermissionSlides = IntermissionSlideMaker(
      dir: '$stateDir${_sep}holding',
      renderer: SoftIntermissionRenderer(FlutterGlyphSource()),
      log: log.write,
      onProblem: engine.reportAlarm,
    );
    engine.intermissionSlide = (next) async {
      if (options.smoke) return null;
      final c = engine.show.holdingSlide;
      final w = c?.width ?? 1920, h = c?.height ?? 1080;
      // 0.44.0 (P12m): the festival's look, its pictures read first; mpv's countdown in its colours
      final style = await _lookStyleLoaded(engine.show.slideLook?.resolved(engine.show.resolve), w, h);
      final path = await intermissionSlides.make(IntermissionSlideContent(
        venueName: c?.venueName ?? _venue?.name ?? HoldingSlideContent.defaultVenueName,
        nextTitle: next,
        width: w,
        height: h,
        style: style,
      ));
      engine.intermissionColours = path == null || style.isStandard ? null : (text: style.text, highlight: style.highlight);
      return path;
    };
    // P11c: SMART CUT looks around a cut with a short mpv of its own (not in --smoke).
    source.findCuts = options.smoke
        ? null
        : (film, cutS, {required rate, aid = 1, duration}) => findCuts(film, cutS, rate: rate, aid: aid, duration: duration);
    slides = HoldingSlideMaker(
      dir: '$stateDir${_sep}holding',
      // P9: drawn in Dart's memory from glyphs Flutter draws once (the P8 soak's memory steps came
      // from the engine's picture of the whole slide, made each time).
      renderer: SoftSlideRenderer(FlutterGlyphSource()),
      onPicture: engine.setHoldingSlide,
      log: log.write,
      onProblem: engine.reportAlarm,
    );
  }

  // ---- OSC in (P8, the design notes of the player "Remote control (OSC in)") -----------------------------------

  /// The UDP input: the keys' rules through [RemoteHost] below; every command into the show log.
  /// P11o (U16): the broadcast names follow each film between films (core film_names.dart).
  late final BroadcastNamer names = BroadcastNamer(
    control: () => _kitControl,
    report: _namesReport,
    log: (t, d) => log.write(t, d),
    stillQuiet: () => !engine.state.filmPlaying && !engine.state.started,
    venueOf: namesVenue,
    // P11w (ADR-0025): the film audio plan with the names (phone streams, K, quality, ui_lang)
    planOf: (show, kit) => planSettingsOf(show, kit.hub, laptopOn: _laptopEncoderWanted),
    // 0.46.3 (P12t): a rehearsal does not write Inclusia's profile unless the show says so
    rehearsal: options.rehearsal,
  );

  /// P11s (ADR-0022): the show's venue for the Broadcast Names in Latin letters (null: the rules' word,
  /// or the hall's own).
  String? namesVenue(Show show) {
    final v = showVenueOf(show);
    if (v == null) return null;
    final rules = trackRules;
    if (rules == null || rules.naming.isEmpty) return v;
    final lat = latinText(v, rules);
    return lat.isEmpty ? null : lat;
  }

  late final OscRemote remote = OscRemote(host: this, log: (t, d) => log.write(t, d), words: (m) => strings.msg(m));

  /// Where it listens, for the Settings and the REMOTE chip.
  late final RemoteController remoteView = RemoteController(remote: remote);

  @override
  PlayerState get remoteState => engine.state;

  @override
  bool get dialogOpen => remoteView.isDialogOpen();

  /// The input as the Settings and the show file say (not in --smoke); again after either changes.
  Future<void> _startRemote() async {
    if (options.smoke) return;
    final ws = workspace.state;
    remoteView.fromShow = engine.show.oscIn;
    final c = effectiveOscIn(mode: ws.remoteMode, fromShow: engine.show.oscIn, port: ws.remotePort, allow: ws.remoteAllow);
    if (c != remote.config || remote.listening == null && c.on) await remote.configure(c);
    remoteView.changed();
  }

  /// The remote settings in the workspace, to see when they change.
  String? _remoteSettings;

  /// 0.47.0 (P13, spec item 11): a change of the user level goes into the show log.
  UserLevel? _level;
  void _onWorkspaceForLevel() {
    final l = workspace.state.userLevel;
    if (_level != null && l != _level) recorder.note('user_level', {'level': l.json});
    _level = l;
  }

  void _onWorkspaceForRemote() {
    final ws = workspace.state;
    final now = '${ws.remoteMode.json}|${ws.remotePort}|${ws.remoteAllow.join(',')}';
    if (now == _remoteSettings) return;
    _remoteSettings = now;
    unawaited(_startRemote());
  }

  /// The holding slide (P4): made again when what it says changes.
  late final HoldingSlideMaker slides;

  /// The intermission slide (P11c).
  late final IntermissionSlideMaker intermissionSlides;
  Timer? _slideTimer;
  String? _slideInputs;
  KitVenue? _venue;

  /// What the slide would say, cheaply (no QR codes): its content is built only when this changes.
  String? _slideInputsNow() {
    final show = engine.show;
    if (!show.slideOn || options.smoke) return null;
    final c = show.holdingSlide!;
    final next = HoldingSlideContent.nextFilm(engine.state, scheduler.view.starts);
    if (next != null && c.nextCover) _slideCoverFor(next.id);
    return [show.title, c.title, c.wifiName, c.appUrl, c.venueName, c.width, c.height, next?.id, next?.title, next?.time,
      _venue?.wifiName, _venue?.name, _venue?.url, c.nextCover ? _slideCovers[next?.id]?.key : null,
      _lookStyle(show.slideLook?.resolved(show.resolve), c.width, c.height).key].join('\u0001');
  }

  // ---- 0.44.0 (P12m): the festival's look on the player's slides (the design notes of the player "Version 0.44.0 (P12m)") ----

  /// The look's pictures decoded by ffmpeg (a logo fitted into its box, a background filling the slide).
  late final SlidePictureLoader _lookLoader =
      SlidePictureLoader(dir: '$stateDir${_sep}holding', ffmpeg: () => thumbs.ffmpeg ??= findFfmpegTool('ffmpeg'));

  /// The pictures read (by path, size and fill), the ones being read, when one failed (tried again after a
  /// minute), the paths already in an alarm and the styles made (a picture's scrim is measured once).
  final _lookPics = <String, SlidePicture>{};
  final _lookLoading = <String, Future<void>>{};
  final _lookFailed = <String, DateTime>{};
  final _lookAlarmed = <String>{};
  final _lookStyles = <String, SlideStyle>{};

  static String _lookId(String path, int w, int h, bool fill) => '$path|$w|$h|$fill';

  /// The pictures [look] needs on a [w] x [h] slide: (path, pixel width, height, fill).
  static List<(String, int, int, bool)> _lookNeeds(SlideLook look, int w, int h) {
    final (lw, lh) = slidePixelBox(LogoBox.width, LogoBox.height, w, h);
    return [
      if (look.logo != null) (look.logo!, lw, lh, false),
      if (look.backgroundPicture != null) (look.backgroundPicture!, w, h, true),
    ];
  }

  /// Reads one of the look's pictures (once at a time); a failure is an alarm once per path and run.
  Future<void> _loadLook(String path, int w, int h, bool fill) {
    final id = _lookId(path, w, h, fill);
    final failedAt = _lookFailed[id];
    if (_lookPics.containsKey(id) || (failedAt != null && DateTime.now().difference(failedAt) < const Duration(minutes: 1))) {
      return Future.value();
    }
    return _lookLoading[id] ??= () async {
      try {
        final p = await _lookLoader.load(path, w, h, fill: fill);
        if (p != null) {
          _lookPics[id] = p;
          _lookFailed.remove(id);
          _slideMaybe();
          return;
        }
        _lookFailed[id] = DateTime.now();
        final why = _lookLoader.failed[path] ?? 'not read';
        log.write('slide_look_failed', {'path': path, 'what': fill ? 'background_picture' : 'logo', 'error': why});
        if (_lookAlarmed.add(path)) {
          engine.reportAlarm(Msg(
              fill ? 'slide.look_background' : 'slide.look_logo',
              fill
                  ? "The slides' background picture could not be used ($path: $why): the slides without it"
                  : "The slides' logo could not be used ($path: $why): the slides without it",
              {'path': path, 'why': why}));
        }
      } finally {
        _lookLoading.remove(id);
      }
    }();
  }

  /// The slides' style for [look] on a [w] x [h] slide with the pictures read so far; the others are read
  /// now ([load], never while a film is on the projector: the slide is made again when they are there).
  SlideStyle _lookStyle(SlideLook? look, int w, int h, {bool load = true}) {
    if (look == null) return SlideStyle.standard;
    final needs = _lookNeeds(look, w, h);
    SlidePicture? pic(bool fill) {
      for (final n in needs) {
        if (n.$4 != fill) continue;
        final p = _lookPics[_lookId(n.$1, n.$2, n.$3, n.$4)];
        if (p == null && load && engine.state.output != Output.film) unawaited(_loadLook(n.$1, n.$2, n.$3, n.$4));
        return p;
      }
      return null;
    }

    final logo = pic(false), bg = pic(true);
    final key = jsonEncode([look.toJson(), logo?.key, bg?.key]);
    if (_lookStyles.length > 16) _lookStyles.clear();
    return _lookStyles[key] ??= SlideStyle.of(look, logo: logo, background: bg);
  }

  /// [_lookStyle] once every picture of [look] has been read (or has failed).
  Future<SlideStyle> _lookStyleLoaded(SlideLook? look, int w, int h) async {
    if (look == null) return SlideStyle.standard;
    for (final n in _lookNeeds(look, w, h)) {
      await _loadLook(n.$1, n.$2, n.$3, n.$4);
    }
    return _lookStyle(look, w, h, load: false);
  }

  /// The look a show's draft would give (0.44.0: the Settings' and the venue editor's Preview): [look]'s keys
  /// over the venue [venueId]'s (relative paths under the venue library's folder).
  SlideLook? _previewLook(Map<String, Object?> look, String? venueId) {
    final lib = venueLibrary;
    final v = venueId == null ? null : lib.venue(venueId);
    final merged = <String, Object?>{
      ...?(v?.json['slide_look'] as Map<String, Object?>?),
      for (final e in look.entries)
        if (e.value != null && !(e.value is String && (e.value! as String).trim().isEmpty)) e.key: e.value,
    };
    final parsed = SlideLook.parse(merged, []);
    final dir = lib.folder;
    return parsed?.resolved((p) => dir == null || p.contains(':') || p.startsWith('/') || p.startsWith(r'\') ? p : '$dir$_sep$p');
  }

  @override
  Future<List<Uint8List>> previewSlides(Map<String, Object?> look, {String? venueId}) async {
    final l = _previewLook(look, venueId);
    final c = engine.show.holdingSlide ?? const HoldingSlideConfig();
    final style = await _lookStyleLoaded(l, c.width, c.height);
    final holding = HoldingSlideContent.of(
        config: c, state: engine.state, starts: scheduler.view.starts, venue: _venue, coverOf: (id) => _slideCovers[id], style: style);
    final next = HoldingSlideContent.nextFilm(engine.state, scheduler.view.starts)?.title ?? holding.title;
    final glyphs = FlutterGlyphSource();
    return [
      await SoftSlideRenderer(glyphs).render(holding),
      await SoftIntermissionRenderer(glyphs).render(IntermissionSlideContent(
          venueName: holding.venueName, nextTitle: next, width: c.width, height: c.height, style: style)),
    ];
  }

  /// 0.39.0 (P12f): the next films' covers for the slide (by item id), and the ones being made.
  final _slideCovers = <String, SlideCover>{};
  final _slideCoverLoading = <String>{};

  /// The cover of item [id] made for the slide (a poster beside the film, its own cover) when its film metadata
  /// names one: by ffmpeg, never while a film is on the projector; the slide is made again when it is there.
  void _slideCoverFor(String id) {
    final it = engine.show.items.where((i) => i.id == id).firstOrNull;
    final rec = it == null ? null : FilmMetaRecord.of(it.extra);
    final maker = thumbs.maker;
    if (it == null || rec == null || maker == null || (rec.poster == null && rec.tags.coverStream == null)) return;
    final film = engine.show.resolve(it.film);
    final key = '$film|${rec.poster}|${rec.tags.coverStream}|${rec.size}';
    if (_slideCovers[id]?.key == key || _slideCoverLoading.contains(id) || engine.state.output == Output.film) return;
    _slideCoverLoading.add(id);
    thumbs.ffmpeg ??= findFfmpegTool('ffmpeg');
    unawaited(() async {
      try {
        final f = await maker.coverRgba(film, poster: rec.poster, stream: rec.tags.coverStream, ffmpeg: thumbs.ffmpeg);
        if (f == null) return;
        _slideCovers[id] = SlideCover(width: f.width, height: f.height, rgba: await File(f.path).readAsBytes(), key: key);
        _slideMaybe();
      } on Object catch (e) {
        log.write('slide_cover_failed', {'item': id, 'error': '$e'});
      } finally {
        _slideCoverLoading.remove(id);
      }
    }());
  }

  /// Something the slide shows may have changed: checked within 300 ms (states come many times a
  /// second while a film plays).
  void _slideMaybe() {
    if (_slideTimer?.isActive ?? false) return;
    _slideTimer = Timer(const Duration(milliseconds: 300), () => unawaited(_updateSlide()));
  }

  Future<void> _updateSlide() async {
    final inputs = _slideInputsNow();
    if (inputs == _slideInputs) return;
    _slideInputs = inputs;
    final show = engine.show;
    if (inputs == null) return slides.update(null);
    final c = show.holdingSlide!;
    await slides.update(HoldingSlideContent.of(
        config: c,
        state: engine.state,
        starts: scheduler.view.starts,
        venue: _venue,
        coverOf: (id) => _slideCovers[id],
        style: _lookStyle(show.slideLook?.resolved(show.resolve), c.width, c.height)));
  }

  final AppOptions options;
  @override
  final String stateDir;

  /// The mpv this run starts and where it came from (P7, the design notes of the player "Festival build"): chosen
  /// once at start; another show file's `mpv` counts from the next start.
  final MpvChoice mpv;

  /// The skin and the panels' layout (P5), from `<state folder>/workspace.json`.
  final WorkspaceController workspace;

  /// Show mode for the operator window (P7, the design notes of the player "Show mode").
  late final ShowModeController showMode;

  /// The show log's lines for the Show log panel (P5).
  late final LogController logLines = LogController(lines: log.lines);

  /// The playlist's poster thumbnails (P5).
  late final ThumbController thumbs;
  String? _thumbFilms;
  bool _thumbLocked = false;
  final ShowEngine engine;

  /// The operator's language now (Settings; the default follows Windows).
  AppStrings get strings => stringsFor(workspace.language);
  late final PlaybackController playback;
  late final KitController kit;
  late final ShowScheduler scheduler;
  late final ScheduleController schedule;

  /// The as-run journal of the show day and what writes into it.
  late final ShowLog log;
  late final ShowRecorder recorder;

  /// The pre-show checks (read only) and the laptop they read.
  late final ChecksController checks;

  /// The operator's edits (subtitle offsets and on/off, in and out points) into the show file.
  late final ShowEditWriter edits;

  /// The confidence monitor (off by default; M) and its state for the preview.
  late final ConfidenceMonitor monitor;
  late final MonitorController monitorController;

  /// Cues (P4): the runner, the operator prompts, OSC over UDP.
  late final CueRunner cues;
  late final PromptBoard prompts;
  final _osc = OscCueAdapter();
  Timer? _cueTimer;

  /// The monitor's own connection to the projector's mpv.
  Future<MpvIpc> _connectMonitor() async {
    final path = supervisor?.config?.ipcPath;
    if (path == null) throw EngineRefused(strings.engineNotStarted);
    return MpvIpc(await connectMpv(path, timeout: const Duration(seconds: 2)));
  }
  final SystemProbe system =
      Platform.isWindows ? WindowsProbe() : OtherSystemProbe(Platform.isMacOS ? 'macos' : 'linux');
  final Clocks clocks = SystemClocks();
  MpvSupervisor? supervisor;
  Timer? _clockTimer;

  /// 0.57.3 (Q4): the film drives kept awake between films (every 2 min), and each film's start read before it loads.
  Timer? _driveTimer;
  late final DriveWaker _driveWaker = DriveWaker(log: (t, d) => recorder.note(t, d));
  Timer? _positionTimer;
  late final StallWatch _stalls = StallWatch(onStall: (s) {
    recorder.itemNote('sound_stall', s.item, s.toJson());
    playback.soundStalls = List.of(_stalls.stalls);
  }, onLate: (ms, position, at) {
    // 0.56.5 (D16): the player read mpv's position late (its UI busy); the film's sound went on. Logged from 100 ms so
    // a slow save or rebuild can be found, never shown as a stall.
    final i = engine.state.itemIndex;
    if (ms >= 100 && i != null) {
      recorder.itemNote('player_busy', i, {'ms': ms, 'position': double.parse(position.toStringAsFixed(3)), 'wall': at.toIso8601String()});
    }
  });
  final _alertedIndexes = <int>{};
  KitPoller? _poller;
  StreamSubscription<KitView>? _pollerSub;
  final _kitViews = StreamController<KitView>.broadcast();

  /// The kit's controls (P4) for the show's kit, and what became of the hub confirmations they asked for.
  KitControl? _kitControl;
  final _kitNotices = StreamController<Msg>.broadcast();

  /// Now playing to the kit (P9 step 3): what the player plays, about once a second and at once on a
  /// change; `off` at quit.
  NowPlayingReporter? _nowPlaying;
  final _subs = <StreamSubscription<Object?>>[];

  static final _sep = Platform.pathSeparator;

  static Future<AppServices> create(AppOptions o) async {
    // 0.49.0 (P15, item 14b): a training run keeps everything in its own folder (workspace, logs, the last show, the
    // sheets) and talks to its own mpvs: it never finds or commands a festival run's
    if (o.training) trainingEndpoints = true;
    final dir = o.training ? '${defaultStateDir()}${_sep}training' : defaultStateDir();
    try {
      await Directory('$dir${_sep}logs').create(recursive: true);
    } catch (_) {}
    // 0.32.0 (P11x, ADR-0027): the venue library, before any show file is read (a show names its
    // venue; the venue's settings are read through). --smoke keeps no secret.
    final venueLib = VenueLibrary('$dir${_sep}venues', secrets: o.smoke ? VenueSecrets.memory() : null);
    ShowFile.venueSource = venueLib;
    // 0.49.0 (P15, item 25): the first start finds Inclusia by itself
    var show = const Show(kitAuto: true);
    // 0.49.0 (P15): EcoFrames Laptop Check opens no show
    String? path = o.showPath ?? (o.laptopCheck ? null : _lastShow(dir));
    ShowFileException? problem;
    if (path != null) {
      try {
        show = await ShowFile.load(path);
        path = File(path).absolute.path;
      } on ShowFileException catch (e) {
        problem = e;
        path = null;
      }
    }
    final engine = ShowEngine(
      show: _forRun(show, o),
      showPath: path,
      // The subtitle files in each track's look (P3), in the state folder.
      subtitles: SubtitlePreparer(cacheDir: '$dir${_sep}subs'),
    );
    // The skins (assets/skins) and the workspace as the operator left it (P5); --smoke keeps nothing.
    final skins = await SkinLibrary.load();
    final workspace = await WorkspaceController.load(
        skins: skins,
        store: o.smoke ? MemoryWorkspaceStore() : FileWorkspaceStore('$dir${_sep}workspace.json'),
        // P8: the skins the operator imported, kept in the state folder.
        userSkins: o.smoke ? null : UserSkins('$dir${_sep}skins'),
        systemLocale: windowsLanguage());
    // P7: the mpv next to the app (the festival package) first, then the show file's, then the pinned folders.
    // 0.46.1 (P12r): the package's 16-channel mpv for a show on a card of more than 8 channels (the show's count, or
    // Inclusia's card on Windows' list now)
    var endpoints = const <AudioEndpoint>[];
    if (Platform.isWindows && !o.smoke) {
      try {
        endpoints = await WindowsProbe().audioEndpoints();
      } catch (_) {}
    }
    final mpv = chooseMpv(
        commandLine: o.mpvPath,
        exeDir: File(Platform.resolvedExecutable).parent.path,
        showFile: show.mpvResolved,
        wide: needsMpv16(_forRun(show, o).audio, endpoints));
    final s = AppServices._(o, dir, engine, workspace, mpv, venueLib);
    if (problem != null) s.playback.message = s.strings.showFileProblems(problem);
    // 0.47.0 (P13, a request): the probe mpvs a killed Show Player left running end now (only ours: this
    // user's probe pipes naming an app pid that is gone); the new ones end with this app (ProbeJob).
    if (!o.smoke) {
      unawaited(endStaleProbes().then((ended) {
        if (ended.isNotEmpty) s.recorder.note('stale_probes', {'ended': ended});
      }));
    }
    // P8: the Settings' "Import a skin file" opens the system's Open dialog.
    if (!o.smoke) {
      workspace.pickSkinFile = () async {
        final f = await openFile(acceptedTypeGroups: [XTypeGroup(label: s.strings.skinFiles, extensions: const ['json'])]);
        return f?.path;
      };
    }
    return s;
  }

  /// The show as this run plays it: --rehearsal makes it windowed and silent (all else stays). 0.49.0 (P15, item 14b):
  /// --training also points Inclusia at the pretend one ([sim], null until it answers) with no profile writes, no
  /// names, no laptop encoder and no projector control (player_core's [trainingShow]); the file is never changed.
  static Show _forRun(Show s, AppOptions o, {Uri? sim}) {
    final r = o.rehearsal ? s.forRehearsal() : s;
    return o.training ? trainingShow(r, sim) : r;
  }

  /// [_forRun] with this run's pretend Inclusia.
  Show _thisRun(Show s) => _forRun(s, options, sim: training?.session.base);

  static String? _lastShow(String dir) {
    try {
      final p = File('$dir${_sep}last-show.txt').readAsStringSync().trim();
      return p.isEmpty || !File(p).existsSync() ? null : p;
    } catch (_) {
      return null;
    }
  }

  /// P11b: where the projector's window opens (the displays read now), then mpv's command line.
  Future<MpvLaunchConfig> _launchConfigPlaced() async {
    List<DisplayInfo>? ds;
    if (!options.smoke) {
      try {
        ds = await system.displays();
      } catch (_) {
        ds = null;
      }
    }
    // 0.49.0 (P15, item 26a): the projector display by its EDID name (projector.screen_id), even when Windows
    // renumbered the screens: this run uses its number now, with one calm line; the file keeps both
    if (ds != null) {
      _displays = ds;
      final choice = chooseScreen(number: engine.show.projector.screen, identity: engine.show.projector.screenId, displays: ds);
      if (choice.how == ScreenHow.renumbered && choice.index != null) {
        final show = engine.show;
        engine.loadShowUnbound(show.copyWith(projector: show.projector.copyWith(screen: choice.index)), path: engine.state.showPath);
        recorder.note('projector_screen', {'n': choice.index, 'was': show.projector.screen, 'msg': choice.note});
        _projFindingService?.tellScreen(choice.note!);
      }
      if (choice.how == ScreenHow.missing) recorder.note('projector_screen', {'missing': true, 'msg': choice.warn});
      _projFindingService?.screen = _projectorScreenId();
    }
    final placement = placeProjector(engine.show.projector, ds);
    engine.setProjectorPlacement(placement);
    if (placement.note != null) recorder.note('projector_window', {'one_screen': true, 'msg': placement.note});
    return _launchConfig(oneScreen: placement.oneScreen);
  }

  MpvLaunchConfig _launchConfig({bool oneScreen = false}) {
    final show = engine.show;
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp = '${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}${two(now.second)}';
    return MpvLaunchConfig(
      ipcPath: defaultIpcPath(),
      logFile: '$stateDir${_sep}logs${_sep}mpv-$stamp.log',
      projector: show.projector,
      audio: show.audio,
      leadMs: engine.state.lead.leadMs,
      extraArgs: options.rehearsal ? const ['--geometry=640x360+40+40'] : const [],
      oneScreen: oneScreen,
      pcmTap: _pcmTapName,
    );
  }

  /// The show's timed starts and its day's log: items already started today (the log says so)
  /// are not missed starts.
  void _openDay(Show show, String? path) {
    scheduler.setShow(show);
    log.open(scheduler.view.day ?? AthensTime(clocks.nowUtc()).showDay);
    logLines.reset(ShowLog.read(log.path!));
    final lines = ShowLog.read(log.path!);
    final started = ShowLog.startedIds(lines, path);
    // 0.57.0 (F): a "Reset after rehearsal" today: the rehearsal's starts before it do not count, its passed times stay missed
    final resetAt = ShowLog.rehearsalResetAt(lines, path);
    if (started.isNotEmpty || resetAt != null) scheduler.setShow(show, started: started, resetAt: resetAt);
  }

  /// Finds or starts mpv and starts reading the kit (not in --smoke).
  Future<void> start() async {
    _startupResume = _resumePoint();
    recorder.attach(events: engine.events, notes: scheduler.notes, kit: _kitViews.stream);
    recorder.appStart(version: showPlayerVersion, rehearsal: options.rehearsal);
    recorder.note('mpv', mpv.toJson());
    engine.loadShowUnbound(await _withHub(engine.show), path: engine.state.showPath);
    if (engine.state.showPath != null) {
      recorder.showOpened(engine.show, path: engine.state.showPath, day: scheduler.view.day);
    }
    // Cues (P4): the runner follows the engine (the show it plays, starts, positions, ends) and the clock.
    _subs.add(engine.events.listen(cues.onEvent));
    _subs.add(prompts.views.listen((v) => playback.prompts = v));
    _cueTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      cues.tick();
      // P11c: the intermission's countdown, the next part armed behind its slide, its end.
      unawaited(engine.tick());
      // 0.21.0: the automatic announcements (the show file's switches; all off by default).
      unawaited(autoAnnouncer.tick(engine.show.announcements));
    });
    _subs.add(engine.states.listen((s) {
      cues
        ..setShow(s.show)
        ..onState(s);
      _slideMaybe();
      _thumbsMaybe(s);
      _poller?.filmPlaying = s.filmPlaying;
      kit.filmPlaying = s.filmPlaying; // 0.47.0 (P13): "silent N s" only while a film plays
      _nowPlaying?.poke(); // a change goes to the kit at once (P9)
      // 0.38.0 (P12e): a film in show mode pauses the background film checks
      filmChecks.pauseIfNeeded();
      // 0.37.0 (P12d): a film on the projector, or show mode, stops a DCP's conversion (Convert again resumes)
      if (s.output == Output.film || showMode.on) dcp.stopAll(s.output == Output.film ? 'film' : 'show_mode');
      // 0.36.0 (P12c): a pause, a seek, another film: a new film clock reading, then the report again
      if (_clockKey != '${s.itemIndex}|${s.paused}|${s.output.name}|${s.armedIndex}') {
        _clockKey = '${s.itemIndex}|${s.paused}|${s.output.name}|${s.armedIndex}';
        unawaited(_sampleClock().then((_) => _nowPlaying?.poke()));
        // 0.45.0 (P12n): a film cued or armed: the venue's projector input (PJLink) if the projector shows another
        _preroll();
      }
      // The confidence monitor turns itself off when mpv drops frames while it runs.
      if (s.output == Output.film) monitor.filmDrops((s.media.frameDrops ?? 0) + (s.media.decoderDrops ?? 0));
    }));
    _subs.add(monitor.views.listen((v) {
      if (!v.on && v.offMsg != null) recorder.note('monitor_off', {'reason': v.offReason, 'msg': v.offMsg});
    }));
    // P11h: the laptop's music fades out by itself when a film starts or a timed start arms (the
    // hall's music fades in the engine before the film loads).
    var musicBefore = engine.state;
    _subs.add(engine.states.listen((s) {
      if (_preview.view != null && laptopMusicMustFade(musicBefore, s)) unawaited(_preview.stop(how: s.armed ? 'armed' : 'film'));
      musicBefore = s;
    }));
    _subs.add(scheduler.views.listen(_onSchedule));
    _subs.add(scheduler.views.listen((_) => _preroll()));
    _subs.add(scheduler.views.listen((_) => _slideMaybe()));
    _startKit();
    _locate();
    _startTraining();
    _startProjector();
    // 0.34.0 (P12a): the venue's lights, and the scene that was on before a crash, again.
    await _lightsForShow();
    unawaited(_lightsResume());
    await _soundForShow();
    // 0.36.0 (P12c): captions on phones (the lists between films) and the film clock for their timeline.
    if (!options.smoke) {
      captions.start();
      _clockTimer2 = Timer.periodic(const Duration(milliseconds: 500), (_) => unawaited(_sampleClock()));
    }
    // P8: the show's own layout (unless the operator chose one during it), and OSC in.
    workspace.showOpened(engine.state.showPath, engine.show.layout);
    // 0.38.0 (P12e): the show's films checked in the background
    if (!options.smoke) filmChecks.enqueue(engine.show.items, engine.show.resolve);
    _subs.add(engine.states.listen(remote.onState));
    _remoteSettings = '${workspace.state.remoteMode.json}|${workspace.state.remotePort}|${workspace.state.remoteAllow.join(',')}';
    workspace.addListener(_onWorkspaceForRemote);
    workspace.addListener(_onWorkspaceForLevel);
    workspace.addListener(_onWorkspaceForTests);
    await _startRemote();
    // P11k: mpv knows which app started it; another version's or folder's mpv is not simply taken over.
    final sup = MpvSupervisor(
        mpvPath: mpv.path, stateDir: stateDir, owner: 'show-player $showPlayerVersion ${File(Platform.resolvedExecutable).parent.path}');
    supervisor = sup;
    // Before the engine forgets it: where the film was when mpv was lost (for crash resume).
    _subs.add(sup.statusStream.listen((s) {
      final st = engine.state;
      if (s.health == EngineHealth.lost && st.output == Output.film && st.started && st.itemIndex != null) {
        recorder.itemNote('engine_lost', st.itemIndex!, {'position': st.position});
      }
      // 0.46.0 (P12q): the film mpv was lost with, for Inclusia's card coming back (an Inclusia restart)
      if (s.health == EngineHealth.lost) _hubWatch.engineLost(st, clocks.nowUtc());
    }));
    sup.beforeRestart = _configAfterLoss;
    _subs.add(sup.statusStream.listen(engine.setEngineStatus));
    sup.onConnected = (ipc, reattached) async {
      if (reattached) await _adoptShowOf(ipc);
      // A new mpv (at start, or after one was lost): offer the film the log says was running. The
      // point is read before the new mpv shows its holding picture, which the log records as
      // `holding` ("nothing runs any more"); at start, before this run's own app_start and show_open
      // lines (P8: the soak test found that 0.8.0 never offered it).
      final point = reattached ? null : (_startupResume ?? _resumePoint());
      _startupResume = null;
      try {
        await engine.bind(ipc, reattached: reattached);
        _bindFailures = 0;
      } catch (e) {
        // Taking over mpv failed (a command timed out on a busy PC): an alarm, and the connection
        // closed so the supervisor connects again (mpv still runs); at most three times in a row.
        // P8: the soak found a restarted 0.8.0 that stopped here and never ran its timed starts.
        _bindFailures++;
        engine.reportAlarm(Msg('app.takeover_failed', 'Taking over mpv failed: $e${_bindFailures < 3 ? '; trying again' : ''}',
            {'error': '$e', 'again': _bindFailures < 3}));
        recorder.note('takeover_failed', {'error': '$e', 'try': _bindFailures});
        if (_bindFailures < 3) await ipc.close();
        return;
      }
      if (point != null) _offerResume(point);
      // 0.20.0 (Settings > You and this laptop): the confidence monitor on when the player starts, once a run.
      if (!_monitorStartDone) {
        _monitorStartDone = true;
        if (workspace.state.monitorAtStart && !options.smoke && !monitor.view.on) unawaited(_monitorAtStart());
      }
    };
    _subs.add(engine.events.listen((e) {
      if (e.type == ShowEvent.started) playback.resumeOffer = null;
      // 0.57.7: an item started by itself after the one before ended: the gap, Inclusia's USB, the names
      final rt = _runTransitions.onEvent(e, DateTime.now(),
          usb: () => kit.view.online ? kit.view.hub?.usb.state : 'offline',
          names: _runNames,
          title: (i) => i < engine.show.items.length ? engine.show.items[i].displayTitle : null);
      if (rt != null) log.write('run_transition', rt);
      // 0.33.0 (P11y): a pre-show template's entry asks the operator or speaks when it begins.
      if (e.type == ShowEvent.intermission) _preShowEntryBegins(e);
      // 0.34.0 (P12a): the show's events set the house lights (when the venue says so).
      _lightsOnEvent(e);
      // 0.35.0 (P12b): and the sound processor's input and mute (never its level; BLACKOUT never mutes it).
      final sc = lightsSceneFor(e, engine.show.items);
      if (sc != null) unawaited(sound.scene(sc));
      edits.add(e, engine.show);
      // 0.36.0 (P12c): PLAY NOW tells the phones' film clock at once (its own reason)
      if (e.type == ShowEvent.playNow) _nowPlaying?.mark('play_now');
      // 0.21.0: the last film's end (the automatic "thank you").
      autoAnnouncer.onEvent(e, engine.show);
    }));
    // 0.21.0: the Announcements panel follows the kit (the speaker's channel) and the workspace.
    _subs.add(_kitViews.stream.listen((_) => announcements.changed()));
    // P11o: the broadcast names between films follow the player and the kit.
    _subs.add(engine.states.listen((_) => _namesTick()));
    // 0.56.0: spoken subtitles made by the laptop: a pass when the show or its versions change, the laptop voice stopped
    // while a film is loaded; a version made ready changes the names Inclusia gets between films
    if (!options.smoke && !options.training) {
      // 0.57.1 (I): the channel idents follow the engine's show; their files are made between films
      _subs.add(engine.states.listen(_identsOnState));
      _subs.add(engine.states.listen(spoken.onState));
      spoken.addListener(_namesTick);
    }
    // 0.33.0 (P11y): a pre-show expansion refused while its film was loaded is tried again after it.
    _subs.add(engine.states.listen((s) {
      if (_preShowPending && !s.locked && s.intermission == null && !_expanding) unawaited(_expandPreShows());
    }));
    _subs.add(_kitViews.stream.listen(_namesTick));
    // 0.49.0 (P15, a request 5): the film's clock against the wall clock on every position tick
    _subs.add(engine.states.listen((s) {
      _stalls.tick(playing: s.filmPlaying && !s.blackout, item: s.itemIndex, position: s.position, at: DateTime.now());
      if (playback.soundStalls.isNotEmpty && _stalls.stalls.isEmpty) playback.soundStalls = const [];
    }));
    // The film's position into the log every 5 s while it plays: the crash-resume point.
    _diskTimer = Timer.periodic(const Duration(seconds: 2), (_) => _diskTick());
    _positionTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      final st = engine.state;
      if (st.filmPlaying && st.itemIndex != null) recorder.itemNote('position', st.itemIndex!, {'position': st.position});
    });
    // The holding slide before mpv starts, so its first holding picture is the slide.
    try {
      await _updateSlide().timeout(const Duration(seconds: 5));
    } catch (_) {}
    // Whatever becomes of mpv, the timed starts, the clock and the checks run (P8).
    try {
      // 0.49.0 (P15): EcoFrames Laptop Check plays nothing (no mpv on the projector)
      if (!options.laptopCheck) await sup.start(await _launchConfigPlaced());
    } catch (e) {
      engine.reportAlarm(Msg('app.takeover_failed', 'Taking over mpv failed: $e', {'error': '$e', 'again': false}));
      recorder.note('takeover_failed', {'error': '$e'});
    }
    scheduler.start();
    _startMeters();
    // P11b: --source N opens that item in the source viewer.
    final si = options.sourceItem;
    if (si != null) unawaited(source.openItem(si));
    unawaited(() async {
      await _checkClock();
      await _liveFromSureVersions();
      await _expandPreShows();
      await checks.run();
    }());
    _clockTimer = Timer.periodic(const Duration(minutes: 30), (_) => _checkClock());
    // 0.57.3 (Q4): never in --smoke or the Laptop Check
    if (!options.smoke && !options.laptopCheck) _driveTimer = Timer.periodic(const Duration(minutes: 2), (_) => unawaited(_driveTick()));
    _soundWatchStart();
  }

  /// The film today's log says was running (the design notes of the player "Crash resume"): less than 30 min
  /// ago, in the show open now.
  ResumePoint? _resumePoint() {
    final p = log.path;
    if (p == null) return null;
    return ResumePoint.fromLog(ShowLog.read(p), show: engine.show, showPath: engine.state.showPath, now: clocks.nowUtc());
  }

  /// The point read when the app started, before its own lines (for its first mpv).
  ResumePoint? _startupResume;

  /// Takeovers of mpv that failed in a row (P8).
  int _bindFailures = 0;

  /// The resume offer, when nothing is loaded now.
  void _offerResume(ResumePoint point) {
    if (engine.state.locked) return;
    playback.resumeOffer = point;
    recorder.itemNote('resume_offer', point.index, {'position': point.position, 'logged': point.at.toIso8601String()});
  }

  /// With `audio.device` empty: the hub's card found by its USB ID (show.ps1's way), so mpv plays
  /// to it and not to the Windows default device. Unchanged when it is not found (the checks say
  /// why, and the audio check raises an alarm).
  Future<Show> _withHub(Show s) async {
    if (s.audio.output == AudioOutput.laptop) return _withLaptop(s);
    // 0.49.0 (P15, item 33): a multichannel sound card, found by its id, else its name
    if (s.audio.fileOutput == AudioOutput.card) return _withCard(s);
    // 0.43.0 (P12l): an automatic or hall-only output is chosen now (Inclusia's card, else the hall device)
    if (s.audio.fileOutput == AudioOutput.auto || s.audio.fileOutput == AudioOutput.hall) return _withSound(s);
    if (s.audio.output != AudioOutput.hub || s.audio.device != null || options.smoke) return s;
    try {
      final h = findHubCard(await system.audioEndpoints(), s.audio.channels);
      final e = h.endpoint;
      if (e == null) return s;
      return s.copyWith(audio: AudioConfig(output: s.audio.output, device: e.id, channels: s.audio.channels, extra: s.audio.extra));
    } catch (_) {
      return s;
    }
  }

  /// 0.42.1: a rehearsal's laptop output (`audio.output` "laptop"): its mpv id found at each start by its name
  /// (`audio.laptop_output`), else a headphone output, else the speakers; never Inclusia's card and never
  /// Windows' default output (none found: no device, so mpv plays nowhere).
  Future<Show> _withLaptop(Show s) async {
    if (options.smoke) return s;
    AudioEndpoint? e;
    try {
      final eps = await system.audioEndpoints();
      final dev = s.audio.device?.toLowerCase();
      e = (dev == null ? null : laptopOutputChoices(eps).where((o) => o.id.toLowerCase() == dev).firstOrNull) ??
          sourceSoundDevice(eps, preferred: s.audio.laptopOutput);
    } catch (_) {
      e = null;
    }
    return s.copyWith(audio: AudioConfig(output: AudioOutput.laptop, device: e?.id, channels: s.audio.channels, extra: s.audio.extra));
  }

  // ---- 0.49.0 (P15, item 33): any multichannel sound card -----------------------------------------------------------

  /// `audio.output` "card": the card's mpv id found now (by its id, else its Windows name: another USB port gives it
  /// another id); not found, or Inclusia's card: no device (mpv plays nowhere, never Windows' default output; the
  /// pre-show check says why). The show file keeps its own card (the id found is the app's).
  Future<Show> _withCard(Show s) async {
    if (options.smoke) return s;
    final c = s.audio.card;
    if (c == null) return s.copyWith(audio: s.audio.chosen(output: AudioOutput.card));
    try {
      final f = findCard(await system.audioEndpoints(), c, usbChannels: s.audio.channels, layout: usbLayoutOf(s));
      final ok = f.endpoint != null && f.state != CardState.inclusia;
      return s.copyWith(audio: s.audio.chosen(output: AudioOutput.card, device: ok ? f.endpoint!.id : null, deviceName: c.name));
    } catch (_) {
      return s;
    }
  }

  /// The show's card looked at every 2 s (one registry key while its id is known): unplugged twice in a row = one
  /// alarm and a note (the picture goes on; no other output is taken: the venue's wiring is the card's); back = mpv's
  /// sound opens on it again. A card not found at the start is looked for between films.
  final _cardWatch = CardWatch();
  bool _cardBusy = false;
  int _cardTicks = 0;

  Future<void> _cardTick() async {
    if (_cardBusy || options.smoke || options.rehearsal) return;
    final a = engine.show.audio;
    final c = a.card;
    if (!a.isCard || c == null) {
      if (_cardWatch.lost && (engine.state.soundNote?.code.startsWith('card.') ?? false)) engine.setSoundNote(null);
      _cardWatch.reset();
      return;
    }
    _cardBusy = true;
    try {
      _cardTicks++;
      if (a.device == null) {
        // not found at the start: looked for every 10 s, taken between films (mpv starts again on it)
        if (_cardTicks % 5 != 0 || !soundSwitchAllowed(engine.state)) return;
        final f = findCard(await system.audioEndpoints(), c, usbChannels: a.channels, layout: usbLayoutOf(engine.show));
        if (f.endpoint == null || f.state == CardState.inclusia) return;
        await _applySound(a.chosen(output: AudioOutput.card, device: f.endpoint!.id, deviceName: c.name));
        return;
      }
      final step = _cardWatch.look(await _endpointActive(a.device!));
      final st = engine.state;
      switch (step) {
        case CardWatchStep.lost:
          final at = st.output == Output.film ? st.timecode : null;
          engine.reportAlarm(cardLostMsg(c.name, at: at));
          engine.setSoundNote(cardAwayNote(c.name));
          recorder.note('sound_card', {'lost': c.name, 'device': a.device, 'at': ?at, 'item': ?st.itemIndex});
        case CardWatchStep.back:
          if (engine.state.soundNote?.code.startsWith('card.') ?? false) engine.setSoundNote(null);
          recorder.note('sound_card', {'back': c.name, 'device': a.device, 'msg': cardBackMsg(c.name).en});
          try {
            await engine.reopenSound(a);
          } catch (e) {
            recorder.note('sound_card', {'reopen_error': '$e'});
          }
        case null:
          break;
      }
    } catch (e) {
      recorder.note('sound_card', {'error': '$e'});
    } finally {
      _cardBusy = false;
    }
  }

  /// Settings > Sound: Windows' outputs with their outputs and formats, and mpv's list of the ids it opens.
  @override
  Future<List<SoundCard>> soundCards() async {
    if (options.smoke) return const [];
    final eps = await system.audioEndpoints();
    List<MpvAudioDevice>? listed;
    try {
      // mpv.com prints to a pipe (mpv.exe is a window program); it only lists, it opens nothing
      final p = mpv.path;
      final com = p.toLowerCase().endsWith('.exe') ? '${p.substring(0, p.length - 4)}.com' : p;
      final exe = File(com).existsSync() ? com : p;
      final r = await Process.run(exe, const ['--no-config', '--audio-device=help']).timeout(const Duration(seconds: 5));
      listed = parseMpvAudioDevices('${r.stdout}');
      if (listed.isEmpty) listed = null;
    } catch (_) {
      listed = null;
    }
    return soundCardsOf(eps, mpv: listed);
  }

  /// The routing view's test tone: output [output] of the show's card names itself (its number in beeps, then a
  /// 1 kHz tone, looped) until [stopCardTone]; refused in a film, an intermission, show mode or the Show layout.
  @override
  Future<Msg?> playCardTone(int output) async {
    final a = engine.show.audio;
    final c = a.card;
    if (!a.isCard || c == null || output < 1 || output > c.channels) {
      return const Msg('engine.card_tone_no_card', 'The show does not play to a multichannel sound card: no output to test.');
    }
    final ws = workspace.state;
    if (ws.showMode || ws.active == NamedLayout.show) {
      return const Msg('card.tone_show', 'Not in the Show layout or show mode: the test tone waits for a quiet moment (Setup or Rehearsal).');
    }
    try {
      _refuseTest();
      final dir = Directory('$stateDir${_sep}soundcheck');
      final path = '${dir.path}$_sep${soundCheckPrefix}card-out$output.wav';
      if (!File(path).existsSync()) {
        await dir.create(recursive: true);
        await writeBytesAtomic(path, cardToneWav(output));
      }
      await engine.showTest(TestSignal(audio: path, osd: strings.sc.toneOsd(output, c.speakerOf(output)), cardOutput: output));
      recorder.note('sound_card', {'tone': output, 'name': c.name});
      return null;
    } on EngineRefused catch (e) {
      return e.msg;
    }
  }

  @override
  Future<void> stopCardTone() async {
    if (engine.state.test?.cardOutput != null) await engine.endTest();
  }

  // ---- 0.43.0 (P12l): the sound output the app chooses (the design notes of the player "Version 0.43.0 (P12l)") -------------

  /// `audio.output` "auto" or "hall": the output now ([chooseSoundOutput]); unchanged in --smoke (mpv then plays
  /// nowhere) and when Windows' outputs cannot be read.
  Future<Show> _withSound(Show s) async {
    if (options.smoke) return s;
    try {
      final a = chooseSoundOutput(s.audio, await system.audioEndpoints());
      _soundLog(null, a, 'chosen');
      return s.copyWith(audio: a);
    } catch (_) {
      return s;
    }
  }

  Timer? _soundTimer;
  bool _soundBusy = false;
  int _soundTicks = 0;

  /// The new choice seen at the last looks, and how many looks in a row saw it.
  AudioConfig? _soundSeen;
  int _soundSeenCount = 0;

  /// A choice that waits for the film to end (applied before the next film loads, or at black).
  AudioConfig? _soundPending;

  /// Looks in a row that found the film's Inclusia card gone.
  int _hubGoneCount = 0;

  /// The film's sound was moved to the hall output (its note stays until the film is over).
  bool _soundMoved = false;

  /// The show chooses its output itself (not in a rehearsal or --smoke, which play nowhere).
  bool get _soundChooses =>
      !options.smoke &&
      !options.rehearsal &&
      (engine.show.audio.fileOutput == AudioOutput.auto || engine.show.audio.fileOutput == AudioOutput.hall);

  void _soundWatchStart() {
    engine.beforeFilmLoad = _soundBeforeFilm;
    // 0.57.3 (Q2)
    engine.beforeFilmPicture = _beforeFilmPicture;
    // 0.57.4 (T): the holding picture's idents wait for the next film's names (show mode's rule 3)
    engine.holdingIdentsMayPlay = () =>
        !(kit.view.configured && kit.view.online && kit.view.hub != null && !kitProfileHandsOff(engine.show, rehearsal: options.rehearsal));
    engine.beforeFilmStart = _prepareInclusia;
    // 0.51.0 (P17, rules 1.11): every film at the festival's level (its off switch per film)
    engine.filmLevel = (item) => filmLevelOf(item, trackRules);
    _soundTimer ??= Timer.periodic(const Duration(seconds: 2), (_) => unawaited(_soundTicks2()));
  }

  Future<void> _soundTicks2() async {
    await _hubTick();
    await _soundTick();
    // 0.49.0 (P15, item 33)
    await _cardTick();
  }

  // ---- 0.46.0 (P12q): Inclusia restarts (the design notes of the player "Version 0.46.0 (P12q)") ---------------------------

  /// Inclusia's card gone and back (an Inclusia restart): mpv's sound opened again, the film resumed or offered.
  final _hubWatch = HubRestartWatch();
  bool _hubBusy = false;
  int _hubTicks = 0;

  /// Every 2 s while the show plays to Inclusia's card: during a film one registry key while the card is there (as
  /// [_soundTick]), else Windows' outputs (every 10 s while nothing is missing and no device is known).
  Future<void> _hubTick() async {
    if (_hubBusy || options.smoke || options.rehearsal) return;
    final cur = engine.show.audio;
    if (cur.output != AudioOutput.hub && _hubWatch.phase == HubRestartPhase.idle) return;
    _hubBusy = true;
    try {
      _hubTicks++;
      if (_hubWatch.phase == HubRestartPhase.idle && cur.output == AudioOutput.hub) {
        if (cur.device != null) {
          if (await _endpointActive(cur.device!) && _hubWatch.film == null) return;
        } else if (_hubTicks % 5 != 0) {
          return;
        }
      }
      final sup = supervisor;
      final steps = _hubWatch.look(await system.audioEndpoints(),
          audio: engine.show.audio,
          st: engine.state,
          mpvReady: sup != null && sup.status.health == EngineHealth.ready && sup.ipc != null,
          mpvAudio: sup?.config?.audio,
          now: clocks.nowUtc(),
          // 0.46.1 (P12r): after the reopen under a film, whether mpv really has an output again
          mpvSound: _hubWatch.checksSound ? await engine.soundNow() : null);
      for (final step in steps) {
        await _hubStep(step);
      }
    } catch (e) {
      recorder.note('hub_restart', {'error': '$e'});
    } finally {
      _hubBusy = false;
    }
  }

  Future<void> _hubStep(HubRestartStep step) async {
    switch (step) {
      case HubRestartBanner(:final msg):
        // (only the watch's own banner goes: the automatic show's notes stay)
        if (msg != null) {
          engine.setSoundNote(msg);
        } else if (engine.state.soundNote?.code.startsWith('hub_restart.') ?? false) {
          engine.setSoundNote(null);
        }
      case HubRestartLog(:final what, :final data):
        recorder.note(what, data);
      case HubRestartMpv(:final audio):
        final before = engine.show.audio;
        // (only a new device id: the card under another Windows id after the restart)
        if (!sameSoundOutput(before, audio)) await engine.applyEdit(engine.show.copyWith(audio: audio));
        final sup = supervisor;
        if (sup != null) await engine.changeOutputs(() async => sup.restartWith(await _launchConfigPlaced()));
        _soundLog(before, audio, 'Inclusia back: mpv started on it');
        _laptopEncoderRestart();
        unawaited(checks.run());
      case HubRestartReopen(:final audio):
        final before = engine.show.audio;
        await engine.reopenSound(audio);
        _soundLog(before, audio, 'Inclusia back: the film goes on');
        _laptopEncoderRestart();
        unawaited(_tapChanged());
      case HubRestartReinit():
        // 0.46.1 (P12r): ao-reload left mpv without an output: the film's audio selected again
        await engine.reinitSound();
      case HubRestartMpvAgain(:final audio):
        // 0.46.1 (P12r): still no output: the film stops to black, mpv starts again on the card (the watch resumes
        // the film 5 s back or offers it)
        final before = engine.show.audio;
        final sup = supervisor;
        if (sup != null) await engine.restartForSound(() async => sup.restartWith(await _launchConfigPlaced()));
        _soundLog(before, audio, 'Inclusia back: no sound from mpv, mpv started again on it');
        _laptopEncoderRestart();
      case HubRestartResume(:final film, :final position, :final fadeInS):
        // by its id: the playlist may have been edited meanwhile
        final index = engine.show.items.indexWhere((it) => it.id == film.id);
        if (index < 0) return;
        await engine.resumePlaying(index, position, fadeInS: fadeInS);
        playback.resumeOffer = null;
        recorder.itemNote('resume', index, {'position': position, 'how': 'hub_restart'});
      case HubRestartOffer(:final film, :final position, :final why):
        final index = engine.show.items.indexWhere((it) => it.id == film.id);
        if (index < 0) return;
        playback.resumeOffer = ResumePoint(index: index, id: film.id, title: film.title, position: position, at: clocks.nowUtc());
        engine.reportAlarm(Msg('hub_restart.offered',
            "Inclusia's card is back; ${film.title} did not go on by itself (${why.en}): R loads it there (paused, BLACKOUT on), Esc: no", {'title': film.title, 'why': why.toJson()}));
    }
  }

  /// [MpvSupervisor.beforeRestart]: a show playing to Inclusia's card while that card is away starts its new mpv
  /// without sound (`--ao=null`): never a device that is not there, never Windows' default output. The watch starts
  /// it again on the card when the card is back.
  Future<MpvLaunchConfig> _configAfterLoss(MpvLaunchConfig old) async {
    final a = old.audio;
    if (a.output != AudioOutput.hub || options.smoke) return old;
    final eps = await system.audioEndpoints();
    if (hubCardNow(a, eps) != null) return old;
    recorder.note('hub_restart', {'mpv': 'started without sound: Inclusia\'s card is away', 'device': a.device});
    return MpvLaunchConfig(
      ipcPath: old.ipcPath,
      logFile: old.logFile,
      projector: old.projector,
      audio: AudioConfig(output: AudioOutput.none, channels: a.channels, extra: a.extra),
      leadMs: old.leadMs,
      extraArgs: old.extraArgs,
      oneScreen: old.oneScreen,
    );
  }

  /// Every 2 s: between films a full look at Windows' outputs (a new choice seen twice in a row is applied: mpv
  /// restarts on it at black or the holding picture, else it waits for the next film); in a film only whether the
  /// film's Inclusia card is still there (one registry key; gone twice in a row: the film moves to the hall), and
  /// a full look every 10 s for the note.
  Future<void> _soundTick() async {
    if (_soundBusy) return;
    // 0.46.0 (P12q): a film lost with Inclusia's card waits for the card (an Inclusia restart), not the hall
    if (_hubWatch.holdsAuto(clocks.nowUtc(), engine.state)) return;
    if (!_soundChooses) {
      _soundPending = _soundSeen = null;
      _soundMoved = false;
      // (0.49.0, item 33: a sound card's own note stays)
      if (!(engine.state.soundNote?.code.startsWith('card.') ?? false)) engine.setSoundNote(null);
      return;
    }
    _soundBusy = true;
    try {
      final st = engine.state;
      final cur = engine.show.audio;
      _soundTicks++;
      if (!st.locked && _soundMoved) {
        _soundMoved = false;
        engine.setSoundNote(null);
      }
      if (st.locked) {
        if (cur.output == AudioOutput.hub && cur.isAuto && cur.device != null) {
          if (!await _endpointActive(cur.device!)) {
            if (++_hubGoneCount >= 2) await _moveToHall();
            return;
          }
          _hubGoneCount = 0;
        }
        if (_soundTicks % 5 != 0) return;
      } else {
        _hubGoneCount = 0;
      }
      final next = chooseSoundOutput(cur, await system.audioEndpoints());
      if (sameSoundOutput(next, cur)) {
        _soundSeen = _soundPending = null;
        _soundSeenCount = 0;
        if (!_soundMoved) engine.setSoundNote(null);
        return;
      }
      // twice in a row: a USB card that comes and goes while Windows sets it up is not followed
      if (_soundSeen != null && sameSoundOutput(_soundSeen!, next)) {
        _soundSeenCount++;
      } else {
        _soundSeen = next;
        _soundSeenCount = 1;
      }
      if (_soundSeenCount < 2) return;
      if (soundSwitchAllowed(engine.state)) {
        await _applySound(next);
      } else {
        _soundPending = next;
        if (!_soundMoved) engine.setSoundNote(soundPendingNote(next));
      }
    } catch (e) {
      recorder.note('sound_output', {'error': '$e'});
    } finally {
      _soundBusy = false;
    }
  }

  /// The Windows output [id] (`wasapi/{guid}`) is plugged in (its DeviceState read from the registry).
  Future<bool> _endpointActive(String id) async {
    final m = RegExp(r'\{[0-9A-Fa-f-]{36}\}').firstMatch(id);
    if (m == null) return true;
    try {
      final v = await system.registry('HKLM\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\MMDevices\\Audio\\Render\\${m[0]}');
      return v != null && v['DeviceState'] == '1';
    } catch (_) {
      return true;
    }
  }

  /// A new choice between films (black or the holding picture): the engine's show, then mpv restarted on it (the
  /// PCM tap for the laptop encoder and the captions comes with it), the checks again.
  Future<void> _applySound(AudioConfig next) async {
    final before = engine.show.audio;
    _soundPending = _soundSeen = null;
    _soundSeenCount = 0;
    await engine.applyEdit(engine.show.copyWith(audio: next));
    final sup = supervisor;
    final cfg = sup?.config;
    if (sup != null && cfg != null && cfg.audio != next) {
      await engine.changeOutputs(() async => sup.restartWith(await _launchConfigPlaced()));
    }
    engine.setSoundNote(null);
    _soundLog(before, next, 'between films');
    _laptopEncoderRestart();
    unawaited(checks.run());
  }

  /// The engine's hook before each film loads: a choice that waited is looked at again (Windows' outputs now) and
  /// applied without restarting mpv when both outputs name a device; else it waits for black. Nothing waiting:
  /// nothing to do (a film loads without the look's ~130 ms).
  Future<void> _soundBeforeFilm() async {
    if (!_soundChooses || _soundPending == null) return;
    final cur = engine.show.audio;
    AudioConfig? next = _soundPending;
    try {
      next = chooseSoundOutput(cur, await system.audioEndpoints());
    } catch (_) {}
    if (next == null || sameSoundOutput(next, cur)) {
      _soundPending = null;
      return;
    }
    bool named(AudioConfig a) => a.device != null && (a.output == AudioOutput.hub || a.isHall);
    if (!named(next) || !named(cur)) {
      _soundPending = next;
      return;
    }
    _soundPending = _soundSeen = null;
    _soundSeenCount = 0;
    _soundMoved = false;
    await engine.switchSoundOutput(next);
    engine.setSoundNote(null);
    _soundLog(cur, next, 'before the film');
    _laptopEncoderRestart();
    unawaited(_tapChanged());
  }

  /// Inclusia's card is gone in a film (an automatic show): the film moves to the hall output now.
  Future<void> _moveToHall() async {
    _hubGoneCount = 0;
    final cur = engine.show.audio;
    final next = chooseSoundOutput(cur, await system.audioEndpoints());
    if (next.output == AudioOutput.hub) return; // another Inclusia card: it waits for the film's end
    final st = engine.state;
    final at = st.timecode;
    _soundMoved = true;
    _soundPending = _soundSeen = null;
    engine.reportAlarm(soundHubLostMsg(at, next));
    engine.setSoundNote(soundMovedNote(at));
    _soundLog(cur, next, 'Inclusia lost in the film', item: st.itemIndex, at: at);
    final problems = await engine.moveSoundToHall(next);
    if (problems.isNotEmpty) recorder.note('sound_output', {'moved_check': [for (final p in problems) p.en]});
    _laptopEncoderRestart();
  }

  /// The show log's line for a choice (the report names where the sound went).
  void _soundLog(AudioConfig? before, AudioConfig a, String why, {int? item, String? at}) {
    recorder.note('sound_output', {
      'why': why,
      'output': a.output.json,
      'device': a.device,
      'name': a.deviceName,
      if (a.isHall) 'layout': a.hallLayout,
      if (a.isHall) 'how': a.hallHow,
      if (a.output == AudioOutput.hub) 'channels': a.channels,
      if (before != null) 'from': {'output': before.output.json, 'name': before.deviceName},
      'item': ?item,
      'at': ?at,
    });
  }

  Future<List<CheckResult>> _runChecks(void Function(Msg) progress) async {
    final st = engine.state;
    _displays = await system.displays();
    // 0.52.1 (P19): which broadcasts that are off this player switched off itself (the rest are the hall's)
    final filmOff = await names.readFilmOff().timeout(const Duration(seconds: 5), onTimeout: () => names.filmOff);
    final pre = PreShowChecks(
      system: system,
      media: MpvMediaProbe(mpvPath: mpv.path),
      hasher: CachedFileHasher(cacheFile: '$stateDir${_sep}checksums.json'),
    );
    final showNow = engine.show;
    final r0 = await pre.run(
      PreShowInput(
        show: engine.show,
        now: clocks.nowUtc(),
        kit: kit.view,
        clock: scheduler.view.clock,
        filmLoaded: st.output == Output.film,
        kitFound: _kitFoundMsg(),
        // 0.49.0 (P15, items 26 and 26b): which projector and how it was found, or how to fix it for this model
        projectorFound: _projFinding?.checkLine,
        projectorFoundWarn: _projFinding?.checkWarn ?? false,
        starts: [for (final t in scheduler.view.starts) t.planned],
        mpv: mpv,
        names: names.results,
        preShows: preShowPlans,
        rehearsal: options.rehearsal,
        filmOff: filmOff,
        // 0.53.1 (P21): the film whose hall row the line out should play now
        hallItemId: names.target,
        filmPlaying: st.filmPlaying,
        // 0.57.3 (Q3): the projector's window and what PJLink answered last
        projectorView: _projectorControl?.view,
        projectorFullScreen: options.laptopCheck ? null : st.projectorFullScreen,
        projectorOneScreen: st.projectorOneScreen,
        blackout: st.blackout,
      ),
      progressMsg: progress,
    );
    // 0.57.3 (Q2): each film's frame rate and length, for the display's rate per film
    for (final e in pre.filmInfos.entries) {
      if (e.key < showNow.items.length) _filmMedia[showNow.items[e.key].id] = e.value;
    }
    // 0.57.3 (Q1): the fixes the player can make itself, as buttons
    final r = withFixActions(r0, prep: checks.laptopPrep != null, projectorFind: _projFinding != null);
    final sum = CheckSummary(r);
    final plan = r.where((x) => x.id == 'power_plan').firstOrNull;
    recorder.note('checks', {
      'fail': sum.fail,
      'warn': sum.warn,
      'pass': sum.pass,
      'info': sum.info,
      'results': [for (final x in r) if (x.status != CheckStatus.pass) x.toJson()],
      // 0.12.0: the power plan whatever its state, for the show report's line.
      if (plan != null)
        'power_plan': {'status': plan.status.name, 'plan': plan.detailMsg.args['plan'], 'guid': plan.detailMsg.args['guid']},
    });
    return r;
  }

  /// 0.12.0: the one fix the player makes itself, at the operator's click: the power plan switched
  /// with powercfg (checks/power_plan.dart); never while a film is loaded. Logged for the report.
  /// 0.49.0 (P15, items 30 and 30b): Prepare this laptop (Windows only); its helper inclusia_laptop.exe next to the
  /// app, the saved old values in the state folder, every change in the show log.
  LaptopPrep? _laptopPrep() {
    final sys = system;
    if (sys is! WindowsProbe || options.smoke) return null;
    final helper = '${File(Platform.resolvedExecutable).parent.path}${_sep}inclusia_laptop.exe';
    return LaptopPrep(WindowsPrepSystem(probe: sys, helperExe: helper, tempDir: '$stateDir${_sep}tmp'),
        restoreFile: '$stateDir${_sep}laptop-restore.json', log: (type, data) => recorder.note(type, data));
  }

  /// The films' frame rates (the refresh check's), the projector's display, a film on screen.
  PrepContext _prepContext() {
    final show = engine.show;
    final fps = <double>{
      for (final it in show.items)
        if (it.fps != null && it.fps! > 0) it.fps!,
    };
    for (final r in checks.results.where((r) => r.id == 'refresh')) {
      for (final f in (r.detailMsg.args['fps'] as List?) ?? const []) {
        final v = double.tryParse('$f');
        if (v != null && v > 0) fps.add(v);
      }
    }
    final n = show.projector.screen;
    final dev = n == null || !show.projector.fullscreen ? null : _displays.where((d) => d.index == n).firstOrNull?.device;
    return PrepContext(filmFps: [...fps], filmPlaying: engine.state.locked, projectorDevice: dev);
  }

  /// 0.57.3 (Q2): the films' frame rates and lengths the checks read (by item id).
  final _filmMedia = <String, MediaInfo>{};

  /// 0.57.3 (Q2): the projector display's rate per film (Windows; none in --smoke and the Laptop Check).
  late final DisplayRateSwitcher? _rates = system is WindowsProbe && !options.smoke && !options.laptopCheck
      ? DisplayRateSwitcher(_WindowsRates(WindowsPrepSystem(probe: system as WindowsProbe, helperExe: '', tempDir: '$stateDir${_sep}tmp')),
          log: (t, d) => recorder.note(t, d), say: engine.setPreparing)
      : null;

  /// 0.57.3 (Q4, Q2): before a film loads: its drive awake (its first MB, at most 8 s), then the display's rate.
  Future<void> _beforeFilmPicture(ShowItem item, int index) async {
    if (!options.smoke) {
      await _driveWaker.ahead(engine.show.resolve(item.film)).timeout(const Duration(seconds: 8), onTimeout: () {});
    }
    await _rateBeforeFilm(item, index);
  }

  /// 0.57.3 (Q4): every 2 min while no film plays (the holding picture, black, a film cued or armed): a block of the next
  /// coming film on each drive; a film playing ends the break.
  Future<void> _driveTick() async {
    final st = engine.state;
    if (st.filmPlaying) {
      _driveWaker.filmPlays();
      return;
    }
    final show = engine.show;
    final from = st.itemIndex ?? st.nextIndex ?? 0;
    final coming = [
      for (var j = from; j < show.items.length; j++)
        if (!show.items[j].isIntermission && show.items[j].film.isNotEmpty) show.resolve(show.items[j].film),
    ];
    await _driveWaker.round(coming, stillQuiet: () => !engine.state.filmPlaying);
  }

  /// 0.57.3 (Q2): before a film loads, the projector display to its rate (display_rate.dart): the show's projector display
  /// in full screen only; a film without a known frame rate (the checks not run yet) keeps the rate.
  Future<void> _rateBeforeFilm(ShowItem item, int index) async {
    final r = _rates;
    if (r == null) return;
    if (_displays.isEmpty) _displays = await system.displays();
    final show = engine.show;
    final n = show.projector.screen;
    final dev = n == null || !show.projector.fullscreen ? null : _displays.where((d) => d.index == n && !d.primary).firstOrNull?.device;
    final out = await r.beforeLoad(show, index,
        device: dev, fpsOf: (it) => it.fps ?? _filmMedia[it.id]?.fps, secondsOf: (it) => _filmMedia[it.id]?.duration);
    if (out.note != null) recorder.note('display_rate_note', {'msg': out.note});
    if (out.outcome == RateOutcome.noMode || out.outcome == RateOutcome.failed) engine.raiseAlarm(out.note!);
  }

  /// The displays as the last check read them (the projector's device name for the refresh rate).
  List<DisplayInfo> _displays = const [];

  // ---- 0.49.0 (P15, items 14b and 12): training mode -------------------------------------------------------

  /// A `--training` run's training (null in a festival run): the pretend Inclusia (tools/api_sim on 127.0.0.1, next to
  /// the app in the package), the five tasks, the sheets in the training state folder's `sheets`.
  late final TrainingController? training = options.training
      ? TrainingController(
          TrainingSession(
            launcher: ApiSimLauncher(exeDir: File(Platform.resolvedExecutable).parent.path),
            onHub: _trainingHub,
            computer: Platform.localHostname,
          ),
          store: TrainingStore('$stateDir${_sep}sheets'),
          openPage: (p) => openInBrowser(Uri.file(p)),
        )
      : null;

  Set<PanelId> _trainingPanels = {};

  /// The pretend Inclusia answers at [base]: the run's show points at it, the kit restarts. Null (one stops for the
  /// next task's): the last address stays until the next answers (the panels show it offline for a moment, never the
  /// card of a laptop without Inclusia).
  void _trainingHub(Uri? base) {
    if (base == null || engine.show.kitUrl == base) {
      if (base != null) _startKit(); // the same port, a new pretend Inclusia: its first view at once
      return;
    }
    engine.loadShowUnbound(trainingShow(engine.show, base), path: engine.state.showPath);
    _startKit();
    recorder.note('training_hub', {'url': base.toString()});
  }

  /// Starts the baseline pretend Inclusia; the trainee's steps during a task: the panels opened, the actions and the
  /// Inclusia requests the show log records.
  void _startTraining() {
    final t = training;
    if (t == null) return;
    _trainingPanels = {for (final p in PanelId.values) if (workspace.state.layout.isVisible(p)) p};
    workspace.addListener(_trainingPanelStep);
    _subs.add(log.lines.listen((l) {
      final w = trainingTextOf(strings);
      switch (l['type']) {
        case 'action':
          final a = PlayerAction.values.where((x) => x.name == l['action']).firstOrNull;
          if (a != null) t.step('action', strings.actionLabel(a));
        case 'kit_request':
          t.step('action', w.kitStep('${l['action']}'));
      }
    }));
    String? said;
    _subs.add(t.session.changes.listen((_) {
      final key = '${t.phase.name}|${t.current?.task}|${t.sheet.done.length}';
      if (key == said) return;
      said = key;
      recorder.note('training', {'phase': t.phase.name, 'task': ?t.current?.task, 'done': t.sheet.done.length});
    }));
    unawaited(t.start());
  }

  void _trainingPanelStep() {
    final t = training;
    if (t == null) return;
    final now = {for (final p in PanelId.values) if (workspace.state.layout.isVisible(p)) p};
    for (final p in now.difference(_trainingPanels)) {
      t.step('panel', trainingTextOf(strings).panelStep(strings.panelName(p)));
    }
    _trainingPanels = now;
  }

  // ---- 0.49.0 (P15, item 25): Inclusia found by itself ------------------------------------------------------

  KitLocator? _locator;
  ListenersPoller? _listenersPoller;
  late final _finding = _KitFinding(this);

  /// The show's Inclusia: found by itself (kit.url auto) or the show's address followed when the same box moves.
  void _locate() {
    // 0.49.0 (P15, item 14b): training never looks for a real Inclusia
    if (options.smoke || options.laptopCheck || options.training) return;
    final loc = _locator ??= KitLocator(
      finder: HubFinder(probe: HttpHubInfoProbe(), sap: SocketSapSource()),
      last: LastHubStore('$stateDir${_sep}inclusia-last.json'),
      onUse: _useFoundHub,
      log: (t, d) => recorder.note(t, d),
      // 0.57.5: not found or offline: searched again (20 s, 30 s, 45 s, then every 60 s; at once on a new network)
      tickEvery: const Duration(seconds: 5),
    )..states.listen((_) => _finding.changed());
    final show = engine.show;
    unawaited(loc.start(auto: show.kitAuto, explicit: show.kitAuto ? null : show.kitUrl));
  }

  /// [h] for this run (the file keeps auto or its own address): the kit restarts on it, one calm line says so.
  void _useFoundHub(FoundHub h, {required bool moved}) {
    if (engine.show.kitUrl == h.url) return;
    engine.loadShowUnbound(engine.show.withKitUrl(h.url), path: engine.state.showPath);
    _startKit();
    _kitNotices.add(moved
        ? Msg('kit.moved', 'Inclusia moved to ${h.address}', {'address': h.address})
        : Msg('kit.found', 'Inclusia at ${h.address} (found by ${_viaEn(h.via)})', {'address': h.address, 'via': h.via.name}));
  }

  static String _viaEn(FoundVia v) => switch (v) {
        FoundVia.last => 'the address of last time',
        FoundVia.show => "the show's address",
        FoundVia.announcements => 'its announcements',
        FoundVia.scan => 'a search of the network',
      };

  /// The pre-show check's line: which Inclusia and how it was found.
  Msg? _kitFoundMsg() {
    final show = engine.show;
    if (options.training) return const Msg('check.kit_found.training', 'training: a pretend Inclusia on this laptop (127.0.0.1)');
    if (show.kitAuto) {
      final c = _locator?.state.current;
      return c == null
          ? const Msg('check.kit_found.none', 'automatic: not found on this network yet')
          : Msg('check.kit_found.auto', 'automatic: ${c.address}, found by ${_viaEn(c.via)}', {'address': c.address, 'via': c.via.name});
    }
    final u = show.kitUrl;
    return u == null ? null : Msg('check.kit_found.show', "the show's address: $u", {'address': '$u'});
  }

  Future<String?> _fixCheck(CheckResult r) async {
    final a = r.fixAction;
    if (a == null) return null;
    if (engine.state.locked) return strings.checkFixNotDuringFilm;
    final to = powerPlanOfAction(a);
    if (to == null) {
      // 0.57.3 (Q1): Prepare this laptop's items and the projector's search, logged as check_fix
      String? err;
      final items = prepItemsOfAction(a);
      if (items != null) {
        err = await _fixPrep(items);
      } else if (a == projectorFindAction && _projFinding != null) {
        await _projFinding!.findNow();
      } else if (a == projectorFullScreenAction) {
        await engine.setProjectorFullScreen(true);
      } else if (a == pjlinkPowerOnAction || a == pjlinkOpenAction || pjlinkInputOfAction(a) != null) {
        final c = _projectorControl;
        final code = pjlinkInputOfAction(a);
        final x = c == null
            ? null
            : a == pjlinkPowerOnAction
                ? await c.powerOn()
                : a == pjlinkOpenAction
                    ? await c.avMute(false)
                    : await c.setInput(code!);
        err = x == null ? 'the projector has no network control here' : (x.ok ? null : x.problem!.en);
      } else {
        err = 'this fix is not available here';
      }
      recorder.note('check_fix', {'id': r.id, 'action': a, 'ok': err == null, 'why': ?err});
      return err;
    }
    final before = await system.powerPlans();
    final err = await setActivePowerPlan(to);
    recorder.note('power_plan_set', {
      'from': before?.active,
      'to': to,
      'to_name': PowerPlanIds.nameOf(to),
      'error': ?err,
    });
    return err;
  }


  /// 0.57.3 (Q1): Prepare this laptop's no-admin [items] (ids), as its Fix selected does them: the old values saved for
  /// Restore my laptop, each change logged; an item already right is no change. Null when done, else why not.
  Future<String?> _fixPrep(List<String> items) async {
    final prep = checks.laptopPrep;
    if (prep == null) return 'Prepare this laptop works on Windows only';
    final all = await prep.plan(_prepContext());
    for (final i in all) {
      i.ticked = items.contains(i.id) && i.kind == PrepKind.noAdmin;
    }
    if (!all.any((i) => i.ticked)) return null;
    final out = await prep.fix(all);
    return out.failed.isEmpty ? null : [for (final e in out.failed.entries) '${e.key}: ${e.value}'].join('; ');
  }

  /// The laptop's clock against time servers (warn only; the player never sets the clock).
  Future<void> _checkClock() async {
    final st = await SntpClient(clocks: clocks).check();
    scheduler.setClock(st);
    recorder.clock(st);
  }

  /// A new missed start: select it, so Space starts it (unless a film is loaded).
  void _onSchedule(ScheduleView v) {
    for (final a in v.alerts) {
      if (a.missed && _alertedIndexes.add(a.index) && !engine.state.locked) engine.select(a.index);
    }
    if (v.alerts.isEmpty) _alertedIndexes.clear();
  }

  /// After a restart of the app: the show mpv was playing from, when it is not the one opened.
  Future<void> _adoptShowOf(MpvIpc ipc) async {
    Object? p;
    try {
      p = await ipc.tryGet('user-data/ecoframes/show');
    } on MpvError {
      p = null; // an mpv that was never given a show
    }
    if (p is! String || p.isEmpty || p == engine.state.showPath || !File(p).existsSync()) return;
    try {
      final show = await ShowFile.load(p);
      engine.loadShowUnbound(await _withHub(_thisRun(show)), path: p);
      _openDay(engine.show, p);
      recorder.showOpened(engine.show, path: p, day: scheduler.view.day);
      _startKit();
      _startProjector();
      workspace.showOpened(p, engine.show.layout);
      if (!options.smoke) filmChecks.enqueue(engine.show.items, engine.show.resolve);
      unawaited(_startRemote());
    } on ShowFileException catch (e) {
      playback.message = strings.showFileProblems(e);
    }
  }

  void _startKit() {
    final oldNp = _nowPlaying;
    _nowPlaying = null;
    if (oldNp != null) unawaited(oldNp.stop().whenComplete(oldNp.client.close));
    unawaited(_pollerSub?.cancel());
    final old = _poller;
    _poller = null;
    if (old != null) unawaited(old.stop());
    _captionsClient?.close();
    _captionsClient = null;
    final oldControl = _kitControl;
    _kitControl = null;
    if (oldControl != null) {
      oldControl.client.close();
      unawaited(oldControl.dispose());
    }
    final url = engine.show.kitUrl;
    if (url == null || options.smoke) {
      _kitViews.add(KitView.notConfigured);
      engine.setHubPresentationMs(null);
      _laptopEncoderRestart();
      return;
    }
    // The kit's controls (P4): every step into the show log.
    final control = KitControl(KitClient(url, timeout: const Duration(seconds: 3)), log: log.write);
    _kitControl = control;
    // 0.36.0 (P12c): the caption uploads' own client (a chunk is 11 KB)
    _captionsClient = KitClient(url, timeout: const Duration(seconds: 5));
    control.notices.listen(_kitNotices.add);
    // The event stream (every 200 ms, with the meters), polling when the hub refuses it (P3).
    final p = KitPoller(KitClient(url), useEvents: true)..showFileT = engine.show.sync.presentationMs;
    _poller = p;
    _pollerSub = p.views.listen((v) {
      _kitViews.add(v);
      // 0.49.0 (P15, item 25): offline (the poller's 30 s rule): the same box searched for elsewhere
      unawaited(_locator?.onOnline(v.online));
      control.onView(v);
      if (v.venue != null && v.venue != _venue) {
        _venue = v.venue;
        _slideMaybe();
      }
      engine.setHubPresentationMs(v.online ? v.presentationMs : null);
    });
    p.start();
    // 0.49.0 (P15, spec item 6): the listener reports every 7 s while the Inclusia panel is open or a film plays.
    _listenersPoller?.stop();
    kit.listeners = null;
    final lp = _listenersPoller = ListenersPoller(
      read: () => readListeners(KitClient(url, timeout: const Duration(seconds: 2))),
      wanted: () =>
          (_poller?.view.online ?? false) &&
          (engine.state.filmPlaying || workspace.state.layout.isVisible(PanelId.kit)),
    );
    lp.views.listen((v) => kit.listeners = v);
    lp.start();
    // Now playing (control-api.md "Now playing"): its own client, nothing while the kit is offline.
    final np = NowPlayingReporter(
      client: KitClient(url, timeout: const Duration(seconds: 2)),
      current: () => NowPlayingReport.of(engine.state, schedule: scheduler.view, nowUtc: clocks.nowUtc(), clock: _clockSample),
      online: () => _poller?.view.online ?? false,
      pin: () => control.pin,
      log: log.write,
    );
    _nowPlaying = np;
    np.start();
    _laptopEncoderRestart();
    // 0.36.0 (P12c): the projector mpv's tap for the captions' film clock (a restart between films)
    unawaited(_tapChanged());
  }

  // ---- P11v: the laptop encoder service (ADR-0023 plan B) -------------------------------------------

  EncoderClient? _encoderClient;
  StreamSubscription<EncoderReport>? _encoderSub;
  Timer? _encoderTimer;
  String? _encoderConfigured;
  bool _encoderBusy = false;
  bool _encoderLookedOnce = false;
  Set<String> _laptopAlarmsShown = {};

  /// The show wants plan B (its switch, an Inclusia address; never in --smoke or a rehearsal). 0.40.0 (P12g,
  /// ADR-0028 point 6): automatic (the switch absent) once Inclusia reported a shortfall ([_laptopAutoStep]).
  bool get _laptopEncoderWanted =>
      (laptopEncoderOn(engine.show) || (_laptopAuto && laptopEncoderModeOf(engine.show) == LaptopEncoderMode.auto)) &&
      engine.show.kitUrl != null &&
      !options.smoke &&
      !options.rehearsal &&
      engine.show.audio.output == AudioOutput.hub;

  /// 0.40.0 (P12g): the laptop encoder turned itself on in this run (kept until the show says otherwise).
  bool _laptopAuto = false;
  String? _laptopAutoSaid;

  /// 0.40.0 (P12g, ADR-0028 point 6): with the patched mpv in use and the encoder automatic, Inclusia's shortfall
  /// (its load governor short, or a stream that waits for the laptop) turns the encoder on, between films only
  /// (the projector mpv may restart for its tap); `"laptop_encoder": "never"` forbids it.
  void _laptopAutoStep() {
    if (laptopEncoderModeOf(engine.show) != LaptopEncoderMode.auto) {
      _laptopAuto = false;
      return;
    }
    if (_laptopAuto || options.smoke || options.rehearsal || engine.show.kitUrl == null || !mpvHasPcmTap(mpv.path)) return;
    final why = kit.view.online ? laptopShortfall(kit.view.hub) : null;
    if (why == null) return;
    if (engine.state.output == Output.film) {
      if (_laptopAutoSaid != why.code) {
        _laptopAutoSaid = why.code;
        recorder.note('laptop_encoder', {'state': 'auto_waits', 'why': why.en});
      }
      return;
    }
    _laptopAuto = true;
    recorder.note('laptop_encoder', {'state': 'auto_on', 'why': why.en});
    _namesReport(Msg('laptop.auto.on', 'The laptop encoder is on by itself: ${why.en}', {'why': why.toJson()}), ok: true);
    unawaited(_tapChanged());
  }

  /// 0.40.0 (P12g): the films loaded while the kit's 16-channel card faced the stock mpv (alarmed once each).
  String? _mpv16Said;

  /// 0.40.0 (P12g): a film loaded for a kit with the 16-channel card while the projector mpv is not the patched
  /// 16-channel build: it would play silently (our night of 2026-10-07): an alarm before it plays.
  void _mpv16Alarm() {
    final st = engine.state;
    final hub = kit.view.online ? kit.view.hub : null;
    final item = st.output == Output.film ? st.item : null;
    if (item == null || hub == null || hub.channels <= 8 || engine.show.audio.output != AudioOutput.hub || isPatchedMpv16(mpv.path)) {
      if (item == null) _mpv16Said = null;
      return;
    }
    if (_mpv16Said == item.id) return;
    _mpv16Said = item.id;
    // 0.46.1 (P12r): the festival package brings the 16-channel mpv; it is chosen when the player starts
    final m = Msg('kit.alarm.mpv16', "The kit's 16-channel card needs the 16-channel mpv: ${mpv.path} cannot open it, so ${item.displayTitle} "
        'would play without sound. Set 16 channels in the show settings, then start the Show Player again from the festival package '
        '(0.46.1 or later).', {'path': mpv.path, 'title': item.displayTitle});
    engine.reportAlarm(m);
    recorder.note('mpv16_alarm', m.toJson());
  }

  /// The projector mpv's tap: only the patched mpv with patch 0002 knows the option. 0.36.0 (P12c): also for
  /// the captions' film clock, whenever the show has a kit (its USB positions place the timeline exactly).
  /// 0.49.0 (P15, item 28): also for the Inclusia panel's real-time meters, whenever the sound goes to Inclusia.
  String? get _pcmTapName =>
      (_laptopEncoderWanted || _captionsTapWanted || _metersTapWanted) && mpvHasPcmTap(mpv.path) ? defaultTapName : null;

  bool get _metersTapWanted =>
      !options.smoke && engine.show.audio.output == AudioOutput.hub && (engine.show.kitUrl != null || engine.show.kitAuto);

  // ---- 0.49.0 (P15, item 28): the meters from the laptop's own tap (about 30 a second, no network) ---------------

  TapMeterSource? _meterSource;
  TapMapping? _meterMap;

  void _startMeters() {
    if (options.smoke || _meterSource != null) return;
    final src = _meterSource = TapMeterSource(open: () {
      if (_pcmTapName == null) return null;
      try {
        _meterMap ??= TapMapping.open(defaultTapName);
        return _meterMap?.reader();
      } catch (_) {
        return null;
      }
    });
    src.views.listen((v) => kit.localMeters.value = v);
    src.start();
  }

  bool get _captionsTapWanted => engine.show.kitUrl != null && !options.smoke && engine.show.audio.output == AudioOutput.hub;

  // ---- 0.36.0 (P12c, ADR-0026): captions on phones and the film clock ----------------------------------

  KitClient? _captionsClient;

  /// 0.37.0 (P12d, ADR-0027 point 4): DCPs read and converted (never while a film is on or in show mode).
  late final DcpController dcp = DcpController(DcpHost(
    state: () => engine.state,
    editor: () => this,
    log: log.write,
    showMode: () => showMode.on,
    today: () => AthensTime(clocks.nowUtc()).date.toString(),
  ));

  /// 0.56.0: spoken subtitles made by the laptop (Settings > Inclusia > Spoken subtitles; the SettingsHost's).
  @override
  late final SpokenController spoken = SpokenController(SpokenHost(
    stateDir: stateDir,
    state: () => engine.state,
    log: log.write,
    rules: () => trackRules,
    ffprobe: findFfmpegTool('ffprobe'),
    mpvPath: mpv.path,
  ));

  late final CaptionsController captions = CaptionsController(CaptionsHost(
    state: () => engine.state,
    client: () => _captionsClient,
    online: () => _poller?.view.online ?? false,
    hub: () => _poller?.view.hub,
    readFilm: (p, {read = false, subFiles = const []}) => readFilmTracks(p, read: read, subFiles: subFiles),
    log: log.write,
    pin: () => _kitControl?.pin,
    rules: () => trackRules,
    embedded: _embeddedReader(),
    schedule: () => scheduler.view,
    mpvPath: mpv.path,
    ffmpeg: findFfmpegTool('ffmpeg'),
    mediaTools: () => MediaTools.find(),
  ));

  static SubtitleTextReader? _embeddedReader() {
    final ff = findFfmpegTool('ffmpeg');
    return ff == null ? null : ffmpegSubtitleReader(ff);
  }

  Timer? _clockTimer2;
  String _clockKey = '';
  FilmClockSample? _clockSample;
  TapMapping? _clockMap;
  TapReader? _clockTap;
  late final FilmClock _filmClock = FilmClock(audioPts: engine.audioPts, tapHeader: _tapHeader);
  var _sampling = false;

  /// The tap's header now (null without the tap: the report has no epoch).
  TapHeader? _tapHeader() {
    if (_pcmTapName == null) return null;
    try {
      if (_clockTap == null) {
        _clockMap = TapMapping.open(defaultTapName);
        _clockTap = _clockMap?.reader();
      }
      return _clockTap?.header();
    } catch (_) {
      return null;
    }
  }

  /// A film clock reading while a film is loaded (twice a second, and at once on a change).
  Future<void> _sampleClock() async {
    if (_sampling) return;
    if (engine.state.output != Output.film) {
      _clockSample = null;
      return;
    }
    _sampling = true;
    try {
      _clockSample = await _filmClock.sample();
    } finally {
      _sampling = false;
    }
  }

  void _laptopEncoderRestart() {
    _encoderConfigured = null;
    if (options.smoke) return;
    _encoderTimer ??= Timer.periodic(const Duration(seconds: 2), (_) => unawaited(_laptopEncoderStep()));
    unawaited(_laptopEncoderStep());
  }

  /// Starts, attaches to, sets or stops the service as the show says (every 2 s: the PIN given
  /// later, the service lost and started again).
  Future<void> _laptopEncoderStep() async {
    if (_encoderBusy) return;
    _encoderBusy = true;
    try {
      _laptopAutoStep();
      _mpv16Alarm();
      var c = _encoderClient;
      if (!_laptopEncoderWanted) {
        if (c == null && !_encoderLookedOnce && !options.smoke) {
          // A service an earlier run left on, for a show that says off now: stop it.
          _encoderLookedOnce = true;
          final probe = EncoderClient();
          if (await probe.attach()) {
            await probe.stopService();
            recorder.note('laptop_encoder', {'state': 'stopped', 'why': 'the show has it off'});
          }
          await probe.dispose();
        }
        if (c != null) {
          c.configure(const EncoderSettings());
          await c.stopService();
          await _encoderSub?.cancel();
          _encoderSub = null;
          _encoderClient = null;
          await c.dispose();
          recorder.note('laptop_encoder', {'state': 'stopped'});
        }
        kit.setEncoder(null);
        _laptopAlarms(null);
        return;
      }
      _encoderLookedOnce = true;
      if (c == null) {
        final exe = encoderExeNextTo(Platform.resolvedExecutable);
        final opus = libopusFor(encoderExe: exe, mpvPath: mpv.path);
        c = _encoderClient = EncoderClient(
            exePath: exe, exeArgs: [if (opus != null) ...['--opus', opus], '--log', '$stateDir${_sep}logs${_sep}encoder.log']);
        _encoderSub = c.reports.listen((r) {
          // The package's mpv has no tap: say so rather than "no sound" for ever.
          final shown = _pcmTapName == null && r.on
              ? EncoderReport.fromJson({...r.json, 'state': 'no_tap', 'why': 'the projector mpv has no tap'})
              : r;
          kit.setEncoder(shown);
          _laptopAlarms(shown);
        });
      }
      if (!c.connected) {
        _encoderConfigured = null;
        if (!await c.ensureRunning()) {
          final why = c.exePath == null ? 'inclusia_encoder.exe is not next to the app' : 'it did not start';
          kit.setEncoder(EncoderReport.fromJson({'on': true, 'state': 'not_running', 'why': why}));
          _laptopAlarms(kit.encoder);
          return;
        }
        recorder.note('laptop_encoder', {'state': 'attached', 'version': c.serviceVersion, 'pid': c.servicePid});
        if (!c.sameVersion && engine.state.output != Output.film) {
          // Another version's service (an update): replaced between films, never during one.
          await c.stopService();
          if (!await c.ensureRunning()) return;
          recorder.note('laptop_encoder', {'state': 'replaced', 'version': c.serviceVersion, 'pid': c.servicePid});
        }
      }
      // P11w (ADR-0025, show_profile_mcast_kbps(p, K, true)): 128 kbit/s in auto, the forced quality otherwise
      // (the hub's live profile's, else the show's own setting before the hub has taken it)
      final forced = kit.view.hub?.profile.qualityKbps ?? phoneQualityOf(engine.show);
      final s = EncoderSettings(
          on: true,
          api: engine.show.kitUrl.toString(),
          pin: _kitControl?.pin,
          tap: defaultTapName,
          name: 'Inclusia Player $showPlayerVersion',
          bitrate: forced > 0 ? forced * 1000 : 128000);
      final key = jsonEncode(s.toJson());
      if (key != _encoderConfigured) {
        c.configure(s);
        _encoderConfigured = key;
        recorder.note('laptop_encoder', {'settings': s.safeJson, 'tap': _pcmTapName != null});
      }
      _laptopAlarms(c.last);
    } on Object catch (e) {
      recorder.note('laptop_encoder', {'error': '$e'});
    } finally {
      _encoderBusy = false;
    }
  }

  /// Each of plan B's alarms once while it holds (laptopAlarms).
  void _laptopAlarms(EncoderReport? r) {
    final now = laptopAlarms(kit.view.online ? kit.view.hub : null, r);
    String keyOf(Msg m) => '${m.code}:${m.args['stream'] ?? m.args['state'] ?? ''}';
    for (final m in now) {
      if (!_laptopAlarmsShown.contains(keyOf(m))) {
        engine.reportAlarm(m);
        recorder.note('laptop_alarm', m.toJson());
      }
    }
    _laptopAlarmsShown = {for (final m in now) keyOf(m)};
  }

  /// The show's switch changed: the projector mpv gets (or loses) its tap with a restart between
  /// films; with a film loaded, at its next start.
  Future<void> _tapChanged() async {
    final sup = supervisor;
    final cfg = sup?.config;
    if (sup == null || cfg == null || cfg.pcmTap == _pcmTapName) return;
    if (engine.state.output == Output.film) {
      recorder.note('laptop_encoder', {'tap': 'with the next mpv start (a film is loaded)'});
      return;
    }
    await engine.changeOutputs(() async => sup.restartWith(await _launchConfigPlaced()));
  }

  // ---- P11o: the broadcast names between films ----------------------------------------------------

  /// The namer hears the player and the kit ([v]: the kit's newest view, else the controller's).
  /// 0.57.4 (T): when the holding picture came (its idents wait for the next film's names), how many quiet windows this
  /// break had, and whether its idents stay off for the rest of it.
  DateTime? _holdingSince;
  int _quietsThisBreak = 0;
  bool _identsOffThisBreak = false;

  void _namesTick([KitView? v]) {
    if (options.smoke) return;
    final st = engine.state;
    _holdingSince = st.output == Output.holding ? (_holdingSince ?? DateTime.now()) : null;
    if (_holdingSince == null) {
      _quietsThisBreak = 0;
      _identsOffThisBreak = false;
    }
    final i = st.itemIndex;
    Duration? toStart;
    if (st.output == Output.film && i != null) {
      final t = scheduler.view.startFor(i);
      if (t != null && const {StartStatus.waiting, StartStatus.blocked, StartStatus.armed, StartStatus.due}.contains(t.status)) {
        toStart = t.planned.difference(clocks.nowUtc());
      }
    }
    names.onState(st, v ?? kit.view, show: engine.show, toStart: toStart, fileSize: (item) {
      try {
        return File(engine.show.resolve(item.film)).lengthSync();
      } on FileSystemException {
        return null;
      }
    });
    // 0.57.4 (T): the holding picture's idents start once the next film's names are on Inclusia (or after 30 s); while
    // they play and the namer waits for silence on Inclusia's USB, a quiet window (the second in one break: off for it)
    final since = _holdingSince;
    if (since != null && engine.holdingIdentsPlaying) {
      final w = holdingIdentsQuietWindow(identsPlaying: true, gate: names.gate, quietsThisBreak: _quietsThisBreak);
      if (w.quiet) {
        _quietsThisBreak++;
        if (w.offForBreak) _identsOffThisBreak = true;
        _holdingSince = DateTime.now();
        recorder.note('idents_quiet', {'why': 'usb_sound', 'window': _quietsThisBreak, 'off_for_break': w.offForBreak});
        unawaited(engine.holdHoldingIdents(why: 'usb_sound'));
      }
    } else if (since != null && engine.identsHeld) {
      final next = nextFilmOf(st);
      if (holdingIdentsMayStart(
          hasNext: next != null,
          namerBusy: names.busy,
          resultAt: next == null ? null : names.results[next.id]?.at,
          since: since,
          now: DateTime.now(),
          offThisBreak: _identsOffThisBreak)) {
        unawaited(engine.releaseHoldingIdents(why: next == null ? 'no_next' : (names.results[next.id] == null ? 'waited' : 'names')));
      }
    }
    kit.setPlanned(names.planned);
  }

  /// P11s (our test of 0.26.0): an edit that read or confirmed the loaded film's versions, or
  /// changed the names' settings, tries its names again; the operator line says what happens.
  /// P11u (our finding on 0.28.0: "the names stayed Cinema INT/EL/AD/KIDS"): a film read by an
  /// earlier version, whose way was never picked by hand (`play_by` not `operator`) and that has two or
  /// more sure versions, plays them live, each on its own broadcast, so its names follow between films
  /// (U16) with nothing to choose. One edit for the show (its own Ctrl+Z is the record's way in Sound
  /// and subtitles), only the way, the live plan and the names change: the subtitle, the aid and the
  /// confirmation stay. Not while a film is on the projector or the show is locked (nothing is read
  /// then); a film read for the first time gets the same when it is added (proposeForNewItems).
  Future<void> _liveFromSureVersions() async {
    final st = engine.state;
    if (st.showPath == null || st.locked || st.output == Output.film) return;
    final show = engine.show;
    final changes = <String, Map<String, Object?>>{};
    for (final it in show.items) {
      if (it.isIntermission) continue;
      final rec = FilmTracksRecord.of(it);
      if (rec == null || rec.isMaster || rec.playChosen || rec.playsLive) continue;
      final film = show.resolve(it.film);
      final r = await readFilmTracks(film, subFiles: [for (final s in it.subtitles) show.resolve(s)]);
      if (r.notRead) return; // a film went on meanwhile
      final p = r.proposal;
      if (p == null) continue;
      final rules = r.rules;
      // 0.49.0 (P15, item 15): with the festival plan, as a film added now
      final c = rules == null
          ? null
          : sureLiveUpgrade(p, rec, rules, venue: showVenueOf(show), festival: festivalLanguageOf(show), festivalPlan: workspace.state.festivalPlan);
      if (c == null) continue;
      changes[it.id] = filmTracksChanges(ShowFile.encodeItem(it), c, baseDir: show.baseDir, size: fileSize(film));
    }
    // a film went on, the show changed or locked meanwhile: nothing (the next open tries again)
    final now = engine.state;
    if (changes.isEmpty || engine.show != show || now.output == Output.film || now.locked) return;
    try {
      final r = await apply(changes.length == 1 ? EditItem(changes.keys.single, changes.values.single) : EditItems(changes));
      source.rememberEdit(r, strings.tk.wayLive);
      recorder.note('film_live_auto', {'items': changes.keys.toList()});
      playback.message = strings.msg(Msg('tracks.live_auto', '${changes.length} film(s) with two or more sure versions now play each on its own broadcast',
          {'n': changes.length}));
    } on EngineRefused {
      return;
    } on ShowFileException {
      return;
    }
  }

  void _namesAfterEdit(ShowEdit edit) {
    final st = engine.state;
    // 0.42.0 (P12i): also the film the namer works for while nothing is loaded (the selected or the next one)
    final target = names.target;
    final item = st.output == Output.film ? st.item : st.show.items.where((i) => i.id == target).firstOrNull;
    if (item == null) return;
    final touched = switch (edit) {
      EditItem(:final id, :final changes) => id == item.id && changes.containsKey('film_tracks'),
      EditItems(:final changes) => changes[item.id]?.containsKey('film_tracks') ?? false,
      EditSettings(:final changes) => changes.containsKey(namesKey) || changes.containsKey('hall_language'),
      _ => false,
    };
    if (touched && names.retry(item.id)) _namesTick();
  }

  /// 0.51.0 (P17): the longest "Preparing Inclusia..." before a film (then it plays, and the operator hears why).
  static const prepareBudget = Duration(seconds: 15);

  /// 0.57.7: the `run_transition` lines (an item started by itself after the one before ended).
  final _runTransitions = RunTransitions();

  /// 0.57.7: what became of item [i]'s names for its start: kept (the run's), applied, same, not_applied (in the last
  /// minute), or none.
  String _runNames(int i) {
    final items = engine.show.items;
    if (i >= items.length) return 'none';
    final id = items[i].id;
    if (names.keepsRunNames(id)) return 'kept';
    final r = names.results[id];
    if (r == null || DateTime.now().toUtc().difference(r.at) > RunTransitions.maxGap) return 'none';
    return switch (r.result.kind) {
      NamesResultKind.applied => 'applied',
      NamesResultKind.same => 'same',
      NamesResultKind.notApplied => 'not_applied',
    };
  }

  /// 0.51.0 (P17, the captions kit test of 2026-10-29 and our of 2026-10-30): before [item] loads to play, be
  /// armed or cued, Inclusia gets ITS plan (names, versions) and ITS caption lists while it is still between films: the
  /// hub refuses both during a film (FILM_PLAYING, the U16 rule), so a replayed film, a jump back, a PLAY NOW out of
  /// order or a GO right after a selection would otherwise play on another film's plan, or with no lists. Nothing waits
  /// when the hub already has both (the usual case: the plan went when the film was selected or next), or without a
  /// hub. Otherwise the hub hears "between films" (the now-playing report), the plan and the lists go, the report comes
  /// back, and the film starts: at most [prepareBudget], then it plays anyway and the operator line says what is
  /// missing. Logged: `inclusia_prepare` (what was missing, what was done, ms).
  Future<void> _prepareInclusia(ShowItem item, {required bool play, required bool arm}) async {
    if (options.smoke || options.training || item.isIntermission) return;
    final view = kit.view;
    final hub = view.hub;
    if (hub == null || !view.online || !view.configured) return;
    final show = engine.show;
    int? size;
    try {
      size = File(show.resolve(item.film)).lengthSync();
    } on FileSystemException {
      size = null;
    }
    // 0.57.4 (U): a run of Original-only items started one after the other keeps the run's names (no broadcast
    // restarts between spots); the plan still goes when it differs
    final idx = show.items.indexWhere((x) => x.id == item.id);
    // 0.57.7: also when the namer marked it (the item before ended inside the run), and on every path: the plan alone
    // goes (0.57.4 logged the names kept and then sent them with the plan)
    final keepNames = play && idx >= 0 && (inOriginalOnlyRun(engine.state, idx) || names.keepsRunNames(item.id));
    if (keepNames) names.keepRunNames(item.id);
    final planOk = names.hasPlanFor(item, view, show: show, fileSize: size, namesToo: !keepNames);
    if (keepNames && !names.hasPlanFor(item, view, show: show, fileSize: size)) {
      recorder.itemNote('film_names_kept_in_run', idx, {'title': item.displayTitle});
    }
    // the film's lists as last made (a film never read: made now, which also reads its text tracks)
    if (captions.of(item.id) == null || captions.of(item.id)!.notRead) {
      try {
        await captions.prepare(item, read: true).timeout(const Duration(seconds: 8));
      } catch (_) {}
    }
    final listsOk = captions.hasListsFor(item);
    if (planOk && listsOk) return;
    final started = DateTime.now();
    final deadline = started.add(prepareBudget);
    engine.setPreparing(Msg('inclusia.preparing', 'Preparing Inclusia for ${item.displayTitle}...', {'title': item.displayTitle}));
    final data = <String, Object?>{
      'item': item.id,
      'title': item.displayTitle,
      'how': play ? 'play' : (arm ? 'arm' : 'cue'),
      'plan_missing': !planOk,
      'lists_missing': !listsOk,
    };
    final np = _nowPlaying;
    try {
      final between = np == null ? false : await np.holdBetweenFilms();
      data['between'] = between;
      if (!planOk) {
        final r = await names.prepareFor(item, view, show: show, fileSize: size, deadline: deadline, namesToo: !keepNames);
        data['plan'] = r?.kind.name ?? 'none';
        if (r != null && r.kind == NamesResultKind.notApplied && r.why != null) data['plan_why'] = r.why!.en;
      }
      if (!listsOk && DateTime.now().isBefore(deadline)) {
        final r = await captions.prepareForStart(item, deadline: deadline);
        data['lists'] = r?.toJson() ?? 'none';
      }
    } finally {
      np?.releaseBetween();
      data['ms'] = DateTime.now().difference(started).inMilliseconds;
      log.write('inclusia_prepare', data);
    }
    final planBad = !planOk && data['plan'] != 'applied' && data['plan'] != 'same';
    final lists = captions.lastSync;
    final listsBad = !listsOk && (lists == null || lists.busy || lists.filmPlaying || lists.failed.isNotEmpty || lists.error != null);
    if (planBad || listsBad) {
      _namesReport(
          Msg(
              'inclusia.not_prepared',
              '${item.displayTitle} starts, but Inclusia was not ready: ${[
                if (planBad) 'its plan (${data['plan_why'] ?? 'no answer in time'})',
                if (listsBad) 'its subtitles for phones',
              ].join(' and ')}.',
              {'title': item.displayTitle, 'plan': planBad, 'lists': listsBad, 'why': data['plan_why']}),
          ok: false);
    }
  }

  /// What became of a film's names: the operator line and the Kit panel's line.
  void _namesReport(Msg m, {required bool ok}) {
    playback.message = strings.msg(m);
    kit.note(m, ok: ok);
  }

  // ---- KitCommands: the kit's controls (P4, the design notes of the player "Kit controls") ---------------------

  @override
  String? get filmLoaded {
    final st = engine.state;
    return st.output == Output.film ? (st.item?.displayTitle ?? 'A film') : null;
  }

  @override
  Future<KitOutcome> runKit(KitRequest r,
      {required Future<bool> Function(KitQuestion q) ask, Future<String?> Function(Msg reason)? askPin}) async {
    final c = _kitControl;
    if (c == null) return KitOutcome(KitOutcomeKind.failed, strings.kitNone);
    // 0.49.0 (P15, item 14b): training never writes a profile (not even the pretend Inclusia's)
    if (options.training && trainingRefusedCommands.contains(r.command)) {
      log.write('training_refused', {'command': r.command.name});
      return KitOutcome(KitOutcomeKind.refused, trainingTextOf(strings).noProfileWrites);
    }
    return c.run(r, filmLoaded: filmLoaded, ask: ask, askPin: askPin);
  }

  // ---- KitReads: the Profiles and Kit log panels (P9), each read asked for by the operator ----------------

  KitControl _kitOrThrow() => _kitControl ?? (throw KitException(strings.kitNone));

  @override
  Future<({List<({String name, int bytes})> files, String? liveSource})> profiles() => _kitOrThrow().client.profiles();

  @override
  Future<KitProfileText> profileText(String name, {Future<String?> Function(Msg reason)? askPin}) async {
    final c = _kitControl;
    if (c == null) return (text: null, error: KitOutcome(KitOutcomeKind.failed, strings.kitNone));
    return c.readProfile(name, askPin: askPin);
  }

  @override
  Future<List<({int ms, String level, String tag, String msg})>> hubLogLines({int n = 300}) => _kitOrThrow().client.logLines(n: n);

  @override
  Future<String> hubLogText() => _kitOrThrow().client.logText();

  @override
  Future<String?> saveText(String name, String text) async {
    final loc = await getSaveLocation(suggestedName: name);
    if (loc == null) return null;
    final p = File(loc.path).absolute.path;
    await writeFileAtomic(p, text);
    log.write('kit_download', {'name': name, 'path': p, 'bytes': utf8.encode(text).length});
    return p;
  }

  @override
  Future<void> simHubConfirm(int id, {required bool confirm}) async {
    try {
      await _kitOrThrow().client.simHubConfirm(id, confirm: confirm);
    } on KitException catch (e) {
      kit.note(Msg('kit.no_answer', 'The kit did not answer: ${e.reason}', {'error': e.reason}), ok: false, from: 'kit_tools');
    }
  }

  // ---- the Setup patterns panel (0.18.0, P11g; the design notes of the player "Version 0.18.0 (P11g)") ----------

  /// The panel's controller.
  late final PatternsController patterns = PatternsController(commands: this);

  /// The patterns' PNGs, drawn in Dart's memory with the slides' glyphs, kept in the state folder.
  late final PatternMaker _patternMaker =
      PatternMaker(dir: '$stateDir${_sep}patterns', renderer: PatternRenderer(FlutterGlyphSource()));

  // ---- 0.57.1 (I): channel idents ---------------------------------------------------------------------------------

  /// The idents' files: in the state folder on C: (never read from G: while a film plays).
  late final IdentMaker _identMaker = IdentMaker(dir: '$stateDir${_sep}idents');
  Show? _identsShow;
  bool _identsBusy = false, _identsAgain = false;

  /// The engine's show to the idents' overlay at once; their files made (again) when the show changed, only while no
  /// film is loaded (making one reads a music file and mixes it: never beside a film's sound).
  void _identsOnState(PlayerState s) {
    ChannelIdents.instance.show = s.show;
    if (s.locked || identical(s.show, _identsShow)) return;
    _identsShow = s.show;
    unawaited(_makeIdents());
  }

  Future<void> _makeIdents() async {
    if (_identsBusy) {
      _identsAgain = true;
      return;
    }
    _identsBusy = true;
    try {
      do {
        _identsAgain = false;
        final ci = ChannelIdents.instance;
        final want = ci.wanted();
        if (want.isEmpty) continue;
        // the stock on G: (it drops after the PC sleeps): no music, the soft tone; never an error for a film
        final music = identMusicFiles(ci.setting.musicDir);
        var made = 0;
        for (final p in want.values) {
          if (ci.files.containsKey(p.key)) continue;
          if (engine.state.locked) {
            _identsShow = null; // a film was loaded meanwhile: the rest after it
            break;
          }
          final ch = ChannelName(p.usb - 1, p.name, detail: p.programInfo, lang: p.language);
          // 0.57.5: a numbered name ("EL - DUB 2") said whole, as the hub shows it
          final v = await _soundMaker.channelIdentVoiceOf(ch, sayName: p.numbered);
          final bed = music.isEmpty ? null : music[(p.usb - 1) % music.length];
          final path = await _identMaker.make(IdentRequest(
              place: 'USB ${p.usb} ${p.name}', voiceKey: v.key, voice: v.samples, musicFile: bed, intervalS: ci.setting.intervalS));
          ci.ready(p.key, path);
          made++;
          recorder.note('ident_ready',
              {'usb': p.usb, 'name': p.name, 'for': p.laterId, 'music': bed == null ? 'tone' : fileName(bed), 'voice': v.source.name});
        }
        if (made > 0) _namesTick();
      } while (_identsAgain);
    } catch (e) {
      recorder.note('idents_failed', {'error': '$e'});
    } finally {
      _identsBusy = false;
    }
  }

  /// The sound check's WAVs; the voice (0.21.0) the festival's recorded clips, Greek on the Greek
  /// broadcast, else the screen's language; for a language without clips Windows' own speech (none in
  /// --smoke: beeps).
  late final SoundCheckMaker _soundMaker = SoundCheckMaker(
      dir: '$stateDir${_sep}soundcheck',
      voice: voice,
      lang: () => strings.code == 'el' ? VoiceLang.el : VoiceLang.en,
      speech: Platform.isWindows && !options.smoke ? WindowsSpeech(dir: '$stateDir${_sep}soundcheck${_sep}voice') : null);

  @override
  Msg? testRefusal() => appTestRefusal(engine.testRefusal(), workspace.state);

  void _refuseTest() {
    final no = testRefusal();
    if (no == null) return;
    recorder.note('test_refused', {'reason': no.en, 'msg': no});
    throw EngineRefused.of(no);
  }

  /// A pattern or a sound never stays into the show: the Show layout or show mode (always on) takes
  /// it down.
  void _onWorkspaceForTests() {
    if (engine.state.output != Output.test) return;
    final st = workspace.state;
    if (st.active == NamedLayout.show || st.showMode) {
      unawaited(engine.endTest(how: st.showMode ? 'show_mode' : 'show_layout').catchError((Object _) {}));
    }
  }

  @override
  Future<ProjectorMode> projectorMode() async {
    final screen = engine.show.projector.screen;
    final m = await engine.projectorDisplayMode(display: screen);
    if (m != null) return m;
    try {
      final ds = await system.displays();
      final d = (screen != null && screen >= 0 && screen < ds.length) ? ds[screen] : ds.where((d) => !d.primary).firstOrNull;
      if (d != null && d.modeWidth != null && d.modeHeight != null) {
        return ProjectorMode(d.modeWidth!, d.modeHeight!,
            refreshHz: d.refreshHz?.toDouble(), display: d.index, source: ModeSource.windows);
      }
    } catch (_) {}
    return const ProjectorMode.unknown();
  }

  /// The sound is heard: Inclusia's card, or (0.45.0) the hall output with a device.
  @override
  bool get soundToCard =>
      engine.show.audio.output == AudioOutput.hub || ((engine.show.audio.isHall || engine.show.audio.isCard) && engine.show.audio.device != null);

  /// 0.45.0 (P12n): the show plays to the hall output (no Inclusia): every sound in its layout.
  bool get _hall => engine.show.audio.isHall;

  /// The channels a sound check names: Inclusia's card's (by the kit's broadcasts), or (0.45.0) the hall's speakers.
  @override
  List<ChannelName> channels() =>
      _hall ? hallChannelNames(engine.show.audio.hallLayout) : channelNames(engine.show.audio.channels, kit.view.hub?.broadcasts);

  @override
  Set<VoiceLang> get voiceLanguages => voice.languages;

  @override
  Future<void> showPattern(PatternId id) async {
    _refuseTest();
    final mode = await projectorMode();
    final png = await _patternMaker.make(id, mode, strings.patternWords(id, mode));
    final cur = engine.state.test;
    await engine.showTest(cur == null ? TestSignal(pattern: id, picture: png, mode: mode) : cur.withPattern(id, png, mode));
  }

  @override
  Future<void> playSound(SoundChoice c) async {
    _refuseTest();
    if (_hall && c.kind == SoundKind.ident) {
      // 0.45.0: the idents name Inclusia's broadcasts, each in its language: the hall output has none
      throw EngineRefused.of(const Msg('test.ident_hall',
          "The idents name Inclusia's broadcasts, each in its language: without Inclusia there are none (use the voice walk)"));
    }
    final names = channels();
    if (!c.walk && (c.channel! < 0 || c.channel! >= names.length)) throw EngineRefused('USB ${c.channel! + 1}: ${names.length} channels');
    final wav = await _soundMaker.make(c, names);
    final ch = c.walk ? null : names[c.channel!];
    final cur = engine.state.test;
    await engine.showTest(cur != null && cur.pattern != null && !cur.sync
        ? cur.withSound(sound: c, audio: wav, channel: ch)
        : TestSignal(sound: c, audio: wav, osd: strings.soundOsd(c, ch), channel: ch, mode: cur?.mode));
  }

  @override
  Future<void> stopSound() async {
    final cur = engine.state.test;
    if (cur != null && cur.pattern != null && !cur.sync) {
      await engine.showTest(cur.withSound());
    } else {
      await engine.endTest();
    }
  }

  @override
  Future<void> syncTest() async {
    _refuseTest();
    await engine.showTest(TestSignal(
        sync: true,
        audio: syncTestUrl(engine.show.audio.channels, hallLayout: _hall ? engine.show.audio.hallLayout : null),
        osd: strings.syncOsd(engine.state.lead)));
  }

  @override
  Future<void> takeDown() => engine.endTest();

  // ---- the festival's voice: announcements (0.21.0, P11j; the design notes of the player "Version 0.21.0 (P11j)") --

  /// The voice clips shipped with the app (assets/voice: the FLACs and voice.json).
  @override
  late final VoiceLibrary voice = VoiceLibrary.load(voiceAssetsDir());

  /// The panel's controller.
  late final AnnouncementsController announcements = AnnouncementsController(commands: this);

  /// The announcements' WAVs (the card's channels, each in its language), in the state folder.
  late final AnnouncementMaker _announceMaker = AnnouncementMaker(dir: '$stateDir${_sep}announce', voice: voice);

  /// The automatic announcements (the show file's `announcements`), ticked once a second.
  late final AutoAnnouncer autoAnnouncer = AutoAnnouncer(_AutoHost(this));

  /// Where the voice clips are: next to the app (the package: data\flutter_assets\assets\voice), else
  /// the source tree's (flutter test, flutter run from app-player).
  static String voiceAssetsDir() {
    final exe = File(Platform.resolvedExecutable).parent.path;
    for (final d in [
      '$exe${_sep}data${_sep}flutter_assets${_sep}assets${_sep}voice',
      // macOS: the bundle's framework
      '$exe$_sep..${_sep}Frameworks${_sep}App.framework${_sep}Resources${_sep}flutter_assets${_sep}assets${_sep}voice',
      '${Directory.current.path}${_sep}assets${_sep}voice',
    ]) {
      if (File('$d$_sep$voiceManifestName').existsSync()) return d;
    }
    return '${Directory.current.path}${_sep}assets${_sep}voice';
  }

  @override
  Msg? announceRefusal() => engine.announceRefusal();

  @override
  Future<void> announce(String id, List<String> lines) => _announce(id, lines);

  /// [lines] made for the card's channels as the kit names them (the kit speaker's channel with the
  /// hall's choice) and played; refused as the engine says (written into the show log).
  Future<void> _announce(String id, List<String> lines, {bool auto = false}) async {
    final no = engine.announceRefusal();
    if (no != null) {
      recorder.note('announce_refused', {'id': id, 'lines': lines, if (auto) 'auto': true, 'reason': no.en, 'msg': no});
      throw EngineRefused.of(no);
    }
    // 0.45.0 (P12n): on the hall output the hall's choice on its speakers (both sides; the centre in 5.1 and 7.1)
    final a = await _announceMaker.make(id, lines,
        channels: channels(), hallChannels: hallChannels, hall: workspace.state.announceHall, auto: auto, hallOnly: _hall);
    await engine.playAnnouncement(a);
  }

  @override
  Future<void> stopAnnouncement() => engine.stopAnnouncement();

  @override
  HallVoice get hall => workspace.state.announceHall;

  @override
  Future<void> setHall(HallVoice h) async {
    workspace.setSettings((s) => s.copyWith(announceHall: h));
    recorder.note('announce_hall', {'hall': h.json});
  }

  @override
  Set<int> get hallChannels {
    if (_hall) return hallSpeechChannels(engine.show.audio.hallLayout);
    final hub = kit.view.hub;
    return hallChannelsOf(hub?.monitor, hub?.broadcasts ?? const [], channels: engine.show.audio.channels);
  }

  @override
  AnnouncementsConfig get auto => engine.show.announcements;

  /// How long [lines] would last now (the automatic announcements' timing).
  double _estimateAnnouncement(List<String> lines) =>
      _announceMaker.estimateS(lines, channels: channels(), hallChannels: hallChannels, hall: workspace.state.announceHall, hallOnly: _hall);

  // ---- the Radio / Music panel (0.19.0, P11h; the design notes of the player "Version 0.19.0 (P11h)") -----------

  /// The panel's controller.
  late final MusicController music = MusicController(commands: this);

  /// The music folder in the state folder: the operator's list file and the local entries' folders.
  String get _musicDir => '$stateDir${_sep}music';

  /// The operator's list file (made from the shipped list at the first use).
  @override
  String get musicListPath => '$_musicDir${_sep}music-list.json';

  /// The laptop player: an mpv of its own, on a laptop output that is never the hub's card.
  late final MusicPreview _preview = MusicPreview(mpvPath: mpv.path, launch: _musicLaunch)..log = (t, d) => recorder.note(t, d);
  String? _laptopOutput;

  /// The laptop output for the laptop player, as the source viewer's: never the hub's card, never
  /// Windows' default; null = none (silent).
  Future<AudioEndpoint?> _findLaptopOutput() async {
    if (options.smoke) return null;
    try {
      final out = sourceSoundDevice(await system.audioEndpoints(),
          showDevice: engine.show.audio.device, preferred: workspace.state.laptopOutput);
      _laptopOutput = out?.name;
      return out;
    } catch (_) {
      _laptopOutput = null;
      return null;
    }
  }

  Future<MusicPreviewLaunch> _musicLaunch() async {
    final out = await _findLaptopOutput();
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp = '${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}${two(now.second)}';
    recorder.note('music_preview_start', {'sound': out?.name});
    return MusicPreviewLaunch(
      ipcPath: defaultMusicIpcPath(),
      audioDevice: out?.id,
      logFile: '$stateDir${_sep}logs${_sep}mpv-music-$stamp.log',
    );
  }

  /// The shipped list (the app's asset).
  Future<String> _shippedMusicList() => rootBundle.loadString('assets/music/music-list.json');

  @override
  Future<MusicListFile> loadMusicList() async {
    final shipped = await _shippedMusicList();
    final f = File(musicListPath);
    if (options.smoke) return MusicListFile(MusicList.parse(shipped), f.path);
    // The laptop output the laptop player would use, for the panel's line.
    await _findLaptopOutput().timeout(const Duration(seconds: 5), onTimeout: () => null);
    var created = false;
    try {
      if (!f.existsSync()) {
        await Directory(_musicDir).create(recursive: true);
        await writeFileAtomic(f.path, shipped);
        created = true;
      }
      final list = MusicList.parse(await f.readAsString());
      // The local entries' folders (under the music folder), so Open folder shows where the files go.
      for (final e in list.entries) {
        if (e.kind != MusicKind.folder) continue;
        final p = musicPath(e, _musicDir);
        if (!p.startsWith(_musicDir)) continue;
        try {
          await Directory(p).create(recursive: true);
        } catch (_) {}
      }
      recorder.note('music_list', {
        'path': f.path,
        'created': created,
        'entries': list.entries.length,
        'streams': list.entries.where((e) => e.kind == MusicKind.stream).length,
        'problems': [for (final p in list.problems) p.msg.en],
      });
      return MusicListFile(list, f.path, created: created);
    } catch (e) {
      return MusicListFile(MusicList.parse(shipped), f.path,
          problem: Msg('music.list_unwritable', 'The list file could not be written ($e): the list shipped with the app is used.', {'error': '$e'}));
    }
  }

  @override
  Msg? musicRefusal(MusicTarget t) => t == MusicTarget.hall ? engine.musicRefusal() : musicRefusalOf(engine.state, t);

  @override
  Future<MusicCheck> testMusic(MusicEntry e) async {
    final c = await checkMusicEntry(e, _musicDir);
    recorder.note('music_test', {'entry': e.id, 'kind': e.kind.json, 'ok': c.ok, 'msg': c.msg, 'result': c.msg.en});
    return c;
  }

  @override
  Future<void> playMusic(MusicEntry e, MusicList list, MusicTarget t, int volume) async {
    final no = musicRefusal(t);
    if (no != null) {
      recorder.note('music_refused', {'target': t.json, 'entry': e.id, 'reason': no.en, 'msg': no});
      throw EngineRefused.of(no);
    }
    final cue = await _musicCue(e, list);
    if (t == MusicTarget.hall) {
      await engine.playMusic(cue, volume: volume);
      return;
    }
    if (options.smoke) return;
    try {
      await _preview.play(cue, volume: volume);
    } catch (err) {
      throw MusicPlayException(_preview.note ?? Msg('text', '$err'));
    }
  }

  /// [e] ready to play: a local playlist's tracks; a stream with its fallback (the entry's own, else
  /// the first local playlist of its genre with files, else any local playlist with files).
  Future<MusicCue> _musicCue(MusicEntry e, MusicList list) async {
    if (e.kind == MusicKind.stream) {
      final candidates = [
        if (e.fallback != null) list.byId(e.fallback),
        ...list.entries.where((x) => x.kind.isLocal && x.hasGenre(e.genre)),
        ...list.entries.where((x) => x.kind.isLocal),
      ];
      for (final c in candidates) {
        if (c == null) continue;
        final tracks = await musicTracks(c, _musicDir);
        if (tracks.playable) return MusicCue.of(e, const [], fallback: MusicCue.of(c, tracks.files));
      }
      return MusicCue.of(e, const []);
    }
    final tracks = await musicTracks(e, _musicDir);
    if (!tracks.playable) throw MusicPlayException(tracks.problem!);
    return MusicCue.of(e, tracks.files);
  }

  @override
  Future<void> stopMusic(MusicTarget t) => t == MusicTarget.hall ? engine.stopMusic() : _preview.stop();

  @override
  Future<void> setMusicVolume(MusicTarget t, int volume) =>
      t == MusicTarget.hall ? engine.setMusicVolume(volume) : _preview.setVolume(volume);

  @override
  MusicView? get laptopMusic => _preview.view;

  @override
  Stream<MusicView?> get laptopMusicViews => _preview.views;

  @override
  Msg? get laptopNote => _preview.note;

  @override
  String? get laptopOutput => _laptopOutput;

  @override
  Future<void> openMusicFolder(MusicEntry? e) async {
    if (options.smoke) return;
    var p = e == null ? _musicDir : musicPath(e, _musicDir);
    if (e != null && e.kind == MusicKind.playlist) p = File(p).parent.path;
    try {
      if (p.startsWith(_musicDir)) await Directory(p).create(recursive: true);
      if (Platform.isWindows) {
        await Process.start('explorer.exe', [p]);
      } else {
        await Process.start(Platform.isMacOS ? 'open' : 'xdg-open', [p]);
      }
    } catch (err) {
      engine.reportAlarm(Msg('text', '$p: $err'));
    }
  }

  // ---- SettingsHost (0.20.0, the Settings window) ---------------------------------------------------

  /// The confidence monitor was considered for this run's start (Settings > You and this laptop).
  bool _monitorStartDone = false;

  Future<void> _monitorAtStart() async {
    try {
      await monitor.toggle();
      recorder.note('monitor_at_start', {'on': monitor.view.on});
    } catch (e) {
      recorder.note('monitor_at_start', {'on': false, 'error': '$e'});
    }
  }

  @override
  String get logsDir => '$stateDir${_sep}logs';

  @override
  Future<List<String>> laptopOutputs() async {
    if (options.smoke) return const [];
    // (0.43.0: the hall output's device is one of them)
    final a = engine.show.audio;
    return [
      for (final o in laptopOutputChoices(await system.audioEndpoints(), showDevice: a.output == AudioOutput.hub ? a.device : null)) o.name,
    ];
  }

  @override
  Future<void> openFolder(String path) async {
    if (options.smoke) return;
    try {
      if (Platform.isWindows) {
        await Process.start('explorer.exe', [path]);
      } else {
        await Process.start(Platform.isMacOS ? 'open' : 'xdg-open', [path]);
      }
    } catch (err) {
      engine.reportAlarm(Msg('text', '$path: $err'));
    }
  }

  @override
  Future<void> editFile(String path) async {
    if (path == musicListPath) return openMusicList();
    if (options.smoke) return;
    try {
      await Process.start(Platform.isWindows ? 'notepad.exe' : (Platform.isMacOS ? 'open' : 'xdg-open'), [path]);
    } catch (err) {
      engine.reportAlarm(Msg('text', '$path: $err'));
    }
  }

  // ---- 0.35.0 (P12b, ADR-0027 point 6): the hall's sound processor ---------------------------------

  /// The open show's venue's processor (no engine when the venue has no route, or in a rehearsal: a
  /// rehearsal never touches the hall's sound).
  late final SoundController sound = SoundController(onResult: _soundResult);
  String _soundKey = '';

  Future<void> _soundForShow() async {
    final v = engine.show.venue?.venue;
    final c = v?.soundConfig ?? const SoundConfig();
    final key = '${v?.id}|${jsonEncode(c.json)}|${options.rehearsal}';
    if (key == _soundKey) return;
    _soundKey = key;
    final d = options.smoke || options.rehearsal ? null : soundDriverFor(c);
    await sound.setEngine(d == null ? null : SoundEngine(config: c, driver: d));
    recorder.note('sound_route', {'venue': v?.id, 'via': c.via.json, if (options.rehearsal) 'rehearsal': true});
  }

  /// What became of a sound command: the log; a failure or a mismatch: an alarm and the prompt to do it by
  /// hand (a mismatch is never sent again upward).
  void _soundResult(SoundResult r, String what, String why) {
    final so = strings.so;
    recorder.note('sound', {
      'what': what,
      'why': why,
      'level': r.level,
      if (r.refused != null) 'refused': r.refused,
      if (r.failed != null) 'failed': r.failed,
      if (r.mismatch != null) 'mismatch': r.mismatch,
      if (r.steps > 0) 'steps': r.steps,
    });
    if (r.failed != null) {
      prompts.show(so.failed(what, strings.msg(r.failed!)), title: so.routeHeading);
      engine.reportAlarm(Msg('app.sound_failed', 'Sound processor ($what): ${r.failed!.en}', {'what': what, 'error': r.failed}));
    } else if (r.mismatch != null) {
      prompts.show(so.mismatch(strings.msg(r.mismatch!)), title: so.routeHeading);
      engine.reportAlarm(Msg('app.sound_failed', 'Sound processor ($what): ${r.mismatch!.en}', {'what': what, 'error': r.mismatch}));
    } else if (why == 'operator' && r.ok) {
      playback.message = so.done(what, r.level);
    }
  }

  // ---- 0.34.0 (P12a, ADR-0027 point 5): the hall's lights ------------------------------------------

  /// The open show's venue's lights (a by-hand engine when the venue has no route).
  late final LightsController lights = LightsController(onResult: _lightsResult);
  String _lightsKey = '';

  String get _lightsStatePath => '$stateDir${_sep}lights-state.json';

  /// The engine for the open show's venue, made again when the venue or its lights change.
  Future<void> _lightsForShow() async {
    final sv = engine.show.venue;
    final v = sv?.venue;
    final c = v?.lightsConfig ?? const LightsConfig();
    final secret = v == null ? null : venueLibrary.secret(v.id, c.via == LightsVia.hue ? LightsConfig.hueKeyKey : LightsConfig.tokenKey);
    final key = '${v?.id}|${jsonEncode(c.json)}|${secret == null ? '' : 's'}|${options.rehearsal}';
    if (key == _lightsKey && lights.engine != null) return;
    _lightsKey = key;
    final out = options.smoke ? PromptLightsOutput() : lightsOutputFor(c, secret: secret, rehearsal: options.rehearsal);
    await lights.setEngine(LightsEngine(config: c, output: out), venue: v?.name ?? '');
    recorder.note('lights_route', {'venue': v?.id, 'via': c.via.json, if (options.rehearsal) 'rehearsal': true});
  }

  /// The scene that was on when the app stopped (a crash), sent again: within 2 h, the same venue.
  Future<void> _lightsResume() async {
    try {
      final f = File(_lightsStatePath);
      if (!f.existsSync()) return;
      final j = jsonDecode(f.readAsStringSync());
      if (j is! Map<String, Object?>) return;
      final at = DateTime.tryParse('${j['at']}');
      if (at == null || clocks.nowUtc().difference(at) > const Duration(hours: 2)) return;
      if (j['venue'] != engine.show.venue?.id || j['clean'] == true) return;
      final st = j['state'];
      if (st is Map<String, Object?>) await lights.reapply(st);
    } catch (_) {}
  }

  void _lightsState({bool clean = false}) {
    if (options.smoke) return;
    try {
      writeFileAtomicSync(_lightsStatePath, jsonEncode({
        'venue': engine.show.venue?.id,
        'state': lights.engine?.state,
        'at': clocks.nowUtc().toIso8601String(),
        'clean': clean,
      }));
    } catch (_) {}
  }

  /// What became of a lights cue: the log, the operator line; a failure: the prompt "do it by hand" and
  /// an alarm; the by-hand route: the prompt with what to do.
  void _lightsResult(LightsResult r, String why) {
    final li = strings.li;
    final name = r.scene == null ? li.lightsUp : li.sceneName(r.scene!);
    recorder.note('lights', {
      'scene': r.scene?.json ?? 'lights_up',
      'level': r.level,
      'why': why,
      if (r.refused != null) 'refused': r.refused,
      if (r.failed != null) 'failed': r.failed,
      if (r.byHand) 'by_hand': true,
      ...r.sent,
    });
    if (r.failed != null) {
      prompts.show(li.failed(name, r.level, strings.msg(r.failed!)), title: li.lightsUp);
      engine.reportAlarm(Msg('app.lights_failed', 'House lights ($name): ${r.failed!.en}', {'scene': name, 'error': r.failed}));
    } else if (r.byHand) {
      prompts.show(r.scene == null ? li.byHandUp : li.byHand(name, r.level), title: li.lightsUp);
    } else if (r.refused != null) {
      if (why == 'operator') playback.message = li.heldRefused;
    } else {
      playback.message = r.scene == null ? li.upSent : li.sent(name, r.level, (r.sent['fade_s'] as num?)?.toDouble() ?? 0);
    }
    _lightsState(clean: why == 'quit');
  }

  /// The show's events and the scenes (the venue's `auto`, a route that sends): a film starts: film (a
  /// pre-show's film: pre-show); an intermission: intermission (a pre-show's first entry: walk-in, its
  /// others: pre-show); a film ends with nothing after it by itself, or a stop: end.
  void _lightsOnEvent(ShowEvent e) {
    if (!lights.sends || !lights.config.auto) return;
    final s = lightsSceneFor(e, engine.show.items);
    if (s != null && s != lights.scene) unawaited(lights.cue(s, why: 'auto'));
  }

  // ---- 0.33.0 (P11y, ADR-0027 point 3): pre-show templates -----------------------------------------

  /// The templates of this laptop (`<state folder>/templates`), a venue's own copies under its id.
  final PreShowLibrary preShowLibrary;

  /// Each feature's pre-show as the last expansion planned it (the checks, the run sheet).
  @override
  List<PreShowPlan> preShowPlans = const [];
  bool _expanding = false;
  bool _preShowPending = false;

  @override
  PreShowLibrary? get preShows => preShowLibrary;

  /// What the expansion needs: the templates (the venue's own copy first), the festival's language,
  /// the venue's name and the kit's words for the placeholders.
  PreShowContext _preShowContext(Show show) {
    final kv = kit.view;
    final names = [for (final b in kv.hub?.broadcasts ?? const <HubBroadcast>[]) if (b.name.isNotEmpty) b.name];
    return PreShowContext(
      templates: (id, venue) => preShowLibrary.template(id, venue: venue),
      lang: festivalLanguageOf(show) == 'eng' ? 'en' : 'el',
      venueId: show.venue?.id,
      venueName: show.venue?.found == true ? show.venue!.name : _venue?.name,
      auracastNames: names.join(', '),
      wifiName: _venue?.wifiName,
      appUrl: _venue?.url,
    );
  }

  /// The open show's pre-shows expanded again (written as one edit when something changes). Refused
  /// while it would change a loaded film: tried again once nothing is loaded.
  Future<void> _expandPreShows() async {
    final p = engine.state.showPath;
    if (p == null) return;
    if (_expanding) {
      _preShowPending = true;
      return;
    }
    _expanding = true;
    _preShowPending = false;
    try {
      await edits.flush();
      final root = ShowFile.readRawSync(p);
      final show = ShowFile.parse(ShowFile.encodeRaw(root), baseDir: File(p).absolute.parent.path);
      final r = expandPreShows(root, show, _preShowContext(show));
      preShowPlans = r.plans;
      final next = r.root;
      if (next == null) return;
      try {
        await apply(ReplaceItems([for (final x in next['items']! as List) x as Map<String, Object?>]));
        recorder.note('pre_show_expanded', {'features': [for (final x in r.plans) x.featureId]});
      } on EngineRefused catch (e) {
        _preShowPending = true;
        recorder.note('pre_show_waits', {'reason': e.reason, 'msg': e.msg});
      }
    } on ShowFileException {
      return;
    } finally {
      _expanding = false;
    }
  }

  // ---- 0.33.0 (P11y, ADR-0027 point 2): programme and playlist files --------------------------------

  @override
  Future<String?> pickImportFile({required bool playlist}) async {
    if (options.smoke) return null;
    final f = await openFile(
      confirmButtonText: strings.openButton,
      acceptedTypeGroups: [
        playlist
            ? XTypeGroup(label: strings.pg.playlistFiles, extensions: playlistReadExtensions)
            : XTypeGroup(label: strings.pg.programmeFiles, extensions: const ['csv', 'txt', 'tsv', 'xlsx', 'ics']),
      ],
    );
    return f?.path;
  }

  @override
  Future<String?> pickFolder({String? initial}) async {
    if (options.smoke) return null;
    return getDirectoryPath(initialDirectory: initial ?? engine.show.baseDir, confirmButtonText: strings.pg.chooseFolder);
  }

  @override
  Future<String?> pickSaveFile(String suggestedName, List<String> extensions, {String? label}) async {
    if (options.smoke) return null;
    final loc = await getSaveLocation(
      suggestedName: suggestedName,
      initialDirectory: engine.show.baseDir,
      acceptedTypeGroups: [XTypeGroup(label: label ?? extensions.first.toUpperCase(), extensions: extensions)],
    );
    if (loc == null) return null;
    final p = File(loc.path).absolute.path;
    return extensions.any((e) => p.toLowerCase().endsWith('.$e')) ? p : '$p.${extensions.first}';
  }

  @override
  Future<void> writeTextFile(String path, String text) => writeFileAtomic(path, text);

  @override
  String? pdfProblem;

  /// Microsoft Edge (every Windows 10 and 11 has it), for the printable pages as PDF.
  static String? _edge() {
    for (final p in [
      r'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
      r'C:\Program Files\Microsoft\Edge\Application\msedge.exe',
    ]) {
      if (File(p).existsSync()) return p;
    }
    return null;
  }

  @override
  Future<String?> pdfOf(String htmlPath) async {
    pdfProblem = null;
    final edge = Platform.isWindows ? _edge() : null;
    if (edge == null) {
      pdfProblem = strings.pg.noEdge;
      return null;
    }
    final pdf = '${htmlPath.replaceAll(RegExp(r'\.html?$', caseSensitive: false), '')}.pdf';
    try {
      final r = await Process.run(edge, [
        '--headless',
        '--disable-gpu',
        '--no-pdf-header-footer',
        '--print-to-pdf=$pdf',
        Uri.file(htmlPath, windows: true).toString(),
      ]).timeout(const Duration(seconds: 60));
      if (File(pdf).existsSync()) return pdf;
      pdfProblem = 'msedge ${r.exitCode}: ${r.stderr}'.trim();
    } catch (e) {
      pdfProblem = '$e';
    }
    return null;
  }

  @override
  Future<void> openShowFile(String path) async {
    if (engine.state.locked) throw EngineRefused(strings.lockedForShows(PlayerAction.openShow));
    await edits.flush();
    await _openShowAt(path);
  }

  /// A template's library changed: the open show's pre-shows follow (and the checks).
  @override
  Future<void> preShowsChanged(String id, String how) async {
    recorder.note('pre_show_library', {'id': id, 'how': how});
    await _expandPreShows();
    unawaited(checks.run());
  }

  /// A pre-show template's entry begins (an intermission item with `prompt` / `announce`): the prompt on
  /// the operator screen, the recorded announcement (a sequence of the voice library, or one line).
  void _preShowEntryBegins(ShowEvent e) {
    final prompt = e.data['prompt'];
    final title = '${e.data['title'] ?? ''}';
    if (prompt is String && prompt.isNotEmpty) prompts.show(prompt, title: title);
    final a = e.data['announce'];
    if (a is String && a.isNotEmpty) {
      final lines = voiceSequence(a)?.lines ?? (voiceLineDef(a) == null ? null : [a]);
      if (lines == null) {
        engine.reportAlarm(Msg('app.pre_show_announce', 'The pre-show announcement "$a" is not in the voice library', {'id': a}));
        return;
      }
      unawaited(() async {
        try {
          await _announce('pre_show:$a', lines, auto: true);
        } on EngineRefused catch (x) {
          engine.reportAlarm(x.msg);
        } catch (x) {
          engine.reportAlarm(Msg('text', '$x'));
        }
      }());
    }
  }

  // ---- 0.32.0 (P11x, ADR-0027): venue profiles -----------------------------------------------------

  /// This laptop's venues (`<state folder>/venues`).
  final VenueLibrary venueLibrary;

  @override
  VenueLibrary? get venues => venueLibrary;

  @override
  Msg? get venueBlocked => engine.venueSwitchBlocked();

  /// A venue of the library was saved, imported or removed: logged; the open show that uses it reads
  /// it again (never while a film is loaded or armed: the Settings refuse that first), and the pre-show
  /// checks run again (as at a venue switch).
  @override
  Future<void> venueChanged(String id, String how) async {
    final v = venueLibrary.venue(id);
    recorder.note('venue_library', {'id': id, 'how': how, if (v != null) 'name': v.name});
    final p = engine.state.showPath;
    if (p == null || engine.show.venue?.id != id) return;
    if (engine.venueSwitchBlocked() != null) return;
    await _openShowAt(p);
  }

  @override
  Future<String?> pickVenueFile() async {
    if (options.smoke) return null;
    final f = await openFile(
      confirmButtonText: strings.openButton,
      acceptedTypeGroups: [XTypeGroup(label: strings.ve.venueFiles, extensions: const ['json'])],
    );
    return f?.path;
  }

  @override
  Future<String?> pickVenueExport(String suggestedName) async {
    if (options.smoke) return null;
    final loc = await getSaveLocation(
      suggestedName: suggestedName,
      acceptedTypeGroups: [XTypeGroup(label: strings.ve.venueFiles, extensions: const ['json'])],
    );
    if (loc == null) return null;
    final p = File(loc.path).absolute.path;
    return p.toLowerCase().endsWith('.json') ? p : '$p${VenueFile.suffix}';
  }

  @override
  bool get pinGiven => _kitControl?.pin != null;

  @override
  void forgetPin() => _kitControl?.forgetPin();

  @override
  Future<void> openMusicList() async {
    if (options.smoke) return;
    try {
      if (!File(musicListPath).existsSync()) await loadMusicList();
      if (Platform.isWindows) {
        await Process.start('notepad.exe', [musicListPath]);
      } else {
        await Process.start(Platform.isMacOS ? 'open' : 'xdg-open', [musicListPath]);
      }
    } catch (err) {
      engine.reportAlarm(Msg('text', '$musicListPath: $err'));
    }
  }

  // ---- PlayerCommands ---------------------------------------------------------------------------------

  @override
  bool needsConfirmation(PlayerAction a) => engine.needsConfirmation(a);

  @override
  void select(int index) => engine.select(index);

  @override
  Future<void> cue(int index) async {
    recorder.action(PlayerAction.cueSelected, item: index);
    try {
      await engine.cue(index);
    } on EngineRefused catch (e) {
      recorder.refused(PlayerAction.cueSelected, e.msg);
      rethrow;
    }
  }

  @override
  Future<void> playNow(int index) async {
    recorder.action(PlayerAction.playNow, item: index);
    try {
      await engine.playNow(index);
    } on EngineRefused catch (e) {
      recorder.refused(PlayerAction.playNow, e.msg);
      rethrow;
    }
  }

  @override
  void note(String type, Map<String, Object?> data) => recorder.note(type, data);

  @override
  void clearAlarms() => engine.clearAlarms();

  // ---- the Resolve keys on the program and the projector window (P11b) ------------------------------

  @override
  Future<void> program(ViewerAction a, ProgramContext c) async {
    final st = engine.state;
    if (a == ViewerAction.clearBoth) {
      await engine.clearInPoint();
      await engine.clearOutPoint();
      recorder.note('program_key', {'key': a.name, 'item': st.itemIndex});
      return;
    }
    final refusal = programSeekRefusal(st, c);
    if (refusal != null) throw EngineRefused.of(refusal);
    final item = st.item!;
    final r = st.rate ?? fallbackRate;
    double frameOf(double t) => frameStartMs(frameAt(t, r), r);
    switch (a) {
      case ViewerAction.frameBack || ViewerAction.frameForward:
        await engine.programStep(a == ViewerAction.frameForward ? 1 : -1);
      case ViewerAction.secondBack || ViewerAction.secondForward:
        final f = frameAt(st.position, r) + ((a == ViewerAction.secondForward ? 1 : -1) * r.fps).round();
        await engine.programSeekTo(frameStartMs(f < 0 ? 0 : f, r));
      case ViewerAction.toStart:
        await engine.programSeekTo(0);
      case ViewerAction.toEnd:
        final d = st.duration;
        if (d == null) throw EngineRefused.of(const Msg('engine.length_unknown', 'The film\'s length is not known yet.'));
        await engine.programSeekTo(lastFrameAt(d, r));
      case ViewerAction.goToIn:
        if (item.inS == null) throw EngineRefused.of(const Msg('source.no_in', 'This film has no in point: it starts at its beginning.'));
        await engine.programSeekTo(item.inS!);
      case ViewerAction.goToOut:
        if (item.outS == null) throw EngineRefused.of(const Msg('source.no_out', 'This film has no out point: it plays to its end.'));
        await engine.programSeekTo(frameOf(item.outS! - 0.5 / r.fps));
      default:
        return;
    }
    recorder.note('program_key', {'key': a.name, 'item': st.itemIndex, 'position': engine.state.position});
  }

  @override
  Future<void> programSeek(double t, ProgramContext c) async {
    final st = engine.state;
    final refusal = programSeekRefusal(st, c);
    if (refusal != null) throw EngineRefused.of(refusal);
    final r = st.rate ?? fallbackRate;
    await engine.programSeekTo(frameStartMs(frameAt(t, r), r));
    recorder.note('program_key', {'key': 'scrub', 'item': st.itemIndex, 'position': engine.state.position});
  }

  @override
  Future<void> setProjectorFullScreen(bool on) => engine.setProjectorFullScreen(on);

  @override
  Future<void> restoreProjectorWindow() => engine.restoreProjectorWindow();

  // ---- the intermission (P11c) ------------------------------------------------------------------------

  @override
  Future<void> intermissionNow({required int lengthS, required IntermissionEnd end}) async {
    recorder.action(PlayerAction.intermissionNow, item: engine.state.itemIndex);
    try {
      await engine.intermissionNow(lengthS: lengthS, end: end);
    } on EngineRefused catch (e) {
      recorder.refused(PlayerAction.intermissionNow, e.msg);
      rethrow;
    }
  }

  @override
  Future<void> moveIntermissionEnd(Duration delta) async => engine.moveIntermissionEnd(delta);

  @override
  Future<void> setIntermissionEnd(IntermissionEnd end) async => engine.setIntermissionEnd(end);

  @override
  Future<CutAnalysis> findCuts(String film, double cutS, {required FrameRate rate, int aid = 1, double? duration}) =>
      // Lighter while a film plays to the audience (one decoding thread); below-normal priority always.
      CutFinder(mpvPath: mpv.path, workDir: '$stateDir${_sep}cuts', threads: engine.state.filmPlaying ? 1 : 2)
          .find(film, cutS, rate: rate, aid: aid, duration: duration);

  // ---- the source viewer (P11b) ---------------------------------------------------------------------

  late final SourceEngine sourceEngine;
  late final SourceController source;

  /// The source viewer's mpv: its window in the operator window, its sound on a laptop output that is
  /// not the hub's card (found at each start), its log next to the projector mpv's.
  Future<SourceLaunch> _sourceLaunch() async {
    final wid = await source.surface?.create();
    AudioEndpoint? out;
    try {
      out = sourceSoundDevice(await system.audioEndpoints(),
          showDevice: engine.show.audio.device, preferred: workspace.state.laptopOutput);
    } catch (_) {
      out = null;
    }
    sourceEngine.setSoundDevice(out?.name);
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp = '${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}${two(now.second)}';
    recorder.note('source_start', {'window': wid != null, 'sound': out?.name});
    return SourceLaunch(
      ipcPath: defaultSourceIpcPath(),
      wid: wid,
      audioDevice: out?.id,
      logFile: '$stateDir${_sep}logs${_sep}mpv-source-$stamp.log',
    );
  }

  /// A film opened in the source viewer: the Preview panel (its home) shows, open (and nothing
  /// maximised over it).
  void _showSourcePanel() {
    final st = workspace.state;
    if (st.maximised != null && st.maximised != PanelId.preview) workspace.apply(const RestoreMaximised());
    if (!workspace.state.layout.isVisible(PanelId.preview)) workspace.apply(const SetPanelVisible(PanelId.preview, true));
    if (workspace.state.layout.isCollapsed(PanelId.preview)) workspace.apply(const ToggleCollapsed(PanelId.preview));
  }

  @override
  Future<void> perform(PlayerAction a) async {
    if (!const {PlayerAction.help, PlayerAction.selectUp, PlayerAction.selectDown, PlayerAction.checks}.contains(a)) {
      recorder.action(a, item: engine.state.itemIndex ?? engine.state.selected);
    }
    try {
      await _perform(a);
    } on EngineRefused catch (e) {
      recorder.refused(a, e.msg);
      rethrow;
    }
  }

  Future<void> _perform(PlayerAction a) async {
    switch (a) {
      case PlayerAction.playPause:
        await engine.playPause();
      case PlayerAction.stopToBlack:
        await engine.stopToBlack();
        // 0.34.0 (P12a): a stop never leaves the hall dark.
        unawaited(lights.endOfShow(why: 'stop'));
      case PlayerAction.lightsUp:
        final r = await lights.lightsUp();
        if (r == null) throw EngineRefused(strings.li.byHandUp);
      case PlayerAction.lightsRelease:
        lights.release();
        playback.message = strings.li.released;
      // 0.56.2 (F01): the screen's own (action_runner.dart): no engine command
      case PlayerAction.dismissWarnings:
        return;
      case PlayerAction.blackout:
        await _blackout(keepSound: true);
      case PlayerAction.blackoutSilent:
        await _blackout(keepSound: false);
      case PlayerAction.holding:
        await engine.showHolding();
      case PlayerAction.next:
        await engine.next();
      case PlayerAction.cueSelected:
        await engine.cue(engine.state.selected);
      case PlayerAction.openKit:
        final url = engine.show.kitUrl;
        if (url == null) throw EngineRefused(strings.kitNone);
        await openInBrowser(url);
      case PlayerAction.openShow:
        await _openShow();
      case PlayerAction.quit || PlayerAction.quitCloseProjector:
        // 0.56.5 (F13): the operator chose whether the projector (mpv) closes too
        _closeProjectorOnQuit = a == PlayerAction.quitCloseProjector;
        await edits.flush();
        recorder.appExit();
        await _writeReport();
        await dispose();
        exit(0);
      case PlayerAction.report:
        final html = await _writeReport();
        if (html == null) throw EngineRefused(strings.reportFailed);
        await openInBrowser(Uri.file(html));
      case PlayerAction.toggleArm:
        scheduler.toggleArm();
      case PlayerAction.dismiss:
        // 0.18.0: Esc takes a setup pattern or a sound check down first.
        if (engine.state.output == Output.test) {
          await engine.endTest();
          return;
        }
        final offer = playback.resumeOffer;
        if (offer != null) {
          playback.resumeOffer = null;
          recorder.itemNote('resume_declined', offer.index, {'position': offer.position});
        } else {
          scheduler.acknowledge();
        }
      case PlayerAction.resume:
        final offer = playback.resumeOffer;
        if (offer == null) throw EngineRefused(strings.nothingToResume);
        // By its id: the playlist may have been edited since the offer (P3b).
        final index = engine.show.items.indexWhere((it) => it.id == offer.id);
        if (index < 0) throw EngineRefused(strings.nothingToResume);
        await engine.resumeAt(index, offer.position);
        playback.resumeOffer = null;
        recorder.itemNote('resume', offer.index, {'position': offer.position});
      case PlayerAction.subBottomEarlier:
        await engine.nudgeSubDelay(SubRole.bottom, -0.1);
      case PlayerAction.subBottomLater:
        await engine.nudgeSubDelay(SubRole.bottom, 0.1);
      case PlayerAction.subTopEarlier:
        await engine.nudgeSubDelay(SubRole.top, -0.1);
      case PlayerAction.subTopLater:
        await engine.nudgeSubDelay(SubRole.top, 0.1);
      case PlayerAction.subBottomToggle:
        await engine.toggleSub(SubRole.bottom);
      case PlayerAction.subTopToggle:
        await engine.toggleSub(SubRole.top);
      case PlayerAction.setIn:
        await engine.setInPoint();
      case PlayerAction.setOut:
        await engine.setOutPoint();
      case PlayerAction.clearIn:
        await engine.clearInPoint();
      case PlayerAction.clearOut:
        await engine.clearOutPoint();
      case PlayerAction.jumpOut10:
        await engine.jumpBeforeOut(10);
      case PlayerAction.jumpOut20:
        await engine.jumpBeforeOut(20);
      case PlayerAction.jumpOut30:
        await engine.jumpBeforeOut(30);
      case PlayerAction.monitor:
        await monitor.toggle();
      case PlayerAction.help || PlayerAction.selectUp || PlayerAction.selectDown || PlayerAction.checks:
        break; // the screen does these
      case PlayerAction.addFilms || PlayerAction.removeItem || PlayerAction.moveUp || PlayerAction.moveDown ||
            PlayerAction.editItem || PlayerAction.newShow || PlayerAction.saveShowAs || PlayerAction.showSettings:
        break; // the editor's dialogs, then EditCommands below
      case PlayerAction.kitOnAir || PlayerAction.kitShowMode || PlayerAction.kitPresentation:
        break; // the kit's dialogs, then KitCommands above
      case PlayerAction.joinParts || PlayerAction.addIntermission || PlayerAction.intermissionNow ||
            PlayerAction.intermissionLater || PlayerAction.intermissionEarlier:
        break; // P11c: the screen's dialogs, then the editor and the intermission commands above
      case PlayerAction.selectExtendUp || PlayerAction.selectExtendDown || PlayerAction.selectAll || PlayerAction.autoPlayAll ||
            PlayerAction.resetRehearsal:
        break; // P11e: the screen's selection, then the editor's commands
      case PlayerAction.playNow:
        await engine.playNow(engine.state.selected);
      case PlayerAction.playNext || PlayerAction.itemMenu:
        break; // P11t: the screen's menu and the editor's commands
      case PlayerAction.ackPrompt:
        if (prompts.acknowledge() == null) throw EngineRefused(strings.noPrompt);
    }
  }

  Future<void> _openShow() async {
    await edits.flush();
    final f = await openFile(
      confirmButtonText: strings.openButton,
      acceptedTypeGroups: [XTypeGroup(label: strings.showFiles, extensions: const ['json'])],
    );
    if (f == null) return;
    await _openShowAt(f.path);
  }

  /// Opens the show file at [p] (Ctrl+O, a new show, Save as): the engine, the day's log, the kit,
  /// mpv's outputs when they differ, the checks.
  Future<void> _openShowAt(String p) async {
    // 0.57.0 (E): the same show file while a film is loaded: read again, the film keeps playing (another one stays refused)
    final open = engine.state.showPath;
    if (engine.state.locked && open != null && File(p).absolute.path.toLowerCase() == File(open).absolute.path.toLowerCase()) {
      return _reloadWhileLoaded(open);
    }
    final show = await _withHub(_thisRun(await ShowFile.load(p)));
    final path = File(p).absolute.path;
    await engine.loadShow(show, path: path);
    showDisk.remember(path);
    playback.showFileChanged = false;
    _openDay(engine.show, path);
    recorder.showOpened(engine.show, path: path, day: scheduler.view.day);
    try {
      await File('$stateDir${_sep}last-show.txt').writeAsString(path);
    } catch (_) {}
    _startKit();
    _locate();
    _startProjector();
    unawaited(_lightsForShow());
    unawaited(_soundForShow());
    workspace.showOpened(path, show.layout);
    unawaited(_startRemote());
    final sup = supervisor;
    final cfg = sup?.config;
    if (sup != null && cfg != null && (cfg.projector != show.projector || cfg.audio != show.audio)) {
      // Another display or audio output: mpv restarts (never while a film plays: the lock).
      await engine.changeOutputs(() async => sup.restartWith(await _launchConfigPlaced()));
    }
    unawaited(() async {
      await _liveFromSureVersions();
      await _expandPreShows();
      await checks.run();
    }());
  }

  // ---- EditCommands: the playlist editor (P3b, the design notes of the player "Playlist editing") ---------------

  @override
  Future<void> revealFile(String path) async {
    if (options.smoke) return;
    recorder.note('show_in_folder', {'path': path});
    try {
      if (Platform.isWindows) {
        // (explorer takes "/select," and the path as two arguments; Dart quotes a path with spaces)
        await Process.start('explorer.exe', ['/select,', path]);
      } else {
        await Process.start(Platform.isMacOS ? 'open' : 'xdg-open', [File(path).parent.path]);
      }
    } catch (err) {
      engine.reportAlarm(Msg('text', '$path: $err'));
    }
  }

  @override
  Future<List<String>> pickFiles(PickKind kind, {bool multiple = false}) async {
    final groups = switch (kind) {
      PickKind.films => [
          XTypeGroup(label: strings.filmFiles, extensions: filmExtensions),
          // 0.42.2 (P12k): a DCP's file picked here adds its folder as one DCP item (editor_actions.dart addPaths)
          XTypeGroup(label: strings.dcp.pickFilter, extensions: const ['mxf', 'xml']),
          XTypeGroup(label: strings.allFiles),
        ],
      PickKind.subtitles => [XTypeGroup(label: strings.subtitleFiles, extensions: subtitleExtensions)],
      PickKind.picture => [XTypeGroup(label: strings.pictureFiles, extensions: pictureExtensions)],
      PickKind.music => [XTypeGroup(label: strings.musicFiles, extensions: musicExtensions)],
    };
    final dir = engine.show.baseDir;
    if (multiple) {
      final fs = await openFiles(acceptedTypeGroups: groups, initialDirectory: dir);
      return [for (final f in fs) File(f.path).absolute.path];
    }
    final f = await openFile(acceptedTypeGroups: groups, initialDirectory: dir);
    return f == null ? const [] : [File(f.path).absolute.path];
  }

  /// The films' subtitle tracks read for the item editor (P10), by path, with the size and the
  /// modification time they were read at.
  final _filmTracks = <String, ({int size, DateTime modified, List<FilmSubTrack> tracks})>{};

  @override
  Future<FilmTracks> filmTracks(String path, {bool read = false}) async {
    String n(String p) => Platform.isWindows ? p.replaceAll('/', r'\').toLowerCase() : p;
    final st = engine.state;
    final loaded = st.item;
    if (st.output == Output.film && loaded != null && n(engine.show.resolve(loaded.film)) == n(path)) {
      return FilmTracks(st.filmSubs);
    }
    final f = File(path);
    final FileStat stat;
    try {
      stat = f.statSync();
    } catch (e) {
      return FilmTracks.error('$e');
    }
    if (stat.type == FileSystemEntityType.notFound) return FilmTracks.error(strings.notFoundShort);
    final known = _filmTracks[n(path)];
    if (known != null && known.size == stat.size && known.modified == stat.modified) return FilmTracks(known.tracks);
    if (st.output == Output.film && !read) return const FilmTracks.notRead();
    final info = (await MpvMediaProbe(mpvPath: mpv.path).probe([path])).firstOrNull;
    if (info == null) return FilmTracks.error(strings.notFoundShort);
    if (info.error != null) return FilmTracks.error(info.error!);
    _filmTracks[n(path)] = (size: stat.size, modified: stat.modified, tracks: info.subs);
    return FilmTracks(info.subs);
  }

  // ---- P11l: the film's sound versions and subtitles (media's recogniser) ---------------------------

  /// media's rules (tools/media/tracks_rules.json: the package's data folder, or the repo), read once.
  TrackRules? _trackRules;
  String? _trackRulesError;

  TrackRules? get trackRules {
    if (_trackRules != null || _trackRulesError != null) return _trackRules;
    final p = findTrackRules();
    if (p == null) {
      _trackRulesError = strings.tk.rulesMissing;
      return null;
    }
    try {
      return _trackRules = TrackRules.load(p);
    } on TrackRulesException catch (e) {
      _trackRulesError = '$e';
      return null;
    }
  }

  final _filmProposals = <String, ({int size, DateTime modified, String key, FilmTracksRead read})>{};

  @override
  Future<FilmTracksRead> readFilmTracks(String path, {bool read = false, List<String> subFiles = const [], String? hall}) async {
    String n(String p) => Platform.isWindows ? p.replaceAll('/', r'\').toLowerCase() : p;
    final rules = trackRules;
    if (rules == null) return FilmTracksRead.error(_trackRulesError ?? strings.tk.rulesMissing);
    final FileStat stat;
    try {
      stat = File(path).statSync();
    } catch (e) {
      return FilmTracksRead.error('$e');
    }
    if (stat.type == FileSystemEntityType.notFound) return FilmTracksRead.error(strings.notFoundShort);
    // 0.56.4 (F21): a confirmed film's own hall language plans its proposal (null or the show's: the show's)
    final own = hall == null || hall == hallLanguageOf(engine.show) ? null : hall;
    final known = _filmProposals[n(path)];
    if (known != null && known.size == stat.size && known.modified == stat.modified && known.key == _proposalKey(subFiles, hall: own)) return known.read;
    // The same rule as the film's subtitle tracks (P10): nothing is read by itself while a film is on.
    if (engine.state.output == Output.film && !read) return const FilmTracksRead.notRead();
    try {
      // 0.56.4 (F24, our card of 2026-11-18): the film on the projector is never read again while it is loaded (a
      // Confirm or a hall-language save during Hills re-read it, and its sound stalled 300-520 ms each time): its proposal
      // comes from the disk cache alone (no film check, no ffprobe, no mpv probe), else "not read" until it ends
      if (isLoadedFilm(engine.state, path)) {
        try {
          return (await _readFilm(path, subFiles: subFiles, hall: own, quiet: true)).read;
        } on FilmReadException catch (e) {
          log.write('film_tracks_held', {'film': path, 'why': e.message});
          return const FilmTracksRead.notRead();
        }
      }
      // 0.56.4 (F21): a hall of the film's own: its own read (the disk cache; the background check keeps the show's)
      if (own != null) return (await _readFilm(path, subFiles: subFiles, hall: own)).read;
      // 0.38.0 (P12e): the one read shared with the background checks (the disk cache: no read when kept)
      return (await filmChecks.read(path, subFiles: subFiles, force: true)).read;
    } on Object catch (e) {
      return FilmTracksRead.error(e is FilmReadException ? e.message : '$e');
    }
  }

  String _proposalKey(List<String> subFiles, {String? hall}) {
    final show = engine.show;
    return '${hall ?? hallLanguageOf(show)}|${show.audio.channels}|${usbLayoutOf(show)}|${showVenueOf(show)}|${festivalLanguageOf(show)}|${subFiles.join('|')}';
  }

  /// 0.38.0 (P12e): the films' reads kept across restarts (`<state>/film-reads`).
  late final FilmReadCache _filmReads = FilmReadCache('$stateDir${_sep}film-reads');

  /// 0.38.0 (P12e): Check film by itself (the playlist's spinners and badges), and every read of a film.
  late final FilmChecks filmChecks = FilmChecks(FilmChecksHost(
    state: () => engine.state,
    read: _readFilm,
    showMode: () => showMode.on,
    log: log.write,
  ));

  /// One film read: the cache, else ffprobe and one ffmpeg pass (low priority, [progress], [cancel]); mpv's
  /// subtitle tracks; the proposal (P11l).
  Future<({FilmTracksRead read, CachedFilmRead? film})> _readFilm(String path,
      {List<String> subFiles = const [], void Function(double fraction)? progress, FilmPassCancel? cancel, String? hall, bool quiet = false}) async {
    String n(String p) => Platform.isWindows ? p.replaceAll('/', r'\').toLowerCase() : p;
    final rules = trackRules;
    if (rules == null) return (read: FilmTracksRead.error(_trackRulesError ?? strings.tk.rulesMissing), film: null);
    final FileStat stat;
    try {
      stat = File(path).statSync();
    } catch (e) {
      return (read: FilmTracksRead.error('$e'), film: null);
    }
    if (stat.type == FileSystemEntityType.notFound) return (read: FilmTracksRead.error(strings.notFoundShort), film: null);
    final show = engine.show;
    final reader = FilmTrackReader.find(rules: rules, mpvPath: mpv.path);
    final ({FilmRecognition res, CachedFilmRead? read, bool fromCache}) fast;
    try {
      fast = await reader.readFast(path,
          subFiles: subFiles, cache: _filmReads, progress: progress, cancel: cancel, now: () => clocks.nowUtc().toIso8601String(), cacheOnly: quiet);
    } on FilmReadException catch (e) {
      // 0.56.4 (F24): a quiet read of the loaded film never read before: said to the caller (it answers "not read")
      if (quiet) rethrow;
      return (read: FilmTracksRead.error(e.message), film: null);
    }
    final res = fast.res;
    MasterTracks? master;
    final notes = <String>[];
    try {
      master = MasterTracks.besideFilm(path);
    } on FormatException catch (e) {
      notes.add(e.message);
    }
    // mpv's subtitle tracks (P10): kept with the read
    List<FilmSubTrack>? mpvSubs;
    final kept = fast.read?.mpvSubs;
    if (kept != null) {
      mpvSubs = [for (final j in kept) ?FilmSubTrack.fromJson(j)];
    } else if (!quiet) {
      // (0.56.4, F24: never a second mpv on the loaded film: a quiet read goes without mpv's subtitle tracks)
      final ft = await filmTracks(path, read: true);
      if (ft.error == null && !ft.notRead) {
        mpvSubs = ft.tracks;
        final c = fast.read;
        if (c != null) {
          c.mpvSubs = [for (final t in ft.tracks) t.toJson()];
          _filmReads.save(path, c);
        }
      }
    }
    var p = buildProposal(path, res, rules,
        master: master,
        mpvSubs: mpvSubs,
        channels: show.audio.channels,
        hall: hall ?? hallLanguageOf(show),
        layout: usbLayoutOf(show),
        venue: showVenueOf(show),
        festival: festivalLanguageOf(show));
    if (notes.isNotEmpty) p = p.withNotes(notes);
    final out = FilmTracksRead(p, rules);
    // (0.56.4, F24: a quiet read without mpv's subtitle tracks is not kept: the film is read in full after it ends)
    if (!quiet || kept != null) _filmProposals[n(path)] = (size: stat.size, modified: stat.modified, key: _proposalKey(subFiles, hall: hall), read: out);
    recorder.note('film_tracks', {'film': path, 'via': p.readBy, 'cached': fast.fromCache, 'proposal': describeProposal(p)});
    if (!options.smoke) unawaited(_filmMeta(path, fast.read, rules).catchError((Object e) => log.write('film_meta_failed', {'film': path, 'error': '$e'})));
    return (read: out, film: fast.read);
  }

  /// 0.39.0 (P12f): the film's metadata after its read: the tags from the read (else the pinned mpv's), a Kodi NFO
  /// and a poster beside it, the cleaned file name (rules 1.7), the DCP's CPL title, the programme row, the Dolby
  /// dialnorm, into every item of [path] (its `film_meta` record) when it changed. Never while a film is on the
  /// projector (the reads and the write wait for the next read).
  Future<void> _filmMeta(String path, CachedFilmRead? read, TrackRules rules) async {
    if (engine.state.output == Output.film) return;
    final show = engine.show;
    final k = FilmChecks.key(path);
    final items = [for (final it in show.items) if (!it.isIntermission && FilmChecks.key(show.resolve(it.film)) == k) it];
    if (items.isEmpty) return;
    final f = File(path);
    if (!f.existsSync()) return;
    final size = f.lengthSync();
    var tags = read?.tags;
    if (tags == null && read == null && findFfmpegTool('ffprobe') == null) {
      try {
        tags = await mpvFilmTags(mpv.path, path);
      } on FilmReadException catch (e) {
        log.write('film_meta_mpv', {'film': path, 'error': e.message});
      }
    }
    if (engine.state.output == Output.film) return;
    // the dialnorm of each AC-3 / E-AC-3 track (one frame each), kept from the last record of the same file
    final known = FilmMetaRecord.of(items.first.extra);
    var dialnorm = known != null && known.size == size ? known.dialnorm : const <int, int>{};
    final ff = findFfmpegTool('ffmpeg');
    if ((known == null || known.size != size) && ff != null && read != null) {
      final out = <int, int>{};
      var a = 0;
      for (final s in (read.ffprobe['streams'] is List ? read.ffprobe['streams'] as List : const [])) {
        if (s is! Map || s['codec_type'] != 'audio') continue;
        final dn = a < 16 ? await readDialnorm(ff, path, a, '${s['codec_name']}') : null;
        if (dn != null) out[a] = dn;
        a++;
      }
      dialnorm = out;
    }
    final nfo = readNfoBeside(path), poster = posterBeside(path), name = filmNameOf(path, rules);
    for (final it in items) {
      final cpl = DcpRecord.of(it)?.title ?? '';
      final programme = it.extra['programme'];
      final rec = FilmMetaRecord.build(
        film: path,
        tags: tags,
        nfo: nfo,
        poster: poster,
        name: name,
        dcpName: cpl.isEmpty ? null : filmNameOf(cpl, rules),
        programme: programme is Map ? programme.cast<String, Object?>() : null,
        dialnorm: dialnorm,
        size: size,
        hall: hallLanguageOf(show),
      );
      final json = rec.toJson();
      if (jsonEncode(it.extra[filmMetaKey]) == jsonEncode(json)) continue;
      if (engine.state.output == Output.film) return;
      try {
        await apply(EditItem(it.id, {filmMetaKey: json}));
        recorder.note('film_meta', {'film': path, 'item': it.id, 'title': rec.info.title?.value, 'source': rec.info.title?.source});
      } on EngineRefused catch (e) {
        log.write('film_meta_refused', {'item': it.id, 'code': e.msg.code});
        return;
      }
    }
  }

  @override
  Future<String?> measureLoudness(TrackPlan plan, TrackRules rules) async {
    final ff = findFfmpegTool('ffmpeg');
    if (ff == null) return null;
    final t0 = DateTime.now();
    try {
      final log = await measureLoudnessLog(ff, plan, rules);
      recorder.note('film_loudness', {'film': plan.inputs.first, 's': DateTime.now().difference(t0).inMilliseconds / 1000});
      return log;
    } on StateError catch (e) {
      throw FilmReadException(e.message);
    } on ProcessException catch (e) {
      throw FilmReadException('ffmpeg did not start: ${e.message}');
    }
  }

  @override
  Future<String?> pickShowLocation(String suggestedName) async {
    final loc = await getSaveLocation(
      suggestedName: suggestedName,
      initialDirectory: engine.show.baseDir,
      acceptedTypeGroups: [XTypeGroup(label: strings.showFiles, extensions: const ['json'])],
    );
    if (loc == null) return null;
    final p = File(loc.path).absolute.path;
    return p.toLowerCase().endsWith('.json') ? p : '$p.show.json';
  }

  @override
  Future<EditResult> apply(ShowEdit edit) async {
    final path = engine.state.showPath;
    if (path == null) throw EngineRefused(strings.noShowToEdit);
    engine.checkEdit(edit);
    await edits.flush(); // the operator's nudges first: the edit reads the file after them
    // One synchronous step from here to the engine: the lock's rules again (a timed start may have
    // armed meanwhile), the file (checked, written atomically, or not at all), the engine.
    engine.checkEdit(edit);
    // 0.57.0 (E): never over a file another tool changed since the player read or wrote it: the player's version (the file
    // it knew with this change) goes next to it, and the operator hears it
    if (showDisk.path == path && showDisk.changedOnDisk()) {
      final root = showDisk.root;
      if (root != null) {
        final aside = ShowDisk.writeAside(path, edit.applyTo(root, baseDir: File(path).absolute.parent.path), DateTime.now());
        recorder.note('show_edit_aside', {'path': path, 'aside': aside, 'kind': edit.kind});
        playback.showFileChanged = true;
        throw EngineRefused.of(ShowDisk.keptAside(path, aside));
      }
    }
    final r = ShowEditor.editFileSync(path, edit);
    showDisk.remember(path);
    final outputs = r.before.projector != r.after.projector || r.before.audio != r.after.audio;
    final run = runShowAfterEdit(_thisRun(r.after), engine.show, outputs: outputs);
    final wasShow = engine.show;
    try {
      await engine.applyEdit(run);
    } on EngineRefused catch (e) {
      engine.reportAlarm(strings.showFileChangedKept(e.msg));
      rethrow;
    }
    scheduler.updateShow(engine.show);
    recorder.showEdited(engine.show, edit, path: path);
    _liveEditLog(wasShow, engine.show);
    _namesAfterEdit(edit);
    // 0.38.0 (P12e): a film added is checked by itself (in the background)
    final before = {for (final it in r.before.items) it.id};
    final added = [for (final it in engine.show.items) if (!before.contains(it.id)) it];
    if (added.isNotEmpty && !options.smoke) filmChecks.enqueue(added, engine.show.resolve);
    // 0.32.0 (P11x): a venue switch: logged (the report names it) and the pre-show checks run again.
    final venueSwitched = r.before.venue?.id != r.after.venue?.id;
    if (venueSwitched) {
      recorder.note('venue_switch', {
        'from': r.before.venue?.id,
        if (r.after.venue != null) 'venue': ShowRecorder.venueJson(r.after.venue!),
      });
    }
    final kitChanged = r.before.kitUrl != r.after.kitUrl || r.before.kitAuto != r.after.kitAuto;
    if (kitChanged || r.before.sync.presentationMs != r.after.sync.presentationMs) _startKit();
    if (kitChanged) _locate();
    if (laptopEncoderOn(r.before) != laptopEncoderOn(r.after)) {
      _laptopEncoderRestart();
      await _tapChanged();
    }
    if (r.before.projector.pjlink != r.after.projector.pjlink) _startProjector();
    if (outputs) await _outputsChanged();
    if (venueSwitched) {
      unawaited(checks.run());
      unawaited(_lightsForShow());
      unawaited(_soundForShow());
    }
    // 0.33.0 (P11y): a changed film, time or pre-show expands its template again.
    if (edit is! ReplaceItems) unawaited(_expandPreShows());
    return r;
  }

  /// 0.57.0 (E): the open show file as the player last read or wrote it (the guard and the warning).
  final showDisk = ShowDisk();
  Timer? _diskTimer;

  /// 0.57.0 (E): every 2 s: the file the player knows follows the open show; a change on the disk by another tool shows
  /// the warning with Reload (logged once).
  void _diskTick() {
    final p = engine.state.showPath;
    if (p == null) {
      showDisk.forget();
      playback.showFileChanged = false;
      return;
    }
    if (showDisk.path != p) {
      showDisk.remember(p);
      playback.showFileChanged = false;
      return;
    }
    final changed = showDisk.changedOnDisk();
    if (changed && !playback.showFileChanged) recorder.note('show_file_changed_on_disk', {'path': p});
    playback.showFileChanged = changed;
  }

  @override
  Future<void> reloadShow() async {
    final path = engine.state.showPath;
    if (path == null) throw EngineRefused(strings.noShowToEdit);
    if (engine.state.locked) return _reloadWhileLoaded(path);
    await edits.flush();
    await _openShowAt(path);
    recorder.note('show_reloaded', {'path': path, 'film': false});
    playback.message = strings.showReloaded(null, outputsKept: false);
  }

  /// 0.57.5 (11-25 02:0x): what an edit changed and when it takes effect (live, at the loaded film's next load,
  /// when another item plays), one `live_edit` line (live_edit.dart).
  void _liveEditLog(Show was, Show now) {
    final st = engine.state;
    final loadedId = st.output == Output.film ? st.item?.id : null;
    final e = liveEditsOf(was, now, loadedId: loadedId, armed: st.armed);
    if (e.isNotEmpty) recorder.note('live_edit', liveEditData(e, loadedId: loadedId));
  }

  /// 0.57.0 (E): the open show file read again while a film is loaded ([reloadWhileLoaded]): the film keeps playing, the
  /// rest comes from the file through the engine's edit path (its subtitle changes live by A, its sound changes for C).
  Future<void> _reloadWhileLoaded(String path) async {
    await edits.flush(); // the operator's nudges first (kept aside when the file changed)
    final file = await _withHub(_thisRun(await ShowFile.load(path)));
    final loaded = engine.state.item;
    final plan = reloadWhileLoaded(engine.show, file, loadedId: loaded?.id);
    if (plan.refused != null) {
      recorder.note('show_reload_refused', {'path': path, 'code': plan.refused!.code});
      throw EngineRefused.of(plan.refused!);
    }
    final before = {for (final it in engine.show.items) it.id};
    final wasShow = engine.show;
    await engine.applyEdit(plan.show!);
    _liveEditLog(wasShow, engine.show);
    showDisk.remember(path);
    playback.showFileChanged = false;
    scheduler.updateShow(engine.show);
    recorder.note('show_reloaded', {'path': path, 'film': loaded?.id, 'outputs_kept': plan.outputsKept});
    _namesTick();
    final added = [for (final it in engine.show.items) if (!before.contains(it.id)) it];
    if (added.isNotEmpty && !options.smoke) filmChecks.enqueue(added, engine.show.resolve);
    unawaited(_expandPreShows());
    unawaited(checks.run());
    playback.message = strings.showReloaded(loaded?.displayTitle, outputsKept: plan.outputsKept);
  }

  /// 0.57.0 (C): Sound and languages' Apply now: the film on the projector loaded again at its position with what the
  /// show file has now ([ShowEngine.replayHere]: the normal path before a start gives Inclusia its plan and names).
  @override
  Future<void> applySoundNow() async {
    await edits.flush(); // the operator's nudges first
    await engine.replayHere();
  }

  @override
  Future<void> resetAfterRehearsal() async {
    engine.resetAfterRehearsal(); // the scheduler follows its event (its alerts go); the recorder logs it for a restart
    playback.resumeOffer = null;
  }

  /// The show file's projector or sound output changed: the hub's card found again, mpv restarted
  /// on the new outputs (never while a film is loaded: the lock refused the edit then).
  Future<void> _outputsChanged() async {
    final show = await _withHub(engine.show);
    await engine.applyEdit(show);
    final sup = supervisor;
    final cfg = sup?.config;
    if (sup != null && cfg != null && (cfg.projector != show.projector || cfg.audio != show.audio)) {
      await engine.changeOutputs(() async => sup.restartWith(await _launchConfigPlaced()));
    }
  }

  @override
  Future<SettingsDraft> settingsDraft() async {
    final p = engine.state.showPath;
    if (p == null) throw EngineRefused(strings.noShowToEdit);
    await edits.flush();
    return SettingsDraft.fromRoot(ShowFile.readRawSync(p), baseDir: File(p).absolute.parent.path);
  }

  @override
  Future<void> createShow(String path, Map<String, Object?> settings) async {
    if (engine.state.locked) throw EngineRefused(strings.lockedForShows(PlayerAction.newShow));
    await edits.flush();
    ShowEditor.createFileSync(path, settings);
    recorder.note('show_new', {'path': path});
    await _openShowAt(path);
  }

  @override
  Future<void> saveShowAs(String path, Map<String, Object?> settings) async {
    final from = engine.state.showPath;
    if (from == null) throw EngineRefused(strings.noShowToEdit);
    if (engine.state.locked) throw EngineRefused(strings.lockedForShows(PlayerAction.saveShowAs));
    await edits.flush();
    ShowEditor.saveAsSync(from, path, settings);
    recorder.note('show_save_as', {'from': from, 'path': path});
    await _openShowAt(path);
  }

  /// The report of today's log next to it (show-YYYY-MM-DD.html and .csv); null when it failed.
  Future<String?> _writeReport() async {
    final p = log.path;
    if (p == null || !File(p).existsSync()) return null;
    try {
      return await ShowReport.writeFor(p, text: strings.report, header: workspace.state.reportHeader);
    } catch (e) {
      engine.reportAlarm(strings.reportNotWritten(e));
      return null;
    }
  }

  /// The posters of the show's films (P5): asked for when the playlist changes or a film is
  /// unloaded; grabbed only while no film is loaded (a grab is a short mpv of its own that reads the
  /// film's disk: never during a film).
  void _thumbsMaybe(PlayerState s) {
    final films = [for (final it in s.show.items) if (!it.isIntermission) s.show.resolve(it.film)];
    // 0.39.0 (P12f): a film's cover (a poster beside it, its own cover stream) as its thumbnail
    final covers = <String, ({String? poster, int? stream})>{
      for (final it in s.show.items)
        if (!it.isIntermission)
          if (FilmMetaRecord.of(it.extra) case final r? when r.poster != null || r.tags.coverStream != null)
            s.show.resolve(it.film): (poster: r.poster, stream: r.tags.coverStream),
    };
    final key = '${films.join('\u0001')}|${covers.length}';
    final unlocked = _thumbLocked && !s.locked;
    _thumbLocked = s.locked || s.output == Output.film;
    if (key == _thumbFilms && !unlocked) return;
    _thumbFilms = key;
    thumbs.ffmpeg ??= findFfmpegTool('ffmpeg');
    unawaited(thumbs.fill(films, () => !engine.state.locked && engine.state.output != Output.film, covers: covers));
  }

  /// The app closes: mpv keeps running with whatever the projector shows.
  Future<void> dispose() async {
    // 0.34.0 (P12a): never end a show dark: the end scene before the app goes (a few seconds at most).
    try {
      await lights.endOfShow(why: 'quit').timeout(const Duration(seconds: 4));
    } catch (_) {}
    await lights.setEngine(null);
    await sound.setEngine(null);
    _clockTimer2?.cancel();
    _driveTimer?.cancel();
    captions.dispose();
    dcp.dispose();
    filmChecks.dispose();
    _captionsClient?.close();
    _clockMap?.close();
    workspace.removeListener(_onWorkspaceForRemote);
    workspace.removeListener(_onWorkspaceForLevel);
    workspace.removeListener(_onWorkspaceForTests);
    if (training != null) workspace.removeListener(_trainingPanelStep);
    patterns.dispose();
    await remote.dispose();
    showMode.dispose();
    await workspace.flush();
    await edits.flush();
    edits.dispose();
    _clockTimer?.cancel();
    _soundTimer?.cancel();
    engine.beforeFilmLoad = null;
    engine.beforeFilmPicture = null;
    engine.holdingIdentsMayPlay = null;
    // 0.57.3 (Q2): the display's own rate back (the call itself is synchronous: it happens before the app ends)
    unawaited(_rates?.restore(why: 'quit'));
    engine.beforeFilmStart = null;
    _positionTimer?.cancel();
    _diskTimer?.cancel();
    _cueTimer?.cancel();
    _slideTimer?.cancel();
    _osc.close();
    for (final s in _subs) {
      await s.cancel();
    }
    await monitor.dispose();
    await prompts.dispose();
    await scheduler.dispose();
    await recorder.dispose();
    // The kit's screens stop showing the film (state=off), at most 2 s.
    await _nowPlaying?.stop(sendOff: true).timeout(const Duration(seconds: 2), onTimeout: () {});
    _nowPlaying?.client.close();
    await _pollerSub?.cancel();
    await _poller?.stop();
    _kitControl?.client.close();
    await _kitControl?.dispose();
    // P11v: the laptop encoder keeps running, as the projector's mpv does (the next run attaches).
    _encoderTimer?.cancel();
    await _encoderSub?.cancel();
    await _encoderClient?.dispose();
    await _projectorControl?.stop();
    _projFindingService?.dispose();
    // P11b: the source viewer's mpv is the app's own helper: it quits (the projector's mpv stays).
    source.dispose();
    await sourceEngine.dispose().timeout(const Duration(seconds: 3), onTimeout: () {});
    // P11h: the laptop player's mpv quits too (the hall's music is the projector's mpv: it stays).
    music.dispose();
    await _preview.dispose().timeout(const Duration(seconds: 3), onTimeout: () {});
    // 0.49.0 (P15, item 14b): a training run's mpv and pretend Inclusia end with it (a festival run's mpv stays)
    if (options.training) {
      await training?.session.dispose().timeout(const Duration(seconds: 6), onTimeout: () {});
      await supervisor?.shutdown().timeout(const Duration(seconds: 6), onTimeout: () {});
    } else if (_closeProjectorOnQuit) {
      // 0.56.5 (F13): Quit and close the projector: mpv quits over its pipe (the projector screen shows the desktop)
      await supervisor?.shutdown().timeout(const Duration(seconds: 6), onTimeout: () {});
    } else {
      await supervisor?.detach();
    }
  }

  /// 0.56.5 (F13): the operator chose "Quit and close the projector".
  bool _closeProjectorOnQuit = false;

  // ---- the projector (P6, PJLink; the design notes of the player "Projector") ----------------------------------

  /// The Projector panel's state and commands.
  late final ProjectorController projector;
  final _projectorViews = StreamController<ProjectorView>.broadcast();
  ProjectorControl? _projectorControl;
  StreamSubscription<ProjectorView>? _projectorSub;
  final _prerollRule = ProjectorPreroll();

  /// The show's projector control (none without `projector.pjlink`, and none in --smoke): polls the
  /// projector, every command and answer into the show log; while a film is loaded a command waits
  /// for the operator's yes (the panel asks; the control refuses an unconfirmed one).
  /// 0.49.0 (P15, item 26c): BLACKOUT with the projector's AV mute added when the show controls one (its
  /// `blackout_mute`, on by default): ON = the player's black at once, then AVMT 31; OFF = AVMT 30 and its confirmation
  /// (at most 1 s), then the player's black lifted, then a check 2 s later (a retry, then an alarm). Without a projector
  /// or with the network down, exactly as before.
  Future<void> _blackout({required bool keepSound}) async {
    final c = _projectorControl;
    final mute = c != null && blackoutMutes(engine.show.projector.pjlink) ? (_blackoutMute ??= BlackoutMute(c, alarm: engine.reportAlarm, log: log.write)) : null;
    if (!engine.state.blackout) {
      await engine.toggleBlackout(keepSound: keepSound);
      if (mute != null) unawaited(mute.on());
    } else {
      await mute?.offBefore();
      await engine.toggleBlackout(keepSound: keepSound);
      mute?.checkAfterOff();
    }
  }

  BlackoutMute? _blackoutMute;

  /// 0.49.0 (P15, items 26 and 26b): the show's projector found (an address or auto): the finder runs first (the
  /// remembered projector by serial, the PJLink search, the network; never a scan during a film), then the control
  /// starts at the projector it found ([_useFoundProjector]), else at the show's own address (offline, as before).
  void _startProjector() {
    _stopProjectorControl();
    final c = engine.show.projector.pjlink;
    final run = ++_projectorRun;
    final f = _projFinding;
    if (c == null || options.smoke || f == null) {
      if (f != null) unawaited(f.start(null));
      if (c != null && !options.smoke && !c.isAuto) _startProjectorAt(c);
      if (c == null || options.smoke) {
        _projectorViews.add(ProjectorView.notConfigured);
        playback.projectorBanners = const [];
      }
      return;
    }
    _projectorViews.add(ProjectorView.notConfigured);
    final venue = engine.show.venue;
    unawaited(f
        .start(c,
            venue: venue?.id ?? '',
            venueRemembered: RememberedProjector.fromJson(venue?.venue?.at(venueRememberedKey)),
            screen: _projectorScreenId())
        .then((_) {
      // nothing found (or a choice to make): the show's own address, as before
      if (run == _projectorRun && _projectorControl == null && !c.isAuto) _startProjectorAt(c);
    }));
  }

  var _projectorRun = 0;

  /// The projector display's EDID identity: the show's `projector.screen_id`, else the display of its number.
  ScreenIdentity? _projectorScreenId() {
    final p = engine.show.projector;
    final id = p.screenId;
    if (id != null) return id;
    final n = p.screen;
    return n == null ? null : _displays.where((d) => d.index == n).firstOrNull?.identity;
  }

  /// The finder's choice: the control at [p] (moved = the same projector at a new address); null = none (Undo).
  void _useFoundProjector(FoundProjector? p, {required bool moved}) {
    final c = engine.show.projector.pjlink;
    if (c == null) return;
    final cur = _projectorControl?.client;
    if (p != null && cur != null && cur.host == p.host && cur.port == p.port) return;
    _stopProjectorControl();
    if (p == null) {
      recorder.note('projector_found_undo', {'to': c.isAuto ? null : c.host});
      if (c.isAuto) {
        _projectorViews.add(ProjectorView.notConfigured);
        playback.projectorBanners = const [];
      } else {
        _startProjectorAt(c);
      }
      return;
    }
    recorder.note(moved ? 'projector_moved' : 'projector_use', {'address': p.address, ...p.toJson()});
    _startProjectorAt(c.at(p.host, p.port));
  }

  /// The projector remembered for [venue] (by serial) into the venue preset too, when the show's venue is in this
  /// laptop's library (`projector.remembered`; only when it changed).
  void _rememberProjector(String venue, RememberedProjector r) {
    if (venue.isEmpty) return;
    final v = venueLibrary.venue(venue);
    if (v == null) return;
    final had = RememberedProjector.fromJson(v.at(venueRememberedKey));
    if (had != null && had.identityKey == r.identityKey && had.address == r.address) return;
    try {
      venueLibrary.save(v.copyWith({venueRememberedKey: r.toJson()}));
      recorder.note('venue_projector_remembered', {'venue': venue, ...r.toJson()});
    } on Object catch (e) {
      recorder.note('venue_projector_remembered', {'venue': venue, 'error': '$e'});
    }
  }

  ProjectorFindingService? _projFindingService;

  /// The finder and the profiles (none in --smoke and the Laptop Check).
  ProjectorFindingService? get _projFinding {
    if (options.smoke || options.laptopCheck) return null;
    return _projFindingService ??= ProjectorFindingService(
      library: ProjectorLibrary(
          shippedDir: shippedProjectorsDir(File(Platform.resolvedExecutable).parent.path), userDir: '$stateDir${_sep}projectors')
        ..reload(),
      memory: ProjectorMemory('$stateDir${_sep}projector-found.json'),
      filmLoaded: () => engine.state.locked || engine.state.output == Output.film,
      onUse: _useFoundProjector,
      onRemember: _rememberProjector,
      log: (t, d) => recorder.note(t, d),
      reportDir: '$stateDir${_sep}logs',
      pickPack: () async {
        final f = await openFile(
          confirmButtonText: strings.openButton,
          acceptedTypeGroups: [XTypeGroup(label: strings.pf.profilesHeading, extensions: const ['json'])],
        );
        return f?.path;
      },
      readDisplays: () async {
        _displays = await system.displays();
        return _displays;
      },
    );
  }

  void _stopProjectorControl() {
    _blackoutMute?.dispose();
    _blackoutMute = null;
    unawaited(_projectorSub?.cancel());
    _projectorSub = null;
    final old = _projectorControl;
    _projectorControl = null;
    if (old != null) unawaited(old.stop());
  }

  void _startProjectorAt(PjlinkConfig c) {
    final control = ProjectorControl.forConfig(c, filmLoaded: () => engine.state.locked, log: log.write);
    _projectorControl = control;
    _projectorSub = control.views.listen((v) {
      _projectorViews.add(v);
      _preroll();
      // 0.49.0 (P15, item 26): offline starts the search for the same projector elsewhere (switch and tell)
      _projFinding?.viewChanged(v);
    });
    control.start();
  }

  /// A timed start's pre-roll (armed until GO): the projector on and its AV mute off, else a banner;
  /// it is turned on only when the show file says `power_on_at_arm` (ProjectorPreroll's rule).
  void _preroll() {
    final control = _projectorControl;
    if (control == null) return;
    final armed = scheduler.view.starts.where((t) => t.status == StartStatus.armed || t.status == StartStatus.due).firstOrNull;
    final st = engine.state;
    final want = venueInputCode(engine.show.projectorInput);
    final advice = _prerollRule.check(control.view,
        armedStart: armed?.id,
        title: armed?.title,
        wantInput: want,
        cued: st.output == Output.film && !st.started && st.itemIndex != null ? 'film:${st.itemIndex}' : null);
    playback.projectorBanners = advice.banners;
    final input = advice.input;
    if (input != null) {
      recorder.note('projector_auto_input', {'input': input, 'from': control.view.input?.code, 'id': armed?.id, 'item': st.itemIndex});
      // The venue's input (0.45.0): sent without a question (the film is loaded; only when the projector shows another).
      unawaited(control.setInput(input, confirmed: true).then((_) {}, onError: (_) {}));
    }
    if (advice.powerOn) {
      recorder.note('projector_auto_on', {'id': armed?.id, 'title': armed?.title});
      // Allowed by the show file for a timed start: no question (the film is armed, so it is loaded).
      unawaited(control.powerOn(confirmed: true));
    }
  }

  @override
  bool get projectorFilmLoaded => engine.state.locked || engine.state.output == Output.film;

  @override
  Future<ProjectorExchange?> projectorCommand(ProjectorCommandKind k, {String? input, bool confirmed = false}) async {
    final c = _projectorControl;
    if (c == null) return null;
    return switch (k) {
      ProjectorCommandKind.powerOn => c.powerOn(confirmed: confirmed),
      ProjectorCommandKind.powerOff => c.powerOff(confirmed: confirmed),
      ProjectorCommandKind.muteOn => c.avMute(true, confirmed: confirmed),
      ProjectorCommandKind.muteOff => c.avMute(false, confirmed: confirmed),
      ProjectorCommandKind.input => c.setInput(input ?? '', confirmed: confirmed),
    };
  }
}

/// Windows' display language as Flutter reads it (`el-GR`, `en-US`): the language while the
/// operator's choice follows Windows (P6).
String windowsLanguage() => PlatformDispatcher.instance.locale.toLanguageTag();

/// The automatic announcements' view of the app (0.21.0): the engine's state, the timed starts, the
/// announcement made and played, the show log.
class _AutoHost implements AutoAnnounceHost {
  _AutoHost(this.app);

  final AppServices app;

  @override
  PlayerState get state => app.engine.state;

  @override
  ScheduleView get schedule => app.scheduler.view;

  @override
  Future<void> announce(String slot, List<String> lines) => app._announce('auto:$slot', lines, auto: true);

  @override
  double estimateS(List<String> lines) => app._estimateAnnouncement(lines);

  @override
  void note(Map<String, Object?> data) => app.recorder.note('announce_auto', data);
}

/// 0.34.0 (P12a): the `lights` cues (`{"at": "end-5:00", "lights": "credits"}`) through the venue's route.
class _LightsCues implements CueAdapter {
  _LightsCues(this.app);

  final AppServices app;

  @override
  bool handles(Cue cue) => cue.lights != null;

  @override
  Future<Map<String, Object?>> fire(Cue cue, CueContext ctx) async {
    final s = LightsScene.fromJson(cue.lights)!;
    final r = await app.lights.cue(s, why: 'cue');
    if (r == null) throw CueFailed.of(const Msg('lights.none', 'no lights here'));
    if (r.failed != null) throw CueFailed.of(r.failed!);
    if (r.refused != null) throw CueFailed.of(r.refused!);
    return {'lights': s.json, 'level': r.level, ...r.sent};
  }
}

/// 0.49.0 (P15, item 25): the locator for the widgets (Find now, the question card).
class _KitFinding extends ChangeNotifier implements KitFinding {
  _KitFinding(this.app);
  final AppServices app;

  void changed() => notifyListeners();

  @override
  KitLocatorState get state => app._locator?.state ?? const KitLocatorState();

  @override
  Future<void> findNow() async {
    if (app._locator == null) app._locate();
    await app._locator?.findNow();
  }

  @override
  void use(FoundHub hub) => app._locator?.use(hub);

  @override
  void dismiss() => app._locator?.dismiss();
}

/// The show this run takes after an edit of the file ([run], already made for this run) while [current] plays: this
/// run's own outputs stay (the hub's card found by its USB ID) unless the file changed them ([outputs]). 0.49.0 (P15):
/// PJLink always follows the file (ProjectorConfig's == leaves it out, so a PJLink-only edit kept the old one and
/// the projector control never started: the screening test of 2026-10-28), and Inclusia found by itself stays found
/// (the file says auto).
Show runShowAfterEdit(Show run, Show current, {required bool outputs}) {
  var out = run;
  if (!outputs) {
    out = out.copyWith(
        projector: current.projector.copyWith(pjlink: run.projector.pjlink, noPjlink: run.projector.pjlink == null),
        audio: current.audio);
  }
  if (out.kitAuto && current.kitAuto && out.kitUrl == null) out = out.withKitUrl(current.kitUrl);
  return out;
}

/// 0.57.3 (Q2): the projector display's rate on Windows: its mode read with EnumDisplaySettings, set with
/// ChangeDisplaySettingsEx for this run only (WindowsPrepSystem.setRefreshNow).
class _WindowsRates implements DisplayRateSystem {
  _WindowsRates(this.win);

  final WindowsPrepSystem win;

  @override
  Future<DisplayMode?> current(String device) async {
    final d = (await win.probe.displays()).where((x) => x.device == device).firstOrNull;
    final w = d?.modeWidth, h = d?.modeHeight, hz = d?.refreshHz;
    return w == null || h == null || hz == null ? null : DisplayMode(w, h, hz);
  }

  @override
  Future<List<DisplayMode>> modes(String device) => win.modes(device);

  @override
  Future<void> setRate(String device, int hz) => win.setRefreshNow(device, hz);
}
