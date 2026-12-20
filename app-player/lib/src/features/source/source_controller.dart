// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The source viewer (P11b, the design notes of the player "Version 0.13.0 (P11b)"): which viewer the Resolve
/// keys act on, the film of the list open in the source viewer, its in and out points written into
/// the show file (with undo), and what the program's state means for it (light decoding while a film
/// plays to the audience, its sound off when one starts, the keys back on the program before a timed
/// start).
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:player_core/player_core.dart';

import '../editor/edit_commands.dart';
import '../playback/playback_controller.dart';
import '../schedule/schedule_controller.dart';
import 'source_surface.dart';

/// How long before a timed start the keys go back to the program and stay there (Space must be GO).
const sourceKeysBlockedBefore = Duration(seconds: 60);

class SourceController extends ChangeNotifier {
  SourceController({
    required this.engine,
    required this.playback,
    this.editor,
    this.surface,
    ScheduleController? schedule,
    this.onWantPanel,
    this.log,
  }) {
    _engineSub = engine.states.listen((_) => _onEngine());
    playback.addListener(_onPlayback);
    this.schedule = schedule;
    _onPlayback();
  }

  /// A source viewer that is never opened (tests without one, --smoke).
  factory SourceController.none(PlaybackController playback) => SourceController(engine: _NoEngine(), playback: playback);

  final SourceViewerEngine engine;
  final PlaybackController playback;
  final EditCommands? editor;
  final SourceSurfaceHost? surface;

  /// The timed starts (the keys go back to the program before one).
  ScheduleController? get schedule => _schedule;
  ScheduleController? _schedule;
  set schedule(ScheduleController? s) {
    _schedule?.removeListener(_onSchedule);
    _schedule = s?..addListener(_onSchedule);
  }

  /// The Source panel must show (opened while hidden or collapsed).
  final void Function()? onWantPanel;

  /// The show log: what the source viewer did (type, data).
  final void Function(String type, Map<String, Object?> data)? log;

  late final StreamSubscription<SourceState> _engineSub;
  ViewerFocus _focus = ViewerFocus.program;
  Msg? _message;

  /// Ctrl+Z: in and out points ([MarkChange]) and, P11c, splits, joins and added intermissions
  /// ([EditUndo]), newest last.
  final _undo = <Object>[];
  bool _wasPlaying = false;

  /// What the Narrator hears next (the panel announces it), or null.
  String? pendingAnnouncement;

  SourceState get state => engine.state;
  bool get isOpen => engine.state.open;

  /// The keys act on the source viewer.
  ViewerFocus get focus => isOpen && !keysBlocked ? _focus : ViewerFocus.program;
  bool get sourceFocused => focus == ViewerFocus.source;

  /// The last refusal or notice of the source viewer (shown in its panel), or the engine's note.
  Msg? get message => _message ?? engine.state.note;

  /// A timed start comes within a minute, or waits for GO: the keys stay on the program.
  bool get keysBlocked {
    final next = schedule?.view.next;
    if (next == null) return false;
    if (next.status == StartStatus.due) return true;
    return next.status == StartStatus.armed && next.remaining <= sourceKeysBlockedBefore;
  }

  /// Ctrl+Z can undo something.
  bool get canUndo => _undo.isNotEmpty;

  void _onEngine() => notifyListeners();

  /// 0.56.3 (F09): the film on the projector seen last (its item's id), to give the keys back when another is loaded.
  String? _loadedSeen;

