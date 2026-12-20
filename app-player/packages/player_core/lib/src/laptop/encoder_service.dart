// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The laptop encoder service (ADR-0023 point 2, P11v): its own process (`inclusia_encoder.exe`,
/// bin/inclusia_encoder.dart), so a crash of the Show Player does not stop the phone streams it
/// encodes. It reads the PCM tap of the projector mpv ([TapMapping]), cuts it into 20 ms mono frames
/// per hub stream on the 960 grid ([FrameAssembler]), encodes each with libopus (128 kbit/s CBR,
/// ADR-0025; no DTX) and sends AUDIO to the hub's input port as soon as a frame is encoded, with
/// HELLO every second and BYE when it stops on purpose ([LaptopSession]); it sends only the streams
/// the hub's STATUS asks for. The key and the routes come from the control API (the kit's address
/// and PIN from the app); the app talks to the service over a local TCP port (one JSON object a
/// line): `hello`, `config`, `status`, `stop`. Without a client and without the tap for
/// [EncoderService.idleExit] it says BYE and ends. the design notes of the player "Version 0.30.0 (P11v)".
///
/// 0.51.0 (P17, ADR-0036): the film plan's stereo versions ([EncoderSettings.stereo], or [StreamRoute.stereo] of
/// fixed routes) go as stereo frames (codec 2: the pair L = the version's USB channel, R = the next) when the hub
/// takes codec 2; otherwise, and on every hub up to the stereo round S2 (`bad_codec`), as mono by rule 3.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import '../kit/hub_status.dart';
import '../kit/kit_client.dart';
import 'frame_assembler.dart';
import 'laptop_proto.dart';
import 'laptop_session.dart';
import 'opus.dart';
import 'pcm_tap.dart';

/// The service's local control port (127.0.0.1); also what keeps it to one per PC.
const encoderControlPortDefault = 47110;

/// What the app sets (the `config` command); everything else the service finds itself.
class EncoderSettings {
  const EncoderSettings({
    this.on = false,
    this.api,
    this.pin,
    this.hubHost,
    this.port,
    this.keyHex,
    this.routes,
    this.bitrate = 128000,
    this.complexity = 10,
    this.standby = true,
    this.tap = defaultTapName,
    this.name = 'Inclusia Player',
    this.epochMode = 'auto',
    this.stereo = const [],
  });

  /// Send at all (the player's setting "Laptop encodes phone streams", off by default).
  final bool on;

  /// The kit's control API, e.g. `http://192.168.50.10/` (the key, K, the routes).
  final String? api;
  final String? pin;

  /// The hub's address for the frames (default: the API's host) and port (default: the API's).
  final String? hubHost;
  final int? port;

  /// A fixed key (the test bench build `mcastlaptop`, tests); else the control API's.
  final String? keyHex;

  /// Fixed routes (tests, the test bench without the control API); else from `GET /api/v1/status`.
  final List<StreamRoute>? routes;
  final int bitrate;
  final int complexity;

  /// Offer standby frames (HELLO flag): the hub may hand its own streams over on overload.
  final bool standby;
  final String tap;

  /// HELLO's sender name.
  final String name;

  /// `auto`, `device` or `start` ([EpochMode], [EpochModeGuard]).
  final String epochMode;

  /// 0.51.0 (P17, ADR-0036): the hub's stream numbers of the film plan's stereo versions (its `stereo` true): each
  /// sends its route's pair (left = the version's USB channel, right = the next) in stereo when the hub takes
  /// codec 2, else its mono by rule 3. [] = every stream mono (today). Fixed [routes] may say it themselves.
  final List<int> stereo;

  Map<String, Object?> toJson() => {
        'on': on,
        'api': api,
        'pin': pin,
        'hub_host': hubHost,
        'port': port,
        'key': keyHex,
        'routes': routes?.map((r) => r.toJson()).toList(),
        'bitrate': bitrate,
        'complexity': complexity,
        'standby': standby,
        'tap': tap,
        'name': name,
        'epoch_mode': epochMode,
        if (stereo.isNotEmpty) 'stereo': stereo,
      };

