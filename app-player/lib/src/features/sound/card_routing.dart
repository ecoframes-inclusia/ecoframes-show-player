// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, our item 33 of 2026-10-28): ANY MULTICHANNEL SOUND CARD, the screens. Settings > Sound's card
/// section ([SoundCardSettings]: the card, its routing in one line, Routing..., Keep for the venue, every sound device
/// of the laptop with its outputs and formats) and the ROUTING view ([CardRoutingDialog]): which of the film's
/// versions each output of the card plays, as the film's sound dialog shows Inclusia's (item 15): OPERATOR rows (one
/// per output, what it plays, a test tone that names the output while it plays) and the TECHNICIAN patch grid (rows =
/// the show's USB channels, columns = the card's outputs in its own order). The core is sound/sound_card.dart.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/card_strings.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';
import '../editor/editor_frame.dart' show DropArrow, EditorFrame;

/// What the card screens ask of the app (the services; tests give a fake). Never opens a device itself.
abstract class SoundCardHost {
  /// Windows' outputs with their outputs and formats (and whether mpv lists them).
  Future<List<SoundCard>> soundCards();

  /// The test tone on output [output] of the show's card (looped until [stopCardTone]); a refusal, or null.
  Future<Msg?> playCardTone(int output);

  Future<void> stopCardTone();
}

/// Opens the Routing view; the card with the routes chosen, or null (Cancel).
Future<CardOutputConfig?> showCardRouting(BuildContext context,
        {required CardOutputConfig card, required int usbChannels, String? layout, SoundCardHost? host}) =>
    showDialog<CardOutputConfig>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CardRoutingDialog(card: card, usbChannels: usbChannels, layout: layout, host: host),
    );

class CardRoutingDialog extends StatefulWidget {
  const CardRoutingDialog({super.key, required this.card, required this.usbChannels, this.layout, this.host});

  final CardOutputConfig card;

  /// The show's USB channels (the film's versions, as Inclusia would get them) and its USB layout.
  final int usbChannels;
  final String? layout;
  final SoundCardHost? host;

  @override
  State<CardRoutingDialog> createState() => _CardRoutingDialogState();
}

class _CardRoutingDialogState extends State<CardRoutingDialog> {
  late List<int?> _routes = widget.card.routesFor(widget.usbChannels, layout: widget.layout);

  /// The output whose tone plays now.
  int? _playing;
  Msg? _toneProblem;

  CardOutputConfig get _card => CardOutputConfig(
      id: widget.card.id, name: widget.card.name, channels: widget.card.channels, mask: widget.card.mask, bits: widget.card.bits, routes: _routes);

  @override
  void dispose() {
    if (_playing != null) unawaited(widget.host?.stopCardTone());
    super.dispose();
  }

  Future<void> _tone(int n) async {
    final h = widget.host;
    if (h == null) return;
    if (_playing == n) {
      await h.stopCardTone();
      if (mounted) setState(() => _playing = null);
      return;
    }
    final no = await h.playCardTone(n);
    if (!mounted) return;
    setState(() {
      _toneProblem = no;
      _playing = no == null ? n : null;
    });
  }

  Future<void> _close(CardOutputConfig? result) async {
    if (_playing != null) await widget.host?.stopCardTone();
    _playing = null;
    if (mounted) Navigator.of(context).pop(result);
  }

