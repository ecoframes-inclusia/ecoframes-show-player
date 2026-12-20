// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// A film's streams as the recogniser reads them (P11l): from ffprobe's JSON (`-show_format
/// -show_streams`, as tools/media/tracks.py reads them) or, where no ffprobe is installed, from the
/// pinned mpv's `track-list` with FFmpeg's demuxer (`--demuxer=lavf`).
///
/// What mpv cannot say (measured on mpv 0.40.0, the design notes of the player "Film sound and subtitles"):
/// the `original`, `dub`, `comment`, `descriptions` and `captions` flags; its own Matroska reader
/// (without `--demuxer=lavf`) does not report `hearing_impaired` and `visual_impaired` either. For a
/// flagged track without a title it makes one up ("visual impaired", "hearing impaired"): dropped
/// here, the flag says it.
library;

/// One stream.
class ProbeStream {
  const ProbeStream({
    required this.index,
    required this.type,
    this.codec,
    this.channels,
    this.layout,
    this.sampleRate = 0,
    this.duration,
    this.bitRate,
    this.tags = const {},
    this.flags = const [],
  });

  /// Its index in the file (ffprobe's `index`, mpv's `ff-index`).
  final int index;

  /// `audio`, `subtitle`, `video` (ffprobe's codec_type; mpv's `sub` becomes `subtitle`).
  final String type;
  final String? codec;
  final int? channels;
  final String? layout;
  final int sampleRate;

  /// The stream's own duration as written (seconds, or a tag such as `00:01:02.500000000`).
  final String? duration;

  /// ffprobe's `bit_rate` (bits per second, as written), when it says.
  final String? bitRate;

  /// The tags with lower-case keys (`language`, `title`, `handler_name`, `duration`, ...).
  final Map<String, String> tags;

  /// The flags that are set (ffprobe's disposition names), sorted.
  final List<String> flags;

  bool get attachedPic => flags.contains('attached_pic');
}

/// A film's streams and its container.
class ProbeInfo {
  const ProbeInfo({required this.streams, this.formatName, this.duration, this.source = 'ffprobe'});

  /// ffprobe's JSON.
  factory ProbeInfo.fromFfprobe(Map<String, Object?> j) {
    final fmt = j['format'] is Map ? j['format']! as Map<String, Object?> : const <String, Object?>{};
    final out = <ProbeStream>[];
    for (final s in (j['streams'] as List?) ?? const []) {
      if (s is! Map) continue;
      final tags = <String, String>{
        for (final e in ((s['tags'] as Map?) ?? const {}).entries) (e.key as String).toLowerCase(): '${e.value}',
      };
      final disp = (s['disposition'] as Map?) ?? const {};
      final flags = [for (final e in disp.entries) if (e.value == 1) e.key as String]..sort();
      out.add(ProbeStream(
        index: (s['index'] as num?)?.toInt() ?? out.length,
        type: '${s['codec_type'] ?? ''}',
        codec: s['codec_name'] as String?,
        channels: (s['channels'] as num?)?.toInt(),
        layout: s['channel_layout'] as String?,
        sampleRate: int.tryParse('${s['sample_rate'] ?? 0}') ?? 0,
        duration: s['duration'] == null ? null : '${s['duration']}',
        bitRate: s['bit_rate'] == null ? null : '${s['bit_rate']}',
        tags: tags,
        flags: flags,
      ));
    }
    return ProbeInfo(
      streams: out,
      formatName: fmt['format_name'] as String?,
      duration: fmt['duration'] == null ? null : '${fmt['duration']}',
    );
  }

  /// mpv's `track-list` (with `--demuxer=lavf`), its `file-format` and `duration`.
  factory ProbeInfo.fromMpv(List<Object?> trackList, {String? fileFormat, num? duration}) {
    final out = <ProbeStream>[];
    for (final t in trackList) {
      if (t is! Map || t['external'] == true) continue;
      final type = switch (t['type']) { 'sub' => 'subtitle', final String x => x, _ => '' };
      final meta = <String, String>{
        for (final e in ((t['metadata'] as Map?) ?? const {}).entries) (e.key as String).toLowerCase(): '${e.value}',
      };
      final flags = <String>[
        if (t['default'] == true) 'default',
        if (t['forced'] == true) 'forced',
        if (t['hearing-impaired'] == true) 'hearing_impaired',
        if (t['visual-impaired'] == true) 'visual_impaired',
        if (t['albumart'] == true) 'attached_pic',
      ]..sort();
      var title = t['title'] as String?;
      if ((title == 'visual impaired' && flags.contains('visual_impaired')) ||
          (title == 'hearing impaired' && flags.contains('hearing_impaired'))) {
        title = null;
      }
      final tags = <String, String>{
        ...meta,
        if (t['lang'] is String) 'language': t['lang']! as String,
        'title': ?title,
      }..removeWhere((k, v) => k == 'title' && title == null);
      out.add(ProbeStream(
        index: (t['ff-index'] as num?)?.toInt() ?? out.length,
        type: type,
        codec: t['codec'] as String?,
        channels: (t['demux-channel-count'] as num?)?.toInt(),
        layout: t['demux-channels'] as String?,
        sampleRate: (t['demux-samplerate'] as num?)?.toInt() ?? 0,
        tags: tags,
        flags: flags,
      ));
    }
    out.sort((a, b) => a.index.compareTo(b.index));
    return ProbeInfo(streams: out, formatName: fileFormat, duration: duration?.toString(), source: 'mpv');
  }

  final List<ProbeStream> streams;
  final String? formatName;
  final String? duration;

  /// `ffprobe` or `mpv`.
  final String source;

  /// The flags this source cannot see.
  List<String> get blindFlags => source == 'mpv' ? const ['original', 'dub', 'comment', 'descriptions', 'captions'] : const [];
}

/// A duration as written (seconds, or H:M:S.f); null when it is not one.
double? parseDuration(String? v) {
  if (v == null || v.isEmpty) return null;
  if (v.contains(':')) {
    final p = v.split(':');
    if (p.length != 3) return null;
    final h = int.tryParse(p[0]), m = int.tryParse(p[1]), s = double.tryParse(p[2]);
    return h == null || m == null || s == null ? null : h * 3600 + m * 60 + s;
  }
  return double.tryParse(v);
}

/// tracks.py's `container_of`: mkv, mp4, mov, mxf, else the extension.
String containerOf(String path, String? formatName) {
  final name = formatName ?? '';
  final dot = path.lastIndexOf('.');
  final ext = dot >= 0 && !path.substring(dot).contains(RegExp(r'[\\/]')) ? path.substring(dot).toLowerCase() : '';
  if (name.contains('matroska') || name == 'mkv' || const {'.mkv', '.mka', '.webm'}.contains(ext)) return 'mkv';
  if (ext == '.mov') return 'mov';
  if (name.contains('mp4') || name.contains('mov')) return const {'.mp4', '.m4v', '.m4a'}.contains(ext) ? 'mp4' : 'mov';
  if (name.contains('mxf')) return 'mxf';
  return ext.isNotEmpty ? ext.substring(1) : name;
}
