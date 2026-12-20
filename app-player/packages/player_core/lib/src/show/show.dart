// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The show: what the operator plays in one show day (the design notes of the player "The show file").
///
/// Immutable values. [ShowFile] reads, checks and writes them; every object keeps the keys it
/// does not know ([extra]) so a file made by a newer app survives a save by this one.
library;

import 'dart:io';

import '../cues/cue.dart';
import '../holding/slide_config.dart';
import '../holding/slide_look.dart';
import '../projector/screen_fit.dart';
import '../remote/osc_remote.dart';
import '../sound/sound_card.dart' show CardOutputConfig;
import '../subtitles/embedded.dart';
import '../subtitles/subtitles.dart';
import '../venue/venue.dart';

/// What happens when a film reaches its end (the design notes of the player "End actions").
enum EndAction {
  /// The next item starts at once.
  next('next'),

  /// The next item is loaded, paused on its first frame.
  cueNext('cue_next'),

  /// The last frame stays on the projector.
  hold('hold'),

  /// Stop to black.
  black('black'),

  /// The holding picture (black when the show has none).
  holding('holding');

  const EndAction(this.json);

  /// The value in the show file.
  final String json;

  static EndAction? fromJson(String s) {
    for (final a in values) {
      if (a.json == s) return a;
    }
    return null;
  }
}

/// Where the sound goes.
enum AudioOutput {
  /// WASAPI exclusive to the hub's USB card (show.ps1's normal case).
  hub('hub'),

  /// No sound anywhere: rehearsals and tests (mpv --ao=null).
  none('null'),

  /// 0.42.1 (a request of 2026-10-10): one of the laptop's own outputs (speakers, headphones) for
  /// rehearsals and demos, never the kit: shared (never exclusive), stereo, the first USB channel (the first
  /// version) on both sides. `audio.device` is the output's mpv id; never Windows' default output (it may be
  /// Inclusia's card): without a device that is found mpv plays nowhere (--ao=null).
  laptop('laptop'),

  /// 0.43.0 (P12l, the decision 161 of 2026-10-17): Inclusia's card when it is connected (found by its USB
  /// ID, any channel count), else the hall output ([hall]). The app chooses at start, when the show opens and
  /// between films (never in a film, except that a film whose Inclusia card disappears moves to the hall output);
  /// the show the engine plays then says [hub] or [hall] ([AudioConfig.from] keeps [auto]).
  auto('auto'),

  /// 0.43.0 (P12l): a screening without Inclusia: the film's own sound (its main track, mpv's standard downmix to
  /// what the device takes: stereo, 5.1 or 7.1) to a sound device of the laptop (`audio.hall_output` by its
  /// Windows name, else Windows' default output; never Inclusia's card), shared mode, no lead.
  hall('hall'),

  /// 0.49.0 (P15, our item 33): ANY MULTICHANNEL SOUND CARD (WASAPI, internal or external, 2..16 outputs):
  /// exclusive, 48 kHz, the card's own layout; the film's versions (the show's USB channels, as Inclusia would get them)
  /// go to its outputs as `audio.card.routes` say (sound/sound_card.dart). No phones, no Auracast.
  card('card');

  const AudioOutput(this.json);
  final String json;

  static AudioOutput? fromJson(String s) {
    for (final a in values) {
      if (a.json == s) return a;
    }
    return null;
  }
}

/// How a timed start begins (the design notes of the player "Timed starts").
enum StartMode {
  /// At the time the screen asks for GO; the operator starts it (Space).
  go('go'),

  /// The film starts by itself at the time, from an armed state that counted down without a break.
  auto('auto');

  const StartMode(this.json);
  final String json;

  static StartMode? fromJson(String s) {
    for (final m in values) {
      if (m.json == s) return m;
    }
    return null;
  }
}

/// A calendar date (the show day), "YYYY-MM-DD".
class ShowDate {
  const ShowDate(this.year, this.month, this.day);

  final int year;
  final int month;
  final int day;

  static final _re = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  /// Parses "YYYY-MM-DD"; null when [s] is not a real date.
  static ShowDate? tryParse(String s) {
    final m = _re.firstMatch(s);
    if (m == null) return null;
    final y = int.parse(m[1]!), mo = int.parse(m[2]!), d = int.parse(m[3]!);
    final check = DateTime.utc(y, mo, d);
    if (check.year != y || check.month != mo || check.day != d) return null;
    return ShowDate(y, mo, d);
  }

