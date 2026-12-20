// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Venue profiles (ADR-0027 point 1; 0.32.0, P11x; the design notes of the player "Version 0.32.0 (P11x)"): one
/// `<id>.venue.json` per hall, version 1 (additions only): the projector, the screen, the hall's sound,
/// the lights and sound outputs (structure only until their engines come), the cue targets, the kit,
/// the house rules, the contacts and when things were measured. Secrets (the PJLink password) are
/// never in the file: they stay in the laptop's protected settings ([VenueSecrets]).
///
/// A show file names its venue (`"venue": "<id>"`); [VenueOverlay] gives the show the venue's hall
/// settings where the show file does not set them (the show file's own keys win: item > venue >
/// laptop defaults), read through when the show loads: the show file is never rewritten.
library;

import 'dart:convert';

import '../cues/cue.dart';
import '../holding/slide_look.dart';
import '../lights/lights_config.dart';
import '../sound/sound_card.dart' show CardOutputConfig;
import '../sound/sound_config.dart';

/// A venue file that cannot be used; [problems] name the field each
/// (`projector.lag_ms: 900 must be a whole number 0..500`).
class VenueFileException implements Exception {
  VenueFileException(this.problems, {this.path});

  final List<String> problems;
  final String? path;

  @override
  String toString() => '${path ?? 'venue file'}: ${problems.join('; ')}';
}

/// How the lights of a hall are run (ADR-0027 point 5): exactly one route. Only the structure in
/// 0.32.0: the engines come in later rounds (`none` and `prompt` need none).
enum LightsVia {
  none('none'),

  /// A banner tells the operator what to do by hand.
  prompt('prompt'),
  oscDesk('osc_desk'),
  sacn('sacn'),
  artnet('artnet'),
  usbDmx('usb_dmx'),
  shelly('shelly'),
  homeAssistant('home_assistant'),
  hue('hue'),

  /// The kit's own route (ADR-0018, when it exists).
  kit('kit');

  const LightsVia(this.json);
  final String json;

  // (0.34.0: `enttec_pro`, the name the ADR's research used, is the same route as `usb_dmx`)
  static LightsVia? fromJson(Object? s) => s == 'enttec_pro' ? usbDmx : values.where((v) => v.json == s).firstOrNull;
}

/// How the hall's sound processor or mixer is driven (ADR-0027 point 6). Structure only in 0.32.0.
enum SoundVia {
  none('none'),

  /// Bitfocus Companion over OSC (covers most devices).
  companion('companion'),
  dolbyCp('dolby_cp'),
  datasat('datasat'),
  usl('usl'),
  qsys('qsys'),
  x32('x32'),
  yamahaRcp('yamaha_rcp');

  const SoundVia(this.json);
  final String json;

  // (0.35.0: the names of ADR-0027's research are the same routes: companion_osc, dolby_cp750,
  // dolby_cp850, qsys_qrc, x32_osc, usl_jsd)
  static SoundVia? fromJson(Object? s) =>
      _aliases[s] ?? values.where((v) => v.json == s).firstOrNull;

  static const _aliases = {
    'companion_osc': SoundVia.companion,
    'dolby_cp750': SoundVia.dolbyCp,
    'dolby_cp850': SoundVia.dolbyCp,
    'qsys_qrc': SoundVia.qsys,
    'x32_osc': SoundVia.x32,
    'usl_jsd': SoundVia.usl,
  };
}

/// What the hall's sound system is (for the technician; nothing is driven by it).
enum PaKind {
  unknown('unknown'),
  analogue('analogue'),
  digitalMixer('digital_mixer'),
  cinemaProcessor('cinema_processor'),

  /// Inclusia's own speaker output (a small room).
  kitSpeaker('kit_speaker');

  const PaKind(this.json);
  final String json;

  static PaKind? fromJson(Object? s) => values.where((v) => v.json == s).firstOrNull;
}

