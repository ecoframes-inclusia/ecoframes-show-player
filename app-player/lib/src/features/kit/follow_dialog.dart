// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.48.0 (P14, our item 14a): FOLLOW A LANGUAGE, the row click of the Inclusia panel. The language's path
/// from the film to the guests, one line per step with a tick, ! or a cross: Film (which track, sounding) -> Laptop to
/// Inclusia -> Headphones / Phones / Speaker; the break explained with what to do; what to tell a guest (join the
/// venue's Wi-Fi, open EcoFrames Listen, choose the name phones show), with the Wi-Fi's and the app's QR codes when
/// Inclusia has told the venue. The Technician level shows the codes in the same lines (track, USB n, slot, stream,
/// group, where it is encoded). Listen on the speaker stays (not in show mode). The path: player_core's
/// follow_language.dart.
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/usability_strings.dart' show rowUsb;
import '../../theme/skin.dart';
import '../../ui/chips.dart';
import '../../ui/dialog_footer.dart';
import '../holding/slide_renderer.dart' show paintQr;
import '../safety/confirm.dart';
import 'kit_actions.dart';

/// The path of [r] now.
FollowPath followNow(AppScope scope, VersionRow r) {
  final st = scope.playback.state;
  final item = st.item;
  final rec = item == null ? null : FilmTracksRecord.of(item);
  final film = st.output == Output.film;
  return followLanguage(r,
      online: scope.kit.view.online,
      filmPlaying: film,
      usb: scope.kit.inclusia.usb,
      track: rec == null ? null : trackOnUsb(rec.broadcasts, r.ch));
}

Future<void> showFollowLanguage(BuildContext context, VersionRow r) async {
  final scope = AppScope.of(context);
  final us = scope.strings.us;
  final name = r.name.isEmpty ? rowUsb(r) : r.name;
  await showDialog<void>(
    context: context,
    builder: (ctx) => ListenableBuilder(
      listenable: Listenable.merge([scope.kit, scope.playback]),
      builder: (ctx, _) {
        // the row as it is now (the dialog follows the status while it is open)
        final now = scope.kit.inclusia.rows.where((x) => x.sameAs(r)).firstOrNull ?? r;
        final show = scope.kit.view.state == 'show';
        // 0.52.0 (P18): the speaker takes one channel or one broadcast: a pair by its broadcast (the hub's mix), and a
        // phone-only stereo version by its left channel, which the tooltip says
        final byBroadcast = now.pair ? now.auracast.firstOrNull?.broadcast : null;
        final leftOnly = now.pair && byBroadcast == null;
        return KeyedDialog(
          title: us.followTitle(name),
          body: SizedBox(width: 720, child: FollowView(path: followNow(scope, now))),
          onYes: () => Navigator.of(ctx).pop(),
          onNo: () => Navigator.of(ctx).pop(),
          // 0.49.0 (item 31, fixes 2 and 4): the shared footer; Close is a text button as in every window.
          footer: DialogFooter(
            padding: DialogFooter.inside,
            secondary: [
              if (scope.kit.commands != null && !now.speaker)
                Tooltip(
                  message: show ? us.listenShowMode : (leftOnly ? us.listenLeftOnly(now.ch) : ''),
                  child: OutlinedButton(
                    key: const Key('kit-row-listen'),
                    onPressed: show || !scope.kit.view.online
                        ? null
                        : () {
                            Navigator.of(ctx).pop();
                            runKitRequest(context, byBroadcast != null ? KitRequest.monitor(broadcast: byBroadcast, target: name) : KitRequest.monitor(channel: now.ch, target: name));
                          },
                    child: Text(us.listen),
                  ),
                ),
            ],
            cancel: DialogFooter.cancelButton(ctx, us.close, () => Navigator.of(ctx).pop(), key: const Key('kit-row-close')),
          ),
        );
      },
    ),
  );
}

/// The path's lines and what to tell a guest (also the goldens' widget).
class FollowView extends StatelessWidget {
  const FollowView({super.key, required this.path});

  final FollowPath path;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final us = scope.strings.us;
    final k = Skin.of(context);
    final tech = scope.workspace.state.userLevel.tech;
    final r = path.row;
    final h = scope.kit.view.hub;
    final groups = {for (final p in h?.phoneStreams ?? const <HubPhoneStream>[]) p.stream: p.group};
    final venue = scope.kit.view.venue;
    final heard = r.heard.isEmpty ? r.name : r.heard;
    final breakAt = path.firstBreak;
    final onPhones = path.steps.any((s) => s.kind == StepKind.phones && s.state == PathState.ok);
    final onHeadphones = path.steps.any((s) => s.kind == StepKind.headphones && s.state == PathState.ok);

    String line(FollowStep s) => switch ((s.kind, s.state)) {
          (_, PathState.unused) when s.why == StepWhy.notRouted || s.why == StepWhy.noFilm => us.notOn(s.kind),
          (StepKind.film, _) => '${us.filmTrack(path.track, tech: tech)}${s.state == PathState.ok ? ', ${us.sounding}' : ''}',
          (StepKind.usb, _) => us.usbStep(r, tech: tech),
          (StepKind.headphones, _) => us.headphonesStep(s.auracast!, tech: tech),
          (StepKind.phones, _) => us.phonesStep(s.wifi!, tech: tech, group: groups[s.wifi!.stream] ?? ''),
          (StepKind.speaker, _) => us.speakerStep,
        };