  /// The next calendar day.
  ShowDate get next {
    final d = DateTime.utc(year, month, day + 1);
    return ShowDate(d.year, d.month, d.day);
  }

  @override
  String toString() =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';

  @override
  bool operator ==(Object other) => other is ShowDate && other.year == year && other.month == month && other.day == day;

  @override
  int get hashCode => Object.hash(year, month, day);
}

/// When the timed starts happen (the show file's `schedule`).
class ScheduleConfig {
  const ScheduleConfig({this.date, this.armMin = 15, this.extra = const {}});

  /// The only time zone P2 knows (the festival's); the file names it so a later app can add others.
  static const timeZone = 'Europe/Athens';

  /// The show day; null = the day the show file is opened (06:00 to 05:59 the next morning).
  final ShowDate? date;

  /// Minutes before a timed start when the film is loaded, paused, behind the holding picture.
  final int armMin;
  final Map<String, Object?> extra;
}

/// A local clock time of day for a timed start ("21:00" or "21:00:30").
class ClockTime {
  const ClockTime(this.hour, this.minute, [this.second = 0]);

  final int hour;
  final int minute;
  final int second;

  static final _re = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)(?::([0-5]\d))?$');

  /// Parses "HH:MM" or "HH:MM:SS" (24 h); null when [s] is not one.
  static ClockTime? tryParse(String s) {
    final m = _re.firstMatch(s);
    if (m == null) return null;
    return ClockTime(int.parse(m[1]!), int.parse(m[2]!), m[3] == null ? 0 : int.parse(m[3]!));
  }

  @override
  String toString() {
    String two(int v) => v.toString().padLeft(2, '0');
    return second == 0 ? '${two(hour)}:${two(minute)}' : '${two(hour)}:${two(minute)}:${two(second)}';
  }

  @override
  bool operator ==(Object other) =>
      other is ClockTime && other.hour == hour && other.minute == minute && other.second == second;

  @override
  int get hashCode => Object.hash(hour, minute, second);
}

/// The automatic announcements (0.21.0, P11j; the show file's `announcements`; the design notes of the player
/// "Version 0.21.0 (P11j)"): the recorded lines the player plays by itself, each kind off unless the
/// show turns it on: before a timed start (5 and 2 minutes before, and just before it), in an
/// intermission (its start, the time left, the return), after the last film.
class AnnouncementsConfig {
  const AnnouncementsConfig({this.beforeStart = false, this.intermission = false, this.end = false, this.extra = const {}});

  final bool beforeStart;
  final bool intermission;
  final bool end;
  final Map<String, Object?> extra;

  bool get any => beforeStart || intermission || end;

  Map<String, Object?> toJson() => {...extra, 'before_start': beforeStart, 'intermission': intermission, 'end': end};

  @override
  bool operator ==(Object other) =>
      other is AnnouncementsConfig && other.beforeStart == beforeStart && other.intermission == intermission && other.end == end;

  @override
  int get hashCode => Object.hash(beforeStart, intermission, end);
}

class ProjectorConfig {
  const ProjectorConfig({this.screen, this.fullscreen = true, this.pjlink, this.extra = const {}});

  /// mpv --screen / --fs-screen (0 = the first display); null = mpv's choice.
  final int? screen;
  final bool fullscreen;

  /// The projector's network control (PJLink, P6); null = none. Not part of [==]: mpv's outputs
  /// do not depend on it, so a change never restarts mpv.
  final PjlinkConfig? pjlink;
  final Map<String, Object?> extra;

  ProjectorConfig copyWith({int? screen, bool? fullscreen, PjlinkConfig? pjlink, bool noPjlink = false}) =>
      ProjectorConfig(
        screen: screen ?? this.screen,
        fullscreen: fullscreen ?? this.fullscreen,
        pjlink: noPjlink ? null : (pjlink ?? this.pjlink),
        extra: extra,
      );

  @override
  bool operator ==(Object other) =>
      other is ProjectorConfig && other.screen == screen && other.fullscreen == fullscreen && other.hdr == hdr;

  @override
  int get hashCode => Object.hash(screen, fullscreen, hdr);

  /// 0.39.0 (P12f): the projector shows HDR (`"hdr": true`, an addition); off by default (our Epson
  /// EB-L530U is SDR): an HDR film is tone-mapped to SDR then, never sent as HDR.
  bool get hdr => extra['hdr'] == true;
}

