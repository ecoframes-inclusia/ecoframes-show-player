// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// media's track rules (tools/media/tracks_rules.json, schema `inclusia.track-rules/1`) read by the
/// Show Player (P11l, the design notes of the player "Film sound and subtitles"): one rules file for
/// prepare_film, check_film and the player. A port of the `Rules` class and `fold` of
/// tools/media/tracks.py with the same results (tests: tracks_parity_test.dart).
library;

import 'dart:convert';
import 'dart:io';

import 'fold_table.dart';

/// Lower case without accents (Greek tonos and dialytika too), final sigma as sigma: tracks.py's
/// `fold` (NFKD, combining marks dropped, casefold), through [foldTable].
String fold(String? text) {
  if (text == null || text.isEmpty) return '';
  final b = StringBuffer();
  for (final r in text.runes) {
    final f = foldTable[r];
    if (f != null) {
      b.write(f);
    } else if (_inBlocks(r)) {
      b.writeCharCode(r);
    } else {
      b.write(String.fromCharCode(r).toLowerCase());
    }
  }
  return b.toString();
}

bool _inBlocks(int r) {
  for (final (lo, hi) in foldBlocks) {
    if (r >= lo && r <= hi) return true;
  }
  return false;
}

/// Python's `\w` (Unicode): a letter, a number or `_`.
const wordClass = r'[\p{L}\p{N}_]';

RegExp uRe(String pattern, {bool caseSensitive = true, bool multiLine = false}) =>
    RegExp(pattern, unicode: true, caseSensitive: caseSensitive, multiLine: multiLine);

/// Python's `round(x, 2)`: the decimal nearest to the double's exact value; a tie (only an odd
/// multiple of 1/8 is one) to the even hundredth.
double round2(double x) {
  final e = x * 8;
  if (e == e.roundToDouble() && e.round().isOdd) {
    final h = x * 100; // exact: an odd multiple of 12.5
    final lo = h.floorToDouble();
    return (lo.toInt().isEven ? lo : lo + 1) / 100;
  }
  return double.parse(x.toStringAsFixed(2));
}

/// One keyword of a role or kind: `tokens` match the raw text as whole words, case-sensitively; the
/// others the folded text at the start of a word.
class Keyword {
  Keyword(this.role, this.lang, this.word)
      : re = lang == 'tokens'
            ? uRe('(?<![\\p{L}\\p{N}_-])${RegExp.escape(word)}(?![\\p{L}\\p{N}_-])')
            : uRe('(?<!$wordClass)${RegExp.escape(fold(word))}');

  final String role;
  final String lang;
  final String word;
  final RegExp re;
}

/// A language of the rules' list.
class LangEntry {
  const LangEntry(this.raw);

  final Map<String, Object?> raw;

  /// ISO 639-2/T.
  String get t => raw['t']! as String;
  String? get b => raw['b'] as String?;
  String? get one => raw['1'] as String?;
  String? get en => raw['en'] as String?;
  String? get el => raw['el'] as String?;

  /// Rules 1.4 (ADR-0022): the name in the language itself (none for sign language).
  String? get endonym => raw['endonym'] as String?;

  /// Rules 1.4: the display code in Broadcast Names (EN, PT, HIN).
  String? get code => raw['code'] as String?;

  /// Rules 1.4: ISO 15924 of the endonym (latn, grek, cyrl ...).
  String? get script => raw['script'] as String?;

  /// Rules 1.4: the language whose role words its program info uses.
  String? get pack => raw['pack'] as String?;

  /// Rules 1.4: the individual ISO 639-3 languages of a macrolanguage (cmn of zho).
  List<String> get individual => [for (final x in (raw['individual'] is List ? raw['individual']! as List : const [])) '$x'];
}

