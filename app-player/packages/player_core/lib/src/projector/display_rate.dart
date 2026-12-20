// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.3 (Q2, a request of 2026-11-23: "match the display to each film"): the projector display's refresh
/// rate follows each film, switched only between films (before the film loads, under the holding picture or black),
/// never during a film, for this run only (Windows' saved rate stays: a crash or a restart leaves the show's base rate),
/// and put back at the end (quit, the setting off).
///
/// The rate for a film's frame rate ([rateForFps], the first the display offers at its size):
/// 25 -> 50 Hz; 50 -> 50; 24 -> 24, else 48; 23.976 -> 23 (Windows' word for 23.976), else 47 (47.952);
/// 29.97 / 59.94 -> 59 (59.94), else 60; 30 / 60 -> 60, else 59; any other: the lowest offered rate from 48 Hz that
/// shows every frame the same number of times. An item under [shortItemS] (a card, a spot) never switches by itself:
/// the display takes the next longer film's rate already ([rateFpsFor]). After a switch the projector (or its HDMI
/// converter) shows black while it locks to the new rate: [DisplayRateSwitcher.settle] waits for it.
library;

import '../laptop_prep/laptop_prep.dart' show DisplayMode;
import '../msg.dart';
import '../show/show.dart';

/// The show file's key (a string at the top level; absent = per film).
const displayRateKey = 'display_rate';

enum DisplayRateMode {
  /// The display follows each film (the default).
  perFilm('per_film'),

  /// The player never changes the display's rate (as before 0.57.3).
  off('off');

  const DisplayRateMode(this.word);
  final String word;

  static DisplayRateMode? of(Object? v) {
    for (final m in values) {
      if (m.word == v) return m;
    }
    return null;
  }
}

/// The show's setting (absent or unknown = per film).
DisplayRateMode displayRateOf(Show show) => DisplayRateMode.of(show.extra[displayRateKey]) ?? DisplayRateMode.perFilm;

/// Items shorter than this (seconds) never switch the display by themselves.
const shortItemS = 60.0;

bool _near(double a, double b) => (a - b).abs() < 0.01;

/// Windows' word for a rate (23 = 23.976, 59 = 59.94 ...) as the real rate.
double realHz(int hz) => const {23: 23.976, 29: 29.97, 47: 47.952, 59: 59.94, 71: 71.928, 119: 119.88}[hz] ?? hz.toDouble();

/// [hz] shows every frame of [fps] the same number of times (0.2 %).
bool rateSuits(int hz, double fps) {
  final r = realHz(hz) / fps;
  return r.round() >= 1 && (r - r.round()).abs() <= 0.002 * r;
}

/// The display rate for a film of [fps] among the [offered] rates (Windows' words), null when none fits.
int? rateForFps(double fps, Iterable<int> offered) {
  final have = {...offered};
  final List<int> want;
  if (_near(fps, 25) || _near(fps, 50)) {
    want = const [50];
  } else if (_near(fps, 24)) {
    want = const [24, 48];
  } else if ((fps - 23.976).abs() < 0.01) {
    want = const [23, 47];
  } else if ((fps - 29.97).abs() < 0.01 || (fps - 59.94).abs() < 0.01) {
    want = const [59, 60];
  } else if (_near(fps, 30) || _near(fps, 60)) {
    want = const [60, 59];
  } else {
    want = [for (final h in [...have]..sort()) if (h >= 48 && rateSuits(h, fps)) h];
  }
  for (final h in want) {
    if (have.contains(h)) return h;
  }
  return null;
}

/// The frame rate the display follows for item [index] of [show]: its own ([fpsOf]); an item shorter than [shortItemS]
/// ([secondsOf]) takes the next longer film's, else none (no switch). Null when not known.
double? rateFpsFor(Show show, int index, double? Function(ShowItem item) fpsOf, double? Function(ShowItem item) secondsOf) {
  if (index < 0 || index >= show.items.length) return null;
  bool short(ShowItem it) {
    final d = secondsOf(it);
    return d != null && d < shortItemS;
  }

  final it = show.items[index];
  if (!short(it)) return fpsOf(it);
  for (var j = index + 1; j < show.items.length; j++) {
    final n = show.items[j];
    if (n.isIntermission || n.film.isEmpty || short(n)) continue;
    return fpsOf(n);
  }
  return null;
}

/// The display behind an interface: the app's Windows one (ChangeDisplaySettingsEx without saving), a fake in tests.
abstract class DisplayRateSystem {
  /// The display's current mode (width, height, rate), null when it is not there.
  Future<DisplayMode?> current(String device);

  /// Every mode the display offers.
  Future<List<DisplayMode>> modes(String device);

  /// Sets [hz] at the current size, for this run only (not saved); throws with the reason.
  Future<void> setRate(String device, int hz);
}

