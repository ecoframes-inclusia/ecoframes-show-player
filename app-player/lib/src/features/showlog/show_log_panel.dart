// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:flutter/material.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/chips.dart';

/// The Show log panel (P5): the day's show log as it is written, newest at the bottom (the view
/// follows it while it is at the bottom), each line its Athens time and what happened in words.
class ShowLogPanel extends StatefulWidget {
  const ShowLogPanel({super.key});

  @override
  State<ShowLogPanel> createState() => _ShowLogPanelState();
}

class _ShowLogPanelState extends State<ShowLogPanel> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    return ListenableBuilder(
      listenable: scope.log,
      builder: (context, _) {
        final lines = scope.log.lines;
        if (lines.isEmpty) {
          return Padding(padding: EdgeInsets.all(k.s.l), child: Text(s.logEmpty, style: k.text(k.t.bodySmall, k.c.textSecondary)));
        }
        // Stays at the newest line unless the operator scrolled up to read.
        final atEnd = !_scroll.hasClients || _scroll.position.pixels >= _scroll.position.maxScrollExtent - 4;
        if (atEnd) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
          });
        }
        return ListView.builder(
          key: const Key('show-log'),
          controller: _scroll,
          padding: EdgeInsets.fromLTRB(k.s.l, k.s.s, k.s.l, k.s.s),
          itemCount: lines.length,
          itemBuilder: (context, i) {
            final l = lines[i];
            final (text, tone) = s.logLine(l);
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 1),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 70, child: Text('${l['local'] ?? ''}', style: k.text(k.t.label, k.c.textSecondary))),
                Expanded(child: Text(text, style: k.text(k.t.bodySmall, tone == Tone.neutral ? k.c.textPrimary : toneColor(k, tone)))),
              ]),
            );
          },
        );
      },
    );
  }
}
