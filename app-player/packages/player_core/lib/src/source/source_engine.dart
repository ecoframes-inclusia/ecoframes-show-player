// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The source viewer's engine (P11b, the design notes of the player "Version 0.13.0 (P11b)"): a second mpv of
/// its own that opens any film of the list to find and set its in and out points, like Resolve's
/// source monitor. It never shows on the projector (its picture goes into the operator window, mpv
/// `--wid`) and never plays to the kit: its sound goes to one of the laptop's own outputs, never the
/// hub's card (an explicit device, never Windows' default, which could be the hub), shared (never
/// exclusive), or nowhere.
///
/// It is light beside a film that plays to the audience: hardware decoding, Windows priority below
/// normal (the program's mpv and the USB sound keep the processor first), and while the program has
/// a film ("light" mode) every speed above 1x and every backwards speed is a shuttle of seeks rather
/// than decoding every frame.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import '../checks/hub_card.dart';
import '../checks/probes.dart';
import '../mpv/ipc.dart';
import '../mpv/process_probe.dart';
import '../mpv/supervisor.dart' show MpvLauncher, launchDetached;
import '../mpv/transport.dart';
import '../msg.dart';
import '../timecode.dart';
import 'viewer.dart';

/// The source viewer's mpv command line.
class SourceLaunch {
  const SourceLaunch({
    required this.ipcPath,
    this.wid,
    this.audioDevice,
    this.logFile,
    this.volume = 70,
    this.extraArgs = const [],
  });

  final String ipcPath;

  /// The window mpv draws into (Windows: an HWND inside the operator window); null = no picture
  /// (`--vo=null`: positions, timecode and the scrubber still work).
  final int? wid;

  /// mpv's id of a laptop output that is not the hub's card (`wasapi/{...}`); null = no sound ever.
  final String? audioDevice;
  final String? logFile;

  /// The laptop's volume for the source (0..100).
  final int volume;

  /// Appended last (tests: `--vo=null`).
  final List<String> extraArgs;
}

/// The source viewer's mpv arguments. Nothing of the projector's: no exclusive sound, no full screen,
/// no screen; its own pipe name, below-normal priority, hardware decoding, paused, no keys or mouse of
/// its own (the operator window has them), black when idle.
List<String> buildSourceMpvArgs(SourceLaunch c) => [
      '--no-config',
      if (c.logFile != null) '--log-file=${c.logFile}',
      '--input-ipc-server=${c.ipcPath}',
      if (c.wid != null) ...['--wid=${c.wid}', '--force-window=yes'] else ...['--vo=null', '--force-window=no'],
      '--idle=yes',
      '--keep-open=always',
      '--pause',
      '--hwdec=auto-safe',
      '--framedrop=decoder+vo',
      // The program's mpv and the USB sound to the kit first (the test bench, 2026-10-02: a busy laptop makes
      // Windows skip USB audio).
      if (Platform.isWindows) '--priority=belownormal',
      // The sound: shared, on the laptop's own output, never the hub's card.
      '--audio-exclusive=no',
      if (c.audioDevice == null) '--ao=null' else ...['--ao=wasapi', '--audio-device=${c.audioDevice}'],
      '--aid=no',
      '--volume=${c.volume}',
      '--volume-max=100',
      '--audio-display=no',
      '--osc=no',
      '--osd-level=0',
      '--load-stats-overlay=no',
      '--load-console=no',
      '--ytdl=no',
      '--input-default-bindings=no',
      '--input-media-keys=no',
      '--input-vo-keyboard=no',
      '--input-cursor=no',
      '--cursor-autohide=no',
      '--media-controls=no',
      '--stop-screensaver=no',
      '--background=color',
      '--background-color=#000000',
      '--sub-visibility=no',
      '--title=EcoFrames Show Player - source viewer',
      '--terminal=no',
      '--demuxer-max-back-bytes=50MiB',
      ...c.extraArgs,
    ];

enum SourceHealth {
  /// Never started (no film opened yet).
  off,
  starting,
  ready,

  /// mpv ended or stopped answering; the next film opened starts a new one (0.42.1: or the viewer itself,
  /// [SourceEngine.recoverAfter] later, with the film it had open).
  lost,
}

