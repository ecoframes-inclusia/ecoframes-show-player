// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// prepare_film's `<master>.tracks.json` (schema `inclusia.film-tracks/1`, tools/media/README.md):
/// what each of the master's four broadcasts carries (the source track's role and language, how it
/// was decided, a proposed name for the show profile) and the master's subtitle tracks in their
/// order. The Show Player reads it when a master is added (P11l): the master's single audio track
/// holds the versions in USB order, so the player only names them. Rules 1.2 (ADR-0019, P11p) adds
/// `usb_layout` (pairs, mono8, mono4), `versions` (up to eight: the first four on Auracast, the rest
/// phone-only), each version's loudness and gain, and `live` (the delivery file's live mapping).
///
/// Rules 1.3 (our small files rule): prepare_film -Auto writes a REMUX by stream copy, not a
/// master: its tracks.json has `master` null and a `remux` object ([isRemux]); the remux is never read
/// as a master (its versions are its own tracks, played by the live mapping). Rules 1.4 (ADR-0022):
/// `naming` (the venue and festival language its names were made with; [naming]).
library;

import 'dart:convert';
import 'dart:io';

import 'track_names.dart';
import 'track_plan.dart';

const filmTracksSchema = 'inclusia.film-tracks/1';

/// One broadcast of a master.
class MasterSlot {
  const MasterSlot({
    required this.slot,
    required this.usb,
    required this.status,
    this.role,
    this.language,
    this.trackLabel,
    this.trackTitle,
    this.confidence,
    this.stemOver,
    this.how,
    this.reasons = const [],
    this.broadcast,
    this.refusal,
    this.n = 0,
    this.auracast = true,
    this.phone,
    this.usbChannel,
    this.priority,
    this.sameAs,
    this.compress = false,
    this.loudness,
    this.gainDb,
    this.gainApplied = false,
    this.channel,
    this.trackStream,
    this.downmix,
  });

  final String slot;
  final List<int> usb;

  /// ok, fallback, proposal, guess, conflict, missing (the recogniser's word when it was made).
  final String status;
  final String? role;
  final String? language;
  final String? trackLabel;
  final String? trackTitle;
  final double? confidence;

  /// `INT` when the AD was a voice-only stem mixed over the original.
  final String? stemOver;

  /// How prepare_film decided: ok, operator, proposal accepted, fallback, filled from INT; null =
  /// not decided (the master was made without this broadcast? it should not happen).
  final String? how;
  final List<String> reasons;
  final BroadcastName? broadcast;
  final String? refusal;

  /// Rules 1.2: its position 1..8 (0 in older files: its place in `slots`), Auracast (1-4) or the
  /// profile's [phone.N], its USB channel, the priority entry that placed it, the version it repeats.
  final int n;
  final bool auracast;
  final int? phone;
  final int? usbChannel;
  final String? priority;
  final int? sameAs;
  final bool compress;

  /// Its loudness and the gain the master applied (rules 1.2).
  final VersionLoudness? loudness;
  final double? gainDb;
  final bool gainApplied;

  /// One channel of a cinema track (7 HI, 8 VI-N), else null.
  final int? channel;

  /// Its source track's audio stream (from 0) in the file the plan was made for.
  final int? trackStream;

  /// The cinema downmix of a 5.1 or 7.1 version (`standard`, `dialogue`; tracks.py's
  /// `versions[].downmix` since media/wavpack-16); null for a stereo or mono source, or an older file.
  final String? downmix;
}

/// A subtitle track of the master, in the master's order.
class MasterSub {
  const MasterSub({required this.masterStream, this.language, this.title, required this.kind, this.flags = const [], this.status, this.label});

  /// Its place among the master's subtitle tracks (0 = the first).
  final int masterStream;
  final String? language;
  final String? title;

  /// full, sdh or forced.
  final String kind;
  final List<String> flags;
  final String? status;

  /// Where it came from (`subtitle 2`, a sidecar's name).
  final String? label;
}

/// A master's tracks.json.
class MasterTracks {
  const MasterTracks({
    required this.path,
    required this.channels,
    required this.slots,
    required this.subs,
    this.rules,
    this.source,
    this.master,
    this.ok = true,
    this.unplaced = const [],
    this.problems = const [],
    this.conflicts = const [],
    this.usbLayout,
    this.versions = const [],
    this.hallLanguage,
    this.live,
    this.filmLufs,
    this.loudnessMeasured = false,
    this.remux,
    this.naming,
  });

