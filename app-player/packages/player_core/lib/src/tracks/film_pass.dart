// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Check film, faster (0.38.0, P12e; our list of 2026-10-07): ONE read of the film by ffmpeg gives every
/// text subtitle track (as SRT, tracks.py's read_subtitle_text, but all at once instead of one read per track) and
/// the bytes of every stream whose size the container does not say (instead of ffprobe's separate packet scan),
/// at below-normal priority, with its progress and a Cancel; it measures how fast the film's drive reads (a slow
/// USB drive is said). What it read is kept on disk next to the app's state ([FilmReadCache]): the next start
/// recognises the film again in memory, without reading it.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';

import '../subtitles/embedded.dart';
import '../util/atomic_file.dart';
import 'film_check.dart';
import 'film_meta.dart';
import 'film_readers.dart' show FilmReadException;
import 'probe_data.dart';

/// Stops a read ([FilmPass.run]) from outside: the operator's Cancel.
class FilmPassCancel {
  var _cancelled = false;
  Process? _p;
  bool get cancelled => _cancelled;

  void cancel() {
    _cancelled = true;
    _p?.kill();
  }
}

/// What the one read gave.
class FilmPassResult {
  const FilmPassResult({this.texts = const {}, this.bytes = const {}, this.seconds = 0, this.mbPerS});

  /// Subtitle stream position (among the film's subtitle streams, from 0) -> its text as SRT (null: none).
  final Map<int, String?> texts;

  /// Stream index -> its bytes (ffmpeg's count of what it read).
  final Map<int, int> bytes;
  final double seconds;

  /// How fast the film was read (MB/s), when the read took long enough to tell.
  final double? mbPerS;
}

/// The subtitle streams ffmpeg can write as SRT: text ones (not PGS, VobSub, DVB, closed captions).
List<int> textSubtitlePositions(ProbeInfo info) {
  final out = <int>[];
  var n = 0;
  for (final s in info.streams) {
    if (s.type != 'subtitle') continue;
    if (subKindOf(s.codec) == SubKind.text && s.codec != 'eia_608' && s.codec != null) out.add(n);
    n++;
  }
  return out;
}

class FilmPass {
  /// Reads [film] once with [ffmpeg]: the subtitle streams at [subs] (positions among its subtitle streams) as
  /// SRT, and the bytes of the streams [sizes] (their indexes). [durationS] gives [progress] (0..1).
  static Future<FilmPassResult> run(String ffmpeg, String film,
      {List<int> subs = const [], List<int> sizes = const [], double? durationS, void Function(double fraction)? progress, FilmPassCancel? cancel,
      bool lowPriority = true, Duration timeout = const Duration(hours: 1)}) async {
    if (subs.isEmpty && sizes.isEmpty) return const FilmPassResult();
    final tmp = Directory.systemTemp.createTempSync('inclusia_filmpass');
    final sep = Platform.pathSeparator;
    final args = <String>['-v', 'verbose', '-nostdin', '-y', '-progress', 'pipe:1', '-nostats', '-i', film];
    for (final n in subs) {
      args.addAll(['-map', '0:s:$n', '-f', 'srt', '${tmp.path}${sep}s$n.srt']);
    }
    if (sizes.isNotEmpty) {
      for (final i in sizes) {
        args.addAll(['-map', '0:$i']);
      }
      args.addAll(['-c', 'copy', '-f', 'null', '-']);
    }
    final t0 = DateTime.now();
    final Process p;
    try {
      p = await Process.start(ffmpeg, args);
    } on ProcessException catch (e) {
      tmp.deleteSync(recursive: true);
      throw FilmReadException('ffmpeg did not start: ${e.message}');
    }
    cancel?._p = p;
    if (lowPriority) lowerPriority(p.pid);
    final outLines = p.stdout.transform(const Utf8Decoder(allowMalformed: true)).transform(const LineSplitter()).forEach((l) {
      if (l.startsWith('out_time_us=') || l.startsWith('out_time_ms=')) {
        final us = int.tryParse(l.split('=').last);
        if (us != null && durationS != null && durationS > 0) progress?.call((us / 1e6 / durationS).clamp(0.0, 1.0));
      }
    });
    final streamLines = <String>[];
    final errTail = <String>[];
    final errLines = p.stderr.transform(const Utf8Decoder(allowMalformed: true)).transform(const LineSplitter()).forEach((l) {
      if (l.contains('Output stream #')) streamLines.add(l);
      errTail.add(l);
      if (errTail.length > 6) errTail.removeAt(0);
    });
    final int code;
    try {
      code = await p.exitCode.timeout(timeout);
    } on TimeoutException {
      p.kill();
      tmp.deleteSync(recursive: true);
      throw FilmReadException('ffmpeg gave no answer within ${timeout.inMinutes} min');
    }
    await outLines;
    await errLines;
    if (cancel?.cancelled ?? false) {
      tmp.deleteSync(recursive: true);
      throw FilmReadException('cancelled');
    }
    if (code != 0) {
      tmp.deleteSync(recursive: true);
      throw FilmReadException('ffmpeg failed ($code): ${errTail.isEmpty ? '' : errTail.last}');
    }
    final texts = <int, String?>{};
    for (final n in subs) {
      final f = File('${tmp.path}${sep}s$n.srt');
      texts[n] = f.existsSync() ? utf8.decode(f.readAsBytesSync(), allowMalformed: true) : null;
    }
    tmp.deleteSync(recursive: true);
    // "[out#2/null ...] Output stream #2:1 (audio): 131 packets muxed (26300 bytes);"
    final bytes = <int, int>{};
    final nullOut = subs.length;
    final re = RegExp(r'Output stream #(\d+):(\d+) \(\w+\):.*\((\d+) bytes\)');
    for (final l in streamLines) {
      final m = re.firstMatch(l);
      if (m == null || int.parse(m[1]!) != nullOut) continue;
      final j = int.parse(m[2]!);
      if (j < sizes.length) bytes[sizes[j]] = int.parse(m[3]!);
    }
    final secs = DateTime.now().difference(t0).inMilliseconds / 1000;
    final len = File(film).lengthSync();
    return FilmPassResult(texts: texts, bytes: bytes, seconds: secs, mbPerS: secs >= 2 ? len / 1e6 / secs : null);
  }
}

