// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// What plays from the music list (P11h): the cue (an entry with its tracks), where it plays, the
/// session that walks its tracks and recovers from a dropped stream (quietly again, then the local
/// fallback, then silence), and the snapshot the screen shows. Pure Dart: the engine (the hall) and
/// the laptop preview drive mpv with it.
library;

import '../msg.dart';
import 'music_list.dart';
import 'music_tracks.dart';

/// Where the music plays.
enum MusicTarget {
  /// Through the hub's card to the hall (the kit and the phones hear it), as the intermission's house
  /// music: the projector's mpv, every channel, the holding picture or the intermission slide as its picture.
  hall('hall'),

  /// Only on the laptop (an output that is never the hub's card), for listening first.
  laptop('laptop');

  const MusicTarget(this.json);

  final String json;

  static MusicTarget? fromJson(Object? v) => values.where((t) => t.json == v).firstOrNull;
}

/// An entry ready to play: its tracks (a stream's one address, a folder's or M3U's files) and the
/// local playlist to fall back on when a stream does not come back.
class MusicCue {
  const MusicCue({
    required this.entryId,
    required this.name,
    required this.genre,
    required this.kind,
    required this.tracks,
    required this.licence,
    this.credit,
    this.fallback,
  });

  /// [entry] with [tracks] (a stream: its URL).
  factory MusicCue.of(MusicEntry entry, List<String> tracks, {MusicCue? fallback}) => MusicCue(
        entryId: entry.id,
        name: entry.name,
        genre: entry.genre,
        kind: entry.kind,
        tracks: entry.kind == MusicKind.stream ? [entry.location] : tracks,
        licence: entry.licence,
        credit: entry.credit,
        fallback: entry.kind == MusicKind.stream ? fallback : null,
      );

  final String entryId;
  final String name;
  final String genre;
  final MusicKind kind;
  final List<String> tracks;
  final String licence;
  final String? credit;
  final MusicCue? fallback;

  bool get isStream => kind == MusicKind.stream;

  /// What the show log keeps of it (no paths).
  Map<String, Object?> get logData => {
        'entry': entryId,
        'name': name,
        'genre': genre,
        'kind': kind.json,
        if (!isStream) 'tracks': tracks.length,
        'credit': ?credit,
      };

  Map<String, Object?> toJson() => {
        'entry': entryId,
        'name': name,
        'genre': genre,
        'kind': kind.json,
        'tracks': tracks,
        'licence': licence,
        'credit': ?credit,
        if (fallback != null) 'fallback': fallback!.toJson(),
      };

  static MusicCue? fromJson(Object? j) {
    if (j is! Map) return null;
    final kind = MusicKind.fromJson(j['kind']);
    final tracks = j['tracks'];
    if (kind == null || tracks is! List || tracks.isEmpty || j['entry'] is! String) return null;
    return MusicCue(
      entryId: j['entry'] as String,
      name: '${j['name'] ?? j['entry']}',
      genre: '${j['genre'] ?? MusicGenres.other}',
      kind: kind,
      tracks: [for (final t in tracks) '$t'],
      licence: '${j['licence'] ?? ''}',
      credit: j['credit'] is String ? j['credit'] as String : null,
      fallback: MusicCue.fromJson(j['fallback']),
    );
  }

  @override
  String toString() => 'MusicCue($entryId, ${kind.json}, ${tracks.length} track(s))';
}

/// How the music is doing.
enum MusicStatus {
  playing('playing'),

  /// The stream dropped: quietly asked again after a moment.
  reconnecting('reconnecting'),

  /// The stream did not come back: the local fallback plays.
  fallback('fallback');

  const MusicStatus(this.json);

  final String json;
}

/// What the music does now, for the screen: one immutable snapshot.
class MusicView {
  const MusicView({
    required this.target,
    required this.cue,
    required this.track,
    required this.volume,
    this.status = MusicStatus.playing,
    this.from,
    this.fading = false,
  });

  final MusicTarget target;

  /// What plays (on the fallback: the fallback).
  final MusicCue cue;

  /// The track that plays (its file's name; a stream's address).
  final String track;
  final int volume;
  final MusicStatus status;

  /// On the fallback: the stream that dropped.
  final MusicCue? from;

  /// It is fading out (a film or a timed start comes, or Stop).
  final bool fading;

  /// The track's words: a file's name without its folder and extension, a stream's address.
  String get trackName => trackTitle(track);

