// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Something that happened in the show: the engine reports it, the scheduler and the show log
/// listen (the design notes of the player "The show log").
library;

class ShowEvent {
  const ShowEvent(this.type, {this.item, this.data = const {}});

  /// One of the constants below.
  final String type;

  /// The playlist index it concerns, if any.
  final int? item;
  final Map<String, Object?> data;

  /// P11g: a setup pattern, sound check or sync test went on the projector or came off it (data: on;
  /// pattern, sound, sync, mode, channel_name; how it came off: operator, replaced, stopped, holding,
  /// lost, ended, error).
  static const test = 'test';

  /// P11h: the RADIO / MUSIC panel's music (data: on, target hall or laptop; entry, name, genre, kind,
  /// tracks, credit, volume; licence for a stream; how it ended: operator, film, armed, test,
  /// intermission, replaced, stopped, holding, lost, gave_up; or event: reconnect (attempt, delay_s,
  /// why, error), reconnected, fallback (from, from_name), skip (track)).
  static const music = 'music';

  /// 0.21.0 (P11j): an announcement began or ended (data: on; id, lines, duration_s, hall,
  /// hall_channels, routing per channel, auto, notes; mode: alone, over_music, armed_film_out; rearm;
  /// how it ended: ended, operator, replaced, film, holding, stopped, test, music, intermission, go,
  /// blackout, lost, error).
  static const announcement = 'announcement';

  /// A film was loaded paused on its first frame (data: position).
  static const cued = 'cued';

  /// A film was loaded for its timed start, behind the holding picture or black.
  static const armed = 'armed';

  /// A loaded film started for the first time (data: position; mode: auto, go or play).
  static const started = 'started';
  static const paused = 'paused';
  static const resumed = 'resumed';

  /// A film reached its end (data: position, end_action).
  static const ended = 'ended';

  /// Stop to black (data: position when a film was loaded).
  static const stopped = 'stopped';
  static const holding = 'holding';

  /// BLACKOUT (data: on, sound).
  static const blackout = 'blackout';

  /// An alarm for the operator (data: text).
  static const alarm = 'alarm';

  /// The audio checks after a load (data: problems).
  static const audioCheck = 'audio_check';

  /// 0.56.3 (F08): a film that was to start by itself was held paused at its start (data: title, how, why, code, problems,
  /// blackout_silent).
  static const autoStartHeld = 'auto_start_held';

  /// The operator changed an item's setting during the show (data: key, value as in the show file):
  /// a subtitle offset or visibility, an in or out point (P3). The app writes it into the show file.
  static const edited = 'item_edit';

  /// 0.57.0: a subtitle choice or look changed on the loaded film and reached mpv at once (data: why,
  /// bottom, top: what each track shows now, a file's name or `film:<id>`).
  static const subsApplied = 'subs_applied';

  /// 0.57.0 (C): Sound and languages' Apply now: the loaded film loaded again at its place with its new sound (data:
  /// position, playing). Its stop says `why: apply_now` (the house lights and the sound processor stay as they are).
  static const applyNow = 'apply_now';

  /// 0.57.0 (F): Reset after rehearsal: the last played item forgotten (Next cues the first item again), the timed
  /// starts planned again (data: last_played, the forgotten index). In the show log it ends what the rehearsal's
  /// `started` lines say for a restarted app ([ShowLog.startedIds]).
  static const rehearsalReset = 'rehearsal_reset';

  /// 0.57.1 (I): the channel idents on the places a film leaves idle start with its load (data: on true, places: each
  /// place's usb, name and the later item it names) and stop when it is stopped, the holding picture comes or the next
  /// film loads (on false, how).
  static const idents = 'idents';

  /// The projector's window became full screen or a window (P11b; data: full_screen, one_screen).
  static const projectorWindow = 'projector_window';

  // The intermission (P11c; data: planned_s, end, music, unplanned, title, next).

  /// An intermission began: the slide on the projector (data: planned_s, end, music, unplanned).
  static const intermission = 'intermission';

  /// INTERMISSION NOW stopped the film that played (data: position, resume_at).
  static const intermissionNow = 'intermission_now';

  /// Its time came (data: end: go or auto).
  static const intermissionDue = 'intermission_due';

  /// The operator moved its end or changed how it ends (data: ends, end, delta_s).
  static const intermissionChanged = 'intermission_changed';

  /// It ended (data: length_s, planned_s, how: go, auto, play, stopped, holding, replaced).
  static const intermissionEnd = 'intermission_end';

  /// 0.28.0 (P11t): PLAY NOW interrupted the film that played (the event's item; data: position,
  /// to, to_title, fade_out_s, fade_in_s). The film it started then has its cued and started
  /// (mode play_now) events as any other.
  static const playNow = 'play_now';

  // The scheduler's notes (data: id, planned, mode, and the reason where there is one).

  /// A timed start was armed.
  static const timedArmed = 'timed_armed';

  /// Arming failed (data: reason); tried again.
  static const timedArmFailed = 'timed_arm_failed';

  /// Its arm time came while another film was loaded.
  static const timedBlocked = 'timed_blocked';

  /// Its time came: waiting for GO.
  static const timedDue = 'timed_due';

  /// It will not start by itself (data: reason).
  static const timedDisarmed = 'timed_disarmed';

  /// Its time passed without a start (data: reason).
  static const timedMissed = 'timed_missed';

  /// Its time was changed in the playlist editor (P3b; data: was, the old planned instant).
  static const timedReplanned = 'timed_replanned';

  /// It started (data: actual, late_s, mode).
  static const timedStarted = 'timed_started';

  /// 0.45.0 (P12n): the venue's level or screen applied on the projector's mpv (data: hall_gain_db and limiter; or
  /// fit: margins left, right, top, bottom, aspect; crop).
  static const venueOutput = 'venue_output';

  /// The laptop slept or its clock jumped (data: reason, wall_moved_s, monotonic_moved_s).
  static const clockJump = 'clock_jump';

  @override
  String toString() => 'ShowEvent($type${item == null ? '' : ' #$item'} $data)';
}
