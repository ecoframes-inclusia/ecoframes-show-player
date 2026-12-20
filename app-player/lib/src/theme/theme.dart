// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Material theme of a [Skin]: every Material widget (dialogs, fields, menus, buttons) takes
/// the skin's roles; the skin itself rides along as a theme extension. No animations: page
/// transitions and splashes are off (ADR-0016).
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'skin.dart';

ThemeData skinTheme(Skin k) {
  final c = k.c;
  final scheme = ColorScheme(
    brightness: k.brightness,
    surface: c.panel,
    onSurface: c.textPrimary,
    surfaceContainerHighest: c.panelRaised,
    surfaceContainerHigh: c.panelRaised,
    surfaceContainer: c.panelRaised,
    onSurfaceVariant: c.textSecondary,
    primary: c.accent,
    onPrimary: c.accentText,
    secondary: c.accentBorder,
    onSecondary: c.accentText,
    error: c.danger,
    onError: c.panel,
    outline: c.borderStrong,
    outlineVariant: c.border,
    shadow: c.shadow,
    scrim: c.shadow,
  );
  final base = ThemeData(
    colorScheme: scheme,
    brightness: k.brightness,
    useMaterial3: true,
    fontFamily: k.t.family,
    scaffoldBackgroundColor: c.background,
    canvasColor: c.background,
    dividerColor: c.border,
    focusColor: c.focusRing.withValues(alpha: 0.18),
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    hoverColor: c.accentBorder.withValues(alpha: 0.18),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.windows: _NoTransition(),
      TargetPlatform.macOS: _NoTransition(),
      TargetPlatform.linux: _NoTransition(),
    }),
  );
  // Tabular digits everywhere: every time and counter lines up, and nothing jitters as it counts.
  final text = base.textTheme
      .apply(bodyColor: c.textPrimary, displayColor: c.textPrimary, fontFamily: k.t.family)
      .copyWith();
  TextStyle? tab(TextStyle? s) => s?.copyWith(fontFeatures: Skin.tabular);
  final tabText = TextTheme(
    displayLarge: tab(text.displayLarge),
    displayMedium: tab(text.displayMedium),
    displaySmall: tab(text.displaySmall),
    headlineLarge: tab(text.headlineLarge),
    headlineMedium: tab(text.headlineMedium),
    headlineSmall: tab(text.headlineSmall),
    titleLarge: tab(text.titleLarge),
    titleMedium: tab(text.titleMedium),
    titleSmall: tab(text.titleSmall),
    bodyLarge: tab(text.bodyLarge),
    bodyMedium: tab(text.bodyMedium),
    bodySmall: tab(text.bodySmall),
    labelLarge: tab(text.labelLarge),
    labelMedium: tab(text.labelMedium),
    labelSmall: tab(text.labelSmall),
  );
  final focusSide = BorderSide(color: c.focusRing, width: 2);
  // A visible keyboard focus on every button: a ring in the focus colour (dialogs, editors, menus;
  // the operator screen's own buttons never take the focus, so Space and Enter keep their meaning).
  WidgetStateProperty<BorderSide?> side(BorderSide? normal) =>
      WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.focused) ? focusSide : normal);
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(k.r.m));
  // 0.49.0 (P15, item 31, the design audit's fix 1): every Material button copies SkinButton's dialog size (ui/buttons.dart):
  // 40 px high, 14 px words, 5 px corners, the same on Windows as in the tests (no density or tap-target padding).
  final label = TextStyle(fontFamily: k.t.family, fontSize: k.t.bodySmall, fontFeatures: Skin.tabular);
  const dialogSize = WidgetStatePropertyAll(Size(64, 40));
  const density = VisualDensity.standard;
  const shrink = MaterialTapTargetSize.shrinkWrap;
  final pad = WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: k.s.xl));
  return base.copyWith(
    textTheme: tabText,
    extensions: [k],
    iconTheme: IconThemeData(color: c.textSecondary, size: 20),
    // Buttons: the one family of widgets/buttons.dart builds on these.
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled) ? c.panelRaised : c.accent),
        foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled) ? c.textDisabled : c.accentText),
        overlayColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.hovered) ? c.accentText.withValues(alpha: 0.08) : null),
        side: side(null),
        minimumSize: dialogSize,
        padding: pad,
        visualDensity: density,
        tapTargetSize: shrink,
        shape: WidgetStatePropertyAll(shape),
        textStyle: WidgetStatePropertyAll(label),
        elevation: WidgetStatePropertyAll(k.e.raised > 0 ? 1 : 0),
        shadowColor: WidgetStatePropertyAll(c.shadow),
        animationDuration: Duration.zero,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled) ? c.textDisabled : c.accentForeground),
        side: side(null),
        minimumSize: dialogSize,
        padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: k.s.l)),
        visualDensity: density,
        tapTargetSize: shrink,
        shape: WidgetStatePropertyAll(shape),
        textStyle: WidgetStatePropertyAll(label),
        animationDuration: Duration.zero,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled) ? c.textDisabled : c.accentForeground),
        backgroundColor: WidgetStatePropertyAll(c.panelRaised),
        side: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.focused)
            ? focusSide
            : BorderSide(color: s.contains(WidgetState.disabled) ? c.border : c.accentBorder)),
        minimumSize: dialogSize,
        padding: pad,
        visualDensity: density,
        tapTargetSize: shrink,
        shape: WidgetStatePropertyAll(shape),
        textStyle: WidgetStatePropertyAll(label),
        animationDuration: Duration.zero,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected)
            ? c.accentText
            : (s.contains(WidgetState.disabled) ? c.textDisabled : c.accentForeground)),
        backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.accent : c.panelRaised),
        side: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.focused) ? focusSide : BorderSide(color: c.accentBorder)),
        // 0.49.0 (item 31, fix 4): the player uses ui/toggle_row.dart; a SegmentedButton would still get 5 px corners
        shape: WidgetStatePropertyAll(shape),
        animationDuration: Duration.zero,
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.accent : Colors.transparent),
      checkColor: WidgetStatePropertyAll(c.accentText),
      side: BorderSide(color: c.borderStrong, width: 1.5),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.accentForeground : c.borderStrong),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.accentText : c.textSecondary),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.accent : c.panelRaised),
      trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.accentBorder : c.borderStrong),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.panelRaised,
      surfaceTintColor: Colors.transparent,
      elevation: k.e.overlay,
      shadowColor: c.shadow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(k.r.l), side: BorderSide(color: c.border)),
      titleTextStyle: TextStyle(fontFamily: k.t.family, fontSize: k.t.heading, color: c.textPrimary),
      contentTextStyle: TextStyle(fontFamily: k.t.family, fontSize: k.t.bodyLarge, color: c.textPrimary),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.panelRaised,
      surfaceTintColor: Colors.transparent,
      elevation: k.e.overlay,
      shadowColor: c.shadow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(k.r.m), side: BorderSide(color: c.border)),
      textStyle: TextStyle(fontFamily: k.t.family, fontSize: k.t.body, color: c.textPrimary),
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
          fontFamily: k.t.family, fontSize: k.t.body, color: s.contains(WidgetState.disabled) ? c.textDisabled : c.textPrimary)),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
          color: c.panelRaised, border: Border.all(color: c.borderStrong), borderRadius: BorderRadius.circular(k.r.s)),
      textStyle: TextStyle(fontFamily: k.t.family, fontSize: k.t.label, color: c.textPrimary),
      waitDuration: const Duration(milliseconds: 600),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStatePropertyAll(c.borderStrong),
      radius: Radius.circular(k.r.s),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: c.accentBorder, linearTrackColor: c.panelRaised),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: c.accentForeground,
      selectionColor: c.selection,
      selectionHandleColor: c.accentForeground,
    ),
    // The editors' fields (P3b): fields on the background with a frame; problems in the readable red;
    // the focused field framed in the focus colour.
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.background,
      border: OutlineInputBorder(borderSide: BorderSide(color: c.borderStrong), borderRadius: BorderRadius.circular(k.r.s)),
      enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: c.borderStrong), borderRadius: BorderRadius.circular(k.r.s)),
      disabledBorder: OutlineInputBorder(borderSide: BorderSide(color: c.border), borderRadius: BorderRadius.circular(k.r.s)),
      focusedBorder: OutlineInputBorder(borderSide: focusSide, borderRadius: BorderRadius.circular(k.r.s)),
      errorBorder: OutlineInputBorder(borderSide: BorderSide(color: c.danger), borderRadius: BorderRadius.circular(k.r.s)),
      focusedErrorBorder: OutlineInputBorder(borderSide: BorderSide(color: c.danger, width: 2), borderRadius: BorderRadius.circular(k.r.s)),
      labelStyle: TextStyle(color: c.textSecondary),
      floatingLabelStyle: TextStyle(color: c.accentForeground),
      helperStyle: TextStyle(color: c.textSecondary, fontSize: k.t.caption),
      errorStyle: TextStyle(color: c.danger, fontSize: k.t.label),
      hintStyle: TextStyle(color: c.textDisabled),
      errorMaxLines: 3,
      isDense: true,
      // Labels stay above the fields: nothing moves while the operator types.
      floatingLabelBehavior: FloatingLabelBehavior.always,
    ),
  );
}

