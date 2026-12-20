// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.45.0 (P12n, our choice of 2026-10-18): (1) every sound the player makes goes to the hall output
/// without Inclusia (the house and pre-show music, the announcements, the sound check, the sync test), mixed for
/// its layout; (2) the venue's sound level on the hall output (mpv's volume-gain, a limiter above 0 dB), never on
/// Inclusia's card; (3) the venue's screen fits the pictures (mpv's margins and crop), its projector input goes by
/// PJLink. The pure rules, the engine on the fake mpv, the pre-show checks and the projector's pre-roll.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_mpv.dart';
import 'load_wait.dart';
import 'preshow_test.dart' show FakeHasher, FakeMedia, FakeSystem;

const _jack = AudioEndpoint(id: 'wasapi/{jack}', name: 'Speakers (Realtek(R) Audio)', active: true, isDefault: true, mixChannels: 2);
const _hdmi = AudioEndpoint(id: 'wasapi/{hdmi}', name: 'AVR (NVIDIA High Definition Audio)', active: true, mixChannels: 6);
const _hub4 = AudioEndpoint(id: 'wasapi/{hub4}', name: 'Speakers (Inclusia Hub 4ch H2)', usbId: '303A:8205', active: true);

Venue _venue({Map<String, Object?>? audio, Map<String, Object?>? screen, Map<String, Object?>? projector}) => VenueFile.fromJson({
      'format': Venue.format,
      'version': 1,
      'id': 'aegli',
      'name': 'Cine Aegli',
      'projector': ?projector,
      'screen': ?screen,
      'audio': ?audio,
    });

ShowVenue _sv(Venue v) => ShowVenue(id: v.id, venue: v);

const _shipped = '../../assets/voice';

/// The recorded announcements are not in the public repository: the group that plays them is skipped without them.
final Object _noClips = File('$_shipped${Platform.pathSeparator}voice.json').existsSync()
    ? false
    : 'the recorded voice clips are not in this repository';

/// The shipped clips with an English set made of copies of the Greek ones (for the routing tests;
/// [enLines] limits which lines have English).
Future<VoiceLibrary> bilingual(Directory dir, {Set<String>? enLines}) async {
  final sep = Platform.pathSeparator;
  final man = jsonDecode(File('$_shipped${sep}voice.json').readAsStringSync()) as Map<String, Object?>;
  for (final l in man['lines']! as List) {
    final line = l as Map<String, Object?>;
    final clips = line['clips']! as Map<String, Object?>;
    final el = clips['el']! as Map<String, Object?>;
    File('$_shipped$sep${el['file']}').copySync('${dir.path}$sep${el['file']}');
    if (enLines == null || enLines.contains(line['id'])) {
      final en = Map<String, Object?>.of(el)..['file'] = 'en_${el['file']}';
      File('$_shipped$sep${el['file']}').copySync('${dir.path}${sep}en_${el['file']}');
      clips['en'] = en;
    }
  }
  File('${dir.path}${sep}voice.json').writeAsStringSync(jsonEncode(man));
  return VoiceLibrary.load(dir.path);
}

