// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, items 14b and 12): training mode on the screen with a fake launcher (no api_sim here; the real one is
/// player_core's test/integration/training_api_sim_test.dart): the TRAINING banner (always there in a training run,
/// never in a festival run), Start task, the answers window (a wrong answer is a mistake, the right one ends the task
/// with its time), the sheet window (saved to a temporary folder), the refused profile writes, `--training`, and every
/// word in Greek. Goldens EN/EL at 1920x1080 and 1366x768:
/// `flutter test --update-goldens test/p15_training_test.dart`.
library;

import 'dart:io';

import 'package:ecoframes_show_player/src/app/options.dart';
import 'package:ecoframes_show_player/src/features/training/training_controller.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

class _Hub implements SimHub {
  @override
  final Uri base = Uri.parse('http://127.0.0.1:18810');

  @override
  Future<void> post(String what, Map<String, String> fields) async {}

  @override
  Future<void> stop() async {}
}

class _Launcher implements SimHubLauncher {
  final args = <List<String>>[];

  @override
  Future<SimHub> start(List<String> a) async {
    args.add(a);
    return _Hub();
  }
}

Set<String> _members(String source, String className) {
  final start = source.indexOf('class $className ');
  final body = source.substring(start);
  final end = body.indexOf('\n}\n');
  final re = RegExp(r'^  (?! |static|final|const|//|@)[A-Za-z_<>?,() ]+?\s(?:get\s+)?([a-zA-Z]\w*)\s*(?:\(|=>|\{)', multiLine: true);
  return {for (final m in re.allMatches(body.substring(0, end))) m[1]!};
}

/// A training run whose task started at 18:00:00 UTC and runs for [after].
Future<(TrainingController, Directory)> _trainer(WidgetTester t, {Duration after = const Duration(seconds: 65), bool task = true}) async {
  var now = DateTime.utc(2026, 10, 28, 18);
  final dir = Directory.systemTemp.createTempSync('p15_training');
  addTearDown(() => dir.deleteSync(recursive: true));
  final c = TrainingController(TrainingSession(launcher: _Launcher(), clock: () => now, computer: 'SHOW-LAPTOP'),
      store: TrainingStore(dir.path), clock: () => now);
  addTearDown(c.dispose);
  await t.runAsync(c.start);
  if (task) await t.runAsync(c.begin);
  now = now.add(after);
  return (c, dir);
}

Future<void> _settle(WidgetTester t) async {
  // (no pumpAndSettle: the task's time ticks every second)
  for (var i = 0; i < 5; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  test('every training word has its Greek (the core TrainingWords too)', () {
    final en = {
      ..._members(File('packages/player_core/lib/src/training/training.dart').readAsStringSync(), 'TrainingWords'),
      ..._members(File('lib/src/l10n/training_strings.dart').readAsStringSync(), 'TrainingText'),
    };
    final el = _members(File('lib/src/l10n/training_strings_el.dart').readAsStringSync(), 'TrainingTextEl');
    expect(en.length, greaterThan(50));
    expect(en.difference(el), isEmpty);
  });

  test('--training is a rehearsal too', () {
    final o = AppOptions.parse(['--training']);
    expect(o.training, isTrue);
    expect(o.rehearsal, isTrue);
    expect(AppOptions.parse(const []).training, isFalse);
  });

  test("training refuses every profile write, nothing else", () {
    expect(trainingRefusedCommands, containsAll([KitCommand.profileApply, KitCommand.profileSave, KitCommand.profileDelete, KitCommand.presentation]));
    for (final c in [KitCommand.start, KitCommand.stop, KitCommand.monitor, KitCommand.route, KitCommand.showModeOn]) {
      expect(trainingRefusedCommands.contains(c), isFalse, reason: c.name);
    }
  });

  testWidgets('a festival run has no banner', (t) async {
    await pumpScreen(t, idleState(), size: const Size(1920, 1080));
    expect(find.byKey(const Key('training-strip')), findsNothing);
  });

  for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
    for (final size in const [Size(1920, 1080), Size(1366, 768)]) {
      testWidgets('${prefix}the banner during task 1 at ${size.width.round()}', (t) async {
        final (c, _) = await _trainer(t);
        await pumpScreen(t, idleState(), size: size, language: lang, training: c);
        await _settle(t);
        expect(find.byKey(const Key('training-banner')), findsOneWidget);
        expect(find.byKey(const Key('training-answer')), findsOneWidget);
        expect(find.text('1:05'), findsOneWidget);
        await expectLater(find.byKey(const Key('training-strip')), matchesGoldenFile('goldens/p15_${prefix}training_strip_${size.width.round()}.png'));
      });
    }

    testWidgets('${prefix}the banner between tasks: Start task 1', (t) async {
      final (c, _) = await _trainer(t, task: false);
      await pumpScreen(t, idleState(), size: const Size(1920, 1080), language: lang, training: c);
      await _settle(t);
      expect(find.byKey(const Key('training-start')), findsOneWidget);
      expect(find.byKey(const Key('training-time')), findsNothing);
      await expectLater(find.byKey(const Key('training-strip')), matchesGoldenFile('goldens/p15_${prefix}training_strip_between.png'));
    });

    testWidgets('${prefix}the answers: a wrong one is a mistake, the right one ends the task; the sheet saves it', (t) async {
      final (c, dir) = await _trainer(t);
      await pumpScreen(t, idleState(), size: const Size(1920, 1080), language: lang, training: c);
      await _settle(t);
      await t.tap(find.byKey(const Key('training-answer')));
      await _settle(t);
      await t.tap(find.byKey(const Key('training-answer-phones_full')));
      await _settle(t);
      expect(find.byKey(const Key('training-wrong')), findsOneWidget);
      expect(c.current!.mistakes, 1);
      await expectLater(find.byType(Dialog), matchesGoldenFile('goldens/p15_${prefix}training_answers_wrong.png'));
      await t.tap(find.byKey(const Key('training-answer-board_b')));
      await _settle(t);
      expect(c.phase, TrainingPhase.between);
      expect(find.byKey(const Key('training-done')), findsOneWidget);
      expect(find.byKey(const Key('training-next')), findsOneWidget);
      await expectLater(find.byType(Dialog), matchesGoldenFile('goldens/p15_${prefix}training_answers_right.png'));
      await t.tap(find.byKey(const Key('training-answers-close')));
      await _settle(t);
      // the sheet window: the trainee, the run, the task's row; Save and print writes the files
      await t.tap(find.byKey(const Key('training-sheet')));
      await _settle(t);
      await t.enterText(find.byKey(const Key('training-trainee')), 'Maria P.');
      await _settle(t);
      expect(c.sheet.participant, 'Maria P.');
      expect(find.byKey(const Key('training-sheet-table')), findsOneWidget);
      await expectLater(find.byType(Dialog), matchesGoldenFile('goldens/p15_${prefix}training_sheet.png'));
      await t.runAsync(() async {
        await t.tap(find.byKey(const Key('training-save')));
        await waitUntil(() => c.saved != null || c.saveError != null, 'the sheet saved');
      });
      await _settle(t);
      expect(c.saveError, isNull);
      expect(find.byKey(const Key('training-saved')), findsOneWidget);
      expect(File('${dir.path}/training-all.csv').existsSync(), isTrue);
      expect(dir.listSync().whereType<File>().where((f) => f.path.endsWith('.html')), hasLength(1));
    });
  }
}
