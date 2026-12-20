// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/chips.dart';
import '../../workspace/layout.dart';
import '../../workspace/workspace.dart';
import 'kit_ui.dart';

/// The Broadcasts panel (P9; op-app's Show tab): one tile per broadcast with its name and air state,
/// language, board and side, what it plays (amber when it differs from the profile, with the
/// profile's route), Program_Info, the phones listening to it (direct copies on), its level with the
/// peak hold, CLIP, SILENT and ROUTE? (a routing-check finding: a click opens the Routing panel).
/// Above the tiles, with direct copies on: the phones listening against the cap, and a warning while
/// the hub is full. Nothing about phones while direct copies are off. Reads only the status the kit
/// panel already gets (no request of its own).
///
/// 0.26.0 (P11q, ADR-0019): below them, the phone-only streams in use (`status.phone_streams`): name and
/// air state (why it waits), language, USB channel and stream number, program info, the phones playing
/// it, and the level of its USB channel.
///
/// 0.27.0 (P11s, our test of 0.26.0): next to each broadcast's live name, the loaded film's
/// planned name and its state (applied, waiting and for what, not confirmed, conflict, not applied),
/// so the operator sees why the names did not change.
///
/// 0.30.0 (P11v, ADR-0023 plan B): above the tiles, the hub's plan line (`status.plan`) and the laptop
/// encoder's state; on each tile, where its phone stream comes from (the hub, the laptop, or QUIET and
/// why: late or missing frames), the hub's word first (encoder_health.dart).
///
/// 0.46.3 (P12t, contract/hub-api-encoder-plan): under the plan line, the encoder card's line (state, streams, bitrate,
/// load, losses; amber when it is lost).
class BroadcastsPanel extends StatelessWidget {
  const BroadcastsPanel({super.key});

