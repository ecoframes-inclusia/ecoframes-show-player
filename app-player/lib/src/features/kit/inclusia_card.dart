// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, our item 32: "if Inclusia hub not connected display info about Inclusia hub. this program
/// meant to run without it but we need to advertise our hardware"): with no hub used or found, the Inclusia panel
/// presents Inclusia calmly instead of an error or empty rows: what it does in one line, four benefits with icons, a
/// picture of the box, Learn more (our page) and Connect an Inclusia hub (item 25's search). One line in show
/// mode. The texts and the picture come from a data file (assets/inclusia/card.json; a copy named inclusia-card.json in
/// the state folder replaces it, no build needed).
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';

/// The card's data in one language.
class InclusiaCardData {
  const InclusiaCardData({
    required this.title,
    required this.line,
    required this.benefits,
    required this.learn,
    required this.connect,
    required this.oneLine,
    this.notHere = '',
    this.learnMore,
    this.picture,
  });

  final String title, line, learn, connect, oneLine;

  /// 0.49.0 (P15, item 33): what plays without Inclusia, in one line (the laptop's sound or a multichannel sound card;
  /// no phones, no Auracast); '' = none.
  final String notHere;
  final List<(String, String)> benefits;
  final String? learnMore;

  /// A picture file (absolute), null = the drawn box.
  final String? picture;

  static InclusiaCardData? fromJson(Map<String, Object?> j, String lang, {String? dir}) {
    final t = (j[lang] ?? j['en']) as Map<String, Object?>?;
    if (t == null) return null;
    final pic = j['picture'];
    return InclusiaCardData(
      title: '${t['title'] ?? 'Inclusia'}',
      line: '${t['line'] ?? ''}',
      benefits: [
        for (final b in (t['benefits'] as List?) ?? const [])
          if (b is Map) ('${b['icon'] ?? ''}', '${b['text'] ?? ''}'),
      ],
      learn: '${t['learn'] ?? 'Learn more'}',
      connect: '${t['connect'] ?? 'Connect an Inclusia hub'}',
      oneLine: '${t['one_line'] ?? ''}',
      notHere: '${t['not_here'] ?? ''}',
      learnMore: j['learn_more'] is String ? j['learn_more']! as String : null,
      picture: pic is String && pic.isNotEmpty && dir != null ? '$dir${Platform.pathSeparator}$pic' : null,
    );
  }
}

/// The file read once per state folder (both languages in it), so a language switch builds at once.
final _cache = <String, Future<(Map<String, Object?>, String?)?>>{};
final _loaded = <String, (Map<String, Object?>, String?)?>{};

Future<(Map<String, Object?>, String?)?> _loadFile(String? stateDir) => _cache.putIfAbsent('$stateDir', () async {
      (Map<String, Object?>, String?)? r;
      if (stateDir != null) {
        final f = File('$stateDir${Platform.pathSeparator}inclusia-card.json');
        try {
          if (f.existsSync()) r = (jsonDecode(f.readAsStringSync()) as Map<String, Object?>, stateDir);
        } on Object {
          // a broken copy: the shipped one
        }
      }
      if (r == null) {
        try {
          r = (jsonDecode(await rootBundle.loadString('assets/inclusia/card.json')) as Map<String, Object?>, null);
        } on Object {
          r = null;
        }
      }
      return _loaded['$stateDir'] = r;
    });

/// The state folder's inclusia-card.json, else the shipped one; per language.
Future<InclusiaCardData?> loadInclusiaCard(String lang, {String? stateDir}) async {
  final r = await _loadFile(stateDir);
  return r == null ? null : InclusiaCardData.fromJson(r.$1, lang, dir: r.$2);
}

/// The data when the file is already read, else null.
InclusiaCardData? _loadedCard(String lang, String? stateDir) {
  final r = _loaded['$stateDir'];
  return r == null ? null : InclusiaCardData.fromJson(r.$1, lang, dir: r.$2);
}

IconData _icon(String name) => switch (name) {
      'translate' => Icons.translate_rounded,
      'hearing' => Icons.hearing_rounded,
      'qr' => Icons.qr_code_2_rounded,
      'headphones' => Icons.headphones_rounded,
      'phone' => Icons.smartphone_rounded,
      _ => Icons.check_circle_outline_rounded,
    };

/// The card; [onConnect]: Connect an Inclusia hub (item 25's search; null: no button).
class InclusiaCard extends StatelessWidget {
  const InclusiaCard({super.key, this.onConnect, this.data, this.folded = false, this.onUnfold});

  final VoidCallback? onConnect;

  /// 0.56.5 (F23, our card of 2026-11-18): one line (its one-line words and More...) when the panel is short
  /// because another panel needs the room; [onUnfold] opens it whole.
  final bool folded;
  final VoidCallback? onUnfold;

