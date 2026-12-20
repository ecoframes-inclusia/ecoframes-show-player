// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// media's "check my file" report (tools/media/check_film.py) in Dart, for the Show Player's Check
/// film button (P11l): the film against the delivery specification v1.2 in Greek, English or both,
/// line for line as check_film.py writes it with `--sound off` (tests: tracks_test.dart). Rules 1.2
/// (ADR-0019): up to eight versions (mono8), four of them on Auracast; every version's loudness as
/// heard when ffmpeg measured it ([checkFilmReport]'s `loudnessLog`). The track's own loudness against
/// the specification (`--loudness`) and the sound analysis are not part of it. 0.51.0 (P17), rules 1.10 / 1.11: the
/// roles me and narration, the AD text kind, a master's layout, the film's level, the speakers and sound events, the
/// files left out, the caption sessions for the phones and the questions for us.
library;

import 'dart:io';

import '../show/show.dart' show ShowItem;

import 'owner_files.dart';
import 'probe_data.dart';
import 'recogniser.dart';
import 'subtitle_text.dart';
import 'track_plan.dart';
import 'track_rules.dart';

/// The report's language: Greek, English, or both ("Ελληνικά / English" on each line).
enum ReportLang { el, en, both }

const _role = {
  'original': ('Πρωτότυπη εκδοχή', 'Original version'),
  'dub': ('Μεταγλώττιση', 'Dub'),
  'ad': ('Ακουστική περιγραφή', 'Audio description'),
  'hoh': ('Για βαρήκοους (καθαρός διάλογος)', 'Hard of hearing (clear dialogue)'),
  'kids': ('Παιδική εκδοχή', 'Kids version'),
  'easy': ('Εύληπτη εκδοχή', 'Easy to understand'),
  // rules 1.15 (0.55.0)
  'easy_ad': ('Εύληπτη εκδοχή με ακουστική περιγραφή', 'Easy to understand, with audio description'),
  'commentary': ('Σχολιασμός', 'Commentary'),
  // rules 1.6 (ADR-0026 point 3; check_film.py has no name for it yet: a request)
  'spoken': ('Εκφωνημένοι υπότιτλοι', 'Spoken subtitles'),
  // rules 1.11 (0.51.0, P17)
  'me': ('Μουσική και εφέ (M&E, χωρίς διάλογο)', 'Music and effects (M&E, no dialogue)'),
  'narration': ('Μόνο η αφήγηση της ακουστικής περιγραφής', 'AD narration only'),
  'unknown': ('Άγνωστο', 'Unknown'),
};
const _kind = {
  'full': ('πλήρεις', 'full'),
  'sdh': ('SDH (κωφοί, βαρήκοοι)', 'SDH (deaf, hard of hearing)'),
  'forced': ('forced (μόνο ξενόγλωσσα)', 'forced (foreign parts only)'),
  'ad': ('κείμενο ακουστικής περιγραφής', 'audio-description text'), // rules 1.10
  // rules 1.15 (0.55.0)
  'easy': ('εύκολη γλώσσα', 'easy language'),
  'easy_ad': ('εύκολη γλώσσα, κείμενο ακουστικής περιγραφής', 'easy language, audio-description text'),
};
// rules 1.14 (check_film.py version_name): the fallback has no venue word: ORIG for INT, else the position's id
String _versionName(PlanSlot v, [String venue = 'Cinema']) => (v.broadcast?.name ?? '').isNotEmpty ? v.broadcast!.name : slotNameWord(v.slot);

/// Rules 1.4 (check_film.py `PI_FROM`): where a version's program info came from.
const _piFrom = {
  'title': (' (ο τίτλος του κομματιού)', " (the track's own title)"),
  'festival': (' (στη γλώσσα του φεστιβάλ)', " (in the festival's language)"),
  'filled': (' (η πρωτότυπη)', ' (the original)'),
};

/// check_film.py `lang_name`: 'Ελληνικά (ell)' or 'Greek (ell)'; '?' without a code.
String _langName(TrackRules rules, String? code, bool el) =>
    code == null || code.isEmpty ? '?' : '${el ? rules.nameEl(code) : rules.nameEn(code)} ($code)';

/// check_film.py `FOREIGN_SHOWN` (rules 1.12): the cue numbers listed, then '... (+N)'.
const foreignShown = 30;

/// 0.52.1 (P19), rules 1.12: a subtitle whose cues are in another language ([RecognisedTrack.foreignCues] flagged):
/// an X with the languages, most cues first, and the cue numbers, as check_film.py prints it.
void _foreignCues(FilmCheckReport r, TrackRules rules, Map<String, Object?> fc) {
  final other = (fc['other']! as List).cast<List<Object?>>();
  final count = <String?, int>{};
  for (final x in other) {
    count[x[1] as String?] = (count[x[1] as String?] ?? 0) + 1;
  }
  final order = count.keys.toList()
    ..sort((a, b) {
      final c = count[b]!.compareTo(count[a]!);
      return c != 0 ? c : (a ?? '~').compareTo(b ?? '~');
    });
  final nums = [for (final x in other) '${x[0]}'];
  final shown = nums.take(foreignShown).join(', ') + (nums.length > foreignShown ? ', ... (+${nums.length - foreignShown})' : '');
  final lang = fc['language'] as String?;
  r.add(
      '${other.length} από ${fc['cues']} υπότιτλους σε άλλη γλώσσα από του αρχείου, ${_langName(rules, lang, true)}: '
          '${order.map((lg) => '${_langName(rules, lg, true)} ${count[lg]}').join(', ')}· θα τους δει το κοινό· υπότιτλοι $shown',
      '${other.length} of ${fc['cues']} subtitles are not in ${_langName(rules, lang, false)} but in '
          '${order.map((lg) => '${_langName(rules, lg, false)} ${count[lg]}').join(', ')}: the audience would see them; subtitles $shown',
      'X',
      6);
}

