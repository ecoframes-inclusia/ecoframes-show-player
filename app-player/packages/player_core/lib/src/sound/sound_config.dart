// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The hall's sound processor (ADR-0027 point 6; 0.35.0, P12b; the design notes of the player "Version 0.35.0 (P12b)"):
/// the venue's `sound` block: one route (`via`) to the processor or mixer, the reference level, a hard
/// ceiling, the ramp, mute at intermission, the input per scene. Levels are in the device's own units
/// (`units`: the Dolby fader 0.0..10.0, or dB for the others). Checked by the venue file's rules; additions
/// only.
///
/// Safety: never jump up (a rise ramps at about 0.5 dB/s), never above the ceiling, a manual rise above the
/// reference only when the operator confirms it, the level read back after every change (a mismatch raises an
/// alarm; never retried upward), BLACKOUT never mutes the processor, one slow persistent connection.
library;

import 'dart:convert';

import '../lights/lights_config.dart' show LightsScene;
import '../venue/venue.dart' show SoundVia;

class SoundConfig {
  const SoundConfig({
    this.via = SoundVia.none,
    this.model = 'cp750',
    this.host,
    this.port,
    this.reference,
    this.ceiling,
    this.rampPerS,
    this.intermissionMute = true,
    this.inputs = const {},
    this.tolerance,
    this.companionFaderVariable = 'cinema_fader',
    this.companionButtons = const {},
    this.qsysControls = const {},
    this.x32Path = '/main/st/mix',
    this.yamahaFader = 'MIXER:Current/St/Fader/Level',
    this.yamahaOn = 'MIXER:Current/St/Fader/On',
    this.confirmed,
    this.json = const {},
  });

  final SoundVia via;

  /// dolby_cp: `cp750` (cp750.sys.*), `cp850` (sys.*, also CP950).
  final String model;
  final String? host;
  final int? port;

  /// The level that gives the right loudness here (the device's units); null = not measured.
  final double? reference;

  /// Never above this (the device's units).
  final double? ceiling;

  /// How fast a rise may go (units a second); null = the device's default (about 0.5 dB/s).
  final double? rampPerS;

  /// Muted while an intermission runs (unmuted when the next film starts).
  final bool intermissionMute;

  /// The processor's input per scene (`film`: "dig_1", `intermission`: "non_sync", ...).
  final Map<LightsScene, String> inputs;

  /// How far the read-back may be from what was set; null = the device's default.
  final double? tolerance;

  // companion_osc
  final String companionFaderVariable;

  /// Companion buttons by name (`mute`, `unmute`, `input:<name>`) -> "page/row/column".
  final Map<String, String> companionButtons;

  // qsys_qrc: the named controls `gain`, `mute`, `input`
  final Map<String, String> qsysControls;

  // x32_osc: the strip (main stereo by default)
  final String x32Path;

  // yamaha_rcp
  final String yamahaFader;
  final String yamahaOn;

  /// When the venue's technician confirmed the reference and the ceiling.
  final String? confirmed;
  final Map<String, Object?> json;

  /// The Dolby fader (0.0..10.0, 7.0 is the Dolby reference) or dB.
  bool get faderUnits => via == SoundVia.dolbyCp || via == SoundVia.usl;
  String get units => faderUnits ? 'fader' : 'dB';

  /// About 0.5 dB a second: on the Dolby fader (about 3 dB per unit above 4.0) 0.15 a second.
  double get ramp => rampPerS ?? (faderUnits ? 0.15 : 0.5);
  double get tol => tolerance ?? (faderUnits ? 0.05 : 0.3);

  int get defaultPort => switch (via) {
        SoundVia.companion => 12321,
        SoundVia.dolbyCp => 61408,
        SoundVia.datasat => 14500,
        SoundVia.usl => 10001,
        SoundVia.qsys => 1710,
        SoundVia.x32 => 10023,
        SoundVia.yamahaRcp => 49280,
        SoundVia.none => 0,
      };

  int get portOrDefault => port ?? defaultPort;

  /// The device's range in its units.
  (double, double) get range => faderUnits ? (0, 10) : (-90, 10);