  static EncoderSettings fromJson(Map<String, Object?> j) => EncoderSettings(
        on: j['on'] == true,
        api: j['api'] as String?,
        pin: j['pin'] as String?,
        hubHost: j['hub_host'] as String?,
        port: j['port'] as int?,
        keyHex: j['key'] as String?,
        routes: (j['routes'] as List?)?.map((r) => StreamRoute.fromJson((r as Map).cast<String, Object?>())).toList(),
        bitrate: (j['bitrate'] as int?)?.clamp(6000, 204000) ?? 128000,
        complexity: (j['complexity'] as int?)?.clamp(0, 10) ?? 10,
        standby: j['standby'] != false,
        tap: j['tap'] as String? ?? defaultTapName,
        name: j['name'] as String? ?? 'Inclusia Player',
        epochMode: j['epoch_mode'] as String? ?? 'auto',
        stereo: [for (final s in (j['stereo'] as List? ?? const [])) if (s is int && s >= 1 && s <= laptopMaxStreams) s],
      );

  /// The settings without the PIN and the key (for logs and the app's status).
  Map<String, Object?> get safeJson => toJson()
    ..remove('pin')
    ..['key'] = keyHex == null ? null : 'fixed';
}

/// One stream's state in the service's status.
class EncoderStreamReport {
  EncoderStreamReport(this.stream, this.route);

  final int stream;
  StreamRoute route;
  bool want = false;
  bool standby = false;
  bool sending = false;

  /// 0.51.0 (P17): the frames sent now: 1 mono (or a stereo version as mono by rule 3), 2 stereo (codec 2).
  int channels = 1;
  StreamSource source = StreamSource.off;
  StreamHealth health = StreamHealth.ok;
  int sent = 0;
  int encodeErrors = 0;
  int maxEncodeUs = 0;
  double latencyMsAvg = 0;
  double latencyMsMax = 0;
  int _latN = 0;
  double _latSum = 0;
  double _latMax = 0;

  void _lat(double ms) {
    _latN++;
    _latSum += ms;
    if (ms > _latMax) _latMax = ms;
  }

  void _roll() {
    latencyMsAvg = _latN == 0 ? 0 : _latSum / _latN;
    latencyMsMax = _latMax;
    _latN = 0;
    _latSum = 0;
    _latMax = 0;
  }

  Map<String, Object?> toJson() => {
        'stream': stream,
        'ch': route.ch,
        'ch2': route.ch2,
        'stereo': route.isStereo,
        'channels': channels,
        'want': want,
        'standby': standby,
        'sending': sending,
        'source': source.wire,
        'health': health.wire,
        'sent': sent,
        'encode_errors': encodeErrors,
        'max_encode_us': maxEncodeUs,
        'latency_ms_avg': double.parse(latencyMsAvg.toStringAsFixed(2)),
        'latency_ms_max': double.parse(latencyMsMax.toStringAsFixed(2)),
      };
}

// ---- Windows: a timer resolution of 1 ms and a higher priority for the service -----------------

void _realtimeHints() {
  if (!Platform.isWindows) return;
  try {
    final winmm = DynamicLibrary.open('winmm.dll');
    winmm.lookupFunction<Uint32 Function(Uint32), int Function(int)>('timeBeginPeriod')(1);
    final k32 = DynamicLibrary.open('kernel32.dll');
    final cur = k32.lookupFunction<IntPtr Function(), int Function()>('GetCurrentProcess')();
    // ABOVE_NORMAL: the frames leave on time while the app and mpv run normally.
    k32.lookupFunction<Int32 Function(IntPtr, Uint32), int Function(int, int)>('SetPriorityClass')(cur, 0x8000);
  } on Object {
    // not fatal: only the timing margin is smaller
  }
}

class EncoderService {
  EncoderService({
    this.controlPort = encoderControlPortDefault,
    this.opusPath,
    this.logPath,
    this.idleExit = const Duration(minutes: 10),
    this.tick = const Duration(milliseconds: 2),
    this.realtime = true,
  });

