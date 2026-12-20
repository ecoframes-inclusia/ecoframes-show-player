// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The lights engine (ADR-0027 point 5; 0.34.0, P12a): one output for the venue's route, the named scenes,
/// and the safety rules shared with ADR-0018: LIGHTS UP latches and always wins (cues are refused until it
/// is released); fades never shorter than the hall's minimum (3 s at least; LIGHTS UP about 2 s); at most
/// one cue a second; the show never ends dark ([endOfShow]); the scene is a state the app can re-apply after
/// a crash ([state]); a failed send raises the prompt "do it by hand". A rehearsal sends to a test target
/// (DMX and OSC to the rehearsal host; the HTTP lamps are not touched).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../cues/osc.dart';
import '../engine/show_event.dart';
import '../show/show.dart';
import '../msg.dart';
import '../venue/venue.dart' show LightsVia;
import 'dmx_sender.dart';
import 'lights_config.dart';

class LightsFailed implements Exception {
  LightsFailed(this.msg);

  final Msg msg;

  @override
  String toString() => msg.en;
}

/// One output: sends a scene's level ([scene] null = LIGHTS UP) with a fade; what it did for the log.
abstract class LightsOutput {
  Future<Map<String, Object?>> apply(LightsScene? scene, int level, double fadeS);
  Future<void> close();

  /// The route asks the operator instead of sending (prompt).
  bool get byHand => false;
}

/// `prompt`: nothing is sent; the app shows a banner with what to do.
class PromptLightsOutput implements LightsOutput {
  @override
  bool get byHand => true;
  @override
  Future<Map<String, Object?>> apply(LightsScene? scene, int level, double fadeS) async => {'prompt': true, 'level': level};
  @override
  Future<void> close() async {}
}

/// `kit`: reserved for ADR-0018's route (under development).
class KitLightsOutput implements LightsOutput {
  @override
  bool get byHand => false;
  @override
  Future<Map<String, Object?>> apply(LightsScene? scene, int level, double fadeS) async =>
      throw LightsFailed(const Msg('lights.kit_not_yet', "the kit's lights route (ADR-0018) is not available yet"));
  @override
  Future<void> close() async {}
}

/// `osc_desk`: one OSC message per scene to the lighting desk (the desk runs the fade). LIGHTS UP fires the
/// `end` scene's message (house full), else `walk_in`'s.
class OscDeskLightsOutput implements LightsOutput {
  OscDeskLightsOutput(this.config, {this.rehearsal = false, OscSender? sender}) : sender = sender ?? OscSender();

  final LightsConfig config;
  final bool rehearsal;
  final OscSender sender;

  @override
  bool get byHand => false;

  @override
  Future<Map<String, Object?>> apply(LightsScene? scene, int level, double fadeS) async {
    final s = scene ?? (config.oscScenes.containsKey(LightsScene.end) ? LightsScene.end : LightsScene.walkIn);
    final m = config.oscScenes[s];
    if (m == null) throw LightsFailed(Msg('lights.osc_no_scene', 'the desk has no message for ${s.json}', {'scene': s.json}));
    final host = rehearsal ? config.rehearsalHost : config.oscAddress;
    if (host == null) throw LightsFailed(const Msg('lights.osc_no_address', "no desk address (lights.osc.address)"));
    try {
      await sender.send(OscMessage(m.path, m.args), host, config.oscPort);
    } catch (e) {
      throw LightsFailed(Msg('lights.osc_failed', 'OSC to $host:${config.oscPort}: $e', {'to': '$host:${config.oscPort}', 'error': '$e'}));
    }
    return {'osc': m.path, 'args': m.args, 'to': '$host:${config.oscPort}', if (rehearsal) 'rehearsal': true};
  }

  @override
  Future<void> close() async => sender.close();
}

/// `sacn`, `artnet`, `usb_dmx` (ENTTEC DMX USB Pro): the house channels faded by the [DmxSender].
class DmxLightsOutput implements LightsOutput {
  DmxLightsOutput(this.config, {this.rehearsal = false, List<int>? cid}) : cid = cid ?? newCid();

  final LightsConfig config;
  final bool rehearsal;
  final List<int> cid;
  DmxSender? _sender;

  DmxTarget get target => DmxTarget(
        kind: switch (config.via) {
          LightsVia.artnet => 'artnet',
          LightsVia.usbDmx => 'enttec',
          _ => 'sacn',
        },
        channels: config.channels,
        universe: config.universe,
        priority: config.priority,
        // a rehearsal never reaches the hall's node: the test target, unicast
        host: rehearsal ? config.rehearsalHost : config.host,
        port: config.port,
        serial: config.serial,
        cid: cid,
      );

