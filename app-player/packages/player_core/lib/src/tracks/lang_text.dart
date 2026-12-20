// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// media's rules 1.9 subtitle text (tools/media/tracks.py: parse_cues, speaker_label, subtitle_words,
/// text_language_detail, text_kind_detail, decode_subtitle_bytes, sidecar_name_info, sidecar_name_variants):
/// the language of a subtitle from its letters and common words with integer naive-Bayes costs
/// (tools/media/lang_profiles.json), SDH and forced subtitles from the text, and the code page of a file
/// that is not UTF-8. Every count is an integer, so the answers match tracks.py field for field (tests:
/// lang_text_parity_test.dart against tools/media/lang_vectors.json). 0.51.0 (P17): rules 1.10's on-screen text in
/// brackets, short files and sparse SDH (bracket_is_caption), forced and AD subtitles from the other tracks
/// (sibling_kind_detail) and the sidecar kinds ad, dub and orig. Python's view of each code point
/// (letters, marks, capitals, white space, NFC) comes from text_tables.dart, its code pages from
/// code_pages.dart (app-player/tools/make_text_tables.py).
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'code_pages.dart';
import 'subtitle_text.dart' show stableSort;
import 'text_tables.dart';
import 'track_rules.dart';

// ---- Python's view of a code point -------------------------------------------------------------------

int _bits(int cp) {
  var lo = 0, hi = charRunStarts.length - 1;
  while (lo < hi) {
    final mid = (lo + hi + 1) >> 1;
    if (charRunStarts[mid] <= cp) {
      lo = mid;
    } else {
      hi = mid - 1;
    }
  }
  return charRunBits[lo];
}

/// unicodedata.category(ch)[0] == 'L'.
bool pyIsLetter(int cp) => _bits(cp) & 1 != 0;

/// unicodedata.category(ch)[0] == 'M'.
bool pyIsMark(int cp) => _bits(cp) & 2 != 0;

/// unicodedata.category(ch) == 'Nd'.
bool pyIsNd(int cp) => _bits(cp) & 4 != 0;

bool _isOdd(int cp) => _bits(cp) & 8 != 0;

/// tracks.py _is_upper: a cased capital (its lower case differs).
bool pyIsUpper(int cp) => _bits(cp) & 16 != 0;

/// tracks.py _is_lower: its upper case differs.
bool pyIsLower(int cp) => _bits(cp) & 32 != 0;

/// str.isspace().
bool pyIsSpace(int cp) => _bits(cp) & 64 != 0;

bool _isDigit(int cp) => _bits(cp) & 128 != 0;

final Map<int, int> _lowerMap = () {
  final m = <int, int>{};
  for (var i = 0; i + 1 < lowerPairs.length; i += 2) {
    m[lowerPairs[i]] = lowerPairs[i + 1];
  }
  return m;
}();

const _lcFold = {0x3C2: 0x3C3, 0x15F: 0x219, 0x163: 0x21B}; // ς -> σ, ş -> ș, ţ -> ț

/// tracks.py _lc: lower case of one code point, one code point long; final sigma as sigma; s and t
/// with a cedilla as with a comma below.
int pyLc(int cp) {
  final lo = _lowerMap[cp] ?? cp;
  return _lcFold[lo] ?? lo;
}

/// str.strip() (Python's white space).
List<int> _strip(List<int> s) {
  var a = 0, b = s.length;
  while (a < b && pyIsSpace(s[a])) {
    a++;
  }
  while (b > a && pyIsSpace(s[b - 1])) {
    b--;
  }
  return s.sublist(a, b);
}

String pyStrip(String s) => String.fromCharCodes(_strip(s.runes.toList()));

/// str.split() without a separator.
List<List<int>> _split(List<int> s) {
  final out = <List<int>>[];
  var cur = <int>[];
  for (final c in s) {
    if (pyIsSpace(c)) {
      if (cur.isNotEmpty) out.add(cur);
      cur = <int>[];
    } else {
      cur.add(c);
    }
  }
  if (cur.isNotEmpty) out.add(cur);
  return out;
}

List<int> _lstrip(List<int> s, Set<int> chars) {
  var a = 0;
  while (a < s.length && chars.contains(s[a])) {
    a++;
  }
  return s.sublist(a);
}

List<int> _rstrip(List<int> s, Set<int> chars) {
  var b = s.length;
  while (b > 0 && chars.contains(s[b - 1])) {
    b--;
  }
  return s.sublist(0, b);
}

// ---- NFC -----------------------------------------------------------------------------------------

final Map<int, List<int>> _decomp = () {
  final m = <int, List<int>>{};
  var i = 0;
  while (i < canonicalDecompositions.length) {
    final cp = canonicalDecompositions[i], n = canonicalDecompositions[i + 1];
    m[cp] = canonicalDecompositions.sublist(i + 2, i + 2 + n);
    i += 2 + n;
  }
  return m;
}();

final Map<int, int> _ccc = () {
  final m = <int, int>{};
  for (var i = 0; i + 1 < combiningClasses.length; i += 2) {
    m[combiningClasses[i]] = combiningClasses[i + 1];
  }
  return m;
}();

final Map<int, int> _comp = () {
  final m = <int, int>{};
  for (var i = 0; i + 2 < compositions.length; i += 3) {
    m[compositions[i] * 0x110000 + compositions[i + 1]] = compositions[i + 2];
  }
  return m;
}();

const _sBase = 0xAC00, _lBase = 0x1100, _vBase = 0x1161, _tBase = 0x11A7;
const _lCount = 19, _vCount = 21, _tCount = 28, _nCount = _vCount * _tCount, _sCount = _lCount * _nCount;

int _cccOf(int cp) => _ccc[cp] ?? 0;

int? _compose(int a, int b) {
  if (a >= _lBase && a < _lBase + _lCount && b >= _vBase && b < _vBase + _vCount) {
    return _sBase + ((a - _lBase) * _vCount + (b - _vBase)) * _tCount;
  }
  if (a >= _sBase && a < _sBase + _sCount && (a - _sBase) % _tCount == 0 && b > _tBase && b < _tBase + _tCount) {
    return a + (b - _tBase);
  }
  return _comp[a * 0x110000 + b];
}

/// unicodedata.normalize('NFC', s) for a list of code points.
List<int> nfcRunes(List<int> s) {
  final d = <int>[];
  for (final cp in s) {
    if (cp >= _sBase && cp < _sBase + _sCount) {
      final si = cp - _sBase;
      d.add(_lBase + si ~/ _nCount);
      d.add(_vBase + (si % _nCount) ~/ _tCount);
      if (si % _tCount != 0) d.add(_tBase + si % _tCount);
    } else {
      final x = _decomp[cp];
      if (x == null) {
        d.add(cp);
      } else {
        d.addAll(x);
      }
    }
  }
  // Canonical order: marks between two starters sorted by class, stable.
  for (var i = 1; i < d.length; i++) {
    final c = _cccOf(d[i]);
    if (c == 0) continue;
    var j = i;
    while (j > 0 && _cccOf(d[j - 1]) > c) {
      final t = d[j - 1];
      d[j - 1] = d[j];
      d[j] = t;
      j--;
    }
  }
  if (d.isEmpty) return d;
  final out = <int>[d[0]];
  var starterPos = 0;
  var starter = d[0];
  var lastClass = _cccOf(starter) == 0 ? 0 : 256;
  for (var i = 1; i < d.length; i++) {
    final ch = d[i];
    final cls = _cccOf(ch);
    final c = (lastClass < cls || lastClass == 0) ? _compose(starter, ch) : null;
    if (c != null) {
      out[starterPos] = c;
      starter = c;
      continue;
    }
    if (cls == 0) {
      starterPos = out.length;
      starter = ch;
    }
    lastClass = cls;
    out.add(ch);
  }
  return out;
}

String nfc(String s) => String.fromCharCodes(nfcRunes(s.runes.toList()));

// ---- small Python helpers -----------------------------------------------------------------------

int _fdiv(int a, int b) {
  final q = a ~/ b;
  return (a % b != 0 && (a < 0) != (b < 0)) ? q - 1 : q;
}

/// Python's round() to an integer (halves to even).
int _pyRound(double x) {
  final f = x.floorToDouble();
  final d = x - f;
  if (d > 0.5) return f.toInt() + 1;
  if (d < 0.5) return f.toInt();
  return f.toInt().isEven ? f.toInt() : f.toInt() + 1;
}

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1).toLowerCase();

String _two(int n) => n.toString().padLeft(2, '0');

// ---- cues -------------------------------------------------------------------------------------------

/// One subtitle: start and end in seconds, its text lines.
typedef LangCue = (double start, double end, List<String> lines);

final _cueTime = RegExp(r'(\d+):(\d\d):(\d\d)(?:[,.](\d{3}))?\s*-?->\s*(\d+):(\d\d):(\d\d)(?:[,.](\d{3}))?');
final _cueTimeShort = RegExp(r'(?<![\d:])(\d\d):(\d\d)[.](\d{3})\s*-?->\s*(\d\d):(\d\d)[.](\d{3})');
final _tagRe = RegExp(r'<[^>]+>|\{[^}]*\}');

/// Python's `\s` (str.isspace) as a character class.
final String _pyWs = () {
  final b = StringBuffer('[');
  int? start;
  for (var cp = 0; cp <= 0x3000 + 1; cp++) {
    final sp = cp <= 0x3000 && pyIsSpace(cp);
    if (sp && start == null) start = cp;
    if (!sp && start != null) {
      final end = cp - 1;
      b.write(end == start ? '\\u{${start.toRadixString(16)}}' : '\\u{${start.toRadixString(16)}}-\\u{${end.toRadixString(16)}}');
      start = null;
    }
  }
  b.write(']');
  return b.toString();
}();

final _blockSplit = RegExp('\\n$_pyWs*\\n', unicode: true);

(double, double)? _cueTimeOf(String ln) {
  final m = _cueTime.firstMatch(ln);
  if (m != null) {
    final g = [for (var k = 1; k <= 8; k++) int.parse(m[k] ?? '0')];
    return (g[0] * 3600 + g[1] * 60 + g[2] + g[3] / 1000, g[4] * 3600 + g[5] * 60 + g[6] + g[7] / 1000);
  }
  final s = _cueTimeShort.firstMatch(ln);
  if (s != null) {
    final g = [for (var k = 1; k <= 6; k++) int.parse(s[k]!)];
    return (g[0] * 60 + g[1] + g[2] / 1000, g[3] * 60 + g[4] + g[5] / 1000);
  }
  return null;
}

