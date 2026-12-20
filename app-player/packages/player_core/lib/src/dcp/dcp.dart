// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// DCPs in the Show Player (0.37.0, P12d; ADR-0027 point 4 "convert once, play the copy"; tools/media/README.md
/// "DCPs"): a folder with an ASSETMAP added to the playlist is read with media's `dcp.py info --json` (schema
/// `inclusia.dcp-info/1`) into the item's `dcp` record (an addition to the show file); before show day it is
/// converted once, in a process of its own, by `dcp.py convert --progress json` (the hashes, then the picture in
/// parts of 60 s: run again, it resumes), and the copy (an MKV with its tracks.json, the subtitles as SRT files)
/// then replaces the folder in the item, so it plays like any film. An encrypted DCP (a KDM and a cinema server),
/// a version file without its original version and a 3D DCP are refused in plain words; nothing plays from a
/// DCP folder.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../captions/spoken_subs.dart' show findMediaScript, findPython;
import '../show/show.dart';

/// The show file's key in an item.
const dcpKey = 'dcp';

/// dcp.py's exit codes.
const dcpExitProblems = 1, dcpExitUsage = 2, dcpExitEncrypted = 4, dcpExitNoOv = 5, dcpExitUnsupported = 6, dcpExitNoSpace = 7, dcpExitInterrupted = 130;

/// A folder with an ASSETMAP (Interop `ASSETMAP`, SMPTE `ASSETMAP.xml`): a DCP.
bool isDcpFolder(String path) {
  if (!FileSystemEntity.isDirectorySync(path)) return false;
  final sep = Platform.pathSeparator;
  return File('$path${sep}ASSETMAP').existsSync() || File('$path${sep}ASSETMAP.xml').existsSync();
}

/// The bytes of every file in [folder] (its size on disk, for the card).
int folderBytes(String folder) {
  var n = 0;
  try {
    for (final e in Directory(folder).listSync(recursive: true, followLinks: false)) {
      if (e is File) n += e.lengthSync();
    }
  } on FileSystemException {
    return n;
  }
  return n;
}

/// The state of a DCP item.
enum DcpState {
  /// Read, not converted yet: it cannot play.
  notConverted('not_converted'),

  /// The copy replaced the folder: it plays like any film.
  converted('converted'),

  /// The conversion failed (the message says why); Convert again resumes.
  failed('failed'),

  /// Encrypted: refused (a KDM and a cinema server); nothing plays.
  encrypted('encrypted'),

  /// Refused otherwise: a version file without its original version, a 3D DCP, not readable.
  refused('refused');

  const DcpState(this.json);
  final String json;

  static DcpState of(Object? v) => values.where((s) => s.json == v).firstOrNull ?? notConverted;
}

/// One subtitle or caption track of a DCP.
class DcpSubtitle {
  const DcpSubtitle({this.kind = 'subtitle', this.language, this.format = '', this.images = 0});

  /// subtitle, or ccap (closed captions).
  final String kind;
  final String? language;
  final String format;

  /// Image subtitles (PNG): counted, not converted.
  final int images;

  Map<String, Object?> toJson() => {'kind': kind, 'language': language, 'format': format, if (images > 0) 'images': images};
  static DcpSubtitle fromJson(Map<Object?, Object?> m) => DcpSubtitle(
        kind: '${m['kind'] ?? 'subtitle'}',
        language: m['language'] is String ? m['language'] as String : null,
        format: '${m['format'] ?? ''}',
        images: (m['images'] as num?)?.toInt() ?? 0,
      );
}

/// The item's `dcp` record: what dcp.py read, the estimate, the state, and the copy once converted.
class DcpRecord {
  const DcpRecord({
    required this.folder,
    this.state = DcpState.notConverted,
    this.title = '',
    this.cplId,
    this.cpls = 1,
    this.standard = '',
    this.kind = '',
    this.reels = 0,
    this.reelFrames = const [],
    this.editRate = '',
    this.fps = 0,
    this.seconds = 0,
    this.width = 0,
    this.height = 0,
    this.container = '',
    this.channels = 0,
    this.labels = const [],
    this.audioLanguage,
    this.subtitles = const [],
    this.bytes = 0,
    this.message,
    this.estimateS,
    this.estimateEncoder,
    this.altCodec,
    this.altEncoder,
    this.altS,
    this.copy,
    this.converted,
    this.ov,
  });