/// One contact of the hall (the technician, the manager).
class VenueContact {
  const VenueContact({this.role = '', this.name = '', this.phone = '', this.email = ''});

  final String role;
  final String name;
  final String phone;
  final String email;

  Map<String, Object?> toJson() => {'role': role, 'name': name, 'phone': phone, 'email': email};

  /// "role; name; phone; email" (the editor's one line per contact).
  String get line => [role, name, phone, email].join('; ');

  static VenueContact parseLine(String line) {
    final p = [for (final x in line.split(';')) x.trim()];
    String at(int i) => i < p.length ? p[i] : '';
    return VenueContact(role: at(0), name: at(1), phone: at(2), email: at(3));
  }
}

/// A venue as its file has it (checked; unknown keys kept in [json]). Never holds a secret.
class Venue {
  Venue._(this.json);

  static const format = 'ecoframes-venue';
  static const version = 1;

  /// The checked file, as JSON (format and version included).
  final Map<String, Object?> json;

  String get id => json['id']! as String;
  String get name => json['name']! as String;
  String get place => (json['place'] as String?) ?? '';
  String get notes => (json['notes'] as String?) ?? '';

  /// The value at `object.key` (null when absent).
  Object? at(String dotted) {
    Object? v = json;
    for (final k in dotted.split('.')) {
      v = v is Map ? v[k] : null;
    }
    return v;
  }

  int? get screen => at('projector.screen') as int?;
  bool? get fullscreen => at('projector.fullscreen') as bool?;
  int? get lagMs => at('projector.lag_ms') as int?;
  Map<String, Object?>? get pjlink => at('projector.pjlink') as Map<String, Object?>?;
  String? get pjlinkHost => at('projector.pjlink.host') as String?;
  String? get kitUrl => at('kit.url') as String?;
  int? get presentationMs => at('kit.presentation_ms') as int?;
  String? get namesVenue => at('kit.names_venue') as String?;

  /// The Inclusia profile this hall expects by name (the pre-show check compares it with the live one).
  String? get hubProfile => at('kit.hub_profile') as String?;
  int? get intermissionMin => at('house.intermission_min') as int?;
  String? get walkInHolding => at('house.walk_in_holding') as String?;
  LightsVia get lights => LightsVia.fromJson(at('lights.via')) ?? LightsVia.none;

  /// 0.44.0 (P12m): the festival's look on the player's slides in this hall (a show's own keys win).
  SlideLook? get slideLook => SlideLook.parse(json['slide_look'], []);

  /// 0.35.0 (P12b): the sound block as the engine reads it.
  SoundConfig get soundConfig => SoundConfig.parse(json['sound'], []);

  /// 0.34.0 (P12a): the lights block as the engines read it.
  LightsConfig get lightsConfig => LightsConfig.parse(json['lights'], []);
  SoundVia get sound => SoundVia.fromJson(at('sound.via')) ?? SoundVia.none;
  PaKind get pa => PaKind.fromJson(at('audio.pa')) ?? PaKind.unknown;

  /// 0.49.0 (P15, item 33): the hall's multichannel sound card and its routes; null = none kept.
  CardOutputConfig? get card => CardOutputConfig.fromJson(at('audio.card'));
  Map<String, Object?> get cueTargets => (json['cue_targets'] as Map<String, Object?>?) ?? const {};

  List<VenueContact> get contacts => [
        for (final c in (json['contacts'] as List?) ?? const [])
          if (c is Map)
            VenueContact(
                role: '${c['role'] ?? ''}', name: '${c['name'] ?? ''}', phone: '${c['phone'] ?? ''}', email: '${c['email'] ?? ''}'),
      ];

  /// When things were measured in this hall (`measured`: `projector_lag`, `presentation`, `lights`,
  /// `sound`, ... -> "YYYY-MM-DD").
  Map<String, String> get measured => {
        for (final e in ((json['measured'] as Map?) ?? const {}).entries)
          if (e.value is String) '${e.key}': e.value as String,
      };

