// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Film metadata (0.39.0, P12f; we asked 2026-10-07; our research, media's film_meta.py and rules 1.7):
/// what a film file says about itself (ffprobe's format tags in any case and language: TITLE, TITLE-gre, ORIGINAL
/// TITLE, DATE_RELEASED / date, DIRECTOR, COUNTRY, SYNOPSIS / ldes / description, GENRE; its chapters; its attached
/// cover; its picture's HDR kind and interlacing; its sound's Atmos, DTS:X, TrueHD), what lies next to it (a Kodi NFO,
/// a poster), and which wins: the operator's edit > the programme's row > a sidecar (NFO, the DCP's CPL) > the file's
/// tags > the cleaned file name (rules 1.7). Every field remembers where it came from. Never mpv's media-title (it
/// joins multilingual titles: "Το Δάσος / The Forest").
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../dcp/dcp.dart';
import '../show/show.dart';
import 'film_name.dart';

/// The show file's key in an item: what the player read about the film (an addition).
const filmMetaKey = 'film_meta';

/// One chapter: its start and end (s) and its title.
class FilmChapter {
  const FilmChapter(this.start, this.end, this.title);

  final double start;
  final double end;
  final String title;

  Map<String, Object?> toJson() => {'start': start, 'end': end, 'title': title};
  static FilmChapter? fromJson(Object? j) => j is Map && j['start'] is num
      ? FilmChapter((j['start'] as num).toDouble(), (j['end'] as num?)?.toDouble() ?? (j['start'] as num).toDouble(), '${j['title'] ?? ''}')
      : null;
}

/// The picture's dynamic range.
enum HdrKind {
  sdr,
  hdr10,
  hdr10plus,
  hlg,

  /// Dolby Vision ([FilmHdr.dvProfile]): profile 5 has no HDR10 base layer (vo=gpu shows wrong colours).
  dolbyVision;

  static HdrKind of(Object? n) => values.where((k) => k.name == n).firstOrNull ?? sdr;
}

class FilmHdr {
  const FilmHdr({this.kind = HdrKind.sdr, this.dvProfile, this.dvCompatibility, this.transfer, this.primaries, this.maxCll, this.maxFall, this.masteringPeak});

  final HdrKind kind;
  final int? dvProfile;

  /// Dolby Vision's base-layer compatibility id (1 = HDR10, 4 = HLG, 0 = none).
  final int? dvCompatibility;
  final String? transfer;
  final String? primaries;
  final int? maxCll;
  final int? maxFall;

  /// The mastering display's peak (cd/m2), from the first frame.
  final double? masteringPeak;

  bool get isHdr => kind != HdrKind.sdr;

  /// Dolby Vision without an HDR10 or HLG base layer (profile 5): the player's vo=gpu cannot show it right.
  bool get dvWithoutBase => kind == HdrKind.dolbyVision && (dvProfile == 5 || dvCompatibility == 0);

  Map<String, Object?> toJson() => {
        'kind': kind.name,
        'dv_profile': ?dvProfile,
        'dv_compatibility': ?dvCompatibility,
        'transfer': ?transfer,
        'primaries': ?primaries,
        'max_cll': ?maxCll,
        'max_fall': ?maxFall,
        'mastering_peak': ?masteringPeak,
      };

  static FilmHdr fromJson(Object? j) => j is Map
      ? FilmHdr(
          kind: HdrKind.of(j['kind']),
          dvProfile: (j['dv_profile'] as num?)?.toInt(),
          dvCompatibility: (j['dv_compatibility'] as num?)?.toInt(),
          transfer: j['transfer'] as String?,
          primaries: j['primaries'] as String?,
          maxCll: (j['max_cll'] as num?)?.toInt(),
          maxFall: (j['max_fall'] as num?)?.toInt(),
          masteringPeak: (j['mastering_peak'] as num?)?.toDouble(),
        )
      : const FilmHdr();
}

/// A note about one sound track: `atmos` (the player plays its bed), `dtsx` (the same), `truehd` (lossless, large).
class AudioNote {
  const AudioNote(this.stream, this.kind, this.profile);

