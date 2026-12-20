// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Spoken subtitles made by the laptop (0.56.0): the spoken track. Each line is asked of the voice once (then kept in
/// the laptop's cache, keyed by provider, voice, rate and text, so reopening the show or a second screening costs
/// nothing), placed at its cue's start plus the film's reading delay (0.56.1, reading_delay.dart: when the person
/// speaks, not when the subtitle appears), fitted to its window (a faster rate up to 1.3x when it would be long; never
/// over the next line: cut at the next line's place with a short fade), and the whole track brought to the masters'
/// dialogue level (-27 LUFS) under -1 dBFS: one 48 kHz mono 16-bit WAV exactly as long as the film.
///
/// 0.57.4 (S, we on 2026-11-24 listening to EL - SUB: "i want it louder and little bit faster", then "louder"
/// again): -16 LUFS by default (Settings: [spokenLevels], -24..-12), the peaks kept under -1 dBFS by a gentle limiter ([softLimit]) instead of the
/// whole track turned down; every line at 1.1x by default (Settings: [spokenSpeeds]), faster up to 1.4x when it is long.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../voice/loudness.dart';
import '../voice/wav_io.dart';
import 'reading_delay.dart';
import 'spoken_lines.dart';
import 'spoken_voices.dart';
import 'tts_providers.dart';

/// The spoken track's loudness: 0.56.0 the masters' dialogue target (-27 LUFS); 0.57.4 (S) -16 LUFS, 11 dB louder.
const spokenTargetLufs = -16.0;

/// 0.57.4 (S): the levels Settings offers (LUFS, room on both sides of the default [spokenTargetLufs]).
const spokenLevels = [-24.0, -22.0, -20.0, -18.0, -16.0, -14.0, -12.0];

/// 0.57.4 (S): the pace every line is asked at (1.0 = the voice's own), the speeds Settings offers, and the fastest a
/// long line gets.
const spokenBaseRate = 1.1;
const spokenSpeeds = [1.0, 1.1, 1.2];
const spokenMaxRate = 1.4;

/// 0.57.4 (S): the gentle limiter: samples up to the knee (-6 dBFS) as they are, above it bent smoothly towards
/// [spokenPeakMax] (-1 dBFS), which they never reach.
double softLimit(double v) {
  const knee = 0.5;
  final a = v.abs();
  if (a <= knee) return v;
  const room = spokenPeakMax - knee;
  final y = knee + room * _tanh((a - knee) / room);
  return v < 0 ? -y : y;
}

double _tanh(double x) {
  final e = math.exp(2 * x);
  return (e - 1) / (e + 1);
}

/// Its sample peak stays under -1 dBFS.
const spokenPeakMax = 0.891;

/// The track's rate.
const spokenRate = 48000;

/// The quiet left between a line and the next one's start (s), and the fade of a cut line (s).
const spokenGapS = 0.02, spokenFadeS = 0.03;

/// The pace a voice is first expected to read at (characters a second at 1.0x; each film's own clips refine it).
const spokenCharsPerSecond = 14.0;

// ---- the cache --------------------------------------------------------------------------------------------------

/// The laptop's cache of clips (`<dir>\clips\ab\<sha256>.wav`) and of finished tracks (`<dir>\tracks`).
class SpokenCache {
  SpokenCache(this.dir);

  final String dir;
  String get _sep => Platform.pathSeparator;

  /// The key of one clip: the provider's tag, the voice, the rate (two decimals), the language and the text.
  static String clipKey(String tag, TtsAsk a) =>
      sha256.convert(utf8.encode([tag, a.voice, a.rate.toStringAsFixed(2), a.lang, a.text].join('\u0001'))).toString();

  File _clip(String key) => File('$dir${_sep}clips$_sep${key.substring(0, 2)}$_sep$key.wav');

  PcmClip? clip(String key) {
    final f = _clip(key);
    if (!f.existsSync()) return null;
    try {
      return readPcmWav(f.readAsBytesSync());
    } on FileSystemException {
      return null;
    }
  }

