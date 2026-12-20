// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// SMART CUT (P11c, the design notes of the player "Version 0.14.0 (P11c)"): before a film is split, a short
/// look a few seconds around the cut for a scene change or a quiet moment of the sound, offered to
/// the operator, who may keep the exact frame. A short mpv of its own (the pinned one, like the
/// posters' grab: no window, no sound, no IPC, below-normal priority, software decoding on two
/// threads (one while a film plays), never the projector's mpv) decodes [CutFinder.window] seconds either side through two of
/// FFmpeg's filters that mpv carries: `scdet` (scene change score of each frame, on a 160-pixel-wide
/// copy) and `astats` (the sound's RMS level every 50 ms); each writes its values to a text file.
/// The analysis of those values is pure Dart ([CutFinder.analyse]).
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import '../timecode.dart';
import 'viewer.dart';

/// What a candidate cut lies on.
enum CutKind {
  /// A scene change where the sound is quiet too: the best place.
  sceneQuiet,

  /// A scene change: the first part ends on the last frame of the scene.
  scene,

  /// The quietest moment of the sound around the cut.
  quiet,
}

class CutCandidate {
  const CutCandidate({required this.kind, required this.cutS, required this.offsetS, this.levelDb, this.score});

  final CutKind kind;

  /// The cut (the out point of the first part: where the next frame starts).
  final double cutS;

  /// [cutS] minus the operator's own cut (negative: earlier).
  final double offsetS;

  /// The sound's level there (dBFS), when known.
  final double? levelDb;

  /// The scene change's score (scdet: 0..100), when it is one.
  final double? score;

  @override
  String toString() => 'CutCandidate(${kind.name} $cutS ($offsetS) ${levelDb ?? ''} ${score ?? ''})';
}

class CutAnalysis {
  const CutAnalysis({this.candidates = const [], this.error, this.took = Duration.zero, this.frames = 0, this.levels = 0});

  /// The best first: a scene change in a quiet moment, a scene change, a quiet moment.
  final List<CutCandidate> candidates;

  /// Why nothing could be read (English), or null.
  final String? error;
  final Duration took;

  /// How many frames and sound levels were read.
  final int frames;
  final int levels;
}

/// Runs [exe] with [args] in [dir]; the exit code, or null after [timeout] (the process is then ended).
typedef CutProcess = Future<int?> Function(String exe, List<String> args, String dir, Duration timeout);

Future<int?> _run(String exe, List<String> args, String dir, Duration timeout) async {
  final p = await Process.start(exe, args, workingDirectory: dir);
  unawaited(p.stdout.drain<void>());
  unawaited(p.stderr.drain<void>());
  final code = await p.exitCode.timeout(timeout, onTimeout: () {
    p.kill(); // our own analysing process
    return -1;
  });
  return code == -1 ? null : code;
}

class CutFinder {
  CutFinder(
      {required this.mpvPath,
      required this.workDir,
      this.window = 5,
      this.threads = 2,
      this.timeout = const Duration(seconds: 30),
      this.belowNormal = true,
      CutProcess? process})
      : _process = process ?? _run;

  /// Windows: mpv below normal priority (the program and the USB sound first). The tests on a loaded
  /// PC (0.24.0) run it at normal priority, else a build on every core starves it.
  final bool belowNormal;

  /// Decoding threads: 2, or 1 while a film plays to the audience (measured on a 1080p H.264 film,
  /// 8 logical processors: 2 threads 1.3 s and about 3 CPU-seconds; 1 thread 1.9 s, the same work
  /// spread thinner).
  final int threads;

  final String mpvPath;

  /// Where each look writes its two files (a folder of its own each time).
  final String workDir;

  /// Seconds either side of the cut.
  final double window;
  final Duration timeout;
  final CutProcess _process;

  /// A scene change scores at least this (scdet's own default threshold).
  static const sceneScore = 10.0;

