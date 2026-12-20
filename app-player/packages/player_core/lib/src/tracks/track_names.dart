// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Names from each film's languages (rules 1.4, ADR-0022 / U20): tools/media/tracks.py's
/// `name_versions` and its helpers in Dart (P11s). Every decided version's Broadcast Name is
/// `{venue} {CODE}[ {ROLE}]` ("Cinema PT-BR", "Cinema EL AD"; Latin letters, at most 32 bytes, unique
/// within the film) and its Program Info the version's own language name and role word in that
/// language ("Português (Brasil) · dublagem", "English · original"), else in the festival's language,
/// or the film's own track title when it says something (P11o's rule). A rules file before 1.4 has no
/// `naming`: the names stay the 1.3 ones ([namingOf] is null).
library;

import 'dart:convert';

import 'bare_table.dart';
import 'recogniser.dart';
import 'track_plan.dart';
import 'track_rules.dart';

/// The rules' naming, or null for a rules file before 1.4.
Map<String, Object?>? namingOf(TrackRules rules) => rules.naming.isEmpty ? null : rules.naming;

/// The venue a rules file names (`naming.venue`, else "Cinema").
String defaultVenueOf(TrackRules rules) => '${rules.naming['venue'] ?? 'Cinema'}';

/// The festival's language a rules file names (`naming.festival_language`, else Greek).
String defaultFestivalLanguageOf(TrackRules rules) => '${rules.naming['festival_language'] ?? 'ell'}';

int _bytes(String s) => utf8.encode(s).length;

/// [text] cut to at most [n] UTF-8 bytes, at a character, trailing spaces dropped (tracks.py
/// `utf8_cut`).
String utf8Cut(String? text, int n) {
  final t = text ?? '';
  if (_bytes(t) <= n) return t;
  final b = StringBuffer();
  var used = 0;
  for (final r in t.runes) {
    final c = String.fromCharCode(r);
    final k = _bytes(c);
    if (used + k > n) break;
    b.write(c);
    used += k;
  }
  return b.toString().trimRight();
}

