// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Spoken subtitles made by the laptop (0.56.1, our report of 2026-11-17: "subtitles are coming earlier"): the
/// reading delay. A subtitle cue starts a little before the person speaks (Silver Robins: the speech +0.31..+0.38 s
/// after the cue times-sw's cuelag.py, the same all through the film), which is right for the eye but early
/// for a voice. Each film's delay is measured once from its dialogue: the clear-dialogue version (role hoh) when it has
/// one, else the original, decoded by the package's mpv (16 kHz mono, below normal) into 10 ms levels. Two measures of
/// the cues against the speech, over the lags 0.00..1.00 s:
/// - where the speech rises at the cue starts (the onset edge: the speech in the 0.15 s after each shifted start less
///   the speech in the 0.15 s before it): its best lag is the delay, when the person starts speaking;
/// - how much more speech the cue intervals hold than the rest of the film at that lag (cuelag.py's measure): the
///   match score, which must show the cues really follow this speech.
/// The interval measure alone peaks early: a cue stays on screen after the person stops, so its best lags form a
/// plateau whose first lag is before the speech (Silver: 0.30..0.35 s, while the onsets come at 0.43 s).
/// A clear match gives the delay; else 0.35 s. Settings may fix it instead (-0.50..+1.50 s). Every line is then read
/// at its cue's start plus the delay; the on-screen subtitles never change.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'spoken_lines.dart';
import 'spoken_track.dart';

/// The delay when the film's speech cannot be matched (our measurement on Silver Robins, 2026-11-17).
const readingDelayFallbackS = 0.35;

/// The fixed values Settings offers: -0.50..+1.50 s in steps of 0.05 s.
const readingDelayMinS = -0.50, readingDelayMaxS = 1.50, readingDelayStepS = 0.05;

/// The fixed values in hundredths of a second (-50, -45 .. 150).
final readingDelayChoices = [for (var c = -50; c <= 150; c += 5) c];

/// [s] on the Settings grid (0.05 s), within its range.
double snapReadingDelay(num s) => (s.clamp(readingDelayMinS, readingDelayMaxS) * 20).round() * 5 / 100;

/// The automatic delay's range (s), the lags searched (s: wider, so speech before the cues gives 0.00 and speech far
/// after them 1.00, the nearest the delay may be), the levels' block (s) and the decoding rate.
const lagSearchMaxS = 1.00, lagMeasureMinS = -0.50, lagMeasureMaxS = 1.50, levelBlockS = 0.01, dialogueRate = 16000;

/// The onset edge's windows before and after a cue's start (s).
const onsetWindowS = 0.15;

/// The match is clear when, at the best lag, the cue intervals hold [clearScore] more speech than the rest of the film
/// and the onset edge stands [clearPeak] above its value a second either side (a music bed or no speech: flat, near 0).
const clearScore = 0.10, clearPeak = 0.05;

/// The speech levels tried (dBFS of a 10 ms block): the one with the sharpest onsets is kept (a quiet master, a film
/// with a music bed under the dialogue).
const speechThresholdsDb = [-54.0, -51.0, -48.0, -45.0, -42.0, -39.0, -36.0, -33.0, -30.0, -27.0, -24.0];

/// Too little text to measure: under 20 cues or 30 s of cue time; a 5-minute part's own lag needs 15 cues.
const _minCues = 20, _minCueBlocks = 3000, _partBlocks = 30000, _minPartCues = 15;

/// One 5-minute part's own lag (null: too few cues start in it).
typedef PartLag = ({double fromS, double? lagS});

/// What the lag finder makes of a film's dialogue and its cues.
class LagMatch {
  const LagMatch({required this.lagS, required this.score, required this.edge, required this.peak, required this.clear, this.thresholdDb, this.parts = const [], this.why});

  /// The best lag measured ([lagMeasureMinS]..[lagMeasureMaxS] s): where the speech rises at the cue starts.
  final double lagS;

  /// The delay it gives: [lagS] within 0..[lagSearchMaxS].
  double get delayS => lagS.clamp(0.0, lagSearchMaxS).toDouble();

  /// The match score: the speech inside the cue intervals less the speech outside them at [lagS] (-1..1).
  final double score;

  /// The onset edge at [lagS] (-1..1), and how far it stands above its value a second either side.
  final double edge, peak;
  final bool clear;
  final double? thresholdDb;
  /// Each 5-minute part's own lag (measured, not limited).
  final List<PartLag> parts;

