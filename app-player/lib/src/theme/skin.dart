// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The theme engine (P5, the design notes of the player "Workspace and skins"): every colour, type size,
/// spacing, radius and elevation of the operator screen comes from one set of design tokens with
/// roles, a [Skin]. A skin is a small JSON file (assets/skins/*.json) read at start; the widgets ask
/// for roles (`Skin.of(context).c.textSecondary`), never for a colour.
///
/// The projector's own pictures (the holding slide, the confidence monitor's frame) are not skinned:
/// they show what the audience sees.
library;

import 'dart:convert';
import 'dart:ui' show Color, FontFeature;

import 'package:flutter/material.dart' show BuildContext, Brightness, TextStyle, Theme, ThemeExtension;

/// The colour roles.
class SkinColors {
  const SkinColors({
    required this.background,
    required this.panel,
    required this.panelHeader,
    required this.panelRaised,
    required this.border,
    required this.borderStrong,
    required this.textPrimary,
    required this.textSecondary,
    required this.textDisabled,
    required this.accent,
    required this.accentText,
    required this.accentBorder,
    required this.accentForeground,
    required this.selection,
    required this.success,
    required this.warning,
    required this.danger,
    required this.blackout,
    required this.onBlackout,
    required this.meterLow,
    required this.meterMid,
    required this.meterHigh,
    required this.meterHold,
    required this.meterTrack,
    required this.timecode,
    required this.timecodeBackground,
    required this.focusRing,
    required this.shadow,
    required this.picture,
  });

  /// Behind everything (the gaps between panels, the window).
  final Color background;

  /// A panel's body.
  final Color panel;

  /// A panel's header (title, collapse, maximise, hide).
  final Color panelHeader;

  /// Raised surfaces: dialogs, menus, the fields of a button, cards in a panel.
  final Color panelRaised;

  /// Dividers and quiet frames.
  final Color border;

  /// Frames that must be seen (a chip without a state, a field).
  final Color borderStrong;
  final Color textPrimary;
  final Color textSecondary;

  /// Text of a control that cannot be used now.
  final Color textDisabled;

  /// The fill of primary buttons and of a toggle that is on.
  final Color accent;

  /// Text and icons on [accent].
  final Color accentText;

  /// The frame of secondary buttons and of an armed start.
  final Color accentBorder;

  /// Accent-coloured text and icons on a panel (secondary buttons, keys, links).
  final Color accentForeground;

  /// The selected playlist row.
  final Color selection;
  final Color success;

  /// Alarms that need a look (amber): also the output lock.
  final Color warning;

  /// A failed check, a problem in a field (readable red on the panels).
  final Color danger;

  /// The BLACKOUT key's own red field and its text.
  final Color blackout;
  final Color onBlackout;

  /// Meter segments: up to -18 dBFS, -18..-6, above -6; the peak-hold segment; the unlit track.
  final Color meterLow;
  final Color meterMid;
  final Color meterHigh;
  final Color meterHold;
  final Color meterTrack;

  /// The big timecode and its slab.
  final Color timecode;
  final Color timecodeBackground;

  /// The visible keyboard focus.
  final Color focusRing;

  /// Elevation shadows.
  final Color shadow;

  /// Behind a picture of the projector (the confidence monitor, the posters): black in every skin.
  final Color picture;

  static const roles = [
    'background', 'panel', 'panelHeader', 'panelRaised', 'border', 'borderStrong', 'textPrimary', 'textSecondary',
    'textDisabled', 'accent', 'accentText', 'accentBorder', 'accentForeground', 'selection', 'success', 'warning',
    'danger', 'blackout', 'onBlackout', 'meterLow', 'meterMid', 'meterHigh', 'meterHold', 'meterTrack', 'timecode',
    'timecodeBackground', 'focusRing', 'shadow', 'picture',
  ];

  Map<String, Color> toMap() => {
        'background': background,
        'panel': panel,
        'panelHeader': panelHeader,
        'panelRaised': panelRaised,
        'border': border,
        'borderStrong': borderStrong,
        'textPrimary': textPrimary,
        'textSecondary': textSecondary,
        'textDisabled': textDisabled,
        'accent': accent,
        'accentText': accentText,
        'accentBorder': accentBorder,
        'accentForeground': accentForeground,
        'selection': selection,
        'success': success,
        'warning': warning,
        'danger': danger,
        'blackout': blackout,
        'onBlackout': onBlackout,
        'meterLow': meterLow,
        'meterMid': meterMid,
        'meterHigh': meterHigh,
        'meterHold': meterHold,
        'meterTrack': meterTrack,
        'timecode': timecode,
        'timecodeBackground': timecodeBackground,
        'focusRing': focusRing,
        'shadow': shadow,
        'picture': picture,
      };

