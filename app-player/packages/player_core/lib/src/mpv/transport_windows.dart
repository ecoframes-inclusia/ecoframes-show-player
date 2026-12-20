// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// mpv's IPC on Windows: its named pipe, opened for overlapped I/O through dart:ffi.
///
/// A pipe handle opened without FILE_FLAG_OVERLAPPED serialises its I/O: a read waiting for mpv's
/// next message holds every write back (the design notes of the player "Why overlapped I/O on Windows"). So the
/// handle is overlapped, and two isolates use it, each with its own OVERLAPPED and event:
/// - the reader isolate always has one read pending and passes what arrives to [input];
/// - the writer isolate sends what [write] gives it, at once.
/// The calling isolate (the UI) never waits on the pipe. [close] cancels both (CancelIoEx) before
/// closing the handle.
library;

import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'transport.dart';
import 'win32.dart';

class NamedPipeTransport implements MpvTransport {
  NamedPipeTransport._(this._handle);

  final int _handle;
  final _in = StreamController<List<int>>();
  final _readerPort = ReceivePort();
  final _writerPort = ReceivePort();
  final _writerReady = Completer<SendPort>();
  final _pending = <int, Completer<void>>{};
  final _readerDone = Completer<void>();
  var _nextId = 0;
  var _closed = false;

  /// Why the reader stopped ('closed' when mpv closed the pipe), once it has.
  String? endReason;

  /// Opens `\\.\pipe\<name>`; tries again until [timeout] while the pipe does not exist or is busy.
  static Future<NamedPipeTransport> connect(String path, {Duration timeout = Duration.zero}) async {
    final deadline = DateTime.now().add(timeout);
    final name = path.toNativeUtf16();
    try {
      while (true) {
        final h = createFile(name.cast(), genericRead | genericWrite, 0, nullptr, openExisting, fileFlagOverlapped, 0);
        if (h != invalidHandleValue && h != 0) {
          final t = NamedPipeTransport._(h);
          await t._start();
          return t;
        }
        // (GetLastError is not reliable through dart:ffi, so the reason names both cases.)
        if (!DateTime.now().isBefore(deadline)) {
          throw MpvConnectException(path, 'nothing answers (mpv is not running, or its pipe is busy)');
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    } finally {
      calloc.free(name);
    }
  }

  Future<void> _start() async {
    _readerPort.listen((Object? m) {
      if (m is TransferableTypedData) {
        if (!_in.isClosed) _in.add(m.materialize().asUint8List());
      } else {
        endReason = m as String?;
        _readerPort.close();
        if (!_readerDone.isCompleted) _readerDone.complete();
        unawaited(close());
      }
    });
    _writerPort.listen((Object? m) {
      if (m is SendPort) {
        _writerReady.complete(m);
      } else if (m is List<Object?>) {
        final c = _pending.remove(m[0] as int);
        final err = m[1] as String?;
        if (c != null) err == null ? c.complete() : c.completeError(MpvConnectException('pipe', err));
      }
    });
    await Isolate.spawn(_readerMain, [_handle, _readerPort.sendPort], debugName: 'mpv pipe reader');
    await Isolate.spawn(_writerMain, [_handle, _writerPort.sendPort], debugName: 'mpv pipe writer');
    await _writerReady.future;
  }

  @override
  Stream<List<int>> get input => _in.stream;

  @override
  Future<void> write(List<int> bytes) async {
    if (_closed) throw MpvConnectException('pipe', 'closed');
    final port = await _writerReady.future;
    final id = _nextId++;
    final c = Completer<void>();
    _pending[id] = c;
    port.send([id, TransferableTypedData.fromList([Uint8List.fromList(bytes)])]);
    return c.future;
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    // Cancel the reader's pending read (and any write) until the reader has noticed. It may be
    // between two reads when the first cancel comes, so cancel again until it says it stopped.
    for (var i = 0; i < 40 && !_readerDone.isCompleted; i++) {
      cancelIoEx(_handle, nullptr);
      await Future.any([_readerDone.future, Future<void>.delayed(const Duration(milliseconds: 25))]);
    }
    if (_writerReady.isCompleted) (await _writerReady.future).send('close');
    _writerPort.close();
    for (final c in _pending.values) {
      c.completeError(MpvConnectException('pipe', 'closed'));
    }
    _pending.clear();
    closeHandle(_handle);
    if (!_in.isClosed) await _in.close();
  }
}

const _bufSize = 65536;

/// The reader isolate: one overlapped read after the other (NtReadFile, waiting on its own event);
/// sends the bytes, then why it stopped.
void _readerMain(List<Object> a) {
  final h = a[0] as int;
  final port = a[1] as SendPort;
  final buf = calloc<Uint8>(_bufSize);
  final iosb = calloc<Overlapped>();
  final offset = calloc<Int64>();
  final ev = createEvent(nullptr, 1, 0, nullptr);
  var why = 'closed';
  try {
    while (true) {
      final (st, count) = ntIo(ntReadFile, h, ev, iosb, buf, _bufSize, offset);
      if (st < 0 && st != statusBufferOverflow) {
        why = _why(st);
        break;
      }
      if (count > 0) port.send(TransferableTypedData.fromList([Uint8List.fromList(buf.asTypedList(count))]));
    }
  } finally {
    closeHandle(ev);
    calloc.free(buf);
    calloc.free(iosb);
    calloc.free(offset);
    port.send(why);
  }
}

String _why(int st) {
  if (st == statusPipeBroken || st == statusPipeDisconnected || st == statusPipeClosing || st == statusEndOfFile) {
    return 'closed';
  }
  if (st == statusCancelled) return 'cancelled';
  return 'NTSTATUS 0x${(st & 0xFFFFFFFF).toRadixString(16)}';
}

/// The writer isolate: sends each buffer it gets with its own overlapped write (NtWriteFile);
/// answers [id, error].
void _writerMain(List<Object> a) {
  final h = a[0] as int;
  final toMain = a[1] as SendPort;
  final rp = ReceivePort();
  final iosb = calloc<Overlapped>();
  final offset = calloc<Int64>();
  final ev = createEvent(nullptr, 1, 0, nullptr);
  toMain.send(rp.sendPort);
  rp.listen((Object? m) {
    if (m is! List<Object?>) {
      rp.close();
      closeHandle(ev);
      calloc.free(iosb);
      calloc.free(offset);
      return;
    }
    final id = m[0] as int;
    final data = (m[1] as TransferableTypedData).materialize().asUint8List();
    final p = calloc<Uint8>(data.isEmpty ? 1 : data.length);
    p.asTypedList(data.length).setAll(0, data);
    String? err;
    var off = 0;
    while (off < data.length) {
      final (st, n) = ntIo(ntWriteFile, h, ev, iosb, p + off, data.length - off, offset);
      if (st < 0) {
        err = _why(st);
        break;
      }
      off += n;
    }
    calloc.free(p);
    toMain.send([id, err]);
  });
}