class _NoTransition extends PageTransitionsBuilder {
  const _NoTransition();

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation,
          Animation<double> secondaryAnimation, Widget child) =>
      child;
}

/// The skins the app knows: the built-in files in assets/skins, read at start. A file that cannot
/// be read is left out with the reason ([problems]); Cinema is always there (compiled in).
class SkinLibrary {
  SkinLibrary(List<Skin> skins, {this.problems = const [], List<Skin> user = const []})
      : appSkins = List.unmodifiable(skins.any((s) => s.id == Skins.defaultId) ? skins : [Skins.cinema, ...skins]),
        user = List.unmodifiable(user.where((u) => !skins.any((s) => s.id == u.id) && u.id != Skins.defaultId)) {
    this.skins = List.unmodifiable([...appSkins, ...this.user]);
  }

  /// The built-in skins and the imported ones (P8), in that order.
  late final List<Skin> skins;

  /// The skins of the app (assets/skins).
  final List<Skin> appSkins;

  /// The skins the operator imported (P8; the user's settings folder).
  final List<Skin> user;
  final List<String> problems;

  /// [id] is an imported skin (it can be removed).
  bool isUser(String id) => user.any((s) => s.id == id);

  /// The same library with the imported skin [k] (replacing one of its id).
  SkinLibrary withUser(Skin k) =>
      SkinLibrary(appSkins, problems: problems, user: [for (final u in user) if (u.id != k.id) u, k]);

