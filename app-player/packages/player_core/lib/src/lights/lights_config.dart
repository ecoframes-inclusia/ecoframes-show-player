// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The hall's lights (ADR-0027 point 5; 0.34.0, P12a; the design notes of the player "Version 0.34.0 (P12a)"): the
/// venue's `lights` block, one route (`via`) and its settings, the named scenes with their levels and fades,
/// the technician's confirmations. Checked by the venue file's rules; additions only.
///
/// Safety (ADR-0018 v2, shared): only house channels or lamps (never exit, emergency, step or aisle
/// lighting: the technician confirms them, `house_confirmed`), fades of at least [LightsConfig.fadeMinFloor]
/// seconds, LIGHTS UP wins, never a step, never end a show dark.
library;

import 'dart:convert';

import '../venue/venue.dart' show LightsVia;

/// The named scenes, in the show's order.
enum LightsScene {
  walkIn('walk_in', 100, 5),
  preShow('pre_show', 40, 8),
  film('film', 0, 8),
  credits('credits', 30, 10),
  intermission('intermission', 60, 5),
  end('end', 100, 5);

  const LightsScene(this.json, this.defaultLevel, this.defaultFadeS);
  final String json;
  final int defaultLevel;
  final int defaultFadeS;

  static LightsScene? fromJson(Object? s) => values.where((v) => v.json == s).firstOrNull;
}

/// One scene's level (0..100 % of the house channels) and fade (s).
class SceneSetting {
  const SceneSetting(this.level, this.fadeS);

  final int level;
  final double fadeS;
}

enum DmxCurve {
  linear('linear'),

  /// Square law: the level as the eye sees it (40 % sends 16 %).
  square('square');

  const DmxCurve(this.json);
  final String json;

  static DmxCurve? fromJson(Object? s) => values.where((v) => v.json == s).firstOrNull;
}

/// A DMX channel of the house lights (8 bits, or 16 bits on [address] and the next one).
class DmxChannel {
  const DmxChannel({required this.address, this.bits = 8, this.curve = DmxCurve.linear, this.name = ''});

  final int address;
  final int bits;
  final DmxCurve curve;
  final String name;

  Map<String, Object?> toJson() =>
      {'address': address, if (bits != 8) 'bits': bits, if (curve != DmxCurve.linear) 'curve': curve.json, if (name.isNotEmpty) 'name': name};
}

/// The desks the OSC route knows: one message per scene (the operator fills the cue numbers).
enum OscDesk {
  eos('eos'),
  chamsys('chamsys'),
  ma3('ma3'),
  custom('custom');

  const OscDesk(this.json);
  final String json;

  static OscDesk? fromJson(Object? s) => values.where((v) => v.json == s).firstOrNull;

  /// The message for cue [n] on this desk (ETC Eos: fire cue n of list 1; ChamSys: go playback n;
  /// grandMA3: a command line).
  ({String path, List<Object> args}) messageFor(int n) => switch (this) {
        OscDesk.eos => (path: '/eos/cue/1/$n/fire', args: const []),
        OscDesk.chamsys => (path: '/pb/$n/go', args: const []),
        OscDesk.ma3 => (path: '/cmd', args: ['Go+ Sequence 1 Cue $n']),
        OscDesk.custom => (path: '/lights/$n', args: const []),
      };
}

/// The venue's `lights` block as the engines read it.
class LightsConfig {
  const LightsConfig({
    this.via = LightsVia.none,
    this.fadeMinS = 3,
    this.lightsUpFadeS = 2,
    this.auto = true,
    this.scenes = const {},
    this.channels = const [],
    this.universe = 1,
    this.priority = 150,
    this.host,
    this.port,
    this.rehearsalHost = '127.0.0.1',
    this.serial,
    this.oscAddress,
    this.oscPort = 8000,
    this.oscDesk = OscDesk.eos,
    this.oscScenes = const {},
    this.shellyGen = 2,
    this.shellyDevices = const [],
    this.haUrl,
    this.haEntities = const [],
    this.hueBridge,
    this.hueLights = const [],
    this.hueScheme = 'https',
    this.houseConfirmed,
    this.cableConfirmed,
    this.cableBehaviour = '',
    this.json = const {},
  });

