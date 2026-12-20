// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.44.0 (P12m; the design notes of the player "Version 0.44.0 (P12m)"): the festival's look on the player's slides
/// (`slide_look` in the show file and the venue file: the rules, the overlay key by key, the settings'
/// write, the colours kept readable, the scrim over a picture, the logo, the default slides unchanged
/// pixel for pixel) and an intermission's own picture (its write, the pre-show check).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

/// Every glyph a full box of [size] / 2 wide.
class _BoxGlyphs implements GlyphSource {
  @override
  Future<Map<int, Glyph>> glyphs(double size, Set<int> codePoints) async {
    final w = (size / 2).ceil(), h = (size * 1.15).ceil();
    final g = Glyph(advance: size / 2, width: w, height: h, alpha: Uint8List(w * h)..fillRange(0, w * h, 255));
    return {for (final c in codePoints) c: g};
  }
}

class _Sys implements SystemProbe {
  @override
  String os = 'linux';
  @override
  Duration localOffset = const Duration(hours: 3);
  @override
  Future<PowerSetting?> power(PowerKey key) async => null;
  @override
  Future<bool?> hasLid() async => null;
  @override
  Future<PowerPlans?> powerPlans() async => null;
  @override
  Future<Map<String, String>?> registry(String key) async => null;
  @override
  Future<NotificationState?> notificationState() async => null;
  @override
  Future<List<DisplayInfo>> displays() async => const [];
  @override
  Future<List<AudioEndpoint>> audioEndpoints() async => const [];
}

Map<String, Object?> _venue({Map<String, Object?>? look}) => {
      'format': 'ecoframes-venue',
      'version': 1,
      'id': 'cine-aegli',
      'name': 'Cine Aegli',
      'slide_look': ?look,
    };

String _show(Map<String, Object?> extra) => jsonEncode({'format': 'ecoframes-show', 'version': 1, 'items': const [], ...extra});

/// The RGB of pixel ([x], [y]) of an 8-bit RGB PNG with no filter (the slides' own PNGs).
List<int> _pixel(Uint8List png, int x, int y) {
  final bd = ByteData.sublistView(png);
  final w = bd.getUint32(16);
  var at = 8;
  final idat = BytesBuilder();
  while (at < png.length) {
    final len = bd.getUint32(at);
    if (String.fromCharCodes(png.sublist(at + 4, at + 8)) == 'IDAT') idat.add(png.sublist(at + 8, at + 8 + len));
    at += 12 + len;
  }
  final raw = ZLibDecoder().convert(idat.takeBytes());
  final o = y * (w * 3 + 1) + 1 + x * 3;
  return raw.sublist(o, o + 3);
}

