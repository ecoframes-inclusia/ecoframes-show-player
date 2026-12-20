// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Captions section of Sound and subtitles (0.36.0, P12c; ADR-0026): which of the film's text subtitles go
/// to the phones (default: every one but forced and picture tracks), each one's language, kind and name in the
/// phones' menu, what Inclusia has (on the phones, kept, between films), the warnings of its list, the Preview,
/// the Spoken version, Send now, Live text to phones. The dialog's Confirm writes the choices into the item.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../safety/confirm.dart' show askYesNo;
import '../../l10n/captions_strings.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';
import '../../workspace/arrange.dart' show announce;
import 'caption_preview.dart';
import 'captions_controller.dart';
import 'live_captions_window.dart';
import 'spoken_dialog.dart';

/// 0.56.5 (F22, our card of 2026-11-18): the per-caption spoken button's words and tooltip: with Settings >
/// Spoken subtitles on it is the older way, "Voice over the film (old)".
(String, String?) spokenButtonOf(CaptionsText t, {required bool spokenOn}) => spokenOn ? (t.spokenOld, t.spokenOldTip) : (t.spoken, null);

class CaptionsSection extends StatefulWidget {
  const CaptionsSection({super.key, required this.item, required this.choices, required this.onChanged, this.rules});

  final ShowItem item;
  final List<CaptionChoice> choices;
  final ValueChanged<List<CaptionChoice>> onChanged;
  final TrackRules? rules;

  @override
  State<CaptionsSection> createState() => _CaptionsSectionState();
}

