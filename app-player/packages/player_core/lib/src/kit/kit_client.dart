// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The kit panel's data: the hub's control API v1 (docs/control-api.md), read only in P1.
///
/// `GET /api/v1/info` once per connection; the status from the event stream `GET /api/v1/events`
/// (every 200 ms, with the USB input meters: P3), else `GET /api/v1/status` polled; each request
/// with a timeout and `X-Hub-Client: show-player/<version>`. A failed request makes the panel say
/// KIT OFFLINE, with the reason and since when.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../laptop/laptop_proto.dart' show StreamSource;
import '../msg.dart';
import 'hub_status.dart';

const showPlayerVersion = '0.57.8';

/// A request to the hub failed; [reason] is for the operator ("timed out after 1.5 s", "connection
/// refused", "HTTP 404 NOT_FOUND: ...").
class KitException implements Exception {
  KitException(this.reason, {this.code, this.retryAfter});

  final String reason;

  /// The hub's error code (`BUSY`, `NOT_SUPPORTED`, ...), when it answered with one.
  final String? code;

  /// 0.47.0 (P13): the answer's `Retry-After` (p4-web's request budget: 503 BUSY with it), when it had one.
  final Duration? retryAfter;

  /// 0.47.0 (P13): the hub asked to wait (503 `BUSY`: its request budget, or another reason); nothing is lost.
  bool get busy => code == 'BUSY';

  @override
  String toString() => reason;
}

class KitClient {
  KitClient(this.base, {this.timeout = const Duration(milliseconds: 1500), HttpClient? http})
      : _http = http ?? (HttpClient()..connectionTimeout = timeout);

  final Uri base;
  final Duration timeout;
  final HttpClient _http;

  Future<Map<String, Object?>> info() => _get('/api/v1/info');
  Future<Map<String, Object?>> status() => _get('/api/v1/status');

  /// 0.49.0 (P15): any read of the control API (`/api/v1/listeners?n=0`).
  Future<Map<String, Object?>> get(String path) => _get(path);

  Future<Map<String, Object?>> _get(String path) async {
    final uri = base.resolve(path);
    try {
      final req = await _http.getUrl(uri).timeout(timeout);
      req.headers.set('X-Hub-Client', 'show-player/$showPlayerVersion');
      final res = await req.close().timeout(timeout);
      final body = await res.transform(utf8.decoder).join().timeout(timeout);
      final Object? j;
      try {
        j = jsonDecode(body);
      } on FormatException {
        // 0.47.0 (P13): a 503 is the hub's "not now" whatever its body says (its request budget)
        if (res.statusCode == 503) throw _error(503, null, retryAfter: res.headers.value('retry-after'));
        throw KitException('HTTP ${res.statusCode}: not JSON from $uri');
      }
      if (res.statusCode != 200) throw _error(res.statusCode, j, retryAfter: res.headers.value('retry-after'));
      if (j is! Map<String, Object?>) throw KitException('unexpected answer from $uri');
      return j;
    } on TimeoutException {
      throw KitException('no answer within ${timeout.inMilliseconds / 1000} s');
    } on SocketException catch (e) {
      throw KitException(e.osError?.message.trim().isNotEmpty == true ? e.osError!.message.trim() : e.message);
    } on HttpException catch (e) {
      throw KitException(e.message);
    }
  }

  /// A change (P4): `POST /api/v1/action/<name>` with [fields] as a form, `X-Hub-Client` and, when
  /// given, `X-Hub-Pin`. The hub's answer whatever its status (errors are answers here: the
  /// operator reads them); [KitException] only when the hub could not be reached. The rate limit's
  /// `BUSY` is repeated after its wait, up to 5 times (docs/control-api.md "Rate limit"); every
  /// other `BUSY` is the answer. [retryBusy] false (now playing, P9): never repeated, the next
  /// report replaces it.
  Future<KitAnswer> action(String name, Map<String, String> fields, {String? pin, bool retryBusy = true}) async {
    final uri = base.resolve('/api/v1/action/$name');
    for (var round = 0;; round++) {
      try {
        final req = await _http.postUrl(uri).timeout(timeout);
        req.headers.set('X-Hub-Client', 'show-player/$showPlayerVersion');
        req.headers.contentType = ContentType('application', 'x-www-form-urlencoded', charset: 'utf-8');
        if (pin != null && pin.isNotEmpty) req.headers.set('X-Hub-Pin', pin);
        // With its length: dart:io would send it chunked, and the hub (as api_sim) reads Content-Length.
        final bytes = utf8.encode(Uri(queryParameters: fields).query);
        req.contentLength = bytes.length;
        req.add(bytes);
        final res = await req.close().timeout(timeout);
        final body = await res.transform(utf8.decoder).join().timeout(timeout);
        Object? j;
        try {
          j = jsonDecode(body);
        } on FormatException {
          throw KitException('HTTP ${res.statusCode}: not JSON from $uri',
              code: res.statusCode == 503 ? 'BUSY' : null, retryAfter: parseRetryAfter(res.headers.value('retry-after')));
        }
        if (j is! Map<String, Object?>) throw KitException('unexpected answer from $uri');
        final a = KitAnswer(res.statusCode, j, retryAfter: parseRetryAfter(res.headers.value('retry-after')));
        final retryAfter = int.tryParse(res.headers.value('retry-after') ?? '');
        if (retryBusy && a.error == 'BUSY' && round < 5 && (a.message == rateLimitMessage || retryAfter != null)) {
          await Future<void>.delayed(retryAfter != null ? Duration(seconds: retryAfter) : const Duration(milliseconds: 300));
          continue;
        }
        return a;
      } on TimeoutException {
        throw KitException('no answer within ${timeout.inMilliseconds / 1000} s (the change may or may not have happened)');
      } on SocketException catch (e) {
        throw KitException(e.osError?.message.trim().isNotEmpty == true ? e.osError!.message.trim() : e.message);
      } on HttpException catch (e) {
        throw KitException(e.message);
      }
    }
  }

  /// The rate limit's message (docs/control-api.md "Rate limit"): a change refused with it is sent again.
  static const rateLimitMessage = 'Too many requests: slow down.';