  /// Why it is not clear: `few_lines` or `unclear`.
  final String? why;
}

/// The cue intervals in 10 ms blocks, merged and within [n].
List<(int, int)> _intervals(List<SpokenLine> lines, int n) {
  final iv = <(int, int)>[];
  for (final l in lines) {
    final a = (l.startS / levelBlockS).round().clamp(0, n), b = (l.endS / levelBlockS).round().clamp(0, n);
    if (b > a) iv.add((a, b));
  }
  iv.sort((x, y) => x.$1.compareTo(y.$1));
  final out = <(int, int)>[];
  for (final x in iv) {
    if (out.isNotEmpty && x.$1 <= out.last.$2) {
      if (x.$2 > out.last.$2) out[out.length - 1] = (out.last.$1, x.$2);
    } else {
      out.add(x);
    }
  }
  return out;
}

/// The lag at which [lines]' cues best match the speech in [levels] (10 ms blocks in dBFS).
LagMatch findReadingLag(List<SpokenLine> lines, Float32List levels) {
  final n = levels.length;
  final iv = _intervals(lines, n);
  final starts = {for (final l in lines) (l.startS / levelBlockS).round()}.where((k) => k >= 0 && k < n).toList()..sort();
  final m = iv.fold(0, (s, x) => s + x.$2 - x.$1);
  if (starts.length < _minCues || m < _minCueBlocks || n - m < _minCueBlocks ~/ 10) {
    return const LagMatch(lagS: readingDelayFallbackS, score: 0, edge: 0, peak: 0, clear: false, why: 'few_lines');
  }
  final minL = (lagMeasureMinS / levelBlockS).round(), maxL = (lagMeasureMaxS / levelBlockS).round();
  final w = (onsetWindowS / levelBlockS).round();
  const side = 100; // a second either side of the best lag

  int count(Int32List p, int a, int b) {
    a = a.clamp(0, n);
    b = b.clamp(0, n);
    return b > a ? p[b] - p[a] : 0;
  }

  // the onset edge: at the shifted starts, the speech after less the speech before
  double edge(Int32List p, int l, List<int> at) {
    var s = 0;
    for (final k in at) {
      s += count(p, k + l, k + l + w) - count(p, k + l - w, k + l);
    }
    return s / (at.length * w);
  }

  // the match score: the activity inside the shifted intervals less the activity outside them
  double contrast(Int32List p, int l) {
    var inAct = 0, inN = 0;
    for (final x in iv) {
      final a = (x.$1 + l).clamp(0, n), b = (x.$2 + l).clamp(0, n);
      inAct += p[b] - p[a];
      inN += b - a;
    }
    if (inN == 0 || inN == n) return 0;
    return inAct / inN - (p[n] - inAct) / (n - inN);
  }

  int bestLag(Int32List p, List<int> at) {
    var bl = 0, bs = double.negativeInfinity;
    for (var l = minL; l <= maxL; l++) {
      final e = edge(p, l, at);
      if (e > bs + 1e-12) {
        bs = e;
        bl = l;
      }
    }
    return bl;
  }

  Int32List prefix(double t) {
    final p = Int32List(n + 1);
    for (var i = 0; i < n; i++) {
      p[i + 1] = p[i] + (levels[i] > t ? 1 : 0);
    }
    return p;
  }

  ({int lag, double edge, double t, Int32List p})? best;
  for (final t in speechThresholdsDb) {
    final p = prefix(t);
    final l = bestLag(p, starts);
    final e = edge(p, l, starts);
    if (best == null || e > best.edge + 1e-12) best = (lag: l, edge: e, t: t, p: p);
  }
  final b = best!;
  final peak = b.edge - math.max(edge(b.p, b.lag - side, starts), edge(b.p, b.lag + side, starts));
  final score = contrast(b.p, b.lag);
  // each 5-minute part's own lag (the cues that start in it), with the chosen level: a drift would show here
  final parts = <PartLag>[];
  for (var from = 0; from < n; from += _partBlocks) {
    final at = [for (final k in starts) if (k >= from && k < from + _partBlocks) k];
    parts.add((fromS: from / 100, lagS: at.length < _minPartCues ? null : bestLag(b.p, at) / 100));
  }
  final clear = score >= clearScore && peak >= clearPeak;
  return LagMatch(
    lagS: b.lag / 100,
    score: score,
    edge: b.edge,
    peak: peak,
    clear: clear,
    thresholdDb: b.t,
    parts: parts,
    why: clear ? null : 'unclear',
  );
}

