// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.19.0 (P11h) against the real pinned mpv (C:\tools\mpv, read only), never the hub's card (the kit is
/// on air on this LAN): `--ao=null`, `--vo=null`. A radio stream served by this test over HTTP on
/// 127.0.0.1 (an MP3 made with ffmpeg, sent at its own pace; no internet): in the hall on every
/// channel of the 4-channel card at its level with the holding picture as its picture; the stream
/// dropped by the server and asked again quietly; a local folder played track after track; the fade
/// before a film is cued, and the film's bit-for-bit audio check passing after it (volume 100 again);
/// the intermission's own music playing after a film held at its end (a check: not paused); the laptop
/// player's own mpv. Skipped without mpv or ffmpeg.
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
  if (File(p).existsSync()) return p;
  try {
    return Process.runSync('ffmpeg', ['-version']).exitCode == 0 ? 'ffmpeg' : null;
  } catch (_) {
    return null;
  }
}

final _sep = Platform.pathSeparator;

Future<String> _media(String ffmpeg) async {
  final root = Platform.environment['AURACAST_BUILD_ROOT'];
  final dir = Directory(root != null ? '$root${_sep}media${_sep}player-it-p11h' : '${Directory.systemTemp.path}${_sep}player-it-p11h');
  await dir.create(recursive: true);
  Future<void> make(String name, List<String> args) async {
    final f = File('${dir.path}$_sep$name');
    if (f.existsSync()) return;
    await f.parent.create(recursive: true);
    final r = await Process.run(ffmpeg, ['-hide_banner', '-loglevel', 'error', '-y', ...args, f.path]);
    if (r.exitCode != 0) throw StateError('ffmpeg $name: ${r.stderr}');
  }

  // A 12 s film in the masters' format: 25 fps, quad s16 48 kHz FLAC; it ends held (keep-open).
  await make('film.mkv', [
    '-f', 'lavfi', '-i', 'testsrc2=size=320x180:rate=25:duration=4', //
    '-f', 'lavfi', '-i', 'sine=frequency=440:sample_rate=48000:duration=4',
    '-filter_complex', '[1:a]pan=quad|c0=c0|c1=c0|c2=c0|c3=c0[a]',
    '-map', '0:v', '-map', '[a]', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'flac', '-sample_fmt', 's16',
  ]);
  // The radio: 60 s of stereo MP3 at 128 kbit/s, 44.1 kHz (as most streams).
  await make('radio.mp3', [
    '-f', 'lavfi', '-i', 'sine=frequency=330:sample_rate=44100:duration=60', //
    '-f', 'lavfi', '-i', 'sine=frequency=550:sample_rate=44100:duration=60',
    '-filter_complex', '[0:a][1:a]amerge=inputs=2[a]', '-map', '[a]', '-c:a', 'libmp3lame', '-b:a', '128k',
  ]);
  // A local folder of two 3 s tracks.
  await make('folder${_sep}01 first.ogg', ['-f', 'lavfi', '-i', 'sine=frequency=262:sample_rate=48000:duration=3', '-c:a', 'libvorbis']);
  await make('folder${_sep}02 second.mp3', ['-f', 'lavfi', '-i', 'sine=frequency=392:sample_rate=44100:duration=3', '-c:a', 'libmp3lame']);
  await make('music.flac', ['-f', 'lavfi', '-i', 'sine=frequency=300:sample_rate=44100:duration=30', '-ac', '2']);
  await make('holding.png', ['-f', 'lavfi', '-i', 'color=c=0x1F3B6B:s=320x180', '-frames:v', '1']);
  await make('ecoframes-intermission-it.png', ['-f', 'lavfi', '-i', 'color=c=0x101A2E:s=320x180', '-frames:v', '1']);
  return dir.resolveSymbolicLinksSync();
}

Future<void> _until(bool Function() cond, String what) => until(cond, what);

/// The test's radio station: /live.mp3 sends the MP3 at about its own rate (a live stream). [cutAll]
/// ends the streams that play (the station dropped it); while [down], new connections get 503.
class _Radio {
  _Radio(this.mp3);