  static const fadeMinFloor = 3;

  final LightsVia via;

  /// The shortest fade a cue may have (3..60 s; never below 3).
  final double fadeMinS;

  /// LIGHTS UP's fade (1..10 s, about 2).
  final double lightsUpFadeS;

  /// The show's events fire the scenes (a film starts: film; an intermission: intermission; ...).
  final bool auto;
  final Map<LightsScene, SceneSetting> scenes;

  // DMX (sacn, artnet, enttec_pro)
  final List<DmxChannel> channels;
  final int universe;

  /// sACN priority: above the desk's (100 by default), so the desk takes over 2.5 s after the laptop stops.
  final int priority;

  /// Unicast to this node; null = sACN multicast / Art-Net broadcast.
  final String? host;
  final int? port;

  /// Where a rehearsal sends (DMX and OSC): never the hall.
  final String rehearsalHost;

  /// enttec_pro: the serial port (COM3).
  final String? serial;

  // osc_desk
  final String? oscAddress;
  final int oscPort;
  final OscDesk oscDesk;

  /// Per scene: the desk's cue number, or an OSC message of its own.
  final Map<LightsScene, ({String path, List<Object> args})> oscScenes;

  // HTTP lamps
  final int shellyGen;
  final List<({String host, int id})> shellyDevices;
  final String? haUrl;
  final List<String> haEntities;
  final String? hueBridge;
  final List<String> hueLights;
  final String hueScheme;

  /// When the venue's technician confirmed: only house lighting is patched / paired (never exit,
  /// emergency, step or aisle lighting); what the node does when the cable is pulled.
  final String? houseConfirmed;
  final String? cableConfirmed;
  final String cableBehaviour;
  final Map<String, Object?> json;

  SceneSetting scene(LightsScene s) {
    final x = scenes[s] ?? SceneSetting(s.defaultLevel, s.defaultFadeS.toDouble());
    return SceneSetting(x.level, x.fadeS < fadeMinS ? fadeMinS : x.fadeS);
  }

  bool get isDmx => via == LightsVia.sacn || via == LightsVia.artnet || via == LightsVia.usbDmx;

  /// The secrets the routes need ([VenueSecrets] keys): Home Assistant's token, the Hue key.
  static const tokenKey = 'lights_token';
  static const hueKeyKey = 'hue_key';

