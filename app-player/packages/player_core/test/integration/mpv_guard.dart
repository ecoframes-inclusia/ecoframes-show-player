// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.1: every real-mpv test that renders to a file runs mpv under this guard.
///
/// On 2026-11-23 00:57 idents_mpv_test's holding case (a still with the looping idents, `--ao=pcm`, faster than real
/// time) never ended. `Process.run(...).timeout(...)` gave up waiting but left mpv running, and its WAV filled C:
/// (34 GB in about six minutes). Here mpv is killed when it runs past [limit] or [out] grows past [maxBytes], and
/// always when the caller is done waiting (a failure or the test's own timeout included).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

/// mpv's exit code and output, as `Process.run` gives them.
typedef MpvRun = ({int exitCode, String stdout, String stderr});

Future<MpvRun> runMpvBounded(String mpv, List<String> args, String out,
    {int maxBytes = 512 << 20, Duration limit = const Duration(minutes: 2)}) async {
  final p = await Process.start(mpv, args);
  // (read to their end: mpv's last lines are kept)
  final so = p.stdout.transform(utf8.decoder).join();
  final se = p.stderr.transform(utf8.decoder).join();
  final sw = Stopwatch()..start();
  int? code;
  unawaited(p.exitCode.then((c) => code = c));
  try {
    while (code == null) {
      final size = File(out).existsSync() ? File(out).lengthSync() : 0;
      if (sw.elapsed > limit || size > maxBytes) {
        p.kill();
        fail('mpv stopped by the guard: ${sw.elapsed.inSeconds} s, $out ${size >> 20} MB '
            '(limit ${limit.inSeconds} s, ${maxBytes >> 20} MB)');
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  } finally {
    if (code == null) p.kill();
  }
  const wait = Duration(seconds: 5);
  return (exitCode: code!, stdout: await so.timeout(wait, onTimeout: () => ''), stderr: await se.timeout(wait, onTimeout: () => ''));
}