  void _onPlayback() {
    final st = playback.state;
    engine.setLight(st.locked);
    // 0.56.3 (F09, our card of 2026-11-18): a film cued or loaded on the projector takes the keys back to the
    // program (Space must play the hall's film, not the laptop's preview); a click on the source viewer or Q gives them
    // back to it
    final loaded = st.output == Output.film ? st.item?.id : null;
    if (loaded != null && loaded != _loadedSeen) {
      programKeys(const Msg('source.keys_film',
          'A film is on the projector: the keys went back to the program (Q or a click on the source viewer gives them to it).'));
    }
    _loadedSeen = loaded;
    // A film starts to the audience: the source's laptop sound goes off (the booth is often in the hall).
    if (st.filmPlaying && !_wasPlaying && engine.state.soundOn) {
      unawaited(engine.setSound(false));
      _message = const Msg('source.muted_for_film', 'A film started on the projector: the source viewer\'s sound is off (Shift+M turns it on again).');
      notifyListeners();
    }
    _wasPlaying = st.filmPlaying;
    // The item open in the viewer: its in and out points as the show file has them now; closed when removed.
    final id = engine.state.itemId;
    if (id == null) return;
    final item = st.show.items.where((i) => i.id == id).firstOrNull;
    if (item == null) {
      unawaited(close());
      return;
    }
    engine.setMarks(item.inS, item.outS);
  }

  void _onSchedule() {
    if (_focus == ViewerFocus.source && keysBlocked) {
      pendingAnnouncement = 'program';
      notifyListeners();
    }
  }

  void say(Msg? m) {
    _message = m;
    notifyListeners();
  }

  /// The tab the Preview panel shows when it is too narrow for both viewers side by side: the one
  /// with the keys, or the one the operator clicked.
  ViewerFocus get tab => _tab;
  ViewerFocus _tab = ViewerFocus.program;

  void setTab(ViewerFocus f) {
    _tab = f;
    if (f == ViewerFocus.program || isOpen) setFocus(f);
    notifyListeners();
  }

  /// The keys to [f] (Q). The source only with a film open, never just before a timed start.
  Msg? setFocus(ViewerFocus f) {
    if (f == ViewerFocus.source) {
      if (!isOpen) return const Msg('source.not_open', 'No film is open in the source viewer: T opens the selected one.');
      if (keysBlocked) {
        return const Msg('source.blocked', 'A timed start comes within a minute: the keys stay on the projector (Space = GO).');
      }
    }
    _tab = f;
    if (f == _focus) return null;
    _focus = f;
    pendingAnnouncement = f.name;
    notifyListeners();
    return null;
  }

  Msg? toggleFocus() => setFocus(focus == ViewerFocus.source ? ViewerFocus.program : ViewerFocus.source);

  /// 0.56.3 (F09): the keys back to the program by themselves (a film loaded on the projector, the Show layout chosen),
  /// said with [why] in the source viewer's line and to the screen reader; nothing when the program has them.
  void programKeys(Msg why) {
    if (_focus != ViewerFocus.source) return;
    _focus = ViewerFocus.program;
    _tab = ViewerFocus.program;
    _message = why;
    pendingAnnouncement = 'program';
    log?.call('keys_program', {'why': why.code});
    notifyListeners();
  }

  /// Opens playlist item [index] (T, double click, Enter on the source viewer) and gives it the keys.
  Future<void> openItem(int index) async {
    final show = playback.state.show;
    if (index < 0 || index >= show.items.length) return;
    final item = show.items[index];
    // P11c: an intermission has no film.
    if (item.isIntermission) return say(const Msg('source.intermission', 'An intermission has no film to open.'));
    _split = null;
    _message = null;
    log?.call('source_open', {'id': item.id, 'film': item.film});
    onWantPanel?.call();
    _tab = ViewerFocus.source;
    if (!keysBlocked) _focus = ViewerFocus.source;
    pendingAnnouncement = 'open';
    notifyListeners();
    await engine.open(show.resolve(item.film), itemId: item.id, title: item.displayTitle, inS: item.inS, outS: item.outS);
  }

  /// 0.49.0 (P15, item 15): Listen per version (the film's sound dialog): item [index] in the viewer (opened when another
  /// one is), its audio track [aid] (mpv's, from 1) on the laptop output, never Inclusia's card; it plays from where it is.
  Future<void> listen(int index, int aid) async {
    final show = playback.state.show;
    if (index < 0 || index >= show.items.length || show.items[index].isIntermission) return;
    final item = show.items[index];
    log?.call('source_listen', {'id': item.id, 'aid': aid});
    if (engine.state.itemId != item.id) await openItem(index);
    await engine.listenTo(aid);
    if (!engine.state.playing) await engine.setSpeed(1);
  }

