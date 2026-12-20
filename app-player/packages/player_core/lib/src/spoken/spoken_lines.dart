// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Spoken subtitles made by the laptop (0.56.0, our cards of 2026-11-14; the design notes of the player "Version 0.56.0"):
/// the lines a voice reads. Describa's reader file next to the master (`<film_id>.<lang3>.reader.srt`, one `Name: text`
/// per cue, rules 1.16) with its voices file (`<film_id>.<lang3>.voices.json`: speaker -> gender F / M / N, voice 1-5,
/// narrator), else a subtitle list read in one voice.
library;

import 'dart:convert';
import 'dart:io';

import '../subtitles/subtitles.dart';

/// One line to speak: from [startS] (the cue's start on the film's timeline) by [speaker] ('*' when the cue names
/// none).
class SpokenLine {
  const SpokenLine({required this.startS, required this.endS, required this.text, this.speaker = '*'});

  final double startS;
  final double endS;
  final String text;
  final String speaker;
}

/// A speaker's entry in the voices file.
class SpeakerVoice {
  const SpeakerVoice({required this.gender, this.voice, this.narrator = false});

  /// F, M or N.
  final String gender;

  /// 1-5 (F and M), null for N.
  final int? voice;
  final bool narrator;

  /// The voice table's slot: F1..F5, M1..M5, or N.
  String get slot => (gender == 'F' || gender == 'M') && voice != null && voice! >= 1 && voice! <= 5 ? '$gender$voice' : 'N';
}

/// The voices file read: its speakers by name ('*' = the fallback), and what was wrong with it.
class VoicesFile {
  const VoicesFile(this.speakers, {this.problems = const []});

  static const empty = VoicesFile({});

  final Map<String, SpeakerVoice> speakers;
  final List<String> problems;

  /// Reads `<film_id>.<lang3>.voices.json`; an entry with a bad gender or voice is left out (its speaker reads in the
  /// neutral voice, never a guessed one) and named in [problems].
  static VoicesFile parse(String text) {
    final Object? j;
    try {
      j = jsonDecode(text.startsWith('﻿') ? text.substring(1) : text);
    } on FormatException catch (e) {
      return VoicesFile(const {}, problems: ['not JSON: ${e.message}']);
    }
    final v = j is Map ? j['voices'] : null;
    if (v is! Map) return const VoicesFile({}, problems: ['no "voices" map']);
    final out = <String, SpeakerVoice>{};
    final problems = <String>[];
    for (final e in v.entries) {
      final m = e.value;
      final name = '${e.key}'.trim();
      if (m is! Map || !const ['F', 'M', 'N'].contains(m['gender'])) {
        problems.add('$name: gender must be F, M or N');
        continue;
      }
      final g = m['gender'] as String;
      final n = m['voice'] is num ? (m['voice'] as num).toInt() : null;
      if (g != 'N' && (n == null || n < 1 || n > 5)) {
        problems.add('$name: voice must be 1-5');
        continue;
      }
      out[name] = SpeakerVoice(gender: g, voice: g == 'N' ? null : n, narrator: m['narrator'] == true);
    }
    return VoicesFile(out, problems: problems);
  }

  /// The entry of [speaker]: its own, else the fallback '*', else null.
  SpeakerVoice? of(String speaker) => speakers[speaker] ?? speakers['*'];
}

final _label = RegExp(r'^([^:\n]{1,60}?):\s+(.+)$', dotAll: true);
final _space = RegExp(r'\s+');

/// The cue's text as one line: tags out, lines joined, a leading dash out.
String spokenText(List<String> lines) => lines.map(plainLine).where((l) => l.isNotEmpty).join(' ').replaceAll(_space, ' ').trim();

