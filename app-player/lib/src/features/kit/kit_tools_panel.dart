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

/// The Kit tools panel (P9; op-app's Tools tab): the routing test, local listening (off, a USB
/// channel, or a broadcast as it is sent where the hub can), the speaker's volume (also in show
/// mode), the laptop's USB card and its port, the screening profile (its name, delay and
/// presentation time) with Reload, show mode on and off (leaving it waits for a tap on the hub), a
/// profile push's progress; below them the kit's settings from control.ini, read-only. The hub
/// applies its guards; show mode greys what it refuses.
class KitToolsPanel extends StatelessWidget {
  const KitToolsPanel({super.key});

  static const id = 'kit_tools';

  @override
  Widget build(BuildContext context) => KitPanelFrame(
        id: id,
        builder: (context, h, v, stale) {
          final s = AppScope.of(context).strings;
          final kt = s.kt;
          final k = Skin.of(context);
          final c = k.c;
          final locked = h.showMode;
          final f = h.features;
          final m = h.monitor;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (locked) Text(kt.toolsLocked, key: const Key('tools-locked'), style: k.text(k.t.bodySmall, c.warning)),
            _Row(
              label: kt.routingTestLabel,
              child: KitButton(h.routingTest ? kt.routingTestOn : kt.routingTestOff,
                  key: const Key('tools-rtest'),
                  selected: h.routingTest,
                  allowed: !(locked && !h.routingTest),
                  onPressed: () => runKitRequest(
                      context, KitRequest(h.routingTest ? KitCommand.routingTestOff : KitCommand.routingTestOn),
                      from: id)),
            ),
            _Row(
              label: kt.localListening,
              child: !f.monitorOut
                  ? Text(kt.noSpeaker, style: k.text(k.t.bodySmall, c.textSecondary))
                  : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      _MonitorPick(h: h, locked: locked),
                      if (!m.ready) Text(kt.speakerNotReady, style: k.text(k.t.caption, c.textSecondary)),
                      if (m.ready && m.noSource && !m.off) Text(kt.nothingPlays, style: k.text(k.t.caption, c.textSecondary)),
                    ]),
            ),
            if (f.monitorOut && m.volume != null)
              _Row(
                label: kt.speakerVolume,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  KitButton('-',
                      key: const Key('tools-vol-down'),
                      semanticLabel: kt.volumeDown,
                      allowed: m.volume! > 0,
                      onPressed: () => runKitRequest(context, KitRequest.volume((m.volume! - 5).clamp(0, 100)), from: id)),
                  SizedBox(
                    width: 48,
                    child: Text('${m.volume}', key: const Key('tools-volume'), textAlign: TextAlign.center, style: k.text(k.t.body, c.textPrimary)),
                  ),
                  KitButton('+',
                      key: const Key('tools-vol-up'),
                      semanticLabel: kt.volumeUp,
                      allowed: m.volume! < 100,
                      onPressed: () => runKitRequest(context, KitRequest.volume((m.volume! + 5).clamp(0, 100)), from: id)),
                ]),
              ),
            _Row(
              label: kt.laptopUsb,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(kt.usbCardText(h.usb), key: const Key('tools-usb')),
                if (h.usb.waitingForLaptop) Text(kt.usbWaitingHint, style: k.text(k.t.caption, c.textSecondary)),
              ]),
            ),
            _Row(
              label: kt.screeningProfile,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(kt.profileLine(h.profile), key: const Key('tools-profile')),
                if (kt.tNote(h.profile).isNotEmpty) Text(kt.tNote(h.profile), style: k.text(k.t.caption, c.textSecondary)),
                SizedBox(height: k.s.xs),
                KitButton(kt.reload, key: const Key('tools-reload'), allowed: !locked, onPressed: () async {
                  final r = await runKitRequest(context, const KitRequest(KitCommand.reloadProfile), from: id);
                  if (r?.code == 'NOT_FOUND' && context.mounted) {
                    kitOf(context).note(Msg('text', '${s.msg(r!.msg)} ${kt.reloadNotFound(f.profiles)}'), ok: false, from: id);
                  }
                }),
              ]),
            ),
            _Row(
              label: kt.showModeRow,
              child: Wrap(spacing: k.s.s, runSpacing: k.s.xs, children: [
                KitButton(kt.enterShow,
                    key: const Key('tools-show-on'),
                    kind: ButtonKind.toggle,
                    selected: locked,
                    allowed: !locked,
                    onPressed: () => runKitRequest(context, const KitRequest(KitCommand.showModeOn),
                        from: id, before: (title: kt.enterShowTitle, body: kt.enterShowBody, yes: kt.enterShow))),
                KitButton(kt.leaveShow,
                    key: const Key('tools-show-off'),
                    allowed: locked && v.pending == null,
                    onPressed: () => runKitRequest(context, const KitRequest(KitCommand.showModeOff), from: id)),
              ]),
            ),
            PendingLine(v: v),
            ApplyLine(h: h),
            if (h.settings.isNotEmpty) ...[
              SizedBox(height: k.s.l),
              _Settings(h: h),
            ],
          ]);
        },
      );
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: k.s.xs),
      child: LayoutBuilder(builder: (context, box) {
        final narrow = box.maxWidth < 420;
        final l = Text(label, style: k.text(k.t.label, k.c.textSecondary));
        return narrow
            ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [l, SizedBox(height: k.s.xxs), child])
            : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 200, child: Padding(padding: EdgeInsets.only(top: k.s.xs), child: l)),
                SizedBox(width: k.s.m),
                Expanded(child: Align(alignment: Alignment.centerLeft, child: child)),
              ]);
      }),
    );
  }
}