bool _isBlank(String x) => _strip(x.runes.toList()).isEmpty;

/// tracks.py parse_cues (rules 1.9): the cues of an SRT or WebVTT text; '->' arrows, an end without
/// milliseconds, a blank line between the timing and its text. With [keepTags] the lines keep their
/// `<...>` and `{...}` tags (WebVTT's `<v Name>` is SDH evidence).
List<LangCue> parseCuesText(String text, {bool keepTags = false}) {
  final cues = <LangCue>[];
  final t = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final blocks = [
    for (final b in t.split(_blockSplit)) [for (final x in b.split('\n')) if (!_isBlank(x)) x],
  ];
  for (var k = 0; k < blocks.length; k++) {
    final lines = blocks[k];
    for (var i = 0; i < lines.length; i++) {
      final se = _cueTimeOf(lines[i]);
      if (se == null) continue;
      var rest = lines.sublist(i + 1);
      if (rest.isEmpty && k + 1 < blocks.length) {
        final nxt = blocks[k + 1];
        if (nxt.isNotEmpty && !nxt.any((x) => _cueTimeOf(x) != null) && !(nxt.length == 1 && _isDigits(nxt[0]))) {
          rest = nxt;
        }
      }
      final body = [for (final x in rest) pyStrip(keepTags ? x : x.replaceAll(_tagRe, ''))];
      cues.add((se.$1, se.$2, [for (final x in body) if (x.isNotEmpty) x]));
      break;
    }
  }
  return cues;
}

bool _isDigits(String s) {
  final r = _strip(s.runes.toList());
  return r.isNotEmpty && r.every(_isDigit);
}

// ---- the writing systems --------------------------------------------------------------------------

const _apostrophes = "'’ʼ‘`´";
const _notes = '♪♫♬♩';
const _dashes = '-‐‑‒–—―';
const _sentenceEnd = '.!?;…;؟۔।。！？';
const _closers = '"\'»”’)]」』';
final _brackets = RegExp('\\[[^\\]\\n]*\\]|\\([^)\\n]*\\)|（[^）\\n]*）|［[^］\\n]*］|【[^】\\n]*】', unicode: true);

final Set<int> _apos = _apostrophes.runes.toSet();
final Set<int> _dashSet = _dashes.runes.toSet();
final Set<int> _dashSpace = {..._dashes.runes, 0x20};
final Set<int> _endSet = _sentenceEnd.runes.toSet();
final Set<int> _closerSet = _closers.runes.toSet();
const _apo = 0x27;

class _Scripts {
  _Scripts(TrackRules rules) : m = rules19(rules) {
    final rng = <(int, int, String)>[];
    for (final s in (m['scripts']! as List).cast<Map<String, Object?>>()) {
      by[s['name']! as String] = s;
      for (final r in (s['ranges']! as List)) {
        final l = r as List;
        rng.add(((l[0] as num).toInt(), (l[1] as num).toInt(), s['name']! as String));
      }
      final sy = (s['group'] ?? s['name'])! as String;
      if (!order.contains(sy)) order.add(sy);
    }
    rng.sort((a, b) {
      final c = a.$1.compareTo(b.$1);
      if (c != 0) return c;
      final d = a.$2.compareTo(b.$2);
      return d != 0 ? d : a.$3.compareTo(b.$3);
    });
    this.rng = rng;
    weights = {for (final e in (m['system_weights']! as Map<String, Object?>).entries) e.key: (e.value! as num).toInt()};
  }

  final Map<String, Object?> m;
  late final List<(int, int, String)> rng;
  final by = <String, Map<String, Object?>>{};
  final order = <String>[];
  late final Map<String, int> weights;
  final _sysCache = <int, String>{};

  String script(int o) {
    var lo = 0, hi = rng.length; // bisect_right on the starts
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (o < rng[mid].$1) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    final i = lo - 1;
    return i >= 0 && o <= rng[i].$2 ? rng[i].$3 : 'other';
  }

  String system(String script) {
    final s = by[script];
    return s == null ? 'other' : (s['group'] ?? script) as String;
  }

  String systemOf(int cp) => _sysCache.putIfAbsent(cp, () => system(script(cp)));

  int weight(String system) => weights[system] ?? 1;

  int orderIndex(String s) => order.indexOf(s);
}

/// The rules' text_languages.method_1_9.
Map<String, Object?> rules19(TrackRules rules) =>
    ((rules.r['text_languages']! as Map<String, Object?>)['method_1_9']! as Map<String, Object?>);

/// Whether the rules have 1.9's text method (tracks_rules.json 1.9 and lang_profiles.json beside it).
bool hasRules19(TrackRules rules) {
  final tl = rules.r['text_languages'];
  return tl is Map<String, Object?> && tl['method_1_9'] is Map<String, Object?> && rules.profiles != null;
}

/// tracks.py speaker_label: (name, end, caps) of a label at the start of a line ('JOHN:', 'Mary
/// Smith:', 'ΜΑΡΙΑ:'), else null; [end] is in code points.
(String, int, bool)? speakerLabel(String line) => _speakerLabel(line.runes.toList());

(String, int, bool)? _speakerLabel(List<int> line) {
  final a = line.indexOf(0x3A), b = line.indexOf(0xFF1A);
  final ends = [if (a >= 0) a, if (b >= 0) b];
  if (ends.isEmpty) return null;
  final i = ends.reduce((x, y) => x < y ? x : y);
  final name = _strip(line.sublist(0, i));
  final words = _split(name);
  if (i > 30 || words.isEmpty || words.length > 3 || name.any((ch) => !(pyIsLetter(ch) || " .'-".runes.contains(ch)))) {
    return null;
  }
  final cased = [for (final ch in name) if (pyIsUpper(ch) || pyIsLower(ch)) ch];
  if (cased.length < 2 || !words.every((w) => pyIsUpper(w[0]))) return null;
  return (String.fromCharCodes(name), i + 1, !cased.any(pyIsLower));
}

/// One word: lower case, its letters, first letter, system.
typedef _Chunk = (String word, int letters, int first, String system);

List<_Chunk> _chunkWords(List<int> cps, _Scripts sc) {
  final out = <_Chunk>[];
  var cur = <int>[];
  var first = 0;
  var sy = '';
  void flush() {
    out.add((String.fromCharCodes(cur), cur.where((x) => x != _apo).length, first, sy));
    cur = <int>[];
  }

  for (var i = 0; i < cps.length; i++) {
    final ch = cps[i];
    if (pyIsLetter(ch)) {
      final s = sc.systemOf(ch);
      if (cur.isNotEmpty && s != sy) flush();
      if (cur.isEmpty) {
        first = ch;
        sy = s;
      }
      cur.add(pyLc(ch));
    } else if (pyIsMark(ch)) {
      continue;
    } else if (_apos.contains(ch) && cur.isNotEmpty && i + 1 < cps.length && pyIsLetter(cps[i + 1])) {
      cur.add(_apo);
    } else if (cur.isNotEmpty) {
      flush();
    }
  }
  if (cur.isNotEmpty) flush();
  return out;
}

/// A cleaned word: (word, letters, weight, system).
typedef TextWord = (String word, int letters, int weight, String system);

/// tracks.py subtitle_words (rules 1.9 step 1): per cue its words; brackets, music notes, a speaker
/// label at a line's start and chunks with a digit, a URL or an e-mail address taken out; a capitalised
/// word inside a sentence weighs 'name'.
List<List<TextWord>> subtitleWords(List<LangCue> cues, TrackRules rules) => _subtitleWords(cues, _Scripts(rules));

List<List<TextWord>> _subtitleWords(List<LangCue> cues, _Scripts sc) {
  final wt = (sc.m['weights']! as Map<String, Object?>);
  final wName = (wt['name']! as num).toInt(), wNormal = (wt['normal']! as num).toInt();
  final out = <List<TextWord>>[];
  var start = true;
  for (final c in cues) {
    final words = <TextWord>[];
    for (final line in c.$3) {
      var str = nfc(line).replaceAll(_brackets, ' ');
      for (final n in _notes.runes) {
        str = str.replaceAll(String.fromCharCode(n), ' ');
      }
      var s = _strip(str.runes.toList());
      if (s.isNotEmpty && _dashSet.contains(s[0])) {
        start = true;
        s = _lstrip(s, _dashSpace);
      }
      final lab = _speakerLabel(s);
      if (lab != null) {
        s = s.sublist(lab.$2);
        start = true;
      }
      final cased = [for (final ch in s) if (pyIsUpper(ch) || pyIsLower(ch)) ch];
      final caps = cased.length >= 4 && !cased.any(pyIsLower);
      for (final chunk in _split(s)) {
        final cs = String.fromCharCodes(chunk);
        final low = String.fromCharCodes([for (final x in chunk.take(4)) _lowerMap[x] ?? x]);
        if (!(chunk.any(pyIsNd) || cs.contains('://') || cs.contains('@') || low.startsWith('www.'))) {
          for (final (w, n, first, sy) in _chunkWords(chunk, sc)) {
            final name = !start && !caps && pyIsUpper(first);
            words.add((w, n, name ? wName : wNormal, sy));
            start = false;
          }
        }
        final tail = _rstrip(chunk, _closerSet);
        if (tail.isNotEmpty && _endSet.contains(tail.last)) start = true;
      }
    }
    out.add(words);
  }
  return out;
}

// ---- the language of a text -------------------------------------------------------------------------

class _Prof {
  _Prof(Map<String, Object?> p)
      : w = _ints(p['w']),
        t = _ints(p['t']),
        l = _ints(p['l']),
        wu = (p['wu']! as num).toInt(),
        tu = (p['tu']! as num).toInt(),
        lu = (p['lu']! as num).toInt(),
        self = (p['self']! as num).toInt(),
        dl = p['dl'] is String ? p['dl']! as String : (p['dl'] is List ? (p['dl']! as List).join() : ''),
        dlRaw = p['dl'],
        dx = (p['dx'] as num?)?.toInt() ?? 0,
        en = p['en'] as String?;

  static Map<String, int> _ints(Object? m) =>
      {for (final e in ((m ?? const {}) as Map<String, Object?>).entries) e.key: (e.value! as num).toInt()};

  final Map<String, int> w, t, l;
  final int wu, tu, lu, self, dx;
  final String dl;
  final Object? dlRaw;
  final String? en;
}

