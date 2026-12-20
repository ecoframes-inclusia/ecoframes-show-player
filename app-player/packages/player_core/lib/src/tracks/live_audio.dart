// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// A delivery file played without preparing a master (P11p, ADR-0019 point 4; the design notes of the player
/// "Version 0.25.0 (P11p)"): mpv maps the film's own audio tracks to the hub's USB channels while it
/// plays (`--lavfi-complex`, media's live graph: each version resampled to 48 kHz, kept as a stereo
/// pair on the 8-channel card or mixed to mono on the 4-channel one, with media's gains to the film's
/// level), so each of the four Auracast broadcasts carries its own version, as a prepare_film master
/// would.
///
/// The operator chooses the version of each broadcast in Sound and subtitles (any version on any of
/// the four; a broadcast without one carries the original, "no own version"); the choice, the graph
/// and the measured loudness are kept in the item's `film_tracks` (additions: `play`, `live`,
/// `gains`, `loudness`, and per broadcast `channel`, `gain_db`). The engine plays the graph only for a
/// confirmed record of the same film on the same card; else the film plays one track on every
/// broadcast as before, and the operator is told why.
///
/// 0.26.0 (P11q, ADR-0019 point 2): with the show's USB layout `mono8` the film carries up to eight
/// versions, eight mono channels: the operator chooses which (at most four) also go to Auracast
/// (positions 1..4, USB 1..4), the others go to the phones only (positions 5..8, USB 5..8, the
/// profile's `[phone.1..4]`); [livePositions] orders them. Ready for more positions (ADR-0020) where
/// the layouts name them.
library;

import '../msg.dart';
import '../show/show.dart';
import 'film_proposal.dart';
import 'recogniser.dart';
import 'track_plan.dart';
import 'track_rules.dart';

/// How a film's sound reaches Inclusia.
enum SoundWay {
  /// A prepare_film master: its one audio track carries the versions.
  master('master'),

  /// The live mapping: the film's own tracks to the USB channels while it plays.
  live('live'),

  /// One audio track of the film on every broadcast.
  track('track'),

  /// The film has no sound track.
  silent('silent');

  const SoundWay(this.json);

  final String json;

  static SoundWay? of(Object? v) => SoundWay.values.where((w) => w.json == v).firstOrNull;
}

/// What the engine plays for an item's live mapping.
class LiveAudio {
  const LiveAudio(
      {required this.graph, required this.usbLayout, required this.audioChannels, required this.versions, this.gains = false, this.audioFiles = const []});

  /// mpv's `lavfi-complex` (`[aidN]` in, `[ao]` out).
  final String graph;

  /// pairs, mono8 (with phone-only versions on USB 5..8, P11q) or mono4.
  final String usbLayout;

  /// `7.1` or `quad`: the card's layout the graph ends in.
  final String audioChannels;

  /// The versions of the film it carries (filled broadcasts not counted).
  final int versions;

  /// The gains to the film's level are in it.
  final bool gains;

  /// 0.56.0: extra audio files mpv loads with the film (`audio-files`), their tracks numbered after the film's own: the
  /// spoken version of this run ([FilmTracksRecord.played]); never in a show file.
  final List<String> audioFiles;

  Map<String, Object?> toJson() => {
        'lavfi_complex': graph, 'usb_layout': usbLayout, 'audio_channels': audioChannels, 'versions': versions, 'gains': gains, //
        if (audioFiles.isNotEmpty) 'audio_files': audioFiles,
      };

  static LiveAudio? fromJson(Object? j) {
    if (j is! Map) return null;
    final g = j['lavfi_complex'];
    if (g is! String || g.trim().isEmpty) return null;
    return LiveAudio(
      graph: g,
      usbLayout: '${j['usb_layout'] ?? 'pairs'}',
      audioChannels: '${j['audio_channels'] ?? '7.1'}',
      versions: (j['versions'] as num?)?.toInt() ?? 0,
      gains: j['gains'] == true,
      audioFiles: [for (final f in (j['audio_files'] is List ? j['audio_files'] as List : const [])) if (f is String && f.isNotEmpty) f],
    );
  }
}

/// The card's layout name for [channels] (show.ps1: 8 = 7.1, 4 = quad; P11w: 16 = mono16's sixteen
/// places, as the live graph ends: track_plan's [outLayout]).
String cardLayout(int channels) => outLayout(channels);

