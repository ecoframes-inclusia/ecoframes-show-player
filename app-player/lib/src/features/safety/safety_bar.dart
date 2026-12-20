// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../theme/skin_check.dart' show onWarningFill;
import '../../l10n/help_strings.dart' show HelpTopic;
import '../../ui/buttons.dart' show KeyUnderLabel;
import '../help/help_layer.dart' show HelpTarget;
import '../../ui/chips.dart';
import '../../ui/icons.dart';
import '../../ui/key_tooltip.dart';
import 'confirm.dart' show askYesNo;
import '../shortcuts/action_runner.dart';
import '../shortcuts/key_map.dart';
import 'transport_strip.dart';
import 'blackout_gate.dart';

/// The bottom bar, always visible: the BLACKOUT key, the transport (0.15.0: Play/Pause, Stop to
/// black, Holding picture, Next, Intermission now), the output lock, the projector and audio
/// outputs, and the clock. It is outside the workspace: no layout, panel or menu can hide it. Below
/// 1700 px the transport drops its icons and the lock and the outputs stand on two lines.
class SafetyBar extends StatelessWidget {
  const SafetyBar({super.key});

  /// The bar's width from which the transport shows its icons.
  static const wide = 1700.0;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([scope.playback, scope.workspace]),
      builder: (context, _) {
        final st = scope.playback.state;
        final us = s.us;
        return LayoutBuilder(builder: (context, box) {
          final narrow = box.maxWidth < wide;
          final gap = narrow ? k.s.m + 2 : k.s.xl + 4;
          // 0.47.0 (P13, item 22): plain words at the Operator level (where the picture and the sound go); the
          // display, the audio device and the exclusive mode at the Technician level, as before
          final picture = st.projectorOneScreen || !st.projectorFullScreen ? us.pictureInWindow : us.pictureOnProjector;
          final sound = switch (st.show.audio.output) {
            AudioOutput.hub => us.soundToInclusia,
            AudioOutput.hall => us.soundToHall,
            AudioOutput.laptop => us.soundToLaptop,
            AudioOutput.none => us.noSound,
            // (a show that chooses by itself: Inclusia's card when it is there, else the hall)
            AudioOutput.auto => st.show.audio.isHall ? us.soundToHall : us.soundToInclusia,
            // 0.49.0 (P15, item 33)
            AudioOutput.card => s.sc.soundToCard,
          };
          final toInclusia = st.show.audio.output == AudioOutput.hub || (st.show.audio.output == AudioOutput.auto && !st.show.audio.isHall);
          // (each with its symbol: a tick, or ! for a window, the hall, the laptop, no sound, a note)
          final note = st.preparing ?? st.soundNote;
          final plain = [
            (picture, !(st.projectorOneScreen || !st.projectorFullScreen)),
            // 0.51.0 (P17): "Preparing Inclusia..." before a film starts, next to the sound
            (note == null ? sound : '$sound - ${s.msg(note)}', toInclusia && note == null),
          ];
          final tech = scope.workspace.state.userLevel.tech;
          final outputs = !tech ? [for (final p in plain) p.$1] : [
            st.projectorOneScreen || !st.projectorFullScreen
                ? s.projectorWindowLine(st.projectorFullScreen)
                : s.projectorLine(st.show.projector),
            // 0.43.0 (P12l): what waits (Inclusia from the next film, a film moved to the hall) after the output
            note == null ? s.audioLine(st.show.audio) : '${s.audioLine(st.show.audio)} - ${s.msg(note)}',
          ];
          return Container(
            key: const Key('safety-bar'),
            height: 76,
            decoration: BoxDecoration(color: k.c.panelHeader, border: Border(top: BorderSide(color: k.c.border))),
            padding: EdgeInsets.symmetric(horizontal: k.s.l, vertical: k.s.m),
            child: Row(children: [
              // 0.48.0 (P14, item 10d): each part says what it is in the ? help mode
              HelpTarget(topic: HelpTopic.blackout, child: _BlackoutKey(on: st.blackout, blackoutSilent: st.blackoutSilent)),
              // 0.34.0 (P12a): LIGHTS UP, never hidden (as BLACKOUT): it latches; held, a press asks to release it.
              SizedBox(width: k.s.s),
              HelpTarget(topic: HelpTopic.lightsUp, child: LightsUpKey(compact: narrow)),
              SizedBox(width: gap),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  // Never cut: a little smaller when even the narrow strip does not fit.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: HelpTarget(topic: HelpTopic.transport, child: TransportStrip(state: st, compact: narrow)),
                  ),
                ),
              ),
              SizedBox(width: gap),
              HelpTarget(topic: HelpTopic.outputs, child: SizedBox(
                width: narrow ? 200 : 380,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  // 0.48.0 (item 22): BLACKOUT ON says what goes on; it takes the place of the lock and the outputs (they
                  // wait for the picture)
                  children: st.blackout
                      ? [
                          Tooltip(
                            message: st.blackoutSilent ? us.blackoutSilentLine : us.blackoutLine,
                            child: Text(
                              st.blackoutSilent ? us.blackoutSilentLine : (narrow ? us.blackoutLineShort : us.blackoutLine),
                              key: const Key('blackout-line'),
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: k.text(narrow ? k.t.caption : k.t.bodySmall, k.c.warning, height: 1.2).copyWith(fontWeight: FontWeight.w600),
                            ),
                          ),
                        ]
                      : [
                    // 0.18.0: a setup pattern or a sound check on the projector says so here.
                    if (st.test != null)
                      Tooltip(
                        message: s.testChip(st.test!),
                        child: StatusChip(
                          s.testChip(st.test!),
                          textKey: const Key('test-chip'),
                          tone: Tone.warning,
                          large: !narrow,
                        ),
                      )
                    // 0.21.0: an announcement says so here (its line in the screen's language).
                    else if (st.announcement != null)
                      Builder(builder: (context) {
                        final a = st.announcement!;
                        final scope = AppScope.of(context);
                        final words = scope.announcements.voice.text(a.lineNow ?? a.announcement.lines.first, s.code == 'el' ? VoiceLang.el : VoiceLang.en);
                        return Tooltip(
                          message: words,
                          child: StatusChip(s.vo.chip(words), textKey: const Key('announce-chip'), tone: Tone.accent, large: !narrow),
                        );
                      })
                    // 0.19.0: music from the Radio / Music panel in the hall says so here.
                    else if (st.music != null)
                      Tooltip(
                        message: s.musicPlaying(st.music!),
                        child: StatusChip(
                          s.musicChip(st.music!),
                          textKey: const Key('music-chip'),
                          tone: Tone.accent,
                          large: !narrow,
                        ),
                      )
                    else
                      StatusChip(
                        st.locked ? s.outputLocked : s.outputFree,
                        textKey: const Key('lock'),
                        tone: st.locked ? Tone.warning : Tone.neutral,
                        large: !narrow,
                        tooltip: s.us.lockTip(st.locked),
                      ),
                    SizedBox(height: narrow ? 1 : k.s.xxs),
                    // (0.43.0: the whole lines and why the sound goes where it goes, on hover)
                    Tooltip(
                      message: '${outputs.first}\n${s.audioWhy(st.show.audio, st.soundNote, gainDb: st.show.hallGainDb)}',
                      child: Text.rich(
                        TextSpan(children: [
                          for (final (i, o) in outputs.indexed) ...[
                            if (i > 0) TextSpan(text: narrow ? '\n' : '    '),
                            TextSpan(text: o),
                            if (!tech)
                              WidgetSpan(
                                alignment: PlaceholderAlignment.middle,
                                child: Padding(
                                  padding: const EdgeInsets.only(left: 3),
                                  child: Icon(plain[i].$2 ? Icons.check_rounded : Icons.priority_high_rounded,
                                      size: 13, color: plain[i].$2 ? k.c.success : k.c.warning),
                                ),
                              ),
                          ],
                        ]),
                        key: const Key('outputs'),
                        maxLines: narrow ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: k.text(narrow ? k.t.caption : k.t.bodySmall,
                            st.soundNote != null || st.show.audio.isHall ? k.c.warning : k.c.textSecondary,
                            height: 1.15),
                      ),
                    ),
                  ],
                ),
              )),
              SizedBox(width: gap),
              // (a little smaller rather than cut when the film's end shows under the clock)
              HelpTarget(topic: HelpTopic.clock, child: FittedBox(fit: BoxFit.scaleDown, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
                _Clock(now: scope.clock),
                // 0.47.0 (item 22): when the film ends, by the clock
                if (st.output == Output.film && st.remaining != null)
                  Text(
                    us.filmEnds(AthensTime(scope.clock().add(Duration(milliseconds: (st.remaining! * 1000).round()))).hms.substring(0, 5)),
                    key: const Key('film-ends'),
                    style: k.text(k.t.caption, k.c.textSecondary, height: 1.0),
                  ),
              ]))),
            ]),
          );
        });
      },
    );
  }
}

