// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Subtitle text as media's recogniser reads it (tools/media/tracks.py: parse_cues, text_language,
/// text_kind, subtitle_quality, sidecar names): the language from the letters and common words, SDH
/// from sound tags, the delivery specification's limits, and sidecar files such as `film.ell.sdh.srt`.
library;

import 'dart:convert';
import 'dart:io';

import 'owner_files.dart';
import 'track_rules.dart';

/// One subtitle: start and end in seconds, its text lines without tags.
typedef TextCue = (double start, double end, List<String> lines);

final _cueTime = RegExp(r'(\d+):(\d\d):(\d\d)[,.](\d{3})\s*-->\s*(\d+):(\d\d):(\d\d)[,.](\d{3})');
final _cueTimeShort = RegExp(r'(?<![\d:])(\d\d):(\d\d)[.](\d{3})\s*-->\s*(\d\d):(\d\d)[.](\d{3})');
final _blockSplit = RegExp(r'\n\s*\n');
final _tags = RegExp(r'<[^>]+>|\{[^}]*\}');

/// The cues of an SRT or WebVTT text (ASS is turned into SRT by ffmpeg first).
List<TextCue> parseCues(String text) {
  final cues = <TextCue>[];
  final t = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  for (final b in t.split(_blockSplit)) {
    final lines = [for (final x in b.split('\n')) if (x.trim().isNotEmpty) x];
    for (var i = 0; i < lines.length; i++) {
      final ln = lines[i];
      double start, end;
      final m = _cueTime.firstMatch(ln);
      if (m != null) {
        final g = [for (var k = 1; k <= 8; k++) int.parse(m[k]!)];
        start = g[0] * 3600 + g[1] * 60 + g[2] + g[3] / 1000;
        end = g[4] * 3600 + g[5] * 60 + g[6] + g[7] / 1000;
      } else {
        final s = _cueTimeShort.firstMatch(ln);
        if (s == null) continue;
        final g = [for (var k = 1; k <= 6; k++) int.parse(s[k]!)];
        start = g[0] * 60 + g[1] + g[2] / 1000;
        end = g[3] * 60 + g[4] + g[5] / 1000;
      }
      final body = [
        for (final x in lines.sublist(i + 1))
          if (x.replaceAll(_tags, '').trim().isNotEmpty) x.replaceAll(_tags, '').trim(),
      ];
      cues.add((start, end, body));
      break;
    }
  }
  return cues;
}

final _letter = uRe(r'\p{L}');
final _textWords = uRe("[\\p{L}\\p{N}_']+");

bool _greek(int c) => (c >= 0x370 && c <= 0x3FF) || (c >= 0x1F00 && c <= 0x1FFF);
bool _cyrillic(int c) => c >= 0x400 && c <= 0x4FF;

/// (language, weight, why) of subtitle text without a language tag: Greek letters, or the common
/// words of a Latin-script language.
(String?, double, String) textLanguage(List<TextCue> cues, TrackRules rules) {
  final (lang, w, why, _) = textLanguageHow(cues, rules);
  return (lang, w, why);
}

/// [textLanguage] and how it was told (rules 1.3, tracks.py `text_language(method=True)`): `script`
/// (Greek letters) or `words` (common words), null when not told.
(String?, double, String, String?) textLanguageHow(List<TextCue> cues, TrackRules rules) {
  final text = cues.map((c) => c.$3.join(' ')).join(' ');
  final letters = [for (final r in text.runes) if (_letter.hasMatch(String.fromCharCode(r))) r];
  if (letters.length < 10) return (null, 0.0, 'too little text to tell its language', null);
  final greek = letters.where(_greek).length;
  final cyr = letters.where(_cyrillic).length;
  final n = letters.length;
  final w = n >= 200 ? rules.w('language_text') : rules.w('language_text_weak');
  if (greek / n > 0.6) return ('ell', w, 'the text is in Greek letters ($greek of $n)', 'script');
  if (cyr / n > 0.6) {
    return (null, 0.0, 'the text is in Cyrillic letters (Russian, Bulgarian, Ukrainian, Serbian ...): not told apart', null);
  }
  final words = [for (final m in _textWords.allMatches(fold(text))) m[0]!];
  final hits = <String, int>{};
  final sw = (rules.r['text_languages']! as Map<String, Object?>)['stopwords']! as Map<String, Object?>;
  for (final e in sw.entries) {
    final s = {for (final x in e.value! as List) fold(x as String)};
    hits[e.key] = words.where(s.contains).length;
  }
  final ranked = hits.entries.toList();
  stableSort(ranked, (a, b) => b.value.compareTo(a.value));
  if (ranked.isNotEmpty && ranked[0].value >= 5 && ranked[0].value >= 2 * (ranked.length > 1 && ranked[1].value > 1 ? ranked[1].value : 1)) {
    return (ranked[0].key, w, 'the text uses ${rules.nameEn(ranked[0].key)} words (${ranked[0].value} common ones)', 'words');
  }
  return (null, 0.0, 'Latin letters, language not clear from the words', null);
}

