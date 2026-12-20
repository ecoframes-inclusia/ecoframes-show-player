// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The timed starts on the operator screen (the design notes of the player "Timed starts"): the next start
/// with its countdown, and the big banners (GO, a missed start, a start disarmed by a sleep).
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/strings.dart' show AppStrings;
import '../../theme/skin.dart';
import '../../ui/chips.dart';
import '../playlist/item_readiness.dart';

/// "0:14:32" before the time (whole seconds, rounded up, so it shows 0:00:00 at the time);
/// "+1:05" after it.
String formatCountdown(Duration d) {
  String two(int v) => v.toString().padLeft(2, '0');
  if (d > Duration.zero) {
    final s = (d.inMilliseconds + 999) ~/ 1000;
    return '${s ~/ 3600}:${two(s ~/ 60 % 60)}:${two(s % 60)}';
  }
  final s = (-d).inSeconds;
  return s < 3600 ? '+${s ~/ 60}:${two(s % 60)}' : '+${s ~/ 3600}:${two(s ~/ 60 % 60)}:${two(s % 60)}';
}

/// 0.49.0 (P15, item 18): THE WAITING SCREEN shows (Now playing and the Timecode panel): no film plays and a timed
/// start is ahead (or its film waits armed, paused, for its time).
bool waitingFor(PlayerState st, TimedStart? next) =>
    next != null &&
    const {StartStatus.waiting, StartStatus.armed, StartStatus.due, StartStatus.disarmed, StartStatus.failed}.contains(next.status) &&
    st.intermission == null &&
    (st.output != Output.film || (st.armedIndex == next.index && !st.started));

/// "22:00" (or "22:00:30" when the time has seconds).
String clockWords(AthensTime t) => t.second == 0 ? t.hm : t.hms;

/// The next timed start: title, planned time, how it starts, its state and the countdown. 0.49.0 (item 18): while
/// nothing plays it is the waiting screen ([_Waiting]).
class ScheduleCard extends StatelessWidget {
  const ScheduleCard({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final c = k.c;
    return ListenableBuilder(
      listenable: Listenable.merge([scope.schedule, scope.playback]),
      builder: (context, _) {
        final v = scope.schedule.view;
        final next = v.next;
        if (v.starts.isEmpty) return const SizedBox.shrink();
        final st = scope.playback.state;
        if (waitingFor(st, next)) return _Waiting(next: next!, view: v, state: st, compact: compact);
        return Container(
          key: const Key('schedule-card'),
          margin: EdgeInsets.fromLTRB(k.s.xl, k.s.l, k.s.xl, 0),
          padding: EdgeInsets.fromLTRB(k.s.l, k.s.m, k.s.l, k.s.m),
          decoration: BoxDecoration(
            color: c.panelRaised,
            border: Border.all(color: next?.status == StartStatus.armed ? c.accentBorder : c.border, width: 2),
            borderRadius: BorderRadius.circular(k.r.m),
          ),
          child: next == null
              ? Row(children: [
                  CapsText(s.timedStart),
                  SizedBox(width: k.s.xl),
                  Expanded(child: Text(s.noMoreStarts, style: k.text(k.t.body, c.textSecondary))),
                  Flexible(child: _ClockLine(clock: v.clock)),
                ])
              : Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        CapsText(s.timedStart),
                        SizedBox(width: k.s.l),
                        StatusChip(s.startStatus(next.status), textKey: const Key('start-status'), tone: startTone(next.status), tooltip: s.us.startStatusTip),
                        SizedBox(width: k.s.l),
                        Expanded(
                          child: Text(s.startMode(next.mode),
                              overflow: TextOverflow.ellipsis, style: k.text(k.t.label, c.textSecondary)),
                        ),
                      ]),
                      SizedBox(height: k.s.xs),
                      Text('${next.title}  ·  ${s.plannedTime(next.plannedLocal)}',
                          overflow: TextOverflow.ellipsis, style: k.text(k.t.title, c.textPrimary)),
                      if (!compact) ...[
                        SizedBox(height: k.s.xxs),
                        Text(s.startDetail(next, st, v.armMin),
                            key: const Key('start-detail'),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: k.text(k.t.bodySmall, _bad(next.status) ? c.warning : c.textSecondary)),
                      ],
                      if (next.timeWhy != null && !compact) Text(s.timeNote(next), style: k.text(k.t.label, c.warning)),
                      if (!v.dayFromFile && v.day != null && !compact)
                        Text(s.dayNote(next.plannedLocal), style: k.text(k.t.label, c.textSecondary)),
                      _ClockLine(clock: v.clock),
                    ]),
                  ),
                  SizedBox(width: k.s.l),
                  Text(
                    formatCountdown(next.remaining),
                    key: const Key('countdown'),
                    style: k.text(compact ? k.t.clock : k.t.countdown, next.remaining.isNegative ? c.warning : c.textPrimary),
                  ),
                ]),
        );
      },
    );
  }

  static bool _bad(StartStatus s) =>
      const {StartStatus.blocked, StartStatus.failed, StartStatus.disarmed, StartStatus.missed}.contains(s);
}

