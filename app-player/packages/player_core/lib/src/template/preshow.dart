// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Pre-show templates (ADR-0027 point 3; 0.33.0, P11y; the design notes of the player "Version 0.33.0 (P11y)"): an
/// ordered list of entries (a film, a slide, a recorded announcement, music, an operator prompt), each with
/// a duration, back-timed so the fixed entries end exactly at the feature's start while one elastic entry
/// (house music or a looping slide) takes the slack; cues as offsets from the template's start or end;
/// placeholders ({next_title}, {director}, ...) in Greek and English.
///
/// A feature names its template (`pre_show: {"template": "<id>"}`); the app expands it into ordinary
/// items before the feature, written into the show file and marked `from_template` (so the show plays on
/// a laptop without the template, and the editor's places stay right), and expands it again when the
/// feature's film, time or the template changes ([expandPreShows]). Films become film items (their out
/// point at the entry's duration), the other entries intermission items with their picture, music,
/// prompt or announcement; the elastic one ends at its wall-clock time (`until`). The feature's own timed
/// start stays: the scheduler does not arm it while its pre-show plays (the last entry starts it).
library;

import 'dart:convert';
import 'dart:io';

import '../show/show.dart';
import '../util/atomic_file.dart';

class PreShowException implements Exception {
  PreShowException(this.problems, {this.path});

  final List<String> problems;
  final String? path;

  @override
  String toString() => '${path ?? 'pre-show template'}: ${problems.join('; ')}';
}

enum EntryKind {
  film('film'),
  slide('slide'),
  announcement('announcement'),
  music('music'),
  prompt('prompt');

  const EntryKind(this.json);
  final String json;

  static EntryKind? fromJson(Object? s) => values.where((v) => v.json == s).firstOrNull;
}

/// A text in Greek and English (`{"en": ..., "el": ...}`, or one string for both).
class Bilingual {
  const Bilingual({this.en = '', this.el = ''});

  final String en;
  final String el;

  static Bilingual of(Object? v) => switch (v) {
        String s => Bilingual(en: s, el: s),
        Map<Object?, Object?> m => Bilingual(en: '${m['en'] ?? m['el'] ?? ''}', el: '${m['el'] ?? m['en'] ?? ''}'),
        _ => const Bilingual(),
      };

  bool get isEmpty => en.isEmpty && el.isEmpty;

  /// In [lang] (`el` or anything else = English), the other language when it is empty.
  String inLang(String lang) => lang == 'el' ? (el.isEmpty ? en : el) : (en.isEmpty ? el : en);

  Object toJson() => en == el ? en : {'en': en, 'el': el};
}

/// One entry of a template.
class PreShowEntry {
  const PreShowEntry({
    required this.kind,
    this.title = const Bilingual(),
    this.file,
    this.picture,
    this.announce,
    this.text = const Bilingual(),
    this.durationS,
    this.elastic = false,
    this.endGo = false,
    this.musicVolume = IntermissionConfig.defaultMusicVolume,
    this.extra = const {},
  });

  final EntryKind kind;
  final Bilingual title;

  /// The film (film), the music file (music).
  final String? file;

  /// The picture on the projector (slide: required; the others: optional, else the intermission slide).
  final String? picture;

  /// The voice library's announcement id (announcement).
  final String? announce;

  /// The prompt's text (prompt; optional on the others).
  final Bilingual text;

  /// Its length (s); null only for the elastic entry.
  final int? durationS;
  final bool elastic;

  /// The entry waits for the operator's GO at its end (a prompt, by default); else it goes on by itself.
  final bool endGo;
  final int musicVolume;
  final Map<String, Object?> extra;

  Map<String, Object?> toJson() => {
        'kind': kind.json,
        if (!title.isEmpty) 'title': title.toJson(),
        if (file != null) 'file': file,
        if (picture != null) 'picture': picture,
        if (announce != null) 'announce': announce,
        if (!text.isEmpty) 'text': text.toJson(),
        if (durationS != null) 'duration_s': durationS,
        if (elastic) 'elastic': true,
        if (endGo) 'end': 'go',
        if (musicVolume != IntermissionConfig.defaultMusicVolume) 'music_volume': musicVolume,
        ...extra,
      };
}