  /// The DCP folder (as the show file writes paths).
  final String folder;
  final DcpState state;

  /// The CPL's title (the ISDCF name).
  final String title;
  final String? cplId;
  final int cpls;

  /// Interop or SMPTE.
  final String standard;

  /// feature, trailer, short, ...
  final String kind;
  final int reels;

  /// 0.39.0 (P12f): each reel's length in frames (its picture's duration), for the reel boundaries.
  final List<int> reelFrames;

  /// 0.39.0 (P12f): where each reel after the first starts, in seconds of the converted film (0 when unknown).
  List<double> get reelStarts {
    if (fps <= 0 || reelFrames.length < 2 || reelFrames.any((f) => f <= 0)) return const [];
    final out = <double>[];
    var t = 0;
    for (final f in reelFrames.take(reelFrames.length - 1)) {
      t += f;
      out.add(t / fps);
    }
    return out;
  }
  final String editRate;
  final double fps;
  final double seconds;
  final int width;
  final int height;

  /// flat, scope, ...
  final String container;
  final int channels;
  final List<String> labels;
  final String? audioLanguage;
  final List<DcpSubtitle> subtitles;

  /// The folder's bytes.
  final int bytes;

  /// The refusal or the failure, in the tool's words.
  final String? message;

  /// The conversion's time on this computer (`info --estimate`), its encoder, and the faster hardware H.264
  /// one when HEVC runs in software.
  final double? estimateS;
  final String? estimateEncoder;
  final String? altCodec;
  final String? altEncoder;
  final double? altS;

  /// The show copy (MKV) once converted, and when.
  final String? copy;
  final String? converted;

  /// The original version's folder of a version file (`--ov`).
  final String? ov;

  bool get plays => state == DcpState.converted;

  static DcpRecord? of(ShowItem item) => fromJson(item.extra[dcpKey]);

  /// From `dcp.py info --json` (and `--estimate`) for [folder].
  factory DcpRecord.fromInfo(String folder, Map<String, Object?> j, {int bytes = 0, String? ov}) {
    final cpl = j['cpl'] is Map ? j['cpl']! as Map : const {};
    final pic = j['picture'] is Map ? j['picture']! as Map : const {};
    final snd = j['sound'] is Map ? j['sound']! as Map : const {};
    final lang = j['audio_language'] is Map ? (j['audio_language']! as Map)['language'] : null;
    final est = j['estimate'] is Map ? j['estimate']! as Map : null;
    final alt = est?['alternative'] is Map ? est!['alternative'] as Map : null;
    final encrypted = j['encrypted'] == true;
    final missing = j['missing_message'];
    return DcpRecord(
      folder: folder,
      state: encrypted ? DcpState.encrypted : (missing is String ? DcpState.refused : DcpState.notConverted),
      message: missing is String ? missing : null,
      title: '${cpl['title'] ?? ''}',
      cplId: cpl['id'] is String ? cpl['id'] as String : null,
      cpls: j['cpls'] is List ? (j['cpls']! as List).length : 1,
      standard: '${j['standard'] ?? ''}',
      kind: '${cpl['kind'] ?? ''}',
      reels: j['reels'] is List ? (j['reels']! as List).length : 0,
      reelFrames: [for (final r in (j['reels'] is List ? j['reels']! as List : const [])) if (r is Map) (r['frames'] as num?)?.toInt() ?? 0],
      editRate: '${j['edit_rate'] ?? ''}',
      fps: (j['fps'] as num?)?.toDouble() ?? 0,
      seconds: (j['seconds'] as num?)?.toDouble() ?? 0,
      width: (pic['width'] as num?)?.toInt() ?? 0,
      height: (pic['height'] as num?)?.toInt() ?? 0,
      container: '${pic['container'] ?? ''}',
      channels: (snd['channels'] as num?)?.toInt() ?? 0,
      labels: [for (final l in (snd['labels'] is List ? snd['labels'] as List : const [])) '$l'],
      audioLanguage: lang is String ? lang : null,
      subtitles: [for (final s in (j['subtitles'] is List ? j['subtitles']! as List : const [])) if (s is Map) DcpSubtitle.fromJson(s)],
      bytes: bytes,
      estimateS: (est?['seconds'] as num?)?.toDouble(),
      estimateEncoder: est?['encoder'] as String?,
      altCodec: alt?['codec'] as String?,
      altEncoder: alt?['encoder'] as String?,
      altS: (alt?['seconds'] as num?)?.toDouble(),
      ov: ov,
    );
  }