  /// The item before or after the one open (Page Up / Page Down), the playlist's selection with it.
  Future<void> openNext(int delta) async {
    final show = playback.state.show;
    final id = engine.state.itemId;
    final at = id == null ? playback.state.selected : show.items.indexWhere((i) => i.id == id);
    var n = at + delta;
    // P11c: past the intermissions.
    while (n >= 0 && n < show.items.length && show.items[n].isIntermission) {
      n += delta;
    }
    if (n < 0 || n >= show.items.length) return;
    playback.commands.select(n);
    await openItem(n);
  }

  Future<void> close() async {
    _split = null;
    _focus = ViewerFocus.program;
    _tab = ViewerFocus.program;
    _message = null;
    pendingAnnouncement = 'closed';
    await engine.close();
    await surface?.place(SurfacePlace.hidden);
    notifyListeners();
  }

  // ---- transport --------------------------------------------------------------------------------------

  /// K is held (K+J, K+L: frames and slow).
  bool kHeld = false;

  Future<void> forward() => kHeld ? _kWith(1) : engine.setSpeed(shuttleAfter(engine.state.speed, forward: true));
  Future<void> reverse() => kHeld ? _kWith(-1) : engine.setSpeed(shuttleAfter(engine.state.speed, forward: false));
  Future<void> stop() => engine.setSpeed(0);

  /// Space: play forwards at 1x, or stop.
  Future<void> playStop() => engine.setSpeed(engine.state.playing ? 0 : 1);

  /// K held with L or J: a frame on the first press, slow while the key repeats.
  Future<void> _kWith(int dir) async {
    if (_kRepeat) {
      if (engine.state.speed != dir * slowSpeed) await engine.setSpeed(dir * slowSpeed);
      return;
    }
    await engine.step(dir);
  }

  bool _kRepeat = false;

  /// L or J is repeating while K is held (the key is held down).
  set keyRepeating(bool v) => _kRepeat = v;

  /// J or L let go while slow: stop.
  Future<void> slowReleased() async {
    if (engine.state.speed.abs() == slowSpeed) await engine.setSpeed(0);
  }

  Future<void> step(int frames) => engine.step(frames);
  Future<void> seekBy(double s) => engine.seekBy(s);
  Future<void> seekTo(double t, {bool fast = false}) => engine.seekTo(t, fast: fast);

  Future<void> toStart() => engine.seekTo(0);
  Future<void> toEnd() async {
    final d = engine.state.duration;
    if (d != null) await engine.seekTo(lastFrameAt(d, engine.state.frameRate));
  }

  Future<void> mark({required bool forward}) async {
    final s = engine.state;
    final m = markFrom(s.marks, s.position, forward: forward, rate: s.frameRate);
    if (m != null) await engine.seekTo(m);
  }

  Future<void> goToIn() async {
    final s = engine.state;
    if (s.inS == null) return say(const Msg('source.no_in', 'This film has no in point: it starts at its beginning.'));
    await engine.seekTo(s.inS!);
  }

  Future<void> goToOut() async {
    final s = engine.state;
    if (s.outS == null) return say(const Msg('source.no_out', 'This film has no out point: it plays to its end.'));
    // The out point's own last frame (the out point is where the next frame starts).
    await engine.seekTo(frameStartMs(frameAt(s.outS! - 0.5 / s.frameRate.fps, s.frameRate), s.frameRate));
  }

  Future<void> toggleSound() => engine.setSound(!engine.state.soundOn);

  /// 1, 2, 3: [seconds] before the out point (or the end), never before the in point.
  Future<void> jumpBeforeOut(double seconds) async {
    final s = engine.state;
    final end = s.outS ?? s.duration;
    if (end == null) return;
    await engine.seekTo(max(s.inS ?? 0, end - seconds));
  }

