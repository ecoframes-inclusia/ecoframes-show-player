// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.1 (I, I5) against the real pinned mpv 0.40.0 (C:\tools\mpv, read only) and ffmpeg: a film with idle places plays
/// its own channels exactly as before, and each idle place carries its ident looped by amovie, also from a point inside
/// the film (a seek never reaches the ident: amovie has its own clock). mono8: the phone places after the film's four
/// Auracast versions (anullsrc places); hall16: an Auracast place filled with the Original (its chain replaced, what it
/// read taken by anullsink: the graph stays whole).
///
/// The sound goes to a file (`--ao=pcm`), never to a card; `--vo=null`, `--hwdec=no`.
@Tags(['mpv'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import '../tracks_support.dart';
import 'mpv_guard.dart';

String? _mpv() {
  final env = Platform.environment['AURACAST_MPV'];
  if (env != null && File(env).existsSync()) return env;
  const pinned = r'C:\tools\mpv-0.40.0\mpv.exe';
  return File(pinned).existsSync() ? pinned : null;
}

final _sep = Platform.pathSeparator;

Future<String> _dir() async {
  final root = Platform.environment['AURACAST_BUILD_ROOT'];
  final d = Directory(root != null ? '$root${_sep}media${_sep}player-it-idents' : '${Directory.systemTemp.path}${_sep}player-it-idents');
  await d.create(recursive: true);
  return d.resolveSymbolicLinksSync();
}

/// A 6 s film with four tagged versions (300, 400, 500, 600 Hz), stereo FLAC.
Future<String> _fourFilm(String ffmpeg, String dir) async {
  final path = '$dir${_sep}four.mkv';
  if (File(path).existsSync()) return path;
  const tracks = [
    (300, 'eng', 'Original version', 'default+original'),
    (400, 'ell', 'Ελληνικά - μεταγλώττιση', 'dub'),
    (500, 'ell', 'Ακουστική περιγραφή', 'visual_impaired'),
    (600, 'ell', 'Καθαροί διάλογοι για βαρήκοους', 'hearing_impaired'),
  ];
  final r = await Process.run(ffmpeg, [
    '-hide_banner', '-loglevel', 'error', '-y', //
    '-f', 'lavfi', '-i', 'testsrc2=size=320x180:rate=25:duration=6',
    for (final t in tracks) ...['-f', 'lavfi', '-i', 'sine=f=${t.$1}:r=48000:d=6'],
    '-map', '0:v', for (var i = 1; i <= tracks.length; i++) ...['-map', '$i:a'],
    '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'flac', '-ac', '2',
    for (final (i, t) in tracks.indexed) ...[
      '-metadata:s:a:$i', 'language=${t.$2}', '-metadata:s:a:$i', 'title=${t.$3}', '-disposition:a:$i', t.$4,
    ],
    path,
  ]);
  if (r.exitCode != 0) throw StateError('ffmpeg four.mkv: ${r.stderr}');
  return path;
}

/// The ident file: a 2 s loop of a 900 Hz tone (mono 48 kHz), in a folder with a space in its name.
String _identFile(String dir) {
  final d = Directory('$dir${_sep}ident cache')..createSync(recursive: true);
  final path = '${d.path}${_sep}ecoframes-ident-test.wav';
  final x = Float64List.fromList([for (var i = 0; i < 96000; i++) 0.25 * math.sin(2 * math.pi * 900 * i / 48000)]);
  File(path).writeAsBytesSync(wav16(toPcm16(x)));
  return path;
}

/// mpv plays [seconds] of [film] from [start] with [graph] into a s16 WAV; per USB channel the level of each tone.
Future<List<Map<int, double>>> _levels(String mpv, String ffmpeg, String film, String graph, List<int> tones, String out,
    {double seconds = 3, double start = 0, int channels = 8}) async {
  if (File(out).existsSync()) File(out).deleteSync();
  final r = await runMpvBounded(mpv, [
    '--no-config', '--vo=null', '--ao=pcm', '--ao-pcm-file=$out', //
    '--audio-channels=${channels == 16 ? const AudioConfig(channels: 16).layout : cardLayout(channels)}', '--audio-format=s16',
    '--audio-samplerate=48000', '--hwdec=no', '--start=$start', '--length=$seconds', '--msg-level=all=error',
    // a still (the holding picture) lasts as long as asked: the idents' looping amovie never ends by itself
    '--image-display-duration=$seconds', '--lavfi-complex=$graph', film,
  ], out, maxBytes: 64 << 20, limit: const Duration(seconds: 60));
  expect(File(out).existsSync(), isTrue, reason: 'mpv wrote no sound (exit ${r.exitCode}): ${r.stdout} ${r.stderr}');
  final levels = <Map<int, double>>[];
  for (var c = 0; c < channels; c++) {
    final n = tones.length;
    final g = StringBuffer('[0:a]pan=mono|c0=c$c,asplit=$n${[for (var i = 0; i < n; i++) '[s$i]'].join()}');
    for (var i = 0; i < n; i++) {
      g.write(';[s$i]bandpass=f=${tones[i]}:width_type=q:w=20,astats@f$i=measure_overall=RMS_level:measure_perchannel=none[o$i]');
    }
    g.write(';${[for (var i = 0; i < n; i++) '[o$i]'].join()}amix=inputs=$n[o]');
    final a = await Process.run(ffmpeg, ['-hide_banner', '-nostats', '-i', out, '-filter_complex', '$g', '-map', '[o]', '-f', 'null', '-'],
            stderrEncoding: utf8)
        .timeout(const Duration(minutes: 2));
    final m = <int, double>{};
    for (var i = 0; i < n; i++) {
      final hit = RegExp('\\[astats@f$i @ [^\\]]+\\] RMS level dB: (-?[\\d.]+|-inf)').firstMatch('${a.stderr}');
      m[tones[i]] = hit == null || hit[1] == '-inf' ? -200 : double.parse(hit[1]!);
    }
    levels.add(m);
  }
  return levels;
}

/// The gain (dB) of [_levels]' band-pass at [center] (Q 20) for a tone of [tone] Hz.
double _leakDb(int tone, int center) {
  final x = tone / center, d = 20 * (x - 1 / x);
  return -10 * math.log(1 + d * d) / math.ln10;
}

List<int> _loudest(List<Map<int, double>> levels) => [
      for (final m in levels) (m.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key,
    ];

void main() {
  final mpvPath = _mpv();
  final ffmpeg = findFfmpegTool('ffmpeg');
  final ffprobe = findFfmpegTool('ffprobe');
  final skip = mpvPath == null ? 'the pinned mpv is not installed' : (ffmpeg == null || ffprobe == null ? 'no ffmpeg/ffprobe' : null);
  final rules = repoRules();
  late String dir;
  late FilmTrackReader reader;

  setUpAll(() async {
    if (skip != null) return;
    dir = await _dir();
    reader = FilmTrackReader(rules: rules, ffprobe: ffprobe, ffmpeg: ffmpeg);
  });

  /// The record of [film] planned live in [layout] from [choices] (audio index, Auracast or not), as the show keeps it.
  Future<Map<String, Object?>> record(String film, String layout, int channels, List<(int, bool)> choices) async {
    final res = await reader.read(film, sidecars: false);
    final p = buildProposal(film, res, rules, channels: channels, layout: layout, hall: 'ell');
    final pl = livePlan(res, rules,
        channels: channels,
        hall: 'ell',
        layout: layout,
        choice: livePositions([for (final (i, aur) in choices) (track: res.audio[i], auracast: aur)], layout: layout));
    expect(pl.live, isNotNull, reason: '${pl.versions.map((v) => v.refusal).toList()}');
    final c = FilmTracksChoice(
        proposal: p,
        confirmed: true,
        names: {for (final v in pl.versions) if (v.broadcast != null) v.slot: v.broadcast!},
        play: SoundWay.live,
        playBy: 'operator',
        livePlan: pl);
    final raw = <String, Object?>{'id': 'x', 'film': film};
    raw.addAll(filmTracksChanges(raw, c, size: 1));
    return (raw['film_tracks']! as Map).cast<String, Object?>();
  }

  test('mono8: the film\'s four versions on USB 1..4 as before, the ident on the idle phone places, also after a seek', () async {
    final film = await _fourFilm(ffmpeg!, dir);
    final now = await record(film, 'mono8', 8, [(0, true), (1, true), (2, true), (3, true)]);
    final later = await record(film, 'mono8', 8, [(0, true), (1, true), (2, true), (3, true), (0, false), (1, false), (2, false), (3, false)]);
    final show = Show(audio: const AudioConfig(output: AudioOutput.hub, channels: 8), items: [
      ShowItem(id: 'now', film: film, extra: {'film_tracks': now}),
      ShowItem(id: 'later', film: film, extra: {'film_tracks': later}),
    ]);
    final places = identPlacesOf(show, 0, now);
    expect([for (final p in places) p.usb], [5, 6, 7, 8]);
    final ident = _identFile(dir);
    final laid = withIdents(now, places, {for (final p in places) p.key: ident});
    final graph = (laid['live']! as Map)['lavfi_complex'] as String;
    const tones = [300, 400, 500, 600, 900];
    for (final start in [0.0, 2.5]) {
      final lv = await _levels(mpvPath!, ffmpeg, film, graph, tones, '$dir${_sep}mono8-$start.wav', start: start);
      expect(_loudest(lv), [300, 400, 500, 600, 900, 900, 900, 900], reason: 'from $start s: $lv');
      // the film's own channels carry no ident: their 900 Hz band holds only their own tone's leak through the
      // band-pass (Q 20: 300 Hz is 34.5 dB down at 900, 500 Hz 27.9 dB), at most 6 dB over that
      for (var c = 0; c < 4; c++) {
        expect(lv[c][900]!, lessThan(lv[c][tones[c]]! + _leakDb(tones[c], 900) + 6), reason: 'USB ${c + 1}: ${lv[c]}');
      }
    }
    // the film's own versions are at the level they had without idents
    final plain = await _levels(mpvPath!, ffmpeg, film, (now['live']! as Map)['lavfi_complex'] as String, tones, '$dir${_sep}mono8-plain.wav');
    final withI = await _levels(mpvPath, ffmpeg, film, graph, tones, '$dir${_sep}mono8-again.wav');
    for (var c = 0; c < 4; c++) {
      final t = tones[c];
      expect(withI[c][t]!, closeTo(plain[c][t]!, 0.2), reason: 'USB ${c + 1}');
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 6)));

  test('between films: the holding picture (a still) plays the idents graph alone, every place but USB 1 its ident (P)', () async {
    final film = await _fourFilm(ffmpeg!, dir);
    final a = await record(film, 'mono8', 8, [(0, true), (1, true)]);
    final b = await record(film, 'mono8', 8, [(0, true), (1, true), (2, true), (3, true), (0, false)]);
    final show = Show(audio: const AudioConfig(output: AudioOutput.hub, channels: 8), items: [
      ShowItem(id: 'a', film: film, extra: {'film_tracks': a}),
      ShowItem(id: 'b', film: film, extra: {'film_tracks': b}),
    ]);
    final between = identPlacesBetween(show, 0)!;
    // 0.57.3 (P): every mono place of the layout, never USB 1 outside the hall layouts (the hall's line out may play it)
    expect([for (final p in between.places) p.usb], [2, 3, 4, 5, 6, 7, 8]);
    final ident = _identFile(dir);
    final graph = holdingIdentGraph(between.layout, between.places, {for (final p in between.places) p.key: ident})!;
    final png = '$dir${_sep}holding.png';
    if (!File(png).existsSync()) {
      final r = await Process.run(ffmpeg, ['-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'color=c=navy:s=320x180', '-frames:v', '1', png]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
    }
    // (with --ao=pcm the looping idents on a still never end, --length or not: the app plays them in real time for as
    // long as the picture holds; here the graph's output is trimmed to the seconds measured)
    expect(graph, endsWith('[ao]'));
    final timed = '${graph.substring(0, graph.length - 4)},atrim=end=3[ao]';
    final lv = await _levels(mpvPath!, ffmpeg, png, timed, const [900], '$dir${_sep}holding-idents.wav');
    for (var c = 0; c < 8; c++) {
      if (c > 0) {
        expect(lv[c][900]!, greaterThan(-30), reason: 'USB ${c + 1}: $lv');
      } else {
        expect(lv[c][900]!, lessThan(-80), reason: 'USB ${c + 1}: $lv');
      }
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 4)));

  test("hall16: an Auracast place filled with the Original carries the ident instead; the hall's pair and the versions as before",
      () async {
    final film = await _fourFilm(ffmpeg!, dir);
    // now: the Original (hall pair + broadcast 1) and the dub; broadcasts 3 and 4 filled with the Original
    final now = await record(film, 'hall16', 16, [(0, true), (1, true)]);
    final later = await record(film, 'hall16', 16, [(0, true), (1, true), (2, true), (3, true)]);
    final show = Show(audio: const AudioConfig(output: AudioOutput.hub, channels: 16), items: [
      ShowItem(id: 'now', film: film, extra: {'film_tracks': now}),
      ShowItem(id: 'later', film: film, extra: {'film_tracks': later}),
    ]);
    final places = identPlacesOf(show, 0, now);
    expect(places.where((p) => p.auracast), isNotEmpty, reason: 'the filled Auracast places: ${[for (final p in places) p.usb]}');
    // 0.57.3 (P): every place the film does not use, the phones' too (USB 3..16 but its own)
    expect(places.length, greaterThan(10));
    final ident = _identFile(dir);
    final laid = withIdents(now, places, {for (final p in places) p.key: ident});
    final graph = (laid['live']! as Map)['lavfi_complex'] as String;
    const tones = [300, 400, 500, 600, 900];
    final lv = await _levels(mpvPath!, ffmpeg, film, graph, tones, '$dir${_sep}hall16-idents.wav', channels: 16);
    final loud = _loudest(lv);
    expect(loud.take(2), [300, 300], reason: "the hall's pair: $lv");
    for (final p in places) {
      expect(loud[p.usb - 1], 900, reason: 'USB ${p.usb}: ${lv[p.usb - 1]}');
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 6)));
}
