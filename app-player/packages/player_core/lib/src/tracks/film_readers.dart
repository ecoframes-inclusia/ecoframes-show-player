// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Reading a film's tracks for the recogniser (P11l, the design notes of the player "Film sound and subtitles"):
/// ffprobe when it is installed (media's tools use it; it sees every flag), else the pinned mpv with
/// FFmpeg's demuxer (it does not see the original, dub and commentary flags). Subtitle text inside a
/// film is read with ffmpeg when there is one. Short processes of their own, never the projector's
/// mpv; the app reads while a film plays only when the operator asks.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../mpv/probe_reaper.dart';
import '../mpv/ipc.dart';
import '../mpv/places.dart';
import '../mpv/transport.dart';
import 'film_check.dart';
import 'film_meta.dart';
import 'film_pass.dart';
import 'probe_data.dart';
import 'recogniser.dart';
import 'subtitle_text.dart';
import 'track_rules.dart';

/// ffprobe or ffmpeg ([name]): [explicit], `AURACAST_FFPROBE` / `AURACAST_FFMPEG`, the PATH, or the
/// usual Windows install (C:\Program Files\ffmpeg\bin): tools/media/sound.py's `find_ffmpeg`.
String? findFfmpegTool(String name, {String? explicit, Map<String, String>? env}) {
  final e = env ?? Platform.environment;
  for (final p in [explicit, e['AURACAST_${name.toUpperCase()}']]) {
    if (p != null && p.isNotEmpty && File(p).existsSync()) return p;
  }
  final exe = Platform.isWindows ? '$name.exe' : name;
  final sep = Platform.isWindows ? ';' : ':';
  for (final dir in (e['PATH'] ?? '').split(sep)) {
    if (dir.isEmpty) continue;
    final p = '$dir${Platform.pathSeparator}$exe';
    if (File(p).existsSync()) return p;
  }
  if (Platform.isWindows) {
    final p = 'C:\\Program Files\\ffmpeg\\bin\\$exe';
    if (File(p).existsSync()) return p;
  }
  return null;
}

