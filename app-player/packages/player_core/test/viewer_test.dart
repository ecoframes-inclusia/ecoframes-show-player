// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// P11b: the Resolve keys' pure rules: the J K L shuttle, frame-accurate in and out points, the
/// marks, the program's safety rule, and where the projector's window opens.
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  group('shuttle (J K L)', () {
    test('L again goes faster up to 8x; J from forwards starts backwards at 1x', () {
      expect(shuttleAfter(0, forward: true), 1);
      expect(shuttleAfter(1, forward: true), 2);
      expect(shuttleAfter(2, forward: true), 4);
      expect(shuttleAfter(4, forward: true), 8);
      expect(shuttleAfter(8, forward: true), 8, reason: '8x is the fastest');
      expect(shuttleAfter(4, forward: false), -1, reason: 'the other way starts at 1x');
      expect(shuttleAfter(-1, forward: false), -2);
      expect(shuttleAfter(-8, forward: false), -8);
      expect(shuttleAfter(-2, forward: true), 1);
      expect(shuttleAfter(slowSpeed, forward: true), 1, reason: 'from slow (K+L) to 1x');
      expect(shuttleAfter(-slowSpeed, forward: false), -1);
    });

    test('speed labels', () {
      expect(speedLabel(0), '0');
      expect(speedLabel(1), '1x');
      expect(speedLabel(-4), '-4x');
      expect(speedLabel(0.25), '1/4x');
      expect(speedLabel(-0.25), '-1/4x');
    });
  });

  group('frames', () {
    test('a frame starts where the timecode and mpv both show it (rounded up to the ms)', () {
      // 23.976: frame 100 starts at 4.170833 s; 4.170 would still be frame 99.
      expect(frameStartMs(100, FrameRate.fps23976), 4.171);
      expect(frameAt(4.171, FrameRate.fps23976), 100);
      expect(frameAt(4.170, FrameRate.fps23976), 99);
      expect(frameStartMs(25, FrameRate.fps25), 1.0);
      expect(frameStartMs(0, FrameRate.fps24), 0);
      for (final r in FrameRate.all) {
        for (var f = 0; f < 5000; f += 37) {
          expect(frameAt(frameStartMs(f, r), r), f, reason: '$r frame $f');
        }
      }
    });

    test('in = the frame on screen; out = the next frame, so the frame on screen is the last one shown', () {
      const r = FrameRate.fps24;
      expect(inPointAt(10.02, r), 10.0);
      expect(outPointAt(10.0, r), 10.042);
      expect(frameAt(outPointAt(10.0, r) - 0.5 / 24, r), 240, reason: 'the frame before the out point is the one on screen');
      expect(outPointAt(59.99, r, duration: 60), 60.0, reason: 'never past the film');
    });

    test('the last frame of a film', () {
      expect(lastFrameAt(60, FrameRate.fps24), 59.959);
      expect(lastFrameAt(10.02, FrameRate.fps25), 10.0);
    });
  });

  group('marks (Up / Down)', () {
    const r = FrameRate.fps25;
    test('start, in, the out point\'s last frame, the last frame, each once and sorted', () {
      expect(marksOf(inS: 2, outS: 8, duration: 10, rate: r), [0, 2, 7.96, 9.96]);
      expect(marksOf(duration: 10, rate: r), [0, 9.96]);
      expect(marksOf(inS: 0, rate: r), [0]);
    });

    test('the next and the previous mark, half a frame of slack', () {
      final m = marksOf(inS: 2, outS: 8, duration: 10, rate: r);
      expect(markFrom(m, 0, forward: true, rate: r), 2);
      expect(markFrom(m, 2.01, forward: true, rate: r), 7.96, reason: 'on the in point (within half a frame): the next one');
      expect(markFrom(m, 5, forward: false, rate: r), 2);
      expect(markFrom(m, 2.01, forward: false, rate: r), 0);
      expect(markFrom(m, 9.96, forward: true, rate: r), isNull);
      expect(markFrom(m, 0, forward: false, rate: r), isNull);
    });

    test('an in point at or after the out point is refused', () {
      expect(marksProblem(5, 4), isNotNull);
      expect(marksProblem(5, 5), isNotNull);
      expect(marksProblem(4, 5), isNull);
      expect(marksProblem(null, 5), isNull);
    });
  });

  group('the program (what the audience sees): seek keys', () {
    final show = Show(items: const [ShowItem(id: 'a', film: 'a.mkv'), ShowItem(id: 'b', film: 'b.mkv')]);
    final lead = computeLead(show.sync);
    PlayerState st({Output output = Output.film, bool paused = true, bool ended = false, int? armed}) => PlayerState(
        engine: const EngineStatus(EngineHealth.ready),
        show: show,
        output: output,
        itemIndex: output == Output.film ? 0 : null,
        paused: paused,
        ended: ended,
        armedIndex: armed,
        lead: lead);
    const rehearsal = ProgramContext(rehearsalLayout: true);
    const showLayout = ProgramContext();

    test('only a stopped film, never armed, in the Rehearsal or Setup layout or a --rehearsal run', () {
      expect(programSeekRefusal(st(), rehearsal), isNull);
      expect(programSeekRefusal(st(ended: true, paused: true), rehearsal), isNull, reason: 'held on its last frame');
      expect(programSeekRefusal(st(), const ProgramContext(rehearsalRun: true)), isNull);
      expect(programSeekRefusal(st(paused: false), rehearsal)!.code, 'viewer.program_playing',
          reason: 'a frame step would pause the film the audience watches');
      expect(programSeekRefusal(st(armed: 0), rehearsal)!.code, 'viewer.program_armed');
      expect(programSeekRefusal(st(), showLayout)!.code, 'viewer.program_show_layout', reason: 'never in the Show layout');
      expect(programSeekRefusal(st(output: Output.holding), rehearsal)!.code, 'viewer.program_no_film');
    });

    test('the seek actions are the ones that move the position', () {
      expect(programSeekActions, containsAll([ViewerAction.frameBack, ViewerAction.toEnd, ViewerAction.goToIn]));
      expect(programSeekActions, isNot(contains(ViewerAction.stop)));
      expect(programSeekActions, isNot(contains(ViewerAction.clearIn)), reason: 'clearing a point never moves the film');
    });
  });

  group('the projector window (one screen)', () {
    DisplayInfo d(int i, {bool primary = false, int left = 0}) =>
        DisplayInfo(index: i, device: r'\\.\DISPLAY' '${i + 1}', left: left, top: 0, right: left + 1920, bottom: 1080, primary: primary);
    const p = ProjectorConfig(screen: 1);

    test('full screen only on an extended second display', () {
      expect(placeProjector(p, [d(0, primary: true), d(1, left: 1920)]), const ProjectorPlacement.fullScreen());
      expect(placeProjector(p, null).fullScreen, isTrue, reason: 'the displays could not be read: as the show says');
    });

    test('one display, no screen, a wrong screen, duplicated, the main display: a window, with the reason', () {
      for (final (ds, cfg, code) in [
        ([d(0, primary: true)], p, 'projector.why_one'),
        ([d(0, primary: true), d(1, left: 1920)], const ProjectorConfig(), 'projector.why_no_screen'),
        ([d(0, primary: true), d(1, left: 1920)], const ProjectorConfig(screen: 2), 'projector.why_out_of_range'),
        ([d(0, primary: true), d(1)], p, 'projector.why_duplicate'),
        ([d(0, left: 1920), d(1, primary: true)], p, 'projector.why_primary'),
      ]) {
        final pl = placeProjector(cfg, ds);
        expect(pl.fullScreen, isFalse, reason: code);
        expect(pl.oneScreen, isTrue, reason: code);
        expect(pl.note!.args['why'], code);
        expect(pl.note!.en, contains('Shift+F11'));
      }
    });

    test('a show that asks for a window (rehearsal) stays one', () {
      final pl = placeProjector(const ProjectorConfig(screen: 1, fullscreen: false), [d(0, primary: true), d(1, left: 1920)]);
      expect(pl.fullScreen, isFalse);
      expect(pl.note, isNull);
    });

    test('mpv\'s arguments: a window on the main display, not on top, its keys on', () {
      final one = buildMpvArgs(const MpvLaunchConfig(ipcPath: 'x', projector: p, oneScreen: true));
      expect(one, isNot(contains('--fullscreen')));
      expect(one, isNot(contains('--ontop')));
      expect(one, isNot(contains('--screen=1')));
      expect(one, contains('--geometry=960x540+40+40'));
      expect(one, contains('--input-vo-keyboard=yes'));
      expect(one, contains('--focus-on=never'));
      final two = buildMpvArgs(const MpvLaunchConfig(ipcPath: 'x', projector: p));
      expect(two, containsAll(['--fullscreen', '--ontop', '--border=no', '--screen=1', '--fs-screen=1', '--input-vo-keyboard=no']));
    });
  });

  group('the source viewer\'s sound', () {
    const hub = AudioEndpoint(id: 'wasapi/{hub}', name: 'Speakers (Auracast Hub 4ch)', usbId: '303A:8205', active: true);
    const speakers = AudioEndpoint(id: 'wasapi/{spk}', name: 'Speakers (Realtek(R) Audio)', active: true);
    const phones = AudioEndpoint(id: 'wasapi/{hp}', name: 'Headphones (Realtek(R) Audio)', active: true);
    const off = AudioEndpoint(id: 'wasapi/{off}', name: 'Headphones (USB)', active: false);
    const tv = AudioEndpoint(id: 'wasapi/{tv}', name: 'EPSON PJ (Intel(R) Display Audio)', active: true);

    test('never the hub\'s card, never the show\'s device; headphones first', () {
      expect(sourceSoundDevice([hub, speakers, phones, off])!.id, phones.id);
      expect(sourceSoundDevice([hub, speakers])!.id, speakers.id);
      expect(sourceSoundDevice([hub, off]), isNull, reason: 'only the hub: silent');
      expect(sourceSoundDevice([hub, tv], showDevice: tv.id), isNull);
      expect(sourceSoundDevice([const AudioEndpoint(id: 'x', name: 'Auracast thing', active: true)]), isNull);
    });

    test('mpv\'s arguments: shared, an explicit device or none, no picture without a window, below normal', () {
      final a = buildSourceMpvArgs(const SourceLaunch(ipcPath: 'p', wid: 1234, audioDevice: 'wasapi/{hp}'));
      expect(a, containsAll(['--wid=1234', '--audio-exclusive=no', '--ao=wasapi', '--audio-device=wasapi/{hp}', '--aid=no', '--pause', '--hwdec=auto-safe']));
      expect(a, isNot(contains('--fullscreen')));
      expect(a.where((x) => x.startsWith('--screen')), isEmpty);
      final b = buildSourceMpvArgs(const SourceLaunch(ipcPath: 'p'));
      expect(b, containsAll(['--vo=null', '--ao=null']));
    });
  });
}
