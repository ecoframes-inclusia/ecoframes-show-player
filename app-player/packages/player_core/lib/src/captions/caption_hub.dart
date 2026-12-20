// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The hub's side of captions on phones (0.36.0, P12c; docs/control-api.md "Captions on phones", ADR-0026):
/// `info.captions` and `status.captions` as read, the upload in chunks of 8192 bytes (base64url, in order, a
/// resume from the offset the hub names), `caption_delete`, `caption_live`, and the plan of which list goes
/// into which caption session between films ([planCaptionSync]: the lists of the film that plays never change
/// while it plays; the next film's lists go into sessions it does not use).
library;

import 'dart:typed_data';

import '../kit/kit_client.dart';
import '../tracks/track_names.dart' show utf8Cut;
import 'caption_list.dart';

/// `info.captions`: whether and how the hub takes captions.
class HubCaptionsInfo {
  const HubCaptionsInfo(
      {this.accepts = false, this.sessions = captionSessions, this.listMax = captionListMax, this.chunkMax = captionChunkMax, this.onAir = false, this.kinds});

  final bool accepts;
  final int sessions;
  final int listMax;
  final int chunkMax;

  /// The phone streams send caption sessions (false: stored, shown in the status, on no phone).
  final bool onAir;

  /// 0.51.0 (P17): `info.captions.kinds`, the list kinds the hub takes (null: absent, an older hub = subtitles and sdh).
  final List<String>? kinds;

  /// The hub takes lists of [k] (an AD script only where `kinds` has `ad`).
  bool takes(CaptionListKind k) => (kinds ?? const ['subtitles', 'sdh']).contains(k.name);

  static HubCaptionsInfo? fromJson(Object? m) => m is Map
      ? HubCaptionsInfo(
          accepts: m['accepts'] == true,
          sessions: _i(m['sessions'], captionSessions),
          listMax: _i(m['list_max'], captionListMax),
          chunkMax: _i(m['chunk_max'], captionChunkMax).clamp(1, captionChunkMax),
          onAir: m['on_air'] == true,
          kinds: m['kinds'] is List ? [for (final k in m['kinds'] as List) '$k'] : null,
        )
      : null;
}

int _i(Object? v, [int d = 0]) => v is num ? v.toInt() : d;

/// One stored list (or live session) of `status.captions.sessions`.
class HubCaptionSession {
  const HubCaptionSession({
    required this.session,
    this.kind = 'subtitles',
    this.lang = '',
    this.label = '',
    this.film = 0,
    this.hash = '',
    this.bytes = 0,
    this.cues = 0,
    this.pieces = 0,
    this.air = 'waiting',
    this.plays = false,
  });

  final int session;

  /// subtitles, sdh, live
  final String kind;
  final String lang;
  final String label;
  final int film;

  /// 16 hex digits (zeros for live).
  final String hash;
  final int bytes;
  final int cues;
  final int pieces;

  /// waiting, on_air
  final String air;

  /// Its film is the timeline's film.
  final bool plays;

  static HubCaptionSession? fromJson(Object? m) => m is Map && m['session'] is num
      ? HubCaptionSession(
          session: _i(m['session']),
          kind: '${m['kind'] ?? 'subtitles'}',
          lang: '${m['lang'] ?? ''}',
          label: '${m['label'] ?? ''}',
          film: _i(m['film']),
          hash: '${m['hash'] ?? ''}',
          bytes: _i(m['bytes']),
          cues: _i(m['cues']),
          pieces: _i(m['pieces']),
          air: '${m['air'] ?? 'waiting'}',
          plays: m['plays'] == true,
        )
      : null;
}

/// `status.captions.timeline`.
class HubCaptionTimeline {
  const HubCaptionTimeline({this.film = 0, this.state = 'stopped', this.positionMs = 0, this.rate = captionRateOne, this.approx = true, this.stale = false});

  final int film;

  /// stopped, playing, paused
  final String state;
  final int positionMs;
  final int rate;

  /// Placed by its arrival (no epoch, or one the hub cannot place).
  final bool approx;
  final bool stale;

  static HubCaptionTimeline? fromJson(Object? m) => m is Map
      ? HubCaptionTimeline(
          film: _i(m['film']),
          state: '${m['state'] ?? 'stopped'}',
          positionMs: _i(m['position_ms']),
          rate: _i(m['rate'], captionRateOne),
          approx: m['approx'] != false,
          stale: m['stale'] == true,
        )
      : null;
}

/// `status.captions`.
class HubCaptions {
  const HubCaptions({this.onAir = false, this.storedBytes = 0, this.sessions = const [], this.uploadSession, this.uploadReceived = 0, this.uploadSize = 0, this.timeline});

  final bool onAir;
  final int storedBytes;
  final List<HubCaptionSession> sessions;

  /// The unfinished upload (null: none).
  final int? uploadSession;
  final int uploadReceived;
  final int uploadSize;
  final HubCaptionTimeline? timeline;

  HubCaptionSession? session(int n) => sessions.where((s) => s.session == n).firstOrNull;