// ---- Windows: below-normal priority, the drive's kind ---------------------------------------------------

final class _K32 {
  _K32._();
  static final _k = DynamicLibrary.open('kernel32.dll');
  static final openProcess = _k.lookupFunction<IntPtr Function(Uint32, Int32, Uint32), int Function(int, int, int)>('OpenProcess');
  static final setPriorityClass = _k.lookupFunction<Int32 Function(IntPtr, Uint32), int Function(int, int)>('SetPriorityClass');
  static final closeHandle = _k.lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');
  static final getDriveType = _k.lookupFunction<Uint32 Function(Pointer<Utf16>), int Function(Pointer<Utf16>)>('GetDriveTypeW');
}

/// Process [pid] at below-normal priority (Windows; elsewhere nothing): a background read never slows a show.
void lowerPriority(int pid) {
  if (!Platform.isWindows) return;
  try {
    final h = _K32.openProcess(0x0200, 0, pid); // PROCESS_SET_INFORMATION
    if (h == 0) return;
    _K32.setPriorityClass(h, 0x4000); // BELOW_NORMAL_PRIORITY_CLASS
    _K32.closeHandle(h);
  } on Object {
    return;
  }
}

/// [path]'s drive is a removable one (a USB stick or card; Windows' GetDriveType 2).
bool onRemovableDrive(String path) {
  if (!Platform.isWindows) return false;
  final m = RegExp(r'^([A-Za-z]:)[\\/]').firstMatch(path);
  if (m == null) return false;
  final w = '${m[1]}\\'.toNativeUtf16();
  try {
    return _K32.getDriveType(w) == 2;
  } on Object {
    return false;
  } finally {
    calloc.free(w);
  }
}

/// A film read slower than this (MB/s) gets the hint (a USB 2 drive reads about 30).
const slowDriveMbPerS = 45.0;

// ---- the cache ----------------------------------------------------------------------------------------

/// What a film's read gave, kept on disk: ffprobe's answer, the subtitle texts, the sizes, mpv's subtitle tracks
/// and how fast it read, for the film's size and time.
class CachedFilmRead {
  CachedFilmRead({
    required this.size,
    required this.modifiedMs,
    required this.ffprobe,
    this.texts = const {},
    this.sizes,
    this.mpvSubs,
    this.mbPerS,
    this.removable = false,
    this.readAt = '',
    this.frameSideData = const [],
  });

