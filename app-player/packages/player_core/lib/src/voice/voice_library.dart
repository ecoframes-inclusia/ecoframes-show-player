// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The voice clips the app ships (0.21.0, P11j; the design notes of the player "Version 0.21.0 (P11j)"):
/// `assets/voice/voice.json` (the lines' words in both languages, each clip's file, length, loudness
/// and checksum) and one FLAC per clip (`el_21_pre_welcome.flac`). Made by
/// app-player/tools/voice_assets.ps1 from C:\tools\voice; a language whose clips are not there yet is
/// simply missing (the English set arrives later): every use falls back and says so.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'flac.dart';
import 'voice_lines.dart';

/// One shipped clip.
class VoiceClip {
  const VoiceClip({
    required this.file,
    required this.frames,
    required this.lufs,
    required this.truePeakDbtp,
    required this.gainDb,
    this.sha256,
    this.sourceSha256,
  });

  /// The FLAC's name in the voice folder.
  final String file;

  /// Its length in samples at 48 kHz (the FLAC may have a few milliseconds of silence more).
  final int frames;

  /// Its loudness after levelling (LUFS) and its true peak (dBTP), as measured on the FLAC itself.
  final double lufs;
  final double truePeakDbtp;

  /// The gain the rebuild gave the recording.
  final double gainDb;
  final String? sha256;
  final String? sourceSha256;

  double get seconds => frames / 48000;

  Map<String, Object?> toJson() => {
        'file': file,
        'frames': frames,
        'duration_s': double.parse(seconds.toStringAsFixed(3)),
        'lufs': double.parse(lufs.toStringAsFixed(2)),
        'true_peak_dbtp': double.parse(truePeakDbtp.toStringAsFixed(2)),
        'gain_db': double.parse(gainDb.toStringAsFixed(2)),
        'sha256': ?sha256,
        'source_sha256': ?sourceSha256,
      };

  static VoiceClip? fromJson(Object? j) {
    if (j is! Map) return null;
    final file = j['file'], frames = j['frames'];
    if (file is! String || frames is! int || frames <= 0) return null;
    double dbl(Object? v) => v is num ? v.toDouble() : double.nan;
    return VoiceClip(
      file: file,
      frames: frames,
      lufs: dbl(j['lufs']),
      truePeakDbtp: dbl(j['true_peak_dbtp']),
      gainDb: dbl(j['gain_db']),
      sha256: j['sha256'] as String?,
      sourceSha256: j['source_sha256'] as String?,
    );
  }
}

/// One line: its words in both languages (always, from the scripts) and its clips (those there are).
class VoiceLine {
  const VoiceLine({required this.def, required this.texts, this.clips = const {}});

  final VoiceLineDef def;
  final Map<VoiceLang, String> texts;
  final Map<VoiceLang, VoiceClip> clips;

  String get id => def.id;
  int get n => def.n;
  VoiceGroup get group => def.group;

  String text(VoiceLang l) => texts[l] ?? texts[l.other] ?? id;

  Map<String, Object?> toJson() => {
        'n': n,
        'id': id,
        'group': group.json,
        'text': {for (final l in VoiceLang.values) if (texts[l] != null) l.code: texts[l]},
        'clips': {for (final l in VoiceLang.values) if (clips[l] != null) l.code: clips[l]!.toJson()},
      };
}

/// The manifest's name and format.
const voiceManifestName = 'voice.json';
const voiceManifestFormat = 'ecoframes-voice';

class VoiceLibrary {
  VoiceLibrary({required this.dir, required List<VoiceLine> lines, this.targetLufs, this.problems = const []})
      : lines = {for (final l in lines) l.id: l};

  /// No clips at all (the folder or its manifest missing): everything falls back.
  VoiceLibrary.empty({this.dir = '', this.problems = const []})
      : lines = const {},
        targetLufs = null;

  /// The folder with voice.json and the FLACs.
  final String dir;
  final Map<String, VoiceLine> lines;
  final double? targetLufs;

  /// Why the library is empty or a clip is missing from it (the file, a broken entry).
  final List<String> problems;

  final _decoded = <String, Float64List?>{};