/// The item's live mapping, or why it plays one track on every broadcast (null [live] and null [why]:
/// it is not meant to play live: a master, never read, or the operator chose one track). [layout]: the
/// show's USB layout now ([usbLayoutOf]); a mapping made for another one would put the versions on
/// channels Inclusia routes otherwise (P11q).
({LiveAudio? live, Msg? why}) liveAudioOf(ShowItem item, {required int cardChannels, int? fileSize, String? layout}) {
  final rec = FilmTracksRecord.played(item);
  if (rec == null || rec.isMaster || rec.play != SoundWay.live) return (live: null, why: null);
  final title = item.displayTitle;
  Msg no(String code, String en, [Map<String, Object?> args = const {}]) =>
      Msg('live.why.$code', '$title plays one track on the first broadcast: $en', {'title': title, ...args});
  // P11u: the player's own plan of the film's sure versions plays without the operator's Confirm
  if (!rec.confirmed && !rec.liveAuto) return (live: null, why: no('unconfirmed', 'its versions are not confirmed (Sound and languages)'));
  if (rec.size != null && fileSize != null && rec.size != fileSize) {
    return (live: null, why: no('changed', 'the film changed since its versions were chosen (Sound and languages)'));
  }
  final live = rec.live;
  if (live == null) return (live: null, why: no('no_graph', 'its record has no live mapping (Sound and languages)'));
  if (live.audioChannels != cardLayout(cardChannels)) {
    return (
      live: null,
      why: no('card', 'its versions were chosen for the ${live.audioChannels} card, the show has the ${cardLayout(cardChannels)} one (Sound and languages)',
          {'was': live.audioChannels, 'card': cardLayout(cardChannels)})
    );
  }
  if (layout != null && live.usbLayout != layout) {
    return (
      live: null,
      why: no('layout', 'its versions were chosen for the ${layoutWords(live.usbLayout)}, the show uses the ${layoutWords(layout)} (Sound and languages)',
          {'was': live.usbLayout, 'layout': layout})
    );
  }
  return (live: live, why: null);
}

/// A USB layout in words (logs, the core's messages).
String layoutWords(String layout) => switch (layout) {
      'mono8' => 'eight mono versions (4 Auracast + 4 phones only)',
      'mono16' => 'sixteen mono versions (4 Auracast + 12 phones only)',
      'hall16' => "the hall's pair on USB 1+2 (the Original in stereo, also Auracast 1) and 15 mono versions (4 Auracast + 11 phones only)",
      'hall16c' => "the hall's pair on USB 1+2 (the Original in stereo) and 14 mono versions from USB 3 (4 Auracast + 10 phones only)",
      'mono4' => 'four mono versions',
      _ => 'four stereo pairs',
    };

/// The versions a USB layout carries: on Auracast and to the phones only (ADR-0019; usbLayouts).
({int auracast, int phones}) layoutPlaces(String layout) {
  final n = usbLayouts[layout]?.$2 ?? 4;
  final a = n < 4 ? n : 4;
  return (auracast: a, phones: n - a);
}

/// The layout has places for phone-only versions (mono8: 4, mono16: 12; ADR-0019, ADR-0025).
bool hasPhonePlaces(String layout) => layoutPlaces(layout).phones > 0;

/// One version the operator chose for the live mapping (P11q): a track of the film, or null = the
/// original again (an Auracast broadcast without a version of its own); [auracast]: it also goes to
/// Auracast (headsets and hearing aids, at most four), else to the phones only (mono8).
typedef LiveChoice = ({RecognisedTrack? track, bool auracast});

/// The plan's positions for [choices] in [layout] (P11q): the Auracast ones in their order on
/// positions 1..4 (one left over carries the original again), then the phone-only ones in their order
/// on 5..8 (a phone-only choice without a track is left out). Throws [ArgumentError] when more go to
/// Auracast or to the phones than the layout carries.
List<RecognisedTrack?> livePositions(List<LiveChoice> choices, {required String layout}) {
  final places = layoutPlaces(layout);
  final aur = [for (final c in choices) if (c.auracast) c.track];
  final phones = [for (final c in choices) if (!c.auracast && c.track != null) c.track];
  if (aur.length > places.auracast) throw ArgumentError('${aur.length} versions on Auracast: at most ${places.auracast}');
  if (phones.length > places.phones) {
    throw ArgumentError(places.phones == 0
        ? 'phone-only versions need the mono8 or mono16 layout'
        : '${phones.length} phone-only versions: at most ${places.phones}');
  }
  return [...aur, for (var i = aur.length; i < places.auracast; i++) null, ...phones];
}

