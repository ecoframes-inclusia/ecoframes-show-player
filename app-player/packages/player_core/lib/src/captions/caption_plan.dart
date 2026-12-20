// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Which of a film's subtitles go to the phones (0.36.0, P12c; ADR-0026 point 1): the item's `captions` record
/// (an addition to the show file: absent = every text subtitle the film has, forced tracks left out), each
/// choice's language, kind (full, SDH, forced) and the name in the phones' menu, and the cue list made from it.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../show/show.dart';
import '../tracks/film_proposal.dart' show SubtitleOption;
import '../tracks/recogniser.dart' show SubtitleTextReader;
import '../tracks/track_names.dart' show utf8Cut;
import '../tracks/track_rules.dart';
import 'caption_list.dart';
import 'caption_sources.dart';

/// The show file's key in an item.
const captionsKey = 'captions';

/// 0.55.0 (rules 1.15, Describa's Easy Greek): easy-language text (`easy`) and the easy version's AD text (`easy_ad`)
/// have no list kind in the p4-mcast contract yet (subtitles 1, sdh 2, ad 4): never sent, off by default, the row says
/// why ([prepareCaption]'s error `kind`); a contract addition after the show (2026-11-13).
///
/// 0.56.0 (the reader check of 2026-11-14): Describa's reader files (`<film_id>.<lang3>[.easy].reader.srt`, one
/// `Name: text` per cue for the spoken subtitles; rules 1.16's kinds `reader` and `easy_reader`) are never a caption list
/// either: rules 1.15 read them as SDH (the labels) and turned them on by default.
const captionWaitingKinds = {'easy', 'easy_ad', 'reader', 'easy_reader'};

/// [kind] has no list kind on the phones yet ([captionWaitingKinds]).
bool captionKindWaits(String kind) => captionWaitingKinds.contains(kind);

final _readerFile = RegExp(r'\.[a-z]{3}(\.easy)?\.reader\.[a-z0-9]+$', caseSensitive: false);

/// 0.56.0: the kind of a reader file ([file] a path): `reader` or `easy_reader`, else null (rules 1.16's file tag, read
/// here whatever the rules file says).
String? readerKindOf(String? file) {
  if (file == null) return null;
  final m = _readerFile.firstMatch(file.split(RegExp(r'[\/]')).last);
  return m == null ? null : (m[1] != null ? 'easy_reader' : 'reader');
}

/// One subtitle source of a film and what the phones get from it.
class CaptionChoice {
  const CaptionChoice({
    required this.source,
    this.stream,
    this.file,
    this.lang,
    this.kind = 'full',
    this.label = '',
    this.on = true,
    this.title,
    this.picture = false,
  });

  /// From the Sound and subtitles dialog's option: on unless forced or a picture.
  factory CaptionChoice.of(SubtitleOption o, TrackRules? rules) {
    final lang = captionLang(o.language, rules);
    // 0.56.0: a reader file is never a caption list, whatever the recogniser called it
    final kind = (o.source == 'embedded' ? null : readerKindOf(o.path)) ?? o.kind;
    return CaptionChoice(
      source: o.source == 'embedded' ? 'embedded' : 'file',
      stream: o.source == 'embedded' ? o.stream : null,
      file: o.source == 'embedded' ? null : o.path,
      lang: lang,
      kind: kind,
      label: captionLabel(lang, kind, rules, dub: o.source != 'embedded' && (o.path ?? '').toLowerCase().endsWith('.dub.srt')),
      on: kind != 'forced' && !captionKindWaits(kind) && !o.picture && lang != null,
      title: o.title,
      picture: o.picture,
    );
  }

  /// `embedded` (a track inside the film) or `file`.
  final String source;

  /// Embedded: its place among the film's subtitle tracks.
  final int? stream;

  /// A file: its path (as the show file has it, or absolute).
  final String? file;

  /// ISO 639-3; null = unknown (the choice cannot go until one is given).
  final String? lang;

  /// full, sdh, forced or (0.51.0, media's rules 1.10) ad: the recogniser's kinds; 0.55.0 (rules 1.15) easy and easy_ad,
  /// which are not sent ([captionWaitingKinds]).
  final String kind;

  /// The name in the phones' caption menu.
  final String label;
  final bool on;
  final String? title;

  /// PGS, VobSub, DVB: not text (media's OCR first).
  final bool picture;

  /// The list's kind: SDH, an AD script (0.51.0), else subtitles (a forced track is the film's own few lines).
  CaptionListKind get listKind => switch (kind) { 'sdh' => CaptionListKind.sdh, 'ad' => CaptionListKind.ad, _ => CaptionListKind.subtitles };

