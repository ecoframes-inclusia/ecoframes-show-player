// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Captions on phones (0.36.0, P12c; ADR-0026 point 1, docs/multicast.md "The cue list"): one language and
/// kind of one film as the binary cue list `ACU` the hub stores and sends in pieces, its checks with the hub's
/// error names and byte offsets (hub_api_cc_list_info(), np_caption_list_check()), its hash (SipHash-2-4 with a
/// zero key, 0 written as 1), the film's number, and a JSON form for the player's own preview.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../laptop/laptop_proto.dart' show siphash24;

/// NP_CAPTION_LIST_MAX: a cue list's bytes at most.
const captionListMax = 204800;
const captionListHdr = 16;
const captionCueHdr = 12;
const captionLineMax = 200;
const captionSpeakerMax = 32;

/// The menu name on the phones (np_title_ok()).
const captionLabelMax = 64;

/// NP_CAPTION_PIECE_DATA: the carousel's piece.
const captionPieceData = 992;

/// NP_CAPTION_MAX_SESSIONS.
const captionSessions = 8;

/// HUB_API_CC_CHUNK_MAX: an upload chunk before base64url.
const captionChunkMax = 8192;
const captionShowMsMax = 600000;
const captionRateOne = 65536;
const captionRateMax = 524288;
const captionUsbPosMax = 999999999999;

/// What a list holds (the header's kind).
enum CaptionListKind {
  /// The dialogue, translated or not.
  subtitles(1),

  /// For the deaf and hard of hearing: with sounds, music and speakers.
  sdh(2),

  /// 0.51.0 (P17; multicast.md "Audio description as text", 2026-10-29): the film's audio description as text (one
  /// cue = one description, kind [CueKind.description]; a deaf-blind full text may mix dialogue, sound and music cues).
  /// Only to a hub whose `info.captions.kinds` has `ad`.
  ad(4);

  const CaptionListKind(this.code);
  final int code;

  static CaptionListKind? ofCode(int c) => values.where((k) => k.code == c).firstOrNull;
  static CaptionListKind? ofName(Object? n) => values.where((k) => k.name == n).firstOrNull;
}

/// A cue's kind.
enum CueKind {
  dialogue,

  /// A sound description: "[door slams]".
  sound,

  /// "♪ ...".
  music,

  /// 0.51.0 (P17): an audio description (code 3), only in an [CaptionListKind.ad] list.
  description;

  static CueKind ofName(Object? n) => values.where((k) => k.name == n).firstOrNull ?? dialogue;
}

/// One cue: film time in ms (the film's media time, as the player's position counts it).
class PhoneCue {
  const PhoneCue({required this.startMs, required this.endMs, required this.line1, this.line2 = '', this.speaker = '', this.kind = CueKind.dialogue});

  final int startMs;
  final int endMs;
  final String line1;

  /// '' = one line.
  final String line2;

  /// '' = none.
  final String speaker;
  final CueKind kind;

  PhoneCue copyWith({int? startMs, int? endMs, String? line1, String? line2, String? speaker, CueKind? kind}) => PhoneCue(
        startMs: startMs ?? this.startMs,
        endMs: endMs ?? this.endMs,
        line1: line1 ?? this.line1,
        line2: line2 ?? this.line2,
        speaker: speaker ?? this.speaker,
        kind: kind ?? this.kind,
      );

  /// The text as the phone shows it (two lines at most).
  String get text => line2.isEmpty ? line1 : '$line1\n$line2';

  Map<String, Object?> toJson() => {
        'start_ms': startMs,
        'end_ms': endMs,
        if (kind != CueKind.dialogue) 'kind': kind.name,
        if (speaker.isNotEmpty) 'speaker': speaker,
        'line1': line1,
        if (line2.isNotEmpty) 'line2': line2,
      };

  static PhoneCue fromJson(Map<String, Object?> j) => PhoneCue(
        startMs: (j['start_ms'] as num?)?.toInt() ?? 0,
        endMs: (j['end_ms'] as num?)?.toInt() ?? 0,
        line1: '${j['line1'] ?? ''}',
        line2: '${j['line2'] ?? ''}',
        speaker: '${j['speaker'] ?? ''}',
        kind: CueKind.ofName(j['kind']),
      );

  @override
  bool operator ==(Object other) =>
      other is PhoneCue &&
      other.startMs == startMs &&
      other.endMs == endMs &&
      other.line1 == line1 &&
      other.line2 == line2 &&
      other.speaker == speaker &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(startMs, endMs, line1, line2, speaker, kind);

  @override
  String toString() => 'PhoneCue($startMs-$endMs ${kind.name} "$text")';
}

/// One language and kind of one film's captions.
class CaptionList {
  const CaptionList({required this.lang, required this.kind, required this.film, required this.cues});