  /// A profile file of the kit's microSD card as text (`GET /api/v1/profiles/<name>`; `profile.ini`
  /// is the live one), with the PIN when given. Throws [KitException] with the hub's code.
  Future<String> profileText(String name, {String? pin}) async {
    final uri = base.resolve('/api/v1/profiles/${Uri.encodeComponent(name)}');
    try {
      final req = await _http.getUrl(uri).timeout(timeout);
      req.headers.set('X-Hub-Client', 'show-player/$showPlayerVersion');
      if (pin != null && pin.isNotEmpty) req.headers.set('X-Hub-Pin', pin);
      final res = await req.close().timeout(timeout);
      final body = await res.transform(utf8.decoder).join().timeout(timeout);
      if (res.statusCode == 200) return body;
      Object? j;
      try {
        j = jsonDecode(body);
      } on FormatException {
        j = null;
      }
      final m = j is Map<String, Object?> ? j : const <String, Object?>{};
      throw KitException(m['message'] is String ? m['message'] as String : 'HTTP ${res.statusCode} for $name',
          code: m['error'] is String ? m['error'] as String : null);
    } on TimeoutException {
      throw KitException('no answer within ${timeout.inMilliseconds / 1000} s');
    } on SocketException catch (e) {
      throw KitException(e.osError?.message.trim().isNotEmpty == true ? e.osError!.message.trim() : e.message);
    } on HttpException catch (e) {
      throw KitException(e.message);
    }
  }

  /// P11v (ADR-0023, control-api.md "The key: GET /api/v1/laptop-input"): the key of the laptop's
  /// frames, with the rules of a change (the PIN on a closed LAN). `{port, key, hub_encode_max}`;
  /// [KitException] with the hub's code otherwise (`NOT_SUPPORTED`: the hub takes no laptop frames
  /// now; `PIN_REQUIRED`, `PIN_WRONG`, `LOCKED_OUT`; `NOT_FOUND` from a hub without the read).
  Future<({int port, String key, int hubEncodeMax})> laptopInput({String? pin}) async {
    final uri = base.resolve('/api/v1/laptop-input');
    try {
      final req = await _http.getUrl(uri).timeout(timeout);
      req.headers.set('X-Hub-Client', 'show-player/$showPlayerVersion');
      if (pin != null && pin.isNotEmpty) req.headers.set('X-Hub-Pin', pin);
      final res = await req.close().timeout(timeout);
      final body = await res.transform(utf8.decoder).join().timeout(timeout);
      Object? j;
      try {
        j = jsonDecode(body);
      } on FormatException {
        j = null;
      }
      if (res.statusCode != 200) throw _error(res.statusCode, j);
      if (j is! Map<String, Object?> || j['key'] is! String) throw KitException('unexpected answer from $uri');
      return (port: j['port'] is int ? j['port'] as int : 5100, key: j['key'] as String, hubEncodeMax: j['hub_encode_max'] is int ? j['hub_encode_max'] as int : 0);
    } on TimeoutException {
      throw KitException('no answer within ${timeout.inMilliseconds / 1000} s');
    } on SocketException catch (e) {
      throw KitException(e.osError?.message.trim().isNotEmpty == true ? e.osError!.message.trim() : e.message);
    } on HttpException catch (e) {
      throw KitException(e.message);
    }
  }

  /// The profile library (`GET /api/v1/profiles`): the files with their sizes and where the live
  /// profile came from. Throws [KitException] (`NOT_SUPPORTED`: a hub without the library).
  Future<({List<({String name, int bytes})> files, String? liveSource})> profiles() async {
    final j = await _get('/api/v1/profiles');
    final list = j['profiles'];
    return (
      files: [
        if (list is List)
          for (final f in list)
            if (f is Map && f['name'] is String) (name: f['name'] as String, bytes: f['bytes'] is int ? f['bytes'] as int : 0),
      ],
      liveSource: j['live_source'] is String ? j['live_source'] as String : null,
    );
  }

  /// The hub's recent log lines (`GET /api/v1/log?n=`), oldest first: (ms, level, tag, msg).
  Future<List<({int ms, String level, String tag, String msg})>> logLines({int n = 300}) async {
    final j = await _get('/api/v1/log?n=$n');
    final lines = j['lines'];
    return [
      if (lines is List)
        for (final l in lines)
          if (l is Map)
            (
              ms: l['ms'] is int ? l['ms'] as int : 0,
              level: l['level'] is String ? l['level'] as String : 'I',
              tag: l['tag'] is String ? l['tag'] as String : '',
              msg: l['msg'] is String ? l['msg'] as String : '',
            ),
    ];
  }

  /// This boot's whole log as text (`GET /api/v1/log.txt`), for a download.
  Future<String> logText() async {
    final uri = base.resolve('/api/v1/log.txt');
    try {
      final req = await _http.getUrl(uri).timeout(timeout);
      req.headers.set('X-Hub-Client', 'show-player/$showPlayerVersion');
      final res = await req.close().timeout(timeout * 4);
      final body = await res.transform(utf8.decoder).join().timeout(timeout * 4);
      if (res.statusCode == 200) return body;
      Object? j;
      try {
        j = jsonDecode(body);
      } on FormatException {
        j = null;
      }
      throw _error(res.statusCode, j);
    } on TimeoutException {
      throw KitException('no answer within ${timeout.inMilliseconds * 4 / 1000} s');
    } on SocketException catch (e) {
      throw KitException(e.osError?.message.trim().isNotEmpty == true ? e.osError!.message.trim() : e.message);
    } on HttpException catch (e) {
      throw KitException(e.message);
    }
  }

  /// api_sim only (`info.simulated`): the touchscreen's tap on a hub confirmation
  /// (`POST /api/v1/sim/hub_confirm`, [confirm] or decline), and its scenario.
  Future<KitAnswer> simHubConfirm(int id, {required bool confirm}) =>
      _postPath('/api/v1/sim/hub_confirm', {'id': '$id', 'answer': confirm ? 'confirm' : 'decline'});
  Future<KitAnswer> simScenario(String name) => _postPath('/api/v1/sim/scenario', {'name': name});

  /// api_sim --laptop only (P11v): its simulated laptop sends (`ok`), stops (`absent`) or cannot be placed
  /// (`unmapped`).
  Future<KitAnswer> simLaptop(String state) => _postPath('/api/v1/sim/laptop', {'state': state});