  static HubCaptions? fromJson(Object? m) {
    if (m is! Map) return null;
    final up = m['upload'];
    final ss = m['sessions'];
    return HubCaptions(
      onAir: m['on_air'] == true,
      storedBytes: _i(m['stored_bytes']),
      sessions: [if (ss is List) for (final s in ss) ?HubCaptionSession.fromJson(s)],
      uploadSession: up is Map ? _i(up['session']) : null,
      uploadReceived: up is Map ? _i(up['received']) : 0,
      uploadSize: up is Map ? _i(up['size']) : 0,
      timeline: HubCaptionTimeline.fromJson(m['timeline']),
    );
  }
}

// ---- the upload ------------------------------------------------------------------------------------

/// How an upload ended.
class CaptionUploadResult {
  const CaptionUploadResult({required this.ok, this.code, this.message, this.cues = 0, this.pieces = 0, this.chunks = 0, this.resumed = 0});

  final bool ok;

  /// The hub's error (FILM_PLAYING, INVALID, NOT_FOUND, BAD_ARG, PIN_REQUIRED, ...), or `no answer`.
  final String? code;
  final String? message;
  final int cues;
  final int pieces;

  /// Chunks sent; resumes from the offset the hub named.
  final int chunks;
  final int resumed;

  /// The hub has no captions (an older firmware): nothing to retry.
  bool get unsupported => code == 'NOT_FOUND' || code == 'NOT_SUPPORTED';

  /// Refused by the rule (a film plays): again between films.
  bool get filmPlaying => code == 'FILM_PLAYING';
}

/// Uploads [list] (its `ACU` bytes) into [session] with [label] through [client], chunk by chunk; a lost
/// answer's chunk is sent again (the hub takes the same chunk twice), and a `BAD_ARG` on `offset` resumes from
/// the offset the hub waits for. [pin]: the PIN of this session, when the hub needs one.
Future<CaptionUploadResult> uploadCaptionList(KitClient client, Uint8List list,
    {required int session, required String label, String? pin, int chunkMax = captionChunkMax, int retries = 3}) async {
  final hash = captionHashHex(captionListHash(list));
  final size = list.length;
  var off = 0, chunks = 0, resumed = 0, tries = 0;
  while (off < size) {
    final end = (off + chunkMax).clamp(0, size);
    final KitAnswer a;
    try {
      a = await client.action(
          'caption_upload',
          {
            'session': '$session',
            'label': label,
            'size': '$size',
            'hash': hash,
            'offset': '$off',
            'data': base64UrlNoPad(Uint8List.sublistView(list, off, end)),
          },
          pin: pin,
          retryBusy: true);
    } on KitException catch (e) {
      if (++tries > retries) return CaptionUploadResult(ok: false, code: 'no answer', message: e.reason, chunks: chunks, resumed: resumed);
      continue; // the same chunk again
    }
    chunks++;
    if (!a.ok) {
      final field = a.body['field'];
      final m = RegExp(r'offset: (\d+)').firstMatch(a.message);
      if (a.error == 'BAD_ARG' && field == 'offset' && m != null && resumed < 3) {
        // the hub waits for another chunk (its answer was lost, or another upload began): from there
        off = int.parse(m.group(1)!);
        resumed++;
        continue;
      }
      return CaptionUploadResult(ok: false, code: a.error, message: a.message, chunks: chunks, resumed: resumed);
    }
    tries = 0;
    if (a.body['complete'] == true) {
      return CaptionUploadResult(ok: true, cues: _i(a.body['cues']), pieces: _i(a.body['pieces']), chunks: chunks, resumed: resumed);
    }
    off = end;
  }
  return CaptionUploadResult(ok: false, code: 'INCOMPLETE', message: 'the hub did not complete the list', chunks: chunks, resumed: resumed);
}

/// `caption_delete` of [session] (0 = all).
Future<KitAnswer> deleteCaptionSession(KitClient client, int session, {String? pin}) =>
    client.action('caption_delete', {'session': session == 0 ? 'all' : '$session'}, pin: pin);

/// One live cue (an introduction, a Q&A, the operator's message).
class LiveCaption {
  const LiveCaption({required this.session, this.line1 = '', this.line2 = '', this.speaker = '', this.kind = CueKind.dialogue, this.showMs = 0, this.lang, this.label, this.clear = false});

  final int session;
  final String line1;
  final String line2;
  final String speaker;
  final CueKind kind;

  /// 0 = until the next live cue or a clear.
  final int showMs;

  /// For a session without a list (it becomes a live session).
  final String? lang;
  final String? label;
  final bool clear;

  Map<String, String> get fields => {
        'session': '$session',
        'lang': ?lang,
        if (label != null && label!.isNotEmpty) 'label': utf8Cut(captionClean(label!), captionLabelMax),
        if (clear)
          'clear': '1'
        else ...{
          'line1': utf8Cut(captionClean(line1), captionLineMax),
          if (line2.trim().isNotEmpty) 'line2': utf8Cut(captionClean(line2), captionLineMax),
          if (speaker.trim().isNotEmpty) 'speaker': utf8Cut(captionClean(speaker), captionSpeakerMax),
          if (kind != CueKind.dialogue) 'kind': kind.name,
          if (showMs > 0) 'show_ms': '${showMs.clamp(1, captionShowMsMax)}',
        },
      };
}

