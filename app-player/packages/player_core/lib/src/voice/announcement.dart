// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Announcements (0.21.0, P11j; the design notes of the player "Version 0.21.0 (P11j)"): one or more recorded
/// lines played through the hub's card, **each broadcast in its own language at the same time** (the
/// Greek clip on the Greek broadcasts, the English clip on the original version and the others), and
/// on the channel the kit's speaker plays (local listening) the hall's choice: Greek, English, or Greek
/// then English. Made into one WAV of the card (as the sound check's), with the captions' times.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../kit/hub_status.dart';
import '../msg.dart';
import '../testsignals/sound_check.dart';
import '../util/atomic_file.dart';
import 'voice_library.dart';
import 'voice_lines.dart';
import 'wav_io.dart';

/// What the kit's speaker (the hall) hears of an announcement.
enum HallVoice {
  el('el'),
  en('en'),
  elThenEn('el_en');

  const HallVoice(this.json);

  final String json;

  static const defaultChoice = elThenEn;

  static HallVoice fromJson(Object? v) => values.where((h) => h.json == v).firstOrNull ?? defaultChoice;
}

/// What a channel carries, from its broadcast's name, programme and language.
BroadcastRole broadcastRole(ChannelName c) {
  final w = ' ${c.name} ${c.detail ?? ''} '.toLowerCase();
  bool has(String re) => RegExp(re).hasMatch(w);
  if (has(r'\bad\b|audio ?desc|ακουστικ')) return BroadcastRole.ad;
  if (has(r'\bkids?\b|child|παιδ')) return BroadcastRole.kids;
  if (isGreek(c) || has(r'\bel\b|\bgreek\b|ελληνικ')) return BroadcastRole.greek;
  if (has(r'\bint\b|internation|original|\bvo\b|\borig\b') || const {'eng', 'en', 'mul'}.contains(c.lang?.toLowerCase())) {
    return BroadcastRole.original;
  }
  return BroadcastRole.other;
}

/// The broadcast's language is Greek (its profile's code, or before the kit is heard the EL broadcast).
bool isGreek(ChannelName c) {
  final l = c.lang?.toLowerCase();
  if (l != null && l.isNotEmpty) return const {'ell', 'gre', 'el'}.contains(l);
  return RegExp(r'\bel\b|\bgreek\b|ελληνικ').hasMatch(' ${c.name} ${c.detail ?? ''} '.toLowerCase());
}

/// The language a channel's announcements speak: Greek on a Greek broadcast, else English.
VoiceLang channelLang(ChannelName c) => isGreek(c) ? VoiceLang.el : VoiceLang.en;

/// One caption: a line's words in both languages while it plays.
class CaptionCue {
  const CaptionCue({required this.startS, required this.endS, required this.lineId, required this.el, required this.en});

  final double startS;
  final double endS;
  final String lineId;
  final String el;
  final String en;

  Map<String, Object?> toJson() => {'line': lineId, 'start_s': startS, 'end_s': endS, 'el': el, 'en': en};

  static CaptionCue? fromJson(Object? j) {
    if (j is! Map || j['line'] is! String) return null;
    final s = j['start_s'], e = j['end_s'];
    return CaptionCue(
      startS: s is num ? s.toDouble() : 0,
      endS: e is num ? e.toDouble() : 0,
      lineId: j['line'] as String,
      el: '${j['el'] ?? ''}',
      en: '${j['en'] ?? ''}',
    );
  }
}

/// The caption at [t] seconds into the announcement, or null (between lines, before, after).
CaptionCue? captionAt(List<CaptionCue> cues, double t) {
  for (final c in cues) {
    if (t >= c.startS && t < c.endS) return c;
  }
  return null;
}

/// What a channel gets for one line.
enum ChannelVoice {
  el('el'),
  en('en'),
  elThenEn('el_en'),

  /// English was wanted; Greek is played (no English clip yet).
  elForEn('el_for_en'),

  /// 0.45.0 (P12n): nothing (a hall speaker that does not speak: the LFE, the surrounds).
  none('none');