/// The mpv audio track of a film's dialogue in [raw] (an item's `film_tracks`): its clear-dialogue version (role hoh),
/// else its original; null when it has neither in the film itself.
int? dialogueAidOf(Object? raw) {
  if (raw is! Map || raw['broadcasts'] is! List) return null;
  final all = [for (final b in raw['broadcasts'] as List) if (b is Map && b['stream'] is int && (b['input'] == null || b['input'] == 0)) b];
  for (final role in const ['hoh', 'original']) {
    for (final b in all) {
      if (b['role'] == role) return (b['stream'] as int) + 1;
    }
  }
  return null;
}

/// A decoded dialogue: its 10 ms levels, or null (with [stopped]: a film was loaded or the pass ended meanwhile).
typedef DecodedLevels = ({Float32List? levels, bool stopped});

/// [film]'s audio track [aid] (mpv's numbering) decoded by [mpv] to 16 kHz mono in [scratch], read into 10 ms levels
/// (dBFS) and the file deleted. [stop] is asked every 0.2 s: true kills the decoder.
Future<DecodedLevels> decodeDialogueLevels(String mpv, String film, int aid, String scratch, {bool Function()? stop}) async {
  final sep = Platform.pathSeparator;
  Directory(scratch).createSync(recursive: true);
  final out = File('$scratch${sep}dialogue-$pid-$aid.wav');
  if (out.existsSync()) out.deleteSync();
  if (stop?.call() ?? false) return (levels: null, stopped: true);
  Process p;
  try {
    p = await Process.start(mpv, [
      '--no-config', '--no-video', '--sid=no', '--aid=$aid', '--ao=pcm', '--ao-pcm-file=${out.path}', //
      '--audio-samplerate=$dialogueRate', '--audio-channels=mono', '--audio-format=s16', '--really-quiet',
      if (Platform.isWindows) '--priority=belownormal',
      '--', film,
    ]);
  } on ProcessException {
    return (levels: null, stopped: false);
  }
  unawaited(p.stdout.drain<void>());
  unawaited(p.stderr.drain<void>());
  var stopped = false;
  final code = p.exitCode;
  while (true) {
    final done = await Future.any([code.then((_) => true), Future<bool>.delayed(const Duration(milliseconds: 200), () => false)]);
    if (done) break;
    if (stop?.call() ?? false) {
      stopped = true;
      p.kill();
      await code;
      break;
    }
  }
  try {
    if (stopped || await code != 0 || !out.existsSync()) return (levels: null, stopped: stopped);
    return (levels: await readWavLevels(out.path), stopped: false);
  } finally {
    if (out.existsSync()) {
      try {
        out.deleteSync();
      } on FileSystemException {
        // left in the scratch folder
      }
    }
  }
}

/// A 16-bit PCM WAV's 10 ms levels (dBFS of the block's RMS, channels mixed), read in pieces (a long film never in
/// memory at once). Null when it is not one.
Future<Float32List?> readWavLevels(String path) async {
  final f = await File(path).open();
  try {
    final len = await f.length();
    final head = await f.read(math.min(len, 4096));
    if (head.length < 12 || ascii.decode(head.sublist(0, 4), allowInvalid: true) != 'RIFF' || ascii.decode(head.sublist(8, 12), allowInvalid: true) != 'WAVE') {
      return null;
    }
    final bd = ByteData.sublistView(head);
    var o = 12, channels = 0, rate = 0, bits = 0, dataAt = -1, dataLen = 0;
    while (o + 8 <= head.length) {
      final id = ascii.decode(head.sublist(o, o + 4), allowInvalid: true);
      final size = bd.getUint32(o + 4, Endian.little);
      if (id == 'fmt ' && o + 24 <= head.length) {
        channels = bd.getUint16(o + 10, Endian.little);
        rate = bd.getUint32(o + 12, Endian.little);
        bits = bd.getUint16(o + 22, Endian.little);
      } else if (id == 'data') {
        dataAt = o + 8;
        // a decoder stopped before writing the sizes: to the end of the file
        dataLen = size == 0 || size == 0xFFFFFFFF || dataAt + size > len ? len - dataAt : size;
        break;
      }
      o += 8 + size + (size & 1);
    }
    if (dataAt < 0 || bits != 16 || channels < 1 || rate < 1000) return null;
    final frame = 2 * channels;
    final blk = (rate * levelBlockS).round();
    final frames = dataLen ~/ frame;
    final out = Float32List(frames ~/ blk);
    await f.setPosition(dataAt);
    const piece = 1 << 20;
    var i = 0, inBlock = 0;
    var sum = 0.0;
    const floor = 1e-9;
    const scale = 1 / (32768.0 * 32768.0);
    var left = frames * frame;
    final carry = BytesBuilder(copy: false);
    while (left > 0 && i < out.length) {
      final b = await f.read(math.min(piece, left));
      if (b.isEmpty) break;
      left -= b.length;
      carry.add(b);
      final all = carry.takeBytes();
      final whole = all.length - all.length % frame;
      final v = ByteData.sublistView(all, 0, whole);
      for (var k = 0; k < whole && i < out.length; k += frame) {
        var s = 0.0;
        for (var c = 0; c < channels; c++) {
          s += v.getInt16(k + 2 * c, Endian.little);
        }
        s /= channels;
        sum += s * s;
        if (++inBlock == blk) {
          final ms = sum / blk * scale;
          out[i++] = ms > floor * floor ? 10 * math.log(ms) / math.ln10 : -180;
          sum = 0;
          inBlock = 0;
        }
      }
      if (whole < all.length) carry.add(Uint8List.sublistView(all, whole));
    }
    return i == out.length ? out : Float32List.sublistView(out, 0, i);
  } finally {
    await f.close();
  }
}

