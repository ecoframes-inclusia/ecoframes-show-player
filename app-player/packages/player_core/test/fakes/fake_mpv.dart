// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// A fake mpv process: enough of mpv 0.40's JSON IPC for the engine and the supervisor
/// (properties, observe_property, loadfile with per-file options, stop, quit, the events
/// file-loaded, end-file, playback-restart, idle). Several clients may connect ([connect]), as to
/// the real mpv; replies go to the asking connection, events to all, property changes to the
/// connections that observe them. Time moves only when a test calls [advance].
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';

import '../load_wait.dart' show loadTimeout;

class FakeMpv {
  FakeMpv({this.pid = 4242, Map<String, Object?>? props}) {
    this.props.addAll({
      'pid': pid,
      'mpv-version': 'mpv v0.40.0',
      'pause': true,
      'idle-active': true,
      'eof-reached': false,
      'vid': 'auto',
      'sub-visibility': true,
      'secondary-sub-visibility': true,
      'sid': 'auto',
      'secondary-sid': 'no',
      'sub-delay': 0.0,
      'secondary-sub-delay': 0.0,
      'volume': 100,
      'contrast': 0,
      'mute': false,
      'speed': 1,
      'af': <Object?>[],
      'audio-delay': 0.0,
      'current-ao': 'null',
      'lavfi-complex': '',
    });
    if (props != null) this.props.addAll(props);
  }

  final int pid;
  final props = <String, Object?>{};
  final connections = <FakeConnection>[];

  /// Every command received (from any connection), in order.
  final commands = <List<Object?>>[];

  /// Length of each file (s); others are 10 s. Images have no length.
  final durations = <String, double>{};

  /// Files that fail to open (end-file reason error).
  final failing = <String>{};

  /// 0.18.0: films without a sound track (video only): no audio track, no audio output; loaded with
  /// vid=no mpv has nothing to play ("no audio or video data played"); vid=no while loaded is its end.
  final videoOnly = <String>{};

  /// Films without a picture (audio only).
  final audioOnly = <String>{};

  /// The subtitle tracks inside a film (P10), as mpv's track-list has them: lang, title, codec,
  /// default, forced. mpv numbers them before the external files.
  final embeddedSubs = <String, List<Map<String, Object?>>>{};

  /// 0.57.0: the files given with `sub-add`, in order.
  final subsAdded = <String>[];

  /// sid was not given for the file: the fake chose as mpv's auto does (a forced or default track).
  bool _autoSid = false;

  /// The global values of the per-file options of the file that plays (mpv restores them after it).
  final _perFileBefore = <String, Object?>{};

  /// Per-file options the fake keeps as properties while the file plays.
  static const perFileProps = {
    'vid', 'sid', 'secondary-sid', 'sub-delay', 'secondary-sub-delay', 'sub-ass-override', //
    'secondary-sub-ass-override', 'secondary-sub-pos', 'aid', 'start', 'end', ...mpvLookKeys,
    // P11c: the fades, and the intermission's music.
    'contrast', 'volume', 'af', 'loop-file', 'audio-display',
    // P11p: the live mapping of a film's own tracks (mpv then decodes 32-bit float at the card's layout).
    'lavfi-complex',
  };

  /// The text options a film track at the bottom gets its look by (P10, mpvTextLook).
  static const mpvLookKeys = {
    'sub-font', 'sub-font-size', 'sub-color', 'sub-border-style', 'sub-outline-size', 'sub-outline-color', //
    'sub-shadow-offset', 'sub-margin-y', 'sub-margin-x', 'sub-align-y',
  };

  /// The next load first sends a late `file-loaded` of the file before (a race seen on the real mpv).
  bool staleFileLoaded = false;

  /// Playlist entries, as mpv numbers them (loadfile's answer, start-file and end-file).
  int _entry = 0;
  int? _current;

  /// What mpv decodes, when it differs from [audioOut].
  Map<String, Object?>? audioIn;

