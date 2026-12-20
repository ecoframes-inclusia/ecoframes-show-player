// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The show engine: the playlist, the end actions, the holding picture, BLACKOUT, the output lock
/// and the audio checks, on top of mpv's IPC (the design notes of the player "Playback rules").
///
/// The engine keeps what it needs to find its way back after a crash in mpv itself
/// (`user-data/ecoframes/...`): mpv is the process that survives.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../checks/hub_restart.dart' show MpvSoundNow;
import '../dcp/dcp.dart';
import '../mpv/ipc.dart';
import '../mpv/mpv_args.dart';
import '../holding/intermission_slide.dart' show isIntermissionSlidePath;
import '../holding/slide_config.dart';
import '../mpv/supervisor.dart';
import '../projector/placement.dart';
import '../projector/screen_fit.dart';
import '../msg.dart';
import '../music/music_rules.dart';
import '../music/music_session.dart';
import '../music/music_tracks.dart' show trackTitle;
import '../schedule/scheduler.dart';
import '../show/show.dart';
import '../show/show_editing.dart';
import '../subtitles/embedded.dart';
import '../subtitles/subtitles.dart';
import '../template/preshow.dart' show isPlayerPicture;
import '../sync/sync_lead.dart';
import '../time/athens.dart';
import '../testsignals/pattern_raster.dart' show isTestPatternPath;
import '../sound/sound_card.dart' show cardPatchFilter, cardToneFilter, cardFilterLabel, cardToneLabel;
import '../testsignals/sound_check.dart' show isSoundCheckPath, isSyncTestUrl;
import '../testsignals/patterns.dart' show ProjectorMode;
import '../testsignals/test_signal.dart';
import '../timecode.dart';
import '../captions/caption_plan.dart' show captionsKey;
import '../tracks/film_proposal.dart' show FilmTracksRecord, hallLanguageOf, namesKey, usbLayoutOf;
import '../idents/ident_plan.dart' show ChannelIdents, IdentPlace, holdingIdentsOf, identPlacesBetween;
import '../tracks/live_audio.dart';
import '../voice/announce_rules.dart';
import '../voice/announcement.dart';
import 'fades.dart';
import 'lead_hold.dart';
import 'film_level.dart';
import 'hall_sound.dart';
import 'intermission.dart';
import 'media_watch.dart';
import 'player_state.dart';
import 'show_event.dart';

/// Every operator action; the key map and the buttons use these.
enum PlayerAction {
  playPause,
  stopToBlack,
  blackout,
  blackoutSilent,
  holding,
  next,
  cueSelected,
  selectUp,
  selectDown,
  openKit,
  openShow,
  help,
  quit,

  /// Arm or disarm the next timed start (P2).
  toggleArm,

  /// Dismiss the big timed-start alerts (missed, disarmed) and the resume offer.
  dismiss,

  /// Write the show report and open it (P2).
  report,

  /// The pre-show checks sheet (P2).
  checks,

  /// Accept the crash-resume offer: load the film at its logged position, paused, BLACKOUT on (P2).
  resume,

  /// The bottom subtitles 0.1 s earlier / later; on or off (P3).
  subBottomEarlier,
  subBottomLater,
  subBottomToggle,

  /// The top subtitles 0.1 s earlier / later; on or off (P3).
  subTopEarlier,
  subTopLater,
  subTopToggle,

  /// The in and out points from the loaded film's position; cleared (P3).
  setIn,
  setOut,
  clearIn,
  clearOut,

  /// Jump to 10, 20 or 30 s before the out point (or the film's end), for checks (P3).
  jumpOut10,
  jumpOut20,
  jumpOut30,

  /// The confidence monitor on or off (P3).
  monitor,

  /// The playlist editor (P3b): films added with the Open dialog after the selected item, the
  /// selected item removed (asks first), moved up or down, edited; a new show, Save as, the show's
  /// own settings.
  addFilms,
  removeItem,
  moveUp,
  moveDown,
  editItem,
  newShow,
  saveShowAs,
  showSettings,

  /// The kit's controls (P4): start or stop the broadcasts, show mode on or off, the presentation
  /// time T; each through the control API with the hub's questions (the design notes of the player "Kit controls").
  kitOnAir,
  kitShowMode,
  kitPresentation,

  /// The operator has done what the cue prompt on the screen asked (P4, "Cues").
  ackPrompt,

  /// P11c: the selected part joined with the next part of its film (JOIN PARTS); an intermission
  /// added after the selected item; INTERMISSION NOW on the film that plays (asks first); the
  /// intermission's end a minute later or earlier.
  joinParts,
  addIntermission,
  intermissionNow,
  intermissionLater,
  intermissionEarlier,

  /// 0.16.0 (P11e): the multi-selection of the playlist (Shift+Up / Shift+Down: the range grows or
  /// shrinks; Ctrl+A: every item); Auto-play all (every film then the next, but the last).
  selectExtendUp,
  selectExtendDown,
  selectAll,
  autoPlayAll,

  /// 0.28.0 (P11t): PLAY NOW (Shift+Enter: the selected item at once, a film that plays faded out;
  /// in show mode a second press within 2 s), Play next (the selected item moved after the film that
  /// plays), the selected item's right-click menu from the keys (Shift+F10, the menu key).
  playNow,
  playNext,
  itemMenu,

  /// 0.34.0 (P12a, ADR-0027 point 5): LIGHTS UP (latches: the house to full, cues refused until it is
  /// released), and its release. The app's lights; the engine refuses neither.
  lightsUp,
  lightsRelease,

  /// 0.56.2 (F01, our card of 2026-11-18): the warning strips shown at the top dismissed until the player restarts
  /// (Shift+Esc; the strips' own Dismiss buttons do one each). A strip that stops a show stays; a new problem shows again.
  dismissWarnings,

  /// 0.56.5 (F13, our card of 2026-11-18): quit the app AND close the projector (mpv quits over its pipe); [quit]
  /// leaves mpv and the projector as they are (a restart takes them over). The Quit question offers both.
  quitCloseProjector,

  /// 0.57.0 (F, our 11-22 request): Reset after rehearsal ([ShowEngine.resetAfterRehearsal]); asks first; no key.
  resetRehearsal,
}

/// The engine refused an action; [reason] is for the operator (English), [msg] the same with its
/// code for the operator's language.
class EngineRefused implements Exception {
  /// A refusal whose text is already in the operator's language (the app's own); its code is `text`.
  EngineRefused(this.reason) : msg = Msg('text', reason);

  EngineRefused.of(this.msg) : reason = msg.en;

  final String reason;
  final Msg msg;

  @override
  String toString() => reason;
}

class ShowEngine implements ScheduleHost {
  ShowEngine({
    required Show show,
    String? showPath,
    this.audioCheckTimeout = const Duration(seconds: 8),
    SubtitlePreparer? subtitles,
    DateTime Function()? clock,
  })  : _show = show,
        _now = clock ?? (() => DateTime.now().toUtc()),
        _showPath = showPath, // ignore: prefer_initializing_formals
        _lead = computeLead(show.sync, direct: show.audio.isDirect),
        _subPrep = subtitles ??
            SubtitlePreparer(cacheDir: '${Directory.systemTemp.path}${Platform.pathSeparator}ecoframes-show-player-subs');

  /// How long the audio checks wait for mpv to open the output after a film loads.
  final Duration audioCheckTimeout;

  /// The wall clock (UTC) for the intermission's end (P11c); tests give their own.
  final DateTime Function() _now;

  /// Makes the intermission slide (P11c) for the film that follows ([nextTitle], null = none) and
  /// returns its PNG's path; null = no slide (black with the countdown). The app sets it.
  Future<String?> Function(String? nextTitle)? intermissionSlide;

  /// 0.44.0 (P12m): the colours of the countdown over the intermission slide just made (the festival's
  /// look), set by [intermissionSlide]; null = the player's own (also over an intermission's own picture).
  CountdownColours? intermissionColours;

  /// How long the house music fades out before the next film is armed behind the slide (P11c).
  Duration musicFadeOut = const Duration(seconds: 2);

  /// Makes the ASS files with each subtitle track's look (P3).
  final SubtitlePreparer _subPrep;

  /// The subtitle files given to mpv for the loaded film, per track, and the track ids mpv gave them.
  final _subPaths = <SubRole, String>{};
  final _subIds = <SubRole, int>{};

  /// 0.57.0: the load whose subtitles were selected once mpv had read the film ([_selectSubs]); a change
  /// before that waits for it ([_subsPending]). Live changes run one after the other ([_subsLive]).
  int _subsFor = -1;
  bool _subsPending = false;
  Future<void> _subsLive = Future.value();

  /// The loaded film's own subtitle tracks (P10), from mpv's track list.
  List<FilmSubTrack> _filmSubs = const [];

  /// The metadata strip's values for the loaded film (P3).
  final _media = MediaWatch();

  /// The out point mpv plays the loaded film to (its per-file `end`); null = the film's end. It
  /// differs from the item's when the operator set one too close ahead to apply at once (P3).
  double? _outActive;

  final _states = StreamController<PlayerState>.broadcast(sync: true);
  final _events = StreamController<ShowEvent>.broadcast(sync: true);
  MpvIpc? _ipc;
  final _subs = <StreamSubscription<Object?>>[];

  Show _show;
  String? _showPath;
  EngineStatus _engine = const EngineStatus(EngineHealth.stopped, message: 'not started');
  Output _output = Output.black;
  int? _itemIndex;
  int _selected = 0;
  int? _lastPlayed;
  bool _paused = true;
  bool _ended = false;
  double _position = 0;
  double? _duration;
  double? _containerFps;
  bool _blackout = false;
  bool _blackoutSilent = false;
  int? _hubT;
  LeadInfo _lead;
  LeadInfo? _appliedLead;
  final _alarms = <Msg>[];
  final _audioAlarms = <Msg>[];
  int _busy = 0;

  /// Each load gets a number; events of an older load are ignored.
  int _load = 0;
  int _loadedFor = -1;
  int _endHandledFor = -1;
  bool _playWhenLoaded = false;

  /// 0.56.3 (F08): the start held for load [_heldFor] (its film did not start by itself), and why.
  StartHeld? _startHeld;
  int _heldFor = -1;

  /// The film loaded for its timed start and not started yet (P2).
  int? _armedIndex;

  /// The load whose film was started (pause went false for the first time).
  int _startedFor = -1;

  /// How the next start happens: auto, go or play (for the log).
  String? _startMode;

  /// The loaded film's own video track (track-list: not cover art); null = none.
  int? _filmVid;

  /// The load whose track list was read.
  int _tracksFor = -1;

  /// mpv's playlist entry of the film being loaded (from loadfile's answer): `file-loaded` counts
  /// only after this entry's `start-file`, so a late `file-loaded` of the file before (the holding
  /// picture) is not taken for the film's. -1 = the answer has not come yet; null = mpv gave none
  /// (then the next `file-loaded` counts).
  int? _expectEntry;

  /// The entry of mpv's last `start-file`.
  int? _startedEntry;

  /// What `vid` is when BLACKOUT is off: the film's track, the holding picture's cover-art track
  /// while armed, or 'auto' before the track list is known. An explicit id, because after a load
  /// with a per-file `vid` mpv 0.40 answers `vid=auto` with no picture (seen 2026-10-01).
  Object _pictureVid = 'auto';

  /// 0.57.8: the lead's hold of the loaded film's start ([LeadHold]); null without a lead (or a silent film).
  LeadHold? _hold;

  /// The hold's `vf` is on mpv's file now (the load's options, or set by [_seekHold]).
  bool _holdOn = false;

  /// The picture has reached the hold's start point: `time-pos` is shown as it is again.
  bool _holdPassed = true;

  /// 0.18.0: the films without a sound track (video only) and their video tracks' count, by path, as
  /// mpv's track lists showed them (or an arm that mpv could not play): such a film never opens the
  /// audio output, cannot be armed with `vid=no` (mpv then has nothing to play: "no audio or video data
  /// played") and stops its time under `vid=no`. Our test films (2026-10-04) were such files.
  final _noSound = <String, int>{};

  /// The loaded film has no sound track (null = not known yet).
  bool? _filmSilent;

  /// BLACKOUT (or a silent film armed on black) holds the picture black with `contrast` -100, because
  /// `vid=no` cannot be used on a film without sound.
  bool _blackByContrast = false;

  /// Added to mpv's time-pos for the timecode. BLACKOUT on a playing film with a picture makes
  /// mpv's time-pos follow the sound, which leads the picture by the lead (seen on mpv 0.40): then
  /// minus the lead until BLACKOUT is lifted. A film loaded or started under BLACKOUT keeps the
  /// picture's time (seen too), so 0.
  double _posShift = 0;

  Stream<PlayerState> get states => _states.stream;

  /// What happened, for the scheduler and the show log.
  @override
  Stream<ShowEvent> get events => _events.stream;

  /// 0.45.2 (P12p): a key pressed in the projector's own window (one screen: the rehearsal sandbox, mpv's window on the
  /// operator's display, which takes the keyboard when it is clicked): [ProjectorKey.intermissionNow] for Ctrl+I (our
  /// "Intermission now does not work": the key went to mpv, which does nothing with it), [ProjectorKey.front]
  /// for any other key. The app brings the operator window to the front and, for Ctrl+I, asks as its own key does.
  Stream<ProjectorKey> get projectorKeys => _projectorKeys.stream;
  final _projectorKeys = StreamController<ProjectorKey>.broadcast();

  @override
  PlayerState get state => _snapshot();
  Show get show => _show;

  // ---- wiring ---------------------------------------------------------------------------------------

  /// Takes over [ipc]: a fresh mpv (black, idle) or, [reattached], one that was already running and
  /// whose picture and sound must not change.
  Future<void> bind(MpvIpc ipc, {required bool reattached}) async {
    await _unbind();
    _ipc = ipc;
    _subs.add(ipc.propertyChanges.listen(_onProperty));
    _subs.add(ipc.events.listen(_onEvent));
    // 0.45.1 (P12o): window-minimized too (the operator is warned; the confidence monitor takes the film's picture)
    for (final p in ['pause', 'time-pos', 'duration', 'eof-reached', 'container-fps', 'idle-active', 'fullscreen', 'window-minimized', ...MediaWatch.properties]) {
      await ipc.observe(p);
    }
    // P11b, one screen: Esc and F11 in the projector's own window make it a window or full screen
    // again (mpv was started with its window's keys on, and no other key does anything there).
    if (_placement.oneScreen) {
      await ipc.command(['keybind', 'ESC', 'set fullscreen no']);
      await ipc.command(['keybind', 'F11', 'cycle fullscreen']);
      // 0.45.2 (P12p): Ctrl+I to the app (it asks first), every other key brings the operator window to the front
      // (mpv's UNMAPPED: a key with no binding; the mouse is off, --input-cursor=no)
      await ipc.command(['keybind', 'Ctrl+i', 'script-message $projectorKeyMessage ${ProjectorKey.intermissionNow.name}']);
      await ipc.command(['keybind', 'UNMAPPED', 'script-message $projectorKeyMessage ${ProjectorKey.front.name}']);
    }
    // 0.45.0 (P12n): the venue's level and screen on this mpv (a new one starts with none)
    _gainSent = null;
    _fitSent = null;
    _cropSent = null;
    await _applyVenue();
    if (reattached) {
      await _readBack(ipc);
    } else {
      _output = Output.black;
      _itemIndex = null;
      _ended = false;
      _test = null;
      _closeMusic('lost');
      _closeAnnouncement('lost');
      await _put('show', _showPath ?? '');
      await _put('test', '');
      await _put('music', '');
      await _put('announce', '');
      if (_blackout) await _applyBlackout(ipc, on: true);
      if (_holdingPath != null) await _loadHolding(ipc);
    }
    _emit();
  }