  /// The same source as [o].
  bool sameAs(SubtitleOption o) =>
      source == 'embedded' ? o.source == 'embedded' && o.stream == stream : o.source != 'embedded' && _samePath(file, o.path);

  /// The key of this source for the hub's lists and the log: `embedded:2`, `file:<name>`.
  String get id => source == 'embedded' ? 'embedded:$stream' : 'file:${file?.split(RegExp(r'[\\/]')).last.toLowerCase()}';

  CaptionChoice copyWith({String? lang, String? kind, String? label, bool? on}) => CaptionChoice(
        source: source,
        stream: stream,
        file: file,
        lang: lang ?? this.lang,
        kind: kind ?? this.kind,
        label: label ?? this.label,
        on: on ?? this.on,
        title: title,
        picture: picture,
      );

  Map<String, Object?> toJson() => {
        'source': source,
        if (stream != null) 'stream': stream,
        if (file != null) 'file': file,
        'lang': lang,
        'kind': kind,
        'label': label,
        'on': on,
        if (title != null) 'title': title,
        if (picture) 'picture': true,
      };

  static CaptionChoice? fromJson(Object? v) {
    if (v is! Map) return null;
    final s = v['source'];
    if (s != 'embedded' && s != 'file') return null;
    return CaptionChoice(
      source: s as String,
      stream: v['stream'] is int ? v['stream'] as int : null,
      file: v['file'] is String ? v['file'] as String : null,
      lang: v['lang'] is String && RegExp(r'^[a-z]{3}$').hasMatch(v['lang'] as String) ? v['lang'] as String : null,
      // 0.55.0: the easy kinds kept; 0.56.0: a reader file is a reader whatever an older file says (never sent)
      kind: readerKindOf(v['file'] is String ? v['file'] as String : null) ??
          (const {'full', 'sdh', 'forced', 'ad', 'easy', 'easy_ad', 'reader', 'easy_reader'}.contains(v['kind']) ? v['kind'] as String : 'full'),
      label: v['label'] is String ? v['label'] as String : '',
      on: v['on'] != false,
      title: v['title'] is String ? v['title'] as String : null,
      picture: v['picture'] == true,
    );
  }