/// check_film.py `shown_language` (rules 1.3): `por`, or `por (pt-BR)` with the regional variant.
String _shownLanguage(RecognisedTrack t) =>
    t.language == null ? '?' : (t.languageVariant != null ? '${t.language} (${t.languageVariant})' : t.language!);

/// A file's size and its streams' (tracks.py `file_sizes`, our small files rule): mkvmerge's
/// statistics tags (exact), else the stream's bit rate x its duration; [StreamSize.bytes] null when
/// neither says (tracks.py then sums the packets: [FileSizes.fromJson] of its answer has them).
class FileSizes {
  const FileSizes({required this.bytes, this.duration, this.streams = const []});

  factory FileSizes.fromJson(Map<String, Object?> j) => FileSizes(
        bytes: (j['bytes'] as num? ?? 0).toInt(),
        duration: (j['duration'] as num?)?.toDouble(),
        streams: [
          for (final x in (j['streams'] as List? ?? const []).cast<Map<String, Object?>>())
            StreamSize(
                index: (x['index'] as num).toInt(),
                type: x['type'] as String?,
                codec: x['codec'] as String?,
                bytes: (x['bytes'] as num?)?.toInt(),
                how: x['how'] as String?),
        ],
      );

  final int bytes;
  final double? duration;
  final List<StreamSize> streams;
}

class StreamSize {
  const StreamSize({required this.index, this.type, this.codec, this.bytes, this.how});
  final int index;
  final String? type;
  final String? codec;
  final int? bytes;

  /// tag, bit rate or packets.
  final String? how;
}

/// [info]'s sizes without reading the file again: the statistics tags, else bit rate x duration.
FileSizes fileSizesFromProbe(ProbeInfo info, int fileBytes) {
  final out = <StreamSize>[];
  for (final st in info.streams) {
    int? b;
    String? how;
    final nb = st.tags.entries.where((e) => e.key.split('-')[0] == 'number_of_bytes').firstOrNull?.value;
    final dur = parseDuration(st.duration) ?? parseDuration(st.tags['duration']) ?? parseDuration(info.duration);
    if (nb != null && RegExp(r'^\d+$').hasMatch(nb)) {
      b = int.parse(nb);
      how = 'tag';
    } else if (st.bitRate != null && RegExp(r'^\d+$').hasMatch(st.bitRate!) && dur != null && dur > 0) {
      b = (int.parse(st.bitRate!) * dur / 8).floor();
      how = 'bit rate';
    }
    out.add(StreamSize(index: st.index, type: st.type, codec: st.codec, bytes: b, how: how));
  }
  return FileSizes(bytes: fileBytes, duration: parseDuration(info.duration), streams: out);
}

/// 0.38.0 (P12e): the sizes of the films read by FilmTrackReader.readFast, by path (lower case, backslashes).
final filmPassSizes = <String, FileSizes>{};

