// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.41.0 (P12h) against the real pinned mpv 0.40.0 (C:\tools\mpv, read only) and ffmpeg: a film that plays one
/// track puts it on the first broadcast's channels ([oneTrackGraph]), never where the card's speaker layout would
/// (our Lab test of 2026-10-09: lab_film_16ch.mkv's mono track 1 landed on FC = USB 3 while the names put
/// it on broadcast 1, USB 1). The sound goes to a file (`--ao=pcm`) or nowhere (`--ao=null`), never to a card;
/// `--vo=null`, `--hwdec=no`, every wait polled with a generous bound. Films made here with ffmpeg (two mono tracks,
/// a stereo one, a 16-channel PCM one); the Lab film itself (C:\tools\labfilm, read only) when it is there.
@Tags(['mpv'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'mpv_wait.dart';
import 'mpv_guard.dart';

String? _mpv() {
  final env = Platform.environment['AURACAST_MPV'];
  if (env != null && File(env).existsSync()) return env;
  const pinned = r'C:\tools\mpv-0.40.0\mpv.exe';
  return File(pinned).existsSync() ? pinned : null;
}

final _sep = Platform.pathSeparator;
const _lab = r'C:\tools\labfilm\lab_film_16ch.mkv';

Future<String> _dir() async {
  final root = Platform.environment['AURACAST_BUILD_ROOT'];
  final d = Directory(root != null ? '$root${_sep}media${_sep}player-it-p12h' : '${Directory.systemTemp.path}${_sep}player-it-p12h');
  await d.create(recursive: true);
  return d.resolveSymbolicLinksSync();
}

/// A 5 s film: a picture and two mono FLAC tracks, English 440 Hz (default) and Greek 660 Hz.
Future<String> _monoFilm(String ffmpeg, String dir) async {
  final path = '$dir${_sep}mono2.mkv';
  if (File(path).existsSync()) return path;
  final r = await Process.run(ffmpeg, [
    '-hide_banner', '-loglevel', 'error', '-y', //
    '-f', 'lavfi', '-i', 'testsrc2=size=320x180:rate=25:duration=5',
    '-f', 'lavfi', '-i', 'sine=f=440:r=48000:d=5', '-f', 'lavfi', '-i', 'sine=f=660:r=48000:d=5',
    '-map', '0:v', '-map', '1:a', '-map', '2:a', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p',
    '-c:a', 'flac', '-ac', '1', '-metadata:s:a:0', 'language=eng', '-metadata:s:a:1', 'language=ell', '-disposition:a:0', 'default', path,
  ]);
  if (r.exitCode != 0) throw StateError('ffmpeg mono2.mkv: ${r.stderr}');
  return path;
}

/// A 5 s film with one stereo track: 300 Hz left, 500 Hz right.
Future<String> _stereoFilm(String ffmpeg, String dir) async {
  final path = '$dir${_sep}stereo.mkv';
  if (File(path).existsSync()) return path;
  final r = await Process.run(ffmpeg, [
    '-hide_banner', '-loglevel', 'error', '-y', //
    '-f', 'lavfi', '-i', 'testsrc2=size=320x180:rate=25:duration=5',
    '-f', 'lavfi', '-i', 'sine=f=300:r=48000:d=5', '-f', 'lavfi', '-i', 'sine=f=500:r=48000:d=5',
    '-filter_complex', '[1:a][2:a]amerge=inputs=2[a]', '-map', '0:v', '-map', '[a]',
    '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'flac', path,
  ]);
  if (r.exitCode != 0) throw StateError('ffmpeg stereo.mkv: ${r.stderr}');
  return path;
}

/// A 5 s film with one 16-channel PCM track (laid out for the 16-channel card: plays as it is).
Future<String> _film16(String ffmpeg, String dir) async {
  final path = '$dir${_sep}pcm16.mkv';
  if (File(path).existsSync()) return path;
  final r = await Process.run(ffmpeg, [
    '-hide_banner', '-loglevel', 'error', '-y', //
    '-f', 'lavfi', '-i', 'testsrc2=size=320x180:rate=25:duration=5',
    '-f', 'lavfi', '-i', "aevalsrc=${List.filled(16, '0.1*sin(2*PI*1000*t)').join('|')}:s=48000:d=5",
    '-map', '0:v', '-map', '1:a', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'pcm_s24le', path,
  ]);
  if (r.exitCode != 0) throw StateError('ffmpeg pcm16.mkv: ${r.stderr}');
  return path;
}

/// mpv plays [seconds] of [film] (its audio track [aid], or [graph]) to a [channels]-channel s16 WAV the way a show
/// does (`--audio-channels` = the card's layout); the RMS level (dBFS) of each channel.
Future<List<double>> _levels(String mpv, String ffmpeg, String film, String out,
    {String? graph, int aid = 1, int channels = 16, double seconds = 3}) async {
  if (File(out).existsSync()) File(out).deleteSync();
  final r = await runMpvBounded(mpv, [
    '--no-config', '--vo=null', '--ao=pcm', '--ao-pcm-file=$out', '--audio-channels=${AudioConfig(channels: channels).layout}', '--audio-format=s16', //
    '--audio-samplerate=48000', '--hwdec=no', '--length=$seconds', '--msg-level=all=error',
    if (graph != null) '--lavfi-complex=$graph' else '--aid=$aid', film,
  ], out);
  expect(File(out).existsSync(), isTrue, reason: 'mpv wrote no sound (exit ${r.exitCode}): ${r.stdout} ${r.stderr}');
  final g = StringBuffer('[0:a]channelsplit=channel_layout=${cardLayout(channels)}${[for (var c = 0; c < channels; c++) '[c$c]'].join()}');
  for (var c = 0; c < channels; c++) {
    g.write(';[c$c]astats@s$c=measure_overall=RMS_level:measure_perchannel=none[o$c]');
  }
  g.write(';${[for (var c = 0; c < channels; c++) '[o$c]'].join()}amix=inputs=$channels[o]');
  final a = await Process.run(ffmpeg, ['-hide_banner', '-nostats', '-i', out, '-filter_complex', '$g', '-map', '[o]', '-f', 'null', '-'],
          stderrEncoding: utf8)
      .timeout(const Duration(minutes: 2));
  return [
    for (var c = 0; c < channels; c++)
      () {
        final hit = RegExp('\\[astats@s$c @ [^\\]]+\\] RMS level dB: (-?[\\d.]+|-inf)').firstMatch('${a.stderr}');
        return hit == null || hit[1] == '-inf' ? -200.0 : double.parse(hit[1]!);
      }(),
  ];
}

/// The channels (0-based) of [levels] with sound (above -60 dBFS).
List<int> _loud(List<double> levels) => [for (var c = 0; c < levels.length; c++) if (levels[c] > -60) c];

void main() {
  final mpvPath = _mpv();
  final ffmpeg = findFfmpegTool('ffmpeg');
  final skip = mpvPath == null ? 'the pinned mpv is not installed' : (ffmpeg == null ? 'no ffmpeg' : null);
  late String dir;

  setUpAll(() async {
    if (skip != null) return;
    dir = await _dir();
  });

  test('a mono track on the 16-channel card: as it is on FC = USB 3 (our Lab test); the one-track mapping: USB 1 at its level', () async {
    final film = await _monoFilm(ffmpeg!, dir);
    final asIs = await _levels(mpvPath!, ffmpeg, film, '$dir${_sep}mono-asis.wav');
    expect(_loud(asIs), [2], reason: '$asIs');
    final g = oneTrackGraph(aid: 1, trackChannels: 1, cardChannels: 16, layout: 'mono16');
    final mapped = await _levels(mpvPath, ffmpeg, film, '$dir${_sep}mono-mapped.wav', graph: g);
    expect(_loud(mapped), [0], reason: '$mapped');
    expect(mapped.skip(1).every((db) => db < -120), isTrue, reason: 'digital silence elsewhere: $mapped');
    // a sine at full scale / 8 (ffmpeg's): -21 dBFS RMS, kept (mpv's speaker layout put it on FC 3 dB lower or not)
    expect((mapped[0] - (-21.07)).abs(), lessThan(0.5), reason: '$mapped');
    // the second track (the operator's choice, aid 2) the same way
    final second = await _levels(mpvPath, ffmpeg, film, '$dir${_sep}mono-aid2.wav',
        graph: oneTrackGraph(aid: 2, trackChannels: 1, cardChannels: 16, layout: 'mono16'));
    expect(_loud(second), [0], reason: '$second');
  }, skip: skip, timeout: const Timeout(Duration(minutes: 4)));

  test('the 8-channel card: a mono track on USB 1+2 (pairs) or USB 1 (mono8); a stereo one as (L+R)/2 on USB 1 in mono8', () async {
    final mono = await _monoFilm(ffmpeg!, dir);
    final pairs = await _levels(mpvPath!, ffmpeg, mono, '$dir${_sep}mono-pairs.wav',
        graph: oneTrackGraph(aid: 1, trackChannels: 1, cardChannels: 8, layout: 'pairs'), channels: 8);
    expect(_loud(pairs), [0, 1], reason: '$pairs');
    final stereo = await _stereoFilm(ffmpeg, dir);
    final m8 = await _levels(mpvPath, ffmpeg, stereo, '$dir${_sep}stereo-mono8.wav',
        graph: oneTrackGraph(aid: 1, trackChannels: 2, cardChannels: 8, layout: 'mono8'), channels: 8);
    expect(_loud(m8), [0], reason: '$m8');
    final p8 = await _levels(mpvPath, ffmpeg, stereo, '$dir${_sep}stereo-pairs.wav',
        graph: oneTrackGraph(aid: 1, trackChannels: 2, cardChannels: 8, layout: 'pairs'), channels: 8);
    expect(_loud(p8), [0, 1], reason: '$p8');
  }, skip: skip, timeout: const Timeout(Duration(minutes: 4)));

  test("the Lab film (C:\\tools\\labfilm): track 1's ID tone on USB 1 with the mapping, on USB 3 without", () async {
    final asIs = await _levels(mpvPath!, ffmpeg!, _lab, '$dir${_sep}lab-asis.wav', seconds: 2);
    expect(_loud(asIs), [2], reason: '$asIs');
    final mapped = await _levels(mpvPath, ffmpeg, _lab, '$dir${_sep}lab-mapped.wav',
        graph: oneTrackGraph(aid: 1, trackChannels: 1, cardChannels: 16, layout: 'mono16'), seconds: 2);
    expect(_loud(mapped), [0], reason: '$mapped');
  }, skip: skip ?? (File(_lab).existsSync() ? null : 'the Lab film is not there'), timeout: const Timeout(Duration(minutes: 4)));

  group('the engine with the real mpv', () {
    var runs = 0;
    MpvSupervisor? sup;
    ShowEngine? engine;
    late Directory state;

    tearDown(() async {
      await engine?.dispose();
      await sup?.shutdown();
      sup = null;
      engine = null;
      try {
        await state.delete(recursive: true);
      } catch (_) {}
    });

    Future<void> run(Show show, Future<void> Function(ShowEngine e, MpvIpc ipc) body) async {
      state = await Directory.systemTemp.createTemp('player-it-p12h');
      final e = ShowEngine(show: show);
      final s = MpvSupervisor(mpvPath: mpvPath!, stateDir: state.path, connectTimeout: const Duration(seconds: 15), ipcTimeout: mpvIpcTimeout);
      s.statusStream.listen(e.setEngineStatus);
      s.onConnected = (ipc, reattached) => e.bind(ipc, reattached: reattached);
      engine = e;
      sup = s;
      final run = ++runs;
      final pipe = Platform.isWindows
          ? '\\\\.\\pipe\\ecoframes-show-player-it-p12h-$pid-$run'
          : '${Directory.systemTemp.path}/ecoframes-p12h-$pid-$run.sock';
      await s.start(MpvLaunchConfig(
        ipcPath: pipe,
        logFile: '${state.path}${_sep}mpv.log',
        audio: show.audio,
        projector: show.projector,
        extraArgs: const ['--vo=null', '--hwdec=no'],
      ));
      await until(() => s.ipc != null && s.status.health == EngineHealth.ready, 'mpv');
      await body(e, s.ipc!);
    }

    Future<void> cueAndCheck(ShowEngine e, int index) async {
      await e.cue(index);
      await until(() => e.state.itemIndex == index && (e.state.audioOk || e.state.alarms.isNotEmpty), 'the audio check of item ${index + 1}');
      await until(() => e.state.audioOk || e.state.alarms.any((a) => a.code.startsWith('audio.')), 'the verdict of item ${index + 1}');
    }

    // 0.54.0 (P24): each 16-channel layout (the hall's pair shared, with a copy, none): the real mpv takes its graph
    for (final (way, layout) in [(HallPairWay.none, 'mono16'), (HallPairWay.shared, 'hall16'), (HallPairWay.copy, 'hall16c')]) {
    test('16-channel show ($layout): a mono film gets the mapping for its file only (aid 1, then aid 2); a 16-channel film plays as it is', () async {
      final mono = await _monoFilm(ffmpeg!, dir);
      final pcm16 = await _film16(ffmpeg, dir);
      final show = Show(
        title: 'p12h',
        audio: const AudioConfig(output: AudioOutput.none, channels: 16),
        extra: {
          'hall_line_out': {'pair': way.json}
        },
        projector: const ProjectorConfig(fullscreen: false),
        baseDir: dir,
        items: [
          ShowItem(id: 'en', film: mono, title: 'English'),
          ShowItem(id: 'el', film: mono, title: 'Greek', aid: 2),
          ShowItem(id: 'p16', film: pcm16, title: 'sixteen'),
        ],
      );
      await run(show, (e, ipc) async {
        await cueAndCheck(e, 0);
        expect(e.state.alarms.map((a) => a.en), isEmpty);
        expect(e.state.soundWay, SoundWay.track);
        expect(await pollProperty(ipc, 'lavfi-complex', ready: (v) => v is String && v.isNotEmpty),
            oneTrackGraph(aid: 1, trackChannels: 1, cardChannels: 16, layout: layout));
        await cueAndCheck(e, 1);
        expect(e.state.alarms.map((a) => a.en), isEmpty);
        expect(await pollProperty(ipc, 'lavfi-complex', ready: (v) => v is String && v.startsWith('[aid2]')),
            oneTrackGraph(aid: 2, trackChannels: 1, cardChannels: 16, layout: layout));
        await cueAndCheck(e, 2);
        expect(e.state.alarms.map((a) => a.en), isEmpty);
        // the mapping was the file's own: the next film has none
        expect(await pollProperty(ipc, 'lavfi-complex', ready: (v) => v == ''), '');
        expect(await ipc.get('aid'), 1);
      });
    }, skip: skip, timeout: const Timeout(Duration(minutes: 5)));
    }
  });
}
