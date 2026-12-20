// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.1 (I, a request of 2026-11-22 20:0x): channel idents. Staff set up headsets for people with
/// disabilities while the previous film plays; a place (an Auracast broadcast or a phone stream) that film does not use
/// was silent, so nobody could check it. Now such a place, when a later item of the day uses it, stays on air and carries
/// an ident: a quiet music bed from the EcoFrames stock with the channel's own sound-check voice (Setup > Sound check,
/// "Channel five. Cinema, Greek.") every [IdleChannels.intervalS] seconds.
///
/// This file makes the ident's sound: one loop per place, mono 48 kHz 16 bits, written once into the player's own cache
/// (never read from G: while a film plays: G: drops after the PC sleeps). A missing or unreadable music folder gives a
/// soft built-in tone instead; nothing here may ever stop a film.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../util/atomic_file.dart';
import '../voice/loudness.dart';
import '../voice/wav_io.dart';

/// What places a film does not use carry (the show file's `idle_channels`).
enum IdleMode {
  /// The ident (music bed and the channel's voice), on air with the name of the next film that uses the place.
  ident('ident'),

  /// As before 0.57.1: silent (and, on Auracast, off when the plan says so).
  off('off');

  const IdleMode(this.json);

  final String json;

  static IdleMode? of(Object? v) => values.where((m) => m.json == v).firstOrNull;
}

/// The show's settings for idle places (additions only: `idle_channels`, `idle_channels_music`,
/// `idle_channels_interval_s`; a show that does not say gets the idents, our "all the time").
class IdleChannels {
  const IdleChannels({this.mode = IdleMode.ident, this.music, this.intervalS = defaultIntervalS});

  final IdleMode mode;

  /// The music folder (its `.wav` files, subfolders too); null = [defaultMusicDir].
  final String? music;

  /// Seconds from one voice to the next, 10..120.
  final int intervalS;

  static const defaultIntervalS = 20;

  /// The EcoFrames stock (11-22): suno\ and elevenlabs\.
  static const defaultMusicDir = r'D:\music';

  bool get on => mode == IdleMode.ident;
  bool get isDefault => mode == IdleMode.ident && music == null && intervalS == defaultIntervalS;
  String get musicDir => music ?? defaultMusicDir;

  @override
  bool operator ==(Object other) => other is IdleChannels && other.mode == mode && other.music == music && other.intervalS == intervalS;

  @override
  int get hashCode => Object.hash(mode, music, intervalS);
}

/// The calm beds that suit idents best (11-22), first when the folder has them.
const identPreferredBeds = [
  'music-sun-0006_quiet-bed_curious-focus.wav',
  'el-mus-0001_calm-tech-bed.wav',
  'el-mus-0003_thinking-bed.wav',
];

/// The music files of [dir] for idents: `.wav` in it and its subfolders, never a folder starting with `_` or `#`
/// (`_previews` holds MP3 copies), never a sound effect ("8-bit", "arcade"); the calm beds first, then by name.
/// Empty when the folder is missing or unreadable.
List<String> identMusicFiles(String dir) {
  final out = <String>[];
  try {
    final root = Directory(dir);
    if (!root.existsSync()) return const [];
    void walk(Directory d) {
      for (final e in d.listSync(followLinks: false)) {
        final name = e.path.split(RegExp(r'[\\/]')).last;
        if (name.startsWith('_') || name.startsWith('#')) continue;
        if (e is Directory) {
          walk(e);
        } else if (e is File && name.toLowerCase().endsWith('.wav')) {
          final low = name.toLowerCase();
          if (low.contains('8-bit') || low.contains('8bit') || low.contains('arcade')) continue;
          out.add(e.path);
        }
      }
    }

    walk(root);
  } catch (_) {
    return const [];
  }
  int rank(String p) {
    final name = p.split(RegExp(r'[\\/]')).last.toLowerCase();
    final i = identPreferredBeds.indexOf(name);
    return i >= 0 ? i : identPreferredBeds.length;
  }

  out.sort((a, b) {
    final r = rank(a).compareTo(rank(b));
    return r != 0 ? r : a.toLowerCase().compareTo(b.toLowerCase());
  });
  return out;
}

/// The levels: a film plays at about -23 LUFS; the bed sits [bedBelowFilmDb] under it; the voice at the clips' level.
const identFilmLufs = -23.0;
const bedBelowFilmDb = 20.0;
const identRate = 48000;

/// The bed's length of one loop: two voices (the loop is [IdleChannels.intervalS] x 2 long), the seam crossfaded.
const identCrossfadeS = 2.0;

/// One loop of a place's ident: [bed] (mono, [identRate]; any length, null = the soft tone) brought to its level and
/// made [loopS] long with its end crossfaded into its start, [voice] (the channel's sound-check words, mono 48 kHz at
/// the clips' level; null = none) laid at 1 s and at 1 s + [intervalS]. Values -1..1.
Float64List identLoop({required Float64List? bed, required Float64List? voice, required int intervalS}) {
  final loopS = intervalS * 2;
  final n = loopS * identRate;
  final music = _bedLoop(bed, n);
  final out = Float64List(n)..setAll(0, music);
  if (voice != null && voice.isNotEmpty) {
    for (final at in [1, 1 + intervalS]) {
      final o = at * identRate;
      for (var i = 0; i < voice.length && o + i < n; i++) {
        out[o + i] += voice[i];
      }
    }
  }
  // never clip: the voice peaks under -3 dBFS, the bed is quiet; a hard limit all the same
  for (var i = 0; i < n; i++) {
    out[i] = out[i].clamp(-0.98, 0.98);
  }
  return out;
}