/// A film's reading delay and where it came from.
class ReadingDelay {
  const ReadingDelay({required this.delayS, required this.source, this.score, this.edge, this.lagS, this.parts = const [], this.why});

  /// Settings' fixed value.
  const ReadingDelay.fixed(this.delayS)
      : source = 'fixed',
        score = null,
        edge = null,
        lagS = null,
        parts = const [],
        why = null;

  /// The usual delay, with why the film's own could not be measured.
  const ReadingDelay.fallback(String this.why, {this.score, this.edge, this.lagS, this.parts = const []})
      : delayS = readingDelayFallbackS,
        source = 'fallback';

  /// No delay (a track made before 0.56.1, the builder's default).
  static const none = ReadingDelay(delayS: 0, source: '');

  /// The delay used (s): each line is read at its cue's start plus it.
  final double delayS;

  /// `auto` (measured), `fixed` (Settings) or `fallback` ([readingDelayFallbackS]); '' before 0.56.1.
  final String source;

  /// The match's score (the cue intervals' speech against the rest), its onset edge and the lag measured (also
  /// when it was not clear), and each 5-minute part's lag.
  final double? score, edge, lagS;
  final List<PartLag> parts;

  /// A fallback's reason: `no_dialogue` (no clear-dialogue or original version), `no_player` (no mpv), `decode`,
  /// `few_lines`, `unclear`.
  final String? why;

  Map<String, Object?> toJson() => {
        'delay_s': double.parse(delayS.toStringAsFixed(2)),
        'delay_source': source,
        if (score != null) 'match_score': double.parse(score!.toStringAsFixed(3)),
        if (edge != null) 'match_edge': double.parse(edge!.toStringAsFixed(3)),
        if (lagS != null) 'match_lag_s': double.parse(lagS!.toStringAsFixed(2)),
        if (why != null) 'delay_why': why,
        if (parts.isNotEmpty) 'part_lags_s': [for (final p in parts) p.lagS == null ? null : double.parse(p.lagS!.toStringAsFixed(2))],
      };

  static ReadingDelay fromJson(Object? j) {
    if (j is! Map || j['delay_s'] is! num) return none;
    final parts = j['part_lags_s'] is List ? j['part_lags_s'] as List : const [];
    return ReadingDelay(
      delayS: (j['delay_s'] as num).toDouble(),
      source: '${j['delay_source'] ?? ''}',
      score: (j['match_score'] as num?)?.toDouble(),
      edge: (j['match_edge'] as num?)?.toDouble(),
      lagS: (j['match_lag_s'] as num?)?.toDouble(),
      why: j['delay_why'] as String?,
      parts: [for (var i = 0; i < parts.length; i++) (fromS: i * _partBlocks * levelBlockS, lagS: (parts[i] as num?)?.toDouble())],
    );
  }
}

/// Measures each film's reading delay once (kept in the cache's `delays` folder by the film's size and date, its
/// dialogue track and its cue times), never while a film is loaded.
class ReadingDelayFinder {
  ReadingDelayFinder({required this.cache, this.mpv, this.ready, this.stop, this.cancelled, this.decode});

  final SpokenCache cache;

  /// The package's mpv (null: none, the usual delay).
  final String? mpv;