class TrackRulesException implements Exception {
  TrackRulesException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The rules file, read once.
class TrackRules {
  TrackRules(this.r, {this.path}) {
    final w = r['evidence_weights'];
    if (r['schema'] != 'inclusia.track-rules/1' || w is! Map) {
      throw TrackRulesException('not a track rules file (schema inclusia.track-rules/1)');
    }
    weights = {for (final e in w.entries) e.key as String: (e.value as num).toDouble()};
    final conf = r['confidence']! as Map<String, Object?>;
    sure = (conf['sure']! as num).toDouble();
    likely = (conf['likely']! as num).toDouble();
    for (final e in _list(r['languages'])) {
      final le = LangEntry(e as Map<String, Object?>);
      for (final k in ['t', 'b', '1']) {
        final v = le.raw[k];
        if (v is String && v.isNotEmpty) lang[v.toLowerCase()] = le;
      }
      // 1.4: ISO 639-3 individual languages of a macrolanguage (cmn) read as it (never over a code)
      for (final c in le.individual) {
        lang.putIfAbsent(c.toLowerCase(), () => le);
      }
      final whole = le.raw['whole_word'] == true;
      for (final wd in _list(le.raw['words'])) {
        final f = fold(wd as String);
        langWords.add((f, le.t));
        _langWordRe.add((uRe('(?<!$wordClass)${RegExp.escape(f)}${whole ? '(?!$wordClass)' : ''}'), le.t));
      }
      if (le.raw['only_alone'] == true) onlyAlone.add(le.t);
    }
    naming = map('naming');
    roleWords = {
      for (final e in map('role_words').entries)
        if (e.key != 'about' && e.value is Map) e.key: {for (final w in (e.value! as Map).entries) '${w.key}': '${w.value}'},
    };
    regions = {
      for (final e in map('language_regions').entries)
        if (e.key != 'about' && e.value is Map) e.key.toLowerCase(): (e.value! as Map).cast<String, Object?>(),
    };
    for (final e in _list(r['language_variants'])) {
      final v = (e! as Map).cast<String, Object?>();
      for (final wd in _list(v['words'])) {
        variants.add((uRe('(?<![\\p{L}\\p{N}_-])${RegExp.escape(fold(wd as String))}'), v));
      }
    }
    noLang = {for (final x in _list(r['no_language'])) x as String};
    generic = {for (final x in _list(r['generic_titles'])) x as String};
    handlerWords = [for (final x in _list(r['generic_handler_words'])) fold(x as String)];
    final weak = r['weak_language_tags'];
    if (weak is Map<String, Object?>) {
      for (final e in weak.entries) {
        final v = e.value;
        if (e.key != 'about' && v is Map<String, Object?>) {
          weakTags[e.key] = {for (final l in v.entries) l.key: l.value as String};
        }
      }
    }
    final codecs = (r['subtitle_kinds_rules'] as Map<String, Object?>?)?['codecs'];
    if (codecs is Map<String, Object?>) {
      captionCodecs = {for (final e in codecs.entries) e.key: e.value! as String};
    }
    for (final p in _list(r['compatible_roles'])) {
      final l = _list(p);
      compatible.add({l[0] as String, l[1] as String});
    }
    kwAudio = _keywords(r['keywords']! as Map<String, Object?>);
    kwSubs = _keywords((r['subtitle_kinds_rules']! as Map<String, Object?>)['keywords']! as Map<String, Object?>);
  }

  /// The rules at [file] (UTF-8 JSON).
  factory TrackRules.load(String file) {
    final Object? j;
    try {
      j = jsonDecode(File(file).readAsStringSync());
    } on FormatException catch (e) {
      throw TrackRulesException('$file: not JSON (${e.message})');
    } on FileSystemException catch (e) {
      throw TrackRulesException('$file: ${e.osError?.message ?? e.message}');
    }
    if (j is! Map<String, Object?>) throw TrackRulesException('$file: not a track rules file');
    return TrackRules(j, path: file);
  }

  final Map<String, Object?> r;

  /// Where it was read from (null: given in code).
  final String? path;

  Map<String, Object?>? _profiles;
  bool _profilesRead = false;

