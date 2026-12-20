// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// P11u (0.29.0) against the real pinned mpv 0.40.0 (C:\tools\mpv, read only) and ffmpeg:
///
/// 1. our finding on 0.28.0: a delivery file read with two or more sure versions plays them
///    live by itself (the sure parts, `play_by: auto`), each on its own USB pair, its names ready for
///    the hub; a film made here like his (English 5.1 original, PT-BR 5.1 dub) and media's t1 on D:;
/// 2. the cinema downmix of 5.1 and 7.1 versions, measured in mpv's own output: the centre at -3 dB to
///    both sides, the surrounds (and the 7.1 backs) at -3 dB, the LFE left out; the dialogue boost
///    (centre +3 dB, the rest -3 dB); the mono layout's (L+R)/2; and a film whose channels all play the
///    same full-scale tone never clips (the limiter holds it under -1 dBFS).
///
/// Films made here: two 5.1 (or 7.1) tracks whose channels speak one at a time, a 1 kHz tone at
/// -12 dBFS (amplitude 0.25) in its own second: the original's channel k in second k, the dub's in
/// second n + k. mpv's output (a WAV) is read here and every output channel's level measured in every
/// second, so each input channel's share of each output is read alone (RMS of a 0.25 sine: -15.05
/// dBFS; -3 dB: -18.06; -6 dB: -21.07). The sound goes to a file (`--ao=pcm`), never to a card;
/// `--vo=null` and `--hwdec=no`; every wait is bounded.
@Tags(['mpv'])
library;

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
const _t1 = r'D:\test-films\synthetic\t1_full_tags.mkv';

/// The tones of media's t1 versions (make_test_films.py ROLES).
const _t1Tones = {'original': 220, 'dub': 277, 'ad': 330, 'kids': 392, 'hoh': 440, 'easy': 523};

/// The input channels by place (5.1: FL FR FC LFE BL BR; 7.1 adds SL SR).
const _fl = 0, _fr = 1, _fc = 2, _bl = 4, _br = 5, _sl = 6, _sr = 7;

/// RMS (dBFS) of a sine of amplitude 0.25, and that -3, -6 and -9 dB.
const _full = -15.05, _minus3 = -18.06, _minus6 = -21.07, _minus9 = -24.08;

Future<String> _dir() async {
  final root = Platform.environment['AURACAST_BUILD_ROOT'];
  final d = Directory(root != null ? '$root${_sep}media${_sep}player-it-p11u' : '${Directory.systemTemp.path}${_sep}player-it-p11u');
  await d.create(recursive: true);
  return d.resolveSymbolicLinksSync();
}

/// A film with two [layout] (5.1 or 7.1) FLAC tracks like our: "English 5.1", the original
/// (eng, default), and "PT-BR 5.1", a Brazilian Portuguese dub; the original's channel k plays a 1 kHz
/// tone at -12 dBFS in second k, the dub's in second n + k (n channels; silence else). [loud]: every
/// channel of both tracks the same 1 kHz tone at full scale all the time.
Future<String> _film(String ffmpeg, String dir, String layout, {bool loud = false}) async {
  final n = layout == '7.1' ? 8 : 6;
  final path = '$dir$_sep${loud ? 'loud' : 'seconds'}-${layout.replaceAll('.', '')}.mkv';
  if (File(path).existsSync()) return path;
  String src(int track) => 'aevalsrc=${[
        for (var k = 0; k < n; k++) loud ? 'sin(2*PI*1000*t)' : '0.25*sin(2*PI*1000*t)*between(t\\,${track * n + k}.05\\,${track * n + k}.95)',
      ].join('|')}:s=48000:d=${2 * n}:c=$layout';
  final r = await Process.run(ffmpeg, [
    '-hide_banner', '-loglevel', 'error', '-y', //
    '-f', 'lavfi', '-i', 'testsrc2=size=320x180:rate=25:duration=${2 * n}',
    '-f', 'lavfi', '-i', src(0),
    '-f', 'lavfi', '-i', src(1),
    '-map', '0:v', '-map', '1:a', '-map', '2:a',
    '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'flac',
    '-metadata:s:a:0', 'language=eng', '-metadata:s:a:0', 'title=English $layout', '-disposition:a:0', 'default+original',
    '-metadata:s:a:1', 'language=por', '-metadata:s:a:1', 'title=PT-BR $layout', '-disposition:a:1', 'dub',
    path,
  ]);
  if (r.exitCode != 0) throw StateError('ffmpeg $path: ${r.stderr}');
  return path;
}

