// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import '../msg.dart';
import '../tracks/live_audio.dart';
import '../mpv/supervisor.dart';
import '../music/music_session.dart';
import '../show/show.dart';
import '../subtitles/embedded.dart';
import '../subtitles/subtitles.dart';
import '../sync/sync_lead.dart';
import '../testsignals/test_signal.dart';
import '../timecode.dart';
import '../voice/announce_rules.dart';
import 'intermission.dart';
import 'media_watch.dart';

/// What the projector shows (the design notes of the player "What the projector shows"). BLACKOUT is on top
/// of any of them ([PlayerState.blackout]).
enum Output {
  /// mpv idle: its window black.
  black,

  /// The holding picture.
  holding,

  /// A film of the playlist (playing, paused, or held on its last frame: [PlayerState.ended]).
  film,

  /// P11g: a setup pattern, a sound check or the sync test ([PlayerState.test]); never while a film
  /// is loaded.
  test,
}

/// 0.56.3 (F08): a film held paused at its start instead of starting by itself ([PlayerState.startHeld]): its [title],
/// how it was to start ([how]: `end_action`, `auto_play`, `play_now`, `play`) and [why] (the sound check's first problem,
/// or BLACKOUT with the sound off), in the core's words.
class StartHeld {
  const StartHeld({required this.title, required this.how, required this.why});

  final String title;
  final String how;
  final Msg why;

  Map<String, Object?> toJson() => {'title': title, 'how': how, 'why': why.toJson()};
}

/// Everything the operator screen shows about the playback: one immutable snapshot.
class PlayerState {
  const PlayerState({
    required this.engine,
    required this.show,
    this.showPath,
    this.output = Output.black,
    this.itemIndex,
    this.selected = 0,
    this.lastPlayed,
    this.paused = true,
    this.ended = false,
    this.position = 0,
    this.duration,
    this.rate,
    this.blackout = false,
    this.blackoutSilent = false,
    required this.lead,
    this.appliedLead,
    this.alarms = const [],
    this.busy = false,
    this.armedIndex,
    this.armedOnHolding = false,
    this.started = false,
    this.audioOk = false,
    this.subsLoaded = const {},
    this.subIds = const {},
    this.filmSubs = const [],
    this.media = MediaView.none,
    this.outActive,
    this.projectorFullScreen = true,
    this.projectorOneScreen = false,
    this.projectorMinimized = false,
    this.projectorNote,
    this.intermission,
    this.test,
    this.noSoundTrack = false,
    this.soundWay,
    this.live,
    this.music,
    this.announcement,
    this.soundNote,
    this.preparing,
    this.startHeld,
    this.soundChanged = false,
  });

  final EngineStatus engine;
  final Show show;
  final String? showPath;
  final Output output;

  /// The film loaded (index into show.items), when [output] is film.
  final int? itemIndex;

  /// The playlist's selection (Up/Down, Enter cues it).
  final int selected;

  /// The last film that was loaded (Next goes on from it after the holding picture).
  final int? lastPlayed;
  final bool paused;

  /// The film reached its end (its last frame is held).
  final bool ended;

  /// Media time (s).
  final double position;

  /// The film's length (s), when known.
  final double? duration;

  /// The frame rate of the timecode; null when unknown (the frames show as "--").
  final FrameRate? rate;
  final bool blackout;

  /// This blackout paused the film (the "sound stops" kind).
  final bool blackoutSilent;

  /// The lead the next film gets.
  final LeadInfo lead;

  /// The lead the loaded film plays with.
  final LeadInfo? appliedLead;

  /// Problems for the operator (engine, audio checks, files), newest last.
  final List<Msg> alarms;

  /// A command is on its way to mpv.
  final bool busy;

  /// The loaded film is armed for its timed start (paused on its first frame, the projector on
  /// the holding picture or black): the playlist index.
  final int? armedIndex;

  /// While armed: the projector shows the holding picture (else black).
  final bool armedOnHolding;

  /// The loaded film has been started (it played at least once).
  final bool started;

  /// The loaded film passed the audio checks.
  final bool audioOk;

  /// The subtitle tracks mpv loaded and selected for the film (P3).
  final Set<SubRole> subsLoaded;

  /// mpv's track ids of the subtitles shown per track (files and the film's own).
  final Map<SubRole, int> subIds;

  /// The loaded film's own subtitle tracks (P10): what the item may choose from, and what mpv chose
  /// by itself for an item that chooses nothing.
  final List<FilmSubTrack> filmSubs;

  /// The film track shown as [r], if [r] shows one of the film's own tracks.
  FilmSubTrack? filmSub(SubRole r) {
    final id = subIds[r];
    return id == null ? null : filmSubs.where((t) => t.id == id).firstOrNull;
  }