/// [bed] made [n] samples long as a seamless loop at the bed's level; the soft tone when there is no bed.
Float64List _bedLoop(Float64List? bed, int n) {
  final fade = (identCrossfadeS * identRate).round();
  Float64List src;
  if (bed == null || bed.length < identRate * 4) {
    src = softTone(n + fade);
  } else {
    // from a quarter into the music (past an intro), as long as needed, the music repeated if it is short
    final start = bed.length > (n + fade) * 2 ? bed.length ~/ 4 : 0;
    src = Float64List(n + fade);
    for (var i = 0; i < src.length; i++) {
      src[i] = bed[(start + i) % bed.length];
    }
  }
  final l = integratedLufs(src);
  final g = l.isFinite ? math.pow(10, (identFilmLufs - bedBelowFilmDb - l) / 20).toDouble() : 0.0;
  final out = Float64List(n);
  for (var i = 0; i < n; i++) {
    out[i] = src[i] * g;
  }
  // the loop's seam: its last [fade] samples continue into its first ones
  for (var i = 0; i < fade && i < n; i++) {
    final t = i / fade;
    out[i] = out[i] * t + src[n + i] * g * (1 - t);
  }
  return out;
}

/// The built-in bed when there is no music: two soft sines (A3 and E4) breathing slowly, at the bed's level later.
Float64List softTone(int n) {
  final out = Float64List(n);
  for (var i = 0; i < n; i++) {
    final t = i / identRate;
    final breath = 0.6 + 0.4 * math.sin(2 * math.pi * t / 8);
    out[i] = 0.1 * breath * (math.sin(2 * math.pi * 220 * t) + 0.6 * math.sin(2 * math.pi * 329.63 * t));
  }
  return out;
}

/// [x] at [from] Hz made [identRate] (linear; a quiet bed).
Float64List resampleMono(Float64List x, int from) {
  if (from == identRate || x.isEmpty) return x;
  final n = (x.length * identRate / from).round();
  final out = Float64List(n);
  for (var i = 0; i < n; i++) {
    final t = i * from / identRate;
    final a = t.floor().clamp(0, x.length - 1), b = (a + 1).clamp(0, x.length - 1);
    out[i] = x[a] + (x[b] - x[a]) * (t - a);
  }
  return out;
}

/// The bed of [file] (a WAV of any rate, depth and channels) as mono at [identRate]; null when it cannot be read.
Float64List? readBed(String file) {
  try {
    final clip = readPcmWav(File(file).readAsBytesSync());
    if (clip == null || clip.samples.isEmpty || clip.rate <= 0) return null;
    return resampleMono(clip.samples, clip.rate);
  } catch (_) {
    return null;
  }
}

/// One place's ident file: the loop of [voice] for the place over the bed [musicFile] (null: the soft tone).
class IdentRequest {
  const IdentRequest({required this.place, required this.voiceKey, this.voice, this.musicFile, required this.intervalS});

  /// The place's name in the log (its USB channel and name).
  final String place;

  /// What the voice says, as SoundCheckMaker keys it (a new key: a new file).
  final String voiceKey;
  final Float64List? voice;
  final String? musicFile;
  final int intervalS;
}

/// Makes idents into [dir] (the player's state folder's `idents`, on C:), once per voice, music and interval; keeps the
/// newest [keep] files.
class IdentMaker {
  IdentMaker({required this.dir, this.keep = 64});

  final String dir;
  final int keep;

  static const prefix = 'ecoframes-ident-';

  /// The cache file's name for [r] (the music file's size and time in its key: a changed file makes a new ident).
  String pathOf(IdentRequest r) {
    String music = 'tone';
    final m = r.musicFile;
    if (m != null) {
      try {
        final st = File(m).statSync();
        music = '$m|${st.size}|${st.modified.millisecondsSinceEpoch}';
      } catch (_) {
        music = 'tone';
      }
    }
    final key = sha256.convert(utf8.encode(jsonEncode([1, r.voiceKey, music, r.intervalS, bedBelowFilmDb]))).toString().substring(0, 16);
    return '$dir${Platform.pathSeparator}$prefix$key.wav';
  }

  /// The ident file of [r] (made now when the cache does not have it; the music read and mixed off the UI's isolate).
  /// Never throws: a music file that cannot be read gives the soft tone.
  Future<String> make(IdentRequest r) async {
    final p = pathOf(r);
    try {
      if (File(p).existsSync()) {
        File(p).setLastModifiedSync(DateTime.now());
        return p;
      }
    } catch (_) {}
    final music = r.musicFile, voice = r.voice, every = r.intervalS;
    final wav = await Isolate.run(() {
      final bed = music == null ? null : readBed(music);
      return wav16(toPcm16(identLoop(bed: bed, voice: voice, intervalS: every)), rate: identRate);
    });
    await Directory(dir).create(recursive: true);
    await writeBytesAtomic(p, wav);
    _prune(p);
    return p;
  }

  void _prune(String current) {
    try {
      final files = Directory(dir)
          .listSync()
          .whereType<File>()
          .where((f) => f.path.split(RegExp(r'[\\/]')).last.startsWith(prefix) && f.path != current)
          .toList()
        ..sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
      for (final f in files.skip(keep - 1)) {
        f.deleteSync();
      }
    } catch (_) {}
  }
}