/// 0.49.0 (P15, item 18, as drawn): the waiting screen: NEXT, the title, a big countdown, how it starts (by itself at
/// 22:00), what happens at the arm time in plain words, the readiness chip; the Technician level adds the lead (ms,
/// T, projector) and the clock offset (NTP). The clock line shows at the Operator level only when it warns.
class _Waiting extends StatelessWidget {
  const _Waiting({required this.next, required this.view, required this.state, required this.compact});

  final TimedStart next;
  final ScheduleView view;
  final PlayerState state;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final dy = s.dy;
    final k = Skin.of(context);
    final c = k.c;
    final st = state;
    final tech = scope.workspace.state.userLevel.tech;
    final at = clockWords(next.plannedLocal);
    final holding = st.show.holdingPicture != null || st.show.slideOn;
    final detail = switch (next.status) {
      StartStatus.waiting => dy.armLine(AthensTime(next.planned.subtract(Duration(minutes: view.armMin))).hm, holding: holding),
      StartStatus.armed => dy.armedLine(holding: st.armedOnHolding),
      StartStatus.due => next.why == null ? dy.dueLine : s.msg(next.why!),
      _ => s.startDetail(next, st, view.armMin),
    };
    final items = st.show.items;
    final ready = next.index < items.length ? itemReadiness(scope, items[next.index]) : null;
    final countdown = formatCountdown(next.remaining);
    final how = dy.waitStarts(next.mode, at);
    final clockWarn = view.clock != null && view.clock!.warn;
    return Semantics(
      container: true,
      label: dy.waitSemantics(next.title, countdown, how),
      child: Container(
        key: const Key('schedule-card'),
        margin: EdgeInsets.fromLTRB(k.s.xl, k.s.l, k.s.xl, 0),
        padding: EdgeInsets.fromLTRB(k.s.xl, k.s.l, k.s.xl, k.s.l),
        decoration: BoxDecoration(
          color: c.panelRaised,
          border: Border.all(color: next.status == StartStatus.armed ? c.accentBorder : c.border, width: 2),
          borderRadius: BorderRadius.circular(k.r.l),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            CapsText(dy.next, textKey: const Key('waiting-next')),
            SizedBox(width: k.s.l),
            StatusChip(s.startStatus(next.status), textKey: const Key('start-status'), tone: startTone(next.status), tooltip: s.us.startStatusTip),
            const Spacer(),
            if (ready != null) Flexible(child: ReadinessChip(ready: ready, textKey: const Key('waiting-ready'))),
          ]),
          SizedBox(height: k.s.s),
          Text(next.title,
              key: const Key('waiting-title'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: k.text(compact ? k.t.title : k.t.display, c.textPrimary)),
          SizedBox(height: k.s.s),
          Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Text(countdown,
                key: const Key('countdown'),
                style: k.text(compact ? k.t.clock : k.t.countdown, next.remaining.isNegative ? c.warning : c.textPrimary)),
            SizedBox(width: k.s.xl),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(how, key: const Key('waiting-how'), style: k.text(compact ? k.t.body : k.t.bodyLarge, c.textPrimary)),
                SizedBox(height: k.s.xxs),
                Text(detail,
                    key: const Key('start-detail'),
                    maxLines: compact ? 2 : 3,
                    overflow: TextOverflow.ellipsis,
                    style: k.text(k.t.bodySmall, ScheduleCard._bad(next.status) ? c.warning : c.textSecondary)),
                if (next.timeWhy != null && !compact) Text(s.timeNote(next), style: k.text(k.t.label, c.warning)),
                if (!view.dayFromFile && view.day != null && !compact)
                  Text(s.dayNote(next.plannedLocal), style: k.text(k.t.label, c.textSecondary)),
              ]),
            ),
          ]),
          if (tech) ...[
            SizedBox(height: k.s.s),
            Text(s.leadLine(st.appliedLead ?? st.lead), key: const Key('waiting-lead'), style: k.text(k.t.caption, c.textSecondary)),
          ],
          if (tech || clockWarn) _ClockLine(clock: view.clock),
        ]),
      ),
    );
  }
}