  void _set(int output, int? usb) => setState(() => _routes[output - 1] = usb);

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final sc = s.sc;
    final k = Skin.of(context);
    final c = k.c;
    final tech = scope.workspace.state.userLevel.tech;
    final used = _routes.where((u) => u != null && u <= widget.usbChannels).length;
    return EditorFrame(
      title: sc.title(widget.card.name),
      width: tech ? 1000 : 860,
      saveLabel: sc.save,
      onCancel: () => unawaited(_close(null)),
      onSave: () => unawaited(_close(_card)),
      children: [
        Row(children: [
          Expanded(child: Text(sc.used(used, widget.card.channels), key: const Key('card-routing-summary'), style: k.text(k.t.body, c.textPrimary))),
          SkinButton(
            focusable: true,
            key: const Key('card-routing-defaults'),
            label: sc.defaults,
            icon: Icons.restart_alt_rounded,
            tooltip: sc.defaultsTip,
            onPressed: () => setState(() => _routes = defaultCardRoutes(widget.card.channels, widget.usbChannels, pairs: widget.layout == 'pairs')),
          ),
        ]),
        if (tech) _grid(context, sc) else _rows(context, sc),
        if (_playing != null)
          Semantics(
            liveRegion: true,
            child: StatusChip(sc.playing(_playing!, widget.card.speakerOf(_playing!)), key: const Key('card-tone-playing'), tone: Tone.accent),
          ),
        if (_toneProblem != null) Text(s.msg(_toneProblem!), key: const Key('card-tone-problem'), style: k.text(k.t.bodySmall, c.warning)),
        Text(sc.noPhones, key: const Key('card-routing-phones'), style: k.text(k.t.bodySmall, c.textSecondary)),
        if (tech) Text(sc.cardDetail(_card), key: const Key('card-routing-detail'), style: k.text(k.t.label, c.textSecondary)),
      ],
    );
  }

  /// The versions a route may name.
  List<DropdownMenuItem<int?>> _choices(CardText sc) => [
        DropdownMenuItem<int?>(value: null, child: Text(sc.silent, overflow: TextOverflow.ellipsis)),
        for (var u = 1; u <= widget.usbChannels; u++)
          DropdownMenuItem<int?>(value: u, child: Text(sc.versionLong(u, layout: widget.layout), overflow: TextOverflow.ellipsis)),
      ];

  Widget _testButton(CardText sc, int n, {bool small = false}) {
    final on = _playing == n;
    return SkinButton(
      focusable: true,
      key: Key('card-tone-$n'),
      label: small ? '' : (on ? sc.stop : sc.test),
      icon: on ? Icons.stop_rounded : Icons.volume_up_rounded,
      tooltip: sc.toneTip,
      semanticLabel: '${on ? sc.stop : sc.test} ${sc.outputName(n)}',
      onPressed: widget.host == null ? null : () => unawaited(_tone(n)),
    );
  }

  /// The Operator's rows: one per output of the card (its number and position), what it plays, its test tone.
  Widget _rows(BuildContext context, CardText sc) {
    final scope = AppScope.of(context);
    final k = Skin.of(context);
    final c = k.c;
    Widget head(String t, {double? w}) {
      final text = Text(t, style: k.text(k.t.label, c.textSecondary));
      return w == null ? text : SizedBox(width: w, child: text);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionLabel(scope.strings.caps(sc.rowsHeading)),
      Text(sc.intro, style: k.text(k.t.bodySmall, c.textSecondary)),
      SizedBox(height: k.s.s),
      Row(children: [head(sc.colOutput, w: 160), Expanded(child: head(sc.colPlays)), head(sc.colTest, w: 120)]),
      SizedBox(height: k.s.xs),
      for (var n = 1; n <= widget.card.channels; n++)
        SizedBox(
          key: Key('card-row-$n'),
          height: 36,
          child: Row(children: [
            SizedBox(
              width: 160,
              child: Text('${sc.outputName(n)}  ${widget.card.speakerOf(n)}',
                  style: k.text(k.t.body, _playing == n ? c.accentForeground : c.textPrimary)),
            ),
            Expanded(
              child: Semantics(
                label: '${sc.outputName(n)}: ${_routes[n - 1] == null ? sc.silent : sc.versionLong(_routes[n - 1]!, layout: widget.layout)}',
                child: DropdownButton<int?>(
                  key: Key('card-route-$n'),
                  value: _routes[n - 1] != null && _routes[n - 1]! > widget.usbChannels ? null : _routes[n - 1],
                  isExpanded: true,
                  isDense: true,
                  underline: const SizedBox.shrink(),
                  icon: const DropArrow(),
                  items: _choices(sc),
                  onChanged: (v) => _set(n, v),
                ),
              ),
            ),
            SizedBox(width: k.s.m),
            SizedBox(width: 108, child: Align(alignment: Alignment.centerLeft, child: _testButton(sc, n))),
          ]),
        ),
    ]);
  }

  /// The Technician's patch grid: rows = the show's USB channels, columns = the card's outputs (its own order, the
  /// position in the tooltip); a click sets or clears the output's version; a test tone under each column.
  Widget _grid(BuildContext context, CardText sc) {
    final scope = AppScope.of(context);
    final k = Skin.of(context);
    final c = k.c;
    final n = widget.card.channels;
    final w = n > 12 ? 38.0 : 44.0;
    Widget head(String t, {String? tip}) {
      final box = SizedBox(width: w, child: Center(child: Text(t, style: k.text(k.t.label, c.textSecondary))));
      return tip == null ? box : Tooltip(message: tip, child: box);
    }

    Widget cell(int usb, int out) {
      final on = _routes[out - 1] == usb;
      return Semantics(
        button: true,
        label: '${sc.usbRow(usb, layout: widget.layout)}, ${sc.outputName(out)}',
        child: InkWell(
          key: Key('card-patch-$usb-$out'),
          onTap: () => _set(out, on ? null : usb),
          child: Container(
            width: w,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(border: Border.all(color: c.border), color: on ? c.accent.withValues(alpha: 0.25) : null),
            child: on ? Icon(Icons.check_rounded, size: 16, color: c.accentForeground) : null,
          ),
        ),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Tooltip(message: sc.patchTip, child: SectionLabel(scope.strings.caps(sc.patchHeading))),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const SizedBox(width: 220),
            for (var o = 1; o <= n; o++) head('$o', tip: '${sc.outputName(o)} (${widget.card.speakerOf(o)})'),
          ]),
          Row(children: [
            const SizedBox(width: 220),
            for (var o = 1; o <= n; o++) head(widget.card.speakerOf(o)),
          ]),
          for (var u = 1; u <= widget.usbChannels; u++)
            Row(key: Key('card-patch-row-$u'), children: [
              SizedBox(
                width: 220,
                child: Text(sc.usbRow(u, layout: widget.layout),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: k.text(k.t.bodySmall, c.textPrimary)),
              ),
              for (var o = 1; o <= n; o++) cell(u, o),
            ]),
          SizedBox(height: k.s.xs),
          Row(children: [
            SizedBox(width: 220, child: Text(sc.colTest, style: k.text(k.t.label, c.textSecondary))),
            for (var o = 1; o <= n; o++) SizedBox(width: w, child: Center(child: _gridTone(sc, o))),
          ]),
        ]),
      ),
    ]);
  }

  Widget _gridTone(CardText sc, int o) {
    final on = _playing == o;
    final c = Skin.of(context).c;
    return Tooltip(
      message: '${on ? sc.stop : sc.test} ${sc.outputName(o)}: ${sc.toneTip}',
      child: IconButton(
        key: Key('card-tone-$o'),
        iconSize: 16,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 30, height: 26),
        icon: Icon(on ? Icons.stop_rounded : Icons.volume_up_rounded, color: on ? c.accentForeground : c.textSecondary),
        onPressed: widget.host == null ? null : () => unawaited(_tone(o)),
      ),
    );
  }
}