/// A pre-show template (`<id>.preshow.json`, version 1, additions only).
class PreShowTemplate {
  const PreShowTemplate({
    required this.id,
    required this.name,
    this.lengthMin = 20,
    this.startGo = true,
    this.entries = const [],
    this.cues = const [],
    this.extra = const {},
  });

  static const format = 'ecoframes-preshow';
  static const version = 1;
  static final idRe = RegExp(r'^[a-z0-9][a-z0-9_-]{0,39}$');

  final String id;
  final String name;

  /// From the first entry's planned start to the feature's start.
  final int lengthMin;

  /// The pre-show begins with the operator's GO (true) or the first entry is played by hand; kept for
  /// the run sheet (the pre-show's first entry is played by the operator, the feature's time is fixed).
  final bool startGo;
  final List<PreShowEntry> entries;

  /// Cues as the show file writes them, `at` relative to the template: `start+MM:SS` or `end-MM:SS`
  /// (the end = the feature's start); they go on the feature (`start-...` / `start+...`).
  final List<Map<String, Object?>> cues;
  final Map<String, Object?> extra;

  int get lengthS => lengthMin * 60;

  /// The fixed entries' total (s).
  int get fixedS => entries.where((e) => !e.elastic).fold(0, (a, e) => a + (e.durationS ?? 0));

  PreShowEntry? get elastic => entries.where((e) => e.elastic).firstOrNull;

  /// 0.45.1 (P12o): one of the examples the player writes into a new library ([preShowExamples]).
  bool get isExample => extra['example'] == true;

  /// 0.45.1 (P12o): its music entries without a music file (an example's house music until it is chosen).
  List<PreShowEntry> get musicMissing => [for (final e in entries) if (e.kind == EntryKind.music && e.file == null) e];

  Map<String, Object?> toJson() => {
        'format': format,
        'version': version,
        'id': id,
        'name': name,
        'length_min': lengthMin,
        if (!startGo) 'start_mode': 'auto',
        'entries': [for (final e in entries) e.toJson()],
        if (cues.isNotEmpty) 'cues': cues,
        ...extra,
      };

  String encode() => '${const JsonEncoder.withIndent('  ').convert(toJson())}\n';

  PreShowTemplate copyWith({String? id, String? name, int? lengthMin, List<PreShowEntry>? entries, List<Map<String, Object?>>? cues}) =>
      PreShowTemplate(
        id: id ?? this.id,
        name: name ?? this.name,
        lengthMin: lengthMin ?? this.lengthMin,
        startGo: startGo,
        entries: entries ?? this.entries,
        cues: cues ?? this.cues,
        extra: extra,
      );

  /// Reads a template's text (a byte-order mark allowed). Throws [PreShowException] with every problem.
  static PreShowTemplate parse(String text) {
    final Object? root;
    try {
      root = jsonDecode(text.startsWith('﻿') ? text.substring(1) : text);
    } on FormatException catch (e) {
      throw PreShowException(['not JSON: ${e.message}']);
    }
    if (root is! Map<String, Object?>) throw PreShowException(['the file is not a JSON object']);
    return fromJson(root);
  }