final _profCache = Expando<Map<String, Map<String, _Prof>>>();

Map<String, Map<String, _Prof>> _systems(TrackRules rules) {
  final p = rules.profiles!;
  return _profCache[p] ??= {
    for (final s in (p['systems']! as Map<String, Object?>).entries)
      s.key: {for (final l in (s.value! as Map<String, Object?>).entries) l.key: _Prof(l.value! as Map<String, Object?>)},
  };
}

int _wordCost(String word, _Prof prof, Map<String, Object?> coef) {
  final w = prof.w[word] ?? prof.wu;
  final p = '_$word'.runes.toList()..add(0x5F);
  var t = 0;
  for (var i = 0; i < p.length - 2; i++) {
    t += prof.t[String.fromCharCodes(p.sublist(i, i + 3))] ?? prof.tu;
  }
  var u = 0;
  for (final ch in word.runes) {
    if (ch != _apo) u += prof.l[String.fromCharCode(ch)] ?? prof.lu;
  }
  return (coef['word']! as num).toInt() * w + (coef['tri']! as num).toInt() * t + (coef['letter']! as num).toInt() * u;
}

int _cmpCostLang((int, String) a, (int, String) b) {
  final c = a.$1.compareTo(b.$1);
  return c != 0 ? c : a.$2.compareTo(b.$2);
}

List<(int, String)> _ranked(Map<String, int> costs, List<String> langs) =>
    [for (final lg in langs) (costs[lg]!, lg)]..sort(_cmpCostLang);

int _mi(Map<String, Object?> m, String k) => (m[k]! as num).toInt();

class _Group {
  _Group(this.system, this.langs, this.units, this.letters);
  final String system;
  final List<(int, String)> langs;
  final int units, letters;
  int? unknown, plain, expected;
  (int, int)? hanCommon;
}

/// tracks.py _cue_system (rules 1.9 step 2): a cue's writing system, the non-Latin system with the most weighted
/// letters when it has loan_pct % of them, else the system with the most; null for a cue without words.
String? _cueSystem(List<TextWord> words, _Scripts sc) {
  final wl = <String, int>{};
  for (final (_, n, _, sy) in words) {
    wl[sy] = (wl[sy] ?? 0) + n * sc.weight(sy);
  }
  if (wl.isEmpty) return null;
  final tot = wl.values.fold<int>(0, (a, b) => a + b);
  (int, int, String) key(MapEntry<String, int> e) => (e.value, sc.order.contains(e.key) ? -sc.orderIndex(e.key) : -99, e.key);
  int cmp((int, int, String) a, (int, int, String) b) {
    var c = a.$1.compareTo(b.$1);
    if (c != 0) return c;
    c = a.$2.compareTo(b.$2);
    return c != 0 ? c : a.$3.compareTo(b.$3);
  }

  (int, int, String)? best;
  for (final e in wl.entries) {
    if (e.key == 'latin') continue;
    final x = key(e);
    if (best == null || cmp(x, best) > 0) best = x;
  }
  if (best != null && best.$1 * 100 >= _mi(sc.m, 'loan_pct') * tot) return best.$3;
  (int, int, String)? all;
  for (final e in wl.entries) {
    final x = key(e);
    if (all == null || cmp(x, all) > 0) all = x;
  }
  return all!.$3;
}

/// Whether the rules have 1.12's cues in another language (text_languages.foreign_cues).
bool hasRules112(TrackRules rules) =>
    hasRules19(rules) && (rules.r['text_languages']! as Map<String, Object?>)['foreign_cues'] is Map<String, Object?>;

/// 0.52.1 (P19): tracks.py foreign_cues (rules 1.12): the cues of a subtitle text clearly in another language than
/// [language] (the track's decided language), e.g. a Greek file with German lines left in it (the audience would
/// read them). A cue with a line starting with a note sign (a song line) never counts; another cue counts when its
/// words of normal weight (names never count) hold at least cue_min_letters letters of its writing system and (1)
/// the system is not one of the language's (Latin lines in a Greek file: its best profile language, or the system's
/// own language), or (2) the language has a profile in that system and the cue costs it tau_x100 / 100 per unit more
/// than the cue's best language. Null when the rules cannot tell the language (no script and no profile) or have no
/// 1.12 ([hasRules112]). A map as tracks.py's: language, cues (all), other ([cue number from 1, language or null]),
/// percent (other x 100 ~/ cues), flag (more than foreign_cues.max_pct % of the cues and at least min_cues).
Map<String, Object?>? foreignCues(List<LangCue> cues, String? language, TrackRules rules) {
  if (language == null || language.isEmpty || cues.isEmpty || !hasRules112(rules)) return null;
  final sc = _Scripts(rules);
  final m = sc.m;
  final fc = (rules.r['text_languages']! as Map<String, Object?>)['foreign_cues']! as Map<String, Object?>;
  final systems = _systems(rules);
  final coef = rules.profiles!['coef']! as Map<String, Object?>;
  final cj = m['cjk']! as Map<String, Object?>;
  final own = <String>{}; // the systems the language is written in
  for (final s in (m['scripts']! as List).cast<Map<String, Object?>>()) {
    if (s['language'] == language) own.add((s['group'] ?? s['name'])! as String);
  }
  if (language == cj['japanese'] || language == cj['chinese']) own.add('cjk');
  for (final e in systems.entries) {
    if (e.value.containsKey(language)) own.add(e.key);
  }
  if (own.isEmpty) return null;
  final normal = _mi(m['weights']! as Map<String, Object?>, 'normal');
  final notes = _notes.runes.toSet();
  final other = <List<Object?>>[];
  final cache = <String, Map<String, int>>{};
  final perCue = _subtitleWords(cues, sc);
  for (var k = 0; k < perCue.length; k++) {
    if (cues[k].$3.any((ln) {
      final s = _strip(ln.runes.toList());
      return s.isNotEmpty && notes.contains(s.first);
    })) {
      continue; // a song line (or its description): left in its language on purpose
    }
    final sy = _cueSystem(perCue[k], sc);
    if (sy == null || sy == 'other') continue;
    final ws = [for (final x in perCue[k]) if (x.$4 == sy) x];
    if (ws.fold<int>(0, (a, x) => a + (x.$3 == normal ? x.$2 : 0)) < _mi(m, 'cue_min_letters')) continue;
    final profs = systems[sy];
    String? best;
    if (profs != null && profs.isNotEmpty) {
      final langs = profs.keys.toList()..sort();
      final cc = {for (final lg in langs) lg: 0};
      for (final (w, _, wt, _) in ws) {
        final wc = cache.putIfAbsent('$sy\u0000$w', () => {for (final lg in langs) lg: _wordCost(w, profs[lg]!, coef)});
        for (final lg in langs) {
          cc[lg] = cc[lg]! + wt * wc[lg]!;
        }
      }
      final units = ws.fold<int>(0, (a, x) => a + x.$3 * x.$2);
      final cbest = _ranked(cc, langs).first;
      best = cbest.$2;
      if (own.contains(sy) &&
          (!profs.containsKey(language) || best == language || (cc[language]! - cbest.$1) * 100 < _mi(m, 'tau_x100') * units)) {
        continue;
      }
    } else if (own.contains(sy)) {
      continue;
    } else if (sy == 'cjk') {
      final kana = ws.any((x) => x.$1.runes.any((ch) => sc.script(ch) == 'kana'));
      best = (kana ? cj['japanese'] : cj['chinese']) as String?;
    } else {
      best = sc.by[sy]?['language'] as String?;
    }
    other.add([k + 1, best]);
  }
  final n = cues.length;
  return {
    'language': language,
    'cues': n,
    'other': other,
    'percent': other.length * 100 ~/ n,
    'flag': other.length * 100 > _mi(fc, 'max_pct') * n && other.length >= _mi(fc, 'min_cues'),
  };
}

/// tracks.py text_language_detail (rules 1.9): the language of a subtitle text with its shares,
/// candidates and confidence, as the same JSON-like map.
Map<String, Object?> textLanguageDetail(List<LangCue> cues, TrackRules rules) => _textLanguageDetail(cues, rules, _Scripts(rules));