/// A timed start's state as a chip colour: armed in the accent, due and waiting neutral, started
/// green, the rest (missed, failed, blocked, disarmed) amber.
Tone startTone(StartStatus s) => switch (s) {
      StartStatus.armed => Tone.accent,
      StartStatus.due || StartStatus.waiting => Tone.neutral,
      StartStatus.started => Tone.success,
      _ => Tone.warning,
    };

class _ClockLine extends StatelessWidget {
  const _ClockLine({required this.clock});

  final ClockStatus? clock;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final k = Skin.of(context);
    final c = clock;
    return Text(
      s.clockLine(c),
      key: const Key('clock-check'),
      style: k.text(k.t.caption, c != null && c.warn ? k.c.warning : k.c.textSecondary),
    );
  }
}

/// The big banner over Now playing: the crash-resume offer (R or Esc); GO when a start is due; a
/// missed start or a start disarmed by a sleep until the operator dismisses it (Esc). Nothing while
/// all is quiet. When Now playing is out of sight, the attention strip shows it instead (P5).
class StartBanner extends StatelessWidget {
  const StartBanner({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final k = Skin.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([scope.schedule, scope.playback]),
      builder: (context, _) {
        final b = startBannerOf(context);
        if (b == null) return const SizedBox.shrink();
        return Padding(
          padding: EdgeInsets.fromLTRB(k.s.xl, 0, k.s.xl, k.s.m + 2),
          child: AlertBanner(key: const Key('start-banner'), compact: compact, content: b),
        );
      },
    );
  }
}

/// What a big banner says.
class BannerContent {
  const BannerContent({required this.tone, required this.filled, required this.title, required this.body, this.keys, this.details});

  final Tone tone;
  final bool filled;
  final String title;
  final String body;

  /// 0.49.0 (item 18): the keys' line (Space: start it now, Esc: skip it).
  final String? keys;

  /// 0.49.0 (item 18): the full explanation, under Details.
  final String? details;
}