  static PreShowTemplate fromJson(Map<String, Object?> j) {
    if (j['format'] != format) throw PreShowException(['format: must be "$format" (is this a pre-show template?)']);
    final v = j['version'];
    if (v is! int || v < 1) throw PreShowException(['version: must be a whole number, 1 for this app']);
    if (v > version) throw PreShowException(['version: $v was made by a newer Show Player (this one reads 1 to $version)']);
    final p = <String>[];
    final id = j['id'];
    if (id is! String || !idRe.hasMatch(id)) p.add('id: ${jsonEncode(id)} must be 1-40 lowercase letters, digits, - or _');
    final name = j['name'];
    if (name is! String || name.trim().isEmpty || name.length > 80) p.add('name: must be a text of 1..80 characters');
    final len = j['length_min'] ?? 20;
    if (len is! int || len < 1 || len > 180) p.add('length_min: ${jsonEncode(len)} must be a whole number of minutes 1..180');
    final sm = j['start_mode'];
    if (sm != null && sm != 'go' && sm != 'auto') p.add('start_mode: ${jsonEncode(sm)} is not one of go, auto');
    final entries = <PreShowEntry>[];
    final raw = j['entries'] ?? const <Object?>[];
    if (raw is! List) {
      p.add('entries: must be a list');
    } else {
      for (var i = 0; i < raw.length; i++) {
        final e = _entry(raw[i], 'entries[$i]', p);
        if (e != null) entries.add(e);
      }
      final el = entries.where((e) => e.elastic).length;
      if (el > 1) p.add('entries: at most one elastic entry (it takes the slack), $el are');
    }
    final cues = <Map<String, Object?>>[];
    final rc = j['cues'] ?? const <Object?>[];
    if (rc is! List) {
      p.add('cues: must be a list');
    } else {
      for (var i = 0; i < rc.length; i++) {
        final c = rc[i];
        if (c is! Map<String, Object?>) {
          p.add('cues[$i]: must be an object');
          continue;
        }
        final at = c['at'];
        if (at is! String || TemplateTime.parse(at) == null) {
          p.add('cues[$i].at: ${jsonEncode(at)} must be "start+MM:SS" or "end-MM:SS" (the end is the feature\'s start)');
        }
        if (c['osc'] == null && c['prompt'] == null) p.add('cues[$i]: an "osc" or a "prompt" cue');
        cues.add(c);
      }
    }
    if (p.isNotEmpty) throw PreShowException(p);
    const known = {'format', 'version', 'id', 'name', 'length_min', 'start_mode', 'entries', 'cues'};
    return PreShowTemplate(
      id: id! as String,
      name: name! as String,
      lengthMin: len as int,
      startGo: sm != 'auto',
      entries: entries,
      cues: cues,
      extra: {for (final e in j.entries) if (!known.contains(e.key)) e.key: e.value},
    );
  }

  static PreShowEntry? _entry(Object? v, String at, List<String> p) {
    if (v is! Map<String, Object?>) {
      p.add('$at: must be an object {"kind", "title", "duration_s", ...}');
      return null;
    }
    final n = p.length;
    final kind = EntryKind.fromJson(v['kind']);
    if (kind == null) p.add('$at.kind: ${jsonEncode(v['kind'])} is not one of ${EntryKind.values.map((k) => k.json).join(', ')}');
    String? str(String k) {
      final x = v[k];
      if (x == null) return null;
      if (x is! String || x.trim().isEmpty) {
        p.add('$at.$k: must be a text');
        return null;
      }
      return x;
    }

    final file = str('file'), picture = str('picture'), announce = str('announce');
    final elastic = v['elastic'] == true;
    final d = v['duration_s'];
    if (d != null && (d is! int || d < IntermissionConfig.minTemplateLengthS || d > IntermissionConfig.maxLengthS)) {
      p.add('$at.duration_s: ${jsonEncode(d)} must be a whole number of seconds ${IntermissionConfig.minTemplateLengthS}..${IntermissionConfig.maxLengthS}');
    }
    if (!elastic && d == null) p.add('$at.duration_s: missing (only the elastic entry has none)');
    final text = Bilingual.of(v['text']);
    switch (kind) {
      case EntryKind.film:
        if (file == null) p.add('$at.file: a film entry names its film');
        if (elastic) p.add('$at.elastic: a film has its own length; the elastic entry is a slide or music');
      case EntryKind.slide:
        if (picture == null) p.add('$at.picture: a slide entry names its picture');
      case EntryKind.music:
        // 0.45.1 (P12o): without a file (the examples: the operator chooses the music) its picture shows in
        // silence; the pre-show check says so.
        break;
      case EntryKind.announcement:
        if (announce == null) p.add('$at.announce: an announcement entry names the announcement (the voice library\'s id)');
        if (elastic) p.add('$at.elastic: the elastic entry is a slide or music');
      case EntryKind.prompt:
        if (text.isEmpty) p.add('$at.text: a prompt entry says what to do');
        if (elastic) p.add('$at.elastic: the elastic entry is a slide or music');
      case null:
        break;
    }
    final end = v['end'];
    if (end != null && end != 'go' && end != 'auto') p.add('$at.end: ${jsonEncode(end)} is not one of go, auto');
    final vol = v['music_volume'] ?? IntermissionConfig.defaultMusicVolume;
    if (vol is! int || vol < 1 || vol > 100) p.add('$at.music_volume: ${jsonEncode(vol)} must be 1..100');
    if (p.length > n) return null;
    const known = {'kind', 'title', 'file', 'picture', 'announce', 'text', 'duration_s', 'elastic', 'end', 'music_volume'};
    return PreShowEntry(
      kind: kind!,
      title: Bilingual.of(v['title']),
      file: file,
      picture: picture,
      announce: announce,
      text: text,
      durationS: d as int?,
      elastic: elastic,
      endGo: end == 'go' || (end == null && kind == EntryKind.prompt),
      musicVolume: vol as int,
      extra: {for (final e in v.entries) if (!known.contains(e.key)) e.key: e.value},
    );
  }
}

