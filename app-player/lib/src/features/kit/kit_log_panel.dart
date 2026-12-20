// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/chips.dart';
import 'kit_ui.dart';

/// The Kit log panel (P9; op-app's Log tab): the hub's recent events, newest first, a warnings
/// filter, Refresh and Download log (the whole log of this boot, through the system's Save dialog).
/// The hub's rate limit is shared by every client (control-api.md "Rate limit"): this panel reads
/// `GET /log` only while it is open, every [interval] (op-app: every second) and never while a film
/// plays: then only when the operator presses Refresh. A connection without the log
/// (`features.log` false: the cable) says so.
class KitLogPanel extends StatefulWidget {
  const KitLogPanel({super.key, this.interval = const Duration(seconds: 3)});

  static const id = 'kit_log';

  final Duration interval;

  @override
  State<KitLogPanel> createState() => _KitLogPanelState();
}

class _KitLogPanelState extends State<KitLogPanel> {
  List<({int ms, String level, String tag, String msg})> _lines = const [];
  var _warnOnly = false;
  String? _error;
  Timer? _timer;
  var _reading = false;
  var _readOnce = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(widget.interval, (_) => _tick());
    WidgetsBinding.instance.addPostFrameCallback((_) => _tick(first: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// A film plays (or is held, or armed): nothing extra goes to the hub.
  bool get _filmLoaded => AppScope.of(context).playback.state.locked;

  void _tick({bool first = false}) {
    if (!mounted) return;
    // The first read when the panel opens is the operator's own request; after it, never during a film.
    if (!first && _filmLoaded) return;
    unawaited(_read());
  }

  Future<void> _read() async {
    final scope = AppScope.of(context);
    final reads = scope.kit.reads;
    final h = scope.kit.view.hub;
    if (reads == null || h == null || !h.features.log || !scope.kit.view.online || _reading) return;
    _reading = true;
    try {
      final l = await reads.hubLogLines(n: 300);
      if (mounted) {
        setState(() {
          _lines = l;
          _error = null;
          _readOnce = true;
        });
      }
    } on KitException catch (e) {
      if (mounted) setState(() => _error = e.reason);
    } finally {
      _reading = false;
    }
  }

  Future<void> _download(HubStatus h) async {
    final scope = AppScope.of(context);
    final reads = scope.kit.reads;
    if (reads == null) return;
    final kt = scope.strings.kt;
    try {
      final text = await reads.hubLogText();
      final up = kt.uptime(h.uptimeMs).replaceAll(RegExp('[: ]'), '');
      final path = await reads.saveText('inclusia-log-up-$up.txt', text);
      if (path != null) scope.kit.note(Msg('text', kt.savedTo(path)), from: KitLogPanel.id);
    } on KitException catch (e) {
      scope.kit.note(Msg('text', kt.logDownloadFailed(scope.strings.kitReason(e.reason))), ok: false, from: KitLogPanel.id);
    }
  }

  @override
  Widget build(BuildContext context) => KitPanelFrame(
        id: KitLogPanel.id,
        scroll: false,
        builder: (context, h, v, stale) {
          final scope = AppScope.of(context);
          final kt = scope.strings.kt;
          final k = Skin.of(context);
          final c = k.c;
          if (!h.features.log) {
            return Text(kt.logNotAvailable, key: const Key('log-none'), style: k.text(k.t.bodySmall, c.warning));
          }
          final shown = [for (final l in _lines.reversed) if (!_warnOnly || l.level != 'I') l];
          return ListenableBuilder(
            listenable: scope.playback,
            builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(spacing: k.s.s, runSpacing: k.s.xs, crossAxisAlignment: WrapCrossAlignment.center, children: [
                KitButton(kt.warningsOnly,
                    key: const Key('log-warn'), selected: _warnOnly, onPressed: () => setState(() => _warnOnly = !_warnOnly)),
                KitButton(kt.refresh, key: const Key('log-refresh'), onPressed: _read),
                KitButton(kt.downloadLog, key: const Key('log-download'), onPressed: () => _download(h)),
              ]),
              SizedBox(height: k.s.xs),
              Text(scope.playback.state.locked ? kt.logPaused : kt.logLive(widget.interval.inSeconds),
                  key: const Key('log-mode'), style: k.text(k.t.caption, c.textSecondary)),
              if (_error != null) Text(kt.listFailed(scope.strings.kitReason(_error!)), style: k.text(k.t.bodySmall, c.warning)),
              SizedBox(height: k.s.xs),
              Expanded(
                child: Semantics(
                  label: kt.logSemantics,
                  container: true,
                  child: shown.isEmpty
                      ? Text(_readOnce ? kt.logEmpty : kt.loadingLog, style: k.text(k.t.bodySmall, c.textSecondary))
                      : ListView.builder(
                          key: const Key('log-list'),
                          itemCount: shown.length,
                          itemBuilder: (context, i) {
                            final l = shown[i];
                            final color = l.level == 'E' ? c.danger : (l.level == 'W' ? c.warning : c.textPrimary);
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 1),
                              child: Text.rich(
                                TextSpan(children: [
                                  TextSpan(text: '${kt.uptime(l.ms)}  ', style: k.text(k.t.caption, c.textSecondary)),
                                  TextSpan(text: '${l.level}  ', style: k.text(k.t.caption, color)),
                                  TextSpan(text: '${l.tag}  ', style: k.text(k.t.caption, c.textSecondary)),
                                  TextSpan(text: l.msg, style: k.text(k.t.bodySmall, color)),
                                ]),
                              ),
                            );
                          },
                        ),
                ),
              ),
            ]),
          );
        },
      );
}

/// The Kit log panel's header: nothing (the log has no state worth a chip; its warnings show in it).
class KitLogTrailing extends StatelessWidget {
  const KitLogTrailing({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: scope.kit,
      builder: (context, _) {
        final h = scope.kit.view.hub;
        if (h == null || h.features.log) return const SizedBox.shrink();
        return StatusChip(scope.strings.kt.noLogChip, tone: Tone.neutral);
      },
    );
  }
}
