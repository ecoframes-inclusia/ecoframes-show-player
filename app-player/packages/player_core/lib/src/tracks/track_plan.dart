// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Which version goes to which broadcast and USB channel: tools/media/tracks.py's `make_plan` (rules
/// 1.2, ADR-0019) and `broadcast_for` in Dart (P11l, P11p). Up to eight versions in the order of the
/// rules' priority list (`version_priority`); the first four are the Auracast broadcasts
/// ([broadcast.1..4] of the show profile), the next ones phone-only streams ([phone.1..4]) when the
/// USB layout has room (mono8). A version is decided only when its track is sure (or the operator
/// chose it, or confirmed a proposal); otherwise it says what the operator must decide.
///
/// Also tracks.py's filter graphs (`version_chain`, `build_graph`): the live mapping that plays a
/// delivery file's versions on the USB channels (mpv `--lavfi-complex`, ADR-0019 point 4), the mono8
/// master's graph and the loudness measurement, and `measure_loudness`'s reading of ffmpeg's log.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'lang_text.dart' show subtitleCharset;
import 'live_audio.dart' show hasPhonePlaces, layoutPlaces;
import '../msg.dart';
import 'recogniser.dart';
import 'stereo_plan.dart';
import 'track_names.dart';
import 'track_rules.dart';

/// The USB channels of each broadcast on the 4- and 8-channel cards in today's layouts (pairs on 8
/// channels, mono on 4).
const slotUsb = {
  4: {'INT': [1], 'EL': [2], 'AD': [3], 'KIDS': [4]},
  8: {'INT': [1, 2], 'EL': [3, 4], 'AD': [5, 6], 'KIDS': [7, 8]},
};

/// The four Auracast broadcasts' names in their order (the positions prepare_film's -Int/-El/-Ad/-Kids
/// pin).
const slotNames = ['INT', 'EL', 'AD', 'KIDS'];

/// The names of positions 1-16 when the operator pins them or leaves them empty (tracks.py
/// `POSITIONS`; 9-16 only in the 16-channel card's mono16, rules 1.3).
const positionNames = ['INT', 'EL', 'AD', 'KIDS', 'V5', 'V6', 'V7', 'V8', 'V9', 'V10', 'V11', 'V12', 'V13', 'V14', 'V15', 'V16'];

/// 0.41.0 (P12h): the Auracast broadcasts Inclusia has (show_profile.h `SHOW_MAX_BROADCASTS`, two S31 boards):
/// the player's plans never put more versions on Auracast (the rules' mono16 8 waits for a third board).
const hubBroadcastsMost = 4;

/// prepare_film's option for each broadcast.
const slotOption = {'INT': '-Int', 'EL': '-El', 'AD': '-Ad', 'KIDS': '-Kids'};
const slotRole = {'INT': 'original', 'EL': 'dub', 'AD': 'ad', 'KIDS': 'kids'};

/// 0.54.2 (2026-11-12: "i dont want to see int ever again"): the word a person sees for position
/// [slot]: INT is the Original (ADR-0036's word), in Greek [el] Πρωτότυπη (η εκδοχή); the id itself stays in the files.
String slotWord(String slot, {bool el = false}) => slot == 'INT' ? (el ? 'Πρωτότυπη' : 'Original') : slot;

/// 0.54.2 (2026-11-13: "Use \"ORIG\" now", "Original" does not fit the hub screen's header): the word for
/// position [slot] in a Broadcast Name the player makes itself ("Cinema ORIG", media's rules and check_film.py too);
/// the screens keep [slotWord].
String slotNameWord(String slot) => slot == 'INT' ? 'ORIG' : slot;

/// The entry an old -Int/-El/-Ad/-Kids replaces (tracks.py `LEGACY_POSITION`).
const _legacyPosition = {'original': 0, 'hall': 1, 'ad': 2, 'access': 3};

/// The USB layouts (ADR-0019 point 3): channels on the cable and the versions they carry. mono16
/// (ADR-0020, rules 1.3): the 16-channel card's playback layout (the live mapping and a remux; no file
/// carries it), 8 of its versions on Auracast.
///
/// 0.54.0 (P24, our cards of 2026-11-09): the 16-channel card's two layouts with **the hall's own stereo pair**
/// on USB 1+2 (the film's Original in stereo, for the hub's line out, the hall's speakers): `hall16` (the pair shared:
/// Auracast broadcast 1 reads the same pair as its mono mix, so 15 versions, USB 1+2 then USB 3..16) and `hall16c` (the
/// copy: the Original once more in mono on USB 3 for broadcast 1, 14 versions on USB 3..16). [isHallLayout].
const usbLayouts = {'pairs': (8, 4), 'mono8': (8, 8), 'mono4': (4, 4), 'mono16': (16, 16), 'hall16': (16, 15), 'hall16c': (16, 14)};

/// 0.54.0 (P24): the layouts with the hall's own pair on USB 1+2 ([usbLayouts]).
bool isHallLayout(String? layout) => layout == 'hall16' || layout == 'hall16c';

/// 0.54.0 (P24): the hall's pair's place in the 16-channel card's layout: USB 1+2.
const hallPairPlace = 'FL+FR';

/// Each version's place in the master's channel layout (7.1 or quad; amerge puts disjoint places in
/// the standard order): USB 1..8 = FL FR FC LFE BL BR SL SR.
const usbPlaces = {
  'pairs': ['FL+FR', 'FC+LFE', 'BL+BR', 'SL+SR'],
  'mono8': ['FL', 'FR', 'FC', 'LFE', 'BL', 'BR', 'SL', 'SR'],
  'mono4': ['FL', 'FR', 'BL', 'BR'],
  'mono16': ['FL', 'FR', 'FC', 'LFE', 'BL', 'BR', 'FLC', 'FRC', 'BC', 'SL', 'SR', 'TC', 'TFL', 'TFC', 'TFR', 'TBL'],
  // 0.54.0 (P24): position 1 (the Original) on the hall's pair, the others on USB 3..16
  'hall16': ['FL+FR', 'FC', 'LFE', 'BL', 'BR', 'FLC', 'FRC', 'BC', 'SL', 'SR', 'TC', 'TFL', 'TFC', 'TFR', 'TBL'],
  // 0.54.0 (P24): every position on USB 3..16; the hall's pair is the Original again ([buildGraph])
  'hall16c': ['FC', 'LFE', 'BL', 'BR', 'FLC', 'FRC', 'BC', 'SL', 'SR', 'TC', 'TFL', 'TFC', 'TFR', 'TBL'],
};

/// The channel layout of the hub's output (tracks.py `out_layout`): 7.1, quad, or mono16's 16 places.
String outLayout(int channels) => switch (channels) { 8 => '7.1', 4 => 'quad', _ => usbPlaces['mono16']!.join('+') };

/// The gentle compressor of the accessibility versions (tracks.py `COMP`).
const compressor = 'acompressor=threshold=0.125:ratio=3:attack=20:release=250:makeup=1';

// ---- P11u: the cinema downmix of a 5.1 or 7.1 version (the design notes of the player "Version 0.29.0 (P11u)") ----

/// A version's downmix to its stereo pair (or, in the mono layouts, to stereo and then (L+R)/2):
/// `standard` (ITU-R BS.775 / Dolby Lo/Ro: L = FL + 0.7071 C + 0.7071 Ls (+ 0.7071 Lb), the same for
/// R), `dialogue` (the dialogue boost for hard-of-hearing listeners: the centre +3 dB, every other
/// channel -3 dB against standard: L = 0.7071 FL + C + 0.5 Ls (+ 0.5 Lb)). The LFE is dropped in
/// both: it is the cinema's +10 dB sub-bass effects channel, the main channels already carry the
/// mix's bass, and on headsets, phones and hearing aids it only masks speech and takes headroom
/// (ITU-R BS.775, Dolby's Lo/Ro and ffmpeg's own default drop it too). A stereo or mono version has
/// none (`null`).
const downmixModes = ['standard', 'dialogue'];

/// The limiter after a downmix: a sample-peak brick wall at -1 dBFS (0.8913) that acts only on the
/// rare peaks where the front, centre and surrounds add up past full scale, so the version never
/// clips on its way to the card's 16 bits; 5 ms look-ahead, its latency compensated (sync stays).
const downmixLimiter = 'alimiter=limit=0.8913:attack=5:release=50:level=disabled:latency=1';

/// The channel counts the downmix knows by place (FL FR FC LFE then the surrounds: 5.1 and 5.1(side)
/// have the same order, 7.1 adds the side pair): other counts keep ffmpeg's standard downmix.
bool downmixable(int? channels) => channels == 6 || channels == 8;

/// The `pan` filter of [mode] for a source of [channels] channels (6 or 8), by channel index so a
/// file without a channel layout (PCM in Matroska) downmixes the same; null for other counts.
String? downmixPan(int? channels, String mode) {
  if (!downmixable(channels)) return null;
  final boost = mode == 'dialogue';
  final front = boost ? '0.7071*' : '';
  final centre = boost ? '' : '0.7071*';
  final sur = boost ? '0.5*' : '0.7071*';
  // one side: its front, the centre, its surround (5.1: c4/c5, the back pair in 7.1) and in 7.1 its
  // side surround (c6/c7)
  String side(int f, int s) => '${front}c$f+${centre}c2+${sur}c$s${channels == 8 ? '+${sur}c${s + 2}' : ''}';
  return 'pan=stereo|c0=${side(0, 4)}|c1=${side(1, 5)}';
}

/// The downmix a version gets by default: the dialogue boost for a hard-of-hearing version (its
/// listeners are why it is there), the standard one for every other 5.1 or 7.1 version.
String defaultDownmix(RecognisedTrack? t) => t?.role == 'hoh' ? 'dialogue' : 'standard';

/// tracks.py `set_downmix`: version [v]'s downmix: null for a stereo or mono source, `standard`
/// under a voice stem whose original is 5.1 or 7.1, else [choice] (the operator's) or
/// [defaultDownmix] of its role.
void setDownmix(PlanSlot v, [String? choice]) {
  final src = v.source;
  v.downmix = null;
  if (v.use == null || src == null) return;
  if (v.bed != null) {
    if (downmixable(v.bed!.channels)) v.downmix = 'standard';
  } else if (downmixable(src.channels)) {
    v.downmix = downmixModes.contains(choice) ? choice : defaultDownmix(v.track);
  }
}

/// The downmix of each version of [plan] with a 5.1 or 7.1 source ([choice] by track, else
/// [defaultDownmix]); a voice stem's original under it gets the standard one; the live mapping again.
/// Versions of stereo or mono sources get none.
void applyDownmix(TrackPlan plan, TrackRules rules, {Map<(int?, int, int?), String> choice = const {}}) {
  for (final v in plan.versions) {
    setDownmix(v, choice[v.track?.key]);
  }
  plan.live = liveMapping(plan, rules);
}

