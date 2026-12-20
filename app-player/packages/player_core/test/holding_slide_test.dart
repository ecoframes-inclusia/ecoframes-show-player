// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The holding slide (P4): the show file's `holding_slide`, the Wi-Fi join code, the QR modules,
/// what the slide says (the kit's venue details, the overrides, the next film), the maker (made only
/// when it changes, written atomically, the old ones pruned, a failure reported once) and the
/// engine (a new slide replaces the one on the projector only while the holding picture shows).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_mpv.dart';

class FakeRenderer implements SlideRenderer {
  final rendered = <HoldingSlideContent>[];
  Object? fail;

  @override
  Future<Uint8List> render(HoldingSlideContent c) async {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    if (fail != null) throw fail!;
    rendered.add(c);
    return Uint8List.fromList(utf8.encode('png of ${c.next?.title}'));
  }
}

Show _show({HoldingSlideConfig? slide, String title = 'EcoFrames 2026, day 1', String? baseDir}) => Show(
      title: title,
      holdingSlide: slide,
      holdingPicture: 'holding.png',
      baseDir: baseDir,
      audio: const AudioConfig(output: AudioOutput.none, channels: 4),
      items: const [
        ShowItem(id: 'opening', title: 'Opening', film: 'film0.mkv', startAt: ClockTime(21, 0)),
        ShowItem(id: 'main', title: 'The River Remembers', film: 'film1.mkv'),
        ShowItem(id: 'short', title: 'Salt', film: 'film2.mkv'),
      ],
    );

PlayerState _state(Show s, {int? lastPlayed, Output output = Output.holding}) =>
    PlayerState(engine: const EngineStatus(EngineHealth.ready, message: ''), show: s, output: output, lastPlayed: lastPlayed, lead: computeLead(s.sync));

TimedStart _timed(StartStatus status, {String id = 'opening'}) => TimedStart(
      index: 0,
      id: id,
      title: 'Opening',
      planned: DateTime.utc(2026, 10, 3, 18, 0), // 21:00 in Athens
      mode: StartMode.go,
      status: status,
      remaining: const Duration(minutes: 30),
    );