  /// The audio output mpv "opens" for a film (null = never opens one).
  Map<String, Object?>? audioOut = {'samplerate': 48000, 'channels': 'quad', 'channel-count': 4, 'format': 's16'};

  /// What `video-params` says for a film and for a picture (the holding picture as cover art).
  Map<String, Object?> videoParams = {
    'w': 1920, 'h': 1080, 'aspect': 1.7777777, 'aspect-name': '16:9', 'colormatrix': 'bt.709', //
    'colorlevels': 'limited', 'primaries': 'bt.709', 'gamma': 'bt.1886', 'pixelformat': 'yuv420p',
  };
  Map<String, Object?> holdingParams = {'w': 640, 'h': 360, 'aspect': 1.7777777, 'pixelformat': 'rgb24'};

  /// How long a screenshot takes, and how many were taken.
  Duration screenshotDelay = Duration.zero;
  int screenshots = 0;

  /// Commands that never get an answer (to test timeouts).
  final silentCommands = <String>{};

  /// The next command of each name is answered only after this long (once; a slow first start).
  final slowCommands = <String, Duration>{};

  /// Called with each property read before it is answered (to make something happen mid-way).
  void Function(String prop)? onGet;

  /// Keyframes every this many seconds (null: a keyframe seek is exact, as before P11b).
  double? keyframeEvery;

  /// The keys bound with `keybind` (P11b: Esc and F11 in the projector's window, one screen).
  final keybinds = <String, String>{};

  /// The process ended (crash or quit): no more connections.
  bool dead = false;

  /// 0.46.1 (P12r; the kit's mpv log of 2026-10-25): the audio output was closed with its lost device ("Could not
  /// open/initialize audio device -> no sound"): `current-ao` and `audio-out-params` are unavailable and the film
  /// plays on without sound until the audio opens again ([loseAo]).
  bool aoLost = false;

  /// `ao-reload` opens a lost output again (false: mpv's no-op without an output, as on the kit).
  bool aoReloadWorks = true;

  /// The film's audio selected again (`aid` no then a track, or the `lavfi-complex` off then on) opens a lost
  /// output again.
  bool reselectWorks = true;

  /// How often the lost output was opened again, by what (`ao-reload`, `aid`, `lavfi-complex`).
  final aoReopenedBy = <String>[];
  String? _aoBefore;

  /// The device is gone: no output any more (see [aoLost]).
  void loseAo() {
    aoLost = true;
    _aoBefore = props['current-ao'] as String?;
    props.remove('current-ao');
    _setProp('audio-out-params', null);
  }

  void _reopenAo(String by) {
    if (!aoLost || props['idle-active'] == true) return;
    aoLost = false;
    aoReopenedBy.add(by);
    props['current-ao'] = _aoBefore ?? 'wasapi';
    if (audioOut != null) _setProp('audio-out-params', Map.of(audioOut!));
  }
  double? _end;

  /// A new client connection.
  FakeConnection connect() {
    if (dead) throw MpvConnectException('fake', 'no such pipe (mpv is not running)');
    final c = FakeConnection._(this);
    connections.add(c);
    return c;
  }

  /// mpv crashes: every connection closes.
  Future<void> crash() async {
    dead = true;
    for (final c in List.of(connections)) {
      await c.close();
    }
  }

  /// Plays on for [seconds] if not paused; at the end: eof-reached, paused (keep-open).
  void advance(double seconds) {
    if (props['pause'] == true || props['idle-active'] == true || props['eof-reached'] == true) return;
    final end = _end;
    var pos = ((props['time-pos'] as num?) ?? 0).toDouble() + seconds * ((props['speed'] as num?) ?? 1).toDouble();
    if (end != null && pos >= end) {
      pos = end;
      _setProp('time-pos', pos);
      // mpv 0.40 with keep-open: pause first, then eof-reached (seen in the show log, 2026-10-01)
      _setProp('pause', true);
      _setProp('eof-reached', true);
      return;
    }
    _setProp('time-pos', pos);
  }

