// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.54.1 (P25) against the real pinned mpv (C:\tools\mpv, read only): end_action `next` starts the next item at once,
/// with no GO (the design notes of the player "End actions"); `cue_next` only cues it. 0.54.0 on the test bench (2026-11-11, the panel
/// show): a 16-channel WavPack master decodes planar (s32p), the card's output is s32, and the audio check called that
/// "mpv converts the audio", which holds every automatic start; the operator had to press Play for each film. Planar to
/// interleaved is bit for bit (mpv16_test.dart plays the same WavPack master through mpv sample for sample), so the check
/// passes it now. Each case twice: no kit, and against the real tools/api_sim on 127.0.0.1 (the player's own path before
/// a film, BroadcastNamer.prepareFor, with no_kit_profile_write off and on).
///
/// As play_now_mpv_test.dart: `--ao=null`, `--vo=null`, `--hwdec=no`; clips made with ffmpeg in the build root; every
/// wait polled (a busy PC). Skipped without mpv or ffmpeg (and the api_sim cases without api_sim).
@Tags(['mpv'])
library;

import 'dart:async';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import '../fakes/api_sim_process.dart';
import 'mpv_wait.dart';

String? _mpv() {
  final env = Platform.environment['AURACAST_MPV'];
  if (env != null && File(env).existsSync()) return env;
  const pinned = r'C:\tools\mpv-0.40.0\mpv.exe';
  return File(pinned).existsSync() ? pinned : null;
}

final _sep = Platform.pathSeparator;

