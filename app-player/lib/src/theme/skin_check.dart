// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The rules every skin passes (the design notes of the player "Workspace and skins"): the built-in ones in the
/// tests (P5), and a skin file the operator imports (P8), which is refused with the reasons when it
/// fails one. The safety colours (BLACKOUT, the alarms, the focus ring) have rules of their own.
library;

import 'dart:math' as math;
import 'dart:ui' show Color;

import 'skin.dart';

/// WCAG 2.x relative luminance.
double luminance(Color c) {
  double ch(double v) => v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
}

/// WCAG 2.x contrast ratio, 1 to 21.
double contrast(Color a, Color b) {
  final x = luminance(a), y = luminance(b);
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

/// 0.49.0 (P15, item 31, the design audit's fix 10): the words on a warning fill (LIGHTS UP while held): the darker or
/// the lighter of the skin's own picture black and BLACKOUT's white, whichever reads better on [SkinColors.warning]
/// (dark on Cinema's, Studio's and High contrast's amber; white on Daylight's brown). Checked as the pair
/// `onWarningFill` on `warning`.
Color onWarningFill(Skin k) =>
    contrast(k.c.picture, k.c.warning) >= contrast(k.c.onBlackout, k.c.warning) ? k.c.picture : k.c.onBlackout;

/// The colours [checkSkin] reads: the skin's roles and the derived [onWarningFill].
Map<String, Color> _checkedColors(Skin k) => {...k.c.toMap(), 'onWarningFill': onWarningFill(k)};

/// Every pair a widget draws text (or a must-see mark) in: (what, on what, the least ratio). Text
/// needs WCAG AA (4.5:1), the High contrast skin AAA (7:1).
List<(String, String, double)> contrastPairs(Skin k) {
  final hc = k.id == 'high_contrast';
  final text = hc ? 7.0 : 4.5;
  return [
    for (final t in ['textPrimary', 'textSecondary', 'accentForeground', 'success', 'warning', 'danger'])
      for (final b in ['background', 'panel', 'panelHeader', 'panelRaised']) (t, b, text),
    for (final t in ['textPrimary', 'textSecondary', 'success']) (t, 'selection', text),
    ('accentText', 'accent', text),
    ('onBlackout', 'blackout', text),
    // 0.49.0 (item 31): LIGHTS UP while held, its words on the warning fill
    ('onWarningFill', 'warning', text),
    ('timecode', 'timecodeBackground', text),
    ('timecode', 'picture', text),
    // Disabled controls: WCAG asks nothing of them; we keep them readable (High contrast: 7:1 too).
    for (final b in ['panel', 'panelRaised', 'panelHeader']) ('textDisabled', b, hc ? 7.0 : 3.0),
    // Marks that must be seen (WCAG 1.4.11, 3:1): the focus ring, the frames of controls, the meters.
    for (final b in ['background', 'panel', 'panelRaised']) ('focusRing', b, 3.0),
    ('accentBorder', 'panel', 3.0),
    ('borderStrong', 'panel', 3.0),
    for (final m in ['meterLow', 'meterMid', 'meterHigh', 'meterHold']) (m, 'meterTrack', 3.0),
  ];
}

/// The safety colours: BLACKOUT's field and text, the alarms, the focus ring.
const safetyRoles = {'blackout', 'onBlackout', 'danger', 'warning', 'focusRing'};

/// One rule a skin fails.
class SkinProblem {
  const SkinProblem(this.code, this.en, {this.safety = false, this.args = const {}});

  /// `contrast`, `opaque`, `blackout_red`, `id`.
  final String code;
  final String en;

  /// A safety colour (BLACKOUT, the alarms, the focus ring).
  final bool safety;
  final Map<String, Object?> args;

  @override
  String toString() => en;
}

/// Every rule [k] fails (empty: it passes).
List<SkinProblem> checkSkin(Skin k) {
  final m = _checkedColors(k);
  final out = <SkinProblem>[];
  final checked = <String>{for (final (a, b, _) in contrastPairs(k)) ...[a, b]};
  for (final role in checked) {
    if (role == 'onWarningFill') continue; // (derived from two opaque-checked roles)
    if (m[role]!.a < 1) {
      out.add(SkinProblem('opaque', '$role must be opaque (a colour behind it would change its contrast)',
          safety: safetyRoles.contains(role), args: {'role': role}));
    }
  }
  for (final (a, b, least) in contrastPairs(k)) {
    final r = contrast(m[a]!, m[b]!);
    if (r < least) {
      out.add(SkinProblem('contrast', '$a on $b: ${r.toStringAsFixed(2)} : 1, at least $least : 1 is needed',
          safety: safetyRoles.contains(a) || safetyRoles.contains(b),
          args: {'what': a, 'on': b, 'ratio': double.parse(r.toStringAsFixed(2)), 'least': least}));
    }
  }
  if (!isStrongRed(k.c.blackout)) {
    out.add(SkinProblem('blackout_red',
        'blackout ${Skin.hex(k.c.blackout)} must be a strong red (the BLACKOUT key looks the same in every skin)',
        safety: true, args: {'color': Skin.hex(k.c.blackout)}));
  }
  return out;
}

/// A red the BLACKOUT key keeps in every skin: hue within 15 degrees of red, saturated (HSL saturation
/// at least 0.6), neither too dark nor pale (lightness 0.2 to 0.6).
bool isStrongRed(Color c) {
  final mx = math.max(c.r, math.max(c.g, c.b)), mn = math.min(c.r, math.min(c.g, c.b));
  final l = (mx + mn) / 2;
  final d = mx - mn;
  if (d == 0) return false;
  final s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn);
  double h;
  if (mx == c.r) {
    h = ((c.g - c.b) / d) % 6;
  } else if (mx == c.g) {
    h = (c.b - c.r) / d + 2;
  } else {
    h = (c.r - c.g) / d + 4;
  }
  h *= 60;
  if (h < 0) h += 360;
  final redHue = h <= 15 || h >= 345;
  return redHue && s >= 0.6 && l >= 0.2 && l <= 0.6;
}
