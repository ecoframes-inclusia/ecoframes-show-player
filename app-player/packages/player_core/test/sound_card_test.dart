// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, our item 33): any multichannel sound card. The device list (Windows' registry formats, mpv's
/// --audio-device=help), the card's own layout, the routes and their pan, the pre-show check, a card unplugged in the
/// show, the show file and the venue (additions only: old files load unchanged), mpv's arguments. Fake device lists
/// with 2, 8 and 16 outputs; nothing opens a real device.
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_mpv.dart';
import 'load_wait.dart';

/// The registry's PKEY_AudioEngine_DeviceFormat values as this PC keeps them (2026-10-28).
List<int> _hex(String s) => [for (final b in s.trim().split(RegExp(r'\s+'))) int.parse(b, radix: 16)];
final _stereo16 = _hex('41 00 02 00 01 00 00 00 FE FF 02 00 80 BB 00 00 00 EE 02 00 04 00 10 00 16 00 10 00 03 00 00 00 '
    '01 00 00 00 00 00 10 00 80 00 00 AA 00 38 9B 71');
final _sixteen = _hex('41 00 35 00 01 00 00 00 FE FF 10 00 80 BB 00 00 00 E0 2E 00 40 00 20 00 16 00 18 00 FF FF 00 00 '
    '01 00 00 00 00 00 10 00 80 00 00 AA 00 38 9B 71');
final _eight = _hex('41 00 00 00 01 00 00 00 FE FF 08 00 80 BB 00 00 00 B8 0B 00 10 00 10 00 16 00 10 00 3F 06 00 00 '
    '01 00 00 00 00 00 10 00 80 00 00 AA 00 38 9B 71');
final _float = _hex('41 00 62 00 01 00 00 00 FE FF 02 00 80 BB 00 00 00 DC 05 00 08 00 20 00 16 00 20 00 03 00 00 00 '
    '03 00 00 00 00 00 10 00 80 00 00 AA 00 38 9B 71');

const _mpvHelp = "List of detected audio devices:\r\n"
    "  'auto' (Autoselect device)\r\n"
    "  'wasapi/{49f670a1-6d5b-464c-861a-f11ef7df46cc}' (Speakers (Realtek High Definition Audio))\r\n"
    "  'wasapi/{8f552ab6-51f5-4592-bd2a-05c4623feb18}' (Speakers (Inclusia Hub 16ch))\r\n"
    "  'wasapi/{11111111-2222-3333-4444-555555555555}' (Line (MOTU UltraLite-mk5))\r\n"
    "  'openal' (Default (openal))\r\n"
    "  'sdl' (Default (sdl))\r\n";

WaveFormat _fmt(int n, {int bits = 24, int? mask}) => WaveFormat(channels: n, rate: 48000, bits: bits == 24 ? 32 : bits, validBits: bits, mask: mask);

const _laptopId = 'wasapi/{49f670a1-6d5b-464c-861a-f11ef7df46cc}';
const _motuId = 'wasapi/{11111111-2222-3333-4444-555555555555}';
const _focusId = 'wasapi/{aaaaaaaa-2222-3333-4444-555555555555}';
const _hubId = 'wasapi/{8f552ab6-51f5-4592-bd2a-05c4623feb18}';

/// Windows' outputs: the laptop's speakers (2), an 8-output card, a 16-output card and Inclusia's 16-channel card.
List<AudioEndpoint> _eps({bool motu = true, int motuChannels = 8, String motuName = 'Line (MOTU UltraLite-mk5)', String motuId = _motuId}) => [
      AudioEndpoint(id: _laptopId, name: 'Speakers (Realtek High Definition Audio)', active: true, isDefault: true, mixChannels: 2,
          deviceFormat: WaveFormat.fromRegistryBlob(_stereo16)),
      AudioEndpoint(
          id: motuId,
          name: motuName,
          usbId: '07FD:0008',
          active: motu,
          deviceFormat: _fmt(motuChannels, mask: motuChannels == 8 ? 0x63F : null)),
      AudioEndpoint(id: _focusId, name: 'Speakers (Focusrite 16)', usbId: '1235:8215', active: true, deviceFormat: _fmt(16, mask: 0xFFFF)),
      AudioEndpoint(
          id: _hubId,
          name: 'Speakers (Inclusia Hub 16ch)',
          usbId: '303A:8206',
          usbName: 'Inclusia Hub 16ch',
          active: true,
          deviceFormat: WaveFormat.fromRegistryBlob(_sixteen)),
    ];