/// The projector's PJLink class 1 control (`projector.pjlink`, P6; the design notes of the player "Projector"):
/// its address, the password when PJLink authentication is on, and whether the player may turn it
/// on by itself when a timed start arms.
class PjlinkConfig {
  const PjlinkConfig({
    required this.host,
    this.port = defaultPort,
    this.password,
    this.powerOnAtArm = false,
    this.timeoutMs = 5000,
    this.pollS = 10,
    this.extra = const {},
  });

  static const defaultPort = 4352;

  /// An IP address or a name the venue network resolves.
  final String host;
  final int port;

  /// PJLink's password (up to 32 characters); null = authentication off. Never logged or shown.
  final String? password;

  /// At a timed start's arming, a projector that reports off is turned on (once per start). False:
  /// the player never powers the projector on by itself; it only shows a banner.
  final bool powerOnAtArm;

  /// Each step of a command (connect, greeting, answer) waits at most this long.
  final int timeoutMs;

  /// How often the projector is asked for its state (2 s while it warms up or cools down).
  final int pollS;
  final Map<String, Object?> extra;

  Duration get timeout => Duration(milliseconds: timeoutMs);
  Duration get pollInterval => Duration(seconds: pollS);

  Map<String, Object?> toJson() => {
        ...extra,
        'host': host,
        'port': port,
        if (password != null) 'password': password,
        'power_on_at_arm': powerOnAtArm,
        'timeout_ms': timeoutMs,
        'poll_s': pollS,
      };

  @override
  bool operator ==(Object other) =>
      other is PjlinkConfig &&
      other.host == host &&
      other.port == port &&
      other.password == password &&
      other.powerOnAtArm == powerOnAtArm &&
      other.timeoutMs == timeoutMs &&
      other.pollS == pollS;

  @override
  int get hashCode => Object.hash(host, port, password, powerOnAtArm, timeoutMs, pollS);

  /// Without the password.
  @override
  String toString() => 'PJLink $host:$port${password == null ? '' : ' (password set)'}';
}

/// The 16-channel card's layout (ADR-0020: mask 0x0000FFFF, the first sixteen WAVE positions), as
/// mpv names it; the patched mpv opens it in WASAPI exclusive mode (app-player/tools/mpv16).
const layout16 = 'fl-fr-fc-lfe-bl-br-flc-frc-bc-sl-sr-tc-tfl-tfc-tfr-tbl';

class AudioConfig {
  const AudioConfig(
      {this.output = AudioOutput.hub,
      this.device,
      this.channels = 4,
      this.extra = const {},
      this.from,
      this.deviceName,
      this.hallChannels,
      this.hallHow,
      this.fileChannels});

  final AudioOutput output;

  /// mpv's device id (wasapi/{...}); null = the hub found by name.
  final String? device;

  /// The hub's card: 4 (quad), 8 (7.1) or 16 (ADR-0020's 24-bit card, P11r: needs the patched mpv).
  final int channels;
  final Map<String, Object?> extra;

  /// The show file key of [laptopOutput] (in `audio`, an addition of 0.42.1).
  static const laptopOutputKey = 'laptop_output';

  /// 0.42.1: the laptop output a [AudioOutput.laptop] show plays to, by its Windows name (the show file moves
  /// between laptops; the app finds its mpv id at each start, else a headphone output, else the speakers).
  String? get laptopOutput => extra[laptopOutputKey] is String ? extra[laptopOutputKey] as String : null;

  /// The show file key of [hallOutput] (in `audio`, an addition of 0.43.0).
  static const hallOutputKey = 'hall_output';

  /// 0.43.0: the hall output's Windows name ("Speakers (Realtek(R) Audio)", "LG TV (NVIDIA High Definition
  /// Audio)"); null = Windows' default output. Found again at each choice (the show file moves between laptops).
  String? get hallOutput => extra[hallOutputKey] is String ? extra[hallOutputKey] as String : null;

  // ---- 0.43.0: what the app chose (never in a show file; null in a show read from one) ----------------

  /// The show file's output when the app chose this one for it ([AudioOutput.auto]: [output] is hub or hall).
  final AudioOutput? from;

  /// The chosen output's Windows name (the hall device, or Inclusia's card).
  final String? deviceName;

  /// The hall output's layout: 2 (stereo), 6 (5.1) or 8 (7.1), from what Windows mixes for the device.
  final int? hallChannels;

  /// How the hall device was chosen: `chosen` (audio.hall_output), `default` (Windows' default output),
  /// `chosen_missing` (audio.hall_output is not connected: Windows' default), `first` (no default known),
  /// `none` (no device apart from Inclusia's card).
  final String? hallHow;

