// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.43.0 (P12l, the decision 161 of 2026-10-17): a screening without Inclusia plays the film's own sound
/// to a sound device of the laptop (the hall output); `audio.output` "auto" takes Inclusia's card when it is
/// connected, else the hall output; "hall" the hall output only. The show file (additions only: an old "hub" means
/// what it meant), the choice ([chooseSoundOutput]), mpv's arguments, the lead, the engine (the film's main track,
/// a master's first version, the move to the hall in a film, the hook between films) and the pre-show checks.
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_mpv.dart';
import 'load_wait.dart';
import 'preshow_test.dart' show FakeHasher, FakeMedia, FakeSystem;

const _hub16 = AudioEndpoint(id: 'wasapi/{hub16}', name: 'Speakers (Inclusia Hub 16ch)', usbId: '303A:8206', active: true);
const _hub4 = AudioEndpoint(id: 'wasapi/{hub4}', name: 'Speakers (Inclusia Hub 4ch H2)', usbId: '303A:8205', active: true);
const _jack = AudioEndpoint(id: 'wasapi/{jack}', name: 'Speakers (Realtek(R) Audio)', active: true, isDefault: true, mixChannels: 2);
const _hdmi = AudioEndpoint(id: 'wasapi/{hdmi}', name: 'AVR (NVIDIA High Definition Audio)', active: true, mixChannels: 6);
const _phones = AudioEndpoint(id: 'wasapi/{hp}', name: 'Headphones (USB Audio)', active: true, mixChannels: 2);
const _gone = AudioEndpoint(id: 'wasapi/{gone}', name: 'Old TV (HDMI)', active: false);

Show _read(Map<String, Object?> audio) => ShowFile.parse(jsonEncode({
      'format': Show.format,
      'version': 1,
      'title': 't',
      'audio': audio,
      'items': [
        {'id': 'a', 'film': 'a.mkv'}
      ],
    }));