  /// Its place among the film's audio streams (from 0).
  final int stream;
  final String kind;
  final String profile;

  Map<String, Object?> toJson() => {'stream': stream, 'kind': kind, 'profile': profile};
  static AudioNote? fromJson(Object? j) => j is Map && j['stream'] is num ? AudioNote((j['stream'] as num).toInt(), '${j['kind']}', '${j['profile'] ?? ''}') : null;
}

/// What a film file says (its tags, chapters, cover, HDR, interlacing, audio notes).
class FilmTags {
  const FilmTags({
    this.title,
    this.titles = const {},
    this.originalTitle,
    this.year,
    this.director,
    this.country,
    this.synopsis,
    this.synopses = const {},
    this.genre,
    this.chapters = const [],
    this.coverStream,
    this.hdr = const FilmHdr(),
    this.interlaced = false,
    this.fieldOrder,
    this.audioNotes = const [],
    this.duration,
  });

  final String? title;

  /// The titles by language (ISO 639-2: `gre`, `eng`), from TITLE-gre ...
  final Map<String, String> titles;
  final String? originalTitle;
  final int? year;
  final String? director;
  final String? country;
  final String? synopsis;
  final Map<String, String> synopses;
  final String? genre;
  final List<FilmChapter> chapters;

  /// The attached cover's stream index (attached_pic), or null.
  final int? coverStream;
  final FilmHdr hdr;
  final bool interlaced;
  final String? fieldOrder;
  final List<AudioNote> audioNotes;

  /// The film's length in seconds (the container's), when known.
  final double? duration;

  /// From ffprobe's `-show_format -show_chapters -show_streams` answer ([raw]) and, for an HDR candidate, the first
  /// frame's side data ([frameSideData]: `-read_intervals %+#1 -show_frames -select_streams v:0`).
  factory FilmTags.fromFfprobe(Map<String, Object?> raw, {List<Map<String, Object?>> frameSideData = const []}) {
    final fmt = raw['format'] is Map ? raw['format']! as Map : const {};
    final tags = <String, String>{
      for (final e in (fmt['tags'] is Map ? fmt['tags'] as Map : const {}).entries) '${e.key}'.toLowerCase(): '${e.value}'.trim(),
    };
    String? tag(List<String> keys) {
      for (final k in keys) {
        final v = tags[k];
        if (v != null && v.isNotEmpty) return v;
      }
      return null;
    }

    Map<String, String> byLang(String key) => {
          for (final e in tags.entries)
            if (RegExp('^${RegExp.escape(key)}-([a-z]{3})\$').hasMatch(e.key) && e.value.isNotEmpty) e.key.substring(key.length + 1): e.value,
        };
    final date = tag(['date_released', 'date', 'year', 'release_date', 'com.apple.quicktime.creationdate']);
    final ym = date == null ? null : RegExp(r'(19|20)\d{2}').firstMatch(date);
    final chapters = <FilmChapter>[
      for (final c in (raw['chapters'] is List ? raw['chapters'] as List : const []))
        if (c is Map)
          FilmChapter(double.tryParse('${c['start_time']}') ?? 0, double.tryParse('${c['end_time']}') ?? 0,
              '${(c['tags'] is Map ? (c['tags'] as Map)['title'] : null) ?? ''}'),
    ];
    int? cover;
    Map<Object?, Object?>? video;
    final notes = <AudioNote>[];
    var a = 0;
    for (final s in (raw['streams'] is List ? raw['streams'] as List : const [])) {
      if (s is! Map) continue;
      final disp = s['disposition'] is Map ? s['disposition'] as Map : const {};
      final mime = s['tags'] is Map ? '${(s['tags'] as Map)['mimetype'] ?? ''}' : '';
      if (s['codec_type'] == 'attachment' && mime.startsWith('image/')) {
        // a cover kept as a plain attachment (a PNG in Matroska)
        cover ??= (s['index'] as num?)?.toInt();
      } else if (s['codec_type'] == 'video') {
        if (disp['attached_pic'] == 1) {
          cover ??= (s['index'] as num?)?.toInt();
        } else {
          video ??= s;
        }
      } else if (s['codec_type'] == 'audio') {
        final prof = '${s['profile'] ?? ''}';
        final codec = '${s['codec_name'] ?? ''}';
        if (prof.contains('Atmos')) {
          notes.add(AudioNote(a, 'atmos', prof));
        } else if (prof.contains('DTS:X')) {
          notes.add(AudioNote(a, 'dtsx', prof));
        } else if (codec == 'truehd') {
          notes.add(AudioNote(a, 'truehd', prof));
        }
        a++;
      }
    }
    final fo = video?['field_order'] as String?;
    return FilmTags(
      title: tag(['title', 'com.apple.quicktime.title']),
      titles: byLang('title'),
      originalTitle: tag(['original title', 'original_title', 'originaltitle', 'original']),
      year: ym == null ? null : int.parse(ym.group(0)!),
      director: tag(['director', 'com.apple.quicktime.director', 'directed_by']),
      country: tag(['country', 'production_country']),
      synopsis: tag(['synopsis', 'ldes', 'description', 'desc', 'summary', 'com.apple.quicktime.description', 'comment']),
      synopses: byLang('synopsis'),
      genre: tag(['genre']),
      chapters: chapters,
      coverStream: cover,
      hdr: _hdrOf(video, frameSideData),
      interlaced: fo != null && const {'tt', 'bb', 'tb', 'bt'}.contains(fo),
      fieldOrder: fo,
      audioNotes: notes,
      duration: double.tryParse('${fmt['duration'] ?? ''}'),
    );
  }