  // ---- in and out points into the show file -----------------------------------------------------------

  Future<void> setIn() {
    final s = engine.state;
    return _write(inS: inPointAt(s.position, s.frameRate), outS: s.outS, what: 'in');
  }

  Future<void> setOut() {
    final s = engine.state;
    return _write(inS: s.inS, outS: outPointAt(s.position, s.frameRate, duration: s.duration), what: 'out');
  }

  Future<void> clearIn() => _write(inS: null, outS: engine.state.outS, what: 'clear_in');
  Future<void> clearOut() => _write(inS: engine.state.inS, outS: null, what: 'clear_out');
  Future<void> clearBoth() => _write(inS: null, outS: null, what: 'clear_both');

  /// A mark dragged on the scrubber to [t] (frame-accurate), written when the drag ends.
  Future<void> dragMark({required bool isIn, required double t}) {
    final s = engine.state;
    return isIn
        ? _write(inS: inPointAt(t, s.frameRate), outS: s.outS, what: 'in')
        : _write(inS: s.inS, outS: outPointAt(t, s.frameRate, duration: s.duration), what: 'out');
  }

  Future<void> _write({required double? inS, required double? outS, required String what}) async {
    final s = engine.state;
    final id = s.itemId;
    if (id == null) return;
    final problem = marksProblem(inS, outS);
    if (problem != null) return say(problem);
    if (inS == s.inS && outS == s.outS) return;
    final ok = await writeMarks(id, s.title ?? id, before: (s.inS, s.outS), after: (inS, outS));
    if (ok) {
      pendingAnnouncement = what;
      notifyListeners();
    }
  }

  /// Writes [after] as item [id]'s in and out points (the show file, the engine), keeping [before] for
  /// Ctrl+Z. Used by both viewers. False when refused (the reason in [message]).
  Future<bool> writeMarks(String id, String title, {required (double?, double?) before, required (double?, double?) after}) async {
    final ed = editor;
    if (ed == null) {
      say(const Msg('source.no_editor', 'No show file is open: in and out points cannot be written.'));
      return false;
    }
    final changes = <String, Object?>{
      if (after.$1 != before.$1) 'in_s': after.$1 ?? deleteKey,
      if (after.$2 != before.$2) 'out_s': after.$2 ?? deleteKey,
    };
    if (changes.isEmpty) return true;
    try {
      await ed.apply(EditItem(id, changes));
    } on EngineRefused catch (e) {
      say(e.msg);
      return false;
    } on ShowFileException catch (e) {
      say(Msg('text', e.problems.join('; ')));
      return false;
    }
    _remember(MarkChange(itemId: id, title: title, inBefore: before.$1, outBefore: before.$2, inAfter: after.$1, outAfter: after.$2));
    _message = null;
    log?.call('source_marks', {'id': id, 'in_s': after.$1, 'out_s': after.$2});
    notifyListeners();
    return true;
  }

  /// Remembers a change the program's I or O made (the engine wrote it), for Ctrl+Z.
  void remember(MarkChange c) {
    _remember(c);
    notifyListeners();
  }

  /// P11c: remembers a split, a join or an added intermission ([r] as the editor wrote it), for Ctrl+Z.
  void rememberEdit(EditResult r, String title) {
    final u = r.undo;
    if (u == null) return;
    _remember(EditUndo(u, title));
    notifyListeners();
  }

  /// P11t: Play next moved item [id] from place [from]: Ctrl+Z moves it back.
  void rememberMove(String id, int from, String title) {
    _remember(EditUndo(MoveItem(id, from), title));
    notifyListeners();
  }

  void _remember(Object c, {bool keepRedo = false}) {
    _undo.add(c);
    if (_undo.length > 50) _undo.removeAt(0);
    // a new change ends what Ctrl+Shift+Z could put back (as Resolve)
    if (!keepRedo) _redo.clear();
  }