  /// ISO 639-3, three lowercase letters.
  final String lang;
  final CaptionListKind kind;

  /// The film's number ([captionFilmNumber]), not 0.
  final int film;
  final List<PhoneCue> cues;

  /// The `ACU` bytes. Throws [ArgumentError] for a list the hub would refuse (see [checkCaptionList]).
  Uint8List encode() {
    if (!RegExp(r'^[a-z]{3}$').hasMatch(lang)) throw ArgumentError('lang: $lang');
    if (film <= 0 || film > 0xFFFFFFFF) throw ArgumentError('film: $film');
    final b = BytesBuilder(copy: false);
    final h = ByteData(captionListHdr);
    h
      ..setUint8(0, 0x41)
      ..setUint8(1, 0x43)
      ..setUint8(2, 0x55)
      ..setUint8(3, 1);
    for (var i = 0; i < 3; i++) {
      h.setUint8(4 + i, lang.codeUnitAt(i));
    }
    h
      ..setUint8(7, kind.code)
      ..setUint32(8, film)
      ..setUint32(12, cues.length);
    b.add(h.buffer.asUint8List());
    for (final c in cues) {
      final sp = utf8.encode(c.speaker), l1 = utf8.encode(c.line1), l2 = utf8.encode(c.line2);
      final ch = ByteData(captionCueHdr)
        ..setUint32(0, c.startMs)
        ..setUint32(4, c.endMs)
        ..setUint8(8, c.kind.index)
        ..setUint8(9, sp.length.clamp(0, 255))
        ..setUint8(10, l1.length.clamp(0, 255))
        ..setUint8(11, l2.length.clamp(0, 255));
      b
        ..add(ch.buffer.asUint8List())
        ..add(sp)
        ..add(l1)
        ..add(l2);
    }
    final out = b.takeBytes();
    final chk = checkCaptionList(out);
    if (!chk.ok) throw ArgumentError('caption list: ${chk.error} at byte ${chk.offset}');
    return out;
  }

  /// Reads `ACU` bytes; throws [FormatException] for bytes that break the rules.
  static CaptionList decode(Uint8List bytes) {
    final chk = checkCaptionList(bytes);
    if (!chk.ok) throw FormatException('caption list: ${chk.error}', bytes, chk.offset);
    final bd = ByteData.sublistView(bytes);
    final cues = <PhoneCue>[];
    var off = captionListHdr;
    for (var i = 0; i < chk.cues; i++) {
      final sp = bd.getUint8(off + 9), l1 = bd.getUint8(off + 10), l2 = bd.getUint8(off + 11);
      final t = off + captionCueHdr;
      String s(int a, int n) => utf8.decode(bytes.sublist(a, a + n));
      cues.add(PhoneCue(
        startMs: bd.getUint32(off),
        endMs: bd.getUint32(off + 4),
        kind: CueKind.values[bd.getUint8(off + 8)],
        speaker: s(t, sp),
        line1: s(t + sp, l1),
        line2: s(t + sp + l1, l2),
      ));
      off = t + sp + l1 + l2;
    }
    return CaptionList(lang: chk.lang!, kind: CaptionListKind.ofCode(chk.kind)!, film: chk.film, cues: cues);
  }

  Map<String, Object?> toJson() => {'lang': lang, 'kind': kind.name, 'film': film, 'cues': [for (final c in cues) c.toJson()]};

  static CaptionList fromJson(Map<String, Object?> j) => CaptionList(
        lang: '${j['lang']}',
        kind: CaptionListKind.ofName(j['kind']) ?? CaptionListKind.subtitles,
        film: (j['film'] as num?)?.toInt() ?? 0,
        cues: [for (final c in (j['cues'] as List? ?? const [])) PhoneCue.fromJson((c as Map).cast<String, Object?>())],
      );
}

/// What [checkCaptionList] found: the header's fields, or the hub's error name and its byte offset.
class CaptionListCheck {
  const CaptionListCheck.ok({required this.kind, required this.lang, required this.film, required this.cues, required this.firstMs, required this.lastMs})
      : error = null,
        offset = 0;
  const CaptionListCheck.bad(this.error, this.offset)
      : kind = 0,
        lang = null,
        film = 0,
        cues = 0,
        firstMs = 0,
        lastMs = 0;

  /// `size`, `header`, `truncated`, `times`, `order`, `kind`, `text`, `trailing`; null = good.
  final String? error;
  final int offset;
  final int kind;
  final String? lang;
  final int film;
  final int cues;
  final int firstMs;
  final int lastMs;

  bool get ok => error == null;
}