  /// Rules 1.9: the language profiles (text_languages.method_1_9.profiles, lang_profiles.json next to the
  /// rules file), read once; null when the rules are older or the file is missing.
  Map<String, Object?>? get profiles {
    if (_profilesRead) return _profiles;
    _profilesRead = true;
    final tl = r['text_languages'];
    final m = tl is Map<String, Object?> ? tl['method_1_9'] : null;
    final name = m is Map<String, Object?> ? m['profiles'] : null;
    if (name is! String || path == null) return null;
    try {
      final j = jsonDecode(File('${File(path!).parent.path}${Platform.pathSeparator}$name').readAsStringSync());
      if (j is Map<String, Object?> && j['systems'] is Map<String, Object?>) _profiles = j;
    } on FileSystemException {
      _profiles = null;
    } on FormatException {
      _profiles = null;
    }
    return _profiles;
  }

  /// Profiles given in code (tests).
  set profiles(Map<String, Object?>? p) {
    _profiles = p;
    _profilesRead = true;
  }

  late final Map<String, double> weights;
  late final double sure;
  late final double likely;

  /// Any code (B, T, 639-1), lower case -> its language.
  final lang = <String, LangEntry>{};

  /// (folded word, T code) in the rules' order.
  final langWords = <(String, String)>[];

  /// The same words as patterns on folded text (rules 1.3: `whole_word` languages only as whole words).
  final _langWordRe = <(RegExp, String)>[];

  /// Rules 1.3: languages a title names only when it names no other (the Latin language).
  final onlyAlone = <String>{};

  /// Rules 1.3: regional variants a title names (pattern on folded text, the `language_variants` entry).
  final variants = <(RegExp, Map<String, Object?>)>[];

  /// Rules 1.4 (ADR-0022): `naming` (template, venue, festival language, byte limits, role codes,
  /// transliteration); empty for older rules.
  late final Map<String, Object?> naming;

  /// Rules 1.4: the program info's role words per pack language (eng, ell, ...).
  late final Map<String, Map<String, String>> roleWords;

  /// Rules 1.4: `language_regions` by lower-case BCP 47 tag (pt-br, es-419, zh-hant ...).
  late final Map<String, Map<String, Object?>> regions;
  late final Set<String> noLang;
  late final Set<String> generic;

  /// Folded words of QuickTime's and muxers' own handler names (rules 1.1, `generic_handler_words`).
  late final List<String> handlerWords;

  /// Container -> {language tag (T code) -> why} of tags that alone are only a guess (rules 1.1,
  /// `weak_language_tags`: MOV's eng).
  final weakTags = <String, Map<String, String>>{};

  /// Subtitle codec -> kind (rules 1.1, `subtitle_kinds_rules.codecs`: closed captions = SDH).
  var captionCodecs = const <String, String>{};
  final compatible = <Set<String>>[];
  late final List<Keyword> kwAudio;
  late final List<Keyword> kwSubs;

  /// The rules' version ("1.0 (2026-10-04)").
  String get version => r['version'] as String? ?? '?';

  /// Rules 1.3 or later (`default_flag`, `language_variants`): the regional variants, the remux and
  /// check_film.py 1.3's report.
  bool get since13 => r.containsKey('default_flag') || r.containsKey('language_variants');

  /// 0.51.0 (P17): rules 1.11 or later (our import: `layout_titles`, `owner_folders`): the film gain to the
  /// festival's level, the plan's caption sessions.
  bool get since111 => r.containsKey('layout_titles') || r.containsKey('owner_folders');

  double w(String key) => weights[key] ?? 0;

  static List<Object?> _list(Object? v) => v is List ? v : const [];

  Map<String, Object?> map(String key) => (r[key] as Map<String, Object?>?) ?? const {};

  List<String> strings(Object? v) => [for (final x in _list(v)) x as String];

  List<String> get rolePriority => strings(r['role_priority']);
  List<String> get uniqueRoles => strings(r['unique_roles']);
  List<String> get recommendedOrder => strings(r['recommended_order']);

  Map<String, Object?> get subtitleKindsRules => map('subtitle_kinds_rules');
  Map<String, Object?> get subtitleCodecs => map('subtitle_codecs');

  /// Rules 1.2 (ADR-0019) `version_priority`; a rules file of 1.1 gets 1.2's table
  /// ([defaultVersionPriority]), so the player plans the same versions with either.
  Map<String, Object?> get versionPriority => r['version_priority'] is Map<String, Object?> ? map('version_priority') : defaultVersionPriority;