  /// 0.38.0 (P12e, Resolve's Ctrl+Shift+Z): what Ctrl+Z took back, newest last.
  final _redo = <Object>[];
  bool get canRedo => _redo.isNotEmpty;

  /// 0.50.0 (P16, item 23e): the name of the step Ctrl+Z takes back (the Edit menu, the Undo buttons' tooltips).
  String? get undoTitle => _undo.isEmpty ? null : _titleOf(_undo.last);

  /// 0.50.0 (P16, item 23e): the name of the step Ctrl+Y (or Ctrl+Shift+Z) makes again.
  String? get redoTitle => _redo.isEmpty ? null : _titleOf(_redo.last);

  static String _titleOf(Object c) => c is EditUndo ? c.title : (c as MarkChange).title;

  /// 0.50.0 (P16, item 23e): the newest step (a removal's note keeps it, to undo only that one).
  Object? get lastStep => _undo.isEmpty ? null : _undo.last;

  /// Ctrl+Z when [step] is still the newest step; else says that it is not (the Edit menu has the history).
  Future<void> undoIfLast(Object? step) async {
    if (step == null || _undo.isEmpty || !identical(_undo.last, step)) {
      return say(const Msg('source.undo_not_last', 'That change is no longer the last one: undo it from the Edit menu (Ctrl+Z).'));
    }
    await undo();
  }

  /// Ctrl+Shift+Z: the change Ctrl+Z took back, made again (it can be undone again).
  Future<void> redo() async {
    if (_redo.isEmpty) return say(const Msg('source.nothing_to_redo', 'Nothing to redo.'));
    final last = _redo.removeLast();
    if (last is EditUndo) {
      final ed = editor;
      if (ed == null) return say(const Msg('source.no_editor', 'No show file is open: in and out points cannot be written.'));
      final moved = last.edit is MoveItem ? (last.edit as MoveItem).id : null;
      final from = moved == null ? -1 : playback.state.show.items.indexWhere((i) => i.id == moved);
      final EditResult r;
      try {
        r = await ed.apply(last.edit);
      } on EngineRefused catch (e) {
        _redo.add(last);
        return say(e.msg);
      }
      final u = r.undo ?? (moved != null && from >= 0 ? MoveItem(moved, from) : null);
      if (u != null) _remember(EditUndo(u, last.title), keepRedo: true);
      log?.call('redo', {'title': last.title});
      say(Msg('source.redone', 'Redone: ${last.title}', {'title': last.title}));
      notifyListeners();
      return;
    }
    final c = last as MarkChange;
    final item = playback.state.show.items.where((i) => i.id == c.itemId).firstOrNull;
    if (item == null) return say(const Msg('source.undo_gone', 'That item is no longer in the playlist.'));
    final keep = [..._redo];
    final ok = await writeMarks(c.itemId, c.title, before: (item.inS, item.outS), after: (c.inAfter, c.outAfter));
    _redo
      ..clear()
      ..addAll(keep);
    if (ok) say(Msg('source.redone', 'Redone: ${c.title}', {'title': c.title}));
  }

  /// Ctrl+Z: the last in or out change (or split, join, added intermission) back as it was.
  Future<void> undo() async {
    if (_undo.isEmpty) return say(const Msg('source.nothing_to_undo', 'Nothing to undo.'));
    final last = _undo.removeLast();
    if (last is EditUndo) return _undoEdit(last);
    final c = last as MarkChange;
    final item = playback.state.show.items.where((i) => i.id == c.itemId).firstOrNull;
    if (item == null) return say(const Msg('source.undo_gone', 'That item is no longer in the playlist.'));
    final keep = [..._redo];
    final ok = await writeMarks(c.itemId, c.title, before: (item.inS, item.outS), after: (c.inBefore, c.outBefore));
    _redo
      ..clear()
      ..addAll(keep);
    // The undo itself is not undone by the next Ctrl+Z; Ctrl+Shift+Z makes the change again.
    if (ok) {
      _undo.removeLast();
      _redo.add(c);
      pendingAnnouncement = 'undo';
      say(Msg('source.undone', 'Undone: ${c.title}', {'title': c.title}));
    }
  }