  void putClip(String key, PcmClip c) {
    final f = _clip(key);
    f.parent.createSync(recursive: true);
    final tmp = File('${f.path}.part');
    tmp.writeAsBytesSync(wav16(toPcm16(c.samples), rate: c.rate), flush: true);
    tmp.renameSync(f.path);
  }

  String get tracksDir => '$dir${_sep}tracks';
  String get scratch => '$dir${_sep}scratch';
}

// ---- the monthly allowance --------------------------------------------------------------------------------------

/// Characters sent to each cloud provider per calendar month (`usage.json` in the player's settings folder): shown in
/// Settings, a warning at 80 % of the operator's allowance, and no more requests once a line would pass it (Google
/// bills past its free million).
class UsageMeter {
  UsageMeter(this.file, {DateTime Function()? now}) : _now = now ?? DateTime.now {
    try {
      final j = jsonDecode(File(file).readAsStringSync());
      if (j is Map && j['months'] is Map) {
        for (final e in (j['months'] as Map).entries) {
          if (e.value is Map) _months['${e.key}'] = {for (final x in (e.value as Map).entries) '${x.key}': (x.value as num?)?.toInt() ?? 0};
        }
      }
    } on Object {
      // none yet, or unreadable: counted from zero
    }
  }

  final String file;
  final DateTime Function() _now;
  final _months = <String, Map<String, int>>{};

  /// The provider's free allowance a month (the research report of 2026-11-14), the operator's number's default.
  static int freeAllowance(String provider) => switch (provider) { 'google' => 1000000, 'azure' => 500000, _ => 0 };

  String get monthKey => '${_now().year}-${_now().month.toString().padLeft(2, '0')}';

  int sent(String provider, {String? month}) => _months[month ?? monthKey]?[provider] ?? 0;

  /// [chars] more would stay within [allowance] (null or 0: no limit).
  bool allows(String provider, int chars, int? allowance) => allowance == null || allowance <= 0 || sent(provider) + chars <= allowance;

  /// At or past 80 % of [allowance].
  bool warns(String provider, int? allowance) => allowance != null && allowance > 0 && sent(provider) >= allowance * 0.8;

  void add(String provider, int chars) {
    final m = _months.putIfAbsent(monthKey, () => {});
    m[provider] = (m[provider] ?? 0) + chars;
    try {
      File(file).parent.createSync(recursive: true);
      final tmp = File('$file.part')..writeAsStringSync(const JsonEncoder.withIndent('  ').convert({'months': _months}), flush: true);
      tmp.renameSync(file);
    } on FileSystemException {
      // the count stays in memory
    }
  }
}

// ---- the build --------------------------------------------------------------------------------------------------

/// What a finished track holds.
class SpokenTrack {
  const SpokenTrack({
    required this.path,
    required this.lang,
    required this.provider,
    required this.lines,
    required this.characters,
    required this.voices,
    this.sent = 0,
    this.spedUp = 0,
    this.cut = 0,
    this.lufs,
    this.gainDb = 0,
    this.durationS = 0,
    this.notes = const [],
    this.reused = false,
    this.delay = ReadingDelay.none,
  });

  final String path;
  final String lang;
  final String provider;
  final int lines;

  /// The text's characters, and those sent to the provider this time (0 when every clip was in the cache).
  final int characters, sent;

  /// The voices read in (the provider's ids).
  final List<String> voices;
  final int spedUp, cut;

  /// The clips' loudness before the gain, and the gain applied.
  final double? lufs;
  final double gainDb;
  final double durationS;
  final List<String> notes;

  /// The finished track of an earlier preparation, used as it is.
  final bool reused;

  /// 0.56.1: the reading delay its lines were placed with (delay_s, delay_source, match_score in its `.json`).
  final ReadingDelay delay;

  Map<String, Object?> toJson() => {
        'lang': lang, 'provider': provider, 'lines': lines, 'characters': characters, 'voices': voices, //
        'sped_up': spedUp, 'cut': cut, 'lufs': lufs, 'gain_db': gainDb, 'duration_s': durationS, 'notes': notes,
        ...delay.toJson(),
      };

