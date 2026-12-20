// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:typed_data';

import 'package:player_core/player_core.dart';

/// What the system's Open dialog is for.
enum PickKind { films, subtitles, picture, music }

/// What the playlist editor asks the app (P3b). AppServices does it on the show file, the engine and
/// the scheduler; widget tests use a recording fake.
abstract class EditCommands {
  /// The system's Open dialog for [kind] ([multiple] files at once): absolute paths; empty =
  /// cancelled.
  Future<List<String>> pickFiles(PickKind kind, {bool multiple = false});

  /// 0.28.0 (P11t): the file at [path] selected in File Explorer (Show in folder).
  Future<void> revealFile(String path);

  /// 0.37.0 (P12d): the system's folder dialog (a DCP folder); null = cancelled.
  Future<String?> pickFolder({String? initial});

  /// The system's Save dialog for a show file; null = cancelled.
  Future<String?> pickShowLocation(String suggestedName);

  /// Applies [edit] to the open show file: the lock's rules, the file (checked, written atomically),
  /// then the engine, the scheduler and the show log. Throws [EngineRefused] (the lock, no show
  /// open) or [ShowFileException] (its problems; nothing written).
  Future<EditResult> apply(ShowEdit edit);

  /// The open show's settings as its file has them (not the run's: `--rehearsal`, the hub's card).
  Future<SettingsDraft> settingsDraft();

  /// A new show file at [path] with [settings] ([SettingsDraft.values]), then opened. Refused while a
  /// film is loaded.
  Future<void> createShow(String path, Map<String, Object?> settings);

  /// The open show written to [path] with [settings] changed ([SettingsDraft.changes]), its paths
  /// rewritten for the new folder, then opened. Refused while a film is loaded.
  Future<void> saveShowAs(String path, Map<String, Object?> settings);

  /// The subtitle tracks inside the film at [path] (an absolute path; P10): the engine's for the
  /// loaded film, else read by a short-lived mpv of its own; while a film is loaded only when
  /// [read] (the operator's button), never by itself.
  Future<FilmTracks> filmTracks(String path, {bool read = false});

  /// P11c, SMART CUT: a scene change or a quiet moment a few seconds around [cutS] in [film] (an
  /// absolute path), read by a short mpv of its own at below-normal priority.
  Future<CutAnalysis> findCuts(String film, double cutS, {required FrameRate rate, int aid = 1, double? duration});

  /// P11l: the sound versions and subtitles of the film at [path] (absolute) recognised with media's
  /// rules, with prepare_film's tracks.json when it is next to it, and what the player proposes
  /// ([subFiles]: the item's own subtitle files, absolute). While a film is loaded only when [read]
  /// (the operator's button), never by itself. 0.56.4 (F21): [hall]: the hall language to plan with (a confirmed film's
  /// own); null = the show's.
  Future<FilmTracksRead> readFilmTracks(String path, {bool read = false, List<String> subFiles = const [], String? hall});

  /// P11p: the loudness of [plan]'s versions measured with ffmpeg as tracks.py's measure_loudness
  /// does (one pass over the film): ffmpeg's log for [applyLoudnessLog], or null when the laptop has
  /// no ffmpeg. Throws [FilmReadException] when the measurement fails.
  Future<String?> measureLoudness(TrackPlan plan, TrackRules rules);

  /// 0.44.0 (P12m): the holding slide and the intermission slide as PNGs with [look] (a show file's
  /// `slide_look`, paths absolute or under the venue library's folder) over the venue [venueId]'s look.
  Future<List<Uint8List>> previewSlides(Map<String, Object?> look, {String? venueId});

  /// 0.57.0 (C, our 11-20 request): the film on the projector loaded again at its position with what Sound and
  /// languages now has (the operator asked first: the hall and the phones lose sound for about 2-3 s): it stops, Inclusia
  /// gets the film's plan and names as between films, and it plays on (a paused film stays paused). Throws
  /// [EngineRefused] when no film is loaded or nothing changed.
  Future<void> applySoundNow();

  /// 0.57.0 (E, our 14:19 request): the open show file read again. Nothing loaded: as Ctrl+O on it. A film on
  /// the projector keeps playing untouched (by its item id: its position, sound, subtitles and names), everything else
  /// comes from the file (its subtitle changes apply at once, its sound changes wait for Apply now; another projector or
  /// sound output waits for the end of the film). Throws [EngineRefused] when the file no longer has that film's item or
  /// gives it another film (the film keeps playing), or no show is open.
  Future<void> reloadShow();

  /// 0.57.0 (F, our 11-22 request): Reset after rehearsal ([ShowEngine.resetAfterRehearsal]): Next and Now
  /// playing from the first item again, the played marks gone, today's timed starts planned again (passed ones stay
  /// missed, quietly), the resume offer and the timed alerts gone; written to the show log, so a restarted app keeps it.
  /// Throws [EngineRefused] while a film is loaded or an intermission runs.
  Future<void> resetAfterRehearsal();
}

/// What [EditCommands.readFilmTracks] found (P11l).
class FilmTracksRead {
  const FilmTracksRead(FilmTracksProposal this.proposal, TrackRules this.rules)
      : error = null,
        notRead = false;
  const FilmTracksRead.error(String this.error)
      : proposal = null,
        rules = null,
        notRead = false;

  /// Not read: a film is on the projector and the operator did not ask.
  const FilmTracksRead.notRead()
      : proposal = null,
        rules = null,
        error = null,
        notRead = true;

  final FilmTracksProposal? proposal;

  /// The rules it was read with (for the check report).
  final TrackRules? rules;
  final String? error;
  final bool notRead;
}

/// The film's own subtitle tracks for the item editor (P10).
class FilmTracks {
  const FilmTracks(this.tracks)
      : error = null,
        notRead = false;
  const FilmTracks.error(String this.error)
      : tracks = const [],
        notRead = false;

  /// Not read: a film is on the projector and the operator did not ask.
  const FilmTracks.notRead()
      : tracks = const [],
        error = null,
        notRead = true;

  final List<FilmSubTrack> tracks;
  final String? error;
  final bool notRead;
}