  DcpRecord copyWith({DcpState? state, String? message, bool clearMessage = false, String? copy, String? converted, double? estimateS, String? estimateEncoder, String? altCodec, String? altEncoder, double? altS}) => DcpRecord(
        folder: folder,
        state: state ?? this.state,
        message: clearMessage ? null : (message ?? this.message),
        title: title,
        cplId: cplId,
        cpls: cpls,
        standard: standard,
        kind: kind,
        reels: reels,
        reelFrames: reelFrames,
        editRate: editRate,
        fps: fps,
        seconds: seconds,
        width: width,
        height: height,
        container: container,
        channels: channels,
        labels: labels,
        audioLanguage: audioLanguage,
        subtitles: subtitles,
        bytes: bytes,
        estimateS: estimateS ?? this.estimateS,
        estimateEncoder: estimateEncoder ?? this.estimateEncoder,
        altCodec: altCodec ?? this.altCodec,
        altEncoder: altEncoder ?? this.altEncoder,
        altS: altS ?? this.altS,
        copy: copy ?? this.copy,
        converted: converted ?? this.converted,
        ov: ov,
      );

  Map<String, Object?> toJson() => {
        'folder': folder,
        'state': state.json,
        if (message != null) 'message': message,
        'title': title,
        if (cplId != null) 'cpl': cplId,
        if (cpls > 1) 'cpls': cpls,
        'standard': standard,
        'kind': kind,
        'reels': reels,
        if (reelFrames.isNotEmpty) 'reel_frames': reelFrames,
        'edit_rate': editRate,
        'fps': fps,
        'seconds': seconds,
        'picture': {'width': width, 'height': height, 'container': container},
        'sound': {'channels': channels, 'labels': labels, 'language': audioLanguage},
        'subtitles': [for (final s in subtitles) s.toJson()],
        'bytes': bytes,
        if (estimateS != null) 'estimate': {'seconds': estimateS, 'encoder': estimateEncoder, if (altCodec != null) 'alternative': {'codec': altCodec, 'encoder': altEncoder, 'seconds': altS}},
        if (copy != null) 'copy': copy,
        if (converted != null) 'converted': converted,
        if (ov != null) 'ov': ov,
      };

  static DcpRecord? fromJson(Object? v) {
    if (v is! Map || v['folder'] is! String) return null;
    final pic = v['picture'] is Map ? v['picture'] as Map : const {};
    final snd = v['sound'] is Map ? v['sound'] as Map : const {};
    final est = v['estimate'] is Map ? v['estimate'] as Map : null;
    final alt = est?['alternative'] is Map ? est!['alternative'] as Map : null;
    return DcpRecord(
      folder: v['folder'] as String,
      state: DcpState.of(v['state']),
      message: v['message'] is String ? v['message'] as String : null,
      title: '${v['title'] ?? ''}',
      cplId: v['cpl'] is String ? v['cpl'] as String : null,
      cpls: (v['cpls'] as num?)?.toInt() ?? 1,
      standard: '${v['standard'] ?? ''}',
      kind: '${v['kind'] ?? ''}',
      reels: (v['reels'] as num?)?.toInt() ?? 0,
      reelFrames: [for (final f in (v['reel_frames'] is List ? v['reel_frames'] as List : const [])) (f as num?)?.toInt() ?? 0],
      editRate: '${v['edit_rate'] ?? ''}',
      fps: (v['fps'] as num?)?.toDouble() ?? 0,
      seconds: (v['seconds'] as num?)?.toDouble() ?? 0,
      width: (pic['width'] as num?)?.toInt() ?? 0,
      height: (pic['height'] as num?)?.toInt() ?? 0,
      container: '${pic['container'] ?? ''}',
      channels: (snd['channels'] as num?)?.toInt() ?? 0,
      labels: [for (final l in (snd['labels'] is List ? snd['labels'] as List : const [])) '$l'],
      audioLanguage: snd['language'] is String ? snd['language'] as String : null,
      subtitles: [for (final s in (v['subtitles'] is List ? v['subtitles'] as List : const [])) if (s is Map) DcpSubtitle.fromJson(s)],
      bytes: (v['bytes'] as num?)?.toInt() ?? 0,
      estimateS: (est?['seconds'] as num?)?.toDouble(),
      estimateEncoder: est?['encoder'] as String?,
      altCodec: alt?['codec'] as String?,
      altEncoder: alt?['encoder'] as String?,
      altS: (alt?['seconds'] as num?)?.toDouble(),
      copy: v['copy'] is String ? v['copy'] as String : null,
      converted: v['converted'] is String ? v['converted'] as String : null,
      ov: v['ov'] is String ? v['ov'] as String : null,
    );
  }
}

