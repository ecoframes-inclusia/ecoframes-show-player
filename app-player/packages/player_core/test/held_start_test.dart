// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.56.3 (F08 and F07, our cards of 2026-11-18; walkthrough findings F07, F08): a film that was to start by itself
/// (the end action `next`, Play, PLAY NOW) and was held paused at its start by the sound check now says so
/// ([PlayerState.startHeld], the `auto_start_held` event, its reason the first alarm); the sound check's problems are one
/// alarm per cause ([audioAlarmsOf]: Inclusia's card not found, with the output's format and mpv's conversion under its
/// Details; the log keeps every problem).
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
  late List<ShowEvent> events;
  final sep = Platform.pathSeparator;

  String f(String name) => '${dir.path}$sep$name';

  Show show({List<EndAction> ends = const [EndAction.next, EndAction.cueNext, EndAction.hold]}) => Show(
        title: 'test',
        audio: const AudioConfig(output: AudioOutput.none, channels: 4),
        sync: const SyncConfig(presentationMs: 500, projectorLagMs: 60),
        holdingPicture: 'holding.png',
        baseDir: dir.path,
        items: [
          for (var i = 0; i < ends.length; i++) ShowItem(id: 'i$i', title: 'Film $i', film: 'film$i.mkv', endAction: ends[i]),
        ],
      );

  Future<void> start(Show s) async {
    engine = ShowEngine(show: s, audioCheckTimeout: const Duration(milliseconds: 300));
    events = [];
    engine.events.listen(events.add);
    await engine.bind(ipc, reattached: false);
    await settle();
  }

  const bad = {'samplerate': 44100, 'channels': 'stereo', 'channel-count': 2, 'format': 'floatp'};
  const good = {'samplerate': 48000, 'channels': 'quad', 'channel-count': 4, 'format': 's16'};

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('held_start_test');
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

  test('the end action next: the next film held by a failed sound check says so (state, log), and Play starts it', () async {
    await start(show());
    await engine.cue(0);
    await settle();
    await engine.play();
    await settle();
    expect(mpv.playing, isTrue);
    expect(engine.state.startHeld, isNull);
    // the next film's sound check fails (the walkthrough: no Inclusia card)
    mpv.audioOut = Map.of(bad);
    mpv.advance(100);
    await settle(20);
    expect(engine.state.itemIndex, 1);
    expect(mpv.playing, isFalse, reason: 'held, as before');
    final h = engine.state.startHeld;
    expect(h, isNotNull, reason: 'and now it says so');
    expect(h!.title, 'Film 1');
    expect(h.how, 'auto');
    expect(h.why.code, 'audio.format');
    final e = events.where((e) => e.type == ShowEvent.autoStartHeld).single;
    expect(e.item, 1);
    expect(e.data['code'], 'audio.format');
    expect(e.data['title'], 'Film 1');
    expect((e.data['problems']! as List).length, greaterThanOrEqualTo(1));
    // Play starts it anyway; the held start is over
    mpv.audioOut = Map.of(good);
    await engine.playPause();
    await settle();
    expect(mpv.playing, isTrue);
    expect(engine.state.startHeld, isNull);
    await engine.playPause();
    await settle();
    expect(engine.state.paused, isTrue);
    expect(engine.state.startHeld, isNull, reason: 'a pause later is no held start');
  });

  test('a film started with Play and a clean sound check: nothing held; another film loaded clears a held one', () async {
    await start(show());
    mpv.audioOut = Map.of(bad);
    await engine.play();
    await settle(20);
    expect(engine.state.startHeld?.title, 'Film 0');
    mpv.audioOut = Map.of(good);
    await engine.cue(2);
    await settle(20);
    expect(engine.state.itemIndex, 2);
    expect(engine.state.startHeld, isNull, reason: 'cued without play: nothing was to start');
    expect(events.where((e) => e.type == ShowEvent.autoStartHeld), hasLength(1));
  });

  group('audioAlarmsOf (F07): one alarm per cause', () {
    const card = Msg('audio.no_hub_card', "Inclusia's USB sound card was not found: ...", {
      'details': ['no audio.device in the show file'],
    });
    const format = Msg('audio.format', 'the output is 44100 Hz stereo 2ch s16, not 48000 Hz quad 4ch s16');
    const converts = Msg('audio.converts', 'mpv converts the audio: decoded 48000 Hz -> output 44100 Hz');
    const muted = Msg('audio.muted', 'muted');

    test("Inclusia's card not found: the format and the conversion under its Details; other causes stay", () {
      final a = audioAlarmsOf([card, format, converts, muted]);
      expect(a.map((m) => m.code), ['audio.no_hub_card', 'audio.muted']);
      expect(a.first.en, card.en);
      expect(a.first.args['details'], ['no audio.device in the show file', format.en, converts.en]);
    });

    test('the format and the conversion: one cause, the conversion under the format', () {
      final a = audioAlarmsOf([format, converts]);
      expect(a.map((m) => m.code), ['audio.format']);
      expect(a.single.args['details'], [converts.en]);
    });

    test('nothing to fold: the same list', () {
      expect(audioAlarmsOf([muted]), [muted]);
      expect(audioAlarmsOf(const []), isEmpty);
      expect(audioAlarmsOf([card]).single.args['details'], ['no audio.device in the show file']);
    });

    test("the card's alarm in plain words: the cause, what it means, what to do", () async {
      await start(show());
      mpv.props['current-ao'] = 'wasapi';
      await engine.cue(0);
      await settle();
      const lead = LeadInfo(leadMs: 440, tMs: 500, tFromHub: false, lagMs: 60);
      final p = await checkAudio(ipc, const AudioConfig(), lead, timeout: const Duration(milliseconds: 200));
      final m = p.single;
      expect(m.en, contains("plays on this laptop's own sound"));
      expect(m.en, contains('the headphones and the phones get nothing'));
      expect(m.en, contains("Connect Inclusia's USB cable, then cue the film again"));
      expect((m.args['details']! as List).single, contains('no audio.device in the show file'));
    });
  });
}
