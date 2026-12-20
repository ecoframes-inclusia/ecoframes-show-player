// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, our item 25): Inclusia found by itself, in the Inclusia panel: while it searches, when it is
/// not found (Find now), and the question card when another box (or several) answers: a different box is never used
/// without the operator's yes. The same box at a new address needs no card: the player switches and says so in one
/// calm line (the panel's notice and the show log).
library;

import 'package:flutter/material.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';

/// The search's line and the question card; nothing when there is nothing to say.
class KitFindStrip extends StatelessWidget {
  const KitFindStrip({super.key, this.idle});

  /// Shown when no search runs and nothing is asked (the panel's "no Inclusia" text).
  final Widget? idle;

  @override
  Widget build(BuildContext context) {
    final f = AppScope.of(context).kit.finding;
    if (f == null) return idle ?? const SizedBox.shrink();
    return ListenableBuilder(
      listenable: f,
      builder: (context, _) {
        final s = AppScope.of(context).strings.us;
        final k = Skin.of(context);
        final st = f.state;
        if (st.ask.isNotEmpty) {
          return Container(
            key: const Key('kit-find-card'),
            padding: EdgeInsets.all(k.s.m),
            margin: EdgeInsets.only(bottom: k.s.s),
            decoration: BoxDecoration(border: Border.all(color: st.otherBox ? k.c.warning : k.c.accentBorder), borderRadius: BorderRadius.circular(k.r.m)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.kitAskTitle(st.otherBox, st.ask.length), style: k.text(k.t.bodyLarge, k.c.textPrimary)),
              Text(s.kitAskBody(st.otherBox), style: k.text(k.t.bodySmall, k.c.textSecondary)),
              SizedBox(height: k.s.s),
              for (final h in st.ask) ...[
                if (h.name != null || h.usbCard.isNotEmpty)
                  Text([if (h.name != null) h.name!, if (h.usbCard.isNotEmpty) h.usbCard].join(' - '),
                      style: k.text(k.t.bodySmall, k.c.textSecondary)),
                Padding(
                  padding: EdgeInsets.only(bottom: k.s.s),
                  child: SkinButton(
                    key: Key('kit-use-${h.address}'),
                    label: s.kitUse(h.address),
                    kind: st.ask.length == 1 ? ButtonKind.primary : ButtonKind.secondary,
                    onPressed: () => f.use(h),
                  ),
                ),
              ],
              TextButton(key: const Key('kit-not-now'), onPressed: f.dismiss, child: Text(s.kitNotNow)),
            ]),
          );
        }
        if (st.searching) {
          return Padding(
            key: const Key('kit-searching'),
            padding: EdgeInsets.only(bottom: k.s.s),
            child: Row(children: [
              const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
              SizedBox(width: k.s.s),
              Flexible(child: Text(s.kitSearching, style: k.text(k.t.bodySmall, k.c.textSecondary))),
            ]),
          );
        }
        if (st.notFound) {
          return Padding(
            key: const Key('kit-not-found'),
            padding: EdgeInsets.only(bottom: k.s.s),
            child: Row(children: [
              Expanded(child: Text(s.kitNotFound, style: k.text(k.t.bodySmall, k.c.warning))),
              SizedBox(width: k.s.s),
              SkinButton(key: const Key('kit-find-now'), label: s.kitFindNow, icon: Icons.search_rounded, onPressed: f.findNow),
            ]),
          );
        }
        return idle ?? const SizedBox.shrink();
      },
    );
  }
}

/// Settings > Show > Inclusia: the address in use and how it was found, and Find now.
class KitFoundLine extends StatelessWidget {
  const KitFoundLine({super.key});

  @override
  Widget build(BuildContext context) {
    final f = AppScope.of(context).kit.finding;
    if (f == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: f,
      builder: (context, _) {
        final s = AppScope.of(context).strings.us;
        final k = Skin.of(context);
        final st = f.state;
        final cur = st.current;
        final line = st.searching
            ? s.kitSearching
            : cur != null
                ? s.kitFoundLine(cur.address, cur.via)
                : st.notFound
                    ? s.kitNotFound
                    : '';
        return Row(children: [
          Expanded(child: Text(line, key: const Key('kit-found-line'), style: k.text(k.t.bodySmall, k.c.textSecondary))),
          SkinButton(key: const Key('settings-kit-find-now'), label: s.kitFindNow, icon: Icons.search_rounded, onPressed: st.searching ? null : f.findNow),
        ]);
      },
    );
  }
}