  @override
  Widget build(BuildContext context) => KitPanelFrame(
        id: 'broadcasts',
        builder: (context, h, v, stale) {
          final kt = context.kt;
          final k = Skin.of(context);
          final d = h.direct;
          final kc = kitOf(context);
          final holds = kc.derived.holds;
          final plan = kc.planned;
          final scope = AppScope.of(context);
          final enc = kc.encoder;
          final sources = {for (final l in phoneSources(h, enc)) l.stream: l};
          // The source lines only where plan B matters: the encoder on, or the hub's laptop input on.
          final showSources = enc != null || (h.multicast?.laptop?.on ?? false) || sources.values.any((l) => l.source != StreamSource.hub);
          final hubPlan = h.plan;
          // P11w (ADR-0025): the plan the hub took, always (its line says streams, bitrate and why); 0.46.2: with the
          // encoder card's streams counted when the hub's own line forgets them
          final hubPlanText = hubPlanTextOf(h);
          final showHubPlan = hubPlan != null && hubPlanText.isNotEmpty;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (showHubPlan)
              Text(kt.hubPlanLine([hubPlanText, if (airRateMsg(hubPlan, uptimeMs: h.uptimeMs) case final a?) scope.strings.msg(a)].join(' ')), key: const Key('bc-plan'), style: k.text(k.t.bodySmall, hubPlan.quiet > 0 ? k.c.danger : (hubPlan.airOver && !stale ? k.c.warning : k.c.textSecondary))),
            // 0.46.3 (P12t): the encoder card's state, streams, bitrate, load and losses; a calm warning when lost
            if (encoderCardMsg(h) case final m?)
              Semantics(
                liveRegion: h.multicast!.encoderCard!.lost,
                child: Text(scope.strings.encoderCardLine(scope.strings.msg(m)),
                    key: const Key('bc-encoder-card'),
                    style: k.text(k.t.bodySmall, h.multicast!.encoderCard!.lost && !stale ? k.c.warning : k.c.textSecondary)),
              ),
            // 0.40.0 (P12g, ADR-0028 point 7): the kit's load in one line, and the audio task's health
            if (h.load != null)
              Text(scope.strings.msg(loadLine(h.load!)),
                  key: const Key('bc-load'), style: k.text(k.t.bodySmall, h.load!.short || h.load!.notSent > 0 ? k.c.warning : k.c.textSecondary)),
            // 0.53.2: a short dip the output buffers covered is a calm note in the plain colour ([HubStall.dip])
            if (h.stall != null)
              Semantics(
                liveRegion: h.stall!.behind,
                child: Text(scope.strings.msg(stallLine(h.stall!)),
                    key: const Key('bc-stall'), style: k.text(k.t.bodySmall, h.stall!.behind ? k.c.danger : k.c.textSecondary)),
              ),
            if (enc != null)
              Semantics(
                liveRegion: enc.trouble,
                child: Text(scope.strings.msg(encoderLine(enc)),
                    key: const Key('bc-encoder'), style: k.text(k.t.bodySmall, enc.trouble ? k.c.warning : k.c.textSecondary)),
              ),
            if (enc != null || showHubPlan || h.load != null || h.stall != null || encoderCardMsg(h) != null) SizedBox(height: k.s.s),
            if (plan != null) ...[
              Semantics(
                header: true,
                child: Text(kt.plannedHeading(plan.title), key: const Key('bc-planned-heading'), style: k.text(k.t.label, k.c.textSecondary)),
              ),
              if (plan.why != null)
                Text(kt.plannedNone(scope.strings.msg(plan.why!)), key: const Key('bc-planned-none'), style: k.text(k.t.bodySmall, k.c.textSecondary)),
              // P11w: the film audio plan the names carry (streams, K, bitrate, the keys still to send)
              if (plan.plan != null && plan.plan!.streams > 0)
                Text(kt.filmPlanLine(plan.plan!), key: const Key('bc-film-plan'), style: k.text(k.t.bodySmall, k.c.textSecondary)),
              if (plan.notSent.isNotEmpty)
                Text(kt.planNotSent(plan.notSent), key: const Key('bc-plan-not-sent'), style: k.text(k.t.bodySmall, k.c.warning)),
              if (plan.unplaced.where((x) => !plan.notSent.contains(x)).isNotEmpty)
                Text(kt.plannedUnplaced([for (final x in plan.unplaced) if (!plan.notSent.contains(x)) x]),
                    key: const Key('bc-planned-unplaced'), style: k.text(k.t.bodySmall, k.c.warning)),
              SizedBox(height: k.s.s),
            ],
            if (d != null && d.on) ...[
              Text.rich(
                TextSpan(children: [
                  TextSpan(text: kt.directTotal(d)),
                  if (kt.directRefused(d).isNotEmpty) TextSpan(text: '  ${kt.directRefused(d)}', style: TextStyle(color: k.c.warning)),
                ]),
                key: const Key('bc-phones-total'),
              ),
              if (d.full)
                Padding(
                  padding: EdgeInsets.only(top: k.s.xs),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(kt.directFull(d), key: const Key('bc-phones-full'), style: k.text(k.t.bodySmall, k.c.danger)),
                  ),
                ),
              SizedBox(height: k.s.m),
            ],
            LayoutBuilder(builder: (context, box) {
              final cols = (box.maxWidth / 250).floor().clamp(1, 4);
              final w = (box.maxWidth - (cols - 1) * k.s.m) / cols;
              return Wrap(spacing: k.s.m, runSpacing: k.s.m, children: [
                for (final (i, b) in h.broadcasts.indexed)
                  SizedBox(
                    width: w,
                    child: BroadcastTile(
                      b: b,
                      hold: i < holds.length ? holds[i] : null,
                      phones: d != null && d.on ? d.phonesOf(i) : null,
                      stale: stale,
                      planned: plan?.broadcast(b.index),
                      source: showSources && b.enabled ? sources[b.index] : null,
                      sound: b.enabled ? h.multicast?.soundOf(b.index) : null,
                    ),
                  ),
              ]);
            }),
            if (h.phoneStreamsInUse.isNotEmpty) ...[
              SizedBox(height: k.s.m),
              Semantics(
                header: true,
                child: Text(kt.phoneStreamsHeading, key: const Key('bc-phone-heading'), style: k.text(k.t.label, k.c.textSecondary)),
              ),
              SizedBox(height: k.s.xs),
              LayoutBuilder(builder: (context, box) {
                final cols = (box.maxWidth / 250).floor().clamp(1, 4);
                final w = (box.maxWidth - (cols - 1) * k.s.m) / cols;
                return Wrap(spacing: k.s.m, runSpacing: k.s.m, children: [
                  for (final p in h.phoneStreamsInUse)
                    SizedBox(
                      width: w,
                      child: _PhoneTile(
                        p: p,
                        hub: h,
                        phones: d != null && d.on ? (d.phonesOfPhoneStream(p.index - 1) ?? p.copies) : null,
                        stale: stale,
                        planned: plan?.phoneStream(p.index),
                        source: showSources && p.enabled ? sources[p.stream] : null,
                        sound: p.enabled ? h.multicast?.soundOf(p.stream) : null,
                      ),
                    ),
                ]);
              }),
            ],
          ]);
        },
      );
}