  /// Reads [v] (the venue's `lights`), adding problems to [p] by field (`lights.channels[0].address: ...`).
  static LightsConfig parse(Object? v, List<String> p) {
    if (v == null) return const LightsConfig();
    if (v is! Map<String, Object?>) {
      p.add('lights: must be an object');
      return const LightsConfig();
    }
    num? n(String k, num min, num max, {Map<String, Object?>? m, String? at}) {
      final x = (m ?? v)[k];
      if (x == null) return null;
      if (x is! num || x < min || x > max) {
        String f(num v) => v == v.roundToDouble() ? '${v.round()}' : '$v';
        p.add('${at ?? 'lights.$k'}: ${jsonEncode(x)} must be a number ${f(min)}..${f(max)}');
        return null;
      }
      return x;
    }

    String? str(String k, {Map<String, Object?>? m, String? at}) {
      final x = (m ?? v)[k];
      if (x == null) return null;
      if (x is! String || x.trim().isEmpty) {
        p.add('${at ?? 'lights.$k'}: must be a text');
        return null;
      }
      return x;
    }

    final via = LightsVia.fromJson(v['via']) ?? LightsVia.none;
    final fadeMin = (n('fade_min_s', fadeMinFloor, 60) ?? fadeMinFloor).toDouble();
    final upFade = (n('lights_up_fade_s', 1, 10) ?? 2).toDouble();
    final auto = v['auto'] != false;
    final scenes = <LightsScene, SceneSetting>{};
    final sc = v['scenes'];
    if (sc != null) {
      if (sc is! Map) {
        p.add('lights.scenes: must be an object {"walk_in": {"level", "fade_s"}, ...}');
      } else {
        for (final e in sc.entries) {
          final s = LightsScene.fromJson(e.key);
          final at = 'lights.scenes.${e.key}';
          if (s == null) {
            p.add('$at: not one of ${LightsScene.values.map((x) => x.json).join(', ')}');
            continue;
          }
          final m = e.value;
          if (m is! Map<String, Object?>) {
            p.add('$at: must be an object {"level", "fade_s"}');
            continue;
          }
          final level = n('level', 0, 100, m: m, at: '$at.level');
          final fade = n('fade_s', fadeMin, 60, m: m, at: '$at.fade_s');
          scenes[s] = SceneSetting((level ?? s.defaultLevel).round(), (fade ?? s.defaultFadeS.clamp(fadeMin, 60)).toDouble());
        }
      }
    }
    final channels = <DmxChannel>[];
    final ch = v['channels'];
    if (ch != null) {
      if (ch is! List) {
        p.add('lights.channels: must be a list of {"address", "bits", "curve"}');
      } else {
        final used = <int>{};
        for (var i = 0; i < ch.length; i++) {
          final c = ch[i];
          final at = 'lights.channels[$i]';
          if (c is! Map<String, Object?>) {
            p.add('$at: must be an object {"address", "bits", "curve"}');
            continue;
          }
          final bits = c['bits'] ?? 8;
          if (bits != 8 && bits != 16) p.add('$at.bits: ${jsonEncode(bits)} must be 8 or 16');
          final a = n('address', 1, bits == 16 ? 511 : 512, m: c, at: '$at.address');
          if (c['address'] == null) p.add('$at.address: missing (1..512)');
          final curve = c['curve'] == null ? DmxCurve.linear : DmxCurve.fromJson(c['curve']);
          if (curve == null) p.add('$at.curve: ${jsonEncode(c['curve'])} is not one of linear, square');
          if (a != null) {
            final addrs = bits == 16 ? [a.toInt(), a.toInt() + 1] : [a.toInt()];
            for (final x in addrs) {
              if (!used.add(x)) p.add('$at.address: channel $x is used twice');
            }
            channels.add(DmxChannel(address: a.toInt(), bits: bits == 16 ? 16 : 8, curve: curve ?? DmxCurve.linear, name: '${c['name'] ?? ''}'));
          }
        }
      }
    }
    final universe = n('universe', via == LightsVia.artnet ? 0 : 1, via == LightsVia.artnet ? 32767 : 63999) ?? 1;
    final priority = n('priority', 1, 200) ?? 150;
    final host = str('host');
    final port = n('port', 1, 65535);
    final reh = str('rehearsal_host') ?? '127.0.0.1';
    final serial = str('serial');
    // osc_desk
    String? oscAddress;
    var oscPort = 8000;
    var desk = OscDesk.eos;
    final oscScenes = <LightsScene, ({String path, List<Object> args})>{};
    final osc = v['osc'];
    if (osc != null) {
      if (osc is! Map<String, Object?>) {
        p.add('lights.osc: must be an object {"address", "port", "desk", "scenes"}');
      } else {
        oscAddress = str('address', m: osc, at: 'lights.osc.address');
        oscPort = (n('port', 1, 65535, m: osc, at: 'lights.osc.port') ?? 8000).toInt();
        desk = OscDesk.fromJson(osc['desk'] ?? 'eos') ?? OscDesk.eos;
        if (osc['desk'] != null && OscDesk.fromJson(osc['desk']) == null) p.add('lights.osc.desk: not one of eos, chamsys, ma3, custom');
        final ss = osc['scenes'];
        if (ss is Map) {
          for (final e in ss.entries) {
            final s = LightsScene.fromJson(e.key);
            if (s == null) {
              p.add('lights.osc.scenes.${e.key}: not a scene');
              continue;
            }
            final x = e.value;
            if (x is int && x >= 1) {
              oscScenes[s] = desk.messageFor(x);
            } else if (x is Map && x['path'] is String && (x['path'] as String).startsWith('/')) {
              oscScenes[s] = (path: x['path'] as String, args: [for (final a in (x['args'] as List?) ?? const []) if (a is String || a is num) a as Object]);
            } else {
              p.add('lights.osc.scenes.${e.key}: a cue number (1, 2, ...) or {"path": "/...", "args": [...]}');
            }
          }
        }
      }
    }
    // HTTP lamps
    var gen = 2;
    final shelly = <({String host, int id})>[];
    final sh = v['shelly'];
    if (sh is Map<String, Object?>) {
      gen = sh['gen'] == 1 ? 1 : 2;
      final ds = sh['devices'];
      if (ds is List) {
        for (var i = 0; i < ds.length; i++) {
          final d = ds[i];
          if (d is Map && d['host'] is String) {
            shelly.add((host: d['host'] as String, id: d['id'] is int ? d['id'] as int : 0));
          } else {
            p.add('lights.shelly.devices[$i]: must be {"host", "id"}');
          }
        }
      }
    } else if (sh != null) {
      p.add('lights.shelly: must be an object {"gen", "devices"}');
    }
    String? haUrl;
    final ents = <String>[];
    final ha = v['home_assistant'];
    if (ha is Map<String, Object?>) {
      haUrl = str('url', m: ha, at: 'lights.home_assistant.url');
      if (haUrl != null && Uri.tryParse(haUrl)?.hasScheme != true) p.add('lights.home_assistant.url: must be an address such as http://homeassistant.local:8123');
      for (final x in (ha['entities'] as List?) ?? const []) {
        if (x is String && x.startsWith('light.')) {
          ents.add(x);
        } else {
          p.add('lights.home_assistant.entities: ${jsonEncode(x)} must be a light entity (light.house)');
        }
      }
    } else if (ha != null) {
      p.add('lights.home_assistant: must be an object {"url", "entities"}');
    }
    String? bridge;
    final hl = <String>[];
    var scheme = 'https';
    final hue = v['hue'];
    if (hue is Map<String, Object?>) {
      bridge = str('bridge', m: hue, at: 'lights.hue.bridge');
      scheme = hue['scheme'] == 'http' ? 'http' : 'https';
      for (final x in (hue['lights'] as List?) ?? const []) {
        if (x is String && x.isNotEmpty) hl.add(x);
      }
    } else if (hue != null) {
      p.add('lights.hue: must be an object {"bridge", "lights"}');
    }
    String? date(String k) {
      final x = v[k];
      if (x == null) return null;
      if (x is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(x)) {
        p.add('lights.$k: ${jsonEncode(x)} must be a date "YYYY-MM-DD"');
        return null;
      }
      return x;
    }

    return LightsConfig(
      via: via,
      fadeMinS: fadeMin,
      lightsUpFadeS: upFade,
      auto: auto,
      scenes: scenes,
      channels: channels,
      universe: universe.toInt(),
      priority: priority.toInt(),
      host: host,
      port: port?.toInt(),
      rehearsalHost: reh,
      serial: serial,
      oscAddress: oscAddress,
      oscPort: oscPort,
      oscDesk: desk,
      oscScenes: oscScenes,
      shellyGen: gen,
      shellyDevices: shelly,
      haUrl: haUrl,
      haEntities: ents,
      hueBridge: bridge,
      hueLights: hl,
      hueScheme: scheme,
      houseConfirmed: date('house_confirmed'),
      cableConfirmed: date('cable_confirmed'),
      cableBehaviour: '${v['cable_behaviour'] ?? ''}',
      json: v,
    );
  }