final _soundTag = uRe(r"\[[^\]]+\]|\([A-ZΑ-Ω][^)]*\)|♪|♫|^[A-ZΑ-ΩΆ-Ώ][A-ZΑ-ΩΆ-Ώ .'-]{1,30}:", multiLine: true);

/// (kind, why): `sdh` when enough cues carry sound tags or SPEAKER: labels, `full` when none do, null
/// with too few cues.
(String?, String) textKind(List<TextCue> cues, TrackRules rules) {
  final cfg = rules.subtitleKindsRules['text_sdh']! as Map<String, Object?>;
  final minCues = (cfg['min_cues']! as num).toInt();
  if (cues.length < minCues) return (null, '${cues.length} cues: too few to tell SDH from the text');
  final tagged = cues.where((c) => _soundTag.hasMatch(c.$3.join('\n'))).length;
  final share = tagged / cues.length;
  if (share >= (cfg['min_share']! as num).toDouble()) {
    return ('sdh', '${pyRound(100 * share)} % of ${cues.length} cues carry sound tags or speaker names');
  }
  return ('full', 'no sound tags in ${cues.length} cues');
}

/// The delivery specification's subtitle limits (section 6): counts of cues over 2 lines, over 42
/// characters a line, over 17 characters a second, under 1 s.
Map<String, int> subtitleQuality(List<TextCue> cues) {
  final q = {'cues': cues.length, 'over_2_lines': 0, 'over_42_chars': 0, 'over_17_cps': 0, 'under_1s': 0};
  for (final (start, end, lines) in cues) {
    final d = end - start > 0.001 ? end - start : 0.001;
    if (lines.length > 2) q['over_2_lines'] = q['over_2_lines']! + 1;
    if (lines.any((x) => x.runes.length > 42)) q['over_42_chars'] = q['over_42_chars']! + 1;
    if (lines.fold<int>(0, (a, x) => a + x.runes.length) / d > 17) q['over_17_cps'] = q['over_17_cps']! + 1;
    if (d < 1.0) q['under_1s'] = q['under_1s']! + 1;
  }
  return q;
}

/// Python's round() to an integer: halves to even.
int pyRound(double x) {
  final f = x.floorToDouble();
  final d = x - f;
  if (d > 0.5) return f.toInt() + 1;
  if (d < 0.5) return f.toInt();
  return f.toInt().isEven ? f.toInt() : f.toInt() + 1;
}

