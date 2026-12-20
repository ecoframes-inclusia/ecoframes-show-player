// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.47.0 (P13, a request of 2026-10-26): a probe mpv never outlives its Show Player. The probe mpvs (the
/// media check's, `<pipe>-probe-<app pid>`, and the film reader's, `<pipe>-tracks-<app pid>-<n>`) are the app's
/// children only while it runs: on Windows each joins a job object that ends them when the app's last handle to
/// it closes (the app quits, crashes or is killed); and at start the app ends the probe mpvs whose pipe names an
/// app pid that no longer runs (an older app killed before this job existed). Only ours: matched by this user's
/// pipe prefix and the probe words, never the show's own mpv (detached on purpose: the film plays on while the app
/// restarts), the source viewer's or the music's.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'places.dart';
import 'process_probe.dart';
import 'win32.dart' as w;

/// One running process as the system lists it.
typedef ProcessLine = ({int pid, String commandLine});

/// The probe mpvs of [lines] to end: their `--input-ipc-server` is ours ([pipePrefix], this user's) with `-probe-`
/// or `-tracks-` and an app pid that [isAlive] says is gone. Never [selfPid]'s own probes.
List<ProcessLine> staleProbes(List<ProcessLine> lines, {required String pipePrefix, required bool Function(int pid) isAlive, required int selfPid}) {
  final re = RegExp(RegExp.escape(pipePrefix) + r'-(?:probe|tracks)-(\d+)(?:-\d+)?(?:[\s"]|$)');
  return [
    for (final l in lines)
      if (re.firstMatch(l.commandLine) case final m?)
        if (int.parse(m.group(1)!) case final app when app != selfPid && !isAlive(app)) l,
  ];
}

/// The mpv processes running now with their command lines (Windows: CIM through PowerShell; elsewhere ps). Empty
/// when they cannot be listed.
Future<List<ProcessLine>> listMpvProcesses() async {
  try {
    if (Platform.isWindows) {
      // -EncodedCommand (UTF-16LE, base64): no quoting of the command through the process's command line.
      const script = r'''Get-CimInstance Win32_Process -Filter "Name='mpv.exe'" | ForEach-Object { "$($_.ProcessId)`t$($_.CommandLine)" }''';
      final utf16 = <int>[for (final u in script.codeUnits) ...[u & 0xff, u >> 8]];
      final r = await Process.run('powershell.exe', ['-NoProfile', '-NonInteractive', '-EncodedCommand', base64.encode(utf16)]);
      if (r.exitCode != 0) return const [];
      return _lines('${r.stdout}', '\t');
    }
    final r = await Process.run('ps', ['-eo', 'pid=,args=']);
    if (r.exitCode != 0) return const [];
    return [
      for (final l in '${r.stdout}'.split('\n'))
        if (RegExp(r'^\s*(\d+)\s+(.*mpv.*)$').firstMatch(l) case final m?) (pid: int.parse(m.group(1)!), commandLine: m.group(2)!),
    ];
  } catch (_) {
    return const [];
  }
}

List<ProcessLine> _lines(String out, String sep) => [
      for (final l in out.split(RegExp(r'\r?\n')))
        if (l.indexOf(sep) case final i when i > 0)
          if (int.tryParse(l.substring(0, i).trim()) case final pid?) (pid: pid, commandLine: l.substring(i + 1)),
    ];

/// Ends the stale probe mpvs of a dead app (at start); the pids it ended.
Future<List<int>> endStaleProbes({ProcessProbe probe = const SystemProcessProbe(), Future<List<ProcessLine>> Function()? list}) async {
  final lines = await (list ?? listMpvProcesses)();
  final stale = staleProbes(lines, pipePrefix: probePipePrefix(), isAlive: probe.isAlive, selfPid: pid);
  final ended = <int>[];
  for (final l in stale) {
    try {
      probe.terminate(l.pid);
      ended.add(l.pid);
    } catch (_) {}
  }
  return ended;
}

/// This user's pipe prefix of the probes (`\.\pipe\ecoframes-show-player-<user>`; elsewhere the socket's start).
String probePipePrefix() => Platform.isWindows ? defaultIpcPath() : '${Directory.systemTemp.path}/ecoframes-show-player';

/// The app's job object (Windows): every probe mpv joins it, and it ends them all when the app's process ends.
abstract final class ProbeJob {
  static int? _job;
  static var _failed = false;

  /// Puts process [childPid] in the job (made on first use); false when Windows refused (the probe then ends only
  /// as before: quit over IPC, else killed by the app). Not on other systems (false).
  static bool adopt(int childPid) {
    if (!Platform.isWindows || _failed) return false;
    final job = _job ?? _make();
    if (job == null) return false;
    final h = w.openProcess(w.processSetQuota | w.processTerminate, 0, childPid);
    if (h == 0) return false;
    try {
      return w.assignProcessToJobObject(job, h) != 0;
    } finally {
      w.closeHandle(h);
    }
  }

  static int? _make() {
    final job = w.createJobObject(nullptr, nullptr);
    if (job == 0) {
      _failed = true;
      return null;
    }
    final info = calloc<Uint8>(w.jobExtendedLimitSize);
    try {
      info.cast<Uint32>()[w.jobLimitFlagsOffset ~/ 4] = w.jobObjectLimitKillOnJobClose;
      if (w.setInformationJobObject(job, w.jobObjectExtendedLimitInformation, info, w.jobExtendedLimitSize) == 0) {
        w.closeHandle(job);
        _failed = true;
        return null;
      }
    } finally {
      calloc.free(info);
    }
    // Never closed: the handle closes with the app's process, and the job then ends its probes.
    return _job = job;
  }
}