/// 0.47.0 (P13): broadcast [b]'s tile as the Broadcasts panel draws it (the Auracast panel's details of a row).
Widget broadcastTileFor(BuildContext context, HubStatus h, HubBroadcast b, {required bool stale}) {
  final kc = kitOf(context);
  final i = h.broadcasts.indexOf(b);
  final holds = kc.derived.holds;
  final d = h.direct;
  final enc = kc.encoder;
  final sources = {for (final l in phoneSources(h, enc)) l.stream: l};
  final showSources = enc != null || (h.multicast?.laptop?.on ?? false) || sources.values.any((l) => l.source != StreamSource.hub);
  return BroadcastTile(
    b: b,
    hold: i >= 0 && i < holds.length ? holds[i] : null,
    phones: d != null && d.on ? d.phonesOf(i) : null,
    stale: stale,
    planned: kc.planned?.broadcast(b.index),
    source: showSources && b.enabled ? sources[b.index] : null,
    sound: b.enabled ? h.multicast?.soundOf(b.index) : null,
  );
}

/// The loaded film's planned name of a broadcast or phone-only stream and its state (P11s).
class _Planned extends StatelessWidget {
  const _Planned(this.p, {required this.id});

  final PlannedName p;
  final String id;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final k = Skin.of(context);
    final why = p.why == null ? '' : scope.strings.msg(p.why!);
    final color = switch (p.state) {
      PlannedState.applied => k.c.success,
      PlannedState.waiting => k.c.warning,
      _ => k.c.danger,
    };
    return Text(scope.strings.kt.plannedLine(p, why),
        key: Key('bc-planned-$id'), maxLines: 3, overflow: TextOverflow.ellipsis, style: k.text(k.t.bodySmall, color));
  }
}

/// 0.30.0 (P11v): where a stream's phone audio comes from now.
class _Source extends StatelessWidget {
  const _Source(this.l, {required this.id});

  final PhoneSourceLine l;
  final String id;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final k = Skin.of(context);
    final color = l.quiet
        ? k.c.danger
        : l.trouble
            ? k.c.warning
            : l.source == StreamSource.laptop
                ? k.c.textPrimary
                : k.c.textSecondary;
    return Text(scope.strings.msg(l.msg!), key: Key('bc-source-$id'), maxLines: 2, overflow: TextOverflow.ellipsis, style: k.text(k.t.bodySmall, color));
  }
}

/// One broadcast's tile (also the Auracast panel's broadcast details, 0.47.0: [broadcastTileFor]).
class BroadcastTile extends StatelessWidget {
  const BroadcastTile({super.key, required this.b, required this.hold, required this.phones, required this.stale, this.planned, this.source, this.sound});

  /// P11v: its phone stream's source, or null (not shown).
  final PhoneSourceLine? source;

  /// 0.40.0 (P12g): its phone stream's sound (encoded, shared, asleep, not sent), or null.
  final HubStreamSound? sound;

  final HubBroadcast b;
  final double? hold;
  final int? phones;
  final bool stale;