  final int controlPort;
  final String? opusPath;
  final String? logPath;
  final Duration idleExit;
  final Duration tick;
  final bool realtime;

  EncoderSettings settings = const EncoderSettings();
  final _done = Completer<int>();
  ServerSocket? _server;
  final _clients = <Socket>{};
  RawDatagramSocket? _udp;
  Timer? _timer;
  IOSink? _log;

  OpusLib? _opus;
  String? _opusError;
  final _encoders = <int, OpusEncoder>{};
  int _lookahead = 312;

  TapMapping? _map;
  TapReader? _reader;
  DateTime _nextTapTry = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime? _lastBlockAt;
  int _lostBytes = 0;
  bool _stopped = false;

  final assembler = FrameAssembler();
  final guard = EpochModeGuard();
  late final LaptopSession session = LaptopSession(name: settings.name, log: _logLine);
  final _streams = <int, EncoderStreamReport>{};

  /// 0.51.0 (P17): the routes as last given (fixed or from the hub's status), before the stereo choice.
  List<StreamRoute> _routesIn = const [];

  // the kit
  InternetAddress? _hubAddr;
  int _hubPort = laptopPortDefault;
  String _state = 'off';
  String _why = 'the laptop encoder is off';
  HubLaptopInput? _input;
  DateTime _nextKit = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _nextStatus = DateTime.fromMillisecondsSinceEpoch(0);
  bool _kitBusy = false;
  DateTime _lastKeyTry = DateTime.fromMillisecondsSinceEpoch(0);
  String? _kitError;
  DateTime _lastClientAt = DateTime.now();
  DateTime _nextPush = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _nextRoll = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _nextStatsLog = DateTime.now().add(const Duration(seconds: 10));
  bool _stoppedAudio = false;

  void _logLine(String s) {
    final line = '${DateTime.now().toIso8601String()} $s';
    _log?.writeln(line);
    if (_log == null) stdout.writeln(line);
  }

  /// Runs until `stop` (or the idle exit); the exit code.
  Future<int> run() async {
    if (logPath != null) {
      try {
        final f = File(logPath!);
        f.parent.createSync(recursive: true);
        _log = f.openWrite(mode: FileMode.append);
      } on FileSystemException {
        _log = null;
      }
    }
    try {
      _server = await ServerSocket.bind(InternetAddress.loopbackIPv4, controlPort);
    } on SocketException catch (e) {
      _logLine('encoder: control port $controlPort taken (${e.osError?.message ?? e.message}); another encoder runs');
      await _log?.flush();
      return 3;
    }
    if (realtime) _realtimeHints();
    try {
      _opus = OpusLib.load(opusPath);
      _logLine('encoder $showPlayerVersion: pid $pid, control 127.0.0.1:$controlPort, ${_opus!.version} (${_opus!.path})');
    } on OpusException catch (e) {
      _opusError = e.message;
      _logLine('encoder $showPlayerVersion: pid $pid, control 127.0.0.1:$controlPort; $_opusError');
    }
    _udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    _udp!.listen(_onUdp);
    _server!.listen(_onClient);
    _timer = Timer.periodic(tick, (_) => _tick());
    final code = await _done.future;
    return code;
  }

  // ---- the app ---------------------------------------------------------------------------------