  /// What the route still lacks to send (the test page and the check say it); empty = ready.
  List<String> get missing => switch (via) {
        LightsVia.none || LightsVia.prompt => const [],
        LightsVia.oscDesk => [if (oscAddress == null) 'lights.osc.address', if (oscScenes.isEmpty) 'lights.osc.scenes'],
        LightsVia.sacn || LightsVia.artnet => [if (channels.isEmpty) 'lights.channels'],
        LightsVia.usbDmx => [if (channels.isEmpty) 'lights.channels', if (serial == null) 'lights.serial'],
        LightsVia.shelly => [if (shellyDevices.isEmpty) 'lights.shelly.devices'],
        LightsVia.homeAssistant => [if (haUrl == null) 'lights.home_assistant.url', if (haEntities.isEmpty) 'lights.home_assistant.entities'],
        LightsVia.hue => [if (hueBridge == null) 'lights.hue.bridge', if (hueLights.isEmpty) 'lights.hue.lights'],
        LightsVia.kit => const [],
      };
}

// ---- DMX frames ------------------------------------------------------------------------------------

/// The 512 slots for [channels] at [levelPct] (0..100, fractions allowed while fading): 8-bit or 16-bit
/// (coarse, fine), the curve applied.
List<int> dmxSlots(List<DmxChannel> channels, double levelPct) {
  final out = List<int>.filled(512, 0);
  final x = (levelPct.clamp(0, 100)) / 100;
  for (final c in channels) {
    final v = c.curve == DmxCurve.square ? x * x : x;
    if (c.bits == 16) {
      final w = (v * 65535).round();
      out[c.address - 1] = w >> 8;
      out[c.address] = w & 0xFF;
    } else {
      out[c.address - 1] = (v * 255).round();
    }
  }
  return out;
}

