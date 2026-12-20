// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Europe/Athens local time without a time-zone database (the design notes of the player "Timed starts").
///
/// Greece follows the EU rule since 1996: EET (UTC+2) in winter, EEST (UTC+3) from the last Sunday
/// of March 01:00 UTC to the last Sunday of October 01:00 UTC. All times are computed from UTC
/// instants, so the laptop's own time-zone setting does not matter.
library;

import '../msg.dart';
import '../show/show.dart';

const _winter = Duration(hours: 2);
const _summer = Duration(hours: 3);

/// The last Sunday of [month] in [year], at [hourUtc] UTC.
DateTime _lastSunday(int year, int month, int hourUtc) {
  final last = DateTime.utc(year, month + 1, 0); // day 0 of the next month = the last day
  return DateTime.utc(year, month, last.day - last.weekday % 7, hourUtc);
}

/// When summer time starts in [year] (03:00 EET becomes 04:00 EEST).
DateTime athensSummerStart(int year) => _lastSunday(year, 3, 1);

/// When summer time ends in [year] (04:00 EEST becomes 03:00 EET).
DateTime athensSummerEnd(int year) => _lastSunday(year, 10, 1);

/// Athens' offset from UTC at [instant].
Duration athensOffset(DateTime instant) {
  final u = instant.toUtc();
  final summer = !u.isBefore(athensSummerStart(u.year)) && u.isBefore(athensSummerEnd(u.year));
  return summer ? _summer : _winter;
}

/// A moment as the clocks in Athens show it.
class AthensTime {
  AthensTime(DateTime instant)
      : utc = instant.toUtc(),
        offset = athensOffset(instant),
        _fields = instant.toUtc().add(athensOffset(instant));

  final DateTime utc;
  final Duration offset;

  /// A UTC DateTime whose fields are the local ones (never compare it with real instants).
  final DateTime _fields;

  int get year => _fields.year;
  int get month => _fields.month;
  int get day => _fields.day;
  int get hour => _fields.hour;
  int get minute => _fields.minute;
  int get second => _fields.second;

  /// 1 = Monday ... 7 = Sunday.
  int get weekday => _fields.weekday;

  /// EET or EEST.
  String get zone => offset == _summer ? 'EEST' : 'EET';

  ShowDate get date => ShowDate(year, month, day);

  /// The show day this moment belongs to: a show day runs from 06:00 to 05:59 the next morning, so
  /// a screening at 00:30 belongs to the evening before.
  ShowDate get showDay {
    if (hour >= showDayStartHour) return date;
    final d = _fields.subtract(const Duration(days: 1));
    return ShowDate(d.year, d.month, d.day);
  }

  String get hms => '${_two(hour)}:${_two(minute)}:${_two(second)}';
  String get hm => '${_two(hour)}:${_two(minute)}';

  /// "Thu 1 Oct 2026".
  String get dateLabel => '${_days[weekday - 1]} $day ${_months[month - 1]} $year';

  @override
  String toString() => '$date $hms $zone';
}

/// A show day starts at 06:00 (times before it belong to the evening before).
const showDayStartHour = 6;

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _two(int v) => v.toString().padLeft(2, '0');

/// A local Athens time turned into an instant; [note] says when the clock change moved it.
class AthensResolution {
  const AthensResolution(this.utc, {this.noteMsg});

  final DateTime utc;

  /// Set for a time that does not exist (spring: moved one hour later) or happens twice (autumn:
  /// the first one, still summer time).
  final Msg? noteMsg;

  String? get note => noteMsg?.en;
}

/// The instant of [date] [time] in Athens. Like java.time: a time in the spring gap (03:00-03:59
/// on the last Sunday of March) moves one hour later; a time in the autumn overlap (03:00-03:59 on
/// the last Sunday of October) is the first of the two, summer time.
AthensResolution athensToUtc(ShowDate date, ClockTime time) {
  final fields = DateTime.utc(date.year, date.month, date.day, time.hour, time.minute, time.second);
  final asSummer = fields.subtract(_summer);
  final asWinter = fields.subtract(_winter);
  final summerOk = athensOffset(asSummer) == _summer;
  final winterOk = athensOffset(asWinter) == _winter;
  if (summerOk && winterOk) {
    return AthensResolution(asSummer,
        noteMsg: Msg('time.twice', '$time happens twice on $date (the clocks go back at 04:00): the first one, summer time',
            {'time': '$time', 'date': '$date'}));
  }
  if (summerOk) return AthensResolution(asSummer);
  if (winterOk) return AthensResolution(asWinter);
  final moved = AthensTime(asWinter);
  return AthensResolution(asWinter,
      noteMsg: Msg('time.gap', '$time does not exist on $date (the clocks go forward at 03:00): ${moved.hm} summer time',
          {'time': '$time', 'date': '$date', 'moved': moved.hm}));
}

/// The instant of a timed start [time] on the show day [day]: times before 06:00 are the next
/// calendar day (the screening after midnight).
AthensResolution showTimeToUtc(ShowDate day, ClockTime time) =>
    athensToUtc(time.hour < showDayStartHour ? day.next : day, time);