/// Local listening: off, what a broadcast carries (when the hub has it), or a raw USB channel; in
/// show mode only Off (the hub refuses the rest).
class _MonitorPick extends StatelessWidget {
  const _MonitorPick({required this.h, required this.locked});

  final HubStatus h;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final kt = context.kt;
    final k = Skin.of(context);
    final kit = kitOf(context);
    final m = h.monitor;
    final current = m.broadcast > 0 ? 'b${m.broadcast}' : (m.channel >= 0 ? 'c${m.channel}' : 'off');
    final options = <(String, String)>[
      ('off', kt.listenOff),
      if (h.features.monitorBroadcast)
        for (final b in h.broadcasts)
          if (b.enabled) ('b${b.index}', kt.listenBroadcast(b)),
      for (var c = 0; c < h.usb.channels; c++) ('c$c', kt.listenChannel(c, h.playersOf(c).map(kt.broadcastName).toList())),
    ];
    final label = options.firstWhere((o) => o.$1 == current, orElse: () => (current, current)).$2;
    final enabled = kit.commands != null && kit.view.online && !kit.busy && !(locked && current == 'off');
    void pick(String v) {
      final KitRequest r;
      if (v == 'off') {
        r = KitRequest.monitor(channel: -1);
      } else if (v.startsWith('b')) {
        final n = int.parse(v.substring(1));
        r = KitRequest.monitor(broadcast: n, target: kt.broadcastName(h.broadcasts.firstWhere((b) => b.index == n)));
      } else {
        r = KitRequest.monitor(channel: int.parse(v.substring(1)));
      }
      runKitRequest(context, r, from: KitToolsPanel.id);
    }

    return Semantics(
      label: kt.localListening,
      value: label,
      button: true,
      child: PopupMenuButton<String>(
        key: const Key('tools-monitor'),
        enabled: enabled,
        tooltip: kt.localListening,
        initialValue: current,
        popUpAnimationStyle: AnimationStyle.noAnimation,
        onSelected: pick,
        itemBuilder: (_) => [
          for (final (v, t) in options) PopupMenuItem(value: v, enabled: !locked || v == 'off', child: Text(t)),
        ],
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: k.s.m, vertical: k.s.xs),
          decoration: BoxDecoration(
              border: Border.all(color: enabled ? k.c.accentBorder : k.c.border), borderRadius: BorderRadius.circular(k.r.m)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: k.text(k.t.bodySmall, enabled ? k.c.textPrimary : k.c.textDisabled))),
            Icon(Icons.arrow_drop_down, size: 18, color: enabled ? k.c.textSecondary : k.c.textDisabled),
          ]),
        ),
      ),
    );
  }
}

/// The kit's settings of control.ini as the hub read them at start, read-only (op-app's KitSettings).
class _Settings extends StatelessWidget {
  const _Settings({required this.h});

  final HubStatus h;

  @override
  Widget build(BuildContext context) {
    final kt = context.kt;
    final k = Skin.of(context);
    return Column(key: const Key('kit-settings'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionLabel(kt.settingsHeading),
      Text(kt.settingsIntro, style: k.text(k.t.caption, k.c.textSecondary)),
      SizedBox(height: k.s.xs),
      for (final r in h.settings)
        if (r.refused) Text(kt.settingRefused(r), style: k.text(k.t.bodySmall, k.c.warning)),
      for (final r in h.settings)
        KvRow(kt.settingLabel(r.key), kt.settingValue(r),
            note: [kt.settingNote(r), if (r.notSentNow != null) kt.settingNow(r.notSentNow!)].where((x) => x.isNotEmpty).join('; '),
            warn: r.refused,
            labelWidth: 190),
    ]);
  }
}

/// The Kit tools panel's header: the routing test or the speaker when they run.
class KitToolsTrailing extends StatelessWidget {
  const KitToolsTrailing({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: scope.kit,
      builder: (context, _) {
        final v = scope.kit.view;
        final h = v.hub;
        if (!v.configured || h == null || !v.online) return const SizedBox.shrink();
        final kt = scope.strings.kt;
        if (v.pending != null) return StatusChip(kt.pendingChip, tone: Tone.accent);
        if (h.routingTest) return StatusChip(kt.routingTestChip, tone: Tone.warning);
        if (!h.monitor.off) return StatusChip(kt.speakerChip, tone: Tone.neutral);
        return const SizedBox.shrink();
      },
    );
  }
}
