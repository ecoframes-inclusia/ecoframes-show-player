// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Waiting on real I/O in tests on a loaded PC (P11m, our requests of 2026-10-05): merge.ps1's
/// gate runs while other sessions build, and once ran during an antivirus full scan; a socket, a
/// file, another process or mpv then answers in seconds, not milliseconds. A test polls until what
/// it waits for holds, with a generous upper bound, instead of waiting a fixed time and looking
/// once; on a quiet PC it returns at once. (A test that checks that nothing happens may still wait
/// a fixed time: a loaded PC only makes that check easier to pass.)
library;

import 'dart:async';

/// The upper bound for anything a test waits for on real I/O (a loaded PC took up to ~8 s for mpv
/// and 4 minutes for a whole widget test; 45 s for one step is far away from both).
const loadTimeout = Duration(seconds: 45);

/// Polls [cond] every [every] until it holds; a [TimeoutException] naming [what] after [timeout].
Future<void> until(bool Function() cond, String what,
    {Duration timeout = loadTimeout, Duration every = const Duration(milliseconds: 20)}) async {
  final sw = Stopwatch()..start();
  while (!cond()) {
    if (sw.elapsed > timeout) throw TimeoutException('waiting for $what', timeout);
    await Future<void>.delayed(every);
  }
}

/// [until] for a condition that needs an async step to read (an HTTP request, a poll).
Future<void> untilAsync(Future<bool> Function() cond, String what,
    {Duration timeout = loadTimeout, Duration every = const Duration(milliseconds: 20)}) async {
  final sw = Stopwatch()..start();
  while (!await cond()) {
    if (sw.elapsed > timeout) throw TimeoutException('waiting for $what', timeout);
    await Future<void>.delayed(every);
  }
}