/// The USB layout for a card of [channels] channels: `pairs` (8, the default), `mono8` or `mono4` (4).
/// Throws [ArgumentError] for a layout the card cannot carry.
String usbLayoutFor(int channels, [String? layout]) {
  if (layout == 'mono16' || isHallLayout(layout) || channels == 16) {
    if (isHallLayout(layout)) return layout!;
    if (!const [null, '', 'auto', 'mono16'].contains(layout)) {
      throw ArgumentError('-Layout $layout: the 16-channel card has the mono16, hall16 and hall16c layouts');
    }
    return 'mono16';
  }
  if (layout == null || layout.isEmpty || layout == 'auto') return channels == 8 ? 'pairs' : 'mono4';
  if (layout == 'mono4' || channels == 4) {
    if (layout != 'mono4' && layout != 'pairs') throw ArgumentError('-Layout $layout needs the 8-channel card');
    return 'mono4';
  }
  if (!usbLayouts.containsKey(layout)) throw ArgumentError('unknown layout $layout (pairs, mono8, mono16)');
  return layout;
}

/// The USB channels of position [n] (1-based) in [layout].
///
/// 0.54.0 (P24): `hall16`: position 1 on the hall's pair USB 1+2, position n on USB n + 1; `hall16c`: on USB n + 2.
List<int> usbOf(String layout, int n) => switch (layout) {
      'pairs' => [2 * n - 1, 2 * n],
      'hall16' => n == 1 ? [1, 2] : [n + 1],
      'hall16c' => [n + 2],
      _ => [n],
    };

/// The prepare_film option that pins position [n] (1-based): -Int, ..., or `-Set V5=`.
String positionOption(int n) {
  final slot = positionNames[n - 1];
  return slotOption[slot] ?? '-Set $slot=';
}

/// The prepare_film option that puts track [a] on position [n]: `-Kids 3`, or `-Set V5=0:4` /
/// `AD=0:0:8` (an extra file's track or one channel of a cinema track).
String pinHint(int n, RecognisedTrack a) {
  final opt = positionOption(n);
  if (opt.endsWith('=') || (a.input ?? 0) != 0 || a.channel != null) {
    return '-Set ${positionNames[n - 1]}=${a.input ?? 0}:${a.stream}${a.channel != null ? ':${a.channel}' : ''}';
  }
  return '$opt ${a.stream}';
}

/// The operator's choice of a position: the input (0 = the film), the audio stream (from 0) and, for
/// one channel of a cinema track, the channel (1-based).
typedef TrackPin = ({int input, int stream, int? channel});

/// A pin of the film's stream [stream] (and [channel]).
TrackPin pinOf(int stream, {int input = 0, int? channel}) => (input: input, stream: stream, channel: channel);

/// A proposed broadcast name for the show profile: `name` (Latin letters), `program_info`, `el`.
/// Rules 1.4 (ADR-0022) adds what the name was made from: the language's display [code], the
/// [roleCode], the [language], its BCP 47 [languageTag], [endonym] and [script], where the program
/// info came from ([programInfoFrom]: title, words, festival, filled), the language of its words, the
/// program info in the festival's language, and the 1.3 proposal ([name13], [programInfo13]); the
/// player keeps [nameRest] (the name after the venue) to put another venue in front.
class BroadcastName {
  const BroadcastName({
    required this.name,
    this.programInfo = '',
    this.el = '',
    this.code,
    this.roleCode,
    this.language,
    this.languageTag,
    this.endonym,
    this.script,
    this.programInfoFrom,
    this.programInfoLanguage,
    this.festivalProgramInfo,
    this.name13,
    this.programInfo13,
    this.nameRest,
  });

  factory BroadcastName.fromJson(Object? j) {
    final m0 = j is Map ? j : const {};
    // the show file's record keeps the 1.4 details apart ([toRecordJson]): its `language` is the track's
    final nested = m0['naming'];
    final m = nested is Map ? {...nested, 'name': m0['name'], 'program_info': m0['program_info'], 'el': m0['el']} : m0;
    String? s(Object? v) => v is String ? v : null;
    return BroadcastName(
      name: '${m['name'] ?? ''}',
      programInfo: '${m['program_info'] ?? ''}',
      el: '${m['el'] ?? ''}',
      code: s(m['code']),
      roleCode: s(m['role_code']),
      language: s(m['language']),
      languageTag: s(m['language_tag']),
      endonym: s(m['endonym']),
      script: s(m['script']),
      programInfoFrom: s(m['program_info_from']),
      programInfoLanguage: s(m['program_info_language']),
      festivalProgramInfo: s(m['festival_program_info']),
      name13: s(m['name_1_3']),
      programInfo13: s(m['program_info_1_3']),
      nameRest: s(m['name_rest']),
    );
  }

  final String name;
  final String programInfo;

  /// The Greek label.
  final String el;

  final String? code;
  final String? roleCode;
  final String? language;
  final String? languageTag;
  final String? endonym;
  final String? script;

  /// title, words, festival or filled (rules 1.4); null: a name before 1.4.
  final String? programInfoFrom;
  final String? programInfoLanguage;
  final String? festivalProgramInfo;
  final String? name13;
  final String? programInfo13;

  /// The name after the venue (EN, PT-BR, EL AD, EN 2), null when not made by the 1.4 rules here.
  final String? nameRest;

  /// Made by the rules 1.4 naming (ADR-0022).
  bool get named14 => programInfoFrom != null;

  /// The keys of tracks.py's 1.4 broadcast (after `name`, `program_info`, `el`).
  static const keys14 = [
    'code', 'role_code', 'language', 'language_tag', 'endonym', 'script', 'program_info_from', //
    'program_info_language', 'festival_program_info', 'name_1_3', 'program_info_1_3',
  ];

  Map<String, Object?> toJson() => {
        'name': name,
        'program_info': programInfo,
        'el': el,
        if (named14) ...{
          'code': code,
          'role_code': roleCode,
          'language': language,
          'language_tag': languageTag,
          'endonym': endonym,
          'script': script,
          'program_info_from': programInfoFrom,
          'program_info_language': programInfoLanguage,
          'festival_program_info': festivalProgramInfo,
          'name_1_3': name13,
          'program_info_1_3': programInfo13,
        },
        if (nameRest != null) 'name_rest': nameRest,
      };

  /// As the show file's record keeps it (`film_tracks.broadcasts[]`, next to the track's own keys):
  /// `name`, `program_info`, `el`, and the 1.4 details under `naming` (so its `language` never
  /// overwrites the track's).
  Map<String, Object?> toRecordJson() {
    final j = toJson();
    final rest = {for (final e in j.entries) if (!const {'name', 'program_info', 'el'}.contains(e.key)) e.key: e.value};
    return {'name': name, 'program_info': programInfo, 'el': el, if (rest.isNotEmpty) 'naming': rest};
  }

  /// The same with another name, program info or Greek label (the 1.4 fields stay).
  BroadcastName copyWith({String? name, String? programInfo, String? el}) =>
      copyWith14(name: name, programInfo: programInfo, el: el);

  /// The operator's own name ([name], [programInfo]): no longer the rules' (no [nameRest]).
  BroadcastName typed(String name, String programInfo) => BroadcastName(name: name, programInfo: programInfo, el: el);

  BroadcastName copyWith14({
    String? name,
    String? programInfo,
    String? el,
    String? code,
    String? roleCode,
    String? language,
    String? languageTag,
    String? endonym,
    String? script,
    String? programInfoFrom,
    String? programInfoLanguage,
    String? festivalProgramInfo,
    String? name13,
    String? programInfo13,
    String? nameRest,
  }) =>
      BroadcastName(
        name: name ?? this.name,
        programInfo: programInfo ?? this.programInfo,
        el: el ?? this.el,
        code: code ?? this.code,
        roleCode: roleCode ?? this.roleCode,
        language: language ?? this.language,
        languageTag: languageTag ?? this.languageTag,
        endonym: endonym ?? this.endonym,
        script: script ?? this.script,
        programInfoFrom: programInfoFrom ?? this.programInfoFrom,
        programInfoLanguage: programInfoLanguage ?? this.programInfoLanguage,
        festivalProgramInfo: festivalProgramInfo ?? this.festivalProgramInfo,
        name13: name13 ?? this.name13,
        programInfo13: programInfo13 ?? this.programInfo13,
        nameRest: nameRest ?? this.nameRest,
      );

  @override
  bool operator ==(Object other) => other is BroadcastName && other.name == name && other.programInfo == programInfo && other.el == el;

  @override
  int get hashCode => Object.hash(name, programInfo, el);
}

/// The rules' proposed name for a broadcast carrying [role] in [lang].
BroadcastName broadcastFor(String role, String? lang, TrackRules rules) {
  final b = (rules.map('broadcast_names')[role] as Map<String, Object?>?) ?? const {};
  final e = rules.langEntry(lang);
  final two = (e?.one ?? ((lang ?? '??').length >= 2 ? (lang ?? '??').substring(0, 2) : (lang ?? '??'))).toUpperCase();
  String fill(Object? v) => '${v ?? ''}'
      .replaceAll('{LANG}', two)
      .replaceAll('{Language}', e?.en ?? lang ?? '?')
      .replaceAll('{language_el}', e?.el ?? lang ?? '?');
  return BroadcastName(name: fill(b['name']), programInfo: fill(b['program_info']), el: fill(b['el']));
}

/// Where a version's sound comes from (tracks.json `versions[].source`).
class VersionSource {
  const VersionSource({required this.input, required this.stream, this.channel, this.pick, this.channels, required this.aid});

  factory VersionSource.fromJson(Map<Object?, Object?> j) => VersionSource(
        input: (j['input'] as num?)?.toInt() ?? 0,
        stream: (j['stream'] as num?)?.toInt() ?? 0,
        channel: (j['channel'] as num?)?.toInt(),
        pick: j['pick'] as String?,
        channels: (j['channels'] as num?)?.toInt(),
        aid: (j['aid'] as num?)?.toInt() ?? 1,
      );

  /// 0 = the film, k = the k-th extra audio file.
  final int input;

  /// Its place among the input's audio streams, from 0.
  final int stream;

  /// One channel of a cinema track (1-based), else null.
  final int? channel;

  /// The ffmpeg pan filter that takes those channels, else null.
  final String? pick;

  /// Its channels after the pick.
  final int? channels;

  /// mpv's audio track id for the live mapping (the film's tracks first, then each extra file's).
  final int aid;

  VersionSource copyWith({int? channels}) =>
      VersionSource(input: input, stream: stream, channel: channel, pick: pick, channels: channels ?? this.channels, aid: aid);

  Map<String, Object?> toJson() => {'input': input, 'stream': stream, 'channel': channel, 'pick': pick, 'channels': channels, 'aid': aid};
}

/// A version's loudness (EBU R128) and its two gains (tracks.json `versions[].loudness`).
class VersionLoudness {
  const VersionLoudness({this.lufs, this.truePeak, this.gainToTarget, this.gainToFilm, this.sideLufs});