  /// Rules 1.2 `cinema_layout` (HI on channel 7, VI-N on channel 8), else 1.2's.
  Map<String, Object?> get cinemaLayout => r['cinema_layout'] is Map<String, Object?> ? map('cinema_layout') : defaultCinemaLayout;

  /// Rules 1.2 `stem_mix` (the describer's voice over the original), else 1.2's.
  Map<String, Object?> get stemMix => r['stem_mix'] is Map<String, Object?> ? map('stem_mix') : defaultStemMix;

  /// Rules 1.2 `loudness` (target, true peak, the reference role), else 1.2's.
  Map<String, Object?> get loudness => r['loudness'] is Map<String, Object?> ? map('loudness') : defaultLoudness;

  static List<Keyword> _keywords(Map<String, Object?> table) {
    final out = <Keyword>[];
    for (final role in table.entries) {
      for (final l in (role.value! as Map<String, Object?>).entries) {
        for (final wd in _list(l.value)) {
          out.add(Keyword(role.key, l.key, wd as String));
        }
      }
    }
    return out;
  }

  static final _three = RegExp(r'^[a-z]{3}$');

  /// (T code, how) for an ISO 639-2 B/T or 639-1 code or a BCP 47 tag, or (null, why).
  (String?, String) language(String? code) {
    if (code == null) return (null, 'no language tag');
    final c = code.trim().replaceAll('_', '-');
    if (noLang.contains(c.toLowerCase())) return (null, "language tag '$c' names no language");
    final primary = c.split('-')[0].toLowerCase();
    final e = lang[primary];
    if (e == null) {
      if (_three.hasMatch(primary)) return (primary, "language tag '$c' (not in the rules' list)");
      return (null, "language tag '$c' is not a language code");
    }
    final kinds = <String>[];
    if (primary == e.t) kinds.add('ISO 639-2/T');
    if (primary == e.b) kinds.add('ISO 639-2/B');
    if (primary == e.one) kinds.add(c.contains('-') ? 'BCP 47' : 'ISO 639-1');
    if (c.contains('-') && !kinds.contains('BCP 47')) kinds.add('BCP 47');
    if (e.individual.contains(primary)) kinds.add('ISO 639-3, an individual language of ${e.t}');
    return (e.t, "language tag '$c' (${kinds.join(', ')}) = ${e.en}");
  }

  LangEntry? langEntry(String? t) => lang[t ?? ''];

  /// The English name of [t] (or [t] itself).
  String nameEn(String? t) => langEntry(t)?.en ?? t ?? '?';

  /// The Greek name of [t] (or [t] itself).
  String nameEl(String? t) => langEntry(t)?.el ?? t ?? '?';

  /// The languages a title names ("English", "Ελληνικά"), in the rules' order.
  List<String> titleLanguages(String? text) => [for (final (t, _) in titleLanguageHits(text).$1) t];

  /// Rules 1.3 (tracks.py `title_language_hits`): the languages a title names ([(T code, English
  /// name)]) and the regional variants it names ([(variant entry, the word)]): the variants' words are
  /// taken out first ("Latin American" is Spanish es-419, never Latin); a language marked `only_alone`
  /// counts only when nothing else is named.
  (List<(String, String)>, List<(Map<String, Object?>, String)>) titleLanguageHits(String? text) {
    var f = fold(text);
    final found2 = <(Map<String, Object?>, String)>[];
    for (final (re, e) in variants) {
      final m = re.firstMatch(f);
      if (m == null) continue;
      if (!found2.any((v) => identical(v.$1, e))) found2.add((e, m[0]!));
      f = f.substring(0, m.start) + ' ' * (m.end - m.start) + f.substring(m.end);
    }
    var found = <(String, String)>[];
    for (final (re, t) in _langWordRe) {
      if (!found.any((x) => x.$1 == t) && re.hasMatch(f)) found.add((t, langEntry(t)?.en ?? t));
    }
    for (final (e, _) in found2) {
      final names = e['names'];
      if (names is String && names.isNotEmpty && !found.any((x) => x.$1 == names)) found.add((names, '${e['en'] ?? names}'));
    }
    if (found.length > 1 || found2.isNotEmpty) found = [for (final x in found) if (!onlyAlone.contains(x.$1)) x];
    return (found, found2);
  }

