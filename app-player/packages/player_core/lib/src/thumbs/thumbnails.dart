// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Poster thumbnails for the playlist (P5, the design notes of the player "Poster thumbnails"): one frame per
/// film, grabbed once by a short-lived mpv of its own (the pinned mpv: no sound, no window, no IPC
/// pipe, `--vo=image`), 10 % into the film, scaled to [ThumbnailMaker.width] pixels wide, kept as a
/// JPEG in `<state folder>/thumbs/<key>.jpg`. The key is a hash of the film's path, size and date:
/// a film replaced by another file gets a new picture. It never touches the projector's mpv; the
/// app asks for thumbnails only while no film is loaded (services.dart).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

/// Runs [exe] with [args]; the exit code, or null after [timeout] (the process is then ended).
typedef ThumbProcess = Future<int?> Function(String exe, List<String> args, Duration timeout);

Future<int?> _run(String exe, List<String> args, Duration timeout) async {
  final p = await Process.start(exe, args);
  unawaited(p.stdout.drain<void>());
  unawaited(p.stderr.drain<void>());
  final code = await p.exitCode.timeout(timeout, onTimeout: () {
    p.kill(); // our own grabbing process
    return -1;
  });
  if (code == -1) {
    await p.exitCode.timeout(const Duration(seconds: 3), onTimeout: () => -1);
    return null;
  }
  return code;
}

class ThumbnailMaker {
  ThumbnailMaker({
    required this.mpvPath,
    required this.dir,
    this.width = 256,
    this.timeout = const Duration(seconds: 30),
    ThumbProcess? process,
  }) : _process = process ?? _run;

  final String mpvPath;

  /// The cache folder.
  final String dir;
  final int width;
  final Duration timeout;
  final ThumbProcess _process;

  /// Films that gave no picture this run, with why (not tried again until the app restarts or the
  /// file changes).
  final failed = <String, String>{};

  static final _sep = Platform.pathSeparator;

  /// The cache key of [film] as it is on the disk now; null when it is not there.
  static String? keyOf(String film) {
    final f = File(film);
    final FileStat st;
    try {
      st = f.statSync();
    } on FileSystemException {
      return null;
    }
    if (st.type != FileSystemEntityType.file) return null;
    final id = '${f.absolute.path.toLowerCase()}|${st.size}|${st.modified.millisecondsSinceEpoch}';
    return sha1.convert(utf8.encode(id)).toString().substring(0, 24);
  }

  /// The picture of [film] when it is in the cache already.
  String? cached(String film) {
    final key = keyOf(film);
    if (key == null) return null;
    final p = '$dir$_sep$key.jpg';
    return File(p).existsSync() ? p : null;
  }

  /// mpv's arguments: one frame of [film] into [outDir].
  List<String> args(String film, String outDir) => [
        '--no-config', '--terminal=no', '--idle=no', '--ytdl=no', '--load-scripts=no', '--osc=no', //
        '--audio=no', '--sub=no', '--osd-level=0', '--input-ipc-server=', '--hr-seek=yes', '--start=10%',
        '--frames=1', '--vo=image', '--vo-image-format=jpg', '--vo-image-jpeg-quality=85',
        '--vo-image-outdir=$outDir', '--vf=scale=$width:-2', '--', film,
      ];

  /// The picture of [film]: from the cache, else grabbed now (null when mpv gives none; the reason
  /// is in [failed]).
  Future<String?> thumbnail(String film) async {
    final hit = cached(film);
    if (hit != null) return hit;
    final key = keyOf(film);
    if (key == null) {
      failed[film] = 'not found';
      return null;
    }
    final known = failed['$film|$key'];
    if (known != null) return null;
    final out = '$dir$_sep$key.jpg';
    final work = Directory('$dir${_sep}tmp-$key');
    try {
      await work.create(recursive: true);
      final code = await _process(mpvPath, args(film, work.path), timeout);
      if (code == null) return _fail(film, key, 'mpv took longer than ${timeout.inSeconds} s');
      final jpgs = work.listSync().whereType<File>().where((f) => f.path.toLowerCase().endsWith('.jpg')).toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      if (jpgs.isEmpty) return _fail(film, key, 'mpv wrote no picture (exit code $code)');
      await jpgs.first.rename(out);
      return out;
    } catch (e) {
      return _fail(film, key, '$e');
    } finally {
      try {
        if (work.existsSync()) await work.delete(recursive: true);
      } catch (_) {}
    }
  }