  /// 0.39.0 (P12f): the first video frame's side data (HDR), when the picture might be HDR.
  final List<Map<String, Object?>> frameSideData;

  /// 0.39.0 (P12f): what the film says about itself.
  FilmTags get tags => FilmTags.fromFfprobe(ffprobe, frameSideData: frameSideData);

  final int size;
  final int modifiedMs;
  final Map<String, Object?> ffprobe;
  final Map<int, String?> texts;
  final FileSizes? sizes;

  /// mpv's subtitle tracks (P10), as [FilmSubTrack.toJson]; null: not read yet.
  List<Map<String, Object?>>? mpvSubs;
  final double? mbPerS;
  final bool removable;
  final String readAt;

  ProbeInfo get probe => ProbeInfo.fromFfprobe(ffprobe);

  /// Slow or removable: the hint ("copy it to the laptop's own disk").
  bool get slowDrive => removable || (mbPerS != null && mbPerS! < slowDriveMbPerS);

  Map<String, Object?> toJson() => {
        'format': 'inclusia-film-read',
        'version': 2,
        'size': size,
        'modified_ms': modifiedMs,
        'ffprobe': ffprobe,
        'texts': {for (final e in texts.entries) '${e.key}': e.value},
        if (sizes != null)
          'sizes': {
            'bytes': sizes!.bytes,
            'duration': sizes!.duration,
            'streams': [for (final s in sizes!.streams) {'index': s.index, 'type': s.type, 'codec': s.codec, 'bytes': s.bytes, 'how': s.how}],
          },
        'mpv_subs': ?mpvSubs,
        'mb_per_s': ?mbPerS,
        if (removable) 'removable': true,
        'read_at': readAt,
        if (frameSideData.isNotEmpty) 'frame_side_data': frameSideData,
      };

  static CachedFilmRead? fromJson(Object? j) {
    // version 2 (0.39.0): ffprobe's answer has the chapters; an older read is read again
    if (j is! Map || j['format'] != 'inclusia-film-read' || j['version'] != 2 || j['ffprobe'] is! Map) return null;
    final t = j['texts'] is Map ? j['texts'] as Map : const {};
    return CachedFilmRead(
      size: (j['size'] as num?)?.toInt() ?? -1,
      modifiedMs: (j['modified_ms'] as num?)?.toInt() ?? -1,
      ffprobe: (j['ffprobe'] as Map).cast<String, Object?>(),
      texts: {for (final e in t.entries) if (int.tryParse('${e.key}') != null) int.parse('${e.key}'): e.value as String?},
      sizes: j['sizes'] is Map ? FileSizes.fromJson((j['sizes'] as Map).cast<String, Object?>()) : null,
      mpvSubs: j['mpv_subs'] is List ? [for (final x in j['mpv_subs'] as List) if (x is Map) x.cast<String, Object?>()] : null,
      mbPerS: (j['mb_per_s'] as num?)?.toDouble(),
      removable: j['removable'] == true,
      readAt: '${j['read_at'] ?? ''}',
      frameSideData: [for (final x in (j['frame_side_data'] is List ? j['frame_side_data'] as List : const [])) if (x is Map) x.cast<String, Object?>()],
    );
  }
}

/// The reads kept in [dir] (`<state>/film-reads`), one file per film, by its path.
class FilmReadCache {
  FilmReadCache(this.dir);

  final String dir;

  String _file(String path) {
    final key = path.replaceAll('/', r'\').toLowerCase();
    return '$dir${Platform.pathSeparator}${sha1.convert(utf8.encode(key)).toString().substring(0, 24)}.json';
  }

  /// The film's read when its size and time are still those it was read at.
  CachedFilmRead? load(String path, {required int size, required DateTime modified}) {
    final f = File(_file(path));
    if (!f.existsSync()) return null;
    try {
      final c = CachedFilmRead.fromJson(jsonDecode(f.readAsStringSync()));
      if (c == null || c.size != size || c.modifiedMs != modified.millisecondsSinceEpoch) return null;
      return c;
    } on Object {
      return null;
    }
  }

  void save(String path, CachedFilmRead r) {
    try {
      Directory(dir).createSync(recursive: true);
      writeFileAtomicSync(_file(path), jsonEncode(r.toJson()));
    } on Object {
      return;
    }
  }
}
