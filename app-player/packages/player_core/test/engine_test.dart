// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_mpv.dart';
import 'load_wait.dart';

void main() {
  late Directory dir;
  late FakeMpv mpv;
  late MpvIpc ipc;
  late ShowEngine engine;
  final sep = Platform.pathSeparator;

  String f(String name) => '${dir.path}$sep$name';

  Show show({
    List<EndAction> ends = const [EndAction.next, EndAction.cueNext, EndAction.hold],
    bool holding = true,
    bool keepsSound = true,
    int channels = 4,
  }) =>
      Show(
        title: 'test',
        audio: AudioConfig(output: AudioOutput.none, channels: channels),
        sync: const SyncConfig(presentationMs: 500, projectorLagMs: 60),
        holdingPicture: holding ? 'holding.png' : null,
        blackoutKeepsSound: keepsSound,
        baseDir: dir.path,
        items: [
          for (var i = 0; i < ends.length; i++) ShowItem(id: 'i$i', film: 'film$i.mkv', endAction: ends[i]),
        ],
      );

  Future<void> start(Show s, {bool reattached = false}) async {
    engine = ShowEngine(show: s, audioCheckTimeout: const Duration(milliseconds: 300));
    await engine.bind(ipc, reattached: reattached);
    await settle();
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('engine_test');
    for (final n in ['film0.mkv', 'film1.mkv', 'film2.mkv', 'holding.png']) {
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

  test('a fresh mpv shows the holding picture; without one it stays black', () async {
    await start(show());
    expect(engine.state.output, Output.holding);
    expect(mpv.props['path'], f('holding.png'));
    expect(mpv.lastCommand('set_property')?.sublist(1), isNotNull);
    await engine.dispose();
    mpv = FakeMpv();
    ipc = MpvIpc(mpv.connect());
    await start(show(holding: false));
    expect(engine.state.output, Output.black);
    expect(mpv.props['idle-active'], true);
  });

  test('P11k: an idle from before a quick cue (Stop to black, then cue at once) does not lose the film', () async {
    await start(show(holding: false));
    expect(engine.state.output, Output.black);
    // mpv answers the loadfile late (a loaded PC); its idle from before the cue comes in meanwhile.
    mpv.slowCommands['loadfile'] = const Duration(milliseconds: 300);
    final cue = engine.cue(1);
    await settle();
    expect(engine.state.output, Output.film);
    mpv.notifyProperty('idle-active', true);
    await settle();
    expect(engine.state.output, Output.film, reason: 'the stale idle is not taken as the film stopping');
    expect(engine.state.itemIndex, 1);
    await cue;
    await settle();
    expect(engine.state.output, Output.film);
    expect(engine.state.itemIndex, 1);
    expect(engine.state.duration, isNotNull, reason: 'loaded');
    // After mpv's answer an idle counts again: the film is gone.
    mpv.notifyProperty('idle-active', true);
    await settle();
    expect(engine.state.output, Output.black);
  });

  test('cue loads paused on the first frame with the lead as a negative audio-delay', () async {
    await start(show());
    await engine.cue(0);
    await settle();
    final s = engine.state;
    expect(s.output, Output.film);
    expect(s.itemIndex, 0);
    expect(s.paused, isTrue);
    expect(s.locked, isTrue);
    expect(s.filmPlaying, isFalse);
    expect(mpv.props['audio-delay'], -0.44);
    expect(mpv.lastCommand('loadfile'), ['loadfile', f('film0.mkv'), 'replace', -1, {'vf': 'lavfi=[select=gte(t\\,-0.001),setpts=if(eq(PTS\\,STARTPTS)\\,PTS-0.440/TB\\,PTS)]', 'end': 'none', 'aid': '1', 'sub-delay': '0', 'secondary-sub-delay': '0'}],
        reason: '0.57.8: the lead''s hold (lead_hold_test.dart)');
    expect(mpv.props['user-data/ecoframes/item'], '0');
    expect(s.appliedLead?.leadMs, 440);
    expect(s.rate, FrameRate.fps25);
    expect(s.timecode, '00:00:00:00');
    expect(s.remaining, 10);
    expect(s.alarms, isEmpty, reason: 'the audio checks pass: ${s.alarms}');
  });

  test('in and out points and the audio track go as per-file options', () async {
    final s = show();
    await start(s.copyWith(items: [
      const ShowItem(id: 'a', film: 'film0.mkv', inS: 5, outS: 7.5, aid: 2),
    ]));
    await engine.cue(0);
    await settle();
    final opts = mpv.lastCommand('loadfile')![4] as Map;
    expect(opts['start'], '4.56', reason: '0.57.8: the lead (0.44 s) before the in point; its frame held (lead_hold_engine_test.dart)');
    expect(opts['end'], '7.5');
    expect(opts['aid'], '2');
    expect(opts.containsKey('sub-files'), isFalse, reason: 'no subtitles: none loaded (subtitles_engine_test.dart)');
    expect(engine.state.position, 5);
    expect(engine.state.remaining, 2.5);
  });

  test('play, the timecode moves, pause', () async {
    await start(show());
    await engine.cue(0);
    await settle();
    await engine.play();
    await settle();
    expect(engine.state.filmPlaying, isTrue);
    mpv.advance(1.5);
    await settle();
    expect(engine.state.timecode, '00:00:01:12');
    expect(engine.needsConfirmation(PlayerAction.playPause), isTrue, reason: '0.49.0 (item 29): Pause asks during a film');
    expect(engine.needsConfirmation(PlayerAction.stopToBlack), isTrue);
    expect(engine.needsConfirmation(PlayerAction.blackout), isFalse, reason: 'BLACKOUT never asks');
    await engine.pause();
    await settle();
    expect(engine.state.paused, isTrue);
    expect(engine.needsConfirmation(PlayerAction.stopToBlack), isFalse);
    expect(engine.needsConfirmation(PlayerAction.playPause), isFalse, reason: 'resuming a paused film does not ask');
  });

  test('Play with nothing loaded cues the selected item and starts it once the checks pass', () async {
    await start(show());
    engine.select(1);
    await engine.play();
    await settle(20);
    expect(engine.state.itemIndex, 1);
    expect(mpv.playing, isTrue);
  });

  test('a failed audio check does not start the film', () async {
    await start(show());
    mpv.audioOut = {'samplerate': 44100, 'channels': 'stereo', 'channel-count': 2, 'format': 'floatp'};
    await engine.play();
    await settle(20);
    expect(mpv.playing, isFalse);
    expect(engine.state.alarms.map((a) => a.en), contains('the output is 44100 Hz stereo 2ch floatp, not 48000 Hz quad 4ch s16'));
  });

  test('audio check: the hub without audio.device is an alarm; with one it passes', () async {
    await start(show());
    mpv.props['current-ao'] = 'wasapi';
    await engine.cue(0);
    await settle();
    const lead = LeadInfo(leadMs: 440, tMs: 500, tFromHub: false, lagMs: 60);
    final without = await checkAudio(ipc, const AudioConfig(), lead, timeout: const Duration(milliseconds: 200));
    expect(without.single.en, startsWith("Inclusia's USB sound card was not found"));
    expect(without.single.code, 'audio.no_hub_card');
    final withDevice = await checkAudio(ipc, const AudioConfig(device: 'wasapi/{x}'), lead);
    expect(withDevice, isEmpty);
  });

  test("0.42.1: the audio check of a laptop output: stereo through its own filter is right; another filter or layout is not", () async {
    await start(show());
    mpv.props['current-ao'] = 'wasapi';
    const audio = AudioConfig(output: AudioOutput.laptop, device: 'wasapi/{hp}');
    mpv.audioOut = {'samplerate': 44100, 'channels': 'stereo', 'channel-count': 2, 'format': 'float'};
    mpv.props['af'] = [
      {'name': 'lavfi', 'label': laptopFilterLabel, 'enabled': true}
    ];
    await engine.cue(0);
    await settle();
    const lead = LeadInfo(leadMs: 440, tMs: 500, tFromHub: false, lagMs: 60);
    expect(await checkAudio(ipc, audio, lead), isEmpty, reason: 'converted and filtered by design, never the kit');
    mpv.props['af'] = [
      {'name': 'lavfi', 'label': laptopFilterLabel},
      {'name': 'lavfi', 'label': 'other'}
    ];
    expect((await checkAudio(ipc, audio, lead)).map((m) => m.code), ['audio.filters']);
    mpv.props['af'] = [
      {'name': 'lavfi', 'label': laptopFilterLabel}
    ];
    mpv.audioOut = {'samplerate': 48000, 'channels': 'quad', 'channel-count': 4, 'format': 's16'};
    await engine.cue(1);
    await settle();
    expect((await checkAudio(ipc, audio, lead)).map((m) => m.code), ['audio.laptop_layout']);
    // The laptop's own filter on Inclusia's card is a filter like any other.
    mpv.props['af'] = [
      {'name': 'lavfi', 'label': laptopFilterLabel}
    ];
    expect((await checkAudio(ipc, const AudioConfig(device: 'wasapi/{x}'), lead)).map((m) => m.code), contains('audio.filters'));
  });

  test('P11r audio check on the 16-channel card: s32 in its named layout; unknown16 in is a relabel, other layouts convert', () async {
    await start(show());
    mpv.props['current-ao'] = 'wasapi';
    const audio = AudioConfig(channels: 16, device: 'wasapi/{x}');
    mpv.audioOut = {'samplerate': 48000, 'channels': layout16, 'channel-count': 16, 'format': 's32'};
    mpv.audioIn = {'samplerate': 48000, 'channels': 'unknown16', 'channel-count': 16, 'format': 's32'};
    await engine.cue(0);
    await settle();
    const lead = LeadInfo(leadMs: 440, tMs: 500, tFromHub: false, lagMs: 60);
    expect(await checkAudio(ipc, audio, lead), isEmpty);
    // The 16-bit format of the smaller cards is wrong here.
    mpv.audioOut = {...mpv.audioOut!, 'format': 's16'};
    mpv.audioIn = null;
    await engine.cue(1);
    await settle();
    final p = await checkAudio(ipc, audio, lead);
    expect(p.map((m) => m.code), contains('audio.format'));
    expect(p.firstWhere((m) => m.code == 'audio.format').en, endsWith('not 48000 Hz $layout16 16ch s32'));
    // A real 16-channel remix (other positions) is still a conversion.
    mpv.audioOut = {'samplerate': 48000, 'channels': layout16, 'channel-count': 16, 'format': 's32'};
    mpv.audioIn = {'samplerate': 48000, 'channels': 'hexadecagonal', 'channel-count': 16, 'format': 's32'};
    await engine.cue(0);
    await settle();
    expect((await checkAudio(ipc, audio, lead)).map((m) => m.code), ['audio.converts']);
  });

  group('end actions', () {
    Future<void> playToEnd(int index) async {
      await engine.cue(index);
      await settle();
      await engine.play();
      await settle();
      mpv.advance(100);
      await settle(20);
    }

    test('next: the next item starts at once', () async {
      await start(show());
      await playToEnd(0);
      expect(engine.state.itemIndex, 1);
      expect(mpv.props['path'], f('film1.mkv'));
      expect(mpv.playing, isTrue);
    });

    test('0.54.1 (P25): next on the 16-channel card with a WavPack master (decoded s32p): the next item starts at once', () async {
      // 0.54.0 (bench 2026-11-11): the audio check called planar -> interleaved a conversion and held the start
      await start(show(channels: 16));
      mpv.audioOut = {'samplerate': 48000, 'channels': layout16, 'channel-count': 16, 'format': 's32'};
      mpv.audioIn = {'samplerate': 48000, 'channels': layout16, 'channel-count': 16, 'format': 's32p'};
      await playToEnd(0);
      expect(engine.state.itemIndex, 1);
      expect(engine.state.alarms.map((a) => a.code), isNot(contains('audio.converts')));
      expect(mpv.playing, isTrue);
      // the same cue_next still waits
      mpv.advance(100);
      await settle(20);
      expect(engine.state.itemIndex, 2);
      expect(mpv.playing, isFalse);
    });

    test('0.54.1 (P25): the audio check: planar to interleaved of the same format passes; another format still converts', () async {
      await start(show(channels: 16));
      mpv.props['current-ao'] = 'wasapi';
      const audio = AudioConfig(channels: 16, device: 'wasapi/{x}');
      const lead = LeadInfo(leadMs: 440, tMs: 500, tFromHub: false, lagMs: 60);
      mpv.audioOut = {'samplerate': 48000, 'channels': layout16, 'channel-count': 16, 'format': 's32'};
      mpv.audioIn = {'samplerate': 48000, 'channels': layout16, 'channel-count': 16, 'format': 's32p'};
      await engine.cue(0);
      await settle();
      expect(await checkAudio(ipc, audio, lead), isEmpty);
      mpv.audioIn = {...mpv.audioIn!, 'format': 'floatp'};
      await engine.cue(1);
      await settle();
      expect((await checkAudio(ipc, audio, lead)).map((m) => m.code), ['audio.converts']);
      expect([for (final x in ['s32p', 's16p', 'floatp', 's32', 'float', null]) packedFormat(x)], ['s32', 's16', 'float', 's32', 'float', null]);
    });

    test('cue_next: the next item waits on its first frame', () async {
      await start(show());
      await playToEnd(1);
      expect(engine.state.itemIndex, 2);
      expect(engine.state.paused, isTrue);
      expect(mpv.playing, isFalse);
      expect(engine.state.position, 0);
    });

    test('hold: the last frame stays, unlocked', () async {
      await start(show());
      await playToEnd(2);
      expect(engine.state.output, Output.film);
      expect(engine.state.ended, isTrue);
      expect(engine.state.locked, isFalse);
      expect(mpv.props['path'], f('film2.mkv'));
    });

    test('black and holding', () async {
      await start(show(ends: [EndAction.black, EndAction.holding]));
      await playToEnd(0);
      expect(engine.state.output, Output.black);
      expect(mpv.props['idle-active'], true);
      await playToEnd(1);
      expect(engine.state.output, Output.holding);
      expect(mpv.props['path'], f('holding.png'));
    });

    test('next after the last item acts as holding; holding without a picture is black', () async {
      await start(show(ends: [EndAction.next]));
      await playToEnd(0);
      expect(engine.state.output, Output.holding);
      await engine.dispose();
      mpv = FakeMpv();
      ipc = MpvIpc(mpv.connect());
      await start(show(ends: [EndAction.holding], holding: false));
      await playToEnd(0);
      expect(engine.state.output, Output.black);
    });

    test('a missing next film: alarm, then black', () async {
      await start(show());
      await File(f('film1.mkv')).delete();
      await playToEnd(0);
      expect(engine.state.output, Output.black);
      expect(engine.state.alarms.join(), contains('Film not found'));
    });

    test('the end action runs once per film', () async {
      await start(show(ends: [EndAction.hold]));
      await playToEnd(0);
      final loads = mpv.commands.where((c) => c[0] == 'loadfile').length;
      mpv.props['eof-reached'] = false;
      mpv.advance(1);
      await settle();
      expect(mpv.commands.where((c) => c[0] == 'loadfile').length, loads);
    });
  });

  test('Next cues the item after the last one played, also from the holding picture', () async {
    await start(show(ends: [EndAction.holding, EndAction.hold, EndAction.hold]));
    await engine.cue(0);
    await engine.showHolding();
    await settle();
    expect(engine.state.nextIndex, 1);
    await engine.next();
    await settle();
    expect(engine.state.itemIndex, 1);
    expect(mpv.playing, isFalse);
    await engine.cue(2);
    await settle();
    await expectLater(engine.next(), throwsA(isA<EngineRefused>()));
  });

  test('stop to black', () async {
    await start(show());
    await engine.cue(0);
    await engine.stopToBlack();
    await settle();
    expect(engine.state.output, Output.black);
    expect(engine.state.locked, isFalse);
    expect(mpv.props['idle-active'], true);
  });

  group('blackout', () {
    test('keeping the sound: vid=no and no subtitles, the film runs on; lifting it does not pause', () async {
      await start(show());
      await engine.cue(0);
      await settle();
      await engine.play();
      await settle();
      await engine.setBlackout(true);
      await settle();
      expect(mpv.props['vid'], 'no');
      expect(mpv.props['sub-visibility'], false);
      expect(mpv.props['secondary-sub-visibility'], false);
      expect(mpv.playing, isTrue);
      expect(mpv.props['user-data/ecoframes/blackout'], 'sound');
      expect(engine.state.blackout, isTrue);
      mpv.advance(1);
      await engine.setBlackout(false);
      await settle();
      expect(mpv.props['vid'], 1, reason: "the film's own track, by its id (P2)");
      expect(mpv.shownVideo, 1);
      expect(mpv.props['sub-visibility'], true);
      expect(mpv.playing, isTrue);
      expect(engine.state.blackout, isFalse);
    });

    test('stopping the sound pauses; lifting it leaves the film paused', () async {
      await start(show());
      await engine.cue(0);
      await settle();
      await engine.play();
      await settle();
      await engine.toggleBlackout(keepSound: false);
      await settle();
      expect(mpv.props['vid'], 'no');
      expect(mpv.playing, isFalse);
      expect(engine.state.blackoutSilent, isTrue);
      await engine.toggleBlackout(keepSound: false);
      await settle();
      expect(mpv.props['vid'], 1);
      expect(mpv.playing, isFalse);
    });

    test('the show\'s default: blackout_keeps_sound false', () async {
      await start(show(keepsSound: false));
      await engine.cue(0);
      await settle();
      await engine.play();
      await settle();
      await engine.toggleBlackout();
      await settle();
      expect(mpv.playing, isFalse);
    });

    test('stays on across loads and holding, and on a new mpv', () async {
      await start(show());
      await engine.setBlackout(true);
      await engine.cue(0);
      await settle();
      expect(mpv.props['vid'], 'no');
      await engine.showHolding();
      await settle();
      expect(mpv.props['vid'], 'no');
      // mpv crashed and the supervisor started a new one: black stays.
      final mpv2 = FakeMpv();
      await engine.bind(MpvIpc(mpv2.connect()), reattached: false);
      await settle();
      expect(mpv2.props['vid'], 'no');
      expect(engine.state.blackout, isTrue);
    });
  });

  test('output lock: refuses output changes and another show while a film is loaded', () async {
    await start(show());
    await engine.changeOutputs(() async {});
    await engine.cue(0);
    await settle();
    await expectLater(engine.changeOutputs(() async {}),
        throwsA(isA<EngineRefused>().having((e) => e.reason, 'reason', startsWith('OUTPUT LOCKED'))));
    await expectLater(engine.loadShow(show()), throwsA(isA<EngineRefused>()));
    await engine.stopToBlack();
    await engine.loadShow(show(holding: false));
    await settle();
    expect(engine.state.output, Output.black);
  });

  test('the hub\'s T changes the lead for the next film only', () async {
    await start(show());
    await engine.cue(0);
    await settle();
    engine.setHubPresentationMs(700);
    expect(engine.state.lead.leadMs, 640);
    expect(engine.state.appliedLead?.leadMs, 440);
    expect(engine.state.leadChangesNextFilm, isTrue);
    expect(mpv.props['audio-delay'], -0.44, reason: 'never during a film');
    await engine.next();
    await settle();
    expect(mpv.props['audio-delay'], -0.64);
    engine.setHubPresentationMs(null);
    expect(engine.state.lead.leadMs, 440);
  });

  test('a film mpv cannot open: alarm and black', () async {
    await start(show());
    mpv.failing.add(f('film0.mkv'));
    await engine.cue(0);
    await settle();
    expect(engine.state.output, Output.black);
    expect(engine.state.alarms.join(), contains('could not play'));
  });

  test('reattach: reads what mpv shows and changes nothing', () async {
    await start(show());
    await engine.cue(1);
    await settle();
    await engine.play();
    await settle();
    mpv.advance(3);
    await engine.setBlackout(true);
    await settle();
    await engine.dispose();
    final commandsBefore = mpv.commands.length;
    // The app restarts: a new connection to the same mpv.
    final ipc2 = MpvIpc(mpv.connect());
    engine = ShowEngine(show: show());
    await engine.bind(ipc2, reattached: true);
    await settle();
    final s = engine.state;
    expect(s.output, Output.film);
    expect(s.itemIndex, 1);
    expect(s.paused, isFalse);
    // BLACKOUT cut the picture of the playing film: mpv's time-pos follows the sound, ahead by the
    // lead (the real mpv steps; this fake does not), and the shift is remembered in mpv (P2).
    expect(s.position, closeTo(3 - 0.44, 1e-9));
    expect(mpv.props['user-data/ecoframes/posshift'], '-0.44');
    expect(s.blackout, isTrue);
    expect(s.appliedLead?.leadMs, 440);
    final changed = mpv.commands.skip(commandsBefore).where((c) => c[0] != 'get_property' && c[0] != 'observe_property');
    expect(changed, isEmpty, reason: 'a reattach sends no changes: $changed');
  });

  test('reattach: the film reaches its end while the app reads mpv back: its end is still handled (P8)', () async {
    await start(show());
    await engine.cue(1);
    await settle();
    await engine.play();
    await settle();
    mpv.advance(3);
    await engine.dispose();
    // The app restarts; the film ends just after the read-back asked whether it had (eof-reached:
    // false), before the film counted as loaded: that change was let go before P8.
    var once = false;
    mpv.onGet = (p) {
      if (p == 'audio-delay' && !once) {
        once = true;
        mpv.advance(100);
      }
    };
    engine = ShowEngine(show: show());
    final events = <String>[];
    engine.events.listen((e) => events.add(e.type));
    await engine.bind(MpvIpc(mpv.connect()), reattached: true);
    await settle();
    expect(once, isTrue);
    expect(events, contains(ShowEvent.ended), reason: 'the end handled: $events');
  });

  test('the audio check waits for the decoded format: mpv knows the output first (P8, the 4-hour soak)', () async {
    await start(show());
    // The first reads of audio-params after the load: none yet, as mpv answered once on a busy PC.
    Object? saved;
    var reads = 0;
    mpv.onGet = (p) {
      if (p != 'audio-params') return;
      reads++;
      if (reads == 1) saved = mpv.props['audio-params'];
      if (reads <= 2) {
        mpv.props['audio-params'] = null;
      } else if (saved != null) {
        mpv.props['audio-params'] = saved;
      }
    };
    await engine.cue(1, play: true);
    await settle();
    await until(() => reads > 2, 'the third read of audio-params');
    await settle();
    expect(reads, greaterThan(2));
    expect(engine.state.alarms.map((a) => a.code), isNot(contains('audio.converts')));
    expect(engine.state.filmPlaying, isTrue, reason: 'a good film starts by itself');
  });

  test('reattach to a file that is not in the show: alarm', () async {
    await start(show());
    await engine.cue(0);
    await settle();
    await engine.dispose();
    engine = ShowEngine(show: show().copyWith(items: [const ShowItem(id: 'x', film: 'other.mkv')]));
    await engine.bind(MpvIpc(mpv.connect()), reattached: true);
    await settle();
    expect(engine.state.itemIndex, isNull);
    expect(engine.state.alarms.join(), contains('not in this show'));
  });

  test('mpv lost: black and an alarm', () async {
    await start(show());
    await engine.cue(0);
    await settle();
    engine.setEngineStatus(const EngineStatus(EngineHealth.lost, message: 'ENGINE STOPPED: mpv ended'));
    expect(engine.state.output, Output.black);
    expect(engine.state.alarms.map((a) => a.en), contains('ENGINE STOPPED: mpv ended'));
    expect(() => engine.state.locked, returnsNormally);
  });
}