/// What the source viewer shows: one immutable snapshot.
class SourceState {
  const SourceState({
    this.health = SourceHealth.off,
    this.note,
    this.itemId,
    this.title,
    this.path,
    this.duration,
    this.position = 0,
    this.rate,
    this.speed = 0,
    this.ended = false,
    this.loading = false,
    this.soundOn = false,
    this.soundName,
    this.light = false,
    this.inS,
    this.outS,
  });

  final SourceHealth health;

  /// The last problem or notice (English and its code), or null.
  final Msg? note;

  /// The playlist item open in the viewer (by its id), its title and film.
  final String? itemId;
  final String? title;
  final String? path;
  final double? duration;
  final double position;

  /// The film's frame rate; null until mpv knows it ([frameRate] then counts in 1/25 s).
  final FrameRate? rate;

  /// 0 stopped; 1, 2, 4, 8 forwards; negative backwards; 0.25 slow.
  final double speed;

  /// At the film's last frame.
  final bool ended;

  /// A film is being opened.
  final bool loading;

  /// The source's sound plays on [soundName] (a laptop output).
  final bool soundOn;

  /// The laptop output the source's sound goes to; null = none found (only the hub's card): no sound.
  final String? soundName;

  /// A film plays to the audience: speeds above 1x and backwards are a shuttle of seeks.
  final bool light;

  /// The item's in and out points as the show file has them.
  final double? inS;
  final double? outS;

  bool get open => itemId != null;
  FrameRate get frameRate => rate ?? fallbackRate;
  bool get playing => speed != 0;

  String get timecode => Timecode.ofSeconds(position, frameRate);

  List<double> get marks => marksOf(inS: inS, outS: outS, duration: duration, rate: frameRate);

  SourceState copyWith({
    SourceHealth? health,
    Msg? note,
    bool clearNote = false,
    String? itemId,
    String? title,
    String? path,
    double? duration,
    bool clearDuration = false,
    double? position,
    FrameRate? rate,
    bool clearRate = false,
    double? speed,
    bool? ended,
    bool? loading,
    bool? soundOn,
    bool? light,
    double? inS,
    double? outS,
    bool setMarks = false,
    bool closed = false,
  }) =>
      SourceState(
        health: health ?? this.health,
        note: clearNote ? null : (note ?? this.note),
        itemId: closed ? null : (itemId ?? this.itemId),
        title: closed ? null : (title ?? this.title),
        path: closed ? null : (path ?? this.path),
        duration: closed || clearDuration ? null : (duration ?? this.duration),
        position: closed ? 0 : (position ?? this.position),
        rate: closed || clearRate ? null : (rate ?? this.rate),
        speed: closed ? 0 : (speed ?? this.speed),
        ended: closed ? false : (ended ?? this.ended),
        loading: closed ? false : (loading ?? this.loading),
        soundOn: soundOn ?? this.soundOn,
        soundName: soundName,
        light: light ?? this.light,
        inS: closed ? null : (setMarks ? inS : this.inS),
        outS: closed ? null : (setMarks ? outS : this.outS),
      );

  SourceState withSoundName(String? name) => SourceState(
        health: health,
        note: note,
        itemId: itemId,
        title: title,
        path: path,
        duration: duration,
        position: position,
        rate: rate,
        speed: speed,
        ended: ended,
        loading: loading,
        soundOn: soundOn && name != null,
        soundName: name,
        light: light,
        inS: inS,
        outS: outS,
      );
}

/// The source viewer's commands, as the screen uses them (the [SourceEngine]; a fake in the widget
/// tests).
abstract class SourceViewerEngine {
  SourceState get state;
  Stream<SourceState> get states;

  /// Opens [path] (item [itemId]) paused at its in point (else its start).
  Future<void> open(String path, {required String itemId, required String title, double? inS, double? outS});

  /// The item's in and out points changed (the show file).
  void setMarks(double? inS, double? outS);

  /// A film plays to the audience (or not): light decoding.
  void setLight(bool light);

  /// Plays at [speed] (0 stops; negative backwards; [shuttleAfter] gives J's and L's).
  Future<void> setSpeed(double speed);