  /// The same track with [d] (a track found again: its delay is the one asked now, the value being the same).
  SpokenTrack withDelay(ReadingDelay d) => SpokenTrack(
        path: path, lang: lang, provider: provider, lines: lines, characters: characters, voices: voices, //
        sent: sent, spedUp: spedUp, cut: cut, lufs: lufs, gainDb: gainDb, durationS: durationS, notes: notes, reused: reused,
        delay: d,
      );

  static SpokenTrack? fromJson(String path, Object? j) {
    if (j is! Map || j['lines'] is! num) return null;
    return SpokenTrack(
      path: path,
      lang: '${j['lang'] ?? ''}',
      provider: '${j['provider'] ?? ''}',
      lines: (j['lines'] as num).toInt(),
      characters: (j['characters'] as num?)?.toInt() ?? 0,
      voices: [for (final v in (j['voices'] is List ? j['voices'] as List : const [])) '$v'],
      spedUp: (j['sped_up'] as num?)?.toInt() ?? 0,
      cut: (j['cut'] as num?)?.toInt() ?? 0,
      lufs: (j['lufs'] as num?)?.toDouble(),
      gainDb: (j['gain_db'] as num?)?.toDouble() ?? 0,
      durationS: (j['duration_s'] as num?)?.toDouble() ?? 0,
      notes: [for (final v in (j['notes'] is List ? j['notes'] as List : const [])) '$v'],
      reused: true,
      delay: ReadingDelay.fromJson(j),
    );
  }
}

/// A build that did not finish: [code] as [TtsException]'s, or `cancelled`, `no_lines`.
class SpokenBuildException implements Exception {
  const SpokenBuildException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'spoken track $code: $message';
}

/// The rate for a line expected to last [estS] (at the voice's own pace) in a window of [windowS]: [base] when it fits
/// at that pace, else faster up to [maxRate], rounded up to 0.05 (so the cache finds the same request again).
double fitRate(double estS, double windowS, {double maxRate = 1.3, double base = 1.0}) {
  if (windowS <= 0 || estS <= windowS * base) return base;
  final r = (estS / windowS * 20).ceil() / 20;
  return math.min(math.max(maxRate, base), math.max(base, r));
}

/// [x] at [from] Hz resampled to [to] Hz (a windowed sinc, 16 taps each side; the same samples when the rates match).
Float64List resample(Float64List x, int from, int to) {
  if (from == to || x.isEmpty) return x;
  final n = (x.length * to / from).floor();
  final out = Float64List(n);
  const a = 16;
  final ratio = from / to;
  final cut = math.min(1.0, to / from); // low pass below the lower Nyquist
  for (var i = 0; i < n; i++) {
    final t = i * ratio;
    final c = t.floor();
    var s = 0.0, w = 0.0;
    for (var k = c - a + 1; k <= c + a; k++) {
      if (k < 0 || k >= x.length) continue;
      final d = (t - k) * cut;
      final sinc = d == 0 ? 1.0 : math.sin(math.pi * d) / (math.pi * d);
      final u = (t - k) / a;
      final win = u.abs() >= 1 ? 0.0 : 0.5 + 0.5 * math.cos(math.pi * u);
      final f = sinc * win;
      s += x[k] * f;
      w += f;
    }
    out[i] = w == 0 ? 0 : s / w;
  }
  return out;
}

