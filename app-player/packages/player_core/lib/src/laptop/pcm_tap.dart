// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The PCM tap of our patched mpv (app-player/tools/mpv16/0002-ao-pcm-tap-...patch, P11v; ADR-0023
/// point 1): mpv's audio thread copies every block it hands to the USB card (after the mapping and
/// the gains, before WASAPI) into a named shared-memory ring `Local\<name>`, with the block's
/// position (the frames that reached the card since mpv opened it) and a random epoch per open. The
/// layout is mpv's audio/out/pcm_tap.h; this file reads it ([TapReader]) and, for tests and the
/// fake mpv, writes it the same way ([TapWriter]). The ring logic is pure Dart over a byte view; only
/// [TapMapping] touches Windows.
library;

import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

const tapMagic = 0x31545049; // "IPT1"
const tapVersion = 1;
const tapHeaderBytes = 4096;
const tapRingBytes = 8 << 20;
const tapMaxRecord = 1 << 20;
const tapRecHdr = 64;
const tapMappingBytes = tapHeaderBytes + tapRingBytes;

/// The tap the player's projector mpv writes (`--wasapi-pcm-tap=`); tests use their own names.
const defaultTapName = 'InclusiaPlayerPcmTap';

enum TapRecType { audio, event, pad }

enum TapEvent {
  /// A new epoch: mpv opened the card.
  open,

  /// The card started (again): a new start id and start position.
  start,

  /// The card stopped; its buffer is kept.
  stop,

  /// The card's buffer was dropped: `discarded` frames were never played (positions go back).
  reset,

  /// mpv closed the card.
  close,
}

/// One record of the ring.
class TapRecord {
  TapRecord({
    required this.type,
    required this.epoch,
    required this.startId,
    required this.position,
    required this.startPos,
    required this.qpc,
    required this.count,
    required this.channels,
    required this.bits,
    required this.validBits,
    required this.isFloat,
    required this.rate,
    required this.discarded,
    this.data,
  });

  final TapRecType type;
  final int epoch;
  final int startId;

  /// AUDIO: the block's first frame; EVENT: the next frame after the event.
  final int position;

  /// The position of the first frame played after the latest start.
  final int startPos;

  /// QueryPerformanceCounter at the write.
  final int qpc;

  /// AUDIO: frames; EVENT: the event's number (TapEvent.index + 1).
  final int count;
  final int channels;
  final int bits;
  final int validBits;
  final bool isFloat;
  final int rate;
  final int discarded;

  /// AUDIO: frames x channels interleaved, as handed to the card (a copy).
  final Uint8List? data;

  int get frames => type == TapRecType.audio ? count : 0;
  TapEvent? get event => type == TapRecType.event && count >= 1 && count <= TapEvent.values.length ? TapEvent.values[count - 1] : null;
  int get frameBytes => channels * (bits ~/ 8);
}

/// What one poll of the ring gives.
class TapPoll {
  const TapPoll(this.records, {this.lostBytes = 0, this.writerChanged = false});

  final List<TapRecord> records;

  /// Bytes the writer overwrote before this reader got them (a gap in the positions).
  final int lostBytes;

  /// Another writer (a new mpv) took the ring since the last poll.
  final bool writerChanged;
}

/// The header's fields now.
class TapHeader {
  const TapHeader({
    required this.valid,
    required this.writerPid,
    required this.session,
    required this.writePos,
    required this.qpcFreq,
    required this.lastQpc,
    required this.open,
    required this.epoch,
    required this.startId,
    required this.position,
    required this.startPos,
  });

  final bool valid;
  final int writerPid;
  final int session;
  final int writePos;
  final int qpcFreq;
  final int lastQpc;

  /// A writer has the card open (mpv's audio output runs).
  final bool open;
  final int epoch;
  final int startId;

  /// The next frame mpv writes.
  final int position;
  final int startPos;
}

/// Reads the ring of a mapping [view] (header + ring, [tapMappingBytes]). [loadWritePos] reads the
/// header's write position with one 64-bit load (the mapping's own pointer; a plain list in tests).
class TapReader {
  TapReader(this.view, {this.loadWritePos}) : _bd = ByteData.sublistView(view) {
    final h = header();
    _readPos = h.valid ? h.writePos : 0;
    _session = h.session;
  }

  final Uint8List view;
  final ByteData _bd;

  /// The write position in one load (the mapping's pointer); null: from [view].
  final int Function()? loadWritePos;
  int _readPos = 0;
  int _session = 0;

  int _writePos() => loadWritePos?.call() ?? _bd.getUint64(24, Endian.little);