  bool get playing => props['pause'] == false && props['idle-active'] == false;

  /// The video track mpv shows for `vid` (no, auto = the film's own track, or an id).
  void _selectVideo() {
    final tracks = (props['track-list'] as List<Map<String, Object?>>?) ?? const [];
    final vid = props['vid'];
    Map<String, Object?>? sel;
    for (final t in tracks) {
      if (t['type'] != 'video') continue;
      if ((vid == 'auto' && t['albumart'] != true) || (vid is int && t['id'] == vid)) {
        sel = t;
        break;
      }
    }
    if (sel == null) {
      props.remove('current-tracks/video/id');
      _setProp('video-params', null);
    } else {
      props['current-tracks/video/id'] = sel['id'];
      _setProp('video-params', sel['albumart'] == true ? holdingParams : videoParams);
    }
  }

  /// The id of the video track shown, or null for none (black).
  Object? get shownVideo => props['current-tracks/video/id'];

  List<Object?>? lastCommand(String name) {
    for (final c in commands.reversed) {
      if (c.isNotEmpty && c[0] == name) return c;
    }
    return null;
  }

  void event(String name, [Map<String, Object?> extra = const {}]) {
    for (final c in connections) {
      c._send({'event': name, ...extra});
    }
  }

  /// Sends a property change as mpv would (also a late one: P11k's stale idle after a stop).
  void notifyProperty(String name, Object? value) => _setProp(name, value);

  void _setProp(String name, Object? value) {
    props[name] = value;
    for (final c in connections) {
      for (final id in c._observed[name] ?? const <int>[]) {
        c._send({'event': 'property-change', 'id': id, 'name': name, 'data': ?value});
      }
    }
  }