  final List<int> mp3;
  late HttpServer server;
  int connections = 0;
  int refused = 0;
  /// Every stream that plays ends when this changes (the station dropped them).
  int generation = 0;
  bool down = false;

  void cutAll() => generation++;

  String get url => 'http://127.0.0.1:${server.port}/live.mp3';

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final r = req.response;
      if (req.uri.path != '/live.mp3') {
        r.statusCode = 404;
        await r.close();
        return;
      }
      if (down) {
        refused++;
        r.statusCode = 503;
        await r.close();
        return;
      }
      connections++;
      r.headers.contentType = ContentType('audio', 'mpeg');
      r.headers.set('icy-name', 'EcoFrames test radio');
      r.headers.set('icy-br', '128');
      r.bufferOutput = false;
      const chunk = 4000; // 0.25 s at 128 kbit/s
      var sent = 0;
      final gen = generation;
      try {
        // A head start (as a station's burst), then real time.
        for (var off = 0; off < mp3.length; off += chunk) {
          if (gen != generation) break;
          r.add(mp3.sublist(off, off + chunk > mp3.length ? mp3.length : off + chunk));
          await r.flush();
          sent += chunk;
          if (sent > 64000) await Future<void>.delayed(const Duration(milliseconds: 240));
        }
        await r.close();
      } catch (_) {
        // the player went away
      }
    });
  }

  Future<void> stop() => server.close(force: true);
}

