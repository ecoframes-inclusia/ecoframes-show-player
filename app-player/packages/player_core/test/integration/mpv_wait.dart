// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Waiting for the real mpv on a loaded PC (P11k, our requests of 2026-10-04): merge.ps1's gate
/// runs while other sessions build, and mpv then takes seconds, not milliseconds, to report a track,
/// its decoded sound or a filter's readings. These helpers poll until mpv is ready, with a generous
/// upper bound, instead of asking once after a fixed wait; on a quiet PC they return at once.
library;

import 'package:player_core/player_core.dart';

import '../load_wait.dart';

export '../load_wait.dart';

/// The upper bound for anything mpv does by itself (a loaded PC took up to ~8 s; 45 s is far away).
const mpvReadyTimeout = loadTimeout;

/// Reads mpv's [property] until [ready] accepts the value, which it returns; mpv's "property
/// unavailable" and "error accessing property" (a filter with no reading yet) count as not ready.
/// After [timeout] the last value is returned (null when there was none), so the test's own
/// `expect` says what was wrong.
Future<Object?> pollProperty(MpvIpc ipc, String property, {bool Function(Object? v)? ready, Duration timeout = mpvReadyTimeout}) async {
  final ok = ready ?? (Object? v) => v != null;
  final sw = Stopwatch()..start();
  Object? last;
  while (true) {
    try {
      last = await ipc.tryGet(property);
    } on MpvError {
      last = null;
    }
    if (ok(last) || sw.elapsed > timeout) return last;
    await Future<void>.delayed(const Duration(milliseconds: 30));
  }
}

/// [pollProperty] for a map property (audio-params, audio-out-params, af-metadata/...).
Future<Map<Object?, Object?>?> pollMap(MpvIpc ipc, String property, {Duration timeout = mpvReadyTimeout}) async {
  final v = await pollProperty(ipc, property, ready: (v) => v is Map && v.isNotEmpty, timeout: timeout);
  return v is Map ? v : null;
}

/// How long one command waits for mpv's answer in these tests (`MpvSupervisor.ipcTimeout`; the app
/// keeps 3 s): our loaded gate saw mpv answer `set_property` after more than 3 s.
const mpvIpcTimeout = Duration(seconds: 15);
