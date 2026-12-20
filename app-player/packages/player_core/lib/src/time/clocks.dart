// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The two clocks the scheduler reads (the design notes of the player "Timed starts").
library;

/// The wall clock (the time of day, corrected by Windows from time servers, and wrong after a
/// manual change) and a monotonic clock (only ever moves forward at a steady rate; whether it runs
/// on during sleep depends on the system, so the scheduler does not rely on either behaviour).
abstract class Clocks {
  DateTime nowUtc();

  /// Time since an arbitrary start.
  Duration monotonic();
}

class SystemClocks implements Clocks {
  SystemClocks() : _sw = Stopwatch()..start();

  final Stopwatch _sw;

  @override
  DateTime nowUtc() => DateTime.now().toUtc();

  @override
  Duration monotonic() => _sw.elapsed;
}

/// Clocks for tests: both move together with [advance] (a long [advance] without a tick in between
/// is a sleep on a system whose monotonic clock runs on); [jumpWall] moves only the wall clock (a
/// manual change, or a sleep on a system whose monotonic clock stops).
class FakeClocks implements Clocks {
  FakeClocks(DateTime startUtc) : _wall = startUtc.toUtc();

  DateTime _wall;
  Duration _mono = Duration.zero;

  @override
  DateTime nowUtc() => _wall;

  @override
  Duration monotonic() => _mono;

  void advance(Duration d) {
    _wall = _wall.add(d);
    _mono += d;
  }

  void jumpWall(Duration d) => _wall = _wall.add(d);

  void setWall(DateTime utc) => _wall = utc.toUtc();
}
