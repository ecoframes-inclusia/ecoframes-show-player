// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.21.0 (P11j) against the real pinned mpv (C:\tools\mpv, read only; the design notes of the player "Version
/// 0.21.0 (P11j)"): the voice clips' rebuild (made-up recordings at other levels, rates and formats:
/// every clip at -23 LUFS, a peaky one held under -2 dBTP, the FLAC lossless, a language missing, an
/// old clip removed, the same files a second time, wrong ids refused); an announcement through the
/// card's format with nothing converted, ended by mpv; and over music, the music measured live as
/// it ducks under the voice (ffmpeg's astats in mpv) and comes back.
///
/// As the other integration tests: never the hub's card or exclusive mode (`--ao=null`), `--vo=null`.
/// Skipped without mpv or ffmpeg.
@Tags(['mpv'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'mpv_wait.dart';

String? _mpv() {
  final env = Platform.environment['AURACAST_MPV'];
  if (env != null && File(env).existsSync()) return env;
  const pinned = r'C:\tools\mpv-0.40.0\mpv.exe';
  return File(pinned).existsSync() ? pinned : null;
}

String? _ffmpeg() {
  const p = r'C:\Program Files\ffmpeg\bin\ffmpeg.exe';
  if (File(p).existsSync()) return p;
  try {
    return Process.runSync('ffmpeg', ['-version']).exitCode == 0 ? 'ffmpeg' : null;
  } catch (_) {
    return null;
  }
}

final _sep = Platform.pathSeparator;

Future<void> _until(bool Function() cond, String what, {Duration timeout = mpvReadyTimeout}) =>
    until(cond, what, timeout: timeout);

Float64List _tone(double seconds, double dbfs, {double hz = 440, int rate = 48000, int seed = 1}) {
  final a = math.pow(10, dbfs / 20) * math.sqrt2;
  final r = math.Random(seed);
  return Float64List.fromList([
    for (var i = 0; i < (seconds * rate).round(); i++) a * math.sin(2 * math.pi * hz * i / rate) * (0.8 + 0.2 * r.nextDouble()),
  ]);
}

/// A WAV of [x] as 24-bit PCM, or 32-bit float.
Uint8List _wav(Float64List x, {int bits = 24, int rate = 48000}) {
  final float = bits == 32;
  final b = BytesBuilder();
  void u32(int v) => b.add((ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List());
  void u16(int v) => b.add((ByteData(2)..setUint16(0, v, Endian.little)).buffer.asUint8List());
  final data = ByteData(x.length * bits ~/ 8);
  for (var i = 0; i < x.length; i++) {
    if (float) {
      data.setFloat32(i * 4, x[i], Endian.little);
    } else {
      final v = (x[i] * 8388607).round().clamp(-8388608, 8388607);
      data
        ..setUint8(i * 3, v & 0xFF)
        ..setUint8(i * 3 + 1, (v >> 8) & 0xFF)
        ..setUint8(i * 3 + 2, (v >> 16) & 0xFF);
    }
  }
  b.add(ascii.encode('RIFF'));
  u32(36 + data.lengthInBytes);
  b.add(ascii.encode('WAVEfmt '));
  u32(16);
  u16(float ? 3 : 1);
  u16(1);
  u32(rate);
  u32(rate * bits ~/ 8);
  u16(bits ~/ 8);
  u16(bits);
  b.add(ascii.encode('data'));
  u32(data.lengthInBytes);
  b.add(data.buffer.asUint8List());
  return b.takeBytes();
}

void main() {
  final mpvPath = _mpv();
  final ffmpeg = _ffmpeg();
  final skip = mpvPath == null ? 'the pinned mpv is not installed' : (ffmpeg == null ? 'no ffmpeg' : false);
  final mpvCom = mpvPath?.replaceAll(RegExp(r'mpv\.exe$'), 'mpv.com');

  group('the rebuild', () {
    late Directory src, out;
    setUpAll(() async {
      if (skip != false) return;
      src = await Directory.systemTemp.createTemp('voice-src');
      out = await Directory.systemTemp.createTemp('voice-out');
      File('${src.path}${_sep}ids.json').writeAsStringSync(jsonEncode([for (final d in voiceLineDefs) {'n': d.n, 'id': d.id}]));
      File('${src.path}${_sep}script_el.txt').writeAsStringSync('\uFEFF${[for (final d in voiceLineDefs) 'Γραμμή ${d.n}.'].join('\r\n')}\r\n');
      File('${src.path}${_sep}script_en.txt').writeAsStringSync([for (final d in voiceLineDefs) 'Line ${d.n}.'].join('\n'));
      await Directory('${src.path}${_sep}el').create();
      await Directory('${src.path}${_sep}en').create();
      // Ten Greek recordings at levels from -35 to -14 LUFS-ish, 24-bit.
      for (var n = 1; n <= 10; n++) {
        File('${src.path}${_sep}el${_sep}el_${n.toString().padLeft(2, '0')}.wav').writeAsBytesSync(_wav(_tone(0.8, -38.0 + 2.5 * n, seed: n)));
      }
      // English: one at 44.1 kHz, one float, one peaky (a click on a quiet tone: held under -2 dBTP).
      File('${src.path}${_sep}en${_sep}en_01.wav').writeAsBytesSync(_wav(_tone(0.8, -30, rate: 44100), rate: 44100));
      File('${src.path}${_sep}en${_sep}en_02.wav').writeAsBytesSync(_wav(_tone(0.8, -20, hz: 300), bits: 32));
      final peaky = _tone(1.0, -45)..[24000] = 0.9;
      File('${src.path}${_sep}en${_sep}en_03.wav').writeAsBytesSync(_wav(peaky));
      File('${out.path}${_sep}el_99_old.flac').writeAsStringSync('old');
    });
    tearDownAll(() async {
      if (skip != false) return;
      await src.delete(recursive: true);
      await out.delete(recursive: true);
    });

    test('every clip at -23 LUFS (a peaky one held under -2 dBTP), lossless FLAC, the manifest, a language partly missing, the old clip gone',
        () async {
      final r = await buildVoiceAssets(srcDir: src.path, outDir: out.path, mpv: mpvCom!);
      expect(r.ok, isTrue, reason: r.toString());
      expect(r.clips, 13);
      expect(r.languages, {VoiceLang.el, VoiceLang.en});
      expect(r.missing[VoiceLang.el], hasLength(36));
      expect(r.missing[VoiceLang.en], hasLength(43));
      expect(File('${out.path}${_sep}el_99_old.flac').existsSync(), isFalse);
      final lib = VoiceLibrary.load(out.path);
      expect(lib.problems, isEmpty);
      expect(lib.text('sc_ch3', VoiceLang.el), 'Γραμμή 3.', reason: 'the script with its BOM and CRLF');
      expect(lib.text('sc_ch3', VoiceLang.en), 'Line 3.');
      for (final (id, l) in [for (var n = 1; n <= 10; n++) (voiceLineDefs[n - 1].id, VoiceLang.el), ('sc_ch1', VoiceLang.en), ('sc_ch2', VoiceLang.en)]) {
        final x = lib.samples(id, l)!;
        expect(integratedLufs(x), closeTo(voiceTargetLufs, voiceLufsTolerance), reason: '$id ${l.code}');
        expect(truePeakDbtp(x), lessThanOrEqualTo(voiceTruePeakMax), reason: '$id ${l.code}');
      }
      expect(lib.line('sc_ch1')!.clips[VoiceLang.en]!.seconds, closeTo(0.8, 0.01), reason: '44.1 kHz made 48 kHz');
      final peaky = lib.line('sc_ch3')!.clips[VoiceLang.en]!;
      expect(peaky.truePeakDbtp, closeTo(voiceTruePeakMax, 0.3));
      expect(peaky.lufs, lessThan(voiceTargetLufs - 1), reason: 'held by its peak, so under the target');
    }, skip: skip, timeout: const Timeout(Duration(minutes: 10)));

    test('a second run gives the same files; ids that do not match the app are refused', () async {
      final before = {
        for (final f in out.listSync().whereType<File>()) f.uri.pathSegments.last: f.readAsBytesSync(),
      };
      await buildVoiceAssets(srcDir: src.path, outDir: out.path, mpv: mpvCom!);
      for (final f in out.listSync().whereType<File>()) {
        expect(f.readAsBytesSync(), before[f.uri.pathSegments.last], reason: f.path);
      }
      final ids = File('${src.path}${_sep}ids.json');
      final keep = ids.readAsStringSync();
      ids.writeAsStringSync(keep.replaceFirst('"sc_ch2"', '"channel_two"'));
      addTearDown(() => ids.writeAsStringSync(keep));
      await expectLater(buildVoiceAssets(srcDir: src.path, outDir: out.path, mpv: mpvCom),
          throwsA(isA<VoiceBuildException>().having((e) => e.message, 'message', contains('channel_two'))));
    }, skip: skip, timeout: const Timeout(Duration(minutes: 10)));
  });

  group('announcements on the real mpv', () {
    late Directory dir;
    late ShowEngine engine;
    MpvSupervisor? sup;
    final events = <ShowEvent>[];
    final pipe = Platform.isWindows
        ? '\\\\.\\pipe\\ecoframes-show-player-it-p11j-$pid'
        : '${Directory.systemTemp.path}/ecoframes-show-player-it-p11j-$pid.sock';
    MpvIpc ipc() => sup!.ipc!;
    String f(String n) => '${dir.path}$_sep$n';

    setUpAll(() async {
      if (skip != false) return;
      dir = await Directory.systemTemp.createTemp('player-it-p11j');
      final r = await Process.run(ffmpeg!, ['-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'color=c=0x1F3B6B:s=320x180', '-frames:v', '1', f('holding.png')]);
      if (r.exitCode != 0) throw StateError('ffmpeg: ${r.stderr}');
      // The music: 40 s of a 440 Hz tone, stereo; the announcement: 1 kHz on USB 2 alone, 1.5 s.
      final music = _tone(40, -12, seed: 7);
      final st = Int16List(music.length * 2);
      for (var i = 0; i < music.length; i++) {
        st[2 * i] = st[2 * i + 1] = (music[i] * 32767).round();
      }
      File(f('music.wav')).writeAsBytesSync(wav16(st, channels: 2));
      File(f('ecoframes-announce-it-4ch-1.wav')).writeAsBytesSync(wavOfChannels(4, [null, _tone(1.5, -20, hz: 1000), null, null]));
      final show = Show(
        title: 'p11j',
        audio: const AudioConfig(output: AudioOutput.none, channels: 4),
        projector: const ProjectorConfig(fullscreen: false),
        holdingPicture: 'holding.png',
        baseDir: dir.path,
        items: const [ShowItem(id: 'a', film: 'none.mkv')],
      );
      engine = ShowEngine(show: show)..musicFadeOut = const Duration(milliseconds: 200);
      engine.events.listen(events.add);
      final s = MpvSupervisor(mpvPath: mpvPath!, stateDir: dir.path, connectTimeout: const Duration(seconds: 15), ipcTimeout: mpvIpcTimeout);
      s.statusStream.listen(engine.setEngineStatus);
      s.onConnected = (ipc, reattached) => engine.bind(ipc, reattached: reattached);
      sup = s;
      await s.start(MpvLaunchConfig(
          ipcPath: pipe, logFile: f('mpv.log'), audio: show.audio, projector: show.projector, extraArgs: const ['--vo=null']));
      await _until(() => engine.state.output == Output.holding, 'the holding picture');
    });
    tearDownAll(() async {
      if (skip != false) return;
      await sup?.shutdown();
      await engine.dispose();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });

    Announcement ann() => Announcement(
          id: 'it',
          lines: const ['tech_pause'],
          path: f('ecoframes-announce-it-4ch-1.wav'),
          durationS: 1.5,
          captions: const [CaptionCue(startS: 0, endS: 1.5, lineId: 'tech_pause', el: 'Τεχνική διακοπή.', en: 'Technical pause.')],
        );

    test('alone, on the holding picture: the card\'s format with nothing converted; mpv ends it; the picture stays', () async {
      await engine.playAnnouncement(ann());
      Map<Object?, Object?>? o, i;
      await _until(() => engine.state.announcement != null, 'the announcement');
      o = await pollMap(ipc(), 'audio-out-params');
      i = await pollMap(ipc(), 'audio-params');
      expect(o?['channels'], 'quad');
      expect(o?['samplerate'], 48000);
      expect(o?['format'], 's16');
      expect(i?['channels'], 'quad', reason: 'decoded = output: nothing remixed');
      expect(i?['format'], 's16');
      expect(await pollProperty(ipc(), 'current-tracks/video/albumart', ready: (v) => v == true), isTrue,
          reason: 'the holding picture is its picture');
      await _until(() => engine.state.announcement == null, 'its end');
      expect(events.where((e) => e.type == ShowEvent.announcement).last.data['how'], 'ended');
      expect(engine.state.output, Output.holding);
      expect(engine.state.alarms, isEmpty);
    }, skip: skip);

    test('over the music: measured live, the music ducks about 15 dB, the voice on USB 2 alone, then the music back', () async {
      await engine.playMusic(
          MusicCue(entryId: 'm', name: 'Music', genre: 'jazz', kind: MusicKind.folder, tracks: [f('music.wav')], licence: 'test'),
          volume: 100);
      await _until(() => engine.state.music != null, 'the music');
      // The music running through mpv's output before the announcement (polled: a loaded PC opened it
      // seconds late; our gate of 2026-10-04 read the meter before the mix ran).
      await pollMap(ipc(), 'audio-out-params');
      await Future<void>.delayed(const Duration(milliseconds: 800));
      await engine.playAnnouncement(ann());
      expect('${await ipc().tryGet('af')}', contains('announce'));
      // A meter after the mix (ffmpeg's astats, read through mpv's af-metadata), polled until it reads.
      await ipc().command(['af', 'add', '@meter:lavfi=[astats=metadata=1:reset=1]']);
      final rows = <(double, double?, double?, bool)>[];
      final sw = Stopwatch()..start();
      double? lv(Object? m, String k) => m is Map ? double.tryParse('${m[k] ?? ''}') : null;
      Future<void> read() async {
        Object? m;
        try {
          m = await ipc().tryGet('af-metadata/meter');
        } on MpvError {
          m = null; // "error accessing property": the meter has no reading yet
        }
        rows.add((sw.elapsed.inMilliseconds / 1000, lv(m, 'lavfi.astats.1.RMS_level'), lv(m, 'lavfi.astats.2.RMS_level'),
            engine.state.announcement != null));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }

      // During the announcement (1.5 s, or longer on a loaded PC), then 1.5 s of the music back.
      while (engine.state.announcement != null && sw.elapsed < mpvReadyTimeout) {
        await read();
      }
      // (and on until the meter gave a few readings with the music back: a loaded PC gave fewer)
      final back = Stopwatch()..start();
      int afterReadings() => rows.where((r) => !r.$4 && r.$2 != null).length;
      while (back.elapsed < const Duration(milliseconds: 1500) || (afterReadings() < 5 && back.elapsed < mpvReadyTimeout)) {
        await read();
      }
      final during = [for (final r in rows) if (r.$4 && r.$2 != null) r.$2!];
      final after = [for (final r in rows) if (!r.$4 && r.$2 != null) r.$2!];
      expect(during, isNotEmpty, reason: "mpv gave the meter's readings while the voice played: $rows");
      expect(after, isNotEmpty, reason: "mpv gave the meter's readings with the music back: $rows");
      // The music's own level: the median once it is back (the meter resets every frame; the median
      // ignores the frame or two of the duck's release). The duck: the deepest reading under the voice.
      after.sort();
      final full = after[after.length ~/ 2], ducked = during.reduce(math.min);
      print('music on USB 1: ${full.toStringAsFixed(1)} dBFS RMS, ducked ${ducked.toStringAsFixed(1)} dBFS RMS');
      // 15 dB by design (measured 14.9); +-4 dB holds on a loaded PC, where a reading can straddle
      // the duck's ramp; a missing duck (0) or a doubled one (30) still fails.
      expect(full - ducked, greaterThan(11), reason: 'the music ducked on USB 1 (the voice is not there): $rows');
      expect(full - ducked, lessThan(19));
      // While ducked, USB 2 carries the voice over the ducked music.
      final both = [for (final r in rows) if (r.$4 && r.$2 != null && r.$3 != null && r.$2! < full - 11) r.$3! - r.$2!];
      expect(both.any((d) => d > 6), isTrue, reason: 'the voice on USB 2: $rows');
      await _until(() => engine.state.announcement == null, 'its end');
      await pollProperty(ipc(), 'af', ready: (v) => !'$v'.contains('announce'));
      expect('${await ipc().tryGet('af')}', isNot(contains('announce')));
      expect(await ipc().tryGet('volume'), 100);
      expect(engine.state.music, isNotNull, reason: 'the music goes on');
      expect(events.where((e) => e.type == ShowEvent.announcement).last.data['mode'], 'over_music');
      expect(engine.state.alarms, isEmpty);
      await engine.stopMusic(fade: false);
    }, skip: skip);
  });
}