  TapHeader header() {
    final valid = _bd.getUint32(0, Endian.little) == tapMagic &&
        _bd.getUint32(4, Endian.little) == tapVersion &&
        _bd.getUint32(8, Endian.little) == tapHeaderBytes &&
        _bd.getUint32(12, Endian.little) == tapRingBytes;
    return TapHeader(
      valid: valid,
      writerPid: _bd.getUint32(16, Endian.little),
      session: _bd.getUint32(20, Endian.little),
      writePos: _writePos(),
      qpcFreq: _bd.getUint64(32, Endian.little),
      lastQpc: _bd.getUint64(40, Endian.little),
      open: _bd.getUint32(48, Endian.little) == 1,
      epoch: _bd.getUint32(56, Endian.little),
      startId: _bd.getUint32(60, Endian.little),
      position: _bd.getUint64(64, Endian.little),
      startPos: _bd.getUint64(72, Endian.little),
    );
  }

  /// Everything written since the last poll (at most [maxRecords]); never waits.
  TapPoll poll({int maxRecords = 1000}) {
    if (_bd.getUint32(0, Endian.little) != tapMagic) return const TapPoll([]);
    final session = _bd.getUint32(20, Endian.little);
    final changed = session != _session;
    _session = session;
    final out = <TapRecord>[];
    var lost = 0;
    var w = _writePos();
    if (w < _readPos) {
      // A new mapping started from zero (no reader held the old one): read from its start.
      _readPos = 0;
    }
    while (_readPos < w && out.length < maxRecords) {
      if (w - _readPos > tapRingBytes - tapMaxRecord) {
        // The writer is about to overwrite what is next: skip to the newest record boundary we
        // can trust, the write position itself.
        lost += w - _readPos;
        _readPos = w;
        break;
      }
      final off = tapHeaderBytes + _readPos % tapRingBytes;
      final type = _bd.getUint32(off, Endian.little);
      final bytes = _bd.getUint32(off + 4, Endian.little);
      if (bytes < 8 || bytes > tapMaxRecord || bytes % 8 != 0) {
        lost += w - _readPos;
        _readPos = w;
        break;
      }
      if (type == 3) {
        _readPos += bytes;
        continue;
      }
      final rec = _record(off, type, bytes);
      // Still intact after the copy?
      final w2 = _writePos();
      if (w2 - _readPos > tapRingBytes - tapMaxRecord) {
        lost += w2 - _readPos;
        _readPos = w2;
        w = w2;
        break;
      }
      _readPos += bytes;
      if (rec != null) out.add(rec);
    }
    return TapPoll(out, lostBytes: lost, writerChanged: changed);
  }

  /// Skips everything written so far (a reader that starts now).
  void skipToEnd() => _readPos = _writePos();

  TapRecord? _record(int off, int type, int bytes) {
    if (type != 1 && type != 2) return null;
    final count = _bd.getUint32(off + 40, Endian.little);
    final channels = _bd.getUint16(off + 44, Endian.little);
    final bits = _bd.getUint16(off + 46, Endian.little);
    Uint8List? data;
    if (type == 1) {
      final n = count * channels * (bits ~/ 8);
      if (n > bytes - tapRecHdr || bits % 8 != 0 || bits == 0) return null;
      data = Uint8List.fromList(Uint8List.sublistView(view, off + tapRecHdr, off + tapRecHdr + n));
    }
    return TapRecord(
      type: type == 1 ? TapRecType.audio : TapRecType.event,
      epoch: _bd.getUint32(off + 8, Endian.little),
      startId: _bd.getUint32(off + 12, Endian.little),
      position: _bd.getUint64(off + 16, Endian.little),
      startPos: _bd.getUint64(off + 24, Endian.little),
      qpc: _bd.getUint64(off + 32, Endian.little),
      count: count,
      channels: channels,
      bits: bits,
      validBits: _bd.getUint16(off + 48, Endian.little),
      isFloat: _bd.getUint16(off + 50, Endian.little) == 1,
      rate: _bd.getUint32(off + 52, Endian.little),
      discarded: _bd.getUint32(off + 56, Endian.little),
      data: data,
    );
  }
}

