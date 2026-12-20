// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';

/// The film's formats (P3 strip; a panel in P5; 0.15.0: opened from Now playing's technical line,
/// [TechnicalLine]): the film's picture (size, aspect, rate, colour),
/// its sound in and out, the output and the dropped frames, in small, steady text. A warning line
/// in amber appears only when something changed badly (frames dropped, the output closed, the
/// format changed); nothing blinks.
class MetadataStrip extends StatelessWidget {
  const MetadataStrip({super.key, required this.state});

  final PlayerState state;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final k = Skin.of(context);
    final m = state.media;
    // Nothing before mpv has said anything about the film (it is still opening).
    if (state.output != Output.film || (m.isEmpty && !state.armed)) {
      return Padding(
        padding: EdgeInsets.all(k.s.l),
        child: Text(s.metadataNone, style: k.text(k.t.bodySmall, k.c.textSecondary)),
      );
    }
    final label = k.text(k.t.caption, k.c.textSecondary, spacing: k.t.tracking);
    final value = k.text(k.t.bodySmall, k.c.textPrimary);
    Widget line(String l, String v, Key key) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 74, child: Text(l, style: label)),
          Expanded(child: Text(v, key: key, style: value, maxLines: 2, overflow: TextOverflow.ellipsis)),
        ]);
    return Padding(
      key: const Key('metadata'),
      padding: EdgeInsets.fromLTRB(k.s.l, k.s.m, k.s.l, k.s.m),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        line(s.stripPictureLabel, s.stripPicture(m, armed: state.armed, blackout: state.blackout), const Key('strip-picture')),
        SizedBox(height: k.s.xxs),
        line(
            s.stripSoundLabel,
            [
              s.soundWay(state.soundWay, state.live),
              s.stripSound(m),
              // 0.49.0 (P15): the laptop's sound stalls in this film (never a pop-up)
              if (AppScope.of(context).playback.soundStalls.isNotEmpty) s.us.soundStalls(AppScope.of(context).playback.soundStalls),
            ].where((x) => x.isNotEmpty).join('  ·  '),
            const Key('strip-sound')),
        for (final w in m.warningMsgs)
          Padding(
            padding: EdgeInsets.only(top: k.s.xxs, left: 74),
            child: Text(s.msg(w), style: k.text(k.t.bodySmall, k.c.warning)),
          ),
      ]),
    );
  }
}

/// The technical line of Now playing (0.15.0, P11d; the Metadata panel before): one line with the
/// film's size, rate, sound and dropped frames, in amber with the warning when something changed
/// badly; a click (or Enter on it) shows the two full lines of [MetadataStrip] under it and hides
/// them again. Closed at every start of the player.
class TechnicalLine extends StatefulWidget {
  const TechnicalLine({super.key, required this.state});

  final PlayerState state;

  @override
  State<TechnicalLine> createState() => _TechnicalLineState();
}

class _TechnicalLineState extends State<TechnicalLine> {
  var _open = false;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final k = Skin.of(context);
    final c = k.c;
    final st = widget.state;
    final m = st.media;
    final none = st.output != Output.film || (m.isEmpty && !st.armed);
    final warn = !none && m.warningMsgs.isNotEmpty;
    final text = none
        ? s.metadataNone
        : warn
            ? '${s.stripSummary(m, armed: st.armed, blackout: st.blackout)}  ·  ${s.msg(m.warningMsgs.last)}'
            : s.stripSummary(m, armed: st.armed, blackout: st.blackout);
    return Column(key: const Key('technical'), crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Semantics(
        button: !none,
        expanded: none ? null : _open,
        label: '${s.technicalLabel}: $text',
        excludeSemantics: true,
        child: InkWell(
          key: const Key('technical-toggle'),
          canRequestFocus: false,
          onTap: none ? null : () => setState(() => _open = !_open),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: k.s.xl, vertical: k.s.xxs + 1),
            child: Row(children: [
              Icon(_open ? Icons.expand_more_rounded : Icons.chevron_right_rounded, size: 16,
                  color: none ? c.textDisabled : c.textSecondary),
              SizedBox(width: k.s.xxs),
              Text(s.technicalLabel, style: k.text(k.t.caption, c.textSecondary, spacing: k.t.tracking)),
              SizedBox(width: k.s.m),
              Expanded(
                child: Text(text,
                    key: const Key('technical-summary'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: k.text(k.t.bodySmall, warn ? c.warning : c.textSecondary)),
              ),
            ]),
          ),
        ),
      ),
      if (_open && !none)
        Padding(
          padding: EdgeInsets.only(left: k.s.xl - k.s.l),
          child: MetadataStrip(state: st),
        ),
    ]);
  }
}