/// The start banner of now (the resume offer, an alert, GO), or null.
BannerContent? startBannerOf(BuildContext context) {
  final scope = AppScope.of(context);
  final s = scope.strings;
  final v = scope.schedule.view;
  final st = scope.playback.state;
  final next = v.next;
  final offer = scope.playback.resumeOffer;
  if (offer != null) {
    return BannerContent(tone: Tone.accent, filled: false, title: s.resumeTitle(offer), body: s.resumeBody(offer));
  }
  if (v.alerts.isNotEmpty) {
    final a = v.alerts.last;
    final canStart = !st.locked || st.armedIndex == a.index;
    // 0.49.0 (P15, item 18): the missed start in three short lines (what, why, the keys), the rest under Details
    if (a.missed) {
      return BannerContent(
        tone: Tone.warning,
        filled: false,
        title: s.dy.missedWhat(a.title, clockWords(a.plannedLocal)),
        body: '${s.dy.missedWhy(a.why, s.msg)}${v.alerts.length > 1 ? '\n${s.moreAlerts(v.alerts.length - 1)}' : ''}',
        keys: s.dy.missedKeys(canStart: canStart),
        details: s.missedBody(a, canStart: canStart),
      );
    }
    return BannerContent(
      tone: Tone.warning,
      filled: false,
      title: a.missed ? s.missedTitle(a) : s.disarmedTitle(a),
      body: '${a.missed ? s.missedBody(a, canStart: canStart) : s.disarmedBody(a)}'
          '${v.alerts.length > 1 ? '\n${s.moreAlerts(v.alerts.length - 1)}' : ''}',
    );
  }
  // 0.56.3 (F08, our card of 2026-11-18): a film that was to start by itself waits paused at its start: say why
  final held = st.startHeld;
  if (held != null) {
    return BannerContent(tone: Tone.warning, filled: false, title: s.heldTitle(held.title), body: s.heldWhy(held.why), keys: s.heldKeys);
  }
  if (next != null && next.status == StartStatus.due) {
    // 0.56.4 (D4, F29): a start that could not start by itself (the sound check) is a warning, not the GO fill
    final timedHeld = AppStrings.heldWhyOf(next) != null;
    return BannerContent(tone: timedHeld ? Tone.warning : Tone.accent, filled: !timedHeld, title: s.goTitle(next), body: s.goBody(next));
  }
  return null;
}

/// A big banner: a frame in its tone (GO: filled in the accent), the title large, the body; 0.49.0 (item 18): the keys'
/// line and the full explanation under Details (a click opens it).
class AlertBanner extends StatefulWidget {
  const AlertBanner({super.key, required this.content, this.compact = false});

  final BannerContent content;
  final bool compact;

  @override
  State<AlertBanner> createState() => _AlertBannerState();
}

class _AlertBannerState extends State<AlertBanner> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final c = k.c;
    final content = widget.content;
    final compact = widget.compact;
    final color = toneColor(k, content.tone);
    final filled = content.filled;
    final dy = AppScope.of(context).strings.dy;
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(k.s.xl, k.s.m + 2, k.s.xl, k.s.m + 2),
        decoration: BoxDecoration(
          color: filled ? c.accent : c.panelRaised,
          border: Border.all(color: filled ? c.accentBorder : color, width: 3),
          borderRadius: BorderRadius.circular(k.r.l),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(content.title,
              key: const Key('banner-title'),
              style: k.text(compact ? k.t.heading : k.t.clock, filled ? c.accentText : color, spacing: 1)),
          SizedBox(height: k.s.xs),
          Text(content.body, key: const Key('banner-body'), style: k.text(compact ? k.t.body : k.t.bodyLarge, filled ? c.accentText : c.textPrimary)),
          if (content.keys != null) ...[
            SizedBox(height: k.s.xs),
            Text(content.keys!, key: const Key('banner-keys'), style: k.text(compact ? k.t.body : k.t.bodyLarge, color)),
          ],
          if (content.details != null) ...[
            SizedBox(height: k.s.xs),
            TextButton.icon(
              key: const Key('banner-details'),
              style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 28)),
              onPressed: () => setState(() => _open = !_open),
              icon: Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18),
              label: Text(_open ? dy.hideDetails : dy.details),
            ),
            if (_open) Text(content.details!, key: const Key('banner-details-text'), style: k.text(k.t.bodySmall, c.textSecondary)),
          ],
        ]),
      ),
    );
  }
}