/// A stable sort (Dart's List.sort is not): Python's sorted() keeps equal items in their order.
void stableSort<T>(List<T> list, int Function(T a, T b) compare) {
  final idx = [for (var i = 0; i < list.length; i++) (i, list[i])];
  idx.sort((a, b) {
    final c = compare(a.$2, b.$2);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  for (var i = 0; i < idx.length; i++) {
    list[i] = idx[i].$2;
  }
}

// ---- the bytes of a subtitle file -----------------------------------------------------------------

/// Windows-1253 (Greek) bytes 0x80..0xFF; 0xFFFD where the code page has none.
const _cp1253 = [
  0x20AC, 0xFFFD, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0xFFFD, 0x2030, 0xFFFD, 0x2039, 0xFFFD, 0xFFFD, 0xFFFD, 0xFFFD, //
  0xFFFD, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0xFFFD, 0x2122, 0xFFFD, 0x203A, 0xFFFD, 0xFFFD, 0xFFFD, 0xFFFD,
  0x00A0, 0x0385, 0x0386, 0x00A3, 0x00A4, 0x00A5, 0x00A6, 0x00A7, 0x00A8, 0x00A9, 0xFFFD, 0x00AB, 0x00AC, 0x00AD, 0x00AE, 0x2015,
  0x00B0, 0x00B1, 0x00B2, 0x00B3, 0x0384, 0x00B5, 0x00B6, 0x00B7, 0x0388, 0x0389, 0x038A, 0x00BB, 0x038C, 0x00BD, 0x038E, 0x038F,
  0x0390, 0x0391, 0x0392, 0x0393, 0x0394, 0x0395, 0x0396, 0x0397, 0x0398, 0x0399, 0x039A, 0x039B, 0x039C, 0x039D, 0x039E, 0x039F,
  0x03A0, 0x03A1, 0xFFFD, 0x03A3, 0x03A4, 0x03A5, 0x03A6, 0x03A7, 0x03A8, 0x03A9, 0x03AA, 0x03AB, 0x03AC, 0x03AD, 0x03AE, 0x03AF,
  0x03B0, 0x03B1, 0x03B2, 0x03B3, 0x03B4, 0x03B5, 0x03B6, 0x03B7, 0x03B8, 0x03B9, 0x03BA, 0x03BB, 0x03BC, 0x03BD, 0x03BE, 0x03BF,
  0x03C0, 0x03C1, 0x03C2, 0x03C3, 0x03C4, 0x03C5, 0x03C6, 0x03C7, 0x03C8, 0x03C9, 0x03CA, 0x03CB, 0x03CC, 0x03CD, 0x03CE, 0xFFFD,
];

String decodeCp1253(List<int> bytes) =>
    String.fromCharCodes([for (final b in bytes) b < 0x80 ? b : _cp1253[b - 0x80]]);

/// (text, utf8): a subtitle file's bytes as UTF-8 (a BOM dropped), else as Windows Greek (utf8 false).
(String, bool) decodeSubtitleBytes(List<int> raw) {
  var bytes = raw;
  if (bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) bytes = bytes.sublist(3);
  try {
    return (utf8.decode(bytes), true);
  } on FormatException {
    return (decodeCp1253(raw), false);
  }
}

// ---- sidecar files ------------------------------------------------------------------------------------

String baseName(String path) => path.split(RegExp(r'[\\/]')).last;

String _stem(String name) {
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}

/// The subtitle files next to [film] named like it (`Title_2026.ell.srt`, `Title_2026.ell.sdh.srt`,
/// `.eng.forced.srt`, `.gre.hi.srt`, ...), in name order.
///
/// 0.51.0 (P17): with rules 1.11 (owner_folders) tracks.py's find_sidecars of our import
/// ([findOwnerSidecars]: FINAL\, subtitles\, script\, dub\; alternatives, copies and twins left out, into
/// [skipped]).
List<String> findSidecars(String film, TrackRules rules, {List<SkippedSidecar>? skipped}) {
  if (hasOwnerFolders(rules)) return findOwnerSidecars(film, rules, skipped: skipped);
  final f = File(film).absolute;
  final dir = f.parent;
  final base = _stem(baseName(f.path));
  final exts = rules.strings(rules.subtitleKindsRules['sidecar_extensions']);
  final names = <String>[];
  try {
    for (final e in dir.listSync()) {
      if (e is! File) continue;
      final n = baseName(e.path);
      if (exts.any((x) => n.toLowerCase().endsWith(x)) && n.startsWith('$base.')) names.add(n);
    }
  } on FileSystemException {
    return const [];
  }
  names.sort();
  return [for (final n in names) '${dir.path}${Platform.pathSeparator}$n'];
}

final _codeLike = RegExp(r'^[a-z]{2,3}(-[a-z0-9]+)*$');

/// What a sidecar's name says: (language, kind, default, reasons, extension).
(String?, String?, bool, List<String>, String) sidecarNameInfo(String path, TrackRules rules) {
  final parts = baseName(path).split('.');
  final ext = parts.length > 1 ? parts.last : '';
  final words = parts.length > 2 ? parts.sublist(1, parts.length - 1) : const <String>[];
  String? lang, kind;
  var isDefault = false;
  final why = <String>[];
  final ft = rules.subtitleKindsRules['file_tags']! as Map<String, Object?>;
  final sdh = rules.strings(ft['sdh']), forced = rules.strings(ft['forced']), dflt = rules.strings(ft['default']);
  for (final wd in words) {
    final lw = wd.toLowerCase();
    final (t, how) = rules.language(wd);
    if (t != null && lang == null && (rules.langEntry(t) != null || _codeLike.hasMatch(lw))) {
      if (rules.langEntry(t) != null) {
        lang = t;
        why.add("file name: '.$wd.' ${how.replaceAll("language tag '${wd.replaceAll('_', '-')}' ", '')}");
        continue;
      }
    }
    if (sdh.contains(lw)) {
      kind = 'sdh';
      why.add("file name: '.$wd.' = SDH");
    } else if (forced.contains(lw)) {
      kind = 'forced';
      why.add("file name: '.$wd.' = forced");
    } else if (dflt.contains(lw)) {
      isDefault = true;
    }
  }
  return (lang, kind, isDefault, why, ext.toLowerCase());
}