Map<String, Object?> _textLanguageDetail(List<LangCue> cues, TrackRules rules, _Scripts sc) {
  final m = sc.m;
  final prof = rules.profiles!;
  final systems = _systems(rules);
  final coef = prof['coef']! as Map<String, Object?>;
  final perCue = _subtitleWords(cues, sc);
  final cache = <String, Map<String, int>>{};
  final sysCues = <String, List<(int, List<TextWord>)>>{};
  for (var k = 0; k < perCue.length; k++) {
    final words = perCue[k];
    final sy = _cueSystem(words, sc);
    if (sy == null) continue;
    sysCues.putIfAbsent(sy, () => []).add((k, [for (final x in words) if (x.$4 == sy) x]));
  }
  final letters = <String?, int>{};
  final groups = <String, _Group>{};
  String? variant;
  final han = <String, int>{};
  var total = 0;
  int ord(String s) => sc.order.contains(s) ? sc.orderIndex(s) : 99;
  final sysOrder = sysCues.keys.toList();
  stableSort(sysOrder, (a, b) => ord(a).compareTo(ord(b)));
  final cj = m['cjk']! as Map<String, Object?>;
  for (final sy in sysOrder) {
    final cl = sysCues[sy]!;
    final lw = sc.weight(sy);
    var nSy = 0;
    for (final (_, ws) in cl) {
      for (final (_, n, _, _) in ws) {
        nSy += n * lw;
      }
    }
    total += nSy;
    final profs = systems[sy];
    if (profs != null && profs.isNotEmpty) {
      final langs = profs.keys.toList()..sort();
      final cueCost = <Map<String, int>>[];
      final cueUnits = <int>[], cueLetters = <int>[];
      for (final (_, ws) in cl) {
        final cc = {for (final lg in langs) lg: 0};
        for (final (w, _, wt, _) in ws) {
          final wc = cache.putIfAbsent('$sy\u0000$w', () => {for (final lg in langs) lg: _wordCost(w, profs[lg]!, coef)});
          for (final lg in langs) {
            cc[lg] = cc[lg]! + wt * wc[lg]!;
          }
        }
        cueCost.add(cc);
        cueUnits.add(ws.fold<int>(0, (a, x) => a + x.$3 * x.$2));
        cueLetters.add(ws.fold<int>(0, (a, x) => a + x.$2) * lw);
      }
      List<(int, String)> pooled(Iterable<int> idx) {
        final costs = {for (final lg in langs) lg: 0};
        for (final i in idx) {
          for (final lg in langs) {
            costs[lg] = costs[lg]! + cueCost[i][lg]!;
          }
        }
        return _ranked(costs, langs);
      }

      (int, String) cueBest(int i) {
        (int, String)? b;
        for (final x in langs) {
          final v = (cueCost[i][x]!, x);
          if (b == null || _cmpCostLang(v, b) < 0) b = v;
        }
        return b!;
      }

      bool other(int i, String lg) {
        final cbest = cueBest(i);
        return cueLetters[i] >= _mi(m, 'cue_min_letters') * lw &&
            cbest.$2 != lg &&
            (cueCost[i][lg]! - cbest.$1) * 100 >= _mi(m, 'tau_x100') * cueUnits[i];
      }

      final allc = [for (var i = 0; i < cl.length; i++) i];
      var l1 = pooled(allc)[0].$2;
      for (var r = 0; r < 4; r++) {
        final o = {for (final i in allc) if (other(i, l1)) i};
        final rest = [for (final i in allc) if (!o.contains(i)) i];
        final nw = pooled(rest.isEmpty ? allc : rest)[0].$2;
        if (nw == l1) break;
        l1 = nw;
      }
      final o = {for (final i in allc) if (other(i, l1)) i};
      String? l2;
      if (o.isNotEmpty && o.fold<int>(0, (a, i) => a + cueLetters[i]) * 100 >= _mi(m, 'second_min_pct') * nSy) {
        l2 = pooled(o.toList()..sort())[0].$2;
      }
      final assign = <int, String>{};
      for (final i in allc) {
        if (!o.contains(i)) {
          final short = l2 != null && l2.isNotEmpty && cueLetters[i] < _mi(m, 'cue_min_letters') * lw;
          assign[i] = short && cueCost[i][l2]! < cueCost[i][l1]! ? l2 : l1;
        } else if (l2 != null && l2.isNotEmpty && !other(i, l2)) {
          assign[i] = l2;
        } else {
          assign[i] = cueBest(i).$2;
        }
      }
      for (final lg in (assign.values.toSet().toList()..sort())) {
        final idx = [for (final i in allc) if (assign[i] == lg) i];
        final p = profs[lg]!;
        var sumLetters = 0, units = 0, unknown = 0, plain = 0, expected = 0;
        for (final i in idx) {
          sumLetters += cueLetters[i];
          units += cueUnits[i];
          for (final (w, n, wt, _) in cl[i].$2) {
            var u = 0;
            for (final ch in w.runes) {
              final s = String.fromCharCode(ch);
              if (ch != _apo && !p.l.containsKey(s)) u++;
              if (p.dl.contains(s) && p.dlRaw is String) expected++;
              if (p.dlRaw is List && (p.dlRaw! as List).contains(s)) expected++;
            }
            unknown += wt * u;
            plain += n;
          }
        }
        letters[lg] = (letters[lg] ?? 0) + sumLetters;
        groups[lg] = _Group(sy, pooled(idx), units, sumLetters)
          ..unknown = unknown
          ..plain = plain
          ..expected = expected;
      }
    } else if (sy == 'cjk') {
      final hc = prof['han']! as Map<String, Object?>;
      final hans = hc['hans']! as String, hant = hc['hant']! as String, common = hc['common']! as String;
      for (final (_, ws) in cl) {
        for (final (w, _, _, _) in ws) {
          for (final ch in w.runes) {
            final s = sc.script(ch);
            han[s] = (han[s] ?? 0) + 1;
            if (s == 'han') {
              final c = String.fromCharCode(ch);
              han['hans'] = (han['hans'] ?? 0) + (hans.contains(c) ? 1 : 0);
              han['hant'] = (han['hant'] ?? 0) + (hant.contains(c) ? 1 : 0);
              han['common'] = (han['common'] ?? 0) + (common.contains(c) ? 1 : 0);
            }
          }
        }
      }
      final kana = han['kana'] ?? 0, hanc = han['han'] ?? 0;
      final lg = (kana * 100 >= _mi(cj, 'kana_min_pct') * (kana + hanc) ? cj['japanese'] : cj['chinese'])! as String;
      if (lg == cj['chinese']) {
        final hs = han['hans'] ?? 0, ht = han['hant'] ?? 0;
        if (hs >= _mi(cj, 'variant_min') && hs >= _mi(cj, 'variant_ratio') * ht) {
          variant = 'zh-Hans';
        } else if (ht >= _mi(cj, 'variant_min') && ht >= _mi(cj, 'variant_ratio') * hs) {
          variant = 'zh-Hant';
        }
      }
      letters[lg] = (letters[lg] ?? 0) + nSy;
      groups[lg] = _Group(sy, [(0, lg)], nSy, nSy);
      if (lg == cj['chinese']) groups[lg]!.hanCommon = (han['common'] ?? 0, hanc);
    } else {
      final lg = sc.by[sy]?['language'] as String?;
      letters[lg] = (letters[lg] ?? 0) + nSy;
      if (lg != null && lg.isNotEmpty) groups[lg] = _Group(sy, [(0, lg)], nSy, nSy);
    }
  }
  final det = <String, Object?>{
    'language': null,
    'level': null,
    'confidence': 0.0,
    'candidates': <Object?>[],
    'shares': <Object?>[],
    'mixed': false,
    'letters': total,
    'system': null,
    'variant': null,
    'how': null,
    'margin_x100': null,
    'fit_percent': null,
    'unknown_letters_permille': null,
    'reason': '',
  };
  if (total < _mi(m, 'min_letters')) {
    det['reason'] = 'too little text to tell its language';
    return det;
  }
  final shares = [for (final e in letters.entries) (-e.value, e.key ?? '~', e.key)];
  shares.sort((a, b) {
    final c = a.$1.compareTo(b.$1);
    return c != 0 ? c : a.$2.compareTo(b.$2);
  });
  det['shares'] = [
    for (final s in shares)
      if (-s.$1 * 100 >= total) {'language': s.$3, 'percent': _fdiv(-s.$1 * 100, total)},
  ];
  final main = shares[0].$3;
  if (main == null) {
    det['reason'] = 'the text is in a script the rules do not know';
    return det;
  }
  final g = groups[main]!;
  final share = _fdiv(letters[main]! * 100, total);
  final mixedPct = _mi(m, 'mixed_pct');
  det['system'] = g.system;
  det['mixed'] = share < mixedPct;
  det['variant'] = main == cj['chinese'] ? variant : null;
  var cAmount = 50 + _fdiv(30 * g.letters, _mi(m, 'amount_full'));
  if (cAmount > 100) cAmount = 100;
  final cShare = share >= mixedPct ? 100 : _fdiv(share * 49, mixedPct);
  final ranked = g.langs;
  int? margin;
  (String, int, int, int)? missing;
  int cMargin, cFit;
  final units = g.units;
  if (ranked.length > 1) {
    det['how'] = 'words';
    margin = ranked[1].$1 - ranked[0].$1;
    cMargin = _fdiv(margin * 100, _mi(m, 'margin_full'));
    if (cMargin > 100) cMargin = 100;
    if (margin * 100 < _mi(m, 'tie_x100') * units && cMargin > 49) cMargin = 49;
    final p = systems[g.system]![main]!;
    final selfCost = p.self;
    cFit = ranked[0].$1 * 10000 > _mi(m, 'fit_pct') * selfCost * units ? 49 : 100;
    final ul = _fdiv(g.unknown! * 1000, units > 1 ? units : 1);
    det['unknown_letters_permille'] = ul;
    if (ul > _mi(m, 'unknown_letters_permille')) cFit = 49;
    final expected = g.plain! * p.dx;
    if (expected >= _mi(m, 'expected_letters_min') * 10000 && g.expected! * 10000 * 100 < _mi(m, 'expected_letters_pct') * expected) {
      cFit = 49;
      missing = (_dlText(p), g.plain!, g.expected!, _fdiv(expected, 10000));
    }
    final scale = (prof['scale']! as num).toInt();
    final wNormal = ((m['weights']! as Map<String, Object?>)['normal']! as num).toInt();
    final den = units * scale;
    det['margin_x100'] = _fdiv(margin * 100 * wNormal, den > 1 ? den : 1);
    final den2 = selfCost * units;
    det['fit_percent'] = _fdiv(ranked[0].$1 * 10000, den2 > 1 ? den2 : 1);
  } else {
    det['how'] = 'script';
    cMargin = cFit = 100;
    if (g.unknown != null) {
      final selfCost = systems[g.system]![main]!.self;
      if (ranked[0].$1 * 10000 > _mi(m, 'fit_pct') * selfCost * units) cFit = 49;
      final ul = _fdiv(g.unknown! * 1000, units > 1 ? units : 1);
      det['unknown_letters_permille'] = ul;
      if (ul > _mi(m, 'unknown_letters_permille')) cFit = 49;
      final den2 = selfCost * units;
      det['fit_percent'] = _fdiv(ranked[0].$1 * 10000, den2 > 1 ? den2 : 1);
    } else if (g.hanCommon != null) {
      final (common, hanc) = g.hanCommon!;
      if (hanc >= _mi(cj, 'common_min') && common * 100 < _mi(cj, 'common_pct') * hanc) cFit = 49;
    }
  }
  if (det['how'] == 'words' && g.letters < _mi(m, 'likely_min_letters') && cAmount > 49) cAmount = 49;
  final conf = [cAmount, cShare, cMargin, cFit].reduce((a, b) => a < b ? a : b);
  det['language'] = main;
  det['confidence'] = conf / 100;
  det['level'] = conf >= _mi(m, 'sure_pct') ? 'sure' : conf >= _mi(m, 'likely_pct') ? 'likely' : 'check';
  final top = ranked.take(_mi(m, 'candidates')).toList();
  final mf = _mi(m, 'margin_full');
  final pts = [for (final (c, _) in top) (mf - (c - ranked[0].$1)) > 0 ? mf - (c - ranked[0].$1) : 0];
  final sumPts = pts.fold<int>(0, (a, b) => a + b);
  det['candidates'] = [
    for (var i = 0; i < top.length; i++) {'language': top[i].$2, 'score': _fdiv(pts[i] * 100, sumPts > 1 ? sumPts : 1) / 100},
  ];
  (int, int)? raw;
  if (det['how'] == 'script') {
    var inSys = 0, all = 0;
    for (final c in cues) {
      for (final ln in c.$3) {
        for (final ch in ln.runes) {
          if (!pyIsLetter(ch)) continue;
          all++;
          if (sc.systemOf(ch) == g.system) inSys++;
        }
      }
    }
    raw = (inSys, all);
  }
  det['reason'] = _textLanguageReason(det, g, share, raw, cFit, rules, missing, sc);
  return det;
}