  void _onClient(Socket c) {
    _clients.add(c);
    _lastClientAt = DateTime.now();
    c.cast<List<int>>().transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
      _lastClientAt = DateTime.now();
      Object? j;
      try {
        j = jsonDecode(line);
      } on FormatException {
        return;
      }
      if (j is! Map<String, Object?>) return;
      _command(c, j);
    }, onDone: () => _clients.remove(c), onError: (_) => _clients.remove(c));
  }

  void _send(Socket c, Map<String, Object?> m) {
    try {
      c.writeln(jsonEncode(m));
    } on Object {
      _clients.remove(c);
    }
  }

  void _command(Socket c, Map<String, Object?> j) {
    switch (j['cmd']) {
      case 'hello':
        _send(c, {'type': 'hello', 'version': showPlayerVersion, 'pid': pid, 'opus': _opus?.version});
      case 'config':
        final s = j['settings'];
        if (s is Map) configure(EncoderSettings.fromJson(s.cast<String, Object?>()));
        _send(c, report());
      case 'status':
        _send(c, report());
      case 'stop':
        _send(c, {'type': 'bye'});
        stop();
    }
  }

  /// New settings from the app.
  void configure(EncoderSettings s) {
    final old = settings;
    settings = s;
    session.name = s.name;
    session.standbyOffer = s.standby;
    guard.mode = switch (s.epochMode) { 'start' => EpochMode.start, 'device' => EpochMode.device, _ => guard.mode };
    if (assembler.mode != guard.mode) {
      assembler.mode = guard.mode;
      assembler.reset();
    }
    if (s.tap != old.tap) _closeTap();
    if (s.bitrate != old.bitrate || s.complexity != old.complexity) _closeEncoders();
    if (s.keyHex != null) {
      try {
        session.setKey(keyFromHex(s.keyHex!));
      } on FormatException {
        _kitError = 'the fixed key is not 32 hex digits';
      }
    } else if (old.keyHex != null || s.api != old.api) {
      session.setKey(null);
    }
    if (s.routes != null) {
      _setRoutes(s.routes!);
    } else if (!_sameInts(s.stereo, old.stereo)) {
      _setRoutes(_routesIn); // 0.51.0 (P17): a new film plan's stereo versions on the routes it has
    }
    _nextKit = DateTime.fromMillisecondsSinceEpoch(0);
    _nextStatus = DateTime.fromMillisecondsSinceEpoch(0);
    if (!s.on && old.on) _bye('the laptop encoder was turned off');
    _logLine('encoder: settings ${jsonEncode(s.safeJson)}');
  }

  static bool _sameInts(List<int> a, List<int> b) => a.length == b.length && [for (var i = 0; i < a.length; i++) a[i] == b[i]].every((x) => x);

  void _setRoutes(List<StreamRoute> routes) {
    _routesIn = routes;
    // 0.51.0 (P17): a stereo version keeps its pair (the film plan's choice, or a fixed route's own flag).
    final rs = [
      for (final r in routes)
        if (r.stream >= 1 && r.stream <= laptopMaxStreams) r.withStereo(r.stereo || settings.stereo.contains(r.stream)),
    ];
    assembler.routes = rs;
    session.streamsMask = LaptopMsg.maskOf(rs.map((r) => r.stream));
    final stereo = LaptopMsg.maskOf([for (final r in rs) if (r.isStereo) r.stream]);
    if (stereo != session.stereoMask) {
      final codec = session.helloCodec;
      session.stereoMask = stereo;
      _logLine('encoder: stereo streams ${stereo == 0 ? 'none' : LaptopMsg.streamList(stereo).map((s) => 's$s').join(' ')}');
      if (session.helloCodec != codec && settings.on && _hubAddr != null) {
        // the codec changes (a new film plan, between films): the hub hears it at once
        final cur = assembler.current;
        final hello = session.helloNow(DateTime.now(), epoch: cur?.$1, position: cur?.$2 ?? 0);
        if (hello != null) _udpSend(hello);
      }
    }
    final keep = {for (final r in rs) r.stream};
    _streams.removeWhere((s, _) => !keep.contains(s));
    for (final r in rs) {
      (_streams[r.stream] ??= EncoderStreamReport(r.stream, r)).route = r;
    }
    _encoders.keys.where((s) => !keep.contains(s)).toList().forEach((s) => _encoders.remove(s)?.close());
  }

  /// The status the app shows (and the `status` answer).
  Map<String, Object?> report() {
    final now = DateTime.now();
    final h = _reader?.header();
    final st = session.lastStatus;
    return {
      'type': 'status',
      'version': showPlayerVersion,
      'pid': pid,
      'on': settings.on,
      'state': _state,
      'why': _why,
      'kit_error': _kitError,
      'opus': _opus?.version,
      'opus_error': _opusError,
      'bitrate': settings.bitrate,
      'complexity': settings.complexity,
      'lookahead': _lookahead,
      'epoch_mode': assembler.mode.name,
      'epoch_mode_switches': guard.switches,
      'tap': {
        'name': settings.tap,
        'open': h?.open ?? false,
        'writer_pid': h?.writerPid ?? 0,
        'epoch': assembler.current?.$1 ?? 0,
        'position': assembler.current?.$2 ?? 0,
        'last_block_ms': _lastBlockAt == null ? null : now.difference(_lastBlockAt!).inMilliseconds,
        'problem': assembler.problem,
        'gaps': assembler.gaps,
        'rewinds': assembler.rewinds,
        'epochs': assembler.epochs,
        'lost_bytes': _lostBytes,
      },
      'hub': {
        'host': _hubAddr?.address,
        'port': _hubPort,
        'present': session.hubPresent(now),
        'code': st?.code.wire,
        'hub_encode_max': st?.hubEncodeMax ?? _input?.hubEncodeMax ?? 0,
        'capacity': st?.capacity ?? 0,
        'offset_us': st?.offsetUs ?? 0,
        'takes_standby': st != null && st.flags & laptopFlagStandby != 0,
        'want': st == null ? const <int>[] : LaptopMsg.streamList(st.want),
        'standby': st == null ? const <int>[] : LaptopMsg.streamList(st.standby),
        'statuses': session.statuses,
        'hellos': session.hellos,
        'codec': session.helloCodec,
        'stereo_accepted': session.stereoAccepted(now),
        'stereo_refused': session.stereoRefused,
        'bad_codec': session.badCodecs,
        'tag_errors': session.tagErrors,
        'malformed': session.malformed,
      },
      'streams': [for (final s in (_streams.keys.toList()..sort())) _streams[s]!.toJson()],
    };
  }

  // ---- the loop --------------------------------------------------------------------------------

  void _tick() {
    if (_stopped) return;
    final now = DateTime.now();
    _kitStep(now);
    _tapStep(now);
    final cur = assembler.current;
    if (settings.on && _hubAddr != null) {
      final hello = session.helloIfDue(now, epoch: cur?.$1, position: cur?.$2 ?? 0);
      if (hello != null) _udpSend(hello);
    }
    _updateState(now);
    if (now.isAfter(_nextRoll)) {
      _nextRoll = now.add(const Duration(seconds: 1));
      for (final s in _streams.values) {
        s._roll();
      }
    }
    if (now.isAfter(_nextPush) && _clients.isNotEmpty) {
      _nextPush = now.add(const Duration(milliseconds: 500));
      final r = report();
      for (final c in _clients.toList()) {
        _send(c, r);
      }
    }
    if (now.isAfter(_nextStatsLog)) {
      _nextStatsLog = now.add(const Duration(seconds: 10));
      if (settings.on) _logLine('encoder: $_state; ${[for (final s in _streams.values) 's${s.stream} ${s.sending ? 'sending' : 'idle'} ${s.source.wire}/${s.health.wire} sent ${s.sent} lat max ${s.latencyMsMax.toStringAsFixed(2)} ms'].join(' | ')}');
    }
    final idle = _clients.isEmpty &&
        now.difference(_lastClientAt) > idleExit &&
        (_lastBlockAt == null || now.difference(_lastBlockAt!) > idleExit);
    if (idle) {
      _logLine('encoder: no player and no sound for ${idleExit.inMinutes} min: stopping');
      stop();
    }
  }

  void _updateState(DateTime now) {
    String state, why;
    if (!settings.on) {
      (state, why) = ('off', 'the laptop encoder is off');
    } else if (_opus == null) {
      (state, why) = ('error', 'libopus: $_opusError');
    } else if (settings.api == null && settings.hubHost == null) {
      (state, why) = ('no_kit', 'no kit address');
    } else if (_kitError != null && session.key == null) {
      (state, why) = ('no_key', _kitError!);
    } else if (_input != null && !_input!.accepts && settings.keyHex == null) {
      (state, why) = ('no_input', 'the hub takes no laptop-encoded streams now (its build or setting)');
    } else if (session.key == null) {
      (state, why) = ('no_key', 'waiting for the key');
    } else if (!session.hubPresent(now)) {
      (state, why) = ('waiting_hub', 'no answer from the hub\'s port $_hubPort');
    } else if (session.lastStatus!.code == LaptopCode.badCodec && session.stereoRefused) {
      // 0.51.0 (P17): the codec-2 HELLO's answer; the codec-1 HELLO is on its way (a few ms, not a refusal)
      (state, why) = ('waiting_hub', 'the hub takes no stereo frames: asking again with mono only');
    } else if (session.lastStatus!.code != LaptopCode.ok) {
      (state, why) = ('refused', 'the hub answers ${session.lastStatus!.code.wire}');
    } else if (session.sendMask(now) == 0) {
      (state, why) = ('idle', 'the hub encodes every stream itself now');
    } else if (_lastBlockAt == null || now.difference(_lastBlockAt!).inMilliseconds > 500) {
      (state, why) = ('no_sound', 'no sound from the projector mpv\'s tap');
    } else {
      (state, why) = ('sending', 'sending ${LaptopMsg.streamList(session.sendMask(now)).map((s) => 's$s').join(' ')}');
    }
    if (state != _state) _logLine('encoder: $state ($why)');
    _state = state;
    _why = why;
  }

  // ---- the kit (key, port, routes) -------------------------------------------------------------

  void _kitStep(DateTime now) {
    if (!settings.on || _kitBusy) return;
    if (settings.hubHost != null && _hubAddr?.address != settings.hubHost) {
      _resolve(settings.hubHost!);
    }
    if (settings.port != null) _hubPort = settings.port!;
    final api = settings.api;
    if (api == null) return;
    if (session.needKey && settings.keyHex == null && now.difference(_lastKeyTry) >= const Duration(seconds: 2)) {
      // a bad_key: the hub restarted (at most one key read every 2 s)
      _nextKit = now;
    }
    if (now.isBefore(_nextKit) && now.isBefore(_nextStatus)) return;
    _kitBusy = true;
    _kitRead(Uri.parse(api), now).whenComplete(() => _kitBusy = false);
  }

  Future<void> _resolve(String host) async {
    try {
      final a = InternetAddress.tryParse(host) ?? (await InternetAddress.lookup(host, type: InternetAddressType.IPv4)).first;
      if (_hubAddr?.address != a.address) {
        _hubAddr = a;
        _logLine('encoder: hub $host = ${a.address}');
      }
    } on Object catch (e) {
      _kitError = 'cannot find the hub $host: $e';
    }
  }

  Future<void> _kitRead(Uri api, DateTime now) async {
    final kit = KitClient(api, timeout: const Duration(seconds: 2));
    try {
      if (settings.hubHost == null) await _resolve(api.host);
      if (!now.isBefore(_nextKit)) {
        _nextKit = now.add(const Duration(seconds: 5));
        final info = await kit.info();
        _input = HubLaptopInput.fromJson(info['laptop_input']) ?? const HubLaptopInput();
        if (settings.port == null && _input!.port > 0) _hubPort = _input!.port;
        if (settings.keyHex == null && _input!.accepts && (session.key == null || session.needKey)) {
          _lastKeyTry = DateTime.now();
          final k = await kit.laptopInput(pin: settings.pin);
          session.setKey(keyFromHex(k.key));
          if (settings.port == null) _hubPort = k.port;
          _kitError = null;
          _logLine('encoder: key read (port ${k.port}, K ${k.hubEncodeMax})');
          final cur = assembler.current;
          final hello = session.helloNow(DateTime.now(), epoch: cur?.$1, position: cur?.$2 ?? 0);
          if (hello != null) _udpSend(hello);
        }
      }
      if (!now.isBefore(_nextStatus) && settings.routes == null) {
        _nextStatus = now.add(const Duration(seconds: 5));
        final s = await kit.status();
        final h = HubStatus.fromJson(s, null);
        _setRoutes(laptopRoutesOf(h));
      }
      if (session.key != null) _kitError = null;
    } on KitException catch (e) {
      _kitError = switch (e.code) {
        'PIN_REQUIRED' => 'the kit needs its PIN for the key (Settings > Kit)',
        'PIN_WRONG' => 'the kit\'s PIN is wrong',
        'LOCKED_OUT' => 'the kit locked the PIN out for a while',
        'NOT_SUPPORTED' => 'the hub takes no laptop-encoded streams now',
        'NOT_FOUND' => 'this hub\'s firmware has no laptop input',
        _ => 'the kit: ${e.reason}',
      };
      _nextKit = DateTime.now().add(const Duration(seconds: 5));
    } on FormatException catch (e) {
      _kitError = 'the kit\'s key: ${e.message}';
    } finally {
      kit.close();
    }
  }

  // ---- the tap and the frames ------------------------------------------------------------------

  void _closeTap() {
    _map?.close();
    _map = null;
    _reader = null;
    assembler.reset();
  }

  void _closeEncoders() {
    for (final e in _encoders.values) {
      e.close();
    }
    _encoders.clear();
  }

  void _tapStep(DateTime now) {
    if (_reader == null) {
      if (now.isBefore(_nextTapTry)) return;
      _nextTapTry = now.add(const Duration(milliseconds: 500));
      try {
        final m = TapMapping.open(settings.tap);
        if (m == null) return;
        _map = m;
        _reader = m.reader();
        _logLine('encoder: tap ${settings.tap} opened (writer pid ${_reader!.header().writerPid})');
      } on Object catch (e) {
        _logLine('encoder: tap ${settings.tap}: $e');
        return;
      }
    }
    final poll = _reader!.poll();
    if (poll.lostBytes > 0) _lostBytes += poll.lostBytes;
    for (final r in poll.records) {
      if (r.type == TapRecType.event) {
        final ev = r.event;
        if (ev == TapEvent.open) guard.opened();
        if (ev == TapEvent.start && r.startId > 1) guard.restarted(now);
      } else {
        _lastBlockAt = now;
      }
      for (final f in assembler.add(r)) {
        _frame(f);
      }
    }
  }

  void _frame(PcmFrame f) {
    final now = DateTime.now();
    final mask = settings.on && _hubAddr != null ? session.sendMask(now) : 0;
    final qpcNowTicks = qpcNow();
    final freq = _reader?.header().qpcFreq ?? 0;
    for (final e in f.mono.entries) {
      final s = _streams[e.key];
      if (s == null) continue;
      final send = mask & (1 << (e.key - 1)) != 0;
      if (!send) {
        if (s.sending) _encoders[e.key]?.reset();
        s.sending = false;
        continue;
      }
      final opus = _opus;
      if (opus == null) continue;
      // 0.51.0 (P17): a stereo version in stereo when the hub took codec 2, else its mono (rule 3)
      final pair = f.stereo[e.key];
      final channels = pair != null && session.sendsStereo(e.key, now) ? 2 : 1;
      OpusEncoder enc;
      try {
        final had = _encoders[e.key];
        if (had != null && had.channels != channels) {
          // mono <-> stereo (a new plan, or the hub's answer to codec 2): a fresh encoder of the other width
          had.close();
          _encoders.remove(e.key);
        }
        enc = _encoders[e.key] ??= OpusEncoder(opus, channels: channels, bitrate: settings.bitrate, complexity: settings.complexity);
      } on OpusException catch (x) {
        s.encodeErrors++;
        _opusError = x.message;
        continue;
      }
      _lookahead = enc.lookahead;
      session.lookahead = enc.lookahead;
      if (f.fresh || !s.sending) enc.reset();
      final sw = Stopwatch()..start();
      Uint8List pkt;
      try {
        pkt = enc.encode(channels == 2 ? pair! : e.value, maxBytes: laptopHubPayloadMax);
      } on OpusException {
        s.encodeErrors++;
        continue;
      }
      final us = sw.elapsedMicroseconds;
      if (us > s.maxEncodeUs) s.maxEncodeUs = us;
      // codec 2 only for a packet whose TOC says stereo (the forced-stereo encoder always does; codec 1 otherwise)
      final codec = channels == 2 && opusChannels(pkt) == 2 ? laptopCodecOpusStereo : laptopCodecOpus;
      s.channels = codec == laptopCodecOpusStereo ? 2 : 1;
      _udpSend(session.audio(e.key, f.epoch, f.position, pkt, codec: codec));
      s.sending = true;
      s.sent++;
      if (freq > 0) s._lat((qpcNowTicks - f.lastQpc) * 1000.0 / freq);
    }
  }

  // ---- the hub's port ---------------------------------------------------------------------------

  void _udpSend(Uint8List b) {
    final a = _hubAddr;
    if (a == null || _udp == null) return;
    try {
      _udp!.send(b, a, _hubPort);
    } on SocketException {
      // the cable is out: the next frame tries again
    }
  }

  void _onUdp(RawSocketEvent ev) {
    if (ev != RawSocketEvent.read) return;
    final d = _udp?.receive();
    if (d == null) return;
    if (_hubAddr != null && d.address.address != _hubAddr!.address) return;
    final now = DateTime.now();
    final m = session.onDatagram(d.data, now);
    if (m == null) return;
    if (m.code == LaptopCode.badKey) _logLine('encoder: the hub says bad_key: reading the key again');
    var anyPlaced = false, allUnmapped = true, any = false;
    for (final s in _streams.values) {
      final i = s.stream - 1;
      s.want = m.want & (1 << i) != 0;
      s.standby = m.standby & (1 << i) != 0;
      s.source = m.source[i];
      s.health = m.health[i];
      if (s.source == StreamSource.laptop || s.source == StreamSource.none) {
        any = true;
        if (s.health == StreamHealth.ok || s.health == StreamHealth.late) anyPlaced = true;
        if (s.health != StreamHealth.unmapped) allUnmapped = false;
      }
    }
    if (settings.epochMode == 'auto' && any) {
      final mode = guard.status(now, anyPlaced: anyPlaced, allUnmapped: allUnmapped);
      if (mode != null) {
        _logLine('encoder: the hub could not place the card stream after a pause: positions now count from each ${mode == EpochMode.start ? 'start' : 'opening'}');
        assembler.mode = mode;
        assembler.reset();
      }
    }
  }

  void _bye(String why) {
    if (_stoppedAudio) return;
    final cur = assembler.current;
    final b = session.bye(epoch: cur?.$1, position: cur?.$2 ?? 0);
    if (b != null) _udpSend(b);
    _logLine('encoder: BYE ($why)');
  }

  /// BYE, close everything, end [run].
  Future<void> stop() async {
    if (_stopped) return;
    if (settings.on) _bye('stopped');
    _stoppedAudio = true;
    _stopped = true;
    _timer?.cancel();
    _closeTap();
    _closeEncoders();
    for (final c in _clients.toList()) {
      try {
        await c.flush();
        await c.close();
      } on Object {
        // gone
      }
    }
    await _server?.close();
    // Let the BYE leave before the socket closes.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    _udp?.close();
    await _log?.flush();
    await _log?.close();
    if (!_done.isCompleted) _done.complete(0);
  }
}

/// The hub's streams and what each plays, from its status (control-api.md "Routing"): streams 1..4
/// the enabled broadcasts (the route playing now), 5.. the enabled phone-only streams. 0.51.0 (P17): a version the film
/// plan has in stereo (its `stereo` in the status) keeps its pair.
List<StreamRoute> laptopRoutesOf(HubStatus h) => [
      for (final b in h.broadcasts)
        if (b.enabled) StreamRoute(b.index, b.route.ch, b.route.ch2, b.stereo),
      for (final p in h.phoneStreams ?? const <HubPhoneStream>[])
        if (p.enabled) StreamRoute(p.stream, p.route.ch, p.route.ch2, p.stereo),
    ];