double _db(double x) => x <= 0 ? -200 : 20 * math.log(x) / math.ln10;

/// mpv plays [film] with [graph] into a 16-bit WAV of the card's layout ([channels]); per output
/// channel its RMS level (dBFS) in each whole second (0.2 s to 0.8 s of it; -200 for silence) and its
/// sample peak (dBFS) over the whole film.
Future<(List<List<double>>, List<double>)> _seconds(String mpv, String film, String graph, String out, {int channels = 8}) async {
  if (File(out).existsSync()) File(out).deleteSync();
  final r = await runMpvBounded(mpv, [
    '--no-config', '--vo=null', '--ao=pcm', '--ao-pcm-file=$out', '--audio-channels=${cardLayout(channels)}', '--audio-format=s16', //
    '--audio-samplerate=48000', '--hwdec=no', '--msg-level=all=error', '--lavfi-complex=$graph', film,
  ], out);
  expect(File(out).existsSync(), isTrue, reason: 'mpv wrote no sound (exit ${r.exitCode}): ${r.stdout} ${r.stderr}');
  final b = File(out).readAsBytesSync();
  final d = ByteData.sublistView(b);
  // the WAV's chunks: fmt (its channels) and data
  var at = 12, nch = 0, data = -1;
  while (at + 8 <= b.length) {
    final id = String.fromCharCodes(b.sublist(at, at + 4));
    final len = d.getUint32(at + 4, Endian.little);
    if (id == 'fmt ') nch = d.getUint16(at + 10, Endian.little);
    if (id == 'data') {
      data = at + 8;
      break;
    }
    at += 8 + len + (len & 1);
  }
  expect((nch, data > 0), (channels, true), reason: 'the WAV mpv wrote');
  final frames = (b.length - data) ~/ (2 * nch);
  double sample(int f, int c) => d.getInt16(data + 2 * (f * nch + c), Endian.little) / 32768;
  final secs = frames ~/ 48000;
  final levels = <List<double>>[];
  final peaks = <double>[];
  for (var c = 0; c < nch; c++) {
    final row = <double>[];
    for (var s = 0; s < secs; s++) {
      var sum = 0.0;
      final a = s * 48000 + 9600, e = s * 48000 + 38400;
      for (var f = a; f < e; f++) {
        final x = sample(f, c);
        sum += x * x;
      }
      row.add(_db(math.sqrt(sum / (e - a))));
    }
    levels.add(row);
    var pk = 0.0;
    for (var f = 0; f < frames; f++) {
      pk = math.max(pk, sample(f, c).abs());
    }
    peaks.add(_db(pk));
  }
  return (levels, peaks);
}

/// What an output channel carries in each second: [want] maps an input channel of [track] (0 the
/// original, 1 the dub) to its level there; every other second is silent.
void _expectSeconds(List<double> got, int n, int track, Map<int, double> want, String what) {
  expect(got.length, greaterThanOrEqualTo(2 * n), reason: '$what: ${got.length} seconds');
  for (var s = 0; s < 2 * n; s++) {
    final k = s - track * n;
    final w = k >= 0 && k < n ? want[k] : null;
    if (w == null) {
      expect(got[s], lessThan(-80), reason: '$what: second $s (track ${s ~/ n}, channel ${s % n}) silent: $got');
    } else {
      expect(got[s], closeTo(w, 0.3), reason: '$what: second $s (channel $k): $got');
    }
  }
}