  /// Given data (tests); null: loaded.
  final InclusiaCardData? data;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final lang = scope.strings.code;
    final stateDir = scope.settings?.stateDir;
    final d = data ?? _loadedCard(lang, stateDir);
    if (d != null) return _card(context, d);
    return FutureBuilder<InclusiaCardData?>(
      future: loadInclusiaCard(lang, stateDir: stateDir),
      builder: (context, snap) {
        final v = snap.data;
        if (v == null) return const SizedBox.shrink();
        return _card(context, v);
      },
    );
  }

  Widget _card(BuildContext context, InclusiaCardData d) {
    final scope = AppScope.of(context);
    final k = Skin.of(context);
    final c = k.c;
    if (scope.showMode?.on ?? false) {
      // show mode: one calm line, never over the show's controls
      return Text(d.oneLine, key: const Key('inclusia-card-line'), maxLines: 1, overflow: TextOverflow.ellipsis, style: k.text(k.t.bodySmall, c.textSecondary));
    }
    if (folded) {
      return Row(key: const Key('inclusia-card-folded'), children: [
        Icon(Icons.headphones_rounded, size: 18, color: c.accentForeground),
        SizedBox(width: k.s.s),
        Expanded(child: Text(d.oneLine, maxLines: 1, overflow: TextOverflow.ellipsis, style: k.text(k.t.body, c.textPrimary))),
        SizedBox(width: k.s.s),
        SkinButton(
            key: const Key('inclusia-card-more'),
            label: scope.strings.pc.introMore,
            tooltip: scope.strings.pc.introMoreTip,
            icon: Icons.expand_more_rounded,
            onPressed: onUnfold),
      ]);
    }
    final pic = d.picture;
    // its own layer: the golden is the card alone
    return RepaintBoundary(key: const Key('inclusia-card'), child: Container(
      padding: EdgeInsets.all(k.s.l),
      decoration: BoxDecoration(color: c.panelRaised, border: Border.all(color: c.border), borderRadius: BorderRadius.circular(k.r.m)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 84,
            height: 56,
            child: pic != null && File(pic).existsSync()
                ? Image.file(File(pic), fit: BoxFit.contain)
                : CustomPaint(painter: _BoxPainter(k)),
          ),
          SizedBox(width: k.s.l),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(d.title, style: k.text(k.t.heading, c.textPrimary)),
              SizedBox(height: k.s.xs),
              Text(d.line, style: k.text(k.t.body, c.textSecondary)),
            ]),
          ),
        ]),
        SizedBox(height: k.s.m),
        for (final (icon, text) in d.benefits)
          Padding(
            padding: EdgeInsets.only(bottom: k.s.xs),
            child: Row(children: [
              Icon(_icon(icon), size: 18, color: c.accentForeground),
              SizedBox(width: k.s.s),
              Expanded(child: Text(text, style: k.text(k.t.body, c.textPrimary))),
            ]),
          ),
        SizedBox(height: k.s.m),
        Wrap(spacing: k.s.m, runSpacing: k.s.s, children: [
          if (onConnect != null)
            SkinButton(key: const Key('inclusia-card-connect'), label: d.connect, icon: Icons.search_rounded, kind: ButtonKind.primary, onPressed: onConnect),
          if (d.learnMore != null)
            SkinButton(
              key: const Key('inclusia-card-learn'),
              label: d.learn,
              icon: Icons.open_in_new_rounded,
              onPressed: () => Process.start('explorer.exe', [d.learnMore!]).then((_) {}, onError: (Object _) {}),
            ),
        ]),
        // 0.49.0 (item 33): the one line on what plays without it (a sound card included)
        if (d.notHere.isNotEmpty) ...[
          SizedBox(height: k.s.m),
          Text(d.notHere, key: const Key('inclusia-card-not-here'), style: k.text(k.t.bodySmall, c.textSecondary)),
        ],
      ]),
    ));
  }
}

/// The box as a drawing (until we give a picture): the hub with its screen and lights.
class _BoxPainter extends CustomPainter {
  _BoxPainter(this.k);
  final Skin k;

  @override
  void paint(Canvas canvas, Size size) {
    final c = k.c;
    final body = RRect.fromRectAndRadius(Rect.fromLTWH(2, 8, size.width - 4, size.height - 14), const Radius.circular(6));
    canvas.drawRRect(body, Paint()..color = c.panel);
    canvas.drawRRect(body, Paint()
      ..color = c.accentForeground
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5);
    final screen = RRect.fromRectAndRadius(Rect.fromLTWH(10, 15, size.width * 0.45, size.height - 28), const Radius.circular(2));
    canvas.drawRRect(screen, Paint()..color = c.accent.withValues(alpha: 0.35));
    for (var i = 0; i < 3; i++) {
      canvas.drawCircle(Offset(size.width - 14 - i * 9, size.height / 2), 2.5, Paint()..color = i == 0 ? c.success : c.textSecondary);
    }
  }

  @override
  bool shouldRepaint(covariant _BoxPainter old) => old.k != k;
}
