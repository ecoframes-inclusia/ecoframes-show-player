// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.8 (2026-11-26: the spot's first word lost): the engine's lead hold on the fake mpv: the load's
/// `vf` and `start`, the position shown during the hold, the armed GO, a jump, a frame step, BLACKOUT lifted before
/// the start (crash resume), the show file's switch. What mpv itself does with them: lead_hold_mpv_test.dart.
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

  // T 500 - projector 60: a lead of 440 ms
  Show show({double? inS, Map<String, Object?> syncExtra = const {}}) => Show(
        title: 'test',
        audio: const AudioConfig(output: AudioOutput.none, channels: 4),
        sync: SyncConfig(presentationMs: 500, projectorLagMs: 60, extra: syncExtra),
        holdingPicture: 'holding.png',
        baseDir: dir.path,
        items: [
          ShowItem(id: 'a', film: 'film0.mkv', endAction: EndAction.hold, inS: inS),
          const ShowItem(id: 'b', film: 'film1.mkv', endAction: EndAction.hold),
        ],
      );

  Future<void> start(Show s) async {
    engine = ShowEngine(show: s, audioCheckTimeout: const Duration(milliseconds: 300));
    events.clear();
    engine.events.listen(events.add);
    await engine.bind(ipc, reattached: false);
    await settle();
  }

  List<Object?> vfSets() => [
        for (final c in mpv.commands)
          if (c[0] == 'set_property' && c[1] == 'file-local-options/vf') c[2],
      ];

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('lead_hold_engine_test');
    for (final n in ['film0.mkv', 'film1.mkv', 'holding.png']) {
      await File(f(n)).writeAsString('x');
    }
    mpv = FakeMpv();
    ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
  });
  tearDown(() async {
    await engine.dispose();
    await ipc.close();
    await dir.delete(recursive: true);
  });

  test('a start at 0: the hold\'s filter, no start (from the first frame); the cued line says so', () async {
    await start(show());
    await engine.cue(0);
    await settle(20);
    final opts = mpv.lastCommand('loadfile')![4] as Map;
    expect(opts['vf'], const LeadHold(0, 440).vf);
    expect(opts.containsKey('start'), isFalse);
    expect(engine.state.position, 0);
    final cued = events.lastWhere((e) => e.type == ShowEvent.cued);
    expect(cued.data, {'position': 0, 'lead_hold_ms': 440});
  });

  test('an in point: mpv starts the lead before it; the position shows the in point until the picture moves', () async {
    await start(show(inS: 5));
    await engine.cue(0);
    await settle(20);
    final opts = mpv.lastCommand('loadfile')![4] as Map;
    expect(opts['start'], '4.56');
    expect(opts['vf'], const LeadHold(5, 440).vf);
    expect(mpv.props['time-pos'], 4.56);
    expect(engine.state.position, 5, reason: 'the held frame\'s earlier time is not shown');
    mpv.notifyProperty('time-pos', 4.8);
    await settle();
    expect(engine.state.position, 5);
    mpv.notifyProperty('time-pos', 5.04);
    await settle();
    expect(engine.state.position, 5.04, reason: 'the picture moves: its own time');
    mpv.notifyProperty('time-pos', 4.9);
    await settle();
    expect(engine.state.position, 4.9, reason: 'after the hold: as mpv says');
  });

  test('the show file\'s "lead_hold": false: as before 0.57.8', () async {
    await start(show(inS: 5, syncExtra: const {'lead_hold': false}));
    await engine.cue(0);
    await settle(20);
    final opts = mpv.lastCommand('loadfile')![4] as Map;
    expect(opts['start'], '5');
    expect(opts.containsKey('vf'), isFalse);
    expect(events.lastWhere((e) => e.type == ShowEvent.cued).data, {'position': 5});
  });

  test('armed: the holding picture without the filter; GO switches the picture, then the hold from the in point', () async {
    await start(show(inS: 2));
    await engine.arm(0);
    await settle(20);
    final opts = mpv.lastCommand('loadfile')![4] as Map;
    expect(opts['start'], '2', reason: 'armed: waits at its in point, as before');
    expect(opts.containsKey('vf'), isFalse, reason: 'the filter would act on the holding picture');
    await engine.go();
    await settle(10);
    final vidSet = mpv.commands.lastIndexWhere((c) => c[0] == 'set_property' && c[1] == 'vid' && c[2] == 1);
    final vfSet = mpv.commands.lastIndexWhere((c) => c[0] == 'set_property' && c[1] == 'file-local-options/vf');
    final seek = mpv.commands.lastIndexWhere((c) => c[0] == 'seek');
    final play = mpv.commands.lastIndexWhere((c) => c[0] == 'set_property' && c[1] == 'pause' && c[2] == false);
    expect([vidSet < vfSet, vfSet < seek, seek < play], [true, true, true], reason: 'picture, filter, seek, then play');
    expect(mpv.commands[vfSet][2], const LeadHold(2, 440).vf);
    expect(mpv.commands[seek], ['seek', 1.56, 'absolute+exact']);
    expect(mpv.playing, isTrue);
  });

  test('a jump (stopped film): the hold at the target; a frame step takes the filter off', () async {
    await start(show());
    await engine.cue(0);
    await settle(20);
    await engine.programSeekTo(3);
    await settle();
    expect(vfSets().last, const LeadHold(3, 440).vf);
    expect(mpv.lastCommand('seek'), ['seek', 2.56, 'absolute+exact']);
    expect(engine.state.position, 3);
    await engine.programSeekTo(0.2);
    await settle();
    expect(mpv.lastCommand('seek'), ['seek', 0, 'absolute+keyframes'], reason: 'inside the lead: from the first frame');
    expect(engine.state.position, 0.2);
    await engine.programStep(1);
    await settle();
    expect(vfSets().last, '', reason: 'frame by frame without the hold');
  });

  test('crash resume under BLACKOUT: no filter while black; lifting it before play starts the hold', () async {
    await start(show());
    await engine.resumeAt(0, 42);
    await settle(20);
    final opts = mpv.lastCommand('loadfile')![4] as Map;
    expect(opts['start'], '42', reason: 'the picture is off: as before');
    expect(opts.containsKey('vf'), isFalse);
    await engine.setBlackout(false);
    await settle();
    expect(vfSets().last, const LeadHold(42, 440).vf);
    expect(mpv.lastCommand('seek'), ['seek', 41.56, 'absolute+exact']);
    expect(engine.state.position, 42);
    expect(mpv.playing, isFalse, reason: 'lifting BLACKOUT never starts a film');
  });
}
