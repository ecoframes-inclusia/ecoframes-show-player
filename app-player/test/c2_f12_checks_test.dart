// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.56.5 (F12, our card of 2026-11-18): films dropped into the playlist while a film was loaded and paused
/// stayed "waiting to be checked" (the background check waited while ANY film was on the projector). Now the check runs
/// while the loaded film is paused or the holding picture shows (below normal, as before), never on the loaded film
/// itself, and stops at once when something plays (Play, GO, an armed timed start counts as playing, an intermission, a
/// test, an announcement); the waiting line says why. EN + EL.
library;

import 'dart:async';

import 'package:ecoframes_show_player/src/features/editor/edit_commands.dart' show FilmTracksRead;
import 'package:ecoframes_show_player/src/features/playlist/film_checks.dart';
import 'package:ecoframes_show_player/src/l10n/part_c_strings.dart';
import 'package:ecoframes_show_player/src/l10n/part_c_strings_el.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

typedef _Read = ({FilmTracksRead read, CachedFilmRead? film});

void main() {
  // the loaded film: main (index 1), as playingState has it
  PlayerState loaded({bool paused = true, int? armed}) {
    final b = playingState(paused: paused);
    return PlayerState(
        engine: b.engine,
        show: b.show,
        showPath: b.showPath,
        output: Output.film,
        itemIndex: 1,
        selected: 1,
        paused: paused,
        armedIndex: armed,
        lead: b.lead);
  }

  late PlayerState now;
  late List<String> asked;
  late Map<String, Completer<_Read>> reads;
  late List<FilmPassCancel?> cancels;
  FilmChecks checks() => FilmChecks(
      FilmChecksHost(
        state: () => now,
        read: (path, {subFiles = const [], progress, cancel}) {
          final name = path.split(RegExp(r'[\\/]')).last;
          asked.add(name);
          cancels.add(cancel);
          return reads.putIfAbsent(name, Completer.new).future;
        },
      ),
      pauseEvery: const Duration(milliseconds: 10));

  setUp(() {
    asked = [];
    reads = {};
    cancels = [];
  });

  test('a paused film on the projector: the other films are checked, never the loaded one', () async {
    now = loaded();
    final fc = checks();
    addTearDown(fc.dispose);
    expect(fc.paused, isFalse, reason: 'a paused film lets the checks run');
    fc.enqueue(demoShow.items.take(3), demoShow.resolve);
    await Future<void>.delayed(Duration.zero);
    expect(asked, ['opening.mkv'], reason: 'the first film that is not the loaded one');
    reads['opening.mkv']!.completeError(FilmReadException('x'));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(asked, ['opening.mkv', 's1.mkv'], reason: 'main.mkv (on the projector) is skipped');
    expect(fc.stateOf(demoShow.resolve('main.mkv'))!.phase, FilmCheckPhase.waiting);
  });

  test('Play stops the read under way at once; it goes back to the queue and runs again when the film pauses', () async {
    now = loaded();
    final fc = checks();
    addTearDown(fc.dispose);
    fc.enqueue([demoShow.items[2]], demoShow.resolve);
    await Future<void>.delayed(Duration.zero);
    expect(asked, ['s1.mkv']);
    // Play
    now = loaded(paused: false);
    fc.pauseIfNeeded();
    expect(cancels.single!.cancelled, isTrue, reason: 'stopped at once');
    expect(fc.waitsFor, FilmCheckWait.filmPlaying);
    reads['s1.mkv']!.completeError(FilmReadException('cancelled'));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(fc.stateOf(demoShow.resolve('s1.mkv'))!.phase, FilmCheckPhase.waiting, reason: 'back in the queue, not failed');
    expect(asked, ['s1.mkv'], reason: 'nothing starts while the film plays');
    // paused again: it runs
    reads.clear();
    now = loaded();
    fc.pauseIfNeeded();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(asked, ['s1.mkv', 's1.mkv']);
  });

  test('an armed timed start counts as playing; the holding picture lets them run', () async {
    now = loaded(armed: 1);
    final fc = checks();
    addTearDown(fc.dispose);
    expect(fc.paused, isTrue);
    expect(fc.waitsFor, FilmCheckWait.armed);
    now = idleState();
    expect(fc.paused, isFalse);
    expect(fc.waitsFor, isNull);
  });

  test('the waiting words, EN + EL', () {
    const en = PartCText(), el = PartCTextEl();
    for (final p in [en, el]) {
      expect({p.checkWaitsFilm, p.checkWaitsArmed, p.checkWaitsPlaying, p.checkWaitsLoaded}, hasLength(4));
    }
    expect(en.checkWaitsFilm, startsWith('waits: a film is playing'));
    expect(el.checkWaitsFilm, startsWith('περιμένει: παίζει μια ταινία'));
  });
}