  /// The metadata strip: the film's picture and sound, the output, dropped frames (P3).
  final MediaView media;

  /// The out point mpv plays the loaded film to; null = its end. It lags the item's `out_s` when the
  /// operator set an out point too close ahead to apply at once (P3).
  final double? outActive;

  /// The projector's window fills its display (P11b: Shift+F11 switches; mpv's own `fullscreen`).
  final bool projectorFullScreen;

  /// The projector's window is on the operator's own display (one screen, or the show's display is
  /// not an extended second display): it opened as a window, and Esc or F11 in it switch it (P11b).
  final bool projectorOneScreen;

  /// 0.45.1 (P12o): the projector's window is minimized (mpv's `window-minimized`): the audience may see the
  /// desktop, and mpv draws its picture 1 x 1 (the confidence monitor then takes the film's own picture).
  final bool projectorMinimized;

  /// Why the projector's window opened as a window on the main display, or null.
  final Msg? projectorNote;

  /// The intermission that runs (P11c), or null.
  final IntermissionView? intermission;

  /// P11g: the pattern, sound check or sync test on the projector (with [Output.test]), or null.
  final TestSignal? test;

  /// 0.18.0: the loaded film has no sound track (a picture alone: nothing goes to the kit).
  final bool noSoundTrack;

  /// P11p: how the loaded film's sound reaches Inclusia (a master, the live mapping of its own
  /// tracks, one track on every broadcast, or no sound); null without a film.
  final SoundWay? soundWay;

  /// P11p: the live mapping the loaded film plays with ([soundWay] live).
  final LiveAudio? live;

  /// P11h: the RADIO / MUSIC panel's music in the hall (through the hub's card, the holding picture
  /// or black on the projector, or the intermission slide), or null. Never with a film loaded.
  final MusicView? music;

  /// 0.21.0 (P11j): the announcement that plays (its captions, the music ducked under it, the armed
  /// film taken out for it), or null.
  final AnnouncementView? announcement;

  /// 0.43.0 (P12l): what the app says about the sound output now, next to it: a switch that waits for the end
  /// of the film ("Inclusia is connected: the sound goes to it from the next film"), a film moved to the hall
  /// output; null = nothing.
  final Msg? soundNote;

  /// 0.51.0 (P17, the captions kit test's bug): the app brings Inclusia to the film about to start (its plan and its
  /// caption lists) before it plays: "Preparing Inclusia..." with what it waits for; null = nothing.
  final Msg? preparing;

  /// 0.56.3 (F08, our card of 2026-11-18): the loaded film was to start by itself (an end action `next`, Auto-play
  /// all, PLAY NOW) and was held paused at its start, and why (the sound check's first problem, BLACKOUT with the sound
  /// off); null once it plays, another film loads or it is stopped. The app says it in one sentence over Now playing.
  final StartHeld? startHeld;

  /// 0.57.0 (C): the loaded film's sound in the show (its versions, names and captions in Sound and languages, the hall
  /// language, the USB layout) is no longer what it was loaded with: Sound and languages' Apply now loads it again here
  /// ([ShowEngine.replayHere]).
  final bool soundChanged;

  /// The item's out point is not yet the one mpv plays to (it applies at the next load or jump).
  bool get outPending => item != null && output == Output.film && item!.outS != outActive;

  bool get armed => armedIndex != null;

  ShowItem? get item => itemIndex == null ? null : show.items[itemIndex!];

  /// The output is locked while a film is loaded and not at its end.
  bool get locked => output == Output.film && !ended;

  /// A film is running: anything that would interrupt it asks first.
  bool get filmPlaying => output == Output.film && !paused && !ended;

  /// HH:MM:SS:FF of [position]; FF is "--" when the rate is unknown; all dashes without a film.
  String get timecode {
    if (output != Output.film) return '--:--:--:--';
    final r = rate;
    if (r == null) {
      final s = position < 0 ? 0 : position.floor();
      String two(int v) => v.toString().padLeft(2, '0');
      return '${two(s ~/ 3600)}:${two(s ~/ 60 % 60)}:${two(s % 60)}:--';
    }
    return Timecode.ofSeconds(position, r);
  }

  /// Where the film ends: the out point mpv plays to, else its length.
  double? get endPosition => outActive ?? duration;

  /// Real time left until [endPosition] (s).
  double? get remaining {
    final end = endPosition;
    if (output != Output.film || end == null) return null;
    final r = end - position;
    return r < 0 ? 0 : r;
  }

  /// The item Next would cue.
  int? get nextIndex {
    final base = itemIndex ?? lastPlayed;
    final n = base == null ? 0 : base + 1;
    return n < show.items.length ? n : null;
  }

  /// The lead differs for the next film from the one playing now.
  bool get leadChangesNextFilm => appliedLead != null && appliedLead != lead && locked;
}
