// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.45.1 (P12o, the Show Player video takes on 0.45.0, 2026-10-19): (2) with audio "null" the pre-show check's
/// hub-card line is information, not a thing to fix; (3) a new library gets two example pre-show templates once
/// (the player's holding slide, the voice library, house music to choose); (4) the day report's header names the
/// computer, the venue, a typed name or nothing; (6) the confidence monitor takes the film's own picture while the
/// projector's window is minimized, and the engine says the window is minimized.
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_mpv.dart';
import 'load_wait.dart';
import 'preshow_test.dart' show FakeHasher, FakeMedia, FakeSystem;

const _jack = AudioEndpoint(id: 'wasapi/{jack}', name: 'Speakers (Realtek(R) Audio)', active: true, isDefault: true, mixChannels: 2);

Venue _venue(double gain) => VenueFile.fromJson({
      'format': Venue.format,
      'version': 1,
      'id': 'aegli',
      'name': 'Cine Aegli',
      'audio': {'output_gain_db': gain},
    });

Map<String, Object?> _showRoot(String template) => {
      'format': 'ecoframes-show',
      'version': 2,
      'title': 'Day 1',
      'audio': {'output': 'null', 'channels': 4},
      'schedule': {'date': '2026-10-24', 'time_zone': 'Europe/Athens', 'arm_min': 15},
      'items': [
        {'id': 'river', 'title': 'The River', 'film': 'river.mkv', 'start_at': '21:00', 'end_action': 'holding', 'pre_show': {'template': template}},
      ],
    };