class FilmReadException implements Exception {
  FilmReadException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The streams of [film] by ffprobe (tracks.py's call).
Future<ProbeInfo> ffprobeInfo(String ffprobe, String film, {Duration timeout = const Duration(seconds: 60)}) async =>
    ProbeInfo.fromFfprobe(await ffprobeJson(ffprobe, film, timeout: timeout));

/// 0.39.0 (P12f): the first video frame's side data (HDR10's mastering display and content light level, Dolby
/// Vision's record): `-read_intervals %+#1 -show_frames -select_streams v:0`.
Future<List<Map<String, Object?>>> firstFrameSideData(String ffprobe, String film, {Duration timeout = const Duration(seconds: 60)}) async {
  try {
    final r = await Process.run(ffprobe, ['-v', 'error', '-of', 'json', '-read_intervals', '%+#1', '-show_frames', '-select_streams', 'v:0', '-show_entries', 'frame=side_data_list', film],
            stdoutEncoding: utf8)
        .timeout(timeout);
    if (r.exitCode != 0) return const [];
    final j = jsonDecode('${r.stdout}');
    final frames = j is Map && j['frames'] is List ? j['frames'] as List : const [];
    final sd = frames.isEmpty || frames.first is! Map ? null : (frames.first as Map)['side_data_list'];
    return [for (final x in (sd is List ? sd : const [])) if (x is Map) x.cast<String, Object?>()];
  } on Object {
    return const [];
  }
}

/// ffprobe's answer for [film] as it wrote it (0.38.0: kept in the film read cache).
Future<Map<String, Object?>> ffprobeJson(String ffprobe, String film, {Duration timeout = const Duration(seconds: 60)}) async {
  final ProcessResult r;
  try {
    // 0.39.0 (P12f): the chapters too (film metadata)
    r = await Process.run(ffprobe, ['-v', 'error', '-of', 'json', '-show_format', '-show_chapters', '-show_streams', film],
            stdoutEncoding: utf8, stderrEncoding: utf8)
        .timeout(timeout);
  } on TimeoutException {
    throw FilmReadException('ffprobe gave no answer within ${timeout.inSeconds} s');
  } on ProcessException catch (e) {
    throw FilmReadException('ffprobe did not start: ${e.message}');
  }
  if (r.exitCode != 0) {
    final err = '${r.stderr}'.trim().split('\n').last;
    throw FilmReadException(err.isEmpty ? 'ffprobe failed (${r.exitCode})' : err);
  }
  final Object? j;
  try {
    j = jsonDecode('${r.stdout}');
  } on FormatException {
    throw FilmReadException('ffprobe wrote no JSON');
  }
  if (j is! Map<String, Object?>) throw FilmReadException('ffprobe wrote no JSON');
  return j;
}

/// [film]'s sizes as tracks.py `file_sizes` has them (our small files rule, rules 1.3): each
/// stream by mkvmerge's statistics tags, else its bit rate x its duration, else the sum of its packets
/// (one read of the file by ffprobe). [info]: the film's streams as read.
Future<FileSizes> readFileSizes(String ffprobe, String film, ProbeInfo info, {Duration timeout = const Duration(minutes: 5)}) async {
  final s = fileSizesFromProbe(info, File(film).lengthSync());
  final todo = [for (final x in s.streams) if (x.bytes == null) x.index];
  if (todo.isEmpty) return s;
  final r = await Process.run(ffprobe, ['-v', 'error', '-show_entries', 'packet=stream_index,size', '-of', 'csv=p=0', film],
          stdoutEncoding: const AsciiCodec(allowInvalid: true))
      .timeout(timeout);
  final sums = <int, int>{};
  for (final line in '${r.stdout}'.split('\n')) {
    final parts = line.trim().split(',');
    final i = parts.isNotEmpty ? int.tryParse(parts[0]) : null;
    final b = parts.length > 1 ? int.tryParse(parts[1]) : null;
    if (i != null && b != null) sums[i] = (sums[i] ?? 0) + b;
  }
  return FileSizes(bytes: s.bytes, duration: s.duration, streams: [
    for (final x in s.streams)
      x.bytes != null || !sums.containsKey(x.index) ? x : StreamSize(index: x.index, type: x.type, codec: x.codec, bytes: sums[x.index], how: 'packets'),
  ]);
}

/// A [SubtitleTextReader] with ffmpeg (tracks.py's read_subtitle_text: the stream as SRT).
SubtitleTextReader ffmpegSubtitleReader(String ffmpeg, {Duration timeout = const Duration(seconds: 60)}) =>
    (path, stream) async {
      try {
        final r = await Process.run(ffmpeg, ['-v', 'error', '-nostdin', '-i', path, '-map', '0:s:$stream', '-f', 'srt', '-'],
                stdoutEncoding: const Utf8Codec(allowMalformed: true))
            .timeout(timeout);
        return r.exitCode == 0 ? '${r.stdout}' : null;
      } on TimeoutException {
        return null;
      } on ProcessException {
        return null;
      }
    };

/// The streams of [film] by a short-lived mpv of its own with FFmpeg's demuxer (`--demuxer=lavf`:
/// mpv's own Matroska reader drops the hearing- and visual-impaired flags).
Future<ProbeInfo> mpvProbeInfo(String mpvPath, String film, {Duration perFile = const Duration(seconds: 15), MpvConnector? connector}) =>
    _withProbeMpv(mpvPath, film, perFile, connector, (ipc) async {
      final tracks = await ipc.tryGet('track-list');
      final format = await ipc.tryGet('file-format');
      final dur = await ipc.tryGet('duration');
      return ProbeInfo.fromMpv(tracks is List ? tracks : const [], fileFormat: format is String ? format : null, duration: dur is num ? dur : null);
    });

/// 0.39.0 (P12f): what [film] says about itself by the pinned mpv when there is no ffprobe: its metadata,
/// chapter-list, track-list and video-params in ffprobe's shape ([ffprobeShapeFromMpv]). No first frame's side data
/// (mpv's video-params carry the light levels it knows) and no field order (mpv does not say).
Future<FilmTags> mpvFilmTags(String mpvPath, String film, {Duration perFile = const Duration(seconds: 15), MpvConnector? connector}) =>
    _withProbeMpv(mpvPath, film, perFile, connector, (ipc) async {
      final meta = await ipc.tryGet('metadata');
      final chapters = await ipc.tryGet('chapter-list');
      final tracks = await ipc.tryGet('track-list');
      final dur = await ipc.tryGet('duration');
      // the video parameters come with the first decoded frame: unpause briefly (vo=null, ao=null)
      Object? vp;
      if (tracks is List && tracks.any((t) => t is Map && t['type'] == 'video' && t['albumart'] != true)) {
        await ipc.command(['set_property', 'pause', false]);
        for (var k = 0; k < 20 && vp == null; k++) {
          vp = await ipc.tryGet('video-params');
          if (vp == null) await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        await ipc.command(['set_property', 'pause', true]);
      }
      return FilmTags.fromFfprobe(ffprobeShapeFromMpv(
        metadata: meta is Map ? meta : const {},
        chapterList: chapters is List ? chapters : const [],
        trackList: tracks is List ? tracks : const [],
        videoParams: vp is Map ? vp : null,
        duration: dur is num ? dur.toDouble() : null,
      ));
    });

/// 0.39.0 (P12f): mpv's properties as ffprobe would have written them, for [FilmTags.fromFfprobe]: the metadata as
/// the format's tags; the chapters with their ends (the next start, else the duration); the tracks as streams
/// (ff-index, codec, codec-profile, album art as an attached picture); the video parameters' gamma and primaries
/// as the colour transfer and primaries, their light levels as the content light level side data.
Map<String, Object?> ffprobeShapeFromMpv({
  required Map<Object?, Object?> metadata,
  List<Object?> chapterList = const [],
  List<Object?> trackList = const [],
  Map<Object?, Object?>? videoParams,
  double? duration,
}) {
  final ch = [for (final c in chapterList) if (c is Map) c];
  final vp = videoParams ?? const {};
  final transfer = switch (vp['gamma']) { 'pq' => 'smpte2084', 'hlg' => 'arib-std-b67', final Object g => '$g', null => null };
  final primaries = switch (vp['primaries']) { 'bt.2020' => 'bt2020', final Object p => '$p', null => null };
  final light = vp['max-cll'] is num ? {'side_data_type': 'Content light level metadata', 'max_content': vp['max-cll'], 'max_average': vp['max-fall'] ?? 0} : null;
  // the picture: the first video track that is not album art
  final picture = trackList.where((t) => t is Map && t['type'] == 'video' && t['albumart'] != true).firstOrNull;
  return {
    'format': {'tags': {for (final e in metadata.entries) '${e.key}': '${e.value}'}, if (duration != null) 'duration': '$duration'},
    'chapters': [
      for (var k = 0; k < ch.length; k++)
        {
          'start_time': '${ch[k]['time'] ?? 0}',
          'end_time': '${k + 1 < ch.length ? ch[k + 1]['time'] : (duration ?? ch[k]['time'] ?? 0)}',
          'tags': {'title': '${ch[k]['title'] ?? ''}'},
        },
    ],
    'streams': [
      for (final t in trackList)
        if (t is Map && const {'video', 'audio', 'sub'}.contains(t['type']))
          {
            'index': t['ff-index'] ?? t['id'],
            'codec_type': t['type'] == 'sub' ? 'subtitle' : t['type'],
            'codec_name': t['codec'],
            if (t['codec-profile'] != null) 'profile': t['codec-profile'],
            'disposition': {'attached_pic': t['albumart'] == true ? 1 : 0},
            if (identical(t, picture)) ...{
              'color_transfer': ?transfer,
              'color_primaries': ?primaries,
              'side_data_list': [?light],
            },
          },
    ],
  };
}

Future<T> _withProbeMpv<T>(String mpvPath, String film, Duration perFile, MpvConnector? connector, Future<T> Function(MpvIpc ipc) get) async {
  if (!File(film).existsSync()) throw FilmReadException('not found');
  final endpoint = Platform.isWindows
      ? '${defaultIpcPath()}-tracks-$pid-${DateTime.now().microsecondsSinceEpoch}'
      : '${Directory.systemTemp.path}/ecoframes-show-player-tracks-$pid-${DateTime.now().microsecondsSinceEpoch}.sock';
  final proc = await Process.start(mpvPath, [
    '--no-config', '--idle=yes', '--vo=null', '--ao=null', '--terminal=no', '--pause=yes', //
    '--audio-display=no', '--ytdl=no', '--demuxer=lavf', '--input-ipc-server=$endpoint',
  ]);
  ProbeJob.adopt(proc.pid); // 0.47.0 (P13): it ends with the app, whatever ends the app
  unawaited(proc.stdout.drain<void>());
  unawaited(proc.stderr.drain<void>());
  MpvIpc? ipc;
  try {
    ipc = MpvIpc(await (connector ?? connectMpv)(endpoint, timeout: perFile), timeout: perFile);
    final done = Completer<String?>();
    final sub = ipc.events.listen((e) {
      if (done.isCompleted) return;
      if (e.name == 'file-loaded') done.complete(null);
      if (e.name == 'end-file' && e.data['reason'] == 'error') done.complete('${e.data['file_error'] ?? 'cannot open'}');
    });
    try {
      await ipc.command(['loadfile', film, 'replace']);
      final err = await done.future.timeout(perFile, onTimeout: () => 'no answer within ${perFile.inSeconds} s');
      if (err != null) throw FilmReadException(err);
      return await get(ipc);
    } finally {
      await sub.cancel();
    }
  } on MpvConnectException catch (e) {
    throw FilmReadException('the probe mpv did not start: ${e.reason}');
  } on MpvError catch (e) {
    throw FilmReadException('$e');
  } on MpvTimeout catch (e) {
    throw FilmReadException('$e');
  } finally {
    try {
      await ipc?.command(['quit'], timeout: const Duration(seconds: 2));
    } catch (_) {}
    await ipc?.close();
    final ended = await proc.exitCode.timeout(const Duration(seconds: 3), onTimeout: () {
      proc.kill(); // our own probe process
      return -1;
    });
    if (ended == -1) await proc.exitCode;
  }
}

/// Reads and recognises films: the rules, ffprobe and ffmpeg when found, else the mpv.
class FilmTrackReader {
  FilmTrackReader({required this.rules, this.ffprobe, this.ffmpeg, this.mpvPath});

  /// ffprobe and ffmpeg found as media's tools find them (or given), with [mpvPath] as the fallback.
  factory FilmTrackReader.find({required TrackRules rules, String? mpvPath, String? ffprobe, String? ffmpeg}) => FilmTrackReader(
        rules: rules,
        ffprobe: findFfmpegTool('ffprobe', explicit: ffprobe),
        ffmpeg: findFfmpegTool('ffmpeg', explicit: ffmpeg),
        mpvPath: mpvPath,
      );

  final TrackRules rules;
  final String? ffprobe;
  final String? ffmpeg;
  final String? mpvPath;

  /// What reads the streams: `ffprobe`, `mpv`, or null (neither).
  String? get via => ffprobe != null ? 'ffprobe' : (mpvPath != null ? 'mpv' : null);

  Future<ProbeInfo> probe(String film) async {
    if (!File(film).existsSync()) throw FilmReadException('not found');
    if (ffprobe != null) return ffprobeInfo(ffprobe!, film);
    if (mpvPath != null) return mpvProbeInfo(mpvPath!, film);
    throw FilmReadException('neither ffprobe nor mpv was found');
  }

  /// 0.38.0 (P12e): [film]'s tracks recognised from ONE read ([FilmPass]: every text subtitle track and the
  /// sizes the container does not say), or from [cache] when the film was read before (same size and time: no
  /// read at all). [progress] (0..1) and [cancel] for the read; [now] for the record's time. Without ffprobe,
  /// as [read].
  ///
  /// 0.56.4 (F24, our card of 2026-11-18): [cacheOnly] (the film on the projector): from [cache] or not at all
  /// (no ffprobe, no read pass, no mpv: the film's own disk and the CPU stay with the playback); a film never read throws
  /// [FilmReadException] `not_while_playing`.
  Future<({FilmRecognition res, CachedFilmRead? read, bool fromCache})> readFast(String film,
      {bool sidecars = true, List<String> subFiles = const [], FilmReadCache? cache, void Function(double fraction)? progress, FilmPassCancel? cancel,
      String Function()? now, bool cacheOnly = false}) async {
    final f = File(film);
    if (!f.existsSync()) throw FilmReadException('not found');
    final st = f.statSync();
    var c = cache?.load(film, size: st.size, modified: st.modified);
    final fromCache = c != null;
    if (c == null && cacheOnly) throw FilmReadException('not_while_playing');
    if (c == null) {
      if (ffprobe == null) return (res: await read(film, sidecars: sidecars, subFiles: subFiles), read: null, fromCache: false);
      final raw = await ffprobeJson(ffprobe!, film);
      final info = ProbeInfo.fromFfprobe(raw);
      // 0.39.0 (P12f): an HDR picture's mastering display and light levels are in its first frame
      final frame = FilmTags.hdrCandidate(raw) ? await firstFrameSideData(ffprobe!, film) : const <Map<String, Object?>>[];
      final s0 = fileSizesFromProbe(info, st.size);
      final todo = [for (final x in s0.streams) if (x.bytes == null) x.index];
      final subs = ffmpeg == null ? const <int>[] : textSubtitlePositions(info);
      final pass = ffmpeg == null
          ? const FilmPassResult()
          : await FilmPass.run(ffmpeg!, film, subs: subs, sizes: todo, durationS: parseDuration(info.duration), progress: progress, cancel: cancel);
      final sizes = FileSizes(bytes: s0.bytes, duration: s0.duration, streams: [
        for (final x in s0.streams)
          x.bytes != null || !pass.bytes.containsKey(x.index) ? x : StreamSize(index: x.index, type: x.type, codec: x.codec, bytes: pass.bytes[x.index], how: 'packets'),
      ]);
      c = CachedFilmRead(
        size: st.size,
        modifiedMs: st.modified.millisecondsSinceEpoch,
        ffprobe: raw,
        texts: pass.texts,
        sizes: sizes,
        mbPerS: pass.mbPerS,
        frameSideData: frame,
        removable: onRemovableDrive(f.absolute.path),
        readAt: now?.call() ?? DateTime.now().toUtc().toIso8601String(),
      );
      cache?.save(film, c);
    }
    final texts = c.texts;
    final rec = Recogniser(rules, readSubtitleText: (p, n) async => texts[n]);
    final res = await rec.recognise(film, c.probe, sidecars: sidecars, subFiles: subFiles);
    final sz = c.sizes;
    if (sz != null && sz.streams.every((x) => x.bytes != null)) filmPassSizes[film.replaceAll('/', r'\').toLowerCase()] = sz;
    return (res: res, read: c, fromCache: fromCache);
  }

  /// [film]'s tracks recognised, with its sidecar subtitle files and [subFiles] (the item's own).
  Future<FilmRecognition> read(String film, {bool sidecars = true, List<String> subFiles = const []}) async {
    final info = await probe(film);
    final rec = Recogniser(rules, readSubtitleText: ffmpeg == null ? null : ffmpegSubtitleReader(ffmpeg!));
    return rec.recognise(film, info, sidecars: sidecars, subFiles: subFiles);
  }

  /// The sidecar files next to [film] (no probing).
  List<String> sidecars(String film) => findSidecars(film, rules);
}