/// 0.57.4 (S, we: stay inside Google's free monthly allowance): [x] ([rate] Hz) played [factor] times faster with
/// its pitch kept (WSOLA: 30 ms Hann frames at half overlap, each placed where it best continues the one before within
/// +-6 ms), for a line the cache has at another rate: the new pace without asking the provider again.
Float64List timeStretch(Float64List x, double factor, int rate) {
  final n = (0.030 * rate).round(), hop = n ~/ 2, tol = (0.006 * rate).round();
  if ((factor - 1).abs() < 1e-3 || x.length < 2 * n) return x;
  final outLen = (x.length / factor).round();
  final out = Float64List(outLen + n);
  final win = Float64List(n);
  for (var i = 0; i < n; i++) {
    win[i] = 0.5 - 0.5 * math.cos(2 * math.pi * i / n); // periodic Hann: the half-overlapped frames add up to 1
  }
  var prev = 0;
  for (var k = 0; k * hop < outLen; k++) {
    final nominal = (k * hop * factor).round();
    var best = math.min(nominal, x.length - n);
    if (k > 0) {
      // the frame that continues the previous one best (its natural next part starts at prev + hop)
      final ref = prev + hop;
      var bestC = double.negativeInfinity;
      for (var d = -tol; d <= tol; d += 4) {
        final s = nominal + d;
        if (s < 0 || s + n > x.length) continue;
        var c = 0.0;
        for (var i = 0; i < hop && ref + i < x.length; i += 4) {
          c += x[s + i] * x[ref + i];
        }
        if (c > bestC) {
          bestC = c;
          best = s;
        }
      }
    }
    if (best < 0) best = 0;
    final at = k * hop;
    for (var i = 0; i < n && best + i < x.length; i++) {
      out[at + i] += x[best + i] * win[i];
    }
    prev = best;
  }
  return Float64List.sublistView(out, 0, outLen);
}

/// [x] without its quiet start and end (under -50 dBFS; 15 ms kept on each side).
Float64List trimQuiet(Float64List x, int rate) {
  const floor = 0.00316;
  var a = 0, b = x.length;
  while (a < b && x[a].abs() < floor) {
    a++;
  }
  while (b > a && x[b - 1].abs() < floor) {
    b--;
  }
  final keep = (0.015 * rate).round();
  return Float64List.sublistView(x, math.max(0, a - keep), math.min(x.length, b + keep));
}

/// One placed line: where it starts (samples) and its samples.
typedef PlacedClip = ({int at, Float64List samples, bool cut});

/// [clip] (48 kHz) placed at [startS] within [windowS]: cut at the window's end less the gap, with a fade, when longer;
/// a 5 ms fade in.
PlacedClip placeClip(Float64List clip, double startS, double windowS) {
  final at = (startS * spokenRate).round();
  final room = math.max(0, ((windowS - spokenGapS) * spokenRate).floor());
  final cut = clip.length > room;
  final s = Float64List.fromList(cut ? Float64List.sublistView(clip, 0, room) : clip);
  final fin = math.min(s.length, (0.005 * spokenRate).round());
  for (var i = 0; i < fin; i++) {
    s[i] *= i / fin;
  }
  if (cut) {
    final f = math.min(s.length, (spokenFadeS * spokenRate).round());
    for (var i = 0; i < f; i++) {
      s[s.length - 1 - i] *= i / f;
    }
  }
  return (at: at, samples: s, cut: cut);
}

/// Builds the spoken track of [script] with [provider] into the cache's tracks folder.
class SpokenBuilder {
  SpokenBuilder({
    required this.provider,
    required this.cache,
    this.meter,
    this.allowance,
    this.onProgress,
    this.ready,
    this.cancelled,
    this.targetLufs = spokenTargetLufs,
    this.baseRate = spokenBaseRate,
    this.maxRate = spokenMaxRate,
    this.localStretch = true,
    Future<void> Function(Duration)? wait,
  }) : _wait = wait ?? Future<void>.delayed;

  final TtsProvider provider;

  /// 0.57.4 (S): the track's level (LUFS), the pace of every line and the fastest a long line gets (also the
  /// provider's own [TtsProvider.maxRate]).
  final double targetLufs, baseRate, maxRate;

  /// 0.57.4 (S): a line the cache has at another rate is time-stretched to the new one ([timeStretch]) instead of asked
  /// again (Google's free allowance); only a line not in the cache at all is asked.
  final bool localStretch;

