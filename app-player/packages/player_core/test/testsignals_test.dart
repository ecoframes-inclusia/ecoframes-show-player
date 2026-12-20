// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// P11g: the setup patterns' geometry at the four sizes we named, their pixels, the sound
// check's WAV files and levels, the channels' names, the sync test's source, and the engine on the
// fake mpv (the design notes of the player "Version 0.18.0 (P11g)").
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_mpv.dart';

/// Glyphs as solid boxes (the app draws real ones with its font).
class BoxGlyphs implements GlyphSource {
  @override
  Future<Map<int, Glyph>> glyphs(double size, Set<int> codePoints) async {
    final w = math.max(1, (size * 0.5).round()), h = math.max(1, size.round());
    return {
      for (final c in codePoints)
        c: Glyph(advance: w + 1.0, width: w, height: h, alpha: Uint8List(w * h)..fillRange(0, w * h, c == 0x20 ? 0 : 255)),
    };
  }
}

const sizes = [(1920, 1080), (2048, 1080), (3840, 2160), (1366, 768)];
const words = PatternWords(title: 'GRID', mode: '1920 x 1080 at 60 Hz');

double dbfsRms(Iterable<double> v) {
  var s = 0.0, n = 0;
  for (final x in v) {
    s += x * x;
    n++;
  }
  return 20 * math.log(math.sqrt(s / n)) / math.ln10;
}

double dbfsPeak(Iterable<double> v) => 20 * math.log(v.map((x) => x.abs()).reduce(math.max)) / math.ln10;

/// Channel [ch]'s samples of a 16-bit WAV of [channels] (after its 68-byte header).
List<double> channelOf(Uint8List wav, int channels, int ch) {
  final d = ByteData.sublistView(wav, 68);
  final n = d.lengthInBytes ~/ (2 * channels);
  return [for (var i = 0; i < n; i++) d.getInt16((i * channels + ch) * 2, Endian.little) / 32768];
}