  /// The picture might be HDR (ffprobe's stream says so): read its first frame's side data too.
  static bool hdrCandidate(Map<String, Object?> raw) {
    for (final s in (raw['streams'] is List ? raw['streams'] as List : const [])) {
      if (s is! Map || s['codec_type'] != 'video') continue;
      final t = s['color_transfer'];
      final sd = s['side_data_list'];
      if (t == 'smpte2084' || t == 'arib-std-b67' || (sd is List && sd.any((x) => x is Map && '${x['side_data_type']}'.contains('DOVI')))) return true;
    }
    return false;
  }

  static FilmHdr _hdrOf(Map<Object?, Object?>? v, List<Map<String, Object?>> frame) {
    if (v == null) return const FilmHdr();
    final t = v['color_transfer'] as String?;
    final p = v['color_primaries'] as String?;
    final sd = [for (final x in (v['side_data_list'] is List ? v['side_data_list'] as List : const [])) if (x is Map) x, ...frame];
    final dovi = sd.where((x) => '${x['side_data_type']}'.contains('DOVI')).firstOrNull;
    final plus = sd.any((x) => '${x['side_data_type']}'.contains('2094-40') || '${x['side_data_type']}'.contains('HDR10+'));
    final light = sd.where((x) => '${x['side_data_type']}' == 'Content light level metadata').firstOrNull;
    final mastering = sd.where((x) => '${x['side_data_type']}' == 'Mastering display metadata').firstOrNull;
    double? ratio(Object? s) {
      final m = RegExp(r'^(\d+)/(\d+)$').firstMatch('$s');
      return m == null ? double.tryParse('$s') : int.parse(m[1]!) / int.parse(m[2]!);
    }

    final kind = dovi != null
        ? HdrKind.dolbyVision
        : t == 'arib-std-b67'
            ? HdrKind.hlg
            : t == 'smpte2084'
                ? (plus ? HdrKind.hdr10plus : HdrKind.hdr10)
                : HdrKind.sdr;
    return FilmHdr(
      kind: kind,
      dvProfile: (dovi?['dv_profile'] as num?)?.toInt(),
      dvCompatibility: (dovi?['dv_bl_signal_compatibility_id'] as num?)?.toInt(),
      transfer: t,
      primaries: p,
      maxCll: (light?['max_content'] as num?)?.toInt(),
      maxFall: (light?['max_average'] as num?)?.toInt(),
      masteringPeak: ratio(mastering?['max_luminance']),
    );
  }