/// BLACKOUT (0.17.0, P11f, a request: "make the blackout button the same height and style
/// as play but keep it red"): a transport button of the same family, 56 px high, the same corners,
/// padding, icon and type size as Play, still the first thing in the bar, wider than the others
/// (the key the hand finds first). Its safety colours stay: the skin's strong red field with its
/// own words' colour while off; on, black with a thick red frame and the words in the timecode's
/// colour (the projector is black now). Its key (B) is in the tooltip, as on every button; screen
/// readers hear it.
class _BlackoutKey extends StatelessWidget {
  const _BlackoutKey({required this.on, this.blackoutSilent = false});

  final bool on;

  /// Shift+B's kind: the film paused too.
  final bool blackoutSilent;

  /// Its width: the same while off and on, so nothing moves when it is pressed.
  static const width = 220.0;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final k = Skin.of(context);
    final c = k.c;
    final fg = on ? c.timecode : c.onBlackout;
    final label = on ? s.blackoutOn : s.actionLabel(PlayerAction.blackout);
    final tip = s.keyTooltip(on ? s.blackoutLiftTip : s.actionLabel(PlayerAction.blackout), keyLabel(PlayerAction.blackout));
    return ExcludeFocus(
      child: KeyTooltip(
        message: tip,
        child: Semantics(
          container: true,
          button: true,
          label: s.keySemantics(on ? '$label. ${s.blackoutLiftTip}. ${blackoutSilent ? s.us.blackoutSilentLine : s.us.blackoutLine}' : label,
              keyLabel(PlayerAction.blackout)),
          excludeSemantics: true,
          // 0.49.0 (item 29): a 0.5 s hold (the fill) or a double press
          child: BlackoutHold(
            radius: k.r.m,
            fill: fg.withValues(alpha: 0.30),
            child: FilledButton(
            key: const Key('blackout'),
            onPressed: () {},
            style: ButtonStyle(
              backgroundColor: WidgetStatePropertyAll(on ? c.timecodeBackground : c.blackout),
              foregroundColor: WidgetStatePropertyAll(fg),
              overlayColor: WidgetStateProperty.resolveWith(
                  (st) => st.contains(WidgetState.hovered) || st.contains(WidgetState.pressed) ? fg.withValues(alpha: 0.10) : null),
              // Play's frame is its fill; BLACKOUT on keeps its thick red frame.
              side: WidgetStatePropertyAll(BorderSide(color: c.blackout, width: on ? 5 : 1)),
              minimumSize: const WidgetStatePropertyAll(Size(width, 56)),
              maximumSize: const WidgetStatePropertyAll(Size(width, 56)),
              padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: k.s.l)),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(k.r.m))),
              elevation: WidgetStatePropertyAll(k.e.raised > 0 ? 1 : 0),
              shadowColor: WidgetStatePropertyAll(c.shadow),
              animationDuration: Duration.zero,
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (!on) ...[
                Icon(actionIcon(PlayerAction.blackout), size: 22, color: fg),
                SizedBox(width: k.s.s),
              ],
              // 0.48.0 (item 22): the key under the name, with what it does
              Flexible(
                child: KeyUnderLabel(
                  label: label,
                  keyLine: on ? s.us.blackoutAgain(keyLabel(PlayerAction.blackout)) : '${keyLabel(PlayerAction.blackout)} - ${s.us.blackoutKeyWords}',
                  color: fg,
                  bold: true,
                ),
              ),
            ]),
          ),
          ),
        ),
      ),
    );
  }
}

