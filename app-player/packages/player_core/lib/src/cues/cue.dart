// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Cues in the show file (P4, the design notes of the player "Cues"): per item, at its start, at its end and at
/// offsets, an OSC message to a target of the show file or a prompt for the operator. The show file
/// grows by addition only: `cue_targets` at the top, `cues` per item; a cue of a kind this player does
/// not know (a later lights adapter's) is kept in the file and not fired.
library;

import 'dart:convert';

/// Where a cue sits in its item's run.
enum CueAnchor {
  /// `start` / `start+S`: S seconds of film after the item started playing (from its in point).
  start,

  /// `end` / `end-S`: S seconds of film before its end (its out point, else the film's end); `end`
  /// itself fires when the film ends or is stopped after it started.
  end,

  /// `start-S`: S seconds of wall-clock time before the item's timed start (`start_at`), e.g. "Doors
  /// close" 5 minutes before 21:00. Only for items with a start time.
  beforeStart,
}

class CueAt {
  const CueAt(this.anchor, this.offsetS, this.text);

  final CueAnchor anchor;

  /// Seconds, 0 or more.
  final double offsetS;

  /// As written in the show file (`start+1:30`).
  final String text;

  /// True for `start` and `end` exactly (the run's own moments, not a position).
  bool get atMoment => offsetS == 0 && anchor != CueAnchor.beforeStart;

  static final _re = RegExp(r'^(start|end)\s*(?:([+-])\s*(.+))?$');
  static final _time = RegExp(r'^(?:(?:(\d+):)?(\d{1,2}):)?(\d+(?:\.\d+)?)$');

  /// Parses `start`, `end`, `start+S`, `end-S`, `start-S` (S: `90`, `90.5`, `1:30`, `1:02:03`);
  /// null when [s] is none of them.
  static CueAt? tryParse(String s) {
    final m = _re.firstMatch(s.trim());
    if (m == null) return null;
    final base = m[1]!;
    final sign = m[2];
    var off = 0.0;
    if (sign != null) {
      final t = _seconds(m[3]!.trim());
      if (t == null) return null;
      off = t;
    }
    if (base == 'end' && sign == '+') return null; // after the end: the next item's start
    final anchor = base == 'end' ? CueAnchor.end : (sign == '-' && off > 0 ? CueAnchor.beforeStart : CueAnchor.start);
    return CueAt(anchor, off, s.trim());
  }

  static double? _seconds(String text) {
    final m = _time.firstMatch(text);
    if (m == null) return null;
    final h = int.parse(m[1] ?? '0'), mi = int.parse(m[2] ?? '0');
    final s = double.parse(m[3]!);
    if (m[2] != null && s >= 60) return null;
    if (m[1] != null && mi >= 60) return null;
    return ((h * 3600 + mi * 60 + s) * 1000).round() / 1000;
  }
}

/// An OSC 1.0 message to a target of the show file (`cue_targets`).
class OscAction {
  const OscAction({required this.target, required this.path, this.args = const []});

  /// The name of a target in `cue_targets`.
  final String target;

  /// The OSC address pattern, e.g. `/house/lights/down`.
  final String path;

  /// int (32-bit), double, string or bool (sent as int 1 / 0: OSC 1.0 has no booleans).
  final List<Object> args;
}

/// Where OSC messages go (`cue_targets.<name>`): an IPv4 address or a host name, and a UDP port.
class CueTarget {
  const CueTarget({required this.address, required this.port, this.extra = const {}});

  final String address;
  final int port;
  final Map<String, Object?> extra;
}

class Cue {
  const Cue({required this.at, this.osc, this.prompt, this.label, this.lights, required this.json});

  final CueAt at;
  final OscAction? osc;

  /// A reminder for the operator ("House lights down"), acknowledged with D.
  final String? prompt;

  /// A name for the log and the screen; else the prompt or the OSC path.
  final String? label;

  /// 0.34.0 (P12a): a lights scene of the venue (`walk_in`, `pre_show`, `film`, `credits`,
  /// `intermission`, `end`), sent through the venue's lights route.
  final String? lights;

  /// The cue as the show file has it (written back unchanged, unknown keys and all).
  final Map<String, Object?> json;

  /// `osc`, `prompt`, or the kind of a cue this player cannot fire (the first key it does not know).
  String get kind {
    if (osc != null) return 'osc';
    if (prompt != null) return 'prompt';
    if (lights != null) return 'lights';
    for (final k in json.keys) {
      if (!_known.contains(k)) return k;
    }
    return 'none';
  }

  bool get supported => osc != null || prompt != null || lights != null;

  String get name => label ?? prompt ?? osc?.path ?? (lights == null ? null : 'lights: $lights') ?? kind;

  // 0.33.0 (P11y): `from_template` marks a cue a pre-show template put on its feature (replaced when
  // the template is expanded again).
  static const _known = {'at', 'osc', 'prompt', 'label', 'from_template', 'lights'};

  /// The scenes a `lights` cue may name.
  static const lightsScenes = ['walk_in', 'pre_show', 'film', 'credits', 'intermission', 'end'];
}

/// The loader's rules for cues (ShowFile): each problem names its field.
abstract final class CueRules {
  static final targetName = RegExp(r'^[A-Za-z0-9_-]{1,40}$');

  /// OSC 1.0 address pattern: starts with /, printable ASCII without space or #.
  static final oscPath = RegExp(r'^/[!-"$-~]*$');

