// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  late FakeClocks clocks;
  late ShowLog log;
  final problems = <String>[];
  final sep = Platform.pathSeparator;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('show_log_test');
    clocks = FakeClocks(DateTime.utc(2026, 10, 1, 17, 55));
    problems.clear();
    log = ShowLog(dir: '${dir.path}${sep}logs', clocks: clocks, onProblem: (m) => problems.add(m.en))..open(const ShowDate(2026, 10, 1));
  });
  tearDown(() async => dir.delete(recursive: true));

  test('one JSON object per line with the UTC time, the Athens time and the type', () {
    log.write('app_start', {'version': '0.2.0'});
    clocks.advance(const Duration(seconds: 2));
    log.write('action', {'action': 'blackout'});
    expect(log.path, endsWith('${sep}show-2026-10-01.jsonl'));
    final lines = File(log.path!).readAsLinesSync();
    expect(lines, hasLength(2));
    expect(jsonDecode(lines[0]), {'t': '2026-10-01T17:55:00.000Z', 'local': '20:55:00', 'type': 'app_start', 'version': '0.2.0'});
    expect(ShowLog.read(log.path!).map((l) => l['type']), ['app_start', 'action']);
  });

  test('a line cut by a crash is skipped when reading; the next lines append after it', () {
    log.write('a');
    File(log.path!).writeAsStringSync('{"t": "2026-10-01T17:55:00Z", "ty', mode: FileMode.append);
    File(log.path!).writeAsStringSync('\n', mode: FileMode.append);
    log.write('b');
    expect(ShowLog.read(log.path!).map((l) => l['type']), ['a', 'b']);
    expect(ShowLog.read('${dir.path}${sep}nope.jsonl'), isEmpty);
  });

  test('a log that cannot be written: the operator is told once, the show goes on', () {
    File('${dir.path}${sep}blocker').writeAsStringSync('a file where the logs folder should be');
    final bad = ShowLog(dir: '${dir.path}${sep}blocker', clocks: clocks, onProblem: (m) => problems.add(m.en))..open(const ShowDate(2026, 10, 1));
    bad.write('a');
    bad.write('b');
    expect(problems, hasLength(1));
    expect(problems.single, contains('cannot be written'));
  });

  test('started ids per show file (a restart does not count them as missed)', () {
    final lines = [
      {'type': 'show_open', 'path': 'D:/a.show.json', 't': '2026-10-01T17:00:00Z'},
      {'type': 'started', 'id': 'opening', 't': '2026-10-01T18:00:02Z'},
      {'type': 'started', 'id': 'opening', 't': '2026-10-01T18:30:00Z'},
      {'type': 'show_open', 'path': 'D:/b.show.json', 't': '2026-10-01T19:00:00Z'},
      {'type': 'started', 'id': 'main', 't': '2026-10-01T19:10:00Z'},
    ];
    expect(ShowLog.startedIds(lines, 'D:/a.show.json'), {'opening': DateTime.utc(2026, 10, 1, 18, 0, 2)});
    expect(ShowLog.startedIds(lines, 'D:/b.show.json').keys, ['main']);
  });

  group('recorder', () {
    late StreamController<ShowEvent> events;
    late StreamController<ShowEvent> notes;
    late StreamController<KitView> kit;
    late ShowRecorder rec;

    KitView kitView({int phones = 10, String state = 'on_air', bool online = true}) => KitView(
          configured: true,
          online: online,
          error: online ? null : 'no answer within 1.5 s',
          state: state,
          onAir: state == 'on_air',
          usbState: 'streaming',
          broadcasts: const [
            BroadcastView(index: 1, name: 'Cinema INT', lang: 'eng', air: 'on_air', enabled: true),
            BroadcastView(index: 2, name: 'Cinema EL', lang: 'ell', air: 'on_air', enabled: true),
          ],
          directOn: true,
          phones: phones,
          phonesPerBroadcast: [phones - 4, 4],
        );

    setUp(() {
      events = StreamController<ShowEvent>.broadcast(sync: true);
      notes = StreamController<ShowEvent>.broadcast(sync: true);
      kit = StreamController<KitView>.broadcast(sync: true);
      rec = ShowRecorder(log)..attach(events: events.stream, notes: notes.stream, kit: kit.stream);
      rec.showOpened(
        const Show(title: 'Day 1', items: [
          ShowItem(id: 'opening', film: 'o.mkv', title: 'Opening', startAt: ClockTime(21, 0)),
          ShowItem(id: 'main', film: 'm.mkv'),
        ]),
        path: 'D:/day1.show.json',
        day: const ShowDate(2026, 10, 1),
      );
    });
    tearDown(() => rec.dispose());

    List<Map<String, Object?>> lines() => ShowLog.read(log.path!);

    test('the show, engine events with the item, kit snapshots with every start and end', () {
      kit.add(kitView(phones: 12));
      events.add(const ShowEvent(ShowEvent.started, item: 0, data: {'position': 0.0, 'mode': 'go'}));
      events.add(const ShowEvent(ShowEvent.ended, item: 0, data: {'position': 312.5, 'end_action': 'holding'}));
      final l = lines();
      expect(l[0]['type'], 'show_open');
      expect(l[0]['items'], hasLength(2));
      expect((l[0]['items'] as List)[0], containsPair('start_at', '21:00'));
      final started = l.firstWhere((x) => x['type'] == 'started');
      expect(started['id'], 'opening');
      expect(started['title'], 'Opening');
      expect(started['mode'], 'go');
      expect((started['kit'] as Map)['phones'], 12);
      expect(((started['kit'] as Map)['broadcasts'] as List)[1], {'name': 'Cinema EL', 'lang': 'ell', 'air': 'on_air', 'phones': 4});
      expect(l.firstWhere((x) => x['type'] == 'ended')['end_action'], 'holding');
    });

    test('an edit from the playlist editor: what changed, the new playlist; later events by the new order', () {
      const edited = Show(title: 'Day 1', items: [
        ShowItem(id: 'main', film: 'm.mkv', startAt: ClockTime(22, 0)),
        ShowItem(id: 'opening', film: 'o.mkv', title: 'Opening', startAt: ClockTime(21, 0)),
      ]);
      rec.showEdited(edited, EditItem('main', {'start_at': '22:00', 'note': deleteKey}), path: 'D:/day1.show.json');
      events.add(const ShowEvent(ShowEvent.started, item: 0, data: {'position': 0.0, 'mode': 'play'}));
      final e = lines().firstWhere((x) => x['type'] == 'show_edit');
      expect(e['edit'], 'item');
      expect(e['id'], 'main');
      expect(e['changes'], {'start_at': '22:00', 'note': null});
      expect((e['items'] as List).map((i) => (i as Map)['id']), ['main', 'opening']);
      expect(lines().firstWhere((x) => x['type'] == 'started')['id'], 'main');
      expect(ShowReport.build(lines()).rows.single.planned, '22:00:00', reason: 'the report takes the edited plan');
    });

    test('kit: the state at once, phone counts at most every 10 s, the latest one kept', () {
      kit.add(kitView(phones: 10));
      clocks.advance(const Duration(seconds: 1));
      kit.add(kitView(phones: 11));
      clocks.advance(const Duration(seconds: 1));
      kit.add(kitView(phones: 11, online: false));
      clocks.advance(const Duration(seconds: 1));
      kit.add(kitView(phones: 13));
      for (var i = 0; i < 12; i++) {
        clocks.advance(const Duration(seconds: 1));
        kit.add(kitView(phones: 14));
      }
      final k = lines().where((x) => x['type'] == 'kit').toList();
      expect(k.map((x) => x['online'] == false ? 'off' : '${x['phones']}'), ['10', 'off', '13', '14']);
    });

    test('actions, refusals, clock checks and the scheduler\'s notes', () {
      rec.action(PlayerAction.blackout, item: 1);
      rec.refused(PlayerAction.next, const Msg('engine.no_next', 'There is no next item.'));
      rec.clock(ClockStatus(
          offset: ClockOffset(offset: const Duration(milliseconds: 1500), roundTrip: const Duration(milliseconds: 30), server: 's', measuredAt: clocks.nowUtc()),
          checkedAt: clocks.nowUtc()));
      notes.add(const ShowEvent(ShowEvent.timedMissed, item: 0, data: {'reason': 'slept'}));
      final l = lines().skip(1).toList();
      expect(l[0], containsPair('action', 'blackout'));
      expect(l[0], containsPair('id', 'main'));
      expect(l[1], containsPair('reason', 'There is no next item.'));
      expect(l[2], containsPair('offset_s', 1.5));
      expect(l[2], containsPair('warn', true));
      expect(l[3], containsPair('type', 'timed_missed'));
      expect(l[3], containsPair('id', 'opening'));
    });
  });

  group('report', () {
    List<Map<String, Object?>> sample() {
      Map<String, Object?> kit(int phones) => {
            'online': true, 'state': 'on_air', 'on_air': true, 'phones': phones, //
            'broadcasts': [
              {'name': 'Cinema INT', 'lang': 'eng', 'phones': phones - 5},
              {'name': 'Cinema EL', 'lang': 'ell', 'phones': 5},
            ],
          };
      return [
        {'t': '2026-10-01T17:30:00Z', 'local': '20:30:00', 'type': 'app_start', 'computer': 'SHOW-LAPTOP'},
        {
          't': '2026-10-01T17:30:01Z', 'local': '20:30:01', 'type': 'show_open', 'title': 'Day 1 <main hall>', 'day': '2026-10-01',
          'items': [
            {'id': 'opening', 'title': 'Opening', 'start_at': '21:00', 'start_mode': 'go'},
            {'id': 'main', 'title': 'Salt, olives & sea', 'start_at': null},
            {'id': 'late', 'title': 'Late show', 'start_at': '23:30', 'start_mode': 'auto'},
          ],
        },
        {'t': '2026-10-01T17:31:00Z', 'local': '20:31:00', 'type': 'clock', 'offset_s': 0.12},
        {'t': '2026-10-01T18:00:03Z', 'local': '21:00:03', 'type': 'started', 'id': 'opening', 'title': 'Opening', 'position': 0, 'mode': 'go', 'kit': kit(20)},
        {'t': '2026-10-01T18:00:03Z', 'local': '21:00:03', 'type': 'timed_started', 'id': 'opening', 'late_s': 3.2, 'mode': 'go'},
        {'t': '2026-10-01T18:01:00Z', 'local': '21:01:00', 'type': 'kit', ...kit(31)},
        {'t': '2026-10-01T18:02:00Z', 'local': '21:02:00', 'type': 'blackout', 'id': 'opening', 'on': true, 'sound': true},
        {'t': '2026-10-01T18:02:05Z', 'local': '21:02:05', 'type': 'blackout', 'id': 'opening', 'on': false},
        {'t': '2026-10-01T18:05:12Z', 'local': '21:05:12', 'type': 'ended', 'id': 'opening', 'position': 312.5, 'end_action': 'cue_next', 'kit': kit(28)},
        {'t': '2026-10-01T18:06:00Z', 'local': '21:06:00', 'type': 'started', 'id': 'main', 'title': 'Salt, olives & sea', 'position': 0, 'mode': 'play', 'kit': kit(28)},
        {'t': '2026-10-01T18:10:00Z', 'local': '21:10:00', 'type': 'stopped', 'id': 'main', 'position': 240},
        {'t': '2026-10-01T18:07:00Z', 'local': '21:07:00', 'type': 'item_edit', 'id': 'main', 'key': 'sub_bottom', 'value': {'file': 0, 'delay_s': 0.2, 'on': true}},
        {'t': '2026-10-01T18:08:00Z', 'local': '21:08:00', 'type': 'monitor_off', 'reason': 'mpv dropped 2 frame(s) while the confidence monitor ran: it is off (it would cost frames)'},
        {'t': '2026-10-01T20:30:00Z', 'local': '23:30:00', 'type': 'timed_missed', 'id': 'late', 'title': 'Late show', 'reason': 'another film was still loaded at its time', 'planned': '2026-10-01T20:30:00.000Z'},
        {'t': '2026-10-01T20:31:00Z', 'local': '23:31:00', 'type': 'app_exit'},
      ];
    }

    test('rows: planned, started, late, how, ended, played, phones at start and at the peak per language', () {
      final d = ShowReport.build(sample(), logName: 'show-2026-10-01.jsonl');
      expect(d.titles, ['Day 1 <main hall>']);
      expect(d.day, '2026-10-01');
      expect(d.computer, 'SHOW-LAPTOP');
      expect(d.rows, hasLength(3));
      final o = d.rows[0];
      expect([o.title, o.planned, o.started, o.lateS, o.how, o.ended, o.playedS], ['Opening', '21:00:00', '21:00:03', 3.2, 'go', '21:05:12', 312.5]);
      expect(o.result, 'ended');
      expect(o.endAction, 'cue_next');
      expect(o.phonesAtStart, 20);
      expect(o.phonesPeak, 31);
      expect(o.perLanguagePeak, 'Cinema INT 26, Cinema EL 5');
      expect(o.blackouts, 1);
      final m = d.rows[1];
      expect([m.planned, m.how, m.result, m.playedS], [null, 'play', 'stopped', 240]);
      expect(d.rows[2].result, 'missed');
      expect(d.rows[2].planned, '23:30:00');
      expect(d.incidents.join('\n'), allOf(contains('21:02:00  BLACKOUT (sound on) during Opening'), contains('MISSED START: Late show'),
          contains('21:08:00  mpv dropped 2 frame(s) while the confidence monitor ran')));
      expect(d.clock, contains('within 1 s'));
    });

    test('HTML escapes the text; CSV quotes commas; both files next to the log', () async {
      final path = '${dir.path}${sep}show-2026-10-01.jsonl';
      File(path).writeAsStringSync(sample().map(jsonEncode).join('\n'));
      final html = await ShowReport.writeFor(path);
      expect(html, endsWith('show-2026-10-01.html'));
      final h = File(html).readAsStringSync();
      expect(h, contains('Day 1 &lt;main hall&gt;'));
      expect(h, contains('Salt, olives &amp; sea'));
      expect(h, contains('<tr class="missed">'));
      expect(h, contains('3 s'));
      final csvBytes = File('${dir.path}${sep}show-2026-10-01.csv').readAsBytesSync();
      expect(csvBytes.sublist(0, 3), [0xEF, 0xBB, 0xBF], reason: 'a byte-order mark for Excel');
      final csv = utf8.decode(csvBytes.sublist(3)).split('\r\n');
      expect(csv[0], startsWith('Film,Planned,Started,Late,Start,Ended,Played'));
      expect(csv[1], startsWith('Opening,21:00:00,21:00:03,3 s,GO,21:05:12,5:13,its end (then cue next),20,31,'));
      expect(csv[2], startsWith('"Salt, olives & sea",,21:06:00,,by hand,21:10:00,4:00,stopped to black'));
      expect(csv[3], contains('MISSED'));
    });

    test('timed_started written before its started line (the order the app writes them)', () {
      final d = ShowReport.build([
        {'t': '2026-10-01T01:49:24Z', 'local': '04:49:24', 'type': 'timed_started', 'id': 'a', 'late_s': 0.196, 'mode': 'auto'},
        {'t': '2026-10-01T01:49:24Z', 'local': '04:49:24', 'type': 'started', 'id': 'a', 'title': 'Clip A', 'position': 0.38, 'mode': 'auto'},
        {'t': '2026-10-01T01:49:30Z', 'local': '04:49:30', 'type': 'ended', 'id': 'a', 'position': 6.0, 'end_action': 'holding'},
      ]);
      expect(d.rows.single.lateS, 0.196);
      expect(ShowReport.csv(d).split('\r\n')[1], startsWith('Clip A,,04:49:24,on time,by itself,04:49:30,0:06'));
    });

    test('0.56.4 (D4, F29): a start held by the sound check and started by GO: one row, started late, held by the sound check', () {
      final d = ShowReport.build([
        {'t': '2026-11-18T15:44:15Z', 'local': '17:44:15', 'type': 'timed_started', 'id': 'r', 'late_s': 15.9, 'mode': 'go', //
          'held_by': "the audio check failed: Inclusia's USB sound card was not found", 'held_code': 'engine.audio_failed'},
        {'t': '2026-11-18T15:44:15Z', 'local': '17:44:15', 'type': 'started', 'id': 'r', 'title': 'Hills', 'position': 0.0, 'mode': 'go'},
        {'t': '2026-11-18T15:51:15Z', 'local': '17:51:15', 'type': 'ended', 'id': 'r', 'position': 420.0, 'end_action': 'holding'},
      ]);
      expect(d.rows, hasLength(1), reason: 'never also a MISSED row');
      expect(d.rows.single.lateS, 15.9);
      expect(d.rows.single.notes, contains('held by the sound check, started by hand 16 s late'));
      expect(const ReportText().heldStart(0.4, 'engine.blackout_silent'), 'held by BLACKOUT without sound, started by hand on time');
    });

    test('P4: the kit changes and the cues that did not go out are incidents; the asked and the declined are not', () {
      Map<String, Object?> l(String local, String type, Map<String, Object?> d) =>
          {'t': '2026-10-01T18:00:00Z', 'local': local, 'type': type, ...d};
      final d = ShowReport.build([
        l('21:00:01', 'kit_request', {'command': 'stop'}),
        l('21:00:02', 'kit_asked', {'command': 'stop', 'by': 'hub', 'answer': 'no'}),
        l('21:00:02', 'kit_result', {'command': 'stop', 'result': 'declined', 'message': 'Not done'}),
        l('21:00:05', 'kit_result', {'command': 'presentation', 'presentation_ms': 700, 'result': 'done', 'message': 'ok'}),
        l('21:00:09', 'kit_result', {'command': 'start', 'result': 'refused', 'message': 'Show mode is on: leave show mode first.'}),
        l('21:00:20', 'kit_pending_result', {'what': 'Leave show mode', 'result': 'confirmed'}),
        l('21:01:00', 'cue_failed', {'name': '/house/up', 'title': 'Opening', 'error': 'OSC to x: no such host'}),
        l('21:01:01', 'cue_skipped', {'name': '/house/half', 'title': 'Opening', 'kind': 'osc', 'reason': 'the film jumped past it'}),
        l('21:01:02', 'cue_skipped', {'name': 'Check', 'title': 'Opening', 'kind': 'prompt', 'reason': 'the film jumped past it'}),
      ]);
      expect(d.incidents, [
        '21:00:05  Inclusia: presentation (T 700 ms): done',
        '21:00:09  Inclusia: start: refused: Show mode is on: leave show mode first.',
        '21:00:20  Inclusia: "Leave show mode" confirmed on its touchscreen',
        '21:01:00  cue "/house/up" of Opening failed: OSC to x: no such host',
        '21:01:01  cue "/house/half" of Opening not sent: the film jumped past it',
      ]);
    });

    test('an empty log still makes a page', () {
      final h = ShowReport.html(ShowReport.build(const []));
      expect(h, contains('No film was started.'));
    });
  });
}
