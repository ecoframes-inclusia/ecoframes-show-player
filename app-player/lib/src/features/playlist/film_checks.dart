// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Check film by itself (0.38.0, P12e; our list of 2026-10-07): every film added to the playlist (and
/// every film of a show when it opens) is read in the background, one at a time, at below-normal priority, never
/// while a film plays in show mode; its thumbnail shows a spinner with the percent, then a small badge (ok,
/// warnings, problems); the report opens at once from the item's menu (the read is kept on disk across restarts:
/// FilmReadCache). A read the operator waits for (Sound and subtitles, Check film) goes first; Cancel stops it.
library;

import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:player_core/player_core.dart';

import '../editor/edit_commands.dart' show FilmTracksRead;

/// A film's check: reading (with its fraction), done with a badge, or failed.
enum FilmCheckPhase { waiting, reading, done, failed }

/// 0.56.4 (F24, our card of 2026-11-18): [path] is the film on the projector now (loaded: playing, paused, armed
/// or held on its last frame), by the same key as the checks'. Such a film is never read or checked again while it is
/// loaded (the app's reads answer from the disk cache alone).
bool isLoadedFilm(PlayerState st, String path) {
  final it = st.output == Output.film ? st.item : null;
  return it != null && !it.isIntermission && FilmChecks.key(st.show.resolve(it.film)) == FilmChecks.key(path);
}

/// ok, warnings, problems (the report's errors).
enum FilmCheckBadge { ok, warnings, problems }

/// 0.56.5 (F12): why the background checks wait: a film plays, a timed start is armed, something else plays to the hall
/// (an intermission, a test signal, an announcement).
enum FilmCheckWait { filmPlaying, armed, playing }

class FilmCheckState {
  const FilmCheckState(this.phase,
      {this.fraction, this.badge, this.errors = 0, this.warnings = 0, this.error, this.slowDrive = false, this.mbPerS, this.notesHash, this.size});

  /// 0.56.5 (F05): the English report's points to check, fingerprinted ([FilmCheckReport.notesHash]), and the film's
  /// bytes when it was read: the operator's "Checked" holds while both stay the same ([filmCheckOkOf]).
  final String? notesHash;
  final int? size;

  final FilmCheckPhase phase;

  /// 0..1 while reading, when the film's length is known.
  final double? fraction;
  final FilmCheckBadge? badge;
  final int errors;
  final int warnings;
  final String? error;

  /// The film's drive is slow or removable (the hint: copy it to the laptop's own disk).
  final bool slowDrive;
  final double? mbPerS;
}

/// What the checks need from the app.
class FilmChecksHost {
  const FilmChecksHost({required this.state, required this.read, this.showMode, this.log});

  final PlayerState Function() state;

  /// Reads [path] (the app's one read: the cache, else ffprobe and one ffmpeg pass), [progress] 0..1, [cancel].
  final Future<({FilmTracksRead read, CachedFilmRead? film})> Function(String path,
      {List<String> subFiles, void Function(double fraction)? progress, FilmPassCancel? cancel}) read;
  final bool Function()? showMode;
  final void Function(String type, Map<String, Object?> data)? log;
}

class FilmChecks extends ChangeNotifier {
  FilmChecks(this.host, {this.pauseEvery = const Duration(seconds: 2)});

  final FilmChecksHost host;
  final Duration pauseEvery;

  /// By the film's path (lower case, backslashes).
  final _states = <String, FilmCheckState>{};
  final _results = <String, ({FilmTracksRead read, CachedFilmRead? film})>{};
  final _inflight = <String, Future<({FilmTracksRead read, CachedFilmRead? film})>>{};
  final _queue = Queue<(String path, List<String> subFiles)>();
  String? _running;
  FilmPassCancel? _cancel;
  var _disposed = false;
  Timer? _wait;