  static SkinColors fromMap(Map<String, Color> m) => SkinColors(
        background: m['background']!,
        panel: m['panel']!,
        panelHeader: m['panelHeader']!,
        panelRaised: m['panelRaised']!,
        border: m['border']!,
        borderStrong: m['borderStrong']!,
        textPrimary: m['textPrimary']!,
        textSecondary: m['textSecondary']!,
        textDisabled: m['textDisabled']!,
        accent: m['accent']!,
        accentText: m['accentText']!,
        accentBorder: m['accentBorder']!,
        accentForeground: m['accentForeground']!,
        selection: m['selection']!,
        success: m['success']!,
        warning: m['warning']!,
        danger: m['danger']!,
        blackout: m['blackout']!,
        onBlackout: m['onBlackout']!,
        meterLow: m['meterLow']!,
        meterMid: m['meterMid']!,
        meterHigh: m['meterHigh']!,
        meterHold: m['meterHold']!,
        meterTrack: m['meterTrack']!,
        timecode: m['timecode']!,
        timecodeBackground: m['timecodeBackground']!,
        focusRing: m['focusRing']!,
        shadow: m['shadow']!,
        picture: m['picture']!,
      );
}

/// The type sizes (logical pixels), from the smallest label to the big timecode.
class SkinType {
  const SkinType({
    required this.family,
    required this.micro,
    required this.caption,
    required this.label,
    required this.bodySmall,
    required this.body,
    required this.bodyLarge,
    required this.title,
    required this.heading,
    required this.display,
    required this.clock,
    required this.countdown,
    required this.timecodeCompact,
    required this.timecode,
    required this.blackout,
    required this.tracking,
  });

  final String family;
  final double micro;
  final double caption;
  final double label;
  final double bodySmall;
  final double body;
  final double bodyLarge;
  final double title;
  final double heading;
  final double display;
  final double clock;
  final double countdown;
  final double timecodeCompact;
  final double timecode;
  final double blackout;

  /// Letter spacing of the small capitals of panel titles and section labels.
  final double tracking;

  static const sizes = [
    'micro', 'caption', 'label', 'bodySmall', 'body', 'bodyLarge', 'title', 'heading', 'display', 'clock', 'countdown',
    'timecodeCompact', 'timecode', 'blackout', 'tracking',
  ];

  Map<String, Object> toMap() => {
        'family': family,
        'micro': micro,
        'caption': caption,
        'label': label,
        'bodySmall': bodySmall,
        'body': body,
        'bodyLarge': bodyLarge,
        'title': title,
        'heading': heading,
        'display': display,
        'clock': clock,
        'countdown': countdown,
        'timecodeCompact': timecodeCompact,
        'timecode': timecode,
        'blackout': blackout,
        'tracking': tracking,
      };

  static SkinType fromMap(String family, Map<String, double> m) => SkinType(
        family: family,
        micro: m['micro']!,
        caption: m['caption']!,
        label: m['label']!,
        bodySmall: m['bodySmall']!,
        body: m['body']!,
        bodyLarge: m['bodyLarge']!,
        title: m['title']!,
        heading: m['heading']!,
        display: m['display']!,
        clock: m['clock']!,
        countdown: m['countdown']!,
        timecodeCompact: m['timecodeCompact']!,
        timecode: m['timecode']!,
        blackout: m['blackout']!,
        tracking: m['tracking']!,
      );
}

/// Spacing steps (logical pixels).
class SkinSpace {
  const SkinSpace({required this.xxs, required this.xs, required this.s, required this.m, required this.l, required this.xl, required this.xxl});

  final double xxs;
  final double xs;
  final double s;
  final double m;
  final double l;
  final double xl;
  final double xxl;

  static const steps = ['xxs', 'xs', 's', 'm', 'l', 'xl', 'xxl'];

  Map<String, double> toMap() => {'xxs': xxs, 'xs': xs, 's': s, 'm': m, 'l': l, 'xl': xl, 'xxl': xxl};

  static SkinSpace fromMap(Map<String, double> m) =>
      SkinSpace(xxs: m['xxs']!, xs: m['xs']!, s: m['s']!, m: m['m']!, l: m['l']!, xl: m['xl']!, xxl: m['xxl']!);
}

/// Corner radii: chips and small controls, buttons and cards, dialogs and the BLACKOUT key.
class SkinRadius {
  const SkinRadius({required this.s, required this.m, required this.l});

  final double s;
  final double m;
  final double l;