  const ChannelVoice(this.json);

  final String json;
}

/// An announcement ready to play: the WAV of the card, its length, captions, what each channel got
/// and the notes for the operator (a language missing, the kit's speaker unknown).
class Announcement {
  const Announcement({
    required this.id,
    required this.lines,
    required this.path,
    required this.durationS,
    required this.captions,
    this.notes = const [],
    this.routing = const {},
    this.hall = HallVoice.defaultChoice,
    this.hallChannels = const {},
    this.auto = false,
  });

  /// The panel's id (a line's id, "seq:welcome") or the automatic slot ("auto:pre_start_5min").
  final String id;
  final List<String> lines;

  /// The WAV of the card (48 kHz, 16 bits, quad or 7.1); 0.45.0: of the hall output's layout (stereo, 5.1, 7.1)
  /// when the show plays without Inclusia.
  final String path;
  final double durationS;
  final List<CaptionCue> captions;
  final List<Msg> notes;

  /// "USB 1" .. : what that channel got (el, en, el_en, el_for_en).
  final Map<String, String> routing;
  final HallVoice hall;

  /// The channels the kit's speaker plays (0-based); empty = none known.
  final Set<int> hallChannels;

  /// Played by the automatic announcements (the show file's setting), not the operator.
  final bool auto;

  /// What the show log keeps (no paths).
  Map<String, Object?> get logData => {
        'id': id,
        'lines': lines,
        'duration_s': double.parse(durationS.toStringAsFixed(2)),
        'hall': hall.json,
        'hall_channels': [for (final c in hallChannels.toList()..sort()) c + 1],
        'routing': routing,
        if (auto) 'auto': true,
        if (notes.isNotEmpty) 'notes': [for (final n in notes) n.en],
      };

  Map<String, Object?> toJson() => {...logData, 'path': path, 'captions': [for (final c in captions) c.toJson()]};

  static Announcement? fromJson(Object? j) {
    if (j is! Map || j['path'] is! String || j['id'] is! String) return null;
    final d = j['duration_s'];
    return Announcement(
      id: j['id'] as String,
      lines: [for (final l in (j['lines'] is List ? j['lines'] as List : const [])) '$l'],
      path: j['path'] as String,
      durationS: d is num ? d.toDouble() : 0,
      captions: [for (final c in (j['captions'] is List ? j['captions'] as List : const [])) ?CaptionCue.fromJson(c)],
      hall: HallVoice.fromJson(j['hall']),
      auto: j['auto'] == true,
    );
  }
}

class AnnouncementException implements Exception {
  AnnouncementException(this.msg);

  final Msg msg;

  @override
  String toString() => msg.en;
}

/// The silence before the first line and between two lines (s); in "Greek then English" between
/// the two languages.
const announceLeadS = 0.25;
const announceGapS = 0.8;
const announceLangGapS = 0.6;