void main() {
  group('pattern geometry', () {
    for (final (w, h) in sizes) {
      group('${w}x$h', () {
        final t = lineUnit(h);

        test('every shape is inside the output; the words name the mode', () {
          for (final id in PatternId.values) {
            final p = makePattern(id, w, h, words);
            expect((p.width, p.height), (w, h));
            for (final r in p.shapes.whereType<FillRect>()) {
              expect(r.x >= 0 && r.y >= 0 && r.right <= w && r.bottom <= h && r.w > 0 && r.h > 0, isTrue, reason: '$id $r');
            }
            final labels = p.shapes.whereType<Label>().map((l) => l.text).toList();
            if (id.plain) {
              expect(p.shapes, isEmpty, reason: '$id is a pure field');
            } else {
              expect(labels, contains(words.mode), reason: '$id names the output mode');
            }
          }
          expect(makePattern(PatternId.white, w, h, words).background, 0xFFFFFF);
          expect(makePattern(PatternId.black, w, h, words).background, 0);
        });

        test('grid: square cells from the centre, the centre cross, the border on the edge pixels', () {
          final p = makePattern(PatternId.grid, w, h, words);
          final s = gridSpacing(h);
          final cx = w ~/ 2, cy = h ~/ 2;
          expect(s, (h / 8).round());
          final vs = p.rects('grid_v').toList(), hs = p.rects('grid_h').toList();
          final xs = [for (final r in vs) r.x + t ~/ 2], ys = [for (final r in hs) r.y + t ~/ 2];
          // every line a whole multiple of the spacing from the centre, both sides alike
          for (final x in xs) {
            expect((x - cx) % s, 0, reason: 'x=$x');
          }
          for (final y in ys) {
            expect((y - cy) % s, 0, reason: 'y=$y');
          }
          expect(xs.where((x) => x < cx).length, xs.where((x) => x > cx).length);
          expect(ys.where((y) => y < cy).length, ys.where((y) => y > cy).length);
          for (final r in [...vs, ...hs]) {
            expect(r.w == t || r.h == t, isTrue);
          }
          // no line closer to the edge than the spacing allows, and the next one would be off
          expect(xs.first - s, lessThan(t + t ~/ 2 + 1));
          expect(ys.first - s, lessThan(t + t ~/ 2 + 1));
          final cv = p.rects('centre_v').single, ch = p.rects('centre_h').single;
          expect(cv.w, 3 * t);
          expect(cv.x + cv.w ~/ 2, cx);
          expect(ch.y + ch.h ~/ 2, cy);
          final b = p.rects('border').toList();
          expect(b, hasLength(4));
          expect(b.any((r) => r.x == 0 && r.y == 0 && r.w == w && r.h == t), isTrue);
          expect(b.any((r) => r.y == h - t && r.w == w), isTrue);
          expect(b.any((r) => r.x == 0 && r.w == t), isTrue);
          expect(b.any((r) => r.x == w - t && r.w == t), isTrue);
        });

        test('circles: one of 90 % of the height in the middle, four touching the corners, the diagonals', () {
          final p = makePattern(PatternId.circles, w, h, words);
          final rings = p.shapes.whereType<Ring>().toList();
          final c = rings.firstWhere((r) => r.role == 'centre_circle');
          expect((c.cx, c.cy), ((w ~/ 2).toDouble(), (h ~/ 2).toDouble()));
          expect(c.r, closeTo(h * 0.45, 1e-9));
          final corners = rings.where((r) => r.role == 'corner_circle').toList();
          expect(corners, hasLength(4));
          for (final r in corners) {
            // the outline's outer edge on both edges of its corner
            final left = r.cx - r.r - r.thickness / 2, top = r.cy - r.r - r.thickness / 2;
            final right = r.cx + r.r + r.thickness / 2, bottom = r.cy + r.r + r.thickness / 2;
            expect(left.abs() < 0.01 || (right - w).abs() < 0.01, isTrue);
            expect(top.abs() < 0.01 || (bottom - h).abs() < 0.01, isTrue);
          }
          final d = p.shapes.whereType<Line>().toList();
          expect(d, hasLength(2));
          expect({(d[0].x0, d[0].y0, d[0].x1, d[0].y1), (d[1].x0, d[1].y0, d[1].x1, d[1].y1)},
              {(0.0, 0.0, w.toDouble(), h.toDouble()), (w.toDouble(), 0.0, 0.0, h.toDouble())});
          // the overscan marks 2.5 % and 5 % in from each edge
          final marks = p.rects('overscan').toList();
          expect(marks, hasLength(8));
          expect(marks.any((r) => r.x + t ~/ 2 == (w * 0.05).round()), isTrue);
          expect(marks.any((r) => r.y + t ~/ 2 == h - 1 - (h * 0.025).round()), isTrue);
        });

        for (final id in [PatternId.frame185, PatternId.frame239, PatternId.frame169, PatternId.frame43]) {
          test('${id.ratioLabel}: the largest frame of its ratio, centred, its safe areas 93 % and 90 %', () {
            final p = makePattern(id, w, h, words);
            final f = p.rects('frame_area').single;
            // its ratio within one pixel, touching two opposite edges, centred within a pixel
            expect(f.w / f.h, closeTo(id.ratio!, 1.5 / math.min(f.w, f.h)));
            expect((f.x == 0 && f.w == w) || (f.y == 0 && f.h == h), isTrue);
            expect((f.x - (w - f.right)).abs() <= 1 && (f.y - (h - f.bottom)).abs() <= 1, isTrue);
            final frame = p.rects('frame').toList();
            expect(frame.first.x, f.x);
            expect(frame.first.y, f.y);
            expect(frame.first.h, 2 * t);
            for (final (role, share) in [('safe_action', actionSafe), ('safe_title', titleSafe)]) {
              final top = p.rects(role).first;
              expect(top.w, (f.w * share).round());
              expect(top.x - f.x, (f.w - top.w) ~/ 2);
              final bottom = p.rects(role).elementAt(1);
              expect(bottom.bottom - top.y, (f.h * share).round());
            }
            expect(p.shapes.whereType<Label>().map((l) => l.text), containsAll([id.ratioLabel, '${f.w} x ${f.h}']));
          });
        }

        test('bars: eight bars over the whole width, 75 % above and 100 % below', () {
          final p = makePattern(PatternId.bars, w, h, words);
          for (final (role, level) in [('bar75', 191), ('bar100', 255)]) {
            final bars = p.rects(role).toList();
            expect(bars, hasLength(8));
            expect(bars.first.x, 0);
            expect(bars.last.right, w);
            for (var i = 1; i < 8; i++) {
              expect(bars[i].x, bars[i - 1].right);
            }
            expect([for (final b in bars) b.color], barColors(level));
          }
          expect(p.rects('bar75').first.h + p.rects('bar100').first.h, h);
        });

        test('ramp: a smooth ramp above, eleven steps of 10 % below', () {
          final p = makePattern(PatternId.ramp, w, h, words);
          final r = p.shapes.whereType<Ramp>().single;
          expect((r.x, r.w), (0, w));
          final steps = p.rects('step').toList();
          expect([for (final s in steps) s.color & 0xFF], [0, 26, 51, 77, 102, 128, 153, 179, 204, 230, 255]);
          expect(steps.first.x, 0);
          expect(steps.last.right, w);
        });

        test('levels: near-black patches on black, near-white ones on white', () {
          final p = makePattern(PatternId.levels, w, h, words);
          final b = p.rects('black_step').toList(), wh = p.rects('white_step').toList();
          expect([for (final r in b) r.color & 0xFF], blackSteps);
          expect([for (final r in wh) r.color & 0xFF], whiteSteps);
          for (final r in b) {
            expect(r.bottom <= h ~/ 2, isTrue);
          }
          for (final r in wh) {
            expect(r.y >= h ~/ 2, isTrue);
          }
          expect(blackSteps, contains(16));
          expect(whiteSteps, contains(235));
        });
      });
    }

    test('lines are 1 pixel up to 1080 lines and 2 at 2160', () {
      expect([lineUnit(768), lineUnit(1080), lineUnit(1200), lineUnit(2160)], [1, 1, 1, 2]);
    });

    test('1920 x 1080: the grid lines where an operator would count them', () {
      final p = makePattern(PatternId.grid, 1920, 1080, words);
      expect([for (final r in p.rects('grid_v')) r.x], [15, 150, 285, 420, 555, 690, 825, 1095, 1230, 1365, 1500, 1635, 1770, 1905]);
      expect([for (final r in p.rects('grid_h')) r.y], [135, 270, 405, 675, 810, 945]);
      expect(frameRect(1920, 1080, 1.85), (x: 0, y: 21, w: 1920, h: 1038));
      expect(frameRect(1920, 1080, 2.39), (x: 0, y: 138, w: 1920, h: 803));
      expect(frameRect(1920, 1080, 4 / 3), (x: 240, y: 0, w: 1440, h: 1080));
      expect(frameRect(2048, 1080, 1.85), (x: 25, y: 0, w: 1998, h: 1080));
      expect(frameRect(2048, 1080, 2.39), (x: 0, y: 111, w: 2048, h: 857));
    });

    test('a size too small is refused', () {
      expect(() => makePattern(PatternId.grid, 32, 32, words), throwsArgumentError);
    });

    test('the mode in words', () {
      expect(const ProjectorMode(1920, 1080, refreshHz: 60).label, '1920 x 1080 at 60 Hz');
      expect(const ProjectorMode(3840, 2160, refreshHz: 59.94).label, '3840 x 2160 at 59.94 Hz');
      expect(const ProjectorMode(1366, 768).label, '1366 x 768');
      expect(const ProjectorMode.unknown().known, isFalse);
    });
  });

  group('pattern pixels', () {
    int px(SoftCanvas c, int x, int y) {
      final i = (y * c.width + x) * 3;
      return (c.rgb[i] << 16) | (c.rgb[i + 1] << 8) | c.rgb[i + 2];
    }

    final r = PatternRenderer(BoxGlyphs());

    test('grid: white lines and border, black cells', () async {
      final c = await r.draw(makePattern(PatternId.grid, 1366, 768, words));
      expect(px(c, 0, 0), 0xFFFFFF);
      expect(px(c, 1365, 767), 0xFFFFFF);
      expect(px(c, 683, 10), 0xFFFFFF); // the centre line
      expect(px(c, 683 + 96, 10), 0xFFFFFF); // the next one
      expect(px(c, 683 + 48, 50), 0); // inside a cell
      expect(px(c, 683 + 96 + 1, 50), 0); // one pixel wide
    });

    test('fields, steps, the ramp and a circle', () async {
      expect(px(await r.draw(makePattern(PatternId.white, 200, 100, words)), 99, 50), 0xFFFFFF);
      expect(px(await r.draw(makePattern(PatternId.black, 200, 100, words)), 99, 50), 0);
      final lv = makePattern(PatternId.levels, 1920, 1080, words);
      final c = await r.draw(lv);
      final patch = lv.rects('black_step').first;
      expect(px(c, patch.x + 2, patch.y + 2), grey(1));
      expect(px(c, 2, 2), 0);
      final wpatch = lv.rects('white_step').first;
      expect(px(c, wpatch.x + 2, wpatch.y + 2), grey(254));
      final ramp = await r.draw(makePattern(PatternId.ramp, 1920, 1080, words));
      expect(px(ramp, 0, 5), 0);
      expect(px(ramp, 1919, 5), 0xFFFFFF);
      expect(px(ramp, 960, 5) & 0xFF, closeTo(128, 1));
      final circles = await r.draw(makePattern(PatternId.circles, 1920, 1080, words));
      expect(px(circles, 960, 540 - 486) & 0xFF, greaterThan(200)); // on the big circle's top
      expect(px(circles, 960, 540 - 430), 0); // inside it
    });

    test('a PNG of the size, and the maker keeps it', () async {
      final dir = await Directory.systemTemp.createTemp('patterns');
      try {
        final m = PatternMaker(dir: dir.path, renderer: r);
        const mode = ProjectorMode(1366, 768, refreshHz: 60);
        final a = await m.make(PatternId.bars, mode, words);
        expect(isTestPatternPath(a), isTrue);
        final png = File(a).readAsBytesSync();
        expect(png.sublist(1, 4), 'PNG'.codeUnits);
        final ihdr = ByteData.sublistView(png, 16, 24);
        expect((ihdr.getUint32(0), ihdr.getUint32(4)), (1366, 768));
        final when = File(a).lastModifiedSync();
        expect(await m.make(PatternId.bars, mode, words), a);
        expect(File(a).lastModifiedSync().isBefore(when), isFalse);
        expect(await m.make(PatternId.bars, mode, const PatternWords(title: 'ΜΠΑΡΕΣ', mode: '1366 x 768')), isNot(a));
        expect(isTestPatternPath(r'C:\x\holding.png'), isFalse);
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('a 4K pattern is made within seconds', () async {
      final sw = Stopwatch()..start();
      final png = await r.png(makePattern(PatternId.focus, 3840, 2160, words));
      expect(png.length, greaterThan(1000));
      expect(sw.elapsed, lessThan(const Duration(seconds: 20)));
    });
  });

  group('sound check', () {
    test('the WAV is the card\'s format: extensible, 48 kHz, 16 bits, quad or 7.1 mask', () {
      for (final (n, mask) in [(4, 0x33), (8, 0x63F)]) {
        final w = wavOf(n, [(channel: 1, samples: sine(480))]);
        final d = ByteData.sublistView(w);
        expect(String.fromCharCodes(w.sublist(0, 4)), 'RIFF');
        expect(d.getUint16(20, Endian.little), 0xFFFE);
        expect(d.getUint16(22, Endian.little), n);
        expect(d.getUint32(24, Endian.little), 48000);
        expect(d.getUint16(34, Endian.little), 16);
        expect(d.getUint32(40, Endian.little), mask);
        expect(String.fromCharCodes(w.sublist(60, 64)), 'data');
        expect(d.getUint32(64, Endian.little), 480 * n * 2);
        expect(d.getUint32(4, Endian.little), w.length - 8);
      }
    });

    test('the tone: 1 kHz at -20 dBFS RMS (-17 peak) on its channel alone; it loops without a click', () {
      final w = wavOf(4, [(channel: 2, samples: sine(96000))]);
      final ch = channelOf(w, 4, 2);
      expect(dbfsRms(ch), closeTo(-20, 0.05));
      expect(dbfsPeak(ch), closeTo(-17, 0.1));
      for (final o in [0, 1, 3]) {
        expect(channelOf(w, 4, o).every((v) => v == 0), isTrue, reason: 'channel $o is silent');
      }
      // 48 samples a cycle: the last sample leads into the first
      expect(ch.first, 0);
      expect(ch.last, closeTo(-ch[1], 0.0002));
    });

    test('pink noise: -20 dBFS RMS, peaks below -3 dBFS, more energy low than high, the same every time', () {
      final n = pinkNoise(48000 * 4);
      expect(dbfsRms(n), closeTo(-20, 0.05));
      expect(dbfsPeak(n), lessThanOrEqualTo(-3.0));
      expect(pinkNoise(1000), pinkNoise(1000));
      // pink: the difference of neighbouring samples (the high end) is quieter than the noise (white
      // noise's would be 3 dB louder)
      final diff = [for (var i = 1; i < n.length; i++) n[i] - n[i - 1]];
      expect(dbfsRms(diff), lessThan(dbfsRms(n) - 3));
    });

    test('beeps: a channel\'s number when there is no voice', () {
      final b = beeps(3);
      var count = 0;
      for (var i = 1; i < b.length; i++) {
        if (b[i - 1] == 0 && b[i] != 0 && (i < 10 || b.sublist(i - 10, i).every((v) => v == 0))) count++;
      }
      expect(b.length, (0.24 * 48000 * 3).round());
      expect(count, 3);
    });

    test('the channels named: the masters\' order before the kit is heard', () {
      expect([for (final c in channelNames(4, null)) c.name], ['Cinema Original', 'Cinema EL', 'Cinema AD', 'Cinema KIDS']);
      expect(channelNames(4, null)[2].detail, 'Audio description');
      final eight = channelNames(8, const []);
      expect([for (final c in eight) '${c.name} ${c.side}'],
          ['Cinema Original L', 'Cinema Original R', 'Cinema EL L', 'Cinema EL R', 'Cinema AD L', 'Cinema AD R', 'Cinema KIDS L', 'Cinema KIDS R']);
    });

    test('the channels named by the kit\'s broadcasts: their routes, programme or language, pairs', () {
      HubBroadcast b(int i, String name, int ch, {int mixWith = -1, String lang = '', String info = '', bool on = true}) =>
          HubBroadcast.fromJson({
            'index': i,
            'enabled': on,
            'name': name,
            'lang': lang,
            'program_info': info,
            'usb_channel': ch,
            'mix': mixWith >= 0,
            'mix_with': mixWith,
          }, i - 1);
      final four = channelNames(4, [
        b(1, 'Cinema Original', 0, lang: 'eng'),
        b(2, 'Cinema EL', 1, lang: 'ell'),
        b(3, 'Cinema AD', 2, info: 'Audio description'),
        b(4, 'Cinema KIDS', 3, on: false),
      ]);
      expect([for (final c in four) c.name], ['Cinema Original', 'Cinema EL', 'Cinema AD', 'Channel 4']);
      expect([for (final c in four) c.detail], ['English', 'Greek', 'Audio description', null]);
      final eight = channelNames(8, [b(1, 'Cinema Original', 0, mixWith: 1), b(2, 'Cinema EL', 3, mixWith: 2)]);
      expect([for (final c in eight.take(4)) '${c.name} ${c.side}'], ['Cinema Original L', 'Cinema Original R', 'Cinema EL L', 'Cinema EL R']);
      expect(eight[4].name, 'Channel 5');
      // two broadcasts on one channel
      expect(channelNames(4, [b(1, 'A', 0), b(2, 'B', 0)]).first.name, 'A + B');
    });

    test('what the voice says', () {
      expect(spokenName(const ChannelName(1, 'Cinema EL')), 'Channel two. Cinema E L.');
      expect(spokenName(const ChannelName(0, 'Cinema Original', side: 'L')), 'Channel one. Cinema Original, left.');      expect(spokenName(const ChannelName(2, 'Ακουστική περιγραφή')), 'Channel three.');
      expect(spokenName(const ChannelName(3, 'Channel 4')), 'Channel four. Channel 4.');
    });

    test('a choice by its id', () {
      for (final c in [const SoundChoice(SoundKind.tone, channel: 1), const SoundChoice(SoundKind.noise), const SoundChoice(SoundKind.voice, channel: 7)]) {
        expect(SoundChoice.fromId(c.id), c);
      }
      expect(const SoundChoice(SoundKind.tone, channel: 1).id, 'tone_1k/2');
      expect(SoundChoice.fromId('x/1'), isNull);
    });

    test('a walk: each channel says its name, then plays the signal, one after the other', () {
      final names = channelNames(4, null);
      final voice = {for (var i = 0; i < 4; i++) i: Float64List.fromList(List.filled(4800, 0.1))};
      final segs = soundSegments(const SoundChoice(SoundKind.tone), names, voice);
      final onChannels = [for (final s in segs) if (s.channel >= 0) s.channel];
      expect(onChannels, [0, 0, 1, 1, 2, 2, 3, 3]);
      final single = soundSegments(const SoundChoice(SoundKind.noise, channel: 2), names, voice);
      expect([for (final s in single) s.channel], [2]);
      expect(single.single.samples.length, 480000);
      final v = soundSegments(const SoundChoice(SoundKind.voice, channel: 1), names, const {});
      expect(v.first.samples.length, beeps(2).length, reason: 'no voice: two beeps for channel 2');
    });

    test('the maker: the voice on its channel at the loudness of the clips (0.21.0: -23 LUFS, peaks under -3 dBFS), or beeps without one; kept', () async {
      final dir = await Directory.systemTemp.createTemp('soundcheck');
      try {
        final spoken = <String>[];
        final m = SoundCheckMaker(dir: dir.path, speech: _FakeSpeech(spoken));
        final names = channelNames(4, null);
        final p = await m.make(const SoundChoice(SoundKind.voice, channel: 1), names);
        expect(isSoundCheckPath(p), isTrue);
        expect(spoken, ['Channel two. Cinema E L.']);
        expect(m.lastHadVoice, isTrue);
        final w = File(p).readAsBytesSync();
        final ch = channelOf(w, 4, 1);
        expect(integratedLufs(Float64List.fromList(ch)), closeTo(SoundLevels.voiceLufs, 1.0), reason: 'the second of silence of the loop counts in the blocks across its edge');
        expect(dbfsPeak(ch), lessThanOrEqualTo(-3));
        expect(channelOf(w, 4, 0).every((v) => v == 0), isTrue);
        expect(await m.make(const SoundChoice(SoundKind.voice, channel: 1), names), p);
        expect(spoken, hasLength(1), reason: 'spoken once');
        final quiet = SoundCheckMaker(dir: dir.path);
        final q = await quiet.make(const SoundChoice(SoundKind.voice, channel: 1), names);
        expect(quiet.lastHadVoice, isFalse);
        expect(q, isNot(p));
        final tone = await quiet.make(const SoundChoice(SoundKind.tone, channel: 3), names);
        expect(dbfsRms(channelOf(File(tone).readAsBytesSync(), 4, 3)), closeTo(-20, 0.05));
        expect(quiet.lastHadVoice, isTrue, reason: 'a tone on one channel needs no voice');
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('a WAV read back, and speech made 48 kHz', () {
      final w = wavOf(4, [(channel: 0, samples: Float64List.fromList([0.5, -0.5, 0.25]))]);
      final r = readWavMono(w)!;
      expect(r.rate, 48000);
      expect(r.samples, [16384, -16384, 8192]);
      expect(resampleTo48k(Int16List.fromList(List.filled(16000, 7)), 16000).length, 48000);
      expect(readWavMono(Uint8List(10)), isNull);
    });

    test('the sync test: a flash and a beep every 2 s, the card\'s layout in 16 bits', () {
      final q = syncTestUrl(4), e = syncTestUrl(8);
      expect(q, startsWith('av://lavfi:'));
      expect(q, contains("drawbox=c=white:t=fill:enable='lt(mod(t,2),0.04)'"));
      expect(q, contains(':c=quad,aformat=sample_fmts=s16[out1]'));
      expect(e, contains(':c=7.1,'));
      expect(RegExp(r'if\(lt').allMatches(q.split('aevalsrc=')[1]).length, 4);
      expect(RegExp(r'if\(lt').allMatches(e.split('aevalsrc=')[1]).length, 8);
      expect(q, contains('0.1414*sin(2*PI*1000*t)'));
      expect(isSyncTestUrl(q), isTrue);
    });
  });

  group('the test signal', () {
    const mode = ProjectorMode(1920, 1080, refreshHz: 60);
    test('a pattern keeps a sound under it; a sound keeps the pattern; the sync test stands alone', () {
      const sound = TestSignal(sound: SoundChoice(SoundKind.tone, channel: 0), audio: 'a.wav', osd: 'USB 1');
      final both = sound.withPattern(PatternId.grid, 'g.png', mode);
      expect((both.pattern, both.picture, both.audio, both.osd), (PatternId.grid, 'g.png', 'a.wav', null));
      final alone = both.withSound();
      expect((alone.pattern, alone.audio), (PatternId.grid, null));
      final sync = TestSignal(sync: true, audio: syncTestUrl(4), osd: 'SYNC');
      final after = sync.withPattern(PatternId.bars, 'b.png', mode);
      expect((after.sync, after.audio, after.sound), (false, null, null));
    });

    test('kept as JSON for a restarted app; the log has no paths', () {
      const t = TestSignal(
          pattern: PatternId.focus,
          picture: 'f.png',
          sound: SoundChoice(SoundKind.noise, channel: 2),
          audio: 'n.wav',
          mode: ProjectorMode(1920, 1080),
          channel: ChannelName(2, 'Cinema AD', detail: 'Audio description'));
      expect(TestSignal.fromJson(t.toJson()), t);
      expect(t.logData, {'pattern': 'focus', 'sound': 'pink_noise/3', 'mode': '1920 x 1080', 'channel_name': 'Cinema AD'});
    });
  });

  group('the engine', () {
    late Directory dir;
    late FakeMpv mpv;
    late MpvIpc ipc;
    late ShowEngine engine;
    final sep = Platform.pathSeparator;
    String f(String name) => '${dir.path}$sep$name';
    final events = <ShowEvent>[];

    Show show({bool holding = true}) => Show(
          title: 'test',
          audio: const AudioConfig(output: AudioOutput.none, channels: 4),
          sync: const SyncConfig(presentationMs: 500, projectorLagMs: 60),
          holdingPicture: holding ? 'holding.png' : null,
          baseDir: dir.path,
          items: [
            const ShowItem(id: 'a', film: 'film0.mkv'),
            const ShowItem(id: 'b', film: 'film1.mkv'),
          ],
        );

    Future<void> start(Show s) async {
      engine = ShowEngine(show: s, audioCheckTimeout: const Duration(milliseconds: 300));
      engine.events.listen(events.add);
      await engine.bind(ipc, reattached: false);
      await settle();
    }

    TestSignal pattern() => TestSignal(pattern: PatternId.grid, picture: f('ecoframes-test-grid-1920x1080-x.png'), mode: const ProjectorMode(1920, 1080));
    TestSignal tone({bool withPicture = false}) => TestSignal(
        pattern: withPicture ? PatternId.grid : null,
        picture: withPicture ? f('ecoframes-test-grid-1920x1080-x.png') : null,
        sound: const SoundChoice(SoundKind.tone, channel: 1),
        audio: f('ecoframes-sound-tone_1k-2-4ch-x.wav'),
        osd: withPicture ? null : 'SOUND CHECK USB 2',
        channel: const ChannelName(1, 'Cinema EL'));

    setUp(() async {
      events.clear();
      dir = await Directory.systemTemp.createTemp('testsignal_engine');
      for (final n in ['film0.mkv', 'film1.mkv', 'holding.png', 'ecoframes-test-grid-1920x1080-x.png', 'ecoframes-sound-tone_1k-2-4ch-x.wav']) {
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

    test('a pattern over the holding picture, taken down back to it; the log says each', () async {
      await start(show());
      await engine.showTest(pattern());
      await settle();
      expect(engine.state.output, Output.test);
      expect(engine.state.test?.pattern, PatternId.grid);
      expect(engine.state.locked, isFalse);
      expect(mpv.lastCommand('loadfile'), ['loadfile', f('ecoframes-test-grid-1920x1080-x.png'), 'replace']);
      expect(mpv.props['user-data/ecoframes/test'], contains('"pattern":"grid"'));
      await engine.endTest();
      await settle();
      expect(engine.state.output, Output.holding);
      expect(engine.state.test, isNull);
      expect(mpv.props['path'], f('holding.png'));
      expect(mpv.props['user-data/ecoframes/test'], '');
      final t = events.where((e) => e.type == ShowEvent.test).toList();
      expect([for (final e in t) e.data['on']], [true, false]);
      expect(t.first.data['pattern'], 'grid');
      expect(t.last.data['how'], 'operator');
    });

    test('from black, back to black', () async {
      await start(show(holding: false));
      await engine.showTest(pattern());
      await engine.endTest();
      await settle();
      expect(engine.state.output, Output.black);
      expect(mpv.props['idle-active'], true);
    });

    test('refused while a film is loaded: cued, playing, held at its end, armed', () async {
      await start(show());
      await engine.cue(0);
      await settle();
      expect(engine.testRefusal()?.code, 'engine.test_film');
      await expectLater(engine.showTest(pattern()), throwsA(isA<EngineRefused>()));
      expect(engine.state.output, Output.film);
      await engine.play();
      await settle();
      expect(engine.testRefusal()?.code, 'engine.test_film');
      mpv.advance(20);
      await settle(20);
      expect(engine.state.ended || engine.state.output != Output.film, isTrue);
      if (engine.state.output == Output.film) expect(engine.testRefusal()?.code, 'engine.test_film');
      await engine.stopToBlack();
      await engine.arm(1);
      await settle();
      expect(engine.testRefusal()?.code, 'engine.test_film');
      await engine.stopToBlack();
      expect(engine.testRefusal(), isNull);
    });

    test('a sound plays through the card, looped; under a pattern as its picture', () async {
      await start(show());
      mpv.props['pause'] = true;
      await engine.showTest(tone());
      await settle();
      final load = mpv.lastCommand('loadfile')!;
      expect(load.sublist(0, 4), ['loadfile', f('ecoframes-sound-tone_1k-2-4ch-x.wav'), 'replace', -1]);
      // 0.57.0 (H): a sound alone over the holding picture keeps it as its picture, without words
      expect(load[4], {'loop-file': 'inf', 'cover-art-files': f('holding.png'), 'audio-display': 'external-first'});
      expect(mpv.props['pause'], false);
      expect(mpv.lastCommand('osd-overlay')?[2], isNot('ass-events'));
      await engine.showTest(tone(withPicture: true));
      await settle();
      expect(mpv.lastCommand('loadfile')![4],
          {'loop-file': 'inf', 'cover-art-files': f('ecoframes-test-grid-1920x1080-x.png'), 'audio-display': 'external-first'});
      final ev = events.where((e) => e.type == ShowEvent.test).toList();
      expect([for (final e in ev) (e.data['on'], e.data['how'])], [(true, null), (false, 'replaced'), (true, null)]);
      expect(ev.first.data['sound'], 'tone_1k/2');
      expect(ev.first.data['channel_name'], 'Cinema EL');
    });

    test("0.57.0 H: a channel's sound check keeps the holding picture before, during and after; a pattern still replaces it",
        () async {
      await start(show());
      expect(engine.state.output, Output.holding);
      expect(mpv.props['path'], f('holding.png'));
      final n = engine.state.nextIndex;
      // our case of 15:00: the voice on EL - AD's channel
      await engine.showTest(tone());
      await settle();
      expect(engine.state.test?.sound?.channel, 1);
      expect(mpv.props['cover-art-files'] ?? (mpv.lastCommand('loadfile')![4] as Map)['cover-art-files'], f('holding.png'),
          reason: 'the holding picture stays on the screen');
      expect(mpv.commands.where((c) => c.isNotEmpty && c[0] == 'osd-overlay' && c[1] == ShowEngine.testOverlayId && c[2] == 'ass-events'),
          isEmpty, reason: 'no words over the holding picture');
      expect(engine.state.nextIndex, n, reason: 'Next and the playlist as before');
      // another channel: still the holding picture
      await engine.showTest(tone().withSound(
          sound: const SoundChoice(SoundKind.tone, channel: 3), audio: f('ecoframes-sound-tone_1k-2-4ch-x.wav'), osd: 'USB 4'));
      await settle();
      expect((mpv.lastCommand('loadfile')![4] as Map)['cover-art-files'], f('holding.png'));
      await engine.endTest();
      await settle();
      expect(engine.state.output, Output.holding);
      expect(mpv.props['path'], f('holding.png'));
      expect(engine.state.test, isNull);
      expect(engine.state.nextIndex, n);
      // a pattern still replaces the screen
      await engine.showTest(pattern());
      await settle();
      expect(mpv.props['path'], f('ecoframes-test-grid-1920x1080-x.png'));
      await engine.endTest();
    });

    test('0.57.0 H: from black a sound check stays black, without words; back to black', () async {
      await start(show(holding: false));
      await engine.showTest(tone());
      await settle();
      final opts = mpv.lastCommand('loadfile')![4] as Map;
      expect(opts.containsKey('cover-art-files'), isFalse);
      expect(opts['audio-display'], 'no');
      expect(mpv.commands.where((c) => c.isNotEmpty && c[0] == 'osd-overlay' && c[1] == ShowEngine.testOverlayId && c[2] == 'ass-events'),
          isEmpty);
      await engine.endTest();
      await settle();
      expect(engine.state.output, Output.black);
    });

    test('the sync test gets the film\'s lead and is not looped', () async {
      await start(show());
      mpv.props['audio-delay'] = 0.0;
      await engine.showTest(TestSignal(sync: true, audio: syncTestUrl(4), osd: 'SYNC TEST'));
      await settle();
      expect(mpv.props['audio-delay'], -0.44);
      expect(mpv.lastCommand('loadfile')![4], isEmpty);
      expect(engine.state.test?.sync, isTrue);
    });

    test('BLACKOUT over a pattern and a sound: the picture goes; the sound stops only with Shift+B', () async {
      await start(show());
      await engine.showTest(tone(withPicture: true));
      await engine.setBlackout(true);
      await settle();
      expect(mpv.props['vid'], 'no');
      expect(mpv.props['pause'], false);
      await engine.setBlackout(false);
      await engine.setBlackout(true, keepSound: false);
      await settle();
      expect(mpv.props['pause'], true);
      await engine.setBlackout(false);
      await settle();
      expect(mpv.props['vid'], 'auto');
      expect(mpv.props['pause'], false);
      expect(engine.state.output, Output.test);
    });

    test('a film, Stop to black and the holding picture take the test down', () async {
      await start(show());
      await engine.showTest(pattern());
      await engine.cue(0);
      await settle();
      expect(engine.state.output, Output.film);
      expect(events.lastWhere((e) => e.type == ShowEvent.test).data['how'], 'replaced');
      await engine.stopToBlack();
      await engine.showTest(pattern());
      await engine.stopToBlack();
      expect(events.lastWhere((e) => e.type == ShowEvent.test).data['how'], 'stopped');
      await engine.showTest(pattern());
      await engine.showHolding();
      expect(events.lastWhere((e) => e.type == ShowEvent.test).data['how'], 'holding');
      expect(engine.state.output, Output.holding);
    });

    test('a restarted app sees the pattern in mpv as the test, not a foreign film', () async {
      await start(show());
      await engine.showTest(pattern());
      await settle();
      await engine.dispose();
      engine = ShowEngine(show: show());
      await engine.bind(ipc, reattached: true);
      await settle();
      expect(engine.state.output, Output.test);
      expect(engine.state.test?.pattern, PatternId.grid);
      expect(engine.state.alarms, isEmpty);
    });

    test('a test that cannot play: an alarm, black', () async {
      await start(show());
      mpv.failing.add(f('ecoframes-sound-tone_1k-2-4ch-x.wav'));
      await engine.showTest(tone());
      await settle();
      expect(engine.state.output, Output.black);
      expect(engine.state.alarms.last.code, 'engine.test_error');
    });
  });
}

class _FakeSpeech implements SpeechSource {
  _FakeSpeech(this.spoken);

  final List<String> spoken;

  @override
  Future<({Int16List samples, int rate})?> speak(String text) async {
    spoken.add(text);
    return (samples: Int16List.fromList([for (var i = 0; i < 16000; i++) (8000 * math.sin(i / 10)).round()]), rate: 16000);
  }
}