  /// The show file's channels when an automatic choice took Inclusia's card with another count.
  final int? fileChannels;

  /// The show file's own output (what Settings shows and a save writes).
  AudioOutput get fileOutput => from ?? output;

  /// 0.43.0: mpv's --audio-channels on the hall output.
  String get hallLayout => switch (hallChannels) { 8 => '7.1', 6 => '5.1', _ => 'stereo' };

  /// 0.43.0: this output plays the film to the hall without Inclusia.
  bool get isHall => output == AudioOutput.hall;

  /// 0.49.0 (P15, item 33): a multichannel sound card ([AudioOutput.card]).
  bool get isCard => output == AudioOutput.card;

  /// 0.49.0 (item 33): the sound leaves the laptop straight to the hall (the hall output, a sound card): no
  /// Inclusia, so no presentation time T in the lead.
  bool get isDirect => isHall || isCard;

  /// 0.49.0 (item 33): the show file's `audio.card` (which card, its outputs and routes); null = none chosen.
  CardOutputConfig? get card => CardOutputConfig.fromJson(extra[CardOutputConfig.key]);

  /// 0.43.0: the show file asks for an automatic choice.
  bool get isAuto => fileOutput == AudioOutput.auto;

  /// 0.43.0: the same output as the show file has it, with what the app chose.
  AudioConfig chosen(
          {required AudioOutput output, String? device, int? channels, String? deviceName, int? hallChannels, String? hallHow}) =>
      AudioConfig(
          output: output,
          device: device,
          channels: channels ?? this.channels,
          extra: extra,
          from: fileOutput,
          deviceName: deviceName,
          hallChannels: hallChannels,
          hallHow: hallHow,
          fileChannels: channels != null && channels != this.channels ? (fileChannels ?? this.channels) : fileChannels);

  /// mpv's --audio-channels for this card (show.ps1: 4 = quad, 8 = 7.1; 16 = the card's sixteen
  /// named positions, mask 0x0000FFFF).
  String get layout => channels == 16 ? layout16 : channels == 8 ? '7.1' : 'quad';

  /// mpv's --audio-format: 16 bits on the 4- and 8-channel cards, the 24-bit card's 32-bit container.
  String get format => channels == 16 ? 's32' : 's16';

  @override
  bool operator ==(Object other) =>
      other is AudioConfig &&
      other.output == output &&
      other.device == device &&
      other.channels == channels &&
      other.from == from &&
      other.hallChannels == hallChannels;

  @override
  int get hashCode => Object.hash(output, device, channels, from, hallChannels);
}

class SyncConfig {
  const SyncConfig({this.presentationMs = 0, this.projectorLagMs = 0, this.extra = const {}});

  /// T for this hall until the hub reports its own (ADR-0015), 0..2000.
  final int presentationMs;

  /// The projector's own picture delay, 0..500.
  final int projectorLagMs;
  final Map<String, Object?> extra;

  /// 0.57.8: the lead's hold (an item's sound from its first sample, its first frame held for the lead); the show
  /// file's `"sync": {"lead_hold": false}` turns it off (then mpv drops the lead's first sound, as before 0.57.8).
  bool get leadHold => extra['lead_hold'] != false;
}

/// What an item of the playlist is (0.14.0, P11c): a film, or an intermission between two items
/// (the design notes of the player "Version 0.14.0 (P11c)"). The show file's `kind`; absent = a film.
enum ItemKind {
  film('film'),
  intermission('intermission');

  const ItemKind(this.json);
  final String json;

  static ItemKind? fromJson(String s) {
    for (final k in values) {
      if (k.json == s) return k;
    }
    return null;
  }
}

/// How an intermission ends (P11c): the operator's GO (default), or the next part starts by itself
/// at the time the slide gave.
enum IntermissionEnd {
  go('go'),
  auto('auto');

  const IntermissionEnd(this.json);
  final String json;

  static IntermissionEnd? fromJson(String s) {
    for (final e in values) {
      if (e.json == s) return e;
    }
    return null;
  }
}

/// An intermission item's `intermission` object (P11c).
class IntermissionConfig {
  const IntermissionConfig({
    this.lengthS = defaultLengthS,
    this.end = IntermissionEnd.go,
    this.music,
    this.musicVolume = defaultMusicVolume,
    this.extra = const {},
  });

  static const defaultLengthS = 900;
  static const minLengthS = 60;
  static const maxLengthS = 7200;
  static const defaultMusicVolume = 70;

  /// The planned length (s): the slide's "Back at" is the start plus this.
  final int lengthS;
  final IntermissionEnd end;