    Widget step(FollowStep s, bool last) {
      final tone = switch (s.state) {
        PathState.ok => Tone.success,
        PathState.warn => Tone.warning,
        PathState.broken => Tone.danger,
        PathState.unused => Tone.neutral,
      };
      final why = s.why == null || s.why == StepWhy.notRouted || s.state == PathState.unused && s.why != StepWhy.noFilm
          ? ''
          : us.stepWhy(s.why!, board: s.auracast?.board ?? '');
      final icon = toneSymbol(tone) ?? Icons.remove_rounded;
      final kindIcon = switch (s.kind) {
        StepKind.film => Icons.movie_outlined,
        StepKind.usb => Icons.usb_rounded,
        StepKind.headphones => Icons.headphones_rounded,
        StepKind.phones => Icons.smartphone_rounded,
        StepKind.speaker => Icons.volume_up_rounded,
      };
      final title = s.kind == StepKind.headphones && s.auracast != null && tech ? '${us.stepName(s.kind)} ${s.auracast!.code}' : us.stepName(s.kind);
      return MergeSemantics(
        child: Padding(
          key: Key('follow-${s.kind.name}${s.auracast?.broadcast ?? s.wifi?.stream ?? ''}'),
          padding: EdgeInsets.only(bottom: last ? 0 : k.s.s),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 22, child: Icon(icon, size: 18, color: toneColor(k, tone))),
            SizedBox(width: k.s.s),
            Icon(kindIcon, size: 18, color: s.state == PathState.unused ? k.c.textDisabled : k.c.textSecondary),
            SizedBox(width: k.s.s),
            SizedBox(width: 190, child: Text(title, style: k.text(k.t.body, s.state == PathState.unused ? k.c.textSecondary : k.c.textPrimary).copyWith(fontWeight: FontWeight.w600))),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(line(s), style: k.text(k.t.body, s.state == PathState.unused ? k.c.textSecondary : k.c.textPrimary)),
                if (why.isNotEmpty)
                  Padding(
                    padding: EdgeInsets.only(top: k.s.xxs),
                    child: Text(why, key: identical(s, breakAt) ? const Key('follow-why') : null, style: k.text(k.t.bodySmall, toneColor(k, tone == Tone.neutral ? Tone.neutral : tone), height: 1.3)),
                  ),
                if (s.kind == StepKind.headphones && s.state == PathState.ok && tech)
                  Text(us.detailsNoCount, style: k.text(k.t.caption, k.c.textSecondary)),
              ]),
            ),
          ]),
        ),
      );
    }

    final steps = path.steps;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // the answer first: do guests hear it
      Row(children: [
        StatusChip(path.reachesGuests ? us.reachesGuests : us.reachesNoGuest,
            key: const Key('follow-answer'), tone: path.reachesGuests ? (breakAt == null ? Tone.success : Tone.warning) : Tone.danger, symbol: true),
      ]),
      if (r.heard.isNotEmpty) ...[
        SizedBox(height: k.s.xs),
        Text(us.heardAs(r.heard, r.programInfo), style: k.text(k.t.bodySmall, k.c.textSecondary)),
      ],
      SizedBox(height: k.s.l),
      for (final (i, s) in steps.indexed) step(s, i == steps.length - 1),
      if (onPhones || onHeadphones) ...[
        SizedBox(height: k.s.l),
        Divider(height: 1, color: k.c.border),
        SizedBox(height: k.s.m),
        CapsText(us.tellGuest, header: true),
        SizedBox(height: k.s.s),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (onPhones)
                Text(us.tellPhones(venue?.wifiName ?? HoldingSlideContent.defaultWifiName, heard),
                    key: const Key('follow-tell-phones'), style: k.text(k.t.body, k.c.textPrimary, height: 1.4)),
              if (onPhones && onHeadphones) SizedBox(height: k.s.s),
              if (onHeadphones) Text(us.tellHeadphones(heard), style: k.text(k.t.body, k.c.textPrimary, height: 1.4)),
            ]),
          ),
          // the codes the guest's camera reads (the seat cards' and the holding slide's)
          if (onPhones && venue != null) ...[
            SizedBox(width: k.s.l),
            _Qr(QrMatrix.encode(wifiQrPayload(venue.wifiName)), us.qrWifi, key: const Key('follow-qr-wifi')),
            if (venue.url.isNotEmpty) ...[
              SizedBox(width: k.s.m),
              _Qr(QrMatrix.encode(venue.url), us.qrApp, key: const Key('follow-qr-app')),
            ],
          ],
        ]),
      ],
    ]);
  }
}

class _Qr extends StatelessWidget {
  const _Qr(this.qr, this.label, {super.key});

  final QrMatrix qr;
  final String label;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    return Semantics(
      image: true,
      label: label,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(width: 112, height: 112, child: CustomPaint(painter: _QrPainter(qr))),
        SizedBox(height: k.s.xxs),
        Text(label, style: k.text(k.t.caption, k.c.textSecondary)),
      ]),
    );
  }
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.qr);

  final QrMatrix qr;

  @override
  void paint(Canvas canvas, Size size) => paintQr(canvas, Offset.zero, size.shortestSide, qr);

  @override
  bool shouldRepaint(_QrPainter old) => old.qr.data != qr.data;
}