  Map<String, Object?> toJson() => {
        'title': ?title,
        if (titles.isNotEmpty) 'titles': titles,
        'original_title': ?originalTitle,
        'year': ?year,
        'director': ?director,
        'country': ?country,
        'synopsis': ?synopsis,
        if (synopses.isNotEmpty) 'synopses': synopses,
        'genre': ?genre,
        if (chapters.isNotEmpty) 'chapters': [for (final c in chapters) c.toJson()],
        'cover_stream': ?coverStream,
        if (hdr.isHdr) 'hdr': hdr.toJson(),
        if (interlaced) 'interlaced': true,
        'field_order': ?fieldOrder,
        if (audioNotes.isNotEmpty) 'audio_notes': [for (final n in audioNotes) n.toJson()],
        'duration': ?duration,
      };

  static FilmTags fromJson(Object? j) {
    if (j is! Map) return const FilmTags();
    Map<String, String> m(Object? v) => {for (final e in (v is Map ? v : const {}).entries) '${e.key}': '${e.value}'};
    return FilmTags(
      title: j['title'] as String?,
      titles: m(j['titles']),
      originalTitle: j['original_title'] as String?,
      year: (j['year'] as num?)?.toInt(),
      director: j['director'] as String?,
      country: j['country'] as String?,
      synopsis: j['synopsis'] as String?,
      synopses: m(j['synopses']),
      genre: j['genre'] as String?,
      chapters: [for (final c in (j['chapters'] is List ? j['chapters'] as List : const [])) ?FilmChapter.fromJson(c)],
      coverStream: (j['cover_stream'] as num?)?.toInt(),
      hdr: FilmHdr.fromJson(j['hdr']),
      interlaced: j['interlaced'] == true,
      fieldOrder: j['field_order'] as String?,
      audioNotes: [for (final n in (j['audio_notes'] is List ? j['audio_notes'] as List : const [])) ?AudioNote.fromJson(n)],
      duration: (j['duration'] as num?)?.toDouble(),
    );
  }
}

// ---- sidecars: a Kodi NFO, a poster ---------------------------------------------------------------------

/// What a Kodi NFO (`<movie>`) says.
class NfoMeta {
  const NfoMeta({this.title, this.originalTitle, this.year, this.director, this.country, this.plot, this.genre, this.file});

  final String? title;
  final String? originalTitle;
  final int? year;
  final String? director;
  final String? country;
  final String? plot;
  final String? genre;
  final String? file;

  static String _unescape(String s) => s
      .replaceAll(RegExp(r'<!\[CDATA\[|\]\]>'), '')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&')
      .trim();

  static NfoMeta? parse(String xml, {String? file}) {
    if (!xml.contains('<movie')) return null;
    String? el(String name) {
      final m = RegExp('<$name(?:\\s[^>]*)?>([\\s\\S]*?)</$name>').firstMatch(xml);
      final v = m == null ? null : _unescape(m[1]!);
      return v == null || v.isEmpty ? null : v;
    }

    final y = el('year') ?? el('premiered');
    final ym = y == null ? null : RegExp(r'(19|20)\d{2}').firstMatch(y);
    return NfoMeta(
      title: el('title'),
      originalTitle: el('originaltitle'),
      year: ym == null ? null : int.parse(ym[0]!),
      director: el('director'),
      country: el('country'),
      plot: el('plot') ?? el('outline'),
      genre: el('genre'),
      file: file,
    );
  }

  Map<String, Object?> toJson() => {
        'title': ?title,
        'original_title': ?originalTitle,
        'year': ?year,
        'director': ?director,
        'country': ?country,
        'plot': ?plot,
        'genre': ?genre,
        'file': ?file,
      };

  static NfoMeta? fromJson(Object? j) => j is Map
      ? NfoMeta(
          title: j['title'] as String?,
          originalTitle: j['original_title'] as String?,
          year: (j['year'] as num?)?.toInt(),
          director: j['director'] as String?,
          country: j['country'] as String?,
          plot: j['plot'] as String?,
          genre: j['genre'] as String?,
          file: j['file'] as String?,
        )
      : null;
}

