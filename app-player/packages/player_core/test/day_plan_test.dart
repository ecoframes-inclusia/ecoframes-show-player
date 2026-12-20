// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// 0.49.0 (P15, items 18 and 21): the day's programme (how each item starts, what follows it, its length and end),
// running late with its one suggestion, and the easy time typing.
import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

/// 21:40:00 EEST on Thu 1 Oct 2026.
final _now = DateTime.utc(2026, 10, 1, 18, 40);
const _day = ShowDate(2026, 10, 1);

Show _show({EndAction openingEnd = EndAction.cueNext, StartMode mode = StartMode.auto}) => Show(
      schedule: const ScheduleConfig(date: _day, armMin: 10),
      items: [
        ShowItem(id: 'opening', title: 'Opening', film: 'opening.mkv', startAt: const ClockTime(21, 0), endAction: openingEnd, outS: 1800),
        ShowItem(id: 'main', title: 'The River Remembers', film: 'main.mkv', startAt: const ClockTime(22, 0), startMode: mode),
        const ShowItem(id: 'short', title: 'Salt', film: 's.mkv', endAction: EndAction.next),
        const ShowItem(id: 'close', title: 'Closing words', film: 'c.mkv', endAction: EndAction.black),
      ],
    );

void main() {
  group('easy time typing', () {
    test('2200, 22.00, 22:00 and 22:00:30 are times', () {
      expect(parseEasyTime('2200'), const ClockTime(22, 0));
      expect(parseEasyTime('22.00'), const ClockTime(22, 0));
      expect(parseEasyTime(' 22:00 '), const ClockTime(22, 0));
      expect(parseEasyTime('22:00:30'), const ClockTime(22, 0, 30));
      expect(parseEasyTime('22.00.30'), const ClockTime(22, 0, 30));
      expect(parseEasyTime('220030'), const ClockTime(22, 0, 30));
      expect(parseEasyTime('930'), const ClockTime(9, 30));
      expect(parseEasyTime('9:30'), const ClockTime(9, 30));
      expect(parseEasyTime('0:05'), const ClockTime(0, 5));
      expect(parseEasyTime('22:00').toString(), '22:00');
      expect(parseEasyTime('22:00:30').toString(), '22:00:30');
    });

    test('anything else is not a time', () {
      for (final bad in ['', '24:00', '22:60', '22', '22:0', '2260', 'abc', '22-00', '22:00:61', '12345', '22:00pm']) {
        expect(parseEasyTime(bad), isNull, reason: bad);
      }
    });

    test('shift and get-ready times go round the clock', () {
      expect(shiftClock(const ClockTime(22, 0), 7), const ClockTime(22, 7));
      expect(shiftClock(const ClockTime(23, 58), 5), const ClockTime(0, 3));
      expect(armClock(const ClockTime(22, 0), 10), const ClockTime(21, 50));
      expect(armClock(const ClockTime(0, 5), 15), const ClockTime(23, 50));
      expect(daySeconds(const ClockTime(0, 30)), 86400 + 1800, reason: 'past midnight belongs to the night after');
    });
  });

  group('each item in plain words', () {
    test('how it starts and what follows', () {
      final items = _show().items;
      expect(startHowOf(items, 0), StartHow.goAt);
      expect(startHowOf(items, 1), StartHow.byItselfAt);
      expect(startHowOf(items, 2), StartHow.byHand, reason: 'the main feature cues the next: GO');
      expect(startHowOf(items, 3), StartHow.afterPrevious, reason: 'Salt says the next item starts');
      expect(afterOf(items, 0), AfterIt.getsReady);
      expect(afterOf(items, 2), AfterIt.nextPlays);
      expect(afterOf(items, 3), AfterIt.black);
      final last = [const ShowItem(id: 'x', film: 'x.mkv', endAction: EndAction.next)];
      expect(afterOf(last, 0), AfterIt.last);
    });

    test('an intermission: after it the next plays by itself or waits for GO', () {
      final items = [
        const ShowItem(id: 'a', film: 'a.mkv'),
        ShowItem.intermissionItem(id: 'i', config: const IntermissionConfig(lengthS: 600, end: IntermissionEnd.auto)),
        const ShowItem(id: 'b', film: 'b.mkv'),
      ];
      expect(afterOf(items, 1), AfterIt.nextPlays);
      expect(startHowOf(items, 2), StartHow.afterPrevious);
    });

    test('lengths and end times: in-out first, then the measured film, the timed start sets the time', () {
      final p = dayPlan(_show(), nowUtc: _now, day: _day, measured: (it) => it.id == 'main' ? 5760 : (it.id == 'short' ? 600 : null));
      expect(p.blocks[0].startClock, const ClockTime(21, 0));
      expect(p.blocks[0].lengthS, 1800);
      expect(p.blocks[0].endClock, const ClockTime(21, 30));
      expect(p.blocks[1].startClock, const ClockTime(22, 0));
      expect(p.blocks[1].endClock, const ClockTime(23, 36));
      expect(p.blocks[2].startClock, const ClockTime(23, 36));
      expect(p.blocks[2].endClock, const ClockTime(23, 46));
      expect(p.blocks[3].lengthS, isNull, reason: 'not read yet');
      expect(p.endOfDay, const ClockTime(23, 46));
      expect(p.onTime, isTrue);
    });
  });

  group('running late', () {
    test('the film that plays ends after the next timed start: how late and the one shift', () {
      // the opening plays with 27 min left at 21:40: it ends 22:07, the main feature is at 22:00
      final p = dayPlan(_show(), nowUtc: _now, day: _day, playing: (index: 0, remainingS: 27 * 60.0));
      expect(p.onTime, isFalse);
      expect(p.late!.index, 1);
      expect(p.late!.minutes, 7);
      expect(p.late!.planned, const ClockTime(22, 0));
      expect(p.late!.suggested, const ClockTime(22, 7));
      expect(p.blocks[0].playing, isTrue);
      expect(p.blocks[0].endClock, const ClockTime(22, 7));
    });

    test('a part minute counts as a whole one; under a minute is on time', () {
      expect(dayPlan(_show(), nowUtc: _now, day: _day, playing: (index: 0, remainingS: 20 * 60.0 + 61)).late!.minutes, 2);
      expect(dayPlan(_show(), nowUtc: _now, day: _day, playing: (index: 0, remainingS: 20 * 60.0 + 30)).onTime, isTrue);
    });

    test('nothing plays: on time (the operator starts what comes next)', () {
      expect(dayPlan(_show(), nowUtc: _now, day: _day, done: {0}).onTime, isTrue);
    });

    test('a timed start already past is the missed start, never a lateness', () {
      final late = DateTime.utc(2026, 10, 1, 19, 10); // 22:10
      expect(dayPlan(_show(), nowUtc: late, day: _day, playing: (index: 0, remainingS: 600)).onTime, isTrue);
    });

    test('another day: no lateness', () {
      expect(dayPlan(_show(), nowUtc: _now, day: const ShowDate(2026, 10, 2), playing: (index: 0, remainingS: 27 * 60.0)).onTime, isTrue);
    });
  });
}
