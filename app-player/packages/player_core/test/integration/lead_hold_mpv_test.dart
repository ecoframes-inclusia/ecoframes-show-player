// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.8 (2026-11-26: "the lost word at the beginning of spot not fixed (the sound start later)")
/// against the real pinned mpv: with a lead of 800 ms the sound starts at the item's start point (mpv's `audio-pts`
/// before the play, without the buffer: under 0.3 s; before 0.57.8 about 0.64 = the lead's 0.8 s dropped) while the
/// first frame stays (time-pos held for most of the lead), then picture and sound run with the lead. Covered: a stereo
/// film (the one-track graph set after the load), a 4-channel film started by itself in a run, an in point, the armed
/// GO with a holding picture. `--ao=null` (timed), `--vo=null`: what reaches Inclusia is the hub check's. Skipped
/// without mpv or ffmpeg.
@Tags(['mpv'])
library;

import 'dart:async';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'mpv_wait.dart';

String? _mpv() {
  final env = Platform.environment['AURACAST_MPV'];
  if (env != null && File(env).existsSync()) return env;
  const pinned = r'C:\tools\mpv-0.40.0\mpv.exe';
  return File(pinned).existsSync() ? pinned : null;
}

String? _ffmpeg() {
  const p = r'C:\Program Files\ffmpeg\bin\ffmpeg.exe';
  return File(p).existsSync() ? p : null;
}

final _sep = Platform.pathSeparator;

Future<void> _until(bool Function() ok, String what, {Duration within = const Duration(seconds: 30)}) async {
  final sw = Stopwatch()..start();
  while (!ok()) {
    if (sw.elapsed > within) fail('waited ${within.inSeconds} s for $what');
    await Future<void>.delayed(const Duration(milliseconds: 15));
  }
}

double? _d(Object? v) => v is num ? v.toDouble() : null;

typedef _Row = ({int ms, double? audio, double? pos});

