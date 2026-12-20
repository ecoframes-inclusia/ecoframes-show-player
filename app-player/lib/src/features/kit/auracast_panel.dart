// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.47.0 (P13, our choice of 2026-10-26, spec item 9): the Auracast panel, the Broadcasts and Transmitters
/// panels in one compact panel (about 180 px with one board, 270 px with two, at 1920 x 1080; they took about 650).
/// - Top chips: on air, the delay T, the path's latency, and the phones full (its explanation on click).
/// - One line per board: its state with a symbol and a word (connected, no link, not fitted), the firmware (ok or
///   update), the CPU (Technician). A click: today's Transmitters card (link counters, firmware and protocol, BT
///   address, input, ring and drift, drift fix, CPU and heap).
/// - Under each board its broadcasts as short rows: the slot (headphones icon; Technician A1..A4), the name, the
///   level, (Technician: the USB channel, the phone copies, the preset 48 or 24 kHz), the state chip (on air, no link,
///   CLIP, ROUTE?). A click: today's broadcast tile (name heard, program info, board and slot, level, phone copies,
///   the routing check with its Route button, the planned name).
/// - Problems stay in the row or the board line; the details never hide a fault.
/// - Technician: All details (the Broadcasts panel as it was: the plan, the phone-only streams, the planned names).
/// Reads only the status the player already gets.
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/help_strings.dart' show HelpTopic;
import '../../theme/skin.dart';
import '../../ui/chips.dart';
import '../../ui/dialog_footer.dart';
import '../help/help_layer.dart' show HelpTarget;
import '../safety/confirm.dart';
import 'broadcasts_panel.dart';
import 'kit_ui.dart';
import 'transmitters_panel.dart';
import 'usb_meters.dart' show SegmentPainter;

/// A broadcast row's height (spec item 9: about 21 px).
const auracastRowH = 22.0;

class AuracastPanel extends StatelessWidget {
  const AuracastPanel({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: AppScope.of(context).workspace, // the user level
        builder: (context, _) => KitPanelFrame(
        id: 'auracast',
        builder: (context, h, v, stale) {
          final scope = AppScope.of(context);
          final us = scope.strings.us;
          final k = Skin.of(context);
          final tech = scope.workspace.state.userLevel.tech;
          final iv = scope.kit.inclusia;
          final a = iv.auracast;
          final d = h.direct;
          final full = d != null && d.on && d.full;
          final known = {for (final b in a.boards) b.board};
          final boards = [
            ...a.boards,
            // a broadcast the hub puts on no known board (an older hub): its own group
            if (h.broadcasts.any((b) => !known.contains(b.board)))
              BoardLine(board: '?', fitted: false, broadcasts: [for (final b in h.broadcasts) if (!known.contains(b.board)) b]),
          ];
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // 0.48.0 (P14, item 10d): the chips, a board and a broadcast say what they are in the ? help mode
            HelpTarget(topic: HelpTopic.auracastChips, child: Wrap(spacing: k.s.s, runSpacing: k.s.xs, children: [
              StatusChip(us.onAirChip(a.onAir, a.enabled),
                  key: const Key('auracast-onair'),
                  tone: stale ? Tone.neutral : (a.onAir == a.enabled && a.enabled > 0 ? Tone.success : Tone.warning),
                  symbol: true,
                  tooltip: us.onAirTip),
              StatusChip(us.delayChip(a.delayMs), key: const Key('auracast-delay'), tooltip: us.delayTip),
              if (a.path case final p?)
                StatusChip(us.pathChip(p), key: const Key('auracast-path'), tone: p.late && !stale ? Tone.warning : Tone.neutral, symbol: p.late, tooltip: us.pathTip),
              if (full)
                InkWell(
                  key: const Key('auracast-phones-full'),
                  onTap: () => showMessage(context, us.phonesFullChip, [us.phonesFullTip(d.copies, d.cap)]),
                  child: StatusChip(us.phonesFullChip, tone: Tone.danger, symbol: true, tooltip: us.phonesFullTip(d.copies, d.cap)),
                ),
            ])),
            SizedBox(height: k.s.s),
            for (final b in boards) ...[
              HelpTarget(topic: HelpTopic.boardLine, child: _BoardRow(b: b, h: h, tech: tech, stale: stale)),
              for (final x in b.broadcasts) HelpTarget(topic: HelpTopic.broadcastRow, child: _BroadcastRow(b: x, h: h, tech: tech, stale: stale, phones: d != null && d.on && h.broadcasts.indexOf(x) < d.perBroadcast.length ? d.phonesOf(h.broadcasts.indexOf(x)) : null)),
              SizedBox(height: k.s.xs),
            ],
            if (tech)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('auracast-details'),
                  onPressed: () => showAuracastDetails(context),
                  icon: const Icon(Icons.list_alt_rounded, size: 16),
                  label: Text(us.broadcastDetails),
                ),
              ),
          ]);
        },
      ),
      );
}