  /// One frame forward (1) or back (-1); stops first.
  Future<void> step(int frames);

  /// [seconds] forward or back, to a frame's start.
  Future<void> seekBy(double seconds);

  /// To [seconds] (a frame's start). [fast]: a keyframe near it (dragging the scrubber); the exact
  /// frame follows when the drag ends.
  Future<void> seekTo(double seconds, {bool fast = false});

  /// The sound on the laptop output on or off.
  Future<void> setSound(bool on);

  /// 0.49.0 (P15, item 15): Listen per version: the sound on, the film's audio track [aid] (mpv's, from 1) on the
  /// laptop output (never Inclusia's card); a film opened next plays its default track again.
  Future<void> listenTo(int aid);

  /// The film closed (mpv stays, idle and black, for the next one).
  Future<void> close();

  /// mpv quits (the app closes).
  Future<void> shutdown();
}

class SourceEngine implements SourceViewerEngine {
  SourceEngine({
    required this.mpvPath,
    required this.launch,
    MpvConnector? connector,
    MpvLauncher? launcher,
    ProcessProbe? probe,
    this.connectTimeout = const Duration(seconds: 15),
    this.firstAnswer = const Duration(seconds: 30),
    this.answerTimeout = const Duration(seconds: 3),
    this.watchEvery = const Duration(seconds: 2),
    this.minShuttleStep = const Duration(milliseconds: 50),
    this.lightShuttleStep = const Duration(milliseconds: 125),
    this.lightSeekGap = const Duration(milliseconds: 100),
    this.recoverAfter = const Duration(seconds: 2),
    this.maxRecoveries = 3,
    this.recoverWindow = const Duration(minutes: 10),
  })  : _connector = connector ?? connectMpv,
        _launcher = launcher ?? launchDetached,
        _probe = probe ?? const SystemProcessProbe();

  final String mpvPath;

  /// How mpv is started; the window ([SourceLaunch.wid]) and the laptop output are found at each start.
  FutureOr<SourceLaunch> Function() launch;
  final Duration connectTimeout;

  /// A freshly unpacked mpv.exe can be slow to answer while Windows Defender checks it (0.11.1).
  final Duration firstAnswer;
  final Duration answerTimeout;

  /// How often the watchdog asks mpv whether it still answers.
  final Duration watchEvery;

  /// The shortest time between two seeks of a shuttle.
  final Duration minShuttleStep;

  /// The same while a film plays to the audience (light): each seek costs a decoder restart, so
  /// fewer of them (measured: 20 seeks a second took about 40 % of one core, the design notes of the player).
  final Duration lightShuttleStep;

  /// While light, two seeks of a drag at least this far apart (the last position always goes).
  final Duration lightSeekGap;

  /// 0.42.1 (a request of 2026-10-10, our take with 0.41.0): after its mpv stopped answering (the
  /// watchdog ended it) or ended by itself with a film open, the viewer starts a new mpv this long after and opens
  /// the same film where it was, its marks and sound as they were; null: it waits for the next film (as before).
  final Duration? recoverAfter;

  /// At most this many recoveries within [recoverWindow]; then it waits for the operator's next film (an mpv that
  /// keeps stalling only costs the laptop more while a film plays to the audience).
  final int maxRecoveries;
  final Duration recoverWindow;

  final MpvConnector _connector;
  final MpvLauncher _launcher;
  final ProcessProbe _probe;
  final _states = StreamController<SourceState>.broadcast(sync: true);
  SourceState _state = const SourceState();
  MpvIpc? _ipc;
  int? _pid;
  Future<MpvIpc>? _starting;
  Timer? _watch;
  int _missed = 0;
  int _load = 0;
  bool _stopping = false;

  // The shuttle: a position that moves at the speed in real time, and seeks that follow it.
  Timer? _shuttle;
  double _shuttlePos = 0;
  Stopwatch? _shuttleClock;
  bool _shuttleBusy = false;

  // Seeks of a drag: one at a time, the latest wins.
  bool _seekBusy = false;
  ({double t, bool fast})? _seekNext;
  Completer<void>? _restart;

