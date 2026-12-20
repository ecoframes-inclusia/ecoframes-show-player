// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The sound engine (ADR-0027 point 6; 0.35.0, P12b): the hall's processor or mixer under the safety rules.
/// A rise never jumps (it ramps at the venue's rate, about 0.5 dB a second); nothing above the ceiling; a
/// manual rise above the reference only with the operator's confirmation; every change read back (a mismatch
/// raises an alarm and is never retried upward); a level going down is sent at once (the safe direction);
/// mute at intermission; the input per scene. BLACKOUT never mutes the processor: the app never asks it to.
library;

import 'dart:async';

import '../lights/lights_config.dart' show LightsScene;
import '../msg.dart';
import 'sound_config.dart';
import 'sound_drivers.dart';

class SoundResult {
  const SoundResult({this.level, this.refused, this.failed, this.mismatch, this.needsConfirm = false, this.steps = 0});

  final double? level;
  final Msg? refused;
  final Msg? failed;

  /// The read-back differed from what was set (an alarm; never retried upward).
  final Msg? mismatch;

  /// A manual rise above the reference waits for the operator's yes.
  final bool needsConfirm;

  /// How many steps the ramp took.
  final int steps;

  bool get ok => refused == null && failed == null && mismatch == null && !needsConfirm;
}

class SoundEngine {
  SoundEngine({required this.config, required this.driver, this.stepEvery = const Duration(milliseconds: 250)});

  final SoundConfig config;
  final SoundDriver driver;

  /// The ramp's step (a rise is a step every this long).
  final Duration stepEvery;

  double? _level;
  bool _muted = false;
  bool _mutedForIntermission = false;
  String? _input;
  var _gen = 0;
  Msg? lastFailure;
  final _changes = StreamController<SoundEngine>.broadcast(sync: true);

  Stream<SoundEngine> get changes => _changes.stream;
  double? get level => _level;
  bool get muted => _muted;
  String? get input => _input;

  void _changed() {
    if (!_changes.isClosed) _changes.add(this);
  }

  String _f(double v) => v.toStringAsFixed(1);

  /// The level now, asked from the device (null when it cannot say).
  Future<double?> read() async {
    if (!driver.canRead) return _level;
    final v = await driver.readLevel();
    _level = v ?? _level;
    _changed();
    return v;
  }

  /// To [target] (the device's units). [confirmed]: the operator said yes to a rise above the reference.
  Future<SoundResult> setLevel(double target, {bool confirmed = false, bool manual = true}) async {
    final ceiling = config.ceiling;
    if (ceiling != null && target > ceiling + 1e-9) {
      return SoundResult(
          refused: Msg('sound.over_ceiling', '${_f(target)} is above the ceiling ${_f(ceiling)}: refused', {'target': target, 'ceiling': ceiling}));
    }
    final reference = config.reference;
    if (manual && reference != null && target > reference + 1e-9 && !confirmed) {
      return SoundResult(
          needsConfirm: true,
          refused: Msg('sound.confirm_rise', '${_f(target)} is above the reference ${_f(reference)}: confirm the rise', {'target': target, 'reference': reference}));
    }
    final gen = ++_gen;
    try {
      var current = _level;
      if (current == null && driver.canRead) current = await driver.readLevel();
      if (current == null && reference != null && target > reference) {
        return SoundResult(
            refused: Msg('sound.unknown_level', 'the level now is not known: set it at or under the reference first', {'reference': reference}));
      }
      var steps = 0;
      if (current == null || target <= current) {
        // down (or unknown and not above the reference): at once, the safe direction
        await driver.setLevel(target);
        _level = target;
        steps = 1;
      } else {
        // up: a ramp, never a jump
        final step = config.ramp * stepEvery.inMilliseconds / 1000;
        var v = current;
        while (v < target - 1e-9) {
          if (gen != _gen) return SoundResult(level: _level, steps: steps); // a newer command took over
          v = (v + step) > target ? target : v + step;
          await driver.setLevel(v);
          _level = v;
          steps++;
          _changed();
          if (v < target - 1e-9) await Future<void>.delayed(stepEvery);
        }
      }
      lastFailure = null;
      _changed();
      // read back: an alarm when it differs (never retried upward)
      if (driver.canRead) {
        final back = await driver.readLevel();
        if (back != null && (back - target).abs() > config.tol) {
          final m = Msg('sound.mismatch', 'set ${_f(target)}, the device says ${_f(back)}', {'set': target, 'read': back});
          _level = back;
          lastFailure = m;
          _changed();
          return SoundResult(level: back, mismatch: m, steps: steps);
        }
      }
      return SoundResult(level: _level, steps: steps);
    } on SoundFailed catch (e) {
      lastFailure = e.msg;
      _changed();
      return SoundResult(level: _level, failed: e.msg);
    }
  }

  Future<SoundResult> mute(bool on, {bool forIntermission = false}) async {
    try {
      await driver.setMute(on);
      _muted = on;
      _mutedForIntermission = on && forIntermission;
      lastFailure = null;
      _changed();
      return SoundResult(level: _level);
    } on SoundFailed catch (e) {
      lastFailure = e.msg;
      _changed();
      return SoundResult(level: _level, failed: e.msg);
    }
  }

  Future<SoundResult> setInput(String name) async {
    try {
      await driver.setInput(name);
      _input = name;
      lastFailure = null;
      _changed();
      return SoundResult(level: _level);
    } on SoundFailed catch (e) {
      lastFailure = e.msg;
      _changed();
      return SoundResult(level: _level, failed: e.msg);
    }
  }

  /// A show's scene: its input when the venue names one; an intermission muted (when the venue says so); the
  /// next film unmuted when the intermission muted it. The level itself is never raised by a scene.
  Future<List<SoundResult>> scene(LightsScene s) async {
    final out = <SoundResult>[];
    final input = config.inputs[s];
    if (input != null && input != _input) out.add(await setInput(input));
    if (s == LightsScene.intermission && config.intermissionMute && !_muted) out.add(await mute(true, forIntermission: true));
    if (s == LightsScene.film && _mutedForIntermission) out.add(await mute(false));
    return out;
  }

  Future<void> close() async {
    await driver.close();
    await _changes.close();
  }
}
