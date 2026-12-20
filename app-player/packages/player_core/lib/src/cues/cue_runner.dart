// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Firing the cues (P4, the design notes of the player "Cues"): the runner follows the engine (a film's start,
/// its position, its end) and the wall clock (cues before a timed start), and hands each cue to the
/// adapter of its kind. OSC messages and operator prompts are the two adapters today; a lights
/// adapter (Art-Net, sACN, a Hue or Zigbee bridge: the decision) implements [CueAdapter]
/// and fires the cues of its kind without changes here.
library;

import 'dart:async';

import '../engine/player_state.dart';
import '../engine/show_event.dart';
import '../msg.dart';
import '../show/show.dart';
import 'cue.dart';
import 'osc.dart';

/// Fires the cues of one kind. [fire] returns what it did (for the show log) or throws
/// [CueFailed] with the reason.
abstract interface class CueAdapter {
  bool handles(Cue cue);

  Future<Map<String, Object?>> fire(Cue cue, CueContext ctx);
}

/// What a cue fires for: the show, the item, why now.
class CueContext {
  const CueContext({required this.show, required this.item, required this.index, required this.reason});

  final Show show;
  final ShowItem item;
  final int index;

  /// `start`, `position`, `end`, `stopped`, `replaced`, `clock`.
  final String reason;
}

class CueFailed implements Exception {
  CueFailed(this.reason) : msg = Msg('text', reason);

  CueFailed.of(this.msg) : reason = msg.en;

  final String reason;
  final Msg msg;

  @override
  String toString() => reason;
}

/// OSC 1.0 over UDP to the show's `cue_targets`.
class OscCueAdapter implements CueAdapter {
  OscCueAdapter([OscSender? sender]) : sender = sender ?? OscSender();

  final OscSender sender;

  @override
  bool handles(Cue cue) => cue.osc != null;

  @override
  Future<Map<String, Object?>> fire(Cue cue, CueContext ctx) async {
    final o = cue.osc!;
    final t = ctx.show.cueTargets[o.target];
    if (t == null) throw CueFailed.of(Msg('cue.no_target', 'no target "${o.target}" in cue_targets', {'target': o.target}));
    try {
      await sender.send(OscMessage(o.path, o.args), t.address, t.port);
    } on OscSendError catch (e) {
      throw CueFailed.of(Msg('cue.osc_failed', 'OSC to ${t.address}:${t.port}: ${e.reason}', {'to': '${t.address}:${t.port}', 'error': e.reason}));
    } catch (e) {
      throw CueFailed.of(Msg('cue.osc_failed', 'OSC to ${t.address}:${t.port}: $e', {'to': '${t.address}:${t.port}', 'error': '$e'}));
    }
    return {'target': o.target, 'address': t.address, 'port': t.port, 'path': o.path, 'args': o.args};
  }

  void close() => sender.close();
}

/// A prompt on the operator screen until the operator acknowledges it (D).
class PromptView {
  const PromptView({required this.seq, required this.text, required this.title, required this.at, required this.shown});

  final int seq;
  final String text;

  /// The item it belongs to, and where in it (`start`, `end-60`).
  final String title;
  final String at;
  final DateTime shown;
}

/// The operator prompts: shown, oldest first, until acknowledged.
class PromptBoard implements CueAdapter {
  PromptBoard({DateTime Function()? now, this.log}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  final void Function(String type, Map<String, Object?> data)? log;
  final _views = StreamController<List<PromptView>>.broadcast(sync: true);
  final _active = <PromptView>[];
  var _seq = 0;

  List<PromptView> get active => List.unmodifiable(_active);
  Stream<List<PromptView>> get views => _views.stream;

  @override
  bool handles(Cue cue) => cue.prompt != null;

  @override
  Future<Map<String, Object?>> fire(Cue cue, CueContext ctx) async {
    final p = PromptView(seq: ++_seq, text: cue.prompt!, title: ctx.item.displayTitle, at: cue.at.text, shown: _now());
    _active.add(p);
    _views.add(active);
    return {'prompt': p.text, 'seq': p.seq};
  }

  /// 0.33.0 (P11y): a prompt that is not a cue (a pre-show template's entry when it begins).
  void show(String text, {required String title, String at = 'start'}) {
    _active.add(PromptView(seq: ++_seq, text: text, title: title, at: at, shown: _now()));
    _views.add(active);
  }

  /// The operator has done what the oldest prompt asked. Null when none is shown.
  PromptView? acknowledge() {
    if (_active.isEmpty) return null;
    final p = _active.removeAt(0);
    log?.call('prompt_ack', {
      'seq': p.seq,
      'prompt': p.text,
      'title': p.title,
      'at': p.at,
      'waited_s': _now().difference(p.shown).inMilliseconds / 1000,
    });
    _views.add(active);
    return p;
  }

  Future<void> dispose() => _views.close();
}

/// One run of an item: from its start (the first Play or GO of a load) to its end.
class _Run {
  _Run(this.id, this.position);