class _BoardRow extends StatelessWidget {
  const _BoardRow({required this.b, required this.h, required this.tech, required this.stale});

  final BoardLine b;
  final HubStatus h;
  final bool tech;
  final bool stale;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final us = scope.strings.us;
    final k = Skin.of(context);
    final tone = stale || !b.fitted ? Tone.neutral : (!b.linkUp ? Tone.danger : (b.ready ? Tone.success : Tone.warning));
    final word = !b.fitted ? us.notFitted : (b.linkUp ? us.linkOk : us.noLink);
    return Tooltip(
      message: us.boardTip(b),
      child: InkWell(
        key: Key('auracast-board-${b.board}'),
        onTap: b.tx == null ? null : () => _boardDetails(context, b, h, stale),
        child: Semantics(
          button: b.tx != null,
          label: '${us.board(b.board)}: $word${b.firmwareMismatch ? ', ${us.firmwareUpdate}' : ''}',
          excludeSemantics: true,
          child: SizedBox(
            height: 26,
            child: Row(children: [
              Icon(toneSymbol(tone) ?? Icons.remove_rounded, size: 14, color: toneColor(k, tone)),
              SizedBox(width: k.s.xs),
              Text(us.board(b.board), style: k.text(k.t.body, k.c.textPrimary)),
              SizedBox(width: k.s.s),
              Text(word, style: k.text(k.t.bodySmall, toneColor(k, tone))),
              if (b.fitted && b.linkUp) ...[
                SizedBox(width: k.s.s),
                if (b.firmwareMismatch)
                  StatusChip(us.firmwareUpdate, key: Key('auracast-fw-${b.board}'), tone: Tone.warning, symbol: true)
                else if (tech)
                  Text(us.firmwareOk, style: k.text(k.t.caption, k.c.textSecondary)),
                if (tech && b.cpuPct != null) ...[
                  SizedBox(width: k.s.s),
                  Text(us.cpu(b.cpuPct!), style: k.text(k.t.caption, k.c.textSecondary)),
                ],
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

class _BroadcastRow extends StatelessWidget {
  const _BroadcastRow({required this.b, required this.h, required this.tech, required this.stale, this.phones});

  final HubBroadcast b;
  final HubStatus h;
  final bool tech;
  final bool stale;
  final int? phones;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final us = s.us;
    final kt = s.kt;
    final k = Skin.of(context);
    final tx = h.transmitters.where((t) => t.board == b.board).firstOrNull;
    final noLink = b.enabled && (b.air == 'no_link' || (tx != null && !tx.linkUp));
    final finding = b.enabled ? b.openFinding : null;
    final (String word, Tone tone) = stale
        ? (kt.air(b), Tone.neutral)
        : !b.enabled
            ? (kt.air(b), Tone.neutral)
            : noLink
                ? (us.noLink, Tone.danger)
                : b.meter.clipping
                    ? (us.clip, Tone.danger)
                    : finding != null
                        ? (kt.routeQ, Tone.warning)
                        : (b.air == 'on_air' ? (us.auracastState(AuracastState.onAir), Tone.success) : (kt.air(b), Tone.warning));
    final code = '${b.board}${b.slot + 1}';
    // 0.47.0 (item 16): the language in the operator's language; what the audience sees in the tooltip and details
    final label = us.versionShort(b.lang, versionKindOf(b.name, b.programInfo), kt.broadcastName(b));
    return Tooltip(
      message: '${us.heardAs(kt.broadcastName(b), b.programInfo)}\n${us.broadcastTip(b)}',
      waitDuration: const Duration(milliseconds: 600),
      child: InkWell(
        key: Key('auracast-bc-${b.index}'),
        onTap: () => _broadcastDetails(context, b, h, stale),
        child: Semantics(
          button: true,
          label: '${tech ? '$code ' : ''}$label: $word',
          excludeSemantics: true,
          child: SizedBox(
            height: auracastRowH,
            child: Opacity(
              opacity: b.enabled ? 1 : 0.6,
              child: Row(children: [
                SizedBox(width: k.s.l),
                Icon(Icons.headphones_rounded, size: 13, color: k.c.textSecondary),
                if (tech) SizedBox(width: 26, child: Text(code, style: k.text(k.t.label, k.c.textSecondary))),
                SizedBox(width: k.s.xs),
                Expanded(flex: 4, child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: k.text(k.t.bodySmall, k.c.textPrimary))),
                SizedBox(width: k.s.xs),
                Expanded(
                  flex: 4,
                  child: stale || !b.enabled
                      ? const SizedBox.shrink()
                      : SizedBox(height: 8, child: CustomPaint(painter: SegmentPainter(b.meter, k))),
                ),
                if (tech) ...[
                  SizedBox(width: k.s.s),
                  Text([
                    b.route.usbLabel,
                    if (phones != null) us.copies(phones!),
                    if (b.preset.isNotEmpty) us.presetName(b.preset),
                  ].where((x) => x.isNotEmpty).join(' · '), style: k.text(k.t.caption, k.c.textSecondary)),
                ],
                SizedBox(width: k.s.s),
                StatusChip(word, key: Key('auracast-bc-state-${b.index}'), tone: tone, symbol: true),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _boardDetails(BuildContext context, BoardLine b, HubStatus h, bool stale) async {
  final scope = AppScope.of(context);
  final us = scope.strings.us;
  final i = h.transmitters.indexOf(b.tx!);
  final rates = scope.kit.derived.txRates;
  await showDialog<void>(
    context: context,
    builder: (ctx) => KeyedDialog(
      title: '${us.boardDetails}: ${us.board(b.board)}',
      body: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: TransmitterCard(t: b.tx!, rate: i >= 0 && i < rates.length ? rates[i] : (slips: null, inserts: null), stale: stale),
        ),
      ),
      onYes: () => Navigator.of(ctx).pop(),
      onNo: () => Navigator.of(ctx).pop(),
      // 0.49.0 (item 31, fix 2): the shared footer; Close is a text button as in every window.
      footer: DialogFooter(
          padding: DialogFooter.inside,
          cancel: DialogFooter.cancelButton(ctx, us.close, () => Navigator.of(ctx).pop(), key: const Key('auracast-close'))),
    ),
  );
}

Future<void> _broadcastDetails(BuildContext context, HubBroadcast b, HubStatus h, bool stale) async {
  final us = AppScope.of(context).strings.us;
  await showDialog<void>(
    context: context,
    builder: (ctx) => KeyedDialog(
      title: '${us.broadcastDetails}: ${AppScope.of(context).strings.kt.broadcastName(b)}',
      body: SizedBox(width: 420, child: KitZone(child: broadcastTileFor(ctx, h, b, stale: stale))),
      onYes: () => Navigator.of(ctx).pop(),
      onNo: () => Navigator.of(ctx).pop(),
      // 0.49.0 (item 31, fix 2): the shared footer; Close is a text button as in every window.
      footer: DialogFooter(
          padding: DialogFooter.inside,
          cancel: DialogFooter.cancelButton(ctx, us.close, () => Navigator.of(ctx).pop(), key: const Key('auracast-close'))),
    ),
  );
}

/// The Technician's All details: the Broadcasts panel as it was (the hub's plan, the encoder card, the load, the
/// planned names, every broadcast's tile and the phone-only streams).
Future<void> showAuracastDetails(BuildContext context) async {
  final us = AppScope.of(context).strings.us;
  await showDialog<void>(
    context: context,
    builder: (ctx) => KeyedDialog(
      title: us.broadcastDetails,
      body: const SizedBox(width: 1100, height: 680, child: BroadcastsPanel()),
      onYes: () => Navigator.of(ctx).pop(),
      onNo: () => Navigator.of(ctx).pop(),
      // 0.49.0 (item 31, fix 2): the shared footer; Close is a text button as in every window.
      footer: DialogFooter(
          padding: DialogFooter.inside,
          cancel: DialogFooter.cancelButton(ctx, us.close, () => Navigator.of(ctx).pop(), key: const Key('auracast-close'))),
    ),
  );
}
