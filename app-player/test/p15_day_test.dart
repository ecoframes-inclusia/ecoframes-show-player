// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, item 18; our choices of 2026-10-26 "as drawn"): the day strip (blocks, the day's end, on time or
/// running late), running late = tell and suggest ONE shift (never by itself; the shift and a keep are logged), each
/// playlist item in plain words with its readiness chip (the verdict's checks), the waiting screen (Now playing and the
/// Timecode panel), the missed start in three short lines. Goldens: on time, running late with the suggestion, a missed
/// start, an item not ready; EN and EL; Operator and Technician (1920 x 1080).
library;

import 'dart:io';

import 'package:ecoframes_show_player/src/features/checks/checks_controller.dart';
import 'package:ecoframes_show_player/src/l10n/day_strings.dart';
import 'package:ecoframes_show_player/src/l10n/day_strings_el.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

String _text(WidgetTester t, String key) => (t.widget(find.byKey(Key(key))) as Text).data ?? '';

/// The timed show with the films' programme lengths (30, 96, 12, 15 and 5 min), so the day has its blocks and its end.
final _dayShow = timedShow.copyWith(items: [
  for (final (i, it) in timedShow.items.indexed)
    ShowItem(
        id: it.id,
        title: it.title,
        film: it.film,
        endAction: it.endAction,
        startAt: it.startAt,
        startMode: it.startMode,
        extra: {
          'programme': {'runtime_min': const [30, 96, 12, 15, 5][i]},
        }),
]);

PlayerState _idle() => withShow(timedIdleState(), _dayShow);

/// The opening plays at 21:47:03 with 20 min 57 s left: it ends 22:08:00, the main feature is at 22:00 (8 min late).
PlayerState _openingRunsLong() => PlayerState(
      engine: readyEngine,
      show: _dayShow,
      showPath: r'D:\shows\day1.show.json',
      output: Output.film,
      itemIndex: 0,
      selected: 0,
      lastPlayed: 0,
      started: true,
      position: 1800 - 1257,
      duration: 1800,
      rate: FrameRate.fps24,
      lead: computeLead(timedShow.sync, hubPresentationMs: 500),
      appliedLead: computeLead(timedShow.sync, hubPresentationMs: 500),
      media: demoMedia,
    );

/// The opening's start missed: the laptop slept through 21:00.
ScheduleAlert _missed() => ScheduleAlert(
      index: 0,
      title: 'Opening',
      planned: DateTime.utc(2026, 10, 1, 18),
      missed: true,
      reason: 'the Show Player did not run for 47 min (the laptop slept?)',
      reasonMsg: const Msg('sched.stalled', 'the Show Player did not run for 47 min (the laptop slept?)', {'mono': '47 min'}),
    );

/// The main feature's subtitles are not UTF-8 (a failed check of the item).
List<CheckResult> _notReady() => [for (final r in sampleChecks) if (r.id.endsWith(':main')) r];

Set<String> _members(String source, String className) {
  final start = source.indexOf('class $className ');
  final body = source.substring(start);
  final end = body.indexOf('\n}\n');
  final re = RegExp(r'^  (?! |static|final|const|//|@)[A-Za-z_<>?,() ]+?\s(?:get\s+)?([a-zA-Z]\w*)\s*(?:\(|=>|\{)', multiLine: true);
  return {for (final m in re.allMatches(body.substring(0, end < 0 ? body.length : end))) m[1]!};
}

