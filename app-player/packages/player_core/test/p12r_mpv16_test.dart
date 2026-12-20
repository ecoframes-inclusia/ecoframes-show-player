// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.46.1 (P12r; our kit test of 2026-10-25): the festival package's stock mpv cannot open the 16-channel card
/// ("No suitable audio format found") and the show file's `mpv` comes after the package's copy. The package now
/// brings the patched 16-channel mpv (`app\mpv16`), chosen for a show on a card of more than 8 channels
/// ([needsMpv16]); the pre-show check fails with a plain message whenever such a card meets an mpv that cannot open it.
library;

import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'preshow_test.dart' show FakeHasher, FakeMedia, FakeSystem;

const _hub16 = AudioEndpoint(id: 'wasapi/{hub16}', name: 'Speakers (Inclusia Hub 16ch)', usbId: '303A:8206', active: true);
const _hub8 = AudioEndpoint(id: 'wasapi/{hub8}', name: 'Speakers (Inclusia Hub 8ch)', usbId: '303A:8202', active: true);
const _jack = AudioEndpoint(id: 'wasapi/{jack}', name: 'Speakers (Realtek(R) Audio)', active: true, isDefault: true, mixChannels: 2);

void main() {
  group('chooseMpv and needsMpv16', () {
    const exeDir = r'D:\ShowPlayer\app';
    const stock = r'D:\ShowPlayer\app\mpv\mpv.exe';
    const p16 = r'D:\ShowPlayer\app\mpv16\mpv.exe';
    MpvChoice pick({bool wide = false, String? show, String? cl, Set<String> exists = const {stock, p16}}) =>
        chooseMpv(commandLine: cl, exeDir: exeDir, showFile: show, wide: wide, env: const {}, exists: exists.contains, windows: true);

    test('a show on a card of more than 8 channels takes the package\'s 16-channel copy; others the stock one', () {
      expect(pick(wide: true).toJson(), {'path': p16, 'source': 'bundled'});
      expect(pick().toJson(), {'path': stock, 'source': 'bundled'});
      // an older package without app\mpv16: the stock copy (the pre-show check then says what to do)
      expect(pick(wide: true, exists: const {stock}).path, stock);
    });

    test('--mpv still comes first; the show file\'s mpv still after the package\'s copies', () {
      expect(pick(wide: true, cl: r'C:\x\mpv.exe').source, MpvSource.commandLine);
      expect(pick(wide: true, show: r'C:\tools\player\mpv-0.40.0-p16\mpv.exe').path, p16);
      expect(pick(show: r'C:\tools\player\mpv-0.40.0-p16\mpv.exe').path, stock);
      expect(pick(show: r'C:\y\mpv.exe', exists: const {}).toJson(), {'path': r'C:\y\mpv.exe', 'source': 'show_file'});
    });

    test('needsMpv16: Inclusia\'s card (hub, or automatic) with more than 8 channels, by the show or on Windows\' list', () {
      expect(needsMpv16(const AudioConfig(output: AudioOutput.hub, channels: 16), const []), isTrue);
      expect(needsMpv16(const AudioConfig(output: AudioOutput.auto, channels: 16), const []), isTrue);
      expect(needsMpv16(const AudioConfig(output: AudioOutput.hub, channels: 8), const [_hub16, _jack]), isTrue,
          reason: 'the 16-channel card is connected: a show file of 8 channels does not make the stock mpv open it');
      expect(needsMpv16(const AudioConfig(output: AudioOutput.hub, channels: 8), const [_hub8, _jack]), isFalse);
      expect(needsMpv16(const AudioConfig(output: AudioOutput.hall, channels: 16), const [_hub16]), isFalse);
      expect(needsMpv16(const AudioConfig(output: AudioOutput.none, channels: 16), const [_hub16]), isFalse);
      expect(needsMpv16(const AudioConfig(output: AudioOutput.hub, channels: 8), const [AudioEndpoint(id: 'x', name: 'Speakers (Inclusia Hub 16ch)', usbId: '303A:8206', active: false)]),
          isFalse, reason: 'a card Windows lists as not connected');
    });
  });

  group('the pre-show check', () {
    late Directory dir;
    late String exe;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('p12r_mpv16');
      exe = '${dir.path}${Platform.pathSeparator}mpv.exe';
    });
    tearDown(() => dir.delete(recursive: true));

    Future<CheckResult> mpvRow({int channels = 8, AudioOutput output = AudioOutput.hub, List<AudioEndpoint> eps = const [_jack], int? kit}) async {
      final sys = FakeSystem()..endpoints = eps;
      final r = await PreShowChecks(system: sys, media: FakeMedia(), hasher: FakeHasher(), mpvVersion: (_) async => 'mpv v0.40.0 Copyright')
          .run(PreShowInput(
        show: Show(title: 't', baseDir: dir.path, audio: AudioConfig(output: output, channels: channels)),
        now: DateTime.utc(2026, 10, 25, 16),
        kit: kit == null ? null : KitView(configured: true, url: Uri.parse('http://127.0.0.1:8810'), online: true, hub: HubStatus.fromJson({
                  'uptime_ms': 1000,
                  'state': 'on_air',
                  'on_air': true,
                  'usb': {'mounted': true, 'state': 'streaming', 'channels': kit},
                }, {'usb_channels': kit})),
        mpv: MpvChoice(exe, MpvSource.bundled),
      ));
      return r.singleWhere((x) => x.id == 'mpv');
    }

    void patched() => File('${dir.path}${Platform.pathSeparator}PROVENANCE.txt')
        .writeAsStringSync('mpv 0.40.0 patched for 16-channel WASAPI exclusive and the PCM tap (app-player/tools/mpv16, P11r, P11v)\n');

    test('the 16-channel card on Windows\' list with the stock mpv fails, in plain words, even for a show of 8 channels', () async {
      final r = await mpvRow(eps: const [_hub16, _jack]);
      expect(r.status, CheckStatus.fail);
      expect(r.detailMsg.code, 'check.mpv.wide');
      expect(r.detailMsg.args['channels'], 16);
      expect(r.detail, contains("Inclusia's sound card has 16 channels, but this mpv can open at most 8"));
      expect(r.detail, contains('without sound to the phones and Auracast'));
      expect(r.fixMsg!.code, 'check.mpv.fix_wide');
      expect(r.fix, contains(r'app\mpv16'));
      expect(r.fix, contains('Start Show Player'));
    });

    test('the show\'s 16 channels, or Inclusia\'s status of 16, with the stock mpv fail the same way', () async {
      expect((await mpvRow(channels: 16)).detailMsg.code, 'check.mpv.wide');
      expect((await mpvRow(kit: 16)).detailMsg.code, 'check.mpv.wide');
    });

    test('the patched mpv passes; 8 channels everywhere with the stock mpv passes; the hall output asks for nothing', () async {
      expect((await mpvRow(eps: const [_hub8, _jack])).status, CheckStatus.pass);
      expect((await mpvRow(output: AudioOutput.hall, eps: const [_hub16, _jack])).status, CheckStatus.pass);
      patched();
      final r = await mpvRow(channels: 16, eps: const [_hub16, _jack]);
      expect(r.status, CheckStatus.pass);
      expect(r.detailMsg.code, 'check.mpv.ok16');
    });
  });
}
