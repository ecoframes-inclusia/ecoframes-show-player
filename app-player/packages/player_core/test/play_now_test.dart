// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.28.0 (P11t): PLAY NOW on the fake mpv (a request of 2026-10-06): a film that plays fades
/// to black and silence, stops (the levels put back), the chosen item plays from its in point with a
/// short fade in, its start logged as `play_now`; without a film playing it starts as Play would; the
/// loaded film itself plays on; an intermission item starts its intermission; the report names it.
library;

import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_mpv.dart';

void main() {
  late Directory dir;
  late FakeMpv mpv;
  late MpvIpc ipc;
  late ShowEngine engine;
  final events = <ShowEvent>[];
  final sep = Platform.pathSeparator;

  String f(String name) => '${dir.path}$sep$name';

  Show show() => Show(
        title: 'test',
        audio: const AudioConfig(output: AudioOutput.none, channels: 4),
        sync: const SyncConfig(presentationMs: 500, projectorLagMs: 60),
        holdingPicture: 'holding.png',
        baseDir: dir.path,
        items: [
          const ShowItem(id: 'a', film: 'film0.mkv', title: 'Alpha'),
          const ShowItem(id: 'b', film: 'film2.mkv', title: 'Beta', inS: 3),
          ShowItem.intermissionItem(id: 'pause', config: const IntermissionConfig(lengthS: 60)),
          const ShowItem(id: 'c', film: 'film2.mkv', title: 'Gamma', fadeInS: 2),
        ],
      );

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('play_now_test');
    for (final n in ['film0.mkv', 'film2.mkv', 'holding.png', 'slide.png']) {
      await File(f(n)).writeAsString('x');
    }
    events.clear();
    mpv = FakeMpv();
    mpv.durations[f('film0.mkv')] = 100;
    mpv.durations[f('film2.mkv')] = 100;
    ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
    engine = ShowEngine(show: show(), audioCheckTimeout: const Duration(milliseconds: 300))..intermissionSlide = ((next) async => f('slide.png'));
    engine.events.listen(events.add);
    await engine.bind(ipc, reattached: false);
    await settle();
  });
  tearDown(() async {
    await engine.dispose();
    await ipc.close();
    await dir.delete(recursive: true);
  });

  Future<void> playTo(double seconds, {double step = 0.1}) async {
    for (var t = 0.0; t < seconds; t += step) {
      mpv.advance(step);
      await settle(3);
    }
  }

  test('over a playing film: it fades out, stops, the item plays from its in point faded in; logged', () async {
    await engine.cue(0, play: true);
    await settle(20);
    await playTo(10);
    expect(engine.state.filmPlaying, isTrue);
    final go = engine.playNow(1);
    var faded = false;
    for (var i = 0; i < 30 && !faded; i++) {
      mpv.advance(0.05);
      await settle(3);
      if ((mpv.props['contrast'] as int? ?? 0) <= -40 && (mpv.props['volume'] as int? ?? 100) <= 60) faded = true;
    }
    expect(faded, isTrue, reason: 'the picture and the sound go down together');
    await playTo(1.5);
    await go;
    await settle(30);
    final cut = events.singleWhere((e) => e.type == ShowEvent.playNow);
    expect(cut.item, 0);
    expect(cut.data['to'], 'b');
    expect(cut.data['to_title'], 'Beta');
    expect(cut.data['position'] as double, inInclusiveRange(10, 12));
    expect(cut.data['fade_out_s'], ShowEngine.playNowFadeS);
    final types = [for (final e in events) e.type];
    expect(types.sublist(types.indexOf(ShowEvent.playNow)), containsAllInOrder([ShowEvent.stopped, ShowEvent.cued, ShowEvent.started]));
    expect(events.lastWhere((e) => e.type == ShowEvent.started).data['mode'], 'play_now');
    final load = mpv.lastCommand('loadfile')!;
    expect(load[1], f('film2.mkv'));
    expect(load[4], containsPair('start', '2.56'), reason: '0.57.8: the lead before the in point (3 s), its frame held');
    expect(load[4], containsPair('vf', contains('gte(t\\,2.999)')));
    expect(load[4], containsPair('contrast', '-100'), reason: 'from black');
    expect(load[4], containsPair('volume', '0'), reason: 'from silence');
    expect(engine.state.itemIndex, 1);
    expect(engine.state.filmPlaying, isTrue);
    await playTo(1.7); // 0.57.8: the lead's hold first (the in point's frame held 0.44 s), then the fade in
    expect(mpv.props['contrast'], 0, reason: 'faded in after ${ShowEngine.playNowFadeS} s');
    expect(mpv.props['volume'], 100);
    // The film after it is the one after Beta (it played last).
    expect(engine.state.nextIndex, 2);
  });

  test("an item with a longer fade in of its own keeps it", () async {
    await engine.cue(0, play: true);
    await settle(20);
    await playTo(2);
    final go = engine.playNow(3, fadeOutS: 0.2);
    // One step past the fade out, none after it. The engine looks at the position on a real timer: on a busy PC it had
    // stopped and loaded after a few small steps, and the others played the new film (gate-0ad49db9: contrast -30, 1.4 s in).
    mpv.advance(0.3);
    await go;
    await waitFor(() => mpv.playing && mpv.props['path'] == f('film2.mkv'));
    await settle(30);
    expect(events.singleWhere((e) => e.type == ShowEvent.playNow).data['fade_in_s'], 2);
    expect(mpv.props['time-pos'], 0, reason: 'none of the film time went to the new film');
    expect(mpv.props['contrast'], -100, reason: 'from black');
    expect(mpv.props['volume'], 0, reason: 'from silence');
    mpv.advance(1);
    await settle(30);
    expect(mpv.props['contrast'], -50, reason: 'half way through its own 2 s');
    expect(mpv.props['volume'], 50);
    mpv.advance(1);
    await settle(30);
    expect(mpv.props['contrast'], 0, reason: 'faded in after its own 2 s');
    expect(mpv.props['volume'], 100);
  });

  test('without a film playing: it starts as Play would (no fade of its own, no play_now event)', () async {
    await engine.playNow(1);
    await settle(30);
    expect(events.where((e) => e.type == ShowEvent.playNow), isEmpty);
    expect(events.lastWhere((e) => e.type == ShowEvent.started).data['mode'], 'play_now');
    final load = mpv.lastCommand('loadfile')!;
    expect(load[4], isNot(contains('contrast')));
    expect(engine.state.filmPlaying, isTrue);
  });

  test('the loaded film itself: a cued one plays, a playing one plays on (no new load)', () async {
    await engine.cue(1);
    await settle(20);
    final loads = mpv.commands.where((c) => c.first == 'loadfile').length;
    await engine.playNow(1);
    await settle(10);
    expect(engine.state.filmPlaying, isTrue);
    await engine.playNow(1);
    await settle(10);
    expect(mpv.commands.where((c) => c.first == 'loadfile').length, loads);
    expect(events.where((e) => e.type == ShowEvent.playNow), isEmpty);
  });

  test('an intermission item: its intermission starts at once (the film fades out first)', () async {
    await engine.cue(0, play: true);
    await settle(20);
    await playTo(3);
    final go = engine.playNow(2, fadeOutS: 0.2);
    await playTo(0.6);
    await go;
    await settle(30);
    expect(engine.state.intermission?.itemId, 'pause');
    expect(mpv.props['contrast'], 0);
    expect(mpv.props['volume'], 100);
  });

  test('refused: no such item', () async {
    expect(() => engine.playNow(9), throwsA(isA<EngineRefused>().having((e) => e.msg.code, 'code', 'engine.no_item')));
  });

  test('the report: PLAY NOW an incident, the film it cut "stopped by PLAY NOW", the new start "PLAY NOW"', () {
    Map<String, Object?> l(String local, String type, [Map<String, Object?> more = const {}]) => {'local': local, 'type': type, ...more};
    final lines = [
      l('20:59:00', 'show_open', {'title': 'Day 1', 'day': '2026-10-06', 'items': []}),
      l('21:00:00', 'started', {'id': 'a', 'title': 'Alpha', 'position': 0, 'mode': 'go'}),
      l('21:10:00', 'play_now', {'id': 'a', 'title': 'Alpha', 'position': 600, 'to': 'b', 'to_title': 'Beta'}),
      l('21:10:01', 'stopped', {'position': 600.8}),
      l('21:10:02', 'started', {'id': 'b', 'title': 'Beta', 'position': 3, 'mode': 'play_now'}),
    ];
    final d = ShowReport.build(lines);
    expect([for (final r in d.rows) r.title], ['Alpha', 'Beta']);
    expect(d.rows[0].result, 'play_now');
    expect(d.rows[1].how, 'play_now');
    expect(d.incidents.single, contains('PLAY NOW during Alpha at 10:00: Beta started'));
    final csv = ShowReport.csv(d);
    expect(csv, contains('stopped by PLAY NOW'));
  });
}