  /// The same line in the cache at another rate (the nearest, a slower one first), or null.
  ({PcmClip clip, double rate})? _cachedAtOtherRate(TtsAsk ask) {
    final want = (ask.rate * 20).round();
    final rates = [for (var r = 20; r <= 28; r++) if (r != want) r]..sort((a, b) {
        final da = (a - want).abs() + (a > want ? 0.5 : 0), db = (b - want).abs() + (b > want ? 0.5 : 0);
        return da.compareTo(db);
      });
    for (final r in rates) {
      final at = TtsAsk(text: ask.text, voice: ask.voice, rate: r / 20, lang: ask.lang);
      final c = cache.clip(SpokenCache.clipKey(provider.cacheTag, at));
      if (c != null) return (clip: c, rate: r / 20);
    }
    return null;
  }
  final SpokenCache cache;

  /// Counts the characters sent to a cloud provider; [allowance]: the operator's monthly number (null: the provider's
  /// free allowance).
  final UsageMeter? meter;
  final int? allowance;

  /// (lines done, lines, characters sent so far).
  final void Function(int done, int total, int sent)? onProgress;

  /// Waits until a request may be sent (the app: no film playing).
  final Future<void> Function()? ready;
  final bool Function()? cancelled;
  final Future<void> Function(Duration) _wait;

  /// The finished track's file for [script] read by [voices] in a film of [filmS] seconds with a reading delay of
  /// [delayS] (0.56.1: another delay, another track; none: the key 0.56.0 gave).
  String trackPath(String film, SpokenScript script, VoiceAssignment voices, double filmS, {double delayS = 0}) {
    final h = sha256.convert(utf8.encode([
      provider.cacheTag, script.lang, filmS.toStringAsFixed(1), targetLufs, //
      // 0.57.4 (S): another pace or the limiter: another track (0.56's tracks keep their keys at 1.0x)
      if (baseRate != 1.0 || maxRate != 1.3) 'rate=${baseRate.toStringAsFixed(2)}..${maxRate.toStringAsFixed(2)}',
      if (targetLufs != -27.0) 'limiter=soft1',
      if (delayS.abs() >= 0.005) 'delay=${delayS.toStringAsFixed(2)}',
      for (final l in script.lines) '${l.startS.toStringAsFixed(3)}|${l.endS.toStringAsFixed(3)}|${voices.of(l.speaker)}|${l.text}',
    ].join('\u0001')));
    final sep = Platform.pathSeparator;
    return '${cache.tracksDir}$sep${filmIdOf(film)}.${script.lang}.${h.toString().substring(0, 16)}.wav';
  }

