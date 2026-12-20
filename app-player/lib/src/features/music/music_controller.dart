// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Radio / Music panel's controller (0.19.0, P11h; the design notes of the player "Version 0.19.0 (P11h)"):
/// the music list as read from its file, the genre filter and the search, the entry chosen, where the
/// music plays (the hall or only the laptop) and at what level, each entry's last test, and why a
/// request was refused. What plays in the hall is the engine's ([PlayerState.music]); what plays on
/// the laptop is the laptop player's ([MusicCommands.laptopMusic]).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:player_core/player_core.dart';

/// The list file as read, and where it is.
class MusicListFile {
  const MusicListFile(this.list, this.path, {this.created = false, this.problem});

  final MusicList list;
  final String path;

  /// It was made from the shipped list just now (the first use on this laptop).
  final bool created;

  /// The file could not be read or written at all (the list is the shipped one, in memory).
  final Msg? problem;
}

/// What the panel needs from the app.
abstract interface class MusicCommands {
  /// Reads the list file (made from the shipped list the first time, with the local entries' folders).
  Future<MusicListFile> loadMusicList();

  /// Why music cannot start on [t] now (a film is loaded, a test, mpv not running), or null.
  Msg? musicRefusal(MusicTarget t);

  /// Does [e] answer (a stream) or have tracks (a local playlist)?
  Future<MusicCheck> testMusic(MusicEntry e);

  /// [e] on [t] at [volume] (a stream with its fallback from [list]).
  Future<void> playMusic(MusicEntry e, MusicList list, MusicTarget t, int volume);

  /// The music on [t] fades out and stops.
  Future<void> stopMusic(MusicTarget t);

  /// The level on [t] now.
  Future<void> setMusicVolume(MusicTarget t, int volume);

  /// What plays on the laptop, and its changes.
  MusicView? get laptopMusic;
  Stream<MusicView?> get laptopMusicViews;

  /// Why the laptop player stopped or could not start, or null.
  Msg? get laptopNote;

  /// The laptop output the laptop player uses (its name), or null = none found (silent).
  String? get laptopOutput;

  /// The show's sound goes to the hub's card (false: a rehearsal run or `audio.output` none: silent).
  bool get soundToCard;

  /// The folder of [e] (or the music folder) in Windows' Explorer.
  Future<void> openMusicFolder(MusicEntry? e);

  /// The list file in Notepad, to edit or extend it.
  Future<void> openMusicList();
}

class MusicController extends ChangeNotifier {
  MusicController({this.commands}) {
    final c = commands;
    if (c != null) _laptopSub = c.laptopMusicViews.listen((_) => _changed());
  }

  /// No commands (most widget tests): every button refused.
  MusicController.none() : commands = null;

  final MusicCommands? commands;
  StreamSubscription<MusicView?>? _laptopSub;

  MusicList _list = const MusicList();
  String? _path;
  Msg? _listProblem;
  bool _loaded = false;
  bool _loading = false;
  String? _genre;
  String _query = '';
  String? _selected;
  MusicTarget _target = MusicTarget.hall;
  final _volume = {MusicTarget.hall: defaultMusicVolume, MusicTarget.laptop: defaultMusicVolume};
  final _checks = <String, MusicCheck>{};
  final _testing = <String>{};
  bool _busy = false;
  Msg? _notice;
  bool _disposed = false;

  MusicList get list => _list;

  /// The list file's path (null before it was read).
  String? get path => _path;

  /// The file could not be read or written (the shipped list is used).
  Msg? get listProblem => _listProblem;
  bool get loaded => _loaded;
  String? get genre => _genre;
  String get query => _query;
  MusicTarget get target => _target;
  int volumeOf(MusicTarget t) => _volume[t]!;
  int get volume => _volume[_target]!;
  bool get busy => _busy;

  /// Why the last request was refused or failed, until the next one.
  Msg? get notice => _notice;

  /// The entries the filter and the search let through.
  List<MusicEntry> get entries => _list.filter(genre: _genre, query: _query);

