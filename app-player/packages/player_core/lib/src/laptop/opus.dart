// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// libopus through dart:ffi (the encoder service's codec; libopus 1.5.2 built with the patched mpv,
/// app-player/tools/mpv16/build.sh, `libopus-0.dll` next to mpv.exe and in the package): one mono
/// encoder per phone stream, 48 kHz, 20 ms frames, CBR, no DTX, no in-band FEC (docs/multicast.md
/// "The input port and its messages": advised settings; ADR-0025: 128 kbit/s). 0.51.0 (P17, ADR-0036): a
/// stereo version's stream gets a 2-channel encoder ([OpusEncoder] with channels 2, forced stereo: every packet's
/// TOC has the s bit, as codec 2 asks), at the same bitrate (a CBR packet has the same size mono or stereo).
library;

import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

const opusApplicationAudio = 2049;
const opusSignalMusic = 3002;
const _setBitrate = 4002;
const _setVbr = 4006;
const _setComplexity = 4010;
const _setInbandFec = 4012;
const _setPacketLossPerc = 4014;
const _setDtx = 4016;
const _setForceChannels = 4022;
const _setSignal = 4024;
const _getLookahead = 4027;
const _resetState = 4028;

typedef _CreateN = Pointer<Void> Function(Int32, Int32, Int32, Pointer<Int32>);
typedef _Create = Pointer<Void> Function(int, int, int, Pointer<Int32>);
typedef _CtlIntN = Int32 Function(Pointer<Void>, Int32, VarArgs<(Int32,)>);
typedef _CtlInt = int Function(Pointer<Void>, int, int);
typedef _CtlPtrN = Int32 Function(Pointer<Void>, Int32, VarArgs<(Pointer<Int32>,)>);
typedef _CtlPtr = int Function(Pointer<Void>, int, Pointer<Int32>);
typedef _Ctl0N = Int32 Function(Pointer<Void>, Int32);
typedef _Ctl0 = int Function(Pointer<Void>, int);
typedef _EncodeN = Int32 Function(Pointer<Void>, Pointer<Float>, Int32, Pointer<Uint8>, Int32);
typedef _Encode = int Function(Pointer<Void>, Pointer<Float>, int, Pointer<Uint8>, int);

class OpusException implements Exception {
  const OpusException(this.message);
  final String message;
  @override
  String toString() => 'OpusException: $message';
}

/// The loaded library.
class OpusLib {
  OpusLib._(this.path, DynamicLibrary l)
      : _create = l.lookupFunction<_CreateN, _Create>('opus_encoder_create'),
        _destroy = l.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('opus_encoder_destroy'),
        _ctlInt = l.lookupFunction<_CtlIntN, _CtlInt>('opus_encoder_ctl'),
        _ctlPtr = l.lookupFunction<_CtlPtrN, _CtlPtr>('opus_encoder_ctl'),
        _ctl0 = l.lookupFunction<_Ctl0N, _Ctl0>('opus_encoder_ctl'),
        _encode = l.lookupFunction<_EncodeN, _Encode>('opus_encode_float', isLeaf: true),
        version = l.lookupFunction<Pointer<Utf8> Function(), Pointer<Utf8> Function()>('opus_get_version_string')().toDartString();

  final String path;
  final String version;
  final _Create _create;
  final void Function(Pointer<Void>) _destroy;
  final _CtlInt _ctlInt;
  final _CtlPtr _ctlPtr;
  final _Ctl0 _ctl0;
  final _Encode _encode;

  static OpusLib? _loaded;

  /// libopus from [path] (a DLL file), else `libopus-0.dll` next to this program (the package's
  /// inclusia_encoder.exe). Never from the PATH (0.30.0): another program's libopus there could be
  /// any version, and a test run under dart.exe would look in the Dart SDK's folder.
  static OpusLib load([String? path]) {
    final l = _loaded;
    if (l != null && (path == null || path == l.path)) return l;
    final tries = <String>[path ?? nextToProgram()];
    Object? err;
    for (final t in tries) {
      try {
        return _loaded = OpusLib._(t, DynamicLibrary.open(t));
      } on Object catch (e) {
        err = e;
      }
    }
    throw OpusException('cannot load libopus (${tries.join(', ')}): $err');
  }

  /// `libopus-0.dll` in the running program's folder.
  static String nextToProgram() => '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}libopus-0.dll';
}

/// One mono encoder at 48 kHz.
class OpusMonoEncoder extends OpusEncoder {
  OpusMonoEncoder(super.lib, {super.bitrate, super.complexity}) : super(channels: 1);
}