  @override
  bool get byHand => false;

  /// The sender's own report (the test page): level, frames, last error.
  DmxSender? get sender => _sender;

  @override
  Future<Map<String, Object?>> apply(LightsScene? scene, int level, double fadeS) async {
    if (rehearsal && config.via == LightsVia.usbDmx) return {'rehearsal': true, 'level': level};
    try {
      final s = _sender ??= await DmxSender.start(target);
      await s.fadeTo(level.toDouble(), Duration(milliseconds: (fadeS * 1000).round()));
      return {'dmx': target.kind, 'universe': config.universe, 'level': level, 'frames': s.frames, if (rehearsal) 'rehearsal': true};
    } catch (e) {
      throw LightsFailed(Msg('lights.dmx_failed', '${target.kind}: $e', {'kind': target.kind, 'error': '$e'}));
    }
  }

  @override
  Future<void> close() async {
    await _sender?.stop();
    _sender = null;
  }
}

/// `shelly`, `home_assistant`, `hue`: lamps over HTTP on the venue LAN (the lamps run the fade). A
/// rehearsal sends nothing (it says what it would send).
class HttpLightsOutput implements LightsOutput {
  HttpLightsOutput(this.config, {this.secret, this.rehearsal = false, HttpClient? client}) : client = client ?? HttpClient() {
    // The Hue bridge's own certificate: accepted for that bridge only.
    this.client.badCertificateCallback = (cert, host, port) => config.hueBridge != null && host == config.hueBridge;
    this.client.connectionTimeout = const Duration(seconds: 4);
  }

  final LightsConfig config;

  /// Home Assistant's token, or the Hue application key (the venue's protected settings).
  final String? secret;
  final bool rehearsal;
  final HttpClient client;

  @override
  bool get byHand => false;

  Future<void> _call(String method, Uri u, {Object? body, Map<String, String> headers = const {}}) async {
    final req = await client.openUrl(method, u).timeout(const Duration(seconds: 5));
    headers.forEach(req.headers.set);
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
    }
    final res = await req.close().timeout(const Duration(seconds: 5));
    final text = await res.transform(utf8.decoder).join();
    if (res.statusCode >= 300) throw HttpException('HTTP ${res.statusCode}: ${text.length > 120 ? text.substring(0, 120) : text}', uri: u);
    // The Hue bridge answers 200 with errors inside.
    if (text.contains('"errors":[{')) throw HttpException('the bridge refused: $text', uri: u);
  }

  /// What would be sent: (method, url, body).
  List<(String, Uri, Object?)> requests(LightsScene? scene, int level, double fadeS) {
    final on = level > 0;
    switch (config.via) {
      case LightsVia.shelly:
        return [
          for (final d in config.shellyDevices)
            config.shellyGen == 1
                ? ('GET', Uri.parse('http://${d.host}/light/${d.id}?turn=${on ? 'on' : 'off'}&brightness=$level&transition=${(fadeS * 1000).round()}'), null)
                : ('GET', Uri.parse('http://${d.host}/rpc/Light.Set?id=${d.id}&on=$on&brightness=$level&transition_duration=${fadeS.toStringAsFixed(1)}'), null),
        ];
      case LightsVia.homeAssistant:
        final base = config.haUrl!.replaceAll(RegExp(r'/+$'), '');
        return [
          on
              ? ('POST', Uri.parse('$base/api/services/light/turn_on'), {'entity_id': config.haEntities, 'brightness_pct': level, 'transition': fadeS})
              : ('POST', Uri.parse('$base/api/services/light/turn_off'), {'entity_id': config.haEntities, 'transition': fadeS}),
        ];
      case LightsVia.hue:
        return [
          for (final id in config.hueLights)
            (
              'PUT',
              Uri.parse('${config.hueScheme}://${config.hueBridge}/clip/v2/resource/light/$id'),
              {
                'on': {'on': on},
                if (on) 'dimming': {'brightness': level},
                'dynamics': {'duration': (fadeS * 1000).round()},
              }
            ),
        ];
      default:
        return const [];
    }
  }

  @override
  Future<Map<String, Object?>> apply(LightsScene? scene, int level, double fadeS) async {
    final rs = requests(scene, level, fadeS);
    if (rs.isEmpty) throw LightsFailed(Msg('lights.http_nothing', 'no lamp to send to (${config.missing.join(', ')})', {'missing': config.missing}));
    if (rehearsal) return {'rehearsal': true, 'would': [for (final r in rs) '${r.$1} ${r.$2}']};
    final headers = switch (config.via) {
      LightsVia.homeAssistant => {if (secret != null) 'authorization': 'Bearer $secret'},
      LightsVia.hue => {'hue-application-key': ?secret},
      _ => const <String, String>{},
    };
    final failed = <String>[];
    for (final r in rs) {
      try {
        await _call(r.$1, r.$2, body: r.$3, headers: headers);
      } catch (e) {
        failed.add('${r.$2.host}: $e');
      }
    }
    if (failed.isNotEmpty) {
      throw LightsFailed(Msg('lights.http_failed', '${failed.length} of ${rs.length} lamps did not answer: ${failed.join('; ')}',
          {'failed': failed.length, 'of': rs.length, 'errors': failed}));
    }
    return {'http': config.via.json, 'sent': rs.length, 'level': level};
  }

  @override
  Future<void> close() async => client.close(force: true);
}