String _stem(String film) {
  final name = film.split(RegExp(r'[\\/]')).last;
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}

String _dir(String film) {
  final i = film.lastIndexOf(RegExp(r'[\\/]'));
  return i < 0 ? '.' : film.substring(0, i);
}

/// The NFO next to [film] (`<stem>.nfo`, else `movie.nfo` in its folder), read; null: none.
NfoMeta? readNfoBeside(String film) {
  final sep = Platform.pathSeparator;
  for (final p in ['${_dir(film)}$sep${_stem(film)}.nfo', '${_dir(film)}${sep}movie.nfo']) {
    final f = File(p);
    if (!f.existsSync()) continue;
    try {
      final n = NfoMeta.parse(utf8.decode(f.readAsBytesSync(), allowMalformed: true), file: p);
      if (n != null) return n;
    } on FileSystemException {
      continue;
    }
  }
  return null;
}

/// A poster next to [film] (Kodi's names: `<stem>-poster`, `poster`, `folder`, `cover`; jpg or png), or null.
String? posterBeside(String film) {
  final sep = Platform.pathSeparator;
  final dir = _dir(film), stem = _stem(film);
  for (final n in ['$stem-poster', stem, 'poster', 'folder', 'cover']) {
    for (final ext in const ['jpg', 'jpeg', 'png']) {
      final p = '$dir$sep$n.$ext';
      if (File(p).existsSync()) return p;
    }
  }
  return null;
}

// ---- which wins ------------------------------------------------------------------------------------------

/// One field's value and where it came from: `operator`, `programme`, `nfo`, `dcp`, `tags`, `file name`.
class MetaValue<T> {
  const MetaValue(this.value, this.source);

  final T value;
  final String source;

  Map<String, Object?> toJson() => {'value': value, 'source': source};
}

/// A film's metadata as the player uses it: every field from the strongest source.
class FilmInfo {
  const FilmInfo({this.title, this.originalTitle, this.year, this.director, this.country, this.synopsis, this.genre});

  final MetaValue<String>? title;
  final MetaValue<String>? originalTitle;
  final MetaValue<int>? year;
  final MetaValue<String>? director;
  final MetaValue<String>? country;
  final MetaValue<String>? synopsis;
  final MetaValue<String>? genre;

  Map<String, Object?> toJson() => {
        if (title != null) 'title': title!.toJson(),
        if (originalTitle != null) 'original_title': originalTitle!.toJson(),
        if (year != null) 'year': year!.toJson(),
        if (director != null) 'director': director!.toJson(),
        if (country != null) 'country': country!.toJson(),
        if (synopsis != null) 'synopsis': synopsis!.toJson(),
        if (genre != null) 'genre': genre!.toJson(),
      };

  static MetaValue<String>? _s(Object? j) => j is Map && j['value'] is String ? MetaValue(j['value'] as String, '${j['source']}') : null;

  static FilmInfo fromJson(Object? j) => j is Map
      ? FilmInfo(
          title: _s(j['title']),
          originalTitle: _s(j['original_title']),
          year: j['year'] is Map && (j['year'] as Map)['value'] is num ? MetaValue(((j['year'] as Map)['value'] as num).toInt(), '${(j['year'] as Map)['source']}') : null,
          director: _s(j['director']),
          country: _s(j['country']),
          synopsis: _s(j['synopsis']),
          genre: _s(j['genre']),
        )
      : const FilmInfo();
}