  // 0.42.1: the recoveries (times on a monotonic clock) and the one waiting.
  final _clock = Stopwatch()..start();
  final _recoveries = <Duration>[];
  Timer? _recoverTimer;

  @override
  SourceState get state => _state;
  @override
  Stream<SourceState> get states => _states.stream;

  /// The pid of the source's mpv (tests, the cost measurement).
  int? get pid => _pid;

  /// One of mpv's properties as it is now (tests, the cost measurement); null without mpv.
  Future<Object?> read(String property) async {
    final ipc = _ipc;
    if (ipc == null || ipc.isClosed) return null;
    return ipc.tryGet(property);
  }

  void _emit(SourceState s) {
    _state = s;
    if (!_states.isClosed) _states.add(s);
  }

  // ---- mpv's life -----------------------------------------------------------------------------------

  Future<MpvIpc> _ensure() {
    final ipc = _ipc;
    if (ipc != null && !ipc.isClosed) return Future.value(ipc);
    return _starting ??= _start().whenComplete(() => _starting = null);
  }

  Future<MpvIpc> _start() async {
    _stopping = false;
    final c = await launch();
    _emit(_state.copyWith(health: SourceHealth.starting, clearNote: true));
    // A source mpv of an earlier run (the app crashed; its window is gone): ours, so it quits. Any
    // other mpv on the pipe is left alone.
    try {
      final t = await _connector(c.ipcPath, timeout: Duration.zero);
      final old = MpvIpc(t);
      // (another mpv never had the key: mpv answers "property not found", which is "not ours")
      final mark = await old
          .tryGet('user-data/ecoframes/source')
          .timeout(answerTimeout, onTimeout: () => null)
          .catchError((Object _) => null, test: (e) => e is MpvError);
      if (mark is String && mark.isNotEmpty) {
        try {
          await old.command(['quit'], timeout: answerTimeout);
        } catch (_) {}
        await old.closed.timeout(const Duration(seconds: 3), onTimeout: () {});
      }
      await old.close();
      if (mark is! String || mark.isEmpty) {
        throw _fail(Msg('source.foreign', 'another mpv already uses ${c.ipcPath}; the source viewer leaves it alone', {'pipe': c.ipcPath}));
      }
    } on MpvConnectException {
      // Nothing there: the usual case.
    }
    final int pid;
    try {
      pid = await _launcher(mpvPath, buildSourceMpvArgs(c));
    } catch (e) {
      throw _fail(Msg('source.cannot_start', 'cannot start the source viewer\'s mpv ($mpvPath): $e', {'path': mpvPath, 'error': '$e'}));
    }
    _pid = pid;
    MpvTransport? t;
    try {
      t = await _connector(c.ipcPath, timeout: connectTimeout);
    } on MpvConnectException catch (e) {
      _end(pid);
      throw _fail(Msg('source.no_ipc', 'the source viewer\'s mpv (pid $pid) did not open its IPC: ${e.reason}', {'pid': pid, 'error': e.reason}));
    }
    // every command waits [answerTimeout] (3 s; the tests on a loaded PC give more)
    final ipc = MpvIpc(t, timeout: answerTimeout);
    try {
      await ipc.command(['set_property', 'user-data/ecoframes/source', '$pid'], timeout: firstAnswer);
      for (final p in const ['time-pos', 'duration', 'pause', 'speed', 'container-fps', 'eof-reached', 'idle-active']) {
        await ipc.observe(p);
      }
    } catch (e) {
      await ipc.close();
      _end(pid);
      throw _fail(Msg('source.no_answer', 'the source viewer\'s mpv (pid $pid) did not answer: $e', {'pid': pid, 'error': '$e'}));
    }
    _ipc = ipc;
    _missed = 0;
    ipc.propertyChanges.listen(_onChange);
    ipc.events.listen((e) {
      if (e.name == 'playback-restart') {
        final r = _restart;
        _restart = null;
        if (r != null && !r.isCompleted) r.complete();
      }
    });
    unawaited(ipc.closed.then((_) => _onLost(ipc)));
    _watch?.cancel();
    _watch = Timer.periodic(watchEvery, (_) => unawaited(_check(ipc)));
    _emit(_state.copyWith(health: SourceHealth.ready, clearNote: true));
    return ipc;
  }