  /// P11s: the loaded film's planned name for it, and its state.
  final PlannedName? planned;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final kt = scope.strings.kt;
    final k = Skin.of(context);
    final c = k.c;
    final finding = b.enabled ? b.openFinding : null;
    final name = kt.broadcastName(b);
    final live = b.enabled && b.routeLive;
    final amber = k.text(k.t.bodySmall, c.warning);
    final dim = k.text(k.t.bodySmall, c.textSecondary);
    return Semantics(
      container: true,
      label: name,
      child: Container(
        key: Key('bc-tile-${b.index}'),
        padding: EdgeInsets.all(k.s.m),
        decoration: BoxDecoration(
          color: c.panelRaised,
          border: Border.all(color: live || finding != null ? c.warning : c.border),
          borderRadius: BorderRadius.circular(k.r.m),
        ),
        child: Opacity(
          opacity: b.enabled ? 1 : 0.6,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(name, overflow: TextOverflow.ellipsis, style: k.text(k.t.bodyLarge, stale ? c.textSecondary : c.textPrimary)),
                ),
              ),
              SizedBox(width: k.s.s),
              StatusChip(kt.air(b),
                  key: Key('bc-air-${b.index}'),
                  tone: stale
                      ? Tone.neutral
                      : switch (b.air) {
                          _ when !b.enabled => Tone.neutral,
                          'on_air' => Tone.success,
                          'error' => Tone.danger,
                          'starting' || 'no_link' => Tone.warning,
                          _ => Tone.neutral,
                        }),
            ]),
            SizedBox(height: k.s.xxs),
            Text.rich(
              TextSpan(style: dim, children: [
                // 0.46.0 (P12q, D1): the preset as the status gives it (a layout may mix 48 and 24 kHz per S31)
                TextSpan(text: '${b.lang.isEmpty ? '---' : scope.strings.caps(b.lang)}  |  ${kt.boardSide(b)}  |  ${b.preset.isEmpty ? '' : '${b.preset}  |  '}'),
                TextSpan(text: kt.routeText(b.route), style: live ? amber : null),
                if (live) TextSpan(text: '  ·  ${kt.profileRoute(b.profileRoute)}', style: amber),
              ]),
              key: Key('bc-route-${b.index}'),
            ),
            Text(b.programInfo.isEmpty ? ' ' : b.programInfo, overflow: TextOverflow.ellipsis, style: k.text(k.t.bodySmall, c.textPrimary)),
            if (planned != null) _Planned(planned!, id: '${b.index}'),
            if (source?.msg != null && !stale) _Source(source!, id: '${b.index}'),
            if (sound != null && soundMsg(sound!) != null && !stale) _Sound(sound!, id: '${b.index}'),
            if (phones != null && b.enabled)
              Text(kt.phonesListening(phones!), key: Key('bc-phones-${b.index}'), style: k.text(k.t.bodySmall, c.textPrimary)),
            SizedBox(height: k.s.xs),
            if (!stale)
              LevelBar(meter: b.meter, hold: hold, label: kt.levelSemantics(name, b.meter))
            else
              Text(scope.strings.metersOffline, style: dim),
            SizedBox(height: k.s.xxs),
            Row(children: [
              Expanded(
                child: Text(stale ? '' : kt.levelText(b.meter), overflow: TextOverflow.ellipsis, style: dim),
              ),
              LevelChips(
                meter: stale ? MeterView(ch: b.meter.ch) : b.meter,
                route: finding,
                keyPrefix: 'bc-${b.index}',
                onRoute: () => scope.workspace.apply(const SetPanelVisible(PanelId.routing, true)),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// A phone-only stream (P11q): as a broadcast's tile, without the Auracast board and the routing check.
class _PhoneTile extends StatelessWidget {
  const _PhoneTile({required this.p, required this.hub, required this.phones, required this.stale, this.planned, this.source, this.sound});

  /// P11v: its source, or null (not shown).
  final PhoneSourceLine? source;

  /// 0.40.0 (P12g): its sound, or null.
  final HubStreamSound? sound;

  /// P11s: the loaded film's planned name for it, and its state.
  final PlannedName? planned;

  final HubPhoneStream p;
  final HubStatus hub;
  final int? phones;
  final bool stale;

  @override
  Widget build(BuildContext context) {
    final kt = AppScope.of(context).strings.kt;
    final k = Skin.of(context);
    final c = k.c;
    final name = kt.phoneStreamName(p);
    final dim = k.text(k.t.bodySmall, c.textSecondary);
    final hint = kt.phoneAirHint(p, hub);
    final ch = p.route.ch;
    final meter = ch >= 0 && ch < hub.usb.inputs.length ? hub.usb.inputs[ch] : null;
    return Semantics(
      container: true,
      label: '$name, ${kt.phoneStreamsHeading}',
      child: Container(
        key: Key('bc-phone-${p.index}'),
        padding: EdgeInsets.all(k.s.m),
        decoration: BoxDecoration(
          color: c.panelRaised,
          border: Border.all(color: hint.isNotEmpty ? c.warning : c.border),
          borderRadius: BorderRadius.circular(k.r.m),
        ),
        child: Opacity(
          opacity: p.enabled ? 1 : 0.6,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(Icons.smartphone, size: 16, color: c.textSecondary),
              SizedBox(width: k.s.xs),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(name, overflow: TextOverflow.ellipsis, style: k.text(k.t.bodyLarge, stale ? c.textSecondary : c.textPrimary)),
                ),
              ),
              SizedBox(width: k.s.s),
              StatusChip(kt.phoneAir(p),
                  key: Key('bc-phone-air-${p.index}'),
                  tone: stale || !p.enabled
                      ? Tone.neutral
                      : switch (p.air) {
                          'on_air' => Tone.success,
                          'waiting' => Tone.warning,
                          _ => Tone.neutral,
                        }),
            ]),
            SizedBox(height: k.s.xxs),
            Text(kt.phoneStreamLine(p), key: Key('bc-phone-line-${p.index}'), style: dim),
            Text(p.programInfo.isEmpty ? ' ' : p.programInfo, overflow: TextOverflow.ellipsis, style: k.text(k.t.bodySmall, c.textPrimary)),
            if (planned != null) _Planned(planned!, id: 'p${p.index}'),
            if (source?.msg != null && !stale) _Source(source!, id: 'p${p.index}'),
            if (sound != null && soundMsg(sound!) != null && !stale) _Sound(sound!, id: 'p${p.index}'),
            if (phones != null && p.enabled)
              Text(kt.phonesListening(phones!), key: Key('bc-phone-phones-${p.index}'), style: k.text(k.t.bodySmall, c.textPrimary)),
            if (hint.isNotEmpty) Text(hint, key: Key('bc-phone-hint-${p.index}'), style: k.text(k.t.bodySmall, c.warning)),
            if (meter != null && !stale) ...[
              SizedBox(height: k.s.xs),
              LevelBar(meter: meter, hold: null, label: kt.levelSemantics(name, meter)),
            ],
          ]),
        ),
      ),
    );
  }
}