/// A template time: `start+MM:SS` / `end-MM:SS` (also `start`, `end`, `end+MM:SS`), seconds from the
/// template's start ([fromStart]) or from its end.
class TemplateTime {
  const TemplateTime(this.fromStart, this.offsetS);

  final bool fromStart;
  final int offsetS;

  static final _re = RegExp(r'^\s*(start|end)\s*(?:([+-])\s*(?:(\d+):)?(\d{1,2})(?::(\d{1,2}))?)?\s*$');

  static TemplateTime? parse(String s) {
    final m = _re.firstMatch(s);
    if (m == null) return null;
    var off = 0;
    if (m[2] != null) {
      // h:mm:ss, mm:ss or ss
      final parts = [m[3], m[4], m[5]].whereType<String>().map(int.parse).toList();
      for (final x in parts) {
        off = off * 60 + x;
      }
      if (m[2] == '-') off = -off;
    }
    return TemplateTime(m[1] == 'start', off);
  }

  /// Seconds before (positive) or after (negative) the feature's start, for a template of [lengthS].
  int beforeFeature(int lengthS) => fromStart ? lengthS - offsetS : -offsetS;
}

/// The library of templates: `<state folder>\templates\<id>.preshow.json`, shared by every show, and a
/// venue's own copies in `templates\<venue id>\` that win for a show in that venue.
class PreShowLibrary {
  PreShowLibrary(this.dir) {
    reload();
  }

  final String dir;
  static const suffix = '.preshow.json';
  final _shared = <String, PreShowTemplate>{};
  final _venue = <String, Map<String, PreShowTemplate>>{};

  /// Files that could not be read (path -> problems).
  final problems = <String, List<String>>{};

  String get _sep => Platform.pathSeparator;

  String pathOf(String id, {String? venue}) => venue == null ? '$dir$_sep$id$suffix' : '$dir$_sep$venue$_sep$id$suffix';

  void reload() {
    _shared.clear();
    _venue.clear();
    problems.clear();
    final d = Directory(dir);
    if (!d.existsSync()) return;
    void read(File f, Map<String, PreShowTemplate> into) {
      final name = f.uri.pathSegments.last;
      if (!name.endsWith(suffix)) return;
      try {
        final t = PreShowTemplate.parse(f.readAsStringSync());
        if ('${t.id}$suffix' != name) {
          problems[f.path] = ['id: "${t.id}" but the file is named for "${name.substring(0, name.length - suffix.length)}"'];
          return;
        }
        into[t.id] = t;
      } on PreShowException catch (e) {
        problems[f.path] = e.problems;
      } on FileSystemException catch (e) {
        problems[f.path] = ['cannot read the file: ${e.osError?.message ?? e.message}'];
      }
    }

    for (final e in d.listSync()) {
      if (e is File) read(e, _shared);
      if (e is Directory) {
        final v = e.uri.pathSegments.where((s) => s.isNotEmpty).last;
        final m = _venue[v] = {};
        for (final f in e.listSync().whereType<File>()) {
          read(f, m);
        }
      }
    }
  }

  /// The shared templates by name.
  List<PreShowTemplate> get templates => _shared.values.toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  /// Venue [venue]'s own copies.
  List<PreShowTemplate> venueTemplates(String venue) =>
      (_venue[venue]?.values.toList() ?? <PreShowTemplate>[])..sort((a, b) => a.name.compareTo(b.name));

  /// Template [id] for a show in [venue]: the venue's own copy first, then the shared one.
  PreShowTemplate? template(String id, {String? venue}) => (venue == null ? null : _venue[venue]?[id]) ?? _shared[id];

  bool isOverride(String id, String? venue) => venue != null && _venue[venue]?.containsKey(id) == true;

  void save(PreShowTemplate t, {String? venue}) {
    final p = pathOf(t.id, venue: venue);
    Directory(File(p).parent.path).createSync(recursive: true);
    writeFileAtomicSync(p, t.encode());
    (venue == null ? _shared : (_venue[venue] ??= {}))[t.id] = t;
  }

