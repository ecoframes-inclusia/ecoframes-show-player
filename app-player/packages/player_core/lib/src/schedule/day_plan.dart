// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, item 18; our choices of 2026-10-26 "as drawn"): the day's programme as the playlist shows
/// it. Each item with how it starts and what happens after it in plain words, its length and its end time; the day's
/// end; and RUNNING LATE: how late the next timed start would be and the one shift the operator may choose (never
/// done by itself: the app asks, writes it and logs it).
///
/// Also the easy time typing of item 21: 2200, 22.00, 22:00 and 22:00:30 are all one time.
///
/// Pure: the app passes the show, the clock, the film that plays (its time left) and the films' measured lengths.
library;

import '../programme/sheets.dart' show plannedLength;
import '../show/show.dart';
import '../time/athens.dart';

/// How an item starts, in the playlist's words.
enum StartHow {
  /// Starts by itself at its time.
  byItselfAt,

  /// At its time it waits for GO (Space).
  goAt,

  /// Right after the item before it (that item's end action is "the next item starts").
  afterPrevious,

  /// By hand: the operator's GO.
  byHand,
}

/// What happens after an item, in the playlist's words.
enum AfterIt {
  /// The holding picture (black when the show has none).
  holding,

  /// The next film gets ready, paused on its first frame (the file's `cue_next`).
  getsReady,

  /// The next film plays at once.
  nextPlays,

  /// Black.
  black,

  /// The last frame stays on the projector.
  lastFrame,

  /// An intermission that waits for GO at its end.
  waitsForGo,

  /// The last item: nothing follows.
  last,
}

/// One item of the day: where it is in the day (seconds after the show day's midnight, past 24 h after midnight).
class DayBlock {
  const DayBlock({
    required this.index,
    required this.item,
    required this.at,
    required this.lengthS,
    required this.how,
    required this.after,
    this.timed = false,
    this.fromTemplate = false,
    this.playing = false,
    this.done = false,
  });

  final int index;
  final ShowItem item;

  /// Its start: its time (timed), else after the item before it; null = not known.
  final int? at;

  /// Its length (s); null = not known yet (the film not read).
  final int? lengthS;
  final StartHow how;
  final AfterIt after;

  /// It has a time of its own (`start_at`).
  final bool timed;

  /// A pre-show entry (ADR-0027).
  final bool fromTemplate;

  /// It plays now.
  final bool playing;

  /// It played already (or its timed start is over).
  final bool done;

  int? get endsAt => at == null || lengthS == null ? null : at! + lengthS!;

  ClockTime? get startClock => at == null ? null : clockOfDay(at!);
  ClockTime? get endClock => endsAt == null ? null : clockOfDay(endsAt!);
}

/// The day runs late: the next timed start comes before the films before it can end.
class DayLate {
  const DayLate({required this.index, required this.item, required this.planned, required this.expectedAt, required this.minutes});

  /// The timed item that would be late.
  final int index;
  final ShowItem item;

  /// Its time now (the file's).
  final ClockTime planned;

  /// When it could start (seconds after the show day's midnight): the end of what plays before it.
  final int expectedAt;

  /// How late, in whole minutes (rounded up).
  final int minutes;

  /// The one suggestion: its time shifted by [minutes].
  ClockTime get suggested => shiftClock(planned, minutes);
}

/// The day: its items, its end, on time or running late.
class DayPlan {
  const DayPlan({this.blocks = const [], this.now, this.late, this.firstAt, this.endAt});

  final List<DayBlock> blocks;

  /// Now (seconds after the show day's midnight); null when the show's day is not today.
  final int? now;

  /// Running late (null = on time, or nothing timed ahead).
  final DayLate? late;

  /// The day's first known start and its last known end (seconds after the show day's midnight).
  final int? firstAt;
  final int? endAt;

  bool get onTime => late == null;

  ClockTime? get endOfDay => endAt == null ? null : clockOfDay(endAt!);