  factory VersionLoudness.fromJson(Map<Object?, Object?> j) => VersionLoudness(
        lufs: (j['lufs'] as num?)?.toDouble(),
        truePeak: (j['true_peak'] as num?)?.toDouble(),
        gainToTarget: (j['gain_to_target_db'] as num?)?.toDouble(),
        gainToFilm: (j['gain_to_film_db'] as num?)?.toDouble(),
        sideLufs: (j['side_lufs'] as num?)?.toDouble(),
      );

  /// Integrated loudness of its mono as the listener hears it; null = silent.
  final double? lufs;

  /// True peak (dBTP).
  final double? truePeak;

  /// The gain to the target (-23 LUFS): what a master applies.
  final double? gainToTarget;

  /// The gain to the film's level (the original's loudness): what the live mapping applies.
  final double? gainToFilm;

  /// A stereo version whose L and R are largely unrelated: its side (L-R)/2.
  final double? sideLufs;

  VersionLoudness withGainToFilm(double? g) =>
      VersionLoudness(lufs: lufs, truePeak: truePeak, gainToTarget: gainToTarget, gainToFilm: g, sideLufs: sideLufs);

  Map<String, Object?> toJson() => {
        'lufs': lufs,
        'true_peak': truePeak,
        'gain_to_target_db': gainToTarget,
        'gain_to_film_db': gainToFilm,
        if (sideLufs != null) 'side_lufs': sideLufs,
      };
}

/// What was decided for a version: the track (input, stream, channel) and how (ok, operator, proposal
/// accepted, filled from INT).
typedef VersionUse = ({int input, int stream, String how, int? channel});

/// One version of a plan (tracks.py's `versions[]`; the first four are the Auracast broadcasts, the
/// `slots` of film-tracks/1).
class PlanSlot {
  PlanSlot(this.slot, this.usb, {this.n = 0, this.auracast = true, this.phone, int? usbChannel}) : usbChannel = usbChannel ?? usb.first;

  /// Position 1..8: 1-4 = Auracast broadcast n, 5-8 = phone-only.
  final int n;

  /// Its name: INT, EL, AD, KIDS, CLEAR, EASY, FR, AD-FR, COMM, ... (V5.. for an empty or pinned
  /// phone-only position).
  final String slot;
  final List<int> usb;
  final bool auracast;

  /// A phone-only version: the profile's [phone.N], else null.
  final int? phone;

  /// The 1-based USB channel a broadcast or phone stream takes (the pair's first in `pairs`).
  final int usbChannel;

  /// ok, proposal, guess, conflict, missing (`fallback` before rules 1.2).
  String status = 'missing';
  RecognisedTrack? track;
  final reasons = <String>[];

  /// The track to use and how that was decided; null = not decided.
  VersionUse? use;

  /// What the operator must decide (prepare_film's words).
  String? refusal;
  BroadcastName? broadcast;

  /// A filled position: it carries the original (prepare_film -FillMissing).
  bool filled = false;

  /// The priority entry that placed it (`original`, `hall`, `ad`, `access`, `other`, `commentary`),
  /// `operator` (pinned) or `filled`.
  String? priority;

  /// n of the version whose track it repeats (the hall's language when the film is in it, a filled
  /// position), else null.
  int? sameAs;
  VersionSource? source;

  /// A voice stem: the slot of the original it is mixed over, and the original's source.
  String? stemOver;
  VersionSource? bed;

  /// The gentle compressor is on (accessibility roles).
  bool compress = false;

  /// P11u: the explicit downmix of a 5.1 or 7.1 source ([downmixModes]); null = none (a stereo or
  /// mono source). makePlan sets it as tracks.py's make_plan does (media/wavpack-16).
  String? downmix;
  VersionLoudness? loudness;

  /// The gain: in a master the one applied, in a plan without a master the one the live mapping
  /// applies (to the film's level).
  double? gainDb;
  bool gainApplied = false;

  bool get decided => use != null;

  Map<String, Object?> toJson() => {
        'n': n,
        'slot': slot,
        'usb': usb,
        'status': status,
        'track': track == null ? null : trackRef(track!),
        'stem_over': stemOver,
        'reasons': reasons,
        'broadcast': broadcast?.toJson(),
        'use': use == null
            ? null
            : {'input': use!.input, 'stream': use!.stream, 'how': use!.how, if (use!.channel != null) 'channel': use!.channel},
        'refusal': refusal,
        'auracast': auracast,
        'phone': phone,
        'usb_channel': usbChannel,
        'priority': priority,
        'same_as': sameAs,
        'source': source?.toJson(),
        'bed': bed?.toJson(),
        'compress': compress,
        'downmix': downmix,
        'loudness': loudness?.toJson(),
        'gain_db': gainDb,
        'gain_applied': gainApplied,
      };
}

/// tracks.py `_track_ref`: a track as a plan names it.
Map<String, Object?> trackRef(RecognisedTrack a) => {
      'label': a.label,
      'file': a.file,
      'input': a.input,
      'stream': a.stream,
      'role': a.role,
      'language': a.language,
      'confidence': a.confidence,
      'status': a.status,
      'title': a.tags['title'],
      'stem': a.stem,
      'channel': a.channel,
      'pick': a.pick,
      'language_variant': a.languageVariant,
      'sample_rate': a.sampleRate == 0 ? null : a.sampleRate, // rules 1.12
      'channels': a.channels,
      'rate_ok': rateOk(a.sampleRate),
    };

/// A plan's loudness (tracks.json `loudness`).
class PlanLoudness {
  PlanLoudness({required this.targetLufs, required this.truePeakDbtp, this.filmLufs, this.reference = 'original', this.measured = false});

  final double targetLufs;
  final double truePeakDbtp;

  /// The original's loudness; null = not measured.
  double? filmLufs;
  final String reference;
  bool measured;

  /// 0.51.0 (P17), rules 1.11 ([filmGain]): the film's gain to the festival's level (target_lufs integrated, true peak
  /// at most true_peak_dbtp) on every output alike, how far it stays short of the target (the peaks leave no more
  /// room) and why; set with the measured loudness ([filmGainSet]), null while not measured. The player applies it.
  double? filmGainDb;
  double? filmGainShortDb;
  String? filmGainWhy;

  /// The film gain was computed (tracks.py writes its three keys then).
  bool filmGainSet = false;

  Map<String, Object?> toJson() => {
        'target_lufs': targetLufs,
        'true_peak_dbtp': truePeakDbtp,
        'film_lufs': filmLufs,
        'reference': reference,
        'measured': measured,
        if (filmGainSet) ...{'film_gain_db': filmGainDb, 'film_gain_short_db': filmGainShortDb, 'film_gain_why': filmGainWhy},
      };
}

/// Python's '%.1f' (halves of the binary value as C rounds them).
String _f1(double x) => x.toStringAsFixed(1);

/// Python's '%+.1f'.
String _sf1(double x) => '${x >= 0 && !(x == 0 && x.isNegative) ? '+' : ''}${x.toStringAsFixed(1)}';

/// 0.51.0 (P17): tracks.py film_gain (rules 1.11, the decision of 2026-10-29: the festival's level is -27 LUFS
/// integrated, EBU R128, true peak at most -2 dBTP; the Show Player evens out every film to it): one gain for all the
/// film's outputs, from the original version's integrated loudness [filmLufs] to target_lufs, lowered so that no
/// version's true peak ([peaks], dBTP) goes over true_peak_dbtp: (gain dB, short by dB, why). No limiter: the mix is
/// never altered. 0.1 dB steps. (null, null, why) without the original's loudness.
(double?, double?, String) filmGain(double? filmLufs, List<double?> peaks, TrackRules rules) {
  final lc = rules.loudness;
  final target = (lc['target_lufs'] as num? ?? -27.0).toDouble(), tp = (lc['true_peak_dbtp'] as num? ?? -2.0).toDouble();
  if (filmLufs == null) return (null, null, 'no loudness of the original version');
  final want = round1(target - filmLufs);
  final tops = [for (final x in peaks) ?x];
  if (tops.isEmpty) return (want, 0.0, 'from the original ${_f1(filmLufs)} LUFS to ${graphNumber(target)} LUFS');
  final top = tops.reduce(math.max<double>);
  final room = ((tp - top) * 10 + 1e-9).floorToDouble() / 10.0;
  if (want > room) {
    return (
      room,
      round1(want - room),
      'from the original ${_f1(filmLufs)} LUFS: ${_sf1(want)} dB would put the loudest peak (${_f1(top)} dBTP) over ${graphNumber(tp)} dBTP, '
          'so ${_sf1(room)} dB: short of ${graphNumber(target)} LUFS by ${_f1(want - room)} dB',
    );
  }
  return (want, 0.0, 'from the original ${_f1(filmLufs)} LUFS to ${graphNumber(target)} LUFS (the loudest peak ${_f1(top)} dBTP leaves room)');
}

/// The film gain of [plan] from its measured loudness (tracks.py measure_loudness and apply_gains, rules 1.11): the
/// original's loudness and every used version's true peak.
void _setFilmGain(TrackPlan plan, TrackRules rules) {
  final lc = plan.loudness;
  final (g, short, why) = filmGain(lc.filmLufs, [for (final v in plan.versions) if (v.use != null && v.loudness != null) v.loudness!.truePeak], rules);
  lc
    ..filmGainDb = g
    ..filmGainShortDb = short
    ..filmGainWhy = why
    ..filmGainSet = true;
}

/// The p4-mcast cue list's caption kinds (ACU v1: 1 subtitles, 2 sdh; tracks.py CAPTION_KINDS).
const captionKinds = {'full': 'subtitles', 'sdh': 'sdh'};

/// NP_CAPTION_MAX_SESSIONS (tracks.py CAPTION_MAX_SESSIONS).
const captionMaxSessions = 8;

/// 0.51.0 (P17): tracks.py caption_sessions (rules 1.11): the caption sessions the Show Player sends to the phones
/// (docs/multicast.md 'Captions on phones') from the plan's [subs] ([planSubtitles]): one per language and kind
/// (subtitles, sdh), the first text track of each in the plan's order, at most [captionMaxSessions] (the others
/// `waits`); the dub's lines (for_version dub) a session of their own (`matches`); an audio-description text (kind
/// ad) waits for the contract's kind for it. Each: language, kind, from (the track's label), file, stream.
List<Map<String, Object?>> planCaptionSessions(List<Map<String, Object?>> subs) {
  final out = <Map<String, Object?>>[];
  final seen = <String>{};
  for (final s in subs) {
    final lang = s['language'];
    if (s['action'] == 'drop' || lang is! String || lang.isEmpty) continue;
    final kind = captionKinds[s['kind']] ?? (const {'ad', 'easy', 'easy_ad'}.contains(s['kind']) ? s['kind'] as String : null);
    final dub = s['for_version'] == 'dub'; // the dub's lines: a session of their own
    final key = '$lang\u0000$kind\u0000$dub';
    if (kind == null || seen.contains(key)) continue;
    seen.add(key);
    final e = <String, Object?>{'language': lang, 'kind': kind, 'from': s['label'], 'file': s['file'], 'stream': s['stream']};
    if (dub) {
      e['matches'] = kind == 'easy' || kind == 'easy_ad'
          ? 'the easy dubbed version (what its voice says)'
          : 'the dubbed version (what the dubbed voice says; the AD mix may carry it)';
    }
    if (kind == 'ad') {
      e['waits'] = 'the p4-mcast cue list has no kind for AD text yet (requested from integ-fw)';
    } else if (kind == 'easy' || kind == 'easy_ad') {
      // rules 1.15: no contract kind yet (kinds: subtitles 1, sdh 2, ad 4)
      e['waits'] = 'the p4-mcast cue list has no kind for ${kind == 'easy' ? 'easy-language' : 'easy AD'} text yet (a contract addition, requested from integ-fw)';
    } else if (out.where((x) => !x.containsKey('waits')).length >= captionMaxSessions) {
      e['waits'] = 'more than $captionMaxSessions caption sessions';
    }
    out.add(e);
  }
  return out;
}