  /// House music on the kit while it lasts (a file, as the show file writes paths); null = silence.
  final String? music;

  /// The music's level, mpv's volume 1..100 (100 = as the file is).
  final int musicVolume;
  final Map<String, Object?> extra;

  Map<String, Object?> toJson() => {
        ...extra,
        'length_s': lengthS,
        'end': end.json,
        'music': music,
        'music_volume': musicVolume,
      };

  /// 0.33.0 (P11y, ADR-0027 point 3): a pre-show template's entry played as an intermission item.
  /// The picture shown instead of the generated intermission slide (a path as the show file writes
  /// it); null = the slide.
  String? get picture => extra['picture'] as String?;

  /// The wall-clock end ("HH:MM[:SS]", Athens, on the show day): the elastic entry ends here whatever
  /// time it began (it takes the slack); null = [lengthS] after its start.
  ClockTime? get until => extra['until'] is String ? ClockTime.tryParse(extra['until']! as String) : null;

  /// A prompt shown to the operator when it begins; null = none.
  String? get prompt => extra['prompt'] as String?;

  /// A recorded announcement (the voice library's id) played when it begins; null = none.
  String? get announce => extra['announce'] as String?;

  /// The minimum length of a template's entry (an intermission the operator adds is 1 min or more).
  static const minTemplateLengthS = 5;

  /// (0.44.0: [picture] = the intermission's own picture as the file writes it; null = the slide)
  IntermissionConfig copyWith({int? lengthS, IntermissionEnd? end, Object? music = _keepI, int? musicVolume, Object? picture = _keepI}) =>
      IntermissionConfig(
        lengthS: lengthS ?? this.lengthS,
        end: end ?? this.end,
        music: identical(music, _keepI) ? this.music : music as String?,
        musicVolume: musicVolume ?? this.musicVolume,
        extra: identical(picture, _keepI)
            ? extra
            : {
                for (final e in extra.entries)
                  if (e.key != 'picture') e.key: e.value,
                'picture': ?picture,
              },
      );

  static const _keepI = Object();
}

/// A film item that is one part of a film split in the playlist (P11c, `split`): the parts of one
/// film share [group] (the id the film had before the split), each knows its number and the count,
/// and the film's own title before the split (JOIN PARTS gives it back).
class SplitInfo {
  const SplitInfo({required this.group, required this.part, required this.of, this.title = '', this.cutS, this.extra = const {}});

  final String group;

  /// 1..[of].
  final int part;
  final int of;

  /// The film's title before the split.
  final String title;

  /// Parts after the first: where the film was cut (s). The part starts earlier, at its in point
  /// (the overlap: the cut minus the in point).
  final double? cutS;
  final Map<String, Object?> extra;

  Map<String, Object?> toJson() => {
        ...extra,
        'group': group,
        'part': part,
        'of': of,
        'title': title,
        if (cutS != null) 'cut_s': cutS,
      };

  @override
  bool operator ==(Object other) =>
      other is SplitInfo && other.group == group && other.part == part && other.of == of && other.title == title && other.cutS == cutS;

  @override
  int get hashCode => Object.hash(group, part, of, title, cutS);
}

class ShowItem {
  const ShowItem({
    required this.id,
    required this.film,
    this.kind = ItemKind.film,
    this.intermission,
    this.split,
    this.fadeInS = 0,
    this.fadeOutS = 0,
    this.title = '',
    this.subtitles = const [],
    this.inS,
    this.outS,
    this.endAction = EndAction.holding,
    this.startAt,
    this.startMode = StartMode.go,
    this.fps,
    this.aid = 1,
    this.size,
    this.sha256,
    SubTrack? subBottom,
    this.subTop = SubTrack.none,
    this.cues = const [],
    this.extra = const {},
  }) : _subBottom = subBottom; // ignore: prefer_initializing_formals

  /// An intermission (P11c, no film).
  factory ShowItem.intermissionItem({required String id, String title = '', IntermissionConfig config = const IntermissionConfig()}) =>
      ShowItem(id: id, film: '', kind: ItemKind.intermission, intermission: config, title: title);

  final String id;
  final String title;

  /// A film (the default) or an intermission (P11c).
  final ItemKind kind;

  /// The intermission's settings; non-null exactly for [ItemKind.intermission].
  final IntermissionConfig? intermission;

  /// This film is one part of a film split in the playlist (P11c); null = not split.
  final SplitInfo? split;

  /// Seconds of fade from black and silence at the start (P11c, `fade_in_s`); 0 = none, as before.
  final double fadeInS;