  static const empty = DayPlan();
}

/// Seconds after the show day's midnight of [t] (times before 06:00 belong to the night after).
int daySeconds(ClockTime t) => (t.hour < showDayStartHour ? 86400 : 0) + t.hour * 3600 + t.minute * 60 + t.second;

/// The clock time of [s] seconds after the show day's midnight.
ClockTime clockOfDay(int s) {
  final x = s % 86400;
  return ClockTime(x ~/ 3600, x ~/ 60 % 60, x % 60);
}

/// [t] moved by [minutes] (round the clock).
ClockTime shiftClock(ClockTime t, int minutes) {
  final s = (t.hour * 3600 + t.minute * 60 + t.second + minutes * 60) % 86400;
  return ClockTime(s ~/ 3600, s ~/ 60 % 60, s % 60);
}

/// When a timed start at [t] gets ready (the show's `arm_min` before it): the film loads paused.
ClockTime armClock(ClockTime t, int armMin) => shiftClock(t, -armMin);

/// 0.49.0 (item 21): EASY TIME TYPING. "2200", "22.00", "22:00", "22:00:30", "9:30", "930", "22.00.30" and "220030"
/// are each a time of day (24 hours); null when [text] is none (the app then says: Write the time like 22:00).
ClockTime? parseEasyTime(String text) {
  final s = text.trim();
  int? h, m, sec = 0;
  final sep = RegExp(r'^(\d{1,2})[:.](\d{2})(?:[:.](\d{2}))?$').firstMatch(s);
  if (sep != null) {
    h = int.parse(sep[1]!);
    m = int.parse(sep[2]!);
    sec = sep[3] == null ? 0 : int.parse(sep[3]!);
  } else if (RegExp(r'^\d{3,4}$').hasMatch(s)) {
    final v = int.parse(s);
    h = v ~/ 100;
    m = v % 100;
  } else if (RegExp(r'^\d{6}$').hasMatch(s)) {
    final v = int.parse(s);
    h = v ~/ 10000;
    m = v ~/ 100 % 100;
    sec = v % 100;
  }
  if (h == null || m == null || h > 23 || m > 59 || sec > 59) return null;
  return ClockTime(h, m, sec);
}

/// How [items][i] starts.
StartHow startHowOf(List<ShowItem> items, int i) {
  final it = items[i];
  if (it.startAt != null) return it.startMode == StartMode.auto ? StartHow.byItselfAt : StartHow.goAt;
  if (i > 0) {
    final prev = items[i - 1];
    if (prev.isIntermission) {
      if ((prev.intermission?.end ?? IntermissionEnd.go) == IntermissionEnd.auto) return StartHow.afterPrevious;
    } else if (prev.endAction == EndAction.next) {
      return StartHow.afterPrevious;
    }
  }
  return StartHow.byHand;
}

/// What happens after [items][i].
AfterIt afterOf(List<ShowItem> items, int i) {
  final it = items[i];
  final last = i == items.length - 1;
  if (it.isIntermission) {
    if (last) return AfterIt.last;
    return (it.intermission?.end ?? IntermissionEnd.go) == IntermissionEnd.auto ? AfterIt.nextPlays : AfterIt.waitsForGo;
  }
  return switch (it.endAction) {
    EndAction.next => last ? AfterIt.last : AfterIt.nextPlays,
    EndAction.cueNext => last ? AfterIt.last : AfterIt.getsReady,
    EndAction.hold => AfterIt.lastFrame,
    EndAction.black => AfterIt.black,
    EndAction.holding => AfterIt.holding,
  };
}

