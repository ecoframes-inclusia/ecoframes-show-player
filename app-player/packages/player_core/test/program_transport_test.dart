// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// P11b on the fake mpv: the program's frame and seek keys move only a stopped film (never a playing
/// or armed one, whatever the screen asks), seek exactly and keep the out point's rule; the projector
/// window's full screen from the app and from mpv's own window (one screen: Esc and F11 bound).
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

  Future<void> start({ProjectorPlacement? placement}) async {
    engine = ShowEngine(
      show: Show(
        audio: const AudioConfig(output: AudioOutput.none),
        baseDir: dir.path,
        items: const [ShowItem(id: 'a', film: 'film0.mkv', endAction: EndAction.hold, outS: 8)],
      ),
      audioCheckTimeout: const Duration(milliseconds: 200),
    );
    if (placement != null) engine.setProjectorPlacement(placement);
    engine.events.listen(events.add);
    await engine.bind(ipc, reattached: false);
    await settle();
  }

  setUp(() async {
    events.clear();
    dir = await Directory.systemTemp.createTemp('program_transport_test');
    await File(f('film0.mkv')).writeAsString('x');
    mpv = FakeMpv();
    ipc = MpvIpc(mpv.connect());
  });
  tearDown(() async {
    await engine.dispose();
    await ipc.close();
    await dir.delete(recursive: true);
  });

  test('a playing film never moves; a stopped one steps a frame and seeks exactly', () async {
    await start();
    await engine.cue(0);
    await settle(20);
    await engine.play();
    await settle();
    expect(engine.state.filmPlaying, isTrue);
    await expectLater(engine.programStep(1), throwsA(isA<EngineRefused>().having((e) => e.msg.code, 'code', 'viewer.program_playing')));
    await expectLater(engine.programSeekTo(3), throwsA(isA<EngineRefused>()));
    expect(mpv.lastCommand('frame-step'), isNull);
    expect(mpv.lastCommand('seek'), isNull);
    expect(engine.state.filmPlaying, isTrue, reason: 'nothing changed for the audience');
    await engine.pause();
    await settle();
    await engine.programStep(1);
    await settle();
    expect(mpv.lastCommand('frame-step'), isNotNull);
    expect(engine.state.position, closeTo(0.04, 1e-9));
    expect(await engine.programSeekTo(3.5), 3.5);
    expect(mpv.lastCommand('seek'), ['seek', 3.5, 'absolute+exact']);
    expect(await engine.programSeekTo(99), 10, reason: 'never past the film');
  });

  test('armed for a timed start: refused', () async {
    await start();
    await engine.arm(0);
    await settle(20);
    expect(engine.state.armed, isTrue);
    await expectLater(engine.programSeekTo(2), throwsA(isA<EngineRefused>().having((e) => e.msg.code, 'code', 'engine.armed_waits')));
  });

  test('the projector window: full screen from the app, and back when mpv\'s window says so', () async {
    await start();
    expect(engine.state.projectorFullScreen, isTrue);
    expect(mpv.keybinds, isEmpty, reason: 'an extended projector display: no key in its window does anything');
    await engine.setProjectorFullScreen(false);
    expect(mpv.props['fullscreen'], false);
    expect(engine.state.projectorFullScreen, isFalse);
    expect(events.last.type, ShowEvent.projectorWindow);
  });

  test('one screen: a window, Esc and F11 bound in it, the note in the state', () async {
    final pl = placeProjector(const ProjectorConfig(screen: 1), [
      const DisplayInfo(index: 0, device: r'\\.\DISPLAY1', left: 0, top: 0, right: 1920, bottom: 1080, primary: true),
    ]);
    await start(placement: pl);
    expect(engine.state.projectorOneScreen, isTrue);
    expect(engine.state.projectorFullScreen, isFalse);
    expect(engine.state.projectorNote!.code, 'projector.window_note');
    expect(mpv.keybinds, {
      'ESC': 'set fullscreen no',
      'F11': 'cycle fullscreen',
      // 0.45.2 (P12p): Ctrl+I and any other key there reach the app
      'Ctrl+i': 'script-message $projectorKeyMessage intermissionNow',
      'UNMAPPED': 'script-message $projectorKeyMessage front',
    });
    await engine.setProjectorFullScreen(true);
    expect(engine.state.projectorFullScreen, isTrue);
    // Esc in mpv's window (the binding runs in mpv): the engine follows mpv's property.
    await ipc.set('fullscreen', false);
    await settle();
    expect(engine.state.projectorFullScreen, isFalse);
  });
}