/// A test's temp folder removed; on a loaded PC Windows may still hold a picture the monitor just wrote, so it
/// tries again for a while and then leaves it (the system's temp folder).
Future<void> _rm(Directory d) async {
  for (var i = 0; i < 50; i++) {
    try {
      if (d.existsSync()) await d.delete(recursive: true);
      return;
    } on FileSystemException {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }
}

void main() {
  group('(2) audio "null": the hub-card line is information', () {
    Future<Map<String, CheckResult>> run(AudioConfig audio, {Venue? venue}) async {
      final r = await PreShowChecks(system: FakeSystem()..endpoints = const [_jack], media: FakeMedia(), hasher: FakeHasher()).run(
          PreShowInput(show: Show(audio: audio, venue: venue == null ? null : ShowVenue(id: venue.id, venue: venue)), now: DateTime.utc(2026, 10, 19, 18)));
      return {for (final x in r) x.id: x};
    }

    test('no "is connected" title, no fix, INFO; the venue\'s level says there is no sound', () async {
      final r = await run(const AudioConfig(output: AudioOutput.none), venue: _venue(-3));
      final h = r['hub_card']!;
      expect(h.status, CheckStatus.info);
      expect(h.fix, isNull);
      expect(h.titleMsg.code, 'check.hub_card.title_unused');
      expect(h.title, isNot(contains('is connected')));
      expect(h.detail, contains('nothing to fix'));
      expect(r['venue.level']!.detailMsg.code, 'sound.level.silent');
      expect(r['venue.level']!.detail, isNot(contains("Inclusia's card plays")));
      expect(r.values.where((x) => x.status == CheckStatus.fail || x.status == CheckStatus.warn).map((x) => x.id), isNot(contains('hub_card')));
    });

    test("Inclusia's card as before: its title says it must be connected", () async {
      final r = await run(const AudioConfig(output: AudioOutput.hub));
      expect(r['hub_card']!.titleMsg.code, 'check.hub_card.title');
      expect(r['hub_card']!.status, CheckStatus.fail);
      expect(hallLevelMsg(-3, hall: false).code, 'sound.level.hub');
    });
  });

  group('(3) the example pre-show templates', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('p12o_lib'));
    tearDown(() => dir.deleteSync(recursive: true));
    String lib() => '${dir.path}${Platform.pathSeparator}templates';

    test('valid files; marked examples; only the holding slide and the voice library; the house music to choose', () {
      expect(preShowExamples.map((t) => t.id), ['example-welcome', 'example-short']);
      for (final t in preShowExamples) {
        final again = PreShowTemplate.parse(t.encode());
        expect(again.toJson(), t.toJson());
        expect(again.isExample, isTrue);
        expect(again.name, startsWith('Example / Παράδειγμα'));
        expect(again.elastic!.kind, EntryKind.music);
        expect(again.musicMissing, hasLength(1));
        for (final e in again.entries) {
          expect(e.picture, playerHoldingPicture, reason: "the player's own picture");
          expect(e.file, isNull, reason: 'no file the player does not ship');
          if (e.announce != null) expect(voiceSequence(e.announce!) ?? voiceLineDef(e.announce!), isNotNull, reason: e.announce);
        }
        expect(t.fixedS, lessThan(t.lengthS), reason: 'room for the house music');
      }
      expect(isPlayerPicture(playerHoldingPicture), isTrue);
      expect(isPlayerPicture('slides/welcome.png'), isFalse);
    });

    test('written once into a library that never had them; never again (deleted, or other templates)', () {
      final l = PreShowLibrary(lib());
      expect(l.writeExamplesOnce(), ['example-welcome', 'example-short']);
      expect(PreShowLibrary(lib()).templates.map((t) => t.id), ['example-short', 'example-welcome']);
      expect(File('${lib()}${Platform.pathSeparator}${PreShowLibrary.examplesMarker}').existsSync(), isTrue);
      expect(l.writeExamplesOnce(), isEmpty);
      l.delete('example-short');
      l.delete('example-welcome');
      final after = PreShowLibrary(lib());
      expect(after.writeExamplesOnce(), isEmpty, reason: 'a deleted example does not come back');
      expect(after.templates, isEmpty);
      // a library with its own templates and no marker (older versions) gets none
      final other = Directory('${dir.path}${Platform.pathSeparator}other')..createSync();
      final o = PreShowLibrary(other.path)..save(preShowExamples.first.copyWith(id: 'mine', name: 'Mine'));
      expect(o.writeExamplesOnce(), isEmpty);
    });

    test('expanded: the holding slide named, no music file, the voice library\'s announcement, the cue', () {
      final t = preShowExamples.first;
      final show = ShowFile.parse(jsonEncode(_showRoot(t.id)));
      final x = expandTemplate(t, show.items.single, const {}, PreShowContext(templates: (id, v) => t, lang: 'en'));
      expect(x.items, hasLength(3));
      final music = x.items.first['intermission']! as Map;
      expect(music['music'], isNull);
      expect(music['picture'], playerHoldingPicture);
      expect(music['until'], '20:58:15', reason: 'the fixed entries (90 + 15 s) before 21:00');
      expect((x.items[1]['intermission']! as Map)['announce'], 'welcome');
      expect(x.cues.single['at'], 'start-0:20');
      // the show file reads it back
      final root = expandPreShows(_showRoot(t.id), show, PreShowContext(templates: (id, v) => t, lang: 'en')).root!;
      expect(ShowFile.parse(jsonEncode(root)).items.first.intermission!.picture, playerHoldingPicture);
    });

    test('the pre-show check: the music to choose (warn), the holding slide (pass)', () async {
      final t = preShowExamples.first;
      final ctx = PreShowContext(templates: (id, v) => t, lang: 'en');
      final x = expandPreShows(_showRoot(t.id), ShowFile.parse(jsonEncode(_showRoot(t.id))), ctx);
      final show = ShowFile.parse(jsonEncode(x.root));
      final r = {
        for (final c in await PreShowChecks(system: FakeSystem(), media: FakeMedia(), hasher: FakeHasher())
            .run(PreShowInput(show: show, now: DateTime.utc(2026, 10, 24, 15), preShows: x.plans)))
          c.id: c
      };
      expect(r['preshow:river']!.status, CheckStatus.pass);
      final m = r['preshow_music:river']!;
      expect(m.status, CheckStatus.warn);
      expect(m.detail, contains('no music file yet (an example)'));
      expect(m.fix, contains('Settings > Before each film > Edit'));
      final pic = r['intermission_picture:river-pre1']!;
      expect(pic.status, CheckStatus.pass);
      expect(pic.detailMsg.code, 'check.intermission_picture.holding');
      expect(pic.detail, contains('holding slide is off'), reason: 'this show has no holding slide');
    });
  });

  group('(3) the engine shows the holding picture for the player\'s own picture', () {
    late Directory dir;
    late FakeMpv mpv;
    late MpvIpc ipc;
    late ShowEngine engine;
    String f(String n) => '${dir.path}${Platform.pathSeparator}$n';

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('p12o_engine');
      for (final n in ['river.mkv', 'holding.png', 'inter.png']) {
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

    Future<void> start({required bool holding}) async {
      final t = preShowExamples.first;
      final root = {..._showRoot(t.id), if (holding) 'holding_picture': 'holding.png'};
      final x = expandPreShows(root, ShowFile.parse(jsonEncode(root)), PreShowContext(templates: (id, v) => t, lang: 'en'));
      engine = ShowEngine(show: ShowFile.parse(jsonEncode(x.root), baseDir: dir.path), audioCheckTimeout: const Duration(milliseconds: 300))
        ..intermissionSlide = ((next) async => f('inter.png'));
      await engine.bind(ipc, reattached: false);
      await settle();
    }

    test('the holding picture; without one the intermission slide; never an alarm for a missing file', () async {
      await start(holding: true);
      await engine.cue(1);
      await settle(20);
      expect(engine.state.intermission?.itemId, 'river-pre2');
      expect(mpv.lastCommand('loadfile')![1], f('holding.png'));
      expect(engine.state.alarms.map((a) => a.code), isNot(contains('engine.intermission_picture')));
    });

    test('no holding picture: the intermission slide', () async {
      await start(holding: false);
      await engine.cue(1);
      await settle(20);
      expect(mpv.lastCommand('loadfile')![1], f('inter.png'));
      expect(engine.state.alarms.map((a) => a.code), isNot(contains('engine.intermission_picture')));
    });
  });

  group('(4) the day report\'s header', () {
    final lines = [
      {'t': '2026-10-19T17:30:00Z', 'local': '20:30:00', 'type': 'app_start', 'computer': 'LAPTOP-K7Q'},
      {
        't': '2026-10-19T17:30:01Z', 'local': '20:30:01', 'type': 'show_open', 'title': 'Day 1', 'day': '2026-10-19', 'items': const [],
        'venue': {'id': 'cine-aegli', 'name': 'Cine Aegli'},
      },
      {'t': '2026-10-19T20:31:00Z', 'local': '23:31:00', 'type': 'app_exit'},
    ];
    final d = ShowReport.build(lines, logName: 'show-2026-10-19.jsonl');
    String meta(ReportHeader h) => RegExp(r'<div class="meta">([^<]*)</div>').firstMatch(ShowReport.html(d, header: h))!.group(1)!;

    test('the computer by default (as before); the venue; a typed name; nothing', () {
      expect(meta(ReportHeader.computer), contains('laptop LAPTOP-K7Q'));
      expect(ShowReport.html(d), contains('laptop LAPTOP-K7Q'), reason: 'the default');
      final venue = meta(const ReportHeader(ReportOrigin.venue));
      expect(venue, isNot(contains('LAPTOP-K7Q')));
      expect(venue, contains('Cine Aegli'));
      final named = meta(const ReportHeader(ReportOrigin.name, name: 'EcoFrames 2026'));
      expect(named, contains(' · EcoFrames 2026 · show-2026-10-19.jsonl'));
      expect(named, isNot(contains('laptop')));
      final none = meta(const ReportHeader(ReportOrigin.none, name: 'EcoFrames 2026'));
      expect(none, isNot(contains('LAPTOP-K7Q')));
      expect(none, isNot(contains('EcoFrames 2026')));
      expect(meta(const ReportHeader(ReportOrigin.name)), isNot(contains('laptop')), reason: 'no name typed: nothing');
      expect(ShowReport.html(d, header: const ReportHeader(ReportOrigin.none)), isNot(contains('LAPTOP-K7Q')));
    });

    test('written by writeFor with the choice', () async {
      final dir = await Directory.systemTemp.createTemp('p12o_report');
      addTearDown(() => dir.delete(recursive: true));
      final p = '${dir.path}${Platform.pathSeparator}show-2026-10-19.jsonl';
      await File(p).writeAsString(lines.map(jsonEncode).join('\n'));
      final html = await ShowReport.writeFor(p, header: const ReportHeader(ReportOrigin.name, name: 'EcoFrames 2026'));
      final text = await File(html).readAsString();
      expect(text, contains('EcoFrames 2026'));
      expect(text, isNot(contains('LAPTOP-K7Q')));
      expect(ReportOrigin.fromJson('venue'), ReportOrigin.venue);
      expect(ReportOrigin.fromJson('?'), ReportOrigin.computer);
    });
  });

  group('(6) the projector window minimized', () {
    test('the rule: minimized, or a window under 16 pixels', () {
      expect(projectorWindowHidden(true, null), isTrue);
      expect(projectorWindowHidden(false, {'w': 1, 'h': 1}), isTrue);
      expect(projectorWindowHidden(null, {'w': 1920, 'h': 1080}), isFalse);
      expect(projectorWindowHidden(false, null), isFalse);
      expect(projectorWindowHidden(false, {'w': 0, 'h': 0}), isFalse, reason: 'no window at all (--vo=null): nothing to take, as before');
    });

    test("the monitor takes the film's own picture while minimized, and says so; the window's again after", timeout: const Timeout(Duration(minutes: 4)),
        () async {
      final dir = await Directory.systemTemp.createTemp('p12o_monitor');
      final mpv = FakeMpv();
      final m = ConfidenceMonitor(
          connect: () async => MpvIpc(mpv.connect()),
          dir: '${dir.path}${Platform.pathSeparator}monitor',
          every: const Duration(milliseconds: 40),
          // 0.53.1 (P21): the slow-picture rule is the next test's; here a loaded PC (its first picture includes the
          // connection: 2 s once, our merge gate of 2026-11-04) must not turn the monitor off ([_monitored])
          maxShot: const Duration(seconds: 9));
      Future<void> until(bool Function() cond, String what) => _monitored(m, mpv, cond, what);
      final engineSide = MpvIpc(mpv.connect());
      addTearDown(() async {
        await m.dispose();
        await engineSide.close();
        await _rm(dir);
      });
      await engineSide.command(['loadfile', '${dir.path}${Platform.pathSeparator}film.mkv', 'replace', -1, <String, Object?>{}]);
      await settle();
      await m.start();
      await until(() => m.view.frame?.bytes != null, 'a picture');
      expect(mpv.lastCommand('screenshot-to-file')![2], 'window');
      expect(m.view.frame?.minimized, isFalse);
      mpv.props['window-minimized'] = true;
      final n = mpv.screenshots;
      await until(() => mpv.screenshots > n + 1, 'pictures while minimized');
      expect(mpv.lastCommand('screenshot-to-file')![2], 'subtitles');
      expect(m.view.frame!.bytes, isNotNull);
      expect(m.view.frame!.minimized, isTrue);
      expect(m.view.frame!.noteMsg!.code, 'monitor.minimized');
      mpv.props['window-minimized'] = false;
      mpv.props['osd-dimensions'] = {'w': 1, 'h': 1};
      final k = mpv.screenshots;
      await until(() => mpv.screenshots > k + 1, 'pictures of a 1 x 1 window');
      expect(mpv.lastCommand('screenshot-to-file')![2], 'subtitles');
      mpv.props['osd-dimensions'] = {'w': 1920, 'h': 1080};
      final j = mpv.screenshots;
      await until(() => mpv.screenshots > j + 1, 'pictures of the window again');
      expect(mpv.lastCommand('screenshot-to-file')![2], 'window');
      expect(m.view.frame!.minimized, isFalse);
    });

    test('the first picture after the switch may be slow (mpv measured 560 ms once); the next slow one turns it off', () async {
      final dir = await Directory.systemTemp.createTemp('p12o_monitor_slow');
      final mpv = FakeMpv(props: {'window-minimized': true});
      final m = ConfidenceMonitor(
          connect: () async => MpvIpc(mpv.connect()),
          dir: '${dir.path}${Platform.pathSeparator}monitor',
          every: const Duration(milliseconds: 40),
          maxShot: const Duration(milliseconds: 150));
      final engineSide = MpvIpc(mpv.connect());
      addTearDown(() async {
        await m.dispose();
        await engineSide.close();
        await _rm(dir);
      });
      await engineSide.command(['loadfile', '${dir.path}${Platform.pathSeparator}film.mkv', 'replace', -1, <String, Object?>{}]);
      await settle();
      mpv.screenshotDelay = const Duration(milliseconds: 400);
      await m.start();
      await until(() => m.view.frame?.bytes != null, 'the first picture');
      expect(m.on, isTrue, reason: 'the first picture of the minimized window is allowed to be slow');
      expect(m.view.frame!.minimized, isTrue);
      await until(() => !m.on, 'the second slow picture turns it off');
      expect(m.view.offMsg!.code, 'monitor.slow');
    });

    test('the engine: minimized in its state and the log; restore sets mpv\'s window-minimized no', () async {
      final dir = await Directory.systemTemp.createTemp('p12o_win');
      final mpv = FakeMpv();
      final ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
      await File('${dir.path}${Platform.pathSeparator}film.mkv').writeAsString('x');
      final engine = ShowEngine(show: Show(baseDir: dir.path, items: const [ShowItem(id: 'a', film: 'film.mkv', title: 'Film', aid: 1)]));
      final events = <ShowEvent>[];
      engine.events.listen(events.add);
      addTearDown(() async {
        await engine.dispose();
        await ipc.close();
        await _rm(dir);
      });
      await engine.bind(ipc, reattached: false);
      await settle();
      expect(engine.state.projectorMinimized, isFalse);
      await engine.cue(0);
      await settle();
      mpv.notifyProperty('window-minimized', true);
      await settle();
      expect(engine.state.projectorMinimized, isTrue);
      expect(events.where((e) => e.type == ShowEvent.projectorWindow).last.data, {'minimized': true, 'film_loaded': true});
      await engine.restoreProjectorWindow();
      expect(mpv.props['window-minimized'], isFalse);
      await settle();
      expect(engine.state.projectorMinimized, isFalse, reason: 'mpv tells the change back');
    });
  });
}

