// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The metadata strip's values (the design notes of the player "The metadata strip"): what mpv says about the
/// loaded film's picture and sound, the audio output and the dropped frames, and the few changes
/// worth a warning. Calm on purpose: values are only shown; a warning appears when something
/// changes badly during the film (frames dropped, the output closed, the format changed), stays as
/// plain amber text and never blinks.
library;

import '../msg.dart';

/// The film's picture: mpv's `video-params`.
class VideoInfo {
  const VideoInfo({
    this.width,
    this.height,
    this.aspect,
    this.aspectName,
    this.colormatrix,
    this.colorlevels,
    this.primaries,
    this.gamma,
    this.pixelformat,
  });

  final int? width;
  final int? height;

  /// The display aspect (width / height after the pixel aspect).
  final double? aspect;

  /// mpv's name for it ("16:9", "2.39:1"), when it has one.
  final String? aspectName;
  final String? colormatrix;

  /// `limited` (TV) or `full` (PC).
  final String? colorlevels;
  final String? primaries;
  final String? gamma;
  final String? pixelformat;

  static VideoInfo? fromMpv(Object? v) {
    if (v is! Map) return null;
    T? p<T>(String k) => v[k] is T ? v[k] as T : null;
    return VideoInfo(
      width: p<int>('w'),
      height: p<int>('h'),
      aspect: (v['aspect'] as num?)?.toDouble(),
      aspectName: p<String>('aspect-name'),
      colormatrix: p<String>('colormatrix'),
      colorlevels: p<String>('colorlevels'),
      primaries: p<String>('primaries'),
      gamma: p<String>('gamma'),
      pixelformat: p<String>('pixelformat'),
    );
  }

  /// The values whose change mid-film is worth a warning: the size, and the aspect to two decimals
  /// when both know it (mpv reports the picture more than once while a film opens).
  bool sameShape(VideoInfo o) =>
      width == o.width &&
      height == o.height &&
      (aspect == null || o.aspect == null || aspect!.toStringAsFixed(2) == o.aspect!.toStringAsFixed(2));
}

/// A sound format: mpv's `audio-params` / `audio-out-params`.
class AudioFormat {
  const AudioFormat({this.samplerate, this.channels, this.channelCount, this.format});

  final int? samplerate;

  /// The layout's name (quad, 7.1, stereo, 4.0, ...).
  final String? channels;
  final int? channelCount;

  /// The sample format (s16, floatp, ...).
  final String? format;