  /// The same venue with [changes] (dotted keys; null removes the key; empty objects are dropped).
  Venue copyWith(Map<String, Object?> changes) {
    final root = _deepCopy(json);
    for (final e in changes.entries) {
      _setAt(root, e.key, e.value);
    }
    return VenueFile.fromJson(_pruned(root));
  }
}

/// Reading, checking and writing venue files.
class VenueFile {
  VenueFile._();

  static final idRe = RegExp(r'^[a-z0-9][a-z0-9_-]{0,39}$');

  /// The file of venue [id] in the library.
  static String fileName(String id) => '$id.venue.json';
  static const suffix = '.venue.json';

  /// The keys that are secrets: never written to a venue file, moved to the laptop's protected
  /// settings on import (dotted path in the file -> the secret's key).
  static const secretPaths = {'projector.pjlink.password': 'pjlink_password'};

  static const _top = [
    'format', 'version', 'id', 'name', 'place', 'notes', 'projector', 'screen', 'audio', 'sound', 'lights', //
    'cue_targets', 'kit', 'house', 'slide_look', 'contacts', 'measured',
  ];

  /// A new venue: [id], [name] and nothing else set.
  static Venue blank({required String id, required String name}) =>
      fromJson({'format': Venue.format, 'version': Venue.version, 'id': id, 'name': name});

  /// An id made from [name] (lowercase Latin letters, digits and -), e.g. "Cine Aegli" -> "cine-aegli".
  static String idFrom(String name) {
    const greek = {
      'α': 'a', 'β': 'v', 'γ': 'g', 'δ': 'd', 'ε': 'e', 'ζ': 'z', 'η': 'i', 'θ': 'th', 'ι': 'i', 'κ': 'k', 'λ': 'l', //
      'μ': 'm', 'ν': 'n', 'ξ': 'x', 'ο': 'o', 'π': 'p', 'ρ': 'r', 'σ': 's', 'ς': 's', 'τ': 't', 'υ': 'y', 'φ': 'f',
      'χ': 'ch', 'ψ': 'ps', 'ω': 'o', 'ά': 'a', 'έ': 'e', 'ή': 'i', 'ί': 'i', 'ό': 'o', 'ύ': 'y', 'ώ': 'o', 'ϊ': 'i',
      'ϋ': 'y', 'ΐ': 'i', 'ΰ': 'y',
    };
    final b = StringBuffer();
    for (final ch in name.toLowerCase().split('')) {
      b.write(greek[ch] ?? ch);
    }
    var s = b.toString().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    if (s.length > 40) s = s.substring(0, 40).replaceAll(RegExp(r'-+$'), '');
    return s.isEmpty ? 'venue' : s;
  }

  /// Parses [text] (a byte-order mark allowed); secrets found in it are returned apart (never kept).
  static ({Venue venue, Map<String, String> secrets}) parse(String text) {
    final Object? root;
    try {
      root = jsonDecode(text.startsWith('﻿') ? text.substring(1) : text);
    } on FormatException catch (e) {
      throw VenueFileException(['not JSON: ${e.message}${e.offset != null ? ' at character ${e.offset}' : ''}']);
    }
    if (root is! Map<String, Object?>) throw VenueFileException(['the file is not a JSON object']);
    final (clean, secrets) = splitSecrets(root);
    return (venue: fromJson(clean), secrets: secrets);
  }

  /// [root] without its secrets, and the secrets (by their key).
  static (Map<String, Object?>, Map<String, String>) splitSecrets(Map<String, Object?> root) {
    final clean = _deepCopy(root);
    final secrets = <String, String>{};
    for (final e in secretPaths.entries) {
      final parts = e.key.split('.');
      Object? m = clean;
      for (final k in parts.take(parts.length - 1)) {
        m = m is Map ? m[k] : null;
      }
      if (m is Map && m.containsKey(parts.last)) {
        final v = m.remove(parts.last);
        if (v is String && v.isNotEmpty) secrets[e.value] = v;
      }
    }
    return (clean, secrets);
  }

