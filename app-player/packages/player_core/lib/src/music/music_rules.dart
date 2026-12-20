// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// When the music may play (P11h, the design notes of the player "Version 0.19.0 (P11h)"): never while a film
/// plays on the projector. In the hall: before the programme (black or the holding picture) and in the
/// intermission, never while a film is loaded (playing, paused, armed for its timed start or held on
/// its last frame) or a pattern or the sound check is on the projector. On the laptop: not while a
/// film plays or waits armed. Either fades out by itself when a film starts or a timed start arms.
library;

import '../engine/player_state.dart';
import '../msg.dart';
import 'music_session.dart';

/// Why the music cannot start on [t] in [s], or null.
Msg? musicRefusalOf(PlayerState s, MusicTarget t) {
  if (t == MusicTarget.hall) {
    if (s.output == Output.film) {
      final title = s.item?.displayTitle ?? '';
      return Msg('music.film',
          'OUTPUT LOCKED: a film is loaded ($title). The music never plays over a film: Stop to black (Ctrl+.) first, or listen on the laptop.',
          {'title': title});
    }
    if (s.output == Output.test) {
      return const Msg('music.test', 'A pattern or the sound check is on the projector: take it down first (Esc).');
    }
    return null;
  }
  if (s.filmPlaying) return const Msg('music.film_playing', 'A film is playing: the music waits until it has ended (on the laptop too).');
  if (s.armed) return const Msg('music.armed', 'A film waits armed for its timed start: no music now.');
  return null;
}

/// The laptop's music fades out by itself: a film started playing or a timed start armed between
/// [before] and [now].
bool laptopMusicMustFade(PlayerState before, PlayerState now) =>
    (now.filmPlaying && !before.filmPlaying) || (now.armed && !before.armed);