  Future<KitAnswer> _postPath(String path, Map<String, String> fields) async {
    final uri = base.resolve(path);
    try {
      final req = await _http.postUrl(uri).timeout(timeout);
      req.headers.set('X-Hub-Client', 'show-player/$showPlayerVersion');
      req.headers.contentType = ContentType('application', 'x-www-form-urlencoded', charset: 'utf-8');
      final bytes = utf8.encode(Uri(queryParameters: fields).query);
      req.contentLength = bytes.length;
      req.add(bytes);
      final res = await req.close().timeout(timeout);
      final body = await res.transform(utf8.decoder).join().timeout(timeout);
      final j = jsonDecode(body);
      return KitAnswer(res.statusCode, j is Map<String, Object?> ? j : const {'ok': false});
    } on TimeoutException {
      throw KitException('no answer within ${timeout.inMilliseconds / 1000} s');
    } on SocketException catch (e) {
      throw KitException(e.osError?.message.trim().isNotEmpty == true ? e.osError!.message.trim() : e.message);
    } on HttpException catch (e) {
      throw KitException(e.message);
    } on FormatException {
      throw KitException('not JSON from $uri');
    }
  }

  static KitException _error(int status, Object? j, {String? retryAfter}) {
    final m = j is Map<String, Object?> ? ' ${j['error'] ?? ''}: ${j['message'] ?? ''}' : '';
    final code = j is Map<String, Object?> && j['error'] is String ? j['error'] as String : (status == 503 ? 'BUSY' : null);
    return KitException('HTTP $status$m', code: code, retryAfter: parseRetryAfter(retryAfter));
  }

  /// The hub's event stream: one status snapshot per `event: status` (every 200 ms and after each
  /// change). Throws [KitException] when the hub refuses it (`BUSY`: it serves at most 2 streams;
  /// `NOT_SUPPORTED`: over the cable). The stream ends when the connection does; cancelling the
  /// subscription closes the connection.
  ///
  /// Each stream has its own HttpClient, made in a guarded zone: closing a connection in the
  /// middle of a response (the only way to end an event stream) makes dart:io report "Connection
  /// closed while receiving data" to nobody; the zone takes those, not the app's.
  Future<Stream<Map<String, Object?>>> events() {
    final done = Completer<Stream<Map<String, Object?>>>();
    runZonedGuarded(() async {
      final http = HttpClient()..connectionTimeout = timeout;
      try {
        final req = await http.getUrl(base.resolve('/api/v1/events')).timeout(timeout);
        req.headers.set('X-Hub-Client', 'show-player/$showPlayerVersion');
        req.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
        final res = await req.close().timeout(timeout);
        if (res.statusCode != 200) {
          final body = await res.transform(utf8.decoder).join().timeout(timeout);
          Object? j;
          try {
            j = jsonDecode(body);
          } on FormatException {
            j = null;
          }
          throw _error(res.statusCode, j, retryAfter: res.headers.value('retry-after'));
        }
        StreamSubscription<Map<String, Object?>>? sub;
        late final StreamController<Map<String, Object?>> out;
        out = StreamController<Map<String, Object?>>(
          onListen: () {
            sub = res
                .transform(utf8.decoder)
                .transform(const LineSplitter())
                .transform(const SseStatusDecoder())
                .listen(out.add, onError: out.addError, onDone: () {
              http.close(force: true);
              unawaited(out.close());
            });
          },
          onCancel: () {
            final s = sub;
            sub = null;
            http.close(force: true);
            if (s != null) unawaited(s.cancel().catchError((Object _) {}));
          },
        );
        done.complete(out.stream);
      } catch (e) {
        http.close(force: true);
        if (done.isCompleted) return;
        done.completeError(switch (e) {
          KitException() => e,
          TimeoutException() => KitException('no answer within ${timeout.inMilliseconds / 1000} s'),
          SocketException() =>
            KitException(e.osError?.message.trim().isNotEmpty == true ? e.osError!.message.trim() : e.message),
          HttpException() => KitException(e.message),
          _ => KitException('$e'),
        });
      }
    }, (e, st) {
      // a connection closed in the middle of the stream: nothing to do
    });
    return done.future;
  }

  void close() => _http.close(force: true);
}

/// The hub's answer to a change: its HTTP [status] and JSON [body] (`{"ok": true, ...}` or
/// `{"ok": false, "error", "message", ...}`).
class KitAnswer {
  const KitAnswer(this.status, this.body, {this.retryAfter});

  final int status;
  final Map<String, Object?> body;

  /// 0.48.0 (P14): the answer's `Retry-After`, when it had one (now playing waits for it).
  final Duration? retryAfter;

  bool get ok => body['ok'] == true;

  /// The hub's error code (`CONFIRM_REQUIRED`, `SHOW_MODE`, `BUSY`, ...); null when ok.
  String? get error => ok ? null : (body['error'] is String ? body['error'] as String : 'HTTP $status');

  /// The hub's sentence for the operator.
  String get message => body['message'] is String ? body['message'] as String : (ok ? 'ok' : 'HTTP $status');
}

/// A request that waits for a tap on the hub's touchscreen (`status.pending`).
class KitPending {
  const KitPending({required this.id, required this.what, this.action, this.origin, this.expiresMs});

  final int id;
  final String what;
  final String? action;

  /// Who asked (`cable hubctl`, `lan 192.168.50.20 show-player/0.5.0`).
  final String? origin;
  final int? expiresMs;
}

/// The venue details the hub announces (`info.venue`, ADR-0012): for the holding slide (P4).
class KitVenue {
  const KitVenue({required this.wifiName, required this.name, required this.url});

  final String wifiName;
  final String name;
  final String url;

  static KitVenue? fromJson(Object? v) {
    if (v is! Map) return null;
    final w = v['wifi_name'], n = v['name'], u = v['url'];
    if (w is! String || n is! String || u is! String) return null;
    return KitVenue(wifiName: w, name: n, url: u);
  }

  @override
  bool operator ==(Object other) => other is KitVenue && other.wifiName == wifiName && other.name == name && other.url == url;

  @override
  int get hashCode => Object.hash(wifiName, name, url);
}

/// Server-sent events to status snapshots: the `data:` lines of each `event: status` (an event ends
/// at a blank line; other events and comments are skipped).
class SseStatusDecoder extends StreamTransformerBase<String, Map<String, Object?>> {
  const SseStatusDecoder();

