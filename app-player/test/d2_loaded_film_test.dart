// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.56.4 (F24, our card of 2026-11-18; walkthrough finding F24): the film on the projector is never read or
/// checked again while it is loaded (each Confirm and hall-language save during For the Hills and the Harbours re-read it
/// and its sound stalled 300-520 ms). [isLoadedFilm] names that film (playing, paused, armed or held on its end; by the
/// checks' key); the app's reads of it answer from the disk cache alone (player_core film_pass_test: `cacheOnly`), else
/// "not read" until it ends. The real-mpv measurement (ten saves during a playback, no stall over 100 ms) is not here.
library;

import 'package:ecoframes_show_player/src/features/playlist/film_checks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

PlayerState _with({Output output = Output.film, int? itemIndex = 1, bool paused = false}) {
  final b = playingState(paused: paused);
  return PlayerState(
      engine: b.engine, show: b.show, showPath: b.showPath, output: output, itemIndex: itemIndex, selected: 1, paused: paused, lead: b.lead);
}

void main() {
  final main = demoShow.resolve('main.mkv');

  test('the loaded film, playing or paused, by the checks\' key (case and slashes alike)', () {
    expect(isLoadedFilm(_with(), main), isTrue);
    expect(isLoadedFilm(_with(paused: true), main), isTrue);
    expect(isLoadedFilm(_with(), main.toUpperCase().replaceAll(r'\', '/')), isTrue);
  });

  test('another film, the holding picture, nothing loaded: not the loaded film', () {
    expect(isLoadedFilm(_with(), demoShow.resolve('s1.mkv')), isFalse);
    expect(isLoadedFilm(_with(output: Output.holding), main), isFalse);
    expect(isLoadedFilm(_with(output: Output.black, itemIndex: null), main), isFalse);
  });
}
