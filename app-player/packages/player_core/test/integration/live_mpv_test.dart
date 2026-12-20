// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// P11p (ADR-0019 point 4) against the real pinned mpv 0.40.0 (C:\tools\mpv, read only) and ffmpeg:
/// media's live graph, built by the player's port of tracks.py, puts each chosen version on its USB
/// pair while mpv plays the delivery file itself, with the gains to the film's level; the engine loads
/// it, its audio check accepts it and the state says which way each film plays (a live film, a
/// prepare_film master, one track on every broadcast).
///
/// P11q (ADR-0019 points 2 and 3): the mono8 layout, eight mono versions on the 8-channel card: the
/// operator's choice of which versions also go to Auracast (USB 1..4) and which to the phones only
/// (USB 5..8), each on its own channel in mpv's output; the engine plays it in a mono8 show.
///
/// The sound goes to a file (`--ao=pcm`) or nowhere (`--ao=null`), never to a card; `--vo=null` and
/// `--hwdec=no` (P11o: no d3d11 setup stall on a busy PC); every wait is polled with a generous bound.
/// Films: a 3-version film made here with ffmpeg (300, 400 at -6 dB and 500 Hz), and on D: (read only,
/// skipped without the USB drive) media's t1_full_tags.mkv (a tone per version: 220, 277, 330, 392,
/// 440, 523 Hz), IETF's test5.mkv and the three prepared masters (t1_full_tags, t1_easy, t1_hi).
@Tags(['mpv'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import '../tracks_support.dart';
import 'mpv_wait.dart';
import 'mpv_guard.dart';

String? _mpv() {
  final env = Platform.environment['AURACAST_MPV'];
  if (env != null && File(env).existsSync()) return env;
  const pinned = r'C:\tools\mpv-0.40.0\mpv.exe';
  return File(pinned).existsSync() ? pinned : null;
}

final _sep = Platform.pathSeparator;
const _t1 = r'D:\test-films\synthetic\t1_full_tags.mkv';
const _test5 = r'D:\test-films\downloads\ietf-test5.mkv';
/// The prepared masters (prepare_film -Auto, rules 1.1: an older tracks.json is read as before).
const _masters = [
  r'D:\test-films\prepared\t1_full_tags_8ch.mkv',
  r'D:\test-films\prepared\t1_easy_8ch.mkv',
  r'D:\test-films\prepared\t1_hi_8ch.mkv',
];

/// The tones of media's t1 versions (make_test_films.py ROLES).
const _t1Tones = {'original': 220, 'dub': 277, 'ad': 330, 'kids': 392, 'hoh': 440, 'easy': 523};

Future<String> _dir() async {
  final root = Platform.environment['AURACAST_BUILD_ROOT'];
  final d = Directory(root != null ? '$root${_sep}media${_sep}player-it-p11p' : '${Directory.systemTemp.path}${_sep}player-it-p11p');
  await d.create(recursive: true);
  return d.resolveSymbolicLinksSync();
}

/// A 6 s film with six tagged versions (P11q): the original (300 Hz), a Greek dub (400), an AD (500),
/// kids (600), clear dialogue (700) and a French dub (800 Hz), stereo FLAC.
Future<String> _sixFilm(String ffmpeg, String dir) async {
  final path = '$dir${_sep}six.mkv';
  if (File(path).existsSync()) return path;
  const tracks = [
    (300, 'eng', 'Original version', 'default+original'),
    (400, 'ell', 'Ελληνικά - μεταγλώττιση', 'dub'),
    (500, 'ell', 'Ακουστική περιγραφή', 'visual_impaired'),
    (600, 'ell', 'Παιδική εκδοχή', '0'),
    (700, 'ell', 'Καθαροί διάλογοι για βαρήκοους', 'hearing_impaired'),
    (800, 'fra', 'Version française', 'dub'),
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
  if (r.exitCode != 0) throw StateError('ffmpeg six.mkv: ${r.stderr}');
  return path;
}

/// A 6 s film with three tagged versions: the original (300 Hz), a Greek dub 6 dB under it (400 Hz)
/// and an audio description (500 Hz), stereo FLAC.
Future<String> _threeFilm(String ffmpeg, String dir) async {
  final path = '$dir${_sep}three.mkv';
  if (File(path).existsSync()) return path;
  final r = await Process.run(ffmpeg, [
    '-hide_banner', '-loglevel', 'error', '-y', //
    '-f', 'lavfi', '-i', 'testsrc2=size=320x180:rate=25:duration=6',
    for (final (hz, db) in [(300, 0), (400, -6), (500, 0)]) ...['-f', 'lavfi', '-i', 'sine=f=$hz:r=48000:d=6,volume=${db}dB'],
    '-map', '0:v', '-map', '1:a', '-map', '2:a', '-map', '3:a',
    '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'flac', '-ac', '2',
    '-metadata:s:a:0', 'language=eng', '-metadata:s:a:0', 'title=Original version', '-disposition:a:0', 'default+original',
    '-metadata:s:a:1', 'language=ell', '-metadata:s:a:1', 'title=Ελληνικά - μεταγλώττιση', '-disposition:a:1', 'dub',
    '-metadata:s:a:2', 'language=ell', '-metadata:s:a:2', 'title=Ακουστική περιγραφή', '-disposition:a:2', 'visual_impaired',
    path,
  ]);
  if (r.exitCode != 0) throw StateError('ffmpeg three.mkv: ${r.stderr}');
  return path;
}

/// mpv plays [seconds] of [film] with [graph] into a 7.1 s16 WAV; per USB channel (1..8) the level
/// (dBFS RMS) of each tone in [tones] there.
Future<List<Map<int, double>>> _levels(String mpv, String ffmpeg, String film, String graph, List<int> tones, String out,
    {double seconds = 4, int channels = 8}) async {
  if (File(out).existsSync()) File(out).deleteSync();
  final r = await runMpvBounded(mpv, [
    '--no-config', '--vo=null', '--ao=pcm', '--ao-pcm-file=$out', '--audio-channels=${channels == 16 ? const AudioConfig(channels: 16).layout : cardLayout(channels)}', '--audio-format=s16', //
    '--audio-samplerate=48000', '--hwdec=no', '--length=$seconds', '--msg-level=all=error', '--lavfi-complex=$graph', film,
  ], out);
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

/// The loudest of [tones] on each USB channel.
List<int> _loudest(List<Map<int, double>> levels) => [
      for (final m in levels) (m.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key,
    ];

void main() {
  final mpvPath = _mpv();
  final ffmpeg = findFfmpegTool('ffmpeg');
  final ffprobe = findFfmpegTool('ffprobe');
  final skip = mpvPath == null ? 'the pinned mpv is not installed' : (ffmpeg == null || ffprobe == null ? 'no ffmpeg/ffprobe' : null);
  final haveD = File(_t1).existsSync();
  final dSkip = skip ?? (haveD ? null : 'the test set on D: is not there (USB drive)');
  final rules = repoRules();
  late String dir;
  late FilmTrackReader reader;

  setUpAll(() async {
    if (skip != null) return;
    dir = await _dir();
    reader = FilmTrackReader(rules: rules, ffprobe: ffprobe, ffmpeg: ffmpeg);
  });

  /// [film] read, proposed and planned live on the 8-channel card ([choice]: audio indexes for the
  /// four broadcasts, null = the original again; absent = the proposal's), measured with ffmpeg and
  /// the gains to the film's level applied.
  Future<(FilmRecognition, FilmTracksProposal, TrackPlan)> plan(String film, {List<int?>? choice, int channels = 8}) async {
    final res = await reader.read(film, sidecars: false);
    final p = buildProposal(film, res, rules, channels: channels);
    final picks = choice != null
        ? [for (final c in choice) c == null ? null : res.audio[c]]
        : [
            for (final b in p.broadcasts)
              b.stream == null ? null : res.audio.firstWhere((t) => t.stream == b.stream && t.channel == b.channel),
          ];
    final bare = livePlan(res, rules, channels: channels, hall: 'ell', choice: picks, gains: false);
    expect(bare.live, isNotNull, reason: '$film: ${bare.versions.map((v) => v.refusal).toList()}');
    final log = await measureLoudnessLog(ffmpeg!, bare, rules, timeout: const Duration(minutes: 5));
    applyLoudnessLog(bare, rules, log!);
    return (res, p, livePlan(res, rules, channels: channels, hall: 'ell', choice: picks, measured: measuredByTrack(bare)));
  }

  /// P11q: [film] planned live in the mono8 layout from the operator's [choices] (indexes into its
  /// audio tracks, Auracast or not), or the proposal's own versions (the four broadcasts, then its
  /// phone-only ones).
  Future<(FilmRecognition, FilmTracksProposal, TrackPlan)> planMono8(String film, {List<(int, bool)>? choices}) async {
    final res = await reader.read(film, sidecars: false);
    final p = buildProposal(film, res, rules, channels: 8, layout: 'mono8');
    RecognisedTrack? of(BroadcastProposal b) => b.stream == null ? null : res.audio.firstWhere((t) => t.stream == b.stream && t.channel == b.channel);
    final picks = choices != null
        ? [for (final (i, aur) in choices) (track: res.audio[i], auracast: aur)]
        : [for (final b in p.broadcasts) (track: of(b), auracast: true), for (final b in p.phones) (track: of(b), auracast: false)];
    final pl = livePlan(res, rules, channels: 8, hall: 'ell', layout: 'mono8', choice: livePositions(picks, layout: 'mono8'));
    expect(pl.live, isNotNull, reason: '$film: ${pl.versions.map((v) => v.refusal).toList()}');
    return (res, p, pl);
  }

  test('mono8 (P11q): six versions made here, four on Auracast and two to the phones only, each on its own channel', () async {
    final film = await _sixFilm(ffmpeg!, dir);
    const tones = [300, 400, 500, 600, 700, 800];
    // the operator's choice: the French and the clear dialogue to the phones, the four others on Auracast
    final (_, _, pl) = await planMono8(film, choices: [(0, true), (5, false), (1, true), (2, true), (4, false), (3, true)]);
    expect((pl.usbLayout, pl.live!.audioChannels), ('mono8', '7.1'));
    expect([for (final v in pl.versions) (v.n, v.auracast)], [(1, true), (2, true), (3, true), (4, true), (5, false), (6, false)]);
    final lv = await _levels(mpvPath!, ffmpeg, film, pl.live!.lavfiComplex, tones, '$dir${_sep}six-mono8.wav');
    expect(_loudest(lv).take(6), [300, 400, 500, 600, 800, 700], reason: '$lv');
    // USB 7 and 8 carry nothing
    for (final c in [6, 7]) {
      expect(lv[c].values.every((db) => db < -80), isTrue, reason: 'USB ${c + 1}: ${lv[c]}');
    }
    // every version alone on its channel: the other tones (through the band-pass) at least 12 dB under it
    for (var c = 0; c < 6; c++) {
      final top = lv[c].values.reduce((a, b) => a > b ? a : b);
      expect(lv[c].values.where((db) => db > top - 12).length, 1, reason: 'USB ${c + 1}: ${lv[c]}');
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 4)));

  // 0.54.0 (P24): the hall's own pair on the 16-channel card through the real mpv: the Original (300 Hz) on USB 1+2;
  // shared: the others from USB 3; with the copy: the Original again on USB 3 and the others from USB 4
  for (final layout in ['hall16', 'hall16c']) {
    test('$layout (P24): the Original in stereo on USB 1+2 for the hall, each other version on its own channel', () async {
      final film = await _sixFilm(ffmpeg!, dir);
      const tones = [300, 400, 500, 600, 700, 800];
      final res = await reader.read(film, sidecars: false);
      final pl = livePlan(res, rules,
          channels: 16,
          hall: 'ell',
          layout: layout,
          choice: livePositions([
            for (final i in [0, 1, 2, 3]) (track: res.audio[i], auracast: true),
            for (final i in [4, 5]) (track: res.audio[i], auracast: false),
          ], layout: layout));
      expect(pl.live, isNotNull, reason: '${pl.versions.map((v) => v.refusal).toList()}');
      final lv = await _levels(mpvPath!, ffmpeg, film, pl.live!.lavfiComplex, tones, '$dir$_sep$layout.wav', channels: 16);
      final copy = layout == 'hall16c';
      final want = [300, 300, if (copy) 300, 400, 500, 600, 700, 800];
      expect(_loudest(lv).take(want.length), want, reason: '$lv');
      for (var c = want.length; c < 16; c++) {
        expect(lv[c].values.every((db) => db < -80), isTrue, reason: 'USB ${c + 1}: ${lv[c]}');
      }
    }, skip: skip, timeout: const Timeout(Duration(minutes: 4)));
  }

  test("D: media's t1 in mono8: the proposal's four on Auracast and its clear dialogue and easy version to the phones", () async {
    final (_, p, pl) = await planMono8(_t1);
    expect([for (final b in p.broadcasts) b.role], ['original', 'dub', 'ad', 'kids']);
    expect([for (final b in p.phones) b.role], ['hoh', 'easy']);
    final tones = _t1Tones.values.toList();
    final lv = await _levels(mpvPath!, ffmpeg!, _t1, pl.live!.lavfiComplex, tones, '$dir${_sep}t1-mono8.wav');
    expect(_loudest(lv).take(6), [220, 277, 330, 392, 440, 523], reason: '$lv');
    expect(lv[7].values.every((db) => db < -80), isTrue, reason: '${lv[7]}');
  }, skip: dSkip, timeout: const Timeout(Duration(minutes: 4)));

  test('a film made here: each version on its pair, the dub raised to the film\'s level, the original again on 7+8', () async {
    final film = await _threeFilm(ffmpeg!, dir);
    final (_, _, pl) = await plan(film);
    expect([for (final v in pl.versions) v.track?.role], ['original', 'dub', 'ad', 'original']);
    expect((pl.versions[1].gainDb! - 6.0).abs(), lessThanOrEqualTo(0.5));
    final lv = await _levels(mpvPath!, ffmpeg, film, pl.live!.lavfiComplex, const [300, 400, 500], '$dir${_sep}three-live.wav');
    expect(_loudest(lv), [300, 300, 400, 400, 500, 500, 300, 300], reason: '$lv');
    // the dub (6 dB under in the file) plays at the original's level
    expect((lv[2][400]! - lv[0][300]!).abs(), lessThanOrEqualTo(1.0), reason: '$lv');
    // any version to any broadcast: the AD on 3+4, the dub on 5+6, the AD again on 7+8
    final (_, _, moved) = await plan(film, choice: [0, 2, 1, 2]);
    final mv = await _levels(mpvPath, ffmpeg, film, moved.live!.lavfiComplex, const [300, 400, 500], '$dir${_sep}three-moved.wav');
    expect(_loudest(mv), [300, 300, 500, 500, 400, 400, 500, 500], reason: '$mv');
    // the 4-channel card: each version mixed to mono on its own channel, in quad
    final (_, _, quad) = await plan(film, channels: 4);
    expect((quad.usbLayout, quad.live!.audioChannels), ('mono4', 'quad'));
    final qv = await _levels(mpvPath, ffmpeg, film, quad.live!.lavfiComplex, const [300, 400, 500], '$dir${_sep}three-quad.wav', channels: 4);
    expect(_loudest(qv), [300, 400, 500, 300], reason: '$qv');
    expect((qv[1][400]! - qv[0][300]!).abs(), lessThanOrEqualTo(1.0), reason: '$qv');
  }, skip: skip, timeout: const Timeout(Duration(minutes: 6)));

  test("D: media's t1: the proposal's four versions on their pairs, then any version anywhere", () async {
    final (res, p, pl) = await plan(_t1);
    expect([for (final b in p.broadcasts) b.role], ['original', 'dub', 'ad', 'kids']);
    final tones = _t1Tones.values.toList();
    final lv = await _levels(mpvPath!, ffmpeg!, _t1, pl.live!.lavfiComplex, tones, '$dir${_sep}t1-live.wav');
    expect(_loudest(lv), [220, 220, 277, 277, 330, 330, 392, 392], reason: '$lv');
    final hoh = res.audio.indexWhere((t) => t.role == 'hoh'), easy = res.audio.indexWhere((t) => t.role == 'easy');
    final ad = res.audio.indexWhere((t) => t.role == 'ad');
    final (_, _, moved) = await plan(_t1, choice: [0, hoh, easy, ad]);
    final mv = await _levels(mpvPath, ffmpeg, _t1, moved.live!.lavfiComplex, tones, '$dir${_sep}t1-moved.wav');
    expect(_loudest(mv), [220, 220, 440, 440, 523, 523, 330, 330], reason: '$mv');
  }, skip: dSkip, timeout: const Timeout(Duration(minutes: 8)));

  group('the engine with the real mpv', () {
    var runs = 0;
    MpvSupervisor? sup;
    ShowEngine? engine;
    late Directory state;

    tearDown(() async {
      if (Platform.environment['P11P_DEBUG'] == '1') {
        final log = File('${state.path}${_sep}mpv.log');
        // ignore: avoid_print
        if (log.existsSync()) {
          final lines = log.readAsLinesSync().where((l) => !l.contains('][d][')).toList();
          print(lines.sublist(lines.length > 120 ? lines.length - 120 : 0).join('\n'));
        }
      }
      // the engine first (it lets go of mpv), then mpv
      await engine?.dispose();
      await sup?.shutdown();
      sup = null;
      engine = null;
      try {
        await state.delete(recursive: true);
      } catch (_) {}
    });

    /// The item for [film], confirmed: a live plan ([live]) or as read (a master: its tracks.json).
    Future<ShowItem> item(String id, String film, {bool live = true}) async {
      final Map<String, Object?> changes;
      if (live) {
        final (_, p, pl) = await plan(film);
        changes = filmTracksChanges({'id': id, 'film': film},
            FilmTracksChoice(proposal: p, confirmed: true, play: SoundWay.live, livePlan: pl, measured: const {}),
            size: File(film).lengthSync());
      } else {
        final res = await reader.read(film, sidecars: false);
        final p = buildProposal(film, res, rules, master: MasterTracks.besideFilm(film), channels: 8);
        changes = filmTracksChanges({'id': id, 'film': film}, FilmTracksChoice(proposal: p, confirmed: true), size: File(film).lengthSync());
      }
      return ShowItem(id: id, film: film, title: id, extra: {'film_tracks': changes['film_tracks']});
    }

    Future<void> run(List<ShowItem> items, Future<void> Function(ShowEngine e, MpvIpc ipc) body, {String? layout}) async {
      state = await Directory.systemTemp.createTemp('player-it-p11p');
      final show = Show(
        title: 'p11p',
        audio: const AudioConfig(output: AudioOutput.none, channels: 8),
        projector: const ProjectorConfig(fullscreen: false),
        baseDir: dir,
        items: items,
        extra: {usbLayoutKey: ?layout},
      );
      final e = ShowEngine(show: show);
      final s = MpvSupervisor(mpvPath: mpvPath!, stateDir: state.path, connectTimeout: const Duration(seconds: 15), ipcTimeout: mpvIpcTimeout);
      s.statusStream.listen(e.setEngineStatus);
      s.onConnected = (ipc, reattached) => e.bind(ipc, reattached: reattached);
      engine = e;
      sup = s;
      // a pipe of its own per run: the mpv of the run before may still be closing its own
      final run = ++runs;
      final pipe = Platform.isWindows
          ? '\\\\.\\pipe\\ecoframes-show-player-it-p11p-$pid-$run'
          : '${Directory.systemTemp.path}/ecoframes-p11p-$pid-$run.sock';
      await s.start(MpvLaunchConfig(
        ipcPath: pipe,
        logFile: '${state.path}${_sep}mpv.log',
        audio: show.audio,
        projector: show.projector,
        leadMs: 0,
        extraArgs: const ['--vo=null', '--hwdec=no'],
      ));
      await until(() => s.ipc != null && s.status.health == EngineHealth.ready, 'mpv');
      await body(e, s.ipc!);
    }

    Future<void> cueAndCheck(ShowEngine e, int index) async {
      await e.cue(index);
      await until(() => e.state.itemIndex == index && (e.state.audioOk || e.state.alarms.isNotEmpty), 'the audio check of item ${index + 1}');
      // the check may still be running when an alarm of the load shows: wait for its verdict
      await until(() => e.state.audioOk || e.state.alarms.any((a) => a.code.startsWith('audio.')), 'the verdict of item ${index + 1}');
    }

    test('a live film plays with its graph and passes the audio check; another plays one track', () async {
      final film = await _threeFilm(ffmpeg!, dir);
      final live = await item('three-live', film);
      await run([live, ShowItem(id: 'three-track', film: film, title: 'one track')], (e, ipc) async {
        await cueAndCheck(e, 0);
        expect(e.state.alarms.map((a) => a.en), isEmpty);
        expect(e.state.soundWay, SoundWay.live);
        expect(await pollProperty(ipc, 'lavfi-complex', ready: (v) => v is String && v.isNotEmpty), FilmTracksRecord.of(live)!.live!.graph);
        final inp = await pollMap(ipc, 'audio-params');
        expect((inp!['channels'], inp['format']), ('7.1', 'float'));
        await cueAndCheck(e, 1);
        expect(e.state.soundWay, SoundWay.track);
        // 0.41.0 (P12h): its stereo track 1 on USB 1+2 only (the one-track mapping, this file's own)
        expect(await pollProperty(ipc, 'lavfi-complex', ready: (v) => v is String && v.isNotEmpty),
            oneTrackGraph(aid: 1, trackChannels: 2, cardChannels: 8, layout: 'pairs'));
        expect(e.state.alarms.map((a) => a.en), isEmpty);
        // and the live film again: its own graph, not the one-track mapping
        await cueAndCheck(e, 0);
        expect(await pollProperty(ipc, 'lavfi-complex', ready: (v) => v is String && !v.startsWith('[aid1]aformat=sample_fmts=fltp:channel_layouts=stereo,aresample')),
            FilmTracksRecord.of(live)!.live!.graph);
      });
    }, skip: skip, timeout: const Timeout(Duration(minutes: 6)));

    test('mono8 (P11q): a show of eight mono versions plays the live film with its graph; the audio check passes; the names name the phone-only streams', () async {
      final film = await _sixFilm(ffmpeg!, dir);
      final (_, p, pl) = await planMono8(film, choices: [(0, true), (1, true), (2, true), (3, true), (4, false), (5, false)]);
      final changes = filmTracksChanges({'id': 'six', 'film': film}, FilmTracksChoice(proposal: p, confirmed: true, play: SoundWay.live, livePlan: pl),
          size: File(film).lengthSync());
      final six = ShowItem(id: 'six', film: film, title: 'six', extra: {'film_tracks': changes['film_tracks']});
      await run([six], (e, ipc) async {
        await cueAndCheck(e, 0);
        expect(e.state.alarms.map((a) => a.en), isEmpty);
        expect(e.state.soundWay, SoundWay.live);
        expect(await pollProperty(ipc, 'lavfi-complex', ready: (v) => v is String && v.isNotEmpty), pl.live!.lavfiComplex);
        final inp = await pollMap(ipc, 'audio-params');
        expect((inp!['channels'], inp['format']), ('7.1', 'float'));
      }, layout: 'mono8');
      final f = filmNamesOf(six, fileSize: File(film).lengthSync());
      expect([for (final s in f.slots) (s.usbChannel, s.auracast)], [(0, true), (1, true), (2, true), (3, true), (4, false), (5, false)]);
    }, skip: skip, timeout: const Timeout(Duration(minutes: 4)));

    test("D: t1 and IETF's test5 live, the prepared masters as masters: every audio check passes, the names follow", () async {
      final items = [
        await item('t1', _t1),
        await item('test5', _test5),
        for (final (k, m) in _masters.indexed) await item('master${k + 1}', m, live: false),
      ];
      for (final it in items.skip(2)) {
        expect(FilmTracksRecord.of(it)!.isMaster, isTrue, reason: it.film);
      }
      await run(items, (e, ipc) async {
        for (final (i, way) in [(0, SoundWay.live), (1, SoundWay.live), for (var k = 2; k < items.length; k++) (k, SoundWay.master)]) {
          await cueAndCheck(e, i);
          expect(e.state.alarms.map((a) => a.en), isEmpty, reason: items[i].id);
          expect(e.state.soundWay, way, reason: items[i].id);
          final f = filmNamesOf(items[i], fileSize: File(items[i].film).lengthSync());
          expect(f.ready, isTrue, reason: '${items[i].id}: ${f.why?.en}');
        }
        // test5: the original and its commentary; the other two broadcasts carry the original again
        final names = filmNamesOf(items[1], fileSize: File(_test5).lengthSync());
        expect([for (final s in names.slots) s.own], [true, true, false, false]);
      });
    }, skip: dSkip, timeout: const Timeout(Duration(minutes: 10)));
  });
}
