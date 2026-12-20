// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.46.1 (P12r; our kit test S4 of 2026-10-25): after an Inclusia restart mpv's `ao-reload` found no output
/// to reload (mpv had closed it on the lost device) and the film went on without sound. [HubRestartWatch] now asks
/// mpv about its output after the reopen ([MpvSoundNow]); none: the film's audio selected again
/// ([ShowEngine.reinitSound]); still none: mpv again on the card under the film ([ShowEngine.restartForSound]) and the
/// film resumed 5 s back by the old rule (else offered). The watch on a fake clock (no wall-time margins), the
/// engine on a fake mpv that loses its output with the card, and both together.
library;

import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_mpv.dart';

const _lead = LeadInfo(leadMs: 0, tMs: 0, tFromHub: false, lagMs: 0);
const _show = Show(items: [
  ShowItem(id: 'a', film: 'a.mkv', title: 'Film A'),
  ShowItem(id: 'b', film: 'b.mkv', title: 'Film B'),
]);

const _hubAgain = AudioEndpoint(id: 'wasapi/{hub16-new}', name: 'Speakers (Inclusia Hub 16ch)', usbId: '303A:8206', active: true);
const _jack = AudioEndpoint(id: 'wasapi/{jack}', name: 'Speakers (Realtek(R) Audio)', active: true, isDefault: true, mixChannels: 2);

const _audio = AudioConfig(output: AudioOutput.hub, device: 'wasapi/{hub16}', channels: 16, deviceName: 'Inclusia Hub 16ch');
const _ready = EngineStatus(EngineHealth.ready);

PlayerState _black() => const PlayerState(engine: _ready, show: _show, lead: _lead);
PlayerState _playing(double at, {bool paused = false}) =>
    PlayerState(engine: _ready, show: _show, lead: _lead, output: Output.film, itemIndex: 0, started: true, paused: paused, position: at);

const _noOutput = MpvSoundNow(device: 'wasapi/{hub16-new}');
const _output = MpvSoundNow(
    ao: 'wasapi', device: 'wasapi/{hub16-new}', params: {'samplerate': 48000, 'channel-count': 16, 'format': 's32', 'channels': 'unknown16'});