  @override
  Stream<Map<String, Object?>> bind(Stream<String> lines) async* {
    var event = 'message';
    final data = StringBuffer();
    await for (final line in lines) {
      if (line.isEmpty) {
        if (event == 'status' && data.isNotEmpty) {
          try {
            final j = jsonDecode(data.toString());
            if (j is Map<String, Object?>) yield j;
          } on FormatException {
            // a broken event: the next one comes in 200 ms
          }
        }
        event = 'message';
        data.clear();
      } else if (line.startsWith('event:')) {
        event = line.substring(6).trim();
      } else if (line.startsWith('data:')) {
        if (data.isNotEmpty) data.write('\n');
        data.write(line.substring(5).trimLeft());
      }
    }
  }
}

/// One USB input channel's meter (`usb.inputs[]`, docs/control-api.md "Clip lights and meters").
class MeterView {
  const MeterView({
    required this.ch,
    this.rmsDbfs,
    this.peakDbfs,
    this.holdDbfs,
    this.clips = 0,
    this.clipping = false,
    this.silent = false,
  });

  /// The USB channel, 0-based.
  final int ch;
  final double? rmsDbfs;
  final double? peakDbfs;
  final double? holdDbfs;

  /// Full-scale samples counted this boot.
  final int clips;

  /// The clip light: a full-scale sample in the last 2 s (the hub holds it).
  final bool clipping;
  final bool silent;

  static MeterView? fromJson(Object? m) {
    if (m is! Map || m['ch'] is! int) return null;
    double? d(String k) => (m[k] as num?)?.toDouble();
    return MeterView(
      ch: m['ch'] as int,
      rmsDbfs: d('rms_dbfs'),
      peakDbfs: d('peak_dbfs'),
      holdDbfs: d('hold_dbfs'),
      clips: m['clips'] is int ? m['clips'] as int : 0,
      clipping: m['clipping'] == true,
      silent: m['silent'] == true,
    );
  }
}

/// How the kit panel gets the hub's status.
enum KitFeed {
  /// The event stream: every 200 ms.
  events,

  /// `GET /status` polled (the event stream was refused, broke or is not offered).
  polling,
}

class BroadcastView {
  const BroadcastView({
    required this.index,
    required this.name,
    required this.lang,
    required this.air,
    required this.enabled,
    this.routeCh,
    this.routeCh2,
  });

  final int index;
  final String name;
  final String lang;

  /// off, starting, on_air, error, no_link
  final String air;
  final bool enabled;

  /// The USB channel(s) it plays now (`route.ch`, `route.ch2`; -1 / null = none): the meters'
  /// labels (P3).
  final int? routeCh;
  final int? routeCh2;
}

/// What the kit panel shows: one immutable snapshot.
class KitView {
  const KitView({
    required this.configured,
    this.url,
    this.online = false,
    this.error,
    this.offlineSince,
    this.updated,
    this.firmware,
    this.simulated = false,
    this.state,
    this.onAir = false,
    this.card,
    this.usbState,
    this.usbChannels,
    this.underruns,
    this.broadcasts = const [],
    this.directOn = false,
    this.phones,
    this.phonesPerBroadcast = const [],
    this.presentationMs,
    this.alarms = const [],
    this.alarmNotes = const [],
    this.inputs = const [],
    this.feed,
    this.feedNote,
    this.needsPin = false,
    this.lanOpen = false,
    this.profiles = false,
    this.profileSource,
    this.pending,
    this.pendingResult,
    this.directSettingOn,
    this.directMaxCopies,
    this.venue,
    this.hub,
  });

  /// P9: the whole status for the kit panels (Broadcasts, Routing, Transmitters, Kit tools,
  /// Profiles); null before the first answer. Kept while offline (greyed: the last status).
  final HubStatus? hub;

  /// P4: changes from here need the kit's PIN (`info.needs_pin`); the control is open to the LAN
  /// (`info.lan_open`); the kit has a profile library (`info.features.profiles`); where the live
  /// profile came from (`status.profile_source`).
  final bool needsPin;
  final bool lanOpen;
  final bool profiles;
  final String? profileSource;

  /// A request waiting for a tap on the hub (`status.pending`) and what became of the last one
  /// (`status.pending_result`).
  final KitPending? pending;
  final ({int id, String result})? pendingResult;

  /// The direct-copies setting (`info.direct.on`, `max_copies`): read only, `control.ini`.
  final bool? directSettingOn;
  final int? directMaxCopies;

  /// What the audience is told (`info.venue`): the holding slide's Wi-Fi and link (P4).
  final KitVenue? venue;

  /// The show file names a kit.
  final bool configured;
  final Uri? url;
  final bool online;
  final String? error;
  final DateTime? offlineSince;

  /// When the values below were read (stale while offline).
  final DateTime? updated;
  final String? firmware;
  final bool simulated;

  /// setup, on_air, show
  final String? state;
  final bool onAir;
  final String? card;

  /// idle, buffering, streaming
  final String? usbState;
  final int? usbChannels;
  final int? underruns;
  final List<BroadcastView> broadcasts;
  final bool directOn;
  final int? phones;
  final List<int> phonesPerBroadcast;

  /// The live profile's T (ADR-0015), when the hub reports it (0 = off).
  final int? presentationMs;
  final List<String> alarms;

  /// [alarms] with their codes (the hub's own words are values); empty = [alarms] as they are.
  final List<Msg> alarmNotes;

  /// What the operator reads.
  List<Msg> get alarmMsgs => alarmNotes.isNotEmpty ? alarmNotes : [for (final a in alarms) Msg('text', a)];

  /// The USB input meters, one per channel (P3).
  final List<MeterView> inputs;

  /// How the status came; [feedNote] says why it is polled.
  final KitFeed? feed;
  final String? feedNote;

  static const notConfigured = KitView(configured: false);

  KitView withFeed(KitFeed f, String? note) => KitView(
        configured: configured,
        url: url,
        online: online,
        error: error,
        offlineSince: offlineSince,
        updated: updated,
        firmware: firmware,
        simulated: simulated,
        state: state,
        onAir: onAir,
        card: card,
        usbState: usbState,
        usbChannels: usbChannels,
        underruns: underruns,
        broadcasts: broadcasts,
        directOn: directOn,
        phones: phones,
        phonesPerBroadcast: phonesPerBroadcast,
        presentationMs: presentationMs,
        alarms: alarms,
        alarmNotes: alarmNotes,
        inputs: inputs,
        feed: f,
        feedNote: note,
        needsPin: needsPin,
        lanOpen: lanOpen,
        profiles: profiles,
        profileSource: profileSource,
        pending: pending,
        pendingResult: pendingResult,
        directSettingOn: directSettingOn,
        directMaxCopies: directMaxCopies,
        venue: venue,
        hub: hub,
      );
}