/// mpv plays [seconds] of [film] with [graph] into a 7.1 s16 WAV; per USB channel (1..8) the level
/// (dBFS RMS) of each tone in [tones] there (media's t1: a tone per version).
Future<List<Map<int, double>>> _levels(String mpv, String ffmpeg, String film, String graph, List<int> tones, String out,
    {double seconds = 4}) async {
  if (File(out).existsSync()) File(out).deleteSync();
  final r = await runMpvBounded(mpv, [
    '--no-config', '--vo=null', '--ao=pcm', '--ao-pcm-file=$out', '--audio-channels=7.1', '--audio-format=s16', //
    '--audio-samplerate=48000', '--hwdec=no', '--length=$seconds', '--msg-level=all=error', '--lavfi-complex=$graph', film,
  ], out);
  expect(File(out).existsSync(), isTrue, reason: 'mpv wrote no sound (exit ${r.exitCode}): ${r.stdout} ${r.stderr}');
  final levels = <Map<int, double>>[];
  for (var c = 0; c < 8; c++) {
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

void main() {
  final mpvPath = _mpv();
  final ffmpeg = findFfmpegTool('ffmpeg');
  final ffprobe = findFfmpegTool('ffprobe');
  final skip = mpvPath == null ? 'the pinned mpv is not installed' : (ffmpeg == null || ffprobe == null ? 'no ffmpeg/ffprobe' : null);
  final dSkip = skip ?? (File(_t1).existsSync() ? null : 'the test set on D: is not there (USB drive)');
  final rules = repoRules();
  late String dir;
  late FilmTrackReader reader;

  setUpAll(() async {
    if (skip != null) return;
    dir = await _dir();
    reader = FilmTrackReader(rules: rules, ffprobe: ffprobe, ffmpeg: ffmpeg);
  });

  /// [film] read and proposed for [channels] / [layout], and the player's sure plan of it.
  Future<(FilmTracksProposal, TrackPlan?)> sure(String film, {int channels = 8, String? layout, Map<(int?, int, int?), String> downmix = const {}}) async {
    final res = await reader.read(film, sidecars: false);
    final p = buildProposal(film, res, rules, channels: channels, layout: layout);
    return (p, sureLivePlan(p, rules, downmix: downmix));
  }

  test("our film (English 5.1 original, PT-BR 5.1 dub): read, it plays live by itself, the names ready; the standard downmix measured",
      () async {
    final film = await _film(ffmpeg!, dir, '5.1');
    final (p, plan) = await sure(film);
    expect([for (final b in p.broadcasts.take(2)) (b.role, b.language, b.status)], [('original', 'eng', 'ok'), ('dub', 'por', 'ok')]);
    expect(plan, isNotNull, reason: 'two sure versions: the live mapping by itself');
    expect([for (final v in plan!.versions) (v.downmix, v.filled)], [('standard', false), ('standard', false), ('standard', true), ('standard', true)]);
    // the record as an added film gets it: unconfirmed, play_by auto; the engine plays it, the names go to the hub
    final size = File(film).lengthSync();
    final ch = filmTracksChanges({'id': 'f', 'film': film}, FilmTracksChoice.sureParts(p, rules: rules), size: size);
    final item = ShowItem(id: 'f', film: film, extra: {'film_tracks': ch['film_tracks']});
    final rec = FilmTracksRecord.of(item)!;
    expect((rec.confirmed, rec.play, rec.playBy, rec.liveAuto), (false, SoundWay.live, 'auto', true));
    expect([for (final b in rec.broadcasts) (b['status'], b['downmix'])], [('ok', 'standard'), ('ok', 'standard'), ('missing', 'standard'), ('missing', 'standard')]);
    final la = liveAudioOf(item, cardChannels: 8, fileSize: size);
    expect((la.why, la.live?.graph), (null, plan.live!.lavfiComplex));
    final names = filmNamesOf(item, fileSize: size);
    expect(names.ready, isTrue, reason: '${names.why?.en}');
    expect(names.slots.take(2).map((s) => s.lang), ['eng', 'por']);
    // mpv's output: the original's 5.1 on USB 1+2, the dub's on 3+4, the original again on 5..8
    final (lv, peaks) = await _seconds(mpvPath!, film, plan.live!.lavfiComplex, '$dir${_sep}owner-51.wav');
    const left = {_fl: _full, _fc: _minus3, _bl: _minus3}, right = {_fr: _full, _fc: _minus3, _br: _minus3};
    _expectSeconds(lv[0], 6, 0, left, 'USB 1 (INT left)');
    _expectSeconds(lv[1], 6, 0, right, 'USB 2 (INT right)');
    _expectSeconds(lv[2], 6, 1, left, 'USB 3 (the dub left)');
    _expectSeconds(lv[3], 6, 1, right, 'USB 4 (the dub right)');
    for (final c in [4, 6]) {
      _expectSeconds(lv[c], 6, 0, left, 'USB ${c + 1} (the original again, left)');
    }
    expect(peaks.every((p) => p < -1), isTrue, reason: '$peaks');
  }, skip: skip, timeout: const Timeout(Duration(minutes: 4)));

  test('the dialogue boost (centre +3 dB, the rest -3 dB), and the 4-channel card: (L+R)/2 of the downmix', () async {
    final film = await _film(ffmpeg!, dir, '5.1');
    final res = await reader.read(film, sidecars: false);
    final (_, plan) = await sure(film, downmix: {res.audio[1].key: 'dialogue'});
    expect([for (final v in plan!.versions.take(2)) v.downmix], ['standard', 'dialogue']);
    expect(plan.live!.lavfiComplex, contains(downmixPan(6, 'dialogue')));
    final (lv, _) = await _seconds(mpvPath!, film, plan.live!.lavfiComplex, '$dir${_sep}dialogue-51.wav');
    _expectSeconds(lv[2], 6, 1, {_fl: _minus3, _fc: _full, _bl: _minus6}, 'USB 3 (the dub left, dialogue boost)');
    _expectSeconds(lv[3], 6, 1, {_fr: _minus3, _fc: _full, _br: _minus6}, 'USB 4 (the dub right, dialogue boost)');
    _expectSeconds(lv[0], 6, 0, {_fl: _full, _fc: _minus3, _bl: _minus3}, 'USB 1 (INT left, standard)');
    // the 4-channel card (mono4): each version the (L+R)/2 of its downmix on one channel
    final (_, mono) = await sure(film, channels: 4);
    expect((mono!.usbLayout, mono.versions.first.downmix), ('mono4', 'standard'));
    final (m4, _) = await _seconds(mpvPath, film, mono.live!.lavfiComplex, '$dir${_sep}mono4-51.wav', channels: 4);
    const mono4 = {_fl: _minus6, _fr: _minus6, _fc: _minus3, _bl: _minus9, _br: _minus9};
    _expectSeconds(m4[0], 6, 0, mono4, 'USB 1 (INT, mono)');
    _expectSeconds(m4[1], 6, 1, mono4, 'USB 2 (the dub, mono)');
  }, skip: skip, timeout: const Timeout(Duration(minutes: 4)));

  test('a 7.1 version: the back and side surrounds both at -3 dB, the LFE left out', () async {
    final film = await _film(ffmpeg!, dir, '7.1');
    final (p, plan) = await sure(film);
    expect(plan, isNotNull, reason: '${p.broadcasts.map((b) => '${b.slot} ${b.status} ${b.reasons}').toList()} ${p.conflicts}');
    expect((plan!.versions.first.source!.channels, plan.versions.first.downmix), (8, 'standard'));
    final (lv, peaks) = await _seconds(mpvPath!, film, plan.live!.lavfiComplex, '$dir${_sep}seconds-71.wav');
    _expectSeconds(lv[0], 8, 0, {_fl: _full, _fc: _minus3, _bl: _minus3, _sl: _minus3}, 'USB 1 (INT left)');
    _expectSeconds(lv[1], 8, 0, {_fr: _full, _fc: _minus3, _br: _minus3, _sr: _minus3}, 'USB 2 (INT right)');
    _expectSeconds(lv[2], 8, 1, {_fl: _full, _fc: _minus3, _bl: _minus3, _sl: _minus3}, 'USB 3 (the dub left)');
    expect(peaks.every((p) => p < -1), isTrue, reason: '$peaks');
  }, skip: skip, timeout: const Timeout(Duration(minutes: 4)));

  test('never clips: every channel the same full-scale tone stays under -1 dBFS (the downmix alone would reach 2.4 times full scale)',
      () async {
    for (final layout in ['5.1', '7.1']) {
      final film = await _film(ffmpeg!, dir, layout, loud: true);
      final res = await reader.read(film, sidecars: false);
      for (final mode in downmixModes) {
        final (_, plan) = await sure(film, downmix: {res.audio[0].key: mode, res.audio[1].key: mode});
        expect(plan, isNotNull);
        final (_, peaks) = await _seconds(mpvPath!, film, plan!.live!.lavfiComplex, '$dir${_sep}loud-$layout-$mode.wav');
        expect(peaks.take(4).every((p) => p <= -0.9 && p > -3), isTrue, reason: '$layout $mode: the limiter at -1 dBFS: $peaks');
        if (layout == '5.1' && mode == 'standard') {
          // before 0.29.0 (and tracks.py's graph today): ffmpeg's implicit downmix, no limiter: full scale, clipped
          final old = plan.live!.lavfiComplex.replaceAll('aformat=sample_fmts=fltp,${downmixPan(6, 'standard')},$downmixLimiter',
              'aformat=channel_layouts=stereo');
          expect(old, isNot(contains('pan=stereo')));
          final (_, before) = await _seconds(mpvPath, film, old, '$dir${_sep}loud-51-implicit.wav');
          expect(before.take(4).every((p) => p > -0.1), isTrue, reason: 'the implicit downmix clips: $before');
        }
      }
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 6)));

  test("media's t1 on D: (six stereo versions): read, its sure versions play live by themselves, each tone on its pair, no downmix",
      () async {
    final (p, plan) = await sure(_t1);
    expect(plan, isNotNull, reason: '${p.broadcasts.map((b) => '${b.slot} ${b.status}').toList()} ${p.conflicts}');
    expect(plan!.versions.every((v) => v.downmix == null), isTrue, reason: 'stereo versions: no downmix');
    final choice = FilmTracksChoice.sureParts(p, rules: rules);
    expect((choice.play, choice.playBy, choice.confirmed), (SoundWay.live, 'auto', false));
    final ch = filmTracksChanges({'id': 't1', 'film': _t1}, choice, size: File(_t1).lengthSync());
    final item = ShowItem(id: 't1', film: _t1, extra: {'film_tracks': ch['film_tracks']});
    final names = filmNamesOf(item, fileSize: File(_t1).lengthSync());
    expect(names.ready, isTrue, reason: '${names.why?.en}');
    expect(names.slots.map((s) => s.name).toSet().length, names.slots.length, reason: 'unique names');
    final roles = [for (final v in plan.versions) v.track?.role];
    final (lv) = await _levels(mpvPath!, ffmpeg!, _t1, plan.live!.lavfiComplex, _t1Tones.values.toList(), '$dir${_sep}t1-auto.wav');
    for (var k = 0; k < 4; k++) {
      final want = _t1Tones[roles[k]]!;
      final m = lv[2 * k];
      final loudest = (m.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
      expect(loudest, want, reason: 'pair ${k + 1} (${plan.versions[k].slot}, ${roles[k]}): $m');
    }
  }, skip: dSkip, timeout: const Timeout(Duration(minutes: 4)));
}