/// Pairs with a Hue bridge (its link button pressed within 30 s before): the application key, or a
/// [LightsFailed] saying what the bridge said ("link button not pressed").
Future<String> huePair(String bridge, {String scheme = 'https', HttpClient? client}) async {
  final c = client ?? HttpClient();
  c.badCertificateCallback = (cert, host, port) => host == bridge;
  try {
    final req = await c.postUrl(Uri.parse('$scheme://$bridge/api')).timeout(const Duration(seconds: 5));
    req.headers.contentType = ContentType.json;
    req.write(jsonEncode({'devicetype': 'ecoframes_show_player#laptop', 'generateclientkey': true}));
    final res = await req.close().timeout(const Duration(seconds: 5));
    final j = jsonDecode(await res.transform(utf8.decoder).join());
    final first = j is List && j.isNotEmpty ? j.first : null;
    final ok = first is Map ? first['success'] : null;
    final user = ok is Map ? ok['username'] : null;
    if (user is String) return user;
    final err = first is Map ? first['error'] : null;
    final desc = err is Map ? err['description'] : null;
    throw LightsFailed(Msg('lights.hue_pair', 'the bridge said: ${desc ?? j}', {'said': '${desc ?? j}'}));
  } on LightsFailed {
    rethrow;
  } catch (e) {
    throw LightsFailed(Msg('lights.hue_pair', 'the bridge said: $e', {'said': '$e'}));
  } finally {
    if (client == null) c.close(force: true);
  }
}

/// The output for [config]'s route.
LightsOutput lightsOutputFor(LightsConfig config, {String? secret, bool rehearsal = false}) => switch (config.via) {
      LightsVia.none => PromptLightsOutput(),
      LightsVia.prompt => PromptLightsOutput(),
      LightsVia.oscDesk => OscDeskLightsOutput(config, rehearsal: rehearsal),
      LightsVia.sacn || LightsVia.artnet || LightsVia.usbDmx => DmxLightsOutput(config, rehearsal: rehearsal),
      LightsVia.shelly || LightsVia.homeAssistant || LightsVia.hue => HttpLightsOutput(config, secret: secret, rehearsal: rehearsal),
      LightsVia.kit => KitLightsOutput(),
    };

/// What became of a cue (the operator line, the log, the banner).
class LightsResult {
  const LightsResult({required this.scene, required this.level, this.sent = const {}, this.refused, this.failed, this.byHand = false});

  /// Null = LIGHTS UP.
  final LightsScene? scene;
  final int level;
  final Map<String, Object?> sent;

  /// Refused by the rules (LIGHTS UP held); not an error.
  final Msg? refused;

  /// The output failed: the prompt "do it by hand".
  final Msg? failed;

  /// The route is `prompt`: the operator does it.
  final bool byHand;

  bool get ok => refused == null && failed == null;
}

/// The lights of one venue: the scenes, LIGHTS UP, the rules.
class LightsEngine {
  LightsEngine({required this.config, required this.output, DateTime Function()? now, this.minGap = const Duration(seconds: 1)})
      : _now = now ?? DateTime.now;

  final LightsConfig config;
  final LightsOutput output;
  final DateTime Function() _now;

  /// At most one cue in this time ("the lights can never flash").
  final Duration minGap;

  LightsScene? _scene;
  int? _level;
  bool _held = false;
  DateTime? _last;
  Msg? lastFailure;
  final _changes = StreamController<LightsEngine>.broadcast(sync: true);