/// Writes the ring as mpv's pcm_tap.c does (tests, the fake mpv, the encoder's own self-test).
class TapWriter {
  TapWriter(this.view,
      {required this.channels,
      this.rate = 48000,
      this.bits = 16,
      int? validBits,
      this.isFloat = false,
      int Function()? qpc,
      int? qpcFreq,
      int? epoch,
      this.pid = 0})
      : validBits = validBits ?? bits,
        _bd = ByteData.sublistView(view),
        _qpc = qpc ?? _stopwatchQpc,
        _freq = qpc == null ? _qpcFreq : (qpcFreq ?? _qpcFreq) {
    final keep = _bd.getUint32(0, Endian.little) == tapMagic &&
        _bd.getUint32(4, Endian.little) == tapVersion &&
        _bd.getUint32(8, Endian.little) == tapHeaderBytes &&
        _bd.getUint32(12, Endian.little) == tapRingBytes;
    if (!keep) {
      view.fillRange(0, tapHeaderBytes, 0);
      _bd.setUint32(8, tapHeaderBytes, Endian.little);
      _bd.setUint32(12, tapRingBytes, Endian.little);
      _bd.setUint32(4, tapVersion, Endian.little);
      _bd.setUint32(0, tapMagic, Endian.little);
    }
    _bd.setUint64(32, _freq, Endian.little);
    _bd.setUint32(16, pid, Endian.little);
    _bd.setUint32(20, _nonZero(), Endian.little);
    _bd.setUint32(52, tapMaxRecord, Endian.little);
    _bd.setUint32(48, 1, Endian.little);
    this.epoch = epoch ?? _nonZero();
    _event(TapEvent.open, 0);
  }

  static final _rnd = Random();
  static int _nonZero() {
    int v;
    do {
      v = _rnd.nextInt(1 << 32);
    } while (v == 0);
    return v;
  }

  static final _sw = Stopwatch()..start();
  static const _qpcFreq = 10000000;
  static int _stopwatchQpc() => _sw.elapsedMicroseconds * 10;

  final Uint8List view;
  final ByteData _bd;
  final int Function() _qpc;
  final int _freq;
  final int channels;
  final int rate;
  final int bits;
  final int validBits;
  final bool isFloat;
  final int pid;
  late int epoch;
  int startId = 0;
  int position = 0;
  int startPos = 0;

  int get frameBytes => channels * (bits ~/ 8);
  int get _w => _bd.getUint64(24, Endian.little);

  void _publish(int w) {
    _bd.setUint64(40, _qpc(), Endian.little);
    _bd.setUint32(56, epoch, Endian.little);
    _bd.setUint32(60, startId, Endian.little);
    _bd.setUint64(64, position, Endian.little);
    _bd.setUint64(72, startPos, Endian.little);
    _bd.setUint64(24, w, Endian.little);
  }

  (int, int) _reserve(int bytes) {
    var w = _w;
    var off = w % tapRingBytes;
    if (tapRingBytes - off < bytes) {
      final pad = tapHeaderBytes + off;
      view.fillRange(pad, pad + min(tapRecHdr, tapRingBytes - off), 0);
      _bd.setUint32(pad, 3, Endian.little);
      _bd.setUint32(pad + 4, tapRingBytes - off, Endian.little);
      w += tapRingBytes - off;
      _bd.setUint64(24, w, Endian.little);
      off = 0;
    }
    return (w, tapHeaderBytes + off);
  }

  void _fill(int r, int type, int bytes, int pos, int count, int discarded) {
    view.fillRange(r, r + tapRecHdr, 0);
    _bd.setUint32(r, type, Endian.little);
    _bd.setUint32(r + 4, bytes, Endian.little);
    _bd.setUint32(r + 8, epoch, Endian.little);
    _bd.setUint32(r + 12, startId, Endian.little);
    _bd.setUint64(r + 16, pos, Endian.little);
    _bd.setUint64(r + 24, startPos, Endian.little);
    _bd.setUint64(r + 32, _qpc(), Endian.little);
    _bd.setUint32(r + 40, count, Endian.little);
    _bd.setUint16(r + 44, channels, Endian.little);
    _bd.setUint16(r + 46, bits, Endian.little);
    _bd.setUint16(r + 48, validBits, Endian.little);
    _bd.setUint16(r + 50, isFloat ? 1 : 0, Endian.little);
    _bd.setUint32(r + 52, rate, Endian.little);
    _bd.setUint32(r + 56, discarded, Endian.little);
  }

  void _event(TapEvent e, int discarded) {
    final (w, r) = _reserve(tapRecHdr);
    _fill(r, 2, tapRecHdr, position, e.index + 1, discarded);
    _publish(w + tapRecHdr);
  }

  /// One block of interleaved samples ([data] holds frames x [frameBytes]).
  void write(Uint8List data) {
    var frames = data.length ~/ frameBytes;
    var src = 0;
    final maxFrames = (tapMaxRecord - tapRecHdr) ~/ frameBytes;
    while (frames > 0) {
      final f = min(frames, maxFrames);
      final n = f * frameBytes;
      final bytes = tapRecHdr + ((n + 7) & ~7);
      final (w, r) = _reserve(bytes);
      _fill(r, 1, bytes, position, f, 0);
      view.setRange(r + tapRecHdr, r + tapRecHdr + n, data, src);
      position += f;
      _publish(w + bytes);
      src += n;
      frames -= f;
    }
  }

  void started(int buffered) {
    startId++;
    startPos = position >= buffered ? position - buffered : 0;
    _event(TapEvent.start, 0);
  }

