// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.14.0 (P11c) pure parts: the fade levels (and mpv's values for them), SMART CUT's reading of
/// mpv's filter files (a scene change, a quiet moment, a scene change in a quiet moment), the
/// countdown's text and place, the kit's report during an intermission, the show report's rows
/// (part 1, the intermission with its real length, part 2) and INTERMISSION NOW as an incident, and
/// the intermission slide drawn in memory.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

class _BoxGlyphs implements GlyphSource {
  @override
  Future<Map<int, Glyph>> glyphs(double size, Set<int> codePoints) async {
    final w = (size / 2).ceil(), h = (size * 1.15).ceil();
    final g = Glyph(advance: size / 2, width: w, height: h, alpha: Uint8List(w * h)..fillRange(0, w * h, 255));
    return {for (final c in codePoints) c: g};
  }
}

void main() {
  group('fades', () {
    test('in from the load point, out to the end; the sound ends the lead earlier', () {
      const p = FadePlan(fadeInFrom: 100, fadeInS: 2, fadeOutS: 2, leadS: 0.5);
      expect(p.picture(100, 200), 0);
      expect(p.picture(101, 200), 0.5);
      expect(p.picture(150, 200), 1);
      expect(p.picture(199, 200), 0.5);
      expect(p.picture(200, 200), 0);
      expect(p.sound(199, 200), 0.25, reason: 'the sound is 0.5 s ahead');
      expect(p.sound(199.5, 200), 0);
      expect(p.picture(199, null), 1, reason: 'the end not known yet');
      expect(contrastFor(0), -100);
      expect(contrastFor(0.75), -25);
      expect(contrastFor(1), 0);
      expect(volumeFor(0.53), 53);
      expect(const FadePlan().any, isFalse);
      expect(const FadePlan(fadeInS: 2).any, isFalse, reason: 'no start point');
      expect(const FadePlan(fadeOutS: 2).any, isTrue);
      const m = ManualFade(10, 2);
      expect([m.level(9), m.level(11), m.level(12), m.level(13)], [1, 0.5, 0, 0]);
    });
  });

  group('SMART CUT', () {
    String scenes(Map<double, double> peaks) {
      final b = StringBuffer();
      for (var f = 0; f <= 275; f++) {
        final t = f / 25;
        b
          ..writeln('frame:$f    pts:${f * 40000}  pts_time:${t.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')}')
          ..writeln('lavfi.scd.score=${(peaks[t] ?? 0.4).toStringAsFixed(3)}');
      }
      return b.toString();
    }

    String levels({double from = 7.0, double to = 7.6}) {
      final b = StringBuffer();
      for (var i = 0; i < 220; i++) {
        final t = i * 0.05;
        b
          ..writeln('frame:$i    pts:${i * 2400}  pts_time:${t.toStringAsFixed(2)}')
          ..writeln('lavfi.astats.Overall.RMS_level=${t >= from - 1e-9 && t < to - 1e-9 ? '-61.074043' : '-21.074043'}');
      }
      return b.toString();
    }

    test('a scene change and a quiet moment around the cut, each on a frame', () {
      final a = CutFinder.analyse(scenes({6.0: 21.526}), levels(), 5.0, rate: FrameRate.fps25);
      expect(a.error, isNull);
      expect([for (final c in a.candidates) c.kind], [CutKind.scene, CutKind.quiet]);
      expect(a.candidates[0].cutS, 6.0);
      expect(a.candidates[0].offsetS, 1.0);
      expect(a.candidates[0].score, closeTo(21.5, 0.1));
      expect(a.candidates[0].levelDb, closeTo(-21.1, 0.1));
      expect(a.candidates[1].cutS, 7.32, reason: 'the middle of 7.0..7.6 on a frame');
      expect(a.candidates[1].levelDb, closeTo(-61.1, 0.1));
    });

    test('a scene change in the quiet moment comes first; nothing near: none; nothing read: an error', () {
      final a = CutFinder.analyse(scenes({6.0: 30, 7.2: 15}), levels(), 5.0, rate: FrameRate.fps25);
      expect([for (final c in a.candidates) (c.kind, c.cutS)], [(CutKind.sceneQuiet, 7.2), (CutKind.scene, 6.0)]);
      final calm = CutFinder.analyse(scenes({}), levels(from: 99, to: 99), 5.0, rate: FrameRate.fps25);
      expect(calm.candidates, isEmpty);
      expect(calm.error, isNull);
      final far = CutFinder.analyse(scenes({6.0: 30}), levels(), 60.0, rate: FrameRate.fps25);
      expect(far.error, isNotNull);
      expect(CutFinder.readValues('frame:1 pts:2 pts_time:0.5\nlavfi.astats.Overall.RMS_level=-inf\n'), [(0.5, -120.0)]);
    });

    test('its mpv: below normal, no window, no sound, a window of the film either side, the item\'s audio track', () {
      final args = CutFinder(mpvPath: 'mpv.exe', workDir: 'w').args('film.mkv', 100, aid: 2);
      expect(args, containsAll(['--vo=null', '--ao=null', '--untimed', '--hwdec=no', '--start=94.000', '--end=106.000', '--aid=2', '--vd-lavc-threads=2']));
      expect(CutFinder(mpvPath: 'mpv.exe', workDir: 'w', threads: 1).args('film.mkv', 100), contains('--vd-lavc-threads=1'));
      if (Platform.isWindows) expect(args, contains('--priority=belownormal'));
      expect(args.last, 'film.mkv');
      expect(args.firstWhere((a) => a.startsWith('--vf=')), contains('scdet'));
      expect(args.firstWhere((a) => a.startsWith('--af=')), contains('astats'));
    });

    test('a finder whose mpv writes the two files', () async {
      final dir = await Directory.systemTemp.createTemp('cut_test');
      addTearDown(() => dir.delete(recursive: true));
      final finder = CutFinder(
          mpvPath: 'mpv.exe',
          workDir: dir.path,
          process: (exe, args, d, t) async {
            File('$d${Platform.pathSeparator}${CutFinder.sceneFile}').writeAsStringSync(scenes({6.0: 22}));
            File('$d${Platform.pathSeparator}${CutFinder.soundFile}').writeAsStringSync(levels());
            return 0;
          });
      final a = await finder.find('film.mkv', 5.0, rate: FrameRate.fps25);
      expect(a.candidates.first.cutS, 6.0);
      expect(dir.listSync(), isEmpty, reason: 'its folder removed');
      final slow = await CutFinder(mpvPath: 'x', workDir: dir.path, process: (_, _, _, _) async => null).find('f', 50, rate: FrameRate.fps25);
      expect(slow.error, contains('longer'));
    });
  });

  group('countdown', () {
    final start = DateTime.utc(2026, 10, 3, 18, 32);
    IntermissionView view(Duration left) => IntermissionView(
        title: 'Intermission',
        startedUtc: start,
        endsUtc: start.add(const Duration(minutes: 15)),
        nowUtc: start.add(const Duration(minutes: 15)).subtract(left),
        lengthS: 900);

    test('the text, rounded up; "Back at" in Athens time; due at the end', () {
      expect(countdownText(const Duration(minutes: 15)), '15:00');
      expect(countdownText(const Duration(seconds: 59, milliseconds: 1)), '1:00');
      expect(countdownText(const Duration(hours: 1, seconds: 3)), '1:00:03');
      expect(countdownText(Duration.zero), '0:00');
      final v = view(const Duration(minutes: 3));
      expect(v.backAt, '21:47');
      expect(v.due, isFalse);
      expect(view(Duration.zero).due, isTrue);
      expect(view(const Duration(seconds: -5)).due, isTrue);
    });

    test('the overlay sits in the picture, whatever the window\'s shape; "Starting soon" when due', () {
      final o = countdownOverlay(view(const Duration(minutes: 3)), const OsdBox(w: 1920, h: 1200, mt: 60, mb: 60));
      expect(o, contains(r'\pos(960,524)'));
      expect(o, contains(r'\pos(960,708)'));
      expect(o, contains('Επιστρέφουμε στις 21:47  ·  Back at 21:47'));
      expect(o, contains('3:00'));
      expect(countdownOverlay(view(Duration.zero), const OsdBox()), contains('Starting soon'));
      expect(OsdBox.of({'w': 0, 'h': 0}).w, 1920);
      expect(OsdBox.of({'w': 1280, 'h': 720, 'ml': 10}).ml, 10);
    });
  });

  group('the kit\'s report during an intermission', () {
    final show = ShowFile.parse(jsonEncode({
      'format': 'ecoframes-show',
      'version': 2,
      'title': 'Day 1',
      'items': [
        {'id': 'salt', 'title': 'Salt - Part 1/2', 'film': 'a.mkv'},
        {'id': 'salt-intermission', 'kind': 'intermission', 'title': 'Intermission'},
        {'id': 'salt-part2', 'title': 'Salt - Part 2/2', 'film': 'a.mkv'},
      ],
    }));
    final start = DateTime.utc(2026, 10, 3, 18, 32);
    PlayerState st({int? armed, int? item}) => PlayerState(
          engine: const EngineStatus(EngineHealth.ready, message: 'ready'),
          show: show,
          output: armed != null ? Output.film : Output.holding,
          itemIndex: armed,
          armedIndex: armed,
          lead: computeLead(show.sync),
          intermission: IntermissionView(
              title: 'Intermission',
              startedUtc: start,
              endsUtc: start.add(const Duration(minutes: 15)),
              nowUtc: start.add(const Duration(minutes: 5)),
              lengthS: 900,
              itemIndex: item,
              itemId: item == null ? null : 'salt-intermission',
              nextIndex: 2,
              nextTitle: 'Salt - Part 2/2'),
        );

    test('holding with the intermission item, its time left, the next part at "Back at"', () {
      final r = NowPlayingReport.of(st(item: 1), nowUtc: start.add(const Duration(minutes: 5)));
      expect(r.fields, containsPair('state', 'holding'));
      expect(r.fields, containsPair('item_id', 'salt-intermission'));
      expect(r.fields, containsPair('title', 'Intermission'));
      expect(r.fields, containsPair('item', '2'));
      expect(r.fields, containsPair('position_ms', '300000'));
      expect(r.fields, containsPair('duration_ms', '900000'));
      expect(r.fields, containsPair('next_title', 'Salt - Part 2/2'));
      expect(r.fields, containsPair('next_at', '21:47'));
      final unplanned = NowPlayingReport.of(st(), nowUtc: start.add(const Duration(minutes: 5)));
      expect(unplanned.fields.containsKey('item_id'), isFalse);
      expect(unplanned.fields, containsPair('next_at', '21:47'));
    });

    test('the next part armed behind the slide: armed, counting down to the end of the intermission', () {
      final r = NowPlayingReport.of(st(armed: 2, item: 1), nowUtc: start.add(const Duration(minutes: 5)));
      expect(r.fields, containsPair('state', 'armed'));
      expect(r.fields, containsPair('item_id', 'salt-part2'));
      expect(r.fields, containsPair('countdown_ms', '600000'));
    });
  });

  test('the show report: part 1, the intermission with its real length, part 2; INTERMISSION NOW an incident', () {
    Map<String, Object?> l(String local, String type, [Map<String, Object?> more = const {}]) => {'local': local, 'type': type, ...more};
    final lines = [
      l('20:59:00', 'show_open', {'title': 'Day 1', 'day': '2026-10-03', 'items': []}),
      l('21:00:00', 'started', {'id': 'salt', 'title': 'Salt - Part 1/2', 'position': 0, 'mode': 'go'}),
      l('21:50:00', 'ended', {'id': 'salt', 'title': 'Salt - Part 1/2', 'position': 3000, 'end_action': 'next'}),
      l('21:50:00', 'intermission', {'id': 'salt-intermission', 'title': 'Intermission', 'planned_s': 900, 'unplanned': false}),
      l('21:55:00', 'intermission_changed', {'id': 'salt-intermission', 'delta_s': 300, 'ends': '22:10:00'}),
      l('22:10:30', 'intermission_end', {'id': 'salt-intermission', 'length_s': 1230, 'planned_s': 900, 'how': 'go'}),
      l('22:10:30', 'started', {'id': 'salt-part2', 'title': 'Salt - Part 2/2', 'position': 2995, 'mode': 'go'}),
      l('22:30:00', 'intermission_now', {'id': 'salt-part2', 'title': 'Salt - Part 2/2', 'position': 4165, 'planned_s': 600}),
      l('22:30:03', 'stopped', {'position': 4165}),
      l('22:30:03', 'intermission', {'title': 'Intermission', 'planned_s': 600, 'unplanned': true}),
      l('22:38:00', 'intermission_end', {'length_s': 477, 'planned_s': 600, 'how': 'play'}),
      l('22:38:00', 'started', {'id': 'salt-part2', 'title': 'Salt - Part 2/2', 'position': 4160, 'mode': 'play'}),
    ];
    final d = ShowReport.build(lines);
    expect([for (final r in d.rows) r.title],
        ['Salt - Part 1/2', 'Intermission', 'Salt - Part 2/2', 'Intermission', 'Salt - Part 2/2']);
    final i = d.rows[1];
    expect(i.intermission, isTrue);
    expect(i.playedS, 1230);
    expect(i.notes, ['+5 min (back at 22:10)', 'ended with GO']);
    expect(d.rows[2].result, 'intermission');
    expect(d.rows[3].unplanned, isTrue);
    expect(d.incidents.single, contains('INTERMISSION NOW during Salt - Part 2/2 at 1:09:25 (10:00 planned)'));
    final csv = ShowReport.csv(d);
    expect(csv, contains('Intermission,,21:50:00,,,22:10:30,20:30,"intermission, 15:00 planned",'));
    expect(csv, contains('stopped for an intermission (INTERMISSION NOW)'));
    final html = ShowReport.html(d);
    expect(html, contains('class="intermission"'));
    expect(html, contains('3 film start(s)'), reason: 'intermissions are not film starts');
  });

  test('the intermission slide: drawn in memory, one file per next film', () async {
    final dir = await Directory.systemTemp.createTemp('islide_test');
    addTearDown(() => dir.delete(recursive: true));
    final maker = IntermissionSlideMaker(dir: dir.path, renderer: SoftIntermissionRenderer(_BoxGlyphs()));
    final p = await maker.make(const IntermissionSlideContent(nextTitle: 'Salt - Part 2/2', width: 640, height: 360));
    expect(p, isNotNull);
    expect(isIntermissionSlidePath(p!), isTrue);
    final png = File(p).readAsBytesSync();
    expect(png.sublist(0, 8), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    expect(await maker.make(const IntermissionSlideContent(nextTitle: 'Salt - Part 2/2', width: 640, height: 360)), p);
    final other = await maker.make(const IntermissionSlideContent(nextTitle: 'Other', width: 640, height: 360));
    expect(other, isNot(p));
    expect(isSlidePath(p), isFalse, reason: 'not taken for the holding slide');
  });
}
