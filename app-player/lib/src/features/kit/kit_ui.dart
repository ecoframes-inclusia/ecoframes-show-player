// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// What the kit panels of P9 share (the design notes of the player "The kit inside the player"): the zone their
/// controls live in (Tab reaches them; Space, Enter, Up and Down work them; Esc leaves; BLACKOUT
/// always works), the frame that says KIT OFFLINE and keeps the last status greyed, the buttons, the
/// level meter with its peak hold, the chips, the rows of values, the line for the panel's last
/// result, a request waiting for a tap on the hub, and a profile push.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/kit_strings.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';
import 'kit_controller.dart';
import 'usb_meters.dart' show SegmentPainter;

/// Where a kit panel's controls live: one focus group (Tab goes through it in reading order), and Esc
/// hands the keys back to the operator screen. app.dart's key map gives way here only to Space,
/// Enter, Up, Down and Esc, and only while a control in it has the focus (a click never leaves it
/// there: the buttons do not take it).
class KitZone extends StatelessWidget {
  const KitZone({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => FocusTraversalGroup(
        policy: ReadingOrderTraversalPolicy(),
        child: Focus(
          skipTraversal: true,
          canRequestFocus: false,
          onKeyEvent: (node, e) {
            if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.escape) {
              final f = FocusManager.instance.primaryFocus;
              if (f != null && f != node) {
                f.unfocus();
                return KeyEventResult.handled;
              }
            }
            return KeyEventResult.ignored;
          },
          child: child,
        ),
      );
}

/// The frame of a kit panel: no kit, no status yet, KIT OFFLINE (the last status greyed), the card
/// that cannot be written; then [builder] with the hub's status. [id] names the panel for its last
/// result (kit_controller.dart `noticeFrom`).
class KitPanelFrame extends StatelessWidget {
  const KitPanelFrame({super.key, required this.id, required this.builder, this.scroll = true});

  final String id;
  final Widget Function(BuildContext context, HubStatus h, KitView v, bool stale) builder;

  /// The body scrolls (a list panel scrolls itself: false).
  final bool scroll;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final kt = s.kt;
    final k = Skin.of(context);
    final c = k.c;
    return ListenableBuilder(
      listenable: scope.kit,
      builder: (context, _) {
        final v = scope.kit.view;
        final pad = EdgeInsets.fromLTRB(k.s.l, k.s.s, k.s.l, k.s.m);
        if (!v.configured) return Padding(padding: pad, child: Text(s.kitNone, style: k.text(k.t.body, c.textSecondary)));
        final h = v.hub;
        if (h == null) {
          return Padding(
            padding: pad,
            child: Text(v.online ? kt.waitingFirstStatus : s.kitOfflineSince(_hms(v.offlineSince), v.error ?? ''),
                style: k.text(k.t.body, v.online ? c.textSecondary : c.warning)),
          );
        }
        final stale = !v.online;
        final body = DefaultTextStyle.merge(
          style: k.text(k.t.body, stale ? c.textSecondary : c.textPrimary),
          child: builder(context, h, v, stale),
        );
        return KitZone(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (stale)
              Padding(
                padding: EdgeInsets.fromLTRB(k.s.l, k.s.s, k.s.l, 0),
                child: Semantics(
                  liveRegion: true,
                  child: Text(kt.offlineLast(_hms(v.offlineSince), s.kitReason(v.error ?? '')),
                      key: Key('$id-offline'), style: k.text(k.t.bodySmall, c.warning)),
                ),
              ),
            if (h.microsdReadOnly)
              Padding(
                padding: EdgeInsets.fromLTRB(k.s.l, k.s.s, k.s.l, 0),
                child: Semantics(
                    liveRegion: true, child: Text(kt.cardReadOnly, key: Key('$id-sd'), style: k.text(k.t.bodySmall, c.danger))),
              ),
            Expanded(
              child: scroll ? SingleChildScrollView(padding: pad, child: body) : Padding(padding: pad, child: body),
            ),
            KitNoticeLine(from: id),
          ]),
        );
      },
    );
  }
}

String _hms(DateTime? t) => t == null
    ? '-'
    : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

/// The last result of a request sent from panel [from] (the hub's words where it gave some).
class KitNoticeLine extends StatelessWidget {
  const KitNoticeLine({super.key, required this.from});

  final String from;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final kit = scope.kit;
    final k = Skin.of(context);
    final n = kit.notice;
    if (n == null || kit.noticeFrom != from) return const SizedBox.shrink();
    return Container(
      padding: EdgeInsets.fromLTRB(k.s.l, k.s.s, k.s.l, k.s.s),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: k.c.border))),
      child: Semantics(
        liveRegion: true,
        child: Text(scope.strings.msg(n),
            key: Key('$from-notice'), style: k.text(k.t.bodySmall, kit.noticeOk ? k.c.textPrimary : k.c.warning)),
      ),
    );
  }
}

/// A button of a kit panel: the family's small button, focusable (Tab), greyed while the kit is
/// offline, a request is on its way, or [allowed] is false (show mode locks it: the hub decides,
/// the grey only shows it).
class KitButton extends StatelessWidget {
  const KitButton(this.label,
      {super.key, required this.onPressed, this.allowed = true, this.selected, this.kind, this.semanticLabel, this.icon});

  final String label;
  final VoidCallback onPressed;
  final bool allowed;

  /// A toggle's state (null: not a toggle).
  final bool? selected;
  final ButtonKind? kind;
  final String? semanticLabel;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final kit = AppScope.of(context).kit;
    final on = kit.commands != null && kit.view.online && !kit.busy && allowed;
    return SkinButton(
      label: label,
      onPressed: on ? onPressed : null,
      kind: kind ?? (selected == null ? ButtonKind.secondary : ButtonKind.toggle),
      selected: selected ?? false,
      focusable: true,
      icon: icon,
      semanticLabel: semanticLabel,
    );
  }
}

