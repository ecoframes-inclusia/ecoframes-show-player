// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The confidence monitor (the design notes of the player "The confidence monitor"): a small picture of what the
/// projector's mpv window shows, about once a second, from `screenshot-to-file <jpg> window` (the
/// film with its subtitles, the holding picture; black fails). Off by default.
///
/// Measured on mpv 0.40 (monitor_cost_test.dart): no dropped frames at 1080p and 2160p, a few
/// percent of one core, but while mpv takes the picture (50-140 ms) a command on any connection
/// waits as long, and once a screenshot took 4 s. So it runs on a connection of its own, and turns
/// itself off when mpv drops frames while it runs or a screenshot takes longer than [maxShot]
/// (BLACKOUT could wait that long).
///
/// 0.45.1 (P12o, the Show Player video takes: "a flat square while the projector window is minimized"): mpv draws a
/// minimized window 1 x 1, and the `window` picture is that frame. While mpv says its window is minimized
/// (`window-minimized`), or its window is under [minWindow] pixels (`osd-dimensions`), the monitor takes
/// `screenshot-to-file <jpg> subtitles` instead: the film (or the holding picture) at its own size with its
/// subtitles, whatever the window, without the window's margins (measured on mpv 0.40: 1920 x 1080 while
/// minimized), and says so on the frame ([MonitorFrame.minimized]). Measured there: about 80 ms a picture of a
/// 1080p film (the window's 30 ms); the first one after a switch took up to 560 ms, so that one alone does not
/// turn the monitor off ([maxShot]).
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../mpv/ipc.dart';
import '../msg.dart';

/// One picture, or why there is none.
class MonitorFrame {
  const MonitorFrame({this.bytes, required this.at, this.noteMsg, this.ms = 0});

  /// The JPEG; null when mpv had no picture (black, BLACKOUT).
  final Uint8List? bytes;
  final DateTime at;
  final Msg? noteMsg;
  String? get note => noteMsg?.en;

  /// How long mpv took.
  final int ms;

  /// 0.45.1 (P12o): the projector's window was minimized: this is the film's own picture, not the window's.
  bool get minimized => noteMsg?.code == 'monitor.minimized';
}

/// 0.45.1 (P12o): a projector window smaller than this (either side, pixels) is taken as minimized.
const minWindow = 16;

/// 0.45.1 (P12o): mpv's projector window is minimized ([minimized]: `window-minimized`) or drawn too small
/// ([osd]: `osd-dimensions`, 1..15 pixels) for its `window` picture to show the film.
bool projectorWindowHidden(Object? minimized, Object? osd) {
  if (minimized == true) return true;
  if (osd is Map) {
    final w = osd['w'], h = osd['h'];
    // (0 x 0: no window at all, `--vo=null`: nothing to take, as before; a minimized one is 1 x 1)
    if (w is num && h is num && w > 0 && h > 0 && (w < minWindow || h < minWindow)) return true;
  }
  return false;
}

/// What the preview shows.
class MonitorView {
  const MonitorView({this.on = false, this.frame, this.offMsg});

  final bool on;
  final MonitorFrame? frame;

  /// Why it turned itself off (shown until it is turned on again).
  final Msg? offMsg;
  String? get offReason => offMsg?.en;

  static const off = MonitorView();
}

