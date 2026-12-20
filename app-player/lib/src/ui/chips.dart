// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Status chips (P5): one shape for every state on the screen (the kit, the projector, the lock,
/// a timed start, a check): a frame and a dot in the state's colour, the words in it. The words
/// carry the meaning; the colour only helps (screen readers and colour-blind operators get the
/// same information).
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart' show printCaps, spokenCapsLabel;

import '../theme/skin.dart';

enum Tone { neutral, accent, success, warning, danger, blackout }

Color toneColor(Skin k, Tone t) => switch (t) {
      Tone.neutral => k.c.textSecondary,
      Tone.accent => k.c.accentForeground,
      Tone.success => k.c.success,
      Tone.warning => k.c.warning,
      Tone.danger => k.c.danger,
      Tone.blackout => k.c.onBlackout,
    };

/// 0.47.0 (P13, our principle: colour always with a symbol and a word): the symbol of a tone: a tick for
/// success, ! for a warning, a cross for danger; null for the others (their words say it).
IconData? toneSymbol(Tone t) => switch (t) {
      Tone.success => Icons.check_rounded,
      Tone.warning => Icons.priority_high_rounded,
      Tone.danger => Icons.close_rounded,
      _ => null,
    };

class StatusChip extends StatelessWidget {
  const StatusChip(this.text,
      {super.key, this.tone = Tone.neutral, this.large = false, this.textKey, this.dot = true, this.symbol = false, this.tooltip});

  /// 0.47.0 (P13): the tone's symbol ([toneSymbol]) in place of the dot. 0.49.0 (item 31): always so for success,
  /// warning and danger; kept for the callers.
  final bool symbol;

  /// 0.47.0 (P13): what the chip is and what its states mean.
  final String? tooltip;

  final String text;
  final Tone tone;

  /// The projector's state: bigger, in the line of the film's title.
  final bool large;

  /// The key of the text (tests find the words by it).
  final Key? textKey;
  final bool dot;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final color = toneColor(k, tone);
    final filled = tone == Tone.blackout;
    final size = large ? k.t.bodyLarge : k.t.label;
    // 0.49.0 (item 31, the design audit's fix 8): our 0.47.0 rule everywhere: success, warning and danger always
    // carry their symbol (a tick, !, a cross) with the words, never a plain dot ([symbol] is kept for the callers).
    final sym = toneSymbol(tone);
    final chip = Container(
      padding: EdgeInsets.symmetric(horizontal: large ? k.s.l : k.s.m, vertical: large ? k.s.s : k.s.xxs),
      decoration: BoxDecoration(
        color: filled ? k.c.blackout : null,
        border: Border.all(color: filled ? k.c.blackout : (tone == Tone.neutral ? k.c.borderStrong : color)),
        borderRadius: BorderRadius.circular(k.r.s),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (sym != null) ...[
          Icon(sym, size: large ? 14 : 12, color: color),
          SizedBox(width: k.s.xs),
        ] else if (dot) ...[
          Container(
            width: large ? 9 : 7,
            height: large ? 9 : 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          SizedBox(width: k.s.s),
        ],
        Flexible(child: Text(text, key: textKey, semanticsLabel: spokenCapsLabel(text), overflow: TextOverflow.ellipsis, style: k.text(size, color))),
      ]),
    );
    return tooltip == null ? chip : Tooltip(message: tooltip, child: chip);
  }
}

/// The small capitals over a group of controls in a panel ("STREAMS", "IN AND OUT"). 0.49.0 (item 31, the design
/// audit's fix 6): the widget makes the capitals itself ([printCaps]: Greek without accents, INCLUSIA inside capitals);
/// the strings are written in sentence case; a screen reader hears [spokenCaps] (Inclusia, never spelt).
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: k.s.xs),
      child: CapsText(text, header: true),
    );
  }
}

/// 0.49.0 (item 31, fix 6): a section label's or a panel title's words, made capitals by the widget (13 px,
/// letter-spaced: the skin's sectionLabel unless [style]); [header] marks it a heading for screen readers.
class CapsText extends StatelessWidget {
  const CapsText(this.text, {super.key, this.style, this.header = false, this.maxLines, this.overflow, this.textKey});

  final String text;
  final TextStyle? style;
  final bool header;
  final int? maxLines;
  final TextOverflow? overflow;

  /// The key of the Text itself (tests find the words by it).
  final Key? textKey;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final caps = printCaps(text);
    final t = Text(caps,
        key: textKey, semanticsLabel: spokenCapsLabel(caps), maxLines: maxLines, overflow: overflow, style: style ?? k.sectionLabel);
    return header ? Semantics(header: true, child: t) : t;
  }
}
