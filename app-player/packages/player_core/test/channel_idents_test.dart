// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.1 (I): the channel idents' sound: the stock's music files, one loop (the bed at its level, the voice twice, a
/// seamless seam), the cache, and the soft tone when the music is missing (G: dropped): never an error.
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  final sep = Platform.pathSeparator;
  String f(String name) => '${dir.path}$sep$name';

  setUp(() async => dir = await Directory.systemTemp.createTemp('channel_idents_test'));
  tearDown(() async => dir.delete(recursive: true));

  Float64List sineAt(double rate, double seconds, {double amp = 0.3, double hz = 440}) =>
      Float64List.fromList([for (var i = 0; i < (rate * seconds).round(); i++) amp * math.sin(2 * math.pi * hz * i / rate)]);

  double rmsDb(Float64List x, int from, int to) {
    var e = 0.0;
    for (var i = from; i < to; i++) {
      e += x[i] * x[i];
    }
    return 10 * math.log(e / (to - from)) / math.ln10;
  }

  test('the music files: wav in the folder and its subfolders, no _ or # folders, no sound effects; the calm beds first', () async {
    for (final p in [
      'suno/music-sun-0001_upbeat.wav',
      'suno/music-sun-0006_quiet-bed_curious-focus.wav',
      'suno/music-sun-0009_8-bit-arcade-loop.wav',
      'elevenlabs/el-mus-0003_thinking-bed.wav',
      'elevenlabs/el-mus-0001_calm-tech-bed.wav',
      'elevenlabs/el-mus-0004_arcade-coins.wav',
      '_previews/music-sun-0001_upbeat.mp3',
      '_previews/music-sun-0001_upbeat.wav',
      '#old/x.wav',
      'notes.txt',
    ]) {
      await File(f(p)).create(recursive: true);
    }
    final names = [for (final p in identMusicFiles(dir.path)) p.split(RegExp(r'[\\/]')).last];
    expect(names, [
      'music-sun-0006_quiet-bed_curious-focus.wav',
      'el-mus-0001_calm-tech-bed.wav',
      'el-mus-0003_thinking-bed.wav',
      'music-sun-0001_upbeat.wav',
    ]);
    expect(identMusicFiles(f('missing')), isEmpty, reason: 'G: dropped: no music, no error');
  });

  test('one loop: two intervals long, the voice at 1 s and 1 s + the interval, the bed 20 dB under a film', () {
    final bed = sineAt(48000, 60, amp: 0.2, hz: 300);
    final voice = sineAt(48000, 2, amp: 0.5, hz: 1000);
    final x = identLoop(bed: bed, voice: voice, intervalS: 20);
    expect(x.length, 40 * 48000);
    // the bed alone (no voice between 4 s and 20 s): about -23 - 20 = -43 dB (a sine's LUFS and RMS are close)
    expect(rmsDb(x, 4 * 48000, 20 * 48000), closeTo(-43, 3));
    // the voice at 1..3 s and 21..23 s, far above the bed
    expect(rmsDb(x, 48000 + 100, 3 * 48000 - 100), greaterThan(-12));
    expect(rmsDb(x, 21 * 48000 + 100, 23 * 48000 - 100), greaterThan(-12));
    expect(x.every((v) => v.abs() <= 0.98), isTrue);
    // the seam: the end runs into the start without a jump
    expect((x.last - x.first).abs(), lessThan(0.02));
  });

  test('no music (or too short): the soft tone at the bed level; no voice: the bed alone', () {
    final x = identLoop(bed: null, voice: null, intervalS: 10);
    expect(x.length, 20 * 48000);
    expect(rmsDb(x, 0, x.length), closeTo(-43, 4));
    final y = identLoop(bed: Float64List(100), voice: null, intervalS: 10);
    expect(rmsDb(y, 0, y.length), closeTo(-43, 4), reason: 'a bed too short to loop: the tone');
  });

  test('the maker: a 48 kHz mono WAV in the cache, made once; the music at another rate is resampled; a missing file: the tone', () async {
    // a 44.1 kHz stereo music file
    final music = f('bed.wav');
    final st = sineAt(44100, 30, amp: 0.2, hz: 200);
    await File(music).writeAsBytes(wav16(toPcm16(Float64List.fromList([for (final v in st) ...[v, v]])), channels: 2, rate: 44100));
    final maker = IdentMaker(dir: f('idents'));
    final r = IdentRequest(place: 'USB 5', voiceKey: 'clip:el:sc_ch5', voice: sineAt(48000, 1.5), musicFile: music, intervalS: 20);
    final p = await maker.make(r);
    expect(p, startsWith(f('idents')));
    final clip = readPcmWav(await File(p).readAsBytes())!;
    expect((clip.rate, clip.channels, clip.seconds), (48000, 1, 40.0));
    final made = File(p).statSync().modified;
    expect(await maker.make(r), p, reason: 'from the cache');
    expect(File(p).statSync().modified.isBefore(made), isFalse);
    // another voice: another file
    final r2 = IdentRequest(place: 'USB 6', voiceKey: 'clip:el:sc_ch6', voice: sineAt(48000, 1.5), musicFile: music, intervalS: 20);
    expect(await maker.make(r2), isNot(p));
    // G: gone: the tone, never an error
    final gone = await maker.make(const IdentRequest(place: 'USB 7', voiceKey: 'k7', musicFile: r'Z:\no\such.wav', intervalS: 20));
    expect(readPcmWav(await File(gone).readAsBytes())!.seconds, 40.0);
  });

  test('the show setting: idents by default, off when the show says so', () {
    const d = IdleChannels();
    expect((d.on, d.isDefault, d.musicDir, d.intervalS), (true, true, r'D:\music', 20));
    expect(const IdleChannels(mode: IdleMode.off).on, isFalse);
    expect(IdleMode.of('off'), IdleMode.off);
    expect(IdleMode.of('loud'), isNull);
  });
}