/// 0.46.0 (P12q): a broadcast slot of [t] whose S31 does not receive it well ([h] not `ok`).
Msg txHealthMsg(HubTransmitter t, HubTxHealth h) {
  final what = switch (h.state) {
    'not_fed' => 'not fed (it sends silence)',
    'no_input' => 'no input clock (${h.input})',
    'silent' => 'silent${h.rmsDbfs == null ? '' : ' (${h.rmsDbfs!.toStringAsFixed(1)} dBFS)'}',
    'clipping' => 'clipping (${h.clips} full-scale samples)',
    _ => h.state,
  };
  return Msg('kit.tx_health', 'Transmitter module ${t.number} slot ${h.slot}${h.broadcast == null ? '' : ' (broadcast ${h.broadcast})'}: $what',
      {'n': t.number, 'board': t.board, 'slot': h.slot, 'broadcast': h.broadcast, 'state': h.state, 'input': h.input, 'rms': h.rmsDbfs, 'clips': h.clips});
}

/// 0.46.0 (P12q): the Auracast path plays [HubPath.lateUs] after the presentation time T.
Msg auracastLateMsg(HubPath p) {
  final ms = (p.lateUs / 1000).toStringAsFixed(1);
  return Msg('kit.auracast_late', 'Auracast plays $ms ms after the picture: its path is slower than T (raise T)', {'ms': ms, 'late_us': p.lateUs});
}

/// 0.46.0 (P12q): the Auracast latency line: "131.0 ms measured (delay 369.0 ms)".
Msg auracastPathMsg(HubPath p) {
  final ms = (p.latencyUs / 1000).toStringAsFixed(1);
  final delay = (p.delayUs / 1000).toStringAsFixed(1);
  final src = switch (p.source) { 'measured' => 'measured', 'reported' => 'reported', _ => 'estimated (not measured yet)' };
  return Msg('kit.auracast_path', '$ms ms $src${p.delayUs > 0 ? ' (delay $delay ms)' : ''}${p.source == 'measured' && p.stored == false ? ', not saved' : ''}',
      {'ms': ms, 'source': p.source, 'delay': delay, 'delay_us': p.delayUs, 'stored': p.stored});
}

/// 0.46.0 (P12q): the Bluetooth channel map line: the hub's own words, or made from the fields.
Msg chanMapMsg(HubChanMap c) {
  final avoid = c.avoidWifi.isEmpty ? '' : ', avoiding Wi-Fi ${c.avoidWifi.join(', ')}';
  final en = c.text.isNotEmpty
      ? c.text
      : 'Bluetooth channels: ${c.channels == 37 ? 'all 37' : '${c.channels} of 37'}$avoid.${c.applied == 'waiting' ? ' The transmitters take it at their next start.' : ''}';
  return Msg('kit.chan_map', en, {'channels': c.channels, 'avoid_wifi': c.avoidWifi, 'crowded': c.crowded, 'applied': c.applied, 'stored': c.stored});
}