  /// The track, made or found again, each line at its cue's start plus [delay]'s value. Throws
  /// [SpokenBuildException].
  Future<SpokenTrack> build(String film, SpokenScript script, VoiceAssignment voices, {required double filmS, ReadingDelay delay = ReadingDelay.none}) async {
    final lines = [...script.lines]..sort((a, b) => a.startS.compareTo(b.startS));
    if (lines.isEmpty) throw const SpokenBuildException('no_lines', 'nothing to read');
    final d = delay.delayS;
    final out = trackPath(film, script, voices, filmS, delayS: d);
    final info = File('$out.json');
    if (File(out).existsSync() && info.existsSync()) {
      try {
        final t = SpokenTrack.fromJson(out, jsonDecode(info.readAsStringSync()));
        if (t != null) return t.withDelay(delay);
      } on FormatException {
        // made again
      }
    }
    Directory(cache.tracksDir).createSync(recursive: true);
    final raw = File('$out.raw.part');
    final sink = raw.openSync(mode: FileMode.write);
    final placed = <({int at, int length})>[];
    final energies = <double>[];
    var peak = 0.0, sent = 0, sped = 0, cut = 0, chars = 0, stretched = 0;
    var cps = spokenCharsPerSecond, spokenS = 0.0, spokenChars = 0;
    DateTime? last;
    try {
      for (var i = 0; i < lines.length; i++) {
        if (cancelled?.call() ?? false) throw const SpokenBuildException('cancelled', 'stopped by the operator');
        final l = lines[i];
        // the line's place (its cue's start plus the delay) to the next line's place: the windows keep their lengths;
        // the first is cut at the film's start (a negative delay), the last at the film's end
        final next = i + 1 < lines.length ? lines[i + 1].startS : math.max(l.endS + 3, math.min(filmS, l.endS + 30));
        final from = math.max(0.0, l.startS + d);
        final window = math.min(next + d, filmS) - from;
        if (window <= spokenGapS) continue;
        final est = l.text.length / cps;
        final rate = fitRate(est, window - spokenGapS, maxRate: math.min(maxRate, provider.maxRate), base: baseRate);
        final ask = TtsAsk(text: l.text, voice: voices.of(l.speaker), rate: rate, lang: script.lang);
        final key = SpokenCache.clipKey(provider.cacheTag, ask);
        var clip = cache.clip(key);
        // 0.57.4 (S): the new pace from the line's clip at another rate, not asked again
        if (clip == null && localStretch) {
          final from = _cachedAtOtherRate(ask);
          if (from != null) {
            final y = timeStretch(resample(from.clip.samples, from.clip.rate, spokenRate), rate / from.rate, spokenRate);
            clip = PcmClip(y, rate: spokenRate, bits: 16, channels: 1);
            cache.putClip(key, clip);
            stretched++;
          }
        }
        if (clip == null) {
          clip = await _ask(ask, () => last, (t) => last = t);
          cache.putClip(key, clip);
          if (provider.cloud) {
            meter?.add(provider.id, ask.text.length);
            sent += ask.text.length;
          }
        }
        chars += l.text.length;
        if (rate > baseRate) sped++;
        var x = trimQuiet(resample(clip.samples, clip.rate, spokenRate), spokenRate);
        spokenS += x.length / spokenRate * rate;
        spokenChars += l.text.length;
        if (spokenS > 1) cps = spokenChars / spokenS;
        final p = placeClip(x, from, window);
        x = p.samples;
        if (p.cut) cut++;
        for (final v in x) {
          if (v.abs() > peak) peak = v.abs();
        }
        energies.addAll(blockEnergies(x, rate: spokenRate));
        final f32 = Float32List.fromList(x);
        sink.writeFromSync(f32.buffer.asUint8List());
        placed.add((at: p.at, length: x.length));
        onProgress?.call(i + 1, lines.length, sent);
        // (0.57.4: the operator screen keeps answering while a long film's lines are read and stretched)
        if (i % 8 == 7) await Future<void>.delayed(Duration.zero);
      }
    } on Object {
      sink.closeSync();
      if (raw.existsSync()) raw.deleteSync();
      rethrow;
    }
    sink.closeSync();
    final lufs = gatedLufs(energies);
    var gain = lufs.isFinite ? math.pow(10, (targetLufs - lufs) / 20).toDouble() : 1.0;
    // 0.57.4 (S): at the old level the whole track was turned down to keep its peak; now the limiter bends the peaks
    // (softLimit) and the level stays
    final limit = targetLufs != -27.0;
    if (!limit && peak * gain > spokenPeakMax) gain = spokenPeakMax / peak;
    // exactly the film's length (0.56.0 added a second that nothing needs: the live graph pads the track with apad and
    // ends with the film's own audio, and every window ends at the film's end)
    final total = math.max((filmS * spokenRate).ceil(), placed.isEmpty ? 0 : placed.last.at + placed.last.length);
    await _write(out, raw, placed, total, gain, limit: limit);
    raw.deleteSync();
    final track = SpokenTrack(
      path: out,
      lang: script.lang,
      provider: provider.id,
      lines: placed.length,
      characters: chars,
      voices: voices.used,
      sent: sent,
      spedUp: sped,
      cut: cut,
      lufs: lufs.isFinite ? lufs : null,
      gainDb: 20 * math.log(gain) / math.ln10,
      durationS: total / spokenRate,
      notes: [...voices.notes, if (stretched > 0) '$stretched lines sped up from the cache (no new characters)'],
      delay: delay,
    );
    info.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(track.toJson()));
    return track;
  }

  /// One request with the provider's spacing, its retries, the allowance and the pauses while a film plays.
  Future<PcmClip> _ask(TtsAsk ask, DateTime? Function() last, void Function(DateTime) setLast) async {
    var tries = 0;
    while (true) {
      await ready?.call();
      if (cancelled?.call() ?? false) throw const SpokenBuildException('cancelled', 'stopped by the operator');
      if (provider.cloud && meter != null && !meter!.allows(provider.id, ask.text.length, allowance ?? UsageMeter.freeAllowance(provider.id))) {
        throw const SpokenBuildException('limit', "this month's allowance is used up (Settings)");
      }
      final l = last();
      if (l != null && provider.spacing > Duration.zero) {
        final left = provider.spacing - DateTime.now().difference(l);
        if (left > Duration.zero) await _wait(left);
      }
      setLast(DateTime.now());
      try {
        return await provider.speak(ask);
      } on TtsException catch (e) {
        tries++;
        switch (e.code) {
          case 'stopped' when tries < 200:
            continue; // a film started: asked again once it is over
          case 'http' || 'offline' when tries < 3:
            await _wait(Duration(seconds: 2 * tries));
            continue;
          case 'quota' when tries < 3:
            await _wait(const Duration(seconds: 61));
            continue;
          default:
            throw SpokenBuildException(e.code, e.message);
        }
      }
    }
  }

  /// The WAV: silence, each clip at its place with [gain], silence to [total] samples.
  /// (Asynchronous writes: a long film's track never holds the operator screen.)
  static Future<void> _write(String out, File raw, List<({int at, int length})> placed, int total, double gain, {bool limit = false}) async {
    final part = File('$out.part');
    final f = await part.open(mode: FileMode.write);
    final r = await raw.open();
    try {
      final h = ByteData(44);
      void str(int o, String s) {
        for (var i = 0; i < 4; i++) {
          h.setUint8(o + i, s.codeUnitAt(i));
        }
      }

      str(0, 'RIFF');
      h.setUint32(4, 36 + total * 2, Endian.little);
      str(8, 'WAVE');
      str(12, 'fmt ');
      h.setUint32(16, 16, Endian.little);
      h.setUint16(20, 1, Endian.little);
      h.setUint16(22, 1, Endian.little);
      h.setUint32(24, spokenRate, Endian.little);
      h.setUint32(28, spokenRate * 2, Endian.little);
      h.setUint16(32, 2, Endian.little);
      h.setUint16(34, 16, Endian.little);
      str(36, 'data');
      h.setUint32(40, total * 2, Endian.little);
      await f.writeFrom(h.buffer.asUint8List());
      var pos = 0;
      final zeros = Uint8List(spokenRate * 2);
      Future<void> silence(int n) async {
        while (n > 0) {
          final k = math.min(n, spokenRate);
          await f.writeFrom(zeros, 0, k * 2);
          n -= k;
        }
      }

      for (final p in placed) {
        if (p.at > pos) await silence(p.at - pos);
        final b = await r.read(p.length * 4);
        final x = Float32List.view(Uint8List.fromList(b).buffer, 0, p.length);
        final y = Float64List(p.length);
        for (var i = 0; i < p.length; i++) {
          y[i] = limit ? softLimit(x[i] * gain) : x[i] * gain;
        }
        // a clip placed before the end of the one before it (never, the windows end at the next start) overwrites nothing
        final skip = math.max(0, pos - p.at);
        if (skip < p.length) await f.writeFrom(toPcm16(Float64List.sublistView(y, skip)).buffer.asUint8List());
        pos = math.max(pos, p.at + p.length);
      }
      if (total > pos) await silence(total - pos);
    } finally {
      await f.close();
      await r.close();
    }
    if (File(out).existsSync()) File(out).deleteSync();
    part.renameSync(out);
  }
}