  /// 0.39.0 (P12f): the film's cover as its thumbnail, by [ffmpeg]: a [poster] beside the film, else its own cover
  /// [stream] (an attached picture, or an image kept as an attachment); null when there is none or it cannot be
  /// made (the grabbed frame then). Kept beside the frames, keyed by the film and the poster.
  Future<String?> cover(String film, {String? poster, int? stream, String? ffmpeg}) async {
    if (ffmpeg == null || (poster == null && stream == null)) return null;
    final key = keyOf(film);
    if (key == null) return null;
    final pk = poster == null ? null : keyOf(poster);
    if (poster != null && pk == null) return null;
    final ck = '$key-c${pk == null ? 's$stream' : pk.substring(0, 8)}';
    final out = '$dir$_sep$ck.jpg';
    if (File(out).existsSync()) return out;
    if (failed.containsKey('$film|$ck')) return null;
    final scale = ['-frames:v', '1', '-vf', 'scale=$width:-2', '-q:v', '3', out];
    final work = Directory('$dir${_sep}tmp-$ck');
    try {
      await Directory(dir).create(recursive: true);
      if (poster != null) {
        await _process(ffmpeg, ['-v', 'error', '-nostdin', '-y', '-i', poster, ...scale], timeout);
      } else {
        await _process(ffmpeg, ['-v', 'error', '-nostdin', '-y', '-i', film, '-map', '0:$stream', ...scale], timeout);
        if (!File(out).existsSync()) {
          // an image kept as a Matroska attachment: written out first, then scaled
          await work.create(recursive: true);
          final att = '${work.path}${_sep}cover';
          await _process(ffmpeg, ['-v', 'error', '-nostdin', '-y', '-dump_attachment:$stream', att, '-i', film], timeout);
          if (File(att).existsSync()) await _process(ffmpeg, ['-v', 'error', '-nostdin', '-y', '-i', att, ...scale], timeout);
        }
      }
      if (File(out).existsSync()) return out;
      failed['$film|$ck'] = 'no cover picture';
      return null;
    } catch (e) {
      failed['$film|$ck'] = '$e';
      return null;
    } finally {
      try {
        if (work.existsSync()) await work.delete(recursive: true);
      } catch (_) {}
    }
  }

  /// 0.39.0 (P12f): the cover of [film] (as [cover] finds it) as [w] x [h] RGBA pixels for the holding slide: the
  /// picture fitted and centred on a transparent box by [ffmpeg], kept beside the thumbnails; null without one.
  Future<SlideCoverFile?> coverRgba(String film, {String? poster, int? stream, String? ffmpeg, int w = 300, int h = 450}) async {
    final jpg = await cover(film, poster: poster, stream: stream, ffmpeg: ffmpeg);
    if (jpg == null || ffmpeg == null) return null;
    final base = jpg.substring(0, jpg.length - 4);
    final out = '$base-${w}x$h.rgba';
    if (!File(out).existsSync()) {
      await _process(ffmpeg, [
        '-v', 'error', '-nostdin', '-y', '-i', jpg, //
        '-vf', 'scale=$w:$h:force_original_aspect_ratio=decrease,format=rgba,pad=$w:$h:(ow-iw)/2:(oh-ih)/2:color=black@0',
        '-frames:v', '1', '-f', 'rawvideo', '-pix_fmt', 'rgba', out,
      ], timeout);
    }
    final f = File(out);
    if (!f.existsSync() || f.lengthSync() != w * h * 4) return null;
    return SlideCoverFile(out, w, h);
  }

  String? _fail(String film, String key, String why) {
    failed['$film|$key'] = why;
    failed[film] = why;
    return null;
  }
}

/// A cover kept as raw RGBA pixels ([ThumbnailMaker.coverRgba]).
class SlideCoverFile {
  const SlideCoverFile(this.path, this.width, this.height);

  final String path;
  final int width;
  final int height;
}