/// 0.51.0 (P17): tracks.py make_plan's `subtitles`: every subtitle track of [res] as the master carries it: action
/// (copy, srt or drop), language, title (its own, else the language's name with ' SDH', ' (forced)', ' AD'), kind,
/// status, flags (default, hearing_impaired, forced, descriptions), the charset of a file that is not UTF-8,
/// for_version (rules 1.11) and master_stream (its place among the kept ones).
List<Map<String, Object?>> planSubtitles(FilmRecognition res, TrackRules rules) {
  final codecs = rules.subtitleCodecs;
  final copy = rules.strings(codecs['copy_to_mkv']), conv = rules.strings(codecs['convert_to_srt']);
  const suffix = {'sdh': ' SDH', 'forced': ' (forced)', 'full': '', 'ad': ' AD', 'easy': ' (Easy)', 'easy_ad': ' (Easy, AD)'};
  final subs = <Map<String, Object?>>[];
  for (final s in res.subtitles) {
    final action = copy.contains(s.codec) ? 'copy' : (conv.contains(s.codec) ? 'srt' : 'drop');
    final lang = s.language;
    final e = rules.langEntry(lang);
    var title = s.tags['title'] ?? '';
    if (title.isEmpty) {
      final base = lang == 'ell' ? '${e?.el}' : (e?.en ?? 'Subtitles');
      title = base + (suffix[s.kind] ?? '');
      if (lang == null) title = 'Subtitles (language unknown)${s.kind == 'full' ? '' : suffix[s.kind] ?? ''}';
    }
    final flags = [
      for (final f in s.flags) if (f == 'default') f,
      if (s.kind == 'sdh') 'hearing_impaired',
      if (s.kind == 'forced') 'forced',
      if (s.kind == 'ad' || s.kind == 'easy_ad') 'descriptions', // rules 1.10: an audio-description script (1.15: the easy one too)
    ];
    subs.add({
      'label': s.label,
      'source': s.source,
      'file': s.file,
      'stream': s.stream,
      'codec': s.codec,
      'action': action,
      'language': lang,
      'title': title,
      'kind': s.kind,
      'status': s.status,
      'flags': flags,
      'charset': s.utf8 == false ? subtitleCharset(s.encoding ?? 'cp1253', rules) : null,
      'for_version': s.forVersion,
    });
  }
  var k = 0;
  for (final s in subs) {
    s['master_stream'] = s['action'] != 'drop' ? k : null;
    if (s['action'] != 'drop') k++;
  }
  return subs;
}

/// The live mapping (ADR-0019 point 4, tracks.json `live`): mpv's `--lavfi-complex` for playing the
/// delivery file itself, the same filters as the mono8 master.
class LiveMapping {
  const LiveMapping(
      {required this.lavfiComplex,
      required this.audioFiles,
      required this.audioChannels,
      required this.usbLayout,
      required this.gains,
      this.about = '',
      this.audioFilesInfo = const []});

  factory LiveMapping.fromJson(Map<Object?, Object?> j) => LiveMapping(
        lavfiComplex: '${j['lavfi_complex'] ?? ''}',
        audioFiles: [for (final f in (j['audio_files'] is List ? j['audio_files']! as List : const [])) '$f'],
        audioChannels: '${j['audio_channels'] ?? '7.1'}',
        usbLayout: '${j['usb_layout'] ?? 'pairs'}',
        gains: j['gains'] == true,
        about: '${j['about'] ?? ''}',
        audioFilesInfo: [
          for (final x in (j['audio_files_info'] is List ? j['audio_files_info']! as List : const []))
            if (x is Map) AudioFileRate.fromJson(x),
        ],
      );

  /// `[aidN]` in (mpv's audio track N), `[ao]` out.
  final String lavfiComplex;

  /// Extra files to load with `--audio-files`, in order (their tracks get the next aids).
  final List<String> audioFiles;

  /// `7.1` or `quad`.
  final String audioChannels;
  final String usbLayout;

  /// The gains to the film's level are in it.
  final bool gains;
  final String about;

  /// 0.52.1 (P19), rules 1.12: each [audioFiles] entry's rate and channels (tracks.json `audio_files_info`; empty in
  /// an older file).
  final List<AudioFileRate> audioFilesInfo;

  Map<String, Object?> toJson() => {
        'lavfi_complex': lavfiComplex,
        'audio_files': audioFiles,
        'audio_files_info': [for (final x in audioFilesInfo) x.toJson()],
        'audio_channels': audioChannels,
        'usb_layout': usbLayout,
        'gains': gains,
        'about': about,
      };
}

/// 0.52.1 (P19), rules 1.12: an audio file of the live mapping (loaded with --audio-files) with its rate, as
/// tracks.json's `live.audio_files_info` names it; [rateOk] true at 48000 Hz, false at another rate, null when unknown.
class AudioFileRate {
  const AudioFileRate({required this.file, this.sampleRate, this.channels, this.rateOk});

  factory AudioFileRate.fromJson(Map<Object?, Object?> j) => AudioFileRate(
        file: '${j['file'] ?? ''}',
        sampleRate: (j['sample_rate'] as num?)?.toInt(),
        channels: (j['channels'] as num?)?.toInt(),
        rateOk: j['rate_ok'] is bool ? j['rate_ok']! as bool : null,
      );

  final String file;
  final int? sampleRate;
  final int? channels;
  final bool? rateOk;

  Map<String, Object?> toJson() => {'file': file, 'sample_rate': sampleRate, 'channels': channels, 'rate_ok': rateOk};
}

/// A film's plan: [versions] in USB order; [slots] = the first four (the Auracast broadcasts).
class TrackPlan {
  TrackPlan({
    required this.channels,
    required this.usbLayout,
    required this.hallLanguage,
    required this.priority,
    required this.versions,
    required this.auracastCount,
    required this.unplaced,
    required this.unplacedReasons,
    required this.problems,
    required this.conflicts,
    required this.ok,
    required this.inputs,
    required this.cinema,
    required this.loudness,
    this.master,
  });

  final int channels;

  /// pairs, mono8 or mono4.
  final String usbLayout;
  final String hallLanguage;

  /// The priority entries in order.
  final List<String> priority;
  final List<PlanSlot> versions;
  final int auracastCount;

  /// The audio tracks no version carries, and why (the same order).
  final List<RecognisedTrack> unplaced;
  final List<String> unplacedReasons;
  final List<String> problems;
  final List<String> conflicts;

  /// Every Auracast broadcast decided and no problem.
  final bool ok;

  /// The film (and extra audio files).
  final List<String> inputs;
  final List<Map<String, Object?>> cinema;
  final PlanLoudness loudness;

  /// The master the plan is for (tracks.py --master): measured gains are then applied.
  final String? master;
  final warnings = <String>[];

  /// The live mapping; null while an Auracast broadcast is not decided.
  LiveMapping? live;

  /// 0.52.1 (P19), rules 1.12: the rate of each extra audio file ([inputs] after the film) for the live mapping.
  final audioFilesInfo = <AudioFileRate>[];

  /// 0.51.0 (P17, ADR-0036): the film's Sound plan (stereo pairs and the places they move the versions to) for the live
  /// mapping; null = every version mono at its position ([applySoundPlan]).
  SoundPlan? sound;

  /// Rules 1.4 (ADR-0022): the venue and festival language the names were made with; null before 1.4.
  PlanNaming? naming;

  /// 0.51.0 (P17): the subtitle tracks as the master carries them ([planSubtitles], tracks.py's `subtitles`) and,
  /// rules 1.11, the caption sessions for the phones ([captionSessions], tracks.py's `caption_sessions`; empty before
  /// 1.11).
  var subtitles = <Map<String, Object?>>[];
  var captionSessions = <Map<String, Object?>>[];

  /// The hub's output layout (tracks.py `layout`): 7.1, quad or mono16's places.
  String get layout => outLayout(channels);

  /// The Auracast broadcasts (film-tracks/1's `slots`).
  List<PlanSlot> get slots => versions.take(auracastCount).toList();

  /// The version named [name], or null (0.57.1 L: a film without an original has no INT unless it is pinned there).
  PlanSlot? slot(String name) => versions.where((s) => s.slot == name).firstOrNull;

  /// The version at position [n] (1-based), or null.
  PlanSlot? at(int n) => versions.where((v) => v.n == n).firstOrNull;
}

class _Prop {
  _Prop(this.entry, this.track, this.status, this.reasons, this.repeat, this.slot, this.legacySlot, this.ties, {this.pinned = false});

  final String entry;
  final RecognisedTrack track;
  final String status;
  final List<String> reasons;
  final bool repeat;
  final String slot;
  final String? legacySlot;
  final List<RecognisedTrack> ties;
  final bool pinned;
}

String _lang2(String? lang, TrackRules rules) {
  final e = rules.langEntry(lang);
  final l = lang ?? '';
  return (e?.one ?? (l.length >= 2 ? l.substring(0, 2) : l)).toUpperCase();
}

String _statusOf(RecognisedTrack a) => const {'sure': 'ok', 'likely': 'proposal', 'guess': 'guess', 'conflict': 'conflict'}[a.status] ?? 'guess';

String _stripDashes(String s) => s.replaceAll(RegExp(r'^-+|-+$'), '');

/// mpv's audio track id of (input, stream): the film's tracks first, then each extra file's (loaded
/// with --audio-files in order).
int Function(int, int) _aids(FilmRecognition res) {
  final count = <int, int>{};
  for (final a in res.audio) {
    if (a.channel == null) count[a.input ?? 0] = math.max(count[a.input ?? 0] ?? 0, a.stream + 1);
  }
  final first = <int, int>{};
  var k = 1;
  for (final inp in count.keys.toList()..sort()) {
    first[inp] = k;
    k += count[inp]!;
  }
  return (inp, st) => (first[inp] ?? 1) + st;
}

VersionSource _source(RecognisedTrack a, int Function(int, int) aid) => VersionSource(
    input: a.input ?? 0,
    stream: a.stream,
    channel: a.channel,
    pick: a.pick,
    channels: a.srcChannels ?? a.channels,
    aid: aid(a.input ?? 0, a.stream));

