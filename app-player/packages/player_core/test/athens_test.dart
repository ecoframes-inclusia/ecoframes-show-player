// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  test('summer time 2026 and 2027: the last Sundays of March and October at 01:00 UTC', () {
    expect(athensSummerStart(2026), DateTime.utc(2026, 3, 29, 1));
    expect(athensSummerEnd(2026), DateTime.utc(2026, 10, 25, 1));
    expect(athensSummerStart(2027), DateTime.utc(2027, 3, 28, 1));
    expect(athensSummerEnd(2027), DateTime.utc(2027, 10, 31, 1));
  });

  test('the offset: +3 in summer, +2 in winter, switching at the instant', () {
    expect(athensOffset(DateTime.utc(2026, 10, 1, 18)), const Duration(hours: 3));
    expect(athensOffset(DateTime.utc(2026, 12, 1, 18)), const Duration(hours: 2));
    expect(athensOffset(DateTime.utc(2026, 10, 25, 0, 59, 59)), const Duration(hours: 3));
    expect(athensOffset(DateTime.utc(2026, 10, 25, 1)), const Duration(hours: 2));
    expect(athensOffset(DateTime.utc(2026, 3, 29, 0, 59, 59)), const Duration(hours: 2));
    expect(athensOffset(DateTime.utc(2026, 3, 29, 1)), const Duration(hours: 3));
  });

  test('AthensTime: the local fields, the zone, labels, whatever the laptop\'s own zone', () {
    final t = AthensTime(DateTime.utc(2026, 10, 1, 18, 47, 3));
    expect(t.hms, '21:47:03');
    expect(t.zone, 'EEST');
    expect(t.dateLabel, 'Thu 1 Oct 2026');
    expect(t.date, const ShowDate(2026, 10, 1));
    final w = AthensTime(DateTime.utc(2026, 11, 3, 22, 30));
    expect(w.hms, '00:30:00');
    expect(w.zone, 'EET');
    expect(w.date, const ShowDate(2026, 11, 4));
    expect(w.showDay, const ShowDate(2026, 11, 3), reason: 'before 06:00 belongs to the evening before');
  });

  test('a start time on the show day; before 06:00 it is the next calendar day', () {
    const day = ShowDate(2026, 10, 3);
    expect(showTimeToUtc(day, const ClockTime(21, 0)).utc, DateTime.utc(2026, 10, 3, 18));
    expect(showTimeToUtc(day, const ClockTime(21, 0)).note, isNull);
    expect(showTimeToUtc(day, const ClockTime(0, 30)).utc, DateTime.utc(2026, 10, 3, 21, 30));
    expect(showTimeToUtc(day, const ClockTime(5, 59, 59)).utc, DateTime.utc(2026, 10, 4, 2, 59, 59));
    expect(showTimeToUtc(day, const ClockTime(6, 0)).utc, DateTime.utc(2026, 10, 3, 3));
  });

  test('across the October change: 21:00 before and after is the same local time', () {
    final before = showTimeToUtc(const ShowDate(2026, 10, 24), const ClockTime(21, 0)).utc;
    final after = showTimeToUtc(const ShowDate(2026, 10, 25), const ClockTime(21, 0)).utc;
    expect(before, DateTime.utc(2026, 10, 24, 18));
    expect(after, DateTime.utc(2026, 10, 25, 19));
    expect(after.difference(before), const Duration(hours: 25));
    // The night of the change: 00:30 is before it, still summer time.
    expect(showTimeToUtc(const ShowDate(2026, 10, 24), const ClockTime(0, 30)).utc, DateTime.utc(2026, 10, 24, 21, 30));
  });

  test('the autumn overlap: 03:30 happens twice, the first one is taken, with a note', () {
    final r = athensToUtc(const ShowDate(2026, 10, 25), const ClockTime(3, 30));
    expect(r.utc, DateTime.utc(2026, 10, 25, 0, 30));
    expect(r.note, contains('happens twice'));
    expect(AthensTime(r.utc).hms, '03:30:00');
    expect(AthensTime(r.utc.add(const Duration(hours: 1))).hms, '03:30:00');
  });

  test('the spring gap: 03:30 does not exist, it moves to 04:30, with a note', () {
    final r = athensToUtc(const ShowDate(2027, 3, 28), const ClockTime(3, 30));
    expect(r.utc, DateTime.utc(2027, 3, 28, 1, 30));
    expect(AthensTime(r.utc).hms, '04:30:00');
    expect(r.note, contains('does not exist'));
    expect(athensToUtc(const ShowDate(2027, 3, 28), const ClockTime(4, 0)).note, isNull);
    expect(athensToUtc(const ShowDate(2027, 3, 28), const ClockTime(2, 59)).note, isNull);
  });

  test('ShowDate parses real dates only', () {
    expect(ShowDate.tryParse('2026-10-03'), const ShowDate(2026, 10, 3));
    expect(ShowDate.tryParse('2026-02-30'), isNull);
    expect(ShowDate.tryParse('3/10/2026'), isNull);
    expect(const ShowDate(2026, 12, 31).next, const ShowDate(2027, 1, 1));
    expect('${const ShowDate(2026, 1, 5)}', '2026-01-05');
  });
}