  /// Template [id] removed (the file moved to `deleted\`).
  void delete(String id, {String? venue}) {
    final f = File(pathOf(id, venue: venue));
    if (f.existsSync()) {
      final bin = Directory('$dir${_sep}deleted')..createSync(recursive: true);
      final stamp = DateTime.now().toIso8601String().replaceAll(RegExp(r'[:.]'), '-');
      f.renameSync('${bin.path}$_sep${venue == null ? '' : '$venue-'}$id-$stamp$suffix');
    }
    if (venue == null) {
      _shared.remove(id);
    } else {
      _venue[venue]?.remove(id);
    }
  }

  String freeId(String base) {
    var b = base.isEmpty ? 'template' : base;
    if (b.length > 36) b = b.substring(0, 36);
    if (!_shared.containsKey(b)) return b;
    for (var n = 2;; n++) {
      if (!_shared.containsKey('$b-$n')) return '$b-$n';
    }
  }

  /// 0.45.1 (P12o): the file that says the examples were written once (a deleted example never comes back).
  static const examplesMarker = '.examples-written';

  /// 0.45.1 (P12o, the Show Player video takes: "a fresh install has no templates"): the [preShowExamples] written
  /// into the library once, when it has no shared template and has never had the examples (the marker file);
  /// returns the ids written (none when the folder cannot be written: the library stays as it is).
  List<String> writeExamplesOnce() {
    final marker = File('$dir$_sep$examplesMarker');
    if (marker.existsSync() || _shared.isNotEmpty) return const [];
    final out = <String>[];
    try {
      Directory(dir).createSync(recursive: true);
      for (final t in preShowExamples) {
        if (File(pathOf(t.id)).existsSync()) continue;
        save(t);
        out.add(t.id);
      }
      writeFileAtomicSync(marker.path, 'The Show Player wrote its example pre-show templates here once (${out.join(', ')}); '
          'delete this file to have them written again into an empty library.\n');
    } on FileSystemException {
      return out;
    }
    return out;
  }
}

/// 0.45.1 (P12o): an entry's picture that is the player's own holding slide (the venue's name, the Wi-Fi and the
/// listening app's QR codes, the next film, in the festival's look) instead of a file; without the holding slide
/// (Settings > Picture and projector) the show's holding picture, else the intermission slide.
const playerHoldingPicture = 'player:holding-slide';

/// 0.45.1 (P12o): [picture] names one of the player's own pictures, not a file.
bool isPlayerPicture(String? picture) => picture == playerHoldingPicture;

/// 0.45.1 (P12o): the example templates a new library gets (welcome slide + house music + announcements), only
/// the player's own pictures and the voice library; marked `example` and named "Example" so nobody mistakes them
/// for a festival's own. The house music has no file: the operator chooses it (Settings > Before each film > Edit).
final preShowExamples = <PreShowTemplate>[
  PreShowTemplate(
    id: 'example-welcome',
    name: 'Example / Παράδειγμα: welcome, house music, announcement',
    lengthMin: 15,
    entries: const [
      PreShowEntry(
        kind: EntryKind.music,
        title: Bilingual(en: 'Welcome and house music', el: 'Καλωσόρισμα και μουσική'),
        picture: playerHoldingPicture,
        elastic: true,
      ),
      PreShowEntry(
        kind: EntryKind.announcement,
        title: Bilingual(en: 'Welcome: listening on the phone', el: 'Καλωσόρισμα: ακρόαση στο κινητό'),
        picture: playerHoldingPicture,
        announce: 'welcome',
        durationS: 90,
      ),
      PreShowEntry(
        kind: EntryKind.announcement,
        title: Bilingual(en: 'Please take your seats', el: 'Παρακαλούμε πάρτε τις θέσεις σας'),
        picture: playerHoldingPicture,
        announce: 'pre_start_now',
        durationS: 15,
      ),
    ],
    cues: const [
      {'at': 'end-0:20', 'prompt': 'Lights down / Φώτα κάτω'},
    ],
    extra: const {'example': true},
  ),
  PreShowTemplate(
    id: 'example-short',
    name: 'Example / Παράδειγμα: short, music and a reminder',
    lengthMin: 5,
    entries: const [
      PreShowEntry(
        kind: EntryKind.music,
        title: Bilingual(en: 'House music', el: 'Μουσική αναμονής'),
        picture: playerHoldingPicture,
        elastic: true,
      ),
      PreShowEntry(
        kind: EntryKind.announcement,
        title: Bilingual(en: 'Phones on silent', el: 'Κινητά στο αθόρυβο'),
        picture: playerHoldingPicture,
        announce: 'pre_silent',
        durationS: 10,
      ),
      PreShowEntry(
        kind: EntryKind.prompt,
        title: Bilingual(en: 'Ready', el: 'Έτοιμοι'),
        picture: playerHoldingPicture,
        text: Bilingual(en: 'Lights down, then GO starts {next_title}', el: 'Φώτα κάτω, μετά το GO ξεκινά την ταινία {next_title}'),
        durationS: 20,
        endGo: true,
      ),
    ],
    extra: const {'example': true},
  ),
];

