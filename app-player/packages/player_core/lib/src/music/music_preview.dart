// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The RADIO / MUSIC panel's laptop player (P11h, the design notes of the player "Version 0.19.0 (P11h)"): a
/// small mpv of its own that plays an entry of the music list only on the laptop, for listening
/// first. It never plays to the hub's card (an explicit laptop output found as the source viewer's,
/// never Windows' default, which could be the hub; or no sound at all), has no window, runs below
/// normal priority, and recovers from a dropped stream as the hall's music does ([MusicSession]).
library;

import 'dart:async';
import 'dart:io';

import '../mpv/ipc.dart';
import '../mpv/process_probe.dart';
import '../mpv/supervisor.dart' show MpvLauncher, launchDetached;
import '../mpv/transport.dart';
import '../msg.dart';
import 'music_session.dart';
import 'music_tracks.dart' show trackTitle;

/// The laptop player's mpv command line.
class MusicPreviewLaunch {
  const MusicPreviewLaunch({required this.ipcPath, this.audioDevice, this.logFile, this.extraArgs = const []});

  final String ipcPath;

  /// mpv's id of a laptop output that is not the hub's card (`wasapi/{...}`); null = no sound (tests).
  final String? audioDevice;
  final String? logFile;

  /// Appended last.
  final List<String> extraArgs;
}

/// No picture, no keys, shared sound on the laptop's own output (never exclusive, never the hub's
/// card), below-normal priority (the program's mpv and the USB sound first), idle until told.
List<String> buildMusicPreviewArgs(MusicPreviewLaunch c) => [
      '--no-config',
      if (c.logFile != null) '--log-file=${c.logFile}',
      '--input-ipc-server=${c.ipcPath}',
      '--vo=null',
      '--vid=no',
      '--force-window=no',
      '--idle=yes',
      '--keep-open=always',
      if (Platform.isWindows) '--priority=belownormal',
      '--audio-exclusive=no',
      if (c.audioDevice == null) '--ao=null' else ...['--ao=wasapi', '--audio-device=${c.audioDevice}'],
      '--volume=$defaultMusicVolume',
      '--volume-max=100',
      '--audio-display=no',
      '--osc=no',
      '--load-stats-overlay=no',
      '--load-console=no',
      '--ytdl=no',
      '--input-default-bindings=no',
      '--input-media-keys=no',
      '--media-controls=no',
      '--stop-screensaver=no',
      '--title=EcoFrames Show Player - music preview',
      '--terminal=no',
      ...c.extraArgs,
    ];

class MusicPreview {
  MusicPreview({
    required this.mpvPath,
    required this.launch,
    MpvConnector? connector,
    MpvLauncher? launcher,
    ProcessProbe? probe,
    this.connectTimeout = const Duration(seconds: 15),
    this.firstAnswer = const Duration(seconds: 30),
    this.answerTimeout = const Duration(seconds: 3),
    this.fadeOut = const Duration(seconds: 2),
    this.retryDelays = const [Duration(seconds: 2), Duration(seconds: 5), Duration(seconds: 10)],
    DateTime Function()? clock,
  })  : _connector = connector ?? connectMpv,
        _launcher = launcher ?? launchDetached,
        _probe = probe ?? const SystemProcessProbe(),
        _now = clock ?? DateTime.now;

  final String mpvPath;

  /// How mpv is started; the laptop output is found at each start.
  FutureOr<MusicPreviewLaunch> Function() launch;
  final Duration connectTimeout;
  final Duration firstAnswer;
  final Duration answerTimeout;
  final Duration fadeOut;
  final List<Duration> retryDelays;

  /// Show log lines (`music` with target laptop).
  void Function(String type, Map<String, Object?> data)? log;

  final MpvConnector _connector;
  final MpvLauncher _launcher;
  final ProcessProbe _probe;
  final DateTime Function() _now;
  final _views = StreamController<MusicView?>.broadcast(sync: true);
  MusicView? _view;
  MpvIpc? _ipc;
  int? _pid;
  Future<MpvIpc>? _starting;
  MusicSession? _session;
  int _volume = defaultMusicVolume;
  int _load = 0;
  int _failedFor = -1;
  int _endedFor = -1;

  /// The load mpv started playing (idle-active went false).
  int _activeFor = -1;
  MusicStatus _status = MusicStatus.playing;
  bool _fading = false;
  Timer? _retry;
  bool _stopping = false;

  /// What plays on the laptop, or null.
  MusicView? get view => _view;
  Stream<MusicView?> get views => _views.stream;
  int get volume => _volume;

  /// Why the last start failed (no mpv, no answer), until the next play.
  Msg? note;

  /// The pid of the laptop player's mpv (tests).
  int? get pid => _pid;

  /// One of mpv's properties now (tests); null without mpv.
  Future<Object?> read(String property) async {
    final ipc = _ipc;
    if (ipc == null || ipc.isClosed) return null;
    return ipc.tryGet(property);
  }