  void _handle(FakeConnection from, List<Object?> c, int? id, {bool late = false}) {
    if (!late) commands.add(c);
    final name = c.isEmpty ? '' : c[0] as String;
    if (silentCommands.contains(name)) return;
    final wait = late ? null : slowCommands.remove(name);
    if (wait != null) {
      Timer(wait, () {
        if (!dead) _handle(from, c, id, late: true);
      });
      return;
    }
    switch (name) {
      case 'get_property':
        final p = c[1] as String;
        onGet?.call(p);
        if (props[p] != null) {
          from._reply(id, data: props[p]);
        } else if (p.startsWith('user-data/')) {
          // As mpv 0.40: a user-data key nobody set is not found (not "unavailable").
          from._reply(id, error: 'property not found');
        } else {
          from._reply(id, error: 'property unavailable');
        }
      case 'set_property':
        final was = props[c[1]];
        _setProp(c[1] as String, c[2]);
        // 0.57.0: a subtitle option for the file that plays only (mpv puts the global value back after it)
        final local = (c[1] as String).startsWith('file-local-options/') ? (c[1] as String).substring(19) : null;
        if (local != null && (local.startsWith('sub-') || local.startsWith('secondary-sub-')) && props['idle-active'] != true) {
          if (!_perFileBefore.containsKey(local)) _perFileBefore[local] = props[local];
          props[local] = _typed(local, c[2]);
        }
        // 0.57.0: sid=auto while a film plays: mpv's own choice again (as at a load without sid)
        if (c[1] == 'sid' && c[2] == 'auto' && props['idle-active'] != true) {
          final own = [for (final t in (props['track-list'] as List?) ?? const []) if (t is Map && t['type'] == 'sub' && t['external'] != true) t];
          final t = own.where((t) => t['forced'] == true || t['default'] == true).firstOrNull;
          props['sid'] = t == null ? false : t['id'];
        }
        // (the film's audio selected again after it was off: a new output, when [reselectWorks])
        if (reselectWorks && c[1] == 'aid' && (was == 'no' || was == false) && c[2] != 'no' && c[2] != false) _reopenAo('aid');
        if (reselectWorks && c[1] == 'file-local-options/lavfi-complex' && was == '' && '${c[2]}'.isNotEmpty) _reopenAo('lavfi-complex');
        if (c[1] == 'vid') _selectVideo();
        if (c[1] == 'vid' && videoOnly.contains(props['path']) && props['idle-active'] != true) {
          _setProp('eof-reached', c[2] == 'no' || c[2] == false);
        }
        if (c[1] == 'end' && props['idle-active'] != true) {
          _end = double.tryParse('${c[2]}') ?? (props['duration'] as num?)?.toDouble();
        }
        from._reply(id);
      case 'screenshot-to-file':
        // A picture of the window: there is one only while a video track shows.
        void shot() {
          if (props['video-params'] == null) {
            from._reply(id, error: 'error running command');
          } else {
            File(c[1] as String).writeAsBytesSync([0xFF, 0xD8, ++screenshots, 0xFF, 0xD9]);
            from._reply(id);
          }
        }
        if (screenshotDelay == Duration.zero) {
          shot();
        } else {
          Timer(screenshotDelay, shot);
        }
      case 'seek':
        var t = (c[1] as num).toDouble();
        // A keyframe seek lands on the keyframe at or before the time (P11b's scrubber and shuttle).
        final k = keyframeEvery;
        if (k != null && c.length > 2 && '${c[2]}'.contains('keyframes')) t = (t / k).floorToDouble() * k;
        from._reply(id);
        final end = _end;
        _setProp('time-pos', end != null && t > end ? end : t);
        if (props['eof-reached'] == true && (end == null || t < end)) _setProp('eof-reached', false);
        event('seek');
        event('playback-restart');
      case 'frame-step' || 'frame-back-step':
        // One frame of the film's rate (mpv: the next or the frame before, then paused).
        final fps = ((props['container-fps'] as num?) ?? 25).toDouble();
        final pos = ((props['time-pos'] as num?) ?? 0).toDouble() + (name == 'frame-step' ? 1 : -1) / fps;
        from._reply(id);
        _setProp('pause', true);
        _setProp('time-pos', pos < 0 ? 0.0 : pos);
        event('playback-restart');
      case 'keybind':
        keybinds[c[1] as String] = c[2] as String;
        from._reply(id);
      case 'observe_property':
        final p = c[2] as String;
        (from._observed[p] ??= []).add(c[1] as int);
        from._reply(id);
        from._send({'event': 'property-change', 'id': c[1], 'name': p, 'data': ?props[p]});
      case 'loadfile':
        final entry = ++_entry;
        from._reply(id, data: {'playlist_entry_id': entry});
        _load(c[1] as String, c.length > 4 ? (c[4] as Map).cast<String, Object?>() : const {}, entry);
      case 'stop':
        from._reply(id);
        _unload('stop');
      case 'quit':
        from._reply(id);
        _unload('quit');
        unawaited(crash());
      case 'ao-reload':
        from._reply(id);
        if (aoReloadWorks) _reopenAo('ao-reload');
      // 0.57.0: a subtitle file added to the film that plays (the next id after the film's own and the files),
      // selected unless `auto` or `cached`; or taken out
      case 'sub-add':
        final tracks = [...((props['track-list'] as List?) ?? const []).cast<Map<String, Object?>>()];
        if (props['idle-active'] == true) {
          from._reply(id, error: 'error running command');
          return;
        }
        final subs = tracks.where((t) => t['type'] == 'sub').toList();
        final next = subs.isEmpty ? 1 : subs.map((t) => t['id'] as int).reduce((a, b) => a > b ? a : b) + 1;
        tracks.add({'id': next, 'type': 'sub', 'external': true, 'external-filename': c[1]});
        props['track-list'] = tracks;
        subsAdded.add(c[1] as String);
        if (c.length < 3 || c[2] == 'select') props['sid'] = next;
        from._reply(id);
      case 'sub-remove':
        final tracks = [...((props['track-list'] as List?) ?? const []).cast<Map<String, Object?>>()];
        final i = tracks.indexWhere((t) => t['type'] == 'sub' && t['id'] == c[1]);
        if (i < 0) {
          from._reply(id, error: 'error running command');
          return;
        }
        tracks.removeAt(i);
        props['track-list'] = tracks;
        if (props['sid'] == c[1]) props['sid'] = false;
        if (props['secondary-sid'] == c[1]) props['secondary-sid'] = false;
        from._reply(id);
      default:
        from._reply(id);
    }
  }