  /// Checks [root] (no secrets in it) and makes the venue. Throws [VenueFileException] with every
  /// problem found.
  static Venue fromJson(Map<String, Object?> root) {
    if (root['format'] != Venue.format) {
      throw VenueFileException(['format: must be "${Venue.format}" (is this a venue file?)']);
    }
    final version = root['version'];
    if (version is! int || version < 1) throw VenueFileException(['version: must be a whole number, 1 for this app']);
    if (version > Venue.version) {
      throw VenueFileException(['version: $version was made by a newer Show Player (this one reads 1 to ${Venue.version})']);
    }
    final p = <String>[];
    final id = root['id'];
    if (id is! String || !idRe.hasMatch(id)) {
      p.add('id: ${jsonEncode(id)} must be 1-40 lowercase letters, digits, - or _ (it names the file)');
    }
    final name = root['name'];
    if (name is! String || name.trim().isEmpty || name.length > 80) p.add('name: must be a text of 1..80 characters');
    _text(root, 'place', p, 'place', max: 200);
    _text(root, 'notes', p, 'notes', max: 4000);

    final pr = _object(root, 'projector', p);
    if (pr != null) {
      _int(pr, 'screen', p, 'projector.screen', 0, 32);
      _bool(pr, 'fullscreen', p, 'projector.fullscreen');
      _int(pr, 'lag_ms', p, 'projector.lag_ms', 0, 500);
      for (final k in ['resolution', 'colour_mode', 'aspect', 'input']) {
        _text(pr, k, p, 'projector.$k', max: 40);
      }
      final pj = pr['pjlink'];
      if (pj != null) {
        if (pj is! Map<String, Object?>) {
          p.add('projector.pjlink: must be an object or null');
        } else {
          final host = pj['host'];
          if (host is! String || !_hostRe.hasMatch(host)) {
            p.add('projector.pjlink.host: ${jsonEncode(host)} must be an IP address or a name, without spaces or a port');
          }
          _int(pj, 'port', p, 'projector.pjlink.port', 1, 65535);
          _bool(pj, 'power_on_at_arm', p, 'projector.pjlink.power_on_at_arm');
          _int(pj, 'timeout_ms', p, 'projector.pjlink.timeout_ms', 500, 30000);
          _int(pj, 'poll_s', p, 'projector.pjlink.poll_s', 2, 300);
        }
      }
    }
    final sc = _object(root, 'screen', p);
    if (sc != null) {
      for (final k in ['ratio', 'masking', 'scope_mode']) {
        _text(sc, k, p, 'screen.$k', max: 80);
      }
    }
    final au = _object(root, 'audio', p);
    if (au != null) {
      if (au['pa'] != null && PaKind.fromJson(au['pa']) == null) {
        p.add('audio.pa: ${jsonEncode(au['pa'])} is not one of ${PaKind.values.map((v) => v.json).join(', ')}');
      }
      final g = au['output_gain_db'];
      if (g != null && (g is! num || g < -60 || g > 20)) p.add('audio.output_gain_db: ${jsonEncode(g)} must be a number -60..20');
      _text(au, 'reference', p, 'audio.reference', max: 400);
      // 0.49.0 (P15, item 33): the hall's multichannel sound card and its routes (as the show file's audio.card)
      CardOutputConfig.fromJson(au[CardOutputConfig.key], p);
    }
    final so = _object(root, 'sound', p);
    if (so != null && so['via'] != null && SoundVia.fromJson(so['via']) == null) {
      p.add('sound.via: ${jsonEncode(so['via'])} is not one of ${SoundVia.values.map((v) => v.json).join(', ')}');
    }
    // 0.35.0 (P12b): the processor's settings, the reference and the ceiling.
    if (so != null) SoundConfig.parse(so, p);
    final li = _object(root, 'lights', p);
    if (li != null) {
      if (li['via'] != null && LightsVia.fromJson(li['via']) == null) {
        p.add('lights.via: ${jsonEncode(li['via'])} is not one of ${LightsVia.values.map((v) => v.json).join(', ')}');
      }
      // 0.34.0 (P12a): the route's settings, the scenes, the confirmations.
      LightsConfig.parse(li, p);
    }
    CueRules.targets(root['cue_targets'], p);
    final kit = _object(root, 'kit', p);
    if (kit != null) {
      final u = kit['url'];
      if (u != null) {
        final uri = u is String ? Uri.tryParse(u) : null;
        if (uri == null || uri.scheme != 'http' || uri.host.isEmpty) {
          p.add('kit.url: ${jsonEncode(u)} must be an http:// address such as http://192.168.4.1');
        }
      }
      _int(kit, 'presentation_ms', p, 'kit.presentation_ms', 0, 2000);
      _text(kit, 'names_venue', p, 'kit.names_venue', max: 64);
      _text(kit, 'hub_profile', p, 'kit.hub_profile', max: 64);
    }
    final house = _object(root, 'house', p);
    if (house != null) {
      _int(house, 'intermission_min', p, 'house.intermission_min', 1, 120);
      _text(house, 'walk_in_holding', p, 'house.walk_in_holding', max: 400);
    }
    // 0.44.0 (P12m): the festival's look on the player's slides.
    SlideLook.parse(root['slide_look'], p);
    final contacts = root['contacts'];
    if (contacts != null) {
      if (contacts is! List) {
        p.add('contacts: must be a list of {"role", "name", "phone", "email"}');
      } else {
        for (var i = 0; i < contacts.length; i++) {
          final c = contacts[i];
          if (c is! Map<String, Object?>) {
            p.add('contacts[$i]: must be an object {"role", "name", "phone", "email"}');
            continue;
          }
          for (final k in ['role', 'name', 'phone', 'email']) {
            _text(c, k, p, 'contacts[$i].$k', max: 120);
          }
        }
      }
    }
    final measured = _object(root, 'measured', p);
    if (measured != null) {
      for (final e in measured.entries) {
        if (e.value is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(e.value as String)) {
          p.add('measured.${e.key}: ${jsonEncode(e.value)} must be a date "YYYY-MM-DD"');
        }
      }
    }
    if (p.isNotEmpty) throw VenueFileException(p);
    return Venue._(_deepCopy(root));
  }