/// The hub's checks of a list (np_caption_list_check(), hub_api_cc_list_info()), in the same order, with net_proto's
/// error names and byte offsets (its `captions` vectors).
CaptionListCheck checkCaptionList(Uint8List data) {
  final n = data.length;
  if (n < captionListHdr || n > captionListMax) return const CaptionListCheck.bad('size', 0);
  if (data[0] != 0x41 || data[1] != 0x43 || data[2] != 0x55 || data[3] != 1) return const CaptionListCheck.bad('header', 0);
  for (var i = 4; i < 7; i++) {
    if (data[i] < 0x61 || data[i] > 0x7A) return const CaptionListCheck.bad('header', 4);
  }
  final bd = ByteData.sublistView(data);
  final kind = data[7], film = bd.getUint32(8), count = bd.getUint32(12);
  if ((kind != 1 && kind != 2 && kind != 4) || film == 0) return CaptionListCheck.bad('header', film == 0 ? 8 : 7);
  var off = captionListHdr, lastStart = 0, first = 0, last = 0;
  for (var c = 0; c < count; c++) {
    if (off + captionCueHdr > n) return CaptionListCheck.bad('truncated', off);
    final start = bd.getUint32(off), end = bd.getUint32(off + 4);
    final k = data[off + 8], sp = data[off + 9], l1 = data[off + 10], l2 = data[off + 11];
    if (end <= start) return CaptionListCheck.bad('times', off);
    if (c > 0 && start < lastStart) return CaptionListCheck.bad('order', off);
    // (every error of a cue at the cue's first byte, as net_proto's vectors: api_sim's port names the field's)
    if (k > 2 && !(k == 3 && kind == 4)) return CaptionListCheck.bad('kind', off);
    if (sp > captionSpeakerMax || l1 == 0 || l1 > captionLineMax || l2 > captionLineMax) return CaptionListCheck.bad('text', off);
    if (off + captionCueHdr + sp + l1 + l2 > n) return CaptionListCheck.bad('truncated', off);
    final t = off + captionCueHdr;
    if (!captionTextOk(data.sublist(t, t + sp)) ||
        !captionTextOk(data.sublist(t + sp, t + sp + l1)) ||
        !captionTextOk(data.sublist(t + sp + l1, t + sp + l1 + l2))) {
      return CaptionListCheck.bad('text', off);
    }
    if (c == 0) first = start;
    if (end > last) last = end;
    lastStart = start;
    off += captionCueHdr + sp + l1 + l2;
  }
  if (off != n) return CaptionListCheck.bad('trailing', off);
  return CaptionListCheck.ok(kind: kind, lang: String.fromCharCodes(data.sublist(4, 7)), film: film, cues: count, firstMs: first, lastMs: last);
}

bool _control(int r) => r < 0x20 || (r >= 0x7F && r <= 0x9F) || r == 0x2028 || r == 0x2029 || (r >= 0xD800 && r <= 0xDFFF);

/// hub_api's text_ok(): well-formed UTF-8 without control characters (U+0000-001F, 007F-009F, 2028, 2029).
bool captionTextOk(List<int> bytes) {
  final String s;
  try {
    s = const Utf8Decoder(allowMalformed: false).convert(bytes);
  } on FormatException {
    return false;
  }
  return !s.runes.any(_control);
}

/// [s] as cue text: control characters, line and paragraph separators become spaces (a lone surrogate
/// U+FFFD), runs of spaces one, trimmed.
String captionClean(String s) {
  final out = StringBuffer();
  for (final r in s.runes) {
    out.writeCharCode(_control(r) ? (r >= 0xD800 && r <= 0xDFFF ? 0xFFFD : 0x20) : r);
  }
  return out.toString().replaceAll(RegExp(r' {2,}'), ' ').trim();
}

/// np_caption_list_hash(): SipHash-2-4 with 16 zero bytes as the key, 0 written as 1.
int captionListHash(List<int> list) {
  final h = siphash24(List<int>.filled(16, 0), list);
  return h == 0 ? 1 : h;
}

/// The hash as the control API writes it: 16 lowercase hex digits.
String captionHashHex(int h) =>
    ((h >> 32) & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0') + (h & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');

/// The carousel's pieces of a list of [bytes] bytes.
int captionPieces(int bytes) => (bytes + captionPieceData - 1) ~/ captionPieceData;

/// RFC 4648 section 5 without padding (the upload's `data`).
String base64UrlNoPad(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

/// The film's number in the cue lists and the position reports: FNV-1a (32 bits) of [key] (the film's path,
/// lower case), never 0. The same film file has the same number in every show and every session, so a phone
/// keeps a list it has when the player uploads it again.
int captionFilmNumber(String key) {
  var h = 0x811C9DC5;
  for (final b in utf8.encode(key)) {
    h ^= b;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  return h == 0 ? 1 : h;
}