  Future<void> _undoEdit(EditUndo u) async {
    final ed = editor;
    if (ed == null) return say(const Msg('source.no_editor', 'No show file is open: in and out points cannot be written.'));
    // a move has no stored inverse: where the item is now is where Ctrl+Shift+Z puts it back
    final moved = u.edit is MoveItem ? (u.edit as MoveItem).id : null;
    final from = moved == null ? -1 : playback.state.show.items.indexWhere((i) => i.id == moved);
    final EditResult r;
    try {
      r = await ed.apply(u.edit);
    } on EngineRefused catch (e) {
      _undo.add(u);
      return say(e.msg);
    } on ShowFileException catch (e) {
      _undo.add(u);
      return say(Msg('text', e.problems.join('; ')));
    }
    final e = u.edit;
    // 0.38.0 (P12e): Ctrl+Shift+Z makes it again
    if (r.undo != null) {
      _redo.add(EditUndo(r.undo!, u.title));
    } else if (moved != null && from >= 0) {
      _redo.add(EditUndo(MoveItem(moved, from), u.title));
    }
    log?.call('undo', {'what': e is RestoreItems ? e.what : e.kind, 'title': u.title});
    pendingAnnouncement = 'undo';
    say(Msg('source.undone', 'Undone: ${u.title}', {'title': u.title}));
  }

  // ---- SPLIT HERE (P11c) ------------------------------------------------------------------------------

  /// The split being prepared (Ctrl+B): the cut, SMART CUT's candidates, the one chosen; null = none.
  SplitDraft? get split => _split;

  /// 0.42.2 (P12k): the Preview was maximised for SPLIT HERE's strip (source_panel.dart gives it back when the split
  /// ends).
  bool splitMaximised = false;
  SplitDraft? _split;

  /// Looks around a cut for SMART CUT (the app's short mpv); null = no look (tests, --smoke).
  Future<CutAnalysis> Function(String film, double cutS, {required FrameRate rate, int aid, double? duration})? findCuts;

  /// Ctrl+B: the film in the source viewer stops; the frame on screen is the last of part 1; SMART
  /// CUT looks a few seconds either side. Refused on an intermission, too near either end, and on
  /// the film that plays to the audience.
  Future<void> startSplit() async {
    final s = engine.state;
    final id = s.itemId;
    final item = id == null ? null : playback.state.show.items.where((i) => i.id == id).firstOrNull;
    if (!s.open || item == null) return say(const Msg('source.not_open', 'No film is open in the source viewer: T opens the selected one.'));
    final st = playback.state;
    if (st.item?.id == id && (st.filmPlaying || st.armed)) {
      return say(Msg('engine.edit_split_playing',
          '${item.displayTitle} is on the projector: it cannot be split now. For a break now: INTERMISSION NOW (Ctrl+I); or split it once it is stopped.',
          {'title': item.displayTitle, 'armed': st.armed}));
    }
    if (s.playing) await engine.setSpeed(0);
    final cut = outPointAt(engine.state.position, s.frameRate, duration: s.duration);
    final problem = splitProblem(item, cut, duration: s.duration);
    if (problem != null) return say(problem);
    _message = null;
    final draft = SplitDraft(itemId: item.id, title: item.displayTitle, exactCut: cut, looking: findCuts != null);
    _split = draft;
    pendingAnnouncement = 'split';
    log?.call('split_start', {'id': item.id, 'cut_s': cut});
    notifyListeners();
    final f = findCuts;
    if (f == null) return;
    final film = playback.state.show.resolve(item.film);
    final a = await f(film, cut, rate: s.frameRate, aid: item.aid, duration: s.duration);
    if (!identical(_split, draft)) return;
    draft
      ..analysis = a
      ..looking = false;
    log?.call('smart_cut', {
      'id': item.id,
      'cut_s': cut,
      'ms': a.took.inMilliseconds,
      'error': ?a.error,
      'found': [for (final c in a.candidates) {'kind': c.kind.name, 'cut_s': c.cutS, 'db': c.levelDb, 'score': c.score}],
    });
    pendingAnnouncement = 'smart_cut';
    notifyListeners();
  }