/// 0.51.0 (P17): one encoder of [channels] (1 or 2) at 48 kHz; a stereo one always codes both channels
/// (OPUS_SET_FORCE_CHANNELS 2: never a mono packet, whatever the bitrate).
class OpusEncoder {
  OpusEncoder(this.lib, {this.channels = 1, this.bitrate = 128000, this.complexity = 10}) {
    if (channels != 1 && channels != 2) throw ArgumentError('1 or 2 channels');
    final err = calloc<Int32>();
    try {
      _st = lib._create(48000, channels, opusApplicationAudio, err);
      if (_st == nullptr || err.value != 0) throw OpusException('opus_encoder_create: ${err.value}');
    } finally {
      calloc.free(err);
    }
    _set(_setBitrate, bitrate);
    _set(_setVbr, 0);
    _set(_setComplexity, complexity);
    _set(_setDtx, 0);
    _set(_setInbandFec, 0);
    _set(_setPacketLossPerc, 0);
    _set(_setSignal, opusSignalMusic);
    if (channels == 2) _set(_setForceChannels, 2);
    final p = calloc<Int32>();
    try {
      final r = lib._ctlPtr(_st, _getLookahead, p);
      if (r != 0) throw OpusException('OPUS_GET_LOOKAHEAD: $r');
      lookahead = p.value;
    } finally {
      calloc.free(p);
    }
    _pcm = calloc<Float>(960 * channels);
    _out = calloc<Uint8>(_maxBytes);
  }

  static const _maxBytes = 1275;
  final OpusLib lib;

  /// 1 (mono) or 2 (stereo: the samples interleaved L, R).
  final int channels;
  final int bitrate;
  final int complexity;
  late final Pointer<Void> _st;
  late final Pointer<Float> _pcm;
  late final Pointer<Uint8> _out;

  /// OPUS_GET_LOOKAHEAD in samples at 48 kHz (312 for AUDIO).
  late final int lookahead;
  bool _closed = false;

  void _set(int req, int v) {
    final r = lib._ctlInt(_st, req, v);
    if (r != 0) throw OpusException('opus_encoder_ctl($req, $v): $r');
  }

  /// One 20 ms frame (960 samples, -1..1; stereo: 960 pairs interleaved L, R) -> one Opus packet of at most
  /// [maxBytes] bytes.
  Uint8List encode(Float32List pcm, {int maxBytes = 512}) {
    if (_closed) throw const OpusException('closed');
    if (pcm.length != 960 * channels) throw ArgumentError('${960 * channels} samples');
    _pcm.asTypedList(960 * channels).setAll(0, pcm);
    final n = lib._encode(_st, _pcm, 960, _out, maxBytes.clamp(1, _maxBytes));
    if (n < 0) throw OpusException('opus_encode_float: $n');
    return Uint8List.fromList(_out.asTypedList(n));
  }

  /// A fresh start (after a gap or a new epoch): no prediction from the sound before.
  void reset() {
    if (!_closed) lib._ctl0(_st, _resetState);
  }

  void close() {
    if (_closed) return;
    _closed = true;
    lib._destroy(_st);
    calloc.free(_pcm);
    calloc.free(_out);
  }
}

/// One mono decoder at 48 kHz (tests and the loopback hub stub: what the phones would hear). A stereo packet
/// decodes to its mono mix (libopus: (L + R) / 2, rule 3).
class OpusMonoDecoder extends OpusDecoder {
  OpusMonoDecoder(super.lib) : super(channels: 1);
}

/// 0.51.0 (P17): one decoder of [channels] (1 or 2) at 48 kHz (tests: what a stereo phone would hear).
class OpusDecoder {
  OpusDecoder(this.lib, {this.channels = 1}) {
    if (channels != 1 && channels != 2) throw ArgumentError('1 or 2 channels');
    final l = DynamicLibrary.open(lib.path);
    _destroy = l.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('opus_decoder_destroy');
    _decode = l.lookupFunction<Int32 Function(Pointer<Void>, Pointer<Uint8>, Int32, Pointer<Float>, Int32, Int32),
        int Function(Pointer<Void>, Pointer<Uint8>, int, Pointer<Float>, int, int)>('opus_decode_float');
    final err = calloc<Int32>();
    try {
      _st = l.lookupFunction<_CreateDecN, _CreateDec>('opus_decoder_create')(48000, channels, err);
      if (_st == nullptr || err.value != 0) throw OpusException('opus_decoder_create: ${err.value}');
    } finally {
      calloc.free(err);
    }
    _pcm = calloc<Float>(5760 * channels);
    _in = calloc<Uint8>(1275);
  }

  final OpusLib lib;
  final int channels;
  late final void Function(Pointer<Void>) _destroy;
  late final int Function(Pointer<Void>, Pointer<Uint8>, int, Pointer<Float>, int, int) _decode;
  late final Pointer<Void> _st;
  late final Pointer<Float> _pcm;
  late final Pointer<Uint8> _in;

  /// One packet -> its samples (960 for a 20 ms frame; stereo: 960 pairs interleaved L, R).
  Float32List decode(Uint8List pkt) {
    _in.asTypedList(pkt.length).setAll(0, pkt);
    final n = _decode(_st, _in, pkt.length, _pcm, 5760, 0);
    if (n < 0) throw OpusException('opus_decode_float: $n');
    return Float32List.fromList(_pcm.asTypedList(n * channels));
  }

  void close() {
    _destroy(_st);
    calloc.free(_pcm);
    calloc.free(_in);
  }
}

typedef _CreateDecN = Pointer<Void> Function(Int32, Int32, Pointer<Int32>);
typedef _CreateDec = Pointer<Void> Function(int, int, Pointer<Int32>);