void main() {
  group('the show file (additions only)', () {
    test('"auto" and "hall" with hall_output are read and written back as they were', () {
      final s = _read({'output': 'auto', 'channels': 16, 'hall_output': 'AVR (NVIDIA High Definition Audio)'});
      expect(s.audio.output, AudioOutput.auto);
      expect(s.audio.hallOutput, 'AVR (NVIDIA High Definition Audio)');
      final again = jsonDecode(ShowFile.encode(s)) as Map<String, Object?>;
      expect(again['audio'], {'hall_output': 'AVR (NVIDIA High Definition Audio)', 'output': 'auto', 'device': null, 'channels': 16});
      expect(_read({'output': 'hall'}).audio.output, AudioOutput.hall);
    });

    test('an old show file means what it meant: no output = hub, "hub" = hub', () {
      expect(_read({'channels': 4}).audio.output, AudioOutput.hub);
      expect(_read({'output': 'hub', 'channels': 8}).audio.output, AudioOutput.hub);
    });

    test('an unknown output names the six (0.49.0: card)', () {
      expect(() => _read({'output': 'speakers'}),
          throwsA(isA<ShowFileException>().having((e) => e.problems.join(), 'problems', contains('auto, hub, hall, laptop, card, null'))));
    });

    test('a show the app chose an output for is written as its file had it (auto, no device, its own channels)', () {
      final s = _read({'output': 'auto', 'channels': 4});
      final chosen = s.copyWith(audio: chooseSoundOutput(s.audio, const [_hub16, _jack]));
      expect((chosen.audio.output, chosen.audio.channels, chosen.audio.device), (AudioOutput.hub, 16, 'wasapi/{hub16}'));
      final again = jsonDecode(ShowFile.encode(chosen)) as Map<String, Object?>;
      expect(again['audio'], {'output': 'auto', 'device': null, 'channels': 4});
    });

    test('a rehearsal is silent on an automatic or hall output (never Inclusia, never the hall)', () {
      expect(_read({'output': 'auto'}).forRehearsal().audio.output, AudioOutput.none);
      expect(_read({'output': 'hall'}).forRehearsal().audio.output, AudioOutput.none);
    });

    test('a new show chooses its sound by itself, from a hub show; a silent, laptop or hall show keeps its own', () {
      Object? outOf(Show current) => SettingsDraft.newShow(current: current)['audio.output'];
      expect(outOf(const Show()), 'auto');
      expect(outOf(Show(audio: chooseSoundOutput(const AudioConfig(output: AudioOutput.auto), const [_hub4]))), 'auto');
      expect(outOf(const Show(audio: AudioConfig(output: AudioOutput.none))), 'null');
      expect(outOf(const Show(audio: AudioConfig(output: AudioOutput.hall))), 'hall');
      expect(outOf(const Show(audio: AudioConfig(output: AudioOutput.laptop))), 'laptop');
    });
  });

  group('the choice', () {
    const auto4 = AudioConfig(output: AudioOutput.auto, channels: 4);
    test("auto with Inclusia's card connected: the card (its USB ID), exclusive, its channels", () {
      final a = chooseSoundOutput(auto4, const [_jack, _hub4]);
      expect((a.output, a.device, a.channels, a.deviceName, a.isAuto, a.from), (AudioOutput.hub, 'wasapi/{hub4}', 4, 'Inclusia Hub 4ch H2', true, AudioOutput.auto));
    });

    test("auto with a card of another channel count: that card (we: any channel count), the file's count kept", () {
      final a = chooseSoundOutput(auto4, const [_jack, _hub16]);
      expect((a.output, a.device, a.channels, a.fileChannels), (AudioOutput.hub, 'wasapi/{hub16}', 16, 4));
      // two cards and none of the show's count: not clear which: Inclusia all the same (the checks say why), never the hall
      final two = chooseSoundOutput(const AudioConfig(output: AudioOutput.auto, channels: 8), const [_jack, _hub16, _hub4]);
      expect((two.output, two.device), (AudioOutput.hub, null));
    });

    test("auto without Inclusia: Windows' default output, its mix (stereo), shared", () {
      final a = chooseSoundOutput(auto4, const [_hdmi, _jack, _phones, _gone]);
      expect((a.output, a.device, a.deviceName, a.hallLayout, a.hallHow), (AudioOutput.hall, 'wasapi/{jack}', 'Speakers (Realtek(R) Audio)', 'stereo', 'default'));
    });

    test('the hall output chosen by its name: 5.1 where Windows mixes 5.1 for it; not connected: the default, and says so', () {
      const chosen = AudioConfig(output: AudioOutput.auto, extra: {'hall_output': 'AVR (NVIDIA High Definition Audio)'});
      final a = chooseSoundOutput(chosen, const [_hdmi, _jack]);
      expect((a.device, a.hallLayout, a.hallHow), ('wasapi/{hdmi}', '5.1', 'chosen'));
      final b = chooseSoundOutput(chosen, const [_jack]);
      expect((b.device, b.hallHow), ('wasapi/{jack}', 'chosen_missing'));
      expect(hallLayoutChannels(8), 8);
      expect(hallLayoutChannels(4), 2);
      expect(hallLayoutChannels(null), 2);
    });

    test('no default known: speakers before others, headphones last; nothing but Inclusia: no device', () {
      const noDefault = AudioEndpoint(id: 'wasapi/{s}', name: 'Speakers (USB DAC)', active: true);
      expect(chooseSoundOutput(auto4, const [_phones, _hdmi, noDefault]).device, 'wasapi/{s}');
      expect(chooseSoundOutput(auto4, const [_phones, _hdmi]).device, 'wasapi/{hdmi}');
      final none = chooseSoundOutput(const AudioConfig(output: AudioOutput.hall), const [_hub4, _gone]);
      expect((none.output, none.device, none.hallHow), (AudioOutput.hall, null, 'none'));
    });

    test('"hall" never takes Inclusia\'s card, even connected; hub, laptop and null are left as they are', () {
      final a = chooseSoundOutput(const AudioConfig(output: AudioOutput.hall), const [_hub4, _jack]);
      expect((a.output, a.device), (AudioOutput.hall, 'wasapi/{jack}'));
      for (final o in [AudioOutput.hub, AudioOutput.laptop, AudioOutput.none]) {
        final c = AudioConfig(output: o);
        expect(identical(chooseSoundOutput(c, const [_hub4, _jack]), c), isTrue);
      }
    });

    test('a choice made again starts from the show file (an earlier choice of the hub is undone)', () {
      final first = chooseSoundOutput(auto4, const [_jack, _hub16]);
      final again = chooseSoundOutput(first, const [_jack]);
      expect((again.output, again.channels, again.device, again.fileChannels), (AudioOutput.hall, 4, 'wasapi/{jack}', null));
      expect(sameSoundOutput(first, again), isFalse);
      expect(sameSoundOutput(again, chooseSoundOutput(auto4, const [_jack])), isTrue);
    });

    test('a switch only at black or the holding picture (never with a film loaded, at its end, or under music)', () {
      const s = Show();
      const e = EngineStatus(EngineHealth.ready);
      const lead = LeadInfo(leadMs: 0, tMs: 0, tFromHub: false, lagMs: 0);
      expect(soundSwitchAllowed(const PlayerState(engine: e, show: s, lead: lead)), isTrue);
      expect(soundSwitchAllowed(const PlayerState(engine: e, show: s, lead: lead, output: Output.holding)), isTrue);
      expect(soundSwitchAllowed(const PlayerState(engine: e, show: s, lead: lead, output: Output.film, ended: true)), isFalse);
      expect(soundSwitchAllowed(const PlayerState(engine: e, show: s, lead: lead, output: Output.test)), isFalse);
    });

    test('the notes', () {
      expect(soundPendingNote(chooseSoundOutput(auto4, const [_hub4])).en, 'Inclusia Hub 4ch H2 is connected: the sound goes to it from the next film');
      expect(soundPendingNote(chooseSoundOutput(auto4, const [_jack])).en,
          "Inclusia's card is not connected: the next film plays to Speakers (Realtek(R) Audio)");
      expect(soundHubLostMsg('00:41:12', chooseSoundOutput(auto4, const [_jack])).en,
          "Inclusia's USB card disappeared during the film at 00:41:12: the sound moved to Speakers (Realtek(R) Audio); the phones and Auracast get nothing");
    });
  });

  group("mpv's arguments and the lead", () {
    List<String> args(AudioConfig a) => buildMpvArgs(MpvLaunchConfig(ipcPath: 'p', audio: a));
    test('the hall output: shared, the layout Windows mixes, the standard downmix, the device named, no filter', () {
      final a = args(chooseSoundOutput(const AudioConfig(output: AudioOutput.auto), const [_hdmi]));
      expect(a, containsAll(['--audio-exclusive=no', '--audio-channels=5.1', '--audio-normalize-downmix=no', '--ao=wasapi', '--audio-device=wasapi/{hdmi}', '--af=']));
      expect(a.where((x) => x.startsWith('--audio-format') || x.startsWith('--audio-samplerate') || x.startsWith('--wasapi-pcm-tap')), isEmpty);
    });

    test('a hall output without a device, or an automatic one not chosen yet (--smoke), plays nowhere', () {
      expect(args(const AudioConfig(output: AudioOutput.hall)), contains('--ao=null'));
      expect(args(const AudioConfig(output: AudioOutput.auto)), contains('--ao=null'));
    });

    test("Inclusia's card chosen automatically: exactly as a hub show", () {
      final hub = args(chooseSoundOutput(const AudioConfig(output: AudioOutput.auto, channels: 4), const [_hub4]));
      expect(hub, containsAll(['--audio-exclusive=yes', '--audio-channels=quad', '--audio-format=s16', '--audio-samplerate=48000', '--audio-device=wasapi/{hub4}']));
    });

    test('no lead on the hall output (nothing waits for Inclusia)', () {
      const sync = SyncConfig(presentationMs: 500, projectorLagMs: 60);
      expect(computeLead(sync, hubPresentationMs: 700).leadMs, 640);
      final d = computeLead(sync, hubPresentationMs: 700, direct: true);
      expect((d.leadMs, d.audioDelay, d.direct), (0, 0.0, true));
    });
  });

  group('the engine on the hall output', () {
    late Directory dir;
    late FakeMpv mpv;
    late MpvIpc ipc;
    late ShowEngine engine;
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
    const master = {'confirmed': true, 'read_by': 'ffprobe+tracks.json', 'master': true, 'broadcasts': []};
    final hall = chooseSoundOutput(const AudioConfig(output: AudioOutput.auto, channels: 4), const [_jack]);
    final hub = chooseSoundOutput(const AudioConfig(output: AudioOutput.auto, channels: 4), const [_hub4, _jack]);

    Show show(AudioConfig audio) => Show(
          title: 'hall',
          audio: audio,
          sync: const SyncConfig(presentationMs: 500, projectorLagMs: 60),
          baseDir: dir.path,
          items: [
            ShowItem(id: 'a', film: 'film.mkv', title: 'Live', aid: 2, extra: {'film_tracks': live}),
            const ShowItem(id: 'b', film: 'film.mkv', title: 'Master', extra: {'film_tracks': master}),
            const ShowItem(id: 'c', film: 'film.mkv', title: 'One track', aid: 3),
          ],
        );

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('p12l_test');
      await File('${dir.path}${Platform.pathSeparator}film.mkv').writeAsString('x');
      mpv = FakeMpv();
      ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
    });
    tearDown(() async {
      await engine.dispose();
      await ipc.close();
      await dir.delete(recursive: true);
    });

    Future<void> start(Show s) async {
      engine = ShowEngine(show: s, audioCheckTimeout: const Duration(milliseconds: 300));
      await engine.bind(ipc, reattached: false);
      await settle();
    }

    Map<String, Object?> lastOpts() => (mpv.lastCommand('loadfile')![4]! as Map).cast<String, Object?>();

    test("a live film plays its main track (the original's aid), never the live graph; no alarm; lead 0", () async {
      await start(show(hall));
      mpv.props['current-ao'] = 'wasapi';
      mpv.audioOut = {'samplerate': 48000, 'channels': 'stereo', 'channel-count': 2, 'format': 'float'};
      expect(engine.state.lead.leadMs, 0);
      await engine.cue(0);
      await until(() => engine.state.audioOk, 'the audio check');
      final o = lastOpts();
      // (0.45.0: every film on the hall output has its own filter list: empty at 0 dB)
      expect((o['aid'], o.containsKey('lavfi-complex'), o['af']), ('2', false, ''));
      expect(engine.state.alarms, isEmpty);
      expect(engine.state.live, isNull);
      expect(mpv.props['audio-delay'], 0.0);
    });

    test("a prepared master plays its first version on both sides (the hall's filter, for that film only)", () async {
      await start(show(hall));
      mpv.props['current-ao'] = 'wasapi';
      mpv.audioOut = {'samplerate': 48000, 'channels': 'stereo', 'channel-count': 2, 'format': 'float'};
      await engine.cue(1);
      await until(() => engine.state.itemIndex == 1 && engine.state.audioOk, 'the master');
      expect(lastOpts()['af'], hallMasterFilter);
      // the audio check accepts the hall's own filter and nothing else
      mpv.props['af'] = [
        {'name': 'lavfi', 'label': hallFilterLabel}
      ];
      expect(await checkAudio(ipc, engine.show.audio, engine.state.lead), isEmpty);
      mpv.props['af'] = [
        {'name': 'lavfi', 'label': laptopFilterLabel}
      ];
      expect((await checkAudio(ipc, engine.show.audio, engine.state.lead)).map((m) => m.code), ['audio.filters']);
    });

    test("a one-track film is not mapped to Inclusia's first broadcast on the hall output", () async {
      await start(show(hall));
      mpv.props['track-list'] = [
        {'type': 'audio', 'id': 3, 'demux-channel-count': 1},
        {'type': 'video', 'id': 1},
      ];
      await engine.cue(2);
      await until(() => engine.state.itemIndex == 2 && engine.state.audioOk, 'the film');
      await settle();
      expect(mpv.commands.where((c) => c.length > 1 && c[1] == 'file-local-options/lavfi-complex'), isEmpty);
    });

    test('the audio check: the layout Windows mixes; no device is its own problem', () async {
      await start(show(hall));
      mpv.props['current-ao'] = 'wasapi';
      mpv.props['audio-params'] = {'samplerate': 44100, 'channels': '5.1', 'channel-count': 6, 'format': 's16'};
      mpv.props['audio-out-params'] = {'samplerate': 48000, 'channels': '5.1', 'channel-count': 6, 'format': 'float'};
      expect((await checkAudio(ipc, hall, engine.state.lead)).map((m) => m.code), ['audio.hall_layout']);
      mpv.props['audio-out-params'] = {'samplerate': 44100, 'channels': 'stereo', 'channel-count': 2, 'format': 'float'};
      expect(await checkAudio(ipc, hall, engine.state.lead), isEmpty, reason: 'shared: converted by design');
      final none = chooseSoundOutput(const AudioConfig(output: AudioOutput.hall), const []);
      mpv.props['current-ao'] = 'null';
      expect((await checkAudio(ipc, none, engine.state.lead)).map((m) => m.code), ['audio.no_hall_device']);
    });

    test("Inclusia's card lost in a film: the film moves to the hall (the graph off, its main track, shared, lead 0), the picture never stops",
        () async {
      await start(show(hub));
      mpv.props['current-ao'] = 'wasapi';
      mpv.audioOut = {'samplerate': 48000, 'channels': 'quad', 'channel-count': 4, 'format': 's16'};
      await engine.cue(0, play: true);
      await until(() => engine.state.audioOk && !engine.state.paused, 'the film playing');
      expect(lastOpts()['lavfi-complex'], graph);
      final loads = mpv.commands.where((c) => c.isNotEmpty && c[0] == 'loadfile').length;
      // (the real mpv reopens its output on the hall device: stereo float)
      mpv.audioOut = {'samplerate': 48000, 'channels': 'stereo', 'channel-count': 2, 'format': 'float'};
      mpv.props['audio-out-params'] = mpv.audioOut;
      final problems = await engine.moveSoundToHall(hall);
      expect(problems, isEmpty);
      expect(mpv.commands.where((c) => c.isNotEmpty && c[0] == 'loadfile').length, loads, reason: 'no new load: the picture goes on');
      expect(mpv.props['file-local-options/lavfi-complex'], '');
      expect(mpv.props['aid'], 2);
      expect((mpv.props['audio-exclusive'], mpv.props['audio-channels'], mpv.props['audio-device']), (false, 'stereo', 'wasapi/{jack}'));
      expect(mpv.props['audio-delay'], 0.0);
      expect(engine.show.audio.isHall, isTrue);
      expect(engine.state.paused, isFalse);
      expect(engine.state.locked, isTrue);
    });

    test('between films the hook runs before the load, and a switch sets the output without restarting mpv', () async {
      await start(show(hall));
      var called = 0;
      engine.beforeFilmLoad = () async {
        called++;
        await engine.switchSoundOutput(hub);
      };
      await engine.cue(2);
      await until(() => engine.state.itemIndex == 2, 'the film');
      expect(called, 1);
      expect((mpv.props['audio-exclusive'], mpv.props['audio-channels'], mpv.props['audio-format'], mpv.props['audio-device']),
          (true, 'quad', 's16', 'wasapi/{hub4}'));
      expect(engine.state.lead.leadMs, 440, reason: 'T - the projector again');
      expect(engine.state.appliedLead?.leadMs, 440, reason: 'the film loaded after the switch has the lead');
    });

    test("the sound note is part of the state", () async {
      await start(show(hall));
      engine.setSoundNote(soundPendingNote(hub));
      expect(engine.state.soundNote?.code, 'sound.note.pending_hub');
      engine.setSoundNote(null);
      expect(engine.state.soundNote, isNull);
    });
  });

  group('the pre-show checks', () {
    Future<List<CheckResult>> run(AudioConfig audio, List<AudioEndpoint> eps, {KitView? kit}) => PreShowChecks(
          system: FakeSystem()..endpoints = eps,
          media: FakeMedia(),
          hasher: FakeHasher(),
        ).run(PreShowInput(show: Show(audio: audio, kitUrl: kit == null ? null : Uri.parse('http://127.0.0.1:8810')), now: DateTime.utc(2026, 10, 17, 18), kit: kit));

    test('without Inclusia, a hall device passes; the phones and Auracast get nothing is a warning, not a failure', () async {
      final a = chooseSoundOutput(const AudioConfig(output: AudioOutput.auto), const [_jack]);
      final r = await run(a, const [_jack], kit: KitView(configured: true, url: Uri.parse('http://127.0.0.1:8810'), error: 'no answer'));
      final byId = {for (final x in r) x.id: x};
      expect(byId['sound_output']!.status, CheckStatus.pass);
      expect(byId['sound_output']!.detail, startsWith('Sound: Speakers (Realtek(R) Audio) (no Inclusia)'));
      expect(byId['hub_card']!.status, CheckStatus.warn);
      expect(byId['hub_card']!.detailMsg.code, 'check.hub_card.auto_absent');
      expect(byId['kit']!.status, CheckStatus.warn);
      expect(r.where((x) => x.section == CheckSection.sound && x.status == CheckStatus.fail), isEmpty);
    });

    test('no sound device at all fails', () async {
      final a = chooseSoundOutput(const AudioConfig(output: AudioOutput.auto), const []);
      final r = await run(a, const []);
      expect(r.firstWhere((x) => x.id == 'sound_output').status, CheckStatus.fail);
    });

    test("with Inclusia's card: Sound: Inclusia Hub 4ch H2 and the card's own check as before", () async {
      final a = chooseSoundOutput(const AudioConfig(output: AudioOutput.auto, channels: 4), const [_hub4, _jack]);
      final r = await run(a, const [_hub4, _jack]);
      final byId = {for (final x in r) x.id: x};
      expect(byId['sound_output']!.detail, "Sound: Inclusia Hub 4ch H2 (automatic: Inclusia's card is connected)");
      expect(byId['hub_card']!.status, CheckStatus.pass);
    });

    test('a hub show without its card fails as before, and says how to play without Inclusia', () async {
      final r = await run(const AudioConfig(output: AudioOutput.hub, channels: 4), const [_jack]);
      final c = r.firstWhere((x) => x.id == 'hub_card');
      expect(c.status, CheckStatus.fail);
      expect(c.fixMsg?.code, 'check.hub_card.fix_or_auto');
    });
  });
}