  /// The file's text: two-space indents, the documented keys first in their order, unknown keys
  /// kept after them, a newline at the end. Never a secret.
  static String encode(Venue v) {
    final (clean, _) = splitSecrets(v.json);
    final out = <String, Object?>{
      for (final k in _top)
        if (clean.containsKey(k)) k: clean[k],
      for (final e in clean.entries)
        if (!_top.contains(e.key)) e.key: e.value,
    };
    return '${const JsonEncoder.withIndent('  ').convert(out)}\n';
  }

  static final _hostRe = RegExp(r'^[A-Za-z0-9.:\[\]_-]{1,253}$');

  static Map<String, Object?>? _object(Map<String, Object?> m, String key, List<String> p) {
    final v = m[key];
    if (v == null) return null;
    if (v is! Map<String, Object?>) {
      p.add('$key: must be an object');
      return null;
    }
    return v;
  }

  static void _text(Map<String, Object?> m, String key, List<String> p, String at, {required int max}) {
    final v = m[key];
    if (v != null && (v is! String || v.length > max)) p.add('$at: must be a text of at most $max characters');
  }

  static void _int(Map<String, Object?> m, String key, List<String> p, String at, int min, int max) {
    final v = m[key];
    if (v != null && (v is! int || v < min || v > max)) p.add('$at: ${jsonEncode(v)} must be a whole number $min..$max');
  }

  static void _bool(Map<String, Object?> m, String key, List<String> p, String at) {
    final v = m[key];
    if (v != null && v is! bool) p.add('$at: ${jsonEncode(v)} must be true or false');
  }
}