  void stopped() => _event(TapEvent.stop, 0);

  void reset(int discarded) {
    final d = min(discarded, position);
    position -= d;
    _event(TapEvent.reset, d);
  }

  void close() {
    _event(TapEvent.close, 0);
    _bd.setUint32(48, 0, Endian.little);
  }
}

// ---- Windows: the named mapping -------------------------------------------------------------

final class _K32 {
  _K32._();
  static final _k = DynamicLibrary.open('kernel32.dll');
  static final openFileMapping = _k.lookupFunction<IntPtr Function(Uint32, Int32, Pointer<Utf16>), int Function(int, int, Pointer<Utf16>)>(
      'OpenFileMappingW',
      isLeaf: true);
  static final createFileMapping = _k.lookupFunction<IntPtr Function(IntPtr, Pointer<Void>, Uint32, Uint32, Uint32, Pointer<Utf16>),
      int Function(int, Pointer<Void>, int, int, int, Pointer<Utf16>)>('CreateFileMappingW', isLeaf: true);
  static final mapViewOfFile = _k.lookupFunction<Pointer<Uint8> Function(IntPtr, Uint32, Uint32, Uint32, IntPtr),
      Pointer<Uint8> Function(int, int, int, int, int)>('MapViewOfFile', isLeaf: true);
  static final unmapViewOfFile =
      _k.lookupFunction<Int32 Function(Pointer<Uint8>), int Function(Pointer<Uint8>)>('UnmapViewOfFile', isLeaf: true);
  static final closeHandle = _k.lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle', isLeaf: true);
  static final queryPerformanceCounter =
      _k.lookupFunction<Int32 Function(Pointer<Int64>), int Function(Pointer<Int64>)>('QueryPerformanceCounter', isLeaf: true);
  static final queryPerformanceFrequency =
      _k.lookupFunction<Int32 Function(Pointer<Int64>), int Function(Pointer<Int64>)>('QueryPerformanceFrequency', isLeaf: true);
}

const _fileMapRead = 0x0004;
const _fileMapAllAccess = 0x000F001F;
const _pageReadWrite = 0x04;

/// Windows' performance counter (the tap's stamps), ticks and ticks per second.
int qpcNow() {
  if (!Platform.isWindows) return DateTime.now().microsecondsSinceEpoch;
  final p = calloc<Int64>();
  try {
    _K32.queryPerformanceCounter(p);
    return p.value;
  } finally {
    calloc.free(p);
  }
}

int qpcFrequency() {
  if (!Platform.isWindows) return 1000000;
  final p = calloc<Int64>();
  try {
    _K32.queryPerformanceFrequency(p);
    return p.value;
  } finally {
    calloc.free(p);
  }
}

bool validTapName(String name) => RegExp(r'^[A-Za-z0-9._-]{1,100}$').hasMatch(name);

/// The named mapping `Local\<name>`: opened by a reader ([TapMapping.open]) or made by a writer
/// ([TapMapping.create], tests and the fake mpv).
class TapMapping {
  TapMapping._(this.name, this._handle, this._base) : view = _base.asTypedList(tapMappingBytes);

  final String name;
  final int _handle;
  final Pointer<Uint8> _base;
  final Uint8List view;
  bool _closed = false;

  /// The header's write position in one 64-bit load.
  int loadWritePos() => (_base + 24).cast<Uint64>().value;

  /// The existing mapping, or null (mpv has not opened the card yet, or no tap).
  static TapMapping? open(String name) => _map(name, create: false);

  /// Makes (or opens) the mapping read-write.
  static TapMapping create(String name) => _map(name, create: true) ?? (throw StateError('cannot make the tap mapping $name'));

  static TapMapping? _map(String name, {required bool create}) {
    if (!Platform.isWindows) return null;
    if (!validTapName(name)) throw ArgumentError('tap name: $name');
    final w = 'Local\\$name'.toNativeUtf16();
    try {
      final h = create
          ? _K32.createFileMapping(-1, nullptr, _pageReadWrite, 0, tapMappingBytes, w)
          : _K32.openFileMapping(_fileMapRead, 0, w);
      if (h == 0) return null;
      final p = _K32.mapViewOfFile(h, create ? _fileMapAllAccess : _fileMapRead, 0, 0, tapMappingBytes);
      if (p == nullptr) {
        _K32.closeHandle(h);
        return null;
      }
      return TapMapping._(name, h, p);
    } finally {
      calloc.free(w);
    }
  }

  TapReader reader() => TapReader(view, loadWritePos: loadWritePos);

  void close() {
    if (_closed) return;
    _closed = true;
    _K32.unmapViewOfFile(_base);
    _K32.closeHandle(_handle);
  }
}