void main() {
  group('what Windows and mpv say', () {
    test('the registry formats: stereo 16-bit, Inclusia 16 outputs 24 in 32, 7.1, float', () {
      final s = WaveFormat.fromRegistryBlob(_stereo16)!;
      expect((s.channels, s.rate, s.bits, s.validBits, s.mask, s.float), (2, 48000, 16, 16, 0x3, false));
      expect(s.label, '48 kHz 16-bit');
      final h = WaveFormat.fromRegistryBlob(_sixteen)!;
      expect((h.channels, h.bits, h.validBits, h.mask), (16, 32, 24, 0xFFFF));
      expect(h.label, '48 kHz 24-bit');
      expect(WaveFormat.fromRegistryBlob(_eight)!.mask, 0x63F);
      expect(WaveFormat.fromRegistryBlob(_float)!.label, '48 kHz 32-bit float');
      expect(WaveFormat.fromRegistryBlob(const [1, 2, 3]), isNull);
      expect(const WaveFormat(channels: 2, rate: 44100, bits: 16).label, '44.1 kHz 16-bit');
    });

    test("mpv's --audio-device=help", () {
      final d = parseMpvAudioDevices(_mpvHelp);
      expect([for (final x in d) x.id], [_laptopId, _hubId, _motuId, 'openal', 'sdl']);
      expect(d.first.name, 'Speakers (Realtek High Definition Audio)');
      expect(endpointGuid('wasapi/{0.0.0.00000000}.{49F670A1-6d5b-464c-861a-f11ef7df46cc}'), '{49f670a1-6d5b-464c-861a-f11ef7df46cc}');
      expect(endpointGuid('openal'), isNull);
    });

    test('the list: outputs and formats, Inclusia marked, a device only mpv knows', () {
      final cards = soundCardsOf(_eps(), mpv: parseMpvAudioDevices(_mpvHelp));
      expect([for (final c in cards) c.channels], [2, 8, 16, 16]);
      expect([for (final c in cards) c.inclusia], [false, false, false, true]);
      expect(cards[0].formatsLabel, '48 kHz 16-bit');
      expect(cards[2].inMpv, isFalse, reason: 'mpv did not list the Focusrite');
      expect(cards[1].inMpv, isTrue);
      final only = soundCardsOf(const [], mpv: parseMpvAudioDevices(_mpvHelp));
      expect(only.map((c) => c.name), contains('Line (MOTU UltraLite-mk5)'));
      expect(only.where((c) => c.inclusia).single.name, 'Speakers (Inclusia Hub 16ch)');
      // the choices: never Inclusia's card
      expect(multichannelChoices(cards).map((c) => c.id), [_laptopId, _motuId, _focusId]);
      // an unplugged card is not listed
      expect(soundCardsOf(_eps(motu: false)).map((c) => c.id), isNot(contains(_motuId)));
    });
  });

  group("the card's layout and routes", () {
    test('outputs by position: the mask, else the first positions', () {
      expect(cardSpeakers(2), ['fl', 'fr']);
      expect(cardSpeakers(4, 0x33), ['fl', 'fr', 'bl', 'br']);
      expect(cardSpeakers(4), ['fl', 'fr', 'fc', 'lfe']);
      expect(cardSpeakers(8, 0x63F), ['fl', 'fr', 'fc', 'lfe', 'bl', 'br', 'sl', 'sr']);
      expect(cardSpeakers(16, 0xFFFF).join('-'), layout16, reason: "the same positions as Inclusia's 16-channel card");
      expect(cardSpeakers(6, 0x3), hasLength(6), reason: 'a mask with too few positions: the first ones');
      const c = CardOutputConfig(name: 'x', channels: 8, mask: 0x63F, bits: 16);
      expect(c.mpvLayout, 'fl-fr-fc-lfe-bl-br-sl-sr');
      expect(c.ffLayout, 'FL+FR+FC+LFE+BL+BR+SL+SR');
      expect(c.mpvFormat, 's16');
      expect(c.speakerOf(7), 'SL');
      expect(const CardOutputConfig(name: 'x', channels: 2).mpvFormat, 's32');
    });

    test('the default routes: the hall on 1-2, then each version; stereo versions one to one', () {
      expect(defaultCardRoutes(8, 4), [1, 1, 2, 3, 4, null, null, null]);
      expect(defaultCardRoutes(2, 4), [1, 1]);
      expect(defaultCardRoutes(16, 16).take(4), [1, 1, 2, 3]);
      expect(defaultCardRoutes(4, 8, pairs: true), [1, 2, 3, 4]);
    });

    test('a route changed, the outputs of a version, the patch', () {
      var c = const CardOutputConfig(name: 'MOTU', channels: 8, mask: 0x63F);
      c = c.withRoute(3, 4, usbChannels: 4).withRoute(4, 2, usbChannels: 4).withRoute(5, null, usbChannels: 4);
      expect(c.routes, [1, 1, 4, 2, null, null, null, null]);
      expect(c.outputsOf(1, 4), [1, 2]);
      expect(c.routeOf(3, 4), 4);
      expect(cardPatchFilter(c, usbChannels: 4), '@card:lavfi=[pan=FL+FR+FC+LFE+BL+BR+SL+SR|c0=c0|c1=c0|c2=c3|c3=c1]');
      // a route past the show's channels plays nothing; nothing routed: one silent definition
      final past = c.withRoute(6, 9, usbChannels: 4);
      expect(cardPatchFilter(past, usbChannels: 4), isNot(contains('c5=')));
      expect(routesPastShow(past, usbChannels: 4), [6]);
      final none = CardOutputConfig(name: 'x', channels: 2, routes: const [null, null]);
      expect(cardPatchFilter(none, usbChannels: 4), '@card:lavfi=[pan=FL+FR|c0=0*c0]');
      expect(cardToneFilter(c, 3), '@cardtone:lavfi=[pan=FL+FR+FC+LFE+BL+BR+SL+SR|c2=c0]');
    });

    test('another card keeps the routes only with the same outputs', () {
      final c = const CardOutputConfig(name: 'A', channels: 8).withRoute(3, 4, usbChannels: 4);
      final same = c.onCard(SoundCard(id: _motuId, name: 'B', channels: 8, formats: [_fmt(8, mask: 0x63F)]));
      expect((same.id, same.name, same.routes, same.mask, same.bits), (_motuId, 'B', c.routes, 0x63F, 32));
      expect(c.onCard(const SoundCard(id: _laptopId, name: 'L', channels: 2)).routes, isNull);
    });

    test('the test tone: mono, 48 kHz, its number in beeps then the tone', () {
      final w = cardToneWav(3);
      expect(ascii.decode(w.sublist(0, 4)), 'RIFF');
      expect(w[22] | (w[23] << 8), 1, reason: 'one channel');
      final frames = (w.length - 44) ~/ 2;
      expect(frames, (0.12 * 48000).round() * 2 * 3 + 24000 + 72000 + 48000);
    });
  });

  group('the card now', () {
    final c8 = const CardOutputConfig(id: _motuId, name: 'Line (MOTU UltraLite-mk5)', channels: 8, mask: 0x63F);

    test('found by its id, else by its name; missing; Inclusia never', () {
      expect(findCard(_eps(), c8, usbChannels: 4).state, CardState.found);
      final moved = findCard(_eps(motuId: 'wasapi/{99999999-2222-3333-4444-555555555555}'), c8, usbChannels: 4);
      expect((moved.state, moved.endpoint!.id), (CardState.found, 'wasapi/{99999999-2222-3333-4444-555555555555}'));
      expect(findCard(_eps(motu: false), c8, usbChannels: 4).state, CardState.missing);
      expect(findCard(_eps(), const CardOutputConfig(id: _hubId, name: 'Speakers (Inclusia Hub 16ch)', channels: 16), usbChannels: 4).state,
          CardState.inclusia);
    });

    test('fewer outputs than a route needs fails; another count warns', () {
      final routed7 = c8.withRoute(7, 2, usbChannels: 4);
      expect(findCard(_eps(motuChannels: 4), routed7, usbChannels: 4).state, CardState.tooFew);
      expect(findCard(_eps(motuChannels: 16), c8, usbChannels: 4).state, CardState.otherCount);
    });

    test('the pre-show check, 2, 8 and 16 outputs', () {
      CheckResult check(CardOutputConfig? c, List<AudioEndpoint> eps, {int usb = 4}) => soundCardCheck(c, eps, usbChannels: usb);
      expect(check(null, _eps()).status, CheckStatus.fail);
      final ok = check(c8, _eps());
      expect((ok.status, ok.detail), (CheckStatus.pass, 'Line (MOTU UltraLite-mk5): 8 outputs, 5 of them play a version (exclusive, 48 kHz)'));
      expect(check(const CardOutputConfig(id: _laptopId, name: 'Speakers (Realtek High Definition Audio)', channels: 2), _eps()).status, CheckStatus.pass);
      expect(check(const CardOutputConfig(id: _focusId, name: 'Speakers (Focusrite 16)', channels: 16, mask: 0xFFFF), _eps(), usb: 16).status,
          CheckStatus.pass);
      final missing = check(c8, _eps(motu: false));
      expect(missing.status, CheckStatus.fail);
      expect(missing.fix, contains('Plug in Line (MOTU UltraLite-mk5)'));
      expect(check(c8.withRoute(8, 2, usbChannels: 4), _eps(motuChannels: 6)).status, CheckStatus.fail);
      expect(check(c8, _eps(motuChannels: 16)).status, CheckStatus.warn);
      expect(check(c8.withRoute(6, 7, usbChannels: 4), _eps()).status, CheckStatus.warn);
      expect(check(const CardOutputConfig(id: _hubId, name: 'Speakers (Inclusia Hub 16ch)', channels: 16), _eps()).status, CheckStatus.fail);
    });

    test('a card unplugged mid-show: one alarm after two looks, back once', () {
      final w = CardWatch();
      expect(w.look(true), isNull);
      expect(w.look(false), isNull, reason: 'a card that blinks while Windows sets it up');
      expect(w.look(true), isNull);
      expect(w.look(false), isNull);
      expect(w.look(false), CardWatchStep.lost);
      expect(w.lost, isTrue);
      expect(w.look(false), isNull, reason: 'one alarm');
      expect(w.look(true), CardWatchStep.back);
      expect(w.look(true), isNull);
      expect(cardLostMsg('MOTU', at: '0:41:12').en, contains('during the film at 0:41:12'));
    });
  });

  group('the show file and the venue', () {
    Map<String, Object?> root(Map<String, Object?> audio) => {
          'format': Show.format,
          'version': 1,
          'title': 't',
          'audio': audio,
          'kit': {'url': null},
          'auto_broadcast_names': false,
          'laptop_encoder': 'never',
          'items': const [],
        };

    test('an old show file loads unchanged; a card show round-trips', () {
      final old = ShowFile.parse(jsonEncode(root({'output': 'hub', 'channels': 4})));
      expect(old.audio.output, AudioOutput.hub);
      expect(old.audio.card, isNull);
      final card = {
        'output': 'card',
        'channels': 4,
        'card': {'id': _motuId, 'name': 'Line (MOTU UltraLite-mk5)', 'channels': 8, 'mask': 0x63F, 'bits': 24, 'routes': [1, 1, 3, 4, null, null, null, null]},
      };
      final s = ShowFile.parse(jsonEncode(root(card)));
      expect(s.audio.isCard, isTrue);
      expect(s.audio.isDirect, isTrue);
      expect(s.audio.card!.routes, [1, 1, 3, 4, null, null, null, null]);
      final again = jsonDecode(ShowFile.encode(s)) as Map<String, Object?>;
      expect((again['audio'] as Map)['card'], card['card']);
      expect((again['audio'] as Map)['output'], 'card');
    });

    test('a broken card is named by its field', () {
      expect(
          () => ShowFile.parse(jsonEncode(root({
                'output': 'card',
                'card': {'name': 'X', 'channels': 40, 'routes': []},
              }))),
          throwsA(isA<ShowFileException>().having((e) => e.problems.join(';'), 'problems', contains('audio.card.channels'))));
      expect(
          () => ShowFile.parse(jsonEncode(root({
                'output': 'card',
                'card': {'name': 'X', 'channels': 2, 'routes': [1, 'two']},
              }))),
          throwsA(isA<ShowFileException>().having((e) => e.problems.join(';'), 'problems', contains('audio.card.routes[1]'))));
    });

    test("the venue keeps the hall's card; a show without one takes it", () {
      final v = VenueFile.fromJson({
        'format': 'ecoframes-venue',
        'version': 1,
        'id': 'aegean',
        'name': 'Aegean',
        'audio': {
          'card': {'id': _motuId, 'name': 'Line (MOTU UltraLite-mk5)', 'channels': 8, 'routes': [1, 1, 2]},
        },
      });
      expect(v.card!.name, 'Line (MOTU UltraLite-mk5)');
      final (out, filled) = VenueOverlay.apply(root({'output': 'card'}), v);
      expect(filled, contains('audio.card'));
      expect(((out['audio'] as Map)['card'] as Map)['routes'], [1, 1, 2]);
      // the show's own card wins
      final (own, _) = VenueOverlay.apply(root({'output': 'card', 'card': {'name': 'Mine', 'channels': 2}}), v);
      expect(((own['audio'] as Map)['card'] as Map)['name'], 'Mine');
      expect(() => VenueFile.fromJson({'format': 'ecoframes-venue', 'version': 1, 'id': 'x', 'name': 'X', 'audio': {'card': 3}}),
          throwsA(isA<VenueFileException>()));
    });
  });

  group("mpv's arguments", () {
    const card = CardOutputConfig(id: _motuId, name: 'MOTU', channels: 8, mask: 0x63F, bits: 24, routes: [1, 1, 2]);
    AudioConfig audio({String? device = _motuId, bool withCard = true}) => AudioConfig(
        output: AudioOutput.card, device: device, channels: 4, extra: {if (withCard) CardOutputConfig.key: card.toJson()});

    test('exclusive, 48 kHz, the card layout and format, its patch, its device', () {
      final a = buildMpvArgs(MpvLaunchConfig(ipcPath: 'p', audio: audio()));
      expect(a, containsAll(['--audio-exclusive=yes', '--audio-channels=fl-fr-fc-lfe-bl-br-sl-sr', '--audio-format=s32', '--audio-samplerate=48000']));
      expect(a, contains('--af=@card:lavfi=[pan=FL+FR+FC+LFE+BL+BR+SL+SR|c0=c0|c1=c0|c2=c1]'));
      expect(a, containsAll(['--ao=wasapi', '--audio-device=$_motuId']));
      expect(a.where((x) => x.startsWith('--wasapi-pcm-tap')), isEmpty);
    });

    test('not found or not chosen: no sound (never Windows\' default output)', () {
      expect(buildMpvArgs(MpvLaunchConfig(ipcPath: 'p', audio: audio(device: null))), contains('--ao=null'));
      expect(buildMpvArgs(MpvLaunchConfig(ipcPath: 'p', audio: audio(withCard: false))), contains('--ao=null'));
    });

    test('the lead is direct (no presentation time T)', () {
      expect(audio().isDirect, isTrue);
      expect(const AudioConfig().isDirect, isFalse);
    });
  });

  group('the engine on a sound card', () {
    late Directory dir;
    late FakeMpv mpv;
    late MpvIpc ipc;
    late ShowEngine engine;
    const graph = '[aid1]aformat=sample_fmts=fltp:channel_layouts=mono[a0];[aid2]aformat=sample_fmts=fltp:channel_layouts=mono[a1]';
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
    const card = CardOutputConfig(id: _motuId, name: 'MOTU', channels: 8, mask: 0x63F, bits: 24, routes: [1, 1, 2, 3]);
    const patch = '@card:lavfi=[pan=FL+FR+FC+LFE+BL+BR+SL+SR|c0=c0|c1=c0|c2=c1|c3=c2]';
    final audio = AudioConfig(output: AudioOutput.card, device: _motuId, channels: 4, extra: {CardOutputConfig.key: card.toJson()});

    Show show() => Show(
          title: 'card',
          audio: audio,
          sync: const SyncConfig(presentationMs: 500, projectorLagMs: 60),
          baseDir: dir.path,
          items: [
            ShowItem(id: 'a', film: 'film.mkv', title: 'Live', aid: 2, extra: {'film_tracks': live}),
            const ShowItem(id: 'b', film: 'film.mkv', title: 'Master', extra: {'film_tracks': master}),
          ],
        );

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('card_test');
      await File('${dir.path}${Platform.pathSeparator}film.mkv').writeAsString('x');
      mpv = FakeMpv();
      ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
      engine = ShowEngine(show: show(), audioCheckTimeout: const Duration(milliseconds: 300));
      await engine.bind(ipc, reattached: false);
      await settle();
      mpv.props['current-ao'] = 'wasapi';
      mpv.audioOut = {'samplerate': 48000, 'channels': '7.1', 'channel-count': 8, 'format': 's32'};
    });
    tearDown(() async {
      await engine.dispose();
      await ipc.close();
      await dir.delete(recursive: true);
    });

    Map<String, Object?> lastOpts() => (mpv.lastCommand('loadfile')![4]! as Map).cast<String, Object?>();

    test("a live film: Inclusia's mapping, then the card's routes; no T in the lead; the check passes", () async {
      expect(engine.state.lead.leadMs, 0, reason: 'direct: no presentation time');
      await engine.cue(0);
      await until(() => engine.state.audioOk, 'the audio check');
      final o = lastOpts();
      expect((o['lavfi-complex'], o['af']), (graph, patch));
      expect(engine.state.alarms, isEmpty);
      mpv.props['af'] = [
        {'name': 'lavfi', 'label': cardFilterLabel}
      ];
      expect(await checkAudio(ipc, engine.show.audio, engine.state.lead), isEmpty);
      mpv.props['audio-out-params'] = {'samplerate': 44100, 'channels': 'stereo', 'channel-count': 2, 'format': 'float'};
      expect((await checkAudio(ipc, engine.show.audio, engine.state.lead)).map((m) => m.code), ['audio.card_format']);
    });

    test('a prepared master: its versions through the routes', () async {
      await engine.cue(1);
      await until(() => engine.state.itemIndex == 1 && engine.state.audioOk, 'the master');
      expect(lastOpts()['af'], patch);
    });

    test('the test tone of one output, never under a film', () async {
      await engine.showTest(const TestSignal(audio: 'tone.wav', osd: 'Output 3', cardOutput: 3));
      await settle();
      expect(lastOpts()['af'], '@cardtone:lavfi=[pan=FL+FR+FC+LFE+BL+BR+SL+SR|c2=c0]');
      expect(engine.state.test?.cardOutput, 3);
      await engine.endTest();
      await engine.cue(0);
      await until(() => engine.state.itemIndex == 0, 'the film');
      expect(engine.testRefusal()?.code, 'engine.test_film');
    });

    test('the switch to the card between films: exclusive, its layout and format at 48 kHz', () async {
      await engine.switchSoundOutput(audio);
      expect((mpv.props['audio-exclusive'], mpv.props['audio-channels'], mpv.props['audio-format'], mpv.props['audio-samplerate']),
          (true, 'fl-fr-fc-lfe-bl-br-sl-sr', 's32', 48000));
    });
  });
}
