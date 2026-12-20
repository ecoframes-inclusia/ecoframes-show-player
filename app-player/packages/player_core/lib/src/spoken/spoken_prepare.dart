// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Spoken subtitles made by the laptop (0.56.0): one film's preparation, from its text to its spoken version: the lines
/// (Describa's reader pair, else the item's subtitle list in the language), the free phone place, the voices, the track.
/// Every step that cannot be done ends in a reason, never in a version that could change how the film plays.
library;

import 'dart:convert';
import 'dart:io';

import '../show/show.dart';
import '../tracks/track_names.dart';
import '../tracks/track_rules.dart';
import 'reading_delay.dart';
import 'spoken_lines.dart';
import 'spoken_track.dart';
import 'spoken_version.dart';
import 'spoken_voices.dart';

/// The film's audio tracks (mpv numbers an extra file's track after them) and its length, from ffprobe; null when it
/// cannot be read.
Future<({int audioTracks, double durationS})?> probeForSpoken(String ffprobe, String film) async {
  try {
    final r = await Process.run(ffprobe, ['-v', 'error', '-show_entries', 'stream=codec_type:format=duration', '-of', 'json', film],
        stdoutEncoding: utf8);
    if (r.exitCode != 0) return null;
    final j = jsonDecode('${r.stdout}');
    if (j is! Map) return null;
    final streams = j['streams'] is List ? j['streams'] as List : const [];
    final n = streams.where((s) => s is Map && s['codec_type'] == 'audio').length;
    final d = double.tryParse('${(j['format'] as Map?)?['duration'] ?? ''}');
    if (d == null || d <= 0) return null;
    return (audioTracks: n, durationS: d);
  } on ProcessException {
    return null;
  } on FormatException {
    return null;
  }
}

/// The spoken version's name and program info: the rules' (`EL - SUB`), the Greek words in Greek.
({String name, String programInfo}) spokenNaming(String lang, TrackRules? rules) {
  final code = lang.length >= 2 ? lang.substring(0, 2).toUpperCase() : lang.toUpperCase();
  final name = rules == null ? '$code - SUB' : roledNameOf(spokenRole, lang, rules);
  return (name: name, programInfo: lang == 'ell' ? spokenProgramInfoEl : 'Spoken subtitles');
}

/// The item's subtitle file in [lang] (its chosen files, by the language in the file name), for a film without a
/// reader pair.
String? subtitleFileIn(List<String> files, String lang) {
  for (final f in files) {
    final n = f.toLowerCase().split(RegExp(r'[\\/]')).last;
    if (!n.endsWith('.srt')) continue;
    if (n.contains('.$lang.') && !RegExp(r'\.(sdh|forced|ad|easy|reader|dub)\.').hasMatch(n)) return f;
  }
  return null;
}

/// One film's preparation: [film] the item's film resolved, [raw] its `film_tracks` (as the show file has it),
/// [size] the film's size now. The status says what came of it; [SpokenBuildException]s end as a reason.
/// 0.56.1: the reading delay is [fixedDelayS] (Settings), else measured by [delays] on the film's clear-dialogue or
/// original version, else [readingDelayFallbackS].
Future<SpokenStatus> prepareSpokenVersion({
  required ShowItem item,
  required String film,
  required Object? raw,
  required int? size,
  required SpokenBuilder builder,
  required String lang,
  required Map<String, String> table,
  required ({int audioTracks, double durationS})? info,
  List<String> subtitleFiles = const [],
  TrackRules? rules,
  ReadingDelayFinder? delays,
  double? fixedDelayS,
  bool second = false,
  bool afterFirst = false,
}) async {
  if (info == null) return const SpokenStatus.notReady('probe');
  // 0.57.8 ([second]: the second language): the next free phone place after the first's ([afterFirst]: the first
  // language's version is ready); only Describa's reader file (`<film_id>.<lang>.reader.srt`: the lines to speak
  // only), never the whole subtitle list
  final place = spokenPlaceOf(raw, audioTracks: info.audioTracks, skip: second && afterFirst ? 1 : 0);
  if (place.place == null) return SpokenStatus.notReady(place.why!);
  final script = second ? SpokenScript.find(film, lang) : SpokenScript.find(film, lang, subtitles: subtitleFileIn(subtitleFiles, lang));
  if (script == null || script.lines.isEmpty) return const SpokenStatus.notReady('no_text');
  // (0.57.8: the table's voices in the language read; Greek as it is)
  final voices = assignVoices(script.lines, script.voices, voiceTableFor(table, builder.provider.id, lang), builder.provider.id);
  try {
    final delay = fixedDelayS != null
        ? ReadingDelay.fixed(snapReadingDelay(fixedDelayS))
        : delays == null
            ? const ReadingDelay.fallback('no_player')
            : await delays.find(film: film, aid: dialogueAidOf(raw), lines: script.lines);
    final track = await builder.build(film, script, voices, filmS: info.durationS, delay: delay);
    final n = spokenNaming(lang, rules);
    return SpokenStatus.ready(SpokenVersion(
        film: item.film, size: size, track: track, place: place.place!, name: n.name, programInfo: n.programInfo, filmAudioTracks: info.audioTracks));
  } on SpokenBuildException catch (e) {
    return SpokenStatus.notReady(e.code);
  } on FileSystemException {
    return const SpokenStatus.notReady('disk');
  }
}