/// What a venue gave a show (the show file's settings it filled), for the Settings and the checks.
class ShowVenue {
  const ShowVenue({required this.id, this.venue, this.fromVenue = const []});

  /// The id the show file names.
  final String id;

  /// The venue from the library; null = this laptop has no venue [id] (the show file's own settings).
  final Venue? venue;

  /// The show file's settings the venue filled (`sync.projector_lag_ms`, `kit.url`, ...).
  final List<String> fromVenue;

  bool get found => venue != null;
  String get name => venue?.name ?? id;

  @override
  bool operator ==(Object other) =>
      other is ShowVenue && other.id == id && other.venue?.json.toString() == venue?.json.toString();

  @override
  int get hashCode => Object.hash(id, venue?.json.toString());
}

/// The precedence item > venue > laptop defaults (ADR-0027 point 1) on a show file's JSON: the venue
/// fills each hall setting the show file does not set. "Not set" = absent, null, or the value a new
/// show file is written with (every show file the app writes has the keys: `sync.presentation_ms: 0`
/// means "not chosen"); a show file's own value wins, so today's show files keep working. Nothing is
/// written back.
class VenueOverlay {
  VenueOverlay._();

  /// The show-file settings a venue can fill: the show file's key -> the venue's.
  static final map = {
    'projector.screen': 'projector.screen',
    'projector.fullscreen': 'projector.fullscreen',
    'sync.projector_lag_ms': 'projector.lag_ms',
    'projector.pjlink': 'projector.pjlink',
    'kit.url': 'kit.url',
    'sync.presentation_ms': 'kit.presentation_ms',
    'names.venue': 'kit.names_venue',
    'holding_picture': 'house.walk_in_holding',
    // 0.49.0 (P15, item 33): the hall's multichannel sound card (by its id and name) and its routes
    'audio.card': 'audio.card',
    // 0.44.0 (P12m): the slides' look, key by key (the show's own keys win)
    for (final k in SlideLook.keys) 'slide_look.$k': 'slide_look.$k',
  };

  /// The settings holding a path (relative ones are under the venue library's folder).
  static final _pathKeys = {'holding_picture', for (final k in SlideLook.pathKeys) 'slide_look.$k'};

  /// A new show file's values (ShowFile.encode(const Show())): what counts as "not set".
  static const _defaults = <String, Object?>{
    'projector.fullscreen': true,
    'sync.projector_lag_ms': 0,
    'sync.presentation_ms': 0,
    'names.venue': '',
  };

  /// [root] (a show file's JSON) with [venue]'s settings where the show does not set them; the cue
  /// targets merged (the show's win by name). [pjlinkPassword]: the venue's secret, given to a PJLink
  /// that came from the venue. [venueDir]: relative paths of the venue (the walk-in holding picture)
  /// are under it. Returns the new root and the show settings the venue filled.
  static (Map<String, Object?>, List<String>) apply(Map<String, Object?> root, Venue venue,
      {String? pjlinkPassword, String? venueDir}) {
    final out = _deepCopy(root);
    final filled = <String>[];
    for (final e in map.entries) {
      final v = venue.at(e.value);
      if (v == null) continue;
      if (_isSet(out, e.key)) continue;
      // (a show's slide_look that is not an object stays for the loader to name)
      if (e.key.startsWith('slide_look.') && out['slide_look'] != null && out['slide_look'] is! Map<String, Object?>) continue;
      if (jsonEncode(_valueAt(out, e.key) ?? _defaults[e.key]) == jsonEncode(v)) continue; // the same value: nothing to fill
      Object? value = _copy(v);
      if (e.key == 'projector.pjlink' && value is Map<String, Object?> && pjlinkPassword != null) {
        value['password'] = pjlinkPassword;
      }
      if (_pathKeys.contains(e.key) && value is String && venueDir != null && !_isAbsolute(value)) {
        value = '$venueDir/$value';
      }
      _setAt(out, e.key, value);
      filled.add(e.key);
    }
    final targets = venue.cueTargets;
    if (targets.isNotEmpty) {
      final own = out['cue_targets'];
      final merged = <String, Object?>{..._deepCopy(targets), if (own is Map<String, Object?>) ...own};
      final added = targets.keys.where((k) => own is! Map || !own.containsKey(k)).toList();
      if (added.isNotEmpty) {
        out['cue_targets'] = merged;
        filled.add('cue_targets');
      }
    }
    return (out, filled);
  }