  void _emit() {
    final s = _session;
    _view = s == null
        ? null
        : MusicView(target: MusicTarget.laptop, cue: s.cue, track: s.track, volume: _volume, status: _status, from: s.from, fading: _fading);
    if (!_views.isClosed) _views.add(_view);
  }

  void _log(Map<String, Object?> data) => log?.call('music', {'target': MusicTarget.laptop.json, ...data});

  // ---- mpv's life -------------------------------------------------------------------------------------

  Future<MpvIpc> _ensure() {
    final ipc = _ipc;
    if (ipc != null && !ipc.isClosed) return Future.value(ipc);
    return _starting ??= _start().whenComplete(() => _starting = null);
  }

  Future<MpvIpc> _start() async {
    _stopping = false;
    final c = await launch();
    // A laptop player of an earlier run (the app crashed): ours, so it quits; any other mpv is left alone.
    try {
      final t = await _connector(c.ipcPath, timeout: Duration.zero);
      final old = MpvIpc(t);
      final mark = await old
          .tryGet('user-data/ecoframes/music')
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
        throw _Failed(Msg('music.foreign', 'another mpv already uses ${c.ipcPath}; the laptop player leaves it alone', {'pipe': c.ipcPath}));
      }
    } on MpvConnectException {
      // nothing there: the usual case
    }
    final int pid;
    try {
      pid = await _launcher(mpvPath, buildMusicPreviewArgs(c));
    } catch (e) {
      throw _Failed(Msg('music.cannot_start', 'cannot start the laptop player\'s mpv ($mpvPath): $e', {'path': mpvPath, 'error': '$e'}));
    }
    _pid = pid;
    MpvTransport t;
    try {
      t = await _connector(c.ipcPath, timeout: connectTimeout);
    } on MpvConnectException catch (e) {
      _end(pid);
      throw _Failed(Msg('music.no_ipc', 'the laptop player\'s mpv (pid $pid) did not open its IPC: ${e.reason}', {'pid': pid, 'error': e.reason}));
    }
    // every command waits [answerTimeout] (3 s; the tests on a loaded PC give more)
    final ipc = MpvIpc(t, timeout: answerTimeout);
    try {
      await ipc.command(['set_property', 'user-data/ecoframes/music', '$pid'], timeout: firstAnswer);
      for (final p in const ['time-pos', 'eof-reached', 'idle-active']) {
        await ipc.observe(p);
      }
    } catch (e) {
      await ipc.close();
      _end(pid);
      throw _Failed(Msg('music.no_answer', 'the laptop player\'s mpv (pid $pid) did not answer: $e', {'pid': pid, 'error': '$e'}));
    }
    _ipc = ipc;
    ipc.propertyChanges.listen(_onChange);
    ipc.events.listen(_onEvent);
    unawaited(ipc.closed.then((_) => _onLost(ipc)));
    return ipc;
  }

  void _end(int pid) {
    if (_probe.isAlive(pid)) {
      try {
        _probe.terminate(pid);
      } catch (_) {}
    }
  }

  void _onLost(MpvIpc ipc) {
    if (!identical(ipc, _ipc)) return;
    _ipc = null;
    if (_stopping) return;
    final s = _session;
    if (s != null) {
      _session = null;
      _retry?.cancel();
      _log({'on': false, ...s.cue.logData, 'how': 'lost'});
      note = const Msg('music.preview_lost', 'The laptop player\'s mpv ended; Play starts it again.');
      _emit();
    }
  }

  void _onChange(MpvPropertyChange c) {
    final s = _session;
    if (s == null) return;
    switch (c.name) {
      case 'time-pos':
        final v = c.value;
        if (v is num && v > 0.5) {
          s.playing(_now());
          final st = s.onFallback ? MusicStatus.fallback : MusicStatus.playing;
          if (st != _status) {
            if (_status == MusicStatus.reconnecting) _log({'event': 'reconnected', ...s.cue.logData});
            _status = st;
            _emit();
          }
        }
      case 'eof-reached':
        if (c.value == true) _trackEnded();
      case 'idle-active':
        // (mpv idle before the first load, or between loads, is not a failure: only after this load played)
        if (c.value == false) _activeFor = _load;
        if (c.value == true && _activeFor == _load) _failed('idle');
    }
  }

  void _onEvent(MpvEvent e) {
    if (e.name != 'end-file' || _session == null) return;
    final r = e.data['reason'];
    if (r == 'eof') _trackEnded();
    if (r == 'error') _failed('error', error: e.data['file_error'] == null ? null : '${e.data['file_error']}');
  }

  // ---- the music ----------------------------------------------------------------------------------------

  /// [cue] on the laptop at [volume] (or the last level).
  Future<void> play(MusicCue cue, {int? volume}) async {
    if (cue.tracks.isEmpty) throw StateError('${cue.name}: nothing to play');
    if (volume != null) _volume = volume.clamp(0, 100);
    note = null;
    final was = _session;
    _retry?.cancel();
    if (was != null) _log({'on': false, ...was.cue.logData, 'how': 'replaced'});
    final s = MusicSession(cue, retryDelays: retryDelays);
    _session = s;
    _status = MusicStatus.playing;
    _fading = false;
    _emit();
    try {
      await _loadTrack(s);
    } on _Failed catch (e) {
      _session = null;
      note = e.msg;
      _emit();
      rethrow;
    }
    _log({'on': true, ...cue.logData, 'volume': _volume});
  }

  Future<void> _loadTrack(MusicSession s) async {
    final ipc = await _ensure();
    if (_session != s) return;
    final load = ++_load;
    await ipc.set('pause', false);
    await ipc.command([
      'loadfile', s.track, 'replace', -1, {
        'volume': '$_volume',
        'force-media-title': s.cue.name,
        if (s.cue.isStream) 'stream-lavf-o': 'reconnect=1,reconnect_streamed=1,reconnect_delay_max=4',
      }
    ]);
    if (load == _load) _emit();
  }

  void _trackEnded() {
    final s = _session;
    if (s == null || _endedFor == _load || _failedFor == _load) return;
    _endedFor = _load;
    if (s.cue.isStream) return _failed('ended');
    s.next();
    unawaited(_loadTrack(s).catchError((Object e) => _failed('error', error: '$e')));
  }

  void _failed(String why, {String? error}) {
    final s = _session;
    if (s == null || _failedFor == _load || _stopping) return;
    _failedFor = _load;
    final failedTrack = s.track;
    switch (s.failed(_now())) {
      case MusicPlayTrack(:final delay, :final reconnect, :final attempt):
        if (reconnect) {
          _status = MusicStatus.reconnecting;
          _log({'event': 'reconnect', ...s.cue.logData, 'attempt': attempt, 'delay_s': delay.inMilliseconds / 1000, 'why': why, 'error': ?error});
        } else {
          _log({'event': 'skip', ...s.cue.logData, 'track': trackTitle(failedTrack), 'why': why, 'error': ?error});
        }
        _retry?.cancel();
        _retry = Timer(delay, () => _again(s));
      case MusicFallBack(:final cue, :final from):
        _status = MusicStatus.fallback;
        _log({'event': 'fallback', ...cue.logData, 'from': from.entryId, 'from_name': from.name, 'why': why});
        _retry?.cancel();
        _retry = Timer(Duration.zero, () => _again(s));
      case MusicGiveUp(:final reason):
        _session = null;
        _retry?.cancel();
        note = reason;
        _log({'on': false, ...s.cue.logData, 'how': 'gave_up'});
    }
    _emit();
  }

  Future<void> _again(MusicSession s) async {
    if (_session != s) return;
    try {
      await _loadTrack(s);
    } catch (e) {
      _failed('error', error: '$e');
    }
  }

  /// The music fades out over [fadeOut] (or stops at once) and the laptop player goes quiet.
  Future<void> stop({String how = 'operator', bool fade = true}) async {
    final s = _session;
    if (s == null) return;
    _retry?.cancel();
    final ipc = _ipc;
    if (fade && ipc != null && !ipc.isClosed) {
      _fading = true;
      _emit();
      const steps = 10;
      for (final v in musicFadeSteps(_volume, steps: steps)) {
        if (_session != s) break;
        try {
          await ipc.set('volume', v);
        } catch (_) {
          break;
        }
        await Future<void>.delayed(fadeOut ~/ steps);
      }
      _fading = false;
    }
    if (_session != s) return;
    _session = null;
    ++_load;
    if (ipc != null && !ipc.isClosed) {
      try {
        await ipc.command(['stop']);
      } catch (_) {}
    }
    _log({'on': false, ...s.cue.logData, 'how': how});
    _emit();
  }

  /// The level now (and for the next music).
  Future<void> setVolume(int v) async {
    _volume = v.clamp(0, 100);
    final ipc = _ipc;
    if (_session != null && !_fading && ipc != null && !ipc.isClosed) {
      try {
        await ipc.set('volume', _volume);
      } catch (_) {}
    }
    _emit();
  }

  /// mpv quits (the app closes).
  Future<void> shutdown() async {
    _stopping = true;
    _retry?.cancel();
    final s = _session;
    _session = null;
    if (s != null) _log({'on': false, ...s.cue.logData, 'how': 'quit'});
    final ipc = _ipc;
    _ipc = null;
    if (ipc != null && !ipc.isClosed) {
      try {
        await ipc.command(['quit'], timeout: answerTimeout);
      } catch (_) {}
      await ipc.close();
    }
    final pid = _pid;
    if (pid != null) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      _end(pid);
    }
    _emit();
  }

  Future<void> dispose() async {
    await shutdown();
    await _views.close();
  }
}

class _Failed implements Exception {
  _Failed(this.msg);

  final Msg msg;

  @override
  String toString() => msg.en;
}