  Exception _fail(Msg m) {
    _emit(_state.copyWith(health: SourceHealth.lost, note: m, closed: true));
    return _SourceFailed(m);
  }

  void _end(int pid) {
    if (_probe.isAlive(pid)) {
      try {
        _probe.terminate(pid);
      } catch (_) {}
    }
  }

  /// The watchdog: an mpv that does not answer twice in a row is ended. Its window lives inside the
  /// operator window, and Windows joins the input of the two programs: a hung mpv could hold the
  /// operator's keys, BLACKOUT included.
  Future<void> _check(MpvIpc ipc) async {
    if (!identical(ipc, _ipc) || ipc.isClosed) return;
    try {
      await ipc.command(['get_property', 'pid'], timeout: answerTimeout);
      _missed = 0;
    } catch (_) {
      if (++_missed < 2 || !identical(ipc, _ipc)) return;
      final pid = _pid;
      final was = _state;
      _ipc = null;
      _watch?.cancel();
      if (pid != null) _end(pid);
      await ipc.close();
      _stopShuttle();
      final why = Msg('source.hung', 'the source viewer\'s mpv (pid $pid) stopped answering and was ended', {'pid': pid});
      _emit(_state.copyWith(health: SourceHealth.lost, closed: true, note: why));
      _recoverLater(was, why);
    }
  }

  void _onLost(MpvIpc ipc) {
    if (!identical(ipc, _ipc)) return;
    _ipc = null;
    _watch?.cancel();
    _stopShuttle();
    if (_stopping) return;
    final was = _state;
    const why = Msg('source.lost', 'the source viewer\'s mpv ended; open a film to start it again');
    _emit(_state.copyWith(health: SourceHealth.lost, closed: true, note: why));
    _recoverLater(was, why);
  }

  /// 0.42.1: a new mpv for the film [was] had open, [recoverAfter] later (unless the operator opens or closes a
  /// film meanwhile, or the app closes), at most [maxRecoveries] times within [recoverWindow].
  void _recoverLater(SourceState was, Msg why) {
    final after = recoverAfter;
    if (after == null || _stopping || was.path == null || was.itemId == null) return;
    final now = _clock.elapsed;
    _recoveries.removeWhere((t) => now - t > recoverWindow);
    if (_recoveries.length >= maxRecoveries) {
      _emit(_state.copyWith(
          note: Msg(
              'source.gave_up',
              'the source viewer\'s mpv stopped answering $maxRecoveries times within ${recoverWindow.inMinutes} minutes '
                  '(the laptop is short of memory or busy); open a film to start it again',
              {'n': maxRecoveries, 'min': recoverWindow.inMinutes})));
      return;
    }
    _recoveries.add(now);
    final load = _load;
    _recoverTimer?.cancel();
    _recoverTimer = Timer(after, () => unawaited(_recover(was, why, load)));
  }

  Future<void> _recover(SourceState was, Msg why, int load) async {
    _recoverTimer = null;
    if (_stopping || load != _load) return;
    _emit(_state.copyWith(note: Msg('source.recovering', 'the source viewer starts its mpv again for ${was.title}', {'title': was.title})));
    await _open(was.path!, itemId: was.itemId!, title: was.title ?? '', inS: was.inS, outS: was.outS, at: was.position);
    if (_state.health != SourceHealth.ready || _state.itemId != was.itemId || _state.loading) return;
    _emit(_state.copyWith(
        note: Msg('source.recovered', 'the source viewer started a new mpv and opened ${was.title} again at ${was.timecode}',
            {'title': was.title, 'tc': was.timecode, 'why': why.code})));
  }