/// [res]'s sizes for the report from its streams as read, when every stream's size is known that way
/// (mkvmerge's statistics, the bit rate); null otherwise (check_film.py then counts the packets).
FileSizes? fileSizesOf(FilmRecognition res) {
  // 0.38.0 (P12e): the one read's sizes when it counted what the container does not say
  final read = filmPassSizes[res.file.replaceAll('/', r'\').toLowerCase()];
  if (read != null) return read;
  final info = res.probe;
  if (info == null) return null;
  final int bytes;
  try {
    bytes = File(res.file).lengthSync();
  } on FileSystemException {
    return null;
  }
  final s = fileSizesFromProbe(info, bytes);
  return s.streams.every((x) => x.bytes != null) ? s : null;
}

/// A WavPack 24-bit master's share of 24-bit PCM per channel of film sound (check_film.py
/// `WAVPACK_SHARE`, media/wavpack-16: measured on the D: test set); silent channels cost almost nothing.
const wavpackShare = 0.57;

/// check_film.py `master_estimate`: the versions, channels, WavPack bytes and 24-bit PCM bytes of the
/// mono8 or mono16 master [plan]'s versions would need (the decided ones and the recognised ones
/// without room), or null without a [duration].
({int versions, int channels, int wavpack, int pcm})? masterEstimate(TrackPlan plan, double? duration) {
  if (duration == null || duration == 0) return null;
  var n = plan.versions.where((v) => v.use != null && v.priority != 'filled' && v.sameAs == null).length;
  n += plan.unplaced.where((u) => u.role != 'unknown').length;
  n = n < 1 ? 1 : (n > 16 ? 16 : n);
  final ch = n <= 8 ? 8 : 16;
  final pcm = (duration * 48000 * 3 * ch).toInt();
  return (versions: n, channels: ch, wavpack: (duration * 48000 * 3 * n * wavpackShare).toInt(), pcm: pcm);
}

/// tracks.py `human_size`: 1.4 MB, 380 kB, 2.15 GB.
String humanSize(int? n) {
  if (n == null) return '?';
  for (final (unit, k) in const [('GB', 1e9), ('MB', 1e6), ('kB', 1e3)]) {
    if (n >= k) return '${(n / k).toStringAsFixed(unit == 'GB' ? 2 : (n < 10 * k ? 1 : 0))} $unit';
  }
  return '$n B';
}

/// Where a version plays, per language (check_film.py 1.11 after media e87fcd38: each language's line says its own words).
(String, String) _versionWhere(PlanSlot v) => v.auracast ? ('Auracast και κινητά', 'Auracast and phones') : ('μόνο κινητά', 'phones only');

/// Python's `'%+.1f'`.
String _signed1(double v) => '${v.isNegative ? '' : '+'}${v.toStringAsFixed(1)}';
const _flagFor = {'original': 'original', 'dub': 'dub', 'ad': 'visual_impaired', 'hoh': 'hearing_impaired', 'easy_ad': 'visual_impaired'};
const _keywordFor = {'kids': ('Παιδικό', 'Kids'), 'easy': ('Εύληπτη', 'Easy'), 'easy_ad': ('Εύληπτη', 'Easy')};
// rules 1.15: Describa's «Εύκολη Γλώσσα» is as good as 'Easy'
const _keywordAlso = {'easy': ['Εύκολη'], 'easy_ad': ['Εύκολη']};
const _mark = {'sure': 'v', 'likely': '?', 'guess': '?', 'unknown': 'X', 'conflict': 'X'};

/// The report: its lines and its counts (X = errors, ! = warnings).
class FilmCheckReport {
  FilmCheckReport(this.lang);

  final ReportLang lang;
  final lines = <String>[];
  var errors = 0;
  var warnings = 0;

  /// Ready to send: no point marked X (check_film.py's exit code 0).
  bool get ready => errors == 0;

  String get text => lines.join('\n');

  /// 0.56.5 (F05, our card of 2026-11-18): a fingerprint of the points to check (the lines marked !, in the
  /// report's language): the same notes, the same hash ([filmCheckOkOf]). FNV-1a, 64 bits, hex.
  String get notesHash => fnv64Hex([for (final l in lines) if (l.trimLeft().startsWith('! ')) l.trim()].join('\n'));

  String t(String el, String en) => switch (lang) {
        ReportLang.el => el,
        ReportLang.en => en,
        ReportLang.both => el != en ? '$el / $en' : el,
      };

  void add(String el, [String en = '', String mark = ' ', int indent = 2]) {
    if (mark == 'X') errors++;
    if (mark == '!') warnings++;
    lines.add('${' ' * indent}$mark ${t(el, en.isEmpty ? el : en)}');
  }

  /// A heading in capitals; Greek capitals carry no accents (ΑΡΧΕΙΟ, not ΑΡΧΕΊΟ).
  void head(String el, String en) {
    lines
      ..add('')
      ..add(fold(t(el, en)).toUpperCase());
  }
}

/// 0.56.5 (F05): FNV-1a over [s]'s UTF-16 code units, 64 bits, as 16 hex digits (a fingerprint, not a secret).
String fnv64Hex(String s) {
  var h = BigInt.parse('cbf29ce484222325', radix: 16);
  final prime = BigInt.parse('100000001b3', radix: 16);
  final mask = (BigInt.one << 64) - BigInt.one;
  for (final u in s.codeUnits) {
    h = ((h ^ BigInt.from(u)) * prime) & mask;
  }
  return h.toRadixString(16).padLeft(16, '0');
}

/// 0.56.5 (F05, our card of 2026-11-18): the show item's key where the operator's "Checked" of the film's check
/// is kept (an addition to the show file): `{"hash": <the notes' hash, English>, "size": <the film's bytes>, "at": <UTC>}`.
const filmCheckOkKey = 'film_check_ok';

/// [item] holds the operator's "Checked" for the notes [hash] of the film at [size] (null: not known, not compared).
bool filmCheckOkOf(ShowItem item, {required String hash, int? size}) {
  final v = item.extra[filmCheckOkKey];
  if (v is! Map || v['hash'] != hash) return false;
  final s = v['size'];
  return size == null || s is! num || s.toInt() == size;
}

/// The value [filmCheckOkKey] keeps.
Map<String, Object?> filmCheckOkValue({required String hash, int? size, required DateTime at}) =>
    {'hash': hash, 'size': ?size, 'at': at.toUtc().toIso8601String()};

/// A language that rests only on a tag the container also writes for "no language" (MOV's eng).
void _weakLanguage(FilmCheckReport r, TrackRules rules, String container, RecognisedTrack t) {
  if (t.language != null && t.languageConfidence < rules.likely && rules.weakTag(container, t.language) != null) {
    r.add('γλώσσα ${t.language}: σε MOV σημαίνει και «χωρίς γλώσσα» (κωδικός 0 του QuickTime)· επιβεβαιώστε τη στο φύλλο κομματιών',
        'language ${t.language}: in MOV it also means "no language" (QuickTime\'s code 0); please confirm it in the track sheet', '?', 6);
  }
}

String _f0(double v) => v.toStringAsFixed(0);
String _py(Object? v) => v == null ? 'None' : '$v';
final _titleYear = RegExp(r'^[^_\s]+(?:[^_]*)_\d{4}$');

/// [res] (the film recognised) checked against the delivery specification, in [lang]; [hall] = the
/// hall's language for the priority list (null: the rules'); [loudnessLog] = ffmpeg's log of the
/// plan's loudness measurement ([measureLoudnessLog] on [checkPlan]'s plan), null = not measured.
///
/// Rules 1.3/1.4: [sizes] = the file's sizes (null: no size lines), [venue] and [festival] = the names'
/// inputs (null: the rules').
FilmCheckReport checkFilmReport(FilmRecognition res, TrackRules rules,
    {ReportLang lang = ReportLang.both, String? hall, String? loudnessLog, FileSizes? sizes, String? venue, String? festival}) {
  final plan = checkPlan(res, rules, hall: hall, venue: venue, festival: festival);
  if (loudnessLog != null) applyLoudnessLog(plan, rules, loudnessLog);
  final tl = graphNumber(rules.loudness['target_lufs'] as num? ?? -23.0);
  final where = <(int?, int, int?), PlanSlot>{};
  for (final s in plan.versions) {
    if (s.track != null && s.priority != 'filled' && s.sameAs == null) where[s.track!.key] = s;
  }
  final r = FilmCheckReport(lang);
  final name = baseName(res.file);
  final dot = name.lastIndexOf('.');
  final stem = dot > 0 ? name.substring(0, dot) : name;
  r.lines
    ..add(r.t('EcoFrames Inclusia: έλεγχος αρχείου ταινίας', 'EcoFrames Inclusia: film file check'))
    ..add(r.t('Προδιαγραφές παράδοσης ταινίας v1.2', 'Film delivery specification v1.2'))
    ..add(name);

  // 1. The container.
  r.head('1. Αρχείο', '1. File');
  final c = res.container;
  if (c == 'mkv') {
    r.add('Matroska (.mkv): η προτιμώμενη μορφή', 'Matroska (.mkv): the preferred container', 'v');
  } else if (c == 'mp4') {
    r.add('MP4: αποδεκτό, αλλά χάνει τα ονόματα των κομματιών· στείλτε και το φύλλο κομματιών (ενότητα 7)',
        'MP4: acceptable, but it loses the track names; please send the track sheet too (section 7)', '!');
  } else if (c == 'mov') {
    r.add('MOV: παρακαλούμε όχι· χάνονται ονόματα, σημάνσεις και οι γλώσσες μετά το πρώτο κομμάτι. Στείλτε MKV',
        'MOV: please avoid; names, flags and the languages after the first track are lost. Please send MKV', 'X');
  } else {
    r.add('Μορφή $c: στείλτε Matroska (.mkv) ή MP4', 'Container $c: please send Matroska (.mkv) or MP4', '!');
  }
  if (res.video.isEmpty) r.add('Δεν βρέθηκε εικόνα στο αρχείο', 'No video in the file', 'X');
  if (sizes != null) {
    final byType = <String?, List<int>>{};
    for (final st in sizes.streams) {
      byType.putIfAbsent(st.type, () => []).add(st.bytes ?? 0);
    }
    int sum(String t) => (byType[t] ?? const []).fold(0, (a, b) => a + b);
    final el = ['εικόνα ${humanSize(sum('video'))}', 'ήχος ${(byType['audio'] ?? const []).length} κομμάτια ${humanSize(sum('audio'))}'];
    final en = ['video ${humanSize(sum('video'))}', 'audio ${(byType['audio'] ?? const []).length} tracks ${humanSize(sum('audio'))}'];
    if ((byType['subtitle'] ?? const []).isNotEmpty) {
      el.add('υπότιτλοι ${humanSize(sum('subtitle'))}');
      en.add('subtitles ${humanSize(sum('subtitle'))}');
    }
    r.add('μέγεθος ${humanSize(sizes.bytes)} (${el.join(', ')})', 'size ${humanSize(sizes.bytes)} (${en.join(', ')})', ' ');
  }
  final bases = ownerBases(res.file, rules).$2;
  if (bases.length > 1) {
    // rules 1.15: our master (FINAL\<film_id>.master.mkv) is named by its film id, which should be Title_Year
    if (!_titleYear.hasMatch(bases.last)) {
      r.add('Όνομα αρχείου: προτείνεται <κωδικός_ταινίας>.master.mkv, με κωδικό τη μορφή Τίτλος_Έτος',
          'File name: <film_id>.master.mkv is recommended, the film id as Title_Year', '!');
    }
  } else if (!_titleYear.hasMatch(stem)) {
    r.add('Όνομα αρχείου: προτείνεται Τίτλος_Έτος.mkv', 'File name: Title_Year.mkv is recommended', '!');
  }

  // 2. The audio tracks.
  r.head('2. Κομμάτια ήχου (ενότητες 3-5)', '2. Audio tracks (sections 3-5)');
  if (res.audio.isEmpty) r.add('Δεν υπάρχει ήχος', 'No audio track', 'X');
  for (final a in res.audio) {
    final flags = a.flags.isEmpty ? '-' : a.flags.join(',');
    final lossy = c == 'mp4' || c == 'mov';
    final mark = _mark[a.status]!;
    final role = _role[a.role]!;
    r.lines.add('  $mark ${a.label}: ${r.t(role.$1, role.$2)}, ${r.t('γλώσσα', 'language')} ${_shownLanguage(a)}, '
        '${_py(a.channels)} ch, ${a.sampleRate} Hz, "${a.tags['title'] ?? ''}" [$flags]');
    if (mark == 'X') r.errors++;
    final size = a.input == 0 ? sizes?.streams.where((st) => st.index == a.index).firstOrNull : null;
    if (size != null && (size.bytes ?? 0) != 0 && a.channel == null) {
      final d = res.duration;
      final kbps = d != null && d != 0 ? ', ${(size.bytes! * 8 / 1000 / d).toStringAsFixed(0)} kbit/s' : '';
      r.add('μέγεθος ${humanSize(size.bytes)} (${a.codec}$kbps)', 'size ${humanSize(size.bytes)} (${a.codec}$kbps)', ' ', 6);
    }
    final slot = where[a.key];
    if (slot != null) {
      final vn = _versionName(slot), vw = _versionWhere(slot);
      r.add('θα παίζει στο $vn (${vw.$1})', 'will play on $vn (${vw.$2})', '>', 6);
      final lo = slot.loudness;
      if (lo?.lufs != null) {
        final g = lo!.gainToFilm ?? 0.0;
        final big = g.abs() > 3 && a.role != 'original';
        final orig = a.role == 'original';
        r.add(
            'ένταση όπως ακούγεται ${lo.lufs!.toStringAsFixed(1)} LUFS'
                '${orig ? '' : ', ${_signed1(g)} dB ως την πρωτότυπη${big ? ': την εξισώνουμε· μιξάρετε κάθε εκδοχή στο ίδιο επίπεδο ($tl LUFS)' : ''}'}',
            'loudness as heard ${lo.lufs!.toStringAsFixed(1)} LUFS'
                '${orig ? '' : ', ${_signed1(g)} dB to the original${big ? ': we even it out; please mix every version at the same level ($tl LUFS)' : ''}'}',
            big ? '!' : '>',
            6);
      }
    } else {
      final i = plan.unplaced.indexWhere((u) => u.label == a.label);
      final why = i < 0 ? '' : ' (${plan.unplacedReasons[i]})';
      r.add('δεν μπαίνει στις εκδοχές του Inclusia Hub$why', "not one of the Inclusia Hub's versions$why", '>', 6);
    }
    final cin = a.cinema;
    if (cin != null) {
      r.add('κινηματογραφική διάταξη (${cin['why']}): κανάλια 1-6 η μίξη 5.1, κανάλι 7 HI (${cin['ch7']}), κανάλι 8 VI-N (${cin['ch8']})· τα χωρίζουμε',
          'cinema layout (${cin['why']}): channels 1-6 the 5.1 mix, channel 7 HI (${cin['ch7']}), channel 8 VI-N (${cin['ch8']}); we split them', '>', 6);
    }
    if (a.status == 'likely' || a.status == 'guess') {
      r.add('αναγνωρίστηκε μόνο από: ${a.reasons.join('; ')}', 'recognised only from: ${a.reasons.join('; ')}', '?', 6);
    }
    if (a.status == 'unknown' && !a.layoutSplit) {
      r.add('δεν ξέρουμε τι είναι: βάλτε γλώσσα, όνομα και σήμανση (ενότητα 4)',
          'we cannot tell what it is: please set its language, name and flag (section 4)', ' ', 6);
    }
    for (final cf in a.conflicts) {
      r.add('αντίφαση: $cf', 'conflict: $cf', 'X', 6);
    }
    if (a.language == null && a.role != 'unknown' && a.role != 'me' && !a.layoutSplit) {
      r.add('λείπει η γλώσσα (ISO 639-2, π.χ. ell, eng· ποτέ und)', 'language missing (ISO 639-2, e.g. ell, eng; never und)', 'X', 6);
    }
    _weakLanguage(r, rules, c, a);
    if (a.channel != null) {
      // One channel of a cinema track: no flags or names of its own.
      if (a.stem) r.add('φωνή μόνο: τη μιξάρουμε πάνω στην πρωτότυπη (ducking)', 'voice only: we mix it over the original (ducking)', '>', 6);
      continue;
    }
    var need = _flagFor[a.role];
    if (need == 'original' && lossy) need = null; // MP4 and MOV do not keep it
    if (need != null && a.status != 'unknown' && !a.flags.contains(need)) {
      r.add('λείπει η σήμανση $need', 'flag $need missing', (a.role == 'ad' || a.role == 'hoh' || a.role == 'easy_ad') && c != 'mov' ? 'X' : '!', 6);
    }
    if (a.role == 'original' && !a.flags.contains('default')) {
      r.add('η πρωτότυπη χρειάζεται και τη σήμανση default', 'the original needs the default flag too', '!', 6);
    }
    if (a.role != 'original' && a.flags.contains('default')) {
      r.add('η σήμανση default μόνο στην πρωτότυπη', 'the default flag belongs on the original only', '!', 6);
    }
    final kw = _keywordFor[a.role];
    final title = (a.tags['title'] ?? '').toLowerCase();
    if (kw != null &&
        ![kw.$1, kw.$2, ...?_keywordAlso[a.role]].any((k) => title.contains(k.toLowerCase()))) {
      if (lossy) {
        r.add('το ${c.toUpperCase()} χάνει τα ονόματα: γράψτε στο φύλλο κομματιών ότι είναι ${role.$1}',
            '${c.toUpperCase()} loses the names: say in the track sheet that this is the ${role.$2.toLowerCase()}', '!', 6);
      } else {
        r.add('το όνομα πρέπει να περιέχει ${kw.$1} ή ${kw.$2}', 'the name must contain ${kw.$2} or ${kw.$1}', 'X', 6);
      }
    }
    if ((a.channels ?? 0) > 2 && !a.layoutSplit) {
      r.add('${a.channels} κανάλια: στείλτε και στερεοφωνική μίξη αυτής της εκδοχής',
          '${a.channels} channels: please also deliver a stereo downmix of this version', '!', 6);
    }
    if (a.sampleRate != 0 && a.sampleRate != 48000) {
      r.add('${a.sampleRate} Hz: ζητάμε 48 kHz', '${a.sampleRate} Hz: 48 kHz please', '!', 6);
    }
    // (check_film.py compares the track's length as its JSON has it: rounded to 1 ms)
    final fd = res.duration, ad = a.duration == null ? null : double.parse(a.duration!.toStringAsFixed(3));
    if (fd != null && fd != 0 && ad != null && ad != 0 && (ad - fd).abs() > 2) {
      r.add('διάρκεια ${_f0(ad)} s, η ταινία ${_f0(fd)} s: κάθε κομμάτι όσο η εικόνα',
          'length ${_f0(ad)} s, the film ${_f0(fd)} s: every track as long as the picture', '!', 6);
    }
  }
  for (final cf in res.conflicts) {
    r.add('αντίφαση στο αρχείο: $cf', 'conflict in the file: $cf', 'X');
  }
  if (c == 'mov' && res.audio.any((a) => a.language == null)) {
    r.add('σε MOV τα ελληνικά σημαίνονται gre (το ell χάνεται)', 'in MOV, Greek must be tagged gre (ell is lost)', '!');
  }

  // 3. What the hub will carry, and what is missing.
  r.head('3. Τι θα κάνουμε με τον ήχο', '3. What we will do with the sound');
  final lc = plan.loudness;
  if (lc.filmGainSet && lc.filmGainDb != null) {
    // rules 1.11: the film's level (check_film.py; each language formatted on its own)
    final tp = graphNumber(lc.truePeakDbtp), short = lc.filmGainShortDb ?? 0.0;
    final shortEl = short != 0 ? ', ${short.toStringAsFixed(1)} dB κάτω από τα $tl LUFS: οι κορυφές δεν αφήνουν περιθώριο (χωρίς limiter)' : '';
    final shortEn = short != 0 ? ', ${short.toStringAsFixed(1)} dB short of $tl LUFS: the peaks leave no more room (no limiter)' : '';
    r.add('το επίπεδο της ταινίας: ${_signed1(lc.filmGainDb!)} dB σε όλες τις εκδοχές, ως τα $tl LUFS (ενσωματωμένη, ≤ $tp dBTP)$shortEl',
        "the film's level: ${_signed1(lc.filmGainDb!)} dB on every version, to $tl LUFS (integrated, <= $tp dBTP)$shortEn", short != 0 ? '!' : '>');
  }
  final venueWord = plan.naming?.venue ?? 'Cinema';
  for (final s in plan.versions) {
    final n = _versionName(s, venueWord);
    if (s.track != null) {
      final role = _role[s.track!.role]!;
      final st = const {'ok': 'v', 'fallback': '!', 'proposal': '?', 'guess': '?', 'conflict': 'X'}[s.status] ?? '?';
      final w = _versionWhere(s);
      final extra = s.stemOver != null ? (' (μιξαρισμένη πάνω στην πρωτότυπη)', ' (mixed over the original)') : ('', '');
      final again = s.sameAs != null ? (' (η πρωτότυπη ξανά)', ' (the original again)') : ('', '');
      r.add('${s.n}. $n, ${w.$1}: ${role.$1} (${s.track!.label})${extra.$1}${again.$1}',
          '${s.n}. $n, ${w.$2}: ${role.$2} (${s.track!.label})${extra.$2}${again.$2}', st);
      final b = s.broadcast;
      if (b != null && b.named14 && b.programInfo.isNotEmpty) {
        // Rules 1.4 (ADR-0022): the name and program info come from the version's language.
        final from = _piFrom[b.programInfoFrom] ?? ('', '');
        r.add('όνομα «$n», πληροφορίες «${b.programInfo}»${from.$1}', 'name "$n", program info "${b.programInfo}"${from.$2}', ' ', 6);
      }
    } else {
      r.add('${s.n}. $n: λείπει (${s.reasons.join('; ')})', '${s.n}. $n: missing (${s.reasons.join('; ')})', s.n == 1 ? 'X' : '!');
    }
  }
  if (rules.since13) {
    r.add(
      'το αρχείο παίζει όπως είναι: κάθε εκδοχή στο δικό της κομμάτι και κωδικοποίηση· αν χρειαστεί διόρθωση '
          '(σημάνσεις, σειρά, ονόματα), επανασυσκευασία χωρίς επανακωδικοποίηση (ίδιο μέγεθος)',
      'the file plays as it is: every version in its own track and codec; if it needs fixing (flags, order, names), '
          'a remux by stream copy, nothing coded again (the same size)',
      '>');
  }
  // What a master of this delivery would weigh ([masterEstimate]): check_film.py has it in --json only
  // (media 2773d5e), so the printed report stays line for line.
  final have = {for (final a in res.audio) if (a.status != 'unknown') a.role};
  for (final role in const ['ad', 'hoh', 'kids', 'easy']) {
    if (!have.contains(role)) {
      r.add('δεν παραδόθηκε: ${_role[role]!.$1} (προαιρετικό, ενότητα 3)', 'not delivered: ${_role[role]!.$2} (optional, section 3)', ' ');
    }
  }

  // 4. The subtitles.
  r.head('4. Υπότιτλοι (ενότητα 6)', '4. Subtitles (section 6)');
  if (res.subtitles.isEmpty) {
    r.add('Δεν υπάρχουν υπότιτλοι (ούτε ενσωματωμένοι ούτε δίπλα στο αρχείο, π.χ. $stem.ell.srt)',
        'No subtitles (neither in the file nor next to it, e.g. $stem.ell.srt)', '!');
  }
  final greekMain = res.subtitles.where((s) => s.language == 'ell' && s.kind == 'full');
  if (res.subtitles.isNotEmpty && greekMain.isEmpty) r.add('Δεν βρέθηκαν πλήρεις ελληνικοί υπότιτλοι', 'No full Greek subtitles found', '!');
  final image = rules.strings(rules.subtitleCodecs['image']);
  for (final s in res.subtitles) {
    final mark = _mark[s.status]!;
    final src = s.source == 'embedded' ? r.t('ενσωματωμένοι', 'embedded') : r.t('αρχείο', 'file');
    final k = _kind[s.kind] ?? (s.kind, s.kind);
    r.lines.add('  $mark ${s.label} ($src, ${s.codec}): ${_shownLanguage(s)}, ${r.t(k.$1, k.$2)}, "${s.tags['title'] ?? ''}" '
        '[${s.flags.isEmpty ? '-' : s.flags.join(',')}]');
    if (mark == 'X') r.errors++;
    if (s.language == null) r.add('λείπει η γλώσσα', 'language missing', 'X', 6);
    _weakLanguage(r, rules, c, s);
    if (s.source == 'embedded') {
      if (s.kind == 'sdh' && !s.flags.contains('hearing_impaired')) r.add('SDH χωρίς τη σήμανση hearing_impaired', 'SDH without the hearing_impaired flag', '!', 6);
      if (s.kind == 'forced' && !s.flags.contains('forced')) r.add('forced χωρίς τη σήμανση forced', 'forced without the forced flag', '!', 6);
      if (s.flags.contains('default') && !(s.language == 'ell' && s.kind == 'full')) {
        r.add('default μόνο στους κύριους ελληνικούς', 'default only on the main Greek track', '!', 6);
      }
    }
    if (image.contains(s.codec)) {
      r.add('υπότιτλοι εικόνας: γίνονται δεκτοί, αλλά δεν αλλάζουν μορφή· προτιμάμε SRT', 'image subtitles: accepted, but they cannot be restyled; SRT preferred', '!', 6);
    }
    if (const ['ass', 'ssa', 'webvtt'].contains(s.codec)) {
      r.add('κρατούν τη δική τους μορφή (SRT κατά προτίμηση)', 'they keep their own style (SRT preferred)', ' ', 6);
    }
    if (s.utf8 == false) r.add('το αρχείο δεν είναι UTF-8: αποθηκεύστε το ως UTF-8', 'the file is not UTF-8: please save it as UTF-8', 'X', 6);
    final q = s.quality;
    if (q != null && q['cues']! > 0) {
      for (final (n, el, en) in [
        (q['over_2_lines']!, 'πάνω από 2 γραμμές', 'over 2 lines'),
        (q['over_42_chars']!, 'γραμμές πάνω από 42 χαρακτήρες', 'lines over 42 characters'),
        (q['over_17_cps']!, 'πάνω από 17 χαρακτήρες/δευτ.', 'over 17 characters per second'),
        (q['under_1s']!, 'κάτω από 1 δευτ.', 'under 1 s'),
      ]) {
        if (n > 0) r.add('$n από ${q['cues']} υπότιτλους: $el', '$n of ${q['cues']} subtitles: $en', '!', 6);
      }
    }
    final fc = s.foreignCues;
    if (fc != null && fc['flag'] == true) _foreignCues(r, rules, fc);
    for (final cf in s.conflicts) {
      r.add('αντίφαση: $cf', 'conflict: $cf', 'X', 6);
    }
    // rules 1.11: the speakers and our sound events
    final sp = s.speakers ?? const {};
    if (sp['source'] == 'labels') {
      r.add('ονόματα ομιλητών στο κείμενο (${sp['cues']} υπότιτλοι)', 'speakers named in the text (${sp['cues']} subtitles)', ' ', 6);
    } else if (sp['source'] == 'transcript') {
      final f = baseName('${sp['file']}');
      final names = (sp['names'] as List? ?? const []).join(', ');
      final who = names.isEmpty ? '-' : names;
      r.add('ομιλητές από τη μεταγραφή $f: ${sp['cues']} υπότιτλοι, $who', 'speakers from the transcript $f: ${sp['cues']} subtitles, $who', '>', 6);
    }
    final ev = s.events;
    if (ev != null && ev.isNotEmpty) {
      final f = baseName('${ev['file']}');
      if ((ev['added'] as num? ?? 0) != 0) {
        r.add('${ev['added']} ήχοι του $f λείπουν από τους SDH: προστίθενται ως ήχοι', '${ev['added']} sounds of $f are missing from the SDH: added as sound cues', '>', 6);
      } else {
        r.add('οι SDH έχουν ήδη και τους ${ev['labels']} ήχους του $f', 'the SDH already has all ${ev['labels']} sounds of $f', 'v', 6);
      }
    }
  }
  for (final k in res.skippedSidecars) {
    final f = baseName('${k['file']}');
    r.add('παραλείπεται $f: ${k['why']}', 'left out $f: ${k['why']}', ' ', 2);
  }

  if (rules.since111) {
    // Rules 1.11: what the phones get (docs/multicast.md 'Captions on phones').
    r.head('5. Υπότιτλοι στα κινητά', '5. Captions on the phones');
    final sessions = plan.captionSessions;
    if (sessions.isEmpty) r.add('καμία συνεδρία υποτίτλων', 'no caption session', ' ');
    var k = 0;
    for (final x in sessions.where((x) => !x.containsKey('waits'))) {
      k++;
      final f = baseName('${x['from']}');
      r.add('συνεδρία $k: ${x['language']} ${x['kind']} από $f', 'session $k: ${x['language']} ${x['kind']} from $f', '>');
    }
    for (final x in sessions.where((x) => x.containsKey('waits'))) {
      final f = baseName('${x['from']}');
      r.add('${x['language']} ${x['kind']} ($f): περιμένει: ${x['waits']}', '${x['language']} ${x['kind']} ($f): waits: ${x['waits']}', ' ');
    }
    // Rules 1.11: what only we can say (asked, never guessed).
    final qs = ownerQuestions(res, plan);
    if (qs.isNotEmpty) {
      r.head('6. Ερωτήσεις', '6. Questions for you');
      for (final (el, en) in qs) {
        r.add(el, en, '?');
      }
    }
  }

  r.head('Αποτέλεσμα', 'Result');
  if (r.errors > 0) {
    r.add('ΧΡΕΙΑΖΕΤΑΙ ΔΙΟΡΘΩΣΗ (X: ${r.errors}, !: ${r.warnings})', 'NEEDS FIXING (X: ${r.errors}, !: ${r.warnings})', 'X');
  } else {
    r.add('ΕΤΟΙΜΟ για αποστολή (!: ${r.warnings})', 'READY to send (!: ${r.warnings})', 'v');
  }
  r.lines
    ..add(r.t('v = εντάξει, ? = μάλλον (επιβεβαιώστε), ! = παρατήρηση, X = διορθώστε, > = τι θα κάνουμε',
        'v = fine, ? = probably (please confirm), ! = remark, X = please fix, > = what we will do'))
    ..add(r.t('Ερωτήσεις: info@ecoframes.gr', 'Questions: info@ecoframes.gr'));
  return r;
}

const _origCodes = {'el', 'ell', 'gre', 'en', 'eng', 'de', 'deu', 'ger', 'es', 'spa', 'fr', 'fra', 'fre', 'it', 'ita'};

/// 0.51.0 (P17): check_film.py owner_questions (rules 1.11): [(Greek, English)] questions for the film's owner: an
/// 'original' whose tag disagrees with the original dialogue's subtitles, a layout's EL channel, several files of one
/// language and kind, a tag the speech contradicts, subtitle kinds found only in ignored copies.
List<(String, String)> ownerQuestions(FilmRecognition res, TrackPlan plan) {
  final qs = <(String, String)>[];
  final origLangs = <String>{};
  for (final s in res.subtitles) {
    final parts = baseName(s.file).split('.');
    final middle = parts.length > 2 ? parts.sublist(1, parts.length - 1) : const <String>[];
    final untagged = s.source == 'sidecar' && s.language != null && !middle.any((p) => _origCodes.contains(p.toLowerCase()));
    if (s.language != null && (s.forVersion == 'original' || (untagged && (s.kind == 'full' || s.kind == 'sdh')))) origLangs.add(s.language!);
  }
  for (final a in res.audio) {
    if (a.role == 'original' && a.language != null && origLangs.isNotEmpty && !origLangs.contains(a.language)) {
      final ol = (origLangs.toList()..sort()).join(', ');
      final title = a.tags['title'] ?? '';
      qs.add((
        'Το ${a.label} λέει "$title" με γλώσσα ${a.language}, αλλά οι υπότιτλοι του πρωτότυπου διαλόγου είναι $ol: είναι το πρωτότυπο '
            'ή η ελληνική μεταγλώττιση;',
        "${a.label} is titled \"$title\" and tagged ${a.language}, but the original dialogue's subtitles are $ol: is it the original "
            'or the Greek dub?',
      ));
    }
    if (a.layoutSlot == 'EL') {
      qs.add(('Το κανάλι EL του ${a.label}: το πρωτότυπο ή η ελληνική μεταγλώττιση;', 'The EL channel of ${a.label}: the original or the Greek dub?'));
    }
  }
  final groups = <(String, String), List<String>>{};
  for (final s in res.subtitles) {
    if (s.source == 'sidecar' && s.language != null && s.forVersion == null) {
      groups.putIfAbsent((s.language!, s.kind), () => []).add(baseName(s.file.isNotEmpty ? s.file : s.label));
    }
  }
  final sessions = {for (final c in plan.captionSessions) ('${c['language']}', '${c['kind']}'): c};
  final keys = groups.keys.toList()..sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
  for (final key in keys) {
    final names = groups[key]!;
    if (names.length <= 1) continue;
    final (lang, kind) = key;
    final c = sessions[(lang, kind == 'full' ? 'subtitles' : kind)];
    final used = c != null ? baseName('${c['from']}') : names[0];
    qs.add((
      '${names.length} διαφορετικά αρχεία $lang $kind (${names.join(', ')}): ποιο είναι το τελικό; (τώρα: $used)',
      '${names.length} different $lang $kind files (${names.join(', ')}): which is the final one? (now: $used)',
    ));
  }
  for (final a in res.audio) {
    final q = a.tagCheck?['question'];
    if (q is String && q.isNotEmpty) qs.add(('Ακούγεται άλλη γλώσσα από την ετικέτα: $q', q));
  }
  for (final c in res.ignoredCopies) {
    final parts = '${c['file']}'.split(RegExp(r'[\\/]'));
    final rel = parts.length > 1 ? '${parts[parts.length - 2]}${Platform.pathSeparator}${parts.last}' : parts.last;
    final kind = '${c['kind']}'.toUpperCase();
    qs.add(('$kind βρέθηκαν μόνο σε αντίγραφο που αγνοούμε ($rel): να χρησιμοποιηθούν;', '$kind found only in a copy the import ignores ($rel): use it?'));
  }
  return qs;
}

/// The plan check_film.py reports (rules 1.2): what the hub can carry, up to eight versions on the
/// mono layout (four of them on Auracast), for the hall's language [hall].
TrackPlan checkPlan(FilmRecognition res, TrackRules rules, {String? hall, String? venue, String? festival}) =>
    makePlan(res, rules, channels: 8, layout: 'mono8', hall: hall, venue: venue, festival: festival);