/// tracks.py `_proposals`: the versions the priority list proposes, in order.
List<_Prop> _proposals(List<RecognisedTrack> audio, List<RecognisedTrack> usable, TrackRules rules, String hall,
    Map<int, RecognisedTrack> pins, Set<(int?, int, int?)> used) {
  final vp = rules.versionPriority;
  final out = <_Prop>[];
  for (final entry in (vp['order'] as List? ?? const []).cast<Map<String, Object?>>()) {
    final lang = entry['language'] == 'hall' ? hall : entry['language'] as String?;
    final pref = entry['prefer_language'] == 'hall' ? hall : entry['prefer_language'] as String?;
    var mx = (entry['max'] as num?)?.toInt() ?? 1;
    final rolesTaken = <String>{};
    final lp = _legacyPosition[entry['id']];
    if (lp != null && pins.containsKey(lp)) {
      mx -= 1; // -Int/-El/-Ad/-Kids replace this entry's first version
      rolesTaken.add(pins[lp]!.role);
    }
    final roles = rules.strings(entry['roles']);
    final cands = <(int, int, double, int, RecognisedTrack, bool)>[];
    for (var ri = 0; ri < roles.length; ri++) {
      for (final a in usable) {
        if (a.role != roles[ri] || (lang != null && a.language != lang)) continue;
        var repeat = false;
        if (used.contains(a.key)) {
          final placedOriginal = out.any((p) => identical(p.track, a) && !p.repeat) || pins.values.any((x) => identical(x, a));
          if (!(entry['repeat_original'] == true && roles[ri] == 'original' && placedOriginal)) continue;
          repeat = true;
        }
        cands.add((ri, pref == null || a.language == pref ? 0 : 1, -a.confidence, audio.indexOf(a), a, repeat));
      }
    }
    cands.sort((x, y) {
      var c = x.$1.compareTo(y.$1);
      if (c == 0) c = x.$2.compareTo(y.$2);
      if (c == 0) c = x.$3.compareTo(y.$3);
      return c != 0 ? c : x.$4.compareTo(y.$4);
    });
    final taken = <(int, int, double, int, RecognisedTrack, bool)>[];
    final onePerRole = entry['one_per_role'] == true;
    for (final c in cands) {
      if (taken.length >= mx) break;
      final (ri, pl, _, _, a, repeat) = c;
      if (taken.any((t) => identical(t.$5, a)) || (onePerRole && rolesTaken.contains(a.role))) continue;
      var ties = <RecognisedTrack>[];
      if (mx == 1 || onePerRole) {
        ties = [for (final d in cands) if (d.$1 == ri && d.$2 == pl && !identical(d.$5, a) && !d.$6 && d.$5.role == a.role) d.$5];
      }
      taken.add(c);
      rolesTaken.add(a.role);
      final status = ties.isNotEmpty ? 'conflict' : _statusOf(a);
      var reasons = [...a.reasons];
      if (repeat) reasons = ["the film is in ${rules.nameEn(a.language)}: the original again, for the hall's language"];
      if (ties.isNotEmpty) reasons.add('also possible: ${ties.map((t) => t.label).join(', ')}');
      // The name: from the role (CLEAR, EASY, FR ...); the access entry's first version keeps the old
      // name KIDS when it lands on the old KIDS position (makePlan).
      final roleSlots = (entry['role_slots'] as Map?)?.cast<String, Object?>() ?? const {};
      final lg = _lang2(entry['language'] != null ? lang : a.language, rules);
      var name = _stripDashes(((roleSlots[a.role] as String?) ?? (entry['slot'] as String?) ?? a.role.toUpperCase()).replaceAll('{LANG}', lg));
      if (name.isEmpty) name = a.role.toUpperCase();
      final legacy = entry['id'] == 'access' && taken.length == 1 && !pins.containsKey(lp) ? entry['slot'] as String? : null;
      out.add(_Prop(entry['id']! as String, a, status, reasons, repeat, name, legacy, ties));
      if (!repeat) used.add(a.key);
      for (final t in ties) {
        used.add(t.key); // a tie is for the operator: neither goes elsewhere on its own
      }
    }
  }
  return out;
}