  /// Seconds of fade to black and silence before the end (`fade_out_s`); 0 = none.
  final double fadeOutS;

  bool get isIntermission => kind == ItemKind.intermission;

  /// The film as written in the file (absolute or relative to the show file's folder); empty for an
  /// intermission.
  final String film;
  final List<String> subtitles;
  final double? inS;
  final double? outS;
  final EndAction endAction;
  final ClockTime? startAt;

  /// With [startAt]: GO from the operator (default) or a start by itself.
  final StartMode startMode;

  /// Overrides the film's frame rate for the timecode.
  final double? fps;

  /// The audio track (show.ps1: --aid=1).
  final int aid;

  /// The film's size in bytes and its SHA-256 (lower-case hex), for the pre-show checks; null =
  /// not given (`--fill-checksums` writes them).
  final int? size;
  final String? sha256;

  final SubTrack? _subBottom;

  /// The bottom subtitle track (mpv's primary, `sid`): by default the first of [subtitles] (P3).
  SubTrack get subBottom => _subBottom ?? (subtitles.isEmpty ? SubTrack.none : const SubTrack(file: 0));

  /// The top subtitle track (mpv's secondary, `secondary-sid`): none by default (P3).
  final SubTrack subTop;

  /// The item's cues: OSC messages and operator prompts at its start, its end and offsets (P4).
  final List<Cue> cues;
  final Map<String, Object?> extra;

  static const _keep = Object();

  /// A copy with the given fields changed; [inS], [outS] and [split] take null to clear them.
  ShowItem copyWith({
    int? size,
    String? sha256,
    Object? inS = _keep,
    Object? outS = _keep,
    SubTrack? subBottom,
    SubTrack? subTop,
    List<Cue>? cues,
    String? id,
    String? title,
    Object? split = _keep,
    double? fadeInS,
    double? fadeOutS,
    EndAction? endAction,
    IntermissionConfig? intermission,
  }) =>
      ShowItem(
        id: id ?? this.id,
        film: film,
        kind: kind,
        intermission: intermission ?? this.intermission,
        split: identical(split, _keep) ? this.split : split as SplitInfo?,
        fadeInS: fadeInS ?? this.fadeInS,
        fadeOutS: fadeOutS ?? this.fadeOutS,
        title: title ?? this.title,
        subtitles: subtitles,
        inS: identical(inS, _keep) ? this.inS : inS as double?,
        outS: identical(outS, _keep) ? this.outS : outS as double?,
        endAction: endAction ?? this.endAction,
        startAt: startAt,
        startMode: startMode,
        fps: fps,
        aid: aid,
        size: size ?? this.size,
        sha256: sha256 ?? this.sha256,
        subBottom: subBottom ?? this.subBottom,
        subTop: subTop ?? this.subTop,
        cues: cues ?? this.cues,
        extra: extra,
      );

  SubTrack sub(SubRole r) => r == SubRole.bottom ? subBottom : subTop;

  /// The subtitle file of [r] as written in the show file; null = no file.
  String? subFile(SubRole r) {
    final i = sub(r).file;
    return i == null || i < 0 || i >= subtitles.length ? null : subtitles[i];
  }

  /// The film's own track chosen for [r] (P10); null = none.
  EmbeddedSub? subEmbedded(SubRole r) => sub(r).embedded;

  /// Track [r] shows a file or a track inside the film.
  bool hasSub(SubRole r) => subFile(r) != null || subEmbedded(r) != null;

  /// The item chooses its subtitles (files, a film track, or none at all): the player selects them.
  /// Otherwise mpv's own choice stands (a forced or default track of the film), as before P10.
  bool get choosesSubs =>
      subtitles.isNotEmpty || SubRole.values.any((r) => sub(r).embedded != null || sub(r).explicitNone);

  /// The title to show: [title], else the film's file name ("Intermission" for an intermission
  /// without a title).
  String get displayTitle {
    // 0.39.0 (P12f): the film's own title (its metadata: an NFO, the DCP's, its tags, its cleaned file name) unless
    // the operator or the programme gave one: the title the player wrote itself when the film was added (the file's
    // name without its extension) gives way to it. Never mpv's media-title.
    final meta = metaTitle;
    if (title.isNotEmpty && (meta == null || !autoTitle)) return title;
    if (meta != null) return meta;
    if (title.isNotEmpty) return title;
    if (isIntermission) return 'Intermission';
    final parts = film.split(RegExp(r'[\\/]'));
    return parts.isEmpty ? film : parts.last;
  }