// ---- 0.41.0 (P12h): one track on the first broadcast's channels ------------------------------------------

/// The one-track mapping (0.41.0, P12h; a request of 2026-10-09: our Lab test, a mono track 1 that
/// the 16-channel card's speaker layout put on FC = USB 3 while the plan named broadcast 1): a film that plays one
/// track ([SoundWay.track]) whose channel count is not the card's plays it through this `lavfi-complex`, so the
/// track lands on the **first broadcast's channels** (USB 1 in the mono layouts, USB 1+2 as a pair) and every
/// other channel is digital silence (asleep at the hub, ADR-0028). [aid] = mpv's audio track (1-based),
/// [trackChannels] its channels (mpv's track-list), [layout] the show's USB layout ([usbLayoutOf]). A mono track
/// keeps its level (a pair carries it on both sides); a stereo track becomes mono as media's versions do ((L+R)/2);
/// a 5.1 or 7.1 track gets the standard cinema downmix with its limiter ([downmixPan]); other counts ffmpeg's
/// stereo downmix. One `pan` puts it on its place and leaves the others zero (no endless `anullsrc` source).
///
/// 0.54.0 (P24): in a layout with the hall's pair ([isHallLayout]) the track also plays on USB 1+2 in stereo for the hall
/// (a mono track on both sides); `hall16`: that pair is the first broadcast's; `hall16c`: the first broadcast's mono is
/// on USB 3.
String oneTrackGraph({required int aid, required int trackChannels, required int cardChannels, required String layout}) {
  if (isHallLayout(layout)) return _oneTrackHallGraph(aid: aid, trackChannels: trackChannels, cardChannels: cardChannels, copy: layout == 'hall16c');
  final pair = layout == 'pairs';
  final dm = downmixPan(trackChannels, 'standard');
  final stereo = dm != null ? 'aformat=sample_fmts=fltp,$dm,$downmixLimiter' : 'aformat=sample_fmts=fltp:channel_layouts=stereo';
  final String chain;
  if (trackChannels == 1) {
    chain = pair ? 'aformat=sample_fmts=fltp:channel_layouts=mono,pan=stereo|c0=c0|c1=c0' : 'aformat=sample_fmts=fltp:channel_layouts=mono';
  } else {
    chain = pair ? stereo : '$stereo,pan=mono|c0=0.5*c0+0.5*c1';
  }
  final place = pair ? 'c0=c0|c1=c1' : 'c0=c0';
  return '[aid$aid]$chain,aresample=48000,pan=${cardLayout(cardChannels)}|$place[ao]';
}

String _oneTrackHallGraph({required int aid, required int trackChannels, required int cardChannels, required bool copy}) {
  final dm = downmixPan(trackChannels, 'standard');
  final stereo = trackChannels == 1
      ? 'aformat=sample_fmts=fltp:channel_layouts=mono,pan=stereo|c0=c0|c1=c0'
      : (dm != null ? 'aformat=sample_fmts=fltp,$dm,$downmixLimiter' : 'aformat=sample_fmts=fltp:channel_layouts=stereo');
  // USB 1+2 the pair; the copy layout: its mono mix on USB 3 too ((L+R)/2, as the hub mixes a pair)
  final place = copy ? 'c0=c0|c1=c1|c2=0.5*c0+0.5*c1' : 'c0=c0|c1=c1';
  return '[aid$aid]$stereo,aresample=48000,pan=${cardLayout(cardChannels)}|$place[ao]';
}

/// Whether a film that plays one track goes through [oneTrackGraph]: its track does not have the card's channel
/// count (a track with exactly the card's channels is laid out for it, a test signal or a master without its
/// tracks.json, and plays as it is, bit for bit). Null [trackChannels] (not known): as it is.
bool needsOneTrackGraph({required int? trackChannels, required int cardChannels}) =>
    trackChannels != null && trackChannels > 0 && trackChannels != cardChannels;