  /// Waits until no film is loaded; [stop]: a film loaded or the pass ended (the decoder is stopped and run again
  /// after it); [cancelled]: the pass ended.
  final Future<void> Function()? ready;
  final bool Function()? stop;
  final bool Function()? cancelled;

  /// The decoder (tests); by default [decodeDialogueLevels] with [mpv].
  final Future<DecodedLevels> Function(String film, int aid)? decode;

  String _keyFile(String film, int aid, List<SpokenLine> lines) {
    final f = File(film);
    final stat = f.existsSync() ? f.statSync() : null;
    final h = sha256.convert(utf8.encode([
      'lag-v1', film, stat?.size ?? 0, stat?.modified.millisecondsSinceEpoch ?? 0, aid, //
      for (final l in lines) '${l.startS.toStringAsFixed(3)}|${l.endS.toStringAsFixed(3)}',
    ].join('\u0001')));
    final sep = Platform.pathSeparator;
    return '${cache.dir}${sep}delays$sep${filmIdOf(film)}.${h.toString().substring(0, 16)}.json';
  }

  /// [film]'s delay for [lines]: [fixedS] when Settings fix it, else measured on [aid] (or found again), else the
  /// usual one. Throws [SpokenBuildException] `cancelled`.
  Future<ReadingDelay> find({required String film, required int? aid, required List<SpokenLine> lines, double? fixedS}) async {
    if (fixedS != null) return ReadingDelay.fixed(snapReadingDelay(fixedS));
    if (aid == null) return const ReadingDelay.fallback('no_dialogue');
    if ({for (final l in lines) l.startS}.length < _minCues) return const ReadingDelay.fallback('few_lines');
    final key = File(_keyFile(film, aid, lines));
    if (key.existsSync()) {
      try {
        final d = ReadingDelay.fromJson(jsonDecode(key.readAsStringSync()));
        if (d.source == 'auto' || d.source == 'fallback') return d;
      } on FormatException {
        // measured again
      }
    }
    final decoder = decode ?? (mpv == null ? null : (String film, int aid) => decodeDialogueLevels(mpv!, film, aid, cache.scratch, stop: stop));
    if (decoder == null) return const ReadingDelay.fallback('no_player');
    for (var tries = 0; tries < 50; tries++) {
      await ready?.call();
      if (cancelled?.call() ?? false) throw const SpokenBuildException('cancelled', 'stopped by the operator');
      final r = await decoder(film, aid);
      if (r.stopped) continue; // a film was loaded: measured again after it
      final levels = r.levels;
      if (levels == null) return const ReadingDelay.fallback('decode');
      final m = findReadingLag(lines, levels);
      final d = m.clear
          ? ReadingDelay(delayS: m.delayS, source: 'auto', score: m.score, edge: m.edge, lagS: m.lagS, parts: m.parts)
          : m.why == 'few_lines'
              ? const ReadingDelay.fallback('few_lines')
              : ReadingDelay.fallback(m.why ?? 'unclear', score: m.score, edge: m.edge, lagS: m.lagS, parts: m.parts);
      try {
        key.parent.createSync(recursive: true);
        final tmp = File('${key.path}.part')..writeAsStringSync(const JsonEncoder.withIndent('  ').convert(d.toJson()), flush: true);
        tmp.renameSync(key.path);
      } on FileSystemException {
        // measured again next time
      }
      return d;
    }
    return const ReadingDelay.fallback('decode');
  }
}

/// The delay in words for the pre-show row and Settings (English; the Greek in the app's translations).
String readingDelayWords(ReadingDelay d) {
  final v = d.delayS.abs().toStringAsFixed(2);
  final when = d.delayS.abs() < 0.005 ? "reads at the subtitles' times" : d.delayS > 0 ? 'reads $v s after the subtitles' : 'reads $v s before the subtitles';
  return switch (d.source) {
    'auto' => '$when (measured on the film)',
    'fixed' => '$when (Settings)',
    'fallback' => '$when (the usual delay: ${readingDelayWhyWords(d.why ?? '')})',
    _ => when,
  };
}

/// A fallback's reason in words.
String readingDelayWhyWords(String why) => switch (why) {
      'no_dialogue' => 'no clear-dialogue or original version to measure',
      'no_player' => 'no player to measure with',
      'decode' => "the film's dialogue could not be read",
      'few_lines' => 'too few lines to measure',
      'unclear' => "the film's speech did not match the subtitles clearly",
      _ => why,
    };
