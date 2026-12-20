// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Setup patterns panel's controller (0.18.0, P11g; the design notes of the player "Version 0.18.0 (P11g)"):
/// what the panel asks for (a pattern, a sound check, the sync test, take it down) through
/// [TestCommands] (AppServices; the tests fake it), the projector's mode, and why a request was
/// refused. What is on the projector is the engine's ([PlayerState.test]).
library;

import 'package:flutter/foundation.dart';
import 'package:player_core/player_core.dart';

import '../../workspace/layout.dart';
import '../../workspace/workspace.dart';

/// What the panel needs from the app.
abstract interface class TestCommands {
  /// Why a pattern or a sound cannot go on the projector now (a film is loaded, an intermission, show
  /// mode, the Show layout, mpv not running), or null.
  Msg? testRefusal();

  /// The laptop's output to the projector, read now.
  Future<ProjectorMode> projectorMode();

  /// [id] on the projector (a sound that plays goes on under it).
  Future<void> showPattern(PatternId id);

  /// [c] through the hub's card (the pattern on the projector stays as its picture).
  Future<void> playSound(SoundChoice c);

  /// The sound stops; a pattern stays.
  Future<void> stopSound();

  /// The sync test: a flash and a beep every 2 s.
  Future<void> syncTest();

  /// Everything taken down: the projector back to what it showed before.
  Future<void> takeDown();

  /// The show card's channels, named by the kit's broadcasts.
  List<ChannelName> channels();

  /// The show's sound goes to the hub's card (false: a rehearsal run or `audio.output` none: silent).
  bool get soundToCard;

  /// 0.21.0: the languages the recorded voice has (the sound check's note).
  Set<VoiceLang> get voiceLanguages;
}

class PatternsController extends ChangeNotifier {
  PatternsController({this.commands});

  /// No panel commands (most widget tests): every button refused.
  PatternsController.none() : commands = null;

  final TestCommands? commands;

  ProjectorMode? _mode;
  bool _busy = false;
  Msg? _notice;
  bool _disposed = false;

  /// The projector's mode as last read (null: not read yet).
  ProjectorMode? get mode => _mode;

  /// A pattern or a sound is being made or loaded.
  bool get busy => _busy;

  /// Why the last request was refused or failed, until the next one.
  Msg? get notice => _notice;

  /// Why nothing can go on the projector now, or null.
  Msg? refusal() => commands == null ? const Msg('test.none', 'Not available here.') : commands!.testRefusal();

  List<ChannelName> get channels => commands?.channels() ?? channelNames(4, null);

  bool get soundToCard => commands?.soundToCard ?? false;

  Set<VoiceLang> get voiceLanguages => commands?.voiceLanguages ?? const {};

  /// Reads the projector's mode again (the panel opens, the operator asks).
  Future<void> readMode() async {
    final c = commands;
    if (c == null) return;
    try {
      _mode = await c.projectorMode();
    } catch (_) {
      _mode = const ProjectorMode.unknown();
    }
    _changed();
  }

  Future<void> showPattern(PatternId id) => _run(() => commands!.showPattern(id), refuse: true);
  Future<void> playSound(SoundChoice c) => _run(() => commands!.playSound(c), refuse: true);
  Future<void> syncTest() => _run(() => commands!.syncTest(), refuse: true);
  Future<void> stopSound() => _run(() => commands!.stopSound());
  Future<void> takeDown() => _run(() => commands!.takeDown());

  Future<void> _run(Future<void> Function() f, {bool refuse = false}) async {
    if (_busy) return;
    final no = refusal();
    if (commands == null || (refuse && no != null)) {
      _notice = no;
      _changed();
      return;
    }
    _busy = true;
    _notice = null;
    _changed();
    try {
      await f();
      _mode = await commands!.projectorMode().catchError((_) => _mode ?? const ProjectorMode.unknown());
    } on EngineRefused catch (e) {
      _notice = e.msg;
    } on PatternException catch (e) {
      _notice = e.msg;
    } on SoundCheckException catch (e) {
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
    super.dispose();
  }
}

/// The app's own rules on top of the engine's ([engine]: the film and intermission rule, or mpv not
/// running): never in show mode (Settings: always on) and never in the Show layout (the screening's).
Msg? appTestRefusal(Msg? engine, WorkspaceState ws) {
  if (engine != null) return engine;
  if (ws.showMode) {
    return const Msg('test.show_mode', 'Show mode is always on (Settings): patterns and the sound check never go into a show.');
  }
  if (ws.active == NamedLayout.show) {
    return const Msg('test.show_layout',
        'The Show layout is for the screening: patterns and the sound check are for the Setup (Alt+3) and Rehearsal (Alt+2) layouts.');
  }
  return null;
}
