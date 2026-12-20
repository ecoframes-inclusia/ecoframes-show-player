// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';
import 'kit_actions.dart';
import 'kit_ui.dart';

/// The Routing panel (P9; op-app's Routing tab, ADR-0009): per broadcast what it plays, its level,
/// the routing check's finding with Use and Dismiss, and the source picker as on the touchscreen
/// (Off, USB 1..n, the stereo pairs 1+2, 3+4, ...) plus any other pair; Back to the profile's routes.
/// Below: every USB channel from the laptop with its level, CLIP, SILENT and the broadcasts that play
/// it (7.1 names on the 8-channel card). Every change goes to the hub (on air it asks: its words, Cancel
/// first); show mode greys the pickers (the hub refuses them). Live routes are not saved: a reload, a
/// profile apply or a restart brings back the profile's.
class RoutingPanel extends StatelessWidget {
  const RoutingPanel({super.key});

  static const id = 'routing';

  @override
  Widget build(BuildContext context) => KitPanelFrame(
        id: id,
        builder: (context, h, v, stale) {
          final kt = context.kt;
          final k = Skin.of(context);
          final c = k.c;
          final derived = kitOf(context).derived;
          final locked = h.showMode;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (locked) Text(kt.routesLocked, key: const Key('routing-locked'), style: k.text(k.t.bodySmall, c.warning)),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Text(
                  '${h.features.routingCheck ? kt.routingCheckLine(h) : ''}${h.features.routingCheck ? ' ' : ''}${kt.liveNotSaved}',
                  style: k.text(k.t.bodySmall, c.textSecondary),
                ),
              ),
              SizedBox(width: k.s.m),
              KitButton(kt.backToProfile,
                  key: const Key('routing-reset'),
                  allowed: !locked && h.anyLiveRoute,
                  onPressed: () => runKitRequest(context, const KitRequest(KitCommand.routeReset), from: id)),
            ]),
            SizedBox(height: k.s.m),
            LayoutBuilder(builder: (context, box) {
              final cols = box.maxWidth >= 700 ? 2 : 1;
              final w = (box.maxWidth - (cols - 1) * k.s.m) / cols;
              return Wrap(spacing: k.s.m, runSpacing: k.s.m, children: [
                for (final (i, b) in h.broadcasts.indexed)
                  SizedBox(
                    width: w,
                    child: _BroadcastRoute(
                      b: b,
                      hold: i < derived.holds.length ? derived.holds[i] : null,
                      channels: h.usb.channels,
                      locked: locked,
                      stale: stale,
                      routingCheck: h.features.routingCheck,
                      otherName: (n) => n >= 1 && n <= h.broadcasts.length ? context.kt.broadcastName(h.broadcasts[n - 1]) : null,
                    ),
                  ),
              ]);
            }),
            SizedBox(height: k.s.l),
            _Inputs(h: h, holds: derived.inputHolds, stale: stale),
          ]);
        },
      );
}

class _BroadcastRoute extends StatelessWidget {
  const _BroadcastRoute(
      {required this.b,
      required this.hold,
      required this.channels,
      required this.locked,
      required this.stale,
      required this.routingCheck,
      required this.otherName});

  final HubBroadcast b;
  final double? hold;
  final int channels;
  final bool locked;
  final bool stale;
  final bool routingCheck;