  /// Parses [j]; throws [FormatException] when it is not a film-tracks file.
  factory MasterTracks.fromJson(Map<String, Object?> j, {required String path}) {
    if (j['schema'] != filmTracksSchema) throw const FormatException('not a $filmTracksSchema file');
    String? s(Object? v) => v is String && v.isNotEmpty ? v : null;
    List<String> strs(Object? v) => [for (final x in (v is List ? v : const [])) '$x'];
    final naming = j['naming'] is Map ? PlanNaming.fromJson(j['naming']) : null;
    BroadcastName? nameOf(Object? b) {
      if (b is! Map) return null;
      final n = BroadcastName.fromJson(b);
      // 1.4: the name after the venue it was made with, so the show's venue can go in front of it
      final v = naming?.venue;
      if (!n.named14 || n.nameRest != null || v == null || !n.name.startsWith('$v ')) return n;
      return n.copyWith14(nameRest: n.name.substring(v.length + 1));
    }

    MasterSlot slotOf(Map<Object?, Object?> x, int place) {
      final t = x['track'] is Map ? x['track']! as Map : const {};
      final use = x['use'] is Map ? x['use']! as Map : null;
      final usb = [for (final u in (x['usb'] is List ? x['usb']! as List : const [])) if (u is num) u.toInt()];
      return MasterSlot(
        slot: '${x['slot']}',
        usb: usb,
        status: '${x['status'] ?? 'missing'}',
        role: s(t['role']),
        language: s(t['language']),
        trackLabel: s(t['label']),
        trackTitle: s(t['title']),
        confidence: (t['confidence'] as num?)?.toDouble(),
        stemOver: s(x['stem_over']),
        how: use == null ? null : s(use['how']),
        reasons: strs(x['reasons']),
        broadcast: nameOf(x['broadcast']),
        refusal: s(x['refusal']),
        n: (x['n'] as num?)?.toInt() ?? place,
        auracast: x['auracast'] != false,
        phone: (x['phone'] as num?)?.toInt(),
        usbChannel: (x['usb_channel'] as num?)?.toInt() ?? (usb.isEmpty ? null : usb.first),
        priority: s(x['priority']),
        sameAs: (x['same_as'] as num?)?.toInt(),
        compress: x['compress'] == true,
        loudness: x['loudness'] is Map ? VersionLoudness.fromJson(x['loudness']! as Map) : null,
        gainDb: (x['gain_db'] as num?)?.toDouble(),
        gainApplied: x['gain_applied'] == true,
        channel: (t['channel'] as num?)?.toInt(),
        trackStream: (t['stream'] as num?)?.toInt(),
        downmix: s(x['downmix']),
      );
    }

    final slots = <MasterSlot>[];
    for (final x in (j['slots'] is List ? j['slots']! as List : const [])) {
      if (x is Map) slots.add(slotOf(x, slots.length + 1));
    }
    final versions = <MasterSlot>[];
    for (final x in (j['versions'] is List ? j['versions']! as List : const [])) {
      if (x is Map) versions.add(slotOf(x, versions.length + 1));
    }
    final lo = j['loudness'] is Map ? j['loudness']! as Map : const {};
    final subs = <MasterSub>[];
    for (final x in (j['subtitles'] is List ? j['subtitles']! as List : const [])) {
      if (x is! Map || x['master_stream'] is! num) continue; // a dropped track is not in the master
      subs.add(MasterSub(
        masterStream: (x['master_stream']! as num).toInt(),
        language: s(x['language']),
        title: s(x['title']),
        kind: s(x['kind']) ?? 'full',
        flags: strs(x['flags']),
        status: s(x['status']),
        label: s(x['label']),
      ));
    }
    return MasterTracks(
      path: path,
      channels: (j['channels'] as num?)?.toInt() ?? 8,
      slots: slots,
      subs: subs,
      rules: s(j['rules']),
      source: s(j['source']),
      master: s(j['master']),
      ok: j['ok'] != false,
      unplaced: [
        for (final u in (j['unplaced'] is List ? j['unplaced']! as List : const []))
          if (u is Map) '${u['label']} (${u['role']}, ${u['language'] ?? '?'})${u['reason'] is String ? ': ${u['reason']}' : ''}',
      ],
      problems: strs(j['problems']),
      conflicts: strs(j['conflicts']),
      usbLayout: s(j['usb_layout']),
      versions: versions.isNotEmpty ? versions : slots,
      hallLanguage: s(j['hall_language']),
      live: j['live'] is Map ? LiveMapping.fromJson(j['live']! as Map) : null,
      filmLufs: (lo['film_lufs'] as num?)?.toDouble(),
      loudnessMeasured: lo['measured'] == true,
      remux: j['remux'] is Map ? (j['remux']! as Map).cast<String, Object?>() : null,
      naming: naming,
    );
  }