/// Settings > Sound when the Sound list says "a multichannel sound card": the card (the plugged-in ones with their
/// outputs and formats), the routing in one line, Routing..., Keep for the venue, the hint that phones and Auracast
/// need Inclusia, and every sound device of the laptop.
class SoundCardSettings extends StatefulWidget {
  const SoundCardSettings({
    super.key,
    required this.value,
    required this.usbChannels,
    this.layout,
    required this.editable,
    required this.onChanged,
    this.host,
    this.venueName,
    this.onKeepForVenue,
    this.cards,
  });

  /// The draft's `audio.card` (a JSON object, or null).
  final Object? value;
  final int usbChannels;
  final String? layout;
  final bool editable;
  final ValueChanged<Map<String, Object?>?> onChanged;
  final SoundCardHost? host;

  /// The show's venue (null: none, no Keep button).
  final String? venueName;
  final Future<void> Function(Map<String, Object?> card)? onKeepForVenue;

  /// Given devices (tests); null: asked of [host].
  final List<SoundCard>? cards;

  @override
  State<SoundCardSettings> createState() => _SoundCardSettingsState();
}

class _SoundCardSettingsState extends State<SoundCardSettings> {
  List<SoundCard>? _cards;
  bool _kept = false;

  @override
  void initState() {
    super.initState();
    _cards = widget.cards;
    if (_cards == null) unawaited(_load());
  }

  Future<void> _load() async {
    List<SoundCard> found;
    try {
      found = await (widget.host?.soundCards() ?? Future.value(const <SoundCard>[])).timeout(const Duration(seconds: 8));
    } catch (_) {
      found = const [];
    }
    if (mounted) setState(() => _cards = found);
  }

  CardOutputConfig? get _card => CardOutputConfig.fromJson(widget.value);

