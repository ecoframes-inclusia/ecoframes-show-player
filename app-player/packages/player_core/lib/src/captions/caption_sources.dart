// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Cue lists from every text source (0.36.0, P12c; ADR-0026 point 1 "Preparation"): SRT, WebVTT and ASS/SSA
/// text read into cues, cleaned into the cue list's rules (tags out, two lines at most, the byte limits, sound
/// and music cues, a speaker's "NAME:"), and checked against the subtitling norms as warnings (reading speed,
/// overlaps, too short or too long, long lines). Picture subtitles (PGS, VobSub) are not text: media's OCR step
/// first (ADR-0026, later).
library;

import 'dart:convert';

import '../subtitles/subtitles.dart' show parseSrt;
import '../tracks/track_names.dart' show utf8Cut;
import 'caption_list.dart';

/// A cue as a file has it: times, its text lines (tags kept), the speaker a format names (WebVTT `<v>`,
/// ASS's Name field).
class RawCue {
  const RawCue(this.startMs, this.endMs, this.lines, {this.speaker = '', this.number = 0});

  final int startMs;
  final int endMs;
  final List<String> lines;
  final String speaker;

  /// Its number in the file (1, 2, ...), for the warnings.
  final int number;
}

/// The text formats.
enum CaptionFormat { srt, vtt, ass }

/// The format of a file [name] with [text]: by its extension, else by its first line.
CaptionFormat? captionFormatOf(String name, String text) {
  final n = name.toLowerCase();
  if (n.endsWith('.srt')) return CaptionFormat.srt;
  if (n.endsWith('.vtt') || n.endsWith('.webvtt')) return CaptionFormat.vtt;
  if (n.endsWith('.ass') || n.endsWith('.ssa')) return CaptionFormat.ass;
  final t = text.trimLeft().replaceFirst('﻿', '');
  if (t.startsWith('WEBVTT')) return CaptionFormat.vtt;
  if (t.startsWith('[Script Info]')) return CaptionFormat.ass;
  if (RegExp(r'\d+:\d+:\d+[,.]\d+\s*-->').hasMatch(t)) return CaptionFormat.srt;
  return null;
}

/// Reads [text] in [format] into cues.
List<RawCue> readCaptionText(String text, CaptionFormat format) => switch (format) {
      CaptionFormat.srt => [
          for (final (i, c) in parseSrt(text).indexed) RawCue(c.start.inMilliseconds, c.end.inMilliseconds, c.lines, number: c.number == 0 ? i + 1 : c.number)
        ],
      CaptionFormat.vtt => parseVtt(text),
      CaptionFormat.ass => parseAss(text),
    };

// ---- WebVTT ----------------------------------------------------------------------------------------

final _vttTime = RegExp(r'^\s*((?:\d+:)?\d{1,2}:\d{2}\.\d{1,3})\s*-->\s*((?:\d+:)?\d{1,2}:\d{2}\.\d{1,3})');

int? _vttMs(String t) {
  final p = t.split(':');
  final secs = p.last.split('.');
  final h = p.length == 3 ? int.tryParse(p[0]) : 0;
  final m = int.tryParse(p[p.length - 2]);
  final s = int.tryParse(secs[0]);
  final ms = int.tryParse(secs.length > 1 ? secs[1].padRight(3, '0').substring(0, 3) : '0');
  if (h == null || m == null || s == null || ms == null) return null;
  return ((h * 60 + m) * 60 + s) * 1000 + ms;
}

final _voice = RegExp(r'<v(?:\.[^ >]*)?\s+([^>]*)>');

/// WebVTT (W3C): cues with an optional identifier, NOTE, STYLE and REGION blocks left out; `<v Name>` is the
/// speaker.
List<RawCue> parseVtt(String text) {
  final lines = const LineSplitter().convert(text.replaceFirst('﻿', ''));
  final out = <RawCue>[];
  var i = 0;
  while (i < lines.length) {
    final m = _vttTime.firstMatch(lines[i]);
    if (m == null) {
      // NOTE / STYLE / REGION and identifiers: skipped up to a timing line or the block's end
      if (RegExp(r'^(NOTE|STYLE|REGION)\b').hasMatch(lines[i])) {
        while (i < lines.length && lines[i].trim().isNotEmpty) {
          i++;
        }
      }
      i++;
      continue;
    }
    final s = _vttMs(m[1]!), e = _vttMs(m[2]!);
    i++;
    final body = <String>[];
    while (i < lines.length && lines[i].trim().isNotEmpty && !_vttTime.hasMatch(lines[i])) {
      body.add(lines[i]);
      i++;
    }
    if (s == null || e == null) continue;
    var speaker = '';
    final v = _voice.firstMatch(body.join('\n'));
    if (v != null) speaker = v[1]!.trim();
    out.add(RawCue(s, e, body, speaker: speaker, number: out.length + 1));
  }
  return out;
}