/// The placeholders a template's texts may use, in the order the editor lists them.
const preShowPlaceholders = [
  'next_title', 'original_title', 'director', 'runtime', 'languages', 'start_time', 'date', 'venue', 'hall', //
  'qa_guest', 'sponsor', 'auracast_names', 'wifi_name', 'app_url',
];

/// [text] with each `{name}` of [values] replaced; an unknown name stays as it is, a known one without a
/// value becomes empty (spaces around it tidied).
String fillPlaceholders(String text, Map<String, String> values) {
  final out = text.replaceAllMapped(RegExp(r'\{([a-z_]+)\}'), (m) {
    final k = m[1]!;
    if (!preShowPlaceholders.contains(k)) return m[0]!;
    return values[k] ?? '';
  });
  return out.replaceAll(RegExp(r'[ \t]{2,}'), ' ').replaceAll(RegExp(r'\s+([,.;:!?])'), r'$1').trim();
}

const _monthsEl = ['Ιαν', 'Φεβ', 'Μαρ', 'Απρ', 'Μαΐ', 'Ιουν', 'Ιουλ', 'Αυγ', 'Σεπ', 'Οκτ', 'Νοε', 'Δεκ'];
const _monthsEn = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// What the placeholders say for [feature] (its `programme` object, written by the programme import),
/// in [lang] (`el` or `en`).
Map<String, String> placeholderValues(ShowItem feature,
    {required String lang, ShowDate? date, String? venue, String? auracastNames, String? wifiName, String? appUrl}) {
  final p = feature.extra['programme'];
  final prog = p is Map ? p : const {};
  String s(String k) => prog[k] == null ? '' : '${prog[k]}';
  final langs = prog['languages'];
  final runtime = prog['runtime_min'];
  return {
    'next_title': feature.displayTitle,
    'original_title': s('original_title'),
    'director': s('director'),
    'runtime': runtime is int ? (lang == 'el' ? '$runtime λεπτά' : '$runtime min') : '',
    'languages': langs is List ? langs.join(', ') : s('languages'),
    'start_time': feature.startAt == null ? '' : '${feature.startAt}'.substring(0, 5),
    'date': date == null ? '' : '${date.day} ${(lang == 'el' ? _monthsEl : _monthsEn)[date.month - 1]} ${date.year}',
    'venue': venue ?? '',
    'hall': s('hall'),
    'qa_guest': s('qa_guest'),
    'sponsor': s('sponsor'),
    'auracast_names': auracastNames ?? '',
    'wifi_name': wifiName ?? '',
    'app_url': appUrl ?? '',
  };
}

/// What the expansion needs besides the show file: the templates, the language of the texts, the
/// venue's name and the kit's words for the placeholders.
class PreShowContext {
  const PreShowContext({
    required this.templates,
    this.lang = 'el',
    this.venueId,
    this.venueName,
    this.auracastNames,
    this.wifiName,
    this.appUrl,
  });

  final PreShowTemplate? Function(String id, String? venue) templates;
  final String lang;
  final String? venueId;
  final String? venueName;
  final String? auracastNames;
  final String? wifiName;
  final String? appUrl;
}

/// One feature's pre-show as planned (the run sheet and the pre-show check use it).
class PreShowPlan {
  const PreShowPlan({
    required this.featureId,
    required this.templateId,
    this.template,
    this.lengthS = 0,
    this.fixedS = 0,
    this.elasticS,
    this.startsAt,
  });

  final String featureId;
  final String templateId;

  /// Null = the template is not on this laptop (the items already in the file stay).
  final PreShowTemplate? template;
  final int lengthS;
  final int fixedS;