/// A reader file's lines: `Name: text` per cue (a cue without a label is the fallback speaker '*'). [names]: the
/// voices file's speakers, so a label is only taken for a known name or when there is no voices file (`100%: ...`
/// stays text).
List<SpokenLine> parseReaderSrt(String text, {Set<String>? names}) {
  final out = <SpokenLine>[];
  for (final c in parseSrt(text)) {
    final t = spokenText(c.lines);
    if (t.isEmpty) continue;
    final m = _label.firstMatch(t);
    final who = m?[1]!.trim();
    final labelled = m != null && (names == null || names.contains(who) || names.contains('*'));
    out.add(SpokenLine(
      startS: c.start.inMicroseconds / 1e6,
      endS: c.end.inMicroseconds / 1e6,
      text: labelled ? m[2]!.trim() : t,
      speaker: labelled ? who! : '*',
    ));
  }
  return out;
}

/// A subtitle list's lines, all in one voice (the fallback speaker '*'): sound tags in brackets left out.
List<SpokenLine> parseSubtitleSrt(String text) {
  final out = <SpokenLine>[];
  final tag = RegExp(r'\[[^\]]*\]|\([^)]*\)|♪');
  for (final c in parseSrt(text)) {
    final t = spokenText(c.lines).replaceAll(tag, ' ').replaceAll(RegExp(r'(^|\s)-\s+'), ' ').replaceAll(_space, ' ').trim();
    if (t.isEmpty || !RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(t)) continue;
    out.add(SpokenLine(startS: c.start.inMicroseconds / 1e6, endS: c.end.inMicroseconds / 1e6, text: t));
  }
  return out;
}

/// The film's id: the master's file name without `.master.<ext>` (or without its extension).
String filmIdOf(String film) {
  final name = film.split(RegExp(r'[\\/]')).last;
  final m = RegExp(r'^(.*)\.master\.[^.]+$', caseSensitive: false).firstMatch(name);
  if (m != null) return m[1]!;
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}

/// Describa's reader pair for [film] in [lang] (ISO 639-3), when its `.reader.srt` is there: the voices file may be
/// missing (everyone then reads in the neutral voice). [easy]: the easy version's pair.
({String srt, String? voices})? readerFilesFor(String film, String lang, {bool easy = false}) {
  final sep = film.contains('\\') ? '\\' : '/';
  final i = film.lastIndexOf(sep);
  final dir = i < 0 ? '' : film.substring(0, i + 1);
  final base = '$dir${filmIdOf(film)}.$lang${easy ? '.easy' : ''}';
  final srt = '$base.reader.srt', voices = '$base.voices.json';
  if (!File(srt).existsSync()) return null;
  return (srt: srt, voices: File(voices).existsSync() ? voices : null);
}

/// What the voice reads for a film: its lines, where they came from, and the voices file's speakers.
class SpokenScript {
  const SpokenScript({required this.lines, required this.file, required this.lang, this.voices = VoicesFile.empty, this.reader = false});

  final List<SpokenLine> lines;

  /// The reader file or the subtitle list.
  final String file;

  /// ISO 639-3.
  final String lang;
  final VoicesFile voices;

  /// Describa's reader file (several voices); false: a subtitle list in one voice.
  final bool reader;

  int get characters => lines.fold(0, (n, l) => n + l.text.length);

  /// Reads [film]'s reader pair in [lang], else [subtitles] (a subtitle list in that language); null when neither
  /// is there.
  static SpokenScript? find(String film, String lang, {String? subtitles}) {
    final pair = readerFilesFor(film, lang);
    if (pair != null) {
      final voices = pair.voices == null ? VoicesFile.empty : VoicesFile.parse(_read(pair.voices!));
      return SpokenScript(
        lines: parseReaderSrt(_read(pair.srt), names: voices.speakers.isEmpty ? null : voices.speakers.keys.toSet()),
        file: pair.srt,
        lang: lang,
        voices: voices,
        reader: true,
      );
    }
    if (subtitles != null && File(subtitles).existsSync()) {
      return SpokenScript(lines: parseSubtitleSrt(_read(subtitles)), file: subtitles, lang: lang);
    }
    return null;
  }

  static String _read(String path) {
    final b = File(path).readAsBytesSync();
    try {
      return utf8.decode(b);
    } on FormatException {
      return latin1.decode(b);
    }
  }
}