  /// 0.39.0 (P12f): the title the film's metadata gives (the item's `film_meta`), or null.
  String? get metaTitle {
    final m = extra['film_meta'];
    final info = m is Map ? m['info'] : null;
    final t = info is Map ? info['title'] : null;
    final v = t is Map ? t['value'] : null;
    return v is String && v.trim().isNotEmpty ? v.trim() : null;
  }

  /// 0.39.0 (P12f): the item's title is the one the player wrote when the film was added (its file name without the
  /// extension), not one the operator or the programme gave.
  bool get autoTitle {
    final name = film.split(RegExp(r'[\\/]')).last;
    final dot = name.lastIndexOf('.');
    return title == (dot > 0 ? name.substring(0, dot) : name);
  }
}

class Show {
  const Show({
    this.title = '',
    this.projector = const ProjectorConfig(),
    this.audio = const AudioConfig(),
    this.kitUrl,
    this.kitAuto = false,
    this.sync = const SyncConfig(),
    this.schedule = const ScheduleConfig(),
    this.holdingPicture,
    this.blackoutKeepsSound = true,
    this.subtitleStyle = const SubtitleStyles(),
    this.items = const [],
    this.baseDir,
    this.cueTargets = const {},
    this.holdingSlide,
    this.mpv,
    this.oscIn,
    this.layout,
    this.announcements = const AnnouncementsConfig(),
    this.venue,
    this.slideLook,
    this.extra = const {},
  });

  /// The file format's name and the newest version this code reads. It writes version 1 unless the
  /// show has an intermission item (P11c: version 2), so a file without one still opens in an older
  /// Show Player ([fileVersion]).
  static const format = 'ecoframes-show';
  static const version = 2;

  /// The version a file with [items] gets: 2 when one of them is an intermission (an older player
  /// would not know the item), else 1.
  static int fileVersion(Iterable<ShowItem> items) => items.any((i) => i.isIntermission) ? 2 : 1;

  final String title;
  final ProjectorConfig projector;
  final AudioConfig audio;

  /// The hub's control API (e.g. http://127.0.0.1:8810); null = no kit panel. With [kitAuto], the address the
  /// player found (null until then).
  final Uri? kitUrl;

  /// 0.49.0 (P15, item 25): `kit.url` is `auto`: the player finds Inclusia by itself (the address of last time, its
  /// announcements, a scan of the laptop's network); the file keeps `auto`, never the address found.
  final bool kitAuto;

  /// This show with Inclusia at [url] (found by itself: [kitAuto] stays, the file is not changed).
  Show withKitUrl(Uri? url) => Show(
        title: title,
        projector: projector,
        audio: audio,
        kitUrl: url,
        kitAuto: kitAuto,
        sync: sync,
        schedule: schedule,
        holdingPicture: holdingPicture,
        blackoutKeepsSound: blackoutKeepsSound,
        subtitleStyle: subtitleStyle,
        items: items,
        baseDir: baseDir,
        cueTargets: cueTargets,
        holdingSlide: holdingSlide,
        mpv: mpv,
        oscIn: oscIn,
        layout: layout,
        announcements: announcements,
        venue: venue,
        slideLook: slideLook,
        extra: extra,
      );
  final SyncConfig sync;
  final ScheduleConfig schedule;
  final String? holdingPicture;
  final bool blackoutKeepsSound;

  /// The look of the bottom and the top subtitle track (P3).
  final SubtitleStyles subtitleStyle;
  final List<ShowItem> items;

  /// The folder relative paths are resolved against (the show file's folder); null = as written.
  final String? baseDir;

  /// Where the OSC cues go, by name (P4).
  final Map<String, CueTarget> cueTargets;

  /// The holding picture made from a template (P4); null = none (the [holdingPicture] as it is).
  final HoldingSlideConfig? holdingSlide;

  /// The mpv to start when none is next to the app (P7, the design notes of the player "Festival build"), as
  /// the file has it (relative to [baseDir] or absolute); null = the pinned folders.
  final String? mpv;

  /// [mpv] as the operating system finds it; null when the file names none.
  String? get mpvResolved => mpv == null ? null : resolve(mpv!);

  /// The OSC input for remotes (P8, the design notes of the player "Remote control (OSC in)"); null = none (the
  /// Settings may still turn it on).
  final OscInConfig? oscIn;

  /// The operator screen's layout for this show (P8): `show`, `rehearsal`, `setup`, `auracast_wifi`
  /// (0.11.1) or `mine`; null =
  /// the operator's own. The operator's choice during the show wins.
  final String? layout;

