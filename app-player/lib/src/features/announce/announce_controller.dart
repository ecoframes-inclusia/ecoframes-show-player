// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Announcements panel's controller (0.21.0, P11j; the design notes of the player "Version 0.21.0 (P11j)"):
/// what the panel asks for (a line or a sequence, Stop, the kit speaker's choice) through
/// [AnnounceCommands] (AppServices; the tests fake it), and why a request was refused. What plays is
/// the engine's ([PlayerState.announcement]).
library;

import 'package:flutter/foundation.dart';
import 'package:player_core/player_core.dart';

/// What the panel needs from the app.
abstract interface class AnnounceCommands {
  /// The shipped clips (their words in both languages; which languages have clips).
  VoiceLibrary get voice;

  /// Why an announcement cannot play now (a film is loaded, a pattern, BLACKOUT with the sound
  /// stopped, mpv not running), or null.
  Msg? announceRefusal();

  /// [lines] on every broadcast in its own language; [id] names it (a line's id, "seq:welcome").
  Future<void> announce(String id, List<String> lines);

  /// The announcement stops.
  Future<void> stopAnnouncement();

  /// What the kit's speaker hears (the laptop's setting) and its change.
  HallVoice get hall;
  Future<void> setHall(HallVoice h);

  /// The channels the kit's speaker plays now (empty: none known) and the card's channels.
  Set<int> get hallChannels;
  List<ChannelName> channels();

  /// The show's sound goes to the hub's card (false: a rehearsal run or `audio.output` none: silent).
  bool get soundToCard;

  /// The show file's automatic announcements.
  AnnouncementsConfig get auto;
}

class AnnouncementsController extends ChangeNotifier {
  AnnouncementsController({this.commands});

  /// No commands (most widget tests): every button refused.
  AnnouncementsController.none() : commands = null;

  final AnnounceCommands? commands;

  bool _busy = false;
  Msg? _notice;
  bool _disposed = false;

  /// A request is on its way (the WAV being made, mpv loading it).
  bool get busy => _busy;

  /// Why the last request was refused or failed, until the next one.
  Msg? get notice => _notice;

  VoiceLibrary get voice => commands?.voice ?? VoiceLibrary.empty();
  HallVoice get hall => commands?.hall ?? HallVoice.defaultChoice;
  Set<int> get hallChannels => commands?.hallChannels ?? const {};
  List<ChannelName> get channels => commands?.channels() ?? channelNames(4, null);
  bool get soundToCard => commands?.soundToCard ?? false;
  AnnouncementsConfig get auto => commands?.auto ?? const AnnouncementsConfig();

  Msg? refusal() => commands == null ? const Msg('voice.none', 'Not available here.') : commands!.announceRefusal();

  /// The lines of [g] the panel lists, in the recordings' order.
  List<VoiceLineDef> linesOf(VoiceGroup g) => [for (final d in voiceLineDefs) if (d.group == g) d];

  Future<void> play(String id, List<String> lines) => _run(() => commands!.announce(id, lines), refuse: true);
  Future<void> stop() => _run(() => commands!.stopAnnouncement());

  Future<void> setHall(HallVoice h) async {
    await commands?.setHall(h);
    _changed();
  }

  Future<void> _run(Future<void> Function() f, {bool refuse = false}) async {
    if (_busy) return;
    final no = refuse ? refusal() : null;
    if (commands == null || no != null) {
      _notice = no ?? const Msg('voice.none', 'Not available here.');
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
    } on AnnouncementException catch (e) {
      _notice = e.msg;
    } catch (e) {
      _notice = Msg('text', '$e');
    } finally {
      _busy = false;
      _changed();
    }
  }

  /// Something the panel shows changed elsewhere (the kit's speaker, the show's switches).
  void changed() => _changed();

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
