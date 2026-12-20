// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// In and out points (P3) on the fake mpv: set from the position, kept in the show, mpv's `end`
/// only when it cannot end the film at once, jumps to before the out point, and a film held at its
/// end played to its end again.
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
  String f(String n) => '${dir.path}${Platform.pathSeparator}$n';

  Future<void> start({EndAction end = EndAction.hold}) async {
    engine = ShowEngine(
      show: Show(
        audio: const AudioConfig(output: AudioOutput.none),
        holdingPicture: 'holding.png',
        baseDir: dir.path,
        items: [
          ShowItem(id: 'a', film: 'film0.mkv', endAction: end),
          const ShowItem(id: 'b', film: 'film1.mkv'),
        ],
      ),
      audioCheckTimeout: const Duration(milliseconds: 200),
    );
    engine.events.listen(events.add);
    await engine.bind(ipc, reattached: false);
    await settle();
  }

  setUp(() async {
    events.clear();
    dir = await Directory.systemTemp.createTemp('inout_test');
    for (final n in ['film0.mkv', 'film1.mkv', 'holding.png']) {
      await File(f(n)).writeAsString('x');
    }
    mpv = FakeMpv();
    ipc = MpvIpc(mpv.connect());
  });
  tearDown(() async {
    await engine.dispose();
    await ipc.close();
    await dir.delete(recursive: true);
  });

  List<Map<String, Object?>> edits() => [for (final e in events.where((e) => e.type == ShowEvent.edited)) e.data];

  test('in and out from the position; out only from the next load or a jump when it is this close', () async {
    await start();
    await engine.cue(0);
    await settle(20);
    expect(mpv.props['end'], 'none', reason: 'per file, so a change is undone after the film');
    await engine.play();
    await settle();
    mpv.advance(2.0004);
    await settle();
    expect(await engine.setInPoint(), 2.0);
    mpv.advance(5.5);
    await settle();
    expect(await engine.setOutPoint(), 7.5);
    expect(engine.show.items[0].inS, 2.0);
    expect(engine.show.items[0].outS, 7.5);
    expect(edits(), [
      {'key': 'in_s', 'value': 2.0},
      {'key': 'out_s', 'value': 7.5},
    ]);
    expect(mpv.props['end'], 'none', reason: 'the out point is here: mpv would end the film at once');
    expect(engine.state.outPending, isTrue);
    expect(engine.state.endPosition, 10, reason: 'the film still plays to its end');
    expect(engine.state.filmPlaying, isTrue);
    // Jump to 10 s before the out point: not before the in point; now mpv plays to the out point.
    expect(engine.needsConfirmation(PlayerAction.jumpOut10), isTrue, reason: 'it moves a running film');
    expect(await engine.jumpBeforeOut(10), 2.0);
    expect(mpv.lastCommand('seek'), ['seek', 2.0, 'absolute+exact']);
    expect(mpv.props['end'], '7.5');
    expect(engine.state.outPending, isFalse);
    expect(engine.state.endPosition, 7.5);
    expect(engine.state.remaining, closeTo(5.5, 1e-9));
    mpv.advance(6);
    await settle(20);
    expect(engine.state.ended, isTrue);
    expect(engine.state.position, 7.5);
    // The next load starts at the in point and ends at the out point; the next film has neither.
    await engine.cue(0);
    await settle(20);
    final opts = mpv.lastCommand('loadfile')![4] as Map;
    expect([opts['start'], opts['end']], ['2', '7.5']);
    expect(engine.state.position, 2.0);
    await engine.cue(1);
    await settle(20);
    expect(mpv.props['end'], 'none');
    expect(engine.state.outActive, isNull);
  });

  test('a far out point applies at once; clearing it too; the jumps are 10, 20, 30 s before it', () async {
    mpv.durations[f('film0.mkv')] = 100;
    await start();
    await engine.cue(0);
    await settle(20);
    expect(await engine.jumpBeforeOut(30), 70, reason: 'no out point: before the film\'s end');
    mpv.advance(0); // paused: nothing moves
    await engine.play();
    await settle();
    mpv.advance(5);
    await settle();
    await engine.pause();
    await settle();
    // An out point far ahead (set from the position, then the operator jumped back) applies at once.
    expect(await engine.setOutPoint(), 75);
    expect(await engine.jumpBeforeOut(20), 55);
    expect(mpv.props['end'], '75');
    expect(await engine.jumpBeforeOut(10), 65);
    await engine.clearOutPoint();
    expect(mpv.props['end'], 'none');
    expect(engine.state.endPosition, 100);
    await engine.clearInPoint();
    expect(engine.show.items[0].inS, isNull);
    expect(edits().last, {'key': 'in_s', 'value': null});
  });

  test('held at its end (hold): a jump back plays it to its end again, and the end action runs again', () async {
    mpv.durations[f('film0.mkv')] = 20;
    await start();
    await engine.cue(0, play: true);
    await settle(20);
    mpv.advance(25);
    await settle(20);
    expect(engine.state.ended, isTrue);
    await engine.jumpBeforeOut(10);
    await settle();
    expect(engine.state.ended, isFalse);
    expect(engine.state.position, 10);
    await engine.play();
    await settle();
    mpv.advance(15);
    await settle(20);
    expect(events.where((e) => e.type == ShowEvent.ended), hasLength(2));
  });

  test('refused: no film, the wrong order, an armed film', () async {
    await start();
    await expectLater(engine.setInPoint(), throwsA(isA<EngineRefused>()));
    await expectLater(engine.jumpBeforeOut(10), throwsA(isA<EngineRefused>()));
    await engine.cue(0);
    await settle(20);
    await expectLater(engine.setOutPoint(), throwsA(isA<EngineRefused>().having((e) => e.reason, 'reason', contains('after the in point'))));
    await engine.play();
    await settle();
    mpv.advance(3);
    await settle();
    await engine.setOutPoint();
    await engine.jumpBeforeOut(1);
    mpv.advance(0.5);
    await settle();
    expect(engine.state.position, 2.5);
    await engine.pause();
    await settle();
    mpv.advance(1); // paused
    await engine.jumpBeforeOut(0); // at the out point
    await expectLater(engine.setInPoint(), throwsA(isA<EngineRefused>().having((e) => e.reason, 'reason', contains('before the out point'))));
    await engine.stopToBlack();
    await engine.arm(0);
    await settle(20);
    await expectLater(engine.setInPoint(), throwsA(isA<EngineRefused>().having((e) => e.reason, 'reason', contains('armed'))));
  });
}