/// What a switch did.
enum RateOutcome { off, unknownFps, same, noMode, switched, failed, noDisplay }

/// Switches the projector display's rate before each film ([beforeLoad]) and puts the first rate back ([restore]).
class DisplayRateSwitcher {
  DisplayRateSwitcher(this.system,
      {required this.log, this.say, this.settle = const Duration(seconds: 3), Future<void> Function(Duration d)? wait})
      : _wait = wait ?? Future<void>.delayed;

  final DisplayRateSystem system;

  /// The show log (`display_rate`).
  final void Function(String type, Map<String, Object?> data) log;

  /// What the operator line says meanwhile (null = done).
  final void Function(Msg? m)? say;

  /// The projector's re-sync after a switch (its black).
  final Duration settle;
  final Future<void> Function(Duration d) _wait;

  String? _baseDevice;
  int? _baseHz;

  /// The display's rate before the first switch of this run (null: none yet).
  int? get baseHz => _baseHz;

  /// Before item [index] of [show] loads (the app's hook, between films): the display [device] (null = no projector
  /// display) to the rate its film wants ([rateFpsFor]). The setting off puts the base rate back.
  Future<({RateOutcome outcome, Msg? note})> beforeLoad(Show show, int index,
      {required String? device, required double? Function(ShowItem item) fpsOf, required double? Function(ShowItem item) secondsOf}) async {
    if (displayRateOf(show) == DisplayRateMode.off) {
      await restore(why: 'setting_off');
      return (outcome: RateOutcome.off, note: null);
    }
    if (device == null || index < 0 || index >= show.items.length) return (outcome: RateOutcome.noDisplay, note: null);
    final item = show.items[index];
    final fps = rateFpsFor(show, index, fpsOf, secondsOf);
    if (fps == null || fps <= 0) {
      log('display_rate', {'item': item.id, 'skip': 'fps_unknown'});
      return (outcome: RateOutcome.unknownFps, note: null);
    }
    final cur = await system.current(device);
    if (cur == null) return (outcome: RateOutcome.noDisplay, note: null);
    if (_baseDevice != device) {
      _baseDevice = device;
      _baseHz = cur.hz;
    }
    final offered = {for (final m in await system.modes(device)) if (m.width == cur.width && m.height == cur.height) m.hz};
    final hz = rateForFps(fps, offered);
    final f = _fps(fps);
    if (hz == null) {
      log('display_rate', {'item': item.id, 'fps': fps, 'skip': 'no_mode', 'hz': cur.hz, 'offered': [...offered]..sort()});
      return (
        outcome: RateOutcome.noMode,
        note: Msg('display_rate.no_mode', 'The projector display offers no rate for $f fps at ${cur.width}x${cur.height}: it stays at ${cur.hz} Hz.',
            {'fps': f, 'hz': cur.hz, 'w': cur.width, 'h': cur.height})
      );
    }
    if (hz == cur.hz) return (outcome: RateOutcome.same, note: null);
    say?.call(Msg('display_rate.switching', 'The projector display goes to $hz Hz for ${item.displayTitle} ($f fps)...',
        {'hz': hz, 'fps': f, 'title': item.displayTitle}));
    final sw = Stopwatch()..start();
    try {
      await system.setRate(device, hz);
    } catch (e) {
      say?.call(null);
      log('display_rate', {'item': item.id, 'fps': fps, 'from': cur.hz, 'to': hz, 'error': '$e'});
      return (
        outcome: RateOutcome.failed,
        note: Msg('display_rate.failed', 'The projector display could not go to $hz Hz: $e. It stays at ${cur.hz} Hz.', {'hz': hz, 'from': cur.hz, 'error': '$e'})
      );
    }
    await _wait(settle);
    say?.call(null);
    log('display_rate', {'item': item.id, 'fps': fps, 'from': cur.hz, 'to': hz, 'waited_ms': sw.elapsedMilliseconds});
    return (outcome: RateOutcome.switched, note: null);
  }

  /// The display back to its rate before the first switch (the end of the show, quit, the setting off); nothing when
  /// none was made. [why] goes to the log.
  Future<void> restore({String why = 'end'}) async {
    final dev = _baseDevice, hz = _baseHz;
    if (dev == null || hz == null) return;
    _baseDevice = null;
    _baseHz = null;
    try {
      final cur = await system.current(dev);
      if (cur == null || cur.hz == hz) return;
      await system.setRate(dev, hz);
      log('display_rate', {'restore': why, 'from': cur.hz, 'to': hz});
    } catch (e) {
      log('display_rate', {'restore': why, 'to': hz, 'error': '$e'});
    }
  }

  static String _fps(double f) => f == f.roundToDouble() ? f.toStringAsFixed(0) : f.toStringAsFixed(3);
}
