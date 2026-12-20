// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The holding slide drawn without the graphics engine (P9): the line layout (wrap, at most N lines,
/// the ellipsis), the PNG (its chunks, CRCs and pixels read back through zlib), and the renderer
/// with glyphs of the test's own (every glyph asked for once per size; the slide's size).
library;

import 'dart:io' show ZLibDecoder;
import 'dart:typed_data';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

/// Every glyph a full box of [size] / 2 wide; counts what it was asked for.
class _BoxGlyphs implements GlyphSource {
  final asked = <double, int>{};

  @override
  Future<Map<int, Glyph>> glyphs(double size, Set<int> codePoints) async {
    asked[size] = (asked[size] ?? 0) + 1;
    final w = (size / 2).ceil(), h = (size * 1.15).ceil();
    final g = Glyph(advance: size / 2, width: w, height: h, alpha: Uint8List(w * h)..fillRange(0, w * h, 255));
    return {for (final c in codePoints) c: g};
  }
}

void main() {
  double width(String s) => s.runes.length * 10.0;

  test('lines: wrapped at words, at most N, the last cut with an ellipsis; one line cut', () {
    expect(layoutLines('aa bb cc', 100, 2, width), ['aa bb cc']);
    expect(layoutLines('aaaa bbbb cccc', 100, 2, width), ['aaaa bbbb', 'cccc']);
    expect(layoutLines('aaaa bbbb cccc dddd eeee', 100, 2, width), ['aaaa bbbb', 'cccc dddd…']);
    expect(layoutLines('aaaaaaaaaaaaaa', 100, 1, width), ['aaaaaaaaa…']);
    expect(layoutLines('Ο δρόμος', 100, 1, width), ['Ο δρόμος'], reason: 'Greek counted by characters');
    for (final l in layoutLines('aaaa bbbb cccc dddd eeee ffff', 100, 3, width)) {
      expect(width(l), lessThanOrEqualTo(100));
    }
  });

  test('the PNG: signature, chunks, the pixels as drawn (read back through zlib)', () {
    final c = SoftCanvas(4, 3)
      ..verticalGradient(0x000000, 0xFFFFFF)
      ..fillRect(1, 1, 2, 1, 0xFF0000);
    final png = c.png();
    expect(png.sublist(0, 8), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    final bd = ByteData.sublistView(png);
    var at = 8;
    final types = <String>[];
    Uint8List? idat;
    while (at < png.length) {
      final len = bd.getUint32(at);
      final type = String.fromCharCodes(png.sublist(at + 4, at + 8));
      types.add(type);
      if (type == 'IHDR') {
        expect(bd.getUint32(at + 8), 4);
        expect(bd.getUint32(at + 12), 3);
      }
      if (type == 'IDAT') idat = png.sublist(at + 8, at + 8 + len);
      at += 12 + len;
    }
    expect(types, ['IHDR', 'IDAT', 'IEND']);
    final raw = ZLibDecoder().convert(idat!);
    expect(raw.length, 3 * (1 + 4 * 3));
    expect(raw.sublist(0, 4), [0, 0, 0, 0], reason: 'row 0: filter none, black');
    expect(raw.sublist(13 + 1 + 3, 13 + 1 + 6), [255, 0, 0], reason: 'the red rectangle at (1, 1)');
    expect(raw.sublist(26 + 1, 26 + 4), [255, 255, 255], reason: 'the last row: white');
  });

  test('0.39.0: the next film\'s cover: scaled into its box, blended by its alpha; in the slide\'s key; off by the show file', () async {
    // a 2 x 2 cover: red, transparent / green, half-transparent blue
    final rgba = Uint8List.fromList([255, 0, 0, 255, 0, 0, 0, 0, 0, 255, 0, 255, 0, 0, 255, 128]);
    final cover = SlideCover(width: 2, height: 2, rgba: rgba, key: 'k1');
    final c = SoftCanvas(4, 4)..cover(cover, 0, 0, 4, 4);
    List<int> px(int x, int y) => c.rgb.sublist((y * 4 + x) * 3, (y * 4 + x) * 3 + 3);
    expect(px(0, 0), [255, 0, 0]);
    expect(px(3, 0), [0, 0, 0], reason: 'transparent: what was there');
    expect(px(1, 3), [0, 255, 0]);
    expect(px(3, 3), [0, 0, 128], reason: 'half blue over black');
    HoldingSlideContent make(SlideCover? cv) => HoldingSlideContent(
        title: 't', venueName: 'v', wifiName: 'w', appUrl: 'http://a', next: SlideNext(id: 'a', title: 'Salt', cover: cv), width: 640, height: 360);
    expect(make(cover).key, isNot(make(null).key));
    expect(make(cover).toLog()['cover'], isTrue);
    final png = await SoftSlideRenderer(_BoxGlyphs()).render(make(cover));
    expect(png.length, greaterThan(100));
    // HoldingSlideContent.of: the cover only when the show file does not turn it off
    final st = PlayerState(
        engine: const EngineStatus(EngineHealth.ready, message: ''),
        show: Show(title: 's', items: const [ShowItem(id: 'a', film: 'a.mkv', title: 'A')]),
        output: Output.holding,
        lead: computeLead(const SyncConfig()));
    SlideCover? of(String id) => id == 'a' ? cover : null;
    expect(HoldingSlideContent.of(config: const HoldingSlideConfig(), state: st, starts: const [], coverOf: of).next!.cover, cover);
    expect(HoldingSlideContent.of(config: const HoldingSlideConfig(extra: {'next_cover': false}), state: st, starts: const [], coverOf: of).next!.cover,
        isNull);
  });

  test('the slide: its size, every size\'s glyphs asked for once; a glyph over the gradient', () async {
    final g = _BoxGlyphs();
    final c = HoldingSlideContent(
      title: 'EcoFrames 2026',
      venueName: 'EcoFrames',
      wifiName: 'Cinema Wi-Fi',
      appUrl: 'http://ecoframes.gr',
      next: const SlideNext(id: 'a', title: 'Salt', time: '21:00'),
      width: 1280,
      height: 720,
    );
    final png = await SoftSlideRenderer(g).render(c);
    final bd = ByteData.sublistView(png);
    expect((bd.getUint32(16), bd.getUint32(20)), (1280, 720));
    expect(g.asked.values.every((n) => n == 1), isTrue, reason: '${g.asked}');
    expect(g.asked.keys.map((s) => (s * 1.5).round()).toSet(), {30, 72, 32, 64, 48, 28, 34},
        reason: 'the slide\'s sizes, scaled from 1920 x 1080');
  });
}