  static AudioFormat? fromMpv(Object? v) {
    if (v is! Map) return null;
    return AudioFormat(
      samplerate: v['samplerate'] is int ? v['samplerate'] as int : null,
      channels: v['channels'] is String ? v['channels'] as String : null,
      channelCount: v['channel-count'] is int ? v['channel-count'] as int : null,
      format: v['format'] is String ? v['format'] as String : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AudioFormat &&
      other.samplerate == samplerate &&
      other.channels == channels &&
      other.channelCount == channelCount &&
      other.format == format;

  @override
  int get hashCode => Object.hash(samplerate, channels, channelCount, format);

  @override
  String toString() =>
      '${samplerate == null ? '?' : '${(samplerate! / 1000).toStringAsFixed(samplerate! % 1000 == 0 ? 0 : 1)} kHz'} '
      '${channels ?? '?'} ${format ?? '?'}';
}

/// One snapshot for the strip.
class MediaView {
  const MediaView({
    this.video,
    this.fps,
    this.hwdec,
    this.audioIn,
    this.audioOut,
    this.ao,
    this.frameDrops,
    this.decoderDrops,
    this.warningMsgs = const [],
  });

  final VideoInfo? video;

  /// The film's frame rate (`container-fps`).
  final double? fps;

  /// The hardware decoder in use (`hwdec-current`; "no" = software).
  final String? hwdec;
  final AudioFormat? audioIn;

  /// What mpv sends to the card; null = the output is closed.
  final AudioFormat? audioOut;

  /// The audio driver (`current-ao`: wasapi, null, ...).
  final String? ao;

  /// Frames dropped since the film was loaded (`frame-drop-count`, `decoder-frame-drop-count`).
  final int? frameDrops;
  final int? decoderDrops;

  /// What changed badly, oldest first (at most [MediaWatch.maxWarnings]), with their codes.
  final List<Msg> warningMsgs;
  List<String> get warnings => [for (final w in warningMsgs) w.en];

  static const none = MediaView();

  bool get isEmpty => video == null && audioIn == null && audioOut == null && fps == null;
}

/// Turns mpv's property changes into [MediaView]s for one film at a time.
class MediaWatch {
  /// The properties the engine observes for the strip.
  static const properties = [
    'video-params', 'audio-params', 'audio-out-params', 'current-ao', 'hwdec-current', //
    'frame-drop-count', 'decoder-frame-drop-count',
  ];

  static const maxWarnings = 3;

  VideoInfo? _video;
  double? _fps;
  String? _hwdec;
  AudioFormat? _in;
  AudioFormat? _out;
  bool _outSeen = false;
  String? _ao;
  int? _drops, _dropsBase;
  int? _decDrops, _decDropsBase;
  final _warnings = <Msg>[];
  int _reportedDrops = 0;
  MediaView _view = MediaView.none;

  MediaView get view => _view;

  /// A new film (or none): everything starts again.
  void reset() {
    _video = null;
    _fps = null;
    _hwdec = null;
    _in = null;
    _out = null;
    _outSeen = false;
    _drops = _dropsBase = _decDrops = _decDropsBase = null;
    _reportedDrops = 0;
    _warnings.clear();
    _view = MediaView.none;
  }

  void setFps(double? fps) {
    _fps = fps;
    _build();
  }

  /// One property change. [pictureShown]: the film's own picture is on the projector (not armed
  /// behind the holding picture, not under BLACKOUT): only then is `video-params` the film's.
  /// [playing]: the film runs (not paused, not ended). [at]: the film time, for the warnings.
  void update(String name, Object? value, {required bool pictureShown, required bool playing, required String at}) {
    switch (name) {
      case 'video-params':
        final v = VideoInfo.fromMpv(value);
        if (v == null || !pictureShown) return; // keep the last known picture
        // (only while the film plays: mpv settles the picture while a film opens)
        if (playing && _video != null && !v.sameShape(_video!)) {
          final from = '${_video!.width}x${_video!.height}', to = '${v.width}x${v.height}';
          _warn(Msg('media.picture_changed', 'the picture changed at $at: $from -> $to', {'at': at, 'from': from, 'to': to}));
        }
        _video = v;
      case 'audio-params':
        final a = AudioFormat.fromMpv(value);
        if (a == null) return;
        if (playing && _in != null && a != _in) {
          _warn(Msg('media.sound_changed', 'the sound changed at $at: $_in -> $a', {'at': at, 'from': '$_in', 'to': '$a'}));
        }
        _in = a;
      case 'audio-out-params':
        final a = AudioFormat.fromMpv(value);
        if (a == null && _outSeen && playing) _warn(Msg('media.output_closed', 'the audio output closed at $at', {'at': at}));
        if (playing && a != null && _out != null && a != _out) {
          _warn(Msg('media.output_changed', 'the audio output changed at $at: $_out -> $a', {'at': at, 'from': '$_out', 'to': '$a'}));
        }
        if (a != null) _outSeen = true;
        _out = a;
      case 'current-ao':
        _ao = value is String ? value : null;
      case 'hwdec-current':
        _hwdec = value is String ? value : null;
      case 'frame-drop-count':
        if (value is! int) return;
        _dropsBase ??= value;
        _drops = value - _dropsBase!;
        _dropWarning(at);
      case 'decoder-frame-drop-count':
        if (value is! int) return;
        _decDropsBase ??= value;
        _decDrops = value - _decDropsBase!;
        _dropWarning(at);
      default:
        return;
    }
    _build();
  }

  /// One warning line for the drops, updated as they grow (not a new line for every frame).
  void _dropWarning(String at) {
    final n = (_drops ?? 0) + (_decDrops ?? 0);
    if (n <= _reportedDrops) return;
    final text = Msg('media.drops', 'dropped frames: $n so far (last at $at)', {'n': n, 'at': at});
    if (_reportedDrops > 0) _warnings.removeWhere((w) => w.code == 'media.drops');
    _reportedDrops = n;
    _warn(text);
  }

  void _warn(Msg w) {
    _warnings.add(w);
    if (_warnings.length > maxWarnings) _warnings.removeAt(0);
  }

  void _build() => _view = MediaView(
        video: _video,
        fps: _fps,
        hwdec: _hwdec,
        audioIn: _in,
        audioOut: _out,
        ao: _ao,
        frameDrops: _drops,
        decoderDrops: _decDrops,
        warningMsgs: List.unmodifiable(_warnings),
      );
}
