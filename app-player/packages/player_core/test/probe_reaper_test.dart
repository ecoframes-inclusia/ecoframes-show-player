// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.47.0 (P13, a request of 2026-10-26): a probe mpv never outlives its app: the stale ones of a dead app
/// found by their pipe (only ours, never the show's mpv, the source viewer's or another user's), ended at start; and
/// on Windows the job object ends a probe when its app ends (a real child process).
library;

import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

class FakeProbe implements ProcessProbe {
  FakeProbe(this.alive);

  final Set<int> alive;
  final ended = <int>[];

  @override
  bool isAlive(int pid) => alive.contains(pid);

  @override
  void terminate(int pid) => ended.add(pid);
}

void main() {
  const prefix = r'\.\pipe\ecoframes-show-player-alex';
  const mpv = r'"C:\tools\mpv-0.40.0\mpv.exe" --no-config --idle=yes --vo=null --ao=null --terminal=no --pause=yes';
  final lines = <ProcessLine>[
    // our find: the app 27024 is gone, its probe runs since 2026-10-24
    (pid: 9001, commandLine: '$mpv --audio-display=no --ytdl=no --input-ipc-server=$prefix-probe-27024'),
    // a film reader's probe of the same dead app
    (pid: 9002, commandLine: '$mpv --demuxer=lavf --input-ipc-server=$prefix-tracks-27024-1761500000000000'),
    // the running app's own probe
    (pid: 9003, commandLine: '$mpv --input-ipc-server=$prefix-probe-500'),
    // a probe of another app that still runs
    (pid: 9004, commandLine: '$mpv --input-ipc-server=$prefix-probe-600'),
    // the show's own mpv (detached on purpose), the source viewer's, another user's probe
    (pid: 9005, commandLine: '$mpv --input-ipc-server=$prefix'),
    (pid: 9006, commandLine: r'mpv.exe --input-ipc-server=\.\pipe\ecoframes-show-player-source-alex'),
    (pid: 9007, commandLine: r'mpv.exe --input-ipc-server=\.\pipe\ecoframes-show-player-kyriakos-probe-27024'),
    // not an mpv of ours at all
    (pid: 9008, commandLine: r'mpv.exe C:\films\a.mkv'),
  ];

  test('only the probes of a dead app of this user are stale', () {
    final stale = staleProbes(lines, pipePrefix: prefix, isAlive: {500, 600}.contains, selfPid: 500);
    expect([for (final l in stale) l.pid], [9001, 9002]);
  });

  test('the running app never ends its own probes, even if its pid were reported dead', () {
    final stale = staleProbes(lines, pipePrefix: prefix, isAlive: (_) => false, selfPid: 500);
    expect([for (final l in stale) l.pid], [9001, 9002, 9004]);
  });

  test('endStaleProbes ends exactly the stale ones', () async {
    final probe = FakeProbe({pid, 600});
    final mine = [
      for (final l in lines) (pid: l.pid, commandLine: l.commandLine.replaceAll(prefix, probePipePrefix()).replaceAll('-probe-500', '-probe-$pid')),
    ];
    final ended = await endStaleProbes(probe: probe, list: () async => mine);
    expect(ended, [9001, 9002]);
    expect(probe.ended, [9001, 9002]);
  });

  test('the system lists its mpv processes (each with a pid and its command line)', () async {
    final l = await listMpvProcesses();
    for (final x in l) {
      expect(x.pid, greaterThan(0));
    }
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('a probe in the job ends when its app ends (Windows)', () async {
    final dart = Platform.resolvedExecutable;
    Future<int> child(List<String> extra) async {
      final r = await Process.run(dart, ['run', 'test/tools/probe_job_child.dart', ...extra]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
      final parts = '${r.stdout}'.trim().split(RegExp(r'\s+'));
      return int.parse(parts[parts.length - 2]);
    }

    const probe = SystemProcessProbe();
    final inJob = await child([]);
    final sw = Stopwatch()..start();
    while (probe.isAlive(inJob) && sw.elapsed < const Duration(seconds: 5)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(probe.isAlive(inJob), isFalse, reason: 'the job ends the child when its app exits');

    // Without the job the child outlives the app (what we saw): it is ended here by hand.
    final loose = await child(['--no-job']);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(probe.isAlive(loose), isTrue);
    probe.terminate(loose);
  }, skip: Platform.isWindows ? false : 'the job object is Windows only', timeout: const Timeout(Duration(minutes: 2)));
}
