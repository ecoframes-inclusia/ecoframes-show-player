// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, items 14b and 12): training mode's core with a fake launcher: the five tasks' set-ups, the timing,
/// the mistakes and steps, the sheet (JSON, CSV, the printable page, the all-runs file), the loopback guard, and the
/// run's show (no profile writes, no names, no laptop encoder, Inclusia = the pretend one).
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

class _FakeHub implements SimHub {
  _FakeHub(this.base, this.args);

  @override
  final Uri base;
  final List<String> args;
  final posts = <(String, Map<String, String>)>[];
  bool stopped = false;

  @override
  Future<void> post(String what, Map<String, String> fields) async => posts.add((what, fields));

  @override
  Future<void> stop() async => stopped = true;
}

class _FakeLauncher implements SimHubLauncher {
  final started = <_FakeHub>[];
  SimHubException? fail;
  Uri base = Uri.parse('http://127.0.0.1:18810');

  @override
  Future<SimHub> start(List<String> args) async {
    simArgsChecked(args);
    final f = fail;
    if (f != null) throw f;
    final h = _FakeHub(base, args);
    started.add(h);
    return h;
  }
}

void main() {
  late DateTime now;
  DateTime clock() => now;

  setUp(() => now = DateTime.utc(2026, 10, 28, 18, 0, 0));

  test('the baseline, then each task on its own pretend Inclusia (its options, its fault)', () async {
    final l = _FakeLauncher();
    final hubs = <Uri?>[];
    final s = TrainingSession(launcher: l, clock: clock, onHub: hubs.add);
    await s.start();
    expect(s.phase, TrainingPhase.between);
    expect(l.started.single.args, trainingBaseline);
    await s.begin();
    expect(s.phase, TrainingPhase.task);
    expect(l.started.first.stopped, isTrue, reason: 'one pretend Inclusia at a time');
    expect(l.started.last.args, containsAll(['--scenario', 'faults']));
    // the encoder card task: its fault after the start
    await s.begin(2);
    expect(l.started.last.args, containsAll(['--mono16', '--enc-card']));
    expect(l.started.last.posts.single.$1, 'encoder');
    expect(l.started.last.posts.single.$2, {'state': 'lost'});
    expect(s.sheet.records.first.result, TrainingResult.gaveUp, reason: 'the task under way ends as given up');
    expect(hubs.whereType<Uri>().every((u) => u.host == '127.0.0.1'), isTrue);
    await s.dispose();
    expect(l.started.every((h) => h.stopped), isTrue, reason: 'every pretend Inclusia stops');
    expect(hubs.last, isNull);
  });

  test('every task: four answers, one right, on the loopback with no PIN and no profile library', () {
    expect(trainingTasks.map((t) => t.id), ['guest_hears_nothing', 'silent_language', 'encoder_lost', 'phones_full', 'ready']);
    for (final t in trainingTasks) {
      expect(t.answers, hasLength(4));
      expect(t.answers, contains(t.right));
      expect(t.simArgs, containsAll(['--no-pin', '--no-profiles']));
      expect(() => simArgsChecked(t.simArgs), returnsNormally);
      for (final a in t.answers) {
        expect(const TrainingWords().answer(t.id, a), isNot(a), reason: '${t.id} $a has words');
      }
      expect(const TrainingWords().question(t.id), isNot(t.id));
      expect(const TrainingWords().explain(t.id), isNotEmpty);
    }
  });

  test('time, mistakes and steps: a wrong answer counts and the task goes on; the right one ends it', () async {
    final l = _FakeLauncher();
    final s = TrainingSession(launcher: l, clock: clock);
    await s.start();
    await s.begin();
    now = now.add(const Duration(seconds: 5));
    s.step('panel', 'Inclusia');
    now = now.add(const Duration(seconds: 7));
    expect(s.answer('phones_full'), isFalse);
    expect(s.phase, TrainingPhase.task);
    now = now.add(const Duration(milliseconds: 9500));
    expect(s.answer('board_b'), isTrue);
    expect(s.phase, TrainingPhase.between);
    expect(s.next, 1);
    final r = s.sheet.done.single;
    expect(r.ms, 21500);
    expect(r.mistakes, 1);
    expect(r.result, TrainingResult.right);
    expect([for (final x in r.steps) (x.ms, x.kind, x.what, x.right)], [
      (5000, 'panel', 'Inclusia', null),
      (12000, 'answer', 'phones_full', false),
      (21500, 'answer', 'board_b', true),
    ]);
    // between tasks nothing is recorded
    s.step('panel', 'Auracast');
    expect(r.steps, hasLength(3));
    await s.dispose();
  });

  test('a pretend Inclusia that does not start: the problem, then a retry works', () async {
    final l = _FakeLauncher()..fail = const SimHubException(SimHubProblem.noPython);
    final s = TrainingSession(launcher: l, clock: clock);
    await s.start();
    expect(s.phase, TrainingPhase.failed);
    expect(const TrainingWords().problem(s.problem!), contains('Python 3'));
    l.fail = null;
    await s.begin(0);
    expect(s.phase, TrainingPhase.task);
    await s.dispose();
  });

  test('never a real hub: a launcher address off the loopback is refused, and the launcher sets the address', () async {
    final l = _FakeLauncher()..base = Uri.parse('http://192.168.1.3');
    final s = TrainingSession(launcher: l, clock: clock);
    await s.start();
    expect(s.phase, TrainingPhase.failed);
    expect(s.problem!.problem, SimHubProblem.notLoopback);
    expect(s.base, isNull);
    expect(() => simArgsChecked(['--host', '0.0.0.0']), throwsArgumentError);
    expect(() => simArgsChecked(['--lan-open']), throwsArgumentError);
    expect(() => trainingShow(const Show(), Uri.parse('http://192.168.1.3')), throwsA(isA<SimHubException>()));
    await s.dispose();
  });

  test("the run's show: the pretend Inclusia, no projector, no profile writes, no names, never the laptop encoder; the file unchanged", () {
    final file = Show(
        kitUrl: Uri.parse('http://192.168.1.3'),
        projector: const ProjectorConfig(pjlink: PjlinkConfig(host: '192.168.1.7')),
        extra: const {'auto_broadcast_names': true, 'laptop_encoder': true});
    final run = trainingShow(file, Uri.parse('http://127.0.0.1:18810'));
    expect(run.kitUrl, Uri.parse('http://127.0.0.1:18810'));
    expect(kitProfileHandsOff(run), isTrue);
    expect(autoBroadcastNames(run), isFalse);
    expect(laptopEncoderModeOf(run), LaptopEncoderMode.never);
    expect(run.projector.pjlink, isNull, reason: "never the hall's projector");
    expect(trainingShow(file, null).kitUrl, isNull, reason: 'no Inclusia until the pretend one answers');
    expect(file.kitUrl, Uri.parse('http://192.168.1.3'));
  });

  test('the sheet: JSON, CSV, the printable page and the all-runs file (each run once)', () async {
    final dir = Directory.systemTemp.createTempSync('training_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final l = _FakeLauncher();
    final s = TrainingSession(launcher: l, clock: clock, computer: 'LAPTOP-1');
    s.sheet
      ..participant = 'Maria P.'
      ..run = TrainingRun.before;
    await s.start();
    await s.begin();
    now = now.add(const Duration(seconds: 30));
    s.answer('board_b');
    await s.begin();
    now = now.add(const Duration(seconds: 12));
    s.answer('int');
    s.giveUp();
    await s.end();
    const w = TrainingWords();
    final store = TrainingStore(dir.path);
    final html = await store.save(s.sheet, w);
    expect(html, endsWith('training-2026-10-28-200000-Maria_P_.html'));
    final j = jsonDecode(File(html.replaceFirst('.html', '.json')).readAsStringSync()) as Map<String, Object?>;
    expect(j['participant'], 'Maria P.');
    expect(j['run'], 'before');
    expect((j['tasks'] as List).map((t) => (t as Map)['result']), ['right', 'gaveUp']);
    final csvFile = File(html.replaceFirst('.html', '.csv'));
    expect(csvFile.readAsBytesSync().take(3), [0xEF, 0xBB, 0xBF], reason: 'UTF-8 with its mark (Excel)');
    final csv = csvFile.readAsStringSync();
    expect(csv, startsWith('date,time,trainee,run'));
    // (the version the sheet carries, the app's own, never a literal: 0.50.0's merge gate)
    final v = s.sheet.version;
    expect(v, showPlayerVersion);
    expect(csv, contains('2026-10-28,20:00:00,Maria P.,Before the change,$v,1,A guest hears nothing on the audio description,30.0,0,right,1,'));
    expect(csv, contains(',2,Which language is silent?,12.0,1,gave up,1,answered (wrong): The Original version'));
    final page = File(html).readAsStringSync();
    expect(page, contains('Trainee: Maria P. - Before the change - Show Player $v - 2026-10-28 from 20:00 - LAPTOP-1'));
    expect(page, contains('<td class="n">30.0</td>'));
    expect(page, contains('not done'));
    // saved again: the all-runs file keeps the run once
    await store.save(s.sheet, w);
    final all = File('${dir.path}/training-all.csv').readAsLinesSync();
    expect(all.first.replaceFirst('﻿', ''), 'sheet,date,time,trainee,run,version,task_no,task,seconds,mistakes,result,steps,step_list');
    expect(all.skip(1).where((x) => x.isNotEmpty), hasLength(2));
    // the blank sheet for a player without training mode (item 12's run before the change)
    final blank = File(await store.saveBlank(w, now)).readAsStringSync();
    expect(blank, contains('The right answers (for the observer)'));
    expect(blank, contains('Board B has no link: check board B&#39;s cable and power'));
    expect(blank, contains('<td class="n blank"></td>'));
  });

  test('csvLine quotes commas, quotes and line ends', () {
    expect(csvLine(['a', 'b,c', 'say "hi"', 'x\ny']), 'a,"b,c","say ""hi""","x\ny"');
  });

  test("a training run's own mpv endpoints: never a festival run's", () {
    final show = defaultIpcPath(), source = defaultSourceIpcPath(), music = defaultMusicIpcPath();
    trainingEndpoints = true;
    addTearDown(() => trainingEndpoints = false);
    final t = [defaultIpcPath(), defaultSourceIpcPath(), defaultMusicIpcPath()];
    expect(t.every((p) => p.contains('training')), isTrue, reason: '$t');
    expect(t.toSet().intersection({show, source, music}), isEmpty);
    expect(t.toSet(), hasLength(3));
  });
}
