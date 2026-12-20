// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';

/// The USB input meters (P3; in the Kit panel since 0.15.0), one row per channel: the languages routed to
/// it, a segmented bar (-60..0 dBFS in 2 dB segments: green to -18, yellow to -6, red above; the
/// RMS lit, the peak lit dimmer, the hold as one bright segment), the RMS value, and the clip light.
/// The meters come from the kit (`usb.inputs[]`): mpv's sound is never filtered to measure it. The
/// clip light stays on as long as the hub holds it (2 s); nothing blinks.
class UsbMeters extends StatelessWidget {
  const UsbMeters({super.key, required this.view});

  final KitView view;

  static const floorDb = -60.0;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final k = Skin.of(context);
    final c = k.c;
    final v = view;
    return Column(key: const Key('meters'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (v.feed != KitFeed.polling)
        Text(s.meterFeed(v), key: const Key('meter-feed'), style: k.text(k.t.caption, c.textSecondary)),
      // Polled: why, in full (the event stream was refused or broke).
      if (v.feed == KitFeed.polling) Text(s.meterFeed(v), key: const Key('meter-feed'), style: k.text(k.t.caption, c.warning)),
      SizedBox(height: k.s.xs),
      if (v.inputs.isEmpty)
        Text(!v.configured ? s.metersNoKit : (v.online ? s.noMeters : s.metersOffline), style: k.text(k.t.bodySmall, c.textSecondary)),
      for (final m in v.inputs) _MeterRow(meter: m, langs: _langs(v, m.ch)),
      if (v.inputs.isNotEmpty) const _Scale(),
    ]);
  }

  /// The languages of the enabled broadcasts that play USB channel [ch] (alone or in a pair).
  static String _langs(KitView k, int ch) => {
        for (final b in k.broadcasts)
          if (b.enabled && (b.routeCh == ch || b.routeCh2 == ch)) b.lang.toUpperCase(),
      }.join(' ');
}

/// The left of the bars: channel number and languages; the right: the value and the clip light.
const _leftW = 18.0 + 52.0, _rightW = 44.0 + 6.0 + 38.0;

class _MeterRow extends StatelessWidget {
  const _MeterRow({required this.meter, required this.langs});

  final MeterView meter;
  final String langs;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final k = Skin.of(context);
    final c = k.c;
    final m = meter;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: k.s.xxs + 1),
      child: Row(children: [
        SizedBox(width: 18, child: Text('${m.ch + 1}', style: k.text(k.t.label, c.textSecondary))),
        SizedBox(width: 52, child: Text(langs, overflow: TextOverflow.ellipsis, style: k.text(k.t.caption, c.textSecondary))),
        Expanded(
          child: Semantics(
            label: s.meterSemantics(m.ch + 1, langs, m),
            child: SizedBox(height: 12, child: CustomPaint(key: Key('meter-${m.ch}'), painter: SegmentPainter(m, k))),
          ),
        ),
        SizedBox(
          width: 44,
          child: Text(
            m.silent || (m.rmsDbfs ?? -999) <= UsbMeters.floorDb ? s.silent : (m.rmsDbfs!.round()).toString(),
            textAlign: TextAlign.right,
            style: k.text(k.t.label, c.textSecondary),
          ),
        ),
        SizedBox(width: k.s.s),
        Container(
          key: Key('clip-${m.ch}'),
          width: 38,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(vertical: 1),
          decoration: BoxDecoration(
            color: m.clipping ? c.blackout : Colors.transparent,
            border: Border.all(color: m.clipping ? c.blackout : c.border),
            borderRadius: BorderRadius.circular(k.r.s),
          ),
          child: Text(s.clip, style: k.text(k.t.micro, m.clipping ? c.onBlackout : c.textSecondary)),
        ),
      ]),
    );
  }
}

/// The scale under the bars: -60, -18, -6, 0.
class _Scale extends StatelessWidget {
  const _Scale();

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final style = k.text(k.t.micro, k.c.textSecondary);
    return Padding(
      padding: EdgeInsets.only(top: k.s.xxs),
      child: Row(children: [
        const SizedBox(width: _leftW),
        Expanded(
          child: LayoutBuilder(builder: (context, box) {
            final w = box.maxWidth;
            double x(double db) => (db - UsbMeters.floorDb) / -UsbMeters.floorDb * w;
            return SizedBox(
              height: 14,
              child: Stack(clipBehavior: Clip.none, children: [
                for (final db in const [-60.0, -18.0, -6.0, 0.0])
                  Positioned(
                    left: (x(db) - (db == 0 ? 10 : (db == -60 ? 0 : 8))).clamp(0, w),
                    child: Text(db.round().toString(), style: style),
                  ),
              ]),
            );
          }),
        ),
        const SizedBox(width: _rightW),
      ]),
    );
  }
}

/// The segmented bar of a meter (also the level bars of the P9 kit panels): -60..0 dBFS in 2 dB
/// segments, the RMS lit, the peak dimmer, the hold one bright segment.
class SegmentPainter extends CustomPainter {
  SegmentPainter(this.m, this.k);

  final MeterView m;
  final Skin k;

  static const step = 2.0;
  static const count = 30; // -60..0 dBFS

  @override
  void paint(Canvas canvas, Size size) {
    final c = k.c;
    final w = size.width, h = size.height;
    const gap = 1.5;
    final seg = (w - gap * (count - 1)) / count;
    final rms = m.rmsDbfs ?? -999, peak = m.peakDbfs ?? -999, hold = m.holdDbfs ?? -999;
    // The segment that holds the peak (-120 = none).
    final holdIndex = hold <= UsbMeters.floorDb ? -1 : ((hold - UsbMeters.floorDb) / step).ceil().clamp(1, count) - 1;
    for (var i = 0; i < count; i++) {
      final top = UsbMeters.floorDb + (i + 1) * step; // the segment's upper edge
      final lit = top <= rms + step / 2 && rms > UsbMeters.floorDb;
      final peakLit = !lit && top <= peak + step / 2 && peak > UsbMeters.floorDb;
      final zone = top <= -18 ? c.meterLow : (top <= -6 ? c.meterMid : c.meterHigh);
      final Color color;
      if (i == holdIndex) {
        color = c.meterHold;
      } else if (lit) {
        color = zone;
      } else if (peakLit) {
        color = Color.lerp(c.meterTrack, zone, 0.45)!;
      } else {
        color = c.meterTrack;
      }
      canvas.drawRect(Rect.fromLTWH(i * (seg + gap), 0, seg, h), Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(SegmentPainter old) =>
      old.k != k || old.m.rmsDbfs != m.rmsDbfs || old.m.peakDbfs != m.peakDbfs || old.m.holdDbfs != m.holdDbfs;
}