  static const layouts = ['show', 'rehearsal', 'setup', 'auracast_wifi', 'mine'];

  /// 0.21.0 (P11j): the automatic announcements (all off by default).
  final AnnouncementsConfig announcements;

  /// 0.32.0 (P11x, ADR-0027): the venue the show file names (`venue`) and what it filled; null = none
  /// (the show file's own settings, as before).
  final ShowVenue? venue;

  /// 0.44.0 (P12m): the festival's look on the slides the player makes (`slide_look`: the show file's own
  /// keys, the venue's where it sets none); null = the player's own look.
  final SlideLook? slideLook;

  /// The holding slide is on: it is the holding picture.
  bool get slideOn => holdingSlide?.on ?? false;

  /// 0.45.0 (P12n): the venue's sound level (`audio.output_gain_db`, -60..20 dB; 0 = none or no venue). The hall
  /// output applies it ([hallGainOf]); Inclusia's card never does.
  double get hallGainDb {
    final g = venue?.venue?.at('audio.output_gain_db');
    return g is num ? g.toDouble() : 0;
  }

  /// 0.45.0 (P12n): how the venue's screen fits the pictures on the projector ([ScreenFit.none] without a venue).
  ScreenFit get screenFit => ScreenFit.of(venue?.venue);

  /// 0.45.0 (P12n): the venue's projector input for PJLink (`projector.input`), as written; null = none.
  String? get projectorInput {
    final i = venue?.venue?.at('projector.input');
    return i is String && i.trim().isNotEmpty ? i.trim() : null;
  }
  final Map<String, Object?> extra;

  /// 0.57.0 (G, our card "Each film its own size"): the subtitle look the audience sees for [item]'s [r] track:
  /// [subtitleStyle]'s, with the film's own keys (`sub_bottom.style` / `sub_top.style`).
  SubStyle lookOf(ShowItem item, SubRole r) => subtitleStyle.forTrack(r, item.sub(r));

  /// [path] as the operating system finds it: absolute paths as they are, relative ones under
  /// [baseDir].
  String resolve(String path) {
    if (baseDir == null || _isAbsolute(path)) return path;
    final sep = Platform.pathSeparator;
    final base = baseDir!.endsWith('/') || baseDir!.endsWith(r'\') ? baseDir! : '$baseDir$sep';
    return '$base$path';
  }

  static bool _isAbsolute(String p) =>
      p.startsWith('/') || p.startsWith(r'\') || RegExp(r'^[A-Za-z]:[\\/]').hasMatch(p);

  /// The same show for a rehearsal on one screen (`--rehearsal`): mpv in a window, no sound.
  /// Everything else (the schedule, the items, unknown keys) stays.
  /// The same show with item [index] replaced by [item].
  Show withItem(int index, ShowItem item) => copyWith(items: [
        for (var i = 0; i < items.length; i++) i == index ? item : items[i],
      ]);

  Show forRehearsal() => copyWith(
        // The projector's network control stays: a rehearsal may try it.
        projector: ProjectorConfig(fullscreen: false, pjlink: projector.pjlink),
        // (0.42.1: a laptop output is a rehearsal's own: kept; never Inclusia's card. 0.43.0: a hall or automatic
        // output is silent too, as Inclusia's)
        audio: audio.output == AudioOutput.laptop ? audio : AudioConfig(output: AudioOutput.none, channels: audio.channels),
      );

  Show copyWith(
          {List<ShowItem>? items,
          String? baseDir,
          String? title,
          AudioConfig? audio,
          ProjectorConfig? projector,
          Map<String, CueTarget>? cueTargets,
          Map<String, Object?>? extra}) =>
      Show(
        title: title ?? this.title,
        projector: projector ?? this.projector,
        audio: audio ?? this.audio,
        kitUrl: kitUrl,
        kitAuto: kitAuto,
        sync: sync,
        schedule: schedule,
        holdingPicture: holdingPicture,
        blackoutKeepsSound: blackoutKeepsSound,
        subtitleStyle: subtitleStyle,
        items: items ?? this.items,
        baseDir: baseDir ?? this.baseDir,
        cueTargets: cueTargets ?? this.cueTargets,
        holdingSlide: holdingSlide,
        mpv: mpv,
        oscIn: oscIn,
        layout: layout,
        announcements: announcements,
        venue: venue,
        slideLook: slideLook,
        extra: extra ?? this.extra,
      );
}
