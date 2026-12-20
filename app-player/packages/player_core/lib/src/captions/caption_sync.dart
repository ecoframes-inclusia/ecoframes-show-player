// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Brings the hub's caption lists to what the player wants (0.36.0, P12c; ADR-0026 point 1 "Delivery"): reads
/// `status.captions`, plans with [planCaptionSync] (the lists of the film that plays stay; the next film's go
/// into sessions it does not use) and runs the plan one request at a time. A `FILM_PLAYING` answer ends the
/// round (again between films); a hub without captions (`NOT_FOUND`) is said once.
library;

import 'dart:typed_data';

import '../kit/kit_client.dart';
import 'caption_hub.dart';

/// A list ready to go: what it is and its bytes.
class CaptionUploadable {
  const CaptionUploadable(this.wanted, this.bytes);

  final WantedCaption wanted;
  final Uint8List bytes;
}

/// What one round did.
class CaptionSyncReport {
  CaptionSyncReport({this.info, this.before});

  final HubCaptionsInfo? info;

  /// `status.captions` before the round (null: a hub without it).
  final HubCaptions? before;
  final uploaded = <String, int>{};
  final deleted = <int>[];

  /// The caller's key -> the hub's error and message.
  final failed = <String, (String, String)>{};
  bool filmPlaying = false;
  bool unsupported = false;
  String? error;

  /// 0.51.0 (P17, bench-8d's check of 2026-10-29): the hub answered BUSY or did not answer: the round stopped there
  /// (the caller waits about 1, 2, 4 s before the next).
  bool busy = false;

  /// 0.51.0 (P17): the sessions another program uses (a list of a film not in the show, or a live session the player
  /// did not open), by number: never replaced or removed.
  final others = <HubCaptionSession>[];

  /// The session of each wanted list after the round (kept or uploaded).
  final sessions = <String, int>{};

  bool get changed => uploaded.isNotEmpty || deleted.isNotEmpty;

  Map<String, Object?> toJson() => {
        if (uploaded.isNotEmpty) 'uploaded': uploaded,
        if (deleted.isNotEmpty) 'deleted': deleted,
        if (failed.isNotEmpty) 'failed': {for (final e in failed.entries) e.key: '${e.value.$1}: ${e.value.$2}'},
        if (busy) 'busy': true,
        if (others.isNotEmpty) 'others': [for (final s in others) s.session],
        if (filmPlaying) 'film_playing': true,
        if (unsupported) 'unsupported': true,
        'error': ?error,
      };
}

/// One round against the hub at [client] for [lists] (the current film's first, then the next film's), with
/// [playingFilm] the film that plays or starts within 10 s (0 = none). [pin]: this session's PIN.
/// 0.51.0 (P17): [own], [keep] and [removeUnwanted] as [planCaptionSync]; [myLive] = the live sessions this player
/// opened (its own, not another program's). [kinds] = the list kinds the hub takes (`info.captions.kinds`; null = the
/// two of 2026-10-07): a list of another kind (an AD script to an older hub) is left out. One request at a time; a
/// BUSY or no answer ends the round ([CaptionSyncReport.busy]).
Future<CaptionSyncReport> syncCaptions(KitClient client, List<CaptionUploadable> lists,
    {int playingFilm = 0, String? pin, Set<int>? own, Set<int> keep = const {}, bool removeUnwanted = true, Set<int> myLive = const {}}) async {
  Map<String, Object?> status, info;
  try {
    info = await client.info();
    status = await client.status();
  } on KitException catch (e) {
    return CaptionSyncReport()
      ..error = e.reason
      ..busy = true;
  }
  final ci = HubCaptionsInfo.fromJson(info['captions']);
  final hc = HubCaptions.fromJson(status['captions']);
  final r = CaptionSyncReport(info: ci, before: hc);
  if (ci == null || !ci.accepts || hc == null) {
    r.unsupported = true;
    return r;
  }
  if (own != null) {
    r.others.addAll(hc.sessions.where((s) => s.kind == 'live' ? !myLive.contains(s.session) : !own.contains(s.film)));
  }
  final takes = [for (final l in lists) if (ci.takes(l.wanted.kind)) l];
  final byKey = {for (final l in takes) l.wanted.key: l};
  final ops = planCaptionSync(hc.sessions, [for (final l in takes) l.wanted],
      playingFilm: playingFilm, sessions: ci.sessions, own: own, keep: keep, removeUnwanted: removeUnwanted);
  // the lists that stay where they are
  for (final l in takes) {
    final s = hc.sessions.where((s) => s.kind != 'live' && s.film == l.wanted.film && s.hash == l.wanted.hash && s.label == l.wanted.label).firstOrNull;
    if (s != null && !ops.any((o) => o.session == s.session)) r.sessions[l.wanted.key] = s.session;
  }
  // deletions first (they free the carousel), then the uploads in order
  for (final o in [...ops.where((o) => o.delete), ...ops.where((o) => !o.delete)]) {
    if (o.delete) {
      final KitAnswer a;
      try {
        a = await deleteCaptionSession(client, o.session, pin: pin);
      } on KitException catch (e) {
        r.error = e.reason;
        r.busy = true;
        return r;
      }
      if (a.ok) {
        r.deleted.add(o.session);
      } else if (a.error == 'FILM_PLAYING') {
        r.filmPlaying = true;
      } else if (a.error == 'BUSY' || a.error == 'RATE_LIMITED') {
        r.error = a.error;
        r.busy = true;
        return r;
      } else {
        r.failed['session ${o.session}'] = (a.error ?? '?', a.message);
      }
      continue;
    }
    final w = o.wanted!;
    final res = await uploadCaptionList(client, byKey[w.key]!.bytes, session: o.session, label: w.label, pin: pin, chunkMax: ci.chunkMax);
    if (res.ok) {
      r.uploaded[w.key] = o.session;
      r.sessions[w.key] = o.session;
    } else if (res.filmPlaying) {
      r.filmPlaying = true;
      return r;
    } else if (res.unsupported) {
      r.unsupported = true;
      return r;
    } else if (res.code == 'BUSY' || res.code == 'RATE_LIMITED' || res.code == 'no answer') {
      r.failed[w.key] = (res.code!, res.message ?? '');
      r.error = res.code;
      r.busy = true;
      return r;
    } else {
      r.failed[w.key] = (res.code ?? '?', res.message ?? '');
    }
  }
  return r;
}