/// tracks.py's make_plan for [res]: which version goes to which broadcast and USB channel.
///
/// [overrides]: the operator's positions (`INT`, `EL`, `AD`, `KIDS` or `V1`..`V8` -> a [TrackPin]).
/// [fillMissing]: an Auracast broadcast without a version carries the original. [acceptProposals]:
/// probable tracks are used. [onlySet]: only the operator's positions. [layout]: pairs, mono8 (8
/// channels) or mono4; null = the card's default. [hall]: the hall's language (the rules' default).
///
/// 0.41.0 (P12h): [auracastMost] caps the Auracast positions below the rules' (`auracast_by_layout`: mono16 8,
/// tracks.py's plan for a future hub): the player passes [hubBroadcastsMost], the broadcasts Inclusia has, so a
/// 16-version film's versions 5..16 are phone-only streams as the hub's profile routes them (null: the rules',
/// tracks.py's parity).
///
/// 0.49.0 (P15): [repeatOnlyWithRoom]: the original again for the hall's language only while a channel is free
/// (null: the rules' `version_priority.repeat_only_with_room`, absent = true).
TrackPlan makePlan(FilmRecognition res, TrackRules rules,
    {int channels = 8,
    Map<String, TrackPin> overrides = const {},
    bool fillMissing = false,
    bool acceptProposals = false,
    String? master,
    String? layout,
    String? hall,
    bool onlySet = false,
    bool compress = true,
    String? venue,
    String? festival,
    Map<int, String> downmix = const {},
    int? auracastMost,
    bool? repeatOnlyWithRoom}) {
  final lay = usbLayoutFor(channels, layout);
  final (chans, npos) = usbLayouts[lay]!;
  final vp = rules.versionPriority;
  final byLayout = vp['auracast_by_layout'];
  final aur = math.min(
      math.min(((byLayout is Map ? byLayout[lay] : null) as num? ?? (vp['auracast'] as num?) ?? 4).toInt(), npos), auracastMost ?? npos);
  final hallLang = hall ?? vp['hall_language'] as String? ?? 'ell';
  final audio = res.audio;
  final aid = _aids(res);
  final problems = <String>[];
  final unplacedWhy = <(int?, int, int?), String>{};
  // The operator's positions.
  final pins = <int, RecognisedTrack>{};
  final pinRefusals = <int, String>{};
  for (final e in overrides.entries) {
    final slot = e.key;
    final pos = positionNames.contains(slot) ? positionNames.indexOf(slot) : int.parse(slot.substring(1)) - 1;
    if (pos >= npos) {
      problems.add('$slot: the $lay layout has $npos positions (-Layout mono8 has 8)');
      continue;
    }
    final (input: inp, stream: st, channel: ch) = e.value;
    var match = [for (final a in audio) if ((a.input ?? 0) == inp && a.stream == st && a.channel == ch) a];
    if (match.isEmpty && ch != null) {
      match = [for (final a in audio) if ((a.input ?? 0) == inp && a.stream == st && a.channel == null) a.channelOf(ch)];
      if (match.isNotEmpty && (match[0].channels ?? 0) < ch) match = [];
    }
    if (match.isEmpty) {
      final opt = positionOption(pos + 1);
      pinRefusals[pos] = '${opt.endsWith('=') ? opt.substring(0, opt.length - 1) : opt} $st: there is no audio stream $st'
          '${ch != null ? ' with a channel $ch' : ''}';
    } else {
      pins[pos] = match[0];
    }
  }
  final used = {for (final a in pins.values) a.key};
  final usable = [
    for (final a in audio)
      if (const ['sure', 'likely', 'guess', 'conflict'].contains(a.status) && a.role != 'unknown') a,
  ];
  final props = onlySet ? <_Prop>[] : _proposals(audio, usable, rules, hallLang, pins, used);
  // 0.49.0 (P15, the screening test of 2026-10-28: Greek on two channels, Ukrainian on none): the original again
  // for the hall's language only while a channel is free; never a version twice while another has no channel.
  // (the rules' version_priority.repeat_only_with_room, absent = on; tracks.py of rules 1.9 and older repeats it
  // always: its parity tests pass false until media's rules carry the key)
  final onlyWithRoom = repeatOnlyWithRoom ?? (vp['repeat_only_with_room'] as bool? ?? true);
  if (onlyWithRoom && props.any((p) => p.repeat)) {
    // A version the priority list's maxima left out (the 'other' entry's 14 for a film with an original and 15 dubs)
    // takes the repeat's channel; so does any version when the channels are full.
    final other = (vp['order'] as List? ?? const []).cast<Map<String, Object?>>().where((e) => e['id'] == 'other').firstOrNull;
    final otherRoles = rules.strings(other?['roles']);
    final left = [for (final a in usable) if (!used.contains(a.key) && otherRoles.contains(a.role)) a];
    final full = props.where((p) => !p.repeat).length + pins.length >= npos;
    if (left.isNotEmpty || full) {
      final repeats = props.where((p) => p.repeat).length;
      props.removeWhere((p) => p.repeat);
      final roleSlots = (other?['role_slots'] as Map?)?.cast<String, Object?>() ?? const {};
      for (final a in left.take(repeats)) {
        var name = _stripDashes(((roleSlots[a.role] as String?) ?? a.role.toUpperCase()).replaceAll('{LANG}', _lang2(a.language, rules)));
        if (name.isEmpty) name = a.role.toUpperCase();
        props.add(_Prop('other', a, _statusOf(a), [...a.reasons, 'placed instead of the original again: every version gets a channel first'],
            false, name, null, const []));
        used.add(a.key);
      }
    }
  }
  final versions = List<_Prop?>.filled(npos, null);
  for (final e in pins.entries) {
    final a = e.value;
    versions[e.key] = _Prop('operator', a, 'ok', ['the operator chose ${a.label}', if (a.role != 'unknown') '(the recogniser: ${a.role}, ${a.status})'], false,
        positionNames[e.key], null, const [],
        pinned: true);
  }
  for (final p in props) {
    int? free;
    for (var i = 0; i < npos; i++) {
      if (versions[i] == null && !pinRefusals.containsKey(i)) {
        free = i;
        break;
      }
    }
    final a = p.track;
    if (free == null) {
      if (!p.repeat) unplacedWhy[a.key] = 'no room: the $lay layout carries $npos versions${lay == 'pairs' ? ' (-Layout mono8 carries 8)' : ''}';
      continue;
    }
    if (free >= aur && !(p.status == 'ok' || p.status == 'proposal' && acceptProposals)) {
      if (!p.repeat) {
        final what = const {'proposal': 'only probably', 'guess': 'only a guess', 'conflict': 'a conflict'}[p.status] ?? p.status;
        unplacedWhy[a.key] =
            '$what (${a.role}, ${a.confidence.toStringAsFixed(2)}): not placed on a phone-only stream by itself; add it with ${pinHint(free + 1, a)}';
      }
      continue;
    }
    versions[free] = p;
  }
  // Names: positions the operator pinned or left empty keep the old position names; the others come
  // from the priority entry (INT, EL, AD, KIDS for the usual versions; CLEAR, COMM, FR ... the rest).
  final names = <String>{};
  final out = <PlanSlot>[];
  final compressRoles = rules.strings(vp['compress_roles']);
  for (var i = 0; i < npos; i++) {
    final p = versions[i];
    if (p == null && i >= aur) {
      if (pinRefusals.containsKey(i)) problems.add(pinRefusals[i]!);
      continue;
    }
    String name;
    if (p == null) {
      name = names.contains(positionNames[i]) ? 'V${i + 1}' : positionNames[i];
    } else if (p.legacySlot != null && _legacyPosition[p.entry] == i) {
      name = p.legacySlot!;
    } else {
      name = p.slot;
    }
    final base = name;
    var k = 2;
    while (names.contains(name)) {
      name = '$base$k';
      k++;
    }
    names.add(name);
    final v = PlanSlot(name, usbOf(lay, i + 1), n: i + 1, auracast: i < aur, phone: i >= aur ? i - aur + 1 : null);
    final opt = positionOption(i + 1);
    final optName = opt.endsWith('=') ? opt.substring(0, opt.length - 1) : opt;
    if (pinRefusals.containsKey(i)) {
      v.refusal = pinRefusals[i];
    } else if (p == null) {
      final have = versions.where((x) => x != null).length;
      v.reasons.add('no more versions in the film for this broadcast ($have placed)');
      if (!fillMissing) {
        v.refusal = 'no track for $name (${v.reasons.join('; ')}): give $optName <stream>, or -FillMissing to put the original there';
      }
    } else {
      final a = p.track;
      v
        ..track = a
        ..status = p.status
        ..priority = p.entry;
      v.reasons.addAll(p.reasons);
      if (p.pinned) {
        v.use = (input: a.input ?? 0, stream: a.stream, how: 'operator', channel: a.channel);
      } else if (p.status == 'ok') {
        v.use = (input: a.input ?? 0, stream: a.stream, how: 'ok', channel: a.channel);
      } else if (p.status == 'proposal' && acceptProposals) {
        v.use = (input: a.input ?? 0, stream: a.stream, how: 'proposal accepted', channel: a.channel);
      } else if (p.status == 'proposal') {
        v.refusal = '${a.label} is only probably ${a.role} (${a.confidence.toStringAsFixed(2)}: ${v.reasons.join('; ')}): '
            'confirm with ${pinHint(i + 1, a)}, or -AcceptProposals';
      } else if (p.status == 'guess') {
        v.refusal = 'for $name there is only a guess, ${a.label} (${a.role}: ${v.reasons.join('; ')}): give $optName <stream>';
      } else {
        final confl = [for (final x in audio) if (x.label == a.label) ...x.conflicts];
        v.refusal = 'conflict for $name (${[...v.reasons, ...confl].join('; ')}): give $optName <stream>';
      }
      v.source = _source(a, aid);
      final role = a.role != 'unknown' ? a.role : slotRole[positionNames[i]];
      v.compress = compress && compressRoles.contains(role);
      if (p.repeat) v.sameAs = out.where((x) => x.track != null && x.track!.key == a.key).firstOrNull?.n;
      if (v.use != null) {
        if (a.role == 'original' && p.repeat) {
          final b = broadcastFor('dub', a.language, rules);
          v.broadcast = b.copyWith(
              programInfo: '${rules.langEntry(a.language)?.en ?? a.language} version',
              el: 'Πρωτότυπη εκδοχή (${rules.langEntry(a.language)?.el ?? a.language})');
        } else {
          final r = a.role != 'unknown' ? a.role : slotRole[positionNames[i]] ?? 'original';
          v.broadcast = broadcastFor(r == 'narration' ? 'ad' : r, a.language, rules); // rules 1.11: an AD voice stem
        }
      }
    }
    out.add(v);
  }
  // The original: the version at position 1 when it is decided.
  final first = out[0];
  if (fillMissing && first.use != null) {
    for (final v in out) {
      if (v.status == 'missing' && v.use == null && v.auracast && v.refusal == null) {
        v
          ..use = (input: first.use!.input, stream: first.use!.stream, how: 'filled from INT', channel: first.use!.channel)
          ..track = first.track
          ..source = first.source
          ..priority = 'filled'
          ..sameAs = 1
          ..filled = true
          ..broadcast = first.broadcast!.copyWith(name: 'Cinema ${v.slot}', programInfo: '${first.broadcast!.programInfo} (no own version)');
        v.reasons.add('-FillMissing: this broadcast carries the original');
      }
    }
  }
  // A voice stem (VI-N, an AD delivered as the describer's voice alone) is mixed over the original.
  for (final v in out) {
    if (v.use != null && v.track!.stem && v.priority != 'filled') {
      if (first.use != null && !identical(first, v) && first.track!.role == 'original') {
        v
          ..stemOver = first.slot
          ..bed = first.source
          ..source = v.source!.copyWith(channels: 2);
        v.reasons.add('a voice-only stem: mixed over the original, which dips gently under the voice');
      } else {
        problems.add('${v.track!.label} is a voice-only stem, but the original is not decided: it cannot be mixed');
      }
    }
  }
  // Rules 1.4 (ADR-0022): every decided version's name and program info from its language. 0.54.0 (P24), rules 1.13: named
  // after the stems are placed (tracks.py make_plan): a stem mixed over the original is named by its role's words.
  final naming = namingOf(rules) == null ? null : nameVersions(out, rules, venue: venue, festival: festival);
  // The cinema downmix of every 5.1 / 7.1 version (tracks.py `set_downmix`, media/wavpack-16): the
  // operator's choice by position ([downmix], 0-based), else the role's default.
  for (final v in out) {
    setDownmix(v, downmix[v.n - 1]);
  }
  final placed = {for (final v in out) if (v.track != null) v.track!.key};
  final unplaced = <RecognisedTrack>[];
  final reasons = <String>[];
  for (final a in audio) {
    if (placed.contains(a.key)) continue;
    var why = unplacedWhy[a.key];
    if (why == null) {
      // rules 1.11: a master's layout stream, music and effects, an AD narration next to the full AD
      final fullAd = [for (final t in audio) if (t.role == 'ad' && t.language == a.language && placed.contains(t.key)) t];
      if (a.layoutSplit) {
        why = "a master's layout stream: read as the versions its title maps (rules 1.11)";
      } else if (a.role == 'me') {
        why = 'music and effects (M&E, international sound): a stem for dubbing, not a listening version';
      } else if (a.role == 'narration' && fullAd.isNotEmpty) {
        why = 'the AD narration alone (a stem): the film has its full AD (${fullAd[0].label}), which is the AD version';
      } else if (a.role == 'unknown') {
        why = 'its role is not known: place it with ${npos > 4 ? '-Set V5=0:' : '-Kids '}<stream> if it is a version';
      } else if (versions.any((v) => v != null && v.ties.any((t) => t.key == a.key))) {
        why = 'a conflict with another track for the same broadcast';
      } else if (versions.any((v) => v != null && v.pinned)) {
        why = 'the operator chose other tracks';
      } else if (a.status == 'unknown') {
        why = 'not recognised';
      } else {
        why = 'not decided (${a.status})';
      }
    }
    unplaced.add(a);
    reasons.add(why);
  }
  final lc = rules.loudness;
  final plan = TrackPlan(
    channels: chans,
    usbLayout: lay,
    hallLanguage: hallLang,
    priority: [for (final e in (vp['order'] as List? ?? const []).cast<Map<String, Object?>>()) e['id']! as String],
    versions: out,
    auracastCount: aur,
    unplaced: unplaced,
    unplacedReasons: reasons,
    problems: problems,
    conflicts: res.conflicts,
    ok: out.where((v) => v.auracast).every((v) => v.use != null) && problems.isEmpty && pinRefusals.isEmpty,
    inputs: res.inputs.isNotEmpty ? res.inputs : [res.file],
    cinema: res.cinema,
    loudness: PlanLoudness(
        targetLufs: (lc['target_lufs'] as num? ?? -23.0).toDouble(),
        truePeakDbtp: (lc['true_peak_dbtp'] as num? ?? -2.0).toDouble(),
        reference: lc['reference_role'] as String? ?? 'original'),
    master: master,
  );
  // rules 1.12: each extra audio file's rate (tracks.py live_mapping's audio_files_info: its first whole track)
  for (var k = 1; k < plan.inputs.length; k++) {
    final a = res.audio.where((x) => x.input == k && x.channel == null).firstOrNull;
    final sr = a == null || a.sampleRate == 0 ? null : a.sampleRate;
    plan.audioFilesInfo.add(AudioFileRate(file: plan.inputs[k], sampleRate: sr, channels: a?.channels, rateOk: rateOk(sr)));
  }
  if (naming != null) {
    plan.naming = naming.$1;
    plan.warnings.addAll(naming.$2);
  }
  plan.subtitles = planSubtitles(res, rules);
  if (rules.since111) plan.captionSessions = planCaptionSessions(plan.subtitles);
  plan.live = liveMapping(plan, rules);
  return plan;
}

// ---- the filter graph of a version: the mono8 master, the live mapping, the loudness measurement ----------

/// Python's `('%.4f' % x).rstrip('0').rstrip('.')` (tracks.py `_num`).
String graphNumber(num? x) {
  if (x == null) return '0';
  var s = x.toDouble().toStringAsFixed(4);
  s = s.replaceFirst(RegExp(r'0+$'), '');
  if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  return s;
}

String _gainChain(PlanSlot v, TrackPlan plan, bool live) {
  final lo = v.loudness;
  final gain = live ? lo?.gainToFilm : lo?.gainToTarget;
  if (gain == null) return '';
  final tp = plan.loudness.truePeakDbtp;
  var chain = ',volume=${graphNumber(gain)}dB';
  if (lo!.truePeak != null && lo.truePeak! + gain > tp) {
    // Sample-peak limiter 1 dB under the true-peak limit (prepare_film.ps1's).
    chain += ',alimiter=limit=${graphNumber(math.pow(10, (tp - 1) / 20))}:attack=5:release=50:level=disabled:latency=1';
  }
  return chain;
}

String _place(String names) {
  final n = names.split('+');
  return 'channelmap=map=${[for (var k = 0; k < n.length; k++) '$k-${n[k]}'].join('|')}:channel_layout=$names';
}

