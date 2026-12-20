// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/chips.dart';
import 'kit_ui.dart';

/// The Transmitters panel (P9; op-app's Transmitters tab): per S31 its link, firmware (and a
/// mismatch), BT address, input, ring, drift, slips and inserts per minute, CPU, transmit power, its
/// slots and last event; the multicast line (the phone streams); with direct copies on, the phones
/// listening per broadcast and the hub's counters. Read only, from the status the kit panel already
/// gets.
class TransmittersPanel extends StatelessWidget {
  const TransmittersPanel({super.key});

  @override
  Widget build(BuildContext context) => KitPanelFrame(
        id: 'transmitters',
        builder: (context, h, v, stale) {
          final kt = context.kt;
          final k = Skin.of(context);
          final rates = kitOf(context).derived.txRates;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            LayoutBuilder(builder: (context, box) {
              final cols = box.maxWidth >= 640 ? 2 : 1;
              final w = (box.maxWidth - (cols - 1) * k.s.m) / cols;
              return Wrap(spacing: k.s.m, runSpacing: k.s.m, children: [
                for (final (i, t) in h.transmitters.indexed)
                  SizedBox(
                    width: w,
                    child: TransmitterCard(t: t, rate: i < rates.length ? rates[i] : (slips: null, inserts: null), stale: stale),
                  ),
              ]);
            }),
            SizedBox(height: k.s.l),
            SectionLabel(kt.multicastHeading),
            _Multicast(h: h, stale: stale),
            if (h.direct != null && h.direct!.on) ...[
              SizedBox(height: k.s.l),
              SectionLabel(kt.phonesHeading),
              _Phones(h: h),
            ],
          ]);
        },
      );
}

/// One S31's card (also the Auracast panel's board details, 0.47.0).
class TransmitterCard extends StatelessWidget {
  const TransmitterCard({super.key, required this.t, required this.rate, required this.stale});

  final HubTransmitter t;
  final ({double? slips, double? inserts}) rate;
  final bool stale;

  @override
  Widget build(BuildContext context) {
    final kt = context.kt;
    final k = Skin.of(context);
    final c = k.c;
    return Semantics(
      container: true,
      label: kt.txTitle(t),
      child: Container(
        key: Key('tx-${t.board}'),
        padding: EdgeInsets.all(k.s.m),
        decoration: BoxDecoration(color: c.panelRaised, border: Border.all(color: c.border), borderRadius: BorderRadius.circular(k.r.m)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Semantics(header: true, child: Text(kt.txTitle(t), style: k.text(k.t.bodyLarge, c.textPrimary)))),
            StatusChip(t.linkUp ? kt.linkUp : kt.noLink,
                tone: stale ? Tone.neutral : (!t.linkUp ? Tone.warning : (t.state == 'ready' ? Tone.success : Tone.warning))),
          ]),
          SizedBox(height: k.s.xs),
          KvRow(kt.link, kt.linkLine(t)),
          if (t.fw != null) ...[
            KvRow(kt.firmware, kt.firmwareLine(t)),
            if (t.versionMismatch) KvRow('', kt.firmwareMismatch, warn: true, key: Key('tx-mismatch-${t.board}')),
            KvRow(kt.btAddress, t.btAddr ?? '-', mono: true),
          ] else
            KvRow(kt.firmware, kt.waitingHello),
          if (t.hasStatus) ...[
            KvRow(kt.input, kt.inputLine(t)),
            KvRow(kt.driftFix, kt.driftFixLine(rate.slips, rate.inserts, t.resets)),
            KvRow(kt.cpu, kt.cpuLine(t)),
            KvRow(kt.txPower, t.txPowerDbm == null ? '-' : '${t.txPowerDbm} dBm'),
            for (final (i, sl) in t.slots.indexed) KvRow(kt.slot(i), kt.slotLine(sl)),
            // 0.46.0 (P12q, contract/hub-api-chain): what this S31 receives per slot
            for (final h in t.health)
              KvRow(kt.slotReceives(h.slot), h.ok ? kt.healthOk(h) : AppScope.of(context).strings.msg(txHealthMsg(t, h)),
                  warn: !h.ok, key: Key('tx-health-${t.board}-${h.slot}')),
            if (t.ageMs > 3000) KvRow('', kt.statusAge(t.ageMs), warn: true),
          ] else
            KvRow(kt.statusLabel, kt.noStatus),
          KvRow(kt.lastEvent, t.lastEvent.isEmpty ? '-' : t.lastEvent),
        ]),
      ),
    );
  }
}

