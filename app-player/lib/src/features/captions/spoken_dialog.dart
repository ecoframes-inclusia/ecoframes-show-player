// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Spoken version window (0.36.0, P12c; ADR-0026 point 3): a voice for these subtitles (the laptop's own
/// voices of their language first; cloud voices only with a key, said so), 60 s listening samples played on the
/// laptop's own output, then the whole version made by media's spoken_subs.py and added to a copy of the film
/// (ffmpeg, stream copy), which the item then plays (Sound and subtitles is confirmed again). Never while a film
/// is on.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/captions_strings.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';
import '../../workspace/arrange.dart' show announce;

Future<void> showSpokenDialog(BuildContext context, ShowItem item, CaptionChoice choice) => showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SpokenDialog(item: item, choice: choice),
    );

class SpokenDialog extends StatefulWidget {
  const SpokenDialog({super.key, required this.item, required this.choice});

  final ShowItem item;
  final CaptionChoice choice;

  @override
  State<SpokenDialog> createState() => _SpokenDialogState();
}

class _SpokenDialogState extends State<SpokenDialog> {
  MediaTools? _tools;
  bool _looked = false;
  List<SpokenVoice> _voices = const [];
  String? _voice;
  final _other = TextEditingController();
  SpokenSubs? _run;
  String? _busy;
  String? _line;
  String? _note;
  Tone _tone = Tone.neutral;
  List<SpokenResult> _samples = const [];
  SpokenResult? _made;
  String? _film;
  Process? _player;
  String? _playing;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_find()));
  }

  @override
  void dispose() {
    _run?.stop();
    _player?.kill();
    _other.dispose();
    super.dispose();
  }

  Future<void> _find() async {
    final cc = AppScope.of(context).captions;
    final tools = await (cc?.host.mediaTools ?? MediaTools.find).call();
    List<SpokenVoice> voices = const [];
    if (tools != null) {
      try {
        voices = await SpokenSubs(tools).voices(lang: widget.choice.lang);
      } on Object {
        voices = const [];
      }
    }
    if (!mounted) return;
    setState(() {
      _looked = true;
      _tools = tools;
      _voices = voices;
      _voice = voices.where((v) => v.spec != 'tone').firstOrNull?.spec ?? voices.firstOrNull?.spec;
    });
  }

  ShowItem get _item => AppScope.of(context).playback.state.show.items.where((it) => it.id == widget.item.id).firstOrNull ?? widget.item;
  String get _filmPath => AppScope.of(context).playback.state.show.resolve(_item.film);
  bool get _filmOn => AppScope.of(context).playback.state.output == Output.film;

  String? get _voiceSpec {
    final o = _other.text.trim();
    return o.isNotEmpty ? o : _voice;
  }

  SpokenSource get _source {
    final c = widget.choice;
    if (c.source == 'embedded') return SpokenSource.film(c.stream!);
    return SpokenSource.file(AppScope.of(context).playback.state.show.resolve(c.file!));
  }

  SpokenSubs _subs() => _run = SpokenSubs(_tools!, onLine: (l) {
        if (mounted) setState(() => _line = l);
      });

  void _failed(CaptionsText t, SpokenSubsException e) => setState(() {
        _busy = null;
        _tone = Tone.danger;
        _note = e.code == 3 ? t.noVoice : (e.code == -1 ? t.stopped : t.spokenFailed(e.message.trim().split('\n').last));
      });

  Future<void> _makeSamples() async {
    final t = AppScope.of(context).strings.cc;
    final v = _voiceSpec;
    if (v == null) return;
    setState(() {
      _busy = t.makingSamples;
      _note = null;
      _samples = const [];
    });
    try {
      final dir = Directory.systemTemp.createTempSync('inclusia_spoken');
      final r = await _subs().sample(_filmPath, _source, [v], outDir: dir.path, lang: widget.choice.lang);
      if (!mounted) return;
      setState(() {
        _busy = null;
        _samples = r;
      });
    } on SpokenSubsException catch (e) {
      if (mounted) _failed(t, e);
    }
  }

  Future<void> _listen(String path) async {
    _player?.kill();
    final mpv = AppScope.of(context).captions?.host.mpvPath;
    if (mpv == null) return;
    try {
      final p = await Process.start(mpv, ['--no-config', '--no-video', '--force-window=no', '--really-quiet', '--audio-device=auto', path]);
      setState(() {
        _player = p;
        _playing = path;
      });
      unawaited(p.exitCode.then((_) {
        if (mounted && _playing == path) setState(() => _playing = null);
      }));
    } on ProcessException {
      return;
    }
  }

  void _stopListening() {
    _player?.kill();
    setState(() => _playing = null);
  }

  Future<void> _make() async {
    final scope = AppScope.of(context);
    final t = scope.strings.cc;
    final v = _voiceSpec;
    final lang = widget.choice.lang;
    final ff = scope.captions?.host.ffmpeg;
    if (v == null || lang == null) return;
    final names = spokenNames(_filmPath, lang);
    setState(() {
      _busy = t.making;
      _note = null;
      _made = null;
      _film = null;
    });
    try {
      final r = await _subs().render(_filmPath, _source, v, out: names.mka, lang: lang);
      if (!mounted) return;
      setState(() {
        _made = r;
        _busy = ff == null ? null : t.adding;
        _note = ff == null ? t.noFfmpeg : null;
        _tone = Tone.warning;
      });
      if (ff == null) return;
      final err = await addSpokenTrack(ff, _filmPath, r.out, names.mkv);
      if (!mounted) return;
      setState(() {
        _busy = null;
        if (err != null) {
          _tone = Tone.danger;
          _note = t.addFailed(err.split('\n').last);
        } else {
          _film = names.mkv;
          _tone = Tone.success;
          _note = t.madeFile(names.mkv.split(RegExp(r'[\\/]')).last);
        }
      });
      announce(context, _note!);
    } on SpokenSubsException catch (e) {
      if (mounted) _failed(t, e);
    }
  }

  Future<void> _use() async {
    final scope = AppScope.of(context);
    final ed = scope.editor;
    final f = _film;
    if (ed == null || f == null) return;
    final rel = showRelativePath(f, scope.playback.state.show.baseDir);
    try {
      final r = await ed.apply(EditItem(widget.item.id, {'film': rel}));
      scope.source.rememberEdit(r, scope.strings.cc.useIt);
    } on EngineRefused catch (e) {
      setState(() {
        _tone = Tone.danger;
        _note = scope.strings.msg(e.msg);
      });
      return;
    }
    if (!mounted) return;
    scope.playback.message = scope.strings.cc.usedIt;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final t = scope.strings.cc;
    final k = Skin.of(context);
    final c = k.c;
    final small = k.text(k.t.bodySmall, c.textSecondary);
    final voice = _voices.where((v) => v.spec == _voice).firstOrNull;
    final cloud = _other.text.trim().startsWith(RegExp(r'azure|google')) || (voice != null && !voice.offline);
    final idle = _busy == null && !_filmOn && _tools != null && _voiceSpec != null;
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => _busy == null ? Navigator.of(context).pop() : null},
      child: Dialog(
        backgroundColor: c.panelRaised,
        insetPadding: EdgeInsets.all(k.s.xxl),
        child: SizedBox(
          width: 760,
          child: Padding(
            padding: EdgeInsets.all(k.s.xl),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Semantics(
                header: true,
                child: Text(t.spokenTitle(widget.choice.label.isEmpty ? (widget.choice.lang ?? '?') : widget.choice.label),
                    overflow: TextOverflow.ellipsis, style: k.text(k.t.heading, c.textPrimary)),
              ),
              SizedBox(height: k.s.s),
              Text(t.spokenHint, style: small),
              SizedBox(height: k.s.m),
              if (_filmOn) StatusChip(t.filmOn, tone: Tone.warning, textKey: const Key('spoken-film-on')),
              if (_looked && _tools == null) StatusChip(t.noTools, tone: Tone.danger, textKey: const Key('spoken-no-tools')),
              if (_tools != null) ...[
                Row(children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      key: const Key('spoken-voice'),
                      initialValue: _voice,
                      isExpanded: true,
                      decoration: InputDecoration(labelText: t.voice, isDense: true),
                      items: [for (final v in _voices) DropdownMenuItem(value: v.spec, child: Text(v.label, overflow: TextOverflow.ellipsis))],
                      onChanged: _busy != null ? null : (v) => setState(() => _voice = v),
                    ),
                  ),
                  SizedBox(width: k.s.m),
                  SizedBox(
                    width: 260,
                    child: TextField(
                      key: const Key('spoken-other'),
                      controller: _other,
                      enabled: _busy == null,
                      decoration: InputDecoration(labelText: t.otherVoice, isDense: true),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ]),
                if (cloud) Padding(padding: EdgeInsets.only(top: k.s.xs), child: Text(t.cloudNote, key: const Key('spoken-cloud'), style: k.text(k.t.bodySmall, c.warning))),
                SizedBox(height: k.s.m),
                Wrap(spacing: k.s.m, runSpacing: k.s.s, children: [
                  SkinButton(focusable: true, key: const Key('spoken-samples'), label: t.samples, onPressed: idle ? _makeSamples : null),
                  SkinButton(focusable: true, kind: ButtonKind.primary, key: const Key('spoken-make'), label: t.make, onPressed: idle ? _make : null),
                  if (_busy != null)
                    SkinButton(focusable: true, key: const Key('spoken-stop'), label: t.stop, onPressed: () => _run?.stop()),
                ]),
                for (final s in _samples)
                  Padding(
                    padding: EdgeInsets.only(top: k.s.s),
                    child: Row(children: [
                      Expanded(child: Text('${s.voice}: ${t.result(s)}', style: small)),
                      SkinButton(
                        focusable: true,
                        key: Key('spoken-listen-${s.voice}'),
                        label: _playing == s.out ? t.stop : t.listenTo(s.voice),
                        onPressed: _playing == s.out ? _stopListening : () => _listen(s.out),
                      ),
                    ]),
                  ),
              ],
              if (_busy != null) ...[
                SizedBox(height: k.s.m),
                Text(_busy!, key: const Key('spoken-busy'), style: k.text(k.t.body, c.textPrimary)),
                if (_line != null) Text(_line!, maxLines: 1, overflow: TextOverflow.ellipsis, style: small),
                const LinearProgressIndicator(),
              ],
              if (_made != null) Padding(padding: EdgeInsets.only(top: k.s.m), child: Text(t.result(_made!), key: const Key('spoken-result'), style: small)),
              if (_note != null) Padding(padding: EdgeInsets.only(top: k.s.s), child: StatusChip(_note!, tone: _tone, textKey: const Key('spoken-note'))),
              SizedBox(height: k.s.l),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                if (_film != null) ...[
                  FilledButton(key: const Key('spoken-use'), onPressed: _use, child: Text(t.useIt)),
                  SizedBox(width: k.s.m),
                ],
                TextButton(key: const Key('spoken-close'), onPressed: _busy == null ? () => Navigator.of(context).pop() : null, child: Text(t.close)),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}
