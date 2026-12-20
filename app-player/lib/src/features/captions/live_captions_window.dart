// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Live text to phones (0.36.0, P12c; ADR-0026 point 1 "Live text"): one short caption at once on the phones of
/// a language (an introduction, a Q&A, a message), sent as `caption_live`: into the session of that language's
/// list, or a live session of its own; shown for some seconds or until cleared. Open from the Show file menu and
/// the Captions section; Ctrl+Enter sends.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';
import '../../workspace/arrange.dart' show announce;
import 'captions_controller.dart';

Future<void> showLiveCaptions(BuildContext context) => showDialog<void>(
      context: context,
      builder: (_) => const LiveCaptionsWindow(),
    );

class LiveCaptionsWindow extends StatefulWidget {
  const LiveCaptionsWindow({super.key});

  @override
  State<LiveCaptionsWindow> createState() => _LiveCaptionsWindowState();
}

class _LiveCaptionsWindowState extends State<LiveCaptionsWindow> {
  final _line1 = TextEditingController();
  final _line2 = TextEditingController();
  final _speaker = TextEditingController();
  final _seconds = TextEditingController(text: '8');
  final _lang = TextEditingController();
  int? _session;
  String? _note;
  Tone _tone = Tone.neutral;
  bool _sending = false;

  @override
  void dispose() {
    for (final c in [_line1, _line2, _speaker, _seconds, _lang]) {
      c.dispose();
    }
    super.dispose();
  }

  String _newLang(BuildContext context) {
    final l = _lang.text.trim().toLowerCase();
    if (RegExp(r'^[a-z]{3}$').hasMatch(l)) return l;
    final show = AppScope.of(context).playback.state.show;
    return captionLang(hallLanguageOf(show), null) ?? 'ell';
  }

  Future<void> _send(CaptionsController cc, List<LiveTarget> targets, {bool clear = false}) async {
    final scope = AppScope.of(context);
    final t = scope.strings.cc;
    final target = targets.where((x) => x.session == _session).firstOrNull ?? targets.firstOrNull;
    if (target == null || (!clear && _line1.text.trim().isEmpty)) return;
    setState(() => _sending = true);
    final a = await cc.sendLive(LiveCaption(
      session: target.session,
      line1: _line1.text,
      line2: _line2.text,
      speaker: _speaker.text,
      showMs: ((double.tryParse(_seconds.text.replaceAll(',', '.')) ?? 0) * 1000).round(),
      lang: target.kind == 'new' ? target.lang : null,
      label: target.kind == 'new' ? '${target.lang} (live)' : null,
      clear: clear,
    ));
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (a != null && a.ok) {
        _tone = Tone.success;
        _note = clear ? t.liveCleared : t.liveSent(a.body['id']);
        if (!clear) {
          _line1.clear();
          _line2.clear();
        }
      } else {
        _tone = Tone.danger;
        _note = t.liveFailed(a == null ? 'no answer' : '${a.error} ${a.message}');
      }
    });
    announce(context, _note!);
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final t = scope.strings.cc;
    final k = Skin.of(context);
    final c = k.c;
    final cc = scope.captions;
    final small = k.text(k.t.bodySmall, c.textSecondary);
    return Dialog(
      backgroundColor: c.panelRaised,
      insetPadding: EdgeInsets.all(k.s.xxl),
      child: SizedBox(
        width: 640,
        child: Padding(
          padding: EdgeInsets.all(k.s.xl),
          child: ListenableBuilder(
            listenable: cc ?? scope.playback,
            builder: (context, _) {
              final ok = cc != null && cc.host.online() && cc.hubAccepts;
              final targets = cc?.liveTargets(lang: _newLang(context)) ?? const <LiveTarget>[];
              if (_session == null || !targets.any((x) => x.session == _session)) _session = targets.firstOrNull?.session;
              void send() {
                if (ok && !_sending) unawaited(_send(cc, targets));
              }

              return CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).pop(),
                  const SingleActivator(LogicalKeyboardKey.enter, control: true): send,
                },
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Semantics(header: true, child: Text(t.liveTitle, style: k.text(k.t.heading, c.textPrimary))),
                  SizedBox(height: k.s.s),
                  Text(t.liveHint, style: small),
                  SizedBox(height: k.s.m),
                  if (!ok) StatusChip(t.liveNoKit, tone: Tone.warning, textKey: const Key('live-no-kit')),
                  Row(children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        key: const Key('live-target'),
                        initialValue: _session,
                        isExpanded: true,
                        decoration: InputDecoration(labelText: t.where, isDense: true),
                        items: [for (final x in targets) DropdownMenuItem(value: x.session, child: Text(t.target(x), overflow: TextOverflow.ellipsis))],
                        onChanged: (v) => setState(() => _session = v),
                      ),
                    ),
                    SizedBox(width: k.s.m),
                    SizedBox(
                      width: 170,
                      child: TextField(
                        key: const Key('live-lang'),
                        controller: _lang,
                        decoration: InputDecoration(labelText: t.newLang, hintText: _newLang(context), isDense: true),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ]),
                  SizedBox(height: k.s.s),
                  TextField(key: const Key('live-speaker'), controller: _speaker, maxLength: captionSpeakerMax, decoration: InputDecoration(labelText: t.speaker, isDense: true, counterText: '')),
                  TextField(key: const Key('live-line1'), controller: _line1, autofocus: true, maxLength: 100, decoration: InputDecoration(labelText: t.line1, isDense: true)),
                  TextField(key: const Key('live-line2'), controller: _line2, maxLength: 100, decoration: InputDecoration(labelText: t.line2, isDense: true)),
                  SizedBox(
                    width: 220,
                    child: TextField(
                        key: const Key('live-seconds'),
                        controller: _seconds,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(labelText: t.showFor, isDense: true)),
                  ),
                  SizedBox(height: k.s.m),
                  Row(children: [
                    SkinButton(focusable: true, kind: ButtonKind.primary, key: const Key('live-send'), label: t.send, keyHint: 'Ctrl+Enter', onPressed: ok && !_sending ? send : null),
                    SizedBox(width: k.s.m),
                    SkinButton(focusable: true, key: const Key('live-clear'), label: t.clear, onPressed: ok && !_sending ? () => unawaited(_send(cc, targets, clear: true)) : null),
                    const Spacer(),
                    TextButton(key: const Key('live-close'), onPressed: () => Navigator.of(context).pop(), child: Text(t.close)),
                  ]),
                  if (_note != null) Padding(padding: EdgeInsets.only(top: k.s.s), child: StatusChip(_note!, tone: _tone, textKey: const Key('live-note'))),
                  if (cc != null && cc.liveHistory.isNotEmpty) ...[
                    SizedBox(height: k.s.m),
                    Text(t.recent, style: small),
                    for (final h in cc.liveHistory.take(5)) Text(h, maxLines: 1, overflow: TextOverflow.ellipsis, style: k.text(k.t.bodySmall, c.textPrimary)),
                  ],
                ]),
              );
            },
          ),
        ),
      ),
    );
  }
}
