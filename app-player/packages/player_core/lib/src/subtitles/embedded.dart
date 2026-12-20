// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The film's own subtitle tracks (P10, the design notes of the player "Embedded subtitles"): read from mpv's
/// `track-list`, and chosen in the show file by a stable key ([EmbeddedSub]: the track's place
/// among the film's subtitle tracks, its language and its title; mpv's id only as a hint), so a film
/// muxed again (tracks added, removed or reordered) is noticed before the show.
library;

import '../kit/lang_codes.dart' show LangResult, langTo6393;

/// Text subtitles (drawn by libass in a look) or pictures (drawn as authored).
enum SubKind { text, picture }

/// mpv's (FFmpeg's) codec names of the picture-based subtitle formats: Blu-ray PGS, DVD VobSub, DVB,
/// DivX XSUB, teletext (FFmpeg decodes it to pictures), ARIB captions.
const pictureSubCodecs = {'hdmv_pgs_subtitle', 'dvd_subtitle', 'dvb_subtitle', 'xsub', 'dvb_teletext', 'arib_caption'};

SubKind subKindOf(String? codec) => pictureSubCodecs.contains(codec) ? SubKind.picture : SubKind.text;

/// A codec's short name for the operator (SubRip, ASS, PGS, VobSub, ...).
String subCodecName(String? codec) => switch (codec) {
      null => '?',
      'subrip' || 'srt' => 'SubRip',
      'ass' => 'ASS',
      'ssa' => 'SSA',
      'mov_text' => 'MP4 text',
      'webvtt' => 'WebVTT',
      'text' => 'text',
      'hdmv_pgs_subtitle' => 'PGS',
      'dvd_subtitle' => 'VobSub',
      'dvb_subtitle' => 'DVB',
      'xsub' => 'XSUB',
      'dvb_teletext' => 'teletext',
      'arib_caption' => 'ARIB',
      'eia_608' => 'CEA-608',
      _ => codec,
    };

/// A language or title as compared: null for none, `und` (undetermined) or empty.
String? _norm(Object? v) {
  if (v is! String) return null;
  final t = v.trim();
  return t.isEmpty || t == 'und' ? null : t;
}

/// 0.46.3 (P12t, a request of 2026-10-25): a subtitle language as compared: ISO 639-2/B and /T are the same
/// language (`gre` = `ell`, `ger` = `deu`, `fre` = `fra`, `chi` = `zho` ...), and ISO 639-1 the same as its ISO 639-3
/// (`el` = `ell`), as media's rules map them (lang_codes.dart, show_lang_to_639_3()); any case; a BCP 47 tag keeps its
/// subtags (`pt-BR` is not `pt-PT`). A key made from the recogniser (`ell`) then finds mpv's MKV track (`gre`). Null for
/// none or `und`; a tag that is no language code compared as it is.
String? subLangKey(String? lang) {
  final l = _norm(lang);
  if (l == null) return null;
  final cut = l.indexOf(RegExp('[-_]'));
  final base = cut < 0 ? l : l.substring(0, cut);
  final (r, code) = langTo6393(base);
  if (r == LangResult.bad) return l;
  return cut < 0 ? code : '$code${l.substring(cut).toLowerCase().replaceAll('_', '-')}';
}

/// One subtitle track inside a film, as mpv's `track-list` reports it.
class FilmSubTrack {
  const FilmSubTrack({
    required this.id,
    required this.index,
    this.lang,
    this.title,
    this.codec,
    this.isDefault = false,
    this.forced = false,
  });

  /// mpv's id (`sid`).
  final int id;

  /// Its place among the film's own subtitle tracks: 0 = the first.
  final int index;

  /// The language tag as the file has it (`ell`, `eng`, `el`); null = none.
  final String? lang;
  final String? title;

  /// mpv's codec name (`subrip`, `ass`, `mov_text`, `hdmv_pgs_subtitle`, ...).
  final String? codec;

  /// Flagged default / forced in the file (mpv may choose such a track by itself).
  final bool isDefault;
  final bool forced;

  SubKind get kind => subKindOf(codec);
  bool get picture => kind == SubKind.picture;

  /// The film's own subtitle tracks in [list] (mpv's `track-list`), in the file's order; external
  /// files left out.
  static List<FilmSubTrack> fromTrackList(Object? list) {
    final out = <FilmSubTrack>[];
    if (list is! List) return out;
    for (final t in list) {
      if (t is! Map || t['type'] != 'sub' || t['external'] == true || t['id'] is! int) continue;
      out.add(FilmSubTrack(
        id: t['id'] as int,
        index: out.length,
        lang: _norm(t['lang']),
        title: _norm(t['title']),
        codec: t['codec'] is String ? t['codec'] as String : null,
        isDefault: t['default'] == true,
        forced: t['forced'] == true,
      ));
    }
    return out;
  }

