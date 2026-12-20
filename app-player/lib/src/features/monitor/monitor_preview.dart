// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/chips.dart';
import '../../ui/key_tooltip.dart';
import '../shortcuts/action_runner.dart';
import '../source/viewer_rows.dart';

/// The Preview panel: the confidence monitor's picture (P3): what the projector's mpv window showed
/// about a second ago, with how long mpv took. While it is off it says so (M turns it on), with the
/// reason when it turned itself off. The pictures replace each other without a flash (gapless).
/// 0.42.0 (P12i): the picture area is the source viewer's (viewer_rows.dart): black, as wide as the
/// viewer less its margins, as high as the rows leave; the words on it while there is no picture, the
/// hint ("about 1 s behind the projector; M: off") in its tooltip.
class MonitorPreview extends StatelessWidget {
  const MonitorPreview({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final c = k.c;
    return ListenableBuilder(
      listenable: scope.monitor,
      builder: (context, _) {
        final v = scope.monitor.view;
        final f = v.frame;
        final bytes = v.on ? f?.bytes : null;
        // the words on the projector's black: the timecode's colour reads there in every skin
        Widget words(String text, {Key? key, Color? color}) =>
            PictureWords(text, textKey: key, style: k.text(k.t.bodySmall, color ?? c.timecode));
        final Widget inside = !v.on
            ? (v.offMsg == null
                ? words(s.monitorIsOff)
                : words(s.monitorOff(v.offMsg!), key: const Key('monitor-off'), color: c.warning))
            : bytes == null
                ? words(f?.noteMsg == null ? s.monitorWaiting : s.msg(f!.noteMsg!))
                : Stack(fit: StackFit.expand, children: [
                    Image.memory(bytes, gaplessPlayback: true, fit: BoxFit.contain),
                    // 0.45.1 (P12o): the projector's window is minimized: the film's own picture, said over it
                    if (f!.minimized)
                      Align(
                        alignment: Alignment.topCenter,
                        child: Container(
                          key: const Key('monitor-minimized'),
                          width: double.infinity,
                          color: c.picture.withValues(alpha: 0.82),
                          padding: EdgeInsets.symmetric(horizontal: k.s.s, vertical: k.s.xs),
                          child: Text(s.msg(f.noteMsg!),
                              textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: k.text(k.t.bodySmall, c.warning)),
                        ),
                      ),
                  ]);
        final picture = ColoredBox(key: const Key('program-picture'), color: c.picture, child: Center(child: inside));
        return Padding(
          key: v.on ? const Key('monitor') : null,
          padding: EdgeInsets.symmetric(horizontal: k.s.l),
          child: v.on ? Tooltip(message: s.monitorHint, child: picture) : picture,
        );
      },
    );
  }
}

/// "1 s ago, 58 ms" in the Preview panel's header while the monitor shows pictures (0.17.0: ON and
/// OFF are the [MonitorToggle] button's).
class PreviewTrailing extends StatelessWidget {
  const PreviewTrailing({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    return ListenableBuilder(
      listenable: scope.monitor,
      builder: (context, _) {
        final v = scope.monitor.view;
        final f = v.frame;
        if (v.on && f != null && f.bytes != null) {
          return Text(s.monitorTaken(f.ms), key: const Key('monitor-taken'), style: k.text(k.t.caption, k.c.textSecondary));
        }
        return const SizedBox.shrink();
      },
    );
  }
}

/// The confidence monitor's state at the Preview panel's top right, as a button (0.17.0, P11f, a
/// request: "turn the confidence monitor on also by pressing the off indicator ... display
/// an ON indicator that can be used to turn it back to off"): OFF, a click turns the program monitor
/// on (the same command as M, with M's rules); ON, a click turns it off. When the monitor turned
/// itself off (dropped frames, a slow picture) it shows OFF in amber, the reason in its tooltip.
/// It never takes the keyboard focus (M does the same from anywhere); Narrator reads its state, what
/// a click does and its key.
class MonitorToggle extends StatelessWidget {
  const MonitorToggle({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    return ListenableBuilder(
      listenable: scope.monitor,
      builder: (context, _) {
        final v = scope.monitor.view;
        final on = v.on;
        final color = on ? k.c.success : (v.offMsg != null ? k.c.warning : k.c.textSecondary);
        return ExcludeFocus(
          child: KeyTooltip(
            message: s.monitorButtonTip(on, v.offMsg),
            child: Semantics(
              container: true,
              button: true,
              toggled: on,
              label: s.monitorButtonSemantics(on, v.offMsg),
              excludeSemantics: true,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  key: const Key('monitor-toggle'),
                  borderRadius: BorderRadius.circular(k.r.s),
                  onTap: () => runAction(context, PlayerAction.monitor),
                  child: Container(
                    height: 22,
                    padding: EdgeInsets.symmetric(horizontal: k.s.s),
                    decoration: BoxDecoration(
                      color: on ? color.withValues(alpha: 0.14) : null,
                      border: Border.all(color: on || v.offMsg != null ? color : k.c.borderStrong),
                      borderRadius: BorderRadius.circular(k.r.s),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.power_settings_new_rounded, size: 13, color: color),
                      SizedBox(width: k.s.xxs + 1),
                      // 0.47.0 (P13): OFF ! when it stopped itself (it was an amber OFF: colour alone); why: the tooltip
                      Text(on ? s.subOn : (v.offMsg != null ? s.us.monitorStoppedItself : s.subOff),
                          key: const Key('monitor-state'), style: k.text(k.t.label, color)),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The Preview panel's slim line (0.15.0, P11d): while the confidence monitor is off and no film is
/// open in the source viewer, one line instead of an empty body: PROGRAM off (or why it turned
/// itself off), M turns it on, T opens the selected film in SOURCE. The panel opens by itself as
/// soon as there is a picture to show.
class PreviewSlim extends StatelessWidget {
  const PreviewSlim({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final c = k.c;
    return ListenableBuilder(
      listenable: scope.monitor,
      builder: (context, _) {
        final off = scope.monitor.view.offMsg;
        return Padding(
          key: const Key('preview-slim'),
          padding: EdgeInsets.symmetric(horizontal: k.s.l),
          child: Row(children: [
            StatusChip(s.programLabel, tone: Tone.neutral, dot: false, tooltip: s.us.programLabelTip),
            SizedBox(width: k.s.m),
            Expanded(
              child: Text(
                off == null ? s.previewSlim : s.monitorOff(off),
                key: off == null ? null : const Key('monitor-off'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: k.text(k.t.bodySmall, off == null ? c.textSecondary : c.warning),
              ),
            ),
          ]),
        );
      },
    );
  }
}
