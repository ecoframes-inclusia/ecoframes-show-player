// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.21.0 (P11j): announcements in the engine, on the fake mpv (the design notes of the player "Version 0.21.0
/// (P11j)"): as a file with the picture of the moment, its captions line by line on the projector,
/// its end; refused over a film; over the Radio / Music panel's music, mixed in with the music ducked
/// (mpv's `af`), the next track waiting for it; a film armed for its timed start taken out and armed
/// again (the scheduler keeps it armed; GO arms it at once); the intermission's slide and the next
/// part waiting for it; BLACKOUT; the operator's keys cutting it; a restarted app.
library;

import 'dart:async';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_mpv.dart';

void main() {
  late Directory dir;
  late FakeMpv mpv;
  late MpvIpc ipc;
  late ShowEngine engine;
  late DateTime now;
  final events = <ShowEvent>[];
  final sep = Platform.pathSeparator;
  String f(String name) => '${dir.path}$sep$name';

  Show show({bool holding = true, List<ShowItem>? items}) => Show(
        title: 'test',
        audio: const AudioConfig(output: AudioOutput.none, channels: 4),
        sync: const SyncConfig(presentationMs: 500, projectorLagMs: 60),
        holdingPicture: holding ? 'holding.png' : null,
        baseDir: dir.path,
        items: items ??
            [
              const ShowItem(id: 'a', film: 'film0.mkv', title: 'Salt'),
              const ShowItem(id: 'b', film: 'film1.mkv'),
            ],
      );

  Future<void> start(Show s, {bool reattached = false}) async {
    engine = ShowEngine(show: s, audioCheckTimeout: const Duration(milliseconds: 300), clock: () => now)
      ..intermissionSlide = ((next) async => f('ecoframes-intermission-test.png'))
      ..musicFadeOut = const Duration(milliseconds: 20);
    engine.events.listen(events.add);
    await engine.bind(ipc, reattached: reattached);
    await settle();
  }

  /// An announcement of two short lines (the engine does not read the WAV; the fake mpv plays it for
  /// [mpvS] seconds).
  Announcement ann({double durationS = 0.4, double mpvS = 2, String name = 'ecoframes-announce-x-4ch-1.wav'}) {
    mpv.durations[f(name)] = mpvS;
    return Announcement(
      id: 'seq:test',
      lines: const ['end_thanks', 'end_belongings'],
      path: f(name),
      durationS: durationS,
      captions: const [
        CaptionCue(startS: 0.0, endS: 0.15, lineId: 'end_thanks', el: 'Σας ευχαριστούμε.', en: 'Thank you.'),
        CaptionCue(startS: 0.25, endS: 0.4, lineId: 'end_belongings', el: 'Τα αντικείμενά σας.', en: 'Your belongings.'),
      ],
      routing: const {'USB 1': 'en', 'USB 2': 'el'},
    );
  }

  List<ShowEvent> annEvents() => events.where((e) => e.type == ShowEvent.announcement).toList();

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('announce_engine');
    for (final n in ['film0.mkv', 'film1.mkv', 'holding.png', 'ecoframes-intermission-test.png', 'music1.mp3', 'music2.mp3', 'ecoframes-announce-x-4ch-1.wav']) {
      await File(f(n)).writeAsString('x');
    }
    now = DateTime.utc(2026, 10, 4, 18, 30);
    events.clear();
    mpv = FakeMpv();
    ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
  });
  tearDown(() async {
    await engine.dispose();
    await ipc.close();
    await dir.delete(recursive: true);
  });

  test('on the holding picture: a file of its own with the holding picture as its picture; captions line by line; its end keeps the picture', () async {
    await start(show());
    expect(engine.state.output, Output.holding);
    // (its own end timer far away: mpv's end below ends it, however slowly a loaded PC runs the test)
    final a = ann(durationS: 30);
    await engine.playAnnouncement(a);
    await settle();
    final load = mpv.lastCommand('loadfile')!;
    expect(load.sublist(0, 4), ['loadfile', a.path, 'replace', -1]);
    expect(load[4], {
      'volume': '100',
      'aid': 'auto',
      'force-media-title': 'Announcement',
      'cover-art-files': f('holding.png'),
      'audio-display': 'external-first',
    });
    expect(mpv.props['pause'], false);
    expect(engine.state.output, Output.holding);
    expect(engine.state.announcement?.announcement.id, 'seq:test');
    expect(engine.state.locked, isFalse);
    // The first line's caption, then none between the lines, then the second. (0.42.0: read from what mpv
    // was sent, not from the overlay of the moment: each line shows 150 ms, which a loaded PC's test may
    // never look at.)
    List<String> shown() => [
          for (final c in mpv.commands)
            if (c[0] == 'osd-overlay' && c[1] == captionOverlayId) c[2] == 'ass-events' ? '${c[3]}' : 'none'
        ];
    await waitFor(() => shown().any((t) => t.contains('Your belongings.')));
    final lines = shown();
    final first = lines.indexWhere((t) => t.contains('Thank you.'));
    final second = lines.indexWhere((t) => t.contains('Your belongings.'));
    expect(first, greaterThanOrEqualTo(0), reason: 'the first line: $lines');
    expect(lines.sublist(first + 1, second), contains('none'), reason: 'none between the lines: $lines');
    expect(engine.state.announcement?.lastLine, 'end_belongings');
    // mpv reaches the file's end: over; the picture stays (mpv holds it), the caption goes.
    mpv.advance(31);
    await waitFor(() => engine.state.announcement == null);
    expect(engine.state.output, Output.holding);
    expect(mpv.props['path'], a.path);
    await waitFor(() => shown().last == 'none');
    final ev = annEvents();
    expect([for (final e in ev) (e.data['on'], e.data['how'])], [(true, null), (false, 'ended')]);
    expect(ev.first.data['lines'], ['end_thanks', 'end_belongings']);
    expect(ev.first.data['mode'], 'alone');
    expect(ev.first.data['routing'], {'USB 1': 'en', 'USB 2': 'el'});
  });

  test('from black: no picture; and its own timer ends it when mpv says nothing', () async {
    await start(show(holding: false));
    await engine.playAnnouncement(ann(durationS: 0.05, mpvS: 100));
    await settle();
    expect((mpv.lastCommand('loadfile')![4] as Map).containsKey('cover-art-files'), isFalse);
    expect(engine.state.output, Output.black);
    await waitFor(() => engine.state.announcement == null);
    expect(annEvents().last.data['how'], 'ended');
  });

  test('refused over a film (cued, playing, held at its end), a test, BLACKOUT with the sound stopped', () async {
    await start(show());
    await engine.cue(0);
    await settle();
    expect(engine.announceRefusal()?.code, 'engine.announce_film');
    await expectLater(engine.playAnnouncement(ann()), throwsA(isA<EngineRefused>()));
    expect(engine.state.output, Output.film);
    expect(mpv.lastCommand('loadfile')![1], f('film0.mkv'));
    await engine.play();
    await settle();
    expect(engine.announceRefusal()?.code, 'engine.announce_film');
    mpv.advance(20);
    await settle(20);
    await engine.stopToBlack();
    await engine.showTest(TestSignal(picture: f('holding.png'), pattern: PatternId.grid));
    expect(engine.announceRefusal()?.code, 'engine.announce_test');
    await engine.endTest();
    await engine.setBlackout(true, keepSound: false);
    expect(engine.announceRefusal()?.code, 'engine.announce_silent');
    await engine.setBlackout(false);
    expect(engine.announceRefusal(), isNull);
  });

  test('over the music: mixed into it, the music ducked; at the end its level and filter back; the next track waits for it', () async {
    await start(show());
    mpv.durations[f('music1.mp3')] = 5;
    await engine.playMusic(
        MusicCue(entryId: 'l', name: 'Local', genre: 'jazz', kind: MusicKind.folder, tracks: [f('music1.mp3'), f('music2.mp3')], licence: 'CC0'),
        volume: 60);
    await settle();
    final loads = mpv.commands.where((c) => c[0] == 'loadfile').length;
    final a = ann(durationS: 0.1);
    await engine.playAnnouncement(a);
    await settle();
    expect(mpv.commands.where((c) => c[0] == 'loadfile').length, loads, reason: 'the music is not loaded again');
    final af = mpv.lastCommand('af')!;
    expect(af[1], 'add');
    expect('${af[2]}', startsWith('@announce:lavfi=['));
    expect('${af[2]}', contains('amovie='));
    expect('${af[2]}', contains('0.2160*'), reason: 'the music at its own level (60 = 0.216 in mpv\'s curve) inside the filter');
    expect(mpv.props['volume'], 100);
    expect(engine.state.announcement?.ducking, isTrue);
    expect(engine.state.music, isNotNull);
    expect(annEvents().first.data['mode'], 'over_music');
    // The level changed during it waits; the track ends during it: the next track waits too.
    await engine.setMusicVolume(50);
    expect(mpv.props['volume'], 100);
    mpv.advance(6);
    await settle(10);
    if (engine.state.announcement != null) {
      expect(mpv.props['path'], f('music1.mp3'), reason: 'the next track waits for the announcement');
    }
    await waitFor(() => engine.state.announcement == null);
    await waitFor(() => mpv.props['path'] == f('music2.mp3'));
    // (0.42.0: the order mpv was told, whatever a loaded PC's timers did: the filter out, then the next track)
    final removed = mpv.commands.indexWhere((c) => c[0] == 'af' && c[1] == 'remove' && c[2] == '@announce');
    final next = mpv.commands.indexWhere((c) => c[0] == 'loadfile' && c[1] == f('music2.mp3'));
    expect(removed, greaterThanOrEqualTo(0));
    expect(next, greaterThan(removed), reason: 'then the next track');
    expect(mpv.props['volume'], 50, reason: 'the level asked for meanwhile');
    expect(annEvents().last.data['how'], 'ended');
  });

  test('a film armed for its timed start: taken out for it, armed again after it; the scheduler keeps it armed', () async {
    await start(show());
    await engine.arm(0);
    await settle();
    expect(engine.state.armedIndex, 0);
    final a = ann(durationS: 30); // (its end: mpv's, below, on a loaded PC too)
    await engine.playAnnouncement(a);
    await settle();
    expect(mpv.props['path'], a.path);
    expect((mpv.lastCommand('loadfile')![4] as Map)['cover-art-files'], f('holding.png'));
    expect(engine.state.armedIndex, isNull);
    expect(engine.state.announcement?.rearmIndex, 0);
    expect(annEvents().first.data['mode'], 'armed_film_out');
    // The scheduler does not take it for a disarm.
    final clocks = FakeClocks(now);
    final sch = ShowScheduler(host: engine, clocks: clocks);
    addTearDown(sch.dispose);
    mpv.advance(3);
    await settle(10);
    await waitFor(() => engine.state.armedIndex == 0);
    expect(mpv.props['path'], f('film0.mkv'));
    expect(events.where((e) => e.type == ShowEvent.armed).length, 2, reason: 'armed again');
  });

  test('a second announcement while the armed film is out: it stays out, armed again once after the second; the log says how', () async {
    await start(show());
    await engine.arm(0);
    await settle();
    await engine.playAnnouncement(ann(mpvS: 100, durationS: 30));
    await settle();
    await engine.playAnnouncement(ann(mpvS: 100, durationS: 30, name: 'ecoframes-announce-x-4ch-1.wav'));
    await settle();
    expect(engine.state.announcement?.rearmIndex, 0, reason: 'carried over');
    expect(events.where((e) => e.type == ShowEvent.armed).length, 1, reason: 'not armed in between');
    await engine.stopAnnouncement();
    await settle(10);
    expect(engine.state.armedIndex, 0);
    expect(events.where((e) => e.type == ShowEvent.armed).length, 2);
    expect([for (final e in annEvents()) (e.data['on'], e.data['how'])], [(true, null), (false, 'replaced'), (true, null), (false, 'operator')]);
  });

  test('GO while it plays: the announcement stops, the film is armed again at once and starts', () async {
    await start(show());
    await engine.arm(0);
    await settle();
    await engine.playAnnouncement(ann(mpvS: 100, durationS: 30));
    await settle();
    expect(engine.state.armedIndex, isNull);
    await engine.go();
    await settle(10);
    await waitFor(() => engine.state.started);
    expect(engine.state.output, Output.film);
    expect(engine.state.itemIndex, 0);
    expect(engine.state.announcement, isNull);
    expect(annEvents().last.data['how'], 'go');
  });

  test('the operator\'s keys cut it: the holding picture, Stop to black, a film', () async {
    await start(show());
    await engine.playAnnouncement(ann(mpvS: 100, durationS: 30));
    await engine.showHolding();
    expect(annEvents().last.data['how'], 'holding');
    await engine.playAnnouncement(ann(mpvS: 100, durationS: 30));
    await engine.stopToBlack();
    expect(annEvents().last.data['how'], 'stopped');
    await engine.playAnnouncement(ann(mpvS: 100, durationS: 30));
    await engine.cue(1);
    await settle();
    expect(annEvents().last.data['how'], 'film');
    expect(engine.state.announcement, isNull);
  });

  test('BLACKOUT keeping the sound hides the caption and the announcement goes on; with the sound stopped it ends', () async {
    await start(show());
    await engine.playAnnouncement(ann(mpvS: 100, durationS: 30)..captions);
    await waitFor(() => engine.state.announcement?.caption != null);
    await engine.setBlackout(true, keepSound: true);
    await settle();
    expect(engine.state.announcement, isNotNull);
    expect(mpv.lastCommand('osd-overlay')!.sublist(0, 3), ['osd-overlay', captionOverlayId, 'none']);
    await engine.setBlackout(false);
    await engine.setBlackout(true, keepSound: false);
    await settle();
    expect(engine.state.announcement, isNull);
    expect(annEvents().last.data['how'], 'blackout');
  });

  test('in an intermission: on its slide; the next part waits for it before it is armed behind the slide', () async {
    await start(show(items: [
      const ShowItem(id: 'p1', film: 'film0.mkv', endAction: EndAction.next),
      ShowItem.intermissionItem(id: 'i', config: const IntermissionConfig(lengthS: 60)),
      const ShowItem(id: 'p2', film: 'film1.mkv'),
    ]));
    await engine.cue(1);
    await settle();
    expect(engine.state.intermission, isNotNull);
    await engine.playAnnouncement(ann(mpvS: 100, durationS: 30));
    await settle();
    expect((mpv.lastCommand('loadfile')![4] as Map)['cover-art-files'], f('ecoframes-intermission-test.png'));
    expect(engine.state.intermission, isNotNull, reason: 'the intermission goes on under it');
    now = now.add(const Duration(seconds: 50));
    await engine.tick();
    await settle(10);
    expect(engine.state.armedIndex, isNull, reason: 'not armed while the announcement plays');
    await engine.stopAnnouncement();
    await waitFor(() => engine.state.armedIndex == 2);
    expect(engine.state.intermission?.prepared, isTrue);
  });

  test('a restarted app finds an announcement (or its end) in mpv: the holding picture, not a foreign file', () async {
    await start(show());
    await engine.playAnnouncement(ann(mpvS: 100, durationS: 30));
    await settle();
    await engine.dispose();
    events.clear();
    await start(show(), reattached: true);
    expect(engine.state.output, Output.holding);
    expect(engine.state.alarms, isEmpty);
  });

  test('the scheduler arms a timed start only after an announcement that plays (unless its time is close)', () async {
    final clocks = FakeClocks(DateTime.utc(2026, 10, 4, 18, 0));
    now = clocks.nowUtc();
    await start(Show(
      title: 't',
      audio: const AudioConfig(output: AudioOutput.none),
      holdingPicture: 'holding.png',
      baseDir: dir.path,
      schedule: const ScheduleConfig(date: ShowDate(2026, 10, 4)),
      items: const [ShowItem(id: 'a', film: 'film0.mkv', startAt: ClockTime(21, 10))],
    ));
    // 21:10 Athens = 18:10 UTC: inside its 15 minutes.
    final sch = ShowScheduler(host: engine, clocks: clocks);
    addTearDown(sch.dispose);
    sch.setShow(engine.show);
    await engine.playAnnouncement(ann(mpvS: 100, durationS: 30));
    await sch.tick();
    await settle();
    expect(engine.state.armedIndex, isNull);
    expect(engine.state.announcement, isNotNull, reason: 'not cut by the arm');
    await engine.stopAnnouncement();
    await sch.tick();
    await settle(10);
    expect(engine.state.armedIndex, 0);
  });
}