  /// The elastic entry's time (s); null = none in the template; 0 = no room (dropped).
  final int? elasticS;

  /// When the pre-show begins (the feature's time minus its length); null = the feature has no time.
  final ClockTime? startsAt;

  /// The fixed entries take longer than the pre-show: the feature starts late by [overS].
  int get overS => fixedS > lengthS ? fixedS - lengthS : 0;
}

ClockTime _minus(ClockTime t, int s) {
  var x = (t.hour * 3600 + t.minute * 60 + t.second - s) % 86400;
  if (x < 0) x += 86400;
  return ClockTime(x ~/ 3600, x ~/ 60 % 60, x % 60);
}

/// The feature's `pre_show` object: the template's id and its own length (minutes), or null.
({String template, int? lengthMin})? preShowOf(Map<String, Object?> rawItem) {
  final p = rawItem['pre_show'];
  if (p is! Map || p['template'] is! String) return null;
  final l = p['length_min'];
  return (template: p['template'] as String, lengthMin: l is int && l >= 1 && l <= 180 ? l : null);
}

/// The items [t] expands into for the feature [feature] (its raw JSON [raw], at its own [startAt]),
/// and the cues it puts on the feature. Pure: the same inputs give the same items.
({List<Map<String, Object?>> items, List<Map<String, Object?>> cues, PreShowPlan plan}) expandTemplate(
    PreShowTemplate t, ShowItem feature, Map<String, Object?> raw, PreShowContext ctx,
    {ShowDate? date, int? lengthMin}) {
  final lengthS = (lengthMin ?? t.lengthMin) * 60;
  final fixed = t.fixedS;
  final slack = lengthS - fixed;
  final el = t.elastic;
  final elasticS = el == null ? null : (slack >= IntermissionConfig.minTemplateLengthS ? slack : 0);
  final start = feature.startAt;
  final values = placeholderValues(feature,
      lang: ctx.lang, date: date, venue: ctx.venueName, auracastNames: ctx.auracastNames, wifiName: ctx.wifiName, appUrl: ctx.appUrl);
  String words(Bilingual b) => fillPlaceholders(b.inLang(ctx.lang), values);
  final base = feature.id.length > 34 ? feature.id.substring(0, 34) : feature.id;
  final items = <Map<String, Object?>>[];
  // The time after each entry (for the elastic one's `until`): the entries after it.
  var after = 0;
  final afterOf = <int, int>{};
  for (var i = t.entries.length - 1; i >= 0; i--) {
    afterOf[i] = after;
    final e = t.entries[i];
    after += e.elastic ? (elasticS ?? 0) : (e.durationS ?? 0);
  }
  for (var i = 0; i < t.entries.length; i++) {
    final e = t.entries[i];
    if (e.elastic && (elasticS ?? 0) == 0) continue; // no room: the elastic entry is left out
    final marker = {'template': t.id, 'for': feature.id, 'entry': i};
    final title = words(e.title).isEmpty ? _defaultTitle(e, ctx.lang) : words(e.title);
    final id = '$base-pre${i + 1}';
    if (e.kind == EntryKind.film) {
      items.add({
        'id': id,
        'title': title,
        'film': e.file,
        'subtitles': <Object?>[],
        'in_s': null,
        'out_s': e.durationS,
        'end_action': 'next',
        'start_at': null,
        'from_template': marker,
      });
      continue;
    }
    final len = e.elastic ? elasticS! : e.durationS!;
    final prompt = words(e.text);
    items.add({
      'id': id,
      'kind': 'intermission',
      'title': title,
      'intermission': {
        'length_s': len,
        'end': e.endGo ? 'go' : 'auto',
        'music': e.kind == EntryKind.music ? e.file : null,
        'music_volume': e.musicVolume,
        if (e.picture != null) 'picture': e.picture,
        if (e.elastic && start != null) 'until': '${_minus(start, afterOf[i]!)}',
        if (prompt.isNotEmpty) 'prompt': prompt,
        if (e.announce != null) 'announce': e.announce,
      },
      'from_template': marker,
    });
  }
  final cues = <Map<String, Object?>>[];
  for (final c in t.cues) {
    final tt = TemplateTime.parse('${c['at']}')!;
    final before = tt.beforeFeature(lengthS);
    final at = before > 0 ? 'start-${_mmss(before)}' : (before == 0 ? 'start' : 'start+${_mmss(-before)}');
    final copy = <String, Object?>{...c, 'at': at, 'from_template': t.id};
    if (copy['prompt'] is String) copy['prompt'] = fillPlaceholders(copy['prompt']! as String, values);
    cues.add(copy);
  }
  return (
    items: items,
    cues: cues,
    plan: PreShowPlan(
      featureId: feature.id,
      templateId: t.id,
      template: t,
      lengthS: lengthS,
      fixedS: fixed,
      elasticS: elasticS,
      startsAt: start == null ? null : _minus(start, lengthS),
    ),
  );
}