class ConfidenceMonitor {
  ConfidenceMonitor({
    required this.connect,
    required this.dir,
    this.every = const Duration(seconds: 1),
    this.maxShot = const Duration(milliseconds: 500),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// A new connection to the projector's mpv (not the engine's: a screenshot never queues BLACKOUT
  /// behind it on the same connection).
  final Future<MpvIpc> Function() connect;

  /// Where the pictures go (two files, written in turn).
  final String dir;
  final Duration every;

  /// A screenshot that takes longer turns the monitor off.
  final Duration maxShot;
  final DateTime Function() _clock;

  final _views = StreamController<MonitorView>.broadcast(sync: true);
  MonitorView _view = MonitorView.off;
  MpvIpc? _ipc;
  Timer? _timer;
  int _n = 0;
  int _run = 0;
  int? _dropsAtStart;

  /// 0.45.1 (P12o): the last picture was taken of a minimized window (null: none yet).
  bool? _lastHidden;

  Stream<MonitorView> get views => _views.stream;
  MonitorView get view => _view;
  bool get on => _view.on;

  Future<void> toggle() => on ? stop() : start();

  Future<void> start() async {
    if (on) return;
    _dropsAtStart = null;
    _lastHidden = null;
    _set(const MonitorView(on: true));
    final run = ++_run;
    await Directory(dir).create(recursive: true);
    unawaited(_tick(run));
  }

  /// Off; [reason] when it turned itself off.
  Future<void> stop({Msg? reason}) async {
    _run++;
    _timer?.cancel();
    _timer = null;
    final ipc = _ipc;
    _ipc = null;
    if (ipc != null) await ipc.close();
    _set(MonitorView(offMsg: reason));
  }

  /// The film's dropped frames now (the strip's count): more than when the monitor started (or
  /// than the first count it saw) turns it off.
  void filmDrops(int? drops) {
    if (!on || drops == null) return;
    final base = _dropsAtStart;
    if (base == null || drops < base) {
      _dropsAtStart = drops; // a new film: its count starts again
      return;
    }
    if (drops > base) {
      unawaited(stop(
          reason: Msg('monitor.drops', 'mpv dropped ${drops - base} frame(s) while the confidence monitor ran: it is off '
              '(it would cost frames)', {'n': drops - base})));
    }
  }

  Future<void> _tick(int run) async {
    if (run != _run) return;
    final sw = Stopwatch()..start();
    try {
      final ipc = _ipc ??= await connect();
      final path = '$dir${Platform.pathSeparator}monitor-${_n++ % 2}.jpg';
      try {
        // 0.45.1 (P12o): a minimized window: the film's own picture (see the library comment)
        final hidden = projectorWindowHidden(await _read(ipc, 'window-minimized'), await _read(ipc, 'osd-dimensions'));
        await ipc.command(['screenshot-to-file', path, hidden ? 'subtitles' : 'window'], timeout: const Duration(seconds: 10));
        if (run != _run) return;
        final ms = sw.elapsedMilliseconds;
        // (the first picture of a minimized window counts as a switch too)
        final switched = _lastHidden != hidden && (hidden || _lastHidden != null);
        _lastHidden = hidden;
        _set(MonitorView(
            on: true,
            frame: MonitorFrame(
                bytes: await File(path).readAsBytes(),
                at: _clock(),
                ms: ms,
                noteMsg: hidden
                    ? const Msg('monitor.minimized', "the projector window is minimized: the film's own picture (the audience may see "
                        'the desktop)')
                    : null)));
        if (sw.elapsed > maxShot && !switched) {
          await stop(
              reason: Msg('monitor.slow', 'a picture took $ms ms (BLACKOUT could have waited as long): the confidence monitor is off',
                  {'ms': ms}));
          return;
        }
      } on MpvError {
        // no picture: black, or BLACKOUT
        if (run == _run) {
          _set(MonitorView(on: true, frame: MonitorFrame(at: _clock(), noteMsg: const Msg('monitor.no_picture', 'no picture (black)'))));
        }
      }
    } on MpvDisconnected {
      _ipc = null; // mpv restarted: connect again next time
    } on MpvTimeout {
      await stop(reason: const Msg('monitor.timeout', 'mpv did not take the picture within 10 s: the confidence monitor is off'));
      return;
    } catch (e) {
      _ipc = null;
      if (run == _run) {
        _set(MonitorView(
            on: true, frame: MonitorFrame(at: _clock(), noteMsg: Msg('monitor.not_connected', 'not connected ($e)', {'error': '$e'}))));
      }
    }
    if (run != _run) return;
    final wait = every - sw.elapsed;
    _timer = Timer(wait > Duration.zero ? wait : Duration.zero, () => unawaited(_tick(run)));
  }

  /// A property for the choice above, null when mpv has none or does not know it (an older mpv, a fake).
  static Future<Object?> _read(MpvIpc ipc, String name) async {
    try {
      return await ipc.get(name);
    } on MpvError {
      return null;
    }
  }

  void _set(MonitorView v) {
    _view = v;
    if (!_views.isClosed) _views.add(v);
  }

  Future<void> dispose() async {
    await stop();
    await _views.close();
  }
}