/// A broadcast's or a USB channel's level: the Meters panel's segmented bar (-60..0 dBFS), with the
/// peak hold kept by the panel (op-app's: 1.5 s, then 20 dB/s down).
class LevelBar extends StatelessWidget {
  const LevelBar({super.key, required this.meter, required this.hold, required this.label, this.height = 12});

  final MeterView meter;
  final double? hold;
  final String label;
  final double height;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final m = MeterView(
      ch: meter.ch,
      rmsDbfs: meter.rmsDbfs,
      peakDbfs: meter.peakDbfs,
      holdDbfs: hold ?? meter.holdDbfs,
      clips: meter.clips,
      clipping: meter.clipping,
      silent: meter.silent,
    );
    return Semantics(
      label: label,
      child: SizedBox(height: height, child: CustomPaint(painter: SegmentPainter(m, k))),
    );
  }
}

/// CLIP, SILENT and ROUTE? as chips (the words carry the meaning, the colour helps).
class LevelChips extends StatelessWidget {
  const LevelChips({super.key, required this.meter, this.route, this.onRoute, this.keyPrefix = ''});

  final MeterView meter;

  /// A routing-check finding: ROUTE? (a button to the Routing panel when [onRoute] is given).
  final HubFinding? route;
  final VoidCallback? onRoute;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final kt = AppScope.of(context).strings.kt;
    final k = Skin.of(context);
    return Wrap(spacing: k.s.xs, runSpacing: k.s.xxs, children: [
      if (meter.clipping) StatusChip(kt.clip, key: Key('$keyPrefix-clip'), tone: Tone.danger, tooltip: AppScope.of(context).strings.us.clipTip),
      if (meter.silent) StatusChip(kt.silentChip, key: Key('$keyPrefix-silent'), tone: Tone.warning, tooltip: AppScope.of(context).strings.us.silentTip),
      if (route != null)
        Tooltip(
          message: kt.findingText(route!, ''),
          child: onRoute == null
              ? StatusChip(kt.routeQ, key: Key('$keyPrefix-route'), tone: Tone.warning)
              : SkinButton(
                  key: Key('$keyPrefix-route'),
                  label: kt.routeQ,
                  focusable: true,
                  onPressed: onRoute,
                  semanticLabel: kt.routeQSemantics,
                ),
        ),
    ]);
  }
}

/// A label and its value, in two columns (the Transmitters' and the settings' rows).
class KvRow extends StatelessWidget {
  const KvRow(this.label, this.value, {super.key, this.warn = false, this.labelWidth = 150, this.note, this.mono = false});

  final String label;
  final String value;
  final bool warn;
  final double labelWidth;
  final String? note;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final c = k.c;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: k.s.xxs),
      child: MergeSemantics(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: labelWidth, child: Text(label, style: k.text(k.t.label, c.textSecondary))),
          SizedBox(width: k.s.m),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(value,
                  style: warn
                      ? k.text(k.t.bodySmall, c.warning)
                      : (mono ? k.text(k.t.bodySmall, DefaultTextStyle.of(context).style.color ?? c.textPrimary).copyWith(fontFeatures: const [FontFeature.tabularFigures()]) : null)),
              if (note != null && note!.isNotEmpty) Text(note!, style: k.text(k.t.caption, warn ? c.warning : c.textSecondary)),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// A request waiting for a tap on the hub's touchscreen (`status.pending`): who asked, the seconds
/// left; with api_sim the touchscreen's two buttons (op-app's simulation bar).
class PendingLine extends StatelessWidget {
  const PendingLine({super.key, required this.v});

  final KitView v;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final p = v.pending;
    if (p == null) return const SizedBox.shrink();
    final reads = scope.kit.reads;
    return Padding(
      padding: EdgeInsets.only(top: k.s.xs),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(liveRegion: true, child: Text(s.kitPending(p), key: const Key('tools-pending'), style: k.text(k.t.bodySmall, k.c.warning))),
        if (v.simulated && reads != null && v.online)
          Padding(
            padding: EdgeInsets.only(top: k.s.xs),
            child: Wrap(spacing: k.s.s, children: [
              SkinButton(
                  key: const Key('sim-tap-confirm'),
                  label: s.kt.simConfirm,
                  focusable: true,
                  onPressed: () => reads.simHubConfirm(p.id, confirm: true)),
              SkinButton(
                  key: const Key('sim-tap-decline'),
                  label: s.kt.simDecline,
                  focusable: true,
                  onPressed: () => reads.simHubConfirm(p.id, confirm: false)),
            ]),
          ),
      ]),
    );
  }
}

/// A push of the profile to the S31s (`status.apply`): each board's step; shown while it runs and
/// for 8 s after (op-app's apply bar).
class ApplyLine extends StatelessWidget {
  const ApplyLine({super.key, required this.h});

  final HubStatus h;

  @override
  Widget build(BuildContext context) {
    final kt = AppScope.of(context).strings.kt;
    final k = Skin.of(context);
    final a = h.apply;
    if (a == null || !a.shownAt(h.uptimeMs)) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(top: k.s.xs),
      child: Semantics(
        liveRegion: true,
        child: Text(kt.applyLine(a),
            key: const Key('apply-line'),
            style: k.text(k.t.bodySmall, a.boards.any((b) => b.state == 'rejected') ? k.c.warning : k.c.textSecondary)),
      ),
    );
  }
}

/// The words of the kit panels in the operator's language.
extension KitWords on BuildContext {
  KitText get kt => AppScope.of(this).strings.kt;
}

/// The kit controller of the screen (a shortcut for the panels).
KitController kitOf(BuildContext context) => AppScope.of(context).kit;