String _dlText(_Prof p) => p.dlRaw is List ? (p.dlRaw! as List).join(' ') : p.dl.runes.map(String.fromCharCode).join(' ');

/// tracks.py _lang_name: the rules' English name, else the profile's, else the code.
String langNameEn(String? lg, TrackRules rules) {
  if (lg == null || lg.isEmpty) return 'other';
  final e = rules.langEntry(lg);
  if (e?.en != null && e!.en!.isNotEmpty) return e.en!;
  final p = rules.profiles;
  if (p != null) {
    for (final ps in (p['systems']! as Map<String, Object?>).values) {
      final x = (ps! as Map<String, Object?>)[lg];
      if (x is Map<String, Object?> && x['en'] is String && (x['en']! as String).isNotEmpty) return x['en']! as String;
    }
  }
  return lg;
}

String _textLanguageReason(Map<String, Object?> det, _Group g, int share, (int, int)? raw, int cFit, TrackRules rules,
    (String, int, int, int)? missing, _Scripts sc) {
  final m = sc.m;
  final name = langNameEn(det['language'] as String?, rules);
  String why;
  if (det['how'] == 'script') {
    why = 'the text is in ${_cap(det['system']! as String)} letters (${raw!.$1} of ${raw.$2})';
    if (det['system'] == 'cjk') {
      final v = det['variant'] as String?;
      why = 'the text is in $name characters (${g.letters}, $share %${v != null && v.isNotEmpty ? ', $v' : ''})';
    }
  } else {
    final second = langNameEn(g.langs[1].$2, rules);
    final x100 = det['margin_x100']! as int;
    why = 'the text reads as $name (${g.letters} letters, $share %; ahead of $second by ${_fdiv(x100, 100)}.${_two(x100 % 100)} per letter)';
    final dl = (m['distinctive']! as Map<String, Object?>)[det['language']];
    if (dl is List && dl.isNotEmpty) why += '; $name letters ${dl.join(' ')}';
  }
  final shares = (det['shares']! as List).cast<Map<String, Object?>>();
  final others = [for (final s in shares.skip(1)) if ((s['percent']! as int) >= 1) s];
  if (others.isNotEmpty) {
    why += '; also ${others.map((s) => '${s['percent']} % ${langNameEn(s['language'] as String?, rules)}').join(', ')}';
  }
  final notes = <String>[];
  if (det['mixed'] == true) notes.add('mixed text: check it');
  final cands = (det['candidates']! as List).cast<Map<String, Object?>>();
  if (det['how'] == 'words' && (det['confidence']! as double) * 100 < _mi(m, 'likely_pct') && det['mixed'] != true) {
    notes.add('close to ${cands.skip(1).map((c) => langNameEn(c['language'] as String?, rules)).join(' or ')}: check it');
  }
  if (cFit < 100) {
    if (missing != null) {
      notes.add('${missing.$3} of the ${missing.$4} $name letters (${missing.$1}) its ${missing.$2} letters would hold: another language? check it');
    } else {
      notes.add('it fits no profile well (another language?): check it');
    }
  }
  return why + (notes.isNotEmpty ? ' (${notes.join('; ')})' : '');
}

// ---- the kind of a text ----------------------------------------------------------------------------

final _vVoice = RegExp(r'<v[ .][^>]*>');

/// tracks.py _letter_runs: the runs of letters of a text (combining marks inside a run kept).
List<String> _letterRuns(String s) {
  final out = <String>[];
  var cur = <int>[];
  for (final ch in s.runes) {
    if (pyIsLetter(ch) || (cur.isNotEmpty && pyIsMark(ch))) {
      cur.add(ch);
    } else if (cur.isNotEmpty) {
      out.add(String.fromCharCodes(cur));
      cur = <int>[];
    }
  }
  if (cur.isNotEmpty) out.add(String.fromCharCodes(cur));
  return out;
}

int _ms(double x) => (x * 1000 + 0.5).floor();

/// Integer milliseconds of a time in seconds, as tracks.py `_ms` (floor(x * 1000 + 0.5)).
int msOf(double x) => _ms(x);

final _numberRe = RegExp(r'\p{N}', unicode: true);

/// Python's `\w` on one code point (str.isalnum() or '_'; combining marks are not word characters).
bool _isWordChar(int cp) => pyIsLetter(cp) || cp == 0x5F || _numberRe.hasMatch(String.fromCharCode(cp));

/// Whether the rules have 1.10's text kinds (text_sdh.caption_min_words, the sparse-SDH count, short files).
bool hasRules110(TrackRules rules) {
  final cfg = rules.subtitleKindsRules['text_sdh'];
  return cfg is Map && cfg.containsKey('caption_min_words') && cfg.containsKey('small_sdh_min');
}

/// 0.51.0 (P17): tracks.py bracket_is_caption (rules 1.10, text_sdh.caption_*): a bracketed text that is on-screen
/// text, not a sound for deaf viewers: with a digit (dates, years), of caption_min_words words or more, or, [alone] on
/// its line, a name or place card in Title Case (2 words or more, every word of 3 letters or more capitalised, some
/// small letters, no sound word: '[Sven Nykvist]'). A Title Case name before speech or other tags is a speaker label
/// ('[Maria Vassilaki] Yes.'). [inner] is the text inside the brackets, [sound] the folded sound words.
bool bracketIsCaption(String inner, Set<String> sound, Map<String, Object?> cfg, {bool alone = true}) {
  final cps = inner.runes.toList();
  if (cps.any(pyIsNd)) return true;
  final words = _split(cps);
  if (words.length >= _mi(cfg, 'caption_min_words')) return true;
  if (!alone || _letterRuns(fold(inner)).any(sound.contains)) return false;
  final longWords = [
    for (final x in words)
      if ([for (final c in x) if (_isWordChar(c)) c] case final w when w.length >= 3) w,
  ];
  final titleCase = longWords.isNotEmpty && longWords.every((w) => pyIsUpper(w[0]));
  return words.length >= 2 && titleCase && cps.any(pyIsLower); // ALL CAPS is how SDH writes sounds
}