/// The plan of [lines] on the card's [channels] (pure: the samples per channel, the captions, the
/// notes). Throws [AnnouncementException] for a line with no clip in either language. 0.45.0 (P12n): [hallOnly]
/// (the hall output without Inclusia): [channels] are the hall's speakers, only [hallChannels] speak (the hall's
/// choice), the others are silent; the routing names the speakers ("Hall L").
({List<Float64List?> perChannel, List<CaptionCue> captions, List<Msg> notes, Map<String, String> routing, double durationS})
    planAnnouncement({
  required List<String> lines,
  required List<ChannelName> channels,
  required VoiceLibrary voice,
  Set<int> hallChannels = const {},
  HallVoice hall = HallVoice.defaultChoice,
  bool hallOnly = false,
}) {
  const rate = 48000;
  for (final id in lines) {
    if (!voice.has(id, VoiceLang.el) && !voice.has(id, VoiceLang.en)) {
      throw AnnouncementException(Msg('voice.no_clip', 'The line "$id" has no recording in either language.', {'line': id}));
    }
  }
  final notes = <Msg>[];
  var enMissing = false;
  // What each channel gets.
  ChannelVoice voiceOf(ChannelName c, String id) {
    if (hallOnly && !hallChannels.contains(c.index)) return ChannelVoice.none;
    final wantsEn = hallChannels.contains(c.index) ? hall != HallVoice.el : channelLang(c) == VoiceLang.en;
    final hasEn = voice.has(id, VoiceLang.en), hasEl = voice.has(id, VoiceLang.el);
    if (hallChannels.contains(c.index)) {
      switch (hall) {
        case HallVoice.el:
          return hasEl ? ChannelVoice.el : ChannelVoice.en;
        case HallVoice.en:
          if (hasEn) return ChannelVoice.en;
          enMissing = true;
          return ChannelVoice.elForEn;
        case HallVoice.elThenEn:
          if (hasEn && hasEl) return ChannelVoice.elThenEn;
          if (!hasEn) enMissing = true;
          return hasEl ? ChannelVoice.el : ChannelVoice.en;
      }
    }
    if (!wantsEn) return hasEl ? ChannelVoice.el : ChannelVoice.en;
    if (hasEn) return ChannelVoice.en;
    enMissing = true;
    return ChannelVoice.elForEn;
  }

  Float64List clip(String id, VoiceLang l) => voice.samples(id, l) ?? Float64List(0);
  Float64List render(ChannelVoice v, String id) => switch (v) {
        ChannelVoice.el || ChannelVoice.elForEn => clip(id, VoiceLang.el),
        ChannelVoice.en => clip(id, VoiceLang.en),
        ChannelVoice.elThenEn => _join([clip(id, VoiceLang.el), Float64List((announceLangGapS * rate).round()), clip(id, VoiceLang.en)]),
        ChannelVoice.none => Float64List(0),
      };

  final parts = [for (final _ in channels) <Float64List>[Float64List((announceLeadS * rate).round())]];
  final routing = <String, Set<String>>{};
  final captions = <CaptionCue>[];
  var t = announceLeadS;
  for (var li = 0; li < lines.length; li++) {
    final id = lines[li];
    final blocks = [
      for (final c in channels)
        () {
          final v = voiceOf(c, id);
          (routing[hallOnly ? (c.side == null ? c.name : '${c.name} ${c.side}') : 'USB ${c.usb}'] ??= {}).add(v.json);
          return render(v, id);
        }(),
    ];
    final len = blocks.fold(0, (a, b) => math.max(a, b.length));
    for (var c = 0; c < channels.length; c++) {
      parts[c].add(blocks[c]);
      if (blocks[c].length < len) parts[c].add(Float64List(len - blocks[c].length));
    }
    captions.add(CaptionCue(
        startS: t, endS: t + len / rate, lineId: id, el: voice.text(id, VoiceLang.el), en: voice.text(id, VoiceLang.en)));
    t += len / rate;
    if (li < lines.length - 1) {
      final gap = Float64List((announceGapS * rate).round());
      for (final p in parts) {
        p.add(gap);
      }
      t += announceGapS;
    }
  }
  if (enMissing) {
    notes.add(const Msg('voice.no_en',
        'English is not recorded yet: the broadcasts that would hear English hear the Greek line (the English clips come with a later version).'));
  }
  if (hallChannels.isEmpty && !hallOnly) {
    notes.add(const Msg('voice.hall_unknown',
        "Inclusia's speaker plays no channel now (local listening off, or Inclusia not heard): only the broadcasts hear it, each in its language."));
  }
  final per = [for (final p in parts) _join(p)];
  return (
    perChannel: per,
    captions: captions,
    notes: notes,
    routing: {for (final e in routing.entries) e.key: e.value.join('+')},
    durationS: t,
  );
}

Float64List _join(List<Float64List> parts) {
  final out = Float64List(parts.fold(0, (a, p) => a + p.length));
  var o = 0;
  for (final p in parts) {
    out.setRange(o, o + p.length, p);
    o += p.length;
  }
  return out;
}

/// The announcements' WAVs in [dir] (the state folder's `announce`), made once per lines, routing and
/// clips; the newest [keep] kept.
class AnnouncementMaker {
  AnnouncementMaker({required this.dir, required this.voice, this.keep = 30});