class _CaptionsSectionState extends State<CaptionsSection> {
  final _labels = <String, TextEditingController>{};
  final _langs = <String, TextEditingController>{};
  String? _note;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final cc = AppScope.of(context).captions;
      final st = AppScope.of(context).playback.state;
      if (cc != null) unawaited(cc.prepare(widget.item, read: st.output != Output.film));
    });
  }

  @override
  void dispose() {
    for (final c in [..._labels.values, ..._langs.values]) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _ctl(Map<String, TextEditingController> m, String id, String text) => m.putIfAbsent(id, () => TextEditingController(text: text));

  void _set(int i, CaptionChoice c) {
    final l = [...widget.choices];
    l[i] = c;
    widget.onChanged(l);
  }

  String _source(CaptionChoice c, CaptionsText t) =>
      [c.source == 'embedded' ? t.filmTrack(c.stream! + 1) : c.file!.split(RegExp(r'[\\/]')).last, if (c.title != null) '"${c.title}"'].join(' ');

  Future<void> _sendNow() async {
    final scope = AppScope.of(context);
    final cc = scope.captions;
    final t = scope.strings.cc;
    if (cc == null) return;
    setState(() => _sending = true);
    final r = await cc.tick(read: scope.playback.state.output != Output.film);
    if (!mounted) return;
    setState(() {
      _sending = false;
      _note = r == null
          ? (cc.hubAccepts ? null : t.hubNone)
          : r.filmPlaying
              ? t.filmPlaying
              : r.failed.isNotEmpty
                  ? t.failed(r.failed.values.map((e) => '${e.$1} ${e.$2}').join('; '))
                  : (r.uploaded.isEmpty ? t.upToDate : t.sent(r.uploaded.length));
    });
    if (_note != null) announce(context, _note!);
  }

  Future<void> _removeAll() async {
    final scope = AppScope.of(context);
    final us = scope.strings.us;
    // 0.47.0 (P13): a dangerous button says what it will do and asks first
    if (!await askYesNo(context,
        title: us.removeCaptionsTitle, body: us.removeCaptionsBody, yes: us.removeCaptionsYes, no: scope.strings.kt.cancel, destructive: true)) {
      return;
    }
    if (!mounted) return;
    final a = await scope.captions?.deleteAll();
    if (!mounted || a == null) return;
    setState(() => _note = a.ok ? scope.strings.cc.removed : scope.strings.cc.failed('${a.error} ${a.message}'));
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final cc = scope.captions;
    final t = scope.strings.cc;
    final k = Skin.of(context);
    final small = k.text(k.t.bodySmall, k.c.textSecondary);
    final kitUrl = scope.playback.state.show.kitUrl;
    return ListenableBuilder(
      listenable: cc ?? scope.playback,
      builder: (context, _) {
        final online = cc?.host.online() ?? false;
        // 0.56.5 (F18): "auto" and not found yet: the captions go when Inclusia is found
        final (String hubLine, Tone hubTone) = kitUrl == null || cc == null
            ? (scope.playback.state.show.kitAuto ? t.kitLooking : t.noKit, Tone.neutral)
            : !online
                ? (t.hubOffline, Tone.warning)
                : !cc.hubAccepts
                    ? (t.hubNone, Tone.neutral)
                    : cc.hubOnAir
                        ? (t.hubOnAir, Tone.success)
                        : (t.hubStored, Tone.accent);
        final film = cc?.of(widget.item.id);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SectionLabel(scope.strings.caps(t.heading)),
          Text(t.hint, style: small),
          SizedBox(height: k.s.s),
          Wrap(spacing: k.s.s, runSpacing: k.s.s, crossAxisAlignment: WrapCrossAlignment.center, children: [
            StatusChip(hubLine, tone: hubTone, textKey: const Key('captions-hub')),
            if (cc != null && kitUrl != null) ...[
              SkinButton(focusable: true, key: const Key('captions-send-now'), label: t.sendNow, onPressed: _sending || !online ? null : _sendNow),
              SkinButton(focusable: true, key: const Key('captions-live'), label: t.live, onPressed: () => showLiveCaptions(context)),
              // 0.49.0 (item 31, fix 3): Destructive (red outline, red words)
              SkinButton(
                  focusable: true,
                  key: const Key('captions-remove'),
                  label: t.removeAll,
                  kind: ButtonKind.destructive,
                  onPressed: online && cc.hubAccepts ? _removeAll : null),
            ],
          ]),
          if (_note != null) Padding(padding: EdgeInsets.only(top: k.s.xs), child: Text(_note!, key: const Key('captions-note'), style: small)),
          // 0.51.0 (P17): sessions of another program (op-app, the live Q&A tool, a test client), in plain words
          for (final o in cc?.otherPrograms ?? const <HubCaptionSession>[])
            Padding(
                padding: EdgeInsets.only(top: k.s.xs),
                child: Text(t.otherProgram(o.session, o.label), key: Key('captions-other-${o.session}'), style: small)),
          for (final (i, c) in widget.choices.indexed) _row(context, t, i, c, film),
        ]);
      },
    );
  }

  Widget _row(BuildContext context, CaptionsText t, int i, CaptionChoice c, FilmCaptions? film) {
    final scope = AppScope.of(context);
    final cc = scope.captions;
    final k = Skin.of(context);
    final small = k.text(k.t.bodySmall, k.c.textSecondary);
    final id = c.id;
    final prepared = film?.prepared[id];
    final session = cc?.sessionOf(widget.item.id, c);
    // 0.55.0 (rules 1.15): an easy text is never sent; the row says why, on or off. 0.56.5 (F22, our card of
    // 2026-11-18): on its own line under the file's name (its long words squeezed the name out of the row)
    final waits = !c.picture && captionKindWaits(c.kind);
    // 0.56.5 (F22): with Settings > Spoken subtitles on, the per-caption button is the older way (a copy of the film
    // with the voice mixed in): it says so
    final spokenOn = scope.settings?.spoken?.settings.on ?? false;
    final chips = <Widget>[
      if (c.picture)
        StatusChip(t.problem('picture'), tone: Tone.neutral)
      else if (waits)
        ...const <Widget>[]
      else if (c.on && c.lang == null)
        StatusChip(t.problem('language'), tone: Tone.warning)
      else if (c.on && prepared?.error != null)
        StatusChip(t.problem(prepared!.error!), tone: Tone.danger)
      else if (c.on && c.listKind == CaptionListKind.ad && cc != null && cc.hubAccepts && !(scope.kit.view.hub?.captionsInfo?.takes(CaptionListKind.ad) ?? false))
        StatusChip(t.adNotTaken, tone: Tone.neutral)
      else if (c.on && session != null)
        StatusChip(session.air == 'on_air' ? t.onAir(session.session) : t.stored(session.session), tone: session.air == 'on_air' ? Tone.success : Tone.accent)
      else if (c.on)
        StatusChip(film?.notRead == true && prepared == null ? t.notRead : t.between),
      if (c.on && prepared?.list != null && prepared!.list!.cues.any((q) => q.speaker.isNotEmpty))
        StatusChip(t.speakers({for (final q in prepared.list!.cues) if (q.speaker.isNotEmpty) q.speaker}.length), tone: Tone.neutral, dot: false),
      if (c.on && prepared != null && prepared.list != null)
        StatusChip(prepared.warnings.isEmpty ? t.noWarnings : t.warnings(prepared.warnings.length), tone: prepared.warnings.isEmpty ? Tone.neutral : Tone.warning, dot: false),
    ];
    return Padding(
      padding: EdgeInsets.only(top: k.s.s),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Checkbox(
            key: Key('captions-on-$id'),
            value: c.on,
            onChanged: c.picture ? null : (v) => _set(i, c.copyWith(on: v ?? false)),
          ),
          Flexible(child: Text(_source(c, t), overflow: TextOverflow.ellipsis, style: k.text(k.t.body, c.picture ? k.c.textSecondary : k.c.textPrimary))),
          for (final w in chips) Padding(padding: EdgeInsets.only(left: k.s.s), child: w),
        ]),
        if (waits)
          Padding(
            padding: const EdgeInsets.only(left: 40),
            child: Align(
              alignment: Alignment.centerLeft,
              child: StatusChip(t.kindWaits(c.kind), key: Key('captions-waits-$id'), tone: Tone.neutral),
            ),
          ),
        if (c.on && !c.picture)
          Padding(
            padding: EdgeInsets.only(left: 40, top: k.s.xs),
            child: Wrap(spacing: k.s.m, runSpacing: k.s.s, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SizedBox(
                width: 110,
                child: TextField(
                  key: Key('captions-lang-$id'),
                  controller: _ctl(_langs, id, c.lang ?? ''),
                  decoration: InputDecoration(labelText: t.language, isDense: true, helperText: c.lang == null ? t.languageHint : null),
                  onChanged: (v) {
                    final lang = captionLang(v.trim(), widget.rules);
                    if (lang == null) return;
                    final keep = c.label.isNotEmpty && c.label != captionLabel(c.lang, c.kind, widget.rules);
                    _set(i, c.copyWith(lang: lang, label: keep ? null : captionLabel(lang, c.kind, widget.rules)));
                    if (!keep) _ctl(_labels, id, '').text = captionLabel(lang, c.kind, widget.rules);
                  },
                ),
              ),
              SizedBox(
                width: 290,
                child: DropdownButtonFormField<String>(
                  key: Key('captions-kind-$id'),
                  initialValue: c.kind,
                  isDense: true,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: t.kind, isDense: true),
                  // 0.55.0: the row's own kind is listed too (an AD script, an easy text), so its value is one of the items
                  items: [
                    for (final x in ['full', 'sdh', 'forced', if (!const {'full', 'sdh', 'forced'}.contains(c.kind)) c.kind])
                      DropdownMenuItem(value: x, child: Text(t.kindName(x), overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    final keep = c.label.isNotEmpty && c.label != captionLabel(c.lang, c.kind, widget.rules);
                    _set(i, c.copyWith(kind: v, label: keep ? null : captionLabel(c.lang, v, widget.rules)));
                    if (!keep) _ctl(_labels, id, '').text = captionLabel(c.lang, v, widget.rules);
                  },
                ),
              ),
              SizedBox(
                width: 220,
                child: TextField(
                  key: Key('captions-label-$id'),
                  controller: _ctl(_labels, id, c.label),
                  maxLength: captionLabelMax,
                  decoration: InputDecoration(labelText: t.label, isDense: true, counterText: ''),
                  onChanged: (v) => _set(i, c.copyWith(label: v.trim())),
                ),
              ),
              SkinButton(
                focusable: true,
                key: Key('captions-preview-$id'),
                label: t.preview,
                onPressed: cc == null || c.lang == null ? null : () => showCaptionPreview(context, widget.item, c),
              ),
              SkinButton(
                focusable: true,
                key: Key('captions-spoken-$id'),
                label: spokenButtonOf(t, spokenOn: spokenOn).$1,
                tooltip: spokenButtonOf(t, spokenOn: spokenOn).$2,
                onPressed: c.lang == null || c.kind == 'forced' ? null : () => showSpokenDialog(context, widget.item, c),
              ),
            ]),
          ),
        if (c.on && prepared?.notes?.any == true)
          Padding(padding: const EdgeInsets.only(left: 40), child: Text(t.notes(prepared!.notes!.toJson()), style: small)),
      ]),
    );
  }
}