  /// The name of broadcast n (1..4): a finding's other broadcast.
  final String? Function(int n) otherName;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final kt = scope.strings.kt;
    final k = Skin.of(context);
    final c = k.c;
    final name = kt.broadcastName(b);
    final f = routingCheck && b.enabled ? b.openFinding : null;
    void set(HubRoute r) => runKitRequest(context, KitRequest.route(b.index, r, target: name), from: RoutingPanel.id);
    return Semantics(
      container: true,
      label: kt.sourceOf(name),
      child: Container(
        key: Key('route-${b.index}'),
        padding: EdgeInsets.all(k.s.m),
        decoration: BoxDecoration(
          color: c.panelRaised,
          border: Border.all(color: f != null ? c.warning : c.border),
          borderRadius: BorderRadius.circular(k.r.m),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Semantics(header: true, child: Text(name, overflow: TextOverflow.ellipsis, style: k.text(k.t.bodyLarge, c.textPrimary)))),
            StatusChip(kt.air(b), tone: stale || !b.enabled ? Tone.neutral : (b.air == 'on_air' ? Tone.success : Tone.warning)),
          ]),
          SizedBox(height: k.s.xs),
          if (!b.enabled)
            Text(kt.disabledInProfile, style: k.text(k.t.bodySmall, c.textSecondary))
          else ...[
            Text.rich(
              TextSpan(children: [
                TextSpan(text: '${kt.plays}  ', style: k.text(k.t.label, c.textSecondary)),
                TextSpan(text: kt.routeText(b.route), style: b.routeLive ? k.text(k.t.body, c.warning) : TextStyle(fontSize: k.t.body)),
                if (b.routeLive) TextSpan(text: '   ${kt.changedProfile(b.profileRoute)}', style: k.text(k.t.bodySmall, c.warning)),
              ]),
              key: Key('route-plays-${b.index}'),
            ),
            SizedBox(height: k.s.xs),
            if (!stale) LevelBar(meter: b.meter, hold: hold, label: kt.levelSemantics(name, b.meter)),
            if (f != null) ...[
              SizedBox(height: k.s.s),
              Container(
                key: Key('finding-${b.index}'),
                padding: EdgeInsets.all(k.s.s),
                decoration: BoxDecoration(border: Border.all(color: c.warning), borderRadius: BorderRadius.circular(k.r.s)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(kt.findingText(f, name, f.other == null ? null : otherName(f.other!)),
                      style: k.text(k.t.bodySmall, c.textPrimary)),
                  SizedBox(height: k.s.xs),
                  Wrap(spacing: k.s.s, runSpacing: k.s.xs, children: [
                    if (f.suggest != null)
                      KitButton(kt.useRoute(f.suggest!),
                          key: Key('finding-use-${b.index}'),
                          allowed: !locked,
                          kind: ButtonKind.primary,
                          onPressed: () => runKitRequest(
                              context, KitRequest.suggestion(b.index, apply: true, target: name, suggest: f.suggest),
                              from: RoutingPanel.id)),
                    KitButton(kt.dismiss,
                        key: Key('finding-dismiss-${b.index}'),
                        onPressed: () =>
                            runKitRequest(context, KitRequest.suggestion(b.index, apply: false, target: name), from: RoutingPanel.id)),
                  ]),
                ]),
              ),
            ],
            SizedBox(height: k.s.s),
            Semantics(
              label: kt.chooseSource(name),
              container: true,
              child: Wrap(spacing: k.s.xs, runSpacing: k.s.xs, children: [
                for (final r in routeChoices(channels))
                  KitButton(kt.choiceLabel(r),
                      key: Key('route-${b.index}-${r.ch}-${r.ch2}'),
                      selected: r.sameAs(b.route),
                      allowed: !locked,
                      semanticLabel: kt.choiceSemantics(name, r),
                      onPressed: () => set(r)),
              ]),
            ),
            SizedBox(height: k.s.xs),
            _OtherMix(name: name, index: b.index, channels: channels, locked: locked, onSet: set),
          ],
        ]),
      ),
    );
  }
}

/// Any other pair of two different channels mixed to mono (op-app's "Other mix").
class _OtherMix extends StatefulWidget {
  const _OtherMix({required this.name, required this.index, required this.channels, required this.locked, required this.onSet});

  final String name;
  final int index;
  final int channels;
  final bool locked;
  final void Function(HubRoute r) onSet;

  @override
  State<_OtherMix> createState() => _OtherMixState();
}

class _OtherMixState extends State<_OtherMix> {
  var _a = 0;
  late var _b = widget.channels > 2 ? 2 : 1;

  @override
  Widget build(BuildContext context) {
    final kt = context.kt;
    final k = Skin.of(context);
    final n = widget.channels;
    final a = _a.clamp(0, n - 1), b = _b.clamp(0, n - 1);
    return Row(children: [
      Text(kt.otherMix, style: k.text(k.t.label, k.c.textSecondary)),
      SizedBox(width: k.s.s),
      _ChannelPick(
          key: Key('mix-a-${widget.index}'),
          value: a,
          channels: n,
          enabled: !widget.locked,
          label: kt.firstChannel(widget.name),
          onPick: (v) => setState(() => _a = v)),
      Padding(padding: EdgeInsets.symmetric(horizontal: k.s.xs), child: const Text('+')),
      _ChannelPick(
          key: Key('mix-b-${widget.index}'),
          value: b,
          channels: n,
          enabled: !widget.locked,
          label: kt.secondChannel(widget.name),
          onPick: (v) => setState(() => _b = v)),
      SizedBox(width: k.s.s),
      KitButton(kt.mix, key: Key('mix-set-${widget.index}'), allowed: !widget.locked && a != b, onPressed: () => widget.onSet(HubRoute(a, b))),
    ]);
  }
}