  /// A quiet moment is at least this much below the window's median level (dB).
  static const quietBelowMedian = 10.0;

  static const sceneFile = 'scene.txt';
  static const soundFile = 'sound.txt';

  /// mpv's arguments for [film] around [cutS] (its audio track [aid]); one second more each side, so
  /// the window's edges have their scores.
  List<String> args(String film, double cutS, {int aid = 1}) => [
        '--no-config', '--terminal=no', '--msg-level=all=no', '--idle=no', '--ytdl=no', '--load-scripts=no', //
        '--osc=no', '--vo=null', '--ao=null', '--ao-null-untimed=yes', '--untimed', '--hwdec=no', '--vd-lavc-threads=$threads',
        if (Platform.isWindows && belowNormal) '--priority=belownormal',
        '--hr-seek=yes', '--sid=no', '--aid=$aid',
        '--start=${_t(math.max(0, cutS - window - 1))}', '--end=${_t(cutS + window + 1)}',
        '--vf=lavfi=[scale=160:-2,scdet=threshold=0:sc_pass=0,metadata=mode=print:key=lavfi.scd.score:file=$sceneFile]',
        '--af=lavfi=[asetnsamples=n=2400:p=0,astats=metadata=1:reset=1:measure_overall=RMS_level:measure_perchannel=none,'
            'ametadata=mode=print:key=lavfi.astats.Overall.RMS_level:file=$soundFile]',
        film,
      ];

  static String _t(double s) => s.toStringAsFixed(3);

  /// Looks around [cutS] in [film] ([rate]: its frame rate; [duration]: its length when known).
  Future<CutAnalysis> find(String film, double cutS, {required FrameRate rate, int aid = 1, double? duration}) async {
    final sw = Stopwatch()..start();
    Directory? dir;
    try {
      await Directory(workDir).create(recursive: true);
      dir = await Directory(workDir).createTemp('cut-');
      final code = await _process(mpvPath, args(film, cutS, aid: aid), dir.path, timeout);
      if (code == null) return CutAnalysis(error: 'mpv took longer than ${timeout.inSeconds} s', took: sw.elapsed);
      String read(String name) {
        final f = File('${dir!.path}${Platform.pathSeparator}$name');
        return f.existsSync() ? f.readAsStringSync() : '';
      }

      final a = analyse(read(sceneFile), read(soundFile), cutS, rate: rate, window: window, duration: duration);
      return CutAnalysis(candidates: a.candidates, error: a.error, took: sw.elapsed, frames: a.frames, levels: a.levels);
    } catch (e) {
      return CutAnalysis(error: '$e', took: sw.elapsed);
    } finally {
      try {
        await dir?.delete(recursive: true);
      } catch (_) {}
    }
  }

  static final _frameRe = RegExp(r'pts_time:\s*(-?[0-9.]+)');
  static final _valueRe = RegExp(r'=\s*(-?inf|-?[0-9.eE+-]+)');

  /// The values of a metadata=print file: (time, value) of each frame that had the key.
  static List<(double, double)> readValues(String text) {
    final out = <(double, double)>[];
    double? t;
    for (final line in text.split('\n')) {
      final f = _frameRe.firstMatch(line);
      if (f != null) {
        t = double.tryParse(f[1]!);
        continue;
      }
      final v = _valueRe.firstMatch(line);
      if (t != null && v != null && line.contains('lavfi.')) {
        final s = v[1]!;
        out.add((t, s.endsWith('inf') ? -120.0 : (double.tryParse(s) ?? -120.0)));
        t = null;
      }
    }
    return out;
  }

