// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.56.5 (F20, our card of 2026-11-18): the Inspector's Sound and languages rows name each version by its
/// language and its role ("Greek, easy to understand", "Greek, easy, with audio description"; before, an easy version
/// read "Greek" as the dub), and the Speaker column says yes on one version only, the hall's: 0.56.6, the one on position 1
/// (what the line out plays), never "the first of the hall's language". EN + EL.
library;

import 'package:ecoframes_show_player/src/features/editor/inspector_sound.dart';
import 'package:ecoframes_show_player/src/l10n/part_c_strings.dart';
import 'package:ecoframes_show_player/src/l10n/part_c_strings_el.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

const _broadcasts = <Map<String, Object?>>[
  {'slot': 'INT', 'role': 'original', 'language': 'eng', 'stream': 1, 'status': 'ok'},
  {'slot': 'EL', 'role': 'dub', 'language': 'ell', 'stream': 2, 'status': 'ok'},
  {'slot': 'AD', 'role': 'ad', 'language': 'ell', 'stream': 3, 'status': 'ok'},
  {'slot': 'KIDS', 'role': 'easy', 'language': 'ell', 'stream': 4, 'status': 'ok'},
  {'slot': 'P1', 'role': 'easy_ad', 'language': 'ell', 'stream': 5, 'status': 'ok', 'auracast': false, 'phone': 1},
];

void main() {
  test('0.56.6: the speaker plays the version on position 1 (the hall), whatever the hall language', () {
    expect(speakerVersionOf(_broadcasts), 0, reason: 'INT: the English original, as the line out writes it');
    // the operator put the Greek dub on the first row (Speaker on its row, or the Technician's first-row track)
    final swapped = [
      {..._broadcasts[1], 'slot': 'INT'},
      {..._broadcasts[0], 'slot': 'EL'},
      ..._broadcasts.skip(2),
    ];
    expect(speakerVersionOf(swapped), 0, reason: 'the Greek dub on position 1 plays in the hall');
    // no INT of its own: the Original, else the first own version; a copy or a silent place never
    final noInt = [
      {'slot': 'INT', 'role': 'original', 'language': 'eng', 'stream': 1, 'status': 'missing', 'how': 'filled from INT'},
      ..._broadcasts.skip(1),
      {'slot': 'X', 'role': 'original', 'language': 'eng', 'stream': 1, 'status': 'ok'},
    ];
    expect(speakerVersionOf(noInt), noInt.length - 1);
    // a prepare_film master's record names no streams: its INT plays on the speaker
    const master = <Map<String, Object?>>[
      {'slot': 'INT', 'name': 'Cinema INT', 'language': 'eng', 'status': 'ok'},
      {'slot': 'EL', 'name': 'Cinema EL', 'language': 'ell', 'status': 'ok'},
    ];
    expect(speakerVersionOf(master), 0);
    expect(speakerVersionOf(const []), -1);
  });

  test('the role in the name, EN + EL', () {
    const en = PartCText(), el = PartCTextEl();
    expect(en.versionRow('Greek', 'easy'), 'Greek, easy to understand');
    expect(en.versionRow('Greek', 'easy_ad'), 'Greek, easy, with audio description');
    expect(en.versionRow('Greek', 'ad'), 'Greek, with audio description');
    expect(en.versionRow('Greek', 'dub'), 'Greek');
    expect(en.versionRow('English', 'original'), 'English, original');
    expect(el.versionRow('Ελληνικά', 'easy'), 'Ελληνικά, εύληπτη εκδοχή');
    expect(el.versionRow('Ελληνικά', 'easy_ad'), 'Ελληνικά, εύληπτη, με ακουστική περιγραφή');
  });

  for (final el in [false, true]) {
    testWidgets('the rows on screen: the roles, Speaker on the version the hall plays (position 1) alone${el ? ' (Greek)' : ''}', (t) async {
      await pumpScreen(t, idleState(), size: const Size(1600, 1000), language: el ? LanguageChoice.el : LanguageChoice.en);
      const item = ShowItem(id: 'x', film: 'x.mkv', title: 'X', extra: {
        'film_tracks': {'confirmed': true, 'read_by': 'ffprobe', 'master': false, 'hall_language': 'ell', 'broadcasts': _broadcasts},
      });
      final ctx = t.element(find.byType(Scaffold).first);
      showDialog<void>(context: ctx, builder: (_) => const Dialog(child: SizedBox(width: 900, child: InspectorSoundRows(item: item))));
      await t.pumpAndSettle();
      String name(int i) => t.widget<Text>(find.descendant(of: find.byKey(Key('inspector-sound-row-$i')), matching: find.byType(Text)).first).data!;
      expect([for (var i = 0; i < 5; i++) name(i)], el
          ? ['Αγγλικά, πρωτότυπο', 'Ελληνικά', 'Ελληνικά, με ακουστική περιγραφή', 'Ελληνικά, εύληπτη εκδοχή', 'Ελληνικά, εύληπτη, με ακουστική περιγραφή']
          : ['English, original', 'Greek', 'Greek, with audio description', 'Greek, easy to understand', 'Greek, easy, with audio description']);
      final pc = el ? const PartCTextEl() : const PartCText();
      String speaker(int i) => t.widget<Text>(find.descendant(of: find.byKey(Key('inspector-sound-speaker-$i')), matching: find.byType(Text))).data!;
      expect([for (var i = 0; i < 5; i++) speaker(i)], [pc.onMark, pc.offMark, pc.offMark, pc.offMark, pc.offMark]);
    });
  }
}