  bool _isImage(String p) => p.toLowerCase().endsWith('.png') || p.toLowerCase().endsWith('.jpg');

  void _load(String path, Map<String, Object?> opts, int entry) {
    if (staleFileLoaded) {
      staleFileLoaded = false;
      event('file-loaded');
    }
    if (props['idle-active'] != true) event('end-file', {'reason': 'stop', 'playlist_entry_id': _current});
    _current = entry;
    event('start-file', {'playlist_entry_id': entry});
    if (failing.contains(path)) {
      event('end-file', {'reason': 'error', 'file_error': 'loading failed', 'playlist_entry_id': entry});
      _unload(null);
      return;
    }
    final start = double.tryParse('${opts['start'] ?? ''}') ?? 0;
    final image = _isImage(path);
    final dur = image ? null : (durations[path] ?? 10.0);
    _end = image ? null : (double.tryParse('${opts['end'] ?? ''}') ?? dur);
    props['path'] = path;
    final subFiles = '${opts['sub-files'] ?? ''}'.split(subFileSeparator).where((x) => x.isNotEmpty).toList();
    final own = image ? const <Map<String, Object?>>[] : (embeddedSubs[path] ?? const []);
    final tracks = <Map<String, Object?>>[
      if (image || !audioOnly.contains(path)) {'id': 1, 'type': 'video', 'albumart': false, 'external': false},
      if (!image && !videoOnly.contains(path)) {'id': 1, 'type': 'audio', 'albumart': false, 'external': false, 'demux-samplerate': 48000},
      if (opts['cover-art-files'] != null)
        {'id': image || !audioOnly.contains(path) ? 2 : 1, 'type': 'video', 'albumart': true, 'external': true, //
         'external-filename': opts['cover-art-files']},
      for (var i = 0; i < own.length; i++) {...own[i], 'id': i + 1, 'type': 'sub', 'external': false},
      for (var i = 0; i < subFiles.length; i++)
        {'id': own.length + i + 1, 'type': 'sub', 'external': true, 'external-filename': subFiles[i]},
    ];
    props['track-list'] = tracks;
    _restorePerFile();
    if (!opts.containsKey('sid')) {
      // mpv's auto choice, simplified: the first forced or default track of the film.
      final i = own.indexWhere((t) => t['forced'] == true || t['default'] == true);
      props['sid'] = i < 0 ? false : i + 1;
      _autoSid = true;
    }
    for (final e in opts.entries) {
      if (!perFileProps.contains(e.key)) continue;
      _perFileBefore[e.key] = props[e.key];
      props[e.key] = _typed(e.key, e.value);
    }
    if (videoOnly.contains(path) && (props['vid'] == 'no' || props['vid'] == false)) {
      event('end-file', {'reason': 'error', 'file_error': 'no audio or video data played', 'playlist_entry_id': entry});
      _unload(null);
      return;
    }
    _selectVideo();
    _setProp('idle-active', false);
    _setProp('eof-reached', false);
    _setProp('duration', dur);
    _setProp('container-fps', image ? null : 25.0);
    _setProp('time-pos', image ? 0.0 : start);
    if (!image && audioOut != null && !videoOnly.contains(path)) {
      final live = '${opts['lavfi-complex'] ?? ''}'.isNotEmpty;
      _setProp('audio-params', live ? {...audioOut!, 'format': 'float'} : Map.of(audioIn ?? audioOut!));
      _setProp('audio-out-params', Map.of(audioOut!));
    } else {
      _setProp('audio-params', null);
      _setProp('audio-out-params', null);
    }
    _setProp('frame-drop-count', 0);
    _setProp('decoder-frame-drop-count', 0);
    event('file-loaded');
    event('playback-restart');
  }