  static String key(String path) => path.replaceAll('/', r'\').toLowerCase();

  FilmCheckState? stateOf(String path) => _states[key(path)];

  /// 0.50.0 (P16, item 23c): the items the operator added last (the playlist's Adding films card), in order.
  List<String> get justAdded => List.unmodifiable(_justAdded);
  final _justAdded = <String>[];

  /// [ids] were added (their films at [paths]): the card shows them, and their reads go first in the queue.
  void markAdded(List<String> ids, Iterable<String> paths) {
    _justAdded
      ..clear()
      ..addAll(ids);
    final want = {for (final p in paths) key(p)};
    final first = [for (final q in _queue) if (want.contains(key(q.$1))) q];
    if (first.isNotEmpty) {
      _queue.removeWhere((q) => want.contains(key(q.$1)));
      for (final q in first.reversed) {
        _queue.addFirst(q);
      }
    }
    _changed();
  }

  /// The card closed (or the items gone).
  void clearAdded() {
    if (_justAdded.isEmpty) return;
    _justAdded.clear();
    _changed();
  }
  ({FilmTracksRead read, CachedFilmRead? film})? resultOf(String path) => _results[key(path)];

  /// A film plays: no background read starts (one under way stops and waits). 0.39.0 (P12f): in rehearsal too, not only
  /// in show mode. 0.56.5 (F12, our card of 2026-11-18): only while something plays to the hall: a film playing,
  /// a timed start armed (counted as playing: it may start any moment), an intermission, a test signal, an announcement.
  /// A paused film or the holding picture lets them run (below normal, as before), never on the loaded film itself (D2,
  /// [isLoadedFilm]); a Play stops the read under way at once ([pauseIfNeeded]).
  bool get paused {
    final st = host.state();
    return st.filmPlaying || st.armedIndex != null || st.intermission != null || st.output == Output.test || st.announcement != null;
  }

  /// 0.56.5 (F12): why the background checks wait now (null: they run).
  FilmCheckWait? get waitsFor {
    final st = host.state();
    if (st.armedIndex != null) return FilmCheckWait.armed;
    if (st.filmPlaying) return FilmCheckWait.filmPlaying;
    if (st.intermission != null || st.output == Output.test || st.announcement != null) return FilmCheckWait.playing;
    return null;
  }

  /// 0.56.5 (F12): the film of [k] (a check's key) is the one on the projector (never read in the background).
  bool _loaded(String k) {
    final st = host.state();
    final it = st.output == Output.film ? st.item : null;
    return it != null && !it.isIntermission && key(st.show.resolve(it.film)) == k;
  }

  @override
  void dispose() {
    _disposed = true;
    _wait?.cancel();
    _cancel?.cancel();
    super.dispose();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  /// Every film of [items] not read yet, in the background (the show's [resolve] for their paths).
  void enqueue(Iterable<ShowItem> items, String Function(String) resolve) {
    final first = <(String, List<String>)>[];
    for (final it in items) {
      if (it.isIntermission || DcpRecord.of(it)?.plays == false) continue;
      final p = resolve(it.film);
      final k = key(p);
      if (_states.containsKey(k) && _states[k]!.phase != FilmCheckPhase.failed) continue;
      _states[k] = const FilmCheckState(FilmCheckPhase.waiting);
      // 0.50.0 (P16, item 23c): a film just added is read first (its card waits for it)
      final q = (p, [for (final s in it.subtitles) resolve(s)]);
      if (_justAdded.contains(it.id)) {
        first.add(q);
      } else {
        _queue.add(q);
      }
    }
    // (in the playlist's order, before the others)
    for (final q in first.reversed) {
      _queue.addFirst(q);
    }
    _changed();
    _next();
  }

  void _next() {
    if (_disposed || _running != null || _queue.isEmpty) return;
    // 0.56.5 (F12): the first film in the queue that is not the one on the projector
    final next = paused ? null : _queue.where((q) => !_loaded(key(q.$1))).firstOrNull;
    if (next == null) {
      _wait ??= Timer(pauseEvery, () {
        _wait = null;
        _next();
      });
      return;
    }
    _queue.remove(next);
    final (p, subs) = next;
    unawaited(read(p, subFiles: subs).then((_) {}, onError: (Object _) {}).whenComplete(_next));
  }

  /// [path] read now (the operator waits: Sound and subtitles, Check film), or the read under way; the result is
  /// kept. [force]: read again even when a result is kept.
  Future<({FilmTracksRead read, CachedFilmRead? film})> read(String path, {List<String> subFiles = const [], bool force = false}) {
    final k = key(path);
    final kept = _results[k];
    if (kept != null && !force) return Future.value(kept);
    final going = _inflight[k];
    if (going != null) return going;
    final f = _readNow(path, subFiles);
    _inflight[k] = f;
    return f.whenComplete(() => _inflight.remove(k));
  }

  Future<({FilmTracksRead read, CachedFilmRead? film})> _readNow(String path, List<String> subFiles) async {
    final k = key(path);
    _running = k;
    final cancel = _cancel = FilmPassCancel();
    _states[k] = const FilmCheckState(FilmCheckPhase.reading);
    _changed();
    var lastPct = -1;
    try {
      final r = await host.read(path, subFiles: subFiles, cancel: cancel, progress: (f) {
        // in steps of a percent (the playlist redraws then)
        final pct = (f * 100).floor();
        if (pct == lastPct) return;
        lastPct = pct;
        _states[k] = FilmCheckState(FilmCheckPhase.reading, fraction: f);
        _changed();
      });
      _results[k] = r;
      _states[k] = _summary(r);
      host.log?.call('film_check', {'film': path, 'badge': _states[k]!.badge?.name, 'from_cache': r.film == null ? null : false});
      return r;
    } on Object catch (e) {
      if (cancel.cancelled && (paused || _loaded(k))) {
        // stopped for a film that plays (or this film loaded on the projector): again later
        _states[k] = const FilmCheckState(FilmCheckPhase.waiting);
        _queue.add((path, subFiles));
      } else {
        _states[k] = FilmCheckState(FilmCheckPhase.failed, error: '$e');
      }
      rethrow;
    } finally {
      if (_running == k) _running = null;
      if (identical(_cancel, cancel)) _cancel = null;
      _changed();
    }
  }

  FilmCheckState _summary(({FilmTracksRead read, CachedFilmRead? film}) r) {
    final p = r.read.proposal, rules = r.read.rules;
    final film = r.film;
    if (p == null || rules == null || p.recognition == null) {
      return FilmCheckState(r.read.notRead ? FilmCheckPhase.waiting : FilmCheckPhase.failed, error: r.read.error);
    }
    final show = host.state().show;
    final res = p.recognition!;
    final rep = checkFilmReport(res, rules, lang: ReportLang.en, hall: hallLanguageOf(show), sizes: fileSizesOf(res), venue: showVenueOf(show), festival: festivalLanguageOf(show));
    final badge = rep.errors > 0 ? FilmCheckBadge.problems : (rep.warnings > 0 ? FilmCheckBadge.warnings : FilmCheckBadge.ok);
    return FilmCheckState(FilmCheckPhase.done,
        badge: badge,
        errors: rep.errors,
        warnings: rep.warnings,
        slowDrive: film?.slowDrive ?? false,
        mbPerS: film?.mbPerS,
        notesHash: rep.notesHash,
        size: film?.size);
  }

  /// Stops the read under way of [path] (the operator's Cancel); it can be asked again.
  void cancel(String path) {
    if (_running == key(path)) _cancel?.cancel();
  }

  /// A film plays now: the background read under way stops (it goes back to the queue's end). 0.56.5 (F12): at once on
  /// Play, GO, an arm; also when the film being read is loaded on the projector; the waiting words say why ([waitsFor]).
  void pauseIfNeeded() {
    final run = _running;
    if (run != null && (paused || _loaded(run))) {
      _cancel?.cancel();
      return;
    }
    if (!paused) _next();
    // the waiting words follow (only when the reason changes: the playback changes many times a second)
    final w = waitsFor;
    if (w != _waitSeen) {
      _waitSeen = w;
      _changed();
    }
  }

  FilmCheckWait? _waitSeen;

  /// The film changed (another file, a new read wanted): forgets it.
  void forget(String path) {
    final k = key(path);
    _results.remove(k);
    _states.remove(k);
    _changed();
  }
}