class _Multicast extends StatelessWidget {
  const _Multicast({required this.h, required this.stale});

  final HubStatus h;
  final bool stale;

  @override
  Widget build(BuildContext context) {
    final kt = context.kt;
    final k = Skin.of(context);
    final m = h.multicast;
    final rates = kitOf(context).derived.packetRates;
    if (!h.features.multicast || m == null) return Text(kt.noMulticast, style: k.text(k.t.bodySmall, k.c.textSecondary));
    if (!m.enabled && !m.running) return Text(kt.multicastOff, style: k.text(k.t.bodySmall, k.c.textSecondary));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(kt.multicastLine(m), key: const Key('mcast-line'), style: m.ethUp ? TextStyle(fontSize: k.t.bodySmall) : k.text(k.t.bodySmall, k.c.warning)),
      Wrap(spacing: k.s.l, children: [
        for (final (i, x) in m.streams.indexed)
          if (x.enabled) Text(kt.streamLine(i, stale || i >= rates.length ? null : rates[i], x.errors), style: k.text(k.t.caption, k.c.textSecondary)),
      ]),
    ]);
  }
}

class _Phones extends StatelessWidget {
  const _Phones({required this.h});

  final HubStatus h;

  @override
  Widget build(BuildContext context) {
    final kt = context.kt;
    final k = Skin.of(context);
    final d = h.direct!;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(kt.directTotal(d), key: const Key('tx-phones-total')),
      if (d.full)
        Semantics(liveRegion: true, child: Text(kt.directFull(d), style: k.text(k.t.bodySmall, k.c.danger))),
      Wrap(spacing: k.s.l, children: [
        for (final (i, b) in h.broadcasts.indexed)
          if (b.enabled) Text('${kt.broadcastName(b)}${b.lang.isEmpty ? '' : ' (${b.lang})'}: ${kt.phonesCount(d.phonesOf(i))}'),
      ]),
      Text(kt.phonesCounted, style: k.text(k.t.caption, k.c.textSecondary)),
      SizedBox(height: k.s.xs),
      KvRow(kt.copiesStarted, kt.copiesStartedValue(d.accepted), labelWidth: 190),
      KvRow(kt.refused, kt.refusedValue(d.refused, d.refusedFull), warn: d.refusedFull > 0, labelWidth: 190),
      KvRow(kt.expired, kt.expiredValue(d.expired), labelWidth: 190),
      KvRow(kt.sendErrors, '${d.sendErrors}', warn: d.sendErrors > 0, labelWidth: 190),
      KvRow(kt.udpPort, '${d.port}', labelWidth: 190),
    ]);
  }
}

/// The Transmitters panel's header: both links up, or which one is not.
class TransmittersTrailing extends StatelessWidget {
  const TransmittersTrailing({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: scope.kit,
      builder: (context, _) {
        final v = scope.kit.view;
        final h = v.hub;
        if (!v.configured || h == null || !v.online || h.transmitters.isEmpty) return const SizedBox.shrink();
        final kt = scope.strings.kt;
        final bad = [for (final t in h.transmitters) if (!t.linkUp || t.state != 'ready' || t.versionMismatch) t];
        return bad.isEmpty
            ? StatusChip(kt.txAllReady(h.transmitters.length), tone: Tone.success)
            : StatusChip(kt.txNotReady(bad), tone: Tone.warning);
      },
    );
  }
}