/// A USB channel picked from a menu (focusable: Enter or Space opens it, the arrows choose).
class _ChannelPick extends StatelessWidget {
  const _ChannelPick({super.key, required this.value, required this.channels, required this.enabled, required this.label, required this.onPick});

  final int value;
  final int channels;
  final bool enabled;
  final String label;
  final void Function(int v) onPick;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    return Semantics(
      label: label,
      value: 'USB ${value + 1}',
      button: true,
      child: PopupMenuButton<int>(
        enabled: enabled,
        tooltip: label,
        initialValue: value,
        popUpAnimationStyle: AnimationStyle.noAnimation,
        onSelected: onPick,
        itemBuilder: (_) => [for (var c = 0; c < channels; c++) PopupMenuItem(value: c, child: Text('USB ${c + 1}'))],
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: k.s.m, vertical: k.s.xxs + 2),
          decoration: BoxDecoration(border: Border.all(color: enabled ? k.c.accentBorder : k.c.border), borderRadius: BorderRadius.circular(k.r.s)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text('USB ${value + 1}', style: k.text(k.t.bodySmall, enabled ? k.c.textPrimary : k.c.textDisabled)),
            Icon(Icons.arrow_drop_down, size: 18, color: enabled ? k.c.textSecondary : k.c.textDisabled),
          ]),
        ),
      ),
    );
  }
}

/// Every USB channel from the laptop: its level, CLIP, SILENT, and the broadcasts that play it.
class _Inputs extends StatelessWidget {
  const _Inputs({required this.h, required this.holds, required this.stale});

  final HubStatus h;
  final List<double> holds;
  final bool stale;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final kt = scope.strings.kt;
    final k = Skin.of(context);
    final c = k.c;
    final eight = h.usb.channels == 8;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionLabel(kt.fromLaptop(h.usb)),
      if (stale || h.usb.inputs.isEmpty)
        Text(stale ? scope.strings.metersOffline : scope.strings.noMeters, style: k.text(k.t.bodySmall, c.textSecondary)),
      if (!stale)
        LayoutBuilder(builder: (context, box) {
          final cols = (box.maxWidth / 220).floor().clamp(1, 4);
          final w = (box.maxWidth - (cols - 1) * k.s.m) / cols;
          return Wrap(spacing: k.s.m, runSpacing: k.s.s, children: [
            for (final (i, m) in h.usb.inputs.indexed)
              SizedBox(
                width: w,
                child: MergeSemantics(
                  child: Column(key: Key('input-${m.ch}'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Text('USB ${m.ch + 1}', style: k.text(k.t.label, c.textPrimary)),
                      if (eight && m.ch < surroundNames.length)
                        Text('  ${surroundNames[m.ch]}', style: k.text(k.t.caption, c.textSecondary)),
                      const Spacer(),
                      LevelChips(meter: m, keyPrefix: 'input-${m.ch}'),
                    ]),
                    SizedBox(height: k.s.xxs),
                    LevelBar(meter: m, hold: i < holds.length ? holds[i] : null, label: kt.inputSemantics(m)),
                    Text(kt.playedBy(h.playersOf(m.ch).map(kt.broadcastName).toList()),
                        overflow: TextOverflow.ellipsis, style: k.text(k.t.caption, c.textSecondary)),
                  ]),
                ),
              ),
          ]);
        }),
    ]);
  }
}

/// The Routing panel's header: the open findings of the routing check, or the live routes.
class RoutingTrailing extends StatelessWidget {
  const RoutingTrailing({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: scope.kit,
      builder: (context, _) {
        final v = scope.kit.view;
        final h = v.hub;
        final kt = scope.strings.kt;
        if (!v.configured || h == null || !v.online) return const SizedBox.shrink();
        if (h.openFindings > 0) return StatusChip(kt.findingsCount(h.openFindings), tone: Tone.warning);
        if (h.anyLiveRoute) return StatusChip(kt.liveRoutesChip, tone: Tone.warning);
        return const SizedBox.shrink();
      },
    );
  }
}