/// tracks.py text_kind_detail (rules 1.9): forced when few cues cover a small part of the running time;
/// SDH from bracketed descriptions, speaker labels, sound lines and music notes; 'check' when weak; null
/// with too few cues. [rawCues] are the cues with their tags (parseCuesText(keepTags: true)).
///
/// 0.51.0 (P17), rules 1.10 (when the rules have it, [hasRules110]): a bracket that is on-screen text
/// ([bracketIsCaption]) is the signal `captions`, no SDH evidence; SDH also from sdh_min_count strong cues when they
/// are check_min_pct % (long films with sparse sound tags); a file under min_cues cues is SDH with small_sdh_min strong
/// cues that are small_sdh_pct %, 'check' with small_check_min.
Map<String, Object?> textKindDetail(List<LangCue> cues, TrackRules rules, {double? duration, List<LangCue>? rawCues}) {
  final sk = rules.subtitleKindsRules;
  final cfg = sk['text_sdh']! as Map<String, Object?>;
  final fc = sk['forced_text']! as Map<String, Object?>;
  final raw = rawCues != null && rawCues.length == cues.length ? rawCues : cues;
  final n = cues.length;
  final r110 = hasRules110(rules);
  final sound = <String>{
    for (final ws in (cfg['sound_words']! as Map<String, Object?>).values)
      if (ws is List)
        for (final w in ws) fold(w as String),
  };
  final sig = <String, int>{'sound_tags': 0, 'speaker_labels': 0, 'music_notes': 0, 'sound_lines': 0, if (r110) 'captions': 0};
  final det = <String, Object?>{
    'kind': null,
    'candidates': <Object?>[],
    'cues': n,
    'strong_percent': 0,
    'notes_percent': 0,
    'signals': sig,
    'coverage_percent': null,
    'per_minute_x10': null,
    'reason': '',
  };
  if (n > 0) {
    final st = [for (final c in cues) _ms(c.$1)];
    final en = [for (final c in cues) _ms(c.$2)];
    final base = (duration != null && duration != 0)
        ? (duration * 1000).truncate()
        : en.reduce((a, b) => a > b ? a : b) - st.reduce((a, b) => a < b ? a : b);
    if (base > 0) {
      var cover = 0;
      for (var i = 0; i < n; i++) {
        final d = en[i] - st[i];
        if (d > 0) cover += d;
      }
      final cov = _fdiv(cover * 100, base), perMin = _fdiv(n * 600000, base);
      det['coverage_percent'] = cov;
      det['per_minute_x10'] = perMin;
      if (base >= _mi(fc, 'min_base_s') * 1000 && n <= _mi(fc, 'max_cues')) {
        if (cov <= _mi(fc, 'max_cover_pct') && perMin <= _mi(fc, 'max_per_min_x10')) {
          det['kind'] = 'forced';
          det['candidates'] = ['forced'];
          det['reason'] = '$n cues cover $cov % of ${_fdiv(base, 60000)} min (${_fdiv(perMin, 10)}.${perMin % 10} a minute): forced subtitles';
          return det;
        }
        if (cov <= _mi(fc, 'check_cover_pct') && perMin <= _mi(fc, 'check_per_min_x10')) {
          det['kind'] = 'check';
          det['candidates'] = ['full', 'forced'];
          det['reason'] = 'check it: $n cues cover only $cov % of ${_fdiv(base, 60000)} min (forced subtitles?)';
          return det;
        }
      }
    }
  }
  final small = n < _mi(cfg, 'min_cues');
  // Rules 1.9 stops here with too few cues; 1.10 reads a short file too (no cues at all: nothing to read).
  if (small && (!r110 || n == 0)) {
    det['reason'] = '$n cues: too few to tell SDH from the text';
    return det;
  }
  final mixed = <String, int>{};
  for (final c in raw) {
    for (final ln in c.$3) {
      final lab = _speakerLabel(_lstrip(_strip(ln.replaceAll(_tagRe, '').runes.toList()), _dashSpace));
      if (lab != null && !lab.$3) mixed[lab.$1] = (mixed[lab.$1] ?? 0) + 1;
    }
  }
  final mixedMin = _mi(cfg, 'mixed_label_min'), lineWords = _mi(cfg, 'sound_line_words');
  var strong = 0;
  for (final c in raw) {
    final f = <String, bool>{'sound_tags': false, 'speaker_labels': false, 'music_notes': false, 'sound_lines': false, if (r110) 'captions': false};
    for (final ln in c.$3) {
      if (_vVoice.hasMatch(ln)) f['speaker_labels'] = true;
      final s = pyStrip(ln.replaceAll(_tagRe, ''));
      for (final b in _brackets.allMatches(s)) {
        final g = b[0]!;
        if (!g.runes.any(pyIsLetter)) continue;
        if (r110 && bracketIsCaption(g.substring(1, g.length - 1), sound, cfg, alone: s == g)) {
          f['captions'] = true; // rules 1.10: on-screen text, no SDH evidence
        } else {
          f['sound_tags'] = true;
        }
      }
      if (_notes.runes.any((x) => s.contains(String.fromCharCode(x))) || s.startsWith('#') || s.endsWith('#')) {
        f['music_notes'] = true;
      }
      var s2 = s.replaceAll(_brackets, ' ');
      for (final x in _notes.runes) {
        s2 = s2.replaceAll(String.fromCharCode(x), ' ');
      }
      final s2r = _lstrip(_strip(s2.runes.toList()), _dashSpace);
      s2 = String.fromCharCodes(s2r);
      final lab = _speakerLabel(s2r);
      if (lab != null && (lab.$3 || (mixed[lab.$1] ?? 0) >= mixedMin)) f['speaker_labels'] = true;
      final words = _letterRuns(fold(s2));
      final cased = [for (final ch in s2r) if (pyIsUpper(ch) || pyIsLower(ch)) ch];
      final caps = cased.length >= 4 && !cased.any(pyIsLower);
      if (words.isNotEmpty &&
          words.length <= lineWords &&
          words.any(sound.contains) &&
          (caps || s2.startsWith('*') || words.length <= 2)) {
        f['sound_lines'] = true;
      }
    }
    for (final e in f.entries) {
      if (e.value) sig[e.key] = sig[e.key]! + 1;
    }
    if (f['sound_tags']! || f['speaker_labels']! || f['sound_lines']!) strong++;
  }
  final sp = _fdiv(strong * 100, n), np = _fdiv(sig['music_notes']! * 100, n);
  det['strong_percent'] = sp;
  det['notes_percent'] = np;
  final what = [for (final e in sig.entries) if (e.value != 0) '${e.value} ${e.key.replaceAll('_', ' ')}'].join(', ');
  if (small) {
    // Rules 1.10: a short file (a short film, a trailer) with sound tags in several of its cues
    if (strong >= _mi(cfg, 'small_sdh_min') && sp >= _mi(cfg, 'small_sdh_pct')) {
      det['kind'] = 'sdh';
      det['candidates'] = ['sdh'];
      det['reason'] = '$strong of $n cues carry sound tags, speaker names or sound lines ($what): SDH';
    } else if (strong >= _mi(cfg, 'small_check_min')) {
      det['kind'] = 'check';
      det['candidates'] = ['full', 'sdh'];
      det['reason'] = 'check it: $what in $n cues (SDH?)';
    } else {
      det['reason'] = '$n cues: too few to tell SDH from the text';
    }
    return det;
  }
  if (sp >= _mi(cfg, 'strong_min_pct') || (r110 && strong >= _mi(cfg, 'sdh_min_count') && sp >= _mi(cfg, 'check_min_pct'))) {
    det['kind'] = 'sdh';
    det['candidates'] = ['sdh'];
    det['reason'] = '$sp % of $n cues carry sound tags, speaker names or sound lines ($what): SDH';
  } else if (sp >= _mi(cfg, 'check_min_pct') || np >= _mi(cfg, 'notes_check_pct')) {
    det['kind'] = 'check';
    det['candidates'] = ['full', 'sdh'];
    det['reason'] = 'check it: $what in $n cues (SDH?)';
  } else {
    det['kind'] = 'full';
    det['candidates'] = ['full'];
    det['reason'] = 'no sound tags in $n cues';
  }
  return det;
}

// ---- rules 1.11: speakers and sound events ----------------------------------------------------------

/// Python's str() of a speaker (null is 'None', as tracks.py writes it).
String _pyStr(Object? v) => v == null ? 'None' : (v is bool ? (v ? 'True' : 'False') : '$v');

double _sec(Object? v) => v is num ? v.toDouble() : 0.0;

/// 0.51.0 (P17): tracks.py cue_speakers_from_words (rules 1.11, `transcripts`): the speaker of each cue from a
/// transcript's [words] ({start, end, speaker_name or speaker}): the one with most of the cue's time, when that is at
/// least min_share_pct % of the words' time in the cue; else null. Integer ms.
List<String?> cueSpeakersFromWords(List<LangCue> cues, List<Map<String, Object?>> words, TrackRules rules) {
  final tr = rules.r['transcripts'];
  final mn = tr is Map && tr['min_share_pct'] is num ? (tr['min_share_pct']! as num).toInt() : 50;
  final ws = <(int, int, String)>[
    for (final w in words)
      if (_sec(w['end']) > _sec(w['start']))
        (
          _ms(_sec(w['start'])),
          _ms(_sec(w['end'])),
          _pyStr((w['speaker_name'] is String && (w['speaker_name']! as String).isEmpty) || w['speaker_name'] == null ? w['speaker'] : w['speaker_name']),
        ),
  ];
  stableSort(ws, (a, b) => a.$1.compareTo(b.$1));
  final starts = [for (final w in ws) w.$1];
  final out = <String?>[];
  for (final c in cues) {
    final a = _ms(c.$1), b = _ms(c.$2);
    final share = <String, int>{};
    var i = math.max<int>(0, _bisectRight(starts, a) - 1);
    while (i < ws.length && ws[i].$1 < b) {
      final lap = math.min<int>(b, ws[i].$2) - math.max<int>(a, ws[i].$1);
      if (lap > 0) share[ws[i].$3] = (share[ws[i].$3] ?? 0) + lap;
      i++;
    }
    if (share.isEmpty) {
      out.add(null);
      continue;
    }
    final keys = share.keys.toList()..sort();
    var best = keys.first;
    for (final k in keys) {
      if (share[k]! > share[best]!) best = k;
    }
    final total = share.values.fold(0, (s, x) => s + x);
    out.add(share[best]! * 100 >= mn * total ? best : null);
  }
  return out;
}

final _vLabel = RegExp(r'<v[ .][^>]*>');
final _notVTag = RegExp(r'<(?!v[ .])[^>]+>');
final _bracketLabel = RegExp('^[\\[(][^\\])]{2,40}[\\])]$_pyWs*[\\p{L}\\p{N}_]', unicode: true);

/// 0.51.0 (P17): the cues of [raw] (tags kept) whose first line names its speaker, as tracks.py's
/// Recogniser._owner_extras counts them (rules 1.11): a WebVTT `<v Name>`, a speaker label ('MARIA:', 'Maria:') or a
/// bracketed name before speech ('[Maria] Yes.').
int speakerLabelledCues(List<LangCue> raw, {Set<String> adLabels = const {}}) {
  var labelled = 0;
  for (final c in raw) {
    final ln = c.$3.isEmpty ? '' : c.$3.first;
    final plain = String.fromCharCodes(_lstrip(_strip(ln.replaceAll(_notVTag, '').runes.toList()), _dashSpace));
    var lab = speakerLabel(plain);
    // rules 1.15: [adLabels] (an AD text's on-screen text words, folded: 'Title: ...') are no speaker labels
    if (lab != null && adLabels.contains(fold(lab.$1))) lab = null;
    if (_vLabel.hasMatch(ln) || lab != null || _bracketLabel.hasMatch(plain)) labelled++;
  }
  return labelled;
}

/// 0.51.0 (P17): tracks.py events_for_sdh (rules 1.11, `events`): our sound-event labels [events] ({start,
/// end, label}) as SDH sound cues where his SDH ([rawCues], tags kept) has no sound cue within tolerance_ms: (added
/// [(start ms, end ms, label)], labels after merging, labels the SDH already covers). Labels: the same label within
/// 500 ms merged, under min_ms left out.
(List<(int, int, String)>, int, int) eventsForSdh(List<LangCue> rawCues, List<Map<String, Object?>> events, TrackRules rules) {
  final cfg = rules.r['events'] is Map ? (rules.r['events']! as Map).cast<String, Object?>() : const <String, Object?>{};
  final tol = (cfg['tolerance_ms'] as num? ?? 500).toInt(), mn = (cfg['min_ms'] as num? ?? 300).toInt();
  final sorted = [...events];
  stableSort(sorted, (x, y) => _sec(x['start']).compareTo(_sec(y['start'])));
  var evs = <(int, int, String)>[];
  for (final e in sorted) {
    final a = _ms(_sec(e['start'])), b = _ms(_sec(e['end']));
    final lab = pyStrip(e['label'] is String ? e['label']! as String : '');
    if (evs.isNotEmpty && evs.last.$3 == lab && a - evs.last.$2 <= 500) {
      evs.last = (evs.last.$1, math.max<int>(evs.last.$2, b), lab);
    } else if (lab.isNotEmpty) {
      evs.add((a, b, lab));
    }
  }
  evs = [for (final e in evs) if (e.$2 - e.$1 >= mn) e];
  final snd = <(int, int)>[];
  for (final c in rawCues) {
    final tag = c.$3.any((ln) => _brackets.allMatches(ln).any((m) => m[0]!.runes.any(pyIsLetter)));
    final note = c.$3.any((ln) => _notes.runes.any((n) => ln.contains(String.fromCharCode(n))));
    if (tag || note) snd.add((_ms(c.$1), _ms(c.$2)));
  }
  final added = <(int, int, String)>[];
  var covered = 0;
  for (final (a, b, lab) in evs) {
    if (snd.any((s) => s.$1 - tol <= b && a <= s.$2 + tol)) {
      covered++;
    } else {
      added.add((a, b, lab));
    }
  }
  return (added, evs.length, covered);
}