/// mpv's audio-pts and time-pos every ~20 ms for [span].
Future<List<_Row>> _trace(MpvIpc ipc, Duration span) async {
  final rows = <_Row>[];
  final sw = Stopwatch()..start();
  while (sw.elapsed < span) {
    rows.add((ms: sw.elapsedMilliseconds, audio: _d(await ipc.tryGet('audio-pts')), pos: _d(await ipc.tryGet('time-pos'))));
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  return rows;
}

/// How long the picture stayed at [at] while the sound ran (ms of the trace).
int _heldMs(List<_Row> rows, double at) {
  final held = rows.where((r) => r.pos != null && r.pos! <= at + 0.001 && r.audio != null).toList();
  if (held.length < 2) return 0;
  return held.last.ms - held.first.ms;
}

void main() {
  final mpvPath = _mpv();
  final ffmpeg = _ffmpeg();
  final skip = mpvPath == null ? 'the pinned mpv is not installed' : (ffmpeg == null ? 'no ffmpeg' : false);
  late Directory media;

  setUpAll(() async {
    if (skip != false) return;
    final root = Platform.environment['AURACAST_BUILD_ROOT'];
    media = Directory(root != null ? '$root${_sep}media${_sep}player-lead' : '${Directory.systemTemp.path}${_sep}player-lead');
    await media.create(recursive: true);
    // beeps of 50 ms every 0.5 s from 0: a lost start is a missing first beep
    const beeps = '0.5*sin(2*PI*1000*t)*lt(mod(t\\,0.5)\\,0.05)';
    for (final (name, pan) in [('stereo.mkv', 'stereo|c0=c0|c1=c0'), ('quad.mkv', 'quad|c0=c0|c1=c0|c2=c0|c3=c0')]) {
      final f = File('${media.path}$_sep$name');
      if (f.existsSync()) continue;
      final r = await Process.run(ffmpeg!, [
        '-hide_banner', '-loglevel', 'error', '-y', //
        '-f', 'lavfi', '-i', 'testsrc2=size=320x180:rate=25:duration=4',
        '-f', 'lavfi', '-i', 'aevalsrc=$beeps:s=48000:d=4',
        '-filter_complex', '[1:a]pan=$pan[a]',
        '-map', '0:v', '-map', '[a]', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p',
        '-c:a', 'flac', '-sample_fmt', 's16', f.path,
      ]);
      if (r.exitCode != 0) fail('ffmpeg $name: ${r.stderr}');
    }
    final png = File('${media.path}${_sep}holding.png');
    if (!png.existsSync()) {
      final r = await Process.run(ffmpeg!, ['-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'color=c=navy:s=320x180', '-frames:v', '1', png.path]);
      if (r.exitCode != 0) fail('ffmpeg holding.png: ${r.stderr}');
    }
  });

  Future<void> withEngine(List<ShowItem> items, Future<void> Function(ShowEngine e, MpvIpc ipc) body) async {
    final state = await Directory.systemTemp.createTemp('player-lead-state');
    final show = Show(
      title: 'lead',
      audio: const AudioConfig(output: AudioOutput.none, channels: 4),
      projector: const ProjectorConfig(fullscreen: false),
      sync: const SyncConfig(presentationMs: 800),
      holdingPicture: 'holding.png',
      baseDir: media.resolveSymbolicLinksSync(),
      items: items,
    );
    final cfg = MpvLaunchConfig(
      ipcPath: '\\\\.\\pipe\\ecoframes-show-player-lead-$pid-${DateTime.now().microsecondsSinceEpoch}',
      logFile: '${state.path}${_sep}mpv.log',
      audio: show.audio,
      projector: show.projector,
      leadMs: 800,
      extraArgs: const ['--vo=null', '--hwdec=no'],
    );
    final e = ShowEngine(show: show, subtitles: SubtitlePreparer(cacheDir: '${state.path}${_sep}subs'));
    final sup = MpvSupervisor(mpvPath: mpvPath!, stateDir: state.path, connectTimeout: const Duration(seconds: 15), ipcTimeout: mpvIpcTimeout);
    sup.statusStream.listen(e.setEngineStatus);
    sup.onConnected = (ipc, reattached) => e.bind(ipc, reattached: reattached);
    try {
      await sup.start(cfg);
      await _until(() => sup.ipc != null && e.state.engine.health == EngineHealth.ready, 'mpv');
      await body(e, sup.ipc!);
    } finally {
      await sup.shutdown();
      await e.dispose();
      try {
        await state.delete(recursive: true);
      } catch (_) {}
    }
  }

  Future<void> loaded(ShowEngine e, int item) async {
    final events = <ShowEvent>[];
    final sub = e.events.listen(events.add);
    try {
      await _until(() => e.state.itemIndex == item && e.state.duration != null, 'item $item loaded');
      await _until(() => e.state.audioOk || events.any((x) => x.type == ShowEvent.audioCheck), 'the audio check', within: const Duration(seconds: 10));
    } finally {
      await sub.cancel();
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }

  test('a stereo film (one-track graph) from 0, then a 4-channel film started by itself: both sounds from 0, held', () async {
    await withEngine(const [
      ShowItem(id: 'a', film: 'stereo.mkv', endAction: EndAction.next),
      ShowItem(id: 'b', film: 'quad.mkv', endAction: EndAction.hold),
    ], (e, ipc) async {
      await e.cue(0);
      await loaded(e, 0);
      final before = _d(await ipc.tryGet('audio-pts'))!;
      expect(await ipc.tryGet('vf'), isNotEmpty, reason: 'the hold\'s filter on the file');
      expect(before, lessThan(0.3), reason: 'the sound starts at 0 (0.64 before 0.57.8: 0.8 s dropped)');
      await e.play();
      final a = await _trace(ipc, const Duration(milliseconds: 2200));
      print('a: before play audio-pts $before; held ${_heldMs(a, 0)} ms; last ${a.last}');
      expect(_heldMs(a, 0), greaterThan(450), reason: 'the first frame stays while the sound runs');
      expect(a.last.audio! - a.last.pos!, inInclusiveRange(0.5, 1.0), reason: 'then the lead (0.8 s less the output\'s buffer)');
      expect(e.state.position, greaterThan(0.5));
      // the run: b starts by itself
      await _until(() => e.state.itemIndex == 1 && !e.state.paused, 'b started by itself');
      final b = await _trace(ipc, const Duration(milliseconds: 1600));
      print('b: held ${_heldMs(b, 0)} ms; first ${b.first}; last ${b.last}');
      expect(_heldMs(b, 0), greaterThan(300), reason: 'b\'s first frame stays too (its sound from 0)');
      expect(b.last.audio! - b.last.pos!, inInclusiveRange(0.5, 1.0));
    });
  }, skip: skip, timeout: const Timeout(Duration(seconds: 120)));

  test('an in point: the sound from the in point, the picture held there; the position never shows less', () async {
    await withEngine(const [ShowItem(id: 'c', film: 'stereo.mkv', endAction: EndAction.hold, inS: 1.5)], (e, ipc) async {
      await e.cue(0);
      await loaded(e, 0);
      final before = _d(await ipc.tryGet('audio-pts'))!;
      expect(before, inInclusiveRange(1.2, 1.8), reason: 'the sound starts at 1.5 (less the buffer), not 2.3');
      expect(e.state.position, 1.5);
      final positions = <double>[];
      final sub = e.states.listen((s) => positions.add(s.position));
      await e.play();
      final c = await _trace(ipc, const Duration(milliseconds: 1800));
      await sub.cancel();
      final heldAt = c.first.pos!;
      print('c: before play audio-pts $before; held ${_heldMs(c, heldAt)} ms at $heldAt; last ${c.last}');
      expect(heldAt, inInclusiveRange(0.65, 0.76), reason: 'mpv holds the in point''s frame at 1.5 less the lead (0.72 measured: the lead less the lag)');
      expect(_heldMs(c, heldAt), greaterThan(450), reason: 'the in point''s frame stays while the sound runs from 1.5');
      expect(positions.where((p) => p < 1.5), isEmpty, reason: 'the operator sees 1.5, never 0.7');
      expect(c.last.audio! - c.last.pos!, inInclusiveRange(0.5, 1.0));
    });
  }, skip: skip, timeout: const Timeout(Duration(seconds: 120)));

  test('armed with the holding picture, then GO: the sound from 0, the film\'s first frame held', () async {
    await withEngine(const [ShowItem(id: 'a', film: 'stereo.mkv', endAction: EndAction.hold)], (e, ipc) async {
      await e.arm(0);
      await loaded(e, 0);
      expect(await ipc.tryGet('vf'), anyOf(isNull, isEmpty), reason: 'no filter on the holding picture');
      await e.go();
      final g = await _trace(ipc, const Duration(milliseconds: 2000));
      print('go: held ${_heldMs(g, 0)} ms; first ${g.first}; last ${g.last}');
      expect(g.first.audio, lessThan(0.4), reason: 'before 0.57.8 the picture started 0.6 s in and the sound later');
      expect(_heldMs(g, 0), greaterThan(300));
      expect(g.last.audio! - g.last.pos!, inInclusiveRange(0.5, 1.0));
    });
  }, skip: skip, timeout: const Timeout(Duration(seconds: 120)));
}