/// Which wins, field by field: the operator's [operatorTitle] (a title typed or kept from before), the programme's
/// row ([programme]: its title, original title, director), a sidecar ([nfo]; a DCP's CPL title [dcpTitle]), the
/// file's [tags] (its title in the [hall] language first: TITLE-gre for ell), the file name ([name], rules 1.7).
FilmInfo resolveFilmInfo({
  String? operatorTitle,
  bool fromProgramme = false,
  Map<String, Object?>? programme,
  NfoMeta? nfo,
  String? dcpTitle,
  FilmTags? tags,
  String? name,
  int? nameYear,
  String hall = 'ell',
}) {
  MetaValue<T>? first<T>(List<(T?, String)> vs) {
    for (final (v, s) in vs) {
      if (v == null || (v is String && v.trim().isEmpty)) continue;
      return MetaValue(v is String ? v.trim() as T : v, s);
    }
    return null;
  }

  const b = {'ell': 'gre', 'eng': 'eng', 'fra': 'fre', 'deu': 'ger'};
  final hallTitle = tags?.titles[b[hall] ?? hall] ?? tags?.titles[hall];
  String? p(String k) => programme?[k] is String ? programme![k] as String : null;
  return FilmInfo(
    title: first<String>([
      (operatorTitle, fromProgramme ? 'programme' : 'operator'),
      (nfo?.title, 'nfo'),
      (dcpTitle, 'dcp'),
      (hallTitle, 'tags'),
      (tags?.title, 'tags'),
      (name, 'file name'),
    ]),
    originalTitle: first<String>([(p('original_title'), 'programme'), (nfo?.originalTitle, 'nfo'), (tags?.originalTitle, 'tags')]),
    year: first<int>([(nfo?.year, 'nfo'), (tags?.year, 'tags'), (nameYear, 'file name')]),
    director: first<String>([(p('director'), 'programme'), (nfo?.director, 'nfo'), (tags?.director, 'tags')]),
    country: first<String>([(nfo?.country, 'nfo'), (tags?.country, 'tags')]),
    synopsis: first<String>([(nfo?.plot, 'nfo'), (tags?.synopses[b[hall] ?? hall], 'tags'), (tags?.synopsis, 'tags')]),
    genre: first<String>([(nfo?.genre, 'nfo'), (tags?.genre, 'tags')]),
  );
}

// ---- chapters: credits and intermission proposals ---------------------------------------------------------

/// Words a credits chapter's title has (English, Greek, French, German, Spanish, Italian, Portuguese ...).
const creditWords = [
  'credits', 'end credits', 'closing credits', 'end titles', 'τίτλοι τέλους', 'τιτλοι τελους', 'générique', 'generique', //
  'abspann', 'créditos', 'creditos', 'titoli di coda', 'genérico', 'aftiteling', 'eindtitels', 'eftertexter', 'lopputekstit', 'rulletekster',
];

/// The first chapter whose title names the credits (after half the film), its start (s); null: none.
double? creditsFromChapters(List<FilmChapter> chapters, {double? duration}) {
  for (final c in chapters) {
    final t = c.title.toLowerCase();
    if (!creditWords.any(t.contains)) continue;
    if (duration != null && c.start < duration * 0.5) continue;
    return c.start;
  }
  return null;
}

/// Places an intermission could go: chapter starts (or DCP reel boundaries, [reels]) between 40 and 60 % of the
/// film, nearest the middle first.
List<double> intermissionCandidates(List<FilmChapter> chapters, double duration, {List<double> reels = const []}) {
  final out = <double>{
    for (final c in chapters) if (c.start >= duration * 0.4 && c.start <= duration * 0.6) c.start,
    for (final r in reels) if (r >= duration * 0.4 && r <= duration * 0.6) r,
  }.toList()
    ..sort((a, b) => (a - duration / 2).abs().compareTo((b - duration / 2).abs()));
  return out;
}

/// 0.39.0 (P12f): the credits point the operator marked by hand (Alt+C), in seconds of the film: an item's extra key.
const creditsKey = 'credits_s';

/// Where an item's credits start: marked by hand ([source] `operator`), else a chapter's title ([source]
/// `chapter`, its [chapter]). Only ever a proposal: a lights cue or an earlier end is the operator's choice.
class CreditsPoint {
  const CreditsPoint(this.at, this.source, {this.chapter});

  final double at;
  final String source;
  final String? chapter;
}

