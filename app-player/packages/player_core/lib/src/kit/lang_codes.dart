// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Language codes for Auracast (docs/show-profile.md "Language codes (ISO 639-3, 2026-10-24)"): the
/// Language LTV is three lowercase ISO 639-3 letters, so `[broadcast.N] lang` and `[phone.N] lang` take
/// ISO 639-2/B (`gre`), ISO 639-1 (`el`) and BCP 47 tags (`pt-BR`) and store ISO 639-3, as
/// show_profile.c's show_lang_to_639_3() (the port; 0.46.0, P12q).
library;

/// show_lang_result_t.
enum LangResult {
  /// Not a language code it knows (SHOW_LANG_BAD).
  bad,

  /// Already ISO 639-3, stored lowercase (SHOW_LANG_KEPT).
  kept,

  /// Rewritten: ISO 639-2/B, ISO 639-1 or a BCP 47 tag's subtags dropped (SHOW_LANG_NORMALISED).
  normalised,
}

/// SHOW_LANG_CODE_MAX: the longest lang value the parser takes (`sr-Latn-RS`).
const langCodeMax = 15;

/// The twenty ISO 639-2/B (bibliographic) codes that differ from ISO 639-3 (LANG_B_TO_3).
const Map<String, String> lang639bTo3 = {
  'alb': 'sqi', 'arm': 'hye', 'baq': 'eus', 'bur': 'mya', 'chi': 'zho', 'cze': 'ces', 'dut': 'nld', //
  'fre': 'fra', 'geo': 'kat', 'ger': 'deu', 'gre': 'ell', 'ice': 'isl', 'mac': 'mkd', 'mao': 'mri', //
  'may': 'msa', 'per': 'fas', 'rum': 'ron', 'slo': 'slk', 'tib': 'bod', 'wel': 'cym',
};

/// Every ISO 639-1 code (macrolanguages to the macrolanguage code, `ar` ara), then the withdrawn ones
/// old Java and Android still write (`iw`, `in`, `ji`, `mo`, `sh`) (LANG_1_TO_3).
const Map<String, String> lang639_1To3 = {
  'aa': 'aar', 'ab': 'abk', 'ae': 'ave', 'af': 'afr', 'ak': 'aka', 'am': 'amh', 'an': 'arg', 'ar': 'ara', //
  'as': 'asm', 'av': 'ava', 'ay': 'aym', 'az': 'aze', 'ba': 'bak', 'be': 'bel', 'bg': 'bul', 'bi': 'bis', //
  'bm': 'bam', 'bn': 'ben', 'bo': 'bod', 'br': 'bre', 'bs': 'bos', 'ca': 'cat', 'ce': 'che', 'ch': 'cha', //
  'co': 'cos', 'cr': 'cre', 'cs': 'ces', 'cu': 'chu', 'cv': 'chv', 'cy': 'cym', 'da': 'dan', 'de': 'deu', //
  'dv': 'div', 'dz': 'dzo', 'ee': 'ewe', 'el': 'ell', 'en': 'eng', 'eo': 'epo', 'es': 'spa', 'et': 'est', //
  'eu': 'eus', 'fa': 'fas', 'ff': 'ful', 'fi': 'fin', 'fj': 'fij', 'fo': 'fao', 'fr': 'fra', 'fy': 'fry', //
  'ga': 'gle', 'gd': 'gla', 'gl': 'glg', 'gn': 'grn', 'gu': 'guj', 'gv': 'glv', 'ha': 'hau', 'he': 'heb', //
  'hi': 'hin', 'ho': 'hmo', 'hr': 'hrv', 'ht': 'hat', 'hu': 'hun', 'hy': 'hye', 'hz': 'her', 'ia': 'ina', //
  'id': 'ind', 'ie': 'ile', 'ig': 'ibo', 'ii': 'iii', 'ik': 'ipk', 'io': 'ido', 'is': 'isl', 'it': 'ita', //
  'iu': 'iku', 'ja': 'jpn', 'jv': 'jav', 'ka': 'kat', 'kg': 'kon', 'ki': 'kik', 'kj': 'kua', 'kk': 'kaz', //
  'kl': 'kal', 'km': 'khm', 'kn': 'kan', 'ko': 'kor', 'kr': 'kau', 'ks': 'kas', 'ku': 'kur', 'kv': 'kom', //
  'kw': 'cor', 'ky': 'kir', 'la': 'lat', 'lb': 'ltz', 'lg': 'lug', 'li': 'lim', 'ln': 'lin', 'lo': 'lao', //
  'lt': 'lit', 'lu': 'lub', 'lv': 'lav', 'mg': 'mlg', 'mh': 'mah', 'mi': 'mri', 'mk': 'mkd', 'ml': 'mal', //
  'mn': 'mon', 'mr': 'mar', 'ms': 'msa', 'mt': 'mlt', 'my': 'mya', 'na': 'nau', 'nb': 'nob', 'nd': 'nde', //
  'ne': 'nep', 'ng': 'ndo', 'nl': 'nld', 'nn': 'nno', 'no': 'nor', 'nr': 'nbl', 'nv': 'nav', 'ny': 'nya', //
  'oc': 'oci', 'oj': 'oji', 'om': 'orm', 'or': 'ori', 'os': 'oss', 'pa': 'pan', 'pi': 'pli', 'pl': 'pol', //
  'ps': 'pus', 'pt': 'por', 'qu': 'que', 'rm': 'roh', 'rn': 'run', 'ro': 'ron', 'ru': 'rus', 'rw': 'kin', //
  'sa': 'san', 'sc': 'srd', 'sd': 'snd', 'se': 'sme', 'sg': 'sag', 'si': 'sin', 'sk': 'slk', 'sl': 'slv', //
  'sm': 'smo', 'sn': 'sna', 'so': 'som', 'sq': 'sqi', 'sr': 'srp', 'ss': 'ssw', 'st': 'sot', 'su': 'sun', //
  'sv': 'swe', 'sw': 'swa', 'ta': 'tam', 'te': 'tel', 'tg': 'tgk', 'th': 'tha', 'ti': 'tir', 'tk': 'tuk', //
  'tl': 'tgl', 'tn': 'tsn', 'to': 'ton', 'tr': 'tur', 'ts': 'tso', 'tt': 'tat', 'tw': 'twi', 'ty': 'tah', //
  'ug': 'uig', 'uk': 'ukr', 'ur': 'urd', 'uz': 'uzb', 've': 'ven', 'vi': 'vie', 'vo': 'vol', 'wa': 'wln', //
  'wo': 'wol', 'xh': 'xho', 'yi': 'yid', 'yo': 'yor', 'za': 'zha', 'zh': 'zho', 'zu': 'zul', //
  'iw': 'heb', 'in': 'ind', 'ji': 'yid', 'mo': 'ron', 'sh': 'hbs',
};