  VoiceLine? line(String id) => lines[id];

  bool has(String id, VoiceLang l) => lines[id]?.clips[l] != null;

  /// The FLAC of [id] in [l], or null.
  String? path(String id, VoiceLang l) {
    final c = lines[id]?.clips[l];
    return c == null ? null : '$dir${Platform.pathSeparator}${c.file}';
  }

  /// The words of [id] in [l] (the other language's when the script has none).
  String text(String id, VoiceLang l) => lines[id]?.text(l) ?? id;

  /// A language has a clip for every line of the recordings (the English set arrives later).
  bool complete(VoiceLang l) => voiceLineDefs.every((d) => has(d.id, l));

  /// The lines with no clip in [l].
  List<String> missing(VoiceLang l) => [for (final d in voiceLineDefs) if (!has(d.id, l)) d.id];

  /// The languages with at least one clip.
  Set<VoiceLang> get languages => {for (final l in VoiceLang.values) if (lines.values.any((x) => x.clips[l] != null)) l};

  /// The samples of [id] in [l] (-1..1 at 48 kHz, its exact length), decoded once; null when there is
  /// no clip or it cannot be read.
  Float64List? samples(String id, VoiceLang l) {
    final key = '${l.code}/$id';
    if (_decoded.containsKey(key)) return _decoded[key];
    Float64List? out;
    final c = lines[id]?.clips[l];
    final p = path(id, l);
    if (c != null && p != null) {
      try {
        final a = decodeFlac(File(p).readAsBytesSync());
        if (a.sampleRate == 48000) {
          final m = a.mono();
          out = m.length > c.frames ? Float64List.sublistView(m, 0, c.frames) : m;
        }
      } catch (_) {
        out = null;
      }
    }
    return _decoded[key] = out;
  }

  /// Reads [dir]'s manifest. Never throws: a missing or broken manifest gives an empty library with
  /// the reason; a broken entry or a missing file leaves that clip out.
  static VoiceLibrary load(String dir) {
    final f = File('$dir${Platform.pathSeparator}$voiceManifestName');
    if (!f.existsSync()) return VoiceLibrary.empty(dir: dir, problems: ['$voiceManifestName not found in $dir']);
    try {
      return parse(f.readAsStringSync(), dir: dir);
    } catch (e) {
      return VoiceLibrary.empty(dir: dir, problems: ['$voiceManifestName: $e']);
    }
  }

  /// The manifest's [text]; files are looked for in [dir] (none checked when [checkFiles] is false).
  static VoiceLibrary parse(String text, {required String dir, bool checkFiles = true}) {
    final j = jsonDecode(text);
    if (j is! Map || j['format'] != voiceManifestFormat) throw const FormatException('not a voice manifest');
    final problems = <String>[];
    final out = <VoiceLine>[];
    final raw = j['lines'];
    final byId = {if (raw is List) for (final l in raw) if (l is Map && l['id'] is String) l['id'] as String: l};
    for (final d in voiceLineDefs) {
      final l = byId[d.id];
      final texts = <VoiceLang, String>{};
      final clips = <VoiceLang, VoiceClip>{};
      if (l != null) {
        final t = l['text'];
        if (t is Map) {
          for (final lang in VoiceLang.values) {
            final s = t[lang.code];
            if (s is String && s.trim().isNotEmpty) texts[lang] = s.trim();
          }
        }
        final cs = l['clips'];
        if (cs is Map) {
          for (final lang in VoiceLang.values) {
            if (cs[lang.code] == null) continue;
            final c = VoiceClip.fromJson(cs[lang.code]);
            if (c == null) {
              problems.add('${d.id} (${lang.code}): a broken entry');
            } else if (checkFiles && !File('$dir${Platform.pathSeparator}${c.file}').existsSync()) {
              problems.add('${d.id} (${lang.code}): ${c.file} is missing');
            } else {
              clips[lang] = c;
            }
          }
        }
      }
      out.add(VoiceLine(def: d, texts: texts, clips: clips));
    }
    final t = j['target_lufs'];
    return VoiceLibrary(dir: dir, lines: out, targetLufs: t is num ? t.toDouble() : null, problems: problems);
  }
}