  /// Choose SMART CUT's candidate [i] (-1: the exact frame); the viewer shows the last frame of part 1.
  Future<void> chooseCut(int i) async {
    final d = _split;
    if (d == null) return;
    final c = d.analysis?.candidates;
    if (i >= 0 && (c == null || i >= c.length)) return;
    d.choice = i;
    notifyListeners();
    final cut = i < 0 ? d.exactCut : c![i].cutS;
    final r = engine.state.frameRate;
    await engine.seekTo(frameStartMs(frameAt(cut - 0.5 / r.fps, r), r));
  }

  /// 0.39.0 (P12f): the cut at a place the film itself suggests (a chapter's start, a DCP reel boundary): the frame
  /// on screen moves to the last frame before it.
  Future<void> cutAtPlace(double t) async {
    final d = _split;
    if (d == null) return;
    d.choice = -1;
    notifyListeners();
    final r = engine.state.frameRate;
    await engine.seekTo(frameStartMs(frameAt(t - 0.5 / r.fps, r), r));
  }

  /// Where the split cuts now: the chosen candidate, or the frame on screen.
  double? get splitCut {
    final d = _split;
    if (d == null) return null;
    final c = d.analysis?.candidates;
    if (d.choice >= 0 && c != null && d.choice < c.length) return c[d.choice].cutS;
    final s = engine.state;
    return outPointAt(s.position, s.frameRate, duration: s.duration);
  }

  void cancelSplit() {
    if (_split == null) return;
    _split = null;
    pendingAnnouncement = 'split_cancelled';
    notifyListeners();
  }

  /// The split was written ([r]): Ctrl+Z can undo it.
  void splitDone(EditResult r, String title) {
    _split = null;
    rememberEdit(r, title);
    pendingAnnouncement = 'split_done';
    notifyListeners();
  }

  // ---- the picture ------------------------------------------------------------------------------------

  void placeSurface(SurfacePlace p) => unawaited(surface?.place(p));

  @override
  void dispose() {
    unawaited(_engineSub.cancel());
    playback.removeListener(_onPlayback);
    _schedule?.removeListener(_onSchedule);
    super.dispose();
  }
}

/// A split, join or added intermission to undo (P11c).
class EditUndo {
  const EditUndo(this.edit, this.title);

  /// The edit that undoes it: items put back (P11c), or (P11t, Play next) an item moved back.
  final ShowEdit edit;
  final String title;
}

/// SPLIT HERE being prepared (P11c).
class SplitDraft {
  SplitDraft({required this.itemId, required this.title, required this.exactCut, this.looking = false});

  final String itemId;
  final String title;

  /// The cut at the frame on screen when Ctrl+B was pressed.
  final double exactCut;

  /// SMART CUT is looking.
  bool looking;
  CutAnalysis? analysis;

  /// The candidate chosen; -1 = the frame on screen.
  int choice = -1;
}

/// No source viewer (tests without one): nothing opens.
class _NoEngine implements SourceViewerEngine {
  @override
  SourceState get state => const SourceState();
  @override
  Stream<SourceState> get states => const Stream.empty();
  @override
  Future<void> open(String path, {required String itemId, required String title, double? inS, double? outS}) async {}
  @override
  void setMarks(double? inS, double? outS) {}
  @override
  void setLight(bool light) {}
  @override
  Future<void> setSpeed(double speed) async {}
  @override
  Future<void> step(int frames) async {}
  @override
  Future<void> seekBy(double seconds) async {}
  @override
  Future<void> seekTo(double seconds, {bool fast = false}) async {}
  @override
  Future<void> setSound(bool on) async {}
  @override
  Future<void> listenTo(int aid) async {}
  @override
  Future<void> close() async {}
  @override
  Future<void> shutdown() async {}
}