  @override
  bool operator ==(Object other) =>
      other is MusicView &&
      other.target == target &&
      other.cue.entryId == cue.entryId &&
      other.track == track &&
      other.volume == volume &&
      other.status == status &&
      other.from?.entryId == from?.entryId &&
      other.fading == fading;

  @override
  int get hashCode => Object.hash(target, cue.entryId, track, volume, status, from?.entryId, fading);

  @override
  String toString() => 'MusicView(${target.json} ${cue.entryId} ${status.json} $volume)';
}

/// What the player does after a track ended or failed.
sealed class MusicStep {
  const MusicStep();
}

/// Load [track] after [delay] ([reconnect]: the same stream asked again).
class MusicPlayTrack extends MusicStep {
  const MusicPlayTrack(this.track, {this.delay = Duration.zero, this.reconnect = false, this.attempt = 0});

  final String track;
  final Duration delay;
  final bool reconnect;

  /// The reconnection's number (1 = the first), 0 for a next track.
  final int attempt;
}

/// The stream did not come back: [cue] (the local fallback) plays from its first track.
class MusicFallBack extends MusicStep {
  const MusicFallBack(this.cue, this.from);

  final MusicCue cue;
  final MusicCue from;
}

/// Nothing more to try: silence.
class MusicGiveUp extends MusicStep {
  const MusicGiveUp(this.reason);

  final Msg reason;
}

/// Walks a cue's tracks (in order, then again) and decides what follows a failure: a dropped stream
/// is asked again after [retryDelays] (quietly: no alarm), then its fallback plays, then silence; a
/// local file that cannot be played is skipped, and when every one failed in a row, silence. A stream
/// that played for [stableAfter] before it dropped starts its reconnections from the first again.
class MusicSession {
  MusicSession(this._cue,
      {this.retryDelays = const [Duration(seconds: 2), Duration(seconds: 5), Duration(seconds: 10)],
      this.stableAfter = const Duration(seconds: 30)})
      : assert(_cue.tracks.isNotEmpty);

  final List<Duration> retryDelays;
  final Duration stableAfter;
  MusicCue _cue;
  MusicCue? _from;
  int _index = 0;
  int _failures = 0;
  DateTime? _playingSince;

  MusicCue get cue => _cue;

  /// The stream that dropped, while its fallback plays.
  MusicCue? get from => _from;
  bool get onFallback => _from != null;
  int get index => _index;
  String get track => _cue.tracks[_index];

  /// Failures in a row (a stream's reconnections so far).
  int get failures => _failures;

  /// The track is heard (mpv plays it).
  void playing(DateTime now) => _playingSince ??= now;

  /// The track ended by itself: the next one (the first after the last). A stream that "ended" has
  /// dropped: [failed].
  String next() {
    _playingSince = null;
    _failures = 0;
    _index = (_index + 1) % _cue.tracks.length;
    return track;
  }

  /// The track or the stream failed (mpv could not open it, or the stream ended).
  MusicStep failed(DateTime now) {
    final since = _playingSince;
    _playingSince = null;
    if (since != null && now.difference(since) >= stableAfter) _failures = 0;
    _failures++;
    if (_cue.isStream) {
      if (_failures <= retryDelays.length) return MusicPlayTrack(track, delay: retryDelays[_failures - 1], reconnect: true, attempt: _failures);
      final f = _cue.fallback;
      if (f != null && f.tracks.isNotEmpty && _from == null) {
        _from = _cue;
        _cue = f;
        _index = 0;
        _failures = 0;
        return MusicFallBack(f, _from!);
      }
      return MusicGiveUp(Msg('music.gave_up', 'The stream ${_cue.name} did not come back after ${retryDelays.length} tries${f == null ? '' : ' and its fallback'}: the music stopped.',
          {'name': _cue.name, 'tries': retryDelays.length}));
    }
    if (_failures >= _cue.tracks.length) {
      return MusicGiveUp(Msg('music.no_track', 'None of the tracks of ${_cue.name} could be played: the music stopped.', {'name': _cue.name}));
    }
    _index = (_index + 1) % _cue.tracks.length;
    return MusicPlayTrack(track);
  }
}

/// The volume's steps of a fade out from [from] to 0 ([steps] of them, the last 0).
List<int> musicFadeSteps(int from, {int steps = 10}) => [for (var k = 1; k <= steps; k++) (from * (steps - k) / steps).round()];

/// The music's default level (of 100): house music under the room's own noise, not a concert.
const defaultMusicVolume = 60;
