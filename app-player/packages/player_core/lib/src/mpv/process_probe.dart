// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'win32.dart' as w;

/// Is a process still running? (And ending one this app started: an mpv that never answered.)
abstract class ProcessProbe {
  bool isAlive(int pid);

  /// Ends process [pid]. Only for an mpv the app itself started.
  void terminate(int pid);
}

/// The operating system's answer: OpenProcess and GetExitCodeProcess on Windows, `kill -0` else.
class SystemProcessProbe implements ProcessProbe {
  const SystemProcessProbe();

  @override
  bool isAlive(int pid) {
    if (pid <= 0) return false;
    if (Platform.isWindows) {
      final h = w.openProcess(w.processQueryLimitedInformation, 0, pid);
      if (h == 0) return false;
      final code = calloc<Uint32>();
      try {
        return w.getExitCodeProcess(h, code) != 0 && code.value == w.stillActive;
      } finally {
        calloc.free(code);
        w.closeHandle(h);
      }
    }
    return Process.runSync('kill', ['-0', '$pid']).exitCode == 0;
  }

  @override
  void terminate(int pid) => Process.killPid(pid);
}