  /// What sub-files is split by (mpv: `;` on Windows, `:` elsewhere).
  String subFileSeparator = Platform.isWindows ? ';' : ':';

  void _restorePerFile() {
    if (_autoSid) props['sid'] = 'auto';
    _autoSid = false;
    props.addAll(_perFileBefore);
    _perFileBefore.clear();
  }

  /// A per-file option's string as the property mpv would report.
  static Object? _typed(String key, Object? v) {
    if (v is! String) return v;
    if (key.endsWith('delay')) return double.tryParse(v) ?? v;
    if (key == 'vid' || key == 'sid' || key == 'secondary-sid' || key == 'aid') return int.tryParse(v) ?? v;
    if (key == 'contrast' || key == 'volume') return int.tryParse(v) ?? v;
    return v;
  }

  void _unload(String? reason) {
    if (reason != null && props['idle-active'] != true) event('end-file', {'reason': reason});
    _restorePerFile();
    props.remove('track-list');
    props.remove('current-tracks/video/id');
    _setProp('video-params', null);
    props.remove('path');
    _setProp('audio-out-params', null);
    _setProp('audio-params', null);
    _end = null;
    _setProp('time-pos', null);
    _setProp('duration', null);
    _setProp('eof-reached', false);
    _setProp('idle-active', true);
    event('idle');
  }
}

/// One client connection to a [FakeMpv].
class FakeConnection implements MpvTransport {
  FakeConnection._(this._mpv);

  final FakeMpv _mpv;
  final _in = StreamController<List<int>>();
  final _observed = <String, List<int>>{};
  final _buf = StringBuffer();
  bool closed = false;

  @override
  Stream<List<int>> get input => _in.stream;

  @override
  Future<void> write(List<int> bytes) async {
    if (closed) throw MpvConnectException('fake', 'closed');
    _buf.write(utf8.decode(bytes));
    var s = _buf.toString();
    _buf.clear();
    int nl;
    while ((nl = s.indexOf('\n')) >= 0) {
      final line = s.substring(0, nl);
      s = s.substring(nl + 1);
      final m = jsonDecode(line) as Map<String, Object?>;
      scheduleMicrotask(() {
        if (!closed) _mpv._handle(this, (m['command'] as List).cast<Object?>(), m['request_id'] as int?);
      });
    }
    _buf.write(s);
  }

  @override
  Future<void> close() async {
    closed = true;
    _mpv.connections.remove(this);
    if (!_in.isClosed) await _in.close();
  }

  void _send(Map<String, Object?> m) {
    if (!closed && !_in.isClosed) _in.add(utf8.encode('${jsonEncode(m)}\n'));
  }

  void _reply(int? id, {Object? data, String error = 'success'}) {
    if (id == null) return;
    _send({'data': ?data, 'request_id': id, 'error': error});
  }
}

/// Lets microtasks and zero timers run (the fake answers in microtasks).
Future<void> settle([int rounds = 5]) async {
  for (var i = 0; i < rounds; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// Waits (up to [timeout]) until [cond] holds; for work that includes real file I/O or real timers.
/// 0.42.0 (our loaded gates of 2026-10-10): the bound only stops a hang ([loadTimeout]); on a quiet PC
/// it returns at once.
Future<void> waitFor(bool Function() cond, {Duration timeout = loadTimeout}) async {
  final sw = Stopwatch()..start();
  while (!cond()) {
    if (sw.elapsed > timeout) throw StateError('condition not met within $timeout');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}