  /// The same library without the imported skin [id].
  SkinLibrary withoutUser(String id) =>
      SkinLibrary(appSkins, problems: problems, user: [for (final u in user) if (u.id != id) u]);

  /// The ids an imported skin may not take.
  Set<String> get builtInIds => {...Skins.ids, for (final s in appSkins) s.id};

  /// Only the compiled-in Cinema (tests that do not care about skins).
  static final builtIn = SkinLibrary(const [Skins.cinema]);

  Skin byId(String? id) => skins.firstWhere((s) => s.id == id, orElse: () => skins.firstWhere((s) => s.id == Skins.defaultId));

  bool has(String id) => skins.any((s) => s.id == id);

  /// Reads `assets/skins/<id>.json` for every built-in id from [bundle] (the app's assets).
  static Future<SkinLibrary> load([AssetBundle? bundle]) async {
    final b = bundle ?? rootBundle;
    final out = <Skin>[];
    final problems = <String>[];
    for (final id in Skins.ids) {
      try {
        final skin = Skin.parse(await b.loadString('assets/skins/$id.json', cache: false));
        if (skin.id != id) throw SkinException(['id: "${skin.id}" in the file $id.json']);
        out.add(skin);
      } catch (e) {
        problems.add('assets/skins/$id.json: $e');
      }
    }
    return SkinLibrary(out, problems: problems);
  }

  /// The same from text (tests read the files from the disk).
  static SkinLibrary fromTexts(Iterable<String> texts) => SkinLibrary([for (final t in texts) Skin.parse(t)]);
}