/// Two 4 s audio-only 16-channel masters as the test bench's: WavPack in MKV (decoded s32p), the sixteen named positions.
Future<String> _media(String ffmpeg) async {
  final root = Platform.environment['AURACAST_BUILD_ROOT'];
  final dir = Directory(root != null ? '$root${_sep}media${_sep}player-it-p25' : '${Directory.systemTemp.path}${_sep}player-it-p25');
  await dir.create(recursive: true);
  for (final (name, hz) in [('m1.mkv', 440), ('m2.mkv', 660)]) {
    final f = File('${dir.path}$_sep$name');
    if (f.existsSync()) continue;
    final expr = List.filled(16, '0.1*sin(2*PI*$hz*t)').join('|');
    final r = await Process.run(ffmpeg, [
      '-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'aevalsrc=exprs=$expr:s=48000:c=0xFFFF:d=4', //
      '-c:a', 'wavpack', '-sample_fmt', 's32p', f.path,
    ]);
    if (r.exitCode != 0) throw StateError('ffmpeg $name: ${r.stderr}');
  }
  final pic = File('${dir.path}${_sep}holding.png');
  if (!pic.existsSync()) {
    final r = await Process.run(
        ffmpeg, ['-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'color=c=0x1F3B6B:s=320x180', '-frames:v', '1', pic.path]);
    if (r.exitCode != 0) throw StateError('ffmpeg holding.png: ${r.stderr}');
  }
  return dir.resolveSymbolicLinksSync();
}

Map<String, Object?> _v(String slot, int usb) => {
      'slot': slot,
      'usb': [usb],
      'role': 'original',
      'language': 'und',
      'stream': 0,
      'channel': usb - 1,
      'status': 'ok',
      'how': 'ok',
      'name': 'Cinema $slot',
      'program_info': '$slot version',
      'el': '',
    };

/// The panel show's items: a confirmed 16-channel master, [first]'s end action, the second holds.
List<ShowItem> _items(EndAction first) => [
      for (final (id, film, end) in [('m1', 'm1.mkv', first), ('m2', 'm2.mkv', EndAction.hold)])
        ShowItem(id: id, film: film, title: 'Master $id', endAction: end, extra: {
          'film_tracks': {
            'confirmed': true,
            'read_by': 'ffprobe+tracks.json',
            'master': true,
            'broadcasts': [_v('INT', 1), _v('EL', 2), _v('AD', 3), _v('KIDS', 4)],
          },
        }),
    ];

void main() {
  final mpvPath = _mpv();
  final ffmpeg = findFfmpegTool('ffmpeg');
  final skip = mpvPath == null ? 'the pinned mpv is not installed' : (ffmpeg == null ? 'no ffmpeg' : null);
  final simSkip = apiSimSkip();
  const t = Timeout(Duration(minutes: 3));

  /// Plays item 1 (a Play with nothing loaded), lets [first] act at its end; returns the events and whether item 2
  /// started. [sim]: the show's kit is that api_sim and the engine's beforeFilmStart is the player's own (the namer).
  Future<List<ShowEvent>> run(EndAction first, {ApiSim? sim, bool handsOff = false}) async {
    final media = await _media(ffmpeg!);
    final state = await Directory.systemTemp.createTemp('player-it-p25');
    final pipe = '\\\\.\\pipe\\ecoframes-show-player-it-p25-$pid-${DateTime.now().microsecondsSinceEpoch}';
    final show = Show(
      title: 'p25',
      audio: const AudioConfig(output: AudioOutput.none, channels: 16),
      projector: const ProjectorConfig(fullscreen: false),
      sync: const SyncConfig(presentationMs: 500, projectorLagMs: 0),
      kitUrl: sim?.base,
      holdingPicture: 'holding.png',
      baseDir: media,
      items: _items(first),
      extra: {if (handsOff) noKitProfileWriteKey: true},
    );
    final engine = ShowEngine(show: show);
    final events = <ShowEvent>[];
    engine.events.listen(events.add);
    final client = sim == null ? null : KitClient(sim.base);
    final control = client == null ? null : KitControl(client, log: (t, d) {});
    final prepared = <String>[];
    if (sim != null) {
      final namer = BroadcastNamer(
          control: () => control, report: (m, {required ok}) {}, log: (t, d) {}, planOf: (s, k) => planSettingsOf(s, k.hub));
      engine.beforeFilmStart = (item, {required play, required arm}) async {
        final hub = await sim.status(client!);
        final view = KitView(configured: true, url: sim.base, online: true, profiles: true, hub: hub, state: 'on_air', onAir: true);
        final r = await namer.prepareFor(item, view, show: engine.show, deadline: DateTime.now().add(const Duration(seconds: 8)));
        prepared.add('${item.id}:${r?.kind.name ?? 'none'}');
      };
    }
    final sup = MpvSupervisor(mpvPath: mpvPath!, stateDir: state.path, connectTimeout: const Duration(seconds: 15), ipcTimeout: mpvIpcTimeout);
    sup.statusStream.listen(engine.setEngineStatus);
    sup.onConnected = (ipc, reattached) => engine.bind(ipc, reattached: reattached);
    Future<void> waitFor(bool Function() cond, String what) async {
      try {
        await until(cond, what);
      } on TimeoutException catch (e) {
        final s = engine.state;
        throw TimeoutException(
            '${e.message}; the engine: ${s.output.name}, item ${s.itemIndex}, playing ${s.filmPlaying}, alarms ${[for (final a in s.alarms) a.en]}; '
            'audio checks ${[for (final x in events.where((x) => x.type == ShowEvent.audioCheck)) x.data['problems']]}',
            e.duration);
      }
    }

    try {
      await sup.start(MpvLaunchConfig(
        ipcPath: pipe,
        logFile: '${state.path}${_sep}mpv.log',
        audio: show.audio,
        projector: show.projector,
        leadMs: 0,
        extraArgs: const ['--vo=null', '--hwdec=no'],
      ));
      await waitFor(() => engine.state.output == Output.holding, 'the holding picture');
      await engine.cue(0, play: true);
      await waitFor(() => events.any((e) => e.type == ShowEvent.started && e.item == 0), 'item 1 started by its Play');
      await waitFor(() => events.any((e) => e.type == ShowEvent.ended && e.item == 0), 'item 1 ended');
      if (first == EndAction.next) {
        await waitFor(() => events.any((e) => e.type == ShowEvent.started && e.item == 1), 'item 2 started with no GO');
      } else {
        await waitFor(() => events.any((e) => e.type == ShowEvent.audioCheck && e.item == 1), "item 2's audio check");
        // (time for a start that should not come)
        await Future<void>.delayed(const Duration(seconds: 2));
      }
      if (sim != null) expect(prepared, contains(startsWith('m2:')), reason: 'the player prepared Inclusia before item 2');
      return events;
    } finally {
      await sup.shutdown();
      await engine.dispose();
      client?.close();
      await control?.dispose();
      try {
        await state.delete(recursive: true);
      } catch (_) {}
    }
  }

  void passes(List<ShowEvent> events) {
    final checks = events.where((e) => e.type == ShowEvent.audioCheck).toList();
    expect(checks, isNotEmpty);
    for (final c in checks) {
      expect(c.data['problems'], isEmpty, reason: 'planar to interleaved is bit for bit, not a conversion');
    }
  }

  group('end_action next, no kit', () {
    test('item 2 starts at once, with no GO; the s32p master passes the audio check', () async {
      final ev = await run(EndAction.next);
      passes(ev);
      final ended = ev.indexWhere((e) => e.type == ShowEvent.ended && e.item == 0);
      expect(ev.indexWhere((e) => e.type == ShowEvent.started && e.item == 1), greaterThan(ended));
    }, timeout: t);

    test('cue_next only cues item 2 (unchanged)', () async {
      final ev = await run(EndAction.cueNext);
      passes(ev);
      expect(ev.any((e) => e.type == ShowEvent.cued && e.item == 1), isTrue);
      expect(ev.any((e) => e.type == ShowEvent.started && e.item == 1), isFalse);
    }, timeout: t);
  }, skip: skip);

  group('end_action next against api_sim (127.0.0.1)', () {
    for (final handsOff in [false, true]) {
      test('no_kit_profile_write ${handsOff ? 'on' : 'off'}: item 2 starts at once, with no GO', () async {
        final sim = await ApiSim.start(['--channels', '16', '--no-pin', '--scenario', 'idle']);
        try {
          final ev = await run(EndAction.next, sim: sim, handsOff: handsOff);
          passes(ev);
          expect(ev.any((e) => e.type == ShowEvent.started && e.item == 1), isTrue);
        } finally {
          await sim.stop();
        }
      }, timeout: t);
    }
  }, skip: skip ?? (simSkip == false ? null : simSkip));
}