  final String id;

  /// The cues (by their number in the item) fired or skipped in this run.
  final done = <int>{};
  double position;
  var ended = false;
}

/// Follows the engine and the clock and fires the cues of the show.
class CueRunner {
  CueRunner({
    required this.adapters,
    required this.log,
    this.onProblem,
    DateTime Function()? nowUtc,
    this.plannedStart,
    this.maxStep = 2.0,
    this.clockGrace = const Duration(seconds: 60),
  }) : _now = nowUtc ?? (() => DateTime.now().toUtc());

  final List<CueAdapter> adapters;

  /// A show-log line (type, data).
  final void Function(String type, Map<String, Object?> data) log;

  /// A cue that failed, for the operator's alarms.
  final void Function(Msg problem)? onProblem;
  final DateTime Function() _now;

  /// The planned start (UTC) of the item with this id today, from the scheduler; null = none.
  final DateTime? Function(String id)? plannedStart;

  /// A position cue fires when the film plays across it; a jump of more than [maxStep] seconds
  /// across it skips it (a jump to check the end must not fire the lights).
  final double maxStep;

  /// A cue before a timed start fires up to [clockGrace] late (the app was busy); later it is skipped.
  final Duration clockGrace;

  Show _show = const Show();
  _Run? _run;

  /// Cues before timed starts already handled: `<id>#<cue>@<planned>`.
  final _clockDone = <String>{};

  /// The fires on their way (tests wait for them).
  final _pending = <Future<void>>{};

  void setShow(Show show) => _show = show;

  /// Every cue fired so far has been handed to its adapter.
  Future<void> settle() async {
    while (_pending.isNotEmpty) {
      await Future.wait([..._pending]);
    }
  }

  /// The engine's events: a start begins a run (its `start` cues), an end, a stop or another film
  /// ends it (its `end` cues).
  void onEvent(ShowEvent e) {
    final i = e.item;
    final item = i != null && i >= 0 && i < _show.items.length ? _show.items[i] : null;
    switch (e.type) {
      case ShowEvent.started when item != null:
        _endRun('replaced');
        final pos = (e.data['position'] as num?)?.toDouble() ?? item.inS ?? 0;
        final run = _run = _Run(item.id, pos);
        for (var c = 0; c < item.cues.length; c++) {
          final cue = item.cues[c];
          if (cue.at.anchor == CueAnchor.beforeStart) continue;
          if (cue.at.anchor == CueAnchor.start && cue.at.offsetS == 0) {
            run.done.add(c);
            _fire(i!, c, 'start');
          } else if (cue.at.anchor == CueAnchor.start && pos > (item.inS ?? 0) + cue.at.offsetS + 0.5) {
            // started after it (a crash resume, a film started from a later point): not fired
            run.done.add(c);
            _skip(i!, c,
                Msg('cue.skip_after_start', 'the film started after it (at ${pos.toStringAsFixed(1)} s)', {'s': pos.toStringAsFixed(1)}));
          }
        }
      case ShowEvent.ended when item != null && _run?.id == item.id:
        _endRun('end', index: i);
      case ShowEvent.stopped || ShowEvent.holding when item != null && _run?.id == item.id:
        _endRun('stopped', index: i);
      case ShowEvent.cued || ShowEvent.armed:
        _endRun('replaced');
    }
  }

  /// The engine's state: the film's position for the `start+S` and `end-S` cues.
  void onState(PlayerState s) {
    final run = _run;
    if (run == null || run.ended || s.output != Output.film || s.itemIndex == null) return;
    final i = s.itemIndex!;
    if (i < 0 || i >= _show.items.length || _show.items[i].id != run.id) return;
    final item = _show.items[i];
    final pos = s.position;
    final last = run.position;
    run.position = pos;
    if (pos <= last) return; // paused, or a jump back: nothing is fired twice
    for (var c = 0; c < item.cues.length; c++) {
      if (run.done.contains(c)) continue;
      final cue = item.cues[c];
      final double? t = switch (cue.at.anchor) {
        CueAnchor.start when cue.at.offsetS > 0 => (item.inS ?? 0) + cue.at.offsetS,
        CueAnchor.end when cue.at.offsetS > 0 => switch (item.outS ?? s.duration) {
            final double end => end - cue.at.offsetS,
            null => null,
          },
        _ => null,
      };
      if (t == null || !(last < t && pos >= t)) continue;
      run.done.add(c);
      if (pos - last <= maxStep) {
        _fire(i, c, 'position');
      } else {
        _skip(
            i,
            c,
            Msg('cue.skip_jumped', 'the film jumped past it (${last.toStringAsFixed(1)} -> ${pos.toStringAsFixed(1)} s)',
                {'from': last.toStringAsFixed(1), 'to': pos.toStringAsFixed(1)}));
      }
    }
  }