  void _onChange(MpvPropertyChange c) {
    final v = c.value;
    switch (c.name) {
      case 'time-pos':
        if (v is num) _emit(_state.copyWith(position: v.toDouble()));
      case 'duration':
        _emit(v is num ? _state.copyWith(duration: v.toDouble()) : _state.copyWith(clearDuration: true));
      case 'container-fps':
        _emit(v is num ? _state.copyWith(rate: FrameRate.fromFps(v.toDouble())) : _state.copyWith(clearRate: true));
      case 'eof-reached':
        final end = v == true;
        if (end && _state.speed > 0) _stopShuttle();
        _emit(_state.copyWith(ended: end, speed: end && _state.speed > 0 ? 0 : null));
      case 'pause':
        // mpv paused itself (the end, keep-open): stopped, unless a shuttle runs (it keeps mpv paused).
        if (v == true && _state.speed > 0 && _shuttle == null) _emit(_state.copyWith(speed: 0));
    }
  }

  // ---- the film ---------------------------------------------------------------------------------------

  @override
  Future<void> open(String path, {required String itemId, required String title, double? inS, double? outS}) =>
      _open(path, itemId: itemId, title: title, inS: inS, outS: outS);

  /// [open], at [at] instead of the in point (0.42.1: a recovery, where the film was).
  Future<void> _open(String path, {required String itemId, required String title, double? inS, double? outS, double? at}) async {
    _stopShuttle();
    _recoverTimer?.cancel();
    _recoverTimer = null;
    final load = ++_load;
    if (path != _state.path) _aid = null;
    final start = at ?? inS ?? 0;
    _emit(_state.copyWith(
        itemId: itemId,
        title: title,
        path: path,
        loading: true,
        speed: 0,
        ended: false,
        position: start,
        clearDuration: true,
        clearRate: true,
        clearNote: true,
        inS: inS,
        outS: outS,
        setMarks: true));
    final asked = _state;
    final MpvIpc ipc;
    try {
      ipc = await _ensure();
    } on _SourceFailed catch (e) {
      // 0.42.1: an mpv that started but did not answer in time (Windows checking a new mpv.exe, a laptop short of
      // memory: our take of 2026-10-10) is tried again; one that cannot start or a foreign one is not.
      if (load == _load && (e.msg.code == 'source.no_answer' || e.msg.code == 'source.no_ipc')) _recoverLater(asked, e.msg);
      return;
    }
    if (load != _load) return;
    try {
      await ipc.set('pause', true);
      await ipc.set('speed', 1);
      await ipc.command([
        'loadfile',
        path,
        'replace',
        -1,
        {'start': '$start'},
      ]);
      if (_state.soundOn) await ipc.set('aid', _aid ?? 'auto');
    } catch (e) {
      if (load == _load) {
        _emit(_state.copyWith(loading: false, note: Msg('source.open_failed', 'the source viewer could not open $path: $e', {'path': path, 'error': '$e'})));
      }
      return;
    }
    if (load == _load) _emit(_state.copyWith(loading: false));
  }

  @override
  void setMarks(double? inS, double? outS) {
    if (inS == _state.inS && outS == _state.outS) return;
    _emit(_state.copyWith(inS: inS, outS: outS, setMarks: true));
  }

  @override
  void setLight(bool light) {
    if (light == _state.light) return;
    _emit(_state.copyWith(light: light));
    // A fast forward that decodes every frame becomes a shuttle while a film plays to the audience.
    if (light && _state.speed > 1 && _shuttle == null) unawaited(setSpeed(_state.speed));
  }

  /// The laptop output found for the source's sound (null: none apart from the hub's card).
  void setSoundDevice(String? name) => _emit(_state.withSoundName(name));

  MpvIpc? _ready() {
    final ipc = _ipc;
    if (ipc == null || ipc.isClosed || !_state.open || _state.loading) return null;
    return ipc;
  }

  double get _last => _state.duration == null ? double.infinity : lastFrameAt(_state.duration!, _state.frameRate);

  @override
  Future<void> setSpeed(double speed) async {
    final ipc = _ready();
    if (ipc == null) return;
    _stopShuttle();
    if (speed == 0) {
      await ipc.set('pause', true);
      await ipc.set('speed', 1);
      _emit(_state.copyWith(speed: 0));
      return;
    }
    // Forwards from the last frame: from the start (or the in point), as a player does.
    if (speed > 0 && (_state.ended || _state.position >= _last - 1e-3)) {
      await _seek(ipc, _state.inS ?? 0, exact: true);
    }
    final decodeAll = speed > 0 && (speed <= 1 || !_state.light);
    if (decodeAll) {
      await ipc.set('speed', speed);
      await ipc.set('pause', false);
      _emit(_state.copyWith(speed: speed, ended: false));
      return;
    }
    await ipc.set('pause', true);
    await ipc.set('speed', 1);
    _emit(_state.copyWith(speed: speed));
    _startShuttle(speed);
  }