CreditsPoint? creditsOf(ShowItem it) {
  final mark = it.extra[creditsKey];
  if (mark is num && mark > 0) return CreditsPoint(mark.toDouble(), 'operator');
  final rec = FilmMetaRecord.of(it.extra);
  if (rec == null) return null;
  final d = rec.tags.duration;
  final at = creditsFromChapters(rec.tags.chapters, duration: d);
  if (at == null) return null;
  return CreditsPoint(at, 'chapter', chapter: rec.tags.chapters.where((c) => c.start == at).firstOrNull?.title);
}

/// A place for an intermission the film itself suggests: a chapter's start or a DCP reel boundary.
class FilmPlace {
  const FilmPlace(this.at, this.kind, this.label);

  final double at;

  /// `chapter` or `reel`.
  final String kind;

  /// The chapter's title, or the reel's number (the reel that starts there).
  final String label;
}

/// 0.39.0 (P12f): where [it]'s film could be split for an intermission (SPLIT HERE's proposals): its chapter starts
/// and its DCP's reel boundaries between 40 and 60 % of [duration] (else the film's own), nearest the middle first.
List<FilmPlace> intermissionPlacesOf(ShowItem it, {double? duration}) {
  final rec = FilmMetaRecord.of(it.extra);
  final dcp = DcpRecord.of(it);
  final d = duration ?? rec?.tags.duration ?? (dcp != null && dcp.seconds > 0 ? dcp.seconds : null);
  if (d == null || d <= 0) return const [];
  final chapters = rec?.tags.chapters ?? const <FilmChapter>[];
  final reels = dcp?.reelStarts ?? const <double>[];
  return [
    for (final t in intermissionCandidates(chapters, d, reels: reels))
      chapters.where((c) => c.start == t).map((c) => FilmPlace(t, 'chapter', c.title)).firstOrNull ??
          FilmPlace(t, 'reel', '${reels.indexOf(t) + 2}'),
  ];
}

// ---- Dolby: dialnorm ---------------------------------------------------------------------------------------

/// The dialogue normalisation of an AC-3 or E-AC-3 frame ([bytes] from its sync word 0x0B77): -1..-31 dB, or null.
/// AC-3 (bsid <= 8): syncinfo (5 bytes), then bsid 5, bsmod 3, acmod 3, the mix levels by acmod, lfeon 1,
/// dialnorm 5; E-AC-3 (bsid 11..16): strmtyp 2, substreamid 3, frmsiz 11, fscod 2, numblkscod 2 (or fscod2),
/// acmod 3, lfeon 1, bsid 5, dialnorm 5. 0 means -31.
int? dolbyDialnorm(Uint8List bytes) {
  var i = 0;
  while (i + 1 < bytes.length && !(bytes[i] == 0x0B && bytes[i + 1] == 0x77)) {
    i++;
  }
  if (i + 8 >= bytes.length) return null;
  var pos = (i + 2) * 8;
  int bits(int n) {
    var v = 0;
    for (var k = 0; k < n; k++) {
      final byte = bytes[pos >> 3];
      v = (v << 1) | ((byte >> (7 - (pos & 7))) & 1);
      pos++;
    }
    return v;
  }

  // the bsid sits at the same place in both: 5 bytes after the sync word's start
  final bsid = (bytes[i + 5] >> 3) & 0x1F;
  int dn;
  if (bsid <= 10) {
    pos = (i + 5) * 8;
    bits(5); // bsid
    bits(3); // bsmod
    final acmod = bits(3);
    if ((acmod & 1) != 0 && acmod != 1) bits(2);
    if ((acmod & 4) != 0) bits(2);
    if (acmod == 2) bits(2);
    bits(1); // lfeon
    dn = bits(5);
  } else {
    bits(2); // strmtyp
    bits(3); // substreamid
    bits(11); // frmsiz
    bits(2); // fscod
    bits(2); // numblkscod / fscod2
    bits(3); // acmod
    bits(1); // lfeon
    bits(5); // bsid
    dn = bits(5);
  }
  return dn == 0 ? -31 : -dn;
}