  /// The candidates from the scene scores and the sound levels (pure).
  static ({List<CutCandidate> candidates, String? error, int frames, int levels}) analyse(
    String sceneText,
    String soundText,
    double cutS, {
    required FrameRate rate,
    double window = 5,
    double? duration,
  }) {
    final scenes = readValues(sceneText);
    final levels = readValues(soundText);
    bool near(double t) => (t - cutS).abs() <= window + 1e-6;
    if (!scenes.any((s) => near(s.$1)) && !levels.any((l) => near(l.$1))) {
      return (candidates: const [], error: 'nothing could be read around the cut', frames: scenes.length, levels: levels.length);
    }
    final half = 0.5 / rate.fps;
    double snap(double t) {
      final c = frameStartMs(frameAt(t + half, rate), rate);
      return duration != null && c > duration ? duration : c;
    }

    // The quiet stretches: the quietest 50 ms of the window, if well below its median, and the
    // levels around it within 6 dB of it.
    final win = [for (final l in levels) if (near(l.$1)) l];
    double? quietAt, quietLevel, quietFrom, quietTo;
    double? median;
    if (win.length >= 5) {
      final sorted = [for (final l in win) l.$2]..sort();
      median = sorted[sorted.length ~/ 2];
      var q = win.first;
      for (final l in win) {
        if (l.$2 < q.$2 || (l.$2 == q.$2 && (l.$1 - cutS).abs() < (q.$1 - cutS).abs())) q = l;
      }
      if (q.$2 <= median - quietBelowMedian) {
        final i = win.indexOf(q);
        var a = i, b = i;
        while (a > 0 && win[a - 1].$2 <= q.$2 + 6) {
          a--;
        }
        while (b < win.length - 1 && win[b + 1].$2 <= q.$2 + 6) {
          b++;
        }
        quietFrom = win[a].$1;
        quietTo = win[b].$1 + 0.05;
        quietAt = (quietFrom + quietTo) / 2;
        quietLevel = q.$2;
      }
    }
    double? levelAt(double t) {
      (double, double)? best;
      for (final l in levels) {
        if (best == null || (l.$1 - t).abs() < (best.$1 - t).abs()) best = l;
      }
      return best == null || (best.$1 - t).abs() > 0.2 ? null : best.$2;
    }

    // The strongest scene change in the window (the first frame of the new scene; the cut is there).
    (double, double)? scene;
    for (final s in scenes) {
      if (!near(s.$1) || s.$2 < sceneScore) continue;
      if (scene == null || s.$2 > scene.$2 || (s.$2 == scene.$2 && (s.$1 - cutS).abs() < (scene.$1 - cutS).abs())) scene = s;
    }
    final out = <CutCandidate>[];
    // A scene change inside a quiet stretch (or at a quiet level of its own).
    (double, double)? quietScene;
    for (final s in scenes) {
      if (!near(s.$1) || s.$2 < sceneScore) continue;
      final lv = levelAt(s.$1);
      final quiet = (quietFrom != null && s.$1 >= quietFrom - 0.25 && s.$1 <= quietTo! + 0.25) ||
          (median != null && lv != null && lv <= median - quietBelowMedian);
      if (quiet && (quietScene == null || s.$2 > quietScene.$2)) quietScene = s;
    }
    if (quietScene != null) {
      final c = snap(quietScene.$1);
      out.add(CutCandidate(kind: CutKind.sceneQuiet, cutS: c, offsetS: _r(c - cutS), levelDb: levelAt(quietScene.$1), score: quietScene.$2));
    }
    if (scene != null && (quietScene == null || scene.$1 != quietScene.$1)) {
      final c = snap(scene.$1);
      out.add(CutCandidate(kind: CutKind.scene, cutS: c, offsetS: _r(c - cutS), levelDb: levelAt(scene.$1), score: scene.$2));
    }
    if (quietAt != null) {
      final c = snap(quietAt);
      if (!out.any((x) => (x.cutS - c).abs() < 0.2)) {
        out.add(CutCandidate(kind: CutKind.quiet, cutS: c, offsetS: _r(c - cutS), levelDb: quietLevel));
      }
    }
    return (candidates: out, error: null, frames: scenes.length, levels: levels.length);
  }

  static double _r(double v) => (v * 1000).round() / 1000;
}