  Stream<LightsEngine> get changes => _changes.stream;

  /// The last scene sent (null: none yet, or LIGHTS UP).
  LightsScene? get scene => _scene;
  int? get level => _level;

  /// LIGHTS UP is latched: cues are refused until it is released.
  bool get held => _held;

  /// The state to re-apply after a crash.
  Map<String, Object?> get state => {'scene': _scene?.json, 'level': _level, 'held': _held};

  Future<void> _gap() async {
    final l = _last;
    if (l == null) return;
    final wait = minGap - _now().difference(l);
    if (wait > Duration.zero) await Future<void>.delayed(wait);
  }

  /// Scene [s] with its level and fade (never shorter than the hall's minimum). Refused while LIGHTS UP
  /// is held.
  Future<LightsResult> cue(LightsScene s, {double? fadeS}) async {
    final set = config.scene(s);
    if (_held) {
      return LightsResult(scene: s, level: set.level, refused: const Msg('lights.held', 'LIGHTS UP is held: release it first'));
    }
    var fade = fadeS ?? set.fadeS;
    if (fade < config.fadeMinS) fade = config.fadeMinS;
    await _gap();
    if (_held) return LightsResult(scene: s, level: set.level, refused: const Msg('lights.held', 'LIGHTS UP is held: release it first'));
    _last = _now();
    try {
      final sent = await output.apply(s, set.level, fade);
      _scene = s;
      _level = set.level;
      lastFailure = null;
      _changes.add(this);
      return LightsResult(scene: s, level: set.level, sent: {...sent, 'fade_s': fade}, byHand: output.byHand);
    } on LightsFailed catch (e) {
      lastFailure = e.msg;
      _changes.add(this);
      return LightsResult(scene: s, level: set.level, failed: e.msg);
    }
  }

  /// LIGHTS UP: latched, the house to full over about 2 s; never refused.
  Future<LightsResult> lightsUp() async {
    _held = true;
    _last = _now();
    _changes.add(this);
    try {
      final sent = await output.apply(null, 100, config.lightsUpFadeS);
      _scene = null;
      _level = 100;
      lastFailure = null;
      _changes.add(this);
      return LightsResult(scene: null, level: 100, sent: sent, byHand: output.byHand);
    } on LightsFailed catch (e) {
      lastFailure = e.msg;
      _changes.add(this);
      return LightsResult(scene: null, level: 100, failed: e.msg);
    }
  }

  /// LIGHTS UP released: cues are allowed again (nothing is sent: the house stays up until the next cue).
  void release() {
    _held = false;
    _changes.add(this);
  }

  /// The show ends (stop, quit): the `end` scene unless the house is up already. Never dark.
  Future<LightsResult?> endOfShow() async {
    if (_held || _scene == LightsScene.end || (_level ?? -1) >= config.scene(LightsScene.end).level && _scene == null) return null;
    return cue(LightsScene.end);
  }

  /// After a crash: the scene that was on, sent again (its own fade, at least the minimum).
  Future<LightsResult?> reapply(Map<String, Object?> state) async {
    if (state['held'] == true) return lightsUp();
    final s = LightsScene.fromJson(state['scene']);
    return s == null ? null : cue(s);
  }

  Future<void> close() async {
    await output.close();
    await _changes.close();
  }
}

/// The scene a show event sets (the venue's `auto`): a film starts: film (a pre-show's film: pre-show); an
/// intermission begins: intermission (a pre-show's first entry: walk-in, its others: pre-show); a film ends
/// with nothing after it by itself, or a stop: end. Null: nothing changes.
LightsScene? lightsSceneFor(ShowEvent e, List<ShowItem> items) {
  final i = e.item;
  final it = i == null || i < 0 || i >= items.length ? null : items[i];
  final mark = it?.extra['from_template'];
  return switch (e.type) {
    ShowEvent.started => mark is Map ? LightsScene.preShow : LightsScene.film,
    ShowEvent.intermission => mark is Map ? (mark['entry'] == 0 ? LightsScene.walkIn : LightsScene.preShow) : LightsScene.intermission,
    ShowEvent.ended => it != null && it.endAction != EndAction.next ? LightsScene.end : null,
    // 0.57.0 (C): Apply now stops the film only to load it again at its place: the house stays as it is
    ShowEvent.stopped => e.data['why'] == 'apply_now' ? null : LightsScene.end,
    _ => null,
  };
}