  void _startShuttle(double speed) {
    _shuttlePos = _state.position;
    _shuttleClock = Stopwatch()..start();
    _shuttle = Timer.periodic(_state.light ? lightShuttleStep : minShuttleStep, (_) => unawaited(_shuttleStep(speed)));
  }

  void _stopShuttle() {
    _shuttle?.cancel();
    _shuttle = null;
    _shuttleClock = null;
  }

  Future<void> _shuttleStep(double speed) async {
    final ipc = _ipc;
    final clock = _shuttleClock;
    if (_shuttleBusy || ipc == null || clock == null || _shuttle == null) return;
    _shuttleBusy = true;
    try {
      final dt = clock.elapsedMicroseconds / 1e6;
      clock.reset();
      _shuttlePos += speed * dt;
      final end = _last;
      final atEdge = _shuttlePos <= 0 || _shuttlePos >= end;
      _shuttlePos = _shuttlePos.clamp(0, end.isFinite ? end : _shuttlePos).toDouble();
      // 1x and slower backwards: every frame it lands on is exact; faster: keyframes (cheap).
      await _seek(ipc, _shuttlePos, exact: speed.abs() <= 1);
      if (atEdge) {
        _stopShuttle();
        if (_shuttlePos <= 0) await _seek(ipc, 0, exact: true);
        _emit(_state.copyWith(speed: 0));
      }
    } catch (_) {
      _stopShuttle();
    } finally {
      _shuttleBusy = false;
    }
  }

  /// One seek, waiting (up to 1 s) for mpv to show its frame.
  Future<void> _seek(MpvIpc ipc, double t, {required bool exact}) async {
    final r = _restart = Completer<void>();
    await ipc.command(['seek', t, exact ? 'absolute+exact' : 'absolute+keyframes']);
    await r.future.timeout(const Duration(seconds: 1), onTimeout: () {});
  }

  Future<void> _pauseFirst(MpvIpc ipc) async {
    if (_state.speed == 0) return;
    _stopShuttle();
    await ipc.set('pause', true);
    await ipc.set('speed', 1);
    _emit(_state.copyWith(speed: 0));
  }

  @override
  Future<void> step(int frames) async {
    final ipc = _ready();
    if (ipc == null) return;
    await _pauseFirst(ipc);
    if (frames > 0) {
      if (_state.position >= _last - 1e-3) return;
      await ipc.command(['frame-step']);
    } else {
      if (_state.position <= 1e-3) return;
      await ipc.command(['frame-back-step']);
    }
  }

  @override
  Future<void> seekBy(double seconds) async {
    final r = _state.frameRate;
    final f = frameAt(_state.position, r) + (seconds * r.fps).round();
    await seekTo(frameStartMs(max(0, f), r));
  }

  @override
  Future<void> seekTo(double seconds, {bool fast = false}) async {
    final ipc = _ready();
    if (ipc == null) return;
    await _pauseFirst(ipc);
    final r = _state.frameRate;
    final t = min(frameStartMs(frameAt(max(0, seconds), r), r), _last);
    if (_seekBusy) {
      _seekNext = (t: t, fast: fast);
      return;
    }
    _seekBusy = true;
    try {
      var next = (t: t, fast: fast);
      while (true) {
        final gap = Stopwatch()..start();
        await _seek(ipc, next.t, exact: !next.fast);
        if (_state.light && next.fast && _seekNext != null && gap.elapsed < lightSeekGap) {
          await Future<void>.delayed(lightSeekGap - gap.elapsed);
        }
        if (!next.fast && _state.ended && next.t < _last - 1e-3) _emit(_state.copyWith(ended: false));
        final n = _seekNext;
        if (n == null) break;
        _seekNext = null;
        next = n;
      }
    } finally {
      _seekBusy = false;
    }
  }