  static final _wordRe = uRe(r'[\p{L}\p{N}_.+-]+');
  static final _numberRe = uRe(r'^[\p{Nd}.+-]+(ch|k|khz|kbps|bit)?$');

  /// A title made only of generic words and numbers ("Track 3", "Stereo", "SoundHandler").
  bool isGeneric(String? text) {
    for (final m in _wordRe.allMatches(fold(text))) {
      final w = m[0]!;
      if (!generic.contains(w) && !_numberRe.hasMatch(w)) return false;
    }
    return true;
  }

  /// Rules 1.5 (ADR-0027 point 4; tracks.py `channel_list_title`): the channel labels a sound track's title
  /// lists after cinema_layout.title_prefix ('DCP channels L,R,C,LFE,Ls,Rs,HI,VI-N', the title dcp.py gives a
  /// DCP's sound), else null.
  List<String>? channelListTitle(String? title) {
    final prefix = cinemaLayout['title_prefix'];
    if (prefix is! String || prefix.isEmpty || title == null || !title.startsWith(prefix)) return null;
    return [for (final x in title.substring(prefix.length).split(',')) x.trim()];
  }

  /// P11o: [title] as a broadcast's program info, or null when it says nothing a listener needs:
  /// empty, generic ("Track 3", "Stereo"), a handler name, or only language names, language codes and
  /// regional words with generic words ("English", "Ελληνικά 5.1", rules 1.4: "PT-BR 5.1", "Ingles
  /// 5.1": the rules' own program info says it better). Else the title, its spaces folded, e.g.
  /// "Ελληνικά - μεταγλώττιση", "Audio description" (tracks.py `usable_title`).
  String? usableTitle(String? title) {
    final t = (title ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');
    if (t.isEmpty || t.codeUnits.any((c) => c < 0x20 || c == 0x7f)) return null;
    if (isGeneric(t) || isHandlerName(t)) return null;
    // rules 1.5: a DCP channel list is not a name
    if (channelListTitle(t) != null) return null;
    var f = fold(t);
    for (final (re, _) in variants) {
      f = f.replaceAllMapped(re, (m) => ' ' * m[0]!.length);
    }
    for (final m in _wordRe.allMatches(f)) {
      final w = m[0]!;
      if (generic.contains(w) || _numberRe.hasMatch(w) || noLang.contains(w) || lang.containsKey(w)) continue;
      if (w.contains('-') && language(w).$1 != null && lang.containsKey(w.split('-')[0])) continue;
      if (langWords.any((x) => w.startsWith(x.$1))) continue;
      return t;
    }
    return null;
  }

  /// Rules 1.4: the `language_regions` entry of a BCP 47 variant (pt-BR, zh-Hant-TW), without regard
  /// to case; else the entry of the tag without its last subtag (zh-Hant-MO -> zh-Hant); else null.
  Map<String, Object?>? region(String? tag) {
    final parts = (tag ?? '').replaceAll('_', '-').toLowerCase().split('-');
    while (parts.length > 1) {
      final e = regions[parts.join('-')];
      if (e != null) return e;
      parts.removeLast();
    }
    return null;
  }

  /// A QuickTime or muxer handler name in any language ("Module de gestion sonore"): says nothing.
  bool isHandlerName(String? text) {
    final f = fold(text);
    return handlerWords.any(f.contains);
  }

  /// Why a language tag alone is only a guess in [container] (MOV's eng), else null.
  String? weakTag(String container, String? lang) => weakTags[container]?[lang];

  /// The roles (or kinds) of [table] whose keywords [text] holds: (role, keyword), each role once.
  List<(String, String)> rolesIn(String? text, List<Keyword> table) {
    if (text == null || text.isEmpty) return const [];
    final f = fold(text);
    final hits = <(String, String)>[];
    for (final k in table) {
      final target = k.lang == 'tokens' ? text : f;
      if (k.re.hasMatch(target) && !hits.any((h) => h.$1 == k.role)) hits.add((k.role, k.word));
    }
    return hits;
  }

  bool compatiblePair(String a, String b) => a == b || compatible.any((p) => p.length == 2 && p.contains(a) && p.contains(b));
}

/// Where the rules file is: [explicit], else `AURACAST_TRACK_RULES`, else `tracks_rules.json` next
/// to the app (the festival package puts it in `data`), else `tools/media/tracks_rules.json` in a
/// folder above [start] (a checkout of the repo). Null when none is found.
String? findTrackRules({String? explicit, String? start, Map<String, String>? env}) {
  final e = env ?? Platform.environment;
  for (final p in [explicit, e['AURACAST_TRACK_RULES']]) {
    if (p != null && p.isNotEmpty && File(p).existsSync()) return p;
  }
  final sep = Platform.pathSeparator;
  final exeDir = File(Platform.resolvedExecutable).parent.path;
  for (final p in ['$exeDir${sep}data${sep}tracks_rules.json', '$exeDir${sep}tracks_rules.json']) {
    if (File(p).existsSync()) return p;
  }
  for (final from in [start ?? Directory.current.path, exeDir]) {
    var d = Directory(from).absolute;
    for (var i = 0; i < 12; i++) {
      final p = '${d.path}${sep}tools${sep}media${sep}tracks_rules.json';
      if (File(p).existsSync()) return p;
      final up = d.parent;
      if (up.path == d.path) break;
      d = up;
    }
  }
  return null;
}

// ---- rules 1.2 (ADR-0019) for a rules file of 1.1 -----------------------------------------------------

/// tracks_rules.json 1.2's `version_priority` (tools/media/README.md "The priority list").
const defaultVersionPriority = <String, Object?>{
  'hall_language': 'ell',
  'auracast': 4,
  'max_versions': 8,
  'order': [
    {'id': 'original', 'roles': ['original'], 'slot': 'INT'},
    {'id': 'hall', 'roles': ['dub', 'original'], 'language': 'hall', 'repeat_original': true, 'slot': '{LANG}'},
    {'id': 'ad', 'roles': ['ad'], 'prefer_language': 'hall', 'slot': 'AD'},
    {
      'id': 'access', 'roles': ['kids', 'hoh', 'easy'], 'prefer_language': 'hall', 'max': 3, 'one_per_role': true, //
      'slot': 'KIDS', 'role_slots': {'kids': 'KIDS', 'hoh': 'CLEAR', 'easy': 'EASY'},
    },
    {
      // rules 1.8 (0.41.0, P12h): 14 = the mono16 layout's 16 positions minus the original and the hall's version
      'id': 'other', 'roles': ['dub', 'ad', 'kids', 'hoh', 'easy'], 'max': 14, //
      'role_slots': {'dub': '{LANG}', 'ad': 'AD-{LANG}', 'kids': 'KIDS-{LANG}', 'hoh': 'CLEAR-{LANG}', 'easy': 'EASY-{LANG}'},
    },
    {'id': 'commentary', 'roles': ['commentary'], 'max': 8, 'slot': 'COMM'},
  ],
  'position_slots': ['INT', 'EL', 'AD', 'KIDS', 'V5', 'V6', 'V7', 'V8'],
  'compress_roles': ['ad', 'kids', 'hoh', 'easy'],
};

/// tracks_rules.json 1.2's `cinema_layout`.
const defaultCinemaLayout = <String, Object?>{
  'hi_channel': 7,
  'vin_channel': 8,
  'main_channels': 6,
  'label_words': ['HI', 'VI-N', 'VIN', 'VI'],
  'layout_weight': 0.7,
  'label_weight': 0.9,
};

/// tracks_rules.json 1.2's `stem_mix`.
const defaultStemMix = <String, Object?>{'threshold': 0.0126, 'ratio': 2, 'attack_ms': 50, 'release_ms': 800};

/// tracks_rules.json 1.2's `loudness`.
const defaultLoudness = <String, Object?>{'target_lufs': -23.0, 'true_peak_dbtp': -2.0, 'reference_role': 'original'};