/// Turns the hub's answers into a [KitView]; [filmPlaying] adds "no sound from the laptop" when the
/// hub's USB input is idle while a film plays.
KitView kitViewFrom(Map<String, Object?> status, Map<String, Object?>? info,
    {required Uri url, required DateTime now, bool filmPlaying = false, int? showFileT, int? lastUnderruns}) {
  T? pick<T>(Object? m, String k) => m is Map && m[k] is T ? m[k] as T : null;
  final usb = status['usb'];
  final direct = status['direct'];
  final profile = status['profile'];
  final alarms = <Msg>[];

  final bcs = <BroadcastView>[];
  final rawB = status['broadcasts'];
  if (rawB is List) {
    for (final b in rawB) {
      if (b is! Map) continue;
      final route = b['route'];
      final v = BroadcastView(
        index: pick<int>(b, 'index') ?? bcs.length + 1,
        name: pick<String>(b, 'name') ?? '',
        lang: pick<String>(b, 'lang') ?? '',
        air: pick<String>(b, 'air') ?? 'off',
        enabled: pick<bool>(b, 'enabled') ?? false,
        routeCh: pick<int>(route, 'ch'),
        routeCh2: pick<int>(route, 'ch2'),
      );
      bcs.add(v);
      if (v.enabled && (v.air == 'error' || v.air == 'no_link')) {
        final name = v.name.isEmpty ? 'Broadcast ${v.index}' : v.name;
        alarms.add(v.air == 'error'
            ? Msg('kit.bcast_error', '$name: error', {'name': v.name, 'n': v.index})
            : Msg('kit.bcast_no_link', '$name: no link to its transmitter', {'name': v.name, 'n': v.index}));
      }
      final f = b['finding'];
      if (f is Map && f['dismissed'] != true && f['text'] is String) alarms.add(Msg('text', '${v.name}: ${f['text']}'));
    }
  }
  final tx = status['transmitters'];
  if (tx is List) {
    for (final t in tx) {
      if (t is Map && t['state'] != 'ready') {
        alarms.add(Msg('kit.transmitter', 'Transmitter ${t['board']}: ${t['state']}', {'board': '${t['board']}', 'state': '${t['state']}'}));
      }
      // 0.46.0 (P12q, contract/hub-api-chain): a broadcast slot its S31 does not receive well
      final x = HubTransmitter.fromJson(t);
      if (x.linkUp) {
        for (final h in x.health) {
          if (!h.ok) alarms.add(txHealthMsg(x, h));
        }
      }
    }
  }
  // 0.46.0 (P12q): the Auracast path slower than T: Auracast plays after the picture
  final aur = HubPath.fromJson(pick<Map<Object?, Object?>>(status['presentation'], 'auracast'));
  if (aur != null && aur.late) alarms.add(auracastLateMsg(aur));
  final usbState = pick<String>(usb, 'state');
  final underruns = pick<int>(usb, 'underruns');
  if (filmPlaying && usbState == 'idle') alarms.add(const Msg('kit.usb_idle', 'Inclusia hears no sound from the laptop (USB idle)'));
  if (underruns != null && lastUnderruns != null && underruns > lastUnderruns) {
    alarms.add(Msg('kit.underruns', 'USB underruns: ${underruns - lastUnderruns} new ($underruns in all)',
        {'new': underruns - lastUnderruns, 'all': underruns}));
  }
  final microsd = status['microsd'];
  if (pick<bool>(microsd, 'read_only') == true) alarms.add(const Msg('kit.microsd_ro', 'The microSD card cannot be written'));
  final t = pick<int>(profile, 'presentation_ms');
  if (t != null && t > 0 && showFileT != null && showFileT > 0 && t != showFileT) {
    alarms.add(Msg('kit.t_differs', 'Inclusia\'s presentation time is $t ms, the show file says $showFileT ms (Inclusia\'s is used)',
        {'hub': t, 'file': showFileT}));
  }
  // 0.46.3 (P12t): the encoder card lost: the phone streams that stopped, by number and name
  final hub = HubStatus.fromJson(status, info);
  final lost = encoderLostAlarm(hub);
  if (lost != null) alarms.add(lost);
  final inputs = <MeterView>[];
  final rawIn = pick<List<Object?>>(usb, 'inputs');
  if (rawIn != null) {
    for (final m in rawIn) {
      final v = MeterView.fromJson(m);
      if (v != null) inputs.add(v);
    }
  }
  final per = <int>[];
  final rawPer = pick<List<Object?>>(direct, 'per_broadcast');
  if (rawPer != null) {
    for (final n in rawPer) {
      if (n is int) per.add(n);
    }
  }
  final pend = status['pending'];
  final pendRes = status['pending_result'];
  final infoDirect = info?['direct'];
  return KitView(
    configured: true,
    url: url,
    online: true,
    updated: now,
    firmware: pick<String>(info, 'firmware'),
    simulated: pick<bool>(status, 'simulated') ?? false,
    state: pick<String>(status, 'state'),
    onAir: pick<bool>(status, 'on_air') ?? false,
    card: pick<String>(usb, 'card'),
    usbState: usbState,
    usbChannels: pick<int>(usb, 'channels'),
    underruns: underruns,
    broadcasts: bcs,
    directOn: pick<bool>(direct, 'on') ?? false,
    phones: pick<int>(direct, 'copies'),
    phonesPerBroadcast: per,
    presentationMs: t,
    alarms: [for (final a in alarms) a.en],
    alarmNotes: alarms,
    inputs: inputs,
    needsPin: pick<bool>(info, 'needs_pin') ?? false,
    lanOpen: pick<bool>(info, 'lan_open') ?? false,
    profiles: pick<bool>(info?['features'], 'profiles') ?? false,
    profileSource: pick<String>(status, 'profile_source'),
    pending: pend is Map && pend['id'] is int
        ? KitPending(
            id: pend['id'] as int,
            what: pick<String>(pend, 'what') ?? pick<String>(pend, 'action') ?? '',
            action: pick<String>(pend, 'action'),
            origin: pick<String>(pend, 'origin'),
            expiresMs: pick<int>(pend, 'expires_ms'),
          )
        : null,
    pendingResult: pendRes is Map && pendRes['id'] is int && pendRes['result'] is String
        ? (id: pendRes['id'] as int, result: pendRes['result'] as String)
        : null,
    directSettingOn: pick<bool>(infoDirect, 'on'),
    directMaxCopies: pick<int>(infoDirect, 'max_copies'),
    venue: KitVenue.fromJson(info?['venue']),
    hub: hub,
  );
}

/// 0.46.3 (P12t, contract/hub-api-encoder-plan; our finding of 2026-10-25): the encoder card is `lost`: the hub
/// took phone streams 1..8 back and the others end until the card is back. The alarm names the streams that stopped
/// (enabled in the profile, source `off` now) so the operator knows which phones lost their version; the film plays on
/// and nothing is rewritten during it. Null while the card is not lost (or the hub has no card code).
Msg? encoderLostAlarm(HubStatus hub) {
  final e = hub.multicast?.encoderCard;
  if (!hub.features.encoderCard || e == null || !e.lost) return null;
  final m = hub.multicast!;
  final stopped = <({int stream, String name})>[
    for (final b in hub.broadcasts)
      if (b.enabled && m.sourceOf(b.index)?.source == StreamSource.off) (stream: b.index, name: b.name),
    for (final p in hub.phoneStreams ?? const <HubPhoneStream>[])
      if (p.enabled && m.sourceOf(p.stream)?.source == StreamSource.off) (stream: p.stream, name: p.name),
  ];
  final list = [for (final s in stopped) '${s.stream}${s.name.isEmpty ? '' : ' (${s.name})'}'].join(', ');
  return Msg(
      'kit.alarm.encoder_lost',
      stopped.isEmpty
          ? 'The encoder card is lost: Inclusia carries the phone streams itself. The film plays on; the next film is planned without the card.'
          : 'The encoder card is lost: phone stream${stopped.length == 1 ? '' : 's'} $list stopped (the phones on '
              '${stopped.length == 1 ? 'it hear' : 'them hear'} nothing); Inclusia carries 1 to 8 itself. The film plays on; the next film is '
              'planned without the card.',
      {'streams': [for (final s in stopped) {'stream': s.stream, 'name': s.name}], 'losses': e.losses});
}

/// 0.47.0 (P13): a `Retry-After` header in seconds (p4-web sends whole seconds; an HTTP date is not used by the hub),
/// at most a minute; null when there is none or it cannot be read.
Duration? parseRetryAfter(String? v) {
  final n = num.tryParse(v?.trim() ?? '');
  if (n == null || n < 0) return null;
  return Duration(milliseconds: (n.clamp(0, 60) * 1000).round());
}