/// A DCP dcp.py refused: its exit code and its words.
class DcpRefusal implements Exception {
  const DcpRefusal(this.code, this.message);

  /// 2 not a DCP, 4 encrypted, 5 a VF without its OV, 6 not supported (3D), 7 no disk space, 130 interrupted,
  /// -1 not started or stopped.
  final int code;
  final String message;

  DcpState get state => code == dcpExitEncrypted ? DcpState.encrypted : (code == dcpExitNoOv || code == dcpExitUnsupported || code == dcpExitUsage ? DcpState.refused : DcpState.failed);

  @override
  String toString() => 'dcp.py ($code): $message';
}

/// One line of `convert --progress json`.
class DcpEvent {
  const DcpEvent(this.json);

  final Map<String, Object?> json;

  /// stage, progress, message, done, error
  String get event => '${json['event']}';

  /// hash, convert, join
  String get stage => '${json['stage'] ?? ''}';
  double? get percent => (json['percent'] as num?)?.toDouble();
  double? get etaS => (json['eta_s'] as num?)?.toDouble();
  double? get rate => (json['rate'] as num?)?.toDouble();
  String get text => '${json['text'] ?? json['message'] ?? ''}';
}

/// What a finished conversion made.
class DcpConverted {
  const DcpConverted({required this.out, this.tracksJson, this.subtitles = const [], this.problems = const [], this.encoder = ''});

  final String out;
  final String? tracksJson;

  /// The SRT files of its subtitles, with their language and kind.
  final List<({String srt, String? language, String kind})> subtitles;
  final List<String> problems;
  final String encoder;

  static DcpConverted fromJson(Map<String, Object?> j) => DcpConverted(
        out: '${j['out']}',
        tracksJson: j['tracks_json'] as String?,
        subtitles: [
          for (final s in (j['subtitles'] is List ? j['subtitles']! as List : const []))
            if (s is Map && s['srt'] is String) (srt: s['srt'] as String, language: s['language'] as String?, kind: '${s['kind'] ?? 'subtitle'}'),
        ],
        problems: [for (final p in (j['problems'] is List ? j['problems']! as List : const [])) '$p'],
        encoder: '${j['encoder'] ?? ''}',
      );
}

/// media's dcp.py and the Python that runs it.
class DcpTool {
  DcpTool({required this.python, required this.script});

  final String python;
  final String script;
  Process? _p;
  var _stopped = false;

  /// dcp.py from `AURACAST_MEDIA_TOOLS`, a `tools/media` above the app, or the package's `app\data\media`; a
  /// Python 3 from `AURACAST_PY`, the tools venv or the PATH.
  static Future<DcpTool?> find({String? from, String? exeDir}) async {
    final s = findMediaScript('dcp.py', from: from, exeDir: exeDir);
    if (s == null) return null;
    final py = await findPython();
    return py == null ? null : DcpTool(python: py, script: s);
  }