void main() {
  group('the watch (fake clock)', () {
    final t0 = DateTime.utc(2026, 10, 25, 8, 41);
    DateTime at(num s) => t0.add(Duration(milliseconds: (s * 1000).round()));

    List<HubRestartStep> look(HubRestartWatch w, List<AudioEndpoint> eps, num s,
            {PlayerState? st, bool mpvReady = true, AudioConfig? mpvAudio = _audio, MpvSoundNow? sound}) =>
        w.look(eps, audio: _audio, st: st ?? _black(), mpvReady: mpvReady, mpvAudio: mpvAudio, now: at(s), mpvSound: sound);

    T one<T>(List<HubRestartStep> steps) => steps.whereType<T>().single;
    List<HubRestartLog> logs(List<HubRestartStep> steps, String what) => steps.whereType<HubRestartLog>().where((l) => l.what == what).toList();

    /// The card gone during a playing film (mpv kept running) and back 2 s later (as on the kit: 08:41:28 to :30).
    HubRestartWatch goneAndBack() {
      final w = HubRestartWatch();
      look(w, const [_jack], 26, st: _playing(86));
      look(w, const [_jack], 28, st: _playing(88));
      expect(w.phase, HubRestartPhase.gone);
      final back = look(w, const [_hubAgain, _jack], 30, st: _playing(90));
      expect(one<HubRestartReopen>(back).audio.device, 'wasapi/{hub16-new}');
      expect(w.checksSound, isTrue, reason: 'the app reads mpv\'s output for the next look');
      return w;
    }

    test('ao-reload works: the output is there at the next look, the film goes on, no other step', () {
      final w = goneAndBack();
      final next = look(w, const [_hubAgain, _jack], 32, st: _playing(92), sound: _output);
      final check = logs(next, 'hub_sound_check').single.data;
      expect((check['step'], check['sound'], check['ao'], check['after_s']), ('ao_reload', true, 'wasapi', 2.0));
      expect(check['out'], {'samplerate': 48000, 'channel-count': 16, 'format': 's32'});
      expect(one<HubRestartBanner>(next).msg, isNull);
      expect(next.whereType<HubRestartReinit>(), isEmpty);
      expect(next.whereType<HubRestartMpvAgain>(), isEmpty);
      expect(next.whereType<HubRestartResume>(), isEmpty);
      expect(w.phase, HubRestartPhase.idle);
      expect(w.checksSound, isFalse);
    });

    test('no output after ao-reload (the kit, 2026-10-25): the audio selected again, then there: the film goes on', () {
      final w = goneAndBack();
      // (a look sooner than soundWait after the reopen waits)
      expect(look(w, const [_hubAgain, _jack], 31, st: _playing(91), sound: _noOutput), isEmpty);
      final next = look(w, const [_hubAgain, _jack], 32, st: _playing(92), sound: _noOutput);
      expect(one<HubRestartReinit>(next).audio.device, 'wasapi/{hub16-new}');
      final c1 = logs(next, 'hub_sound_check').single.data;
      expect((c1['step'], c1['sound'], c1['then'], c1['ao']), ('ao_reload', false, 'reinit', null));
      expect(w.checksSound, isTrue);
      final done = look(w, const [_hubAgain, _jack], 34, st: _playing(94), sound: _output);
      final c2 = logs(done, 'hub_sound_check').single.data;
      expect((c2['step'], c2['sound']), ('reinit', true));
      expect(done.whereType<HubRestartMpvAgain>(), isEmpty, reason: 'no restart once the audio is back');
      expect(one<HubRestartBanner>(done).msg, isNull);
      expect(w.phase, HubRestartPhase.idle);
    });

    test('no output after the reinit either: mpv again on the card, the film resumes 5 s before where it was', () {
      final w = goneAndBack();
      look(w, const [_hubAgain, _jack], 32, st: _playing(92), sound: _noOutput);
      final again = look(w, const [_hubAgain, _jack], 34, st: _playing(94), sound: _noOutput);
      expect(one<HubRestartMpvAgain>(again).audio.device, 'wasapi/{hub16-new}');
      final c = logs(again, 'hub_sound_check').single.data;
      expect((c['step'], c['sound'], c['then'], c['position']), ('reinit', false, 'restart', 94.0));
      expect(w.checksSound, isFalse);
      // mpv starting: nothing; up on the card with the film gone (black): the film resumes from 89 s with the fade in
      expect(look(w, const [_hubAgain, _jack], 36, mpvReady: false), isEmpty);
      final done = look(w, const [_hubAgain, _jack], 38, st: _black(), mpvAudio: one<HubRestartMpvAgain>(again).audio);
      final r = one<HubRestartResume>(done);
      expect((r.film.id, r.position, r.fadeInS), ('a', 89.0, 2));
      final log = logs(done, 'hub_restart_resume').single.data;
      expect((log['how'], log['from']), ('hub_restart', 89.0));
      expect(one<HubRestartBanner>(done).msg, isNull);
      expect(w.phase, HubRestartPhase.idle);
    });

    test('the old rules stay: away more than 3 min: the restart, then the resume offer', () {
      final w = HubRestartWatch();
      look(w, const [_jack], 0, st: _playing(100));
      look(w, const [_jack], 2, st: _playing(102));
      look(w, const [_hubAgain, _jack], 200, st: _playing(300));
      look(w, const [_hubAgain, _jack], 202, st: _playing(302), sound: _noOutput);
      expect(look(w, const [_hubAgain, _jack], 204, st: _playing(304), sound: _noOutput).whereType<HubRestartMpvAgain>(), hasLength(1));
      final done = look(w, const [_hubAgain, _jack], 206, st: _black());
      expect(done.whereType<HubRestartResume>(), isEmpty);
      final o = one<HubRestartOffer>(done);
      expect((o.position, o.why.code), (299.0, 'hub_restart.why.long'));
      expect(logs(done, 'hub_restart_offer').single.data['how'], 'hub_restart');
    });

    test('a paused film: no step while it is paused (it may open its output only when it plays); then as above', () {
      final w = goneAndBack();
      expect(look(w, const [_hubAgain, _jack], 32, st: _playing(92, paused: true), sound: _noOutput), isEmpty);
      expect(look(w, const [_hubAgain, _jack], 40, st: _playing(92, paused: true), sound: _noOutput), isEmpty);
      // played again at 41: soundWait counts from the last paused look
      expect(look(w, const [_hubAgain, _jack], 41, st: _playing(92), sound: _noOutput), isEmpty);
      expect(look(w, const [_hubAgain, _jack], 42, st: _playing(93), sound: _noOutput).whereType<HubRestartReinit>(), hasLength(1));
    });

    test('the film ended meanwhile, or has no sound to ask about: nothing more to do', () {
      final w = goneAndBack();
      final done = look(w, const [_hubAgain, _jack], 32, st: _black(), sound: null);
      expect(done.whereType<HubRestartReinit>(), isEmpty);
      expect(done.whereType<HubRestartResume>(), isEmpty);
      expect(done.whereType<HubRestartOffer>(), isEmpty, reason: 'the film was not lost: nothing to offer');
      expect(w.phase, HubRestartPhase.idle);
      final w2 = goneAndBack();
      final silent = look(w2, const [_hubAgain, _jack], 32, st: _playing(92), sound: null);
      expect(silent.whereType<HubRestartReinit>(), isEmpty);
      expect(logs(silent, 'hub_sound_check'), isEmpty);
      expect(w2.phase, HubRestartPhase.idle);
    });

    test('gone again before the output was confirmed: back to waiting, no sound check left', () {
      final w = goneAndBack();
      look(w, const [_jack], 32, st: _playing(92), sound: _noOutput);
      expect(w.phase, HubRestartPhase.gone);
      expect(w.checksSound, isFalse);
    });
  });

  group('the engine on a fake mpv that loses its output', () {
    late Directory dir;
    late FakeMpv mpv;
    late MpvIpc ipc;
    late ShowEngine engine;
    const card = AudioConfig(output: AudioOutput.hub, device: 'wasapi/{hub4}', channels: 4, deviceName: 'Inclusia Hub 4ch');
    const cardAgain = AudioConfig(output: AudioOutput.hub, device: 'wasapi/{hub4-new}', channels: 4, deviceName: 'Inclusia Hub 4ch');
    const graph = '[aid1]asplit=2[a][b];[a]aformat=sample_fmts=fltp:channel_layouts=mono[a0];[aid2]aformat=sample_fmts=fltp:channel_layouts=mono[a1]';
    final live = {
      'confirmed': true,
      'read_by': 'ffprobe',
      'master': false,
      'size': 1,
      'broadcasts': [
        {'slot': 'INT', 'usb': [1], 'stream': 0, 'status': 'operator', 'name': 'Cinema INT', 'language': 'eng'},
      ],
      'play': 'live',
      'live': {'lavfi_complex': graph, 'usb_layout': 'mono4', 'audio_channels': 'quad', 'versions': 2, 'gains': false},
    };

    FakeMpv newMpv() => FakeMpv()
      ..props['current-ao'] = 'wasapi'
      // (mpv was started on the card: --audio-device)
      ..props['audio-device'] = 'wasapi/{hub4}'
      ..audioOut = {'samplerate': 48000, 'channels': 'quad', 'channel-count': 4, 'format': 's16'}
      ..durations['${dir.path}${Platform.pathSeparator}film.mkv'] = 3600;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('p12r_engine');
      await File('${dir.path}${Platform.pathSeparator}film.mkv').writeAsString('x');
      mpv = newMpv();
      ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
      engine = ShowEngine(
        show: Show(
          title: 'p12r',
          audio: card,
          baseDir: dir.path,
          items: [
            const ShowItem(id: 'track', film: 'film.mkv', title: 'One track', aid: 2),
            ShowItem(id: 'live', film: 'film.mkv', title: 'Live', extra: {'film_tracks': live}),
          ],
        ),
        audioCheckTimeout: const Duration(milliseconds: 300),
      );
      await engine.bind(ipc, reattached: false);
      await settle();
    });
    tearDown(() async {
      await engine.dispose();
      await ipc.close();
      await dir.delete(recursive: true);
    });

    Future<void> play(int index) async {
      await engine.cue(index, play: true);
      await waitFor(() => engine.state.filmPlaying && engine.state.audioOk);
      await settle(10);
    }

    test('soundNow: the output while the film plays; none once lost; null without a film', () async {
      expect(await engine.soundNow(), isNull);
      await play(0);
      final s = (await engine.soundNow())!;
      expect((s.open, s.ao, s.device), (true, 'wasapi', 'wasapi/{hub4}'));
      mpv.loseAo();
      final lost = (await engine.soundNow())!;
      expect((lost.open, lost.ao, lost.params), (false, null, null));
    });

    test('ao-reload works: reopenSound alone brings the output back', () async {
      await play(0);
      mpv.loseAo();
      await engine.reopenSound(cardAgain);
      await settle();
      expect((await engine.soundNow())!.open, isTrue);
      expect(mpv.aoReopenedBy, ['ao-reload']);
    });

    test('ao-reload a no-op (the kit): still no output; reinitSound selects the track again (aid no, then 2)', () async {
      await play(0);
      mpv
        ..aoReloadWorks = false
        ..loseAo();
      await engine.reopenSound(cardAgain);
      await settle();
      expect((await engine.soundNow())!.open, isFalse);
      final from = mpv.commands.length;
      await engine.reinitSound();
      await settle();
      final sent = mpv.commands.skip(from).where((c) => c[0] == 'set_property').map((c) => '${c[1]}=${c[2]}').toList();
      expect(sent, ['aid=no', 'aid=2']);
      expect((await engine.soundNow())!.open, isTrue);
      expect(mpv.aoReopenedBy, ['aid']);
      expect(engine.state.filmPlaying, isTrue);
      expect(mpv.commands.skip(from).where((c) => c[0] == 'loadfile' || c[0] == 'stop'), isEmpty, reason: 'the picture goes on');
    });

    test('a live film: reinitSound sets its mapping off and on again (mpv keeps an unchanged graph as it is)', () async {
      await play(1);
      expect((mpv.lastCommand('loadfile')![4] as Map)['lavfi-complex'], graph);
      mpv
        ..aoReloadWorks = false
        ..loseAo();
      final from = mpv.commands.length;
      await engine.reinitSound();
      await settle();
      final sent = mpv.commands.skip(from).where((c) => c[0] == 'set_property').map((c) => (c[1], c[2])).toList();
      expect(sent, [('file-local-options/lavfi-complex', ''), ('file-local-options/lavfi-complex', graph)]);
      expect(mpv.aoReopenedBy, ['lavfi-complex']);
      expect((await engine.soundNow())!.open, isTrue);
    });

    test('restartForSound: the film stops to black first (not refused as changeOutputs is), then the restart runs', () async {
      await play(0);
      var ran = false;
      await engine.restartForSound(() async {
        expect(engine.state.locked, isFalse, reason: 'the film was stopped before mpv goes');
        ran = true;
      });
      expect(ran, isTrue);
    });

    test('together: the watch on a fake clock carries the kit\'s case through to the film playing with sound again', () async {
      await play(0);
      mpv.advance(86);
      await settle();
      final w = HubRestartWatch();
      final t0 = DateTime.utc(2026, 10, 25, 8, 41, 26);
      var eps = const [
        AudioEndpoint(id: 'wasapi/{hub4}', name: 'Speakers (Inclusia Hub 4ch)', usbId: '303A:8201', active: true),
      ];
      var mpvAudio = card;
      var restarts = 0;
      final logged = <String>[];

      Future<void> tick(int s) async {
        final steps = w.look(eps,
            audio: engine.show.audio,
            st: engine.state,
            mpvReady: !ipc.isClosed,
            mpvAudio: mpvAudio,
            now: t0.add(Duration(seconds: s)),
            mpvSound: w.checksSound ? await engine.soundNow() : null);
        // (as AppServices._hubStep)
        for (final step in steps) {
          switch (step) {
            case HubRestartLog(:final what, :final data):
              logged.add('$what${data['step'] == null ? '' : ':${data['step']}'}${data['then'] == null ? '' : '>${data['then']}'}');
            case HubRestartReopen(:final audio):
              await engine.reopenSound(audio);
            case HubRestartReinit():
              await engine.reinitSound();
            case HubRestartMpvAgain(:final audio):
              await engine.restartForSound(() async {
                restarts++;
                await ipc.close();
                mpv = newMpv();
                ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
                mpvAudio = audio;
                await engine.bind(ipc, reattached: false);
              });
            case HubRestartResume(:final film, :final position, :final fadeInS):
              await engine.resumePlaying(engine.show.items.indexWhere((it) => it.id == film.id), position, fadeInS: fadeInS);
            case HubRestartMpv() || HubRestartOffer() || HubRestartBanner():
              break;
          }
        }
        await settle();
      }

      // the card goes (mpv closes its output and its own ao-reload finds nothing: the film plays on silently)
      mpv
        ..aoReloadWorks = false
        ..reselectWorks = false
        ..loseAo();
      eps = const [];
      await tick(0);
      await tick(2);
      expect(w.phase, HubRestartPhase.gone);
      // back 2 s later under a new id; neither ao-reload nor the track selected again opens it on this mpv
      eps = const [AudioEndpoint(id: 'wasapi/{hub4-new}', name: 'Speakers (Inclusia Hub 4ch)', usbId: '303A:8201', active: true)];
      await tick(4);
      expect(engine.show.audio.device, 'wasapi/{hub4-new}');
      await tick(6);
      await tick(8);
      expect(restarts, 1);
      await tick(10);
      await waitFor(() => engine.state.filmPlaying);
      await settle(10);
      expect(logged, [
        'hub_card_gone',
        'hub_card_back',
        'hub_sound_check:ao_reload>reinit',
        'hub_sound_check:reinit>restart',
        'hub_restart_resume',
      ]);
      expect(engine.state.itemIndex, 0);
      expect(engine.state.position, closeTo(81, 0.5), reason: '5 s before where it was (86 s)');
      expect((await engine.soundNow())!.open, isTrue, reason: 'the new mpv has its output on the card');
      expect((mpv.lastCommand('loadfile')![4] as Map)['contrast'], '-100', reason: 'from black with the fade in');
      expect(w.phase, HubRestartPhase.idle);
    });
  });
}
