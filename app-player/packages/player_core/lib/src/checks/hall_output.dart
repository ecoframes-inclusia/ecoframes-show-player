// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.43.0 (P12l, the decision 161 of 2026-10-17: "yes only with the system sound card, e.g. stereo from
/// the laptop's mini jack or another external sound device; without Inclusia's USB card use any other sound
/// device; if Inclusia is connected, switch to Inclusia"; the design notes of the player "Version 0.43.0 (P12l)").
///
/// Where a show's sound goes now: [chooseSoundOutput] turns the show file's `audio` into the output the engine
/// and mpv use. `auto` takes Inclusia's card when it is connected (by its USB ID, any channel count, as
/// [hubCardOf]), else the hall output; `hall` always takes the hall output. The hall output is
/// `audio.hall_output` (by its Windows name) when it is connected, else Windows' default output, never
/// Inclusia's card. The app asks again at start, when the show opens and between films; [soundSwitchAllowed]
/// says when a new answer may be applied.
library;

import '../engine/player_state.dart';
import '../msg.dart';
import '../show/show.dart';
import 'hub_card.dart';
import 'probes.dart';
import '../source/source_engine.dart' show laptopOutputChoices;

/// The hall device for `audio.hall_output` [preferred]: that output when it is connected, else Windows' default
/// output, else the first one (speakers before others, headphones last); never Inclusia's card. Null = none.
({AudioEndpoint? endpoint, String how}) hallDevice(List<AudioEndpoint> endpoints, {String? preferred}) {
  final ok = laptopOutputChoices(endpoints);
  if (ok.isEmpty) return (endpoint: null, how: 'none');
  if (preferred != null) {
    final p = ok.where((e) => e.name == preferred).firstOrNull;
    if (p != null) return (endpoint: p, how: 'chosen');
  }
  final def = ok.where((e) => e.isDefault).firstOrNull;
  if (def != null) return (endpoint: def, how: preferred != null ? 'chosen_missing' : 'default');
  int rank(String n) {
    final l = n.toLowerCase();
    if (l.contains('speaker') || l.contains('ηχεί')) return 0;
    if (l.contains('headphone') || l.contains('headset') || l.contains('ακουστικ')) return 2;
    return 1;
  }

  final sorted = [...ok]..sort((a, b) => rank(a.name).compareTo(rank(b.name)));
  return (endpoint: sorted.first, how: preferred != null ? 'chosen_missing' : 'first');
}

/// The hall layout's channels for what Windows mixes for the device: 8 (7.1), 6 (5.1), else 2 (stereo).
int hallLayoutChannels(int? mixChannels) => switch (mixChannels) {
      final n? when n >= 8 => 8,
      final n? when n >= 6 => 6,
      _ => 2,
    };

/// Inclusia's card for an automatic choice: the show's channel count first (as `hub`), else the one card of
/// another count that is connected (we: "any channel count"); null when none, or when it is not clear
/// which (two cards).
({AudioEndpoint endpoint, HubCard card})? _anyHubCard(List<AudioEndpoint> endpoints, int channels) {
  final h = findHubCard(endpoints, channels);
  if (h.endpoint != null) return (endpoint: h.endpoint!, card: h.card!);
  final cards = [
    for (final e in endpoints)
      if (e.active)
        if (hubCardOf(e) case final c? when !c.card.wide) (endpoint: e, card: c.card),
  ];
  return cards.length == 1 ? cards.single : null;
}

/// Something on USB that looks like Inclusia's card but is not one the player can take by itself (two cards, an
/// unknown model): an automatic choice then stays with Inclusia (as `hub`: the checks say why), never the hall.
bool _hubLike(List<AudioEndpoint> endpoints) => endpoints.any((e) =>
    e.active && (hubCardOf(e) != null || (e.usbId?.toUpperCase().startsWith(hubVendorId) ?? false) || looksLikeHubCardName(e.name)));

/// The output the show plays to now (see the library comment). [audio] is the show file's (or an earlier choice:
/// its [AudioConfig.fileOutput] counts). `hub`, `laptop` and `null` are returned as they are (the app finds their
/// device as before).
AudioConfig chooseSoundOutput(AudioConfig audio, List<AudioEndpoint> endpoints) {
  final file = audio.fileOutput;
  // (an earlier choice is undone first: the show file's channels and no device)
  final base = audio.from == null
      ? audio
      : AudioConfig(output: file, channels: audio.fileChannels ?? audio.channels, extra: audio.extra);
  if (file != AudioOutput.auto && file != AudioOutput.hall) return base;
  if (file == AudioOutput.auto) {
    final c = _anyHubCard(endpoints, base.channels);
    if (c != null) {
      return base.chosen(output: AudioOutput.hub, device: c.endpoint.id, channels: c.card.channels, deviceName: c.card.name);
    }
    if (_hubLike(endpoints)) return base.chosen(output: AudioOutput.hub, deviceName: null);
  }
  final h = hallDevice(endpoints, preferred: base.hallOutput);
  return base.chosen(
      output: AudioOutput.hall,
      device: h.endpoint?.id,
      deviceName: h.endpoint?.name,
      hallChannels: hallLayoutChannels(h.endpoint?.mixChannels),
      hallHow: h.how);
}

/// Two choices send the sound to the same place in the same way (a new one is applied only when this is false).
bool sameSoundOutput(AudioConfig a, AudioConfig b) =>
    a.output == b.output &&
    (a.device ?? '').toLowerCase() == (b.device ?? '').toLowerCase() &&
    a.channels == b.channels &&
    a.hallChannels == b.hallChannels;

/// A new choice may be applied now (mpv restarts on the new output): no film loaded (also none held at its end or
/// armed for a timed start), no intermission, music, announcement or test: only black or the holding picture.
bool soundSwitchAllowed(PlayerState s) =>
    (s.output == Output.black || s.output == Output.holding) && s.intermission == null && s.music == null && s.announcement == null && s.test == null;

/// The note while a new choice waits for the film to end ([PlayerState.soundNote]).
Msg soundPendingNote(AudioConfig next) => next.output == AudioOutput.hub
    ? Msg('sound.note.pending_hub', '${next.deviceName ?? 'Inclusia'} is connected: the sound goes to it from the next film',
        {'name': next.deviceName ?? 'Inclusia'})
    : Msg('sound.note.pending_hall', "Inclusia's card is not connected: the next film plays to ${next.deviceName ?? 'no sound device'}",
        {'name': next.deviceName});

/// The alarm when Inclusia's card disappears in a film of an automatic show ([at] the film's timecode).
Msg soundHubLostMsg(String at, AudioConfig hall) => Msg(
    'sound.hub_lost',
    "Inclusia's USB card disappeared during the film at $at: the sound moved to ${hall.deviceName ?? 'no sound device'}; "
        'the phones and Auracast get nothing',
    {'at': at, 'name': hall.deviceName});

/// The note for the rest of that film.
Msg soundMovedNote(String at) => Msg('sound.note.moved', "Inclusia's card was lost at $at: this film plays to the hall output", {'at': at});