// ---- ASS / SSA -------------------------------------------------------------------------------------

int? _assMs(String t) {
  final m = RegExp(r'^\s*(\d+):(\d{1,2}):(\d{1,2})[.:](\d{1,3})\s*$').firstMatch(t);
  if (m == null) return null;
  final frac = m[4]!;
  final ms = frac.length == 2 ? int.parse(frac) * 10 : int.parse(frac.padRight(3, '0').substring(0, 3));
  return ((int.parse(m[1]!) * 60 + int.parse(m[2]!)) * 60 + int.parse(m[3]!)) * 1000 + ms;
}

/// ASS and SSA: the `[Events]` section's Dialogue lines by its Format line (Comment lines and drawings left
/// out), `\N` a line break, `\h` a space, override blocks dropped; sorted by start.
List<RawCue> parseAss(String text) {
  final lines = const LineSplitter().convert(text.replaceFirst('﻿', ''));
  var inEvents = false;
  var fmt = const ['layer', 'start', 'end', 'style', 'name', 'marginl', 'marginr', 'marginv', 'effect', 'text'];
  final out = <RawCue>[];
  for (final l in lines) {
    final t = l.trim();
    if (t.startsWith('[')) {
      inEvents = t.toLowerCase() == '[events]';
      continue;
    }
    if (!inEvents) continue;
    final colon = t.indexOf(':');
    if (colon < 0) continue;
    final key = t.substring(0, colon).trim().toLowerCase();
    final rest = t.substring(colon + 1).trimLeft();
    if (key == 'format') {
      fmt = [for (final f in rest.split(',')) f.trim().toLowerCase()];
      continue;
    }
    if (key != 'dialogue') continue;
    final parts = <String>[];
    var r = rest;
    for (var k = 0; k < fmt.length - 1; k++) {
      final c = r.indexOf(',');
      if (c < 0) break;
      parts.add(r.substring(0, c));
      r = r.substring(c + 1);
    }
    parts.add(r);
    if (parts.length != fmt.length) continue;
    String f(String name) => parts[fmt.indexOf(name)];
    if (!fmt.contains('start') || !fmt.contains('end') || !fmt.contains('text')) continue;
    final s = _assMs(f('start')), e = _assMs(f('end'));
    var body = f('text');
    if (s == null || e == null) continue;
    // a drawing ({\p1} ... ) is a picture, not text
    if (RegExp(r'\{[^}]*\\p[1-9]').hasMatch(body)) continue;
    body = body.replaceAll(RegExp(r'\{[^}]*\}'), '').replaceAll(r'\h', ' ');
    final ls = body.split(RegExp(r'\\[Nn]'));
    out.add(RawCue(s, e, ls, speaker: fmt.contains('name') ? f('name').trim() : '', number: out.length + 1));
  }
  final sorted = [...out]..sort((a, b) => a.startMs.compareTo(b.startMs));
  return sorted;
}

// ---- cleaning into the cue list's rules ------------------------------------------------------------

final _tags = RegExp(r'<[^>]*>|\{\\[^}]*\}');
final _speakerRe = RegExp(r"^\s*[-–—]?\s*([A-ZΑ-ΩΆ-ΏÀ-Þ][A-ZΑ-ΩΆ-ΏÀ-Þ0-9 .'\-]{0,30}):(?:\s+|$)");
final _soundRe = RegExp(r'^[\[(（［].*[\])）］]$');
final _musicRe = RegExp(r'[♪♫♬♩]|^#');

String _entities(String s) => s
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&lrm;', '')
    .replaceAll('&rlm;', '')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&amp;', '&');

/// What the cleaning changed (for the operator): the counts, by what.
class CaptionNotes {
  var dropped = 0;
  var merged = 0;
  var cut = 0;
  var reordered = 0;
  var fixedTimes = 0;

  bool get any => dropped + merged + cut + reordered + fixedTimes > 0;

  Map<String, int> toJson() => {
        if (dropped > 0) 'dropped': dropped,
        if (merged > 0) 'merged': merged,
        if (cut > 0) 'cut': cut,
        if (reordered > 0) 'reordered': reordered,
        if (fixedTimes > 0) 'fixed_times': fixedTimes,
      };
}