  final String dir;

  /// The clips (null: none: every request refused with the reason).
  VoiceLibrary voice;
  final int keep;

  /// [lines] for the card's [channels]; [id] names it in the panel and the log.
  Future<Announcement> make(
    String id,
    List<String> lines, {
    required List<ChannelName> channels,
    Set<int> hallChannels = const {},
    HallVoice hall = HallVoice.defaultChoice,
    bool auto = false,
    bool hallOnly = false,
  }) async {
    if (lines.isEmpty) throw ArgumentError('no lines');
    final plan =
        planAnnouncement(lines: lines, channels: channels, voice: voice, hallChannels: hallChannels, hall: hall, hallOnly: hallOnly);
    final key = sha256
        .convert(utf8.encode(jsonEncode([
          1,
          lines,
          channels.length,
          if (hallOnly) 'hall',
          plan.routing,
          for (final l in lines) [voice.line(l)?.clips[VoiceLang.el]?.sha256, voice.line(l)?.clips[VoiceLang.en]?.sha256],
        ])))
        .toString()
        .substring(0, 12);
    final sep = Platform.pathSeparator;
    final p = '$dir$sep$announcePrefix${lines.length == 1 ? lines.first : id.replaceAll(RegExp(r'[^a-z0-9_]'), '_')}-${channels.length}ch${hallOnly ? '-hall' : ''}-$key.wav';
    try {
      if (File(p).existsSync()) {
        File(p).setLastModifiedSync(DateTime.now());
      } else {
        await Directory(dir).create(recursive: true);
        await writeBytesAtomic(p, wavOfChannels(channels.length, plan.perChannel));
        _prune(p);
      }
    } catch (e) {
      throw AnnouncementException(Msg('voice.write_failed', 'The announcement could not be made: $e', {'error': '$e'}));
    }
    return Announcement(
      id: id,
      lines: lines,
      path: p,
      durationS: plan.durationS,
      captions: plan.captions,
      notes: plan.notes,
      routing: plan.routing,
      hall: hall,
      hallChannels: hallChannels,
      auto: auto,
    );
  }

  /// How long [lines] would last (the longest channel), without making the file.
  double estimateS(List<String> lines,
      {required List<ChannelName> channels, Set<int> hallChannels = const {}, HallVoice hall = HallVoice.defaultChoice, bool hallOnly = false}) {
    try {
      return planAnnouncement(lines: lines, channels: channels, voice: voice, hallChannels: hallChannels, hall: hall, hallOnly: hallOnly)
          .durationS;
    } on AnnouncementException {
      return 0;
    }
  }

  void _prune(String current) {
    try {
      final files = Directory(dir).listSync().whereType<File>().where((f) => isAnnouncementPath(f.path) && f.path != current).toList()
        ..sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
      for (final f in files.skip(keep - 1)) {
        f.deleteSync();
      }
    } catch (_) {}
  }
}

const announcePrefix = 'ecoframes-announce-';

bool isAnnouncementPath(String path) {
  final name = path.split(RegExp(r'[\\/]')).last;
  return name.startsWith(announcePrefix) && name.endsWith('.wav');
}

/// The channels of the card the kit's speaker plays (local listening, `status.monitor`): its raw USB
/// channel, or the broadcast it follows as that broadcast is routed now (both channels of a mix);
/// empty when it is off, has no speaker, or the kit is not heard.
Set<int> hallChannelsOf(HubMonitor? m, List<HubBroadcast> broadcasts, {int channels = 4}) {
  if (m == null || !m.ready) return const {};
  if (m.channel >= 0) return m.channel < channels ? {m.channel} : const {};
  if (m.broadcast > 0) {
    for (final b in broadcasts) {
      if (b.index != m.broadcast) continue;
      final r = b.route;
      return {if (r.ch >= 0 && r.ch < channels) r.ch, if (r.ch2 >= 0 && r.ch2 < channels) r.ch2};
    }
  }
  return const {};
}