  static Object? _valueAt(Map<String, Object?> root, String dotted) {
    Object? v = root;
    for (final k in dotted.split('.')) {
      v = v is Map ? v[k] : null;
    }
    return v;
  }

  static bool _isSet(Map<String, Object?> root, String dotted) {
    Object? v = root;
    for (final k in dotted.split('.')) {
      v = v is Map ? v[k] : null;
    }
    if (v == null) return false;
    final d = _defaults[dotted];
    return d == null || v != d;
  }

  static bool _isAbsolute(String p) => p.startsWith('/') || p.startsWith(r'\') || RegExp(r'^[A-Za-z]:[\\/]').hasMatch(p);
}

/// One difference between two venue files (the import's diff): its dotted key, the value in the
/// library and in the file (JSON text; null = absent).
class VenueChange {
  const VenueChange(this.path, this.before, this.after);

  final String path;
  final String? before;
  final String? after;

  bool get added => before == null;
  bool get removed => after == null;

  @override
  String toString() => '$path: ${before ?? '(none)'} -> ${after ?? '(none)'}';
}

/// What differs between [a] (the library's) and [b] (the file's), key by key, in a stable order;
/// `format` and `version` left out.
List<VenueChange> diffVenues(Map<String, Object?> a, Map<String, Object?> b) {
  final fa = _flatten(a), fb = _flatten(b);
  final keys = {...fa.keys, ...fb.keys}.toList()..sort();
  return [
    for (final k in keys)
      if (k != 'format' && k != 'version' && fa[k] != fb[k]) VenueChange(k, fa[k], fb[k]),
  ];
}

Map<String, String> _flatten(Map<String, Object?> m, [String prefix = '']) {
  final out = <String, String>{};
  for (final e in m.entries) {
    final k = prefix.isEmpty ? e.key : '$prefix.${e.key}';
    final v = e.value;
    if (v is Map<String, Object?> && v.isNotEmpty) {
      out.addAll(_flatten(v, k));
    } else if (v != null) {
      out[k] = jsonEncode(v);
    }
  }
  return out;
}

Map<String, Object?> _deepCopy(Map<String, Object?> m) => _copy(m) as Map<String, Object?>;

Object? _copy(Object? v) => switch (v) {
      Map() => <String, Object?>{for (final e in v.entries) '${e.key}': _copy(e.value)},
      List() => <Object?>[for (final x in v) _copy(x)],
      _ => v,
    };

void _setAt(Map<String, Object?> root, String dotted, Object? value) {
  final parts = dotted.split('.');
  var m = root;
  for (final k in parts.take(parts.length - 1)) {
    final next = m[k];
    if (next is Map<String, Object?>) {
      m = next;
    } else {
      if (value == null) return;
      final created = <String, Object?>{};
      m[k] = created;
      m = created;
    }
  }
  if (value == null || (value is String && value.isEmpty)) {
    m.remove(parts.last);
  } else {
    m[parts.last] = value;
  }
}

/// [m] without empty objects (an editor that cleared every field of a part).
Map<String, Object?> _pruned(Map<String, Object?> m) {
  final out = <String, Object?>{};
  for (final e in m.entries) {
    final v = e.value is Map<String, Object?> ? _pruned(e.value as Map<String, Object?>) : e.value;
    if (v is Map && v.isEmpty) continue;
    out[e.key] = v;
  }
  return out;
}