  void _choose(String? id) {
    final c = (_cards ?? const <SoundCard>[]).where((x) => x.id == id).firstOrNull;
    if (c == null) return;
    final cur = _card;
    final next = cur == null ? CardOutputConfig.fromCard(c) : cur.onCard(c);
    // the routes written out (the default, until the operator changes them), so mpv and the checks read the same
    final routes = next.routesFor(widget.usbChannels, layout: widget.layout);
    widget.onChanged(CardOutputConfig(id: next.id, name: next.name, channels: next.channels, mask: next.mask, bits: next.bits, routes: routes).toJson());
    setState(() => _kept = false);
  }

  Future<void> _routing() async {
    final cur = _card;
    if (cur == null) return;
    final r = await showCardRouting(context, card: cur, usbChannels: widget.usbChannels, layout: widget.layout, host: widget.host);
    if (r != null) {
      widget.onChanged(r.toJson());
      if (mounted) setState(() => _kept = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final sc = scope.strings.sc;
    final k = Skin.of(context);
    final c = k.c;
    final card = _card;
    final cards = _cards;
    final choices = multichannelChoices(cards ?? const []);
    final chosenThere = card != null && choices.any((x) => x.id == card.id || x.name == card.name);
    final value = card == null ? null : (choices.where((x) => x.id == card.id).firstOrNull ?? choices.where((x) => x.name == card.name).firstOrNull)?.id ?? '';
    final small = k.text(k.t.bodySmall, c.textSecondary);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DropdownButtonFormField<String>(
        key: const Key('settings-card'),
        initialValue: value,
        isExpanded: true,
        icon: const DropArrow(),
        decoration: InputDecoration(labelText: sc.cardLabel, hintText: sc.cardNone),
        items: [
          for (final x in choices) DropdownMenuItem(value: x.id, child: Text(sc.cardItem(x), overflow: TextOverflow.ellipsis)),
          if (card != null && !chosenThere) DropdownMenuItem(value: '', child: Text(sc.cardMissing(card.name), overflow: TextOverflow.ellipsis)),
        ],
        onChanged: widget.editable ? _choose : null,
      ),
      SizedBox(height: k.s.s),
      if (card != null)
        Row(children: [
          Expanded(
            child: Text(sc.routesSummary(card, widget.usbChannels, layout: widget.layout),
                key: const Key('settings-card-routes'), style: k.text(k.t.body, c.textPrimary)),
          ),
          SizedBox(width: k.s.m),
          SkinButton(
            focusable: true,
            key: const Key('settings-card-routing'),
            label: sc.routing,
            icon: Icons.cable_rounded,
            tooltip: sc.routingTip,
            onPressed: widget.editable ? () => unawaited(_routing()) : null,
          ),
          if (widget.venueName != null && widget.onKeepForVenue != null) ...[
            SizedBox(width: k.s.s),
            SkinButton(
              focusable: true,
              key: const Key('settings-card-venue'),
              label: sc.keepForVenue(widget.venueName!),
              icon: Icons.place_rounded,
              tooltip: sc.keepForVenueTip,
              onPressed: () async {
                await widget.onKeepForVenue!(card.toJson());
                if (mounted) setState(() => _kept = true);
              },
            ),
          ],
        ]),
      if (_kept && widget.venueName != null) Text(sc.keptForVenue(widget.venueName!), key: const Key('settings-card-kept'), style: small),
      SizedBox(height: k.s.xs),
      Text(sc.cardHint, key: const Key('settings-card-hint'), style: small),
      SizedBox(height: k.s.m),
      Text(sc.devicesHeading, style: k.text(k.t.label, c.textSecondary)),
      SizedBox(height: k.s.xs),
      if (cards == null)
        Text(sc.devicesLoading, style: small)
      else if (cards.isEmpty)
        Text(sc.devicesNone, style: small)
      else
        for (final (i, x) in cards.indexed)
          Padding(
            padding: EdgeInsets.only(bottom: k.s.xxs),
            child: Row(children: [
              Icon(x.inclusia ? Icons.hub_rounded : Icons.speaker_rounded, size: 16, color: c.textSecondary),
              SizedBox(width: k.s.s),
              Expanded(child: Text(sc.deviceLine(x), key: Key('settings-device-$i'), style: k.text(k.t.bodySmall, c.textPrimary))),
            ]),
          ),
    ]);
  }
}