  /// The wall clock (every second): the `start-S` cues before a timed start.
  void tick() {
    final plan = plannedStart;
    if (plan == null) return;
    final now = _now();
    for (var i = 0; i < _show.items.length; i++) {
      final item = _show.items[i];
      if (item.startAt == null || item.cues.isEmpty) continue;
      final planned = plan(item.id);
      if (planned == null) continue;
      for (var c = 0; c < item.cues.length; c++) {
        final cue = item.cues[c];
        if (cue.at.anchor != CueAnchor.beforeStart) continue;
        final at = planned.subtract(Duration(milliseconds: (cue.at.offsetS * 1000).round()));
        if (now.isBefore(at)) continue;
        final key = '${item.id}#$c@${planned.toIso8601String()}';
        if (!_clockDone.add(key)) continue;
        if (now.difference(at) <= clockGrace) {
          _fire(i, c, 'clock');
        } else if (now.isBefore(planned)) {
          _skip(
              i,
              c,
              Msg('cue.skip_passed', 'its time (${at.toIso8601String()}) passed while the player was not running',
                  {'at': at.toIso8601String()}));
        }
      }
    }
  }

  void _endRun(String reason, {int? index}) {
    final run = _run;
    if (run == null || run.ended) return;
    run.ended = true;
    final i = index ?? _show.items.indexWhere((it) => it.id == run.id);
    if (i < 0) return;
    final item = _show.items[i];
    for (var c = 0; c < item.cues.length; c++) {
      final cue = item.cues[c];
      if (cue.at.anchor == CueAnchor.end && cue.at.offsetS == 0 && run.done.add(c)) _fire(i, c, reason);
    }
  }

  void _skip(int i, int c, Msg why) {
    final item = _show.items[i];
    log('cue_skipped', {..._line(i, c), 'reason': why.en, 'msg': why});
    if (item.cues[c].kind == 'osc') {
      onProblem?.call(Msg('cue.not_sent', 'Cue "${item.cues[c].name}" of ${item.displayTitle} not sent: $why',
          {'cue': item.cues[c].name, 'title': item.displayTitle, 'why': why}));
    }
  }

  Map<String, Object?> _line(int i, int c) {
    final item = _show.items[i];
    final cue = item.cues[c];
    return {'item': i, 'id': item.id, 'title': item.displayTitle, 'cue': c, 'at': cue.at.text, 'kind': cue.kind, 'name': cue.name};
  }

  void _fire(int i, int c, String reason) {
    final item = _show.items[i];
    final cue = item.cues[c];
    final adapter = adapters.where((a) => a.handles(cue)).firstOrNull;
    if (adapter == null) {
      log('cue_skipped', {..._line(i, c), 'reason': 'this player cannot fire "${cue.kind}" cues'});
      return;
    }
    final base = _line(i, c);
    final ctx = CueContext(show: _show, item: item, index: i, reason: reason);
    late final Future<void> f;
    f = () async {
      try {
        final detail = await adapter.fire(cue, ctx);
        log('cue_fired', {...base, 'reason': reason, ...detail});
      } on CueFailed catch (e) {
        log('cue_failed', {...base, 'reason': reason, 'error': e.reason, 'msg': e.msg});
        onProblem?.call(Msg('cue.failed', 'Cue "${cue.name}" of ${item.displayTitle} failed: ${e.reason}',
            {'cue': cue.name, 'title': item.displayTitle, 'why': e.msg}));
      } catch (e) {
        log('cue_failed', {...base, 'reason': reason, 'error': '$e'});
        onProblem?.call(Msg('cue.failed', 'Cue "${cue.name}" of ${item.displayTitle} failed: $e',
            {'cue': cue.name, 'title': item.displayTitle, 'why': '$e'}));
      } finally {
        _pending.remove(f);
      }
    }();
    _pending.add(f);
  }
}