  List<String> _sel(String? cpl, String? ov) => [if (cpl != null) ...['--cpl', cpl], if (ov != null) ...['--ov', ov]];

  /// `info --json` (with [estimate]: how long a conversion takes here, a few seconds more). Throws
  /// [DcpRefusal] for an encrypted DCP (4), a VF without its OV (5), 3D (6), not a DCP (2).
  Future<Map<String, Object?>> info(String folder, {bool estimate = false, String? cpl, String? ov, Duration timeout = const Duration(minutes: 5)}) async {
    final ProcessResult r;
    try {
      r = await Process.run(python, ['-I', script, 'info', folder, ..._sel(cpl, ov), if (estimate) '--estimate', '--json'],
              stdoutEncoding: utf8, stderrEncoding: utf8, environment: const {'PYTHONIOENCODING': 'utf-8'})
          .timeout(timeout);
    } on TimeoutException {
      throw const DcpRefusal(-1, 'dcp.py did not answer');
    } on ProcessException catch (e) {
      throw DcpRefusal(-1, e.message);
    }
    if (r.exitCode != 0) throw DcpRefusal(r.exitCode, _message('${r.stderr}'));
    final j = jsonDecode('${r.stdout}');
    if (j is! Map<String, Object?> || j['schema'] != 'inclusia.dcp-info/1') throw const DcpRefusal(dcpExitUsage, 'not dcp.py\'s answer');
    return j;
  }

  /// The tool's words without its "ERROR:" / "ENCRYPTED:" prefix (the last line that says something).
  static String _message(String stderr) {
    final lines = [for (final l in const LineSplitter().convert(stderr)) if (l.trim().isNotEmpty) l.trim()];
    if (lines.isEmpty) return '';
    return lines.last.replaceFirst(RegExp(r'^[A-Z][A-Z ]+:\s*'), '');
  }

  /// `convert --progress json` into [out] (hours; the same command again resumes): every line to [onEvent];
  /// the copy when done. Throws [DcpRefusal] (130 or -1 when stopped).
  Future<DcpConverted> convert(String folder, String out, {String? codec, String? cpl, String? ov, void Function(DcpEvent e)? onEvent}) async {
    _stopped = false;
    final Process p;
    try {
      p = await Process.start(python, ['-I', script, 'convert', folder, '--out', out, ..._sel(cpl, ov), if (codec != null) ...['--codec', codec], '--progress', 'json'],
          environment: const {'PYTHONIOENCODING': 'utf-8'});
    } on ProcessException catch (e) {
      throw DcpRefusal(-1, e.message);
    }
    _p = p;
    DcpConverted? done;
    DcpRefusal? error;
    final err = StringBuffer();
    final lines = p.stdout.transform(utf8.decoder).transform(const LineSplitter()).forEach((l) {
      Object? j;
      try {
        j = jsonDecode(l);
      } on FormatException {
        return;
      }
      if (j is! Map<String, Object?>) return;
      final e = DcpEvent(j);
      if (e.event == 'done') done = DcpConverted.fromJson(j);
      if (e.event == 'error') error = DcpRefusal((j['code'] as num?)?.toInt() ?? 1, e.text);
      onEvent?.call(e);
    });
    final errs = p.stderr.transform(utf8.decoder).forEach(err.write);
    final code = await p.exitCode;
    await lines;
    await errs;
    _p = null;
    if (_stopped) throw const DcpRefusal(dcpExitInterrupted, 'stopped: Convert again to go on where it stopped');
    final d = done;
    if (code == 0 && d != null) return d;
    throw error ?? DcpRefusal(code, _message('$err').isEmpty ? 'dcp.py ended ($code)' : _message('$err'));
  }

  bool get running => _p != null;

  /// Stops a conversion (it resumes from its last part when started again).
  void stop() {
    _stopped = true;
    _p?.kill();
  }
}

/// Where the copy of a DCP goes: next to its folder, named after it (`<folder>.mkv`).
String dcpCopyPath(String folder) {
  final f = folder.endsWith('\\') || folder.endsWith('/') ? folder.substring(0, folder.length - 1) : folder;
  return '$f.mkv';
}