/// tracks.py `version_chain`: version [v]'s filters from its source to its mono (or, layout `pairs`,
/// its stereo pair), before the gain: the channel pick, the stem mix over the original (automatic
/// ducking), the downmix, the compressor. [take] gives a source's input label.
String versionChain(PlanSlot v, int k, String Function(VersionSource) take, String layout, TrackRules rules,
    {bool mono = true, bool? compress}) {
  final src = v.source!;
  final pick = src.pick != null ? '${src.pick},' : '';
  String head;
  int ch;
  if (v.bed != null) {
    final bed = v.bed!;
    final sm = rules.stemMix;
    const f = 'aformat=sample_fmts=fltp:channel_layouts=stereo,aresample=48000';
    final b = take(bed);
    final s = take(src);
    // P11u: a 5.1 or 7.1 original under the voice gets the standard downmix (with its limiter)
    final bedPan = v.downmix == null ? null : downmixPan(bed.channels, 'standard');
    final fb = bedPan == null ? f : 'aformat=sample_fmts=fltp,$bedPan,$downmixLimiter,aresample=48000';
    head = '$b${bed.pick != null ? '${bed.pick},' : ''}$fb[sm$k];$s$pick$f,asplit[sk$k][sn$k];[sm$k][sk$k]sidechaincompress='
        'threshold=${graphNumber(sm['threshold'] as num? ?? 0.0126)}:ratio=${graphNumber(sm['ratio'] as num? ?? 2)}:'
        'attack=${graphNumber(sm['attack_ms'] as num? ?? 50)}:release=${graphNumber(sm['release_ms'] as num? ?? 800)}[sd$k];'
        '[sd$k][sn$k]amix=inputs=2:normalize=0:duration=first,';
    ch = 2;
  } else {
    head = take(src) + pick;
    ch = src.channels ?? 2;
  }
  // P11u: a 5.1 or 7.1 source's explicit downmix to stereo, its limiter after it ([downmixPan])
  final pan = v.bed != null || v.downmix == null ? null : downmixPan(ch, v.downmix!);
  final stereo = pan == null ? null : 'aformat=sample_fmts=fltp,$pan,$downmixLimiter';
  String chain;
  if (mono || layout != 'pairs') {
    chain = ch == 1
        ? 'aformat=sample_fmts=fltp:channel_layouts=mono'
        : (stereo != null ? '$stereo,pan=mono|c0=0.5*c0+0.5*c1' : 'aformat=sample_fmts=fltp:channel_layouts=stereo,pan=mono|c0=0.5*c0+0.5*c1');
  } else {
    chain = ch == 1 ? 'pan=stereo|c0=c0|c1=c0' : (stereo ?? 'aformat=channel_layouts=stereo');
  }
  if (compress ?? v.compress) chain += ',$compressor';
  return head + chain;
}

/// Input labels per source (an asplit when one source feeds several versions): the versions, the
/// asplit parts, and `take`.
(List<PlanSlot>, List<String>, String Function(VersionSource)) _labels(TrackPlan plan, bool live,
    {bool measure = false, PlanSlot? again}) {
  final vs = [for (final v in plan.versions) if (v.use != null && v.source != null && (!measure || v.sameAs == null)) v];
  final uses = <(int, int), List<VersionSource>>{};
  // 0.54.0 (P24): [again] (the copy layout's hall pair) reads its sources once more
  for (final v in [...vs, ?again]) {
    for (final s in [v.source!, if (v.bed != null) v.bed!]) {
      uses.putIfAbsent((s.input, s.stream), () => []).add(s);
    }
  }
  final parts = <String>[];
  final pool = <(int, int), List<String>>{};
  for (final e in uses.entries) {
    final (inp, st) = e.key;
    final lab = live ? '[aid${e.value.first.aid}]' : '[$inp:a:$st]';
    if (e.value.length == 1) {
      pool[e.key] = [lab];
    } else {
      final outs = [for (var j = 0; j < e.value.length; j++) '[i${inp}_${st}_$j]'];
      parts.add('${lab}asplit=${e.value.length}${outs.join()}');
      pool[e.key] = outs;
    }
  }
  return (vs, parts, (s) => pool[(s.input, s.stream)]!.removeAt(0));
}

/// The end of the mono8 and mono16 masters' graph (tracks.py `MASTER_END`, media/wavpack-16): 32-bit
/// samples for the WavPack 24-bit master (the encoder keeps the top 24 bits; no dither).
const masterEnd = ',asetnsamples=n=1024:p=0,aresample=48000:osf=s32[a]';

/// tracks.py `build_graph`: the filter graph for the mono8 master (`master`: ffmpeg -filter_complex,
/// inputs `[i:a:s]`, output `[a]`), the live mapping (`live`: mpv --lavfi-complex, inputs `[aidN]`,
/// output `[ao]`) or the loudness measurement (`measure`: ebur128@vN per version, output `[o]`).
String? buildGraph(TrackPlan plan, TrackRules rules, {String target = 'master'}) {
  final live = target == 'live';
  final layout = plan.usbLayout;
  // 0.54.0 (P24): the copy layout's hall pair: the Original (position 1) once more, in stereo on USB 1+2
  final hallV = layout == 'hall16c' && target != 'measure'
      ? plan.versions.where((v) => v.n == 1 && v.use != null && v.source != null).firstOrNull
      : null;
  final (vs, parts, take) = _labels(plan, live, measure: target == 'measure', again: hallV);
  if (target == 'measure') {
    final outs = <String>[];
    for (var k = 0; k < vs.length; k++) {
      final v = vs[k];
      final src = v.source!;
      final n = v.n;
      if (v.bed == null && (src.channels ?? 2) == 2) {
        // Stereo: also the side (L-R)/2 (two languages on L and R, opposite phase).
        final head = versionChain(v, k, take, layout, rules, compress: false);
        final split = head.replaceFirst('aformat=sample_fmts=fltp:channel_layouts=stereo,pan=mono|c0=0.5*c0+0.5*c1',
            'aformat=sample_fmts=fltp:channel_layouts=stereo,asplit[m$k][d$k];[m$k]pan=mono|c0=0.5*c0+0.5*c1');
        parts.add('$split${v.compress ? ',$compressor' : ''},ebur128@v$n=peak=true:framelog=verbose,aresample=48000[mv$n];'
            '[d$k]pan=mono|c0=0.5*c0-0.5*c1,ebur128@s$n=framelog=verbose,aresample=48000[ms$n]');
        outs.addAll(['[mv$n]', '[ms$n]']);
      } else {
        parts.add('${versionChain(v, k, take, layout, rules)},ebur128@v$n=peak=true:framelog=verbose,aresample=48000[mv$n]');
        outs.add('[mv$n]');
      }
    }
    if (parts.isEmpty) return null;
    final g = parts.join(';');
    if (outs.length == 1) return '${g.substring(0, g.length - outs[0].length)}[o]';
    return '$g;${outs.join()}amix=inputs=${outs.length}:duration=longest:normalize=0[o]';
  }
  final places = usbPlaces[layout]!;
  final byN = {for (final v in vs) v.n: v};
  final sound = plan.sound;
  if (live && sound != null && !sound.allMono) return _stereoLiveGraph(plan, rules, vs, parts, take, places, sound);
  if (!live && layout != 'pairs' && !isHallLayout(layout) && byN.length < places.length) {
    // A master with unused channels (tracks.py, media/wavpack-16): the used versions merged, then one
    // pan that puts each on its USB channel and leaves the others digital silence (0 x a channel).
    // Not anullsrc: an endless lavfi source next to the film's copied subtitle streams deadlocks
    // ffmpeg 7.1.
    final used = [for (var k = 0; k < places.length; k++) if (byN[k + 1] != null) k];
    for (final k in used) {
      final v = byN[k + 1]!;
      final pair = places[k].contains('+');
      parts.add('${versionChain(v, k, take, pair ? 'pairs' : layout, rules, mono: !pair)}${_gainChain(v, plan, live)},aresample=48000,'
          '${_place(places[k])}[a$k]');
    }
    final merged = '${used.map((k) => '[a$k]').join()}${used.length > 1 ? 'amerge=inputs=${used.length},' : 'anull,'}';
    final pan = 'pan=${places.join('+')}|${[for (var k = 0; k < places.length; k++) 'c$k=${used.contains(k) ? 'c${used.indexOf(k)}' : '0*c0'}'].join('|')}';
    return '${parts.join(';')};$merged$pan$masterEnd';
  }
  final outs = <String>[...?_hallPair(hallV, plan, rules, take, parts, live)];
  for (var k = 0; k < places.length; k++) {
    final v = byN[k + 1];
    if (v != null) {
      // (0.54.0, P24: a pair's place, the shared hall pair, keeps its version in stereo)
      final pair = places[k].contains('+');
      parts.add('${versionChain(v, k, take, pair ? 'pairs' : layout, rules, mono: !pair)}${_gainChain(v, plan, live)},aresample=48000,'
          '${_place(places[k])}[a$k]');
    } else {
      parts.add('anullsrc=r=48000:cl=${places[k].contains('+') ? 'stereo' : 'mono'},${_place(places[k])}[a$k]');
    }
    outs.add('[a$k]');
  }
  final end = live ? '[ao]' : masterEnd;
  return '${parts.join(';')};${outs.join()}amerge=inputs=${outs.length}$end';
}

/// 0.54.0 (P24): the copy layout's hall pair ([hallV], the Original, null in every other layout): its chain once more in
/// stereo (a mono Original on both sides, a 5.1 or 7.1 one with its cinema downmix), at the film's gain, without the
/// accessibility compressor, on USB 1+2; added to [parts], its output label returned.
List<String>? _hallPair(PlanSlot? hallV, TrackPlan plan, TrackRules rules, String Function(VersionSource) take, List<String> parts, bool live) {
  if (hallV == null) return null;
  parts.add('${versionChain(hallV, 99, take, 'pairs', rules, mono: false, compress: false)}${_gainChain(hallV, plan, live)},aresample=48000,'
      '${_place(hallPairPlace)}[ahall]');
  return const ['[ahall]'];
}

/// 0.51.0 (P17, ADR-0036): the live graph with [sound]'s places: each version on its new place, a stereo one kept as a
/// pair (its left on the odd USB channel, its right on the next one; the same chain as the `pairs` layout's, before
/// the gain), every place without a version digital silence. Only for the live mapping (masters are media's).
String _stereoLiveGraph(TrackPlan plan, TrackRules rules, List<PlanSlot> vs, List<String> parts, String Function(VersionSource) take,
    List<String> places, SoundPlan sound) {
  final layout = plan.usbLayout;
  final byAt = <int, (PlanSlot, SoundDecision)>{};
  for (final v in vs) {
    final d = sound.byN[v.n];
    byAt[d?.at ?? v.n] = (v, d ?? SoundDecision(version: SoundVersion(n: v.n, slot: v.slot), stereo: false, reason: const Msg('', ''), at: v.n));
  }
  final outs = <String>[];
  for (var k = 0; k < places.length; k++) {
    final x = byAt[k + 1];
    if (x != null && x.$2.stereo && k + 1 < places.length) {
      final (v, _) = x;
      parts.add('${versionChain(v, k, take, 'pairs', rules, mono: false)}${_gainChain(v, plan, true)},aresample=48000,'
          'channelsplit=channel_layout=stereo[sl$k][sr$k];[sl$k]${_place(places[k])}[a$k];[sr$k]${_place(places[k + 1])}[a${k + 1}]');
      outs.addAll(['[a$k]', '[a${k + 1}]']);
      k++;
      continue;
    }
    if (x != null) {
      final (v, _) = x;
      parts.add('${versionChain(v, k, take, layout, rules)}${_gainChain(v, plan, true)},aresample=48000,${_place(places[k])}[a$k]');
    } else {
      parts.add('anullsrc=r=48000:cl=mono,${_place(places[k])}[a$k]');
    }
    outs.add('[a$k]');
  }
  return '${parts.join(';')};${outs.join()}amerge=inputs=${outs.length}[ao]';
}