  static Map<String, CueTarget> targets(Object? v, List<String> p) {
    if (v == null) return const {};
    if (v is! Map<String, Object?>) {
      p.add('cue_targets: must be an object {"<name>": {"address", "port"}}');
      return const {};
    }
    final out = <String, CueTarget>{};
    for (final e in v.entries) {
      final at = 'cue_targets.${e.key}';
      if (!targetName.hasMatch(e.key)) p.add('$at: the name must be 1-40 letters, digits, _ or -');
      final t = e.value;
      if (t is! Map<String, Object?>) {
        p.add('$at: must be an object {"address", "port"}');
        continue;
      }
      final a = t['address'];
      final port = t['port'];
      var ok = true;
      if (a is! String || a.trim().isEmpty || a.contains(' ')) {
        p.add('$at.address: ${jsonEncode(a)} must be an IP address or a host name, e.g. "192.168.1.50"');
        ok = false;
      }
      if (port is! int || port < 1 || port > 65535) {
        p.add('$at.port: ${jsonEncode(port)} must be a UDP port 1..65535');
        ok = false;
      }
      if (ok) {
        out[e.key] = CueTarget(
            address: (a as String).trim(),
            port: port as int,
            extra: {for (final x in t.entries) if (x.key != 'address' && x.key != 'port') x.key: x.value});
      }
    }
    return out;
  }

  /// The cues of an item; [at] is its path (`items[2]`), [targets] the show's, [timed] whether the
  /// item has a start time.
  static List<Cue> cues(Object? v, String at, Map<String, CueTarget> targets, bool timed, List<String> p) {
    if (v == null) return const [];
    if (v is! List<Object?>) {
      p.add('$at.cues: must be a list of cues');
      return const [];
    }
    final out = <Cue>[];
    for (var i = 0; i < v.length; i++) {
      final c = _cue(v[i], '$at.cues[$i]', targets, timed, p);
      if (c != null) out.add(c);
    }
    return out;
  }

  static Cue? _cue(Object? v, String at, Map<String, CueTarget> targets, bool timed, List<String> p) {
    if (v is! Map<String, Object?>) {
      p.add('$at: must be an object {"at", and "osc" or "prompt"}');
      return null;
    }
    final before = p.length;
    final a = v['at'];
    final when = a is String ? CueAt.tryParse(a) : null;
    if (when == null) {
      p.add('$at.at: ${jsonEncode(a)} must be start, end, start+S, end-S or start-S (S: seconds, M:SS or H:MM:SS)');
    } else if (when.anchor == CueAnchor.beforeStart && !timed) {
      p.add('$at.at: "${when.text}" counts back from the item\'s start time: give the item a start_at');
    }
    final label = v['label'];
    if (label != null && (label is! String || label.isEmpty)) p.add('$at.label: must be text');
    String? prompt;
    final pr = v['prompt'];
    if (pr != null) {
      if (pr is! String || pr.trim().isEmpty) {
        p.add('$at.prompt: must be the text the operator reads, e.g. "House lights down"');
      } else {
        prompt = pr.trim();
      }
    }
    OscAction? osc;
    final o = v['osc'];
    if (o != null) osc = _osc(o, '$at.osc', targets, p);
    if (o != null && pr != null) p.add('$at: one action per cue: "osc" or "prompt" (make two cues)');
    // 0.34.0 (P12a): a lights scene through the venue's route.
    final li = v['lights'];
    if (li != null) {
      if (li is! String || !Cue.lightsScenes.contains(li)) {
        p.add('$at.lights: ${jsonEncode(li)} is not one of ${Cue.lightsScenes.join(', ')}');
      } else if (o != null || pr != null) {
        p.add('$at: one action per cue: "osc", "prompt" or "lights" (make two cues)');
      }
    }
    final unknown = v.keys.where((k) => !Cue._known.contains(k)).toList();
    if (o == null && pr == null && li == null && unknown.isEmpty) p.add('$at: needs "osc" (a message to send) or "prompt" (a reminder)');
    if (p.length != before) return null;
    return Cue(at: when!, osc: osc, prompt: prompt, label: label as String?, lights: li as String?, json: v);
  }

  static OscAction? _osc(Object? v, String at, Map<String, CueTarget> targets, List<String> p) {
    if (v is! Map<String, Object?>) {
      p.add('$at: must be an object {"target", "path", "args"}');
      return null;
    }
    final t = v['target'];
    final path = v['path'];
    final args = v['args'] ?? const <Object?>[];
    var ok = true;
    if (t is! String || !targets.containsKey(t)) {
      p.add('$at.target: ${jsonEncode(t)} is not in cue_targets${targets.isEmpty ? ' (there are none)' : ' (${targets.keys.join(', ')})'}');
      ok = false;
    }
    if (path is! String || !oscPath.hasMatch(path)) {
      p.add('$at.path: ${jsonEncode(path)} must be an OSC address such as "/lights/house/down" (no spaces, no #)');
      ok = false;
    }
    final out = <Object>[];
    if (args is! List<Object?>) {
      p.add('$at.args: must be a list of numbers, texts or true/false');
      ok = false;
    } else {
      for (var i = 0; i < args.length; i++) {
        final x = args[i];
        if (x is int && (x < -2147483648 || x > 2147483647)) {
          p.add('$at.args[$i]: $x does not fit an OSC integer (32 bits)');
          ok = false;
        } else if (x is int || x is double || x is String || x is bool) {
          out.add(x!);
        } else {
          p.add('$at.args[$i]: ${jsonEncode(x)} must be a number, a text or true/false');
          ok = false;
        }
      }
    }
    return ok ? OscAction(target: t as String, path: path as String, args: out) : null;
  }
}