void main() {
  final mpvPath = _mpv();
  final ffmpeg = _ffmpeg();
  final skip = mpvPath == null ? 'the pinned mpv is not installed' : (ffmpeg == null ? 'no ffmpeg' : false);

  late String media;
  late Directory state;
  late _Radio radio;
  final pipe = Platform.isWindows
      ? '\\\\.\\pipe\\ecoframes-show-player-it-p11h-$pid'
      : '${Directory.systemTemp.path}/ecoframes-show-player-it-p11h-$pid.sock';
  MpvSupervisor? sup;
  late ShowEngine engine;
  var now = DateTime.utc(2026, 10, 4, 20);
  final events = <ShowEvent>[];

  MpvIpc ipc() => sup!.ipc!;
  Future<num?> prop(String name) async {
    final v = await ipc().tryGet(name);
    return v is num ? v : null;
  }

  Future<Map<Object?, Object?>?> outParams() => pollMap(ipc(), 'audio-out-params');

  Future<double> timePos() async => (await prop('time-pos'))?.toDouble() ?? 0;

  /// mpv's time once it passed [t] (polled: a loaded PC plays a stream late, not wrong).
  Future<double> timePast(double t) async =>
      ((await pollProperty(ipc(), 'time-pos', ready: (v) => v is num && v > t)) as num?)?.toDouble() ?? 0;

  MusicCue radioCue({MusicCue? fallback}) => MusicCue(
      entryId: 'radio', name: 'Test radio', genre: 'ambient', kind: MusicKind.stream, tracks: [radio.url], licence: 'test', fallback: fallback);

  Future<MusicCue> folderCue() async {
    final e = MusicEntry(id: 'folder', name: 'Folder', genres: const ['jazz'], kind: MusicKind.folder, location: 'folder', licence: 'test');
    final t = await musicTracks(e, media);
    return MusicCue.of(e, t.files);
  }

  setUpAll(() async {
    if (skip != false) return;
    media = await _media(ffmpeg!);
    state = await Directory.systemTemp.createTemp('player-it-p11h');
    radio = _Radio(File('$media${_sep}radio.mp3').readAsBytesSync());
    await radio.start();
    final show = Show(
      title: 'p11h',
      audio: const AudioConfig(output: AudioOutput.none, channels: 4),
      projector: const ProjectorConfig(fullscreen: false),
      holdingPicture: 'holding.png',
      baseDir: media,
      items: [
        const ShowItem(id: 'film', film: 'film.mkv', title: 'Film'),
        const ShowItem(id: 'part1', film: 'film.mkv', title: 'Part 1', endAction: EndAction.next),
        ShowItem.intermissionItem(id: 'inter', config: const IntermissionConfig(lengthS: 120, music: 'music.flac', musicVolume: 70)),
        const ShowItem(id: 'part2', film: 'film.mkv', title: 'Part 2'),
      ],
    );
    engine = ShowEngine(show: show, clock: () => now)
      ..musicRetryDelays = const [Duration(milliseconds: 500), Duration(seconds: 1), Duration(seconds: 1)]
      ..intermissionSlide = ((next) async => '$media${_sep}ecoframes-intermission-it.png');
    engine.events.listen(events.add);
    final s = MpvSupervisor(mpvPath: mpvPath!, stateDir: state.path, connectTimeout: const Duration(seconds: 15), ipcTimeout: mpvIpcTimeout);
    s.statusStream.listen(engine.setEngineStatus);
    s.onConnected = (ipc, reattached) => engine.bind(ipc, reattached: reattached);
    sup = s;
    await s.start(MpvLaunchConfig(
      ipcPath: pipe,
      logFile: '${state.path}${_sep}mpv.log',
      audio: show.audio,
      projector: show.projector,
      extraArgs: const ['--vo=null'],
    ));
    await _until(() => engine.state.output == Output.holding, 'the holding picture');
  });

  tearDownAll(() async {
    if (skip != false) return;
    await sup?.shutdown();
    await engine.dispose();
    await radio.stop();
    try {
      await state.delete(recursive: true);
    } catch (_) {}
  });

  test('the radio in the hall: every channel of the 4-channel card at its level, the holding picture as its picture, playing', () async {
    final probe = await probeStream(radio.url);
    expect(probe.ok, isTrue, reason: probe.msg.en);
    expect(probe.name, 'EcoFrames test radio');
    await engine.playMusic(radioCue(), volume: 60);
    final out = await outParams();
    expect(out?['channels'], 'quad');
    expect(out?['channel-count'], 4);
    expect(out?['samplerate'], 48000);
    expect(out?['format'], 's16');
    expect('${await ipc().tryGet('af')}', contains('pan=quad'));
    expect(await prop('volume'), 60);
    expect(await ipc().tryGet('pause'), false);
    expect(await ipc().tryGet('current-tracks/video/albumart'), isTrue, reason: 'the holding picture is the picture');
    final t0 = await timePos();
    expect(await timePast(t0 + 0.8), greaterThan(t0 + 0.8), reason: 'the stream plays');
    expect(engine.state.music!.status, MusicStatus.playing);
    expect(engine.state.output, Output.holding);
  }, skip: skip);

  test('the stream drops (the server cuts it): asked again quietly and heard again; the log has the reconnection, no alarm', () async {
    expect(engine.state.music?.status, MusicStatus.playing);
    final before = radio.connections;
    // The station drops the stream and is down for a moment (new connections refused).
    radio.down = true;
    radio.cutAll();
    addTearDown(() => radio.down = false);
    await _until(() => engine.state.music?.status == MusicStatus.reconnecting, 'the reconnection');
    // The holding picture waits with it (shown alone: no idle, no black).
    var held = false;
    await untilAsync(() async {
      held = '${await ipc().tryGet('path')}'.endsWith('holding.png');
      return held || engine.state.music?.status == MusicStatus.playing;
    }, 'the holding picture or the stream again');
    expect(held || engine.state.music?.status == MusicStatus.playing, isTrue, reason: 'the holding picture waits with it');
    expect(await ipc().tryGet('idle-active'), false);
    await _until(() => radio.refused > 0, 'a try refused by the station');
    radio.down = false;
    await _until(() => engine.state.music?.status == MusicStatus.playing && radio.connections > before, 'heard again');
    final rec = events.where((e) => e.type == ShowEvent.music && e.data['event'] == 'reconnect').toList();
    expect(rec, isNotEmpty);
    expect(events.any((e) => e.type == ShowEvent.music && e.data['event'] == 'reconnected'), isTrue);
    expect(engine.state.alarms, isEmpty);
    print('reconnections: ${rec.map((e) => '${e.data['attempt']}:${e.data['why']}').join(' ')}');
    await engine.stopMusic(fade: false);
  }, skip: skip);

  test('a local folder: one track after the other on the card', () async {
    final cue = await folderCue();
    expect(cue.tracks.map(trackTitle), ['01 first', '02 second']);
    await engine.playMusic(cue, volume: 50);
    expect((await outParams())?['channels'], 'quad');
    await _until(() => engine.state.music?.trackName == '02 second', 'the second track');
    // (the engine names the track when it asks; mpv loads it in its own time: polled, P11m)
    expect(await pollProperty(ipc(), 'path', ready: (p) => '$p'.endsWith('02 second.mp3')), endsWith('02 second.mp3'));
    await _until(() => engine.state.music?.trackName == '01 first', 'the first again');
  }, skip: skip);

  test('a film cued: the music fades out first, then the film; its audio check passes bit for bit (volume 100 again)', () async {
    expect(engine.state.music, isNotNull);
    final samples = <num>[];
    final f = engine.cue(0);
    while (engine.state.music != null) {
      final v = await prop('volume');
      if (v != null) samples.add(v);
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    await f;
    await _until(() => engine.state.audioOk, 'the film\'s audio check');
    expect(samples.any((v) => v > 0 && v < 50), isTrue, reason: 'it faded: $samples');
    expect(await prop('volume'), 100);
    expect('${await ipc().tryGet('af')}', anyOf('[]', ''));
    expect(engine.state.alarms, isEmpty);
    expect(events.lastWhere((e) => e.type == ShowEvent.music).data['how'], 'film');
    await engine.stopToBlack();
  }, skip: skip);

  test('the intermission\'s own music plays after a film held at its end (checked: mpv does not keep the film\'s pause)', () async {
    await engine.cue(1, play: true);
    await _until(() => engine.state.intermission != null, 'the intermission after part 1');
    await _until(() => engine.state.output == Output.holding, 'its music');
    // (polled: the engine's state changes when it asks, mpv loads in its own time; P11m)
    expect(await pollProperty(ipc(), 'path', ready: (p) => '$p'.endsWith('music.flac')), endsWith('music.flac'));
    expect(await pollProperty(ipc(), 'pause', ready: (p) => p == false), false, reason: 'the house music plays, not paused');
    final t0 = await timePos();
    expect(await timePast(t0 + 0.4), greaterThan(t0 + 0.4));
    await engine.stopToBlack();
  }, skip: skip);

  test('the laptop player: its own mpv, no sound device (the test) and no window, plays the radio and stops', () async {
    final musicPipe = Platform.isWindows
        ? '\\\\.\\pipe\\ecoframes-show-player-it-p11h-music-$pid'
        : '${Directory.systemTemp.path}/ecoframes-show-player-it-p11h-music-$pid.sock';
    final lines = <Map<String, Object?>>[];
    // 0.24.0 (our loaded gate of 2026-10-05): no hardware decoding, normal priority (the app's
    // below normal lets a build on every core starve it), mpv's answers given the
    // tests' bound, and a read that times out on a busy PC is read again (polled, never one shot).
    final p = MusicPreview(
        mpvPath: mpvPath!,
        answerTimeout: mpvIpcTimeout,
        connectTimeout: mpvReadyTimeout,
        launch: () => MusicPreviewLaunch(ipcPath: musicPipe, logFile: '${state.path}${_sep}mpv-music.log', extraArgs: const ['--hwdec=no', '--priority=normal']))
      ..log = (t, d) => lines.add(d);
    Future<Object?> read(String property, {bool Function(Object? v)? ready}) async {
      Object? v;
      await untilAsync(() async {
        try {
          v = await p.read(property);
        } on MpvTimeout {
          return false;
        }
        return ready == null ? v != null : ready(v);
      }, 'the laptop player\'s $property');
      return v;
    }

    try {
      await p.play(radioCue(), volume: 40);
      await _until(() => p.view != null, 'the laptop player');
      num? pos;
      pos = await read('time-pos', ready: (v) => v is num && v > 1) as num?;
      expect(pos, isNotNull, reason: 'the radio plays on the laptop player');
      expect(await read('current-ao'), 'null');
      expect(await read('volume'), 40);
      expect(p.pid, isNot(await ipc().tryGet('pid')), reason: 'not the projector\'s mpv');
      await p.stop();
      expect(p.view, isNull);
      expect(lines.last['how'], 'operator');
    } finally {
      await p.dispose();
    }
  }, skip: skip);
}