void main() {
  group('the show file', () {
    test('holding_slide: the defaults, every field, unknown keys kept', () {
      final s = ShowFile.parse(jsonEncode({
        'format': 'ecoframes-show',
        'version': 1,
        'holding_slide': {'title': 'Night 1', 'app_url': 'https://ecoframes.gr/listen', 'width': 3840, 'height': 2160, 'theme': 'x'},
      }));
      final c = s.holdingSlide!;
      expect(c.on, isTrue, reason: 'the object turns it on');
      expect(s.slideOn, isTrue);
      expect(c.title, 'Night 1');
      expect(c.wifiName, isNull);
      expect(c.width, 3840);
      final again = jsonDecode(ShowFile.encode(s)) as Map<String, Object?>;
      expect(again['holding_slide'], {
        'theme': 'x', 'on': true, 'title': 'Night 1', 'wifi_name': null, 'app_url': 'https://ecoframes.gr/listen', //
        'venue_name': null, 'width': 3840, 'height': 2160,
      });
      expect(ShowFile.parse('{"format": "ecoframes-show", "version": 1}').slideOn, isFalse);
      expect(ShowFile.parse('{"format": "ecoframes-show", "version": 1, "holding_slide": {"on": false}}').slideOn, isFalse);
    });

    test('every problem names its field', () {
      ShowFileException? e;
      try {
        ShowFile.parse(jsonEncode({
          'format': 'ecoframes-show',
          'version': 1,
          'holding_slide': {'on': 'yes', 'app_url': 'ecoframes.gr', 'wifi_name': 'A' * 33, 'width': 100, 'title': ''},
        }));
      } on ShowFileException catch (x) {
        e = x;
      }
      final p = e!.problems.join('\n');
      expect(p, contains('holding_slide.on: "yes" must be true or false'));
      expect(p, contains('holding_slide.app_url: "ecoframes.gr" must start with http:// or https://'));
      expect(p, contains('holding_slide.wifi_name: longer than 32 bytes'));
      expect(p, contains('holding_slide.width: 100 must be a whole number 640..7680'));
      expect(p, contains('holding_slide.title: "" must be text or null'));
    });

    test('the show settings turn it on and off; a show without one gets none written', () {
      final root = jsonDecode(ShowFile.encode(_show())) as Map<String, Object?>;
      final d = SettingsDraft.fromRoot(root);
      expect(d['holding_slide.on'], isNull);
      expect(d.changes, isEmpty);
      expect(d.values.containsKey('holding_slide'), isFalse);
      d.set('holding_slide.on', true);
      final on = EditSettings(d.changes).applyTo(root);
      expect(on['holding_slide'], {'on': true});
      expect(ShowFile.parse(ShowFile.encodeRaw(on)).slideOn, isTrue);
      final d2 = SettingsDraft.fromRoot(on)..set('holding_slide.on', false);
      final off = EditSettings(d2.changes).applyTo(on);
      expect(off['holding_slide'], {'on': false});
    });
  });

  group('the codes', () {
    test('the Wi-Fi join code of an open network, with the ZXing escapes', () {
      expect(wifiQrPayload('Cinema Wi-Fi'), 'WIFI:T:nopass;S:Cinema Wi-Fi;;');
      expect(wifiQrPayload(r'Hall;1:"A",\B'), r'WIFI:T:nopass;S:Hall\;1\:\"A\"\,\\B;;');
      expect(wifiQrPayload('Σινεμά'), 'WIFI:T:nopass;S:Σινεμά;;');
    });

    test('a QR code: a square of 21 + 4n modules with the three finder patterns', () {
      final q = QrMatrix.encode('WIFI:T:nopass;S:Cinema Wi-Fi;;');
      expect((q.size - 21) % 4, 0);
      for (final (r, c) in [(0, 0), (0, q.size - 7), (q.size - 7, 0)]) {
        for (var i = 0; i < 7; i++) {
          expect(q.isDark(r, c + i), isTrue, reason: 'the finder\'s top edge');
          expect(q.isDark(r + i, c), isTrue, reason: 'the finder\'s left edge');
        }
        expect(q.isDark(r + 1, c + 1), isFalse, reason: 'the finder\'s white ring');
        expect(q.isDark(r + 3, c + 3), isTrue, reason: 'the finder\'s centre');
      }
    });
  });

  group('what the slide says', () {
    const venue = KitVenue(wifiName: 'Θερινό Wi-Fi', name: 'Cine Thisio', url: 'http://thisio.gr/');

    test('the kit\'s venue details; ADR-0012\'s defaults before the kit is heard; the show file\'s overrides', () {
      final s = _show(slide: const HoldingSlideConfig());
      final c = HoldingSlideContent.of(config: s.holdingSlide!, state: _state(s), starts: const [], venue: venue);
      expect(c.wifiName, 'Θερινό Wi-Fi');
      expect(c.wifiQr.data, 'WIFI:T:nopass;S:Θερινό Wi-Fi;;');
      expect(c.appQr.data, 'http://thisio.gr/');
      expect(c.appEn, '2. The listening app: thisio.gr');
      expect(c.wifiEl, '1. Συνδεθείτε στο Wi-Fi «Θερινό Wi-Fi» (χωρίς κωδικό)');
      expect(c.venueName, 'Cine Thisio');
      expect(c.title, 'EcoFrames 2026, day 1');
      final d = HoldingSlideContent.of(config: s.holdingSlide!, state: _state(s), starts: const []);
      expect([d.wifiName, d.venueName, d.appUrl], ['Cinema Wi-Fi', 'EcoFrames', 'http://ecoframes.gr']);
      final o = HoldingSlideContent.of(
          config: const HoldingSlideConfig(title: 'Night 1', wifiName: 'Hall', appUrl: 'https://x.gr'), state: _state(s), starts: const [], venue: venue);
      expect([o.title, o.wifiName, o.appUrl], ['Night 1', 'Hall', 'https://x.gr']);
    });

    test('the next film: the next timed start still to come, with its time; else the item after the last played', () {
      final s = _show(slide: const HoldingSlideConfig());
      SlideNext? next(List<TimedStart> t, {int? last}) => HoldingSlideContent.nextFilm(_state(s, lastPlayed: last), t);
      expect(next([_timed(StartStatus.waiting)])!.title, 'Opening');
      expect(next([_timed(StartStatus.waiting)])!.time, '21:00');
      expect(next([_timed(StartStatus.armed)])!.time, '21:00');
      expect(next([_timed(StartStatus.started)], last: 0)!.title, 'The River Remembers');
      expect(next([_timed(StartStatus.missed)], last: 0)!.time, isNull);
      expect(next(const [])!.title, 'Opening', reason: 'nothing played yet: the first');
      expect(next(const [], last: 2), isNull, reason: 'after the last item');
    });

    test('capitals as Greek prints them: no tonos, the dialytika kept', () {
      expect(HoldingSlideContent.caps('Σινέ Θησείο'), 'ΣΙΝΕ ΘΗΣΕΙΟ');
      expect(HoldingSlideContent.caps('Άλσος Ώρα ύλη ήλιος όρος ΐ ΰ'), 'ΑΛΣΟΣ ΩΡΑ ΥΛΗ ΗΛΙΟΣ ΟΡΟΣ Ϊ Ϋ');
      expect(HoldingSlideContent.caps('EcoFrames'), 'ECOFRAMES');
    });

    test('the key: the same content, the same key; the next film changes it', () {
      final s = _show(slide: const HoldingSlideConfig());
      HoldingSlideContent c({int? last}) =>
          HoldingSlideContent.of(config: s.holdingSlide!, state: _state(s, lastPlayed: last), starts: const [], venue: venue);
      expect(c().key, c().key);
      expect(c(last: 0).key, isNot(c().key));
    });
  });

  group('the maker', () {
    late Directory dir;
    late FakeRenderer renderer;
    late List<String?> pictures;
    late List<String> problems;
    late HoldingSlideMaker maker;
    final s = _show(slide: const HoldingSlideConfig());
    HoldingSlideContent c({int? last}) => HoldingSlideContent.of(config: s.holdingSlide!, state: _state(s, lastPlayed: last), starts: const []);

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('slide_test');
      renderer = FakeRenderer();
      pictures = [];
      problems = [];
      maker = HoldingSlideMaker(
          dir: dir.path, renderer: renderer, onPicture: (p) async => pictures.add(p), onProblem: (m) => problems.add(m.en), keep: 2);
    });
    tearDown(() => dir.delete(recursive: true));

    test('made once per content; a new next film, a new file; the newest kept', () async {
      await maker.update(c());
      await maker.update(c());
      expect(renderer.rendered, hasLength(1));
      final first = pictures.single!;
      expect(isSlidePath(first), isTrue);
      expect(File(first).readAsStringSync(), 'png of Opening');
      await maker.update(c(last: 0));
      await maker.update(c(last: 1));
      expect(renderer.rendered.map((r) => r.next?.title), ['Opening', 'The River Remembers', 'Salt']);
      expect(pictures.toSet(), hasLength(3));
      final left = dir.listSync().whereType<File>().map((f) => f.path).toList();
      expect(left, hasLength(2), reason: 'keep 2');
      expect(left, contains(pictures.last));
      expect(left, isNot(contains(first)));
      await maker.update(null);
      expect(pictures.last, isNull);
    });

    test('changes while one is being made: only the latest is made after it', () async {
      final a = maker.update(c());
      final b = maker.update(c(last: 0));
      final d = maker.update(c(last: 1));
      await Future.wait([a, b, d]);
      expect(renderer.rendered.map((r) => r.next?.title), ['Opening', 'Salt']);
    });

    test('a slide that cannot be made: one problem, not tried again for the same content', () async {
      renderer.fail = StateError('no GPU');
      await maker.update(c());
      await maker.update(c());
      expect(problems.single, contains('The holding slide could not be made'));
      expect(pictures, isEmpty);
    });
  });

  group('the engine', () {
    late Directory dir;
    late FakeMpv mpv;
    late MpvIpc ipc;
    late ShowEngine engine;
    String f(String n) => '${dir.path}${Platform.pathSeparator}$n';

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('slide_engine_test');
      for (final n in ['film0.mkv', 'film1.mkv', 'film2.mkv', 'holding.png', '${slidePrefix}a.png', '${slidePrefix}b.png']) {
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

    test('the slide is the holding picture; a new one replaces it on the projector at once', () async {
      engine = ShowEngine(show: _show(slide: const HoldingSlideConfig(), baseDir: dir.path), audioCheckTimeout: const Duration(milliseconds: 300));
      await engine.setHoldingSlide(f('${slidePrefix}a.png'));
      await engine.bind(ipc, reattached: false);
      await settle();
      expect(mpv.props['path'], f('${slidePrefix}a.png'));
      await engine.setHoldingSlide(f('${slidePrefix}b.png'));
      await settle();
      expect(mpv.props['path'], f('${slidePrefix}b.png'));
      expect(engine.state.output, Output.holding);
    });

    test('while a film is loaded the projector keeps the film; the new slide shows at the next holding picture', () async {
      engine = ShowEngine(show: _show(slide: const HoldingSlideConfig(), baseDir: dir.path), audioCheckTimeout: const Duration(milliseconds: 300));
      await engine.setHoldingSlide(f('${slidePrefix}a.png'));
      await engine.bind(ipc, reattached: false);
      await settle();
      await engine.cue(1);
      await settle();
      await engine.setHoldingSlide(f('${slidePrefix}b.png'));
      await settle();
      expect(mpv.props['path'], f('film1.mkv'));
      await engine.showHolding();
      await settle();
      expect(mpv.props['path'], f('${slidePrefix}b.png'));
    });

    test('the slide off: the show\'s own holding picture; no slide made yet: the same', () async {
      engine = ShowEngine(show: _show(baseDir: dir.path), audioCheckTimeout: const Duration(milliseconds: 300));
      await engine.setHoldingSlide(f('${slidePrefix}a.png'));
      await engine.bind(ipc, reattached: false);
      await settle();
      expect(mpv.props['path'], f('holding.png'));
    });

    test('a restarted app sees a slide in mpv as the holding picture (not a foreign file)', () async {
      engine = ShowEngine(show: _show(slide: const HoldingSlideConfig(), baseDir: dir.path), audioCheckTimeout: const Duration(milliseconds: 300));
      mpv.props['path'] = f('${slidePrefix}a.png');
      mpv.props['idle-active'] = false;
      await engine.bind(ipc, reattached: true);
      await settle();
      expect(engine.state.output, Output.holding);
      expect(engine.state.alarms, isEmpty);
    });
  });
}