/// The dialnorm of the film's audio stream [stream] (its place among the audio streams) when it is AC-3 or E-AC-3:
/// one frame copied out by [ffmpeg]; null for other codecs or when it cannot be read.
Future<int?> readDialnorm(String ffmpeg, String film, int stream, String? codec, {Duration timeout = const Duration(seconds: 30)}) async {
  if (codec != 'ac3' && codec != 'eac3') return null;
  try {
    final r = await Process.run(ffmpeg, ['-v', 'error', '-nostdin', '-i', film, '-map', '0:a:$stream', '-c', 'copy', '-frames:a', '2', '-f', codec!, 'pipe:1'],
            stdoutEncoding: null)
        .timeout(timeout);
    if (r.exitCode != 0) return null;
    final out = r.stdout;
    return out is List<int> ? dolbyDialnorm(Uint8List.fromList(out)) : null;
  } on Object {
    return null;
  }
}

// ---- the item's record ---------------------------------------------------------------------------------------

/// The item's `film_meta`: what was read (the file's tags, an NFO, the file name, a poster, Dolby dialnorms) and the
/// fields that win ([info], without the operator's own title: the item's `title` is that).
class FilmMetaRecord {
  const FilmMetaRecord({this.info = const FilmInfo(), this.tags = const FilmTags(), this.nfo, this.name, this.poster, this.dialnorm = const {}, this.size});

  final FilmInfo info;
  final FilmTags tags;
  final NfoMeta? nfo;
  final FilmName? name;

  /// A poster next to the film, or null.
  final String? poster;

  /// Audio stream (its place among the audio streams) -> its dialnorm (dB), for AC-3 and E-AC-3.
  final Map<int, int> dialnorm;

  /// The film's size when it was read.
  final int? size;

  static FilmMetaRecord? of(Map<String, Object?> extra) => fromJson(extra[filmMetaKey]);

  Map<String, Object?> toJson() => {
        'info': info.toJson(),
        'tags': tags.toJson(),
        'nfo': ?nfo?.toJson(),
        'name': ?name?.toJson(),
        'poster': ?poster,
        if (dialnorm.isNotEmpty) 'dialnorm': {for (final e in dialnorm.entries) '${e.key}': e.value},
        'size': ?size,
      };

  static FilmMetaRecord? fromJson(Object? j) {
    if (j is! Map) return null;
    final n = j['name'];
    final d = j['dialnorm'];
    return FilmMetaRecord(
      info: FilmInfo.fromJson(j['info']),
      tags: FilmTags.fromJson(j['tags']),
      nfo: NfoMeta.fromJson(j['nfo']),
      name: n is Map ? FilmName(title: '${n['title'] ?? ''}', year: (n['year'] as num?)?.toInt(), how: '${n['how'] ?? 'plain'}') : null,
      poster: j['poster'] as String?,
      dialnorm: {for (final e in (d is Map ? d : const {}).entries) if (int.tryParse('${e.key}') != null && e.value is num) int.parse('${e.key}'): (e.value as num).toInt()},
      size: (j['size'] as num?)?.toInt(),
    );
  }

  /// The record of a film read now: [tags] (null: not read), the NFO and poster beside it, its file name read by
  /// [rules]' film names ([nameOf]), a DCP's CPL title ([dcpTitle]), the programme's row, the hall's language.
  static FilmMetaRecord build({
    required String film,
    FilmTags? tags,
    NfoMeta? nfo,
    String? poster,
    required FilmName name,
    FilmName? dcpName,
    Map<String, Object?>? programme,
    Map<int, int> dialnorm = const {},
    int? size,
    String hall = 'ell',
  }) {
    final info = resolveFilmInfo(
      programme: programme,
      nfo: nfo,
      dcpTitle: dcpName?.title,
      tags: tags,
      name: name.title,
      nameYear: name.year,
      hall: hall,
    );
    return FilmMetaRecord(info: info, tags: tags ?? const FilmTags(), nfo: nfo, name: name, poster: poster, dialnorm: dialnorm, size: size);
  }
}
