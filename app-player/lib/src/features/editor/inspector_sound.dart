// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.50.0 (P16, item 21 turned on): the Inspector's Sound and languages section shows item 15's rows: each version by
/// its language and kind in the UI language (item 16), and whether it goes to the headphones, the phones and the
/// speaker, as the show file has them (`film_tracks`). The switches stay in the Sound and languages dialog (it reads
/// the film, checks the limits and writes the kit's names); its button is under the rows.
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/strings.dart';
import '../../theme/skin.dart';
import '../../ui/chips.dart';
import 'film_tracks_dialog.dart' show filmChangedSince;
import 'inspector_summary.dart' show languageWords;

/// A version's kind from the record's role (the Sound and languages dialog's rule).
VersionKind versionKindOfRole(String role) => switch (role) {
      'ad' => VersionKind.audioDescription,
      'hoh' => VersionKind.clearDialogue,
      'kids' => VersionKind.kids,
      'original' => VersionKind.original,
      _ => VersionKind.dubbed,
    };

class InspectorSoundRows extends StatelessWidget {
  const InspectorSoundRows({super.key, required this.item});

  final ShowItem item;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final pc = s.pc;
    final us = s.us;
    final k = Skin.of(context);
    final c = k.c;
    final small = k.text(k.t.bodySmall, c.textSecondary);
    final rec = FilmTracksRecord.of(item);
    if (rec == null) return Text(pc.soundNotRead, key: const Key('inspector-sound-none'), style: small);
    final changed = filmChangedSince(rec, scope.playback.state.show.resolve(item.film));
    // 0.56.5 (F20): the speaker plays one version. 0.56.6 (our report of 2026-11-19): the one the hall really
    // plays (position 1, as the line out writes it), not the hall language's first
    final speaker = speakerVersionOf(rec.broadcasts);
    Widget mark(bool on, Key key) => SizedBox(
          width: 104,
          child: Center(
            child: StatusChip(on ? pc.onMark : pc.offMark, key: key, tone: on ? Tone.success : Tone.neutral, symbol: true),
          ),
        );
    Widget head(String t) => SizedBox(width: 104, child: Center(child: Text(t, style: k.text(k.t.label, c.textSecondary))));
    return Tooltip(
      message: pc.soundRowsTip,
      child: Column(key: const Key('inspector-sound-rows'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (changed || !rec.confirmed)
          Padding(
            padding: EdgeInsets.only(bottom: k.s.xs),
            child: Text(changed ? pc.soundChanged : pc.soundProposed, key: const Key('inspector-sound-state'), style: k.text(k.t.bodySmall, c.warning)),
          ),
        Row(children: [
          Expanded(child: Text(us.colVersion, style: k.text(k.t.label, c.textSecondary))),
          head(us.colHeadphones),
          head(us.colPhones),
          head(us.colSpeaker),
        ]),
        for (final (i, b) in rec.broadcasts.indexed)
          SizedBox(
            key: Key('inspector-sound-row-$i'),
            height: 28,
            child: Row(children: [
              Expanded(child: Text(_name(s, b), maxLines: 1, overflow: TextOverflow.ellipsis, style: k.text(k.t.body, c.textPrimary))),
              mark(b['auracast'] != false, Key('inspector-sound-aur-$i')),
              mark(true, Key('inspector-sound-phones-$i')),
              mark(i == speaker, Key('inspector-sound-speaker-$i')),
            ]),
          ),
      ]),
    );
  }

  /// 0.56.5 (F20): the language and the role in its words ("Greek, easy to understand", "Greek, easy, with audio
  /// description"); before, an easy version read "Greek" as the dub.
  static String _name(AppStrings s, Map<String, Object?> b) => s.pc.versionRow(languageWords(s, '${b['language'] ?? ''}'), '${b['role'] ?? ''}');
}

/// 0.56.5 (F20): the index of the version the hall's speaker plays among a record's [broadcasts]; -1 when none.
/// 0.56.6 (our report of 2026-11-19): as the line out writes it ([hallVersionOf]): among the versions of their
/// own (not a silent place, not the Original again on an empty place, not missing), position 1 (INT), else the Original,
/// else the first; never "the first in the hall's language" (the hall played the Original while the switch said the
/// dub). (A master's record names no stream: its broadcasts count as they are.)
int speakerVersionOf(List<Map<String, Object?>> broadcasts) {
  bool own(Map<String, Object?> b) => b['silent'] != true && b['how'] != 'filled from INT' && b['status'] != 'missing';
  final i = broadcasts.indexWhere((b) => own(b) && b['slot'] == 'INT');
  if (i >= 0) return i;
  final o = broadcasts.indexWhere((b) => own(b) && b['role'] == 'original');
  return o >= 0 ? o : broadcasts.indexWhere(own);
}