/// [raw] as cues the hub takes: tags and entities out, control characters out, a speaker's "NAME:" (or the
/// format's speaker) into the cue's speaker, sound descriptions and music marked, three or more lines into
/// two, lines cut at 200 bytes, empty cues dropped, cues in order of their start. [notes] counts the changes.
List<PhoneCue> captionCues(List<RawCue> raw, {CaptionNotes? notes}) {
  final n = notes ?? CaptionNotes();
  final out = <({PhoneCue cue, int number})>[];
  for (final r in raw) {
    var lines = [
      for (final l in r.lines) captionClean(_entities(l.replaceAll(_tags, ''))),
    ].where((l) => l.isNotEmpty).toList();
    if (lines.isEmpty) {
      n.dropped++;
      continue;
    }
    var speaker = captionClean(_entities(r.speaker));
    if (speaker.isEmpty) {
      final m = _speakerRe.firstMatch(lines.first);
      // a "NAME:" only when something follows it (or another line does)
      if (m != null && (lines.first.length > m[0]!.length || lines.length > 1)) {
        speaker = m[1]!.trim();
        final rest = lines.first.substring(m[0]!.length).trim();
        lines = [if (rest.isNotEmpty) rest, ...lines.skip(1)];
      }
    }
    if (lines.length > 2) {
      lines = [lines.first, lines.skip(1).join(' ')];
      n.merged++;
    }
    final joined = lines.join(' ');
    final kind = _musicRe.hasMatch(joined) ? CueKind.music : (_soundRe.hasMatch(joined) ? CueKind.sound : CueKind.dialogue);
    String cutTo(String s, int max) {
      final c = utf8Cut(s, max);
      if (c != s) n.cut++;
      return c;
    }

    var start = r.startMs < 0 ? 0 : r.startMs, end = r.endMs;
    if (end <= start) {
      // a cue of no length: half a second (the file's mistake, kept visible)
      end = start + 500;
      n.fixedTimes++;
    }
    out.add((
      cue: PhoneCue(
        startMs: start,
        endMs: end,
        kind: kind,
        speaker: cutTo(speaker, captionSpeakerMax),
        line1: cutTo(lines.first, captionLineMax),
        line2: lines.length > 1 ? cutTo(lines[1], captionLineMax) : '',
      ),
      number: r.number
    ));
  }
  for (var i = 1; i < out.length; i++) {
    if (out[i].cue.startMs < out[i - 1].cue.startMs) {
      n.reordered++;
      break;
    }
  }
  final sorted = [...out]..sort((a, b) => a.cue.startMs.compareTo(b.cue.startMs));
  return [for (final c in sorted) c.cue];
}

// ---- the norms: warnings --------------------------------------------------------------------------

/// The norms the warnings use (Netflix's and the BBC's for adults; the festival's Greek norm of 42
/// characters a line).
class CaptionNorms {
  const CaptionNorms({this.maxCps = 17, this.minMs = 833, this.maxMs = 7000, this.maxChars = 42});

  /// Characters a second (the text with its spaces) at most.
  final double maxCps;
  final int minMs;
  final int maxMs;
  final int maxChars;
}

/// One warning: the cue (its place, from 1) and what.
class CaptionWarning {
  const CaptionWarning(this.code, this.cue, this.startMs, [this.value = 0]);

  /// `fast` (characters a second), `short`, `long`, `overlap` (ms), `line` (characters).
  final String code;
  final int cue;
  final int startMs;
  final num value;

  Map<String, Object?> toJson() => {'code': code, 'cue': cue, 'start_ms': startMs, 'value': value};

  @override
  String toString() => '#$cue $code $value';
}

/// The warnings of [cues] by [norms] (the film still plays and the list still goes to the phones).
List<CaptionWarning> captionWarnings(List<PhoneCue> cues, {CaptionNorms norms = const CaptionNorms()}) {
  final out = <CaptionWarning>[];
  var lastEnd = -1;
  for (final (i, c) in cues.indexed) {
    final d = c.endMs - c.startMs;
    final chars = c.line1.runes.length + c.line2.runes.length;
    if (d > 0 && chars / (d / 1000) > norms.maxCps) out.add(CaptionWarning('fast', i + 1, c.startMs, (chars / (d / 1000) * 10).round() / 10));
    if (d < norms.minMs) out.add(CaptionWarning('short', i + 1, c.startMs, d));
    if (d > norms.maxMs) out.add(CaptionWarning('long', i + 1, c.startMs, d));
    if (lastEnd > c.startMs) out.add(CaptionWarning('overlap', i + 1, c.startMs, lastEnd - c.startMs));
    for (final l in [c.line1, c.line2]) {
      final n = l.runes.length;
      if (n > norms.maxChars) out.add(CaptionWarning('line', i + 1, c.startMs, n));
    }
    if (c.endMs > lastEnd) lastEnd = c.endMs;
  }
  return out;
}

/// The warnings counted by code.
Map<String, int> warningCounts(List<CaptionWarning> w) {
  final m = <String, int>{};
  for (final x in w) {
    m[x.code] = (m[x.code] ?? 0) + 1;
  }
  return m;
}