/// The day of [show] now ([nowUtc]).
///
/// [playing]: the item that plays now and its time left (s); [done]: the items played already (or whose timed start
/// is over); [measured]: a film's measured length (s, the whole file) when the app knows it. [day]: the show's day
/// (the scheduler's); the day runs late only when it is today. [lateFrom]: late counts from this many seconds.
DayPlan dayPlan(
  Show show, {
  required DateTime nowUtc,
  ShowDate? day,
  ({int index, double remainingS})? playing,
  Set<int> done = const {},
  double? Function(ShowItem item)? measured,
  int lateFrom = 60,
}) {
  final items = show.items;
  if (items.isEmpty) return const DayPlan();
  final local = AthensTime(nowUtc);
  final today = day == null || local.showDay == day;
  final now = today ? (local.hour < showDayStartHour ? 86400 : 0) + local.hour * 3600 + local.minute * 60 + local.second : null;

  int? lengthOf(ShowItem it) {
    if (it.isIntermission || it.outS != null) return plannedLength(it);
    final m = measured?.call(it);
    if (m != null && m > 0) return (m - (it.inS ?? 0)).round();
    return plannedLength(it);
  }

  final blocks = <DayBlock>[];
  int? t;
  for (var i = 0; i < items.length; i++) {
    final it = items[i];
    final marker = it.extra['from_template'];
    final fromTemplate = marker is Map;
    if (it.startAt != null) t = daySeconds(it.startAt!);
    if (fromTemplate && (i == 0 || (items[i - 1].extra['from_template'] as Map?)?['for'] != marker['for'])) {
      // a pre-show's first entry: its feature's time minus the pre-show's length (as the run sheet)
      final f = items.where((x) => x.id == marker['for']).firstOrNull;
      if (f?.startAt != null) {
        var total = 0;
        for (var k = i; k < items.length && (items[k].extra['from_template'] as Map?)?['for'] == marker['for']; k++) {
          total += lengthOf(items[k]) ?? 0;
        }
        t = daySeconds(f!.startAt!) - total;
      }
    }
    var len = lengthOf(it);
    final until = it.intermission?.until;
    if (until != null && t != null) len = daySeconds(until) - t;
    final isPlaying = playing?.index == i;
    var at = t;
    if (isPlaying && now != null) {
      // the film that plays ends when its time left is over
      final end = now + playing!.remainingS.round();
      if (len != null) at = end - len;
      t = end;
    } else {
      t = t == null || len == null ? null : t + len;
    }
    blocks.add(DayBlock(
      index: i,
      item: it,
      at: at,
      lengthS: len,
      how: startHowOf(items, i),
      after: afterOf(items, i),
      timed: it.startAt != null,
      fromTemplate: fromTemplate,
      playing: isPlaying,
      done: done.contains(i) || (playing != null && i < playing.index),
    ));
  }

  // RUNNING LATE: the first timed start after what plays (or after the last played) that is still ahead.
  DayLate? late;
  if (now != null) {
    final from = playing?.index ?? (done.isEmpty ? -1 : done.reduce((a, b) => a > b ? a : b));
    var expected = playing == null ? now : now + playing.remainingS.round();
    for (var i = from + 1; i < items.length; i++) {
      final it = items[i];
      if (done.contains(i)) continue;
      if (it.startAt != null) {
        final planned = daySeconds(it.startAt!);
        if (planned > now && expected - planned >= lateFrom) {
          late = DayLate(index: i, item: it, planned: it.startAt!, expectedAt: expected, minutes: ((expected - planned) / 60).ceil());
        }
        break;
      }
      // (while a film plays, the items after it and before the timed one play first: their known lengths; with
      // nothing playing the operator starts what comes next, so only the time of day counts)
      if (playing != null) expected += lengthOf(it) ?? 0;
    }
  }

  final known = [for (final b in blocks) if (b.at != null) b];
  final ends = [for (final b in blocks) if (b.endsAt != null) b.endsAt!];
  return DayPlan(
    blocks: blocks,
    now: now,
    late: late,
    firstAt: known.isEmpty ? null : known.map((b) => b.at!).reduce((a, b) => a < b ? a : b),
    endAt: ends.isEmpty ? null : ends.reduce((a, b) => a > b ? a : b),
  );
}