/// Sends [cue]; the answer's `id` is the live cue's number.
Future<KitAnswer> sendLiveCaption(KitClient client, LiveCaption cue, {String? pin}) => client.action('caption_live', cue.fields, pin: pin, retryBusy: true);

// ---- which list into which session ------------------------------------------------------------------

/// A list the player wants on the hub.
class WantedCaption {
  const WantedCaption({required this.film, required this.lang, required this.kind, required this.hash, required this.label, required this.key});

  final int film;
  final String lang;
  final CaptionListKind kind;

  /// 16 hex digits.
  final String hash;
  final String label;

  /// The caller's key (the item and the choice), to find the bytes.
  final String key;
}

/// One step of the plan.
class CaptionOp {
  const CaptionOp.upload(this.session, this.wanted) : delete = false;
  const CaptionOp.delete(this.session)
      : delete = true,
        wanted = null;

  final int session;
  final bool delete;
  final WantedCaption? wanted;

  @override
  String toString() => delete ? 'delete $session' : 'upload $session ${wanted!.key}';
}

/// The plan between the hub's [stored] lists and the lists [wanted] now (the current film's first, then the
/// next film's), with [playingFilm] the film that plays now or starts within 10 s (0 = none: anything may
/// change). A list already in a session (the same film and hash, and label) stays; a newer list of the same
/// film, language and kind replaces the old one in its session; the others take free sessions (empty first,
/// then lists of films not wanted). Lists of films not wanted are removed (they cost the carousel's airtime).
/// Nothing of the playing film is changed or removed; at most [sessions] lists.
///
/// 0.51.0 (P17): [own] = the films of the player's show (null: every film is the player's, as before): a session
/// with another film's list, or a live session, belongs to another program (op-app, the live Q&A tool, a test
/// client) and is never replaced or removed; the player takes free numbers around it. [keep] = films whose lists
/// stay while they may be replayed (the film that started last): removed only when [removeUnwanted], and taken for
/// room only after every other list. [removeUnwanted] false (between films, the captions kit test's bug): lists not
/// wanted stay (another item armed or selected is no reason to remove them); they still give room when needed.
List<CaptionOp> planCaptionSync(List<HubCaptionSession> stored, List<WantedCaption> wanted,
    {int playingFilm = 0, int sessions = captionSessions, Set<int>? own, Set<int> keep = const {}, bool removeUnwanted = true}) {
  bool mine(HubCaptionSession s) => s.kind != 'live' && (own == null || own.contains(s.film));
  final ops = <CaptionOp>[];
  final byS = {for (final s in stored) s.session: s};
  final kept = <int>{};
  final todo = <WantedCaption>[];
  for (final w in wanted) {
    final s = stored.where((s) => !kept.contains(s.session) && mine(s) && s.film == w.film && s.hash == w.hash && s.label == w.label).firstOrNull;
    if (s != null) {
      kept.add(s.session);
    } else {
      todo.add(w);
    }
  }
  bool locked(HubCaptionSession? s) => s != null && playingFilm != 0 && s.film == playingFilm;
  final wantedFilms = {for (final w in wanted) w.film};
  // another program's sessions are never ours to take
  final taken = <int>{...kept, for (final s in stored) if (!mine(s)) s.session};

  for (final w in todo) {
    if (taken.length >= sessions) break;
    // the playing film's lists cannot come now
    if (playingFilm != 0 && w.film == playingFilm) continue;
    int? pick;
    // its older version (the same film, language and kind)
    for (final s in stored) {
      if (!taken.contains(s.session) && mine(s) && s.film == w.film && s.lang == w.lang && s.kind == w.kind.name && !locked(s)) {
        pick = s.session;
        break;
      }
    }
    pick ??= [for (var n = 1; n <= sessions; n++) n].where((n) => !taken.contains(n) && !byS.containsKey(n)).firstOrNull;
    for (final kept in [false, true]) {
      pick ??= [for (var n = 1; n <= sessions; n++) n]
          .where((n) =>
              !taken.contains(n) && !locked(byS[n]) && mine(byS[n]!) && !wantedFilms.contains(byS[n]!.film) && keep.contains(byS[n]!.film) == kept)
          .firstOrNull;
    }
    if (pick == null) continue;
    taken.add(pick);
    ops.add(CaptionOp.upload(pick, w));
  }
  // lists not wanted (another film, or a language and kind no longer chosen; never the playing film's, never
  // a live session) go
  for (final s in stored) {
    if (taken.contains(s.session) || locked(s) || !mine(s) || !removeUnwanted || keep.contains(s.film)) continue;
    if (!wanted.any((w) => w.film == s.film && w.lang == s.lang && w.kind.name == s.kind)) ops.add(CaptionOp.delete(s.session));
  }
  return ops;
}
