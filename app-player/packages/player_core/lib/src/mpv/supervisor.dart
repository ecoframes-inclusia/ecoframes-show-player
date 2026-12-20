// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Starts mpv, watches it and finds it again (the design notes of the player "Two processes").
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../msg.dart';
import '../util/atomic_file.dart';
import 'ipc.dart';
import 'mpv_args.dart';
import 'process_probe.dart';
import 'transport.dart';

enum EngineHealth {
  /// Not started yet.
  stopped,

  /// Looking for mpv or starting it.
  starting,

  /// Connected to our mpv.
  ready,

  /// mpv ended or stopped answering; [MpvSupervisor] starts a new, black one when it can.
  lost,

  /// Another mpv (not started by this app) holds the IPC name; the app leaves it alone.
  foreign,
}

class EngineStatus {
  const EngineStatus(this.health,
      {this.message = '', this.note, this.pid, this.version, this.reattached = false, this.losses = 0});

  final EngineHealth health;

  /// For the operator (English).
  final String message;

  /// [message] with its code, for the operator's language; null = [message] only.
  final Msg? note;

  /// What the operator reads: [note], or [message] as it is.
  Msg get msg => note ?? Msg('text', message);
  final int? pid;

  /// mpv's `mpv-version`, e.g. "mpv v0.40.0".
  final String? version;

  /// This mpv was found running (the app restarted), not started now.
  final bool reattached;

  /// How many times mpv was lost since the app started (an alarm while above 0).
  final int losses;

  bool get isPinned => version == null || version == pinnedMpvVersion;

  @override
  String toString() => 'EngineStatus(${health.name}, $message)';
}

/// What the supervisor wrote about the mpv it started (engine.json in the state folder).
class EngineRecord {
  const EngineRecord({required this.pid, required this.ipcPath, required this.instance, required this.mpvPath, required this.started});

  final int pid;
  final String ipcPath;
  final String instance;
  final String mpvPath;
  final DateTime started;

  Map<String, Object?> toJson() => {
        'pid': pid,
        'ipc': ipcPath,
        'instance': instance,
        'mpv': mpvPath,
        'started': started.toIso8601String(),
      };

  static EngineRecord? fromJson(Object? j) {
    if (j is! Map<String, Object?>) return null;
    final pid = j['pid'], ipc = j['ipc'], inst = j['instance'], mpv = j['mpv'], st = j['started'];
    if (pid is! int || ipc is! String || inst is! String || mpv is! String || st is! String) return null;
    final started = DateTime.tryParse(st);
    if (started == null) return null;
    return EngineRecord(pid: pid, ipcPath: ipc, instance: inst, mpvPath: mpv, started: started);
  }

  static String fileIn(String stateDir) => '$stateDir${Platform.pathSeparator}engine.json';

  static EngineRecord? load(String stateDir) {
    try {
      return fromJson(jsonDecode(File(fileIn(stateDir)).readAsStringSync()));
    } catch (_) {
      return null;
    }
  }

  Future<void> save(String stateDir) async {
    await Directory(stateDir).create(recursive: true);
    await writeFileAtomic(fileIn(stateDir), const JsonEncoder.withIndent('  ').convert(toJson()));
  }
}

/// Starts mpv detached; returns its pid.
typedef MpvLauncher = Future<int> Function(String executable, List<String> args);

Future<int> launchDetached(String executable, List<String> args) async =>
    (await Process.start(executable, args, mode: ProcessStartMode.detached)).pid;

/// Called with each new connection to our mpv; [reattached] = it was already running.
typedef OnConnected = FutureOr<void> Function(MpvIpc ipc, bool reattached);

class MpvSupervisor {
  MpvSupervisor({
    required this.mpvPath,
    required this.stateDir,
    MpvConnector? connector,
    MpvLauncher? launcher,
    ProcessProbe? probe,
    this.connectTimeout = const Duration(seconds: 10),
    this.slowStartLimit = const Duration(seconds: 60),
    this.startAttempts = 3,
    this.retryDelay = const Duration(seconds: 2),
    this.answerTimeout = const Duration(seconds: 3),
    this.firstAnswerLimit = const Duration(seconds: 30),
    this.autoRestart = true,
    this.onConnected,
    this.owner,
    this.ipcTimeout = const Duration(seconds: 3),
    Random? random,
  })  : _connector = connector ?? connectMpv,
        _launcher = launcher ?? launchDetached,
        _probe = probe ?? const SystemProcessProbe(),
        _random = random ?? Random.secure();

  final String mpvPath;
  final String stateDir;
  final Duration connectTimeout;