  Map<String, double> toMap() => {'s': s, 'm': m, 'l': l};

  static SkinRadius fromMap(Map<String, double> m) => SkinRadius(s: m['s']!, m: m['m']!, l: m['l']!);
}

/// Elevations (shadow blur, logical pixels): panels, raised controls, dialogs and menus.
class SkinElevation {
  const SkinElevation({required this.panel, required this.raised, required this.overlay});

  final double panel;
  final double raised;
  final double overlay;

  Map<String, double> toMap() => {'panel': panel, 'raised': raised, 'overlay': overlay};

  static SkinElevation fromMap(Map<String, double> m) =>
      SkinElevation(panel: m['panel']!, raised: m['raised']!, overlay: m['overlay']!);
}

/// A bad skin file: what is wrong, by key.
class SkinException implements Exception {
  SkinException(this.problems);

  final List<String> problems;

  @override
  String toString() => 'skin file: ${problems.join('; ')}';
}

/// One skin: an id, a name for the settings, light or dark, and the tokens.
class Skin extends ThemeExtension<Skin> {
  const Skin({
    required this.id,
    required this.name,
    required this.description,
    required this.brightness,
    required this.c,
    required this.t,
    required this.s,
    required this.r,
    required this.e,
  });

  final String id;
  final String name;
  final String description;
  final Brightness brightness;
  final SkinColors c;
  final SkinType t;
  final SkinSpace s;
  final SkinRadius r;
  final SkinElevation e;

  bool get dark => brightness == Brightness.dark;

  /// Digits of the same width: every time, timecode and counter lines up (also the default of the
  /// whole text theme, theme.dart).
  static const tabular = [FontFeature.tabularFigures()];

  /// The skin of [context]'s theme; Cinema when the theme has none (never in the app).
  static Skin of(BuildContext context) => Theme.of(context).extension<Skin>() ?? Skins.cinema;

  /// A text style of [size] in [color] (the skin's family, tabular digits).
  TextStyle text(double size, Color color, {double? spacing, double? height}) => TextStyle(
        fontFamily: t.family,
        fontSize: size,
        color: color,
        letterSpacing: spacing,
        height: height,
        fontFeatures: tabular,
      );

  /// The small capitals of panel titles and section labels.
  TextStyle get sectionLabel => text(t.label, c.textSecondary, spacing: t.tracking);

  /// The file's JSON (the format of assets/skins/*.json).
  Map<String, Object?> toJson() => {
        'format': 'show-player-skin',
        'version': 1,
        'id': id,
        'name': name,
        'description': description,
        'brightness': dark ? 'dark' : 'light',
        'colors': {for (final e in c.toMap().entries) e.key: hex(e.value)},
        'type': t.toMap(),
        'space': s.toMap(),
        'radius': r.toMap(),
        'elevation': e.toMap(),
      };

  /// A skin from its file's text: every role and size must be there (a missing one is an error,
  /// not a silent default); unknown keys are ignored (a newer file in an older app).
  static Skin parse(String text) {
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException catch (e) {
      throw SkinException(['not JSON: ${e.message}']);
    }
    if (decoded is! Map<String, Object?>) throw SkinException(['not a JSON object']);
    final j = decoded;
    final p = <String>[];
    if (j['format'] != 'show-player-skin') p.add('format: must be "show-player-skin"');
    if (j['version'] != 1) p.add('version: must be 1');
    String str(String k) {
      final v = j[k];
      if (v is String && v.isNotEmpty) return v;
      p.add('$k: a text is needed');
      return '';
    }

    final id = str('id');
    final name = str('name');
    final description = j['description'] is String ? j['description'] as String : '';
    final b = j['brightness'];
    if (b != 'dark' && b != 'light') p.add('brightness: "dark" or "light"');
    Map<String, Object?> section(String k) {
      final v = j[k];
      if (v is Map<String, Object?>) return v;
      p.add('$k: an object is needed');
      return const {};
    }

    final colors = <String, Color>{};
    final cj = section('colors');
    for (final role in SkinColors.roles) {
      final v = cj[role];
      final c = v is String ? parseHex(v) : null;
      if (c == null) {
        p.add('colors.$role: a colour "#RRGGBB" (or "#AARRGGBB") is needed');
      } else {
        colors[role] = c;
      }
    }
    Map<String, double> numbers(String k, List<String> keys, {double min = 0}) {
      final m = section(k);
      final out = <String, double>{};
      for (final key in keys) {
        final v = m[key];
        if (v is num && v >= min && v <= 400) {
          out[key] = v.toDouble();
        } else {
          p.add('$k.$key: a number from $min to 400 is needed');
        }
      }
      return out;
    }

    final tj = section('type');
    final family = tj['family'] is String ? tj['family'] as String : 'NotoSans';
    final type = numbers('type', SkinType.sizes);
    for (final k in SkinType.sizes) {
      if (k != 'tracking' && (type[k] ?? 1) < 8) p.add('type.$k: at least 8');
    }
    final space = numbers('space', SkinSpace.steps);
    final radius = numbers('radius', const ['s', 'm', 'l']);
    final elevation = numbers('elevation', const ['panel', 'raised', 'overlay']);
    if (p.isNotEmpty) throw SkinException(p);
    return Skin(
      id: id,
      name: name,
      description: description,
      brightness: b == 'dark' ? Brightness.dark : Brightness.light,
      c: SkinColors.fromMap(colors),
      t: SkinType.fromMap(family, type),
      s: SkinSpace.fromMap(space),
      r: SkinRadius.fromMap(radius),
      e: SkinElevation.fromMap(elevation),
    );
  }