  /// The tracks.json next to [film] (`film_8ch.mkv` -> `film_8ch.tracks.json`); null when there is
  /// none. Throws [FormatException] for a file that is there but not readable as one.
  static MasterTracks? besideFilm(String film) {
    final p = pathFor(film);
    final f = File(p);
    if (!f.existsSync()) return null;
    final Object? j;
    try {
      var text = f.readAsStringSync();
      if (text.startsWith('﻿')) text = text.substring(1);
      j = jsonDecode(text);
    } on FileSystemException catch (e) {
      throw FormatException('${baseNameOf(p)}: ${e.osError?.message ?? e.message}');
    }
    if (j is! Map<String, Object?>) throw FormatException('${baseNameOf(p)}: not a $filmTracksSchema file');
    return MasterTracks.fromJson(j, path: p);
  }

  /// Where [film]'s tracks.json would be.
  static String pathFor(String film) {
    final sep = film.lastIndexOf(RegExp(r'[\\/]'));
    final dot = film.lastIndexOf('.');
    return '${dot > sep ? film.substring(0, dot) : film}.tracks.json';
  }

  static String baseNameOf(String p) => p.split(RegExp(r'[\\/]')).last;

  final String path;

  /// 8 (7.1) or 4 (quad).
  final int channels;
  final List<MasterSlot> slots;
  final List<MasterSub> subs;
  final String? rules;

  /// The film it was made from, and the master it describes, as prepare_film wrote them.
  final String? source;
  final String? master;
  final bool ok;
  final List<String> unplaced;
  final List<String> problems;
  final List<String> conflicts;

  /// Rules 1.2: pairs, mono8 or mono4 as written; null in older files.
  final String? usbLayout;

  /// Every version on the cable in USB order (rules 1.2); [slots] in older files.
  final List<MasterSlot> versions;
  final String? hallLanguage;

  /// The delivery file's live mapping (ADR-0019 point 4), when the plan had one.
  final LiveMapping? live;

  /// The original's loudness (LUFS), when measured.
  final double? filmLufs;
  final bool loudnessMeasured;

  /// The USB layout: as written, else `pairs` for 8 channels and `mono4` for 4 (tools/media/README.md).
  String get layout => usbLayout ?? (channels == 8 ? 'pairs' : 'mono4');

  MasterSlot? slot(String name) => slots.where((s) => s.slot == name).firstOrNull;

  /// Rules 1.3: prepare_film's remux (`remux`: what was copied, what was coded again, the sizes);
  /// null for a master.
  final Map<String, Object?>? remux;

  /// Rules 1.4: the names' venue and festival language; null before 1.4.
  final PlanNaming? naming;

  /// A remux by stream copy (never a master: its versions are its own tracks, played live).
  bool get isRemux => remux != null;

  /// The remux's audio tracks that were coded again (a stem mix, PCM as FLAC), from 0.
  /// The downmix of each 5.1 or 7.1 version, by track as the live plan takes it (input 0: the file
  /// itself; a remux's, or the film a master was made from): what prepare_film used, for the live
  /// mapping to keep (media/wavpack-16).
  Map<(int?, int, int?), String> get downmixByTrack => {
        for (final v in versions)
          if (v.downmix != null && v.trackStream != null && v.how != 'filled from INT' && v.sameAs == null)
            (0, v.trackStream!, v.channel): v.downmix!,
      };

  List<int> get codedAgain => [for (final x in (remux?['coded_again'] as List? ?? const [])) if (x is num) x.toInt()];
}