bool _letter(int c) => (c >= 0x41 && c <= 0x5a) || (c >= 0x61 && c <= 0x7a);
bool _digit(int c) => c >= 0x30 && c <= 0x39;

/// show_lang_to_639_3(): [code] (any case) to ISO 639-3: ISO 639-3 kept; one of the twenty ISO 639-2/B
/// codes (`gre` -> ell); ISO 639-1 (`el` -> ell; also iw, in, ji, mo, sh); either followed by BCP 47
/// subtags after `-` or `_` (`pt-BR` -> por), at most [langCodeMax] characters. Returns the result and
/// the code ('' when [LangResult.bad]).
(LangResult, String) langTo6393(String code) {
  const bad = (LangResult.bad, '');
  // (UTF-8 bytes as the C counts them: a non-ASCII character is never a letter here)
  final u = code.codeUnits;
  if (u.isEmpty || u.length > langCodeMax || u.any((c) => c > 0x7f)) return bad;
  var n = 0;
  while (n < u.length && _letter(u[n])) {
    if (n == 3) return bad; // four letters or more: no ISO 639 code
    n++;
  }
  if (n < 2) return bad;
  final base = code.substring(0, n).toLowerCase();
  // BCP 47 subtags (region, script, variant): '-' or '_', then 1..8 letters or digits, as ui_lang.
  for (var i = n; i < u.length;) {
    if (u[i] != 0x2d && u[i] != 0x5f) return bad;
    final start = ++i;
    while (i < u.length && (_letter(u[i]) || _digit(u[i]))) {
      i++;
    }
    if (i == start || i - start > 8) return bad;
  }
  if (n == 2) {
    final t = lang639_1To3[base];
    return t == null ? bad : (LangResult.normalised, t);
  }
  final t = lang639bTo3[base];
  if (t != null) return (LangResult.normalised, t);
  return (n < u.length ? LangResult.normalised : LangResult.kept, base); // subtags dropped, or kept as it was
}

/// A film's or a record's language tag as the profile stores it: ISO 639-3, or '' when it is not a
/// language code (the hub's stays). `gre` -> ell, `pt-BR` -> por, `ELL` -> ell.
String profileLang(String? code) => code == null ? '' : langTo6393(code.trim()).$2;

/// 0.53.2: ISO 639-3 `zxx`, "no linguistic content": the language of a version without speech (music and effects).
const langNoSpeech = 'zxx';