  /// How long a started mpv may take to open its IPC while its process runs (a busy laptop): the
  /// supervisor keeps connecting until then, then ends it and starts another, at most
  /// [startAttempts] times, [retryDelay] apart. An mpv the app started is never left running
  /// unanswered: it would hold the pipe's name without the instance id, as a "foreign" mpv.
  final Duration slowStartLimit;
  final int startAttempts;
  final Duration retryDelay;

  /// How long a started mpv may take to answer its first command (its name) once its IPC is open.
  final Duration answerTimeout;

  /// The same for the first mpv this supervisor starts (the app's start): a freshly unpacked mpv.exe
  /// can take several seconds before it answers while Windows Defender checks it (2026-10-02:
  /// no answer within 3 s, so the player ended it, started another and showed an alarm). The
  /// restarts after a loss keep [answerTimeout], so a hung mpv is replaced quickly during a show.
  final Duration firstAnswerLimit;

  /// After mpv is lost, start a new, black one at once (the projector goes back to black).
  final bool autoRestart;

  /// P11k (2026-10-04): which app starts mpv (`show-player <version> <folder>`), kept in mpv as
  /// user-data/ecoframes/owner. A running mpv of another owner (another version or folder: we
  /// swapping the package) is replaced when it shows nothing (idle), else kept with a note: the
  /// picture of the moment is never cut. Null (tests): any mpv of the app is taken over, as before.
  final String? owner;

  /// How long one command may wait for mpv's answer (MpvIpc's timeout): 3 s in the app, so a hung mpv
  /// is seen at once during a show; the real-mpv tests give a PC loaded by other sessions more (P11k).
  final Duration ipcTimeout;
  OnConnected? onConnected;

  /// 0.46.0 (P12q): the config for the new mpv after a loss, from the old one (the app starts it without Inclusia's
  /// card while that card is away: mpv would otherwise open a device that is not there, or Windows' default). Null:
  /// the same config. A failure keeps the old config.
  Future<MpvLaunchConfig> Function(MpvLaunchConfig old)? beforeRestart;

  final MpvConnector _connector;
  final MpvLauncher _launcher;
  final ProcessProbe _probe;
  final Random _random;
  final _status = StreamController<EngineStatus>.broadcast();

  MpvLaunchConfig? _config;
  MpvIpc? _ipc;
  int? _pid;
  String? _version;
  var _stopping = false;
  var _losses = 0;
  var _launched = 0;
  EngineStatus _current = const EngineStatus(EngineHealth.stopped, message: 'not started');

  MpvIpc? get ipc => _ipc;
  EngineStatus get status => _current;
  Stream<EngineStatus> get statusStream => _status.stream;

  /// The config mpv was (or will be) started with.
  MpvLaunchConfig? get config => _config;

  /// Finds our running mpv at [config]'s IPC path and reattaches, or starts a new one.
  Future<void> start(MpvLaunchConfig config) async {
    _config = config;
    _stopping = false;
    _set(EngineHealth.starting, const Msg('mpv.looking', 'looking for a running mpv'));
    MpvTransport? t;
    try {
      t = await _connector(config.ipcPath, timeout: Duration.zero);
    } on MpvConnectException {
      t = null;
    }
    if (t != null) {
      final ipc = MpvIpc(t, timeout: ipcTimeout);
      Object? inst;
      Object? pid;
      try {
        inst = await ipc.tryGet('user-data/ecoframes/instance');
        pid = await ipc.tryGet('pid');
      } catch (_) {
        inst = null;
      }
      if (inst is String && inst.isNotEmpty) {
        final mine = owner;
        final theirs = mine == null ? null : await _tolerant(ipc, 'user-data/ecoframes/owner');
        if (mine != null && theirs != mine) {
          final by = theirs is String && theirs.isNotEmpty ? theirs : 'an older Show Player';
          if (await _tolerant(ipc, 'idle-active') == true) {
            // Nothing on the projector: quit it and start this version's own mpv.
            _ipc = ipc;
            _pid = pid is int ? pid : null;
            await _quitMpv();
            _stopping = false;
            _set(EngineHealth.starting,
                Msg('mpv.owner_replaced', "the running mpv was started by $by and showed nothing: quit, starting this version's own",
                    {'by': by}));
            await _launch();
            return;
          }
          await _adopt(ipc, pid is int ? pid : null, reattached: true);
          _set(
              EngineHealth.ready,
              Msg(
                  'mpv.owner_kept',
                  'found the running mpv again, started by $by: kept, as it shows the picture of the moment; '
                      "to use this version's own mpv after the show: Stop to black, quit the app and start it again",
                  {'by': by}),
              reattached: true);
          return;
        }
        await _adopt(ipc, pid is int ? pid : null, reattached: true);
        return;
      }
      await ipc.close();
      _set(
          EngineHealth.foreign,
          Msg('mpv.foreign',
              'another mpv already uses ${config.ipcPath}; the Show Player leaves it alone. Close that mpv, then restart the app.',
              {'pipe': config.ipcPath}));
      return;
    }
    await _launch();
  }