String _mmss(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

String _defaultTitle(PreShowEntry e, String lang) => switch (e.kind) {
      EntryKind.film => lang == 'el' ? 'Ταινία' : 'Film',
      EntryKind.slide => lang == 'el' ? 'Διαφάνεια' : 'Slide',
      EntryKind.announcement => lang == 'el' ? 'Ανακοίνωση' : 'Announcement',
      EntryKind.music => lang == 'el' ? 'Μουσική' : 'Music',
      EntryKind.prompt => lang == 'el' ? 'Οδηγία' : 'Prompt',
    };

/// Every feature's pre-show of the show file [root] expanded again: the items marked `from_template`
/// for a feature replaced by its template's expansion (placed right before the feature), the template's
/// cues on the feature replaced; a feature whose template this laptop does not have keeps what the file
/// has. Returns the new root (or null when nothing changes) and the plans. [show] = [root] as read.
({Map<String, Object?>? root, List<PreShowPlan> plans}) expandPreShows(Map<String, Object?> root, Show show, PreShowContext ctx) {
  final rawItems = [for (final x in (root['items'] as List?) ?? const []) x as Map<String, Object?>];
  final byId = {for (final it in show.items) it.id: it};
  final out = <Map<String, Object?>>[];
  final plans = <PreShowPlan>[];
  // Items marked for a feature that no longer names a template are dropped too.
  final features = {
    for (final r in rawItems)
      if (preShowOf(r) != null) '${r['id']}': preShowOf(r)!,
  };
  // The templates this laptop has: an expansion; others keep their marked items.
  final keepFor = <String>{};
  final expanded = <String, ({List<Map<String, Object?>> items, List<Map<String, Object?>> cues})>{};
  for (final e in features.entries) {
    final feature = byId[e.key];
    final t = ctx.templates(e.value.template, ctx.venueId);
    if (feature == null) continue;
    if (t == null) {
      keepFor.add(e.key);
      plans.add(PreShowPlan(featureId: e.key, templateId: e.value.template));
      continue;
    }
    final x = expandTemplate(t, feature, rawItems.firstWhere((r) => r['id'] == e.key), ctx,
        date: show.schedule.date, lengthMin: e.value.lengthMin);
    expanded[e.key] = (items: x.items, cues: x.cues);
    plans.add(x.plan);
  }
  for (final r in rawItems) {
    final marker = r['from_template'];
    if (marker is Map) {
      final f = '${marker['for']}';
      if (keepFor.contains(f)) out.add(r);
      continue; // others are made again below (or dropped)
    }
    final id = '${r['id']}';
    final x = expanded[id];
    if (x != null) {
      out.addAll(x.items);
      final own = [for (final c in (r['cues'] as List?) ?? const []) if (c is! Map || c['from_template'] == null) c];
      final cues = [...own, ...x.cues];
      final next = Map<String, Object?>.of(r);
      if (cues.isEmpty) {
        next.remove('cues');
      } else {
        next['cues'] = cues;
      }
      out.add(next);
    } else if (keepFor.contains(id)) {
      out.add(r); // its template is not on this laptop: as the file has it
    } else {
      // A feature without a template keeps its own cues only.
      final cs = r['cues'];
      if (cs is List && cs.any((c) => c is Map && c['from_template'] != null)) {
        final own = [for (final c in cs) if (c is! Map || c['from_template'] == null) c];
        final next = Map<String, Object?>.of(r);
        if (own.isEmpty) {
          next.remove('cues');
        } else {
          next['cues'] = own;
        }
        out.add(next);
      } else {
        out.add(r);
      }
    }
  }
  final changed = jsonEncode(out) != jsonEncode(rawItems);
  if (!changed) return (root: null, plans: plans);
  return (root: {...root, 'items': out}, plans: plans);
}