/// Reads the hub and publishes [KitView]s: with [useEvents] from the event stream (every 200 ms,
/// with the meters), falling back to polling `/status` every [fastInterval] while the stream is
/// refused (`BUSY`: the hub serves at most 2; `NOT_SUPPORTED`), broken or silent for
/// [eventsSilence], and trying the stream again after [eventsRetry]. Without [useEvents] it polls
/// every [interval] (P1).
///
/// 0.47.0 (P13, p4-web's request budget on main 518e3af3: 8 requests a second for all clients, 4 per client, beyond
/// that `503 BUSY` with `Retry-After` and the connection closed): the fallback polls once a second (it was twice);
/// a `BUSY` answer to a read is calm: the last view stays as it is (no KIT OFFLINE, no banner), the next read waits
/// for `Retry-After` (else 1 s, 2 s, 4 s, at most 8 s); only [busyOffline] without one good answer makes it offline.
/// A broken or refused event stream is tried again later each time ([eventsRetry], then twice and four times that)
/// while the status is polled; a stream that ran [eventsSteady] counts as good again.
class KitPoller {
  KitPoller(
    this.client, {
    this.interval = const Duration(seconds: 1),
    this.useEvents = false,
    this.fastInterval = const Duration(seconds: 1),
    this.eventsRetry = const Duration(seconds: 30),
    this.eventsSilence = const Duration(seconds: 2),
    this.busyOffline = const Duration(seconds: 30),
    this.eventsSteady = const Duration(minutes: 5),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// 0.47.0 (P13): how long `BUSY` answers may keep the last view before the kit counts as offline.
  final Duration busyOffline;

  /// 0.47.0 (P13): an event stream that ran this long resets the back-off of its retries.
  final Duration eventsSteady;

  final KitClient client;
  final Duration interval;
  final bool useEvents;
  final Duration fastInterval;
  final Duration eventsRetry;
  final Duration eventsSilence;
  final DateTime Function() _clock;
  final _views = StreamController<KitView>.broadcast(sync: true);
  Timer? _timer;
  Map<String, Object?>? _info;
  KitView _view = KitView.notConfigured;

  /// 0.51.1 (P17b, control-api.md "The hub's stereo capacity"): `info` changes within a boot (the encoder card adopted or
  /// lost) and with a new boot: read again when the status shows either, and before a film is planned ([refreshInfo]).
  Map<String, Object?>? _lastStatus;
  int? _lastUptime;
  String? _lastCard;
  var _infoStale = false;
  Future<void>? _infoRead;
  int? _lastUnderruns;
  var _polling = false;
  var _stopped = false;

  KitFeed _feed = KitFeed.polling;
  String? _feedNote;
  StreamSubscription<Map<String, Object?>>? _events;
  var _opening = false;
  Timer? _retry;
  Timer? _watchdog;

  /// Wait for [_retry] before the stream is tried again: the hub refused it (BUSY, NOT_SUPPORTED),
  /// or it ended or went silent. False after the hub could not be reached: then the stream is tried
  /// again as soon as a poll gets through (the hub came back).
  var _waiting = false;

  /// 0.47.0 (P13): no read before this (the hub said `BUSY`); the wait now; the first `BUSY` of this run of them.
  DateTime? _calmUntil;
  Duration _busyWait = Duration.zero;
  DateTime? _busySince;

  /// 0.47.0 (P13): event streams lost or refused in a row (the retry waits longer each time), and when the last opened.
  var _eventFailures = 0;
  DateTime? _eventsOpenedAt;

  /// 0.47.0 (P13): the hub asked to wait (`BUSY`) and the last view is kept; how many reads it refused so far.
  bool get calm => _busySince != null;
  int busyAnswers = 0;

  /// Set by the app: a film plays (for the "USB idle" alarm).
  bool filmPlaying = false;

  /// The show file's T (for the "T differs" alarm).
  int? showFileT;

  Stream<KitView> get views => _views.stream;
  KitView get view => _view;
  KitFeed get feed => _feed;

  void start() {
    _view = KitView(configured: true, url: client.base, error: 'connecting', offlineSince: _clock());
    _views.add(_view);
    if (useEvents) {
      unawaited(_openEvents());
      _timer = Timer.periodic(fastInterval, (_) {
        if (_feed == KitFeed.polling && !_opening) unawaited(poll());
      });
    } else {
      unawaited(poll());
      _timer = Timer.periodic(interval, (_) => poll());
    }
  }

  /// 0.51.1 (P17b): reads `/info` again now and updates the view (at most one read at a time). A read that fails leaves
  /// the old values, and the next status tries again.
  Future<void> refreshInfo() => _infoRead ??= _readInfo().whenComplete(() => _infoRead = null);

  /// The read of `/info` on its way, if any (the tests wait for it).
  Future<void>? get refreshing => _infoRead;

  Future<void> _readInfo() async {
    if (_stopped) return;
    _infoStale = false;
    try {
      final info = await client.info();
      if (_stopped) return;
      _info = info;
      final s = _lastStatus;
      if (s != null) {
        _update(s);
        _emit();
      }
    } catch (_) {
      _infoStale = true;
    }
  }

  /// One read of `/status` (the timer calls it; tests call it directly).
  Future<void> poll() async {
    if (_polling || _stopped) return;
    if (_calmUntil != null && _clock().isBefore(_calmUntil!)) return; // the hub asked to wait (BUSY)
    _polling = true;
    var ok = false;
    try {
      _info ??= await client.info();
      final s = await client.status();
      _update(s);
      _calmed();
      ok = true;
    } on KitException catch (e) {
      if (e.busy && _view.online && !_busyTooLong()) {
        _busy(e);
      } else {
        _calmed();
        _offline(e.reason);
      }
    } catch (e) {
      _offline('$e');
    } finally {
      _polling = false;
    }
    _emit();
    if (ok && useEvents && !_waiting && _events == null && !_opening && _timer != null) unawaited(_openEvents());
  }

  /// 0.47.0 (P13): a read answered `BUSY`: wait as asked (else 1, 2, 4, at most 8 s), keep the last view.
  void _busy(KitException e) {
    busyAnswers++;
    _busySince ??= _clock();
    final next = _busyWait == Duration.zero ? const Duration(seconds: 1) : _busyWait * 2;
    _busyWait = next > const Duration(seconds: 8) ? const Duration(seconds: 8) : next;
    final wait = e.retryAfter ?? _busyWait;
    _calmUntil = _clock().add(wait);
  }

  void _calmed() {
    _calmUntil = null;
    _busyWait = Duration.zero;
    _busySince = null;
  }

  bool _busyTooLong() => _busySince != null && _clock().difference(_busySince!) >= busyOffline;

  /// 0.47.0 (P13): the wait before the event stream is tried again: [base], then twice and four times it.
  Duration _eventsWait(Duration base) => base * (1 << (_eventFailures.clamp(1, 3) - 1));

  Future<void> _openEvents() async {
    if (_stopped || _events != null || _opening) return;
    _opening = true;
    _retry?.cancel();
    try {
      _info ??= await client.info();
      final stream = await client.events();
      if (_stopped) return;
      _feed = KitFeed.events;
      _feedNote = null;
      _waiting = false;
      _eventsOpenedAt = _clock();
      _calmed();
      _events = stream.listen(
        (s) {
          _update(s);
          _emit();
          _armWatchdog();
        },
        onDone: () => _eventsLost('the event stream ended'),
        onError: (Object e) => _eventsLost('the event stream broke ($e)'),
        cancelOnError: true,
      );
      _armWatchdog();
    } on KitException catch (e) {
      if (e.code == 'BUSY') {
        _eventFailures++;
        final wait = _eventsWait(eventsRetry);
        _fallback(
            e.retryAfter != null
                ? 'Inclusia asked to wait (BUSY): it is busy; the status is read once a second meanwhile'
                : 'Inclusia serves at most 2 event streams and both are in use (BUSY)',
            e.retryAfter != null && e.retryAfter! > wait ? e.retryAfter! : wait);
      } else if (e.code == 'NOT_SUPPORTED') {
        _fallback('Inclusia offers no event stream here (NOT_SUPPORTED)', eventsRetry * 10);
      } else if (e.code != null) {
        _fallback('the event stream was refused: ${e.reason}', eventsRetry);
      } else {
        _offline(e.reason);
        _emit();
        _fallback('the event stream could not be opened: ${e.reason}', eventsRetry, wait: false);
      }
    } catch (e) {
      _fallback('the event stream could not be opened: $e', eventsRetry);
    } finally {
      _opening = false;
    }
  }

  void _armWatchdog() {
    _watchdog?.cancel();
    _watchdog = Timer(eventsSilence, () => _eventsLost('no event for ${eventsSilence.inMilliseconds / 1000} s'));
  }

  void _eventsLost(String why) {
    _watchdog?.cancel();
    final s = _events;
    _events = null;
    if (s != null) unawaited(s.cancel());
    if (_stopped) return;
    final opened = _eventsOpenedAt;
    _eventFailures = opened != null && _clock().difference(opened) >= eventsSteady ? 1 : _eventFailures + 1;
    _fallback(why, _eventsWait(eventsRetry));
    unawaited(poll());
  }

  void _fallback(String note, Duration retry, {bool wait = true}) {
    _waiting = wait;
    _feed = KitFeed.polling;
    _feedNote = note;
    _view = _view.withFeed(_feed, _feedNote);
    _retry?.cancel();
    if (!_stopped) _retry = Timer(retry, () => unawaited(_openEvents()));
  }

  void _update(Map<String, Object?> s) {
    _lastStatus = s;
    _noteInfoChanges(s);
    _view = kitViewFrom(s, _info,
            url: client.base, now: _clock(), filmPlaying: filmPlaying, showFileT: showFileT, lastUnderruns: _lastUnderruns)
        .withFeed(_feed, _feedNote);
    _lastUnderruns = _view.underruns;
  }

  /// 0.51.1 (P17b): a hub restart (its uptime went back) or another state of the encoder card: `info` is old now.
  void _noteInfoChanges(Map<String, Object?> s) {
    final up = s['uptime_ms'];
    final mc = s['multicast'];
    final enc = mc is Map ? mc['encoder'] : null;
    final card = enc is Map ? '${enc['state']}' : null;
    final uptime = up is num ? up.toInt() : null;
    if ((uptime != null && _lastUptime != null && uptime < _lastUptime!) || (_lastUptime != null && card != _lastCard)) _infoStale = true;
    _lastUptime = uptime ?? _lastUptime;
    _lastCard = card;
    if (_infoStale && _infoRead == null && !_stopped) unawaited(refreshInfo());
  }

  void _emit() {
    if (!_views.isClosed) _views.add(_view);
  }

  void _offline(String reason) {
    _info = null; // read it again after the connection comes back (another hub, a new boot)
    _lastStatus = null;
    _lastUptime = null;
    _lastCard = null;
    _infoStale = false;
    final old = _view;
    _view = KitView(
      configured: true,
      url: client.base,
      online: false,
      error: reason,
      offlineSince: old.online || old.offlineSince == null ? _clock() : old.offlineSince,
      updated: old.updated,
      firmware: old.firmware,
      simulated: old.simulated,
      state: old.state,
      onAir: old.onAir,
      card: old.card,
      usbState: old.usbState,
      usbChannels: old.usbChannels,
      underruns: old.underruns,
      broadcasts: old.broadcasts,
      directOn: old.directOn,
      phones: old.phones,
      phonesPerBroadcast: old.phonesPerBroadcast,
      presentationMs: null, // T from an offline hub is not used
      feed: _feed,
      feedNote: _feedNote,
      // no meters: old levels would look live
      needsPin: old.needsPin,
      lanOpen: old.lanOpen,
      profiles: old.profiles,
      profileSource: old.profileSource,
      directSettingOn: old.directSettingOn,
      directMaxCopies: old.directMaxCopies,
      venue: old.venue, // fixed per boot (ADR-0012): the holding slide keeps it
      hub: old.hub, // the P9 panels keep the last status, greyed (op-app: "what you see is the last status")
    );
  }

  Future<void> stop() async {
    _stopped = true;
    _timer?.cancel();
    _timer = null;
    _retry?.cancel();
    _watchdog?.cancel();
    await _events?.cancel();
    _events = null;
    client.close();
    await _views.close();
  }
}

/// Opens [url] in the system's browser (no plugin): rundll32 on Windows, open on macOS, xdg-open on
/// Linux.
Future<void> openInBrowser(Uri url) async {
  final u = url.toString();
  if (Platform.isWindows) {
    await Process.start('rundll32', ['url.dll,FileProtocolHandler', u], mode: ProcessStartMode.detached);
  } else if (Platform.isMacOS) {
    await Process.start('open', [u], mode: ProcessStartMode.detached);
  } else {
    await Process.start('xdg-open', [u], mode: ProcessStartMode.detached);
  }
}

/// 0.40.0 (P12g, ADR-0028): [error] says Inclusia did not answer in time ("no answer within 1.5 s"): its status
/// may be busy (a hub building a large status while a film plays), not lost: the operator's words say so rather
/// than "offline".
bool kitSlowAnswer(String? error) => error != null && RegExp(r'^no answer within [\d.]+ s$').hasMatch(error);