/// The wall clock in Athens time (whatever the laptop's own time zone), once a second (tabular
/// figures, no animation).
class _Clock extends StatefulWidget {
  const _Clock({required this.now});

  final DateTime Function() now;

  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    return Tooltip(
      message: AppScope.of(context).strings.us.clockTip,
      child: Text(
        AthensTime(widget.now()).hms,
        key: const Key('clock'),
        style: k.text(k.t.clock, k.c.textPrimary),
      ),
    );
  }
}

/// LIGHTS UP (0.34.0, P12a; ADR-0027 point 5, ADR-0018 v2): the house lights to full, latched (the scenes
/// wait until it is released); next to BLACKOUT, never hidden. Held, it says so in the warning colour and a
/// press asks to release it (Shift+U releases at once). Its key (U) is in the tooltip.
class LightsUpKey extends StatelessWidget {
  const LightsUpKey({super.key, this.compact = false});

  /// Narrow screens (the transport keeps its size): a narrower key, the same words.
  final bool compact;

  static const width = 170.0;
  static const compactWidth = 128.0;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final c = k.c;
    final lights = scope.lights;
    // 0.49.0 (item 31, the design audit's fix 10): held, the words read on the warning fill (dark on amber; it was white
    // on amber, about 2.2 : 1); skin_check.dart checks the pair in every skin.
    final onHeld = onWarningFill(k);
    Widget button(bool held) {
      final label = held ? s.li.lightsUpHeld : s.li.lightsUp;
      final tip = s.keyTooltip(held ? s.li.releaseTip : s.li.lightsUpTip, keyLabel(held ? PlayerAction.lightsRelease : PlayerAction.lightsUp));
      return ExcludeFocus(
        child: KeyTooltip(
          message: tip,
          child: Semantics(
            container: true,
            button: true,
            label: s.keySemantics(held ? '$label. ${s.li.releaseTip}' : '$label. ${s.li.lightsUpTip}', keyLabel(PlayerAction.lightsUp)),
            excludeSemantics: true,
            child: OutlinedButton(
              key: const Key('lights-up'),
              onPressed: () async {
                if (!held) return runAction(context, PlayerAction.lightsUp);
                final ok = await askYesNo(context, title: s.li.releaseTip, body: s.li.lightsUpTip, yes: s.li.release, no: s.cancel);
                if (ok && context.mounted) await runAction(context, PlayerAction.lightsRelease);
              },
              style: ButtonStyle(
                backgroundColor: WidgetStatePropertyAll(held ? c.warning : c.panel),
                foregroundColor: WidgetStatePropertyAll(held ? onHeld : c.textPrimary),
                side: WidgetStatePropertyAll(BorderSide(color: held ? c.warning : c.borderStrong, width: held ? 3 : 1)),
                minimumSize: WidgetStatePropertyAll(Size(compact ? compactWidth : width, 56)),
                maximumSize: WidgetStatePropertyAll(Size(compact ? compactWidth : width, 56)),
                padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: compact ? k.s.xs : k.s.m)),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(k.r.m))),
                animationDuration: Duration.zero,
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (!compact) ...[
                  Icon(Icons.lightbulb_outline_rounded, size: 20, color: held ? onHeld : c.textPrimary),
                  SizedBox(width: k.s.xs),
                ],
                // 0.48.0 (item 22): the key under the name
                Flexible(
                  child: KeyUnderLabel(
                    // 0.50.0 (P16, item 31's leftover): the compact button (1440 px and under) keeps the name whole
                    // while held; the fill, the border and the key line (Shift+U: release) say it is held, the tooltip
                    // and a screen reader say the held words.
                    label: held && compact ? s.li.lightsUp : label,
                    keyLine: held
                        ? s.us.lightsRelease(keyLabel(PlayerAction.lightsRelease))
                        : (compact ? keyLabel(PlayerAction.lightsUp) : '${keyLabel(PlayerAction.lightsUp)} - ${s.us.lightsKeyWords}'),
                    color: held ? onHeld : c.textPrimary,
                    bold: true,
                  ),
                ),
              ]),
            ),
          ),
        ),
      );
    }

    if (lights == null) return button(false);
    return ListenableBuilder(listenable: lights, builder: (context, _) => button(lights.held));
  }
}