  static String hex(Color c) {
    String two(double v) => (v * 255).round().toRadixString(16).padLeft(2, '0').toUpperCase();
    final rgb = '${two(c.r)}${two(c.g)}${two(c.b)}';
    return c.a >= 1 ? '#$rgb' : '#${two(c.a)}$rgb';
  }

  static Color? parseHex(String s) {
    final m = RegExp(r'^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$').firstMatch(s.trim());
    if (m == null) return null;
    final h = m[1]!;
    final v = int.parse(h, radix: 16);
    return h.length == 6 ? Color(0xFF000000 | v) : Color(v);
  }

  @override
  Skin copyWith() => this;

  /// Skins switch at once (no animation, like the rest of the screen).
  @override
  Skin lerp(Skin? other, double t) => other == null || t < 0.5 ? this : other;
}

/// The built-in skins. The JSON files in assets/skins are the source the app reads; [cinema] is
/// also compiled in, so the app starts in its default look even without them (a test keeps the two
/// the same).
abstract final class Skins {
  static const ids = ['cinema', 'studio', 'high_contrast', 'daylight'];
  static const defaultId = 'cinema';

  static const _type = SkinType(
    family: 'NotoSans',
    micro: 11,
    caption: 12,
    label: 13,
    bodySmall: 14,
    body: 15,
    bodyLarge: 16,
    title: 18,
    heading: 22,
    display: 26,
    clock: 30,
    countdown: 40,
    timecodeCompact: 64,
    timecode: 104,
    blackout: 24,
    tracking: 1.2,
  );
  static const _space = SkinSpace(xxs: 2, xs: 4, s: 6, m: 8, l: 12, xl: 16, xxl: 24);

  /// ADR-0016's Cinema look, refined: near-black, blue-grey panels with a slightly lighter header,
  /// softly off-white text, a deep low-glare blue for the buttons.
  static const cinema = Skin(
    id: 'cinema',
    name: 'Cinema',
    description: 'The default: near-black with deep low-glare blue, for the dark hall.',
    brightness: Brightness.dark,
    c: SkinColors(
      background: Color(0xFF090A0C),
      panel: Color(0xFF13161A),
      panelHeader: Color(0xFF1A1E24),
      panelRaised: Color(0xFF1D2128),
      border: Color(0xFF2A2F37),
      borderStrong: Color(0xFF646D7D),
      textPrimary: Color(0xFFE6E4DE),
      textSecondary: Color(0xFFA7ABB3),
      textDisabled: Color(0xFF6F7580),
      accent: Color(0xFF214070),
      accentText: Color(0xFFE2EAF8),
      accentBorder: Color(0xFF3762A8),
      accentForeground: Color(0xFFA9C4EE),
      selection: Color(0xFF213456),
      success: Color(0xFF6CC08A),
      warning: Color(0xFFE8A33D),
      danger: Color(0xFFF07167),
      blackout: Color(0xFFB3261E),
      onBlackout: Color(0xFFFFFFFF),
      meterLow: Color(0xFF4FAE72),
      meterMid: Color(0xFFD9BE45),
      meterHigh: Color(0xFFE5603F),
      meterHold: Color(0xFFE6E4DE),
      meterTrack: Color(0xFF22272F),
      timecode: Color(0xFFFFFFFF),
      timecodeBackground: Color(0xFF000000),
      focusRing: Color(0xFF8DB8FF),
      shadow: Color(0xFF000000),
      picture: Color(0xFF000000),
    ),
    t: _type,
    s: _space,
    r: SkinRadius(s: 3, m: 5, l: 8),
    e: SkinElevation(panel: 0, raised: 2, overlay: 16),
  );
}