  @override
  Future<void> setSound(bool on) async {
    if (on && _state.soundName == null) {
      _emit(_state.copyWith(
          note: const Msg('source.no_sound', 'no laptop sound output apart from Inclusia\'s card: the source viewer stays silent')));
      return;
    }
    _emit(_state.copyWith(soundOn: on));
    final ipc = _ipc;
    if (ipc == null || ipc.isClosed || !_state.open) return;
    await ipc.set('aid', on ? (_aid ?? 'auto') : 'no');
  }

  /// The audio track Listen chose (null: mpv's default).
  int? _aid;

  @override
  Future<void> listenTo(int aid) async {
    _aid = aid;
    await setSound(true);
  }

  @override
  Future<void> close() async {
    _stopShuttle();
    _recoverTimer?.cancel();
    _recoverTimer = null;
    _load++;
    _emit(_state.copyWith(closed: true, clearNote: true));
    final ipc = _ipc;
    if (ipc == null || ipc.isClosed) return;
    try {
      await ipc.command(['stop'], timeout: answerTimeout);
    } catch (_) {}
  }

  @override
  Future<void> shutdown() async {
    _stopping = true;
    _recoverTimer?.cancel();
    _recoverTimer = null;
    _stopShuttle();
    _watch?.cancel();
    final ipc = _ipc;
    _ipc = null;
    if (ipc != null && !ipc.isClosed) {
      try {
        await ipc.command(['quit'], timeout: const Duration(seconds: 2));
      } catch (_) {}
      await ipc.closed.timeout(const Duration(seconds: 2), onTimeout: () {});
      await ipc.close();
    }
    final pid = _pid;
    if (pid != null && _probe.isAlive(pid)) {
      for (var i = 0; i < 20 && _probe.isAlive(pid); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      _end(pid);
    }
    _emit(_state.copyWith(health: SourceHealth.off, closed: true));
  }

  Future<void> dispose() async {
    await shutdown();
    await _states.close();
  }
}

class _SourceFailed implements Exception {
  _SourceFailed(this.msg);

  final Msg msg;

  @override
  String toString() => msg.en;
}

/// The laptop outputs the source viewer and the previews may use (0.20.0: also Settings > Sound's
/// list): the active outputs that are not the hub's card (by its USB ID or its name: [hubCardOf], the
/// hub's USB vendor, "Auracast" or "Inclusia" in a name: P11k) and not the show's own device.
List<AudioEndpoint> laptopOutputChoices(List<AudioEndpoint> outputs, {String? showDevice}) {
  bool hub(AudioEndpoint e) =>
      hubCardOf(e) != null ||
      (e.usbId?.toUpperCase().startsWith(hubVendorId) ?? false) ||
      looksLikeHubCardName(e.name) ||
      looksLikeHubCardName(e.usbName);
  return [
    for (final o in outputs)
      if (o.active && !hub(o) && o.id != showDevice) o,
  ];
}

/// The laptop output for the source's sound: one of [laptopOutputChoices]; a headphone output first,
/// then speakers, then any. Null = none (the source stays silent). Never Windows' default output: that
/// may be the hub's card. 0.20.0: [preferred] (Settings > Sound, the operator's choice by the output's
/// name) wins when it is one of those outputs now; else as before.
AudioEndpoint? sourceSoundDevice(List<AudioEndpoint> outputs, {String? showDevice, String? preferred}) {
  final ok = laptopOutputChoices(outputs, showDevice: showDevice);
  if (ok.isEmpty) return null;
  final chosen = preferred == null ? null : ok.where((o) => o.name == preferred).firstOrNull;
  if (chosen != null) return chosen;
  int rank(String n) {
    final l = n.toLowerCase();
    if (l.contains('headphone') || l.contains('headset') || l.contains('ακουστικ')) return 0;
    if (l.contains('speaker') || l.contains('ηχεί')) return 1;
    return 2;
  }

  ok.sort((a, b) => rank(a.name).compareTo(rank(b.name)));
  return ok.first;
}