/// How [item] plays (the record's word; the engine tells a silent film apart).
SoundWay soundWayOf(ShowItem item, {required int cardChannels, int? fileSize}) {
  final rec = FilmTracksRecord.played(item);
  if (rec != null && rec.isMaster) return SoundWay.master;
  return liveAudioOf(item, cardChannels: cardChannels, fileSize: fileSize).live != null ? SoundWay.live : SoundWay.track;
}

/// The operator's version for each Auracast broadcast (position 1..4): a track of the film, or null
/// = the original again ("no own version"; never for the first).
///
/// The plan of the live mapping: tracks.py's make_plan with those positions pinned (onlySet), the
/// broadcasts without a version filled with the original, on the card's default layout (pairs on 8
/// channels, mono on 4), the cinema downmix of each 5.1 or 7.1 version ([downmix] by track, else
/// [defaultDownmix]; P11u), and the measured loudness applied when [gains] is on.
TrackPlan livePlan(FilmRecognition res, TrackRules rules,
    {required int channels,
    required String hall,
    required List<RecognisedTrack?> choice,
    Map<(int?, int, int?), MeasuredLoudness> measured = const {},
    bool gains = true,
    Map<(int?, int, int?), String> downmix = const {},
    String? layout,
    String? venue,
    String? festival,
    Map<int, bool>? compressByPosition}) {
  // positions 1..4 (Auracast), then 5..8 (phone-only, mono8: [livePositions])
  final over = <String, TrackPin>{
    for (var i = 0; i < choice.length && i < positionNames.length; i++)
      if (choice[i] != null) positionNames[i]: (input: choice[i]!.input ?? 0, stream: choice[i]!.stream, channel: choice[i]!.channel),
  };
  final plan = makePlan(res, rules,
      channels: channels,
      hall: hall,
      overrides: over,
      onlySet: true,
      fillMissing: true,
      layout: layout,
      venue: venue,
      festival: festival,
      auracastMost: hubBroadcastsMost);
  // 0.46.3 (P12t): the compressor per position as a remux's tracks.json says ([remuxChoice]); the graph is made again
  // below
  if (compressByPosition != null) {
    for (final v in plan.versions) {
      if (compressByPosition[v.n] case final c?) v.compress = c;
    }
  }
  // P11u: every 5.1 or 7.1 version gets the explicit cinema downmix ([downmix] by track, else its default)
  applyDownmix(plan, rules, choice: downmix);
  if (gains && measured.isNotEmpty) applyMeasuredLoudness(plan, rules, measured);
  return plan;
}

/// [plan]'s live mapping for the show file (null while a broadcast is not decided).
LiveAudio? liveAudioFromPlan(TrackPlan plan) {
  final l = plan.live;
  if (l == null) return null;
  return LiveAudio(
    graph: l.lavfiComplex,
    usbLayout: l.usbLayout,
    audioChannels: l.audioChannels,
    versions: plan.versions.where((v) => v.use != null && !v.filled).length,
    gains: l.gains && l.lavfiComplex.contains('volume='),
  );
}

/// The measured loudness as the show file keeps it (`film_tracks.loudness`).
Map<String, Object?> measuredToJson(Map<(int?, int, int?), MeasuredLoudness> m, {double? filmLufs}) => {
      'film_lufs': filmLufs,
      'tracks': [
        for (final e in m.entries)
          {'input': e.key.$1 ?? 0, 'stream': e.key.$2, if (e.key.$3 != null) 'channel': e.key.$3, 'lufs': e.value.lufs, 'true_peak': e.value.truePeak},
      ],
    };

/// [measuredToJson] read back (an empty map for anything else).
Map<(int?, int, int?), MeasuredLoudness> measuredFromJson(Object? j) {
  final out = <(int?, int, int?), MeasuredLoudness>{};
  final list = j is Map && j['tracks'] is List ? j['tracks'] as List : const [];
  for (final t in list) {
    if (t is! Map || t['stream'] is! num) continue;
    out[((t['input'] as num?)?.toInt() ?? 0, (t['stream']! as num).toInt(), (t['channel'] as num?)?.toInt())] =
        (lufs: (t['lufs'] as num?)?.toDouble(), truePeak: (t['true_peak'] as num?)?.toDouble());
  }
  return out;
}
