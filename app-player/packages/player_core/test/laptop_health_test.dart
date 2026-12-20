// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// P11v (ADR-0023): plan B for the operator: the hub's new status fields read, each phone stream's
// source line (the hub's word first), the encoder's line, the alarms; the show switch, mpv's tap
// argument and the patched build's check.
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:player_core/src/laptop/opus.dart' show OpusException, OpusLib;
import 'package:test/test.dart';

Map<String, Object?> statusWith({List<Map<String, Object?>>? streams, List<Map<String, Object?>>? phone, Map<String, Object?>? laptop, Map<String, Object?>? plan}) => {
      'state': 'show',
      'broadcasts': [
        for (var i = 0; i < 4; i++) {'index': i + 1, 'enabled': true, 'usb_channel': i},
      ],
      'phone_streams': [
        for (var i = 0; i < 4; i++) {'index': i + 1, 'stream': 5 + i, 'enabled': i < 2, 'usb_channel': 4 + i},
      ],
      'multicast': {
        'enabled': true,
        'running': true,
        'streams': streams ?? [for (var i = 0; i < 4; i++) {'enabled': true, 'packets': 1, 'errors': 0}],
        'phone_streams': phone ?? [for (var i = 0; i < 4; i++) {'enabled': i < 2, 'packets': 1, 'errors': 0}],
        'laptop': ?laptop,
      },
      'plan': ?plan,
    };

EncoderReport report(String state, {List<Map<String, Object?>> streams = const [], bool present = true, String why = ''}) => EncoderReport.fromJson({
      'version': '0.30.0',
      'on': true,
      'state': state,
      'why': why,
      'hub': {'present': present, 'code': 'ok'},
      'tap': {'open': true},
      'streams': streams,
    });