/// 0.51.0 (P17, ADR-0036): the film's Sound plan for [plan]: its versions in the plan's order (the festival plan's
/// languages first, then the film's), each with its row's switch ([chosen], by position) and words ([labels], by position;
/// else its slot), on the card's places, with the hub's [room]. Null for a layout without places of its own (pairs, mono4:
/// every version mono where it is, as before). 0.51.1 (P17b): moved here from the dialog, so the tests call this one.
///
/// 0.54.0 (P24): none in the layouts with the hall's own pair either: the Original is the hall's stereo pair there and
/// every other version mono (a stereo pair needs its left on an odd USB channel, which the hall's pair moves: a later
/// step).
SoundPlan? soundPlanOf(TrackPlan plan, {StereoRoom room = StereoRoom.none, Map<int, SoundSwitch> chosen = const {}, Map<int, String> labels = const {}}) {
  if (!hasPhonePlaces(plan.usbLayout) || isHallLayout(plan.usbLayout)) return null;
  final places = layoutPlaces(plan.usbLayout);
  final versions = [
    for (final v in [...plan.versions]..sort((a, b) => a.n.compareTo(b.n)))
      // (a phone-only place without a version is no version)
      if (v.auracast || v.use != null)
        SoundVersion(
          n: v.n,
          slot: v.slot,
          role: v.track?.role,
          trackChannels: v.track?.channels,
          auracast: v.auracast,
          chosen: chosen[v.n],
          label: labels[v.n] ?? v.slot,
        ),
  ];
  return planSound(versions, layout: plan.usbLayout, places: places.auracast + places.phones, room: room);
}

/// 0.51.0 (P17): [plan]'s live mapping made again with [sound] (the film's Sound plan; null = every version mono at its
/// position, as before).
void applySoundPlan(TrackPlan plan, TrackRules rules, SoundPlan? sound) {
  plan.sound = sound;
  plan.live = liveMapping(plan, rules);
}

/// tracks.py `live_mapping`: mpv's --lavfi-complex for playing the delivery file itself, the same
/// filters as the mono8 master (gains to the film's level); null while an Auracast broadcast is not
/// decided.
LiveMapping? liveMapping(TrackPlan plan, TrackRules rules) {
  if (!plan.versions.where((v) => v.auracast).every((v) => v.use != null)) return null;
  final ch = outLayout(plan.channels);
  return LiveMapping(
    lavfiComplex: buildGraph(plan, rules, target: 'live')!,
    audioFiles: plan.inputs.skip(1).toList(),
    audioChannels: ch,
    usbLayout: plan.usbLayout,
    gains: plan.loudness.measured,
    audioFilesInfo: plan.audioFilesInfo,
    about: "mpv --lavfi-complex: [aidN] = mpv's audio track N (the film's tracks, then the audio_files "
        'loaded with --audio-files in order), [ao] = the $ch output for the hub (${plan.usbLayout}). The same '
        "version_chain as prepare_film's mono8 master, gains to the film's level (none when not "
        "measured), without the master's dither.",
  );
}

/// Python's `round(x, 1)` (the decimal nearest to the double's exact value; a tie, an odd multiple
/// of 0.05 that is exact, to the even tenth).
double round1(double x) {
  final q = x * 20;
  if (q == q.roundToDouble() && q.round().isOdd && (x * 4) == (x * 4).roundToDouble()) {
    final t = x * 10;
    final lo = t.floorToDouble();
    return (lo.toInt().isEven ? lo : lo + 1) / 10;
  }
  return double.parse(x.toStringAsFixed(1));
}

/// tracks.py `measure_loudness`'s reading of ffmpeg's log (the [buildGraph] `measure` run): every
/// version's EBU R128 integrated loudness and true peak, the gains to the target and to the film's
/// level, and the live mapping again (now with the gains).
void applyLoudnessLog(TrackPlan plan, TrackRules rules, String log) {
  (double?, double?) summary(String name) {
    final m = RegExp('\\[ebur128@${RegExp.escape(name)} @ [^\\]]+\\] Summary:([^\\[]*)').firstMatch(log);
    if (m == null) return (null, null);
    final i = RegExp(r'I:\s+(-?[\d.]+|-inf) LUFS').firstMatch(m[1]!);
    final p = RegExp(r'Peak:\s+(-?[\d.]+|-inf) dBFS').firstMatch(m[1]!);
    double? val(RegExpMatch? g) => g == null || g[1] == '-inf' ? null : double.parse(g[1]!);
    return (val(i), val(p));
  }

  _applyLoudness(plan, rules, (v) {
    final (i, p) = summary('v${v.n}');
    final (side, _) = summary('s${v.n}');
    return (i, p, side);
  });
}

/// A version's measured loudness as a show file keeps it (P11p): its integrated loudness (null =
/// silent) and true peak.
typedef MeasuredLoudness = ({double? lufs, double? truePeak});

/// The measured loudness of [plan]'s versions by their track (input, stream, channel): what the
/// Sound and subtitles dialog keeps, so a version moved to another broadcast keeps its gain.
Map<(int?, int, int?), MeasuredLoudness> measuredByTrack(TrackPlan plan) => {
      for (final v in plan.versions)
        if (v.use != null && v.sameAs == null && v.track != null && v.loudness != null)
          v.track!.key: (lufs: v.loudness!.lufs, truePeak: v.loudness!.truePeak),
    };

/// [measured] (by track, [measuredByTrack]) into [plan] as [applyLoudnessLog] does with ffmpeg's
/// log: the gains to the target and to the film's level, and the live mapping again. A version whose
/// track was not measured gets no gain.
void applyMeasuredLoudness(TrackPlan plan, TrackRules rules, Map<(int?, int, int?), MeasuredLoudness> measured) {
  _applyLoudness(plan, rules, (v) {
    final m = measured[v.track?.key];
    return m == null ? null : (m.lufs ?? -70.0, m.truePeak, null);
  });
}

/// tracks.py measure_loudness's arithmetic on what [read] says of each version (integrated loudness,
/// true peak, the side's loudness; null = not measured).
void _applyLoudness(TrackPlan plan, TrackRules rules, (double?, double?, double?)? Function(PlanSlot v) read) {
  final lc = plan.loudness;
  for (final v in plan.versions) {
    if (v.use == null || v.sameAs != null) continue;
    final got = read(v);
    if (got == null) continue;
    final (i, p, side) = got;
    if (i == null || i <= -69.9) {
      v.loudness = VersionLoudness(truePeak: p);
      plan.warnings.add('${v.slot} (${v.track!.label}): silent; wrong stream, or L and R in opposite phase');
      continue;
    }
    final tg = round1(lc.targetLufs - i);
    if (side != null && side >= i - 3) {
      v.loudness = VersionLoudness(lufs: round1(i), truePeak: p, gainToTarget: tg, sideLufs: round1(side));
      plan.warnings.add('${v.slot}: L and R are largely unrelated or in opposite phase (side (L-R)/2 ${side.toStringAsFixed(1)} LUFS vs mix '
          '${i.toStringAsFixed(1)} LUFS). Two languages on L and R, or a Dolby Surround (Lt/Rt) track? The mono mix puts L and R into '
          'one, and opposite-phase sound cancels. If the film has this version in 5.1 or mono, use that stream.');
    } else {
      v.loudness = VersionLoudness(lufs: round1(i), truePeak: p, gainToTarget: tg);
    }
  }
  final ref = plan.versions
      .where((v) => v.use != null && v.track != null && v.track!.role == lc.reference && v.loudness?.lufs != null)
      .firstOrNull;
  lc
    ..filmLufs = ref?.loudness!.lufs
    ..measured = true;
  // Rules 1.11: the film's gain to the festival's level, on every output alike (the Show Player applies it)
  if (rules.since111) _setFilmGain(plan, rules);
  for (final v in plan.versions) {
    if (v.sameAs != null && v.use != null) {
      final src = plan.versions.where((x) => x.n == v.sameAs).firstOrNull;
      v.loudness = src?.loudness;
    }
    final lo = v.loudness;
    if (lo == null || lo.lufs == null) continue;
    v.loudness = lo.withGainToFilm(lc.filmLufs != null ? round1(lc.filmLufs! - lo.lufs!) : 0.0);
    final applied = plan.master != null;
    v
      ..gainDb = applied ? v.loudness!.gainToTarget : v.loudness!.gainToFilm
      ..gainApplied = applied;
    if (applied && lo.truePeak != null && lo.truePeak! + lo.gainToTarget! > lc.truePeakDbtp) {
      plan.warnings.add('${v.slot}: the gain would put its peaks ${(lo.truePeak! + lo.gainToTarget! - lc.truePeakDbtp).toStringAsFixed(1)} dB '
          'over ${graphNumber(lc.truePeakDbtp)} dBTP; a limiter holds them (the version may end up slightly under the target)');
    }
  }
  plan.live = liveMapping(plan, rules);
}

/// The ffmpeg run of tracks.py `measure_loudness` on [plan]'s inputs: its log for
/// [applyLoudnessLog], or null when there is nothing to measure. Throws [StateError] when ffmpeg fails
/// or takes longer than [timeout].
Future<String?> measureLoudnessLog(String ffmpeg, TrackPlan plan, TrackRules rules, {Duration timeout = const Duration(minutes: 30)}) async {
  final graph = buildGraph(plan, rules, target: 'measure');
  if (graph == null) return null;
  final args = ['-hide_banner', '-nostdin', '-nostats', for (final p in plan.inputs) ...['-i', p], '-filter_complex', graph, '-map', '[o]', '-f', 'null', '-'];
  final proc = await Process.start(ffmpeg, args);
  final err = StringBuffer();
  final done = proc.stderr.transform(const Utf8Decoder(allowMalformed: true)).forEach(err.write);
  unawaited(proc.stdout.drain<void>());
  final int code;
  try {
    code = await proc.exitCode.timeout(timeout);
  } on TimeoutException {
    proc.kill();
    throw StateError('the loudness measurement took longer than ${timeout.inMinutes} minutes');
  }
  await done;
  if (code != 0) {
    // 0.42.0: ffmpeg's own last words (our and the player's loaded runs saw only "exit 1")
    final last = err.toString().trimRight().split('\n').lastWhere((l) => l.trim().isNotEmpty, orElse: () => '').trim();
    throw StateError('the loudness could not be measured (ffmpeg exit $code${last.isEmpty ? '' : ': $last'})');
  }
  return err.toString();
}