/// 0.53.1 (P21, a request of 2026-11-04: test (6) failed a merge gate under load after 45 s "waiting for a
/// picture"): waits for [cond] while the monitor [m] runs, and tells a slow PC from a missing picture. A slow PC is still
/// taking pictures: the wait goes on while mpv takes new ones (each one restarts [loadTimeout], up to 3 minutes in
/// all); a monitor that turned itself off for a slow picture is started again (at most 3 times, said on the console).
/// A missing picture fails with what was seen: no new picture for [loadTimeout] (the monitor's last frame: "no picture
/// (black)", not connected, or none), or the monitor off for another reason (a timeout, dropped frames). What the
/// test proves is the same: [cond] must hold, with the pictures mpv took.
Future<void> _monitored(ConfidenceMonitor m, FakeMpv mpv, bool Function() cond, String what) async {
  final all = Stopwatch()..start();
  final quiet = Stopwatch()..start();
  var shots = mpv.screenshots, restarts = 0;
  while (!cond()) {
    final v = m.view;
    if (!v.on) {
      if (v.offMsg?.code == 'monitor.slow' && restarts < 3) {
        restarts++;
        print('p12o (6) waiting for $what: a slow PC (${v.offMsg!.en}); the monitor starts again ($restarts of 3)');
        await m.start();
        continue;
      }
      fail('waiting for $what: the monitor turned itself off: ${v.offMsg?.en ?? 'stopped'}');
    }
    if (mpv.screenshots != shots) {
      shots = mpv.screenshots;
      quiet.reset();
    }
    if (quiet.elapsed > loadTimeout || all.elapsed > const Duration(minutes: 3)) {
      final f = v.frame;
      final last = f == null ? 'none' : (f.bytes == null ? '"${f.note}"' : 'a picture (${f.ms} ms)');
      fail('waiting for $what: ${all.elapsed.inSeconds} s, the last ${quiet.elapsed.inSeconds} s without a new picture '
          '(mpv took $shots in all, the monitor restarted $restarts times); the monitor\'s last frame: $last');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  if (restarts > 0 || all.elapsed > loadTimeout) print('p12o (6) $what: after ${all.elapsed.inSeconds} s, $restarts restart(s): a slow PC');
}