/// bisect.bisect_right / bisect_left on a sorted list.
int _bisectRight(List<int> a, int x) {
  var lo = 0, hi = a.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (x < a[mid]) {
      hi = mid;
    } else {
      lo = mid + 1;
    }
  }
  return lo;
}

int _bisectLeft(List<int> a, int x) {
  var lo = 0, hi = a.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (a[mid] < x) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo;
}

/// Python's sorted() of (start, end) pairs.
List<(int, int)> _sortedSpans(Iterable<(int, int)> xs) => xs.toList()..sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));

/// Whether the rules have 1.10's forced subtitles from the other tracks (subtitle_kinds_rules.forced_siblings).
bool hasSiblingRules(TrackRules rules) => rules.subtitleKindsRules['forced_siblings'] is Map;

/// 0.51.0 (P17): tracks.py sibling_kind_detail (rules 1.10, subtitle_kinds_rules.forced_siblings, .ad_siblings):
/// forced subtitles from the film's other subtitle tracks ([siblings], their cues). The reference is the sibling with
/// the most cue time (the film's dialogue as full subtitles see it). This track is FORCED when it touches at most
/// covered_max_pct % of the reference's cues, its cue time is at most share_max_pct % of the reference's, at least
/// inside_min_pct % of its cues sit inside the reference's cues (half their time or more) and its cues spread over at
/// least spread_min_pct % of the reference's span; 'check' up to check_covered_pct %. AD (ad_siblings): at least
/// min_cues cues of which at most inside_max_pct % lie inside the cues of a reference that spans span_min_pct % of its
/// span: they fall between the dialogue (an audio-description script). A map: kind ('forced', 'ad', 'check' or null),
/// share_percent, inside_percent, covered_percent, spread_percent, reference (its index in [siblings]), reason.
/// Integers (ms) only.
Map<String, Object?> siblingKindDetail(List<LangCue> cues, List<List<LangCue>> siblings, TrackRules rules) {
  final sk = rules.subtitleKindsRules;
  final fs = sk['forced_siblings']! as Map<String, Object?>;
  final det = <String, Object?>{
    'kind': null,
    'share_percent': null,
    'inside_percent': null,
    'covered_percent': null,
    'spread_percent': null,
    'reference': null,
    'reason': '',
  };
  final own = _sortedSpans([for (final c in cues) if (c.$2 > c.$1) (_ms(c.$1), _ms(c.$2))]);
  final ads = sk['ad_siblings'] is Map ? (sk['ad_siblings']! as Map).cast<String, Object?>() : null;
  final minRef = ads != null ? math.min<int>(_mi(fs, 'min_ref_cues'), _mi(ads, 'min_ref_cues')) : _mi(fs, 'min_ref_cues');
  int? best;
  var bestT = 0;
  for (var k = 0; k < siblings.length; k++) {
    var t = 0;
    for (final c in siblings[k]) {
      t += math.max<int>(0, _ms(c.$2) - _ms(c.$1));
    }
    if (siblings[k].length >= minRef && t > bestT) {
      best = k;
      bestT = t;
    }
  }
  if (best == null || own.isEmpty) {
    det['reason'] = 'no full subtitles of the same film to compare with';
    return det;
  }
  final ref = _sortedSpans([for (final c in siblings[best]) if (c.$2 > c.$1) (_ms(c.$1), _ms(c.$2))]);
  var ownT = 0;
  for (final (s, e) in own) {
    ownT += e - s;
  }
  if (own.length >= ref.length) {
    det['reason'] = "the most cues of the film's subtitles: nothing fuller to compare with";
    return det;
  }
  det['reference'] = best;
  final share = _fdiv(ownT * 100, bestT);
  det['share_percent'] = share;
  final starts = [for (final (s, _) in ref) s];
  var inside = 0;
  for (final (s, e) in own) {
    var lap = 0;
    var j = _bisectRight(starts, e) - 1;
    while (j >= 0 && ref[j].$2 > s) {
      lap += math.max<int>(0, math.min<int>(e, ref[j].$2) - math.max<int>(s, ref[j].$1));
      j--;
    }
    if (lap * 2 >= e - s) inside++;
  }
  final insidePct = _fdiv(inside * 100, own.length);
  det['inside_percent'] = insidePct;
  final ostarts = [for (final (a, _) in own) a];
  var touched = 0;
  for (final (s, e) in ref) {
    var j = _bisectLeft(ostarts, e) - 1;
    while (j >= 0 && own[j].$2 > s) {
      if (math.min<int>(e, own[j].$2) > math.max<int>(s, own[j].$1)) {
        touched++;
        break;
      }
      j--;
    }
  }
  final covered = _fdiv(touched * 100, ref.length);
  det['covered_percent'] = covered;
  final spanRef = math.max<int>(1, ref.last.$2 - ref.first.$1);
  final spread = _fdiv((own.last.$2 - own.first.$1) * 100, spanRef);
  det['spread_percent'] = spread;
  final ownSpan = math.max<int>(1, own.last.$2 - own.first.$1);
  final refOver = _fdiv(math.max<int>(0, math.min<int>(own.last.$2, ref.last.$2) - math.max<int>(own.first.$1, ref.first.$1)) * 100, ownSpan);
  if (ads != null && own.length >= _mi(ads, 'min_cues') && insidePct <= _mi(ads, 'inside_max_pct') && refOver >= _mi(ads, 'span_min_pct')) {
    det['kind'] = 'ad';
    det['reason'] = '${own.length} cues, only $insidePct % of them inside the lines of the fullest subtitles (${ref.length} cues): they fall '
        'between the dialogue: an audio-description script';
    return det;
  }
  if (ref.length < _mi(fs, 'min_ref_cues')) {
    det['reason'] = 'the fullest other subtitles have ${ref.length} cues: too few to tell forced subtitles';
    return det;
  }
  if (insidePct >= _mi(fs, 'inside_min_pct') && spread >= _mi(fs, 'spread_min_pct')) {
    final what = '${own.length} cues touch $covered % of the lines of the fullest subtitles (${ref.length} cues; $share % of its time), '
        '$insidePct % of them inside its lines';
    if (covered <= _mi(fs, 'covered_max_pct') && share <= _mi(fs, 'share_max_pct')) {
      det['kind'] = 'forced';
      det['reason'] = '$what: forced subtitles';
    } else if (covered <= _mi(fs, 'check_covered_pct')) {
      det['kind'] = 'check';
      det['reason'] = 'check it: $what (forced subtitles?)';
    }
  }
  return det;
}

// ---- the bytes of a subtitle file -----------------------------------------------------------------

const _levelRank = {'sure': 3, 'likely': 2, 'check': 1};
const _oddSystems = {'latin', 'greek', 'cyrillic'};

final _pageCache = <String, (Uint16List, Map<int, Uint16List>)>{};

(Uint16List, Map<int, Uint16List>)? _page(String enc) {
  final d = codePageData[enc];
  if (d == null) return null;
  return _pageCache.putIfAbsent(enc, () {
    Uint16List units(String b64) {
      final bytes = base64.decode(b64);
      return Uint16List.view(Uint8List.fromList(bytes).buffer, 0, bytes.length ~/ 2);
    }

    return (units(d.$1), {for (final e in d.$2.entries) e.key: units(e.value)});
  });
}

/// [raw] in the legacy code page [enc] as Python decodes it: null when a byte has no character
/// (strict), else the text; with [replace] such bytes become U+FFFD.
String? decodeCodePage(List<int> raw, String enc, {bool replace = false}) {
  final p = _page(enc);
  if (p == null) return null;
  final (single, rows) = p;
  final out = StringBuffer();
  var i = 0;
  while (i < raw.length) {
    final b = raw[i];
    if (b < 0x80) {
      out.writeCharCode(b);
      i++;
      continue;
    }
    final s = single[b - 0x80];
    if (s != 0) {
      out.writeCharCode(s);
      i++;
      continue;
    }
    final row = rows[b];
    if (row != null && i + 1 < raw.length && row[raw[i + 1]] != 0) {
      out.writeCharCode(row[raw[i + 1]]);
      i += 2;
      continue;
    }
    if (!replace) return null;
    out.writeCharCode(0xFFFD);
    i++;
  }
  return out.toString();
}

String _utf16(List<int> raw, bool little) {
  final units = <int>[];
  for (var i = 0; i + 1 < raw.length; i += 2) {
    units.add(little ? raw[i] | raw[i + 1] << 8 : raw[i] << 8 | raw[i + 1]);
  }
  final out = StringBuffer();
  for (var i = 0; i < units.length; i++) {
    final u = units[i];
    if (u >= 0xD800 && u <= 0xDBFF && i + 1 < units.length && units[i + 1] >= 0xDC00 && units[i + 1] <= 0xDFFF) {
      out.writeCharCode(0x10000 + ((u - 0xD800) << 10) + (units[i + 1] - 0xDC00));
      i++;
    } else if (u >= 0xD800 && u <= 0xDFFF) {
      out.writeCharCode(0xFFFD);
    } else {
      out.writeCharCode(u);
    }
  }
  if (raw.length.isOdd) out.writeCharCode(0xFFFD);
  return out.toString();
}