void main() {
  final hall = chooseSoundOutput(const AudioConfig(output: AudioOutput.auto, channels: 4), const [_jack]);
  final hall51 = chooseSoundOutput(const AudioConfig(output: AudioOutput.hall, channels: 4), const [_hdmi]);
  final hub = chooseSoundOutput(const AudioConfig(output: AudioOutput.auto, channels: 4), const [_hub4, _jack]);

  group('every sound on the hall output (hall_sound.dart)', () {
    test("the hall's speakers by name: stereo, 5.1, 7.1 in ffmpeg's order; the announcements' speakers", () {
      expect([for (final c in hallChannelNames('stereo')) hallSpeakerLabel(c)], ['Hall L', 'Hall R']);
      expect([for (final c in hallChannelNames('5.1')) hallSpeakerLabel(c)],
          ['Hall L', 'Hall R', 'Hall centre', 'Hall LFE', 'Hall surround L', 'Hall surround R']);
      expect(hallChannelNames('7.1').length, 8);
      expect(hallChannelNames('7.1').last.name, 'Hall side');
      expect(hallSpeechChannels('stereo'), {0, 1});
      expect(hallSpeechChannels('5.1'), {2});
      expect(hallSpeechChannels('7.1'), {2});
    });

    test('the music in the hall layout, float, 48 kHz; the duck in that layout too (first, before the limiter)', () {
      expect(hallMusicFilter('stereo'), 'lavfi=[aresample=48000,aformat=sample_fmts=flt:channel_layouts=stereo]');
      final d = duckFilter(r'C:\x\a.wav', channels: 4, musicGain: 1, voiceS: 2, hallLayout: '5.1');
      expect(RegExp('channel_layouts=5.1').allMatches(d).length, 2, reason: 'the music and the voice both in 5.1');
      expect(d, contains('sample_fmts=flt'));
      expect(d, isNot(contains('s16')));
      // Inclusia's as before
      expect(duckFilter(r'C:\x\a.wav', channels: 4, musicGain: 1, voiceS: 2), contains('sample_fmts=s16:sample_rates=48000:channel_layouts=quad'));
    });

    test('the limiter only above 0 dB, its ceiling -1 dBFS after the gain; the per-file list', () {
      expect(hallLimiterFilter(0), isNull);
      expect(hallLimiterFilter(-6), isNull);
      final l = hallLimiterFilter(6)!;
      expect(l, startsWith('@$hallLimiterLabel:lavfi=[alimiter=limit=0.44668:'));
      expect(l, contains('level=disabled'));
      expect(hallLimiterFilter(20), contains('limit=0.08913'));
      expect(hallAf(0), '');
      expect(hallAf(-3, hallMasterFilter), hallMasterFilter);
      expect(hallAf(3, hallMasterFilter), '$hallMasterFilter,${hallLimiterFilter(3)}');
      expect(hallAf(3), hallLimiterFilter(3));
    });

    test("the venue's level: on the hall output only, within -60..20; the words", () {
      final v = _venue(audio: {'output_gain_db': -6});
      expect(hallGainOf(Show(audio: hall, venue: _sv(v))), -6);
      expect(hallGainOf(Show(audio: hub, venue: _sv(v))), 0, reason: "never Inclusia's card");
      expect(hallGainOf(Show(audio: hall)), 0, reason: 'no venue');
      expect(Show(audio: hub, venue: _sv(v)).hallGainDb, -6);
      expect([gainText(-6), gainText(4.5), gainText(0)], ['-6 dB', '+4.5 dB', '0 dB']);
      expect(hallLevelMsg(-6, hall: true).code, 'sound.level.applied');
      expect(hallLevelMsg(3, hall: true).code, 'sound.level.limited');
      expect(hallLevelMsg(0, hall: true).code, 'sound.level.zero');
      expect(hallLevelMsg(-6, hall: false).code, 'sound.level.hub');
    });

    test('mpv starts with the gain at 0 and room for +20 dB', () {
      final a = buildMpvArgs(MpvLaunchConfig(ipcPath: 'p', audio: hall));
      expect(a, containsAll(['--volume-gain=0', '--volume-gain-max=20']));
    });
  });

  group('announcements, the sound check and the sync test in the hall layout', skip: _noClips, () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('p12n_voice'));
    tearDown(() async => dir.delete(recursive: true));

    test("stereo: the hall's choice on both sides; 5.1: on the centre only, the others silent", () async {
      final lib = await bilingual(dir);
      final st = planAnnouncement(
          lines: ['tech_pause'], channels: hallChannelNames('stereo'), voice: lib, hallChannels: hallSpeechChannels('stereo'), hall: HallVoice.elThenEn, hallOnly: true);
      expect(st.routing, {'Hall L': 'el_en', 'Hall R': 'el_en'});
      expect(st.notes.map((n) => n.code), isEmpty, reason: 'no "Inclusia\'s speaker plays no channel" note');
      final five = planAnnouncement(
          lines: ['tech_pause'], channels: hallChannelNames('5.1'), voice: lib, hallChannels: hallSpeechChannels('5.1'), hall: HallVoice.el, hallOnly: true);
      expect(five.routing['Hall centre'], 'el');
      expect(five.routing['Hall L'], 'none');
      expect(five.perChannel[0]!.every((x) => x == 0), isTrue);
      expect(five.perChannel[2]!.any((x) => x != 0), isTrue);
      final m = AnnouncementMaker(dir: '${dir.path}${Platform.pathSeparator}ann', voice: lib);
      final a = await m.make('tech_pause', ['tech_pause'],
          channels: hallChannelNames('5.1'), hallChannels: hallSpeechChannels('5.1'), hall: HallVoice.el, hallOnly: true);
      expect(a.path, contains('-6ch-hall-'));
      final b = File(a.path).readAsBytesSync();
      final d = ByteData.sublistView(b);
      expect(d.getUint16(22, Endian.little), 6, reason: 'six channels');
      expect(d.getUint32(40, Endian.little), 0x3F, reason: "ffmpeg's 5.1: FL FR FC LFE BL BR");
    });

    test("the sound check names the hall's speakers; its WAV in the hall's layout; the sync test on every channel", () async {
      expect(channelMask(2), 0x3);
      expect(channelMask(6), 0x3F);
      expect(channelMask(8), 0x63F);
      expect(channelMask(4), 0x33);
      final maker = SoundCheckMaker(dir: dir.path);
      final names = hallChannelNames('stereo');
      expect(maker.nameLines(names[0]), ['sc_ch1', 'sc_left']);
      final p = await maker.make(const SoundChoice(SoundKind.tone, channel: 1), names);
      final d = ByteData.sublistView(File(p).readAsBytesSync());
      expect(d.getUint16(22, Endian.little), 2);
      final url = syncTestUrl(4, hallLayout: '5.1');
      expect(url, contains(':c=5.1,'));
      expect(RegExp(r'if\(lt').allMatches(url.split('aevalsrc=').last).length, 6);
      expect(syncTestUrl(4), contains(':c=quad,'));
    });
  });

  group("the venue's screen (screen_fit.dart)", () {
    test('shapes from numbers, ratios and words; nothing from the unknown', () {
      expect(shapeOf('1.85'), 1.85);
      expect(shapeOf('1.85:1'), 1.85);
      expect(shapeOf('2,39'), 2.39);
      expect(shapeOf('16:9'), closeTo(16 / 9, 1e-9));
      expect(shapeOf('16:10'), 1.6);
      expect(shapeOf('4x3'), closeTo(4 / 3, 1e-9));
      expect(shapeOf('flat'), 1.85);
      expect(shapeOf('CinemaScope'), 2.39);
      expect(shapeOf('scope 2.40:1'), 2.4);
      expect(shapeOf('16:9 full'), closeTo(16 / 9, 1e-9));
      expect(shapeOf('big'), isNull);
      expect(shapeOf('185'), isNull);
      expect(maskingOf('none').kind, MaskingKind.none);
      expect(maskingOf('top and bottom').kind, MaskingKind.variable);
      expect(maskingOf('Fixed').kind, MaskingKind.fixed);
      expect(maskingOf('1.66'), (kind: MaskingKind.fixed, shape: 1.66));
      expect(maskingOf('curtains'), (kind: null, shape: null));
      expect(scopeModeOf('letterbox'), ScopeMode.letterbox);
      expect(scopeModeOf('constant_height'), ScopeMode.crop);
      expect(scopeModeOf('Crop'), ScopeMode.crop);
      expect(scopeModeOf('anamorphic lens'), isNull);
      expect(projectorAspectOf('auto'), (shape: null, known: true));
      expect(projectorAspectOf('16:10'), (shape: 1.6, known: true));
      expect(projectorAspectOf('wide'), (shape: null, known: false));
    });

    test("the docs' example (1.85, no masking, letterbox, a 16:10 projector) on a 16:9 output: 2 % black above and below", () {
      final fit = ScreenFit.of(_venue(screen: {'ratio': '1.85', 'masking': 'none', 'scope_mode': 'letterbox'}, projector: {'aspect': '16:10'}));
      expect(fit.problems, isEmpty);
      expect(fit.applies, isTrue);
      final a = fit.area(16 / 9);
      expect((a.left, a.right), (0, 0));
      expect(a.top, closeTo((1 - (16 / 9) / 1.85) / 2, 1e-4));
      expect(a.aspect, closeTo(1.85, 1e-3));
      expect(screenFitMsg(fit, a).code, 'fit.applied');
    });

    test('a scope screen on a 16:9 output: the middle band; a 4:3 screen: the sides; a masking shape narrows the screen', () {
      final scope = ScreenFit.of(_venue(screen: {'ratio': 'scope'})).area(16 / 9);
      expect(scope.top, closeTo(0.1281, 1e-4));
      expect(scope.aspect, closeTo(2.39, 1e-3));
      final academy = ScreenFit.of(_venue(screen: {'ratio': '4:3'})).area(16 / 9);
      expect(academy.left, closeTo(0.125, 1e-4));
      expect(academy.top, 0);
      final masked = ScreenFit.of(_venue(screen: {'ratio': '1.85', 'masking': '1.66'})).area(16 / 9);
      expect(masked.aspect, closeTo(1.66, 1e-3));
      expect(masked.left, greaterThan(0));
      // no screen shape: the whole picture, as before
      expect(ScreenFit.of(_venue(screen: {'masking': 'none'})).area(16 / 9).full, isTrue);
      expect(ScreenFit.of(null).applies, isFalse);
    });

    test('crop cuts only a wider picture, at the sides, to the area; letterbox never', () {
      final crop = ScreenFit.of(_venue(screen: {'ratio': '1.85', 'scope_mode': 'crop'}));
      final a = crop.area(16 / 9);
      expect(crop.cropFor(width: 2048, height: 858, aspect: 2048 / 858, area: a), '1587x858+230+0');
      expect(crop.cropFor(width: 1998, height: 1080, aspect: 1.85, area: a), '', reason: 'the same shape');
      expect(crop.cropFor(width: 1920, height: 1080, aspect: 16 / 9, area: a), '', reason: 'narrower: pillarboxed');
      final lb = ScreenFit.of(_venue(screen: {'ratio': '1.85'}));
      expect(lb.cropFor(width: 2048, height: 858, aspect: 2048 / 858, area: a), '');
    });

    test('an unknown word is named by its field and not applied (old files open as before)', () {
      final fit = ScreenFit.of(_venue(screen: {'ratio': 'big', 'scope_mode': 'zoomy lens'}, projector: {'aspect': 'wide'}));
      expect(fit.problems.map((p) => p.s('field')), ['screen.ratio', 'projector.aspect']);
      expect(fit.scopeMode, ScopeMode.crop, reason: '"zoom" is a known word');
      expect(fit.ratio, isNull);
    });

    test("the projector's input: two digits, or a name mapped to PJLink's types; null for the unknown", () {
      expect(venueInputCode('31'), '31');
      expect(venueInputCode('HDMI1'), '31');
      expect(venueInputCode('HDMI 2'), '32');
      expect(venueInputCode('hdmi'), '31');
      expect(venueInputCode('VGA'), '11');
      expect(venueInputCode('Computer 2'), '12');
      expect(venueInputCode('HDBaseT'), '51');
      expect(venueInputCode('USB'), '41');
      expect(venueInputCode('Video'), '21');
      expect(venueInputCode('SDI 3'), '33');
      expect(venueInputCode('Blu-ray player'), isNull);
      expect(venueInputCode('99'), isNull);
      expect(venueInputCode(''), isNull);
    });
  });

  group('the engine on the fake mpv', () {
    late Directory dir;
    late FakeMpv mpv;
    late MpvIpc ipc;
    late ShowEngine engine;
    final events = <ShowEvent>[];
    String f(String n) => '${dir.path}${Platform.pathSeparator}$n';

    Show show(AudioConfig audio, {Venue? venue, String? music}) => Show(
          title: 'p12n',
          audio: audio,
          baseDir: dir.path,
          holdingPicture: 'holding.png',
          venue: venue == null ? null : _sv(venue),
          items: [
            const ShowItem(id: 'a', film: 'film.mkv', title: 'Film', aid: 1),
            ShowItem.intermissionItem(id: 'i', config: IntermissionConfig(lengthS: 60, music: music)),
            const ShowItem(id: 'b', film: 'film.mkv', title: 'Part 2', aid: 1),
          ],
        );

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('p12n_engine');
      for (final n in ['film.mkv', 'holding.png', 'slide.png', 'music.mp3', 'ann.wav']) {
        await File(f(n)).writeAsString('x');
      }
      events.clear();
      mpv = FakeMpv();
      ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
    });
    tearDown(() async {
      await engine.dispose();
      await ipc.close();
      await dir.delete(recursive: true);
    });

    Future<void> start(Show s) async {
      engine = ShowEngine(show: s, audioCheckTimeout: const Duration(milliseconds: 300))
        ..intermissionSlide = ((next) async => f('slide.png'))
        ..musicFadeOut = const Duration(milliseconds: 20);
      engine.events.listen(events.add);
      await engine.bind(ipc, reattached: false);
      await settle();
    }

    Map<String, Object?> lastOpts() => (mpv.lastCommand('loadfile')![4]! as Map).cast<String, Object?>();

    test("the hall output at -6 dB: mpv's gain set once, the film's own empty list, the audio check passes", () async {
      await start(show(hall, venue: _venue(audio: {'output_gain_db': -6})));
      expect(mpv.props['volume-gain'], -6.0);
      expect(events.where((e) => e.type == ShowEvent.venueOutput).single.data, {'hall_gain_db': -6.0, 'limiter': false});
      mpv.props['current-ao'] = 'wasapi';
      mpv.audioOut = {'samplerate': 48000, 'channels': 'stereo', 'channel-count': 2, 'format': 'float'};
      await engine.cue(0);
      await until(() => engine.state.audioOk, 'the audio check');
      expect(lastOpts()['af'], '');
      mpv.props['volume-gain'] = 0;
      expect((await checkAudio(ipc, engine.show.audio, engine.state.lead, gainDb: -6)).map((m) => m.code), ['audio.gain']);
    });

    test('above 0 dB the limiter goes with every file on the hall output; the audio check takes it', () async {
      await start(show(hall, venue: _venue(audio: {'output_gain_db': 6}), music: 'music.mp3'));
      expect(mpv.props['volume-gain'], 6.0);
      mpv.props['current-ao'] = 'wasapi';
      mpv.audioOut = {'samplerate': 48000, 'channels': 'stereo', 'channel-count': 2, 'format': 'float'};
      await engine.cue(0);
      await until(() => engine.state.audioOk, 'the audio check');
      expect(lastOpts()['af'], hallLimiterFilter(6));
      mpv.props['af'] = [
        {'label': hallLimiterLabel, 'name': 'lavfi'}
      ];
      expect(await checkAudio(ipc, engine.show.audio, engine.state.lead, gainDb: 6), isEmpty);
      await engine.stopToBlack();
      await settle();
      await engine.cue(1);
      await settle(10);
      expect(lastOpts()['af'], '${hallMusicFilter('stereo')},${hallLimiterFilter(6)}', reason: 'the house music in stereo, limited');
    });

    test("Inclusia's card: no gain ever, the music on every channel, the duck added after it (as before)", () async {
      await start(show(hub, venue: _venue(audio: {'output_gain_db': 6}), music: 'music.mp3'));
      expect(mpv.props.containsKey('volume-gain'), isFalse);
      await engine.cue(1);
      await settle(10);
      expect(lastOpts()['af'], musicFilter(4));
      mpv.durations[f('ann.wav')] = 5;
      await engine.playAnnouncement(Announcement(id: 'x', lines: const ['x'], path: f('ann.wav'), durationS: 3, captions: const []));
      await settle();
      expect(mpv.lastCommand('af')!.sublist(0, 2), ['af', 'add']);
    });

    test('the house music on a 5.1 hall output in 5.1; an announcement over it first in the list, in 5.1', () async {
      await start(show(hall51, music: 'music.mp3'));
      await engine.cue(1);
      await settle(10);
      expect(lastOpts()['af'], hallMusicFilter('5.1'));
      mpv.durations[f('ann.wav')] = 5;
      await engine.playAnnouncement(Announcement(id: 'x', lines: const ['x'], path: f('ann.wav'), durationS: 3, captions: const []));
      await settle();
      final c = mpv.lastCommand('af')!;
      expect(c[1], 'pre');
      expect('${c[2]}', contains('channel_layouts=5.1'));
    });

    test("an announcement alone and a sound check on the hall output get the hall's list (the limiter above 0 dB)", () async {
      await start(show(hall, venue: _venue(audio: {'output_gain_db': 3})));
      mpv.durations[f('ann.wav')] = 5;
      await engine.playAnnouncement(Announcement(id: 'x', lines: const ['x'], path: f('ann.wav'), durationS: 3, captions: const []));
      await settle();
      expect(lastOpts()['af'], hallLimiterFilter(3));
      await engine.stopAnnouncement();
      await engine.showTest(TestSignal(sound: const SoundChoice(SoundKind.tone, channel: 0), audio: f('ann.wav')));
      await settle();
      expect(lastOpts()['af'], hallLimiterFilter(3));
    });

    test("a scope screen: every picture in the middle band; a pattern uses the whole picture, then the screen again", () async {
      await start(show(hub, venue: _venue(screen: {'ratio': '2.39'})));
      expect((mpv.props['video-margin-ratio-top'] as num).toDouble(), closeTo(0.1281, 1e-4));
      expect(mpv.props['video-margin-ratio-left'], 0.0);
      final fit = events.where((e) => e.type == ShowEvent.venueOutput).last.data['fit']! as Map;
      expect(fit['aspect'], closeTo(2.39, 1e-3));
      await engine.showTest(TestSignal(picture: f('holding.png'), pattern: PatternId.grid));
      await settle();
      expect(mpv.props['video-margin-ratio-top'], 0.0);
      await engine.endTest();
      await settle();
      expect((mpv.props['video-margin-ratio-top'] as num).toDouble(), closeTo(0.1281, 1e-4));
    });

    test('crop: a scope film on a 1.85 screen loses its sides; the holding picture after it is whole', () async {
      mpv.videoParams = {'w': 2048, 'h': 858, 'aspect': 2048 / 858};
      await start(show(hub, venue: _venue(screen: {'ratio': '1.85', 'scope_mode': 'crop'})));
      await engine.cue(0);
      await settle(10);
      expect(mpv.props['video-crop'], '1587x858+230+0');
      await engine.stopToBlack();
      // (the fake reports its film's params for any picture: the holding picture is 16:9)
      mpv.videoParams = {'w': 1920, 'h': 1080, 'aspect': 16 / 9};
      await engine.showHolding();
      await settle(10);
      expect(mpv.props['video-crop'], '');
    });

    test('no venue: none of it is sent (the margins, the crop, the gain stay as mpv starts them)', () async {
      await start(show(hall));
      await engine.cue(0);
      await settle(10);
      final sent = {for (final c in mpv.commands) if (c[0] == 'set_property') c[1]};
      expect(sent.intersection({'volume-gain', 'video-margin-ratio-top', 'video-margin-ratio-left', 'video-crop'}), isEmpty);
    });
  });

  group('the pre-show checks', () {
    Future<Map<String, CheckResult>> run(AudioConfig audio, {Venue? venue, PjlinkConfig? pjlink}) async {
      final r = await PreShowChecks(system: FakeSystem()..endpoints = const [_jack, _hdmi, _hub4], media: FakeMedia(), hasher: FakeHasher()).run(
          PreShowInput(
              show: Show(audio: audio, venue: venue == null ? null : _sv(venue), projector: ProjectorConfig(pjlink: pjlink)),
              now: DateTime.utc(2026, 10, 18, 18)));
      return {for (final x in r) x.id: x};
    }

    test('where each sound goes: all to the hall device, the music on both sides, the level', () async {
      final r = await run(hall, venue: _venue(audio: {'output_gain_db': -4}));
      final s = r['sound_routes']!;
      expect(s.status, CheckStatus.pass);
      expect(s.detail, startsWith('all to Speakers (Realtek(R) Audio) (stereo): the films'));
      expect(s.detail, contains('(both sides)'));
      expect(s.detail, contains("the venue's level -4 dB"));
      final five = await run(hall51);
      expect(five['sound_routes']!.detail, contains('front left and right'));
      expect(five['sound_routes']!.detail, contains('on the centre'));
      final h = await run(hub, venue: _venue(audio: {'output_gain_db': -4}));
      expect(h['sound_routes']!.detailMsg.code, 'check.sound_routes.hub');
      expect(h['sound_routes']!.detail, contains('not applied'));
    });

    test("the venue's level: a warning above 0 dB on the hall output, a note on Inclusia's card", () async {
      final loud = await run(hall, venue: _venue(audio: {'output_gain_db': 4}));
      expect(loud['venue.level']!.status, CheckStatus.warn);
      expect(loud['venue.level']!.detailMsg.code, 'sound.level.limited');
      expect(loud['venue.level']!.fix, isNotNull);
      final quiet = await run(hall, venue: _venue(audio: {'output_gain_db': -6}));
      expect(quiet['venue.level']!.status, CheckStatus.info);
      final card = await run(hub, venue: _venue(audio: {'output_gain_db': 4}));
      expect(card['venue.level']!.detailMsg.code, 'sound.level.hub');
    });

    test('the screen passes with its words, warns on an unknown word; the input with and without PJLink; the notes', () async {
      final ok = await run(hub,
          venue: _venue(screen: {'ratio': '1.85', 'scope_mode': 'crop'}, projector: {'input': 'HDMI1', 'resolution': '1920x1200'}),
          pjlink: const PjlinkConfig(host: '192.168.1.60'));
      expect(ok['venue.screen']!.status, CheckStatus.pass);
      expect(ok['venue.screen']!.detail, contains('wider ones cropped at the sides'));
      expect(ok['venue.input']!.status, CheckStatus.pass);
      expect(ok['venue.input']!.detail, startsWith('INPT 31 (DIGITAL 1)'));
      expect(ok['venue.notes']!.detail, contains('resolution 1920x1200'));
      final bad = await run(hub, venue: _venue(screen: {'ratio': 'big'}, projector: {'input': 'Blu-ray'}));
      expect(bad['venue.screen']!.status, CheckStatus.warn);
      expect(bad['venue.screen']!.detailMsg.code, 'fit.unknown');
      expect(bad['venue.input']!.status, CheckStatus.warn);
      final note = await run(hub, venue: _venue(projector: {'input': '32'}));
      expect(note['venue.input']!.status, CheckStatus.info);
      expect(note['venue.input']!.detailMsg.code, 'check.venue.input.no_pjlink');
    });
  });

  group("the projector's input at arm (PJLink INPT)", () {
    const on = ProjectorView(
        configured: true, online: true, power: ProjectorPower.on, input: PjlinkInput('32'), inputs: [PjlinkInput('31'), PjlinkInput('32')]);

    test("once per armed start or cued film, only when the projector shows another input it has", () {
      final rule = ProjectorPreroll();
      var a = rule.check(on, armedStart: 's1', wantInput: '31');
      expect(a.input, '31');
      expect(a.banners.map((b) => b.code), contains('projector.input_switch'));
      a = rule.check(on, armedStart: 's1', wantInput: '31');
      expect(a.input, isNull, reason: 'once per start');
      a = rule.check(on, armedStart: null, cued: 'film:2', wantInput: '31');
      expect(a.input, '31', reason: 'a film the operator cued');
      expect(rule.check(on, armedStart: null, cued: null, wantInput: '31').input, isNull);
      expect(rule.check(on, armedStart: 's2', wantInput: '32').input, isNull, reason: 'already on it');
      final missing = rule.check(on, armedStart: 's3', wantInput: '33');
      expect(missing.input, isNull);
      expect(missing.banners.map((b) => b.code), contains('projector.input_missing'));
      const off = ProjectorView(configured: true, online: true, power: ProjectorPower.off, input: PjlinkInput('32'));
      expect(ProjectorPreroll().check(off, armedStart: 's4', wantInput: '31').input, isNull, reason: 'not while it is off');
    });

    test('the Show reads the venue input; nothing without one', () {
      expect(Show(venue: _sv(_venue(projector: {'input': ' HDMI2 '}))).projectorInput, 'HDMI2');
      expect(const Show().projectorInput, isNull);
    });
  });
}