  /// Quits our mpv and starts a new one with [config] (the display or the audio output changed;
  /// the engine allows it only while the output is not locked).
  Future<void> restartWith(MpvLaunchConfig config) async {
    _config = config;
    await _quitMpv();
    _stopping = false;
    await _launch();
  }

  /// The app is closing: let go of mpv, which keeps running (and keeps the projector as it is).
  Future<void> detach() async {
    _stopping = true;
    await _ipc?.close();
    _ipc = null;
  }

  /// Quits mpv (tests, and quitting the whole show).
  Future<void> shutdown() async {
    await _quitMpv();
    _set(EngineHealth.stopped, const Msg('mpv.quit', 'mpv quit'));
  }

  Future<void> _quitMpv() async {
    _stopping = true;
    final ipc = _ipc;
    _ipc = null;
    if (ipc == null) return;
    try {
      await ipc.command(['quit'], timeout: const Duration(seconds: 2));
    } catch (_) {}
    await ipc.closed.timeout(const Duration(seconds: 3), onTimeout: () {});
    await ipc.close();
    final pid = _pid;
    if (pid != null) {
      for (var i = 0; i < 30 && _probe.isAlive(pid); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  }

  Future<void> _launch() async {
    final c = _config!;
    for (var attempt = 1; attempt <= startAttempts && !_stopping; attempt++) {
      _set(
          EngineHealth.starting,
          attempt == 1
              ? const Msg('mpv.starting', 'starting mpv')
              : Msg('mpv.starting_again', 'starting mpv again (try $attempt of $startAttempts)', {'n': attempt, 'of': startAttempts}));
      final int pid;
      try {
        pid = await _launcher(mpvPath, buildMpvArgs(c));
      } catch (e) {
        _set(EngineHealth.lost, Msg('mpv.cannot_start', 'cannot start mpv ($mpvPath): $e', {'path': mpvPath, 'error': '$e'}));
        return;
      }
      final first = _launched++ == 0;
      final problem = await _takeOver(c, pid, first: first);
      if (problem == null) return;
      // Ours and not answering: end it, so it never holds the pipe's name as a "foreign" mpv.
      if (_probe.isAlive(pid)) {
        try {
          _probe.terminate(pid);
        } catch (_) {}
      }
      final again = attempt < startAttempts && !_stopping;
      _set(EngineHealth.lost, Msg('mpv.start_problem', '$problem${again ? '; starting it again' : ''}', {'problem': problem, 'again': again}),
          pid: pid);
      if (again) await Future<void>.delayed(retryDelay);
    }
  }

  /// Connects to the mpv [pid] just started, names it and adopts it; the reason when that fails.
  /// While its process runs it may take up to [slowStartLimit] to open its IPC, then [answerTimeout]
  /// to answer ([firstAnswerLimit] when it is the [first] mpv of this supervisor).
  Future<Msg?> _takeOver(MpvLaunchConfig c, int pid, {bool first = false}) async {
    final sw = Stopwatch()..start();
    MpvTransport? t;
    var reason = '';
    try {
      t = await _connector(c.ipcPath, timeout: connectTimeout);
    } on MpvConnectException catch (e) {
      reason = e.reason;
    }
    while (t == null && !_stopping && _probe.isAlive(pid) && sw.elapsed < slowStartLimit) {
      _set(EngineHealth.starting,
          Msg('mpv.slow', 'mpv (pid $pid) is slow to open its IPC (${sw.elapsed.inSeconds} s)', {'pid': pid, 's': sw.elapsed.inSeconds}),
          pid: pid);
      try {
        t = await _connector(c.ipcPath, timeout: const Duration(seconds: 2));
      } on MpvConnectException catch (e) {
        reason = e.reason;
      }
    }
    if (t == null) {
      return _probe.isAlive(pid)
          ? Msg('mpv.no_ipc', 'mpv (pid $pid) did not open its IPC within ${sw.elapsed.inSeconds} s: $reason',
              {'pid': pid, 's': sw.elapsed.inSeconds, 'error': reason})
          : Msg('mpv.ended_starting', 'mpv (pid $pid) ended while starting: $reason', {'pid': pid, 'error': reason});
    }
    final ipc = MpvIpc(t, timeout: ipcTimeout);
    final instance = List.generate(8, (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    final wait = first && firstAnswerLimit > answerTimeout ? firstAnswerLimit : answerTimeout;
    if (wait > answerTimeout) {
      _set(
          EngineHealth.starting,
          Msg('mpv.first_answer',
              'mpv (pid $pid) started; waiting up to ${wait.inSeconds} s for its first answer (a new mpv.exe can be slow while Windows checks it)',
              {'pid': pid, 's': wait.inSeconds}),
          pid: pid);
    }
    try {
      await ipc.command(['set_property', 'user-data/ecoframes/instance', instance], timeout: wait);
    } catch (e) {
      await ipc.close();
      return Msg('mpv.no_answer', 'mpv (pid $pid) did not answer: $e', {'pid': pid, 'error': '$e'});
    }
    if (owner != null) {
      try {
        await ipc.command(['set_property', 'user-data/ecoframes/owner', owner], timeout: answerTimeout);
      } catch (_) {
        // Only the next start's check needs it; that start then treats this mpv as another app's.
      }
    }
    try {
      await EngineRecord(pid: pid, ipcPath: c.ipcPath, instance: instance, mpvPath: mpvPath, started: DateTime.now())
          .save(stateDir);
    } catch (_) {
      // The record only helps diagnosis; mpv's user-data is what identifies it.
    }
    await _adopt(ipc, pid, reattached: false);
    return null;
  }

  /// mpv's [name], null when it has none (user-data never set answers "property not found").
  static Future<Object?> _tolerant(MpvIpc ipc, String name) async {
    try {
      return await ipc.tryGet(name);
    } catch (_) {
      return null;
    }
  }

  Future<void> _adopt(MpvIpc ipc, int? pid, {required bool reattached}) async {
    _ipc = ipc;
    _pid = pid;
    final v = await ipc.tryGet('mpv-version').catchError((Object _) => null);
    _version = v is String ? v : null;
    unawaited(ipc.closed.then((_) => _onLost(ipc)));
    final pinned = _version == null || _version == pinnedMpvVersion;
    final text = [
      reattached ? 'found the running mpv again' : 'mpv started',
      if (!pinned) 'WARNING: $_version is not the pinned $pinnedMpvVersion',
    ].join('; ');
    _set(EngineHealth.ready,
        Msg('mpv.ready', text, {'reattached': reattached, 'version': pinned ? null : _version, 'pinned': pinnedMpvVersion}),
        reattached: reattached);
    try {
      await onConnected?.call(ipc, reattached);
    } on MpvDisconnected {
      // 0.46.3 (P12t, our gate of 2026-10-25 at 100 % CPU): this mpv went while it was being bound (quit for a
      // restart, e.g. the card back, or lost: its own loss handling follows): nothing is left to bind. A bind error on an
      // mpv that is still connected is still raised.
      if (!ipc.isClosed) rethrow;
    }
  }

  Future<void> _onLost(MpvIpc ipc) async {
    if (!identical(ipc, _ipc) || _stopping) return;
    _ipc = null;
    _losses++;
    final pid = _pid;
    if (pid != null && _probe.isAlive(pid)) {
      // The connection broke but mpv runs: try to connect again for a moment.
      try {
        final t = await _connector(_config!.ipcPath, timeout: const Duration(seconds: 2));
        await _adopt(MpvIpc(t, timeout: ipcTimeout), pid, reattached: true);
        return;
      } on MpvConnectException {
        _set(EngineHealth.lost, Msg('mpv.not_answering', 'ENGINE NOT ANSWERING: mpv (pid $pid) runs but its IPC is gone', {'pid': pid}));
        return;
      }
    }
    _set(EngineHealth.lost, Msg('mpv.ended', 'ENGINE STOPPED: mpv ended${pid == null ? '' : ' (pid $pid)'}', {'pid': pid}));
    if (!autoRestart || _config == null) return;
    final hook = beforeRestart;
    if (hook != null) {
      try {
        _config = await hook(_config!);
      } catch (_) {
        // the old config: mpv starts as before
      }
    }
    if (!_stopping) await _launch();
  }

  void _set(EngineHealth h, Msg message, {int? pid, bool reattached = false}) {
    _current = EngineStatus(h,
        message: message.en, note: message, pid: pid ?? _pid, version: _version, reattached: reattached, losses: _losses);
    _status.add(_current);
  }

  Future<void> dispose() async {
    await detach();
    await _status.close();
  }
}
