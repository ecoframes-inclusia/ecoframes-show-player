// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:player_core/player_core.dart';

/// What the screen asks the app to do. AppServices does it with the engine; widget tests use a
/// recording fake.
abstract class PlayerCommands {
  /// Runs [a] (after any confirmation). Throws [EngineRefused] with the reason when refused.
  Future<void> perform(PlayerAction a);

  /// Cues playlist item [index] (after any confirmation).
  Future<void> cue(int index);

  /// 0.28.0 (P11t): PLAY NOW on playlist item [index] (after the show mode's second press or question).
  Future<void> playNow(int index);

  /// Writes a line of the screen's own to the show log (P11t: PLAY NOW asked, waiting for its second
  /// press).
  void note(String type, Map<String, Object?> data);

  void select(int index);

  /// [a] would interrupt a running film, so the screen asks first.
  bool needsConfirmation(PlayerAction a);

  void clearAlarms();

  /// P11b: a Resolve key on the program (frames, seconds, the start and the end, go to the in or out
  /// point, clear both points). The core's rule (programSeekRefusal with [c]) is checked again here.
  /// Throws [EngineRefused] with the reason.
  Future<void> program(ViewerAction a, ProgramContext c);

  /// P11b: the program's scrubber to film time [t], under the same rule.
  Future<void> programSeek(double t, ProgramContext c);

  /// P11b: the projector's window full screen ([on]) or a window (Shift+F11).
  Future<void> setProjectorFullScreen(bool on);

  /// 0.45.1 (P12o): the projector's window back from the taskbar (minimized), as it was.
  Future<void> restoreProjectorWindow();

  /// P11c: INTERMISSION NOW on the film that plays (the screen asked first): [lengthS] seconds,
  /// ending with GO or by itself. Throws [EngineRefused] with the reason.
  Future<void> intermissionNow({required int lengthS, required IntermissionEnd end});

  /// P11c: the running intermission ends [delta] later (or earlier).
  Future<void> moveIntermissionEnd(Duration delta);

  /// P11c: how the running intermission ends.
  Future<void> setIntermissionEnd(IntermissionEnd end);
}

/// The playback's state for the widgets: the core's snapshots, plus the last refusal.
class PlaybackController extends ChangeNotifier {
  PlaybackController(this.commands, PlayerState initial, Stream<PlayerState> states) : _state = initial {
    _sub = states.listen((s) {
      _state = s;
      // P11e: a focus outside the multi-selection (a click, Up, Down, an edit) ends it.
      _multi = _multi.pruned(s.show.items, s.selected);
      notifyListeners();
    });
  }

  final PlayerCommands commands;

  /// This run is a rehearsal (`--rehearsal`: a window, no sound): the program's frame and seek keys
  /// work in any layout (P11b).
  bool rehearsalRun = false;

  /// 0.45.2 (P12p): the keys pressed in the projector's own window ([ShowEngine.projectorKeys]); null = none (tests).
  Stream<ProjectorKey>? projectorKeys;
  late final StreamSubscription<PlayerState> _sub;
  PlayerState _state;
  String? _message;
  ResumePoint? _resumeOffer;

  PlayerState get state => _state;

  // ---- the multi-selection (P11e) ---------------------------------------------------------------------

  /// The playlist's other selected items (the engine keeps its one: the focus).
  PlaylistSelection get selection => _multi;
  PlaylistSelection _multi = PlaylistSelection.single;

  /// More than one item is selected.
  bool get multiSelected => _multi.multi;

  /// The selected items' ids in playlist order (the focus' alone without a multi-selection).
  List<String> get selectedIds => _multi.orderedIds(_state.show.items, _state.selected);

  void _setMulti(PlaylistSelection m) {
    if (m == _multi) return;
    _multi = m;
    notifyListeners();
  }

  /// A plain click, Up, Down: [index] alone.
  void selectOnly(int index) {
    _setMulti(PlaylistSelection.single);
    commands.select(index);
  }

  /// Shift+click, Shift+Up, Shift+Down: the range from the anchor to [index] (the focus moves there).
  void selectRange(int index) {
    final items = _state.show.items;
    if (items.isEmpty) return;
    final to = index.clamp(0, items.length - 1);
    _setMulti(_multi.range(items, _state.selected, to));
    commands.select(to);
  }

  /// Ctrl+click: [index] added to the selection, or taken out.
  void selectToggle(int index) {
    final items = _state.show.items;
    if (index < 0 || index >= items.length) return;
    final m = _multi.toggle(items, _state.selected, index);
    _setMulti(m);
    commands.select(m.focusAfter(items, index));
  }

  /// Ctrl+A: every item.
  void selectEvery() => _setMulti(_multi.all(_state.show.items, _state.selected));

  /// Esc: the multi-selection ends (the focus stays selected).
  bool clearMulti() {
    if (!_multi.multi) return false;
    _setMulti(PlaylistSelection.single);
    return true;
  }

  /// The last refusal or error (shown under the transport until the next action).
  String? get message => _message;

  set message(String? m) {
    _message = m;
    notifyListeners();
  }

  /// After a restart or a lost mpv: the film that was running, offered for resuming (R) until the
  /// operator answers (R or Esc) or starts a film.
  ResumePoint? get resumeOffer => _resumeOffer;

  set resumeOffer(ResumePoint? p) {
    _resumeOffer = p;
    notifyListeners();
  }

  /// 0.57.0 (E): the open show file changed on the disk since the player read or wrote it (another tool wrote it): the
  /// attention strip says so with Reload ([EditCommands.reloadShow]); the player never writes over it.
  bool get showFileChanged => _showFileChanged;
  bool _showFileChanged = false;

  set showFileChanged(bool v) {
    if (v == _showFileChanged) return;
    _showFileChanged = v;
    notifyListeners();
  }

  /// The cue prompts on the screen until the operator acknowledges them (D), oldest first (P4).
  List<PromptView> get prompts => _prompts;
  List<PromptView> _prompts = const [];

  set prompts(List<PromptView> p) {
    _prompts = p;
    notifyListeners();
  }

  /// A timed start's pre-roll: what is wrong with the projector (off, cooling, muted, an error, no
  /// answer), shown as banners until it is right or the start goes (P6, PJLink).
  /// 0.49.0 (P15): this film's sound stalls (the laptop's mpv clock lost time), for the Technician's line.
  List<SoundStall> get soundStalls => _soundStalls;
  List<SoundStall> _soundStalls = const [];
  set soundStalls(List<SoundStall> v) {
    _soundStalls = v;
    notifyListeners();
  }

  List<Msg> get projectorBanners => _projectorBanners;
  List<Msg> _projectorBanners = const [];

  set projectorBanners(List<Msg> b) {
    if (b.length == _projectorBanners.length && [for (var i = 0; i < b.length; i++) b[i] == _projectorBanners[i]].every((x) => x)) {
      return;
    }
    _projectorBanners = b;
    notifyListeners();
  }

  @override
  void dispose() {
    unawaited(_sub.cancel());
    super.dispose();
  }
}