/// The Broadcasts panel's header: what matters when it is collapsed (CLIP, ROUTE?, the phones).
class BroadcastsTrailing extends StatelessWidget {
  const BroadcastsTrailing({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: scope.kit,
      builder: (context, _) {
        final v = scope.kit.view;
        final h = v.hub;
        final kt = scope.strings.kt;
        if (!v.configured || h == null) return const SizedBox.shrink();
        if (!v.online) return StatusChip(scope.strings.kitOfflineFor(v.error), tone: Tone.warning);
        if (h.broadcasts.any((b) => b.enabled && b.meter.clipping)) return StatusChip(kt.clip, tone: Tone.danger);
        // P11v: a phone stream that should come from the laptop is silent
        if (phoneSources(h, scope.kit.encoder).any((l) => l.quiet)) return StatusChip(kt.quietShort, key: const Key('bc-quiet'), tone: Tone.danger);
        if (h.openFindings > 0) return StatusChip(kt.routeQ, tone: Tone.warning);
        final d = h.direct;
        if (d != null && d.on) return StatusChip(kt.phonesShort(d.copies), tone: d.full ? Tone.danger : Tone.neutral);
        return StatusChip(kt.onAirCount(h), tone: Tone.neutral);
      },
    );
  }
}

/// 0.40.0 (P12g, ADR-0028): a stream's sound under its tile: encoded, sharing another stream's encode, asleep on
/// digital silence, or not sent (the load governor shed it: in the warning colour).
class _Sound extends StatelessWidget {
  const _Sound(this.sound, {required this.id});

  final HubStreamSound sound;
  final String id;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final s = AppScope.of(context).strings;
    final bad = sound.sound == 'not_sent';
    return Text(s.msg(soundMsg(sound)!),
        key: Key('bc-sound-$id'), style: k.text(k.t.bodySmall, bad ? k.c.warning : k.c.textSecondary), overflow: TextOverflow.ellipsis);
  }
}