  static SoundConfig parse(Object? v, List<String> p) {
    if (v == null) return const SoundConfig();
    if (v is! Map<String, Object?>) {
      p.add('sound: must be an object');
      return const SoundConfig();
    }
    final via = SoundVia.fromJson(v['via']) ?? SoundVia.none;
    final fader = via == SoundVia.dolbyCp || via == SoundVia.usl;
    final lo = fader ? 0.0 : -90.0, hi = fader ? 10.0 : 10.0;
    double? n(String k, num min, num max) {
      final x = v[k];
      if (x == null) return null;
      if (x is! num || x < min || x > max) {
        String f(num q) => q == q.roundToDouble() ? '${q.round()}' : '$q';
        p.add('sound.$k: ${jsonEncode(x)} must be a number ${f(min)}..${f(max)}');
        return null;
      }
      return x.toDouble();
    }

    String? str(String k) {
      final x = v[k];
      if (x == null) return null;
      if (x is! String || x.trim().isEmpty) {
        p.add('sound.$k: must be a text');
        return null;
      }
      return x;
    }

    final model = v['model'] ?? (v['via'] == 'dolby_cp850' ? 'cp850' : 'cp750');
    if (model != 'cp750' && model != 'cp850') p.add('sound.model: ${jsonEncode(model)} is not one of cp750, cp850');
    final reference = n('reference', lo, hi);
    final ceiling = n('ceiling', lo, hi);
    if (reference != null && ceiling != null && ceiling < reference) p.add('sound.ceiling: $ceiling is under the reference $reference');
    final ramp = n('ramp_per_s', 0.01, fader ? 1 : 3);
    final tol = n('tolerance', 0, fader ? 1 : 3);
    final inputs = <LightsScene, String>{};
    final ins = v['inputs'];
    if (ins is Map) {
      for (final e in ins.entries) {
        final s = LightsScene.fromJson(e.key);
        if (s == null) {
          p.add('sound.inputs.${e.key}: not one of ${LightsScene.values.map((x) => x.json).join(', ')}');
        } else if (e.value is! String || (e.value as String).isEmpty) {
          p.add('sound.inputs.${e.key}: must be the input\'s name');
        } else {
          inputs[s] = e.value as String;
        }
      }
    } else if (ins != null) {
      p.add('sound.inputs: must be an object {"film": "<input>", ...}');
    }
    Map<String, String> strings(String k) {
      final m = v[k];
      if (m == null) return const {};
      if (m is! Map) {
        p.add('sound.$k: must be an object');
        return const {};
      }
      return {for (final e in m.entries) if (e.value is String) '${e.key}': e.value as String};
    }

    final cb = strings('companion_buttons');
    for (final e in cb.entries) {
      if (!RegExp(r'^\d+/\d+/\d+$').hasMatch(e.value)) p.add('sound.companion_buttons.${e.key}: "${e.value}" must be page/row/column');
    }
    final conf = v['confirmed'];
    if (conf != null && (conf is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(conf))) {
      p.add('sound.confirmed: ${jsonEncode(conf)} must be a date "YYYY-MM-DD"');
    }
    return SoundConfig(
      via: via,
      model: model == 'cp850' ? 'cp850' : 'cp750',
      host: str('host'),
      port: n('port', 1, 65535)?.toInt(),
      reference: reference,
      ceiling: ceiling,
      rampPerS: ramp,
      intermissionMute: v['intermission_mute'] != false,
      inputs: inputs,
      tolerance: tol,
      companionFaderVariable: str('companion_variable') ?? 'cinema_fader',
      companionButtons: cb,
      qsysControls: strings('qsys_controls'),
      x32Path: str('x32_path') ?? '/main/st/mix',
      yamahaFader: str('yamaha_fader') ?? 'MIXER:Current/St/Fader/Level',
      yamahaOn: str('yamaha_on') ?? 'MIXER:Current/St/Fader/On',
      confirmed: conf as String?,
      json: v,
    );
  }

  /// What the route still lacks (the window and the check say it); empty = ready.
  List<String> get missing => via == SoundVia.none
      ? const []
      : [
          if (host == null) 'sound.host',
          if (reference == null) 'sound.reference',
          if (ceiling == null) 'sound.ceiling',
          if (via == SoundVia.qsys && qsysControls['gain'] == null) 'sound.qsys_controls.gain',
        ];
}

// ---- X32 faders ---------------------------------------------------------------------------------------

/// The X32's fader position (0..1) for [db] (its four-segment law; -90 dB and below = 0).
double x32FaderOf(double db) {
  if (db <= -90) return 0;
  if (db < -60) return (db + 90) / 480;
  if (db < -30) return (db + 70) / 160;
  if (db < -10) return (db + 50) / 80;
  return ((db + 30) / 40).clamp(0, 1);
}

/// The level in dB of the X32's fader position [f].
double x32DbOf(double f) {
  if (f <= 0) return -90;
  if (f >= 0.5) return f * 40 - 30;
  if (f >= 0.25) return f * 80 - 50;
  if (f >= 0.0625) return f * 160 - 70;
  return f * 480 - 90;
}