String _bare(String text) {
  final b = StringBuffer();
  for (final r in text.runes) {
    final f = bareTable[r];
    if (f != null) {
      b.write(f);
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString();
}

bool _isUpper(String c) => c != c.toLowerCase() && c == c.toUpperCase();

String _capitalize(String m) => m.isEmpty ? m : m[0].toUpperCase() + m.substring(1).toLowerCase();

/// [text] in the Latin letters a Broadcast Name may hold (rules `naming.name_chars`): accents
/// dropped, Greek and Cyrillic transliterated (`naming.transliterate`), anything else left out,
/// spaces folded (tracks.py `latin_text`).
String latinText(String? text, TrackRules rules) {
  final nm = rules.naming;
  final tr = nm['transliterate'] is Map ? (nm['transliterate']! as Map).cast<String, Object?>() : const <String, Object?>{};
  final s = [for (final r in _bare(text ?? '').runes) String.fromCharCode(r)];
  final out = StringBuffer();
  var i = 0;
  while (i < s.length) {
    var done = false;
    for (final n in const [2, 1]) {
      if (i + n > s.length) continue;
      final part = s.sublist(i, i + n).join();
      final m = tr[part.toLowerCase()];
      if (m is String) {
        out.write(_isUpper(s[i]) && m.isNotEmpty ? _capitalize(m) : m);
        i += n;
        done = true;
        break;
      }
    }
    if (!done) {
      out.write(s[i]);
      i++;
    }
  }
  final chars = '${nm['name_chars'] ?? "A-Za-z0-9 &'.+-"}';
  final t = out.toString().replaceAll(RegExp('[^$chars]'), ' ');
  return t.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// What the names say about a version's language (tracks.py `language_naming`).
class LanguageNaming {
  LanguageNaming({
    required this.language,
    required this.tag,
    required this.code,
    required this.endonym,
    required this.en,
    required this.el,
    required this.script,
    required this.pack,
    this.words = const {},
  });

  /// ISO 639-2/T.
  final String language;

  /// BCP 47: the variant (pt-BR), else the ISO 639-1 code (or the T code).
  final String tag;

  /// The display code: PT-BR, ES-LA, ZH-HANT, EN.
  final String code;
  final String? endonym;
  final String en;
  final String el;
  final String? script;

  /// The pack of role words its program info uses.
  final String pack;

  /// The region's own role words (pt-BR's "dublagem").
  final Map<String, String> words;
}

/// [lang] and its BCP 47 [variant] (from the file only) as the names see it, or null without a
/// language.
LanguageNaming? languageNaming(String? lang, String? variant, TrackRules rules) {
  if (lang == null || lang.isEmpty) return null;
  final e = rules.langEntry(lang);
  final raw = e?.raw ?? const <String, Object?>{};
  String? s(Object? v) => v is String && v.isNotEmpty ? v : null;
  var code = s(raw['code']) ?? (s(raw['1']) ?? lang).toUpperCase();
  var tag = s(raw['1']) ?? lang;
  var endonym = s(raw['endonym']);
  var en = s(raw['en']) ?? lang;
  var el = s(raw['el']) ?? en;
  var script = s(raw['script']);
  final pack = s(raw['pack']) ?? '${rules.naming['fallback_pack'] ?? 'eng'}';
  var words = const <String, String>{};
  if (variant != null && variant.isNotEmpty) {
    final reg = rules.region(variant);
    tag = variant;
    if (reg != null) {
      code = s(reg['code']) ?? code;
      endonym = s(reg['endonym']) ?? endonym;
      en = s(reg['en']) ?? en;
      el = s(reg['el']) ?? el;
      script = s(reg['script']) ?? script;
      final w = reg['role_words'];
      words = w is Map ? {for (final x in w.entries) '${x.key}': '${x.value}'} : const {};
    } else {
      final sub = variant.replaceAll('_', '-').split('-').skip(1).toList();
      final alpha = RegExp(r'^\p{L}+$', unicode: true);
      final extra = sub.where((x) => x.length == 4 && alpha.hasMatch(x)).firstOrNull ??
          sub.where((x) => (x.length == 2 && alpha.hasMatch(x)) || (x.length == 3 && RegExp(r'^\d{3}$').hasMatch(x))).firstOrNull;
      if (extra != null) code = '$code-${extra.toUpperCase()}';
    }
  }
  return LanguageNaming(language: lang, tag: tag, code: code, endonym: endonym, en: en, el: el, script: script, pack: pack, words: words);
}

bool _ownPack(LanguageNaming? info, TrackRules rules) =>
    info != null && (info.endonym ?? '').isNotEmpty && info.pack == info.language && rules.roleWords.containsKey(info.pack);

String _festivalPack(String festival, TrackRules rules) {
  final p = rules.langEntry(festival)?.pack;
  return p != null && rules.roleWords.containsKey(p) ? p : '${rules.naming['fallback_pack'] ?? 'eng'}';
}

Map<String, String> _words(String? pack, LanguageNaming? info, TrackRules rules) {
  final w = {...(rules.roleWords[pack] ?? rules.roleWords['eng'] ?? const {})};
  if (info != null && pack == info.language) w.addAll(info.words);
  return w;
}

String _sep(TrackRules rules) => '${rules.naming['separator'] ?? ' · '}';
int _maxInfo(TrackRules rules) => (rules.naming['max_program_info_bytes'] as num? ?? 63).toInt();
int _maxName(TrackRules rules) => (rules.naming['max_name_bytes'] as num? ?? 32).toInt();

final _bracketTail = RegExp(r'\s*[(（].*[)）]\s*$');

/// "`<language name> · <role word>`" within the program info's bytes: a name too long loses its region
/// in brackets first, then the text is cut at a word (tracks.py `_info_text`).
String _infoText(String name, String word, TrackRules rules) {
  final sep = _sep(rules);
  final mx = _maxInfo(rules);
  var text = '$name$sep$word';
  if (_bytes(text) > mx && _bracketTail.hasMatch(name)) text = '${name.replaceFirst(_bracketTail, '')}$sep$word';
  return cutWords(text, mx, sep);
}

/// [text] within [mx] UTF-8 bytes, cut at a word when it has to be cut, no separator left at the end
/// (tracks.py `_cut_words`).
String cutWords(String text, int mx, [String sep = ' · ']) {
  if (_bytes(text) <= mx) return text;
  var cut = utf8Cut(text, mx);
  final nxt = text.length > cut.length ? text[cut.length] : '';
  if (nxt.isNotEmpty && nxt.trim().isNotEmpty && cut.contains(' ')) cut = cut.substring(0, cut.lastIndexOf(' '));
  cut = cut.trimRight();
  final s = sep.trim();
  if (s.isNotEmpty && cut.endsWith(s)) cut = cut.substring(0, cut.length - s.length).trimRight();
  return cut.isNotEmpty ? cut : utf8Cut(text, mx);
}

String _withPhrase(String info, String phrase, int mx) {
  final tail = ' ($phrase)';
  final room = mx - _bytes(tail);
  return info.isNotEmpty ? (room > 0 ? cutWords(info, room) : '') + tail : phrase;
}

String _cap(String t) => t.isEmpty ? t : t[0].toUpperCase() + t.substring(1);

/// A version's (Program Info, how, the language of its words) (tracks.py `program_info`): the film's
/// own track [title] when it says something (`title`), else "`<endonym> · <role word>`" in the
/// version's own language (`words`), else in the festival's language (`festival`).
///
/// 0.54.0 (P24), rules 1.13 (media/names-1108): [mixed] = a voice stem mixed over the original (`stem_over`): it plays
/// the film with the describer, so its own title (the stem alone: "AD narration only (clean, no film)") is never its
/// program info: its role's words.
(String, String, String?) programInfoOf(String role, LanguageNaming? info, String? title, String festival, TrackRules rules,
    {bool mixed = false}) {
  final mx = _maxInfo(rules);
  final own = mixed ? null : rules.usableTitle(title);
  if (own != null) return (utf8Cut(own, mx), 'title', null);
  if (_ownPack(info, rules)) {
    final w = _words(info!.language, info, rules);
    return (_infoText(info.endonym!, w[role] ?? role, rules), 'words', info.language);
  }
  return (festivalInfo(role, info, festival, rules), 'festival', _festivalPack(festival, rules));
}

/// A version's program info in the festival's language (its pack, else English) (tracks.py
/// `festival_info`).
String festivalInfo(String role, LanguageNaming? info, String festival, TrackRules rules) {
  final pack = _festivalPack(festival, rules);
  final w = _words(pack, info != null && pack == info.language ? info : null, rules);
  if (info == null) return utf8Cut(_cap(w[role] ?? role), _maxInfo(rules));
  final p1 = rules.langEntry(pack)?.one;
  final String name;
  if (pack == info.language && (info.endonym ?? '').isNotEmpty) {
    name = info.endonym!;
  } else if (p1 == 'en') {
    name = info.en;
  } else if (p1 == 'el') {
    name = info.el;
  } else {
    name = (info.endonym ?? '').isNotEmpty ? info.endonym! : info.en;
  }
  return _infoText(name, w[role] ?? role, rules);
}

/// "{venue} {rest}" within the name's bytes: the venue is cut (at a word when it can), never the code
/// or the role (tracks.py `_name`).
String venueName(String venue, String rest, TrackRules rules) {
  final mx = _maxName(rules);
  final room = mx - _bytes(rest) - 1;
  final head = room > 0 ? (venue.length > room ? cutWords(venue, room, ' ') : venue) : '';
  return head.isNotEmpty ? '$head $rest' : utf8Cut(rest, mx);
}

/// 0.54.2, rules 1.14 (2026-11-13: `naming.venue_in_name` false; tracks.py `_name_roled`): `<CODE> - <ROLE>`
/// ('EL - ORIG', 'PT-BR - DUB'); without a language the role alone ('ORIG'), with `no_language_fill` in front when that is
/// shorter than `min_name_bytes` ('UND - AD'); ' 2', ' 3' for a name that is taken ([k] > 0). At most
/// `max_name_bytes`, the suffix kept.
String _nameRoled(String? code, String word, int k, TrackRules rules, String slot) {
  final nm = rules.naming;
  final sep = nm['role_join'] is String ? nm['role_join'] as String : ' - ';
  var base = (code != null && code.isNotEmpty) ? code + (word.isNotEmpty ? '$sep$word' : '') : (word.isNotEmpty ? word : slot);
  final fill = nm['no_language_fill'];
  if ((code == null || code.isEmpty) && fill is String && fill.isNotEmpty && _bytes(base) < (nm['min_name_bytes'] as num? ?? 4)) {
    base = '$fill$sep$base';
  }
  final tail = k > 0 ? ' $k' : '';
  return utf8Cut(base, _maxName(rules) - _bytes(tail)) + tail;
}

/// 0.55.0: the Broadcast Name of a version of [role] in [lang] under rules 1.14+ (`<CODE> - <ROLE>`, the role word from
/// `name_role_codes`, without a language from `no_language_codes`): the rules' parity cases (lang_vectors.json
/// rules_1_15 `names`).
String roledNameOf(String role, String? lang, TrackRules rules) {
  final nm = rules.naming;
  final l = languageNaming(lang, null, rules);
  final codes = (nm['name_role_codes'] as Map?) ?? const {};
  var rc = codes.containsKey(role) ? '${codes[role] ?? ''}' : role.toUpperCase();
  if (l == null) {
    final w = ((nm['no_language_codes'] as Map?) ?? const {})[role];
    if (w is String && w.isNotEmpty) rc = w;
  }
  return _nameRoled(l?.code, rc, 0, rules, role.toUpperCase());
}

/// The plan's naming record (tracks.json `naming`): the venue as written, as given, the festival's
/// language and the template.
class PlanNaming {
  const PlanNaming({required this.venue, required this.venueGiven, required this.festivalLanguage, this.template, this.rules = '1.4'});

  factory PlanNaming.fromJson(Object? j) {
    final m = j is Map ? j : const {};
    return PlanNaming(
        venue: '${m['venue'] ?? 'Cinema'}',
        venueGiven: '${m['venue_given'] ?? m['venue'] ?? 'Cinema'}',
        festivalLanguage: '${m['festival_language'] ?? 'ell'}',
        template: m['template'] as String?,
        rules: '${m['rules'] ?? '1.4'}');
  }

  final String venue;
  final String venueGiven;
  final String festivalLanguage;
  final String? template;
  final String rules;

  Map<String, Object?> toJson() =>
      {'rules': rules, 'venue': venue, 'venue_given': venueGiven, 'festival_language': festivalLanguage, 'template': template};
}

/// The Broadcast Name and Program Info of every decided version of [versions] (tracks.py
/// `name_versions`, rules 1.4): each version's [PlanSlot.broadcast] gets its new name and program
/// info and the 1.4 fields; a -FillMissing broadcast is named after the original it plays ("Cinema EN
/// 2"). [venue], [festival]: the festival's settings (null: the rules'). Returns the naming record and
/// the warnings (a venue that is not in Latin letters).
(PlanNaming, List<String>) nameVersions(List<PlanSlot> versions, TrackRules rules, {String? venue, String? festival}) {
  final nm = rules.naming;
  final venueIn = venue ?? defaultVenueOf(rules);
  final lat = latinText(venueIn, rules);
  final vLat = lat.isEmpty ? 'Cinema' : lat;
  final fest = (festival == null || festival.isEmpty) ? defaultFestivalLanguageOf(rules) : festival;
  final mxInfo = _maxInfo(rules);
  final warnings = <String>[];
  // rules 1.14: '<CODE> - <ROLE>', no venue word ([_nameRoled])
  final roled = nm['venue_in_name'] == false;
  final rw = nm['name_role_codes'] is Map ? (nm['name_role_codes']! as Map).cast<String, Object?>() : const <String, Object?>{};
  if (!roled && vLat != venueIn.trim()) warnings.add("the venue '$venueIn' is written '$vLat' in the Broadcast Names (Latin letters only)");
  final roleCodes = nm['role_codes'] is Map ? (nm['role_codes']! as Map).cast<String, Object?>() : const <String, Object?>{};
  final noLang = nm['no_language_codes'] is Map ? (nm['no_language_codes']! as Map).cast<String, Object?>() : const <String, Object?>{};
  final taken = <String>{};
  // 0.51.0 (P17), rules 1.10 (naming.repeat_role_code): a version that the hall's version repeats is named with the OV
  // word ('Cinema EL OV'), the repeat with the plain language ('Cinema EL'): never 'Cinema EL 2'.
  final repeated = {for (final v in versions) if (v.use != null && v.sameAs != null && v.priority != 'filled') v.sameAs};
  final ovCode = nm['repeat_role_code'];
  for (final v in versions) {
    final b = v.broadcast;
    if (v.use == null || b == null) continue;
    final t = v.track!;
    late final String rest;
    late final String info;
    String? rcode;
    var rword = '';
    late BroadcastName next;
    if (v.priority == 'filled') {
      final first = versions[0].broadcast ?? const BroadcastName(name: '');
      final fpk = _festivalPack(fest, rules);
      final own = first.programInfoFrom == 'words';
      final pk = own ? first.programInfoLanguage : fpk;
      final phrase = _words(pk, null, rules)['no_own_version'] ?? 'no own version';
      rest = first.code ?? (noLang['original'] as String?) ?? v.slot;
      // rules 1.14: the whole rest of the original's name (EN - ORIG, numbered EN - ORIG 2)
      rcode = first.code;
      rword = (first.roleCode ?? '').isNotEmpty ? first.roleCode! : '${rw['original'] ?? 'ORIG'}';
      info = _withPhrase(own ? first.programInfo : (first.festivalProgramInfo ?? ''), phrase, mxInfo);
      next = b.copyWith14(
        code: first.code,
        language: first.language,
        languageTag: first.languageTag,
        endonym: first.endonym,
        script: first.script,
        roleCode: roled ? rword : '',
        programInfoFrom: 'filled',
        programInfoLanguage: pk,
        festivalProgramInfo: _withPhrase(first.festivalProgramInfo ?? '', _words(fpk, null, rules)['no_own_version'] ?? 'no own version', mxInfo),
      );
    } else {
      var role = t.role != 'unknown' ? t.role : (slotRole[positionNames[v.n - 1]] ?? 'original');
      if (role == 'narration') role = 'ad'; // rules 1.11: an AD voice stem
      final l = languageNaming(t.language, t.languageVariant, rules);
      var rc = roleCodes.containsKey(role) ? '${roleCodes[role] ?? ''}' : role.toUpperCase();
      if (roled) {
        rc = rw.containsKey(role) ? '${rw[role] ?? ''}' : role.toUpperCase();
        if (l == null) {
          final w = noLang[role];
          if (w is String && w.isNotEmpty) rc = w;
        }
      } else if (repeated.contains(v.n) && role == 'original' && ovCode is String && ovCode.isNotEmpty) {
        rc = ovCode;
      }
      rcode = l?.code;
      rword = rc;
      if (l != null) {
        rest = l.code + (rc.isNotEmpty ? ' $rc' : '');
      } else {
        rest = rc.isNotEmpty ? rc : ((noLang[role] as String?) ?? v.slot);
      }
      final (pi, how, wordsLang) = programInfoOf(role, l, t.title, fest, rules, mixed: v.stemOver != null);
      info = pi;
      next = b.copyWith14(
        code: l?.code,
        roleCode: rc,
        language: l?.language,
        languageTag: l?.tag,
        endonym: l?.endonym,
        script: l?.script,
        programInfoFrom: how,
        programInfoLanguage: wordsLang,
        festivalProgramInfo: festivalInfo(role, l, fest, rules),
      );
    }
    var r = rest;
    var name = roled ? _nameRoled(rcode, rword, 0, rules, v.slot) : venueName(vLat, r, rules);
    var k = 2;
    while (taken.contains(name)) {
      r = '$rest $k';
      name = roled ? _nameRoled(rcode, rword, k, rules, v.slot) : venueName(vLat, r, rules);
      k++;
    }
    taken.add(name);
    // 0.54.2: a name without a venue is its own rest: the player writes it as it is (hubNameOf), takes no venue
    if (roled) r = name;
    v.broadcast = next.copyWith14(name: name, programInfo: info, name13: b.name, programInfo13: b.programInfo, nameRest: r);
  }
  return (PlanNaming(venue: vLat, venueGiven: venueIn, festivalLanguage: fest, template: nm['template'] as String?), warnings);
}

/// [name] of a 1.4 broadcast with another venue: "{venue} {rest}" ([BroadcastName.nameRest], the
/// code, role and number), cut as the rules cut it. Null when [b] has no rest (a name before 1.4, or
/// one the operator typed).
String? renameForVenue(BroadcastName b, String venue, TrackRules rules) {
  final rest = b.nameRest;
  if (rest == null || rest.isEmpty) return null;
  // 0.54.2: a name the rules made without a venue (rules 1.14: the name is its own rest) takes none
  if (b.name == rest) return null;
  final lat = latinText(venue, rules);
  return venueName(lat.isEmpty ? 'Cinema' : lat, rest, rules);
}

/// The language naming of a recognised track (its variant included).
LanguageNaming? trackNaming(RecognisedTrack t, TrackRules rules) => languageNaming(t.language, t.languageVariant, rules);