  Future<void> _unbind() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    _ipc = null;
  }

  /// The supervisor's status (shown on the screen; alarms when mpv was lost).
  void setEngineStatus(EngineStatus s) {
    _engine = s;
    if (s.health == EngineHealth.lost || s.health == EngineHealth.foreign) {
      _addAlarm(s.msg);
      // P11c: a new mpv shows the holding picture, not the slide: the intermission ends here (the
      // operator starts the next film with N or Enter).
      _closeIntermission('lost');
      _closeTest('lost');
      _closeMusic('lost');
      _closeAnnouncement('lost');
      _output = Output.black;
      _itemIndex = null;
      _armedIndex = null;
      _paused = true;
      _ended = false;
      _media.reset();
    }
    _emit();
  }

  /// The hub's presentation time T (`profile.presentation_ms`; null = none reported). Changes the
  /// lead for the next film only.
  void setHubPresentationMs(int? t) {
    if (t == _hubT) return;
    _hubT = t;
    _lead = computeLead(_show.sync, hubPresentationMs: t, direct: _show.audio.isDirect);
    _emit();
  }

  /// The holding slide's picture (P4); null = none made yet.
  String? _slidePath;

  /// What the projector shows as the holding picture: the holding slide when the show turns it on
  /// and it has been made, else the show's own holding picture; null = black.
  String? get _holdingPath => _holdingPathOf(_show);

  String? _holdingPathOf(Show s) => (s.slideOn ? _slidePath : null) ?? (s.holdingPicture == null ? null : s.resolve(s.holdingPicture!));

  /// The holding slide was made again ([path]; null = none): it replaces the one on the projector
  /// when the holding picture is showing; otherwise it shows the next time it is (P4).
  Future<void> setHoldingSlide(String? path) async {
    if (path == _slidePath) return;
    _slidePath = path;
    final ipc = _ipc;
    if (ipc == null || ipc.isClosed || _output != Output.holding) return;
    // P11h: the panel's music keeps its picture (the new slide shows when the music ends).
    if (_music != null) return;
    await _busyWhile(() async {
      if (_output != Output.holding) return;
      if (_holdingPath == null) {
        await _stop(ipc);
      } else {
        await _loadHolding(ipc);
      }
    });
  }

  // ---- 0.43.0 (P12l): the sound output -------------------------------------------------------------

  Msg? _soundNote;

  /// What the app says about the sound output now ([PlayerState.soundNote]); null = nothing.
  void setSoundNote(Msg? m) {
    if (m == _soundNote) return;
    _soundNote = m;
    _emit();
  }

  /// 0.43.0: called before each film loads (the app's switch between films; see [switchSoundOutput]).
  Future<void> Function()? beforeFilmLoad;

  /// 0.57.4 (T, we: the hub takes names between films only after 2 s of silence on its USB, show mode's rule 3):
  /// may the holding picture's idents play as it loads? False: they wait (paused) until [releaseHoldingIdents], so the
  /// next film's names and plan go to Inclusia first. Null: at once.
  bool Function()? holdingIdentsMayPlay;

  /// The holding picture's idents wait for [releaseHoldingIdents].
  bool get identsHeld => _identsHeld && _output == Output.holding && _identsOn.isNotEmpty;
  bool _identsHeld = false;

  /// 0.57.4 (T): the holding picture's idents play (not held, not under a silent BLACKOUT).
  bool get holdingIdentsPlaying =>
      _output == Output.holding && _identsOn.isNotEmpty && !_identsHeld && !(_blackout && _blackoutSilent);

  /// 0.57.4 (T, the quiet window): the holding picture's idents silent (paused) until [releaseHoldingIdents]: Inclusia
  /// hears digital silence for a names or plan apply.
  Future<void> holdHoldingIdents({String why = 'names'}) async {
    if (_output != Output.holding || _identsOn.isEmpty || _identsHeld) return;
    _identsHeld = true;
    _event(ShowEvent.idents, data: {'on': false, 'places': _identsOn, 'holding': true, 'quiet': why});
    await _need().set('pause', true);
  }

  /// 0.57.4 (T): the holding picture's idents play now (the next film's names are on Inclusia, or the app stopped
  /// waiting); nothing when they are not held, under a silent BLACKOUT (lifting it lets them go on), or on another output.
  Future<void> releaseHoldingIdents({String why = 'names'}) async {
    if (!identsHeld) return;
    _identsHeld = false;
    _event(ShowEvent.idents, data: {'on': true, 'places': _identsOn, 'holding': true, 'released': why});
    if (_blackout && _blackoutSilent) return;
    await _need().set('pause', false);
  }

  /// 0.57.3 (Q2): called before film item [index] loads, after [beforeFilmLoad], under the holding picture or black: the
  /// app sets the projector display's rate for that film (display_rate.dart). Never during a film; an error is an
  /// alarm, and the film still plays.
  Future<void> Function(ShowItem item, int index)? beforeFilmPicture;

  /// 0.51.0 (P17, the captions kit test of 2026-10-29): called before a film item loads to be played or armed (Play,
  /// GO, PLAY NOW, a replay, an item out of order, an automatic start), after [beforeFilmLoad]: the app brings
  /// Inclusia's plan and caption lists to [item] while it is still between films, so a film never starts on another
  /// film's plan. It must end by itself (the app bounds its wait); an error is an alarm, and the film still plays.
  Future<void> Function(ShowItem item, {required bool play, required bool arm})? beforeFilmStart;

  Msg? _preparing;

  /// What the app says while it prepares Inclusia for the film about to start ([PlayerState.preparing]); null = done.
  void setPreparing(Msg? m) {
    if (m == _preparing) return;
    _preparing = m;
    _emit();
  }

  /// 0.43.0: the sound output changes between films without restarting mpv: Inclusia's card (exclusive, its
  /// layout and format at 48 kHz) or the hall output (shared, its layout, float at the device's rate), on
  /// [audio]'s device; the lead follows (none on the hall output). For outputs that both name a device (mpv's
  /// `ao` stays wasapi); the app restarts mpv for the others. The next film loads on it.
  Future<void> switchSoundOutput(AudioConfig audio) async {
    // (0.49.0, item 33: or a multichannel sound card: exclusive, its own layout and format at 48 kHz)
    if (audio.output != AudioOutput.hub && !audio.isHall && !audio.isCard) throw ArgumentError('not Inclusia or the hall: ${audio.output}');
    _show = _show.copyWith(audio: audio);
    _lead = computeLead(_show.sync, hubPresentationMs: _hubT, direct: audio.isDirect);
    _emit();
    final ipc = _ipc;
    if (ipc == null || ipc.isClosed) return;
    final hub = audio.output == AudioOutput.hub;
    final card = audio.isCard ? audio.card : null;
    await ipc.set('audio-exclusive', hub || audio.isCard);
    await ipc.set('audio-format', hub ? audio.format : (audio.isCard ? card?.mpvFormat ?? 's32' : 'float'));
    await ipc.set('audio-samplerate', hub || audio.isCard ? 48000 : 0);
    await ipc.set('audio-channels', hub ? audio.layout : (audio.isCard ? card?.mpvLayout ?? 'stereo' : audio.hallLayout));
    await ipc.set('audio-normalize-downmix', false);
    if (audio.device != null) await ipc.set('audio-device', audio.device!);
    await _applyHallLevel(ipc);
  }

  /// 0.46.0 (P12q): Inclusia's card is back while a film is still loaded (mpv kept running through the hub's
  /// restart): mpv's sound opens on it again ([audio]'s device now) and the film goes on: `audio-device`, then
  /// `ao-reload` (mpv keeps a lost output closed until told).
  Future<void> reopenSound(AudioConfig audio) async {
    await switchSoundOutput(audio);
    final ipc = _ipc;
    if (ipc == null || ipc.isClosed) return;
    await ipc.command(['ao-reload']);
  }

  /// 0.46.1 (P12r): what mpv says about its audio output now (`current-ao`, `audio-out-params`, `audio-device`);
  /// null when no film with sound is loaded (nothing to ask).
  Future<MpvSoundNow?> soundNow() async {
    final ipc = _ipc;
    if (ipc == null || ipc.isClosed || _output != Output.film || _itemIndex == null || _filmSilent == true) return null;
    final ao = await ipc.tryGet('current-ao');
    final out = await ipc.tryGet('audio-out-params');
    final device = await ipc.tryGet('audio-device');
    return MpvSoundNow(ao: ao is String ? ao : null, params: out is Map ? out.cast<String, Object?>() : null, device: device is String ? device : null);
  }

  /// 0.46.1 (P12r; our kit test S4 of 2026-10-25): [reopenSound]'s `ao-reload` found no output to reload
  /// (mpv closed it on the lost device: "Could not open/initialize audio device -> no sound"): the film's audio is
  /// selected again, so mpv opens a new output on the card: the live or one-track mapping off and on again (mpv
  /// keeps an unchanged `lavfi-complex` as it is), else `aid` no and back to the item's track (as [moveSoundToHall]).
  /// The picture goes on.
  Future<void> reinitSound() async {
    final ipc = _ipc;
    final index = _itemIndex;
    if (ipc == null || ipc.isClosed || _output != Output.film || index == null || _filmSilent == true) return;
    final graph = _live?.graph ?? _oneTrack;
    if (graph != null) {
      await ipc.set('file-local-options/lavfi-complex', '');
      await ipc.set('file-local-options/lavfi-complex', graph);
    } else {
      await ipc.set('aid', 'no');
      await ipc.set('aid', _show.items[index].aid);
    }
  }

  /// 0.46.1 (P12r): the film's sound did not come back after an Inclusia restart (neither `ao-reload` nor
  /// [reinitSound]): the film stops to black and [restart] starts mpv again on the card; [HubRestartWatch] then
  /// resumes the film 5 s back or offers it. Unlike [changeOutputs] not refused under a film: the film is what is
  /// being brought back.
  Future<void> restartForSound(Future<void> Function() restart) async {
    final ipc = _ipc;
    if (ipc != null && !ipc.isClosed && _output == Output.film) await stopToBlack();
    await restart();
  }

  // ---- 0.45.0 (P12n): the venue's sound level and screen on the projector's mpv --------------------

  /// The venue's level the hall output applies now (0 on Inclusia's card).
  double get _hallGain => hallGainOf(_show);

  /// The hall output's sound for a file: [own] (the music's format, a master's `@hall`) then the venue's limiter
  /// above 0 dB; Inclusia's card: [own] as before (null: no list of the file's own).
  /// 0.49.0 (item 33): a multichannel sound card: [own] then the card's patch (the show's USB channels to its outputs).
  String? _af(String? own) => _show.audio.isHall
      ? hallAf(_hallGain, own)
      : _show.audio.isCard
          ? switch ([?own, ?_cardPatch].join(',')) { '' => null, final x => x }
          : own;

  /// 0.49.0 (item 33): the card's patch for this show (null: no card chosen).
  String? get _cardPatch {
    final c = _show.audio.card;
    return c == null ? null : cardPatchFilter(c, usbChannels: _show.audio.channels, layout: usbLayoutOf(_show));
  }

  /// The music (house music, pre-show music, a slide's, the panel's) as the output plays it: on every channel of
  /// Inclusia's card, or the hall's layout (stereo on the front pair) on the hall output.
  String _musicAf() => _show.audio.isHall || _show.audio.isCard
      ? _af(_show.audio.isHall ? hallMusicFilter(_show.audio.hallLayout) : musicFilter(_show.audio.channels))!
      : musicFilter(_show.audio.channels);

  double? _gainSent;

  /// 0.51.0 (P17, rules 1.11): the app's film level ([filmLevelOf] with its rules); null = none.
  FilmLevel? Function(ShowItem item)? filmLevel;

  /// The film level of the film now on the output (or [film], about to load): 0 for anything else (music, slides).
  double _filmGainFor(ShowItem? film) {
    final f = film ?? (_output == Output.film && _itemIndex != null && _itemIndex! < _show.items.length ? _show.items[_itemIndex!] : null);
    if (f == null || f.isIntermission) return 0;
    return filmLevel?.call(f)?.applied ?? 0;
  }

  /// What `volume-gain` should be now: the venue's level and the film's.
  double get _outGain => _hallGain + _filmGainFor(null);

  /// mpv's `volume-gain`: the venue's level on the hall output, 0 elsewhere (every sound, after every filter).
  /// 0.51.0 (P17): plus the film's level (rules 1.11) while a film is on the output, on every output; [film] = the film
  /// about to load; [none]: no film (holding, music, black).
  Future<void> _applyHallLevel(MpvIpc ipc, {ShowItem? film, bool none = false}) async {
    final g = _hallGain + (none ? 0 : _filmGainFor(film));
    // (a new mpv starts at 0 dB: --volume-gain=0; a reattached one keeps what it has)
    if (g == (_gainSent ?? 0) || ipc.isClosed) return;
    try {
      await ipc.set('volume-gain', g);
      _gainSent = g;
      _event(ShowEvent.venueOutput, data: {'hall_gain_db': _hallGain, if (g != _hallGain) 'film_gain_db': g - _hallGain, 'limiter': hallLimiterFilter(_hallGain) != null});
    } catch (_) {
      // (a fake or an old mpv without volume-gain: the level is not applied; the audio check says so)
    }
  }

  /// The screen's area as mpv placed it last (null = not yet).
  FitArea? _fitSent;
  String? _cropSent;

  /// Where the pictures go (the venue's screen, [ScreenFit]): mpv's margins for the screen's area (none for a
  /// test pattern: it sets up the projector's whole picture) and, for a picture wider than the area with crop, the
  /// sides cut (`video-crop` of the file). [videoParams]: mpv's `video-params` of the picture now (null: read it).
  Future<void> _fitPicture({Object? videoParams}) async {
    final ipc = _ipc;
    if (ipc == null || ipc.isClosed) return;
    final fit = _show.screenFit;
    final pattern = _output == Output.test && _test?.picture != null;
    try {
      var area = const FitArea(aspect: 16 / 9);
      if (fit.applies && !pattern) {
        final box = OsdBox.of(await ipc.tryGet('osd-dimensions'));
        final w = box.w > 0 && box.h > 0 ? box.w / box.h : null;
        area = fit.area(w);
      }
      // (a new mpv has no margins; a reattached one keeps what it has)
      if (_fitSent == null ? !area.full : area != _fitSent) {
        await ipc.set('video-margin-ratio-left', area.left);
        await ipc.set('video-margin-ratio-right', area.right);
        await ipc.set('video-margin-ratio-top', area.top);
        await ipc.set('video-margin-ratio-bottom', area.bottom);
        if (_fitSent != null || !area.full) {
          _event(ShowEvent.venueOutput,
              data: {'fit': {'left': area.left, 'right': area.right, 'top': area.top, 'bottom': area.bottom, 'aspect': double.parse(area.aspect.toStringAsFixed(3))}});
        }
        _fitSent = area;
      }
      var crop = '';
      if (fit.scopeMode == ScopeMode.crop && !pattern) {
        final vp = videoParams ?? await ipc.tryGet('video-params');
        if (vp is Map) {
          final w = vp['w'], h = vp['h'], a = vp['aspect'];
          if (w is num && h is num && a is num) crop = fit.cropFor(width: w.toInt(), height: h.toInt(), aspect: a.toDouble(), area: area);
        }
      }
      if (crop != (_cropSent ?? '')) {
        await ipc.set('video-crop', crop);
        _cropSent = crop;
      }
    } catch (_) {
      // (a fake mpv without these options; the picture stays where mpv puts it)
    }
  }

  /// The venue's level and screen again (a new show, a new venue, another output, a new mpv).
  Future<void> _applyVenue() async {
    final ipc = _ipc;
    if (ipc == null || ipc.isClosed) return;
    await _applyHallLevel(ipc);
    await _fitPicture();
  }

  /// 0.43.0: Inclusia's card disappeared while a film is loaded (a show that chooses its output itself): the
  /// film's sound moves to the hall output [hall] at once and the picture never stops. mpv's output is reopened
  /// shared on the hall device at its layout, the film's main track as the hall output plays it (no live mapping
  /// and no one-track graph; a prepared master's first version on both sides), no lead (the sound comes ahead by
  /// the old lead: the picture and the hall's sound together). The show the engine plays says hall from now on;
  /// the app goes back to Inclusia between films. Returns the audio check's problems (empty = all good).
  Future<List<Msg>> moveSoundToHall(AudioConfig hall) async {
    if (!hall.isHall) throw ArgumentError('not a hall output: ${hall.output}');
    _show = _show.copyWith(audio: hall);
    _lead = computeLead(_show.sync, hubPresentationMs: _hubT, direct: true);
    final ipc = _ipc;
    final index = _itemIndex;
    if (ipc == null || ipc.isClosed || _output != Output.film || index == null) {
      _emit();
      return const [];
    }
    final item = _show.items[index];
    final load = _load;
    final graph = _live != null || _oneTrack != null;
    _live = null;
    _oneTrack = null;
    _emit();
    try {
      // the film's own main track, as the hall output plays it (for this file only, as the loadfile set them)
      if (graph) await ipc.set('file-local-options/lavfi-complex', '');
      await ipc.set('file-local-options/af', hallAf(_hallGain, _soundWay == SoundWay.master ? hallMasterFilter : null));
      await _applyHallLevel(ipc);
      // the output: shared on the hall device (Inclusia's 16 or 32 bits and 48 kHz no longer forced: shared
      // mode mixes in float at the device's rate)
      await ipc.set('audio-exclusive', false);
      await ipc.set('audio-format', 'float');
      await ipc.set('audio-samplerate', 0);
      await ipc.set('audio-channels', hall.hallLayout);
      await ipc.set('audio-normalize-downmix', false);
      // (no hall device: the sound stays nowhere; never Windows' default, which mpv would follow)
      if (hall.device != null) await ipc.set('audio-device', hall.device!);
      // the track selected again: its audio chain opens on the new output (an earlier reopen on the lost card
      // may have closed it)
      if (_filmSilent != true) {
        await ipc.set('aid', 'no');
        await ipc.set('aid', item.aid);
      }
      _appliedLead = _lead;
      await ipc.set('audio-delay', _lead.audioDelay);
    } catch (e) {
      final m = Msg('engine.hall_move_failed', 'The sound could not move to the hall output: $e', {'error': '$e'});
      _addAlarm(m);
      _emit();
      return [m];
    }
    if (load != _load) return const [];
    final problems = _filmSilent == true
        ? const <Msg>[]
        : await checkAudio(ipc, _show.audio, _lead, timeout: audioCheckTimeout, volume: _sentVolume ?? 100, gainDb: _outGain);
    if (load != _load) return problems;
    // 0.56.3 (F07): one alarm per cause (the log below keeps every problem)
    final alarms = audioAlarmsOf(problems);
    _audioAlarms
      ..clear()
      ..addAll(alarms);
    _event(ShowEvent.audioCheck, item: _itemIndex, data: {
      'problems': [for (final p in problems) p.en],
      'msgs': problems,
      'way': _filmSilent == true ? SoundWay.silent.json : _soundWay.json,
      'moved_to_hall': true,
    });
    _emit();
    return problems;
  }

  /// Replaces the show. Refused while the output is locked.
  Future<void> loadShow(Show show, {String? path}) async {
    if (state.locked) throw EngineRefused.of(const Msg('engine.show_locked', 'A film is playing: stop it before opening another show.'));
    _show = show;
    _showPath = path;
    _selected = 0;
    _lastPlayed = null;
    _itemIndex = null;
    _lead = computeLead(show.sync, hubPresentationMs: _hubT, direct: show.audio.isDirect);
    final ipc = _ipc;
    if (ipc != null) {
      await _applyVenue();
      await _put('show', path ?? '');
      if (_output == Output.film) await _stop(ipc);
      if (_holdingPath != null) {
        await _loadHolding(ipc);
      } else if (_output == Output.holding) {
        await _stop(ipc);
      }
    }
    _emit();
  }

  /// Sets the show before [bind] without sending anything to mpv: a restarted app adopting the
  /// show mpv plays from (`user-data/ecoframes/show`).
  void loadShowUnbound(Show show, {String? path}) {
    _show = show;
    _showPath = path;
    _lead = computeLead(show.sync, hubPresentationMs: _hubT, direct: show.audio.isDirect);
    _emit();
  }

  /// Runs [change] (a new display or audio output: mpv restarts) unless the output is locked.
  Future<void> changeOutputs(Future<void> Function() change) async {
    if (state.locked) {
      throw EngineRefused.of(
          const Msg('engine.outputs_locked', 'OUTPUT LOCKED: the display and the audio output cannot change while a film plays.'));
    }
    await change();
  }

  // ---- what the operator does -----------------------------------------------------------------------

  /// Actions that interrupt a running film ask the operator first; BLACKOUT never does.
  bool needsConfirmation(PlayerAction a) {
    final s = state;
    // 0.47.0 (P13, our item 22): what ends a playing film asks (Stop the film, Holding picture, Next,
    // Intermission: its own question); BLACKOUT and LIGHTS UP never do. 0.49.0 (item 29, the screening test of
    // 2026-10-28): Pause asks too (resuming a paused film does not).
    return switch (a) {
      PlayerAction.playPause || PlayerAction.stopToBlack || PlayerAction.holding || PlayerAction.next ||
      PlayerAction.cueSelected || PlayerAction.openShow || PlayerAction.quit || PlayerAction.jumpOut10 ||
      PlayerAction.jumpOut20 || PlayerAction.jumpOut30 =>
        s.filmPlaying,
      _ => false,
    } ||
        // P11c: ending an intermission before its time asks too (the audience sees its slide).
        // (also in its last 15 s, when the next film waits armed behind the slide)
        (s.intermission != null &&
            switch (a) {
              PlayerAction.playPause => !s.intermission!.due,
              PlayerAction.stopToBlack || PlayerAction.holding || PlayerAction.next || PlayerAction.cueSelected => true,
              _ => false,
            });
  }

  void select(int index) {
    if (_show.items.isEmpty) return;
    _selected = index.clamp(0, _show.items.length - 1);
    _emit();
  }

  void selectBy(int delta) => select(_selected + delta);

  /// Loads item [index] paused on its first frame (its in point), with the current lead.
  Future<void> cue(int index, {bool play = false}) => _loadItem(index, play: play, arm: false);

  /// Arms item [index] for its timed start (the design notes of the player "Timed starts"): loaded paused on
  /// its first frame with the current lead, and the audio checked, while the projector keeps the
  /// holding picture (loaded with the film as a cover-art track and shown instead of the film) or
  /// black. [go] starts it. Refused while another film is loaded, or this one has started.
  @override
  Future<void> arm(int index) async {
    final s = state;
    if (s.locked && !(s.itemIndex == index && _startedFor != _load)) {
      throw EngineRefused.of(Msg('engine.arm_loaded', 'A film is loaded: ${s.item?.displayTitle ?? 'it'} must end or stop first.',
          {'title': s.item?.displayTitle}));
    }
    await _loadItem(index, play: false, arm: true);
  }

  /// Starts the armed film: the picture switches from the holding picture to the film (paused on
  /// its first frame, about 0.4 s on mpv 0.40), then the film plays. [auto] (the scheduler) refuses
  /// when the audio checks failed or BLACKOUT has stopped the sound; the operator's GO does not.
  @override
  Future<void> go({bool auto = false}) async {
    final ipc = _need();
    // 0.21.0: the film armed before an announcement is armed again at once (the announcement stops).
    if (_armedIndex == null && _ann?.rearm != null) {
      await _endAnnouncement('go');
      await _waitUntil(() => _loadedFor == _load, const Duration(seconds: 5));
    }
    final index = _armedIndex;
    if (index == null || _output != Output.film) throw EngineRefused.of(const Msg('engine.not_armed', 'No film is armed.'));
    if (auto) {
      if (_loadedFor != _load) throw EngineRefused.of(const Msg('engine.still_loading', 'the film is still loading'));
      if (_audioAlarms.isNotEmpty) throw EngineRefused.of(Msg('engine.audio_failed', 'the audio check failed: ${_audioAlarms.first}', {'problem': _audioAlarms.first}));
      if (_blackoutSilent) throw EngineRefused.of(const Msg('engine.blackout_silent', 'BLACKOUT with the sound stopped is on'));
    }
    final load = _load;
    await _waitUntil(() => _tracksFor == load || load != _load, const Duration(seconds: 3));
    // (an edit of the playlist may have renumbered it meanwhile: only a new load or a disarm counts)
    if (load != _load || _armedIndex == null) return;
    _armedIndex = null;
    _pictureVid = _filmVid ?? 'no';
    _startMode = auto ? 'auto' : 'go';
    await _put('armed', '');
    _emit();
    final plan = _fadePlan;
    if (plan != null && plan.fadeInS > 0) {
      // P11c: the slide stayed at full picture while armed; the film begins black and fades in.
      await ipc.set('contrast', -100);
      _sentContrast = _wantContrast = -100;
    }
    if (!_blackout && _blackByContrast) {
      // 0.18.0: a silent film armed on black: its picture comes by contrast (or its fade in).
      _blackByContrast = false;
      if (plan == null || plan.fadeInS <= 0) await ipc.set('contrast', 0);
    }
    if (!_blackout) {
      await ipc.set('vid', _pictureVid);
      final vid = _filmVid;
      if (vid != null) {
        // Paused, mpv shows the film's first frame once the track is switched: then play, so the
        // picture and the sound start together.
        final sw = Stopwatch()..start();
        while (sw.elapsed < const Duration(milliseconds: 1500) && load == _load) {
          final cur = await ipc.tryGet('current-tracks/video/id');
          if (cur == vid && await ipc.tryGet('video-params') is Map) break;
          await Future<void>.delayed(const Duration(milliseconds: 15));
        }
        // 0.57.8: the switch re-synced the picture (measured: it started 0.6 s in, the sound later, the lead
        // building up in slow motion): the hold from the armed start point
        if (load == _load) await _seekHold(ipc, load, setVf: true);
      }
    }
    if (load != _load) return;
    await _applySubVisibility(ipc);
    await ipc.set('pause', false);
  }

  /// Crash resume: loads item [index] at [position], paused, under BLACKOUT with the sound
  /// stopped. BLACKOUT is set before the film loads, so not one frame reaches the projector; the
  /// operator lifts it (B) and plays (Space).
  Future<void> resumeAt(int index, double position) async {
    if (state.locked) throw EngineRefused.of(const Msg('engine.resume_loaded', 'A film is loaded: stop it before resuming another.'));
    _need();
    if (!_blackout || !_blackoutSilent) await setBlackout(true, keepSound: false);
    await _loadItem(index, play: false, arm: false, startAt: position);
  }

  /// 0.46.0 (P12q): the film lost with Inclusia's card plays again by itself once the card is back
  /// ([HubRestartWatch]): from [position], from black with a fade in of [fadeInS] (as after INTERMISSION NOW).
  /// Only when nothing is loaded.
  Future<void> resumePlaying(int index, double position, {double fadeInS = 2}) async {
    if (state.locked) throw EngineRefused.of(const Msg('engine.resume_loaded', 'A film is loaded: stop it before resuming another.'));
    _need();
    if (_blackout) await setBlackout(false);
    await _loadItem(index, play: true, arm: false, startAt: position, fadeInS: fadeInS);
  }

  Future<void> _loadItem(int index,
      {required bool play, required bool arm, double? startAt, double? fadeInS, String? coverArt, bool fromIntermission = false, String? startMode}) async {
    final ipc = _need();
    if (index < 0 || index >= _show.items.length) throw EngineRefused.of(Msg('engine.no_item', 'There is no item ${index + 1}.', {'n': index + 1}));
    final item = _show.items[index];
    // P11c: an intermission item starts the intermission (its slide, its countdown).
    if (item.isIntermission) {
      if (arm) throw EngineRefused.of(const Msg('engine.intermission_not_armed', 'An intermission has no timed start.'));
      // P11h: the panel's music fades out first.
      if (_music != null) await _fadeMusicOut(how: 'intermission');
      return _startIntermission(index);
    }
    // 0.37.0 (P12d, ADR-0027 point 4): a DCP plays only as its converted copy; an encrypted one never.
    final dcp = DcpRecord.of(item);
    if (dcp != null && !dcp.plays) {
      throw EngineRefused.of(dcp.state == DcpState.encrypted
          ? Msg('engine.dcp_encrypted', '${item.displayTitle} is an encrypted DCP: it needs a KDM and a cinema server; the Show Player cannot play it.',
              {'title': item.displayTitle})
          : Msg('engine.dcp_not_converted', '${item.displayTitle} is a DCP: convert it first (before the show day), then it plays.',
              {'title': item.displayTitle}));
    }
    final film = _show.resolve(item.film);
    if (!File(film).existsSync()) {
      _addAlarm(Msg('engine.film_missing', 'Film not found: ${item.displayTitle} ($film)', {'title': item.displayTitle, 'path': film}));
      _emit();
      throw EngineRefused.of(Msg('engine.film_not_found', 'Film not found: $film', {'path': film}));
    }
    // P11h: the panel's music fades out by itself before a film loads or a timed start arms (never
    // under a film); a missing film above leaves it playing.
    if (_music != null) await _fadeMusicOut(how: arm ? 'armed' : 'film');
    // 0.57.4 (T): the holding picture's idents stop first, so Inclusia hears silence while the film is prepared (its
    // names and plan, show mode's rule 3)
    if (_output == Output.holding && _identsOn.isNotEmpty) await ipc.set('pause', true);
    // 0.43.0 (P12l): between films the app may move the sound to the output it chose meanwhile (Inclusia
    // connected, or gone) before this film loads ([switchSoundOutput]); never in a film
    final before = beforeFilmLoad;
    if (before != null) {
      try {
        await before();
      } catch (e) {
        _addAlarm(Msg('engine.sound_switch_failed', 'The sound output could not change before the film: $e', {'error': '$e'}));
      }
    }
    // 0.57.3 (Q2): the projector display's rate for this film, still between films
    final picture = beforeFilmPicture;
    if (picture != null) {
      try {
        await picture(item, index);
      } catch (e) {
        _addAlarm(Msg('engine.display_rate_failed', "The projector display's rate could not change before the film: $e", {'error': '$e'}));
      }
    }
    // 0.51.0 (P17): Inclusia gets this film's plan and caption lists first; also for a cue (Get it ready), since a Play
    // of a loaded film only resumes it and the hub refuses changes for a cued film (its report says paused); never
    // for a split film's later part (the names and lists stay as for part 1)
    final start = beforeFilmStart;
    if (start != null && (item.split?.part ?? 1) <= 1) {
      try {
        await start(item, play: play, arm: arm);
      } catch (e) {
        _addAlarm(Msg('engine.prepare_failed', 'Inclusia could not be prepared before the film: $e', {'error': '$e'}));
      } finally {
        setPreparing(null);
      }
    }
    // 0.51.0 (P17): the film's level with the venue's, before its first sound
    final ipcNow = _ipc;
    if (ipcNow != null && !ipcNow.isClosed) await _applyHallLevel(ipcNow, film: item);
    final holding = coverArt ?? _holdingPath;
    // 0.18.0: a film known to have no sound track (its video tracks' count) is armed by selecting the
    // picture to show, not by vid=no: mpv must have something to play.
    final silentVideos = _noSound[_key(film)];
    final covered = arm && holding != null && File(holding).existsSync();
    await _busyWhile(() async {
      final subs = await _prepareSubs(item);
      // The playlist may have been edited meanwhile (P3b): the item by its id.
      index = _show.items.indexWhere((it) => it.id == item.id);
      if (index < 0) {
        throw EngineRefused.of(
            Msg('engine.item_removed', '${item.displayTitle} was removed from the playlist.', {'title': item.displayTitle}));
      }
      if (_inter != null && !fromIntermission) _closeIntermission('replaced');
      _closeTest('replaced');
      _closeAnnouncement('film');
      await _darkBeforeUnload(ipc);
      ++_load;
      _playWhenLoaded = play;
      _armedIndex = arm ? index : null;
      // P11c: the fades of this load (none for an item without them: mpv's options as before).
      final fadeIn = fadeInS ?? item.fadeInS;
      final plan = FadePlan(fadeInFrom: startAt ?? item.inS ?? 0, fadeInS: fadeIn, fadeOutS: item.fadeOutS, leadS: _lead.leadMs / 1000);
      _fadePlan = plan.any ? plan : null;
      _manualFade = null;
      _fadeHidesSubs = plan.any && !plan.subtitlesShown(startAt ?? item.inS ?? 0, item.outS);
      _sentContrast = _wantContrast = plan.any ? (fadeIn > 0 && !arm ? -100 : 0) : null;
      _sentVolume = _wantVolume = plan.any ? (fadeIn > 0 ? 0 : 100) : null;
      _expectVolume = plan.any && fadeIn > 0 ? 0 : 100;
      // P11t: PLAY NOW's start says so in the log (the report's "how").
      _startMode = startMode;
      _filmVid = null;
      _pictureVid = 'auto';
      _posShift = 0;
      _expectEntry = -1;
      _filmSilent = silentVideos == null ? null : true;
      // P11p: a confirmed live mapping of the film's own tracks (ADR-0019 point 4); a record that
      // cannot play live says why (the film then plays one track on every broadcast).
      int? size;
      try {
        size = File(film).lengthSync();
      } on FileSystemException {
        size = null;
      }
      final live = liveAudioOf(item, cardChannels: _show.audio.channels, fileSize: size, layout: usbLayoutOf(_show));
      // 0.43.0 (P12l): the hall output (no Inclusia) plays the film's main track as it is (mpv's downmix), never
      // the live mapping to Inclusia's channels
      final hall = _show.audio.isHall;
      _live = hall ? null : live.live;
      // 0.57.1 (I): the places this film leaves idle that carry a later film's ident (logged per place)
      _identsOff('next');
      if (_live != null) {
        _identsOn = [
          for (final b in FilmTracksRecord.played(item)?.broadcasts ?? const <Map<String, Object?>>[])
            if (b['how'] == 'ident') {'usb': b['usb'], 'name': b['name'], 'for': b['ident_for']},
        ];
        if (_identsOn.isNotEmpty) _event(ShowEvent.idents, item: index, data: {'on': true, 'places': _identsOn});
      }
      _oneTrack = null;
      _soundWay = FilmTracksRecord.played(item)?.isMaster == true ? SoundWay.master : (_live != null ? SoundWay.live : SoundWay.track);
      // 0.57.0 (C): what this film's sound was loaded with (Apply now when the show has another one)
      _soundAtLoad = _soundKey(item);
      if (live.why != null && !hall) _addAlarm(live.why!);
      _audioAlarms.clear();
      _subIds.clear();
      _subsPending = false;
      _filmSubs = const [];
      _subPaths
        ..clear()
        ..addAll(subs);
      _media.reset();
      _outActive = item.outS;
      _appliedLead = _lead;
      // 0.57.8: the sound from its first sample, the first frame held for the lead (never a silent film, never the hall)
      final from = startAt ?? item.inS ?? 0;
      _hold = silentVideos == null && !hall && _show.sync.leadHold ? leadHoldFor(from, _appliedLead!.leadMs) : null;
      // (armed: the holding picture shows until GO, which starts the hold; under BLACKOUT the picture is off: the hold
      // starts when it is lifted before the film plays)
      _holdOn = _hold != null && !arm && !_blackout;
      _holdPassed = !_holdOn;
      _selected = index;
      _lastPlayed = index;
      _itemIndex = index;
      _output = Output.film;
      _ended = false;
      _position = startAt ?? item.inS ?? 0;
      _duration = null;
      _containerFps = null;
      _paused = true;
      _emit();
      await ipc.set('pause', true);
      await ipc.set('audio-delay', _appliedLead!.audioDelay);
      await _undoContrastBlack(ipc);
      // A silent film armed without a picture, or loaded under BLACKOUT, is held black by contrast.
      final silentBlack = silentVideos != null && ((arm && !covered) || _blackout);
      if (silentBlack) _blackByContrast = true;
      final hold = _holdOn ? _hold : null;
      final opts = <String, String>{
        if (hold != null) ...{
          // 0.57.8: the lead before the start point (else from the first frame); the hold's filter
          if (hold.start != null) 'start': _num(hold.start!),
          'vf': hold.vf,
        } else if ((startAt ?? item.inS) != null)
          'start': _num(startAt ?? item.inS!),
        // Always per file, so an out point changed during the film is undone after it (P3).
        'end': item.outS == null ? 'none' : _num(item.outS!),
        // P11p: the live mapping takes the film's audio tracks itself (mpv then selects no aid).
        if (_live == null) 'aid': '${item.aid}',
        if (_live != null) 'lavfi-complex': _live!.graph,
        // 0.56.0: the spoken version's track (this run's, [FilmTracksRecord.played]): mpv numbers it after the film's own
        if (_live != null && _live!.audioFiles.isNotEmpty) 'audio-files': _live!.audioFiles.join(Platform.isWindows ? ';' : ':'),
        // 0.43.0: a prepared master on the hall output: its first version (the original) on both sides. 0.45.0:
        // every film on the hall output has its own list (the venue's limiter above 0 dB)
        if (hall) 'af': hallAf(_hallGain, _soundWay == SoundWay.master ? hallMasterFilter : null),
        // 0.49.0 (item 33): a multichannel sound card: the film's versions to its outputs (every film its own list)
        if (_show.audio.isCard) 'af': _af(null) ?? '',
        // Dual subtitles (P3): only the chosen files, each in its track's look; the tracks (files
        // or, P10, the film's own) are selected by id once mpv has read them (sid / secondary-sid
        // stay off until then). An item that chooses nothing keeps mpv's own choice of a forced or
        // default track of the film (its offset and on/off still apply).
        'sub-delay': _num(item.subBottom.delayS),
        'secondary-sub-delay': _num(item.subTop.delayS),
        if (item.choosesSubs) ...{
          if (subs.isNotEmpty) 'sub-files': {...subs.values}.join(Platform.isWindows ? ';' : ':'),
          'sid': 'no',
          'secondary-sid': 'no',
          // A film track at the bottom gets the bottom look through mpv's text options (P10); a
          // file has its look in its ASS file. A film track at the top keeps mpv's look (strip:
          // its own ASS styles would put it anywhere).
          'sub-ass-override': item.subEmbedded(SubRole.bottom) != null ? 'force' : 'no',
          'secondary-sub-ass-override': item.subEmbedded(SubRole.top) != null ? 'strip' : 'no',
          // 0.57.0 (G): the film's own look over the show's
          if (item.subEmbedded(SubRole.bottom) != null) ...mpvTextLook(_show.lookOf(item, SubRole.bottom)),
          // 0.57.0 (B): a film track at the top where a top file would be (the top look's margin)
          if (item.subEmbedded(SubRole.top) != null) 'secondary-sub-pos': mpvTopPos(_show.lookOf(item, SubRole.top)),
        },
        // P11c: the fades, as per-file options mpv puts back after the film: black and silent at a
        // fade in's start (armed: the picture stays for the slide until GO), else as always.
        if (_fadePlan != null) ...{'contrast': '$_sentContrast', 'volume': '$_sentVolume'},
        // Armed: no picture until the track list is known, then the holding picture's track.
        if (arm && silentVideos == null) 'vid': 'no',
        if (arm && holding != null && File(holding).existsSync()) 'cover-art-files': holding,
        // 0.18.0, a film without sound: the picture's track at once (the holding picture, the external
        // track after the film's own video tracks; else the film's own, held black), never vid=no.
        if (silentVideos != null) 'vid': covered ? '${silentVideos + 1}' : 'auto',
        if (silentBlack) 'contrast': '-100',
      };
      final load = _load;
      _lastLoad = (index: index, play: play, arm: arm, startAt: startAt, fadeInS: fadeInS, coverArt: coverArt, fromIntermission: fromIntermission, load: load);
      final reply = await ipc.command(['loadfile', film, 'replace', -1, opts]);
      if (load == _load) {
        final entry = reply is Map ? reply['playlist_entry_id'] : null;
        _expectEntry = entry is int ? entry : null;
        // The start-file (and even the file-loaded) may have come before the answer.
        if (_expectEntry != null && _startedEntry == _expectEntry && _fileLoadedEntry == _expectEntry) _filmLoaded();
      }
      // (the indexes as they are now: an edit may have renumbered them)
      if (load == _load) {
        await _put('item', '${_itemIndex ?? ''}');
        await _put('armed', _armedIndex == null ? '' : '$_armedIndex');
      }
      await _put('posshift', '');
      await _put('fadefrom', _fadePlan == null ? '' : '${_fadePlan!.fadeInFrom}|${_fadePlan!.fadeInS}');
    });
    final at = _show.items.indexWhere((it) => it.id == item.id);
    _event(arm ? ShowEvent.armed : ShowEvent.cued, item: at < 0 ? index : at, data: {
      'position': startAt ?? item.inS ?? 0,
      // 0.57.8: the sound from its first sample, the first frame held this long (null: no lead)
      if (_hold != null) 'lead_hold_ms': _hold!.leadMs,
    });
  }

  /// 0.36.0 (P12c): the film's audio position now (mpv's `audio-pts`: the sound the card plays), for the
  /// captions' film clock; null without a film or an answer within 300 ms.
  Future<double?> audioPts() async {
    final ipc = _ipc;
    if (ipc == null || ipc.isClosed || _output != Output.film) return null;
    try {
      final v = await ipc.get('audio-pts').timeout(const Duration(milliseconds: 300));
      return v is num ? v.toDouble() : null;
    } catch (_) {
      return null;
    }
  }

  /// Play: resumes the loaded film (GO for an armed one); with nothing loaded, cues the selected
  /// item and plays it.
  Future<void> play() async {
    final ipc = _need();
    if (_armedIndex != null && _output == Output.film) return go();
    if (_inter != null) return resumeIntermission();
    if (_output == Output.film && !_ended) {
      await ipc.set('pause', false);
      return;
    }
    if (_show.items.isEmpty) throw EngineRefused.of(const Msg('engine.playlist_empty', 'The playlist is empty.'));
    await cue(_selected, play: true);
  }

  Future<void> pause() async {
    final ipc = _need();
    if (_output != Output.film) return;
    await ipc.set('pause', true);
  }

  Future<void> playPause() => (_output == Output.film && !_paused && !_ended) ? pause() : play();

  /// Stop to black: mpv unloads the film and shows its black, idle window.
  Future<void> stopToBlack() async {
    final ipc = _need();
    await _busyWhile(() => _stop(ipc));
  }

  /// The holding picture (black when the show has none). P11h: with the panel's music playing (not in
  /// an intermission) the music goes on with the holding picture as its picture (a track from where it
  /// was, a stream asked again).
  Future<void> showHolding() async {
    final ipc = _need();
    final s = _music;
    if (s != null && _inter == null && _holdingPath != null && File(_holdingPath!).existsSync()) {
      _beforeMusic = Output.holding;
      final at = s.cue.isStream ? null : _toDouble(await ipc.tryGet('time-pos'));
      await _loadMusicTrack(s, startS: at);
      _event(ShowEvent.holding, data: {'music': s.cue.entryId});
      _emit();
      return;
    }
    await _busyWhile(() async {
      if (_holdingPath == null) {
        await _stop(ipc);
      } else {
        await _loadHolding(ipc);
      }
    });
  }

  /// The short fades of PLAY NOW (0.28.0, P11t): the film that plays fades out over this, the new
  /// one in over this.
  static const playNowFadeS = 0.8;

  /// PLAY NOW (0.28.0, P11t; a request of 2026-10-06, the design notes of the player "Version 0.28.0
  /// (P11t)"): item [index] starts at once. A film that plays fades to black and silence over
  /// [fadeOutS] (as INTERMISSION NOW's fade), stops (mpv's black, the levels put back) and the item
  /// plays from its in point, fading in over [fadeInS] (or its own longer fade in); the projector and
  /// the kit follow as for any start (cued, started with mode `play_now`), and [ShowEvent.playNow]
  /// logs the interruption. Without a film playing it starts as Play would (its own fades): from a
  /// cued, paused, armed or ended film, the holding picture, black, a test, music or an intermission.
  /// The loaded film itself plays on (GO when armed). An intermission item starts its intermission.
  /// The app asks first in show mode (a second Shift+Enter within 2 s, or a question).
  Future<void> playNow(int index, {double fadeOutS = playNowFadeS, double fadeInS = playNowFadeS}) async {
    final ipc = _need();
    if (index < 0 || index >= _show.items.length) throw EngineRefused.of(Msg('engine.no_item', 'There is no item ${index + 1}.', {'n': index + 1}));
    final item = _show.items[index];
    final s = state;
    if (s.output == Output.film && s.itemIndex == index && !s.ended) return play();
    final cut = s.filmPlaying && _armedIndex == null;
    if (cut) {
      final from = _itemIndex!;
      _event(ShowEvent.playNow, item: from, data: {
        'position': _position,
        'to': item.id,
        'to_title': item.displayTitle,
        'fade_out_s': fadeOutS,
        'fade_in_s': item.isIntermission ? 0 : max(fadeInS, item.fadeInS),
      });
      if (fadeOutS > 0) {
        _manualFade = ManualFade(_position, fadeOutS);
        _applyFade();
        final load = _load;
        await _waitUntil(() => load != _load || _paused || _manualFade == null || _position >= _manualFade!.end - 0.02,
            Duration(milliseconds: (fadeOutS * 1000).round() + 1500));
        // Something else came meanwhile (Stop to black, another load): it wins.
        if (load != _load) return;
      }
      await ipc.set('pause', true);
      // The film unloaded, then the picture and the sound at their normal levels (the fade above set
      // them on the film; mpv puts back only a film's own per-file fades), as INTERMISSION NOW does.
      await _busyWhile(() async {
        await _stop(ipc);
        _manualFade = null;
        await _waitUntil(() => !_fadeSending, const Duration(seconds: 5));
        await ipc.set('contrast', 0);
        await ipc.set('volume', 100);
      });
    }
    // (an edit may have moved it meanwhile)
    final at = _show.items.indexWhere((it) => it.id == item.id);
    if (at < 0) {
      throw EngineRefused.of(Msg('engine.item_removed', '${item.displayTitle} was removed from the playlist.', {'title': item.displayTitle}));
    }
    await _loadItem(at,
        play: true, arm: false, fadeInS: cut && !item.isIntermission ? max(fadeInS, item.fadeInS) : null, startMode: 'play_now');
  }

  /// Next: cues the item after the loaded (or last played) one, paused on its first frame.
  Future<void> next() async {
    final n = state.nextIndex;
    if (n == null) throw EngineRefused.of(const Msg('engine.no_next', 'There is no next item.'));
    await cue(n);
  }

  /// BLACKOUT on or off. [keepSound] (default: the show's `blackout_keeps_sound`): true = the film
  /// runs on with its sound; false = the film pauses. Lifting it never starts a paused film.
  Future<void> setBlackout(bool on, {bool? keepSound}) async {
    final ipc = _need();
    final keep = keepSound ?? _show.blackoutKeepsSound;
    if (on) {
      final cutsPicture = !_blackout && _output == Output.film && !_paused && _filmVid != null;
      _blackout = true;
      _blackoutSilent = !keep;
      if (cutsPicture) {
        _posShift = _appliedLead?.audioDelay ?? 0;
        await _put('posshift', '$_posShift');
      }
      _emit();
      await _applyBlackout(ipc, on: true);
      if (!keep && _output == Output.film && !_paused) await ipc.set('pause', true);
      // P11g: a sound check under BLACKOUT with the sound stopped stops too.
      if (!keep && _output == Output.test && (_test?.hasSound ?? false)) await ipc.set('pause', true);
      // P11h: the panel's music too.
      if (!keep && _music != null && _musicLoad == _load) await ipc.set('pause', true);
      // 0.57.4 (T): the holding picture's idents too
      if (!keep && _output == Output.holding && _identsOn.isNotEmpty) await ipc.set('pause', true);
      // 0.21.0: an announcement stops (the sound stopped: nobody would hear the rest).
      if (!keep && _ann != null) await _endAnnouncement('blackout');
    } else {
      _blackout = false;
      _blackoutSilent = false;
      _posShift = 0;
      await _put('posshift', '');
      _emit();
      await _applyBlackout(ipc, on: false);
      // P11g: a sound check goes on (a film never starts by itself; a test sound may).
      if (_output == Output.test && (_test?.hasSound ?? false)) await ipc.set('pause', false);
      // P11h: the music goes on (house music is not a film).
      if (_music != null && _musicLoad == _load) await ipc.set('pause', false);
      // 0.57.4 (T): the holding picture's idents go on (unless they wait for the names)
      if (_output == Output.holding && _identsOn.isNotEmpty && !_identsHeld) await ipc.set('pause', false);
    }
    _event(ShowEvent.blackout, item: _itemIndex, data: {'on': on, 'sound': on ? keep : null, 'position': _filmPosition()});
    // P11c: the intermission's countdown is mpv's OSD: BLACKOUT hides it as well (P11g: the test's words too).
    await _updateOverlay(force: true);
    await _updateTestOverlay();
    await _drawCaption();
    _emit();
  }

  Future<void> toggleBlackout({bool? keepSound}) =>
      (_blackout && (keepSound == null || keepSound == !_blackoutSilent))
          ? setBlackout(false)
          : setBlackout(true, keepSound: keepSound);

  /// An alarm from outside the engine (the show log cannot be written, ...): a [Msg], or a String
  /// already in the operator's language.
  void reportAlarm(Object alarm) {
    _addAlarm(alarm is Msg ? alarm : Msg('text', '$alarm'));
    _emit();
  }

  void clearAlarms() {
    _alarms.clear();
    _emit();
  }

  // ---- mpv ------------------------------------------------------------------------------------------

  /// `vid=no`: black at once, the sound goes on (tested on mpv 0.40, the design notes of the player); the
  /// subtitles are hidden too. Lifting it: the picture's track again (a video-only refresh, the
  /// sound untouched): the film's, or the holding picture's while armed.
  Future<void> _applyBlackout(MpvIpc ipc, {required bool on}) async {
    if (_output == Output.film && _filmSilent == true) {
      // 0.18.0: a film without sound would stop (mpv: end of file) without a video track: black by
      // contrast instead, its time running on; lifting it gives back the fade's level or full.
      _blackByContrast = on || (_armedIndex != null && _pictureVid is! int);
      await ipc.set('contrast', _blackByContrast ? -100 : (_wantContrast ?? 0));
      if (!on) await ipc.set('vid', _pictureVid);
      await _applySubVisibility(ipc);
      await _put('blackout', on ? (_blackoutSilent ? 'silent' : 'sound') : '');
      return;
    }
    await ipc.set('vid', on ? 'no' : _pictureVid);
    // 0.57.8: lifted on a film loaded under BLACKOUT that has not played yet (the crash resume): its hold now
    if (!on && _output == Output.film && _armedIndex == null && _paused && _startedFor != _load && _hold != null && _pictureVid is int) {
      await _seekHold(ipc, _load, setVf: true);
    }
    await _applySubVisibility(ipc);
    await _put('blackout', on ? (_blackoutSilent ? 'silent' : 'sound') : '');
  }

  /// 0.57.1 (I): the idents of the loaded film's idle places ([ShowEvent.idents]); empty = none.
  List<Map<String, Object?>> _identsOn = const [];

  void _identsOff(String how) {
    if (_identsOn.isEmpty) return;
    _event(ShowEvent.idents, data: {'on': false, 'places': _identsOn, 'how': how});
    _identsOn = const [];
  }

  Future<void> _stop(MpvIpc ipc) async {
    _identsOff('stopped');
    // 0.51.0 (P17): no film, no film level
    if (_gainSent != null && _gainSent != _hallGain) await _applyHallLevel(ipc, none: true);
    _closeAnnouncement('stopped');
    if (!_interLoading) _closeIntermission('stopped');
    _closeTest(_testEnding ?? 'stopped');
    _closeMusic('stopped');
    final was = _output == Output.film ? _itemIndex : null;
    final pos = _filmPosition();
    await _darkBeforeUnload(ipc);
    ++_load;
    await ipc.command(['stop']);
    _reloadPending = false;
    await _undoContrastBlack(ipc);
    _filmSilent = null;
    _output = Output.black;
    _itemIndex = null;
    _armedIndex = null;
    _ended = false;
    _paused = true;
    _appliedLead = null;
    _pictureVid = 'auto';
    _subIds.clear();
    _subPaths.clear();
    _filmSubs = const [];
    _media.reset();
    await _put('item', '');
    await _put('armed', '');
    _event(ShowEvent.stopped, item: was, data: {'position': ?pos, 'why': ?_stopWhy});
    _soundAtLoad = null;
    _emit();
  }

  Future<void> _loadHolding(MpvIpc ipc) async {
    _identsOff('holding');
    if (_gainSent != null && _gainSent != _hallGain) await _applyHallLevel(ipc, none: true);
    _closeAnnouncement('holding');
    if (!_interLoading) _closeIntermission('holding');
    _closeTest(_testEnding ?? 'holding');
    _closeMusic('holding');
    final pic = _holdingPath!;
    if (!File(pic).existsSync()) {
      _addAlarm(Msg('engine.holding_missing', 'Holding picture not found ($pic): black instead', {'path': pic}));
      await _stop(ipc);
      return;
    }
    final was = _output == Output.film ? _itemIndex : null;
    final pos = _filmPosition();
    await _darkBeforeUnload(ipc);
    ++_load;
    await _undoContrastBlack(ipc);
    // 0.57.1 (I): between films the places the coming films use carry their idents (only when their files are made;
    // anything wrong: the holding picture silent, as before)
    String? idents;
    try {
      idents = holdingIdentsOf(_show, _lastPlayed == null ? 0 : _lastPlayed! + 1);
    } catch (_) {
      idents = null;
    }
    await ipc.command(['loadfile', pic, 'replace', if (idents != null) ...[-1, {'lavfi-complex': idents}]]);
    // 0.57.4 (T, 2026-11-24: "i also want the accessible audio channels to play during holding picture"): mpv
    // keeps `pause` from the file before (keep-open pauses a film at its end, a stop pauses it): a paused still plays no
    // sound, so between films the idents never reached Inclusia (its USB "buffering", every input -120 dBFS on 11-24).
    // Their graph plays unpaused (a still with image-display-duration=inf stays as it is); never under a silent
    // BLACKOUT. A film's load pauses again before its own loadfile, so nothing starts by itself.
    // 0.57.4 (T): unless the app first brings the next film's names (the hub hears 2 s of silence: they wait, paused)
    _identsHeld = idents != null && !(holdingIdentsMayPlay?.call() ?? true);
    if (idents != null) await ipc.set('pause', _identsHeld || (_blackout && _blackoutSilent));
    if (idents != null) {
      _identsOn = [
        for (final p in identPlacesBetween(_show, _lastPlayed == null ? 0 : _lastPlayed! + 1)?.places ?? const <IdentPlace>[])
          if (ChannelIdents.instance.files.containsKey(p.key)) {'usb': [p.usb], 'name': p.name, 'for': p.laterId},
      ];
      _event(ShowEvent.idents, data: {'on': true, 'places': _identsOn, 'holding': true});
    }
    _filmSilent = null;
    _output = Output.holding;
    _itemIndex = null;
    _armedIndex = null;
    _ended = false;
    _appliedLead = null;
    _pictureVid = 'auto';
    _subIds.clear();
    _subPaths.clear();
    _filmSubs = const [];
    _media.reset();
    await _put('item', '');
    await _put('armed', '');
    _event(ShowEvent.holding, item: was, data: {'position': ?pos});
    _emit();
  }

  /// A key of the engine's memory in mpv, or null when that mpv never had it (P11c: an mpv started by an
  /// older app has no `intermission` or `fadefrom`; mpv answers "property not found" then).
  static Future<Object?> _userData(MpvIpc ipc, String key) async {
    try {
      return await ipc.tryGet('user-data/ecoframes/$key');
    } on MpvError {
      return null;
    }
  }

  Future<void> _put(String key, String value) async {
    try {
      await _ipc?.set('user-data/ecoframes/$key', value);
    } on MpvError {
      // user-data is only the memory for a restart; the show goes on without it
    }
  }

  /// After the app restarted: what is mpv showing? Nothing on the projector changes.
  Future<void> _readBack(MpvIpc ipc) async {
    final idle = await ipc.tryGet('idle-active');
    final path = await ipc.tryGet('path');
    // (each may be missing: mpv answers "property not found" for a key it was never given, e.g.
    // `blackout` after a session without BLACKOUT)
    final itemS = await _userData(ipc, 'item');
    final armedS = await _userData(ipc, 'armed');
    final shiftS = await _userData(ipc, 'posshift');
    final bo = await _userData(ipc, 'blackout');
    final vid = await ipc.tryGet('vid');
    _paused = (await ipc.tryGet('pause')) == true;
    _ended = (await ipc.tryGet('eof-reached')) == true;
    _position = _toDouble(await ipc.tryGet('time-pos')) ?? 0;
    _duration = _toDouble(await ipc.tryGet('duration'));
    _containerFps = _toDouble(await ipc.tryGet('container-fps'));
    final delay = _toDouble(await ipc.tryGet('audio-delay'));
    _blackout = bo == 'sound' || bo == 'silent' || vid == false || vid == 'no';
    _blackoutSilent = bo == 'silent';
    _posShift = _blackout ? (double.tryParse('${shiftS ?? ''}') ?? 0) : 0;
    _position += _posShift;
    _itemIndex = null;
    // P11c: the intermission's slide or its music is the intermission's picture, not a foreign file.
    final interS = await _userData(ipc, 'intermission');
    String? interMusic;
    if (interS is String && interS.isNotEmpty) {
      try {
        interMusic = (jsonDecode(interS) as Map)['music'] as String?;
      } catch (_) {}
    }
    final testS = await _userData(ipc, 'test');
    final test = testS is String && testS.isNotEmpty ? _decodeTest(testS) : null;
    // P11h: the panel's music in the hall (what plays, which track, the picture under it).
    final musicS = await _userData(ipc, 'music');
    Map<Object?, Object?>? musicJ;
    if (musicS is String && musicS.isNotEmpty) {
      try {
        musicJ = jsonDecode(musicS) as Map<Object?, Object?>;
      } catch (_) {}
    }
    final musicCue = MusicCue.fromJson(musicJ);
    if (idle == true || path == null) {
      _output = Output.black;
    } else if (musicCue != null && musicCue.tracks.any((t) => _samePath('$path', t))) {
      final s = MusicSession(musicCue, retryDelays: musicRetryDelays);
      final at = musicCue.tracks.indexWhere((t) => _samePath('$path', t));
      for (var k = 0; k < at; k++) {
        s.next();
      }
      _music = s;
      _musicLoad = _load;
      _musicVolume = (_toDouble(await ipc.tryGet('volume')) ?? _musicVolume.toDouble()).round();
      _beforeMusic = musicJ?['before'] == Output.holding.name ? Output.holding : Output.black;
      final list = await ipc.tryGet('track-list');
      _output = _tracks(list).art != null ? Output.holding : Output.black;
    } else if (isTestPatternPath('$path') || isSoundCheckPath('$path') || isSyncTestUrl('$path')) {
      // P11g: a pattern or a sound check the app before this one put on the projector.
      _output = Output.test;
      _test = test ?? TestSignal(picture: isTestPatternPath('$path') ? '$path' : null, audio: isTestPatternPath('$path') ? null : '$path');
      _beforeTest = Output.black;
    } else if (isAnnouncementPath('$path')) {
      // 0.21.0: an announcement (or its end, held with its picture): the holding picture or black.
      final list = await ipc.tryGet('track-list');
      _output = _tracks(list).art != null ? Output.holding : Output.black;
    } else if ((_holdingPath != null && _samePath(path as String, _holdingPath!)) ||
        isSlidePath('$path') ||
        isIntermissionSlidePath('$path') ||
        (interMusic != null && _samePath('$path', interMusic))) {
      _output = Output.holding;
    } else {
      _output = Output.film;
      final i = int.tryParse('${itemS ?? ''}');
      if (i != null && i >= 0 && i < _show.items.length && _samePath('$path', _show.resolve(_show.items[i].film))) {
        _itemIndex = i;
        _selected = i;
        _lastPlayed = i;
      } else {
        _addAlarm(Msg('engine.foreign_file', 'mpv plays a file that is not in this show: $path', {'path': '$path'}));
      }
      if (delay != null) {
        _appliedLead = LeadInfo(leadMs: (-delay * 1000).round(), tMs: _lead.tMs, tFromHub: _lead.tFromHub, lagMs: _lead.lagMs);
      }
      _loadedFor = _load;
      if (_ended) _endHandledFor = _load; // do not run an end action again for what already ended
      final armed = int.tryParse('${armedS ?? ''}');
      if (armed != null && armed == _itemIndex && _paused && !_ended) _armedIndex = armed;
      final list = await ipc.tryGet('track-list');
      final tracks = _tracks(list);
      _filmVid = tracks.film;
      _tracksFor = _load;
      _filmSilent = tracks.audio == 0;
      if (_filmSilent! && _itemIndex != null) _noSound[_key(_show.resolve(_show.items[_itemIndex!].film))] = tracks.videos;
      _filmSubs = FilmSubTrack.fromTrackList(list);
      _subIds.clear();
      final sid = await ipc.tryGet('sid'), sid2 = await ipc.tryGet('secondary-sid');
      if (sid is int) _subIds[SubRole.bottom] = sid;
      if (sid2 is int) _subIds[SubRole.top] = sid2;
      _subsFor = _load;
      // 0.57.0 (C): a film taken over plays with the show as it is now (Apply now after a later change)
      final taken = _itemIndex;
      _soundAtLoad = _output == Output.film && taken != null && taken < _show.items.length ? _soundKey(_show.items[taken]) : null;
      final end = await ipc.tryGet('end');
      _outActive = end is String ? double.tryParse(end) : (end is num ? end.toDouble() : null);
      // P11c: the fades of the film that plays (a restart in the middle of one finishes it).
      if (_itemIndex != null) {
        final it = _show.items[_itemIndex!];
        final ff = '${await _userData(ipc, 'fadefrom') ?? ''}'.split('|');
        final from = double.tryParse(ff.first), fin = ff.length > 1 ? double.tryParse(ff[1]) : null;
        final plan = FadePlan(
            fadeInFrom: from ?? it.inS ?? 0, fadeInS: fin ?? it.fadeInS, fadeOutS: it.fadeOutS, leadS: (_appliedLead ?? _lead).leadMs / 1000);
        _fadePlan = plan.any ? plan : null;
        _sentContrast = _sentVolume = null;
      }
      _media
        ..reset()
        ..setFps(_containerFps);
      for (final p in MediaWatch.properties) {
        _media.update(p, await ipc.tryGet(p), pictureShown: _pictureShown, playing: !_paused && !_ended, at: _at());
      }
      _pictureVid = _armedIndex != null ? (tracks.art ?? 'no') : (_filmVid ?? 'auto');
      final inS = _itemIndex == null ? 0 : (_show.items[_itemIndex!].inS ?? 0);
      if (_armedIndex == null && (!_paused || _ended || _position > inS + 0.05)) _startedFor = _load;
      // The film may have reached its end while this was read (its eof-reached change came before
      // the film counted as loaded and was let go): handled now, as the change would have been (P8).
      if (!_ended && (await ipc.tryGet('eof-reached')) == true) _onProperty(const MpvPropertyChange('eof-reached', true));
    }
    // P11c: an intermission that was running (its slide, or the next film armed behind it).
    final inter = await _userData(ipc, 'intermission');
    if (inter is String && inter.isNotEmpty && (_output == Output.holding || _armedIndex != null || _output == Output.black)) {
      try {
        _inter = _Inter.fromJson(jsonDecode(inter) as Map<String, Object?>);
        if (_output == Output.film && _itemIndex != null) _inter!.prepared = true;
        _inter!.overlayKey = null;
      } catch (_) {
        _inter = null;
      }
    }
  }

  /// The film's own video track and the holding picture's cover-art track in mpv's track list.
  static ({int? film, int? art, int audio, int videos}) _tracks(Object? list) {
    int? film, art;
    var audio = 0, videos = 0;
    if (list is List) {
      for (final t in list) {
        if (t is Map && t['type'] == 'audio') audio++;
        if (t is Map && t['type'] == 'video' && t['external'] != true) videos++;
        if (t is! Map || t['type'] != 'video' || t['id'] is! int) continue;
        if (t['albumart'] == true) {
          if (t['external'] == true) art ??= t['id'] as int;
        } else {
          film ??= t['id'] as int;
        }
      }
    }
    return (film: film, art: art, audio: audio, videos: videos);
  }

  /// The film's own picture is on the projector (not armed, not under BLACKOUT).
  bool get _pictureShown => _output == Output.film && _armedIndex == null && !_blackout;

  /// The film time for the strip's warnings.
  String _at() {
    final s = _position < 0 ? 0 : _position.floor();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(s ~/ 3600)}:${two(s ~/ 60 % 60)}:${two(s % 60)}';
  }

  void _onProperty(MpvPropertyChange c) {
    // 0.45.0 (P12n): each new picture is fitted to the venue's screen (a wider one cropped when it says crop)
    if (c.name == 'video-params' && c.value is Map) unawaited(_fitPicture(videoParams: c.value));
    if (MediaWatch.properties.contains(c.name)) {
      if (_output != Output.film && c.name != 'current-ao') return;
      _media.update(c.name, c.value, pictureShown: _pictureShown, playing: !_paused && !_ended, at: _at());
      _emit();
      return;
    }
    switch (c.name) {
      case 'pause':
        final was = _paused;
        _paused = c.value == true;
        // 0.56.3 (F08): a held start is over once the film plays
        if (!_paused) _heldFor = -1;
        if (_output == Output.film && _itemIndex != null && was != _paused) {
          if (!_paused && _startedFor != _load) {
            _startedFor = _load;
            final mode = _startMode ?? 'play';
            _startMode = null;
            _event(ShowEvent.started, item: _itemIndex, data: {'position': _position, 'mode': mode});
            // P11c: the film after the intermission started: the intermission is over.
            final it = _inter;
            if (it != null && _show.items[_itemIndex!].id == it.nextId) _closeIntermission(mode);
          } else if (_startedFor == _load && !_ended && !(_paused && _atEnd())) {
            // (mpv pauses by itself at the end of a film, keep-open, just before eof-reached)
            _event(_paused ? ShowEvent.paused : ShowEvent.resumed, item: _itemIndex, data: {'position': _position});
          }
        }
      case 'time-pos':
        final v = _toDouble(c.value);
        // Without a picture (BLACKOUT: vid=no) mpv's time-pos follows the sound, which leads the
        // picture by the lead (seen on mpv 0.40): show the picture's time all the same.
        if (v != null && _output == Output.film) {
          // 0.57.8: the held first frame has a time the lead earlier: the start point is shown until the picture moves
          final h = _hold;
          if (!_holdPassed && !_blackout && h != null) {
            if (v >= h.fromS - 0.0005) _holdPassed = true;
            _position = h.position(v);
            _applyFade();
            _emit();
            return;
          }
          _position = _blackout ? v + _posShift : v;
          _applyFade();
        }
        // P11h: the music is heard (a reconnected stream says so once).
        final m = _music;
        if (v != null && v > 0.5 && m != null && _musicLoad == _load && _output != Output.film) {
          m.playing(_now());
          final st = m.onFallback ? MusicStatus.fallback : MusicStatus.playing;
          if (_musicStatus != st) {
            if (_musicStatus == MusicStatus.reconnecting) {
              _event(ShowEvent.music, data: {'event': 'reconnected', 'target': MusicTarget.hall.json, ...m.cue.logData});
            }
            _musicStatus = st;
          } else {
            return;
          }
        }
      case 'duration':
        if (_output == Output.film) _duration = _toDouble(c.value);
      case 'window-minimized':
        final min = c.value == true;
        if (min != _projMinimized) {
          _projMinimized = min;
          _event(ShowEvent.projectorWindow, item: _itemIndex, data: {'minimized': min, 'film_loaded': _output == Output.film});
        }
      case 'fullscreen':
        if (c.value is bool) _projFull = c.value! as bool;
        // 0.45.0: the window's shape may change: the screen's area again
        unawaited(_fitPicture());
      case 'container-fps':
        if (_output == Output.film) {
          _containerFps = _toDouble(c.value);
          _media.setFps(_containerFps);
        }
      case 'eof-reached':
        // 0.21.0: an announcement played as a file ended (it stays at its end: its picture shows).
        final a = _ann;
        if (c.value == true && a != null && !a.ducking && a.load == _load) {
          unawaited(_endAnnouncement('ended'));
          return;
        }
        // P11h: the panel's music: the next track, or a stream that ended (dropped).
        if (c.value == true && _music != null && _musicLoad == _load && _output != Output.film && _output != Output.test) {
          _musicTrackEnded();
          return;
        }
        // (0.18.0: a film without sound reports its end while it has no video track: not its end)
        if (c.value == true && _output == Output.film && _filmSilent == true && _vidOff) return;
        if (c.value == true && _output == Output.film && _loadedFor == _load && _endHandledFor != _load) {
          _endHandledFor = _load;
          _ended = true;
          _paused = true;
          final i = _itemIndex;
          if (i != null) {
            _event(ShowEvent.ended, item: i, data: {'position': _position, 'end_action': _show.items[i].endAction.json});
          }
          _emit();
          unawaited(_endAction(_load));
          return;
        }
      case 'idle-active':
        // P11h: the music's track or stream could not be opened (mpv went idle): its recovery.
        if (c.value == true && _music != null && _musicLoad == _load) {
          _musicFailed('idle');
          return;
        }
        if (c.value == true && _output != Output.black) {
          if (_reloadPending) return;
          // P11k: a film is being loaded and mpv has not answered its loadfile yet: this idle is
          // from before it (Stop to black, then a quick cue: mpv's "idle" can come after the cue
          // began; a loaded PC made it lose the film to black without an alarm in the real-mpv
          // tests). After the answer an idle counts again (a film that cannot play).
          if (_output == Output.film && _expectEntry == -1 && _busy > 0) return;
          if (_output == Output.test) _closeTest('ended');
          _output = Output.black;
          _itemIndex = null;
          _ended = false;
        }
      default:
        return;
    }
    _emit();
  }

  void _onEvent(MpvEvent e) {
    switch (e.name) {
      case 'client-message':
        // 0.45.2 (P12p): a key in the projector's window (the bindings of [bind], one screen)
        final args = e.data['args'];
        if (args is List && args.length == 2 && args[0] == projectorKeyMessage) {
          final k = ProjectorKey.values.where((v) => v.name == args[1]).firstOrNull;
          if (k != null && !_projectorKeys.isClosed) _projectorKeys.add(k);
        }
      case 'start-file':
        final entry = e.data['playlist_entry_id'];
        _startedEntry = entry is int ? entry : null;
      case 'file-loaded':
        _fileLoadedEntry = _startedEntry;
        if (_expectEntry == -1) return; // loadfile's answer has not come yet
        if (_expectEntry != null && _startedEntry != _expectEntry) return; // the file before ours
        _filmLoaded();
      case 'end-file':
        // P11h: the music's track or stream failed (or a stream ended).
        if (_music != null && _musicLoad == _load && (e.data['reason'] == 'error' || e.data['reason'] == 'eof')) {
          final err = e.data['file_error'];
          if (e.data['reason'] == 'eof') {
            _musicTrackEnded();
          } else {
            _musicFailed('error', error: err == null ? null : '$err');
          }
          return;
        }
        final a = _ann;
        if (e.data['reason'] == 'error' && a != null && !a.ducking && a.load == _load) {
          final err = '${e.data['file_error'] ?? 'error'}';
          _addAlarm(Msg('engine.announce_error', 'mpv could not play the announcement: $err', {'error': err}));
          unawaited(_endAnnouncement('error'));
          return;
        }
        if (e.data['reason'] == 'error' && _output == Output.test) {
          final err = '${e.data['file_error'] ?? 'error'}';
          _addAlarm(Msg('engine.test_error', 'mpv could not play the test: $err', {'error': err}));
          _closeTest('error');
          _output = Output.black;
          _emit();
        }
        // 0.18.0: an arm (vid=no) or a load under BLACKOUT of a film mpv did not know was without
        // sound: nothing to play. Known now: loaded again with the picture's track, once.
        final last = _lastLoad;
        if (e.data['reason'] == 'error' &&
            _output == Output.film &&
            '${e.data['file_error']}'.contains('no audio or video data') &&
            last != null &&
            last.load == _load &&
            _itemIndex != null &&
            !_noSound.containsKey(_key(_show.resolve(_show.items[_itemIndex!].film)))) {
          _noSound[_key(_show.resolve(_show.items[_itemIndex!].film))] = 1;
          _lastLoad = null;
          // (mpv's idle that follows the failed load is not the end of the film loaded again)
          _reloadPending = true;
          unawaited(_loadItem(last.index,
                  play: last.play,
                  arm: last.arm,
                  startAt: last.startAt,
                  fadeInS: last.fadeInS,
                  coverArt: last.coverArt,
                  fromIntermission: last.fromIntermission)
              .catchError((Object err) {
            _reloadPending = false;
            _addAlarm(Msg('engine.reload_failed', 'The film could not be loaded again: $err', {'error': '$err'}));
          }));
          return;
        }
        if (e.data['reason'] == 'error' && _output == Output.film) {
          final t = state.item?.displayTitle;
          final err = '${e.data['file_error'] ?? 'error'}';
          _addAlarm(Msg('engine.play_error', 'mpv could not play ${t ?? 'the film'}: $err', {'title': t, 'error': err}));
          _output = Output.black;
          _itemIndex = null;
          _emit();
        }
    }
  }

  /// The entry of the last `file-loaded`.
  int? _fileLoadedEntry;

  /// The last film load's arguments (0.18.0: loaded again once when mpv found nothing to play).
  ({int index, bool play, bool arm, double? startAt, double? fadeInS, String? coverArt, bool fromIntermission, int load})? _lastLoad;

  /// A film is being loaded again after mpv found nothing to play in it (0.18.0).
  bool _reloadPending = false;

  /// The picture's track is off now (BLACKOUT's vid=no, or armed without a picture).
  bool get _vidOff => _blackout || _pictureVid == 'no';

  /// A film's path as the caches key it.
  static String _key(String p) => Platform.isWindows ? p.replaceAll('/', r'\').toLowerCase() : p;

  /// A contrast BLACKOUT of a silent film ends with it: the next file gets full contrast, and vid=no
  /// while BLACKOUT is on (as every other file under BLACKOUT).
  Future<void> _undoContrastBlack(MpvIpc ipc) async {
    if (!_blackByContrast) return;
    _blackByContrast = false;
    await ipc.set('contrast', 0);
    if (_blackout) await ipc.set('vid', 'no');
  }

  /// 0.57.8: starts the lead's hold again, the film paused at its start point: after mpv re-synced the picture by
  /// itself (a `lavfi-complex` set after the load moved the start and let the lead build up slowly; the armed GO's
  /// switch to the film's picture, BLACKOUT lifted: both lost the start), and for a jump. [setVf]: the hold's filter
  /// goes on the file first (a new start point, or none yet). Then waits (up to 1.5 s) until mpv has the held frame.
  Future<void> _seekHold(MpvIpc ipc, int load, {bool setVf = false}) async {
    final h = _hold;
    if (h == null || _vidOff) return;
    if (setVf || !_holdOn) await ipc.set('file-local-options/vf', h.vf);
    if (load != _load) return;
    _holdOn = true;
    _holdPassed = false;
    await ipc.command(h.seek);
    final sw = Stopwatch()..start();
    while (sw.elapsed < const Duration(milliseconds: 1500) && load == _load) {
      if (await ipc.tryGet('seeking') != true) break;
      await Future<void>.delayed(const Duration(milliseconds: 15));
    }
  }

  /// 0.57.8: the hold's filter off the file (a frame step: its `select` would hide what comes before the start point).
  Future<void> _holdOff(MpvIpc ipc) async {
    if (!_holdOn) return;
    _holdOn = false;
    _holdPassed = true;
    await ipc.set('file-local-options/vf', '');
  }

  void _filmLoaded() {
    _reloadPending = false;
    if (_output == Output.film && _loadedFor != _load) {
      _loadedFor = _load;
      // P11p: mpv gone while the film's tracks are read (it quit or crashed: the supervisor says so and
      // starts a new one) is not an error of this film.
      unawaited(_afterFilmLoaded(_load).catchError((Object _) {}, test: (e) => e is MpvDisconnected));
    }
  }

  Future<void> _afterFilmLoaded(int load) async {
    final ipc = _ipc;
    if (ipc == null) return;
    final list = await ipc.tryGet('track-list');
    final tracks = _tracks(list);
    if (load != _load) return;
    _filmVid = tracks.film;
    _tracksFor = load;
    final path = _itemIndex == null ? null : _key(_show.resolve(_show.items[_itemIndex!].film));
    _filmSilent = tracks.audio == 0;
    if (path != null) {
      if (tracks.audio == 0) {
        _noSound[path] = tracks.videos;
      } else {
        _noSound.remove(path);
      }
    }
    await _selectSubs(ipc, list, load);
    if (load != _load) return;
    // 0.57.0 (A): a subtitle change made while mpv was still reading the film
    if (_subsPending) {
      _subsPending = false;
      await _applySubsLive(ipc, why: 'after_load');
      if (load != _load) return;
    }
    // 0.41.0 (P12h): a film that plays one track puts it on the first broadcast's channels, never where the card's
    // speaker layout would (a mono track on FC = USB 3): the track's channels are known now (mpv's track list), so
    // the one-track mapping is set for this file only before the audio check and the start
    // (0.43.0: not on the hall output, which plays the track as it is)
    if (_filmSilent != true && _live == null && _soundWay == SoundWay.track && _itemIndex != null && !_show.audio.isHall) {
      final it = _show.items[_itemIndex!];
      final n = selectedAudioChannels(list, it.aid);
      if (needsOneTrackGraph(trackChannels: n, cardChannels: _show.audio.channels)) {
        final g = oneTrackGraph(aid: it.aid, trackChannels: n!, cardChannels: _show.audio.channels, layout: usbLayoutOf(_show));
        await ipc.set('file-local-options/lavfi-complex', g);
        if (load != _load) return;
        _oneTrack = g;
        // 0.57.8: mpv re-synced the picture for the new graph (measured: the in point lost, the lead built up over a
        // second or more): the hold again, before the film starts
        if (_holdOn && _armedIndex == null) {
          await _seekHold(ipc, load);
          if (load != _load) return;
        }
      }
    }
    if (_armedIndex != null) {
      _pictureVid = tracks.art ?? 'no';
      if (!_blackout && tracks.art != null) await ipc.set('vid', tracks.art);
    } else {
      _pictureVid = _filmVid ?? 'auto';
    }
    _emit();
    // 0.18.0: a film without a sound track opens no audio output: nothing to wait for or check. It
    // plays (and starts by itself) as any film, with a warning: nothing goes to the kit.
    final problems = _filmSilent == true
        ? const <Msg>[]
        : await checkAudio(ipc, _show.audio, _appliedLead ?? _lead,
            timeout: audioCheckTimeout, volume: _expectVolume, live: _live?.graph ?? _oneTrack, gainDb: _outGain);
    if (load != _load) return;
    if (_filmSilent == true) {
      final t = state.item?.displayTitle ?? '';
      _addAlarm(Msg('engine.no_sound', '$t has no sound track: it plays as a picture alone, and nothing goes to Inclusia and the phones.',
          {'title': t}));
    }
    // 0.56.3 (F07): one alarm per cause (the log below keeps every problem)
    final alarms = audioAlarmsOf(problems);
    _audioAlarms
      ..clear()
      ..addAll(alarms);
    _event(ShowEvent.audioCheck,
        item: _itemIndex,
        data: {
          'problems': [for (final p in problems) p.en],
          'msgs': problems,
          if (_filmSilent == true) 'no_sound_track': true,
          'way': _filmSilent == true ? SoundWay.silent.json : _soundWay.json,
          if (_live != null) 'live': {'usb_layout': _live!.usbLayout, 'versions': _live!.versions, 'gains': _live!.gains},
          if (_oneTrack != null) 'one_track': _oneTrack,
        });
    if (_playWhenLoaded && _armedIndex == null) {
      _playWhenLoaded = false;
      if (problems.isEmpty && !_blackoutSilent) {
        await ipc.set('pause', false);
      } else {
        // 0.56.3 (F08, our card of 2026-11-18): the film stays paused at its start (as before), and now says so:
        // the hall would otherwise wait in silence with nobody told why
        final t = state.item?.displayTitle ?? '';
        final why = alarms.isNotEmpty
            ? alarms.first
            : const Msg('engine.held_blackout', 'BLACKOUT with the sound off is on');
        _startHeld = StartHeld(title: t, how: _startMode == 'play_now' ? 'play_now' : 'auto', why: why);
        _heldFor = load;
        _event(ShowEvent.autoStartHeld, item: _itemIndex, data: {
          'title': t,
          'how': _startHeld!.how,
          'why': why.en,
          'code': why.code,
          'problems': [for (final p in problems) p.en],
          'blackout_silent': _blackoutSilent,
        });
      }
    }
    _emit();
  }

  Future<void> _endAction(int load) async {
    final ipc = _ipc;
    final index = _itemIndex;
    if (ipc == null || index == null) return;
    final action = _show.items[index].endAction;
    final title = _show.items[index].displayTitle;
    final next = index + 1 < _show.items.length ? index + 1 : null;
    try {
      switch (action) {
        case EndAction.hold:
          return;
        case EndAction.black:
          await _stop(ipc);
        case EndAction.holding:
          await showHolding();
        case EndAction.next || EndAction.cueNext:
          if (next == null) {
            await showHolding();
          } else {
            await cue(next, play: action == EndAction.next);
          }
      }
    } on EngineRefused catch (e) {
      _addAlarm(Msg('engine.end_refused', 'End of $title: ${e.reason}', {'title': title, 'reason': e.msg}));
      if (load == _load) await _stop(ipc);
    } catch (e) {
      _addAlarm(Msg('engine.end_failed', 'End of $title: $e', {'title': title, 'error': '$e'}));
    }
    _emit();
  }

  // ---- fades (P11c) -------------------------------------------------------------------------------------

  /// The fades of the loaded film; null = none (mpv's contrast and volume are never touched then).
  FadePlan? _fadePlan;

  /// INTERMISSION NOW's fade on a playing film.
  ManualFade? _manualFade;

  /// What mpv has (sent) and what the position asks for; null = not fading.
  int? _sentContrast, _sentVolume, _wantContrast, _wantVolume;
  bool _fadeSending = false;

  /// The volume the audio check expects after a load: 0 for a film that fades in.
  int _expectVolume = 100;

  /// P11p: the loaded film's live mapping (its own tracks to the USB channels), and how its sound
  /// reaches Inclusia.
  LiveAudio? _live;

  /// 0.41.0 (P12h): the one-track mapping of the film that plays ([oneTrackGraph]), null when it plays as it is.
  String? _oneTrack;
  SoundWay _soundWay = SoundWay.track;

  /// The picture's and the sound's levels for the position mpv reported; sent when they change
  /// (one `set_property` each, a few dozen in a 2 s fade).
  void _applyFade() {
    final ipc = _ipc;
    final plan = _fadePlan, man = _manualFade;
    if (ipc == null || ipc.isClosed || _output != Output.film || _armedIndex != null || (plan == null && man == null)) return;
    // 0.42.0 (our loaded gate, "the volume is 18.0, not 100"): only for the film mpv has loaded for this
    // load. A position of the film that was playing, arriving while Stop to black (or the next load) waits
    // for mpv, would send a step after mpv's `stop`: mpv puts back only a film's own per-file levels, so
    // that step would stay mpv's volume and the next film's audio check would refuse it.
    if (_loadedFor != _load) return;
    final end = _outActive ?? _duration;
    var pic = plan?.picture(_position, end) ?? 1.0;
    var snd = plan?.sound(_position, end) ?? 1.0;
    if (man != null) {
      final m = man.level(_position);
      pic = min(pic, m);
      snd = min(snd, m);
    }
    _wantContrast = contrastFor(pic);
    _wantVolume = volumeFor(snd);
    if (!_fadeSending) unawaited(_sendFade(ipc, _load));
    // 0.45.2 (P12p): the subtitles leave with the fade's first step (a manual fade's too) and stay off on the black.
    final hide = man != null || (plan != null && !plan.subtitlesShown(_position, end));
    if (hide != _fadeHidesSubs) {
      _fadeHidesSubs = hide;
      unawaited(_applySubVisibility(ipc).catchError((Object _) {}));
    }
  }

  /// 0.45.2 (P12p): a fade keeps the subtitles off ([FadePlan.subtitlesShown]; a manual fade from its start).
  bool _fadeHidesSubs = false;

  /// 0.45.2 (P12p): before a faded film gives way to the next file (the intermission's slide or music, the holding
  /// picture, the next film, a stop): its picture off for this file only (`file-local-options/vid=no`: black, the
  /// subtitles with it). mpv puts the film's per-file `contrast` back when the next load ends the film and drew the
  /// film's last frame again at full picture until the next file's first one: our take on 0.45.1 saw about
  /// 2 frames of the film between the black and the intermission slide (reproduced in p12p_mpv_test). A film held
  /// black by contrast because it has no sound is left as it is (without a video track it would end by itself).
  Future<void> _darkBeforeUnload(MpvIpc ipc) async {
    if (_output != Output.film || _loadedFor != _load || _blackByContrast || _filmSilent == true) return;
    if ((_sentContrast ?? 0) >= 0 && (_wantContrast ?? 0) >= 0 && _manualFade == null) return;
    _fadeHidesSubs = true;
    try {
      await ipc.set('file-local-options/vid', 'no');
      await _applySubVisibility(ipc);
    } on MpvError {
      // (mpv went on to the next file meanwhile: nothing of the film is left to show)
    }
  }

  Future<void> _sendFade(MpvIpc ipc, int load) async {
    _fadeSending = true;
    try {
      while (load == _load && _loadedFor == load && (_wantContrast != _sentContrast || _wantVolume != _sentVolume)) {
        final c = _wantContrast, v = _wantVolume;
        if (c != null && c != _sentContrast) {
          if (!_blackByContrast) await ipc.set('contrast', c);
          _sentContrast = c;
        }
        // P11m: the load may have changed while mpv answered (Stop to black, the next film): a step
        // sent after mpv's stop would stay mpv's volume for the next film (its audio check refuses it).
        if (load != _load) break;
        if (v != null && v != _sentVolume) {
          await ipc.set('volume', v);
          _sentVolume = v;
        }
      }
    } catch (_) {
      // the next position tries again
    } finally {
      _fadeSending = false;
    }
  }

  // ---- the intermission (P11c) --------------------------------------------------------------------------

  _Inter? _inter;

  /// The intermission is loading its slide: the stop and the holding picture it uses do not end it.
  bool _interLoading = false;

  int? _indexOf(String? id) {
    if (id == null) return null;
    final i = _show.items.indexWhere((it) => it.id == id);
    return i < 0 ? null : i;
  }

  IntermissionView _interView(_Inter it) => IntermissionView(
        title: it.title,
        startedUtc: it.started,
        endsUtc: it.ends,
        nowUtc: _now(),
        lengthS: it.lengthS,
        end: it.end,
        itemIndex: _indexOf(it.itemId),
        itemId: it.itemId,
        music: it.music,
        unplanned: it.unplanned,
        nextIndex: _indexOf(it.nextId),
        nextTitle: it.nextTitle,
        resumeAt: it.resumeAt,
        prepared: it.prepared && _armedIndex != null && _armedIndex == _indexOf(it.nextId),
      );

  /// The intermission item [index] begins: its slide (and music) on the projector, its countdown.
  Future<void> _startIntermission(int index) async {
    final item = _show.items[index];
    final c = item.intermission ?? const IntermissionConfig();
    final n = index + 1 < _show.items.length && !_show.items[index + 1].isIntermission ? _show.items[index + 1] : null;
    // 0.33.0 (P11y): a pre-show template's entries follow each other: the next intermission item.
    final ni = index + 1 < _show.items.length && _show.items[index + 1].isIntermission ? _show.items[index + 1] : null;
    final now = _now();
    _selected = index;
    _lastPlayed = index;
    // 0.33.0 (P11y): the elastic entry ends at its wall-clock time (never before now).
    var ends = now.add(Duration(seconds: c.lengthS));
    final until = c.until;
    if (until != null) {
      final at = showTimeToUtc(AthensTime(now).showDay, until).utc;
      ends = at.isAfter(now) ? at : now;
    }
    await _beginIntermission(_Inter(
      title: item.displayTitle,
      started: now,
      ends: ends,
      lengthS: c.lengthS,
      end: c.end,
      itemId: item.id,
      music: c.music == null ? null : _show.resolve(c.music!),
      musicVolume: c.musicVolume,
      nextId: n?.id,
      nextTitle: n?.displayTitle,
      // 0.45.1 (P12o): the player's own holding slide (an example template's), else the intermission slide
      picture: c.picture == null ? null : (isPlayerPicture(c.picture) ? _holdingPath : _show.resolve(c.picture!)),
      quiet: item.extra['from_template'] != null,
      nextInterId: ni?.id,
      prompt: c.prompt,
      announce: c.announce,
    ));
  }

  Future<void> _beginIntermission(_Inter it) async {
    final ipc = _need();
    _closeIntermission('replaced');
    _closeTest('replaced');
    String? slide;
    intermissionColours = null;
    final picture = it.picture;
    if (picture != null && File(picture).existsSync()) {
      // 0.33.0 (P11y): a template's entry shows its own picture.
      slide = picture;
    } else {
      if (picture != null) {
        _addAlarm(Msg('engine.intermission_picture', 'The picture was not found ($picture): the intermission slide instead', {'path': picture}));
      }
      try {
        slide = await intermissionSlide?.call(it.nextTitle);
      } catch (e) {
        _addAlarm(Msg('engine.intermission_slide', 'The intermission slide could not be made: $e', {'error': '$e'}));
      }
    }
    it.slide = slide;
    final music = it.music;
    final musicOk = music != null && File(music).existsSync();
    if (music != null && !musicOk) {
      _addAlarm(Msg('engine.music_missing', 'The intermission music was not found ($music): silence instead', {'path': music}));
    }
    await _busyWhile(() async {
      _interLoading = true;
      try {
        await _loadIntermissionPicture(ipc, it);
      } finally {
        _interLoading = false;
      }
    });
    _inter = it;
    await _put('intermission', jsonEncode(it.toJson()));
    _event(ShowEvent.intermission, item: _indexOf(it.itemId), data: {
      'planned_s': it.lengthS,
      'end': it.end.json,
      'music': ?it.music,
      'unplanned': it.unplanned,
      'title': it.title,
      'next': ?it.nextTitle,
      'ends': AthensTime(it.ends).hms,
      'prompt': ?it.prompt,
      'announce': ?it.announce,
    });
    await _updateOverlay(force: true);
    _emit();
  }

  /// The intermission's picture on the projector: its own music (looped, on every channel) with the
  /// slide as its picture, or the slide alone, or black (P11h: also after the panel's music in it).
  Future<void> _loadIntermissionPicture(MpvIpc ipc, _Inter it) async {
    final music = it.music;
    final musicOk = music != null && File(music).existsSync();
    final slide = it.slide;
    _closeMusic('intermission');
    _closeAnnouncement('intermission');
    await _darkBeforeUnload(ipc);
    ++_load;
    if (musicOk) {
      _interMusicLoad = _load;
      // The music on every channel of the hub's card, looped, at its level, with the slide as its picture.
      await ipc.command([
        'loadfile', music, 'replace', -1, {
          'loop-file': 'inf',
          'volume': '${it.musicVolume}',
          'af': _musicAf(),
          'audio-display': 'external-first',
          'aid': '1',
          'cover-art-files': ?slide,
        }
      ]);
      // P11h: the panel's music under BLACKOUT with the sound stopped leaves mpv paused; the
      // intermission's own music plays on as in P11c (BLACKOUT never paused it).
      await ipc.set('pause', false);
    } else if (slide != null) {
      await ipc.command(['loadfile', slide, 'replace']);
    } else {
      await ipc.command(['stop']);
    }
    _output = (musicOk || slide != null) ? Output.holding : Output.black;
    _itemIndex = null;
    _armedIndex = null;
    _ended = false;
    _paused = !musicOk;
    _appliedLead = null;
    _pictureVid = 'auto';
    _fadePlan = null;
    _manualFade = null;
    _subIds.clear();
    _subPaths.clear();
    _filmSubs = const [];
    _media.reset();
    await _put('item', '');
    await _put('armed', '');
  }

  /// INTERMISSION NOW (P11c): the playing film fades to black and silence over [fadeS], pauses, and the
  /// intermission slide comes with its countdown of [lengthS]; the film starts again [backS] before
  /// where it stopped, with a fade in of [fadeInS]. Only on a film that has started and is not at its
  /// end, never on an armed one. The app asks the operator first.
  Future<void> intermissionNow({
    int lengthS = IntermissionConfig.defaultLengthS,
    IntermissionEnd end = IntermissionEnd.go,
    double fadeS = 2,
    double backS = 5,
    double fadeInS = 2,
    String? music,
    int musicVolume = IntermissionConfig.defaultMusicVolume,
  }) async {
    final ipc = _need();
    final i = _itemIndex;
    if (_output != Output.film || i == null) throw EngineRefused.of(const Msg('engine.no_film', 'No film is loaded.'));
    if (_armedIndex != null) {
      throw EngineRefused.of(const Msg('engine.intermission_armed', 'The film waits for its timed start: there is nothing to interrupt.'));
    }
    if (_startedFor != _load) throw EngineRefused.of(const Msg('engine.intermission_not_started', 'The film has not started yet.'));
    if (_ended) throw EngineRefused.of(const Msg('engine.intermission_ended', 'The film is at its end: the next item is in the playlist.'));
    if (_inter != null) throw EngineRefused.of(const Msg('engine.intermission_running', 'An intermission is already running.'));
    final item = _show.items[i];
    if (!_paused && fadeS > 0 && !_blackout) {
      _manualFade = ManualFade(_position, fadeS);
      _applyFade();
      final load = _load;
      await _waitUntil(() => load != _load || _paused || _position >= _manualFade!.end - 0.02,
          Duration(milliseconds: (fadeS * 1000).round() + 1500));
      // 0.45.2 (P12p): the film reached its end during the fade (asked in a part's last seconds): its end action goes
      // on (a split film's own intermission, the next film), never a second intermission over it; the operator is told.
      if (_endHandledFor == load) {
        if (load == _load) _manualFade = null;
        throw EngineRefused.of(const Msg('engine.intermission_ended', 'The film is at its end: the next item is in the playlist.'));
      }
      if (load != _load) return;
    }
    final p = _position;
    await ipc.set('pause', true);
    final resumeAt = _ms(max(item.inS ?? 0, p - backS));
    _event(ShowEvent.intermissionNow, item: i, data: {'position': p, 'resume_at': resumeAt, 'planned_s': lengthS});
    // The film unloaded (its own fades put back by mpv), then the picture and the sound at their
    // normal levels before the slide (the fade above set them on the film).
    await _busyWhile(() async {
      _interLoading = true;
      try {
        await _stop(ipc);
      } finally {
        _interLoading = false;
      }
      _manualFade = null;
      // 0.24.0 (found under load): a fade step still on its way would land after the levels below
      // and stay mpv's volume for the film's return (its audio check then refuses "the volume is 18")
      await _waitUntil(() => !_fadeSending, const Duration(seconds: 5));
      await ipc.set('contrast', 0);
      await ipc.set('volume', 100);
    });
    final now = _now();
    _lastPlayed = i;
    await _beginIntermission(_Inter(
      title: 'Intermission',
      started: now,
      ends: now.add(Duration(seconds: lengthS)),
      lengthS: lengthS,
      end: end,
      music: music,
      musicVolume: musicVolume,
      unplanned: true,
      nextId: item.id,
      nextTitle: item.displayTitle,
      resumeAt: resumeAt,
      resumeFadeS: fadeInS,
    ));
  }

  /// Resume now (and GO once its time came): the film after the intermission starts. Armed behind
  /// the slide already: GO; else it is loaded and plays.
  Future<void> resumeIntermission() async {
    final it = _inter;
    if (it == null) throw EngineRefused.of(const Msg('engine.no_intermission', 'No intermission is running.'));
    if (it.preparing) await _waitUntil(() => !it.preparing, const Duration(seconds: 15));
    if (_armedIndex != null && _output == Output.film) return go();
    // 0.33.0 (P11y): the next entry of a pre-show template is an intermission item: it begins.
    final nextInter = _indexOf(it.nextInterId);
    if (it.nextId == null && nextInter != null) return _startIntermission(nextInter);
    final index = _indexOf(it.nextId);
    // 0.18.0 (our test of 0.17.0): the film after the intermission is loaded already (its
    // audio check failed, or it was cued): play it, never load it again (Play looped on re-cueing).
    if (index != null && _output == Output.film && _itemIndex == index && !_ended && _loadedFor == _load) {
      await _need().set('pause', false);
      return;
    }
    if (index == null) {
      _closeIntermission('holding');
      await showHolding();
      return;
    }
    await _loadItem(index,
        play: true, arm: false, startAt: it.resumeAt, fadeInS: it.unplanned ? it.resumeFadeS : null, fromIntermission: true);
  }

  /// The intermission ends [delta] later (or earlier; never before now).
  void moveIntermissionEnd(Duration delta) {
    final it = _inter;
    if (it == null) throw EngineRefused.of(const Msg('engine.no_intermission', 'No intermission is running.'));
    final now = _now();
    var ends = it.ends.add(delta);
    if (ends.isBefore(now)) ends = now;
    it.ends = ends;
    if (ends.isAfter(now)) it.dueNoted = false;
    _event(ShowEvent.intermissionChanged,
        item: _indexOf(it.itemId), data: {'delta_s': delta.inSeconds, 'ends': AthensTime(ends).hms, 'end': it.end.json});
    unawaited(_put('intermission', jsonEncode(it.toJson())));
    unawaited(_updateOverlay(force: true));
    _emit();
  }

  /// How the intermission ends: GO (the operator) or by itself at its time.
  void setIntermissionEnd(IntermissionEnd e) {
    final it = _inter;
    if (it == null) throw EngineRefused.of(const Msg('engine.no_intermission', 'No intermission is running.'));
    if (it.end == e) return;
    it.end = e;
    _event(ShowEvent.intermissionChanged, item: _indexOf(it.itemId), data: {'end': e.json, 'ends': AthensTime(it.ends).hms});
    unawaited(_put('intermission', jsonEncode(it.toJson())));
    if (e == IntermissionEnd.auto && _interView(it).due) unawaited(_autoResume(it));
    _emit();
  }

  /// Once a second (the app's clock): the countdown on the slide, the next film armed behind the
  /// slide [IntermissionView.prepareBefore] before the end, and the end itself.
  Future<void> tick() async {
    final it = _inter;
    if (it == null) return;
    final v = _interView(it);
    await _updateOverlay();
    if (!it.prepared && !it.preparing && !it.prepareFailed && it.nextId != null && v.remaining <= IntermissionView.prepareBefore) {
      unawaited(_prepareNext(it));
    }
    if (v.due && !it.dueNoted) {
      it.dueNoted = true;
      _event(ShowEvent.intermissionDue, item: _indexOf(it.itemId), data: {'end': it.end.json});
      if (it.end == IntermissionEnd.auto) unawaited(_autoResume(it));
    }
    _emit();
  }

  /// The next film loaded paused behind the slide (as a timed start's arm), after the music faded out.
  Future<void> _prepareNext(_Inter it) async {
    final ipc = _ipc;
    if (ipc == null || ipc.isClosed) return;
    it.preparing = true;
    try {
      // 0.21.0: an announcement (int_resume) plays to its end first.
      if (_ann != null) await _waitUntil(() => _ann == null || _inter != it, const Duration(seconds: 120));
      if (_music != null) {
        // P11h: the panel's music as the intermission's house music fades out the same way.
        await _fadeMusicOut(how: 'intermission');
      } else if (it.music != null && _output == Output.holding) {
        const steps = 10;
        for (var k = 1; k <= steps; k++) {
          if (_inter != it || _output != Output.holding) return;
          await ipc.set('volume', (it.musicVolume * (steps - k) / steps).round());
          await Future<void>.delayed(musicFadeOut ~/ steps);
        }
      }
      final index = _indexOf(it.nextId);
      if (_inter != it) return;
      if (index == null) {
        it.prepareFailed = true;
        return;
      }
      await _loadItem(index,
          play: false,
          arm: true,
          startAt: it.resumeAt,
          fadeInS: it.unplanned ? it.resumeFadeS : null,
          coverArt: it.slide,
          fromIntermission: true);
      it.prepared = _inter == it && _armedIndex == _indexOf(it.nextId);
    } on EngineRefused catch (e) {
      it.prepareFailed = true;
      _addAlarm(Msg('engine.intermission_prepare', 'The film after the intermission could not be loaded: ${e.reason}', {'reason': e.msg}));
    } finally {
      it.preparing = false;
      _emit();
    }
  }

  /// [IntermissionEnd.auto]: the film starts by itself at the end (when its audio check passed).
  Future<void> _autoResume(_Inter it) async {
    await _waitUntil(() => _inter != it || (!it.preparing && _ann == null), Duration(seconds: _ann == null ? 15 : 150));
    if (_inter != it) return;
    try {
      if (_armedIndex != null && _output == Output.film) {
        await go(auto: true);
      } else if (it.nextId == null && _indexOf(it.nextInterId) != null) {
        await _startIntermission(_indexOf(it.nextInterId)!);
      } else if (!it.prepareFailed) {
        await resumeIntermission();
      }
    } on EngineRefused catch (e) {
      _addAlarm(Msg('engine.intermission_auto', 'The film did not start by itself after the intermission: ${e.reason}. GO (Space) starts it.',
          {'reason': e.msg}));
      _emit();
    }
  }

  /// The intermission is over ([how]: go, auto, play, stopped, holding, replaced).
  void _closeIntermission(String how) {
    final it = _inter;
    if (it == null) return;
    _inter = null;
    final ipc = _ipc;
    if (ipc != null && !ipc.isClosed) {
      unawaited(() async {
        try {
          await ipc.command(['osd-overlay', countdownOverlayId, 'none', '']);
        } catch (_) {}
        await _put('intermission', '');
      }());
    }
    _event(ShowEvent.intermissionEnd, item: _indexOf(it.itemId), data: {
      'length_s': (_now().difference(it.started).inMilliseconds / 1000).round(),
      'planned_s': it.lengthS,
      'how': how,
      'unplanned': it.unplanned,
      'title': it.title,
      'next': ?it.nextTitle,
    });
    _emit();
  }

  /// The countdown over the slide, drawn by mpv (its OSD); hidden under BLACKOUT.
  Future<void> _updateOverlay({bool force = false}) async {
    final it = _inter;
    final ipc = _ipc;
    if (it == null || ipc == null || ipc.isClosed) return;
    final v = _interView(it);
    // 0.33.0 (P11y): a template's entry has no countdown on the picture.
    final key = _blackout || it.quiet ? 'blackout' : (v.due ? 'due' : '${v.backAt}|${v.remainingText}');
    if (!force && key == it.overlayKey) return;
    it.overlayKey = key;
    try {
      if (_blackout || it.quiet) {
        await ipc.command(['osd-overlay', countdownOverlayId, 'none', '']);
        return;
      }
      final box = OsdBox.of(await ipc.tryGet('osd-dimensions'));
      await ipc.command(['osd-overlay', countdownOverlayId, 'ass-events', countdownOverlay(v, box, colours: intermissionColours), box.w, box.h, 0, false, false]);
    } catch (_) {
      it.overlayKey = null; // the next tick tries again
    }
  }

  // ---- the setup patterns and the sound check (P11g) -------------------------------------------------

  /// What the projector shows as a test, or null.
  TestSignal? _test;

  /// What the projector showed before the first test (black or the holding picture): taking the
  /// test down goes back to it.
  Output _beforeTest = Output.black;

  /// Why the test ends, while [endTest] goes back (the log's `how`).
  String? _testEnding;

  /// The OSD overlay of the test's words (the countdown's is [countdownOverlayId]).
  static const testOverlayId = 8;

  /// Why a test cannot go on the projector now, or null (P11g, the design notes of the player "Version 0.18.0
  /// (P11g)"): never while a film is loaded (playing, paused, armed or held on its last frame: the
  /// output lock, and the audience may see it) or an intermission runs. The app adds its own rules
  /// (show mode, the Show layout).
  Msg? testRefusal() {
    if (_ipc == null || _ipc!.isClosed) return const Msg('engine.not_running', 'The projector (mpv) is not running.');
    return testRefusalOf(state);
  }

  /// Puts [t] on the projector (P11g): a pattern as the holding picture is shown, a sound through the
  /// hub's card as a film's (looped; the pattern as its picture; 0.57.0 H: a sound alone keeps the screen as it was,
  /// the holding picture or black, without words), the sync test from its live source with the film's lead. Refused as
  /// [testRefusal] says.
  Future<void> showTest(TestSignal t) async {
    final ipc = _need();
    final no = testRefusal();
    if (no != null) throw EngineRefused.of(no);
    final pic = t.picture;
    if (pic != null && !File(pic).existsSync()) {
      throw EngineRefused.of(Msg('engine.test_missing', 'The pattern file is missing ($pic).', {'path': pic}));
    }
    if (pic == null && t.audio == null) throw ArgumentError('a test needs a picture or a sound');
    if (t.cardOutput != null && (!_show.audio.isCard || _show.audio.card == null)) {
      throw EngineRefused.of(const Msg('engine.card_tone_no_card', 'The show does not play to a multichannel sound card: no output to test.'));
    }
    // P11h: the panel's music fades out before a test goes on the projector.
    if (_music != null) await _fadeMusicOut(how: 'test');
    _closeAnnouncement('test');
    await _busyWhile(() async {
      final before = _output == Output.test ? _beforeTest : _output;
      final was = _test;
      // 0.57.0 (H, our 11-22 request): a sound check alone (no pattern, not the sync test) leaves the screen as
      // it was before the tests: the holding picture stays the picture (as a sound's cover art), black stays black
      final keep = soundOnlyTest(t) && before == Output.holding ? _holdingPath : null;
      final keepPic = keep != null && File(keep).existsSync() ? keep : null;
      await _darkBeforeUnload(ipc);
      ++_load;
      final audio = t.audio;
      if (audio == null) {
        await ipc.command(['loadfile', pic!, 'replace']);
      } else {
        // The sync test with the lead a film gets (the phones and the kit's speaker hear it T late).
        if (t.sync) await ipc.set('audio-delay', _lead.audioDelay);
        await ipc.set('pause', _blackout && _blackoutSilent);
        await ipc.command([
          'loadfile', audio, 'replace', -1, {
            if (!t.sync) 'loop-file': 'inf',
            // 0.49.0 (item 33): a sound card's test tone on its one output, else the show's own list
            'af': ?(t.cardOutput != null && _show.audio.card != null ? cardToneFilter(_show.audio.card!, t.cardOutput!) : _af(null)),
            if (pic != null)
              ...{'cover-art-files': pic, 'audio-display': 'external-first'}
            else if (keepPic != null)
              ...{'cover-art-files': keepPic, 'audio-display': 'external-first'}
            else if (soundOnlyTest(t))
              'audio-display': 'no',
          }
        ]);
      }
      if (was != null) _testEvent(was, on: false, how: 'replaced');
      _beforeTest = before;
      _output = Output.test;
      _test = t;
      _itemIndex = null;
      _armedIndex = null;
      _ended = false;
      _appliedLead = null;
      _pictureVid = 'auto';
      _subIds.clear();
      _subPaths.clear();
      _filmSubs = const [];
      _media.reset();
      await _put('item', '');
      await _put('armed', '');
      await _put('test', jsonEncode(t.toJson()));
    });
    _testEvent(t, on: true);
    await _fitPicture();
    await _updateTestOverlay();
    _emit();
  }

  /// Takes the test down (one click or Esc): the projector goes back to what it showed before, the
  /// holding picture or black. Nothing when no test is on the projector.
  Future<void> endTest({String how = 'operator'}) async {
    if (_output != Output.test) return;
    final ipc = _need();
    await _busyWhile(() async {
      if (_output != Output.test) return;
      _testEnding = how;
      try {
        if (_beforeTest == Output.holding && _holdingPath != null) {
          await _loadHolding(ipc);
        } else {
          await _stop(ipc);
        }
      } finally {
        _testEnding = null;
      }
    });
  }

  /// The test is no longer on the projector ([how]: operator, replaced, stopped, holding, lost ...).
  void _closeTest(String how) {
    final t = _test;
    if (t == null) return;
    _test = null;
    _testEvent(t, on: false, how: how);
    final ipc = _ipc;
    if (ipc != null && !ipc.isClosed) {
      unawaited(_put('test', ''));
      if (t.osd != null) unawaited(ipc.command(['osd-overlay', testOverlayId, 'none', '']).then((_) {}, onError: (_) {}));
      // 0.45.0: a pattern used the projector's whole picture; the venue's screen again
      if (t.picture != null) unawaited(_fitPicture());
    }
  }

  void _testEvent(TestSignal t, {required bool on, String? how}) =>
      _event(ShowEvent.test, data: {'on': on, ...t.logData, 'how': ?how});

  /// 0.57.0 (H): a sound check alone (a channel's sound, no pattern; not the sync test): the screen stays as it was
  /// (the holding picture or black) and shows no words of the test.
  static bool soundOnlyTest(TestSignal t) => t.picture == null && t.audio != null && !t.sync;

  /// The test's words on the projector (mpv's OSD), hidden under BLACKOUT. 0.57.0 (H): never over a sound check alone
  /// (the screen stays as it was).
  Future<void> _updateTestOverlay() async {
    final t = _test, ipc = _ipc;
    if (t == null || t.osd == null || soundOnlyTest(t) || ipc == null || ipc.isClosed || _output != Output.test) return;
    try {
      if (_blackout) {
        await ipc.command(['osd-overlay', testOverlayId, 'none', '']);
        return;
      }
      final box = OsdBox.of(await ipc.tryGet('osd-dimensions'));
      await ipc.command(['osd-overlay', testOverlayId, 'ass-events', testOverlay(t.osd!, box), box.w, box.h, 0, false, false]);
    } catch (_) {
      // words only: the test plays without them
    }
  }

  /// The mode of the display mpv's window is on (P11g): mpv's `display-width`, `display-height` and
  /// `display-fps`; null when mpv has no window there (no video output, not started).
  Future<ProjectorMode?> projectorDisplayMode({int? display}) async {
    final ipc = _ipc;
    if (ipc == null || ipc.isClosed) return null;
    try {
      final w = await ipc.tryGet('display-width'), h = await ipc.tryGet('display-height');
      final hz = await ipc.tryGet('display-fps');
      if (w is! num || h is! num || w <= 0 || h <= 0) return null;
      return ProjectorMode(w.round(), h.round(), refreshHz: hz is num && hz > 0 ? hz.toDouble() : null, display: display);
    } on MpvError {
      return null;
    }
  }

  static TestSignal? _decodeTest(String s) {
    try {
      return TestSignal.fromJson(jsonDecode(s));
    } catch (_) {
      return null;
    }
  }

  // ---- music in the hall from the RADIO / MUSIC panel (P11h) -----------------------------------------

  /// The music that plays in the hall (its tracks, its recovery), or null.
  MusicSession? _music;

  /// Its level (of 100).
  int _musicVolume = defaultMusicVolume;

  /// The load that plays the music (events of another load are not the music's).
  int _musicLoad = -1;

  /// The load whose failure was handled (mpv reports a failed load twice: end-file, then idle).
  int _musicFailedFor = -1;

  /// The load whose track's end was handled.
  int _musicEndedFor = -1;
  MusicStatus _musicStatus = MusicStatus.playing;
  bool _musicFading = false;
  Timer? _musicRetry;

  /// What the projector showed before the music: the holding picture or black (the music's picture,
  /// and where Stop goes back to). In an intermission its slide.
  Output _beforeMusic = Output.black;

  /// How long a dropped stream waits before each new try (then its fallback, then silence).
  List<Duration> musicRetryDelays = const [Duration(seconds: 2), Duration(seconds: 5), Duration(seconds: 10)];

  /// Why music cannot play in the hall now, or null ([musicRefusalOf]; mpv must run).
  Msg? musicRefusal() {
    if (_ipc == null || _ipc!.isClosed) return const Msg('engine.not_running', 'The projector (mpv) is not running.');
    return musicRefusalOf(state, MusicTarget.hall);
  }

  /// [cue] in the hall (P11h): on every channel of the hub's card as the intermission's house music,
  /// at [volume] (or the last level), with the holding picture (or the intermission slide) as its
  /// picture, else black. A stream that drops is asked again quietly, then its fallback plays.
  /// Refused as [musicRefusal] says.
  Future<void> playMusic(MusicCue cue, {int? volume}) async {
    _need();
    final no = musicRefusal();
    if (no != null) throw EngineRefused.of(no);
    if (cue.tracks.isEmpty) throw EngineRefused.of(Msg('music.no_tracks', '${cue.name} has nothing to play.', {'name': cue.name}));
    if (volume != null) _musicVolume = volume.clamp(0, 100);
    final was = _music;
    _musicRetry?.cancel();
    if (was == null) _beforeMusic = _output == Output.holding ? Output.holding : Output.black;
    _music = MusicSession(cue, retryDelays: musicRetryDelays);
    _musicStatus = MusicStatus.playing;
    _musicFading = false;
    if (was != null) _musicEvent(was.cue, on: false, how: 'replaced');
    await _loadMusicTrack(_music!);
    _musicEvent(cue, on: true);
    _emit();
  }

  /// The music fades out (or stops at once) and the projector goes back to what it showed before it:
  /// the holding picture, the intermission slide (with its own music), or black.
  Future<void> stopMusic({String how = 'operator', bool fade = true}) async {
    if (_music == null) return;
    final ipc = _need();
    if (fade) {
      await _fadeMusicOut(how: how);
    } else {
      _closeMusic(how);
    }
    await _busyWhile(() async {
      // (a film or a test may have come meanwhile: it stays)
      if (_output == Output.film || _output == Output.test || _music != null) return;
      final it = _inter;
      if (it != null) {
        await _loadIntermissionPicture(ipc, it);
        _emit();
      } else if (_beforeMusic == Output.holding && _holdingPath != null) {
        await _loadHolding(ipc);
      } else {
        await _stop(ipc);
      }
    });
  }

  /// The music's level now (and for the next music).
  Future<void> setMusicVolume(int volume) async {
    _musicVolume = volume.clamp(0, 100);
    // 0.21.0: under an announcement the level comes when it ends.
    if (_ann?.ducking ?? false) return _emit();
    final ipc = _ipc;
    if (_music != null && _musicLoad == _load && !_musicFading && ipc != null && !ipc.isClosed) {
      try {
        await ipc.set('volume', _musicVolume);
      } on MpvError {
        // the next track gets it
      }
    }
    _emit();
  }

  int get musicVolume => _musicVolume;

  /// The music's picture now: the intermission slide, the holding picture (when it showed before the
  /// music, or the operator asked for it since), else none (black).
  String? _musicPictureNow() {
    final it = _inter;
    if (it != null) return it.slide;
    final h = _holdingPath;
    if (_beforeMusic == Output.holding && h != null && File(h).existsSync()) return h;
    return null;
  }

  /// Loads [s]'s track on the projector's mpv (unpaused unless BLACKOUT stopped the sound), from [startS].
  Future<void> _loadMusicTrack(MusicSession s, {double? startS}) async {
    final ipc = _need();
    if (_gainSent != null && _gainSent != _hallGain) await _applyHallLevel(ipc, none: true);
    final pic = _musicPictureNow();
    final track = s.track;
    await _busyWhile(() async {
      if (_music != s) return;
      _closeAnnouncement('music');
      await _darkBeforeUnload(ipc);
      await _undoContrastBlack(ipc);
      _musicLoad = ++_load;
      await ipc.set('pause', _blackout && _blackoutSilent);
      await ipc.command([
        'loadfile', track, 'replace', -1, {
          // On every channel of the hub's card, at its level (per file: the film after it gets 100 again).
          'volume': '$_musicVolume',
          'af': _musicAf(),
          'aid': 'auto',
          'force-media-title': s.cue.name,
          if (startS != null && startS > 0) 'start': _num(_ms(startS)),
          if (pic != null) ...{'cover-art-files': pic, 'audio-display': 'external-first'},
          // ffmpeg's own quiet reconnection first (a short drop is not heard as a failure).
          if (s.cue.isStream) 'stream-lavf-o': 'reconnect=1,reconnect_streamed=1,reconnect_delay_max=4',
        }
      ]);
      _output = pic != null ? Output.holding : Output.black;
      _paused = _blackout && _blackoutSilent;
      _itemIndex = null;
      _armedIndex = null;
      _ended = false;
      _appliedLead = null;
      _pictureVid = 'auto';
      _fadePlan = null;
      _manualFade = null;
      _filmSilent = null;
      _subIds.clear();
      _subPaths.clear();
      _filmSubs = const [];
      _media.reset();
      await _put('item', '');
      await _put('armed', '');
      await _put('music', jsonEncode({...s.cue.toJson(), 'index': s.index, 'before': _beforeMusic.name}));
    });
  }

  /// A dropped stream waits for its next try with the picture still on the projector (mpv would go
  /// idle and black).
  Future<void> _holdMusicPicture() async {
    final ipc = _ipc;
    final pic = _musicPictureNow();
    if (ipc == null || ipc.isClosed || pic == null) return;
    _closeAnnouncement('music');
    try {
      ++_load;
      await ipc.command(['loadfile', pic, 'replace']);
    } catch (_) {}
  }

  /// The music fades out over [musicFadeOut] (a film, a timed start's arm, a test, or Stop), then
  /// is no longer the music ([how] for the log). What replaces it loads after.
  Future<void> _fadeMusicOut({required String how}) async {
    if (_ann?.ducking ?? false) await _endAnnouncement('music');
    final s = _music;
    final ipc = _ipc;
    if (s == null) return;
    _musicRetry?.cancel();
    if (ipc != null && !ipc.isClosed && _musicLoad == _load && !_paused) {
      _musicFading = true;
      _emit();
      final load = _load;
      const steps = 10;
      for (final v in musicFadeSteps(_musicVolume, steps: steps)) {
        if (_music != s || _load != load) break;
        try {
          await ipc.set('volume', v);
        } catch (_) {
          break;
        }
        await Future<void>.delayed(musicFadeOut ~/ steps);
      }
      _musicFading = false;
    }
    if (_music == s) _closeMusic(how);
  }

  /// The music is over ([how]: operator, film, armed, test, intermission, replaced, stopped, holding,
  /// lost, gave_up).
  void _closeMusic(String how) {
    final s = _music;
    if (s == null) return;
    _music = null;
    _musicRetry?.cancel();
    _musicRetry = null;
    _musicFading = false;
    _musicStatus = MusicStatus.playing;
    _musicEvent(s.cue, on: false, how: how, from: s.from);
    unawaited(_put('music', ''));
    _emit();
  }

  void _musicEvent(MusicCue cue, {required bool on, String? how, MusicCue? from}) => _event(ShowEvent.music, data: {
        'on': on,
        'target': MusicTarget.hall.json,
        ...cue.logData,
        if (on) 'volume': _musicVolume,
        if (on && cue.isStream) 'licence': cue.licence,
        if (from != null) 'from': from.entryId,
        'how': ?how,
      });

  /// A local track ended by itself: the next one (a stream that ended has dropped).
  void _musicTrackEnded() {
    final s = _music;
    if (s == null || _musicEndedFor == _load || _musicFailedFor == _load) return;
    // 0.21.0: an announcement mixed into this track plays to its end first.
    final a = _ann;
    if (a != null && a.ducking && a.load == _load) {
      _musicNextAfterAnn = true;
      return;
    }
    _musicEndedFor = _load;
    if (s.cue.isStream) return _musicFailed('ended');
    s.next();
    unawaited(_loadMusicTrack(s).catchError((Object e) => _musicFailed('error', error: '$e')));
  }

  /// The track or the stream failed ([why]: error, idle, ended): asked again quietly, the next
  /// track, the fallback, or silence with an alarm.
  void _musicFailed(String why, {String? error}) {
    final s = _music;
    if (s == null || _musicFailedFor == _load) return;
    _musicFailedFor = _load;
    final failedTrack = s.track;
    final step = s.failed(_now());
    switch (step) {
      case MusicPlayTrack(:final delay, :final reconnect, :final attempt):
        if (reconnect) {
          _musicStatus = MusicStatus.reconnecting;
          _event(ShowEvent.music, data: {
            'event': 'reconnect',
            'target': MusicTarget.hall.json,
            ...s.cue.logData,
            'attempt': attempt,
            'delay_s': delay.inMilliseconds / 1000,
            'why': why,
            'error': ?error,
          });
          unawaited(_holdMusicPicture());
        } else {
          _event(ShowEvent.music, data: {
            'event': 'skip',
            'target': MusicTarget.hall.json,
            ...s.cue.logData,
            'track': trackTitle(failedTrack),
            'why': why,
            'error': ?error,
          });
        }
        _musicRetry?.cancel();
        _musicRetry = Timer(delay, () => _retryMusic(s));
      case MusicFallBack(:final cue, :final from):
        _musicStatus = MusicStatus.fallback;
        _event(ShowEvent.music, data: {
          'event': 'fallback',
          'target': MusicTarget.hall.json,
          ...cue.logData,
          'from': from.entryId,
          'from_name': from.name,
          'why': why,
        });
        _musicRetry?.cancel();
        _musicRetry = Timer(Duration.zero, () => _retryMusic(s));
      case MusicGiveUp(:final reason):
        _addAlarm(reason);
        _closeMusic('gave_up');
        unawaited(_afterMusicGaveUp());
    }
    _emit();
  }

  Future<void> _retryMusic(MusicSession s) async {
    if (_music != s || _output == Output.film || _output == Output.test) return;
    try {
      await _loadMusicTrack(s);
    } catch (e) {
      _musicFailed('error', error: '$e');
    }
  }

  /// Nothing more to play: the picture without music (the slide, the holding picture, or black).
  Future<void> _afterMusicGaveUp() async {
    final ipc = _ipc;
    if (ipc == null || ipc.isClosed || _output == Output.film || _output == Output.test || _music != null) return;
    try {
      await _busyWhile(() async {
        final it = _inter;
        if (it != null) {
          await _loadIntermissionPicture(ipc, it);
        } else if (_beforeMusic == Output.holding && _holdingPath != null) {
          await _loadHolding(ipc);
        } else {
          await _stop(ipc);
        }
      });
    } catch (_) {}
    _emit();
  }

  MusicView? _musicView() {
    final s = _music;
    if (s == null) return null;
    return MusicView(
      target: MusicTarget.hall,
      cue: s.cue,
      track: s.track,
      volume: _musicVolume,
      status: _musicStatus,
      from: s.from,
      fading: _musicFading,
    );
  }

  // ---- announcements (0.21.0, P11j) --------------------------------------------------------------------

  /// The announcement that plays, or null.
  _Ann? _ann;

  /// The music's next track waits until the announcement over it ends.
  bool _musicNextAfterAnn = false;

  /// A caption is on the projector (mpv's OSD).
  bool _captionShown = false;

  /// The load of the intermission's own music (P11c), to duck it under an announcement.
  int _interMusicLoad = -1; // ignore: prefer_final_fields

  /// Why no announcement may play now ([announceRefusalOf]; mpv must run).
  Msg? announceRefusal() {
    if (_ipc == null || _ipc!.isClosed) return const Msg('engine.not_running', 'The projector (mpv) is not running.');
    return announceRefusalOf(state);
  }

  /// Plays [a] through the hub's card (0.21.0, the design notes of the player "Version 0.21.0 (P11j)"): over the
  /// music that plays (the panel's or the intermission's own) by mixing it in with the music ducked
  /// under it; else as a file of its own with the picture of the moment (the holding picture, the
  /// intermission slide, black) as its picture. A film armed for its timed start (or behind the
  /// intermission slide) is taken out for it and armed again when it ends. Its captions on the
  /// projector. Refused as [announceRefusal] says; another announcement that plays is replaced.
  Future<void> playAnnouncement(Announcement a) async {
    final ipc = _need();
    final no = announceRefusal();
    if (no != null) throw EngineRefused.of(no);
    final was = _ann;
    // Another announcement that took an armed film out: this one keeps it out (armed again after this one).
    final carried = was != null && !was.ducking && was.load == _load ? was.rearm : null;
    if (carried != null) {
      _closeAnnouncement('replaced');
    } else if (was != null) {
      await _endAnnouncement('replaced', restore: was.ducking);
    }
    final musicHere = _music != null && _musicLoad == _load && !_musicFading && _output != Output.film;
    final interMusic = _inter != null && _interMusicLoad == _load && _output == Output.holding && !_paused;
    if ((musicHere || interMusic) && lavfiPathOk(a.path)) {
      final vol = musicHere ? _musicVolume : _inter!.musicVolume;
      // 0.45.0: on the hall output in its layout, first in the list (before the venue's limiter)
      final hall = _show.audio.isHall;
      await ipc.command([
        'af',
        hall ? 'pre' : 'add',
        duckFilter(a.path,
            channels: _show.audio.channels, musicGain: mpvVolumeGain(vol), voiceS: a.durationS, hallLayout: hall ? _show.audio.hallLayout : null)
      ]);
      await ipc.set('volume', 100);
      _ann = _Ann(a, started: _now(), ducking: true, load: _load, musicVolume: vol);
    } else {
      // A path mpv's filter cannot take (rare): the music fades out and the announcement plays alone.
      if (_music != null) await _fadeMusicOut(how: 'announcement');
      final armed = _output == Output.film && _armedIndex != null;
      final last = _lastLoad;
      final rearm = armed
          ? (last != null && last.index == _armedIndex
              ? (index: last.index, startAt: last.startAt, fadeInS: last.fadeInS, coverArt: last.coverArt, fromIntermission: last.fromIntermission)
              : (index: _armedIndex!, startAt: null, fadeInS: null, coverArt: null, fromIntermission: _inter != null))
          : carried;
      final pic = _announcePicture(armedCover: rearm == null ? null : (rearm.coverArt ?? _holdingPath), armed: rearm != null);
      await _busyWhile(() async {
        await _darkBeforeUnload(ipc);
        await _undoContrastBlack(ipc);
        final load = ++_load;
        await ipc.set('pause', false);
        await ipc.command([
          'loadfile', a.path, 'replace', -1, {
            'volume': '100',
            'aid': 'auto',
            'force-media-title': 'Announcement',
            'af': ?_af(null),
            if (pic != null) ...{'cover-art-files': pic, 'audio-display': 'external-first'},
          }
        ]);
        _output = pic != null ? Output.holding : Output.black;
        _itemIndex = null;
        _armedIndex = null;
        _ended = false;
        _paused = false;
        _appliedLead = null;
        _pictureVid = 'auto';
        _fadePlan = null;
        _manualFade = null;
        _filmSilent = null;
        _subIds.clear();
        _subPaths.clear();
        _filmSubs = const [];
        _media.reset();
        _ann = _Ann(a, started: _now(), ducking: false, load: load, rearm: rearm);
        await _put('item', '');
        await _put('armed', '');
      });
    }
    final ann = _ann!;
    unawaited(_put('announce', jsonEncode(a.toJson())));
    _annEvent(ann, on: true);
    // The captions line by line, each when its line begins; the end (a file's own end comes first).
    final offset = ann.ducking ? duckLeadS : 0.0;
    for (final c in a.captions) {
      ann.timers.add(Timer(_secs(c.startS + offset), () => _showCaption(ann, c)));
      ann.timers.add(Timer(_secs(c.endS + offset), () => _showCaption(ann, null)));
    }
    final total = a.durationS + offset + (ann.ducking ? duckReleaseS + 0.3 : 1.5);
    ann.timers.add(Timer(_secs(total), () => unawaited(_endAnnouncement('ended'))));
    _emit();
  }

  /// The announcement stops at once (the music comes back up; the armed film is armed again).
  Future<void> stopAnnouncement({String how = 'operator'}) => _endAnnouncement(how);

  static Duration _secs(double s) => Duration(milliseconds: (s * 1000).round());

  /// The picture under an announcement played as a file: the intermission slide, the holding picture
  /// when it shows (or the picture an armed film was shown with), else none (black).
  String? _announcePicture({String? armedCover, bool armed = false}) {
    final it = _inter;
    if (it != null && it.slide != null && File(it.slide!).existsSync()) return it.slide;
    if (armed) return armedCover != null && File(armedCover).existsSync() ? armedCover : null;
    final h = _holdingPath;
    if (_output == Output.holding && h != null && File(h).existsSync()) return h;
    return null;
  }

  void _showCaption(_Ann ann, CaptionCue? c) {
    if (_ann != ann) return;
    ann.caption = c;
    if (c != null) ann.lastLine = c.lineId;
    unawaited(_drawCaption());
    _emit();
  }

  /// The caption on the projector (mpv's OSD), hidden under BLACKOUT.
  Future<void> _drawCaption() async {
    final ann = _ann, ipc = _ipc;
    if (ipc == null || ipc.isClosed) return;
    final c = ann?.caption;
    try {
      if (c == null || _blackout) {
        if (!_captionShown) return;
        _captionShown = false;
        await ipc.command(['osd-overlay', captionOverlayId, 'none', '']);
        return;
      }
      _captionShown = true;
      final box = OsdBox.of(await ipc.tryGet('osd-dimensions'));
      await ipc.command(['osd-overlay', captionOverlayId, 'ass-events', captionOverlay(c, box), box.w, box.h, 0, false, false]);
    } catch (_) {
      // words only: the announcement plays without them
    }
  }

  /// The announcement is over ([how]: ended, operator, replaced, film, holding, stopped, test, music,
  /// intermission, go, blackout, lost, error). Over the music: the music comes back to its level
  /// ([restore], unless something else was loaded since). As a file: it stays at its end (mpv holds its
  /// picture, the holding picture or the slide) and an armed film is armed again.
  Future<void> _endAnnouncement(String how, {bool restore = true}) async {
    final a = _ann;
    if (a == null) return;
    final r = a.rearm;
    if (!a.ducking && r != null && a.load == _load && _ipc != null && !_ipc!.isClosed) {
      // The film is armed again in the very step that ends the announcement (the film's load closes it):
      // whoever looks (the scheduler) sees the announcement holding it, then the film armed, never neither.
      a.closingHow = how;
      for (final t in a.timers) {
        t.cancel();
      }
      a.timers.clear();
      try {
        await _loadItem(r.index, play: false, arm: true, startAt: r.startAt, fadeInS: r.fadeInS, coverArt: r.coverArt, fromIntermission: r.fromIntermission);
        final it = _inter;
        if (it != null && r.fromIntermission) it.prepared = _armedIndex == _indexOf(it.nextId);
      } on EngineRefused catch (e) {
        _addAlarm(Msg('engine.announce_rearm', 'The film could not be armed again after the announcement: ${e.reason}', {'reason': e.msg}));
      } catch (e) {
        _addAlarm(Msg('engine.announce_rearm', 'The film could not be armed again after the announcement: $e', {'reason': '$e'}));
      }
      _closeAnnouncement(how);
      _emit();
      return;
    }
    _closeAnnouncement(how);
    final ipc = _ipc;
    if (ipc == null || ipc.isClosed) return;
    if (a.ducking) {
      if (restore && a.load == _load) {
        try {
          await ipc.set('volume', _music != null && _musicLoad == _load ? _musicVolume : a.musicVolume);
          await ipc.command(['af', 'remove', '@$duckLabel']);
        } catch (_) {}
      }
      if (_musicNextAfterAnn) {
        _musicNextAfterAnn = false;
        if (_music != null && _musicLoad == _load) {
          _musicEndedFor = -1;
          _musicTrackEnded();
        }
      }
      return;
    }
  }

  /// The announcement is no longer heard: its timers, its caption, the log.
  void _closeAnnouncement(String how) {
    final a = _ann;
    if (a == null) return;
    _ann = null;
    for (final t in a.timers) {
      t.cancel();
    }
    _annEvent(a, on: false, how: a.closingHow ?? how);
    final ipc = _ipc;
    if (ipc != null && !ipc.isClosed) {
      unawaited(_put('announce', ''));
      _captionShown = false;
      unawaited(ipc.command(['osd-overlay', captionOverlayId, 'none', '']).then((_) {}, onError: (_) {}));
    }
    _emit();
  }

  void _annEvent(_Ann a, {required bool on, String? how}) => _event(ShowEvent.announcement, data: {
        'on': on,
        ...a.a.logData,
        'mode': a.ducking ? 'over_music' : (a.rearm != null ? 'armed_film_out' : 'alone'),
        if (a.rearm != null) 'rearm': a.rearm!.index,
        'how': ?how,
      });

  AnnouncementView? _annView() {
    final a = _ann;
    if (a == null) return null;
    return AnnouncementView(
        announcement: a.a,
        startedUtc: a.started,
        nowUtc: _now(),
        ducking: a.ducking,
        rearmIndex: a.rearm?.index,
        caption: a.caption,
        lastLine: a.lastLine);
  }

  // ---- the playlist editor (P3b) ------------------------------------------------------------------------

  /// Refuses [edit] when it would touch what the projector shows (the design notes of the player "Playlist
  /// editing"): the loaded film (on the projector, or armed for its timed start) cannot be removed
  /// or get another film; while the output is locked it keeps its place and the projector and the
  /// sound output cannot change. Everything else can be edited, during a show too.
  void checkEdit(ShowEdit edit) {
    final s = state;
    final loaded = s.output == Output.film ? s.item : null;
    final what = s.armed ? 'armed for its timed start' : 'on the projector';
    final args = {'title': loaded?.displayTitle, 'armed': s.armed};
    switch (edit) {
      case RemoveItem(:final id) when id == loaded?.id:
        throw EngineRefused.of(
            Msg('engine.edit_remove_loaded', '${loaded!.displayTitle} is $what: it cannot be removed. Stop it first (Ctrl+.).', args));
      case MoveItem(:final id) when id == loaded?.id && s.locked:
        throw EngineRefused.of(
            Msg('engine.edit_move_loaded', 'OUTPUT LOCKED: ${loaded!.displayTitle} is $what and keeps its place in the playlist.', args));
      case EditItem(:final id, :final changes) when id == loaded?.id && changes.containsKey('film'):
        throw EngineRefused.of(
            Msg('engine.edit_film_loaded', '${loaded!.displayTitle} is $what: its film cannot change. Stop it first (Ctrl+.).', args));
      // P11e: several items at once (the Edit panel), under the same rule.
      case EditItems(:final changes) when loaded != null && (changes[loaded.id]?.containsKey('film') ?? false):
        throw EngineRefused.of(
            Msg('engine.edit_film_loaded', '${loaded.displayTitle} is $what: its film cannot change. Stop it first (Ctrl+.).', args));
      // P11c: the film the audience is watching is not split under it (INTERMISSION NOW is for that).
      case SplitItem(:final id) when id == loaded?.id && (s.filmPlaying || s.armed):
        throw EngineRefused.of(Msg(
            'engine.edit_split_playing',
            '${loaded!.displayTitle} is $what: it cannot be split now. For a break now: INTERMISSION NOW (Ctrl+I); '
                'or split it once it is stopped.',
            args));
      case JoinParts(:final id) when _joinTouchesLoaded(id, loaded):
        throw EngineRefused.of(Msg('engine.edit_join_loaded',
            '${loaded!.displayTitle} is $what: its parts cannot be joined now. Stop it first (Ctrl+.).', args));
      case JoinParts() || RemoveItem() when _inter != null && _touchesIntermission(edit):
        throw EngineRefused.of(const Msg('engine.edit_intermission_running',
            'The intermission is running: its item and the film after it stay until it ends.'));
      // 0.33.0 (P11y): a pre-show template's items change through the template (or the feature's
      // pre-show): they are made again whenever the feature or the template changes.
      case EditItem(:final id) || RemoveItem(:final id) || MoveItem(:final id) || SplitItem(:final id) when _fromTemplate(id) != null:
        throw EngineRefused.of(Msg('engine.edit_from_template',
            '"${_fromTemplate(id)!.$1}" comes from the pre-show template "${_fromTemplate(id)!.$2}": change the template (Settings > Before each film) or the pre-show of the film (the Inspector > Playback).',
            {'title': _fromTemplate(id)!.$1, 'template': _fromTemplate(id)!.$2}));
      case EditItems(:final changes) when changes.keys.any((id) => _fromTemplate(id) != null):
        final id = changes.keys.firstWhere((id) => _fromTemplate(id) != null);
        throw EngineRefused.of(Msg('engine.edit_from_template',
            '"${_fromTemplate(id)!.$1}" comes from the pre-show template "${_fromTemplate(id)!.$2}": change the template (Settings > Before each film) or the pre-show of the film (the Inspector > Playback).',
            {'title': _fromTemplate(id)!.$1, 'template': _fromTemplate(id)!.$2}));
      // 0.32.0 (P11x, ADR-0027): the venue changes only when nothing is loaded, armed or playing.
      case EditSettings(:final changes) when changes.containsKey('venue') && venueSwitchBlocked() != null:
        throw EngineRefused.of(venueSwitchBlocked()!);
      // 0.50.0 (P16, item 23e): an undo puts settings back under the same rules as Settings' Save (the venue, the
      // outputs), and never moves the loaded film while the outputs are locked
      case RestoreItems(:final top?) when top.containsKey('venue') && venueSwitchBlocked() != null:
        throw EngineRefused.of(venueSwitchBlocked()!);
      case RestoreItems(:final top?) when s.locked && (_touchesOutputs(top['projector']) || top.containsKey('audio')):
        throw EngineRefused.of(const Msg(
            'engine.edit_outputs_locked', 'OUTPUT LOCKED: the projector and the sound output cannot change while a film is loaded.'));
      case RestoreItems(:final order?) when s.locked && loaded != null && _orderMoves(order, loaded.id):
        throw EngineRefused.of(
            Msg('engine.edit_move_loaded', 'OUTPUT LOCKED: ${loaded.displayTitle} is $what and keeps its place in the playlist.', args));
      // (the projector's network control alone, `projector.pjlink` (P6), may change during a film)
      case EditSettings(:final changes) when s.locked && (_touchesOutputs(changes['projector']) || changes.containsKey('audio')):
        throw EngineRefused.of(const Msg(
            'engine.edit_outputs_locked', 'OUTPUT LOCKED: the projector and the sound output cannot change while a film is loaded.'));
      default:
    }
  }

  /// 0.32.0 (P11x, ADR-0027 point 1): why the show's venue (or the venue it uses) cannot change now:
  /// a film is loaded or armed, or an intermission runs; null = it can (nothing loaded, armed or
  /// playing). The hall's settings (projector, sound, Inclusia, T) would move under the audience.
  Msg? venueSwitchBlocked() {
    final s = state;
    final loaded = s.output == Output.film ? s.item : null;
    if (s.armed) {
      return Msg('engine.venue_blocked_armed',
          '${loaded?.displayTitle ?? 'A film'} is armed for its timed start: the venue cannot change now. Disarm or stop it first.',
          {'title': loaded?.displayTitle});
    }
    if (loaded != null) {
      return Msg('engine.venue_blocked_loaded',
          '${loaded.displayTitle} is loaded: the venue cannot change now. Stop it first (Ctrl+.).', {'title': loaded.displayTitle});
    }
    if (_inter != null) {
      return const Msg('engine.venue_blocked_intermission', 'The intermission is running: the venue cannot change now.');
    }
    return null;
  }

  /// 0.33.0 (P11y): item [id]'s title and template when a pre-show template made it; else null.
  (String, String)? _fromTemplate(String id) {
    final it = _show.items.where((x) => x.id == id).firstOrNull;
    final t = it?.extra['from_template'];
    return t is Map ? (it!.displayTitle, '${t['template']}') : null;
  }

  /// JOIN PARTS on [id] would remove the film that is loaded (the part after [id]).
  bool _joinTouchesLoaded(String id, ShowItem? loaded) {
    final ls = loaded?.split;
    if (loaded == null || ls == null) return false;
    final a = _show.items.where((it) => it.id == id).firstOrNull?.split;
    return a != null && a.group == ls.group && ls.part == a.part + 1;
  }

  /// [edit] would remove the running intermission's item or the film it leads to.
  bool _touchesIntermission(ShowEdit edit) {
    final it = _inter!;
    final keep = {?it.itemId, ?it.nextId};
    return switch (edit) {
      RemoveItem(:final id) => keep.contains(id),
      JoinParts(:final id) => () {
          final a = _show.items.where((x) => x.id == id).firstOrNull?.split;
          final next = _show.items.where((x) => x.id == it.nextId).firstOrNull?.split;
          return a != null && next != null && next.group == a.group && next.part == a.part + 1;
        }(),
      _ => false,
    };
  }

  /// A settings edit's `projector` changes something but `pjlink` (P6): the display or full screen.
  /// 0.50.0 (P16): putting the playlist in [order] moves [id] to another place.
  bool _orderMoves(List<String> order, String id) {
    final now = [for (final it in state.show.items) it.id];
    final known = {...now};
    final then = [for (final x in order) if (known.contains(x)) x];
    final rest = [for (final x in now) if (!then.contains(x)) x];
    return [...then, ...rest].indexOf(id) != now.indexOf(id);
  }

  static bool _touchesOutputs(Object? projector) =>
      projector != null && (projector is! Map || projector.keys.any((k) => k != 'pjlink'));

  /// The show after an edit of the playlist or of an item (P3b), already in the show file. Items are
  /// matched by their ids: the loaded, armed, selected and last played items keep their films
  /// whatever moved around them (mpv's memory for a restart too). The loaded film's out point
  /// reaches mpv at once when it can (as O does); the lead follows a new sync setting for the next
  /// film. Throws [EngineRefused] (nothing changed) when [next] breaks [checkEdit]'s rules.
  Future<void> applyEdit(Show next) async {
    final old = _show;
    int? map(int? i) {
      if (i == null || i < 0 || i >= old.items.length) return null;
      final id = old.items[i].id;
      final j = next.items.indexWhere((it) => it.id == id);
      return j < 0 ? null : j;
    }

    if (_output == Output.film && _itemIndex != null) {
      final was = old.items[_itemIndex!];
      final j = map(_itemIndex);
      if (j == null) {
        throw EngineRefused.of(Msg('engine.apply_removed', '${was.displayTitle} is on the projector: it cannot be removed.',
            {'title': was.displayTitle}));
      }
      if (next.items[j].film != was.film) {
        throw EngineRefused.of(Msg('engine.apply_film', '${was.displayTitle} is on the projector: its film cannot change.',
            {'title': was.displayTitle}));
      }
    }
    final itemWas = _itemIndex, armedWas = _armedIndex;
    _itemIndex = map(_itemIndex);
    _armedIndex = map(_armedIndex);
    _lastPlayed = map(_lastPlayed);
    final sel = map(_selected);
    _selected = sel ?? (next.items.isEmpty ? 0 : _selected.clamp(0, next.items.length - 1));
    _show = next;
    _lead = computeLead(next.sync, hubPresentationMs: _hubT, direct: next.audio.isDirect);
    _emit();
    final ipc = _ipc;
    if (ipc == null || ipc.isClosed) return;
    // 0.45.0: a venue changed (its level, its screen) applies at once (each sent only when it changed)
    await _applyVenue();
    // 0.57.5 (11-25: "all changes in setup or rehearsal applied without stopping"): a new holding picture
    // while the holding picture shows replaces it at once, as a new holding slide does (no film plays then)
    if (_output == Output.holding && _music == null && _holdingPathOf(old) != _holdingPath) {
      await _busyWhile(() async {
        if (_output != Output.holding) return;
        if (_holdingPath == null) {
          await _stop(ipc);
        } else {
          await _loadHolding(ipc);
        }
      });
    }
    if (_output == Output.film) {
      // 0.56.5 (D16): mpv's memory for a restart only when the loaded or armed item moved: a save during a film sends
      // mpv nothing that did not change
      if (_itemIndex != itemWas) await _put('item', '${_itemIndex ?? ''}');
      if (_armedIndex != armedWas) await _put('armed', _armedIndex == null ? '' : '$_armedIndex');
      if (_armedIndex == null) await _syncEnd(ipc);
      // 0.57.0 (A, B): a subtitle file, a film track or a look chosen for the loaded film shows at once
      final j = _itemIndex;
      if (itemWas != null && j != null && subsDiffer(old, old.items[itemWas], next, next.items[j])) {
        await _applySubsLive(ipc, why: 'edit');
      }
    }
  }

  // ---- in and out points (P3) -------------------------------------------------------------------------

  /// The loaded film's position as its new in point (where it starts when it is loaded again).
  Future<double> setInPoint() async {
    final (i, item) = _editable();
    final v = _ms(_position);
    if (item.outS != null && v >= item.outS!) {
      throw EngineRefused.of(Msg('engine.in_after_out', 'The in point must come before the out point (${_clock(item.outS!)}).',
          {'out': _clock(item.outS!)}));
    }
    _editItem(i, item.copyWith(inS: v), 'in_s', v);
    return v;
  }

  /// The loaded film's position as its new out point. mpv plays to it at once only when it lies more
  /// than 1 s ahead (else the film would end now): otherwise from the next load, or after a jump back.
  Future<double> setOutPoint() async {
    final ipc = _need();
    final (i, item) = _editable();
    final v = _ms(_position);
    if (v <= (item.inS ?? 0)) {
      throw EngineRefused.of(Msg('engine.out_before_in', 'The out point must come after the in point (${_clock(item.inS ?? 0)}).',
          {'in': _clock(item.inS ?? 0)}));
    }
    _editItem(i, item.copyWith(outS: v), 'out_s', v);
    await _syncEnd(ipc);
    return v;
  }

  Future<void> clearInPoint() async {
    final (i, item) = _editable();
    _editItem(i, item.copyWith(inS: null), 'in_s', null);
  }

  /// No out point: the film plays to its end (mpv too, at once: that never ends it early).
  Future<void> clearOutPoint() async {
    final ipc = _need();
    final (i, item) = _editable();
    _editItem(i, item.copyWith(outS: null), 'out_s', null);
    await _syncEnd(ipc);
  }

  /// Jumps to [seconds] before the out point (or the film's end; never before the in point), to
  /// check how the film ends. mpv then plays to the item's out point. Refused while armed (the film
  /// waits at its in point for its start).
  Future<double> jumpBeforeOut(double seconds) async {
    final ipc = _need();
    final (_, item) = _editable();
    final end = item.outS ?? _duration;
    if (end == null) throw EngineRefused.of(const Msg('engine.length_unknown', 'The film\'s length is not known yet.'));
    final t = _ms(max(item.inS ?? 0, end - seconds));
    if (_ended) {
      // Back from the end (end action hold): the film can end again and run its end action.
      _ended = false;
      _endHandledFor = -1;
    }
    await _seekWithHold(ipc, t);
    _position = _blackout ? t + _posShift : t;
    await _syncEnd(ipc, at: t);
    _emit();
    return t;
  }

  /// 0.57.8: a jump to [t]: with a lead and the picture on, the sound from [t] and the picture held there for the lead
  /// ([LeadHold]); else mpv's exact seek as before (the hold's filter off first: it would hide what comes before its
  /// old start point).
  Future<void> _seekWithHold(MpvIpc ipc, double t) async {
    final lead = (_appliedLead ?? _lead).leadMs;
    final h = _filmSilent == true || _show.audio.isHall || _vidOff || !_show.sync.leadHold ? null : leadHoldFor(t, lead);
    if (h != null) {
      _hold = h;
      await _seekHold(ipc, _load, setVf: true);
      return;
    }
    _hold = null;
    await _holdOff(ipc);
    await ipc.command(['seek', t, 'absolute+exact']);
  }

  // ---- the Resolve keys on the program (P11b) ---------------------------------------------------------

  /// One frame forward (1) or back (-1) on the projector's film. Only a stopped film, never armed
  /// (the app checks the layout too: programSeekRefusal).
  Future<void> programStep(int frames) async {
    final ipc = _programSeekable();
    if (frames == 0) return;
    if (_ended && frames < 0) {
      _ended = false;
      _endHandledFor = -1;
    }
    // 0.57.8: frame by frame without the lead's hold (its filter would hide the frames before its start point)
    await _holdOff(ipc);
    await ipc.command([frames > 0 ? 'frame-step' : 'frame-back-step']);
  }

  /// The projector's film to [seconds] (an exact seek; never before 0 or past its end), under the same
  /// rule as [programStep]. mpv then plays to the item's out point (as the 1, 2, 3 jumps).
  Future<double> programSeekTo(double seconds) async {
    final ipc = _programSeekable();
    final end = _duration;
    final t = _ms(max(0.0, end == null ? seconds : min(seconds, end)));
    if (_ended && (end == null || t < (_outActive ?? end))) {
      // Back from the end (end action hold): the film can end again and run its end action.
      _ended = false;
      _endHandledFor = -1;
    }
    await _seekWithHold(ipc, t);
    _position = _blackout ? t + _posShift : t;
    await _syncEnd(ipc, at: t);
    _emit();
    return t;
  }

  MpvIpc _programSeekable() {
    final ipc = _need();
    if (_output != Output.film || _itemIndex == null) throw EngineRefused.of(const Msg('engine.no_film', 'No film is loaded.'));
    if (_armedIndex != null) throw EngineRefused.of(const Msg('engine.armed_waits', 'The film is armed for its timed start: it waits at its in point.'));
    if (!_paused && !_ended) {
      throw EngineRefused.of(const Msg('viewer.program_playing',
          'The film is playing to the audience: stop it first (K or Space), or trim in the source viewer (T).'));
    }
    return ipc;
  }

  // ---- the projector's window (P11b) -----------------------------------------------------------------

  ProjectorPlacement _placement = const ProjectorPlacement.fullScreen();
  bool _projFull = true;

  /// 0.45.1 (P12o): mpv's projector window is minimized ([PlayerState.projectorMinimized]).
  bool _projMinimized = false;

  /// Where the projector's window opens (the app reads the displays before it starts mpv).
  void setProjectorPlacement(ProjectorPlacement p) {
    _placement = p;
    _projFull = p.fullScreen;
    _emit();
  }

  ProjectorPlacement get projectorPlacement => _placement;

  /// The projector's window full screen ([on]) or a window. The app asks first when the audience
  /// would see it (a film loaded on an extended projector display).
  Future<void> setProjectorFullScreen(bool on) async {
    final ipc = _need();
    await ipc.set('fullscreen', on);
    _projFull = on;
    _event(ShowEvent.projectorWindow, item: _itemIndex, data: {'full_screen': on, 'one_screen': _placement.oneScreen});
    _emit();
  }

  /// 0.45.1 (P12o): the projector's window back from the taskbar (mpv's `window-minimized` no), as it was
  /// (full screen or a window).
  Future<void> restoreProjectorWindow() async {
    final ipc = _need();
    await ipc.set('window-minimized', false);
    _event(ShowEvent.projectorWindow, item: _itemIndex, data: {'restored': true});
  }

  /// mpv's `end` for the loaded film as the item says, unless that would end the film at once.
  Future<void> _syncEnd(MpvIpc ipc, {double? at}) async {
    final i = _itemIndex;
    if (i == null || _output != Output.film) return;
    final want = _show.items[i].outS;
    if (want == _outActive) return;
    if (want != null && want <= (at ?? _position) + 1.0) return;
    await ipc.set('end', want == null ? 'none' : _num(want));
    _outActive = want;
    _emit();
  }

  (int, ShowItem) _editable() {
    final i = _itemIndex;
    if (_output != Output.film || i == null) throw EngineRefused.of(const Msg('engine.no_film', 'No film is loaded.'));
    if (_armedIndex != null) throw EngineRefused.of(const Msg('engine.armed_waits', 'The film is armed for its timed start: it waits at its in point.'));
    return (i, _show.items[i]);
  }

  void _editItem(int i, ShowItem item, String key, Object? value) {
    _show = _show.withItem(i, item);
    _event(ShowEvent.edited, item: i, data: {'key': key, 'value': value});
    _emit();
  }

  static double _ms(double v) => (v * 1000).round() / 1000;

  static String _clock(double s) {
    final t = s.floor();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(t ~/ 3600)}:${two(t ~/ 60 % 60)}:${two(t % 60)}';
  }

  // ---- dual subtitles (P3) ----------------------------------------------------------------------------

  /// Moves the [role] subtitles of the loaded film by [delta] seconds (positive: later) and keeps the
  /// new offset in the show (the app writes it into the show file). Returns the new offset.
  Future<double> nudgeSubDelay(SubRole role, double delta) async {
    final ipc = _need();
    final (i, item) = _subItem(role);
    final t = item.sub(role);
    final v = ((t.delayS + delta) * 1000).round().clamp(-600000, 600000) / 1000;
    await ipc.set(role == SubRole.bottom ? 'sub-delay' : 'secondary-sub-delay', v);
    _editSub(i, role, t.copyWith(delayS: v));
    return v;
  }

  /// Shows or hides the [role] subtitles of the loaded film (kept in the show, as the offsets).
  Future<bool> toggleSub(SubRole role) async {
    final ipc = _need();
    final (i, item) = _subItem(role);
    final t = item.sub(role).copyWith(on: !item.sub(role).on);
    _editSub(i, role, t);
    await _applySubVisibility(ipc);
    return t.on;
  }

  (int, ShowItem) _subItem(SubRole role) {
    final i = _itemIndex;
    if (_output != Output.film || i == null) throw EngineRefused.of(const Msg('engine.no_film', 'No film is loaded.'));
    final item = _show.items[i];
    // A file, a film track (P10), or the track mpv chose by itself for an item that chooses none.
    final auto = !item.choosesSubs && _subIds.containsKey(role);
    if (!item.hasSub(role) && !auto) {
      throw EngineRefused.of(
          Msg('engine.no_subs', '${item.displayTitle} has no ${role.label} subtitles.', {'title': item.displayTitle, 'role': role.json}));
    }
    return (i, item);
  }

  void _editSub(int i, SubRole role, SubTrack t) {
    final item = _show.items[i];
    _show = _show.withItem(i, role == SubRole.bottom ? item.copyWith(subBottom: t) : item.copyWith(subTop: t));
    _event(ShowEvent.edited, item: i, data: {'key': role.json, 'value': t.toJson()});
    _emit();
  }

  /// The chosen subtitle files of [item], ready for mpv (SRT turned into ASS with each track's look).
  Future<Map<SubRole, String>> _prepareSubs(ShowItem item) async {
    final out = <SubRole, String>{};
    // 0.57.6: a bottom line its file puts at the top goes below the top track's lines
    final topFile = item.subFile(SubRole.top);
    final top = item.hasSub(SubRole.top)
        ? await readTopArea(topFile == null ? null : _show.resolve(topFile), _show.lookOf(item, SubRole.top))
        : null;
    for (final r in SubRole.values) {
      final f = item.subFile(r);
      if (f == null) continue;
      try {
        final p = await _subPrep.prepare(_show.resolve(f), r, _show.lookOf(item, r), top: top);
        if (p.problem != null) _addAlarm(Msg('engine.subs_problem', 'Subtitles of ${item.displayTitle}: ${p.problem}', {'title': item.displayTitle, 'problem': p.problemMsg}));
        out[r] = p.path;
      } catch (e) {
        _addAlarm(Msg('engine.subs_failed', 'Subtitles of ${item.displayTitle}: $f could not be prepared ($e)',
            {'title': item.displayTitle, 'path': f, 'error': '$e'}));
        out[r] = _show.resolve(f);
      }
    }
    return out;
  }

  /// Selects the loaded film's subtitle tracks (`sid`, `secondary-sid`): files by their names, the
  /// film's own tracks by their key (P10); then shows them as the item says. An item that chooses
  /// nothing keeps mpv's own choice (read back for the Subtitles panel).
  Future<void> _selectSubs(MpvIpc ipc, Object? list, int load) async {
    final i = _itemIndex;
    if (i == null) return;
    final item = _show.items[i];
    _filmSubs = FilmSubTrack.fromTrackList(list);
    if (!item.choosesSubs) {
      final sid = await ipc.tryGet('sid');
      if (load != _load) return;
      if (sid is int) _subIds[SubRole.bottom] = sid;
      await _applySubVisibility(ipc);
      _subsFor = load;
      return;
    }
    for (final r in SubRole.values) {
      final want = item.subEmbedded(r);
      if (want == null) continue;
      final m = want.findIn(_filmSubs);
      final t = m.track;
      final args = {'title': item.displayTitle, 'role': r.json, 'track': want.toJson(), 'label': want.label};
      if (t == null) {
        _addAlarm(m.how == EmbeddedFound.ambiguous
            ? Msg('engine.embedded_ambiguous',
                '${item.displayTitle}: the film has several subtitle tracks like the chosen ${r.label} one (${want.label}) and none at its place: the ${r.label} subtitles stay off. Choose again in the Inspector (E).',
                args)
            : Msg('engine.embedded_missing',
                '${item.displayTitle}: the film has no subtitle track like the chosen ${r.label} one (${want.label}) any more: the ${r.label} subtitles stay off. Choose again in the Inspector (E).',
                args));
      } else if (!_subIds.containsValue(t.id)) {
        _subIds[r] = t.id;
      }
    }
    final external = _externalSubs(list);
    final files = [...{..._subPaths.values}];
    for (final r in SubRole.values) {
      final p = _subPaths[r];
      if (p == null) continue;
      var id = external.where((t) => t.file != null && _samePath(t.file!, p)).map((t) => t.id).firstOrNull;
      // mpv numbers the external files in the order given
      if (id == null && external.length == files.length) id = external[files.indexOf(p)].id;
      if (id != null && !_subIds.containsValue(id)) {
        _subIds[r] = id;
      } else {
        _addAlarm(Msg('engine.subs_not_loaded', 'mpv did not load the ${r.label} subtitles: $p', {'role': r.json, 'path': p}));
      }
    }
    if (load != _load) return;
    await ipc.set('sid', _subIds[SubRole.bottom] ?? 'no');
    await ipc.set('secondary-sid', _subIds[SubRole.top] ?? 'no');
    await _applySubVisibility(ipc);
    _subsFor = load;
  }

  /// The subtitle files mpv loaded (its track list's external `sub` tracks).
  static List<({int id, String? file})> _externalSubs(Object? list) => [
        if (list is List)
          for (final t in list)
            if (t is Map && t['type'] == 'sub' && t['external'] == true && t['id'] is int)
              (id: t['id'] as int, file: t['external-filename'] as String?),
      ];

  // ---- 0.57.0 (A, B): subtitle choices and looks reach the loaded film at once ----------------------------

  /// What the loaded film shows changed between [a] (in [was]) and [b] (in [now]): the files, the film's
  /// tracks, nothing at all, an offset, on/off, or the look of a track that shows something.
  static bool subsDiffer(Show was, ShowItem a, Show now, ShowItem b) {
    if (a.choosesSubs != b.choosesSubs) return true;
    for (final r in SubRole.values) {
      final fa = a.subFile(r), fb = b.subFile(r);
      if ((fa == null) != (fb == null)) return true;
      if (fa != null && !_samePath(was.resolve(fa), now.resolve(fb!))) return true;
      final ta = a.sub(r), tb = b.sub(r);
      if (ta.embedded != tb.embedded || ta.explicitNone != tb.explicitNone || ta.delayS != tb.delayS || ta.on != tb.on) return true;
      if (b.hasSub(r) && was.lookOf(a, r) != now.lookOf(b, r)) return true;
    }
    return false;
  }

  /// The loaded film's subtitles as its item and the show's looks say now, without a restart: the
  /// files prepared (SRT to ASS in the look) and added to mpv when new, the tracks selected, the looks
  /// set for this file only, the offsets and visibility; files no longer used are taken out. Before
  /// mpv has read the film it waits for the load's own selection. Changes run one after the other.
  Future<void> _applySubsLive(MpvIpc ipc, {required String why}) {
    final f = _subsLive.then((_) => _applySubsNow(ipc, why)).catchError((Object e) {
      if (e is MpvDisconnected) return;
      _addAlarm(Msg('engine.subs_live_failed', 'The subtitles could not be changed on the film now: $e. They apply at the next cue.',
          {'error': '$e'}));
    });
    _subsLive = f;
    return f;
  }

  Future<void> _applySubsNow(MpvIpc ipc, String why) async {
    final i0 = _itemIndex;
    if (_output != Output.film || i0 == null || ipc.isClosed) return;
    final load = _load;
    // mpv still reads the film: its own selection first (a slow film: after it, from [_afterFilmLoaded])
    if (_subsFor != load) await _waitUntil(() => _subsFor == load || load != _load, const Duration(seconds: 3));
    if (load != _load) return;
    if (_subsFor != load) {
      _subsPending = true;
      return;
    }
    final id = _show.items[i0].id;
    final subs = await _prepareSubs(_show.items[i0]);
    final i = _itemIndex;
    if (load != _load || i == null || _show.items[i].id != id) return;
    final item = _show.items[i];
    var list = await ipc.tryGet('track-list');
    var external = _externalSubs(list);
    var added = false;
    for (final p in {...subs.values}) {
      if (external.any((t) => t.file != null && _samePath(t.file!, p))) continue;
      // `auto`: added without being selected (the selection follows below)
      await ipc.command(['sub-add', p, 'auto']);
      added = true;
    }
    if (added) {
      list = await ipc.tryGet('track-list');
      external = _externalSubs(list);
    }
    if (load != _load) return;
    final before = {..._subPaths.values};
    _subPaths
      ..clear()
      ..addAll(subs);
    _filmSubs = FilmSubTrack.fromTrackList(list);
    final ids = <SubRole, int>{};
    if (item.choosesSubs) {
      for (final r in SubRole.values) {
        final want = item.subEmbedded(r);
        if (want == null) continue;
        final m = want.findIn(_filmSubs);
        final t = m.track;
        if (t == null) {
          final args = {'title': item.displayTitle, 'role': r.json, 'track': want.toJson(), 'label': want.label};
          _addAlarm(m.how == EmbeddedFound.ambiguous
              ? Msg('engine.embedded_ambiguous',
                  '${item.displayTitle}: the film has several subtitle tracks like the chosen ${r.label} one (${want.label}) and none at its place: the ${r.label} subtitles stay off. Choose again in the Inspector (E).',
                  args)
              : Msg('engine.embedded_missing',
                  '${item.displayTitle}: the film has no subtitle track like the chosen ${r.label} one (${want.label}) any more: the ${r.label} subtitles stay off. Choose again in the Inspector (E).',
                  args));
        } else if (!ids.containsValue(t.id)) {
          ids[r] = t.id;
        }
      }
      for (final r in SubRole.values) {
        final p = _subPaths[r];
        if (p == null) continue;
        final tid = external.where((t) => t.file != null && _samePath(t.file!, p)).map((t) => t.id).firstOrNull;
        if (tid != null && !ids.containsValue(tid)) {
          ids[r] = tid;
        } else {
          _addAlarm(Msg('engine.subs_not_loaded', 'mpv did not load the ${r.label} subtitles: $p', {'role': r.json, 'path': p}));
        }
      }
      // The looks first (for this file only: mpv puts its own back after the film), then the tracks.
      final looks = <String, String>{
        'sub-ass-override': item.subEmbedded(SubRole.bottom) != null ? 'force' : 'no',
        'secondary-sub-ass-override': item.subEmbedded(SubRole.top) != null ? 'strip' : 'no',
        if (item.subEmbedded(SubRole.bottom) != null) ...mpvTextLook(_show.lookOf(item, SubRole.bottom)),
        if (item.subEmbedded(SubRole.top) != null) 'secondary-sub-pos': mpvTopPos(_show.lookOf(item, SubRole.top)),
      };
      for (final e in looks.entries) {
        await ipc.set('file-local-options/${e.key}', e.value);
      }
      await ipc.set('sid', ids[SubRole.bottom] ?? 'no');
      await ipc.set('secondary-sid', ids[SubRole.top] ?? 'no');
    } else {
      // Nothing chosen any more: mpv's own choice of a forced or default track of the film, as at a load.
      await ipc.set('secondary-sid', 'no');
      await ipc.set('sid', 'auto');
      final sid = await ipc.tryGet('sid');
      if (sid is int) ids[SubRole.bottom] = sid;
    }
    if (load != _load) return;
    _subIds
      ..clear()
      ..addAll(ids);
    await ipc.set('sub-delay', item.subBottom.delayS);
    await ipc.set('secondary-sub-delay', item.subTop.delayS);
    await _applySubVisibility(ipc);
    // Files of an earlier choice or look that nothing shows now
    final keep = {..._subPaths.values};
    for (final t in external) {
      final file = t.file;
      if (file == null || ids.containsValue(t.id)) continue;
      if (before.any((p) => _samePath(p, file)) && !keep.any((p) => _samePath(p, file))) {
        try {
          await ipc.command(['sub-remove', t.id]);
        } on MpvError {
          // (already gone: nothing to do)
        }
      }
    }
    String? what(SubRole r) {
      final tid = ids[r];
      if (tid == null) return null;
      final f = item.subFile(r);
      if (f != null && external.any((t) => t.id == tid)) return f.split(RegExp(r'[\\/]')).last;
      return 'film:$tid';
    }

    _event(ShowEvent.subsApplied, item: i, data: {'why': why, 'bottom': what(SubRole.bottom), 'top': what(SubRole.top)});
    _emit();
  }

  /// Subtitles show when the item says so, never under BLACKOUT, never while armed (the projector
  /// shows the holding picture then), never while a fade keeps them off (0.45.2).
  bool _subShown(SubRole r) {
    final i = _itemIndex;
    if (_blackout) return false;
    if (_output != Output.film || i == null) return true;
    if (_armedIndex != null) return false;
    if (_fadeHidesSubs) return false;
    return _show.items[i].sub(r).on;
  }

  Future<void> _applySubVisibility(MpvIpc ipc) async {
    await ipc.set('sub-visibility', _subShown(SubRole.bottom));
    await ipc.set('secondary-sub-visibility', _subShown(SubRole.top));
  }

  // ---- helpers --------------------------------------------------------------------------------------

  MpvIpc _need() {
    final ipc = _ipc;
    if (ipc == null || ipc.isClosed) throw EngineRefused.of(const Msg('engine.not_connected', 'The engine (mpv) is not connected.'));
    return ipc;
  }

  Future<void> _busyWhile(Future<void> Function() f) async {
    _busy++;
    _emit();
    try {
      await f();
    } finally {
      _busy--;
      _emit();
    }
  }

  /// 0.57.3 (Q2): an alarm the app raises (the display's rate before a film).
  void raiseAlarm(Msg a) {
    _addAlarm(a);
    _emit();
  }

  void _addAlarm(Msg a) {
    if (a.en.isEmpty || (_alarms.isNotEmpty && _alarms.last == a)) return;
    _alarms.add(a);
    if (_alarms.length > 20) _alarms.removeAt(0);
    _event(ShowEvent.alarm, item: _itemIndex, data: {'text': a.en, 'msg': a});
  }

  void _event(String type, {int? item, Map<String, Object?> data = const {}}) {
    if (!_events.isClosed) _events.add(ShowEvent(type, item: item, data: data));
  }

  /// The film's position, when a film is loaded.
  double? _filmPosition() => _output == Output.film ? _position : null;

  /// The position is at the film's end (the out point mpv plays to, or its length).
  bool _atEnd() {
    final end = _outActive ?? _duration;
    return end != null && end - _position < 0.3;
  }

  Future<void> _waitUntil(bool Function() cond, Duration timeout) async {
    final sw = Stopwatch()..start();
    while (!cond() && sw.elapsed < timeout) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  static double? _toDouble(Object? v) => v is num ? v.toDouble() : null;
  static String _num(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';
  static bool _samePath(String a, String b) {
    String n(String p) => Platform.isWindows ? p.replaceAll('/', r'\').toLowerCase() : p;
    return n(a) == n(b);
  }

  /// The timecode's rate: the item's `fps`, else the film's container rate.
  FrameRate? _rate() {
    final i = _itemIndex;
    final f = (i != null ? _show.items[i].fps : null) ?? _containerFps;
    return f == null ? null : FrameRate.fromFps(f);
  }

  PlayerState _snapshot() => PlayerState(
        engine: _engine,
        show: _show,
        showPath: _showPath,
        output: _output,
        itemIndex: _itemIndex,
        selected: _selected,
        lastPlayed: _lastPlayed,
        paused: _paused,
        ended: _ended,
        position: _position,
        duration: _duration,
        rate: _rate(),
        blackout: _blackout,
        blackoutSilent: _blackoutSilent,
        lead: _lead,
        appliedLead: _appliedLead,
        alarms: List.unmodifiable([..._alarms, ..._audioAlarms]),
        busy: _busy > 0,
        armedIndex: _output == Output.film ? _armedIndex : null,
        armedOnHolding: _pictureVid is int && _armedIndex != null,
        started: _output == Output.film && _startedFor == _load,
        audioOk: _output == Output.film && _loadedFor == _load && _audioAlarms.isEmpty,
        subsLoaded: _output == Output.film ? Set.unmodifiable(_subIds.keys) : const {},
        subIds: _output == Output.film ? Map.unmodifiable(_subIds) : const {},
        filmSubs: _output == Output.film ? _filmSubs : const [],
        media: _output == Output.film ? _media.view : MediaView.none,
        outActive: _output == Output.film ? _outActive : null,
        projectorFullScreen: _projFull,
        projectorOneScreen: _placement.oneScreen,
        projectorMinimized: _projMinimized,
        projectorNote: _placement.note,
        intermission: _inter == null ? null : _interView(_inter!),
        test: _output == Output.test ? _test : null,
        noSoundTrack: _output == Output.film && _filmSilent == true,
        soundWay: _output != Output.film ? null : (_filmSilent == true ? SoundWay.silent : _soundWay),
        live: _output == Output.film ? _live : null,
        music: _musicView(),
        announcement: _annView(),
        soundNote: _soundNote,
        preparing: _preparing,
        // 0.56.3 (F08): only while that film is the one loaded and paused
        startHeld: _output == Output.film && _paused && _itemIndex != null && _heldFor == _load ? _startHeld : null,
        soundChanged: _soundChanged(),
      );

  // ---- 0.57.0 (C): Apply now ----------------------------------------------------------------------------------

  /// What shapes the loaded film's sound and names in the show: the item's track and Sound and languages' record, its
  /// captions, the hall language, the names' settings, the USB layout and the card's channels.
  String _soundKey(ShowItem it) => jsonEncode([
        it.aid, it.extra['film_tracks'], it.extra[captionsKey], hallLanguageOf(_show), _show.extra[namesKey], //
        usbLayoutOf(_show), _show.audio.channels,
      ]);

  /// The loaded film's [_soundKey] when it was loaded; null = none (no film, an intermission).
  String? _soundAtLoad;
  (Show, int, String)? _soundNow;

  bool _soundChanged() {
    final i = _itemIndex, at = _soundAtLoad;
    if (_output != Output.film || i == null || at == null || i >= _show.items.length) return false;
    var now = _soundNow;
    if (now == null || !identical(now.$1, _show) || now.$2 != i) _soundNow = now = (_show, i, _soundKey(_show.items[i]));
    return now.$3 != at;
  }

  /// Why [_stop] stops (logged with its event): `apply_now` keeps the house lights and the sound processor as they are.
  String? _stopWhy;

  /// 0.57.0 (F, our 11-22 request): Reset after rehearsal. The operator rehearsed films with Next before the
  /// show: the last played item is forgotten (Next and Now playing's next point at the first item again, the playlist's
  /// played marks go) and the scheduler plans today's timed starts again ([ShowEvent.rehearsalReset]; a restarted app
  /// reads it in the show log). Next's meaning is unchanged: the item after the last one played. Refused while a film
  /// is loaded (playing, paused or armed) or an intermission runs: stop it first. Nothing is sent to mpv.
  void resetAfterRehearsal() {
    if (state.locked || _armedIndex != null) {
      throw EngineRefused.of(const Msg('engine.reset_loaded', 'A film is loaded: stop it (Holding picture) before the reset.'));
    }
    if (_inter != null) {
      throw EngineRefused.of(const Msg('engine.reset_intermission', 'An intermission runs: end it before the reset.'));
    }
    final was = _lastPlayed;
    _lastPlayed = null;
    _selected = 0;
    _event(ShowEvent.rehearsalReset, data: {'last_played': was});
    _emit();
  }

  /// 0.57.0 (C, our 11-20 request): the film on the projector loaded again at its place with what the show
  /// has now ([PlayerState.soundChanged]): a playing film fades out over [fadeOutS], stops (the hub hears "between
  /// films"), the normal path before a start gives Inclusia its plan and names ([beforeFilmStart]), and it plays on from
  /// where it was, fading in over [fadeInS]; a paused one is cued there, paused. About 2-3 s without sound in the hall and
  /// on the phones (the operator was asked). Refused without a loaded film, while armed (its sound applies before its
  /// start anyway), at its end, or when nothing changed.
  Future<void> replayHere({double fadeOutS = 0.5, double fadeInS = 1.0}) async {
    final ipc = _need();
    final i = _itemIndex;
    if (_output != Output.film || i == null) throw EngineRefused.of(const Msg('engine.no_film', 'No film is loaded.'));
    final item = _show.items[i];
    final args = {'title': item.displayTitle};
    if (_armedIndex != null) {
      throw EngineRefused.of(Msg('engine.apply_armed', '${item.displayTitle} is armed: its new sound applies before it starts.', args));
    }
    if (_ended) throw EngineRefused.of(Msg('engine.apply_ended', '${item.displayTitle} has ended: its new sound applies at its next start.', args));
    if (!_soundChanged()) {
      throw EngineRefused.of(Msg('engine.apply_nothing', 'Nothing to apply: ${item.displayTitle} already plays with this sound.', args));
    }
    final at = _ms(_position);
    final playing = !_paused;
    _event(ShowEvent.applyNow, item: i, data: {'position': at, 'playing': playing});
    if (playing && fadeOutS > 0) {
      _manualFade = ManualFade(_position, fadeOutS);
      _applyFade();
      final load = _load;
      await _waitUntil(() => load != _load || _paused || _manualFade == null || _position >= _manualFade!.end - 0.02,
          Duration(milliseconds: (fadeOutS * 1000).round() + 1500));
      // Something else came meanwhile (Stop to black, another load): it wins.
      if (load != _load) return;
    }
    await ipc.set('pause', true);
    await _busyWhile(() async {
      _stopWhy = 'apply_now';
      try {
        await _stop(ipc);
      } finally {
        _stopWhy = null;
      }
      _manualFade = null;
      await _waitUntil(() => !_fadeSending, const Duration(seconds: 5));
      await ipc.set('contrast', 0);
      await ipc.set('volume', 100);
    });
    // (an edit may have moved it meanwhile)
    final index = _show.items.indexWhere((it) => it.id == item.id);
    if (index < 0) throw EngineRefused.of(Msg('engine.item_removed', '${item.displayTitle} was removed from the playlist.', args));
    await _loadItem(index, play: playing, arm: false, startAt: at, fadeInS: playing ? fadeInS : null, startMode: 'apply_now');
  }

  void _emit() {
    if (!_states.isClosed) _states.add(_snapshot());
  }

  Future<void> dispose() async {
    _musicRetry?.cancel();
    await _unbind();
    await _states.close();
    await _events.close();
    await _projectorKeys.close();
  }
}

/// The intermission that runs (P11c), as the engine keeps it (and mpv's `user-data` for a restart).
class _Inter {
  _Inter({
    required this.title,
    required this.started,
    required this.ends,
    required this.lengthS,
    required this.end,
    this.itemId,
    this.music,
    this.musicVolume = IntermissionConfig.defaultMusicVolume,
    this.unplanned = false,
    this.nextId,
    this.nextTitle,
    this.resumeAt,
    this.resumeFadeS = 0,
    this.picture,
    this.quiet = false,
    this.nextInterId,
    this.prompt,
    this.announce,
  });

  final String title;
  final DateTime started;
  DateTime ends;

  /// 0.33.0 (P11y): a pre-show template's entry: its own picture, no countdown on it, the next
  /// entry when it is an intermission item, a prompt and an announcement when it begins.
  final String? picture;
  final bool quiet;
  final String? nextInterId;
  final String? prompt;
  final String? announce;
  final int lengthS;
  IntermissionEnd end;
  final String? itemId;
  final String? music;
  final int musicVolume;
  final bool unplanned;
  final String? nextId;
  final String? nextTitle;
  final double? resumeAt;
  final double resumeFadeS;
  String? slide;
  bool preparing = false;
  bool prepared = false;
  bool prepareFailed = false;
  bool dueNoted = false;
  String? overlayKey;

  Map<String, Object?> toJson() => {
        'title': title,
        'started': started.toIso8601String(),
        'ends': ends.toIso8601String(),
        'length_s': lengthS,
        'end': end.json,
        'item': itemId,
        'music': music,
        'music_volume': musicVolume,
        'unplanned': unplanned,
        'next': nextId,
        'next_title': nextTitle,
        'resume_at': resumeAt,
        'resume_fade_s': resumeFadeS,
        'slide': slide,
        'picture': picture,
        'quiet': quiet,
        'next_inter': nextInterId,
      };

  factory _Inter.fromJson(Map<String, Object?> j) => _Inter(
        title: '${j['title'] ?? ''}',
        started: DateTime.parse('${j['started']}').toUtc(),
        ends: DateTime.parse('${j['ends']}').toUtc(),
        lengthS: (j['length_s'] as num?)?.round() ?? IntermissionConfig.defaultLengthS,
        end: IntermissionEnd.fromJson('${j['end']}') ?? IntermissionEnd.go,
        itemId: j['item'] as String?,
        music: j['music'] as String?,
        musicVolume: (j['music_volume'] as num?)?.round() ?? IntermissionConfig.defaultMusicVolume,
        unplanned: j['unplanned'] == true,
        nextId: j['next'] as String?,
        nextTitle: j['next_title'] as String?,
        resumeAt: (j['resume_at'] as num?)?.toDouble(),
        resumeFadeS: (j['resume_fade_s'] as num?)?.toDouble() ?? 0,
        picture: j['picture'] as String?,
        quiet: j['quiet'] == true,
        nextInterId: j['next_inter'] as String?,
      )..slide = j['slide'] as String?;
}

/// show.ps1's step 5: did mpv open the output as the show needs it, and does it pass the audio
/// untouched? Returns the problems (empty = all good). Waits up to [timeout] for the output.
///
/// P11p, [live]: the film plays the live mapping of its own tracks (mpv's lavfi-complex): mpv must
/// have that graph, and it decodes the graph's output (32-bit float at the card's layout and rate)
/// into the card's 16 bits: that conversion is the graph's own and accepted; any other is not.
Future<List<Msg>> checkAudio(MpvIpc ipc, AudioConfig audio, LeadInfo lead,
    {Duration timeout = const Duration(seconds: 8), int volume = 100, String? live, double gainDb = 0}) async {
  final deadline = DateTime.now().add(timeout);
  Object? out;
  Object? decoded;
  // Both the output and the decoded format: right after a load mpv may report the output before it
  // knows what it decodes (P8: the 4-hour soak saw "decoded (none)" fail the check of a good film,
  // which then waited for Play and blocked three timed starts).
  while (true) {
    try {
      out = await ipc.tryGet('audio-out-params');
      decoded = await ipc.tryGet('audio-params');
    } catch (_) {
      out = null;
    }
    if ((out is Map && decoded is Map) || DateTime.now().isAfter(deadline) || ipc.isClosed) break;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  if (out is! Map) {
    return [
      Msg(
          'audio.no_output',
          'mpv did not open the audio output within ${timeout.inSeconds} s'
              '${audio.output == AudioOutput.hub ? ' (exclusive mode refused? another player on the card?)' : ''}',
          {'s': timeout.inSeconds, 'hub': audio.output == AudioOutput.hub}),
    ];
  }
  final p = <Msg>[];
  if (audio.output == AudioOutput.hub && audio.device == null) {
    // The app finds the hub's card by its USB ID before it starts mpv (P2); null = not found.
    // 0.56.3 (F07, our card of 2026-11-18): the cause and what to do in plain words; the technical part under Details
    p.add(const Msg(
        'audio.no_hub_card',
        "Inclusia's USB sound card was not found: the film plays on this laptop's own sound (Windows' default output), and "
            'Inclusia, the headphones and the phones get nothing. Connect Inclusia\'s USB cable, then cue the film again',
        {
          'details': ['no audio.device in the show file and no Inclusia card by its USB ID: mpv plays to the Windows default device (C: the pre-show checks)'],
        }));
  }
  Future<Object?> g(String n) async {
    try {
      return await ipc.tryGet(n);
    } catch (_) {
      return null;
    }
  }

  String fmt(Object? m) => m is Map ? '${m['samplerate']} Hz ${m['channels']} ${m['channel-count']}ch ${m['format']}' : '(none)';
  final inp = decoded is Map ? decoded : await g('audio-params');
  final ao = await g('current-ao');
  // 0.43.0: a hall output without a device plays nowhere (mpv --ao=null): said once, as its own problem
  if (audio.isHall && audio.device == null) {
    p.add(const Msg('audio.no_hall_device', "no sound device apart from Inclusia's card: the film plays without sound"));
  }
  // 0.49.0 (item 33): a sound card that is not chosen or not found plays nowhere, as a hall output without a device
  if (audio.isCard && (audio.device == null || audio.card == null)) {
    p.add(const Msg('audio.no_card', 'the multichannel sound card is not chosen or not connected: the film plays without sound'));
  }
  final wantAo = audio.output == AudioOutput.none || ((audio.isHall || audio.isCard) && audio.device == null) || (audio.isCard && audio.card == null)
      ? 'null'
      : 'wasapi';
  if (ao != wantAo) p.add(Msg('audio.driver', "the audio output driver is '$ao', not $wantAo", {'ao': '$ao', 'want': wantAo}));
  final n = audio.channels;
  final f = audio.format;
  // 0.42.1: a laptop output (rehearsals, demos) is shared stereo by design: mpv converts, nothing reaches the kit.
  // 0.43.0: so is the hall output (no Inclusia), at the layout Windows mixes for its device.
  final laptop = audio.output == AudioOutput.laptop || audio.isHall;
  final card = audio.isCard ? audio.card : null;
  if (audio.isCard) {
    // 0.49.0 (item 33): the card's own outputs, its format, 48 kHz (the routes' pan makes the channels: accepted)
    if (card != null && (out['format'] != card.mpvFormat || out['samplerate'] != 48000 || out['channel-count'] != card.channels)) {
      p.add(Msg('audio.card_format', 'the sound card plays ${fmt(out)}, not 48000 Hz ${card.channels}ch ${card.mpvFormat}',
          {'out': fmt(out), 'want': '48000 Hz ${card.channels}ch ${card.mpvFormat}'}));
    }
  } else if (audio.isHall) {
    if (out['channels'] != audio.hallLayout) {
      p.add(Msg('audio.hall_layout', 'the hall output plays ${fmt(out)}, not ${audio.hallLayout}', {'out': fmt(out), 'want': audio.hallLayout}));
    }
  } else if (laptop) {
    if (out['channels'] != 'stereo') p.add(Msg('audio.laptop_layout', 'the laptop output plays ${fmt(out)}, not stereo', {'out': fmt(out)}));
  } else if (out['format'] != f || out['samplerate'] != 48000 || out['channels'] != audio.layout || out['channel-count'] != n) {
    p.add(Msg('audio.format', 'the output is ${fmt(out)}, not 48000 Hz ${audio.layout} ${n}ch $f',
        {'out': fmt(out), 'want': '48000 Hz ${audio.layout} ${n}ch $f'}));
  }
  // P11r: a 16-channel PCM track in MKV carries no layout; mpv reads it as unknown16 and only
  // names its positions for the card (bit for bit: integration/mpv16_test.dart).
  final relabel16 = n == 16 && inp is Map && inp['channels'] == 'unknown16' && inp['channel-count'] == 16;
  if (!laptop &&
      !audio.isCard &&
      (inp is! Map ||
          (live == null && packedFormat(inp['format']) != packedFormat(out['format'])) ||
          inp['samplerate'] != out['samplerate'] ||
          (inp['channels'] != out['channels'] && !relabel16))) {
    p.add(Msg('audio.converts', 'mpv converts the audio: decoded ${fmt(inp)} -> output ${fmt(out)}', {'in': fmt(inp), 'out': fmt(out)}));
  }
  if (live != null) {
    final lc = await g('lavfi-complex');
    if (lc is! String || lc.trim() != live.trim()) {
      p.add(const Msg('audio.live_missing', "the live mapping of the film's versions is not in mpv (lavfi-complex): every broadcast may carry other sound"));
    }
  }
  final vol = await g('volume');
  // P11c: a film that fades in loads at volume 0 (it rises to 100 as it plays).
  if (vol is! num || vol != volume) p.add(Msg('audio.volume', 'the volume is $vol, not $volume', {'v': '$vol', 'want': volume}));
  if (await g('mute') != false) p.add(const Msg('audio.muted', 'muted'));
  final speed = await g('speed');
  if (speed is! num || speed != 1) p.add(Msg('audio.speed', 'the speed is $speed, not 1', {'v': '$speed'}));
  final af = await g('af');
  // (0.42.1: a laptop output's own filter is not one; 0.43.0: nor the hall output's for a master)
  bool own(Object? e) =>
      e is Map &&
      ((audio.output == AudioOutput.laptop && e['label'] == laptopFilterLabel) ||
          (audio.isHall && (e['label'] == hallFilterLabel || e['label'] == hallLimiterLabel)) ||
          (audio.isCard && (e['label'] == cardFilterLabel || e['label'] == cardToneLabel)));
  if (af is List && af.any((e) => !own(e))) {
    p.add(const Msg('audio.filters', 'audio filters are set'));
  }
  // 0.45.0 (P12n): the venue's level on the hall output (mpv's volume-gain; 0 elsewhere)
  final vg = await g('volume-gain');
  if (vg is num && (vg - gainDb).abs() > 0.01) {
    p.add(Msg('audio.gain', "the output's gain is ${gainText(vg.toDouble())}, not ${gainText(gainDb)}", {'v': gainText(vg.toDouble()), 'want': gainText(gainDb)}));
  }
  final delay = await g('audio-delay');
  if (delay is! num || (delay - lead.audioDelay).abs() > 0.0005) {
    p.add(Msg('audio.delay', 'the audio delay is $delay s, not ${lead.audioDelay} s (lead ${lead.leadMs} ms)',
        {'v': '$delay', 'want': '${lead.audioDelay}', 'lead': lead.leadMs}));
  }
  final ver = await g('mpv-version');
  if (ver is String && ver != pinnedMpvVersion) {
    p.add(Msg('audio.mpv_version', 'mpv is $ver, not the pinned $pinnedMpvVersion', {'v': ver, 'want': pinnedMpvVersion}));
  }
  return p;
}

/// 0.56.3 (F07, our card of 2026-11-18): the sound check's [problems] as the operator's alarms, one line per cause.
/// Inclusia's card not found: the output's format and mpv's conversion follow from it and go under its Details (its
/// args' `details`, mpv's own words); the output's format and mpv's conversion are one cause too (the conversion under
/// the format's Details). The show log keeps every problem (`audio_check`).
List<Msg> audioAlarmsOf(List<Msg> problems) {
  Msg? head(String code) => problems.where((p) => p.code == code).firstOrNull;
  final cause = head('audio.no_hub_card') ?? head('audio.format');
  if (cause == null) return problems;
  final follow = cause.code == 'audio.no_hub_card' ? const {'audio.format', 'audio.converts'} : const {'audio.converts'};
  final folded = [for (final p in problems) if (follow.contains(p.code)) p.en];
  if (folded.isEmpty) return problems;
  final before = cause.args['details'];
  return [
    for (final p in problems)
      if (identical(p, cause))
        Msg(p.code, p.en, {...p.args, 'details': [if (before is List) ...before, ...folded]})
      else if (!follow.contains(p.code))
        p,
  ];
}

/// 0.54.1 (P25): mpv's sample format [f] without its planar mark (`s32p` -> `s32`): a decoder that gives planes (WavPack,
/// s32p) and the card's interleaved output of the same format are bit for bit (integration/mpv16_test.dart), not a
/// conversion. 0.54.0 called it one, and every automatic start (end action `next`, a timed start, Play with nothing loaded)
/// waited for the operator's Play.
Object? packedFormat(Object? f) =>
    f is String && const {'u8p', 's16p', 's32p', 's64p', 'floatp', 'doublep'}.contains(f) ? f.substring(0, f.length - 1) : f;

/// 0.41.0 (P12h): the channel count of audio track [aid] in mpv's [trackList] (`demux-channel-count`, else
/// `audio-channels`), null when it is not there.
int? selectedAudioChannels(Object? trackList, int aid) {
  if (trackList is! List) return null;
  for (final t in trackList) {
    if (t is Map && t['type'] == 'audio' && t['id'] == aid) {
      final n = t['demux-channel-count'] ?? t['audio-channels'];
      return n is num ? n.toInt() : null;
    }
  }
  return null;
}

/// The announcement that plays (0.21.0), as the engine keeps it.
class _Ann {
  _Ann(this.a, {required this.started, required this.ducking, required this.load, this.musicVolume = 100, this.rearm});

  final Announcement a;
  final DateTime started;

  /// Mixed into the music (else a file of its own).
  final bool ducking;

  /// The load it plays in (its own file, or the music's).
  final int load;

  /// The music's level before the duck (given back at the end).
  final int musicVolume;

  /// The film to arm again afterwards, with its arm's arguments.
  final ({int index, double? startAt, double? fadeInS, String? coverArt, bool fromIntermission})? rearm;
  final timers = <Timer>[];
  CaptionCue? caption;
  String? lastLine;

  /// Why it ends, while the armed film is armed again (the film's load closes it).
  String? closingHow;
}