/// tracks.py decode_subtitle_bytes (rules 1.9 subtitle_encodings): (text, encoding) of a subtitle file's
/// bytes. A BOM decides; UTF-16 without one by its zero bytes; valid UTF-8 is UTF-8; else the legacy
/// code page whose reading fits best (fewer odd words, level, confidence, fewer unknown letters, fit,
/// then the rules' order).
(String, String) decodeSubtitleBytesText(List<int> raw, TrackRules rules) {
  if (raw.length >= 3 && raw[0] == 0xEF && raw[1] == 0xBB && raw[2] == 0xBF) {
    return (utf8.decode(raw.sublist(3), allowMalformed: true), 'utf-8');
  }
  if (raw.length >= 2 && ((raw[0] == 0xFF && raw[1] == 0xFE) || (raw[0] == 0xFE && raw[1] == 0xFF))) {
    final le = raw[0] == 0xFF;
    return (_utf16(raw.sublist(2), le), le ? 'utf-16-le' : 'utf-16-be');
  }
  final half = raw.length ~/ 2;
  if (half >= 8) {
    var odd = 0, even = 0;
    for (var i = 0; i < raw.length; i++) {
      if (raw[i] == 0) {
        if (i.isOdd) {
          odd++;
        } else {
          even++;
        }
      }
    }
    if (odd * 10 >= half * 3 && even * 10 < half) return (_utf16(raw, true), 'utf-16-le');
    if (even * 10 >= half * 3 && odd * 10 < half) return (_utf16(raw, false), 'utf-16-be');
  }
  try {
    return (const Utf8Decoder().convert(raw), 'utf-8');
  } on FormatException {
    // a legacy code page
  }
  final se = rules.r['subtitle_encodings'];
  if (se is! Map<String, Object?> || !hasRules19(rules)) {
    return (decodeCodePage(raw, 'cp1253', replace: true)!, 'cp1253');
  }
  final legacy = rules.strings(se['legacy']);
  final sample = _mi(se, 'sample_cues');
  final sc = _Scripts(rules);
  final fitPct = _mi(sc.m, 'fit_pct');
  List<int>? bestKey;
  String? bestText, bestEnc;
  for (var i = 0; i < legacy.length; i++) {
    final enc = legacy[i];
    final text = decodeCodePage(raw, enc);
    if (text == null) continue;
    final cues = parseCuesText(text).take(sample).toList();
    var mixed = 0;
    for (final c in cues) {
      final cw = <(List<_Chunk>, List<int>)>[
        for (final ln in c.$3)
          for (final chunk in _split(ln.runes.toList())) (_chunkWords(chunk, sc), chunk),
      ];
      final tot = <String, int>{};
      for (final (ws, _) in cw) {
        for (final (_, n, _, s) in ws) {
          tot[s] = (tot[s] ?? 0) + n;
        }
      }
      String? dom;
      for (final s in (tot.keys.toList()..sort())) {
        if (dom == null || tot[s]! > tot[dom]!) dom = s;
      }
      for (final (ws, chunk) in cw) {
        final sy = {for (final x in ws) x.$4};
        if (sy.length > 1 ||
            chunk.any((ch) => ch >= 0xFF61 && ch <= 0xFF9F) ||
            chunk.any((ch) => ch >= 128 && (pyIsLetter(ch) || pyIsMark(ch)) && sc.systemOf(ch) != dom && sc.systemOf(ch) != 'other') ||
            (sy.isNotEmpty && _oddSystems.containsAll(sy) && chunk.any((ch) => ch >= 128 && _isOdd(ch)))) {
          mixed++;
        }
      }
    }
    final d = _textLanguageDetail(cues, rules, sc);
    final fit = d['fit_percent'] as int?;
    final level = fit != null && fit > fitPct ? 'check' : d['level'] as String?;
    final key = [
      -mixed,
      _levelRank[level] ?? 0,
      _pyRound((d['confidence']! as double) * 100),
      -((d['unknown_letters_permille'] as int?) ?? 0),
      -(fit ?? 0),
      -i,
    ];
    if (bestKey == null || _cmpList(key, bestKey) > 0) {
      bestKey = key;
      bestText = text;
      bestEnc = enc;
    }
  }
  if (bestText != null) return (bestText, bestEnc!);
  final enc = legacy.isNotEmpty ? legacy.first : 'cp1253';
  return (decodeCodePage(raw, enc, replace: true) ?? latin1.decode(raw), enc);
}

int _cmpList(List<int> a, List<int> b) {
  for (var i = 0; i < a.length && i < b.length; i++) {
    final c = a[i].compareTo(b[i]);
    if (c != 0) return c;
  }
  return a.length.compareTo(b.length);
}

/// tracks.py subtitle_charset: ffmpeg's -sub_charenc name of a legacy code page (null for UTF-8/16).
String? subtitleCharset(String? encoding, TrackRules rules) {
  if (encoding == null) return null;
  final se = rules.r['subtitle_encodings'];
  if (se is! Map<String, Object?>) return encoding == 'cp1253' ? 'CP1253' : null;
  return (se['charset'] as Map<String, Object?>?)?[encoding] as String?;
}

/// The English name of a code page for the notes ('Windows Greek (CP1253)').
String encodingName(String? encoding, TrackRules rules) {
  final se = rules.r['subtitle_encodings'];
  Object? n;
  if (se is Map<String, Object?>) {
    final names = se['names'];
    if (names is Map<String, Object?>) n = names[encoding];
  }
  return n is String ? n : (encoding == 'cp1253' ? 'Windows Greek' : '$encoding');
}

// ---- sidecar names ---------------------------------------------------------------------------------

final _kindSplit = RegExp(r'[-_ ]+');
final _codeLike = RegExp(r'^[a-z]{2,3}(-[a-z0-9]+)*$');
final _regionCode = RegExp(r'^[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8})+$');

String _base(String path) => path.split(RegExp(r'[\\/]')).last;

/// tracks.py sidecar_name_info (rules 1.9 splits 'eng-sdh', 'en_HI'): (language, kind, default,
/// reasons, extension) from a name like film.ell.sdh.srt.
///
/// 0.51.0 (P17), rules 1.10 / 1.11: the words are stripped ('film.ad .srt'); file_tags.ad gives the kind 'ad' (an
/// audio-description script, also joined: 'ell-ad'), file_tags.dub the kind 'full' (the dub's lines), file_tags.orig
/// a reason only (the original dialogue).
///
/// 0.55.0, rules 1.15: file_tags.easy after the language makes the easy-language subtitles ('film.ell.easy.srt' is
/// (ell, easy), with '.ad.' the easy AD text, easy_ad; '.dub.' keeps easy); sdh and forced win over it.
(String?, String?, bool, List<String>, String) sidecarNameInfo19(String path, TrackRules rules) {
  final parts = _base(path).split('.');
  final ext = parts.length > 1 ? parts.last : '';
  final words = parts.length > 2 ? [for (final w in parts.sublist(1, parts.length - 1)) pyStrip(w)] : const <String>[];
  String? lang, kind;
  var isDefault = false;
  final why = <String>[];
  final ft = rules.subtitleKindsRules['file_tags']! as Map<String, Object?>;
  final sdh = rules.strings(ft['sdh']), forced = rules.strings(ft['forced']), dflt = rules.strings(ft['default']);
  final ad = rules.strings(ft['ad']), dub = rules.strings(ft['dub']), orig = rules.strings(ft['orig']), easyTags = rules.strings(ft['easy']);
  var easy = false;
  final split = <String>[];
  for (final wd in words) {
    final sub = wd.split(_kindSplit);
    final lw = wd.toLowerCase();
    if (sub.length > 1 &&
        sub.skip(1).any((x) =>
            sdh.contains(x.toLowerCase()) || forced.contains(x.toLowerCase()) || ad.contains(x.toLowerCase()) || easyTags.contains(x.toLowerCase())) &&
        !sdh.contains(lw) &&
        !ad.contains(lw)) {
      split.addAll(sub);
    } else {
      split.add(wd);
    }
  }
  for (final wd in split) {
    final lw = wd.toLowerCase();
    final (t, how) = rules.language(wd);
    if (t != null && lang == null && (rules.langEntry(t) != null || _codeLike.hasMatch(lw))) {
      if (rules.langEntry(t) != null) {
        lang = t;
        why.add("file name: '.$wd.' ${how.replaceAll("language tag '${wd.replaceAll('_', '-')}' ", '')}");
        continue;
      }
    }
    if (ad.contains(lw)) {
      kind = 'ad'; // rules 1.10: an audio-description script
      why.add("file name: '.$wd.' = audio description");
    } else if (sdh.contains(lw)) {
      kind = 'sdh';
      why.add("file name: '.$wd.' = SDH");
    } else if (forced.contains(lw)) {
      kind = 'forced';
      why.add("file name: '.$wd.' = forced");
    } else if (easyTags.contains(lw) && lang != null) {
      // rules 1.15: after the language (film.ell.easy.srt)
      easy = true;
      why.add("file name: '.$wd.' = easy-language subtitles");
    } else if (dflt.contains(lw)) {
      isDefault = true;
    } else if (dub.contains(lw)) {
      kind ??= 'full';
      why.add("file name: '.$wd.' = the dub's lines (what the dubbed voice says)");
    } else if (orig.contains(lw)) {
      why.add("file name: '.$wd.' = the original dialogue");
    }
  }
  if (easy) {
    // rules 1.15: '.easy.' makes the easy-language subtitles (full text by default), with '.ad.' the easy version's AD
    // text; the older kinds win over it (film.ell.easy.sdh.srt is SDH)
    if (kind == null || kind == 'full') {
      kind = 'easy';
    } else if (kind == 'ad') {
      kind = 'easy_ad';
    }
    if (kind == 'sdh' || kind == 'forced') why.removeWhere((r) => r.contains('= easy-language'));
  }
  return (lang, kind, isDefault, why, ext.toLowerCase());
}

/// tracks.py sidecar_name_variants (rules 1.9): the regional variants a sidecar's name gives
/// (film.pt-BR.srt, film.es-419.srt, film.zh-Hant.srt, film.spa.latino.srt) as variant hits.
List<(Map<String, Object?>, String)> sidecarNameVariants(String path, TrackRules rules) {
  final parts = _base(path).split('.');
  final ft = rules.subtitleKindsRules['file_tags']! as Map<String, Object?>;
  final kinds = {...rules.strings(ft['sdh']), ...rules.strings(ft['forced'])};
  final hits = <(Map<String, Object?>, String)>[];
  for (final wd in (parts.length > 2 ? parts.sublist(1, parts.length - 1) : const <String>[])) {
    final c = wd.replaceAll('_', '-');
    final lg = _regionCode.hasMatch(c) ? rules.language(c).$1 : null;
    if (lg != null && rules.langEntry(lg) != null && !c.split('-').skip(1).any((x) => kinds.contains(x.toLowerCase()))) {
      hits.add(({
        'variants': {lg: c},
        'en': c,
      }, "file name '.$wd.'"));
    }
    for (final (e, w) in rules.titleLanguageHits(wd).$2) {
      hits.add((e, "file name '.$wd.' names ${e['en'] ?? w}"));
    }
  }
  return hits;
}

/// The note when the text's language is to be checked (tracks.py Recogniser): the candidates with their
/// scores, then the reason.
String checkLanguageNote(Map<String, Object?> det, TrackRules rules) {
  final cands = (det['candidates']! as List).cast<Map<String, Object?>>();
  final list = cands.map((c) => '${langNameEn(c['language'] as String?, rules)} ${_pyRound(100 * (c['score']! as num).toDouble())} %').join(', ');
  return "the text's language: check it ($list): ${det['reason']}";
}
