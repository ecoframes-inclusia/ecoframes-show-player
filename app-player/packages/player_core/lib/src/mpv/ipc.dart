// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// mpv's JSON IPC protocol on top of an [MpvTransport]: one JSON object per line each way.
///
/// Commands carry a `request_id`; mpv's reply carries the same id, and replies may come in any
/// order between events. Property changes of `observe_property` arrive as `property-change` events.
library;

import 'dart:async';
import 'dart:convert';

import 'transport.dart';

/// mpv answered with an error (`error` is mpv's text, e.g. "property unavailable").
class MpvError implements Exception {
  MpvError(this.command, this.error);

  final List<Object?> command;
  final String error;

  @override
  String toString() => 'mpv ${jsonEncode(command)}: $error';
}

/// mpv did not answer in time.
class MpvTimeout implements Exception {
  MpvTimeout(this.command, this.after);

  final List<Object?> command;
  final Duration after;

  @override
  String toString() => 'mpv ${jsonEncode(command)}: no answer within ${after.inMilliseconds} ms';
}

/// The connection to mpv is gone.
class MpvDisconnected implements Exception {
  MpvDisconnected(this.command);

  final List<Object?>? command;

  @override
  String toString() => 'mpv connection closed${command == null ? '' : ' (${jsonEncode(command)})'}';
}

/// An event from mpv: `start-file`, `file-loaded`, `end-file`, `playback-restart`, `idle`, ...
/// ([data] is the whole message).
class MpvEvent {
  const MpvEvent(this.name, this.data);

  final String name;
  final Map<String, Object?> data;

  @override
  String toString() => 'MpvEvent($name)';
}

/// A change of an observed property: [value] is null when mpv says it is unavailable.
class MpvPropertyChange {
  const MpvPropertyChange(this.name, this.value);

  final String name;
  final Object? value;

  @override
  String toString() => '$name=$value';
}

class MpvIpc {
  MpvIpc(this._transport, {this.timeout = const Duration(seconds: 3)}) {
    _sub = _transport.input
        .cast<List<int>>()
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen(_line, onDone: _done, onError: (Object _) => _done(), cancelOnError: true);
  }

  final MpvTransport _transport;

  /// How long a command waits for its reply by default.
  final Duration timeout;

  late final StreamSubscription<String> _sub;
  final _pending = <int, _Pending>{};
  final _events = StreamController<MpvEvent>.broadcast(sync: true);
  final _changes = StreamController<MpvPropertyChange>.broadcast(sync: true);
  final _closed = Completer<void>();
  var _nextId = 1;
  var _nextObserveId = 1;

  /// Events other than property changes.
  Stream<MpvEvent> get events => _events.stream;

  /// Changes of the properties observed with [observe].
  Stream<MpvPropertyChange> get propertyChanges => _changes.stream;

  /// Completes when the connection is gone (mpv quit or crashed, or [close]).
  Future<void> get closed => _closed.future;
  bool get isClosed => _closed.isCompleted;

  /// Sends [args] as one command and returns mpv's `data`. Throws [MpvError], [MpvTimeout] or
  /// [MpvDisconnected].
  Future<Object?> command(List<Object?> args, {Duration? timeout}) async {
    if (isClosed) throw MpvDisconnected(args);
    final id = _nextId++;
    final p = _Pending(args);
    _pending[id] = p;
    // The reply may come before the write below completes (a loaded PC): an error reply would then
    // complete a future nobody listens to yet, reported as an uncaught error although the caller
    // gets it a moment later (P8: an intermittent failure of the real-mpv test). Marked as handled
    // here; the caller still receives the error.
    p.completer.future.ignore();
    final after = timeout ?? this.timeout;
    p.timer = Timer(after, () {
      if (_pending.remove(id) != null) p.completer.completeError(MpvTimeout(args, after));
    });
    try {
      await _transport.write(utf8.encode('${jsonEncode({'command': args, 'request_id': id})}\n'));
    } catch (_) {
      if (_pending.remove(id) != null) {
        p.timer?.cancel();
        p.completer.completeError(MpvDisconnected(args));
      }
    }
    return p.completer.future;
  }

  /// The property's value; throws [MpvError] ("property unavailable") when mpv has none now.
  Future<Object?> get(String name) => command(['get_property', name]);

  /// The property's value, or null when mpv has none now (other errors still throw).
  Future<Object?> tryGet(String name) async {
    try {
      return await get(name);
    } on MpvError catch (e) {
      if (e.error == 'property unavailable') return null;
      rethrow;
    }
  }

  Future<void> set(String name, Object? value) => command(['set_property', name, value]);

  /// Asks mpv to report [name]'s changes on [propertyChanges] (mpv sends the current value first).
  Future<void> observe(String name) => command(['observe_property', _nextObserveId++, name]);

  /// Closes the connection (mpv keeps running).
  Future<void> close() async {
    await _transport.close();
    _done();
  }

  void _line(String line) {
    if (line.trim().isEmpty) return;
    final Object? m;
    try {
      m = jsonDecode(line);
    } on FormatException {
      return; // not ours to understand; mpv never sends this
    }
    if (m is! Map<String, Object?>) return;
    final event = m['event'];
    if (event is String) {
      if (event == 'property-change') {
        final name = m['name'];
        if (name is String) _changes.add(MpvPropertyChange(name, m['data']));
      } else {
        _events.add(MpvEvent(event, m));
      }
      return;
    }
    final id = m['request_id'];
    if (id is! int) return;
    final p = _pending.remove(id);
    if (p == null) return; // late reply after a timeout
    p.timer?.cancel();
    final error = m['error'];
    if (error == 'success') {
      p.completer.complete(m['data']);
    } else {
      p.completer.completeError(MpvError(p.args, '$error'));
    }
  }

  void _done() {
    if (_closed.isCompleted) return;
    _closed.complete();
    unawaited(_sub.cancel());
    for (final p in _pending.values) {
      p.timer?.cancel();
      p.completer.completeError(MpvDisconnected(p.args));
    }
    _pending.clear();
    unawaited(_events.close());
    unawaited(_changes.close());
  }
}

class _Pending {
  _Pending(this.args);

  final List<Object?> args;
  final completer = Completer<Object?>();
  Timer? timer;
}