void main() {
  test('every word of the day and the Inspector has its Greek', () {
    final en = _members(File('lib/src/l10n/day_strings.dart').readAsStringSync(), 'DayText');
    final el = _members(File('lib/src/l10n/day_strings_el.dart').readAsStringSync(), 'DayTextEl');
    expect(en.length, greaterThan(60));
    // (missedWhy only joins whyShort and the core's own words)
    expect(en.difference(el).difference({'missedWhy'}), isEmpty);
    const g = DayTextEl();
    expect(g.missedWhy(const Msg('sched.missed', 'missed: x', {'why': Msg('sched.stalled', 'x')}), (m) => m.en),
        'Ο φορητός ήταν σε αναστολή λειτουργίας.');
    expect(const DayText().missedWhy(const Msg('text', 'something else'), (m) => m.en), 'something else.');
  });

  group('the playlist: the day and each item in plain words', () {
    testWidgets('on time: the strip, the end of the day, how each item starts and what follows', (t) async {
      await pumpScreen(t, _idle(), schedule: scheduleView(), size: const Size(1920, 1080));
      expect(find.byKey(const Key('day-strip')), findsOneWidget);
      expect(_text(t, 'day-state'), 'On time');
      expect(find.byKey(const Key('day-shift')), findsNothing);
      expect(_text(t, 'row-line-opening'), startsWith('At 21:00 it waits for GO'));
      expect(_text(t, 'row-line-main'), startsWith('Starts by itself at 22:00'));
      expect(_text(t, 'row-line-main'), 'Starts by itself at 22:00  ·  1:36:00, ends 23:36');
      expect(_text(t, 'day-end'), 'ends 00:08');
      expect(_text(t, 'row-after-main'), 'then the next film gets ready');
      expect(_text(t, 'row-line-s2'), startsWith('After the previous film'), reason: 'Short 1 says the next item starts');
      expect(_text(t, 'row-after-close'), 'then black');
      expect(_text(t, 'row-ready-main'), 'Not checked yet');
    });

    testWidgets('running late: how late, what it does to the next start, ONE shift (logged, never by itself)', (t) async {
      final editor = FakeEditor(_dayShow);
      final h = await pumpScreen(t, _openingRunsLong(), schedule: scheduleView(opening: StartStatus.started), editor: editor, size: const Size(1920, 1080));
      expect(_text(t, 'day-state'), 'Running 8 min late');
      expect(_text(t, 'day-late-line'), 'The River Remembers would start at 22:08, not 22:00 (8 min late).');
      expect(editor.applied, isEmpty, reason: 'nothing shifts by itself');
      await t.tap(find.byKey(const Key('day-shift')));
      await t.pumpAndSettle();
      final e = editor.applied.single as EditItem;
      expect(e.id, 'main');
      expect(e.changes, {'start_at': '22:08'});
      expect(h.commands.notes.where((n) => n.$1 == 'day_shift').single.$2, {'item': 'main', 'from': '22:00', 'to': '22:08', 'late_min': 8});
    });

    testWidgets('running late: Keep the time is logged and the suggestion goes', (t) async {
      final editor = FakeEditor(_dayShow);
      final h = await pumpScreen(t, _openingRunsLong(), schedule: scheduleView(opening: StartStatus.started), editor: editor, size: const Size(1920, 1080));
      await t.tap(find.byKey(const Key('day-keep')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('day-shift')), findsNothing);
      expect(_text(t, 'day-state'), 'Running 8 min late', reason: 'still said');
      expect(h.commands.notes.where((n) => n.$1 == 'day_keep'), hasLength(1));
      expect(editor.applied, isEmpty);
    });

    testWidgets('an item not ready: the first problem in plain words, from the same checks as the verdict', (t) async {
      await pumpScreen(t, _idle(),
          schedule: scheduleView(), checks: ChecksController(results: _notReady()), size: const Size(1920, 1080));
      expect(_text(t, 'row-ready-main'), 'subtitles: to fix');
      expect(_text(t, 'waiting-ready'), 'subtitles: to fix');
    });
  });

  group('the missed start: three short lines, details on a click', () {
    testWidgets('what, why, the keys', (t) async {
      await pumpScreen(t, _idle(), schedule: scheduleView(opening: StartStatus.missed, alerts: [_missed()]), size: const Size(1920, 1080));
      expect(_text(t, 'banner-title'), 'Opening did not start at 21:00');
      expect(_text(t, 'banner-body'), 'The laptop was asleep.');
      expect(_text(t, 'banner-keys'), 'Space: start it now  ·  Esc: skip it');
    });

    testWidgets('in Greek', (t) async {
      await pumpScreen(t, _idle(),
          schedule: scheduleView(opening: StartStatus.missed, alerts: [_missed()]), size: const Size(1920, 1080), language: LanguageChoice.el);
      expect(_text(t, 'banner-title'), 'Η ταινία Opening δεν ξεκίνησε στις 21:00');
      expect(_text(t, 'banner-body'), 'Ο φορητός ήταν σε αναστολή λειτουργίας.');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
    });
  });

  // ---- goldens ----------------------------------------------------------------------------------------------------

  final scenes = <String, Future<Harness> Function(WidgetTester, LanguageChoice, UserLevel)>{
    'on_time': (t, lang, level) => pumpScreen(t, _idle(),
        schedule: scheduleView(), size: const Size(1920, 1080), language: lang, level: level, kitClock: fixedClock),
    'late': (t, lang, level) => pumpScreen(t, _openingRunsLong(),
        schedule: scheduleView(opening: StartStatus.started),
        editor: FakeEditor(_dayShow),
        size: const Size(1920, 1080),
        language: lang,
        level: level,
        kitClock: fixedClock),
    'missed': (t, lang, level) => pumpScreen(t, _idle(),
        schedule: scheduleView(opening: StartStatus.missed, alerts: [_missed()]),
        size: const Size(1920, 1080),
        language: lang,
        level: level,
        kitClock: fixedClock),
    'not_ready': (t, lang, level) => pumpScreen(t, _idle(),
        schedule: scheduleView(),
        checks: ChecksController(results: _notReady()),
        size: const Size(1920, 1080),
        language: lang,
        level: level,
        kitClock: fixedClock),
  };
  for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
    for (final (level, suffix) in [(UserLevel.operator, ''), (UserLevel.technician, '_tech')]) {
      for (final e in scenes.entries) {
        testWidgets('golden ${prefix}day_${e.key}$suffix', (t) async {
          await e.value(t, lang, level);
          await t.pumpAndSettle();
          await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/p15_${prefix}day_${e.key}$suffix.png'));
        });
      }
    }
  }
}