void main() {
  group('the hub\'s status (control-api.md "Film audio plan and laptop-encoded streams")', () {
    test('sources, the laptop and the plan read; a hub without them says nothing', () {
      final h = HubStatus.fromJson(
          statusWith(
            streams: [for (var i = 0; i < 4; i++) {'enabled': true, 'packets': 1, 'errors': 0, 'source': 'hub', 'health': 'ok'}],
            phone: [
              {'enabled': true, 'packets': 0, 'errors': 0, 'source': 'laptop', 'health': 'late'},
              {'enabled': true, 'packets': 0, 'errors': 0, 'source': 'none', 'health': 'missing'},
              {'enabled': false, 'packets': 0, 'errors': 0, 'source': 'off', 'health': 'ok'},
            ],
            laptop: {'on': true, 'present': true, 'placed': true, 'hub_encode_max': 4, 'capacity': 8, 'hub_overload': false, 'handoffs': 0, 'quiet_streams': [6]},
            plan: {'streams': 6, 'planned': 6, 'hub_encoded': 4, 'laptop_encoded': 1, 'quiet': 1, 'bitrate_kbps': 128, 'reason': 'cpu', 'laptop': 'ok', 'text': '6 phone streams - 128 kbit/s (by stream count); 4 by the hub, 1 by the laptop, 1 quiet.'},
          ),
          {'laptop_input': {'accepts': true, 'port': 5100, 'hub_encode_max': 4}});
      expect(h.multicast!.sourceOf(1)!.source, StreamSource.hub);
      expect(h.multicast!.sourceOf(5)!.health, StreamHealth.late);
      expect(h.multicast!.sourceOf(6)!.quiet, isTrue);
      expect(h.multicast!.laptop!.quietStreams, [6]);
      expect(h.plan!.text, startsWith('6 phone streams'));
      expect(h.plan!.quiet, 1);
      expect(h.laptopInput!.accepts, isTrue);
      expect(h.laptopInput!.port, 5100);
      final old = HubStatus.fromJson(statusWith(), {'api': 1});
      expect(old.multicast!.sourceOf(5), isNull);
      expect(old.multicast!.laptop, isNull);
      expect(old.plan, isNull);
      expect(old.laptopInput, isNull);
    });
  });

  group('source lines and alarms', () {
    test('the hub\'s word first; quiet with why; the encoder fills in for an older hub', () {
      final h = HubStatus.fromJson(
          statusWith(phone: [
            {'enabled': true, 'source': 'laptop', 'health': 'ok'},
            {'enabled': true, 'source': 'none', 'health': 'missing'},
          ]),
          null);
      final enc = report('sending', streams: [
        {'stream': 5, 'sending': true, 'source': 'laptop', 'health': 'ok', 'sent': 500},
        {'stream': 6, 'sending': true, 'source': 'laptop', 'health': 'ok', 'sent': 499},
      ]);
      final ls = {for (final l in phoneSources(h, enc)) l.stream: l};
      expect(ls[5]!.byHub, isTrue);
      expect(ls[5]!.msg!.en, 'phones: from the laptop');
      expect(ls[5]!.sent, 500);
      expect(ls[6]!.quiet, isTrue);
      expect(ls[6]!.msg!.en, contains('QUIET'));
      expect(ls[6]!.msg!.en, contains('missing'));
      expect(ls.containsKey(1), isFalse, reason: 'the broadcasts\' streams: the hub said nothing about them here');
      final alarms = laptopAlarms(h, enc);
      expect(alarms.map((m) => m.code), ['laptop.alarm.quiet']);
      expect(alarms.single.i('stream'), 6);

      final older = HubStatus.fromJson(statusWith(), null);
      final ls2 = phoneSources(older, enc);
      expect(ls2.map((l) => l.stream), [5, 6]);
      expect(ls2.every((l) => !l.byHub), isTrue);
      // the encoder without a hub answer says nothing about the sources
      expect(phoneSources(older, report('waiting_hub', present: false, streams: [{'stream': 5}])), isEmpty);
    });

    test('the encoder\'s line and its alarm; the hub\'s overload', () {
      expect(encoderLine(report('sending', streams: [{'stream': 5, 'sending': true}, {'stream': 6, 'sending': false}])).en,
          'Laptop encoder: sending stream 5');
      expect(encoderLine(report('no_key', why: 'the kit needs its PIN for the key (Settings > Kit)')).en, contains('PIN'));
      expect(report('no_sound').trouble, isFalse);
      expect(report('idle').trouble, isFalse);
      expect(report('waiting_hub').trouble, isTrue);
      expect(laptopAlarms(null, report('waiting_hub', present: false)).single.code, 'laptop.alarm.encoder');
      expect(laptopAlarms(null, report('no_input')), isEmpty, reason: 'a hub that takes no laptop frames is a state, not an alarm');
      final h = HubStatus.fromJson(statusWith(laptop: {'on': true, 'hub_overload': true}), null);
      expect(laptopAlarms(h, null).single.code, 'laptop.alarm.overload');
    });
  });

  group('the show and mpv', () {
    test('the show switch: absent = off; the draft writes it only when set', () {
      expect(laptopEncoderOn(const Show()), isFalse);
      expect(laptopEncoderOn(const Show(extra: {'laptop_encoder': true})), isTrue);
      final d = SettingsDraft.fromRoot({'format': 'ecoframes-show', 'version': 1}, baseDir: '.');
      expect(d.values.containsKey(laptopEncoderKey), isFalse);
      d.set(laptopEncoderKey, true);
      expect(d.changes[laptopEncoderKey], true);
    });

    test('mpv gets the tap only when asked', () {
      final with_ = buildMpvArgs(const MpvLaunchConfig(ipcPath: 'p', audio: AudioConfig(channels: 8), pcmTap: 'InclusiaPlayerPcmTap'));
      expect(with_, contains('--wasapi-pcm-tap=InclusiaPlayerPcmTap'));
      expect(with_.indexOf('--wasapi-pcm-tap=InclusiaPlayerPcmTap'), greaterThan(with_.indexOf('--ao=wasapi')));
      expect(buildMpvArgs(const MpvLaunchConfig(ipcPath: 'p')).where((a) => a.contains('pcm-tap')), isEmpty);
      // no sound output, no tap
      expect(buildMpvArgs(const MpvLaunchConfig(ipcPath: 'p', audio: AudioConfig(output: AudioOutput.none), pcmTap: 'x')).where((a) => a.contains('pcm-tap')),
          isEmpty);
    });

    test('the patched build with the tap is recognised by its PROVENANCE', () {
      final d = Directory.systemTemp.createTempSync('p11v-prov');
      try {
        final exe = '${d.path}${Platform.pathSeparator}mpv.exe';
        File(exe).writeAsStringSync('');
        expect(mpvHasPcmTap(exe), isFalse);
        File('${d.path}${Platform.pathSeparator}PROVENANCE.txt').writeAsStringSync(
            'mpv 0.40.0 patched for 16-channel WASAPI exclusive (app-player/tools/mpv16, P11r)\npatches:\nx *./0001-ao_wasapi-exclusive-mode-more-than-8-channels.patch\n');
        expect(mpvHasPcmTap(exe), isFalse, reason: 'P11r\'s build has no tap');
        File('${d.path}${Platform.pathSeparator}PROVENANCE.txt').writeAsStringSync('patches:\ny *./0002-ao-pcm-tap-shared-memory-copy-of-device-samples.patch\n');
        expect(mpvHasPcmTap(exe), isTrue);
        expect(libopusFor(mpvPath: exe), isNull);
        File('${d.path}${Platform.pathSeparator}libopus-0.dll').writeAsStringSync('');
        expect(libopusFor(mpvPath: exe), endsWith('libopus-0.dll'));
      } finally {
        d.deleteSync(recursive: true);
      }
    });

    test('libopus: next to the service (the package) or the path given, never the PATH (0.30.0)', () {
      expect(OpusLib.nextToProgram(), startsWith(File(Platform.resolvedExecutable).parent.path));
      final missing = '${Directory.systemTemp.path}${Platform.pathSeparator}p11v-none${Platform.pathSeparator}libopus-0.dll';
      expect(
          () => OpusLib.load(missing),
          throwsA(isA<OpusException>().having((e) => e.message, 'message', startsWith('cannot load libopus ($missing):'))));
      // The package: inclusia_encoder.exe and libopus-0.dll side by side; the app passes that one.
      final d = Directory.systemTemp.createTempSync('p11v-pkg');
      try {
        final enc = '${d.path}${Platform.pathSeparator}inclusia_encoder.exe';
        File(enc).writeAsStringSync('');
        File('${d.path}${Platform.pathSeparator}libopus-0.dll').writeAsStringSync('');
        expect(libopusFor(encoderExe: enc, mpvPath: r'C:\elsewhere\mpv.exe'), '${d.path}${Platform.pathSeparator}libopus-0.dll');
      } finally {
        d.deleteSync(recursive: true);
      }
    });
  });
}
