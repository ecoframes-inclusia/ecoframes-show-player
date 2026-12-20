// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.47.0 (P13, our item 16): a version's kind from its audience-facing name and program info, whatever
/// their language, so the operator's screen names it in the operator's language.
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  test('audio description, clear dialogue, kids, original, dubbed; none', () {
    expect(versionKindOf('English AD', ''), VersionKind.audioDescription);
    expect(versionKindOf('Ελληνικά', 'Ελληνικά - ακουστική περιγραφή'), VersionKind.audioDescription);
    expect(versionKindOf('Audio description', 'Ακουστική περιγραφή'), VersionKind.audioDescription);
    expect(versionKindOf('Deutsch', 'Audiodeskription'), VersionKind.audioDescription);
    expect(versionKindOf('Cinema CLEAR', 'Καθαρός διάλογος'), VersionKind.clearDialogue);
    expect(versionKindOf('Kids', 'Παιδική εκδοχή'), VersionKind.kids);
    expect(versionKindOf('English', 'English (original)'), VersionKind.original);
    expect(versionKindOf('Ελληνικά', 'Ελληνικά - μεταγλωττισμένη'), VersionKind.dubbed);
    expect(versionKindOf('Cinema EL', 'Ελληνικά'), VersionKind.unknown);
    expect(versionKindOf('Madrid', 'Radio'), VersionKind.unknown, reason: 'no word inside another (ad in Madrid)');
  });
}