  MusicEntry? get selected => _list.byId(_selected) ?? entries.firstOrNull;
  MusicCheck? checkOf(String id) => _checks[id];
  bool testing(String id) => _testing.contains(id);

  MusicView? get laptopMusic => commands?.laptopMusic;
  Msg? get laptopNote => commands?.laptopNote;
  String? get laptopOutput => commands?.laptopOutput;
  bool get soundToCard => commands?.soundToCard ?? false;

  Msg? refusal(MusicTarget t) => commands == null ? const Msg('music.none', 'Not available here.') : commands!.musicRefusal(t);

  /// Reads the list once (the panel opens).
  Future<void> ensureLoaded() async {
    if (_loaded || _loading) return;
    await reload();
  }

  /// Reads the list file again (after the operator edited it).
  Future<void> reload() async {
    final c = commands;
    if (c == null) return;
    _loading = true;
    try {
      final f = await c.loadMusicList();
      _list = f.list;
      _path = f.path;
      _listProblem = f.problem;
      if (_genre != null && !_list.genres.contains(_genre)) _genre = null;
      _checks.removeWhere((id, _) => _list.byId(id) == null);
    } catch (e) {
      _listProblem = Msg('text', '$e');
    } finally {
      _loading = false;
      _loaded = true;
      _changed();
    }
  }

  void setGenre(String? g) {
    _genre = g;
    _changed();
  }

  void setQuery(String q) {
    _query = q;
    _changed();
  }

  void select(String id) {
    _selected = id;
    _changed();
  }

  /// Where the next music plays (what plays now goes on where it is).
  void setTarget(MusicTarget t) {
    _target = t;
    _notice = null;
    _changed();
  }

  /// The level of the chosen place: live when music plays there.
  Future<void> setVolume(int v, {bool live = true}) async {
    _volume[_target] = v.clamp(0, 100);
    _changed();
    if (live) await commands?.setMusicVolume(_target, _volume[_target]!);
  }

  /// [e] on the chosen place.
  Future<void> play(MusicEntry e) {
    _selected = e.id;
    return _run(() => commands!.playMusic(e, _list, _target, _volume[_target]!), refuse: _target);
  }

  /// The music on [t] (default: the chosen place) fades out.
  Future<void> stop([MusicTarget? t]) => _run(() => commands!.stopMusic(t ?? _target));

  /// Does [e] answer? (a stream over HTTP; a folder or M3U on the disk)
  Future<void> test(MusicEntry e) async {
    final c = commands;
    if (c == null || _testing.contains(e.id)) return;
    _testing.add(e.id);
    _changed();
    try {
      _checks[e.id] = await c.testMusic(e);
    } catch (err) {
      _checks[e.id] = MusicCheck(ok: false, msg: Msg('text', '$err'), at: DateTime.now());
    } finally {
      _testing.remove(e.id);
      _changed();
    }
  }

  Future<void> openFolder(MusicEntry? e) => commands?.openMusicFolder(e) ?? Future.value();
  Future<void> openList() => commands?.openMusicList() ?? Future.value();

  Future<void> _run(Future<void> Function() f, {MusicTarget? refuse}) async {
    if (_busy) return;
    final no = refuse == null ? null : refusal(refuse);
    if (commands == null || no != null) {
      _notice = no ?? const Msg('music.none', 'Not available here.');
      _changed();
      return;
    }
    _busy = true;
    _notice = null;
    _changed();
    try {
      await f();
    } on EngineRefused catch (e) {
      _notice = e.msg;
    } on MusicPlayException catch (e) {
      _notice = e.msg;
    } catch (e) {
      _notice = Msg('text', '$e');
    } finally {
      _busy = false;
      _changed();
    }
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_laptopSub?.cancel());
    super.dispose();
  }
}

/// A play that could not start, with the reason (a folder without files, the laptop player).
class MusicPlayException implements Exception {
  const MusicPlayException(this.msg);

  final Msg msg;

  @override
  String toString() => msg.en;
}
