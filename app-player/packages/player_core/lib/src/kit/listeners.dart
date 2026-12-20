// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, spec item 6, 2026-10-28): the phones per version from the hub's listener reports
/// (docs/control-api.md "The request: GET /api/v1/listeners", ADR-0034): per stream its phones, direct and shared
/// copies, the phones that left or stopped reporting, the loss and how far behind (median and 95th percentile); the
/// totals at the top and the hub's line. A read (no X-Hub-Client needed), polled lightly: every [ListenersPoller.every]
/// and only while the Inclusia panel is open or a film plays. Without it (an older hub: 404; a build without phone
/// streams: 501 NOT_SUPPORTED) the panel keeps the direct-copy counts as before.
library;

import 'dart:async';

import 'kit_client.dart';

/// One stream's listeners.
class ListenerStream {
  const ListenerStream(
      {required this.stream, this.name = '', this.phones = 0, this.direct = 0, this.multicast = 0, this.left = 0, this.silent = 0,
      this.lossMedian, this.lossP95, this.behindMedian, this.behindP95});

  /// The hub's stream number: 1..4 the broadcasts, 5..16 the phone-only streams.
  final int stream;
  final String name;
  final int phones, direct, multicast, left, silent;
  final double? lossMedian, lossP95;
  final int? behindMedian, behindP95;

  static ListenerStream? fromJson(Object? j) {
    if (j is! Map) return null;
    int i(String k) => (j[k] as num?)?.toInt() ?? 0;
    final loss = j['loss_pct'], behind = j['behind_ms'];
    return ListenerStream(
      stream: i('stream'),
      name: j['name'] is String ? j['name'] as String : '',
      phones: i('phones'),
      direct: i('direct'),
      multicast: i('multicast'),
      left: i('left'),
      silent: i('silent'),
      lossMedian: loss is Map ? (loss['median'] as num?)?.toDouble() : null,
      lossP95: loss is Map ? (loss['p95'] as num?)?.toDouble() : null,
      behindMedian: behind is Map ? (behind['median'] as num?)?.toInt() : null,
      behindP95: behind is Map ? (behind['p95'] as num?)?.toInt() : null,
    );
  }
}

/// The hub's answer, or why there is none.
class ListenersView {
  const ListenersView({this.on = false, this.phones = 0, this.direct = 0, this.multicast = 0, this.silent = 0, this.streams = const [], this.text = '', this.unsupported});

  final bool on;
  final int phones, direct, multicast, silent;
  final List<ListenerStream> streams;

  /// The hub's line ("Listeners: 37 phones (30 direct copy, 7 shared stream); 1 stopped reporting.").
  final String text;

  /// Why the hub gives none: `old` (404: firmware before the listener reports), `off` (501 NOT_SUPPORTED: a build
  /// without phone streams); null = it answered.
  final String? unsupported;

  static ListenersView fromJson(Map<String, Object?> j) {
    final t = j['totals'] is Map ? j['totals']! as Map : const {};
    int i(String k) => (t[k] as num?)?.toInt() ?? 0;
    return ListenersView(
      on: j['on'] == true,
      phones: i('phones'),
      direct: i('direct'),
      multicast: i('multicast'),
      silent: i('silent'),
      streams: [for (final s in (j['streams'] as List?) ?? const []) ?ListenerStream.fromJson(s)],
      text: j['text'] is String ? j['text']! as String : '',
    );
  }

  /// The phones on stream [stream] (1..16), null when the hub does not list it.
  int? phonesOf(int stream) {
    if (!on || unsupported != null) return null;
    for (final s in streams) {
      if (s.stream == stream) return s.phones;
    }
    return 0;
  }

  ListenerStream? of(int stream) => streams.where((s) => s.stream == stream).firstOrNull;
}

/// `GET /api/v1/listeners?n=0` (the per-stream figures only); 404 and 501 are answers ([ListenersView.unsupported]).
Future<ListenersView> readListeners(KitClient c) async {
  try {
    return ListenersView.fromJson(await c.get('/api/v1/listeners?n=0'));
  } on KitException catch (e) {
    if (e.code == 'NOT_FOUND' || e.reason.startsWith('HTTP 404')) return const ListenersView(unsupported: 'old');
    if (e.code == 'NOT_SUPPORTED' || e.reason.startsWith('HTTP 501')) return const ListenersView(unsupported: 'off');
    rethrow;
  }
}

/// Polls the listeners every [every] while [wanted] says so; stops for good on 404/501 (until [reset]).
class ListenersPoller {
  ListenersPoller({required this.read, required this.wanted, this.every = const Duration(seconds: 7)});

  final Future<ListenersView> Function() read;
  final bool Function() wanted;
  final Duration every;

  final _views = StreamController<ListenersView?>.broadcast();
  Stream<ListenersView?> get views => _views.stream;
  Timer? _timer;
  bool _busy = false;
  String? _unsupported;

  void start() {
    _timer ??= Timer.periodic(every, (_) => unawaited(poll()));
    unawaited(poll());
  }

  /// One read now (when wanted and the hub has them).
  Future<void> poll() async {
    if (_busy || _unsupported != null || !wanted()) return;
    _busy = true;
    try {
      final v = await read();
      _unsupported = v.unsupported;
      if (!_views.isClosed) _views.add(v);
    } on KitException {
      // offline or BUSY: the last view stays; the next round tries again
    } finally {
      _busy = false;
    }
  }

  /// Another hub or a new connection: ask again.
  void reset() => _unsupported = null;

  void stop() {
    _timer?.cancel();
    _timer = null;
    unawaited(_views.close());
  }
}