void main() {
  group('slide_look: the rules', () {
    test('every key, written back as read (colours in capitals), unknown keys kept; empty = none', () {
      final p = <String>[];
      final l = SlideLook.parse({
        'logo': 'logo.png',
        'background_picture': 'art/backdrop.jpg',
        'background': '#0b3d2e',
        'background_bottom': '04140F',
        'text': '#FFFFFF',
        'secondary_text': '#B8C7BF',
        'accent': '#7BC043',
        'scrim': 40,
        'mine': 1,
      }, p)!;
      expect(p, isEmpty);
      expect(l.background, 0x0B3D2E);
      expect(l.backgroundBottom, 0x04140F);
      expect(l.scrim, 40);
      expect(l.toJson(), {
        'mine': 1,
        'logo': 'logo.png',
        'background_picture': 'art/backdrop.jpg',
        'background': '#0B3D2E',
        'background_bottom': '#04140F',
        'text': '#FFFFFF',
        'secondary_text': '#B8C7BF',
        'accent': '#7BC043',
        'scrim': 40,
      });
      expect(SlideLook.parse(const <String, Object?>{}, p), isNull);
      expect(SlideLook.parse(null, p), isNull);
      expect(p, isEmpty);
    });

    test('each problem names its field', () {
      final p = <String>[];
      expect(SlideLook.parse({'background': 'green', 'text': '#12345', 'scrim': 95, 'logo': ''}, p), isNull);
      expect(p, hasLength(4));
      expect(p.where((x) => x.startsWith('slide_look.background: "green" must be a colour "#RRGGBB"')), hasLength(1));
      expect(p.where((x) => x.startsWith('slide_look.text:')), hasLength(1));
      expect(p.where((x) => x.startsWith('slide_look.scrim: 95 must be a whole number 0..90')), hasLength(1));
      expect(p.where((x) => x.startsWith('slide_look.logo:')), hasLength(1));
      final q = <String>[];
      SlideLook.parse('blue', q);
      expect(q.single, startsWith('slide_look: must be an object'));
    });

    test('the show file: read and written; a file without it is written without it (additions only)', () {
      final s = ShowFile.parse(_show({'slide_look': {'logo': 'logo.png', 'accent': '#7BC043'}}), baseDir: '/shows');
      expect(s.slideLook!.logo, 'logo.png');
      expect(s.slideLook!.resolved(s.resolve).logo, '/shows${Platform.pathSeparator}logo.png');
      expect((jsonDecode(ShowFile.encode(s)) as Map)['slide_look'], {'logo': 'logo.png', 'accent': '#7BC043'});
      final plain = ShowFile.parse(_show({}));
      expect(plain.slideLook, isNull);
      expect((jsonDecode(ShowFile.encode(plain)) as Map).containsKey('slide_look'), isFalse);
      expect(() => ShowFile.parse(_show({'slide_look': {'text': 'white'}})),
          throwsA(isA<ShowFileException>().having((e) => e.problems.single, 'problem', startsWith('slide_look.text:'))));
    });

    test('the venue file: checked by the same rules', () {
      expect(VenueFile.fromJson(_venue(look: {'background': '#102030'})).slideLook!.background, 0x102030);
      expect(() => VenueFile.fromJson(_venue(look: {'scrim': -1})),
          throwsA(isA<VenueFileException>().having((e) => e.problems.single, 'problem', startsWith('slide_look.scrim:'))));
      // the documented order: after house, before contacts
      final text = VenueFile.encode(VenueFile.fromJson({..._venue(look: {'text': '#FFFFFF'}), 'contacts': const [], 'house': {'intermission_min': 15}}));
      expect(text.indexOf('"house"') < text.indexOf('"slide_look"') && text.indexOf('"slide_look"') < text.indexOf('"contacts"'), isTrue);
    });
  });

  group('the venue gives a look', () {
    test('key by key: the show\'s own keys win; the venue\'s relative pictures under its folder; listed as filled', () {
      final v = VenueFile.fromJson(_venue(look: {'logo': 'aegli-logo.png', 'background': '#0B3D2E', 'text': '#FFFFFF'}));
      final root = jsonDecode(_show({
        'venue': 'cine-aegli',
        'slide_look': {'background': '#202020'},
      })) as Map<String, Object?>;
      final (out, filled) = VenueOverlay.apply(root, v, venueDir: '/venues');
      expect(out['slide_look'], {'background': '#202020', 'logo': '/venues/aegli-logo.png', 'text': '#FFFFFF'});
      expect(filled, containsAll(['slide_look.logo', 'slide_look.text']));
      expect(filled, isNot(contains('slide_look.background')));
      // a show without a look takes the venue's whole look
      final (out2, _) = VenueOverlay.apply(jsonDecode(_show({'venue': 'cine-aegli'})) as Map<String, Object?>, v, venueDir: '/venues');
      expect((out2['slide_look'] as Map).keys, unorderedEquals(['logo', 'background', 'text']));
      // a show's look that is not an object is left for the loader to name
      final (out3, _) = VenueOverlay.apply({...root, 'slide_look': 'green'}, v, venueDir: '/venues');
      expect(out3['slide_look'], 'green');
    });

    test('loaded through a library: the show has the venue\'s look; a new show from it keeps only its own keys', () {
      final dir = Directory.systemTemp.createTempSync('p12m-venue');
      addTearDown(() => dir.deleteSync(recursive: true));
      final lib = VenueLibrary('${dir.path}${Platform.pathSeparator}venues', secrets: VenueSecrets.memory());
      lib.save(VenueFile.fromJson(_venue(look: {'accent': '#7BC043', 'logo': 'logo.png'})));
      final s = ShowFile.parse(_show({'venue': 'cine-aegli', 'slide_look': {'text': '#FFFFEE'}}), venues: lib);
      expect(s.slideLook!.accent, 0x7BC043);
      expect(s.slideLook!.text, 0xFFFFEE);
      expect(s.slideLook!.logo, endsWith('logo.png'));
      final fresh = SettingsDraft.newShow(current: s).values;
      expect(fresh['slide_look'], {'text': '#FFFFEE'}, reason: "the show's own key, not the venue's");
      expect(SettingsDraft.newShow(current: s)['slide_look.text'], '#FFFFEE');
      expect(SettingsDraft.newShow(current: s)['slide_look.accent'], isNull, reason: 'the venue\'s stays the venue\'s');
    });
  });

  group('Settings: the look\'s fields', () {
    Map<String, Object?> root(Map<String, Object?> extra) => jsonDecode(_show(extra)) as Map<String, Object?>;

    test('set: written under slide_look, the pictures relative to the show file\'s folder; cleared: the key goes', () {
      final base = Platform.isWindows ? r'C:\shows' : '/shows';
      final sep = Platform.pathSeparator;
      final d = SettingsDraft.fromRoot(root({}), baseDir: base);
      expect(d.dirty, isFalse);
      d.set('slide_look.logo', '$base${sep}art${sep}logo.png');
      d.set('slide_look.background', '#0B3D2E');
      d.set('slide_look.scrim', 50);
      expect(d.changes['slide_look'], {'logo': '$base${sep}art${sep}logo.png', 'background': '#0B3D2E', 'scrim': 50});
      final out = EditSettings(d.changes).applyTo(root({}), baseDir: base);
      expect(out['slide_look'], {'logo': 'art/logo.png', 'background': '#0B3D2E', 'scrim': 50});
      expect(d.problems, isEmpty);

      // read back: the picture as the operating system finds it; clearing every key removes the look
      final d2 = SettingsDraft.fromRoot(out, baseDir: base);
      expect((d2['slide_look.logo']! as String).replaceAll(r'\', '/'), '$base/art/logo.png'.replaceAll(r'\', '/'));
      for (final f in SettingsDraft.lookFields) {
        d2.set(f, null);
      }
      final out2 = EditSettings(d2.changes).applyTo(out, baseDir: base);
      expect(out2.containsKey('slide_look'), isFalse);
      // a show without a look that nobody touched gets none written
      expect(SettingsDraft.fromRoot(root({})).values.containsKey('slide_look'), isFalse);
    });

    test('a bad colour is a problem of its field; the keys the window does not edit stay', () {
      final d = SettingsDraft.fromRoot(root({'slide_look': {'secondary_text': '#CCCCCC'}}));
      d.set('slide_look.text', 'white');
      expect(d.problemFor('slide_look.text'), startsWith('slide_look.text: "white" must be a colour'));
      d.set('slide_look.text', '#FAFAFA');
      final out = EditSettings(d.changes).applyTo(root({'slide_look': {'secondary_text': '#CCCCCC'}}));
      expect(out['slide_look'], {'secondary_text': '#CCCCCC', 'text': '#FAFAFA'});
    });
  });

  group('the style: readable on any background', () {
    test('nothing set: the player\'s own look (the slides of 0.43.0)', () {
      expect(SlideStyle.of(null), same(SlideStyle.standard));
      expect(SlideStyle.of(const SlideLook()), same(SlideStyle.standard));
      expect(SlideStyle.of(const SlideLook(logo: 'x.png')).isStandard, isTrue, reason: 'a logo not read: nothing changes');
    });

    test('only the lines\' colour: everything else as the player\'s', () {
      final s = SlideStyle.of(const SlideLook(accent: 0x7BC043));
      expect((s.top, s.bottom, s.text, s.dim, s.highlight), (SlideColors.top, SlideColors.bottom, SlideColors.text, SlideColors.dim, SlideColors.accent));
      expect(s.line, 0x7BC043);
      expect(s.textReplaced, isFalse);
    });

    test('a light background with the default (light) text: the text becomes dark, the smaller lines too', () {
      final s = SlideStyle.of(const SlideLook(background: 0xF4F1E8));
      expect(s.textReplaced, isTrue);
      expect(s.text, 0x000000);
      for (final c in [s.text, s.highlight]) {
        expect(rgbContrast(c, s.top), greaterThanOrEqualTo(SlideStyle.minContrast));
        expect(rgbContrast(c, s.bottom), greaterThanOrEqualTo(SlideStyle.minContrast));
      }
      expect(rgbContrast(s.dim, s.top), greaterThanOrEqualTo(SlideStyle.minContrastSecondary));
    });

    test('the festival\'s colours that read well are kept; the bottom of the gradient is the background darkened', () {
      final s = SlideStyle.of(const SlideLook(background: 0x0B3D2E, text: 0xFFFFFF, accent: 0x7BC043));
      expect(s.textReplaced, isFalse);
      expect((s.top, s.text, s.line, s.highlight), (0x0B3D2E, 0xFFFFFF, 0x7BC043, 0xFFFFFF));
      expect(s.bottom, mixColour(0x0B3D2E, 0, 0.5));
    });

    test('every pair of colours: the text keeps 4.5:1 on both ends of the gradient', () {
      for (final bg in [0x000000, 0x777777, 0xFF0000, 0x00FF00, 0xFFFF00, 0xFFFFFF, 0x2B5192]) {
        for (final tx in [0x000000, 0x808080, 0xFFFFFF, 0xFF0000, 0xF2F0EA]) {
          final s = SlideStyle.of(SlideLook(background: bg, backgroundBottom: bg, text: tx));
          expect(rgbContrast(s.text, s.top), greaterThanOrEqualTo(SlideStyle.minContrast), reason: 'bg $bg text $tx');
        }
      }
    });

    test('a background picture: the scrim as asked on a dark picture, stronger on a bright one', () {
      final dark = SlidePicture(width: 64, height: 36, rgba: solidRgba(64, 36, 0x202020), key: 'dark');
      final bright = SlidePicture(width: 64, height: 36, rgba: solidRgba(64, 36, 0xFFFFFF), key: 'bright');
      expect(SlideStyle.of(const SlideLook(), background: dark).scrim, closeTo(0.6, 1e-9));
      expect(SlideStyle.of(const SlideLook(scrim: 0), background: dark).scrim, 0);
      final s = SlideStyle.of(const SlideLook(scrim: 10), background: bright);
      expect(s.scrim, greaterThan(0.6));
      for (final g in [s.top, s.bottom]) {
        expect(rgbContrast(s.text, mixColour(0xFFFFFF, g, s.scrim)), greaterThanOrEqualTo(SlideStyle.minContrast));
      }
    });
  });

  group('the slides drawn', () {
    HoldingSlideContent holding({SlideStyle style = SlideStyle.standard}) => HoldingSlideContent(
          title: 'EcoFrames 2026',
          venueName: 'EcoFrames',
          wifiName: 'Cinema Wi-Fi',
          appUrl: 'http://ecoframes.gr',
          next: const SlideNext(id: 'a', title: 'Salt', time: '21:00'),
          width: 640,
          height: 360,
          style: style,
        );

    test('the player\'s own look: the same key and the same PNG as before (no file name changes)', () async {
      // the key's formula of 0.43.0
      final old = sha256
          .convert(utf8.encode(jsonEncode(['EcoFrames 2026', 'EcoFrames', 'Cinema Wi-Fi', 'http://ecoframes.gr', 'Salt', '21:00', null, 640, 360, 'slide-1'])))
          .toString();
      expect(holding().key, old);
      const i = IntermissionSlideContent(nextTitle: 'Salt - Part 2/2');
      expect(i.key, sha256.convert(utf8.encode(jsonEncode(['EcoFrames', 'Salt - Part 2/2', 1920, 1080, 'intermission-1']))).toString());
      // the background is the gradient of 0.43.0
      final png = await SoftSlideRenderer(_BoxGlyphs()).render(holding());
      final ref = SoftCanvas(640, 360)..verticalGradient(SlideColors.top, SlideColors.bottom);
      expect(_pixel(png, 639, 200), ref.rgb.sublist((200 * 640 + 639) * 3, (200 * 640 + 639) * 3 + 3));
    });

    test('a look changes the key, the background, the lines; the log says it', () async {
      final st = SlideStyle.of(const SlideLook(background: 0x0B3D2E, backgroundBottom: 0x0B3D2E, accent: 0xFF0000));
      final c = holding(style: st);
      expect(c.key, isNot(holding().key));
      expect(c.toLog()['look'], containsPair('background', '#0B3D2E'));
      final png = await SoftSlideRenderer(_BoxGlyphs()).render(c);
      expect(_pixel(png, 639, 200), [0x0B, 0x3D, 0x2E]);
      // the phones line's rule at y = 958 of 1080 (scaled by 1/3): red
      expect(_pixel(png, 320, (958 / 3).round()), [255, 0, 0]);
      final ipng = await SoftIntermissionRenderer(_BoxGlyphs())
          .render(IntermissionSlideContent(nextTitle: 'Salt', width: 640, height: 360, style: st));
      expect(_pixel(ipng, 5, 5), [0x0B, 0x3D, 0x2E]);
      expect(const IntermissionSlideContent(nextTitle: 'Salt').key,
          isNot(IntermissionSlideContent(nextTitle: 'Salt', style: st).key));
    });

    test('the logo in its box at the top left; the background picture under the scrim', () async {
      final (lw, lh) = slidePixelBox(LogoBox.width, LogoBox.height, 640, 360);
      // a logo half its box wide (the rest transparent), green
      final rgba = Uint8List(lw * lh * 4);
      for (var y = 0; y < lh; y++) {
        for (var x = 0; x < lw ~/ 2; x++) {
          rgba.setRange((y * lw + x) * 4, (y * lw + x) * 4 + 4, [0, 200, 0, 255]);
        }
      }
      final logo = SlidePicture(width: lw, height: lh, rgba: rgba, key: 'logo');
      expect(logoUsedWidth(logo), lw ~/ 2);
      final pic = SlidePicture(width: 640, height: 360, rgba: solidRgba(640, 360, 0x0000FF), key: 'pic');
      final st = SlideStyle.of(const SlideLook(background: 0x000000, backgroundBottom: 0x000000, scrim: 50), logo: logo, background: pic);
      expect(st.scrim, closeTo(0.5, 1e-9));
      for (final png in [
        await SoftSlideRenderer(_BoxGlyphs()).render(holding(style: st)),
        await SoftIntermissionRenderer(_BoxGlyphs()).render(IntermissionSlideContent(nextTitle: 'Salt', width: 640, height: 360, style: st)),
      ]) {
        final at = (LogoBox.x / 3 + 4).round(), y = ((LogoBox.y + LogoBox.height / 2) / 3).round();
        expect(_pixel(png, at, y), [0, 200, 0], reason: 'the logo');
        final b = _pixel(png, 630, 250);
        expect(b[0], 0);
        expect(b[2], inInclusiveRange(120, 135), reason: 'blue under a black scrim of 50 %: $b');
      }
    });
  });

  test("mpv's countdown: the player's colours by default (as 0.43.0), the look's otherwise, outlined in the opposite tone", () {
    final v = IntermissionView(
      title: 'Intermission',
      startedUtc: DateTime.utc(2026, 10, 18, 18),
      endsUtc: DateTime.utc(2026, 10, 18, 18, 15),
      nowUtc: DateTime.utc(2026, 10, 18, 18, 5),
      lengthS: 900,
      itemIndex: 1,
      itemId: 'i1',
    );
    final plain = countdownOverlay(v, const OsdBox());
    expect(plain, contains(r'\3c&H000000&\1c&HF7E6DC&}'));
    expect(plain, contains(r'\3c&H000000&\1c&HEAF0F2&}'));
    final dark = SlideStyle.of(const SlideLook(background: 0xF4F1E8, text: 0x123B2A));
    final o = countdownOverlay(v, const OsdBox(), colours: (text: dark.text, highlight: dark.highlight));
    expect(o, contains(r'\3c&HFFFFFF&\1c&H2A3B12&}'), reason: 'dark words outlined in white');
    expect(o, isNot(contains('F7E6DC')));
  });

  group('an intermission\'s own picture', () {
    test('copyWith(picture): set and cleared in the config\'s extra; the item written and read', () {
      const c = IntermissionConfig(extra: {'prompt': 'Lights'});
      final p = c.copyWith(picture: 'art/interval.png');
      expect(p.picture, 'art/interval.png');
      expect(p.toJson()['picture'], 'art/interval.png');
      expect(p.prompt, 'Lights');
      expect(p.copyWith(picture: null).picture, isNull);
      expect(p.copyWith(lengthS: 600).picture, 'art/interval.png');
      final s = ShowFile.parse(jsonEncode({
        'format': 'ecoframes-show',
        'version': 2,
        'items': [
          {'id': 'i1', 'kind': 'intermission', 'title': 'Intermission', 'intermission': p.toJson()},
        ],
      }));
      expect(s.items.single.intermission!.picture, 'art/interval.png');
      expect(s.items.single.extra.containsKey('from_template'), isFalse, reason: 'an ordinary intermission: the countdown is drawn');
    });

    test('the pre-show checks: the picture present or missing; the look\'s pictures and colours', () async {
      final dir = Directory.systemTemp.createTempSync('p12m-check');
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}${Platform.pathSeparator}interval.png').writeAsBytesSync(const [1]);
      Show show(String picture, Map<String, Object?>? look) => ShowFile.parse(
          jsonEncode({
            'format': 'ecoframes-show',
            'version': 2,
            'slide_look': ?look,
            'items': [
              {
                'id': 'i1',
                'kind': 'intermission',
                'title': 'Intermission',
                'intermission': {'length_s': 600, 'picture': picture},
              },
            ],
          }),
          baseDir: dir.path);
      Future<List<CheckResult>> run(Show s) => PreShowChecks(system: _Sys()).run(PreShowInput(show: s, now: DateTime.utc(2026, 10, 18, 15)));

      var r = await run(show('interval.png', {'logo': 'missing-logo.png'}));
      final pic = r.firstWhere((x) => x.id == 'intermission_picture:i1');
      expect(pic.status, CheckStatus.pass);
      expect(pic.detail, contains('interval.png (the countdown and "Back at" over it)'));
      final look = r.firstWhere((x) => x.id == 'slide_look');
      expect(look.status, CheckStatus.warn);
      expect(look.detailMsg.code, 'check.slide_look.missing');

      r = await run(show('gone.png', {'background': '#FFFFFF', 'text': '#EEEEEE'}));
      expect(r.firstWhere((x) => x.id == 'intermission_picture:i1').status, CheckStatus.warn);
      final replaced = r.firstWhere((x) => x.id == 'slide_look');
      expect(replaced.detailMsg.code, 'check.slide_look.text_replaced');
      expect(replaced.detail, contains('#EEEEEE'));

      r = await run(show('interval.png', {'accent': '#7BC043'}));
      final ok = r.firstWhere((x) => x.id == 'slide_look');
      expect((ok.status, ok.detail), (CheckStatus.pass, "the festival's: the colours"));
      r = await run(show('interval.png', null));
      expect(r.where((x) => x.id == 'slide_look'), isEmpty);
    });
  });

  group('the pictures through ffmpeg', () {
    test('not found, or no ffmpeg: null and why', () async {
      final dir = Directory.systemTemp.createTempSync('p12m-load');
      addTearDown(() => dir.deleteSync(recursive: true));
      final l = SlidePictureLoader(dir: dir.path, ffmpeg: () => null);
      expect(await l.load('${dir.path}/none.png', 10, 10, fill: true), isNull);
      expect(l.failed.values.single, 'not found');
      final f = File('${dir.path}/x.png')..writeAsBytesSync(const [1]);
      expect(await l.load(f.path, 10, 10, fill: true), isNull);
      expect(l.failed[f.path], 'no ffmpeg on this laptop');
    });

    final ff = findFfmpegTool('ffmpeg');
    test('a logo fitted at the left (transparent around it), a background cropped to fill; read once', () async {
      final dir = Directory.systemTemp.createTempSync('p12m-ff');
      addTearDown(() => dir.deleteSync(recursive: true));
      final sep = Platform.pathSeparator;
      final wide = '${dir.path}${sep}wide.png', tall = '${dir.path}${sep}tall.png';
      File(wide).writeAsBytesSync((SoftCanvas(200, 100)..fillRect(0, 0, 200, 100, 0xFF0000)).png());
      File(tall).writeAsBytesSync((SoftCanvas(100, 200)..fillRect(0, 0, 100, 200, 0x00FF00)).png());
      final l = SlidePictureLoader(dir: '${dir.path}${sep}cache', ffmpeg: () => ff);
      final logo = (await l.load(tall, 100, 100, fill: false))!;
      expect(logoUsedWidth(logo), inInclusiveRange(49, 51), reason: 'half the box: the picture is twice as tall');
      expect(logo.rgba.sublist(0, 4), [0, 255, 0, 255]);
      expect(logo.rgba[(50 * 100 + 90) * 4 + 3], 0, reason: 'right of it: transparent');
      final bg = (await l.load(wide, 100, 100, fill: true))!;
      expect(bg.rgba.sublist((99 * 100 + 99) * 4, (99 * 100 + 99) * 4 + 4), [255, 0, 0, 255], reason: 'cropped: the box full');
      final cached = Directory('${dir.path}${sep}cache').listSync().length;
      final again = (await l.load(wide, 100, 100, fill: true))!;
      expect(again.key, bg.key);
      expect(Directory('${dir.path}${sep}cache').listSync().length, cached);
      final bad = File('${dir.path}${sep}bad.png')..writeAsStringSync('not a picture');
      expect(await l.load(bad.path, 10, 10, fill: true), isNull);
      expect(l.failed[bad.path], startsWith('ffmpeg could not read it'));
    }, skip: ff == null ? 'no ffmpeg on this machine' : null);
  });
}