  /// From [toJson] (0.38.0: mpv's tracks kept in the film read cache).
  static FilmSubTrack? fromJson(Map<String, Object?> j) => j['id'] is int && j['index'] is int
      ? FilmSubTrack(
          id: j['id']! as int,
          index: j['index']! as int,
          lang: j['lang'] as String?,
          title: j['title'] as String?,
          codec: j['codec'] as String?,
          isDefault: j['default'] == true,
          forced: j['forced'] == true,
        )
      : null;

  /// "#2 ell "Greek" (SubRip, forced)": for logs and English messages.
  String get label => _label(index, lang, title, codec, forced: forced, isDefault: isDefault);

  Map<String, Object?> toJson() => {
        'id': id,
        'index': index,
        'lang': lang,
        'title': title,
        'codec': codec,
        'kind': kind.name,
        'default': isDefault,
        'forced': forced,
      };

  @override
  bool operator ==(Object other) =>
      other is FilmSubTrack &&
      other.id == id &&
      other.index == index &&
      other.lang == lang &&
      other.title == title &&
      other.codec == codec &&
      other.isDefault == isDefault &&
      other.forced == forced;

  @override
  int get hashCode => Object.hash(id, index, lang, title, codec, isDefault, forced);

  @override
  String toString() => label;
}

String _label(int index, String? lang, String? title, String? codec, {bool forced = false, bool isDefault = false}) {
  final parts = [
    '#${index + 1}',
    ?lang,
    if (title != null) '"$title"',
  ];
  final notes = [
    subCodecName(codec),
    if (subKindOf(codec) == SubKind.picture) 'picture',
    if (forced) 'forced',
    if (isDefault) 'default',
  ];
  return '${parts.join(' ')} (${notes.join(', ')})';
}

/// How a chosen track was found in the film.
enum EmbeddedFound {
  /// At its place, with its language and title.
  same,

  /// Its language and title, but at another place (the film was muxed again).
  moved,

  /// No track with its language and title.
  missing,

  /// Several tracks with its language and title, none at its place.
  ambiguous,
}

class EmbeddedMatch {
  const EmbeddedMatch(this.wanted, this.how, [this.track]);

  final EmbeddedSub wanted;
  final EmbeddedFound how;

  /// The track to show (same or moved); null = none.
  final FilmSubTrack? track;

  bool get found => track != null;

  /// The track found has another codec than when it was chosen (made again from another source?).
  bool get codecChanged => track != null && wanted.codec != null && track!.codec != wanted.codec;
}

/// A film track chosen in the show file (`sub_bottom.embedded`, `sub_top.embedded`): its place
/// ([index]), language and title are the key; [codec] and mpv's [id] are hints.
class EmbeddedSub {
  const EmbeddedSub({required this.index, this.lang, this.title, this.codec, this.id, this.extra = const {}});

  factory EmbeddedSub.of(FilmSubTrack t) =>
      EmbeddedSub(index: t.index, lang: t.lang, title: t.title, codec: t.codec, id: t.id);

  /// 0 = the film's first subtitle track.
  final int index;
  final String? lang;
  final String? title;
  final String? codec;

  /// mpv's id when it was chosen (a hint: it breaks a tie).
  final int? id;
  final Map<String, Object?> extra;

  SubKind get kind => subKindOf(codec);

  Map<String, Object?> toJson() => {...extra, 'index': index, 'lang': lang, 'title': title, 'codec': codec, 'id': id};

  String get label => _label(index, lang, title, codec);

  bool _sameKey(FilmSubTrack t) => subLangKey(lang) == subLangKey(t.lang) && _norm(title) == t.title;

  /// Finds this track among the film's [tracks]: at its place with its language and title; else the
  /// one track elsewhere with them (moved; on a tie the one with mpv's [id]); else none.
  EmbeddedMatch findIn(List<FilmSubTrack> tracks) {
    final at = tracks.where((t) => t.index == index).firstOrNull;
    if (at != null && _sameKey(at)) return EmbeddedMatch(this, EmbeddedFound.same, at);
    final same = tracks.where(_sameKey).toList();
    if (same.length == 1) return EmbeddedMatch(this, EmbeddedFound.moved, same.single);
    if (same.isEmpty) return EmbeddedMatch(this, EmbeddedFound.missing);
    final byId = same.where((t) => t.id == id).toList();
    if (byId.length == 1) return EmbeddedMatch(this, EmbeddedFound.moved, byId.single);
    return EmbeddedMatch(this, EmbeddedFound.ambiguous);
  }

  @override
  bool operator ==(Object other) =>
      other is EmbeddedSub &&
      other.index == index &&
      other.lang == lang &&
      other.title == title &&
      other.codec == codec &&
      other.id == id;

  @override
  int get hashCode => Object.hash(index, lang, title, codec, id);

  @override
  String toString() => label;
}