  @override
  bool operator ==(Object other) => other is CaptionChoice && jsonEncode(other.toJson()) == jsonEncode(toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

bool _samePath(String? a, String? b) {
  if (a == null || b == null) return false;
  String n(String p) => p.replaceAll('/', r'\').toLowerCase();
  return n(a) == n(b) || n(a).split(r'\').last == n(b).split(r'\').last && !a.contains(RegExp(r'[\\/]'));
}

/// The item's `captions` record: the choices once the operator confirmed them (absent: the defaults).
class CaptionsRecord {
  const CaptionsRecord({required this.choices});

  final List<CaptionChoice> choices;

  static CaptionsRecord? of(ShowItem item) => fromJson(item.extra[captionsKey]);

  static CaptionsRecord? fromJson(Object? v) {
    if (v is! Map || v['choices'] is! List) return null;
    return CaptionsRecord(choices: [for (final c in v['choices'] as List) ?CaptionChoice.fromJson(c)]);
  }

  Map<String, Object?> toJson() => {'choices': [for (final c in choices) c.toJson()]};
}

/// [code] (any form the rules know: `el`, `gre`, `ell`) as ISO 639-3, or null.
String? captionLang(String? code, TrackRules? rules) {
  if (code == null || code.isEmpty || code == 'und') return null;
  final t = rules?.langEntry(code.toLowerCase())?.t ?? code.toLowerCase();
  return RegExp(r'^[a-z]{3}$').hasMatch(t) ? t : null;
}

/// The menu name: the language in itself ("Ελληνικά", "English"), " SDH" or " (forced)" after it.
///
/// 0.51.0 (P17, rules 1.11): [dub] = our `.dub.srt`, the dubbed version's own lines: a session of its own, named
/// "Ελληνικά (dub)" so the phones tell it from the subtitles.
String captionLabel(String? lang, String kind, TrackRules? rules, {bool dub = false}) {
  final e = rules?.langEntry(lang);
  final base = '${e?.endonym ?? e?.en ?? (lang ?? '?')}${dub ? ' (dub)' : ''}';
  final s = switch (kind) {
    'sdh' => '$base SDH',
    'forced' => '$base (forced)',
    'ad' => '$base AD',
    'easy' => '$base (Easy)',
    'easy_ad' => '$base (Easy, AD)',
    'reader' => '$base (reader)',
    'easy_reader' => '$base (Easy, reader)',
    _ => base,
  };
  return utf8Cut(captionClean(s), captionLabelMax);
}

/// A film's choices: the record's for the sources it knows, then the film's other subtitles (on by default
/// only while nothing was chosen), the recogniser's proposed subtitle and the hall's language first.
List<CaptionChoice> captionChoicesFor(List<SubtitleOption> options, CaptionsRecord? record, TrackRules? rules,
    {SubtitleOption? proposed, String? hall}) {
  int rank(SubtitleOption o) {
    if (proposed != null && o.id == proposed.id) return 0;
    if (hall != null && captionLang(o.language, rules) == captionLang(hall, rules)) return 1;
    return 2;
  }

  final sorted = [...options]..sort((a, b) => rank(a).compareTo(rank(b)));
  final out = <CaptionChoice>[];
  for (final o in sorted) {
    final kept = record?.choices.where((c) => c.sameAs(o)).firstOrNull;
    if (kept != null) {
      out.add(kept);
    } else {
      final d = CaptionChoice.of(o, rules);
      out.add(record == null ? d : d.copyWith(on: false));
    }
  }
  return out;
}

/// One choice made into a cue list.
class PreparedCaption {
  const PreparedCaption({required this.choice, this.list, this.bytes, this.hash = 0, this.warnings = const [], this.notes, this.error});

  final CaptionChoice choice;
  final CaptionList? list;
  final Uint8List? bytes;
  final int hash;
  final List<CaptionWarning> warnings;
  final CaptionNotes? notes;

  /// Why it cannot go: `language`, `picture`, `unreadable`, `format`, `empty`, `too_big`, `kind` (0.55.0: an easy text,
  /// [captionWaitingKinds]); null = ready.
  final String? error;

  bool get ready => error == null && bytes != null;
  String get hashHex => captionHashHex(hash);
}

/// Reads [c]'s text (a file, or the film's track through [readEmbedded]) and makes its cue list for film
/// number [film].
///
/// 0.51.0 (P17, rules 1.11): [speakersOf] gives a file's speakers by cue start (ms) from our transcript or dubbing
/// sheet ([Recogniser.ownerCueSpeakers]): a cue that names none takes its speaker (every cue's speaker field).
Future<PreparedCaption> prepareCaption(CaptionChoice c,
    {required int film,
    required String filmPath,
    String Function(String)? resolve,
    SubtitleTextReader? readEmbedded,
    CaptionNorms norms = const CaptionNorms(),
    Map<int, String> Function(String file, String text)? speakersOf}) async {
  if (c.picture) return PreparedCaption(choice: c, error: 'picture');
  if (captionKindWaits(c.kind)) return PreparedCaption(choice: c, error: 'kind');
  if (c.lang == null) return PreparedCaption(choice: c, error: 'language');
  String? text;
  var name = '';
  if (c.source == 'embedded') {
    text = readEmbedded == null || c.stream == null ? null : await readEmbedded(filmPath, c.stream!);
    name = '.srt';
  } else {
    final p = resolve == null ? c.file! : resolve(c.file!);
    name = p;
    try {
      final b = await File(p).readAsBytes();
      text = utf8.decode(b, allowMalformed: true);
    } on FileSystemException {
      text = null;
    }
  }
  if (text == null) return PreparedCaption(choice: c, error: 'unreadable');
  final fmt = captionFormatOf(name, text);
  if (fmt == null) return PreparedCaption(choice: c, error: 'format');
  final notes = CaptionNotes();
  var cues = captionCues(readCaptionText(text, fmt), notes: notes);
  // 0.51.0 (P17; multicast.md "Audio description as text"): an AD script's cue is one description, timed when spoken
  if (c.listKind == CaptionListKind.ad) cues = [for (final q in cues) q.kind == CueKind.dialogue ? q.copyWith(kind: CueKind.description) : q];
  final named = c.source == 'file' && speakersOf != null && c.listKind != CaptionListKind.ad ? speakersOf(name, text) : const <int, String>{};
  if (named.isNotEmpty) {
    cues = [
      for (final q in cues)
        q.speaker.isEmpty && named[q.startMs] != null ? q.copyWith(speaker: utf8Cut(captionClean(named[q.startMs]!), captionSpeakerMax)) : q,
    ];
  }
  if (cues.isEmpty) return PreparedCaption(choice: c, notes: notes, error: 'empty');
  final list = CaptionList(lang: c.lang!, kind: c.listKind, film: film, cues: cues);
  final Uint8List bytes;
  try {
    bytes = list.encode();
  } on ArgumentError {
    return PreparedCaption(choice: c, list: list, notes: notes, warnings: captionWarnings(cues, norms: norms), error: 'too_big');
  }
  return PreparedCaption(
    choice: c,
    list: list,
    bytes: bytes,
    hash: captionListHash(bytes),
    warnings: captionWarnings(cues, norms: norms),
    notes: notes,
  );
}
