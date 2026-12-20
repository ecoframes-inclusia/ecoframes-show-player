// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The audio lead (ADR-0015 point 4, the design notes of the player "The sync lead").
///
/// `lead = clamp(T - projector lag, 0, 2000)` ms, applied as mpv `audio-delay = -lead / 1000`,
/// exactly as show.ps1's `-AudioLeadMs`. T is the hub's presentation time when it reports one above
/// 0, else the show file's value.
library;

import '../show/show.dart';

const maxLeadMs = 2000;

class LeadInfo {
  const LeadInfo({required this.leadMs, required this.tMs, required this.tFromHub, required this.lagMs, this.clamped = false, this.direct = false});

  final int leadMs;
  final int tMs;

  /// T came from the hub's live profile (else from the show file).
  final bool tFromHub;
  final int lagMs;

  /// T - lag was outside 0..2000 and was limited.
  final bool clamped;

  /// 0.43.0: the hall output (no Inclusia): no lead.
  final bool direct;

  /// mpv's `audio-delay` in seconds: minus the lead.
  double get audioDelay => -leadMs / 1000.0;

  @override
  bool operator ==(Object other) =>
      other is LeadInfo && other.leadMs == leadMs && other.tMs == tMs && other.tFromHub == tFromHub && other.lagMs == lagMs && other.direct == direct;

  @override
  int get hashCode => Object.hash(leadMs, tMs, tFromHub, lagMs, direct);

  @override
  String toString() => direct ? 'lead 0 ms (the hall output: no Inclusia)' : 'lead $leadMs ms = T $tMs (${tFromHub ? 'hub' : 'show file'}) - projector $lagMs'
      '${clamped ? ' (limited to 0..$maxLeadMs)' : ''}';
}

/// The lead for [sync], with [hubPresentationMs] (the hub's `profile.presentation_ms`; null or 0 =
/// the hub reports none).
///
/// 0.43.0 (P12l), [direct]: the sound goes straight to a hall device (no Inclusia, nothing to wait for): no lead.
LeadInfo computeLead(SyncConfig sync, {int? hubPresentationMs, bool direct = false}) {
  if (direct) return LeadInfo(leadMs: 0, tMs: 0, tFromHub: false, lagMs: sync.projectorLagMs, direct: true);
  final fromHub = hubPresentationMs != null && hubPresentationMs > 0;
  final t = fromHub ? hubPresentationMs : sync.presentationMs;
  final raw = t - sync.projectorLagMs;
  final lead = raw.clamp(0, maxLeadMs);
  return LeadInfo(leadMs: lead, tMs: t, tFromHub: fromHub, lagMs: sync.projectorLagMs, clamped: lead != raw);
}