/// An Art-Net 4 ArtDmx packet for [universe] (15-bit port address) with sequence [seq].
List<int> artDmx(int universe, int seq, List<int> slots) {
  final len = slots.length + (slots.length.isOdd ? 1 : 0);
  return [
    ...ascii.encode('Art-Net'), 0, //
    0x00, 0x50, // OpDmx, little endian
    0, 14, // protocol 14
    seq & 0xFF, 0, // sequence, physical
    universe & 0xFF, (universe >> 8) & 0x7F, // SubUni, Net
    (len >> 8) & 0xFF, len & 0xFF,
    ...slots,
    if (slots.length.isOdd) 0,
  ];
}

/// An E1.31 (sACN) data packet for [universe] with [priority] from [cid] (16 bytes) named [source].
List<int> sacnPacket(int universe, int seq, int priority, List<int> cid, String source, List<int> slots, {bool terminate = false}) {
  final values = [0, ...slots]; // start code 0
  final dmpLen = 10 + values.length;
  final framingLen = 77 + dmpLen;
  final rootLen = 22 + framingLen;
  int fl(int len) => 0x7000 | len;
  final name = List<int>.filled(64, 0);
  final nb = utf8.encode(source);
  for (var i = 0; i < nb.length && i < 63; i++) {
    name[i] = nb[i];
  }
  return [
    0x00, 0x10, 0x00, 0x00, // preamble, postamble
    ...ascii.encode('ASC-E1.17'), 0, 0, 0, // ACN packet identifier
    fl(rootLen) >> 8, fl(rootLen) & 0xFF, 0, 0, 0, 4, // root vector: E1.31 data
    ...cid,
    fl(framingLen) >> 8, fl(framingLen) & 0xFF, 0, 0, 0, 2, // framing vector: data packet
    ...name,
    priority & 0xFF,
    0, 0, // sync address
    seq & 0xFF,
    terminate ? 0x40 : 0, // options: stream terminated
    (universe >> 8) & 0xFF, universe & 0xFF,
    fl(dmpLen) >> 8, fl(dmpLen) & 0xFF, 0x02, 0xA1, 0x00, 0x00, 0x00, 0x01, // DMP
    (values.length >> 8) & 0xFF, values.length & 0xFF,
    ...values,
  ];
}

/// sACN's multicast group for [universe].
String sacnMulticast(int universe) => '239.255.${(universe >> 8) & 0xFF}.${universe & 0xFF}';

/// An ENTTEC DMX USB Pro "Output Only Send DMX Packet" (label 6): start code 0 and the slots.
List<int> enttecPacket(List<int> slots) {
  final len = slots.length + 1;
  return [0x7E, 6, len & 0xFF, (len >> 8) & 0xFF, 0, ...slots, 0xE7];
}
