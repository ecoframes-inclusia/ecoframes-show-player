// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.3 (Q2, a request of 2026-11-23): the projector display's rate follows each film, switched only before a
/// film loads (the engine's hook, under the holding picture or black), for this run only, put back at the end. A fake
/// display with our Blackmagic converter's 1080p modes (23/24/25/29/30/50/59/60 Hz).
library;

import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_mpv.dart';

const _blackmagic = [23, 24, 25, 29, 30, 50, 59, 60];

class _Display implements DisplayRateSystem {
  _Display({this.offered = _blackmagic});

  int hz = 60;
  final List<int> offered;
  final sets = <int>[];
  bool refuse = false;

  @override
  Future<DisplayMode?> current(String device) async => device == r'\\.\DISPLAY2' ? DisplayMode(1920, 1080, hz) : null;

  @override
  Future<List<DisplayMode>> modes(String device) async =>
      [for (final h in offered) DisplayMode(1920, 1080, h), const DisplayMode(1280, 720, 48)];

  @override
  Future<void> setRate(String device, int to) async {
    if (refuse) throw StateError('Windows refused $to Hz (code -2)');
    sets.add(to);
    hz = to;
  }
}

ShowItem _it(String id) => ShowItem(id: id, film: '$id.mkv', title: id);

void main() {
  test('the rate for each frame rate: the first the display offers', () {
    expect(rateForFps(25, _blackmagic), 50);
    expect(rateForFps(50, _blackmagic), 50);
    expect(rateForFps(24, _blackmagic), 24);
    expect(rateForFps(24, const [48, 60]), 48, reason: 'no 24: 48');
    expect(rateForFps(23.976, _blackmagic), 23, reason: "Windows' 23 is 23.976");
    expect(rateForFps(23.976, const [47, 60]), 47);
    expect(rateForFps(29.97, _blackmagic), 59);
    expect(rateForFps(30, _blackmagic), 60);
    expect(rateForFps(30, const [59]), 59);
    expect(rateForFps(60, _blackmagic), 60);
    expect(rateForFps(59.94, _blackmagic), 59);
    expect(rateForFps(25, const [60]), isNull, reason: 'no fitting mode');
    expect(rateForFps(12.5, const [50, 60]), 50, reason: 'another rate: the lowest from 48 Hz that suits it');
  });

  test('a card or a spot under a minute takes the next longer film\'s rate; the last short one none', () {
    final show = Show(items: [_it('spot'), _it('card'), _it('film'), _it('end-card')]);
    final fps = {'spot': 30.0, 'card': 30.0, 'film': 25.0, 'end-card': 30.0};
    final secs = {'spot': 30.0, 'card': 15.0, 'film': 5400.0, 'end-card': 20.0};
    double? f(ShowItem it) => fps[it.id];
    double? d(ShowItem it) => secs[it.id];
    expect(rateFpsFor(show, 0, f, d), 25, reason: 'the spot already at the film\'s rate');
    expect(rateFpsFor(show, 2, f, d), 25);
    expect(rateFpsFor(show, 3, f, d), isNull, reason: 'a short item with no longer film after it: no switch');
    expect(rateFpsFor(show, 2, (_) => null, d), isNull);
  });

  group('the switcher', () {
    late _Display disp;
    late List<(String, Map<String, Object?>)> log;
    late List<Msg?> said;
    late List<Duration> waited;
    late DisplayRateSwitcher sw;
    final show = Show(items: [_it('a'), _it('b'), _it('c')]);
    final fps = {'a': 25.0, 'b': 24.0, 'c': 25.0};
    Future<({RateOutcome outcome, Msg? note})> before(Show s, int i, {String? device = r'\\.\DISPLAY2'}) =>
        sw.beforeLoad(s, i, device: device, fpsOf: (it) => fps[it.id], secondsOf: (_) => 5400);

    setUp(() {
      disp = _Display();
      log = [];
      said = [];
      waited = [];
      sw = DisplayRateSwitcher(disp, log: (t, d) => log.add((t, d)), say: said.add, wait: (d) async => waited.add(d));
    });

    test('before each film: the switch, the re-sync wait, the operator line, the log; the same rate: nothing', () async {
      expect((await before(show, 0)).outcome, RateOutcome.switched);
      expect(disp.sets, [50]);
      expect(waited, [const Duration(seconds: 3)]);
      expect(said.first!.code, 'display_rate.switching');
      expect(said.last, isNull, reason: 'the line goes when it is done');
      expect(log.single.$2, allOf(containsPair('from', 60), containsPair('to', 50), containsPair('item', 'a')));
      expect((await before(show, 1)).outcome, RateOutcome.switched);
      expect((await before(show, 2)).outcome, RateOutcome.switched);
      expect(disp.sets, [50, 24, 50]);
      expect((await before(show, 2)).outcome, RateOutcome.same);
      expect(disp.sets, hasLength(3));
      // the end: the display's own rate back, once
      await sw.restore();
      expect(disp.sets.last, 60);
      expect(log.last.$2, containsPair('restore', 'end'));
      await sw.restore();
      expect(disp.sets, hasLength(4));
    });

    test('no fitting mode: nothing changes, the note says so; a refusal: the note, the rate kept', () async {
      disp = _Display(offered: const [60]);
      sw = DisplayRateSwitcher(disp, log: (t, d) => log.add((t, d)), wait: (d) async => waited.add(d));
      final r = await before(show, 0);
      expect(r.outcome, RateOutcome.noMode);
      expect(r.note!.en, contains('stays at 60 Hz'));
      expect(disp.sets, isEmpty);
      disp = _Display()..refuse = true;
      sw = DisplayRateSwitcher(disp, log: (t, d) => log.add((t, d)), wait: (d) async => waited.add(d));
      final f = await before(show, 0);
      expect(f.outcome, RateOutcome.failed);
      expect(f.note!.en, contains('code -2'));
      expect(waited, isEmpty);
    });

    test('the setting off: no switch, and a switched display goes back; no projector display or no frame rate: nothing', () async {
      await before(show, 0);
      expect(disp.hz, 50);
      final off = Show(items: show.items, extra: const {displayRateKey: 'off'});
      expect((await before(off, 1)).outcome, RateOutcome.off);
      expect(disp.hz, 60, reason: 'back to its own rate');
      expect(displayRateOf(const Show()), DisplayRateMode.perFilm, reason: 'absent: per film');
      expect((await before(show, 1, device: null)).outcome, RateOutcome.noDisplay);
      expect((await sw.beforeLoad(show, 0, device: r'\\.\DISPLAY2', fpsOf: (_) => null, secondsOf: (_) => null)).outcome,
          RateOutcome.unknownFps);
    });
  });

  test('the engine: the hook runs before the film loads, with its item and index; its error is an alarm and the film loads',
      () async {
    final dir = Directory.systemTemp.createTempSync('q2_rate');
    try {
      final film = '${dir.path}${Platform.pathSeparator}a.mkv';
      File(film).writeAsStringSync('x');
      final show = Show(items: [ShowItem(id: 'a', film: film, title: 'A')]);
      final mpv = FakeMpv()..durations[film] = 600;
      final ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
      final engine = ShowEngine(show: show, audioCheckTimeout: const Duration(milliseconds: 300));
      final seen = <String>[];
      engine.beforeFilmPicture = (item, index) async {
        seen.add('${item.id}@$index loaded:${mpv.lastCommand('loadfile')?[1] == film}');
        throw StateError('no display');
      };
      await engine.bind(ipc, reattached: false);
      await settle();
      try {
        await engine.cue(0);
        await settle();
        expect(seen, ['a@0 loaded:false'], reason: 'before the film loads');
        expect(mpv.lastCommand('loadfile')![1], film);
        expect(engine.state.alarms.map((a) => a.code), contains('engine.display_rate_failed'));
      } finally {
        await engine.dispose();
        await ipc.close();
      }
    } finally {
      dir.deleteSync(recursive: true);
    }
  });
}
